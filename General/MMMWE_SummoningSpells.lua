-- Phase 5.4E.6. Native single-contact servant spells.
local MF = Merge.Functions
local MONSTER = const.ObjectRefKind.Monster
local SPELL1, SPELL2 = 2, 3
local CHANCE = {0, 10, 15, 20, 25}
local SPELLS = {
	[11]={Object=1100, School="Fire"}, [18]={Object=2060, School="Air"},
	[26]={Object=3030, School="Water"}, [29]={Object=3060, School="Water"},
	[39]={Object=4050, School="Earth"}, [90]={Object=9010, School="Dark"},
}
local PRIMARY = {Fire=11, Air=18, Water=26, Earth=39}
local ready = {}
local alwaysHitReady = false
local shots, deaths = {}, {}
local activeImpact

function MF.GetSummonSpellProfile(base, secondary)
	if not base then return end
	local tier, mastery = base.SummonTier or base.Mastery, base.Mastery
	local chance = CHANCE[tier]
	if not chance or not mastery or mastery ~= math.min(tier, 4)
		or type(base.Skill) ~= "number" or base.Skill < 1 then return end
	local id = PRIMARY[base.School]
	if base.School == "Dark" and base.Id == 289 and tier == 4 then id = 90 end
	-- The native chooser rolls Spell 2 after Spell 1 loses. Split the Water
	-- GM/Legendary budget while keeping Ice Bolt available in every tier.
	if base.School == "Water" and tier >= 4 and ready[29] then
		chance = tier == 5 and 14 or 12
	end
	if secondary then
		if base.School ~= "Water" or tier < 4 then return end
		id, chance = 29, tier == 5 and 13 or 9
	end
	if not id then return end
	local rank
	if chance > 0 then
		-- The installed RemoveSkillValueLimits uses an eight-bit rank in
		-- both MonsterCastSpell and the monster spell damage path.
		local scaled = tier == 5 and base.Skill * 3 / 5 or base.Skill / 2
		rank = math.min(255, math.max(1, math.floor(scaled)))
	end
	local eligible = not not (rank and ready[id] and MF.SummonProjectileGuardReady and MF.SummonProjectileGuardReady())
	return {
		Id = id, Name = Game.SpellsTxt[id].Name, DamageType = const.Damage[SPELLS[id].School],
		Rank = rank, Mastery = mastery, SelectionChance = chance,
		Slot = secondary and 2 or 1,
		AlwaysHitsOnContact = eligible and alwaysHitReady,
		Eligible = eligible,
	}
end

function MF.ConfigureSummonSpell(monster, base)
	local profile = MF.GetSummonSpellProfile(base)
	monster.SpellChance, monster.Spell2Chance = 0, 0
	if profile and profile.Eligible then
		monster.Spell = profile.Id
		monster.SpellSkill = JoinSkill(profile.Rank, profile.Mastery)
		monster.SpellChance = profile.SelectionChance
	end
	profile = MF.GetSummonSpellProfile(base, true)
	if profile and profile.Eligible then
		monster.Spell2 = profile.Id
		monster.Spell2Skill = JoinSkill(profile.Rank, profile.Mastery)
		monster.Spell2Chance = profile.SelectionChance
	end
end

local function liveSpell(source, action)
	if action == SPELL2 then return source.Spell2, source.Spell2Skill, source.Spell2Chance end
	return source.Spell, source.SpellSkill, source.SpellChance
end

local function aim(source, index, record, spell, action)
	if Game.LoadingScreen or not SPELLS[spell] then return end
	local profile = MF.GetSummonSpellProfile(record.Stats, action == SPELL2)
	local liveId, skill, chance = liveSpell(source, action)
	if not profile or not profile.Eligible or profile.Id ~= spell or liveId ~= spell
		or skill ~= JoinSkill(profile.Rank, profile.Mastery)
		or chance ~= profile.SelectionChance then return end
	local kind, target = GetMonsterTarget(index)
	if kind ~= MONSTER or not target or target < 0 then return end
	local ref = target * 8 + MONSTER
	local foe = MF.GetSummonProjectileFoe(ref, source)
	if foe then return foe, target, ref end
end

-- The MMExtension event has the spell and monster from the callee's
-- arguments. ExtraEvents' similarly named hook reads the caller frame.
function events.CanMonsterCastSpell(t)
	if not t.MonsterIndex then return end
	local source, record = MF.GetSummonRangedSource(t.MonsterIndex)
	if record and (not source or (not aim(source, t.MonsterIndex, record, t.Spell, SPELL1)
		and not aim(source, t.MonsterIndex, record, t.Spell, SPELL2))) then
		t.Allow = 0
	end
end

local function slotOf(object)
	local offset = object["?ptr"] - Map.Objects["?ptr"]
	local slot = offset / structs.MapObject["?size"]
	if slot >= 0 and slot < Map.Objects.count and slot % 1 == 0 then return slot end
end

events.AddFirst("MonsterCastSpell", function(t)
	local source, record = MF.GetSummonRangedSource(t.MonsterIndex)
	if not record then return end
	-- Wild Magic observes Handled. Keep its extra effects on ordinary casts.
	if t.Handled then return end
	t.Handled = true
	if not source or (t.Action ~= SPELL1 and t.Action ~= SPELL2) then return end
	local _, skill = liveSpell(source, t.Action)
	if t.Skill ~= skill then return end
	local target, targetIndex, targetRef = aim(source, t.MonsterIndex, record, t.Spell, t.Action)
	-- The native direction record stores the actual aim ref in its ninth
	-- dword (0x4047BD). MMExtension exposes the first seven fields by name.
	if not target or mem.u4[t.Direction["?ptr"] + 0x20] ~= targetRef then return end
	local created = {t.CallDefault()}
	local object = created[1]
	if not object then return end
	local slot = slotOf(object)
	local owner = t.MonsterIndex * 8 + MONSTER
	local projectile = SPELLS[t.Spell].Object
	if #created ~= 1 or not slot or object.Type ~= projectile or object.Spell ~= t.Spell
		or object.Owner ~= owner or object.Target ~= 0
		or (object.AttackType ~= SPELL1 and object.AttackType ~= t.Action)
		or object.SpellSkill ~= t.Skill then
		for _, unexpected in ipairs(created) do
			local index = slotOf(unexpected)
			if index then Map.RemoveObject(index) end
		end
		return
	end
	-- The generic launcher can stamp Spell 1 on a Spell 2 projectile.
	-- Monster damage reads this field to select the source's live spell.
	object.AttackType = t.Action
	-- The generic flying object leaves Target at zero. Retain the intended ref
	-- there so orphaned projectiles still carry a guard marker after loading.
	object.Target = targetRef
	shots[slot] = {
		Map = Map.Name, Ptr = object["?ptr"], Owner = owner, Source = t.MonsterIndex,
		Record = record, Spell = t.Spell, Object = projectile, Action = t.Action,
		Skill = t.Skill, Target = targetRef, TargetPtr = target["?ptr"],
		Id = target.Id, NameId = target.NameId, Group = target.Group, Ally = target.Ally,
		X = target.StartX, Y = target.StartY, Z = target.StartZ, Deaths = deaths[targetIndex],
	}
end)

function MF.IsSummonSpellProjectile(object)
	local profile = object and SPELLS[object.Spell]
	return profile and (object.AttackType == SPELL1 or object.AttackType == SPELL2)
		and (object.Type == profile.Object or object.Type == profile.Object + 1)
		and object.Owner % 8 == MONSTER and object.Target > 0 and object.Target % 8 == MONSTER
end

function MF.GetSummonSpellImpact(slot, source, target)
	if activeImpact and target and activeImpact.Slot == slot and activeImpact.Source == source
		and activeImpact.Target == target * 8 + MONSTER then
		return Game.SpellsTxt[activeImpact.Spell].Name
	end
end

local function ensureSpellHit(d)
	local shot = activeImpact
	if d.eax ~= 0 or not shot then return end
	local attacker, target = WhoHitMonster()
	if attacker and attacker.ObjectIndex == shot.Slot and attacker.MonsterIndex == shot.Source
		and attacker.MonsterAction == shot.Action and target and target * 8 + MONSTER == shot.Target then
		d.eax = 1
	end
end

function MF.ResolveSummonSpellImpact(def, object, slot, target)
	local shot = shots[slot]
	shots[slot] = nil
	if not shot or Game.LoadingScreen or shot.Map ~= Map.Name or object.Type ~= shot.Object
		or shot.Ptr ~= object["?ptr"] or shot.Owner ~= object.Owner
		or shot.Target ~= target or shot.Target ~= object.Target
		or shot.Skill ~= object.SpellSkill or shot.Spell ~= object.Spell
		or shot.Action ~= object.AttackType then return end
	local source, record = MF.GetSummonRangedSource(shot.Source)
	if not source or record ~= shot.Record then return end
	local spell, skill = liveSpell(source, shot.Action)
	if spell ~= shot.Spell or skill ~= shot.Skill then return end
	local foe, index = MF.GetSummonProjectileFoe(target, source)
	if not foe or deaths[index] ~= shot.Deaths or foe["?ptr"] ~= shot.TargetPtr
		or foe.Id ~= shot.Id or foe.NameId ~= shot.NameId or foe.Group ~= shot.Group
		or foe.Ally ~= shot.Ally or foe.StartX ~= shot.X or foe.StartY ~= shot.Y
		or foe.StartZ ~= shot.Z then return end
	local previous = activeImpact
	shot.Slot = slot
	activeImpact = shot
	local ok, result = pcall(def, slot, target)
	activeImpact = previous
	if not ok then error(result, 0) end
	return result
end

events.AddFirst("PlayerAttacked", function(t, attacker)
	if MF.IsSummonSpellProjectile(attacker and attacker.Object) then
		t.Handled = true
		if attacker.ObjectIndex then shots[attacker.ObjectIndex] = nil end
	end
end)

events.AddFirst("MonsterAttacked", function(t, attacker)
	if MF.IsSummonSpellProjectile(attacker and attacker.Object)
		and not MF.GetSummonSpellImpact(attacker.ObjectIndex, attacker.MonsterIndex, t.MonsterIndex) then
		t.Handled = true
	end
end)

function events.MonsterKilled(_, index)
	if index ~= nil then deaths[index] = (deaths[index] or 0) + 1 end
end

function events.Tick()
	if Game.LoadingScreen then return end
	for slot, shot in pairs(shots) do
		local object = slot < Map.Objects.count and Map.Objects[slot]
		if not object or object.TypeIndex == 0 or object.Type ~= shot.Object
			or object.Owner ~= shot.Owner or object.Target ~= shot.Target then
			shots[slot] = nil
		end
	end
end

local function clear()
	shots, deaths = {}, {}
	activeImpact = nil
end
events.BeforeLoadMap = clear
events.LeaveMap = clear
events.LeaveGame = clear

function events.GameInitialized2()
	local objects = {}
	for _, row in Game.ObjListBin do objects[row.Id] = true end
	local generic = GetMonsterTarget ~= nil and mem.u4[0x405FC7] == 0x404DB9
		and mem.string(0x404E56, 5, true) == string.char(0xE8, 0x01, 0x92, 0x02, 0x00)
		and mem.string(0x46AC2D, 5, true) == string.char(0xE8, 0x3F, 0xD8, 0xFC, 0xFF)
	local anyReady = false
	for spell, profile in pairs(SPELLS) do
		ready[spell] = generic and mem.u1[0x406017 + spell - 2] == 0
			and objects[profile.Object] and objects[profile.Object + 1]
			and Game.SpellObjId[spell] == profile.Object
			and Game.SpellsTxt[spell].DamageType == const.Damage[profile.School]
		anyReady = anyReady or ready[spell] == true
		if not ready[spell] and MF.LogWarning then
			MF.LogWarning("SummoningSpells: native path or resources for spell %d unavailable", spell)
		end
	end
	-- The native roll has already consumed its RNG draw. Change only the
	-- result tested here, before native spell damage and resistance run.
	local hitResult = 0x438E6F
	alwaysHitReady = anyReady and WhoHitMonster ~= nil
		and mem.string(hitResult, 8, true) == string.char(0x85,0xC0,0x0F,0x84,0x90,0x01,0,0)
		and pcall(mem.autohook, hitResult, ensureSpellHit)
	if anyReady and not alwaysHitReady and MF.LogWarning then
		MF.LogWarning("SummoningSpells: always-hit result hook unavailable")
	end
end

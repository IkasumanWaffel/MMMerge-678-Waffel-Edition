-- Phase 5.4E.3. Native plain bolts for registered Light Elementals and Liches.
local MF = Merge.Functions
local AI = const.AIState
local MONSTER = const.ObjectRefKind.Monster
local PARTY = const.ObjectRefKind.Party
local PROFILES = {
	[241]={Missile=10, Object=535},
	[242]={Missile=10, Object=535},
	[243]={Missile=10, Object=535},
	[289]={Missile=11, Object=540},
}
local LAUNCH, IMPACT, RECOVERY, RECOVERY2 = 0x404CC3, 0x438471, 0x40389B, 0x403A6C
local DOOM_KNIGHT = 566
local DOOM_BOLT = {Missile=11, Object=540, Action=1}
-- Plain attack objects have Spell=0. The native launcher zeroes SpellSkill
-- and the ordinary MonsterAction=0 impact never reads it. Use it as a marker
-- so a loaded or orphaned bolt fails closed even without its session record.
local SPELL_SKILL_OFFSET, MARKER = 0x4C, -0x53554D
local enabled = false
local secondaryReady = false
local secondaryTrace = setmetatable({}, {__mode="k"})
local shots, deaths = {}, {}
local precision = true
local diagnostics, launchSpread, activeTrace

function MF.SetSummonProjectilePrecision(value)
	precision = not not value
end

local function observeRoll(record, hit)
	if activeTrace and activeTrace.Record == record and activeTrace.Hit==nil then activeTrace.Hit = hit end
end

function MF.SetSummonProjectileDiagnostics(value)
	launchSpread = nil
	if value then
		diagnostics = {
			Launched=0, ValidContacts=0, RejectedImpacts=0, NoContact=0,
			PartyInterceptions=0, PartyDamageBlocks=0,
			DiscardedOnTransition=0, HitRollFailures=0, ImmuneOrNoDamage=0, ImmuneHits=0,
			DamagingHits=0, UnclassifiedContacts=0, MaxAbsYaw=0, MaxAbsPitch=0,
		}
		MF.ObserveSummonProjectileRoll = observeRoll
	else
		diagnostics = nil
		MF.ObserveSummonProjectileRoll = nil
	end
end

function MF.GetSummonProjectileDiagnostics()
	local result = {Precision = precision}
	for k, v in pairs(diagnostics or {}) do result[k] = v end
	return result
end

local function eighth(n)
	return n < 0 and -math.floor(-n/8+.5) or math.floor(n/8+.5)
end

function MF.SummonProjectileSpread(ptr, yawRoll, pitchRoll, yaw, pitch)
	if not enabled or (not precision and not diagnostics) or Game.LoadingScreen then return yaw,pitch end
	local object = mem.u2[ptr]
	if object~=535 and object~=540 then return yaw,pitch end
	local ref = mem.u4[ptr + 0x58] -- MapObject.Owner
	if ref % 8 ~= MONSTER then return yaw,pitch end
	local source, record = MF.GetSummonRangedSource(math.floor(ref / 8))
	local profile = record and PROFILES[record.Id]
	if not source or not profile or profile.Object ~= object or mem.u1[ptr + 0x61] ~= 0
		or mem.i4[ptr + 0x48] ~= 0 then return yaw,pitch end
	if precision then yaw,pitch = eighth(yawRoll),eighth(pitchRoll) end
	if diagnostics then launchSpread = {Ptr=ptr, Precision=precision} end
	return yaw,pitch,launchSpread
end

function MF.SummonPrimaryMissile(id)
	local p = enabled and PROFILES[id]
	return p and p.Missile or 0
end

function MF.GetSummonSecondaryAttack(base)
	if not base or base.Id ~= DOOM_KNIGHT or base.School ~= "Dark" or base.SummonTier ~= 5 then return end
	return {
		Name = (MF.Text or tostring)("Dark Bolt"), DamageType = const.Damage.Dark,
		Missile = DOOM_BOLT.Missile, Object = DOOM_BOLT.Object, SelectionChance = 20,
		Eligible = enabled, RecoveryHook = secondaryReady,
	}
end

local function traceSecondary(record)
	local trace = secondaryTrace[record]
	if not trace then
		trace = {Setups=0, Attempts=0, Launched=0, Rejected=0}
		secondaryTrace[record] = trace
	end
	return trace
end

function MF.ObserveSummonSecondarySetup(record)
	local trace = traceSecondary(record)
	trace.Setups = trace.Setups + 1
end

function MF.GetSummonSecondaryAttackTrace(record)
	local trace = secondaryTrace[record]
	if not trace then return end
	local result = {}
	for k, v in pairs(trace) do result[k] = v end
	return result
end

local function rejectLaunch(trace, reason)
	if trace then
		trace.Rejected = trace.Rejected + 1
		trace.LastRejection = reason
	end
	return -1
end

function MF.ConfigureSummonSecondaryAttack(monster, base)
	local profile = MF.GetSummonSecondaryAttack(base)
	monster.Attack2Chance = profile and profile.Eligible and profile.SelectionChance or 0
	if monster.Attack2Chance == 0 then return end
	local attack = monster.Attack2
	attack.Missile, attack.Type = profile.Missile, profile.DamageType
	-- Copy the scaled live attack, including any active basic-attack Empower.
	local primary = monster.Attack1
	attack.DamageDiceCount, attack.DamageDiceSides, attack.DamageAdd =
		primary.DamageDiceCount, primary.DamageDiceSides, primary.DamageAdd
end

function MF.SummonProjectileGuardReady()
	return enabled
end

local function foeFor(ref, source)
	if ref < 0 or ref % 8 ~= MONSTER then return end
	local index = math.floor(ref / 8)
	if index >= Map.Monsters.count then return end
	local foe = Map.Monsters[index]
	if foe.Ally == 9999 or foe.HP <= 0 or foe.AIState == AI.Dying
		or foe.AIState == AI.Dead or foe.AIState == AI.Removed then return end
	if foe.Hostile or foe:IsAgainst() > 0 or foe:IsAgainst(source) > 0 then return foe, index end
end
MF.GetSummonProjectileFoe = foeFor

-- Real-time AI and the turn queue retain the selected ref in different frames.
local function aimRef(frame)
	local caller = mem.u4[frame + 4]
	local parent = mem.u4[frame]
	if caller == 0x4021A9 then return mem.u4[parent - 4] end
	if caller == 0x406EC9 then return mem.u4[parent + 8] end
end

local function launch(d, def, ptr, pitch, angle, speed, flags)
	if not enabled then return def(ptr, pitch, angle, speed, flags) end
	local spread = launchSpread and launchSpread.Ptr==ptr and launchSpread
	launchSpread = nil
	local ref = mem.u4[ptr + 0x58] -- MapObject.Owner
	local index = math.floor(ref / 8)
	local source, record = MF.GetSummonRangedSource(index)
	local profile = record and PROFILES[record.Id]
	local trace
	if record and record.Id == DOOM_KNIGHT then
		trace = traceSecondary(record)
		trace.Attempts = trace.Attempts + 1
		local secondary = MF.GetSummonSecondaryAttack(record.Stats)
		if not secondary or not secondary.Eligible or not source or source.Attack2Chance ~= secondary.SelectionChance then
			return rejectLaunch(trace, "servant or secondary profile unavailable")
		end
		profile = DOOM_BOLT
	end
	if not profile then return def(ptr, pitch, angle, speed, flags) end
	local action = profile.Action or 0
	if not source or Game.LoadingScreen or mem.u2[ptr] ~= profile.Object
		or mem.u1[ptr + 0x61] ~= action or ref % 8 ~= MONSTER then
		return rejectLaunch(trace, "owner, object or attack slot mismatch")
	end

	local target
	if trace then
		-- EDI is the direction record at 0x404CC3. Its ninth dword is
		-- the selected target passed to native aiming, as for spellcasts.
		target = mem.u4[d.edi + 0x20]
	else
		target = aimRef(d.ebp)
	end
	local foe, foeIndex
	if target then foe, foeIndex = foeFor(target, source) end
	if not foe then return rejectLaunch(trace, "native aim is not a live hostile monster") end

	mem.i4[ptr + SPELL_SKILL_OFFSET] = MARKER
	local slot = def(ptr, pitch, angle, speed, flags)
	if slot and slot >= 0 and slot < Map.Objects.count then
		if trace then trace.Launched = trace.Launched + 1 end
		local previous = shots[slot]
		if diagnostics and previous and previous.Diagnostics==diagnostics then
			diagnostics.NoContact = diagnostics.NoContact + 1
		end
		shots[slot] = {
			Source = index, Record = record, Owner = ref, Object = profile.Object, Action = action,
			Target = target, Id = foe.Id, NameId = foe.NameId, Group = foe.Group, Ally = foe.Ally,
			X = foe.StartX, Y = foe.StartY, Z = foe.StartZ, Deaths = deaths[foeIndex],
			Diagnostics = diagnostics,
		}
		if diagnostics then
			diagnostics.Launched = diagnostics.Launched + 1
			if spread and spread.Yaw and spread.Pitch then
				diagnostics.LastObject,diagnostics.LastPrecision = profile.Object,spread.Precision
				diagnostics.LastYaw,diagnostics.LastPitch = spread.Yaw,spread.Pitch
				diagnostics.MaxAbsYaw = math.max(diagnostics.MaxAbsYaw,math.abs(spread.Yaw))
				diagnostics.MaxAbsPitch = math.max(diagnostics.MaxAbsPitch,math.abs(spread.Pitch))
			end
		end
	elseif trace then
		return rejectLaunch(trace, "native object allocation failed")
	end
	return slot
end

local function reject(trace, target)
	if not trace then return end
	trace.RejectedImpacts = trace.RejectedImpacts + 1
	if target and target % 8 == PARTY then
		trace.PartyInterceptions = trace.PartyInterceptions + 1
	end
end

-- MMExtension routes every ordinary damage call against a party member
-- through this event, including callers outside the direct impact routine.
-- Leave collision and object cleanup with the native caller.
events.AddFirst("PlayerAttacked", function(t, attacker)
	local object = attacker and attacker.Object
	if not object or object.SpellSkill~=MARKER then return end
	t.Handled = true
	local slot = attacker.ObjectIndex
	local shot = slot and shots[slot]
	if shot then shots[slot] = nil end
	if diagnostics then
		diagnostics.PartyDamageBlocks = diagnostics.PartyDamageBlocks + 1
		if shot and shot.Diagnostics==diagnostics then
			reject(diagnostics,PARTY)
		end
	end
end)

local function impact(_, def, slot, target)
	local object = slot >= 0 and slot < Map.Objects.count and Map.Objects[slot]
	if MF.IsSummonSpellProjectile and MF.IsSummonSpellProjectile(object) then
		return MF.ResolveSummonSpellImpact(def, object, slot, target)
	end
	if not object or object.SpellSkill ~= MARKER then return def(slot, target) end
	local shot = shots[slot]
	shots[slot] = nil
	local trace = diagnostics and shot and shot.Diagnostics==diagnostics and diagnostics
	if not shot or target ~= shot.Target or object.Owner ~= shot.Owner
		or object.Type ~= shot.Object or object.Spell ~= 0 or object.AttackType ~= shot.Action
		or Game.LoadingScreen then return reject(trace,target) end

	local source, record = MF.GetSummonRangedSource(shot.Source)
	if not source or record ~= shot.Record then return reject(trace) end
	local foe, index = foeFor(target, source)
	if not foe or deaths[index] ~= shot.Deaths or foe.Id ~= shot.Id or foe.NameId ~= shot.NameId
		or foe.Group ~= shot.Group or foe.Ally ~= shot.Ally or foe.StartX ~= shot.X
		or foe.StartY ~= shot.Y or foe.StartZ ~= shot.Z then return reject(trace) end
	if not trace then return def(slot,target) end

	trace.ValidContacts = trace.ValidContacts + 1
	local hp = foe.HP
	local resistance = record.School and foe[record.School.."Resistance"]
	local immune = resistance and resistance>=const.MonsterImmune
	local previous = activeTrace
	activeTrace = shot
	local ok, result = pcall(def,slot,target)
	activeTrace = previous
	if not ok then error(result,0) end
	if foe.HP < hp then
		trace.DamagingHits = trace.DamagingHits + 1
	elseif shot.Hit == false then
		trace.HitRollFailures = trace.HitRollFailures + 1
	elseif shot.Hit then
		trace.ImmuneOrNoDamage = trace.ImmuneOrNoDamage + 1
		if immune then trace.ImmuneHits = trace.ImmuneHits + 1 end
	else
		trace.UnclassifiedContacts = trace.UnclassifiedContacts + 1
	end
	return result
end

function events.Tick()
	if not diagnostics or Game.LoadingScreen then return end
	for slot, shot in pairs(shots) do
		local o = slot < Map.Objects.count and Map.Objects[slot]
		if not o or o.Type~=shot.Object or o.TypeIndex==0 or o.SpellSkill~=MARKER or o.Owner~=shot.Owner then
			shots[slot] = nil
			if shot.Diagnostics==diagnostics then diagnostics.NoContact = diagnostics.NoContact + 1 end
		end
	end
end

function events.MonsterKilled(_, index)
	if index ~= nil then deaths[index] = (deaths[index] or 0) + 1 end
end

local function clear()
	if diagnostics then
		for _, shot in pairs(shots) do
			if shot.Diagnostics==diagnostics then diagnostics.DiscardedOnTransition = diagnostics.DiscardedOnTransition + 1 end
		end
	end
	shots, deaths = {}, {}
	launchSpread = nil
end
events.BeforeLoadMap = clear
events.LeaveMap = clear
events.LeaveGame = clear

function events.GameInitialized2()
	local function matches(addr, ...)
		local expected = string.char(...)
		return mem.string(addr, #expected, true) == expected
	end
	local objects = {}
	for _, row in Game.ObjListBin do objects[row.Id] = true end
	local ok, err = pcall(function()
		assert(objects[535] and objects[540], "missing Light or Dark bolt in ObjList")
		assert(matches(LAUNCH, 0xE8,0x94,0x93,0x02,0x00), "unexpected missile allocation call")
		assert(matches(IMPACT, 0x51,0x53,0x55,0x56,0x8B,0xF1), "unexpected direct impact entry")
		assert(matches(RECOVERY, 0x89,0x8B,0x84,0x00,0x00,0x00), "unexpected ranged cooldown store")
		assert(matches(0x4021A4, 0xE8,0x6A,0x29,0x00,0x00), "unexpected real-time ranged call")
		assert(matches(0x406EC4, 0xE8,0x4A,0xDC,0xFF,0xFF), "unexpected queued ranged call")
		mem.hookfunction(IMPACT, 2, 0, impact)
		mem.hookcall(LAUNCH, 2, 3, launch)
		mem.autohook(RECOVERY, function(d)
			if enabled then d.ecx = MF.ScaleSummonRangedRecovery(mem.u4[d.ebp - 8], d.ebx, d.ecx) end
		end)
	end)
	enabled = ok
	if not ok and MF.LogWarning then MF.LogWarning("SummoningRanged: %s", tostring(err)) end
	secondaryReady = false
	if enabled and matches(RECOVERY2, 0x89,0x83,0x84,0x00,0x00,0x00) then
		local installed = pcall(mem.autohook, RECOVERY2, function(d)
			local index = (d.ebx - Map.Monsters["?ptr"]) / structs.MapMonster["?size"]
			if secondaryReady and index >= 0 and index < Map.Monsters.count and index % 1 == 0 then
				d.eax = MF.ScaleSummonRangedRecovery(index, d.ebx, d.eax, true)
			end
		end)
		secondaryReady = installed
	end
	if enabled and not secondaryReady and MF.LogWarning then
		MF.LogWarning("SummoningRanged: Doom Knight secondary recovery unavailable")
	end
end

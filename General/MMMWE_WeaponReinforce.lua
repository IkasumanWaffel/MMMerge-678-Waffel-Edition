--[[
	MMMWE_WeaponReinforce.lua — weapon requirements, stat scaling and reinforcement (01.12.26)

	After Dark Souls: a weapon's power comes from the character who wields it and from the
	work put into it, not from the item alone, so a late weapon found early gives only a
	modest edge (Docs: "Weapon scaling and reinforcement (proposal)").

	Requirements
	  Each regular weapon asks for its family's main stat (Might or Accuracy) and points of its
	  weapon skill, rising with its place in the family by price (r = 0 for the cheapest, 1 for
	  the dearest):  stat 10 + 60 x r,  skill 1 + 14 x r (any rank). Artifacts, relics and
	  specials ask as much as the dearest item of their family. An artifact or relic whose
	  requirements are missed gives none of its stat additions (its penalties stay:
	  Global/ExtraArtifacts.lua, StoreEffects).
	  Only the base stat and the skill's own points count (no spells, potions or items), so buffs
	  can't open a higher-tier weapon. A staff takes the best of Might, Intellect and
	  Personality. Below a requirement the weapon's own damage is halved,
	  its bonus (Mod2) adds nothing to the attack, its parry chance is halved, its recovery is 25%
	  slower and its crit chance and crit damage bonus are halved (01.12.26). A staff gives no
	  bonus to the magic schools and a unique weapon none of its stat, skill or school
	  additions (Global/ExtraArtifacts.lua).

	Scaling
	  The weapon's own damage roll (dice + bonus) x (1 + 0.1 x level) x
	    (1 + gMight x eMight / 40 + gAccuracy x eAccuracy / 40)
	  e = the stat's effect from the stat table (40 at 400), the current values (buffs count),
	  never below 0. Grades: E 0.2, D 0.5, C 0.8, B 1.2, A 1.6, S 2.0; a regular weapon's grades
	  rise one letter at +4 and at +8. Crossbows don't scale.
	  Staves also scale with magic (grade C): + gMagic x e / 40 of the better of Intellect and
	  Personality, so a sorcerer's or a cleric's staff grows with the caster's own stat.
	  The flat Might bonus no longer applies to armed melee (taken out in CalcStatBonusBySkills)
	  nor to bows and crossbows (MMMWE_Main.lua): Might works through the weapon's Might grade.
	  Bare hands and cestuses keep it, bare hands only with the Unarmed skill learned (01.12.26).

	Reinforcement
	  Regular weapons +1 .. +10, artifacts, relics and specials +1 .. +5. Each level adds 10% to
	  the weapon's own damage and +1 attack (+2 on unique weapons). Ore used on a character
	  (the ore on the cursor, more pieces of it from the backpack):
	    regular  +1 1 Iron, +2 2 Iron, +3 1 Siertal, +4 2 Siertal, +5 1 Phylt, +6 2 Phylt,
	             +7 1 Kergar, +8 2 Kergar, +9 2 Erudine, +10 1 Stalt
	    unique   +1 1, +2 2, +3 4, +4 8 Erudine, +5 1 Stalt
	  The target: the weapon in the main hand (else the off hand); with Shift the bow.
	  In a weapon shop the main menu also has a "Reinforce to +N" line under the topics: the
	  smith works on the current character's weapon, all the ore from that character's backpack.
	  In a weapon shop the smith does the work for gold (10% of the price x the new level), up
	  to +6; the master smiths up to +10 and on unique weapons:
	    Paradise Valley (outa2), Celeste (7d25), The Pit (7d26), Island of Regna (out13),
	    Garrote Gorge (out05, once allied with the dragon hunters or the dragons: QBit 21 / 22),
	    Balthazar Lair (d24, once allied with the minotaurs: QBit 23).
	  Elsewhere a character with the Repair skill does it, regular weapons only, under the
	  blasters' rule for each ore (MMMWE_Blasters.lua: Iron Novice 1 ... Stalt Grand Master 15).
	  With Ctrl the ore is smelted as before (two pieces into one of the next grade).
	  The level is kept in the item's Charges (LEVEL_TAG + level): an identified weapon's Charges
	  are otherwise empty (MMMWE_Main.lua packs hidden bonuses there only while unidentified).

	Console: Merge.Functions.WeaponReinforceInfo(player)
--]]

local MF = Merge.Functions
local Tx = Merge.Functions.Text
local floor, max, min = math.floor, math.max, math.min
local SK = const.Skills

local R = {
	PerLevel    = 0.1,
	RegularMax  = 10,
	UniqueMax   = 5,
	Grade       = {E = 0.2, D = 0.5, C = 0.8, B = 1.2, A = 1.6, S = 2.0},
	StatBase    = 10,   StatSpan  = 60,    -- (01.12.26) was 140: base stats grow only from rare items, barrels and potions
	SkillBase   = 1,    SkillSpan = 14,
	UnmetDamage = 0.5,
	UnmetParry       = 0.5,     -- (01.12.26) x parry chance with a missed requirement
	UnmetRecoveryPct = 25,      --             + % recovery
	UnmetCrit        = 0.5,     --             x crit chance and x crit damage bonus
	AttackPerLevel       = 1,   -- (01.12.26) attack per reinforcement level
	AttackPerLevelUnique = 2,
	ShopMax     = 6,
	MasterMax   = 10,
	GoldShare   = 0.1,
	LevelTag    = 9000,
	MasterMaps  = {
		["outa2.odm"] = true, ["7d25.blv"] = true, ["7d26.blv"] = true, ["out13.odm"] = true,
		["out05.odm"] = {21, 22},   -- allied with Charles Quixote's dragon hunters or the dragons
		["d24.blv"]   = {23},       -- allied with the minotaurs
	},
	-- ore grade and pieces per new level
	Regular = {{1, 1}, {1, 2}, {2, 1}, {2, 2}, {3, 1}, {3, 2}, {4, 1}, {4, 2}, {5, 2}, {6, 1}},
	Unique  = {{5, 1}, {5, 2}, {5, 4}, {5, 8}, {6, 1}},
}
MF.WeaponReinforceSettings = R

local ORDER = "EDCBAS"

-- family: Might grade, Accuracy grade, requirement stat ("Might" / "Accuracy"), pool for r
local FAMILY = {
	["Dagger"]           = {"E", "B", "Accuracy"},
	["Long Dagger"]      = {"D", "B", "Accuracy"},
	["Cutlass"]          = {"D", "C", "Accuracy"},
	["Saber"]            = {"D", "C", "Accuracy", Pool = "Cutlass"},
	["Longsword"]        = {"C", "D", "Might"},
	["Sword"]            = {"C", "D", "Might", Pool = "Longsword"},
	["Broadsword"]       = {"C", "D", "Might"},
	["Two-Handed Sword"] = {"B", "E", "Might"},
	["Greatsword"]       = {"B", "E", "Might", Pool = "Two-Handed Sword"},
	["Axe"]              = {"C", nil, "Might"},
	["Two-Handed Axe"]   = {"B", nil, "Might"},
	["Spear"]            = {"D", "C", "Accuracy"},
	["Halberd"]          = {"C", "D", "Might"},
	["Trident"]          = {"C", "D", "Might"},
	["Club"]             = {"C", nil, "Might"},
	["Mace"]             = {"B", "E", "Might"},
	["Flail"]            = {"B", "E", "Might", Pool = "Mace"},
	["Hammer"]           = {"A", nil, "Might"},
	["Warhammer"]        = {"A", nil, "Might"},
	["Staff"]            = {"D", "D", "Any", Magic = "C"},   -- requirement: Might, Intellect or Personality   -- + the better of Intellect / Personality
	["Longbow"]          = {"E", "B", "Accuracy"},
	["Bow"]              = {"E", "B", "Accuracy", Pool = "Longbow"},
	["Crossbow"]         = {nil, nil, "Might"},
}
MF.WeaponFamilies = FAMILY

local WEAPON_SKILL = {[SK.Staff] = true, [SK.Sword] = true, [SK.Dagger] = true, [SK.Axe] = true,
	[SK.Spear] = true, [SK.Bow] = true, [SK.Mace] = true}

local UNIQUE_PREFIX = {"Ancient Relic ", "Artifact ", "Relic ", "Special "}

---------------------------------------------------------------------------
-- item table: family, unique, requirements
---------------------------------------------------------------------------

local Info   -- [item number] = {Fam, Unique, ReqStat, Req, ReqSkill, ReqPoints}

local function familyOf(name)
	name = name or ""
	for _, p in ipairs(UNIQUE_PREFIX) do
		if name:sub(1, #p) == p then return name:sub(#p + 1), true end
	end
	return name, false
end

local function build()
	Info = {}
	local pools, entries = {}, {}
	for n, txt in Game.ItemsTxt do
		if n > 0 and (txt.EquipStat == 0 or txt.EquipStat == 1 or txt.EquipStat == 2)
				and txt.Skill ~= SK.Blaster then
			local fam, unique = familyOf(txt.NotIdentifiedName)
			local f = FAMILY[fam]
			if f then
				unique = unique or txt.Value <= 0
				local e = {N = n, Fam = fam, Unique = unique, Value = txt.Value, Skill = txt.Skill}
				entries[#entries + 1] = e
				if not unique then
					local pool = f.Pool or fam
					pools[pool] = pools[pool] or {}
					table.insert(pools[pool], txt.Value)
				end
			end
		end
	end
	for _, p in pairs(pools) do table.sort(p) end
	for _, e in ipairs(entries) do
		local f = FAMILY[e.Fam]
		local p = pools[f.Pool or e.Fam] or {}
		local r = 1
		if not e.Unique and #p > 1 then
			local lo, hi = 0, 0
			for _, v in ipairs(p) do
				if v < e.Value then lo = lo + 1 end
				if v <= e.Value then hi = hi + 1 end
			end
			r = max(0, min(1, (lo + (hi - lo - 1) / 2) / (#p - 1)))
		end
		Info[e.N] = {
			Fam = e.Fam, Unique = e.Unique, R = r,
			ReqStat = f[3], Req = floor(R.StatBase + R.StatSpan * r + 0.5),
			ReqSkill = WEAPON_SKILL[e.Skill] and e.Skill or nil,
			ReqPoints = floor(R.SkillBase + R.SkillSpan * r + 0.5),
		}
	end
end

local function info(n)
	if not Info then build() end
	return Info[n]
end
MF.WeaponInfo = info

---------------------------------------------------------------------------
-- level
---------------------------------------------------------------------------

local function levelOf(it)
	if not it or it.Number <= 0 then return 0 end
	local c = it.Charges - R.LevelTag
	if c >= 1 and c <= R.RegularMax then return c end
	return 0
end
MF.WeaponLevel = levelOf

-- level read from a raw Charges value (the tooltip)
local function levelOfCharges(ch)
	local c = (ch or 0) - R.LevelTag
	return (c >= 1 and c <= R.RegularMax) and c or 0
end

-- the level of item number n with these Charges, 0 for anything that isn't a reinforced weapon
-- (MMMWE_Main.lua hides such a weapon's Charges line on its card)
function MF.WeaponLevelFromCharges(n, ch)
	if not n or n <= 0 or not info(n) then return 0 end
	return levelOfCharges(ch)
end

local function gradeAt(g, level, unique)
	if not g then return nil end
	if unique then return g end
	local i = ORDER:find(g, 1, true) + (level >= 4 and 1 or 0) + (level >= 8 and 1 or 0)
	return ORDER:sub(min(i, #ORDER), min(i, #ORDER))
end

---------------------------------------------------------------------------
-- requirements and damage
---------------------------------------------------------------------------

-- "Any" (staves): the best of base Might, Intellect and Personality (01.12.26)
local function baseStat(pl, stat)
	if stat == "Any" then return max(pl.MightBase, pl.IntellectBase, pl.PersonalityBase) end
	return stat == "Accuracy" and pl.AccuracyBase or pl.MightBase
end

-- true if pl meets the weapon's requirements (base stat, the skill's own points)
local function meets(pl, n)
	local i = info(n)
	if not i then return true end
	if baseStat(pl, i.ReqStat) < i.Req then return false end
	if i.ReqSkill then
		local S = SplitSkill(pl.Skills[i.ReqSkill])
		if (S or 0) < i.ReqPoints then return false end
	end
	return true
end
MF.WeaponMeetsReq = meets

local function effect(v) return max(0, Game.GetStatisticEffect(v)) end

-- multiplier of a weapon's own damage roll for pl
local function damageMult(pl, it)
	if not it or it.Number <= 0 then return 1 end
	local i = info(it.Number)
	if not i then return 1 end
	local L = levelOf(it)
	local f = FAMILY[i.Fam]
	local gm, ga = gradeAt(f[1], L, i.Unique), gradeAt(f[2], L, i.Unique)
	local gx = gradeAt(f.Magic, L, i.Unique)
	local s = 1
	if gm then s = s + R.Grade[gm] * effect(pl:GetMight()) / 40 end
	if ga then s = s + R.Grade[ga] * effect(pl:GetAccuracy()) / 40 end
	if gx then s = s + R.Grade[gx] * max(effect(pl:GetIntellect()), effect(pl:GetPersonality())) / 40 end
	local m = (1 + R.PerLevel * L) * s
	if not meets(pl, it.Number) then m = m * R.UnmetDamage end
	return m
end
MF.WeaponDamageMult = damageMult

-- the weapon roll of each hand and of the bow (Core/events.lua: slot 0 main, 1 extra, 2 bow)
function events.ModifyItemDamage(t)
	local it = t.Item
	if not it or not t.Player then return end
	local m = damageMult(t.Player, it)
	if m ~= 1 then t.Result = max(0, floor(t.Result * m + 0.5)) end
end

-- a weapon (not a blaster, shield or cestus) in a hand
local function handWeapon(pl, slot)
	if slot <= 0 then return nil end
	local it = pl.Items[slot]
	if it.Number <= 0 or it.Broken then return nil end
	local txt = Game.ItemsTxt[it.Number]
	if (txt.EquipStat == 0 or txt.EquipStat == 1) and txt.Skill ~= SK.Blaster and info(it.Number) then
		return it
	end
	return nil
end

local function armed(pl)
	return handWeapon(pl, pl.ItemMainHand) or handWeapon(pl, pl.ItemExtraHand)
end
MF.ArmedWithWeapon = armed

-- armed melee: no flat Might bonus (it is in the weapon's Might grade). (01.12.26) Bare hands
-- keep it only with the Unarmed skill learned: well-placed blows are a trained fist-fighter's
-- (an untrained one under a Might buff hit harder than with a weapon)
local function unarmedLearned(pl)
	return (SplitSkill(pl.Skills[SK.Unarmed]) or 0) > 0
end
MF.UnarmedMightBonus = unarmedLearned

function events.CalcStatBonusBySkills(t)
	if t.Stat ~= const.Stats.MeleeDamageBase or not t.Player then return end
	if armed(t.Player) or not unarmedLearned(t.Player) then
		t.Result = t.Result - Game.GetStatisticEffect(t.Player:GetMight())
	end
end

-- attack of a wielded weapon: + AttackPerLevel per reinforcement level (unique weapons
-- AttackPerLevelUnique); with a requirement missed the weapon's bonus (Mod2) and its level add
-- nothing
local function attackChange(pl, it)
	if not meets(pl, it.Number) then return -Game.ItemsTxt[it.Number].Mod2 end
	local i = info(it.Number)
	return levelOf(it) * (i.Unique and R.AttackPerLevelUnique or R.AttackPerLevel)
end
MF.WeaponAttackChange = attackChange

function events.CalcStatBonusByItems(t)
	local pl = t.Player
	if not pl then return end
	if t.Stat == const.Stats.MeleeAttack then
		for _, slot in ipairs({pl.ItemMainHand, pl.ItemExtraHand}) do
			local it = handWeapon(pl, slot)
			if it then t.Result = t.Result + attackChange(pl, it) end
		end
	elseif t.Stat == const.Stats.RangedAttack then
		local slot = pl.ItemBow
		if slot > 0 and not pl.Items[slot].Broken and info(pl.Items[slot].Number) then
			t.Result = t.Result + attackChange(pl, pl.Items[slot])
		end
	end
end

-- (01.12.26) a weapon whose requirements are missed also parries less often, recovers slower
-- and crits less (MMMWE_Main.lua asks): true if a weapon in use misses its requirements
local function anyUnmet(pl, ranged)
	if ranged then
		local slot = pl.ItemBow
		if slot > 0 and not pl.Items[slot].Broken then
			local n = pl.Items[slot].Number
			return info(n) ~= nil and not meets(pl, n)
		end
		return false
	end
	for _, slot in ipairs({pl.ItemMainHand, pl.ItemExtraHand}) do
		local it = handWeapon(pl, slot)
		if it and not meets(pl, it.Number) then return true end
	end
	return false
end
function MF.WeaponParryPenalty(pl) return anyUnmet(pl, false) and R.UnmetParry or 1 end
function MF.WeaponRecoveryPenalty(pl, ranged) return anyUnmet(pl, ranged) and R.UnmetRecoveryPct or 0 end
function MF.WeaponCritPenalty(pl, melee) return anyUnmet(pl, not melee) and R.UnmetCrit or 1 end

-- display: the game's melee range with each hand's weapon part scaled (MMMWE_Main.lua)
function MF.WeaponScaleRange(pl, minD, maxD)
	for _, slot in ipairs({pl.ItemMainHand, pl.ItemExtraHand}) do
		local it = handWeapon(pl, slot)
		if it then
			local txt = Game.ItemsTxt[it.Number]
			local m = damageMult(pl, it)
			local lo, hi = txt.Mod1DiceCount + txt.Mod2, txt.Mod1DiceCount * txt.Mod1DiceSides + txt.Mod2
			minD = minD + floor(lo * m + 0.5) - lo
			maxD = maxD + floor(hi * m + 0.5) - hi
		end
	end
	return max(0, minD), max(0, maxD)
end

---------------------------------------------------------------------------
-- tooltip
---------------------------------------------------------------------------

local STAT_TEXT = {Might = Tx"Might", Accuracy = Tx"Accuracy", Any = Tx"Might, Intellect or Personality"}
local SKILL_TEXT = {[SK.Staff] = Tx"Staff", [SK.Sword] = Tx"Sword", [SK.Dagger] = Tx"Dagger",
	[SK.Axe] = Tx"Axe", [SK.Spear] = Tx"Spear", [SK.Bow] = Tx"Bow", [SK.Mace] = Tx"Mace"}
local RED, WHITE = "\f63488", "\f00000"

-- extra tooltip lines of a weapon: requirements (red if the current character misses them),
-- scaling and level. charges: the shown item's Charges.
function MF.WeaponCardLines(n, charges)
	local i = info(n)
	if not i then return "" end
	local pl = Party[max(Game.CurrentPlayer, 0)]
	local L = levelOfCharges(charges)
	local req = string.format("%s %d", STAT_TEXT[i.ReqStat], i.Req)
	if pl and baseStat(pl, i.ReqStat) < i.Req then req = RED .. req .. WHITE end
	if i.ReqSkill then
		local s = string.format("%s %d", SKILL_TEXT[i.ReqSkill] or "", i.ReqPoints)
		if pl and (SplitSkill(pl.Skills[i.ReqSkill]) or 0) < i.ReqPoints then s = RED .. s .. WHITE end
		req = req .. ", " .. s
	end
	local f = FAMILY[i.Fam]
	local gm, ga = gradeAt(f[1], L, i.Unique), gradeAt(f[2], L, i.Unique)
	local sc = {}
	if gm then sc[#sc + 1] = string.format("%s %s", STAT_TEXT.Might, gm) end
	if ga then sc[#sc + 1] = string.format("%s %s", STAT_TEXT.Accuracy, ga) end
	local gx = gradeAt(f.Magic, L, i.Unique)
	if gx then sc[#sc + 1] = string.format("%s %s", Tx"Intellect/Personality", gx) end
	local line2 = #sc > 0 and string.format(Tx"Scaling: %s", table.concat(sc, ", ")) or Tx"Scaling: none"
	local maxL = i.Unique and R.UniqueMax or R.RegularMax
	line2 = line2 .. string.format(Tx"\nReinforced: +%d/%d", L, maxL)
	if L > 0 then
		line2 = line2 .. string.format(Tx" (attack +%d)", L * (i.Unique and R.AttackPerLevelUnique or R.AttackPerLevel))
	end
	return string.format(Tx"\nRequires: %s\n%s", req, line2)
end

-- the card's lines under the item's description (MMMWE_Main.lua, before each item card;
-- the same way MMMWE_SpellBookInfo.lua adds the spellbooks' learning lines)
local OrigNotes = {}
function MF.WeaponNotes(n, charges)
	if not info(n) then return end
	local it = Game.ItemsTxt[n]
	if not OrigNotes[n] then OrigNotes[n] = it.Notes end
	local lines = MF.WeaponCardLines(n, charges):gsub("^\n", "")
	local text = OrigNotes[n] .. "\n\n" .. lines
	if it.Notes ~= text then it.Notes = text end
end

---------------------------------------------------------------------------
-- reinforcement
---------------------------------------------------------------------------

local function fail(msg)
	Game.ShowStatusText(msg)
	evt.PlaySound{358}
	return 0
end

local function masterSmith()
	local q = R.MasterMaps[(Map.Name or ""):lower()]
	if q == true then return true end
	if type(q) == "table" then
		for _, b in ipairs(q) do if Party.QBits[b] then return true end end
	end
	return false
end

-- the weapon shop the party stands in (house id), or nil
local function inWeaponShop()
	if Game.CurrentScreen ~= const.Screens.House then return nil end
	local ok, h = pcall(GetCurrentHouse)
	if not ok or not h or h <= 0 then return nil end
	local house = Game.Houses[h]
	return house and house.Type == 1 and h or nil
end

local function takeFromBackpack(pl, numbers, count)
	for _ = 1, count do
		local found
		for cell, idx in pl.Inventory do
			if idx > 0 and numbers[pl.Items[idx].Number] then found = cell break end
		end
		if not found then return false end
		local idx = pl.Inventory[found]
		pl.Inventory[found] = 0
		for cell2, v2 in pl.Inventory do
			if v2 == -(found + 1) then pl.Inventory[cell2] = 0 end
		end
		pl.Items[idx].Number = 0
	end
	return true
end

local function countInBackpack(pl, numbers)
	local c = 0
	for _, idx in pl.Inventory do
		if idx > 0 and numbers[pl.Items[idx].Number] then c = c + 1 end
	end
	return c
end

local function target(pl)
	if Keys.IsPressed(const.Keys.SHIFT) then
		local slot = pl.ItemBow
		if slot > 0 and info(pl.Items[slot].Number) then return pl.Items[slot] end
		return nil
	end
	local function hand(slot)
		if slot <= 0 then return nil end
		local it = pl.Items[slot]
		local txt = Game.ItemsTxt[it.Number]
		if (txt.EquipStat == 0 or txt.EquipStat == 1) and info(it.Number) then return it end
	end
	return hand(pl.ItemMainHand) or hand(pl.ItemExtraHand)
end

local ORE_NAMES = {Tx"Iron", Tx"Siertal", Tx"Phylt", Tx"Kergar", Tx"Erudine", Tx"Stalt"}

local function sameOre(grade)
	local same = {}
	for n, g in pairs(MF.OreItems or {}) do if g == grade then same[n] = true end end
	return same
end

-- what the next level of `it` takes. shop: the smith works (gold, his cap), else the character
-- (Repair). Returns a plan {It, Name, Next, Grade, Pieces, Gold} or nil, the reason, the plan so
-- far and a short reason for the smith's menu line.
local function plan(pl, it, shop, repairOk)
	if not it then return nil, Tx"Hold the weapon to reinforce (Shift: the bow).", nil, Tx"No weapon in hand" end
	local i = info(it.Number)
	local name = Game.ItemsTxt[it.Number].Name
	if not it.Identified then return nil, Tx"The weapon must be identified first.", nil, Tx"Not identified" end
	if it.Broken then return nil, Tx"The weapon is broken.", nil, Tx"Broken" end
	local L = levelOf(it)
	if L == 0 and it.Charges ~= 0 then return nil, Tx"This weapon can't be reinforced.", nil, Tx"Can't be reinforced" end
	local maxL = i.Unique and R.UniqueMax or R.RegularMax
	if L >= maxL then return nil, string.format(Tx"%s is fully reinforced.", name), nil, Tx"Fully reinforced" end
	local nextL = L + 1
	local need = (i.Unique and R.Unique or R.Regular)[nextL]
	local p = {It = it, Name = name, Next = nextL, Grade = need[1], Pieces = need[2], Gold = 0}
	if shop then
		local master = masterSmith()
		local cap = master and R.MasterMax or R.ShopMax
		if i.Unique and not master then return nil, Tx"Only a master smith can reinforce this weapon.", p, Tx"Master smiths only" end
		if nextL > cap then
			return nil, string.format(Tx"This smith can reinforce up to +%d; a master smith goes further.", cap), p,
				string.format(Tx"Up to +%d here", cap)
		end
		p.Gold = max(1, floor(Game.ItemsTxt[it.Number].Value * R.GoldShare * nextL + 0.5))
	else
		if i.Unique then return nil, Tx"Only a master smith can reinforce this weapon.", p, Tx"Master smiths only" end
		if repairOk then
			local ok, msg = repairOk(pl, p.Grade)
			if not ok then return nil, msg, p end
		end
	end
	return p
end

local function apply(pl, p)
	if p.Gold > 0 then Party.Gold = Party.Gold - p.Gold end
	p.It.Charges = R.LevelTag + p.Next
	evt.PlaySound{12050}
	if p.Gold > 0 then
		Game.ShowStatusText(string.format(Tx"The smith reinforces %s to +%d for %d gold.", p.Name, p.Next, p.Gold))
	else
		Game.ShowStatusText(string.format(Tx"%s reinforces %s to +%d.", pl.Name, p.Name, p.Next))
	end
end

-- ore used on a character: reinforce its weapon. Returns nil to let the ore be smelted (Ctrl,
-- or no weapon to work on), else the UseItemEffects result (0 keep, 2 consumed).
function MF.WeaponOreUse(pl, item, oreGrade, oreNames, repairOk)
	if Keys.IsPressed(const.Keys.CTRL) then return nil end
	local it = target(pl)
	if not it then return nil end
	local p, why = plan(pl, it, inWeaponShop(), repairOk)
	if not p then return fail(why) end
	if oreGrade(item.Number) ~= p.Grade then
		return fail(string.format(Tx"+%d needs %d piece(s) of %s ore.", p.Next, p.Pieces, oreNames[p.Grade]))
	end
	if p.Gold > Party.Gold then return fail(string.format(Tx"The smith asks %d gold for +%d.", p.Gold, p.Next)) end
	-- the cursor holds one piece; the rest from the backpack
	local same = sameOre(p.Grade)
	if p.Pieces > 1 and countInBackpack(pl, same) < p.Pieces - 1 then
		return fail(string.format(Tx"+%d needs %d pieces of %s ore (%d more in %s's backpack).",
			p.Next, p.Pieces, oreNames[p.Grade], p.Pieces - 1, pl.Name))
	end
	if p.Pieces > 1 then takeFromBackpack(pl, same, p.Pieces - 1) end
	apply(pl, p)
	return 2
end

---------------------------------------------------------------------------
-- the smith's menu line (weapon shops): "Reinforce +N: K ore, G gold" for the current
-- character's weapon (Shift: the bow), all the ore from that character's backpack
---------------------------------------------------------------------------

local LINE_HEIGHT, GAP, EXTRA_WIDTH = 20, 22, 40   -- GAP: the spacing of the menu topics
local MAIN_SCREEN = 1   -- const.HouseScreens.Main

local function lastMenuItem()
	local ok, it = pcall(function()
		local dlg = Game.CurrentNPCDialog
		if not dlg or dlg.LastItemPtr == 0 then return end
		return structs.Button:new(dlg.LastItemPtr)
	end)
	return ok and it or nil
end

local function shopLine()
	if Game.HouseScreen ~= MAIN_SCREEN or not inWeaponShop() then return nil end
	local pl = Party[max(Game.CurrentPlayer, 0)]
	if not pl then return nil end
	local p, why, part, short = plan(pl, target(pl), true)
	return pl, p, why, short
end

function events.GameInitialized2()
	if not CustomUI then return end
	CustomUI.CreateText{
		Text = Tx"Reinforce", Font = Game.Arrus_fnt,
		Width = 200, Height = LINE_HEIGHT * 2,
		ColorStd = RGB(255, 255, 255),
		Layer = 0, Screen = const.Screens.House,
		Condition = function(self)
			if Game.CurrentScreen ~= const.Screens.House then return false end
			local ok, pl, p, why, short = pcall(shopLine)
			if not ok or not pl then return false end
			local it = lastMenuItem()
			if not it then return false end
			self.X, self.Wt = it.Left - EXTRA_WIDTH / 2, it.Width + EXTRA_WIDTH
			self.Y, self.Ht = it.Top + it.Height + GAP, LINE_HEIGHT * 2
			if p then
				-- the ore in red while the character's backpack holds too little of it
				local short = countInBackpack(pl, sameOre(p.Grade)) < p.Pieces
				local ore = string.format("%d %s", p.Pieces, ORE_NAMES[p.Grade])
				if short then ore = "\f63488" .. ore .. "\f00000" end
				self.Text = string.format(Tx"Reinforce to +%d\n%s, %d gold", p.Next, ore, p.Gold)
			else
				-- (01.12.26) a short reason on two lines (the long one runs out of the panel); the
				-- full text comes on a click
				self.Text = Tx"Reinforce" .. "\n" .. (short or "")
			end
			return true
		end,
		Action = function(self)
			local ok, pl, p, why = pcall(shopLine)
			if not ok or not pl then return end
			if not p then fail(why or Tx"Nothing to reinforce.") return end
			if Party.Gold < p.Gold then fail(string.format(Tx"The smith asks %d gold for +%d.", p.Gold, p.Next)) return end
			local same = sameOre(p.Grade)
			if countInBackpack(pl, same) < p.Pieces then
				fail(string.format(Tx"+%d needs %d pieces of %s ore in %s's backpack.",
					p.Next, p.Pieces, ORE_NAMES[p.Grade], pl.Name))
				return
			end
			takeFromBackpack(pl, same, p.Pieces)
			apply(pl, p)
		end,
	}
end

-- the artifacts' stat additions follow the requirements: when a wielded unique weapon's
-- requirements become met or missed (a skill trained, a stat potion), its wielder's item
-- bonuses are counted again (Game.CountItemBonuses = ExtraArtifacts.lua's StoreEffects)
local ReqState, ReqClock = {}, 0
function events.Tick()
	if os.clock() - ReqClock < 1 then return end
	ReqClock = os.clock()
	if not Game.CountItemBonuses then return end
	for i, pl in Party do
		local key = ""
		for _, slot in ipairs({pl.ItemMainHand, pl.ItemExtraHand, pl.ItemBow}) do
			if slot > 0 then
				local n = pl.Items[slot].Number
				local inf = info(n)
				if inf and inf.Unique then key = key .. n .. (meets(pl, n) and "+" or "-") end
			end
		end
		local idx = Party.PlayersIndexes[i]
		if ReqState[idx] ~= nil and ReqState[idx] ~= key then pcall(Game.CountItemBonuses, idx) end
		ReqState[idx] = key
	end
end

---------------------------------------------------------------------------
-- console
---------------------------------------------------------------------------

function MF.WeaponReinforceInfo(pl)
	pl = pl or Party[max(Game.CurrentPlayer, 0)]
	local out = {}
	for _, slot in ipairs({pl.ItemMainHand, pl.ItemExtraHand, pl.ItemBow}) do
		if slot > 0 then
			local it = pl.Items[slot]
			local i = info(it.Number)
			if i then
				out[#out + 1] = string.format("%s +%d: req %s %d, skill %s %d, meets %s, x%.2f",
					Game.ItemsTxt[it.Number].Name, levelOf(it), i.ReqStat, i.Req, tostring(i.ReqSkill),
					i.ReqPoints, tostring(meets(pl, it.Number)), damageMult(pl, it))
			end
		end
	end
	return table.concat(out, "\n")
end

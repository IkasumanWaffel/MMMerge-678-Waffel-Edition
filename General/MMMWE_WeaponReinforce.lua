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
	    (1 + gMight x eMight / 20 + gAccuracy x eAccuracy / 20)   (R.StatDivisor, 03.12.26; was 40)
	  e = the stat's effect from the stat table (40 at 400), the current values (buffs count),
	  never below 0. Grades: E 0.2, D 0.5, C 0.8, B 1.2, A 1.6, S 2.0; a regular weapon's grades
	  rise one letter at +4 and at +8. Crossbows don't scale.
	  Staves also scale with magic (grade C): + gMagic x e / 20 of the better of Intellect and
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

	Infusion (01.12.26)
	  A gem set into a regular weapon shifts its grades (INFUSIONS below): Heavy (warm gems:
	  Might +2 letters, no Accuracy or magic grade, asks Might), Sharp (blue: Might -1, Accuracy
	  +2, asks Accuracy), Arcane (purple: Might and Accuracy -1, magic at least C, asks Might,
	  Intellect or Personality), Raw (green: all -2, x1.25 damage, two thirds of the stat
	  requirement), Refined (diamond: Might and Accuracy +1, x0.85 damage). The gem must be worth
	  half the weapon's price. At a weapon shop the apprentice does it for a quarter of the price
	  (MMMWE_SmithApprentice.lua), in the field a Repair Master (the gem used on the character).
	  Not on unique weapons; crossbows take only Raw. Kept in Charges with the level:
	  LevelTag + 100 x infusion + level.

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
	-- (03.12.26) back to the multiplier: the flat bonus (02.12.26) was a cure for damage that
	-- never got scaled at all (the hooks didn't run, see rollHook). StatDivisor: a grade x the
	-- stat's effect / this is added to x1 (was 40: an unreinforced weapon then hit for about 60% of
	-- the old roll + Might bonus; 20 gives about the old damage at +0, 2-2.5 times it at +8)
	StatDivisor = 20,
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
	-- (02.12.26) Arcane focus: an Arcane weapon of these skills adds to these magic schools as a
	-- staff does (its own bonus up to the skill and the rank's cap, + dice / (5 - rank)), times
	-- ArcaneShare x its picture's height / ArcaneStaffHeight (a staff's), at most ArcaneShare
	ArcaneShare = 0.5, ArcaneStaffHeight = 280, ArcaneCap = {3, 6, 9, 20},
	ArcaneSchools = {
		Mace   = {"Spirit", "Mind", "Body"},           -- maces, flails, hammers, clubs: the Self
		Dagger = {"Fire", "Air", "Water", "Earth"},   -- the casters' knife: the elements
		Sword  = {"Light", "Dark"},
		Axe    = {"Fire", "Earth"},
		Spear  = {"Water", "Air"},
		Bow    = {"Air", "Light"},
	},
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

-- Charges of a reinforced or infused weapon: LevelTag + 100 x infusion + level
-- (infusion 0 standard, 1 Heavy ... 5 Refined, see INFUSIONS). Returns level, infusion, or nil
-- for anything else.
local function decode(ch)
	local c = (ch or 0) - R.LevelTag
	if c < 1 or c > 599 then return nil end
	local L, inf = c % 100, floor(c / 100)
	if L > R.RegularMax then return nil end
	return L, inf
end

local function encode(L, inf)
	if L == 0 and inf == 0 then return 0 end
	return R.LevelTag + 100 * inf + L
end

local function levelOf(it)
	if not it or it.Number <= 0 then return 0 end
	return (decode(it.Charges)) or 0
end
MF.WeaponLevel = levelOf

local function infusionOf(it)
	if not it or it.Number <= 0 then return 0 end
	local _, inf = decode(it.Charges)
	return inf or 0
end
MF.WeaponInfusion = infusionOf

-- level and infusion read from a raw Charges value (the tooltip)
local function levelOfCharges(ch)
	local L, inf = decode(ch)
	return L or 0, inf or 0
end

-- true if item number n with these Charges is a reinforced or infused weapon (MMMWE_Main.lua
-- hides such a weapon's Charges line on its card); kept as a level for the old callers
function MF.WeaponLevelFromCharges(n, ch)
	if not n or n <= 0 or not info(n) then return 0 end
	return decode(ch) and 1 or 0
end

local function gradeAt(g, level, unique)
	if not g then return nil end
	if unique then return g end
	local i = ORDER:find(g, 1, true) + (level >= 4 and 1 or 0) + (level >= 8 and 1 or 0)
	return ORDER:sub(min(i, #ORDER), min(i, #ORDER))
end

---------------------------------------------------------------------------
-- infusion (01.12.26, Docs: "Weapon infusion (draft)"): a gem set by the apprentice of a weapon
-- shop (MMMWE_SmithApprentice.lua) or in the field with Repair at Master. Gem colours by
-- MMMWE_Blasters.lua's GEM table (1 warm, 2 blue, 3 purple, 4 green, 0 diamond).
--   M / A / X: letters added to the Might / Accuracy / magic grade (false: no such scaling;
--   X "C": at least C); Base: x the weapon's own damage; Req: the stat it asks for instead;
--   ReqMul: x the stat requirement.
---------------------------------------------------------------------------

local INFUSIONS = {
	{Key = "Heavy",   Name = Tx"Heavy",   Spec = 1, M = 2,  A = false, X = false, Req = "Might"},
	{Key = "Sharp",   Name = Tx"Sharp",   Spec = 2, M = -1, A = 2,     X = false, Req = "Accuracy"},
	{Key = "Arcane",  Name = Tx"Arcane",  Spec = 3, M = -1, A = -1,    X = "C",   Req = "Any"},
	{Key = "Raw",     Name = Tx"Raw",     Spec = 4, M = -2, A = -2,    X = -2,    Base = 1.25, ReqMul = 2 / 3},
	{Key = "Refined", Name = Tx"Refined", Spec = 0, M = 1,  A = 1,     Base = 0.85},
}
MF.WeaponInfusions = INFUSIONS
R.InfuseGemShare  = 0.5    -- the gem must be worth at least this share of the weapon's price
R.InfuseGoldShare = 0.25   -- gold at a shop, x the weapon's price (taking one out: the same)
R.InfuseRepairMastery = 3  -- field work: Repair at Master or better

local function shift(g, d)
	if not g or d == false then return nil end
	if d == nil then return g end
	if type(d) == "string" then
		return (g and ORDER:find(g, 1, true) >= ORDER:find(d, 1, true)) and g or d
	end
	local i = ORDER:find(g, 1, true) + d
	if i < 1 then return nil end
	return ORDER:sub(min(i, #ORDER), min(i, #ORDER))
end

-- the grades of a weapon at level L with infusion inf: Might, Accuracy, magic
local function grades(i, L, inf)
	local f = FAMILY[i.Fam]
	local gm, ga, gx = gradeAt(f[1], L, i.Unique), gradeAt(f[2], L, i.Unique), gradeAt(f.Magic, L, i.Unique)
	local x = INFUSIONS[inf or 0]
	if x then
		gm, ga = shift(gm, x.M), shift(ga, x.A)
		if type(x.X) == "string" then gx = shift(gx, x.X) or x.X else gx = shift(gx, x.X) end
	end
	return gm, ga, gx
end

-- the stat a weapon asks for and how much
local function requirement(i, inf)
	local x = INFUSIONS[inf or 0]
	local stat, req = i.ReqStat, i.Req
	if x then
		stat = x.Req or stat
		if x.ReqMul then req = floor(req * x.ReqMul + 0.5) end
	end
	return stat, req
end

---------------------------------------------------------------------------
-- requirements and damage
---------------------------------------------------------------------------

-- "Any" (staves): the best of base Might, Intellect and Personality (01.12.26)
-- (03.12.26) the stats a requirement is checked against: the base stats with the items' additions
-- (other parts of a set, rings, a fused set's bonus), without temporary buffs and without the
-- weapon's own additions (a sword's Might can't lift itself over its own requirement). Taken
-- from the game's GetBase* four times a second (ReqTick below) and kept here: the requirement is
-- asked from inside the game's stat sums, where asking them again would go round in circles.
local ReqStats = {}
local function rawStat(pl, stat)
	if stat == "Any" then return max(pl.MightBase, pl.IntellectBase, pl.PersonalityBase) end
	return stat == "Accuracy" and pl.AccuracyBase or pl.MightBase
end
local function baseStat(pl, stat)
	local c = ReqStats[pl["?ptr"]]
	if not c then return rawStat(pl, stat) end
	if stat == "Any" then return max(c.Might, c.Intellect, c.Personality) end
	return stat == "Accuracy" and c.Accuracy or c.Might
end

-- true if pl meets the weapon's requirements (base stat, the skill's own points); inf: the
-- weapon's infusion (changes the stat and its amount)
local function meets(pl, n, inf)
	local i = info(n)
	if not i then return true end
	local stat, req = requirement(i, inf)
	if baseStat(pl, stat) < req then return false end
	if i.ReqSkill then
		local S = SplitSkill(pl.Skills[i.ReqSkill])
		if (S or 0) < i.ReqPoints then return false end
	end
	return true
end
MF.WeaponMeetsReq = meets

local function effect(v) return max(0, Game.GetStatisticEffect(v)) end

-- a weapon's damage multiplier for pl (03.12.26, the 01.12.26 formula again):
--   (1 + 10% a level) x (1 + grade x the stat's effect / R.StatDivisor for each graded stat) x the infusion's
--   base, halved below the requirements
-- Returns mult, flat (flat always 0: kept for the callers of the 02.12.26 flat version)
local function damageParts(pl, it)
	if not it or it.Number <= 0 then return 1, 0 end
	local i = info(it.Number)
	if not i then return 1, 0 end
	local L, inf = levelOf(it), infusionOf(it)
	local gm, ga, gx = grades(i, L, inf)
	local s = 1
	local dv = R.StatDivisor
	if gm then s = s + R.Grade[gm] * effect(pl:GetMight()) / dv end
	if ga then s = s + R.Grade[ga] * effect(pl:GetAccuracy()) / dv end
	if gx then s = s + R.Grade[gx] * max(effect(pl:GetIntellect()), effect(pl:GetPersonality())) / dv end
	local m = (1 + R.PerLevel * L) * s * (INFUSIONS[inf] and INFUSIONS[inf].Base or 1)
	if not meets(pl, it.Number, inf) then m = m * R.UnmetDamage end
	return m, 0
end
MF.WeaponDamageParts = damageParts
MF.WeaponDamageMult = function(pl, it) return (damageParts(pl, it)) end

-- what a roll of v comes to (combat and display)
local function applyParts(pl, it, v)
	local m = damageParts(pl, it)
	return max(0, floor(v * m + 0.5))
end
MF.WeaponDamageApply = applyParts

-- the weapon roll of each hand and of the bow. (03.12.26) Core's ModifyItemDamage hooks (0x48C810,
-- 0x48C92A, 0x48CB80) never run in Merge: ItemsModifiers.lua rewrites those very instructions (the
-- creature-slaying bonuses) after Core has hooked them, so the scaling only ever reached the
-- character screen. Hooked here instead, a few instructions earlier, where the roll is the dice
-- (one register) + the item's bonus (eax), added by the next instruction:
--   0x48C806  main hand  (dice in esi, player edi, monster [esp+28h])
--   0x48C920  extra hand (dice in ebx, player edi)
--   0x48CB77  bow        (dice in esi, player ebx)
MF.WeaponRollHooks = {Main = 0, Extra = 0, Bow = 0}
local function rollHook(addr, reg, plReg, hand)
	mem.autohook(addr, function(d)
		local base = Party.PlayersArray["?ptr"]
		local i = (d[plReg] - base):div(Party.PlayersArray[0]["?size"])
		local pl = Party.PlayersArray[i]
		if not pl then return end
		local slot = hand == "Main" and pl.ItemMainHand or hand == "Extra" and pl.ItemExtraHand or pl.ItemBow
		if slot <= 0 then return end
		local total = d[reg] + d.eax
		d[reg] = applyParts(pl, pl.Items[slot], total) - d.eax
		MF.WeaponRollHooks[hand] = MF.WeaponRollHooks[hand] + 1
	end)
end
rollHook(0x48C806, "esi", "edi", "Main")
rollHook(0x48C920, "ebx", "edi", "Extra")
rollHook(0x48CB77, "esi", "ebx", "Bow")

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
	if not meets(pl, it.Number, infusionOf(it)) then return -Game.ItemsTxt[it.Number].Mod2 end
	local i = info(it.Number)
	return levelOf(it) * (i.Unique and R.AttackPerLevelUnique or R.AttackPerLevel)
end
MF.WeaponAttackChange = attackChange

-- (02.12.26) Arcane focus (R.ArcaneSchools): staves keep their own focus (ExtraArtifacts.lua)
local ARCANE = 3   -- INFUSIONS[3]
local SCHOOL_STAT = {Fire = 34, Air = 35, Water = 36, Earth = 37, Spirit = 38, Mind = 39, Body = 40,
	Light = 41, Dark = 42}
local SCHOOL_TEXT = {Fire = Tx"Fire", Air = Tx"Air", Water = Tx"Water", Earth = Tx"Earth",
	Spirit = Tx"Spirit", Mind = Tx"Mind", Body = Tx"Body", Light = Tx"Light", Dark = Tx"Dark"}
local HeightCache = {}
local function pictureHeight(n)
	local h = HeightCache[n]
	if h == nil then
		h = false
		local ok, idx = pcall(function() return Game.IconsLod:LoadBitmap(Game.ItemsTxt[n].Picture) end)
		if ok and idx and idx >= 0 then
			local b = Game.IconsLod.Bitmaps[idx]
			if b and b.Height > 0 then h = b.Height end
		end
		HeightCache[n] = h
	end
	return h or R.ArcaneStaffHeight / 2
end
local SchoolsOfSkill
local function arcaneSchools(n)
	if not SchoolsOfSkill then
		SchoolsOfSkill = {}
		for name, list in pairs(R.ArcaneSchools) do
			if SK[name] then SchoolsOfSkill[SK[name]] = list end
		end
	end
	return SchoolsOfSkill[Game.ItemsTxt[n].Skill]
end
-- the focus an Arcane weapon (item number n) gives pl: value, its schools (nil: none)
local function arcaneFocus(pl, n)
	local txt = Game.ItemsTxt[n]
	local schools = arcaneSchools(n)
	if not schools or txt.Skill == SK.Staff or not meets(pl, n, ARCANE) then return 0, schools end
	local s, m = SplitSkill(pl:GetSkill(txt.Skill))
	if m < 1 or s < 1 then return 0, schools end
	local base = min(txt.Mod2, s, R.ArcaneCap[min(m, 4)]) + txt.Mod1DiceCount * txt.Mod1DiceSides / (5 - min(m, 4))
	local share = R.ArcaneShare * min(1, pictureHeight(n) / R.ArcaneStaffHeight)
	return floor(base * share + 0.5), schools
end
MF.WeaponArcaneFocus = arcaneFocus

local function addFocus(t, pl, it)
	if not it or it.Broken or infusionOf(it) ~= ARCANE then return end
	local v, schools = arcaneFocus(pl, it.Number)
	if v <= 0 or not schools then return end
	for _, s in ipairs(schools) do
		if SCHOOL_STAT[s] == t.Stat then t:SetArtifactBonus(v) return end
	end
end

function events.CalcStatBonusByItems(t)
	local pl = t.Player
	if not pl then return end
	if t.Stat >= 34 and t.Stat <= 42 then
		for _, slot in ipairs({pl.ItemMainHand, pl.ItemExtraHand}) do addFocus(t, pl, handWeapon(pl, slot)) end
		local b = pl.ItemBow
		if b > 0 and info(pl.Items[b].Number) then addFocus(t, pl, pl.Items[b]) end
		return
	end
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
			return info(n) ~= nil and not meets(pl, n, infusionOf(pl.Items[slot]))
		end
		return false
	end
	for _, slot in ipairs({pl.ItemMainHand, pl.ItemExtraHand}) do
		local it = handWeapon(pl, slot)
		if it and not meets(pl, it.Number, infusionOf(it)) then return true end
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
			local lo, hi = txt.Mod1DiceCount + txt.Mod2, txt.Mod1DiceCount * txt.Mod1DiceSides + txt.Mod2
			minD = minD + applyParts(pl, it, lo) - lo
			maxD = maxD + applyParts(pl, it, hi) - hi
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
	local L, inf = levelOfCharges(charges)
	local stat, need = requirement(i, inf)
	local req = string.format("%s %d", STAT_TEXT[stat], need)
	if pl and baseStat(pl, stat) < need then req = RED .. req .. WHITE end
	if i.ReqSkill then
		local s = string.format("%s %d", SKILL_TEXT[i.ReqSkill] or "", i.ReqPoints)
		if pl and (SplitSkill(pl.Skills[i.ReqSkill]) or 0) < i.ReqPoints then s = RED .. s .. WHITE end
		req = req .. ", " .. s
	end
	local gm, ga, gx = grades(i, L, inf)
	local sc = {}
	if gm then sc[#sc + 1] = string.format("%s %s", STAT_TEXT.Might, gm) end
	if ga then sc[#sc + 1] = string.format("%s %s", STAT_TEXT.Accuracy, ga) end
	if gx then sc[#sc + 1] = string.format("%s %s", Tx"Intellect/Personality", gx) end
	local line2 = #sc > 0 and string.format(Tx"Scaling: %s", table.concat(sc, ", ")) or Tx"Scaling: none"
	local maxL = i.Unique and R.UniqueMax or R.RegularMax
	line2 = line2 .. string.format(Tx"\nReinforced: +%d/%d", L, maxL)
	if L > 0 then
		line2 = line2 .. string.format(Tx" (attack +%d)", L * (i.Unique and R.AttackPerLevelUnique or R.AttackPerLevel))
	end
	if INFUSIONS[inf] then line2 = line2 .. string.format(Tx"\nInfusion: %s", INFUSIONS[inf].Name) end
	-- (02.12.26) an Arcane weapon's focus for the current character
	if inf == ARCANE and pl then
		local v, schools = arcaneFocus(pl, n)
		if schools and Game.ItemsTxt[n].Skill ~= SK.Staff then
			local names = {}
			for _, s in ipairs(schools) do names[#names + 1] = SCHOOL_TEXT[s] or s end
			line2 = line2 .. string.format(Tx"\nArcane focus: +%d to %s", v, table.concat(names, ", "))
		end
	end
	-- (03.12.26) what the weapon's dice come to for the current character (level, infusion, stat
	-- grades, requirements): the game's own Damage line shows the bare dice
	if pl then
		local t = Game.ItemsTxt[n]
		local it = {Number = n, Charges = charges or 0}
		local lo, hi = t.Mod1DiceCount + t.Mod2, t.Mod1DiceCount * t.Mod1DiceSides + t.Mod2
		local m = damageParts(pl, it)
		local s = string.format(Tx"\nDamage for %s: %d-%d (x%.2f)", pl.Name, applyParts(pl, it, lo), applyParts(pl, it, hi), m)
		if not meets(pl, n, inf) then s = RED .. s .. WHITE end
		line2 = line2 .. s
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
-- (03.12.26) value: the work put into a weapon adds to its price, as an enchantment does, so a
-- shop pays back half of it with the weapon (the game's item value, GetValue 0x453CE7):
--   each level its smith's gold (R.GoldShare x price x level) and its ore (pieces x the ore's
--   price); an infusion its gem (R.InfuseGemShare x price) and its gold (R.InfuseGoldShare x
--   price). Counted whoever did the work. Broken or unidentified weapons: the plain price.
---------------------------------------------------------------------------

local OreValue
local function oreValue(grade)
	if not OreValue then
		OreValue = {}
		for n, g in pairs(MF.OreItems or {}) do
			local v = Game.ItemsTxt[n].Value
			if not OreValue[g] or v < OreValue[g] then OreValue[g] = v end
		end
	end
	return OreValue[grade] or 0
end

local function workValue(it)
	local i = info(it.Number)
	if not i then return 0 end
	local L, inf = decode(it.Charges)
	if not L then return 0 end
	local V = max(0, Game.ItemsTxt[it.Number].Value)
	local v = 0
	local need = i.Unique and R.Unique or R.Regular
	for k = 1, L do
		v = v + floor(V * R.GoldShare * k + 0.5)
		local n = need[k]
		if n then v = v + n[2] * oreValue(n[1]) end
	end
	if INFUSIONS[inf] then v = v + floor(V * (R.InfuseGemShare + R.InfuseGoldShare) + 0.5) end
	return v
end
MF.WeaponWorkValue = workValue

mem.hookfunction(0x453CE7, 1, 0, function(d, def, ptr)
	local v = def(ptr)
	local ok, extra = pcall(function()
		local it = structs.Item:new(ptr)
		if it.Broken or not it.Identified then return 0 end
		return workValue(it)
	end)
	return ok and v + extra or v
end)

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
	if not decode(it.Charges) and it.Charges ~= 0 then return nil, Tx"This weapon can't be reinforced.", nil, Tx"Can't be reinforced" end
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
	p.It.Charges = encode(p.Next, infusionOf(p.It))
	evt.PlaySound{146}   -- (02.12.26) the field repair's sound (was 12050)
	if MF.CheerFace then MF.CheerFace(pl) end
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
-- infusing (01.12.26): at a weapon shop through the apprentice (gold), in the field with Repair
-- at Master (no gold). The weapon: the one in hand, else the bow (Shift: the bow).
---------------------------------------------------------------------------

local function infuseTarget(pl)
	local it = target(pl)
	if it then return it end
	local slot = pl.ItemBow
	if slot > 0 and info(pl.Items[slot].Number) then return pl.Items[slot] end
	return nil
end

-- the cheapest gem of a colour worth at least minValue in pl's backpack: its item number
local function gemFor(pl, spec, minValue)
	local best, bestV
	for _, idx in pl.Inventory do
		if idx > 0 then
			local n = pl.Items[idx].Number
			if (MF.GemSpec or {})[n] == spec then
				local v = Game.ItemsTxt[n].Value
				if v >= minValue and (not bestV or v < bestV) then best, bestV = n, v end
			end
		end
	end
	return best
end

local GEM_COLOUR = {[1] = Tx"warm", [2] = Tx"blue", [3] = Tx"purple", [4] = Tx"green", [0] = Tx"diamond"}

-- what infusion k of the weapon pl holds takes. shop: gold. gemN: a gem already chosen (the
-- field), else the cheapest fitting one from the backpack. Returns a plan or nil, the reason.
local function infusePlan(pl, k, shop, gemN)
	local x = INFUSIONS[k]
	local it = infuseTarget(pl)
	if not it then return nil, Tx"Hold the weapon to infuse." end
	local i = info(it.Number)
	local txt = Game.ItemsTxt[it.Number]
	if not it.Identified then return nil, Tx"The weapon must be identified first." end
	if it.Broken then return nil, Tx"The weapon is broken." end
	if i.Unique then return nil, Tx"Famous weapons keep their own nature: they can't be infused." end
	if i.Fam == "Crossbow" and x.Key ~= "Raw" then return nil, Tx"A crossbow takes only a Raw infusion." end
	if not decode(it.Charges) and it.Charges ~= 0 then return nil, Tx"This weapon can't be infused." end
	if infusionOf(it) == k then return nil, string.format(Tx"%s is %s already.", txt.Name, x.Name) end
	local minValue = math.ceil(txt.Value * R.InfuseGemShare)
	if gemN then
		if (MF.GemSpec or {})[gemN] ~= x.Spec then return nil, Tx"That gem doesn't fit this infusion." end
		if Game.ItemsTxt[gemN].Value < minValue then
			return nil, string.format(Tx"This weapon wants a gem worth at least %d gold.", minValue)
		end
	else
		gemN = gemFor(pl, x.Spec, minValue)
		if not gemN then
			return nil, string.format(Tx"%s needs a %s gem worth at least %d gold in %s's backpack.",
				x.Name, GEM_COLOUR[x.Spec], minValue, pl.Name)
		end
	end
	local gold = shop and max(1, floor(txt.Value * R.InfuseGoldShare + 0.5)) or 0
	return {It = it, Name = txt.Name, Inf = k, Gem = gemN, Gold = gold}
end
MF.WeaponInfusePlan = infusePlan

-- the apprentice's work (MMMWE_SmithApprentice.lua): infusion k with a gem from the backpack
function MF.WeaponInfuse(pl, k)
	local p, why = infusePlan(pl, k, true)
	if not p then return fail(why) end
	if Party.Gold < p.Gold then return fail(string.format(Tx"The infusion costs %d gold.", p.Gold)) end
	if not takeFromBackpack(pl, {[p.Gem] = true}, 1) then return fail(Tx"The gem is gone.") end
	Party.Gold = Party.Gold - p.Gold
	p.It.Charges = encode(levelOf(p.It), k)
	evt.PlaySound{12050}
	if MF.CheerFace then MF.CheerFace(pl) end   -- (02.12.26)
	Game.ShowStatusText(string.format(Tx"%s is infused: %s (%s, %d gold).", p.Name, INFUSIONS[k].Name,
		Game.ItemsTxt[p.Gem].Name, p.Gold))
	return true
end

-- taking an infusion out: the gold, the gem is lost
function MF.WeaponUninfuseCost(pl)
	local it = infuseTarget(pl)
	if not it or infusionOf(it) == 0 then return nil end
	return max(1, floor(Game.ItemsTxt[it.Number].Value * R.InfuseGoldShare + 0.5)), it
end

function MF.WeaponUninfuse(pl)
	local gold, it = MF.WeaponUninfuseCost(pl)
	if not gold then return fail(Tx"The weapon in hand has no infusion.") end
	if Party.Gold < gold then return fail(string.format(Tx"Taking the infusion out costs %d gold.", gold)) end
	Party.Gold = Party.Gold - gold
	it.Charges = encode(levelOf(it), 0)
	evt.PlaySound{12050}
	Game.ShowStatusText(string.format(Tx"%s is a standard weapon again.", Game.ItemsTxt[it.Number].Name))
	return true
end

-- a gem used on a character holding a weapon (no blaster): field infusion with Repair at Master
-- (MMMWE_Blasters.lua's useGem). Returns nil to leave the gem to the blasters' message.
function MF.WeaponGemUse(pl, item, repairSkill)
	local spec = (MF.GemSpec or {})[item.Number]
	if spec == nil or not infuseTarget(pl) then return nil end
	local k
	for j, x in ipairs(INFUSIONS) do if x.Spec == spec then k = j end end
	if not k then return nil end
	local RS, RM = repairSkill(pl)
	if (RM or 0) < R.InfuseRepairMastery then
		return fail(Tx"Infusing a weapon in the field needs Repair at Master; a weapon shop's apprentice does it for gold.")
	end
	local p, why = infusePlan(pl, k, false, item.Number)
	if not p then return fail(why) end
	p.It.Charges = encode(levelOf(p.It), k)
	evt.PlaySound{12050}
	if MF.CheerFace then MF.CheerFace(pl) end   -- (02.12.26)
	Game.ShowStatusText(string.format(Tx"%s infuses %s: %s.", pl.Name, p.Name, INFUSIONS[k].Name))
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
	-- (01.12.26) the smith's own menu only, not while someone in the shop talks (the apprentice)
	local okN, npc = pcall(GetCurrentNPC)
	if okN and npc then return nil end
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
-- (03.12.26) ReqStats: the requirement stats, four times a second
local REQ_FIELDS = {
	Might = {"GetBaseMight", "MightBase", const.Stats.Might},
	Intellect = {"GetBaseIntellect", "IntellectBase", const.Stats.Intellect},
	Personality = {"GetBasePersonality", "PersonalityBase", const.Stats.Personality},
	Accuracy = {"GetBaseAccuracy", "AccuracyBase", const.Stats.Accuracy},
}
local function refreshReqStats()
	local new = {}
	for i = 0, Party.count - 1 do
		local pl = Party[i]
		local c = {}
		for k, f in pairs(REQ_FIELDS) do
			local ok, v = pcall(pl[f[1]], pl)
			c[k] = max(pl[f[2]], ok and tonumber(v) or pl[f[2]])
		end
		-- the wielded weapons' own additions are left out (counted only while the weapon gives them:
		-- its requirements met, the set not fused)
		local roster = Party.PlayersIndexes[i]
		for _, slot in ipairs{pl.ItemMainHand, pl.ItemExtraHand, pl.ItemBow} do
			if slot > 0 then
				local it = pl.Items[slot]
				local own = MF.ArtifactStats and info(it.Number) and MF.ArtifactStats(it.Number)
				-- (03.12.26) only what the game counted in its last sum (not whether the requirement is
				-- met this moment: the two differ until the bonuses are counted again, and the
				-- difference made the requirement flicker)
				local counted = MF.StatsCounted and MF.StatsCounted[pl["?ptr"] .. ":" .. it.Number]
				if own and not it.Broken and counted
						and not (MF.ItemBonusSuppressed and MF.ItemBonusSuppressed(roster, it.Number)) then
					for k, f in pairs(REQ_FIELDS) do
						local v = own[f[3]]
						if v and v > 0 then c[k] = max(pl[f[2]], c[k] - v) end
					end
				end
			end
		end
		new[pl["?ptr"]] = c
	end
	ReqStats = new
end
MF.WeaponReqStats = function(pl) return ReqStats[pl["?ptr"]] end

local ReqStatsClock = 0
function events.Tick()
	if os.clock() - ReqStatsClock < 0.25 then return end
	ReqStatsClock = os.clock()
	local ok, err = pcall(refreshReqStats)
	if not ok and MF.LogWarning then MF.LogWarning("MMMWE weapon requirements: " .. tostring(err)) end
end

local ReqState, ReqClock = {}, 0
function events.Tick()
	if os.clock() - ReqClock < 0.25 then return end
	ReqClock = os.clock()
	if not Game.CountItemBonuses then return end
	for i, pl in Party do
		local key = ""
		for _, slot in ipairs({pl.ItemMainHand, pl.ItemExtraHand, pl.ItemBow}) do
			if slot > 0 then
				local n = pl.Items[slot].Number
				local inf = info(n)
				if inf and inf.Unique then key = key .. n .. (meets(pl, n) and "+" or "-") end   -- unique: no infusion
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
					i.ReqPoints, tostring(meets(pl, it.Number, infusionOf(it))), (damageParts(pl, it)))
			end
		end
	end
	return table.concat(out, "\n")
end

---------------------------------------------------------------------------
-- (02.12.26) MM8's own artifacts (items 500-537) have their stat bonuses in the game's code
-- (the item bonus function, 0x48E5C8 loop): below its requirements such a weapon's bonuses are
-- kept back there too, its drawbacks stay. The weapons kept back are listed for the code by
-- address; the bonus an item adds to the total (ebp, or the artifact maximum at [esp+0x14]) is
-- taken back when it went up.
---------------------------------------------------------------------------
do
	local MAXW = 16
	local buf = mem.StaticAlloc(4 * (MAXW + 5))   -- count, flag, saved ebp, [esp+14], [esp+10], list
	local COUNT, FLAG, SEBP, S14, S10, LIST = buf, buf + 4, buf + 8, buf + 12, buf + 16, buf + 20
	mem.u4[COUNT] = 0
	mem.u4[FLAG] = 0
	local ok, err = pcall(function()
		-- before the artifact switch: the item (ptr at [esp+0x1C]) kept back? remember the totals
		mem.asmhook(0x48E659, ([[
			push ecx
			push edx
			mov dword [%d], 0
			mov eax, [esp+0x24]
			mov ecx, %d
			mov edx, [%d]
		@loop:
			test edx, edx
			jz @done
			cmp eax, [ecx]
			je @found
			add ecx, 4
			dec edx
			jmp @loop
		@found:
			mov dword [%d], 1
			mov [%d], ebp
			mov edx, [esp+0x1C]
			mov [%d], edx
			mov edx, [esp+0x18]
			mov [%d], edx
		@done:
			pop edx
			pop ecx
		]]):format(FLAG, LIST, COUNT, FLAG, SEBP, S14, S10))
		-- after it (every slot passes here): take back what went up
		mem.asmhook(0x48EC2D, ([[
			cmp dword [%d], 0
			je @skip
			mov dword [%d], 0
			cmp ebp, [%d]
			jle @keepebp
			mov ebp, [%d]
		@keepebp:
			push eax
			mov eax, [%d]
			cmp [esp+0x18], eax
			jle @keep14
			mov [esp+0x18], eax
		@keep14:
			mov eax, [%d]
			cmp [esp+0x14], eax
			jle @keep10
			mov [esp+0x14], eax
		@keep10:
			pop eax
		@skip:
		]]):format(FLAG, FLAG, SEBP, SEBP, S14, S10))
	end)
	if not ok then
		MF.LogWarning("MMMWE weapon requirements: native artifact hook: " .. tostring(err))
		MF.NativeReqDebug = function() return "hooks failed: " .. tostring(err) end
		return
	end

	local function native(n) return n >= 500 and n <= 537 end
	-- console check: MF.NativeReqDebug()
	function MF.NativeReqDebug()
		local s = {("hooks installed; %d weapon(s) kept back, flag %d"):format(mem.u4[COUNT], mem.u4[FLAG])}
		for i = 0, Party.count - 1 do
			local pl = Party[i]
			local mh = pl.ItemMainHand
			local n = mh > 0 and pl.Items[mh].Number or 0
			s[#s + 1] = ("%s: main hand %d, native %s, info %s, meets %s, ptr %d"):format(pl.Name, n,
				tostring(native(n)), tostring(info(n) ~= nil), tostring(n > 0 and meets(pl, n, infusionOf(pl.Items[mh]))),
				mh > 0 and pl.Items[mh]["?ptr"] or 0)
		end
		for i = 0, mem.u4[COUNT] - 1 do s[#s + 1] = ("listed %d"):format(mem.u4[LIST + 4 * i]) end
		return table.concat(s, "\n")
	end
	local Last, Clock = "", 0
	function events.Tick()
		if os.clock() - Clock < 0.25 then return end
		Clock = os.clock()
		local list, key = {}, {}
		for i = 0, Party.count - 1 do
			local pl = Party[i]
			for _, slot in ipairs{pl.ItemMainHand, pl.ItemExtraHand, pl.ItemBow} do
				if slot > 0 and #list < MAXW then
					local it = pl.Items[slot]
					if native(it.Number) and info(it.Number) and not meets(pl, it.Number, infusionOf(it)) then
						list[#list + 1] = it["?ptr"]
						key[#key + 1] = tostring(it["?ptr"])
					end
				end
			end
		end
		local k = table.concat(key, ",")
		if k == Last then return end
		Last = k
		for i, p in ipairs(list) do mem.u4[LIST + 4 * (i - 1)] = p end
		mem.u4[COUNT] = #list
	end
end

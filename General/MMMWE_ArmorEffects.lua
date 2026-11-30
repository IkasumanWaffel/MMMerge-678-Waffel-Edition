--[[
	MMMWE_ArmorEffects.lua — what makes Leather, Chain and Plate different besides Armor Class

	Pieces count with the slot weights of MMMWE_DamageKinds.lua (body armor 50%, helm and
	boots 15%, gauntlets and belt 10%), so a full set of one type counts 1, mixed sets a part.

	Leather — agile
	  Dodge: at Expert and up, +0.1% dodge chance per point of Leather skill for every
	         leather piece worn (+10% for a full set at skill 20). Needs the Dodging skill,
	         like all dodging (MF.DodgeChanceMods).
	  Speed: leather body armor at Master and up: attacks 5% faster (-5% attack delay).
	Chain — resilient
	  Shrug off: chance to ignore a monster's special effect (poison, disease, curse, sleep,
	         paralysis, stoning, item breaking, aging, stat / armor / resistance drains, ...)
	         = 0.5% x Chain skill x mastery x chain share of the set (40% at GM 20, full set).
	  Chain body armor at Grand Master keeps a -5% dodge penalty.
	Plate — bulwark
	  (01.12.26) Plate pieces hold against hard hits: their Hit Resistance x1.5 at Master and
	  x2 at Grand Master (it was a flat reduction of every physical hit: half the Plate skill
	  at Master, the full skill at Grand Master).
	  Plate body armor at Grand Master keeps +5% attack delay and a -10% dodge penalty.
	Blasters are left out of the recovery changes (their recovery is fixed by design).

	Wearing (13.11.26): helms, gauntlets and boots of Leather, Chain or Plate need that skill,
	like body armor (the Revamp's equip table of 06.11.26 asks only for level 1 of them; hats,
	crowns, sandals and cestus gauntlets are left as they are).
	(28.11.26) Belts of Leather, Chain or Plate need their skill too. The plainest leather pieces
	(FREE_PIECES: Leather Belt, Leather Gloves, Walking / Leather Boots of all three games) need
	no skill, so robe wearers can have them; they don't spoil the robe's Stone Skin bonus either
	(MF.RobeOnlyArmor, MMMWE_ExtraSkillsEffects.lua).

	Physical armor step (01.12.26, MF.ArmorStep; MMMWE_Main.lua calls it for every physical hit)
	  The hit after dodge, parry or block meets the worn armor:
	    share that gets through = K / (K + armor AC x g + other AC), K = 200
	    g = Hit Resistance / hit, between 0.25 (a hit far above the HR) and 1.5 (far below)
	  Armor AC = the AC of the pieces worn (body, helm, gauntlets, boots, belt, shield) plus what
	  the armor skills add to it (MF.ArmorSkillRules: 12.5% per rank + 2.5% / 5% per point).
	  Other AC = Speed, spells (Stone Skin...), rings and amulets, enchantments: a magic barrier
	  that hard hits don't break through, so it always counts in full.
	  Hit Resistance = durability (base, x1.25 Hardened, minus wear) of body armor + half of
	  helm, gauntlets, boots and belt, / 5; each piece's share grows by the same percentage its
	  armor skill adds to AC (x2.75 for a Grand Master at 25), plate's also by the bulwark above.
	  The Meditation factor that used to scale the hit here (a leftover of the old Energy
	  Shield, 0.2 without Meditation) is gone.

	Console: Merge.Functions.ArmorEffectsInfo(player), Merge.Functions.ArmorStepInfo(player, hit)
--]]

local MF = Merge.Functions
local Tx, Tn = Merge.Functions.Text, Merge.Functions.TextKey
local SK = const.Skills

---------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------

local A = {
	LeatherDodgePerSkill = 0.1,   -- % per skill point per leather piece, Expert and up
	LeatherRecovery      = -5,    -- % attack delay, leather body armor, Master and up
	ChainShrugPerSM      = 0.5,   -- % per skill x mastery, full chain set
	ChainGMDodge         = -5,    -- chain body armor at Grand Master
	PlateHR              = {[3] = 1.5, [4] = 2},   -- x Hit Resistance of plate pieces, by mastery
	PlateGMRecovery      = 5,     -- % attack delay, plate body armor at Grand Master
	PlateGMDodge         = -10,
}
MF.ArmorEffectSettings = A

local DEFAULT_WEIGHTS = {
	{"ItemArmor", 0.50}, {"ItemHelm", 0.15}, {"ItemBoots", 0.15},
	{"ItemGauntlets", 0.10}, {"ItemBelt", 0.10},
}

---------------------------------------------------------------------------

-- share (0..1) of the set made of armor skill `skill`, and the number of such pieces
local function share(pl, skill)
	local w, n = 0, 0
	for _, sw in ipairs(MF.ArmorSlotWeights or DEFAULT_WEIGHTS) do
		local slot = pl[sw[1]]
		if slot and slot > 0 then
			local it = pl.Items[slot]
			local sk = MF.ArmorPieceSkill and MF.ArmorPieceSkill(pl, it.Number) or Game.ItemsTxt[it.Number].Skill
			if it.Number > 0 and not it.Broken and sk == skill then
				w, n = w + sw[2], n + 1
			end
		end
	end
	return w, n
end

-- (30.11.26) for MMMWE_PartySpeed.lua: the share of the set made of that armor skill
MF.ArmorSetShare = share

local function bodySkill(pl)
	local slot = pl.ItemArmor
	if slot <= 0 or pl.Items[slot].Broken then return nil end
	local num = pl.Items[slot].Number
	return MF.ArmorPieceSkill and MF.ArmorPieceSkill(pl, num) or Game.ItemsTxt[num].Skill
end

-- dodge chance change from armor (% points)
function MF.ArmorDodgeMod(pl)
	local m = 0
	local S, M = SplitSkill(pl:GetSkill(SK.Leather))
	if M >= 2 then
		local _, n = share(pl, SK.Leather)
		m = m + A.LeatherDodgePerSkill * S * n
	end
	local body = bodySkill(pl)
	if body == SK.Chain and select(2, SplitSkill(pl:GetSkill(SK.Chain))) >= 4 then
		m = m + A.ChainGMDodge
	elseif body == SK.Plate and select(2, SplitSkill(pl:GetSkill(SK.Plate))) >= 4 then
		m = m + A.PlateGMDodge
	end
	return m
end

-- chance (%) to shrug off a monster's special effect
function MF.ChainShrugChance(pl)
	local S, M = SplitSkill(pl:GetSkill(SK.Chain))
	if S <= 0 or M <= 0 then return 0 end
	local w = share(pl, SK.Chain)
	return A.ChainShrugPerSM * S * M * w
end

function MF.ChainShrugsOff(pl)
	local c = MF.ChainShrugChance(pl)
	if c > 0 and math.random() * 100 < c then
		Game.ShowStatusText(string.format(Tx"%s's chain mail turns the blow aside", pl.Name))
		return true
	end
	return false
end

-- Hit Resistance multiplier of plate pieces (Master, Grand Master)
function MF.PlateHRMult(pl)
	local _, M = SplitSkill(pl.Skills[SK.Plate])
	return A.PlateHR[M] or 1
end

---------------------------------------------------------------------------
-- physical armor step (01.12.26)
---------------------------------------------------------------------------

local PA = {
	K       = 200,    -- AC that halves a hit
	GMin    = 0.25,   -- share of the armor's AC that holds against a hit far above its HR
	GMax    = 1.5,    -- ... against a hit far below it
	MinDen  = 100,    -- floor of K + AC (negative AC from corrosion and curses: at most x2)
}
MF.PhysArmorSettings = PA

local AC_SLOTS = {"ItemArmor", "ItemHelm", "ItemGauntlets", "ItemBoots", "ItemBelt", "ItemExtraHand"}
local HR_SLOTS = {{"ItemArmor", 1}, {"ItemHelm", 0.5}, {"ItemGauntlets", 0.5}, {"ItemBoots", 0.5}, {"ItemBelt", 0.5}}
local SHIELD_SKILL = SK.Shield

local function ruleOf(skill)
	for _, r in ipairs(MF.ArmorSkillRules or {}) do
		if r.skill == skill then return r end
	end
end

-- share of the items' AC an armor skill adds (the rules of MMMWE_Main.lua's skill AC handler)
function MF.ArmorSkillPct(pl, skill)
	local r = ruleOf(skill)
	if not r then return 0 end
	local S, M = SplitSkill(pl.Skills[skill])
	if M < r.minM then return 0 end
	local c = (r.highM and M >= r.highM) and r.highC or r.lowC
	return c * S + r.mC * M
end

-- AC of the worn armor (items + armor skills) and the rest of `total` (Speed, spells, rings...)
function MF.ArmorACSplit(pl, total)
	local items, rating = 0, {}
	for _, slotName in ipairs(AC_SLOTS) do
		local slot = pl[slotName]
		if slot > 0 and not pl.Items[slot].Broken then
			local txt = Game.ItemsTxt[pl.Items[slot].Number]
			local sk = txt.Skill
			if slotName ~= "ItemExtraHand" or sk == SHIELD_SKILL then
				local ac = MF.ItemArmorBase(txt) + txt.Mod2
				items = items + ac
				-- the skill handler rates shields by their armor, other pieces by Mod1 count + Mod2
				local r = sk == SHIELD_SKILL and ac or txt.Mod1DiceCount + txt.Mod2
				rating[sk] = (rating[sk] or 0) + r
			end
		end
	end
	local skillAC = 0
	for sk, r in pairs(rating) do
		if sk == SHIELD_SKILL or sk == SK.Leather or sk == SK.Chain or sk == SK.Plate then
			skillAC = skillAC + MF.ArmorSkillPct(pl, sk) * r
		end
	end
	local armor = items + skillAC
	total = total or pl:GetArmorClass()
	return armor, total - armor
end

-- Hit Resistance of the worn armor, with the armor skills and plate's bulwark
function MF.ArmorHR(pl)
	local plateMult = MF.PlateHRMult(pl)
	local hr = 0
	for _, e in ipairs(HR_SLOTS) do
		local slot = pl[e[1]]
		if slot > 0 and not pl.Items[slot].Broken then
			local it = pl.Items[slot]
			local d = MF.GetBaseDurability and MF.GetBaseDurability(it.Number) or 0
			if it.Hardened then d = math.max(d * 1.25, 10) end
			d = math.max(d - (MF.GetItemWear and MF.GetItemWear(it) or 0), 0)
			local sk = MF.ArmorPieceSkill and MF.ArmorPieceSkill(pl, it.Number) or Game.ItemsTxt[it.Number].Skill
			local m = 1
			if sk == SK.Leather or sk == SK.Chain or sk == SK.Plate then
				m = 1 + MF.ArmorSkillPct(pl, sk)
				if sk == SK.Plate then m = m * plateMult end
			end
			hr = hr + d * e[2] * m
		end
	end
	return hr / (MF.HR_DIVISOR or 5)
end

-- share of a physical hit that gets through the armor. hit: the damage after dodge, parry or
-- block (nil: a hit equal to the HR, for the stats screen); total: the character's whole AC.
-- Returns the share, the HR, g, armor AC and other AC.
function MF.ArmorStep(pl, hit, total)
	local armor, other = MF.ArmorACSplit(pl, total)
	local hr = MF.ArmorHR(pl)
	local g = 1
	if hit then
		g = hit > 0 and hr / hit or PA.GMax
		g = math.max(PA.GMin, math.min(PA.GMax, g))
	end
	local den = math.max(PA.K + armor * g + other, PA.MinDen)
	return PA.K / den, hr, g, armor, other
end

function MF.ArmorStepInfo(pl, hit)
	pl = pl or Party[math.max(Game.CurrentPlayer, 0)]
	local s, hr, g, armor, other = MF.ArmorStep(pl, hit)
	return string.format("through %.1f%%, HR %.0f, g %.2f, armor AC %.0f, other AC %.0f",
		s * 100, hr, g, armor, other)
end

-- attack recovery change from armor
function MF.ArmorRecoveryMod(pl)
	local body = bodySkill(pl)
	if body == SK.Leather and select(2, SplitSkill(pl:GetSkill(SK.Leather))) >= 3 then
		return A.LeatherRecovery
	elseif body == SK.Plate and select(2, SplitSkill(pl:GetSkill(SK.Plate))) >= 4 then
		return A.PlateGMRecovery
	end
	return 0
end

function MF.ArmorEffectsInfo(pl)
	pl = pl or Party[math.max(Game.CurrentPlayer, 0)]
	return string.format(Tx"dodge %+.1f%%, recovery %+d, shrug off %.1f%%, plate HR x%.1f",
		MF.ArmorDodgeMod(pl), MF.ArmorRecoveryMod(pl), MF.ChainShrugChance(pl), MF.PlateHRMult(pl))
end

---------------------------------------------------------------------------
-- hooks
---------------------------------------------------------------------------

-- Chain: monsters' special effects (the game's "bad things")
-- helms, gauntlets and boots of an armor skill need the skill (ItemsModifiers.lua: Req 1 =
-- the item itself)
local PIECE = {[const.ItemType.Helm - 1] = true, [const.ItemType.Gauntlets - 1] = true,
	[const.ItemType.Boots - 1] = true, [const.ItemType.Belt - 1] = true}
-- the lowest leather tier, worn by anyone (28.11.26)
local FREE_PIECES = {
	[117] = true, [902] = true, [1702] = true,   -- Leather Belt (MM7, MM6, MM8)
	[127] = true,                                -- Leather Gloves (MM7; MM6 and MM8 start with plate gauntlets)
	[132] = true, [917] = true, [1717] = true,   -- Walking Boots (MM7), Leather Boots (MM6, MM8)
}
MF.FreeArmorPieces = FREE_PIECES
local ARMOR_SKILL = {[SK.Leather] = true, [SK.Chain] = true, [SK.Plate] = true}

function events.ItemEquipRequirement(t)
	if t.Req ~= 1 or not t.Result or not t.Player or FREE_PIECES[t.ItemId] then return end
	local txt = Game.ItemsTxt[t.ItemId]
	if not (txt and PIECE[txt.EquipStat] and ARMOR_SKILL[txt.Skill]) then return end
	local lvl = SplitSkill(t.Player.Skills[txt.Skill])
	if (lvl or 0) <= 0 then t.Result = false end
end

function events.DoBadThingToPlayer(t)
	if t.Allow and t.Player and MF.ChainShrugsOff(t.Player) then
		t.Allow = false
	end
end

-- (01.12.26) Plate's flat reduction of physical hits is gone: plate pieces' Hit Resistance
-- grows instead (MF.PlateHRMult, MF.ArmorHR above).

-- Leather / Plate attack recovery: MF.ArmorRecoveryMod is added to the armor recovery
-- percentage in MMMWE_Main.lua (GetAttackDelay), so it is -5% / +5% of the attack delay

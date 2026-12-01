--[[
	MMMWE_Blasters.lua — blaster specs, power cells and upgrades (25.10.26)

	The gun is the source of firepower; the gunslinger's Blaster skill brings accuracy
	(the attack bonus of the mastery) and critical hits (MMMWE_Main.lua, CalcBlasterDamage).

	Specs (raised one tier at a time, at most 4 tiers each):
	  Emitter    (warm gems)   +60% damage per tier
	  Capacitor  (blue gems)   -5 recovery per tier
	  Disruptor  (purple gems) eradication strength per tier
	  Power cell (green gems)  +50% cell capacity per tier
	  Diamond: any spec (no key Emitter, Shift Capacitor, Ctrl Disruptor, Ctrl+Shift Power cell)
	Tier 4 specials: Overcharge (Emitter), Rapid cycling (Capacitor), Chain disruption
	(Disruptor), Self-recharge (Power cell).
	A Fine install (chance by Repair skill and Luck) counts half a tier more.
	Blaster mastery limits the upgrades of a gun: 2 / 4 / 6 / 8.

	Work: before each gem the work bar is filled to 100 with ore; the ore needed rises with
	the number of upgrades on the gun. Two pieces of the same ore smelt into one of the next
	grade (use ore on a character who isn't holding a blaster or wearing an energy shield
	that can take more work). (01.12.26) A character holding another weapon reinforces it
	instead (MMMWE_WeaponReinforce.lua); with Ctrl the ore is smelted.

	Energy shields (968, MMMWE_EnergyShield.lua) take upgrades the same way, on the same
	gems and ore, when the character holds no blaster: Nova (warm gems), Recharge rate
	(blue), Recharge delay (purple), Capacity (green). The board is kept in the same fields
	(MaxCharges: the shield's charge). The toolkit removes a shield's last upgrade (Ctrl) but
	moves boards between blasters only.
	Blaster Toolkit (962): moves the whole board between guns; with Ctrl it removes the
	last upgrade (the gem is lost).

	Item fields of a blaster:
	  Charges    = OFFSET + stack + STACK_SIZE * (work / 5)
	               stack: the installed upgrades in order, base 9, oldest first; each entry
	               1 + (spec - 1) + 4 * fine
	  MaxCharges = power cell, 0..200 (0.5% steps)
	Old blasters (Charges = tier * 1000 + progress) become Emitter T + Disruptor T.
	The toolkit keeps a board in its Charges in the same format.
--]]

local MF = Merge.Functions
local Tx, Tn = Merge.Functions.Text, Merge.Functions.TextKey
local u1, u2, u4, i4 = mem.u1, mem.u2, mem.u4, mem.i4
local floor, min, max, random = math.floor, math.min, math.max, math.random

local B = {
	EmitterPerTier   = 0.6,     -- x base damage per Emitter tier
	CapacitorPerTier = 5,       -- recovery per Capacitor tier
	DisruptorPerTier = 0.12,    -- eradication strength per Disruptor tier (MMMWE_Main.lua)
	CellPerTier      = 0.5,     -- x cell capacity per Power cell tier
	FineShare        = 0.5,     -- a Fine install counts this much of a tier more
	FineBase         = 5,       -- % chance of a Fine install
	FinePerRepair    = 1,       -- % per point of Repair skill
	FinePerLuck      = 2,       -- % per point of Luck bonus
	CritChancePerSkill = 0.5,   -- % crit chance per point of Blaster skill (as in MMMWE_Main.lua)
	CritDamagePerSkill = 4,     -- % crit damage per point of Blaster skill
	Shots            = {1000, 600},   -- shots of a full cell: pistol, rifle
	CellFull         = 200,     -- MaxCharges of a full cell (0.5% steps)
	LowWarn          = 20,      -- warn below 10%
	OverchargeBody   = 0.5,     -- Emitter 4: share of Body resistance counted on a crit
	RapidChance      = 0.15,    -- Capacitor 4: share of shots without recovery
	OverclockRecovery = 5,      -- recovery of an overclocked shot (Technicians' Overclock)
	ChainRadius      = 300,     -- Disruptor 4
	ChainShare       = 0.5,
	SelfRechargePerHour = 2,    -- Power cell 4: +1% (2 steps) per game hour
	Limit            = {2, 4, 6, 8},          -- upgrades by Blaster mastery
	GemValue         = {250, 750, 1250, 2000},-- gem value needed per tier
	WorkPerPiece     = {10, 15, 20},          -- ore of the lowest grade / one higher / more
	BashMin = 1, BashMax = 3,   -- an empty blaster bashes for 1d3
	BashRange        = 400,
	EmptyRecovery    = 100,
	FoundUpgrade1    = 0.20,    -- a newly found blaster: chance of a random upgrade
	FoundUpgrade2    = 0.05,    -- ... and of a second one
}
MF.BlasterSpecs = B

local SPECS = {Tx"Emitter", Tx"Capacitor", Tx"Disruptor", Tx"Power cell"}
local SPEC_SHORT = {"Emitter", "Capacitor", "Disruptor", "Cell"}
local SHIELD = 968
local SHIELD_SPECS = {Tx"Nova", Tx"Recharge rate", Tx"Recharge delay", Tx"Capacity"}
local SHIELD_SHORT = {"Nova", "Rate", "Delay", "Capacity"}
B.ShieldSpecNames, B.ShieldItem = SHIELD_SPECS, SHIELD
B.SpecNames = SPECS

local BLASTERS = {[866] = 1, [867] = 2, [1666] = 1, [1667] = 2,   -- 1 pistol, 2 rifle
	[2219] = 1}                                                      -- Padish's Sidearm (MMMWE_AncientArtifacts.lua)
-- shields: the Energy Shield and the Officer's Shield Module (MMMWE_AncientArtifacts.lua)
local SHIELDS = {[968] = true, [2218] = true}
-- boards built in and fixed (no upgrades, no toolkit): {spec, ...}
local FIXED = {
	[2219] = {1, 1, 1, 3, 3, 2, 2, 4},     -- Sidearm: Emitter 3, Disruptor 2, Capacitor 2, Power cell 1
	[2218] = {4, 4, 4, 2, 2},              -- Shield Module: Capacity 3, Recharge rate 2
}
MF.FixedBoards = FIXED
local TOOLKIT = 962
MF.IsBlasterItem = function(n) return BLASTERS[n] ~= nil end
MF.BlasterKind = function(n) return BLASTERS[n] end   -- 1 pistol, 2 rifle
MF.IsShieldItem = function(n) return SHIELDS[n] == true end

-- ore item -> grade (1 Iron .. 6 Stalt); same grade in both item sets
local ORE = {
	[686] = 1, [687] = 2, [688] = 3, [689] = 4, [690] = 5, [691] = 6,
	[1488] = 1, [1489] = 2, [1490] = 3, [1491] = 4, [1492] = 5, [1493] = 6,
}
local ORE_NAMES = {"Iron", "Siertal", "Phylt", "Kergar", "Erudine", "Stalt"}
local ORE_RM = {1, 1, 2, 2, 3, 4}       -- Repair mastery and skill to work an ore
local ORE_RS = {1, 3, 5, 7, 10, 15}
-- lowest ore grade by the number of upgrades already installed (0..7)
local ORE_MIN = {[0] = 1, 1, 3, 3, 4, 4, 5, 5}

-- gem item -> spec (1 Emitter, 2 Capacitor, 3 Disruptor, 4 Power cell, 0 Diamond)
local GEM = {
	-- MM8
	[177] = 1, [178] = 3, [179] = 1,   -- 30.10.26 by the icons: Zircon is yellow, Iolite violet
	[180] = 1, [181] = 3, [182] = 1, [183] = 4, [184] = 2, [185] = 1, [186] = 0,
	-- MM7
	[988] = 2, [989] = 1, [990] = 4, [991] = 2, [992] = 4, [993] = 1, [994] = 0, [995] = 3, [996] = 1, [997] = 0, [998] = 1,
	-- MM6
	[2056] = 0, [2057] = 2, [2058] = 1, [2059] = 1, [2060] = 3, [2061] = 4, [2062] = 3, [2063] = 1, [2064] = 4, [2065] = 2,
}
B.Gems, B.Ores = GEM, ORE
MF.GemSpec = GEM   -- (01.12.26) gem colours for weapon infusion (MMMWE_WeaponReinforce.lua)

---------------------------------------------------------------------------
-- state
---------------------------------------------------------------------------

local OFFSET = 10000000
local STACK_SIZE = 9 ^ 8          -- 43046721

-- decode a board from Charges. Old format (tier * 1000 + progress) is converted.
-- Returns {Stack = {{Spec, Fine}, ...}, Work, Old}
local function decodeBoard(ch)
	local st = {Stack = {}, Work = 0}
	if ch < OFFSET then
		-- old blaster: Emitter T + Disruptor T, work progress kept
		local tier = min(4, max(0, floor(ch / 1000)))
		for t = 1, tier do
			st.Stack[#st.Stack + 1] = {Spec = 1, Fine = false}
			st.Stack[#st.Stack + 1] = {Spec = 3, Fine = false}
		end
		st.Work = tier < 4 and min(100, ch % 1000) or 0
		st.Old = true
		return st
	end
	local rest = ch - OFFSET
	local v = rest % STACK_SIZE
	st.Work = min(100, floor(rest / STACK_SIZE) * 5)
	for i = 1, 8 do
		local code = v % 9
		v = floor(v / 9)
		if code == 0 then break end
		code = code - 1
		st.Stack[#st.Stack + 1] = {Spec = code % 4 + 1, Fine = code >= 4}
	end
	return st
end

local function encodeBoard(st)
	local v, mul = 0, 1
	for i, e in ipairs(st.Stack) do
		if i > 8 then break end
		v = v + (1 + (e.Spec - 1) + (e.Fine and 4 or 0)) * mul
		mul = mul * 9
	end
	return OFFSET + v + STACK_SIZE * floor(min(100, max(0, st.Work)) / 5)
end

-- tiers and effective levels (a Fine install counts FineShare more)
local function levels(st)
	local tiers, lv = {0, 0, 0, 0}, {0, 0, 0, 0}
	for _, e in ipairs(st.Stack) do
		tiers[e.Spec] = tiers[e.Spec] + 1
		lv[e.Spec] = lv[e.Spec] + 1 + (e.Fine and B.FineShare or 0)
	end
	st.Tiers, st.Levels, st.Count = tiers, lv, #st.Stack
	return st
end

-- random upgrades for a newly found blaster
local function randomUpgrades(st)
	local n = 0
	if random() < B.FoundUpgrade1 then n = 1 end
	if n == 1 and random() < B.FoundUpgrade2 / B.FoundUpgrade1 then n = 2 end
	for i = 1, n do
		st.Stack[#st.Stack + 1] = {Spec = random(1, 4), Fine = false}
	end
end

-- state of a blaster item (struct); converts old and new-found blasters in place
local function state(item)
	local ch = item.Charges
	local st
	if ch < OFFSET then
		st = decodeBoard(ch)
		if ch == 0 and FIXED[item.Number] then
			for _, sp in ipairs(FIXED[item.Number]) do st.Stack[#st.Stack + 1] = {Spec = sp, Fine = false} end
			item.MaxCharges = B.CellFull
		elseif ch == 0 then
			-- never touched: a found blaster with a random charge and maybe an upgrade
			-- (a found shield: fully charged)
			randomUpgrades(st)
			item.MaxCharges = SHIELDS[item.Number] and B.CellFull or random(40, B.CellFull)
		else
			item.MaxCharges = B.CellFull
		end
		item.Charges = encodeBoard(st)
	else
		st = decodeBoard(ch)
	end
	st.Cell = item.MaxCharges
	return levels(st)
end
MF.BlasterState = state

local function save(item, st)
	item.Charges = encodeBoard(st)
	if st.Cell then item.MaxCharges = max(0, min(B.CellFull, st.Cell)) end
end
MF.BlasterSave = save

-- read-only view from raw fields (item card)
local function view(ch, cell)
	local st = decodeBoard(ch)
	if st.Old then cell = B.CellFull end
	st.Cell = cell
	return levels(st)
end

local function blasterOf(pl)
	local slot = pl.ItemMainHand
	if slot <= 0 then return end
	local it = pl.Items[slot]
	if not BLASTERS[it.Number] then return end
	return it, slot
end
MF.BlasterOf = blasterOf

-- the energy shield worn (not broken)
local function shieldOf(pl)
	local slot = pl.ItemBelt
	if slot <= 0 then return end
	local it = pl.Items[slot]
	if not SHIELDS[it.Number] or it.Broken then return end
	return it, slot
end
MF.ShieldOf = shieldOf

-- what gems, ore and the toolkit work on: the blaster in the main hand, else the energy
-- shield worn. Returns the item, its spec names and its name.
local function upgradeTarget(pl)
	local gun = blasterOf(pl)
	if gun then return gun, SPECS, "blaster" end
	local sh = shieldOf(pl)
	if sh then return sh, SHIELD_SPECS, Tx"energy shield" end
end

---------------------------------------------------------------------------
-- pistols and rifles (07.11.26)
--   Two pistols, by Blaster mastery: Expert - the left pistol's shot does half damage, -10
--   Attack, recovery +15%; Master - no penalties; Grand Master - recovery -10%, +5% crit
--   chance, the left pistol uses its cell at half rate.
--   The rifle: every upgrade spec counts 1.5 times, +15 Attack, the two-handed crit damage
--   bonus (MMMWE_Main.lua, RifleCritMul) and, from Master, a piercing bolt: 25% (GM 40%)
--   chance that the nearest other monster close to the target takes half the hit.
---------------------------------------------------------------------------

B.Dual = {
	ExpertLeftDamage = 0.5, ExpertAttack = -10, ExpertRecovery = 1.15,
	GMRecovery = 0.9, GMCritChance = 5, GMLeftCellUse = 0.5,
}
B.Rifle = {
	SpecMul = 1.5, Attack = 15,
	Pierce = {[3] = 0.25, [4] = 0.40}, PierceShare = 0.5, PierceRadius = 300,
}

local function blasterMastery(pl)
	local _, m = SplitSkill(pl:GetSkill(const.Skills.Blaster))
	return m
end

-- how much an upgrade spec counts on this gun
local function specMul(num)
	return BLASTERS[num] == 2 and B.Rifle.SpecMul or 1
end

---------------------------------------------------------------------------
-- effects (used by MMMWE_Main.lua)
---------------------------------------------------------------------------

function MF.BlasterDamageMult(item)
	local st = state(item)
	return 1 + B.EmitterPerTier * st.Levels[1] * specMul(item.Number), st
end

function MF.BlasterBaseRange(item)
	local t = BLASTERS[item.Number]
	return select(t, 10, 15), select(t, 20, 30)
end

function MF.BlasterRecovery(item)
	local st = state(item)
	local base = select(BLASTERS[item.Number], 50, 35)
	return max(5, floor(base - B.CapacitorPerTier * st.Levels[2] * specMul(item.Number) + 0.5))
end

-- eradication: Disruptor level (Emitter 4 without Disruptor: crits at tier 1 strength),
-- and the share of Body resistance counted
function MF.BlasterEradication(item, crit)
	local st = state(item)
	local lv = st.Levels[3]
	local bodyMul = 1
	if st.Tiers[1] >= 4 and crit then
		bodyMul = B.OverchargeBody
		if lv <= 0 then lv = 1 end
	end
	return lv * B.DisruptorPerTier * specMul(item.Number), bodyMul, st
end

local function capacity(item, st)
	return B.Shots[BLASTERS[item.Number]] * (1 + B.CellPerTier * st.Levels[4] * specMul(item.Number))
end

---------------------------------------------------------------------------
-- item card
---------------------------------------------------------------------------

local function pips(st, spec)
	local s, done, fine = "", st.Tiers[spec], 0
	for _, e in ipairs(st.Stack) do
		if e.Spec == spec and e.Fine then fine = fine + 1 end
	end
	for i = 1, 4 do
		if i <= done then
			s = s .. (i <= fine and "+" or "#")
		else
			s = s .. "-"
		end
	end
	return "[" .. s .. "]"
end

-- (15.11.26) a Disruptor of this tier and more slays constructs (MF.BlasterSlays below)
local SLAY_DISRUPTOR = 2
local CONSTRUCT = 20

-- the "Charges" line of a blaster's card (a format string: % doubled)
function MF.BlasterCardText(ch, cell)
	local st = view(ch, cell)
	local pl = Party:GetCurrentPlayer()
	local lim = 0
	if pl then
		local _, BM = SplitSkill(pl:GetSkill(const.Skills.Blaster))
		lim = BM > 0 and B.Limit[min(4, BM)] or 0
	end
	return string.format(Tx"%s %s  %s %s\n%s %s  %s %s\nUpgrades: %d/%d   Work: %d%%%%\nCharge: %d%%%%",
		SPEC_SHORT[1], pips(st, 1), SPEC_SHORT[2], pips(st, 2),
		SPEC_SHORT[3], pips(st, 3), SPEC_SHORT[4], pips(st, 4),
		st.Count, lim, st.Work, floor(st.Cell / 2))
	.. (st.Tiers[3] >= SLAY_DISRUPTOR and Tx"\nDisruptor: double damage against constructs" or "")
end

-- (15.11.26) a Disruptor of tier SLAY_DISRUPTOR and more slays constructs: double damage
function MF.BlasterSlays(gun, mon)
	if not gun or not mon or Game.IsMonsterOfKind(mon.Id, CONSTRUCT) == 0 then return false end
	return view(gun.Charges, gun.MaxCharges).Tiers[3] >= SLAY_DISRUPTOR
end

function MF.BlasterCardDamageMult(ch, num)
	return 1 + B.EmitterPerTier * view(ch, 0).Levels[1] * (num and specMul(num) or 1)
end

-- the "Charges" line of an energy shield's card
function MF.ShieldCardText(ch, cell)
	local st = view(ch, cell)
	local pl = Party:GetCurrentPlayer()
	local lim = 0
	if pl then
		local _, BM = SplitSkill(pl:GetSkill(const.Skills.Blaster))
		lim = BM > 0 and B.Limit[min(4, BM)] or 0
	end
	local info = MF.ShieldCardInfo and MF.ShieldCardInfo(st) or ""
	return string.format(Tx"%s %s  %s %s\n%s %s  %s %s\nUpgrades: %d/%d   Work: %d%%%%\nCharge: %d%%%%%s",
		SHIELD_SHORT[4], pips(st, 4), SHIELD_SHORT[2], pips(st, 2),
		SHIELD_SHORT[3], pips(st, 3), SHIELD_SHORT[1], pips(st, 1),
		st.Count, lim, st.Work, floor(st.Cell / 2), info)
end

function MF.ToolkitCardText(ch)
	if ch <= 0 then return Tx"Board: empty" end
	local st = view(ch, 0)
	return string.format(Tx"Board: %s %d, %s %d, %s %d, %s %d   Work: %d%%%%",
		SPEC_SHORT[1], st.Tiers[1], SPEC_SHORT[2], st.Tiers[2],
		SPEC_SHORT[3], st.Tiers[3], SPEC_SHORT[4], st.Tiers[4], st.Work)
end

---------------------------------------------------------------------------
-- upgrades
---------------------------------------------------------------------------

local function fail(msg)
	Game.ShowStatusText(msg)
	evt.PlaySound{358}
	return 0
end

local function repairSkill(pl)
	local v = MF.TechRepairSkill and MF.TechRepairSkill(pl) or pl:GetSkill(const.Skills.Repair)
	return SplitSkill(v)
end

local function masteryLimit(pl)
	local _, BM = SplitSkill(pl:GetSkill(const.Skills.Blaster))
	return BM > 0 and B.Limit[min(4, BM)] or 0, BM
end

-- remove one item of the given numbers from a character's backpack (not equipped)
local function takeFromBackpack(pl, numbers)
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
	return true
end

-- smelt: the ore on the cursor and another piece of the same grade -> next grade
local function smelt(pl, item)
	local grade = ORE[item.Number]
	if grade >= 6 then return fail(Tx"Stalt can't be refined any further.") end
	local RS, RM = repairSkill(pl)
	local g = grade + 1
	if RM < ORE_RM[g] or RS < ORE_RS[g] then
		return fail(string.format(Tx"Smelting %s needs Repair %d (%s), %s has %d (%s).",
			ORE_NAMES[g], ORE_RS[g], select(ORE_RM[g], Tx"Novice", Tx"Expert", Tx"Master", Tx"Grand Master"),
			pl.Name, RS, RM > 0 and select(RM, Tx"Novice", Tx"Expert", Tx"Master", Tx"Grand Master") or Tx"none"))
	end
	local same = {}
	for n, gr in pairs(ORE) do if gr == grade then same[n] = true end end
	if not takeFromBackpack(pl, same) then
		return fail(string.format(Tx"Smelting needs a second piece of %s ore in %s's backpack.", ORE_NAMES[grade], pl.Name))
	end
	item.Number = item.Number + 1          -- the next ore of the same item set
	evt.PlaySound{12050}
	Game.ShowStatusText(string.format(Tx"%s smelts two pieces into %s ore.", pl.Name, ORE_NAMES[g]))
	return 0
end

-- (01.12.26) Repair skill check for working an ore grade (MMMWE_WeaponReinforce.lua too)
local function repairOk(pl, grade)
	local RS, RM = repairSkill(pl)
	if RM < ORE_RM[grade] or RS < ORE_RS[grade] then
		return false, string.format(Tx"Working %s ore needs Repair %d (%s).", ORE_NAMES[grade], ORE_RS[grade],
			select(ORE_RM[grade], Tx"Novice", Tx"Expert", Tx"Master", Tx"Grand Master"))
	end
	return true
end
MF.OreItems = ORE

local function useOre(pl, item)
	local grade = ORE[item.Number]
	if not grade then return end
	local gun, _, what = upgradeTarget(pl)
	if not gun then
		-- (01.12.26) a weapon in hand is reinforced (MMMWE_WeaponReinforce.lua); Ctrl smelts
		if MF.WeaponOreUse then
			local r = MF.WeaponOreUse(pl, item, function(n) return ORE[n] end, ORE_NAMES, repairOk)
			if r then return r end
		end
		return smelt(pl, item)
	end
	if FIXED[gun.Number] then return fail(Tx"Its board was sealed by the Heavenly Forge: it can't be upgraded.") end
	if gun.Broken then return fail(Tx"The blaster is broken.") end
	local st = state(gun)
	local lim, BM = masteryLimit(pl)
	-- a shield that can't take more work: the ore is smelted instead
	if SHIELDS[gun.Number] and (st.Count >= 8 or st.Count >= lim) then return smelt(pl, item) end
	if st.Count >= 8 then return fail(Tx"This blaster is fully upgraded.") end
	if st.Count >= lim then
		return fail(string.format(Tx"%s's Blaster mastery allows %d upgrades on a gun.", pl.Name, lim))
	end
	if st.Work >= 100 then return fail(Tx"The work is done. Install a gem to finish the upgrade.") end
	local need = ORE_MIN[st.Count]
	if grade < need then
		return fail(string.format(Tx"This upgrade needs %s ore or better.", ORE_NAMES[need]))
	end
	local RS, RM = repairSkill(pl)
	if RM < ORE_RM[grade] or RS < ORE_RS[grade] then
		return fail(string.format(Tx"Working %s ore needs Repair %d (%s).", ORE_NAMES[grade], ORE_RS[grade],
			select(ORE_RM[grade], Tx"Novice", Tx"Expert", Tx"Master", Tx"Grand Master")))
	end
	local gain = B.WorkPerPiece[min(3, grade - need + 1)]
	st.Work = min(100, st.Work + gain)
	save(gun, st)
	evt.PlaySound{12050}
	Game.ShowStatusText(string.format(Tx"Work on the %s: %d%%", what, st.Work))
	return 2
end

local function specFromKeys()
	local shift, ctrl = Keys.IsPressed(const.Keys.SHIFT), Keys.IsPressed(const.Keys.CTRL)
	if shift and ctrl then return 4 elseif ctrl then return 3 elseif shift then return 2 end
	return 1
end

local function useGem(pl, item)
	local spec = GEM[item.Number]
	if not spec then return end
	local gun, SPECS, what = upgradeTarget(pl)
	if gun and FIXED[gun.Number] then return fail(Tx"Its board was sealed by the Heavenly Forge: it can't be upgraded.") end
	if not gun then
		-- (01.12.26) a weapon in hand is infused (MMMWE_WeaponReinforce.lua, Repair at Master)
		if MF.WeaponGemUse then
			local r = MF.WeaponGemUse(pl, item, repairSkill)
			if r then return r end
		end
		return fail(Tx"Hold a blaster in the main hand or wear an energy shield to install a gem.")
	end
	if gun.Broken then return fail(Tx"The blaster is broken.") end
	if spec == 0 then spec = specFromKeys() end
	local st = state(gun)
	local lim = masteryLimit(pl)
	if st.Count >= 8 then return fail(string.format(Tx"This %s is fully upgraded.", what)) end
	if st.Count >= lim then
		return fail(string.format(Tx"%s's Blaster mastery allows %d upgrades on a %s.", pl.Name, lim,
			SHIELDS[gun.Number] and "shield" or "gun"))
	end
	local tier = st.Tiers[spec] + 1
	if tier > 4 then return fail(string.format(Tx"%s is already at tier 4.", SPECS[spec])) end
	if st.Work < 100 then
		return fail(string.format(Tx"Work on the %s first: %d/100 (use ore).", what, st.Work))
	end
	local value = Game.ItemsTxt[item.Number].Value
	if value < B.GemValue[tier] then
		return fail(string.format(Tx"%s tier %d needs a gem worth %d or more.", SPECS[spec], tier, B.GemValue[tier]))
	end
	local RS, RM = repairSkill(pl)
	if RM < tier then
		return fail(string.format(Tx"%s tier %d needs Repair at %s.", SPECS[spec], tier,
			select(tier, Tx"Novice", Tx"Expert", Tx"Master", Tx"Grand Master")))
	end
	local luck = Game.GetStatisticEffect(pl:GetLuck())
	local fineChance = B.FineBase + B.FinePerRepair * RS + B.FinePerLuck * luck
	local fine = random() * 100 < fineChance
	st.Stack[#st.Stack + 1] = {Spec = spec, Fine = fine}
	st.Work = 0
	save(gun, st)
	evt.PlaySound{12050}
	Game.ShowStatusText(string.format(Tx"%s tier %d installed%s", SPECS[spec], tier, fine and Tx" - Fine work!" or "."))
	return 2
end

-- Blaster Toolkit: move the board between guns; Ctrl removes the last upgrade
local function useToolkit(pl, kit)
	local slot = pl.ItemMainHand
	if slot > 0 and (pl.Items[slot].Number == 1666 or pl.Items[slot].Number == 1667) then
		-- MM6 blasters to MM7 ones (as before)
		evt.PlaySound{12070}
		pl.Items[slot].Number = pl.Items[slot].Number - 800
		return 0
	end
	local gun, SPECS = upgradeTarget(pl)
	if not gun then return fail(Tx"Hold a blaster in the main hand (or wear an energy shield) to use the toolkit.") end
	if FIXED[gun.Number] then return fail(Tx"Its board was sealed by the Heavenly Forge: the toolkit can't open it.") end
	local st = state(gun)
	if Keys.IsPressed(const.Keys.CTRL) then
		local last = st.Stack[#st.Stack]
		if not last then return fail(Tx"There is no upgrade to remove.") end
		local tier = st.Tiers[last.Spec]
		local _, RM = repairSkill(pl)
		if RM < tier then
			return fail(string.format(Tx"Removing %s tier %d needs Repair at %s.", SPECS[last.Spec], tier,
				select(tier, Tx"Novice", Tx"Expert", Tx"Master", Tx"Grand Master")))
		end
		st.Stack[#st.Stack] = nil
		st.Work = 0
		save(gun, st)
		evt.PlaySound{17020}
		Game.ShowStatusText(string.format(Tx"%s tier %d removed. The gem is lost.", SPECS[last.Spec], tier))
		return 0
	end
	if SHIELDS[gun.Number] then
		return fail(Tx"The toolkit moves boards between blasters only (Ctrl: remove the shield's last upgrade).")
	end
	if #st.Stack > 0 or st.Work > 0 then
		if kit.Charges > 0 then return fail(Tx"The toolkit already holds a board.") end
		kit.Charges = encodeBoard(st)
		st.Stack, st.Work = {}, 0
		save(gun, st)
		evt.PlaySound{17020}
		Game.ShowStatusText(Tx"The upgrades are dismounted into the toolkit.")
		return 0
	end
	if kit.Charges > 0 then
		local board = decodeBoard(kit.Charges)
		st.Stack, st.Work = board.Stack, board.Work
		save(gun, st)
		kit.Charges = 0
		evt.PlaySound{12070}
		Game.ShowStatusText(Tx"The upgrades are mounted onto the blaster.")
		return 0
	end
	return fail(Tx"Neither the blaster nor the toolkit holds any upgrades.")
end

for id in pairs(ORE) do evt.UseItemEffects[id] = useOre end
for id in pairs(GEM) do evt.UseItemEffects[id] = useGem end
evt.UseItemEffects[TOOLKIT] = useToolkit

---------------------------------------------------------------------------
-- item descriptions: what an ore or gem does for blasters, while the selected
-- character has the Blaster skill
---------------------------------------------------------------------------

local function gemNote(id)
	local spec = GEM[id]
	local value = Game.ItemsTxt[id].Value
	local top = 0
	for t = 1, 4 do if value >= B.GemValue[t] then top = t end end
	if spec == 0 then
		return string.format(Tx"\n\nBlaster or shield upgrade: any spec up to tier %d (no key Emitter / Nova, Shift Capacitor / Recharge rate, Ctrl Disruptor / Recharge delay, Ctrl+Shift Power cell / Capacity).", top)
	end
	if top == 0 then return "" end
	return string.format(Tx"\n\nUpgrade up to tier %d: %s on a blaster, %s on an energy shield.", top, SPECS[spec], SHIELD_SPECS[spec])
end

local function oreNote(id)
	local g = ORE[id]
	local s = string.format(Tx"\n\nBlaster and shield upgrade work (needs Repair %d, %s).", ORE_RS[g],
		select(ORE_RM[g], Tx"Novice", Tx"Expert", Tx"Master", Tx"Grand Master"))
	if g < 6 then s = s .. string.format(Tx" Two pieces can be smelted into %s ore.", ORE_NAMES[g + 1]) end
	return s
end

local BaseNotes, NoteShown
local function setNotes(show)
	if show == NoteShown then return end
	if not BaseNotes then
		BaseNotes = {}
		for id in pairs(ORE) do
			local ok, txt = pcall(function() return Game.ItemsTxt[id].Notes end)
			if ok and txt then BaseNotes[id] = {txt, oreNote(id)} end
		end
		for id in pairs(GEM) do
			local ok, txt = pcall(function() return Game.ItemsTxt[id].Notes end)
			if ok and txt then BaseNotes[id] = {txt, gemNote(id)} end
		end
	end
	for id, t in pairs(BaseNotes) do
		Game.ItemsTxt[id].Notes = show and (t[1] .. t[2]) or t[1]
	end
	NoteShown = show
end

---------------------------------------------------------------------------
-- shots: power cell, empty blaster, rapid cycling
---------------------------------------------------------------------------

local Pending = {}
local CellFrac = {}   -- while no game is loaded
B.Forced = nil       -- damage forced on the next hit (bash, chain); read by MMMWE_Main.lua
B.ForcedKind = nil   -- its damage kind (nil: the hit's own, physical for a bash)

local function monsterDistance(m, x, y, z)
	local dx, dy, dz = m.X - x, m.Y - y, m.Z - z
	return math.sqrt(dx * dx + dy * dy + dz * dz)
end

local function bashTarget(targetRef)
	local mi
	if targetRef and targetRef % 8 == 3 then mi = floor(targetRef / 8) end
	local function valid(i)
		local m = i and Map.Monsters[i]
		return m and m.HP > 0 and m.AIState ~= const.AIState.Removed
			and monsterDistance(m, Party.X, Party.Y, Party.Z) <= B.BashRange + (m.BodyRadius or 0)
	end
	if valid(mi) then return mi end
	local best, bd
	for i = 0, Map.Monsters.count - 1 do
		local m = Map.Monsters[i]
		if m.HP > 0 and m.Hostile then
			local d = monsterDistance(m, Party.X, Party.Y, Party.Z)
			if d <= B.BashRange + (m.BodyRadius or 0) and (not bd or d < bd) then best, bd = i, d end
		end
	end
	return best
end

local BLASTER_SPELL = 135

-- one shot's share of a gun's cell, in 0.5% steps; the fraction is kept per gun (by the
-- character and the item slot) and adds up, so every shot drains exactly its share
local function drainCell(pl, gun, st, itemSlot, use, which)
	-- a Legendary blaster's shots use less (MMMWE_LegendaryPassives.lua)
	if MF.BlasterCellUseMul then use = use * MF.BlasterCellUseMul(pl) end
	local key = pl:GetIndex() * 1000 + itemSlot
	local fracs = vars and vars.BlasterCellFrac
	if vars and not fracs then fracs = {} vars.BlasterCellFrac = fracs end
	fracs = fracs or CellFrac
	local acc = (fracs[key] or 0) + use
	local steps = floor(acc)
	fracs[key] = acc - steps
	local before = st.Cell
	st.Cell = max(0, st.Cell - steps)
	gun.MaxCharges = st.Cell
	if before >= B.LowWarn and st.Cell < B.LowWarn then
		Game.ShowStatusText(string.format(Tx"%s's %s: power cell low (%d%%)", pl.Name, which, floor(st.Cell / 2)), 3)
	elseif before > 0 and st.Cell <= 0 then
		Game.ShowStatusText(string.format(Tx"%s's %s: power cell empty", pl.Name, which), 3)
	end
end

---------------------------------------------------------------------------
-- two pistols (06.11.26): a Blaster Expert can hold a pistol in each hand (ItemsExtra.txt
-- Equip2Req E1, the left hand only next to a pistol), and every shot fires both, like the
-- Bow Master's two arrows: the second bolt carries the left-hand pistol (its upgrades and
-- cell) and flies just above the first.
---------------------------------------------------------------------------

B.DualMastery = 2            -- Blaster mastery for two pistols (Expert)

-- the left-hand pistol that fires with the right-hand one, or nil
local function dualGun(pl)
	local main = blasterOf(pl)
	if not main or BLASTERS[main.Number] ~= 1 then return end
	local slot = pl.ItemExtraHand
	if slot <= 0 then return end
	local it = pl.Items[slot]
	if BLASTERS[it.Number] ~= 1 or it.Broken then return end
	local _, m = SplitSkill(pl:GetSkill(const.Skills.Blaster))
	if m < B.DualMastery then return end
	return it, slot
end
MF.BlasterDualGun = dualGun

-- the recovery of a blaster shot x this (two pistols: Expert slower, Grand Master faster)
function MF.BlasterRecoveryMul(pl)
	if not dualGun(pl) then return 1 end
	local m = blasterMastery(pl)
	return m >= 4 and B.Dual.GMRecovery or m == 2 and B.Dual.ExpertRecovery or 1
end

-- Attack bonus of the blaster in hand: two pistols at Expert -10, the rifle +15
function MF.BlasterAttackBonus(pl)
	local main = blasterOf(pl)
	if not main then return 0 end
	if BLASTERS[main.Number] == 2 then return B.Rifle.Attack end
	if dualGun(pl) and blasterMastery(pl) == 2 then return B.Dual.ExpertAttack end
	return 0
end

-- extra crit chance (%): two pistols at Grand Master
function MF.BlasterCritChanceBonus(pl)
	return (dualGun(pl) and blasterMastery(pl) >= 4) and B.Dual.GMCritChance or 0
end

-- damage multiplier of a bolt: the left pistol's at Expert. gun: the bolt's copy of the gun
-- (the left one's BodyLocation is the left-hand item's)
function MF.BlasterShotDamageMul(pl, gun)
	local left = dualGun(pl)
	if not left or blasterMastery(pl) ~= 2 then return 1 end
	local main = blasterOf(pl)
	if gun.BodyLocation == left.BodyLocation and gun.BodyLocation ~= main.BodyLocation then
		return B.Dual.ExpertLeftDamage
	end
	return 1
end

-- the rifle's piercing bolt: the nearest other hostile monster close to the target takes a
-- share of the hit (on the next tick, as Chain disruption)
function MF.BlasterPierce(pl, mon, damage)
	local main = blasterOf(pl)
	if not main or BLASTERS[main.Number] ~= 2 then return end
	local chance = B.Rifle.Pierce[min(4, blasterMastery(pl))]
	if not chance or random() >= chance then return end
	local dmg = floor(damage * B.Rifle.PierceShare)
	if dmg <= 0 then return end
	local best, bd
	for i = 0, Map.Monsters.count - 1 do
		local m = Map.Monsters[i]
		if m ~= mon and m.HP > 0 and m.Hostile and m.AIState ~= const.AIState.Removed then
			local d = monsterDistance(m, mon.X, mon.Y, mon.Z)
			if d <= B.Rifle.PierceRadius + (m.BodyRadius or 0) and (not bd or d < bd) then best, bd = i, d end
		end
	end
	if best then
		Pending[#Pending + 1] = {Kind = "Chain", pi = pl:GetIndex(), mi = best, dmg = dmg, dmgKind = const.Damage.Energy}
	end
end

-- the left hand takes a pistol only next to a pistol in the right hand
function events.ItemEquipRequirement(t)
	if t.Req ~= 2 or not t.Result or BLASTERS[t.ItemId] ~= 1 then return end
	local pl = t.Player
	local main = pl and pl.ItemMainHand > 0 and pl.Items[pl.ItemMainHand].Number
	if not (main and BLASTERS[main] == 1) then t.Result = false end
end

-- a pistol left alone in the left hand goes to the backpack: when the right hand holds
-- anything but a pistol, or is empty while the mouse carries no pistol (not in the middle
-- of swapping pistols). Without room in the backpack it stays, with a message.
local COLS, ROWS = 14, 9
local SizeCache = {}
local function itemCells(number)
	local c = SizeCache[number]
	if c == nil then
		c = false
		local ok, idx = pcall(function() return Game.IconsLod:LoadBitmap(Game.ItemsTxt[number].Picture) end)
		if ok and idx and idx >= 0 then
			local bmp = Game.IconsLod.Bitmaps[idx]
			if bmp and bmp.Width > 0 and bmp.Height > 0 then
				c = {floor((max(bmp.Width, 14) - 14) / 32) + 1, floor((max(bmp.Height, 14) - 14) / 32) + 1}
			end
		end
		SizeCache[number] = c
	end
	if c then return c[1], c[2] end
	return 1, 1
end

local function toBackpack(pl, slot)
	local w, h = itemCells(pl.Items[slot].Number)
	local inv = pl.Inventory
	for col = 0, COLS - w do
		for row = 0, ROWS - h do
			local free = true
			for r = row, row + h - 1 do
				for c = col, col + w - 1 do
					if inv[r * COLS + c] ~= 0 then free = false break end
				end
				if not free then break end
			end
			if free then
				local main = row * COLS + col
				for r = row, row + h - 1 do
					for c = col, col + w - 1 do inv[r * COLS + c] = -(main + 1) end
				end
				inv[main] = slot
				pl.Items[slot].BodyLocation = 0
				pl.ItemExtraHand = 0
				return true
			end
		end
	end
end

local LoneWarned = {}
local LoneTick = 0
local function checkLonePistols()
	LoneTick = LoneTick + 1
	if LoneTick < 6 then return end
	LoneTick = 0
	for i, pl in Party do
		local slot = pl.ItemExtraHand
		if slot > 0 and BLASTERS[pl.Items[slot].Number] == 1 then
			local m = pl.ItemMainHand
			local mainNum = m > 0 and pl.Items[m].Number
			local alone
			if mainNum then
				alone = BLASTERS[mainNum] ~= 1
			else
				alone = BLASTERS[i4[0xB7CA64]] ~= 1      -- the item carried by the mouse
			end
			if alone then
				if toBackpack(pl, slot) then
					LoneWarned[i] = nil
					Game.ShowStatusText(string.format(Tx"%s puts the left-hand blaster into the backpack", pl.Name), 2)
				elseif not LoneWarned[i] then
					LoneWarned[i] = true
					Game.ShowStatusText(string.format(Tx"%s has no room in the backpack for the left-hand blaster", pl.Name), 3)
				end
			end
		end
	end
end
B.CheckLonePistols = checkLonePistols

-- the paperdoll draws the left-hand item at 0x43B7A0: its picture is loaded by name at
-- 0x43B826 (the name pointer on the stack, the item at [esp+0x30]) and placed at
-- [esp+0x14], [esp+0x10] (x, y) by 0x43B8A5. A pistol in the left hand is drawn with its
-- icon turned 90 degrees counter-clockwise (<icon>L in waffel.icons.lod, made by
-- Tools/offhand_icons.py), moved by B.OffhandIconOffset (x, y): by default the turned
-- picture keeps the centre of the upright one. Console: change the numbers, the doll
-- shows it at once.
local OFFHAND_ICON = {[866] = "7item064L", [1666] = "raygun1L", [2219] = "anc07L"}
B.OffhandIconOffset = {[866] = {-4, 4}, [1666] = {-33, 33}, [2219] = {-4, 4}}
B.OffhandIcons = OFFHAND_ICON
local OffhandIconPtr = {}
local function offhandPtr(num)
	local name = OFFHAND_ICON[num]
	if not name then return end
	local p = OffhandIconPtr[num]
	if not p then
		p = MF.cstring(name)
		OffhandIconPtr[num] = p
	end
	return p
end

-- After the left-hand item the game draws the left arm over it again (0x43B9FB) only for
-- the items flagged at 0x43B7D3 (Equip Stat 1 and 2). An item with a turned icon is
-- gripped: the hand (or its visible gauntlet) is drawn over it too, so the fingers come over
-- the grip. GRIP_FLAGS: a byte per item id, 1 for those. 0x43B9F1 ("cmp [esp+0x28], bl;
-- jz 0x43BAD8", 10 bytes) is replaced; eax is free there.
local GRIP_MAX = 8192
local GripFlags = mem.StaticAlloc(GRIP_MAX)   -- zeroed

-- (08.11.26) other scripts add turned left-hand icons the same way (MMMWE_OffhandWeapons.lua):
-- num: item id, name: the icon, dx, dy: its offset from the upright icon's place
-- w, h: the turned icon's size
B.OffhandIconSize = {}
function MF.SetOffhandIcon(num, name, dx, dy, w, h)
	OFFHAND_ICON[num] = name
	if w and h then B.OffhandIconSize[num] = {w, h} end
	OffhandIconPtr[num] = nil
	B.OffhandIconOffset[num] = B.OffhandIconOffset[num] or {dx or 0, dy or 0}
	if num >= 0 and num < GRIP_MAX then u1[GripFlags + num] = name and 1 or 0 end
end
for num, name in pairs(OFFHAND_ICON) do MF.SetOffhandIcon(num, name) end

mem.autohook(0x43B826, function(d)
	local p = offhandPtr(i4[u4[d.esp + 0x30]])
	if p then u4[d.esp] = p end
end)

mem.autohook(0x43B8A5, function(d)
	local num = i4[u4[d.esp + 0x20]]
	local off = OFFHAND_ICON[num] and B.OffhandIconOffset[num]
	if off then
		-- (the drawing is clipped to the doll's panel, so the picture may reach past it)
		i4[d.esp + 0x14] = i4[d.esp + 0x14] + off[1]
		i4[d.esp + 0x10] = i4[d.esp + 0x10] + off[2]
	end
end)

mem.asmpatch(0x43B9F1, [[
	cmp byte [esp+0x28], bl
	jnz absolute 0x43B9FB
	mov eax, [esp+0x20]
	mov eax, [eax]
	cmp eax, ]] .. GRIP_MAX .. [[

	jae @skip
	cmp byte [eax+]] .. GripFlags .. [[], 0
	jnz absolute 0x43B9FB
	@skip:
	jmp absolute 0x43BAD8
	]], 10)

-- set by the shot hook below for the blaster case of the cast code: 1 and the left gun's item
local Dual = mem.StaticAlloc(8)
u4[Dual], u4[Dual + 4] = 0, 0

-- the blaster case of the cast code (0x4264D0) ends with "jmp 0x42D078", which launches the
-- bolt built at [ebp-0xAC] (its item, the gun, at [ebp-0x88]). Here the bolt is launched by
-- a copy of 0x42D078..0x42D0D7 that returns, then, for two pistols, again with the left gun
-- and 0x20 higher (as the Bow Master's second arrow, 0x426454).
local LaunchBolt = mem.asmproc([[
	cmp dword [0xB21728], 1
	jnz @f
	or byte [ebp-0x92], 4
@@:
	movsx eax, word [ebx+2]
	mov ecx, [0x6AE53C]
	mov edx, [ebp-0xD8]
	inc eax
	push eax
	movsx eax, word [ebp-0xAA]
	imul eax, eax, 0x38
	movzx eax, word [eax+ecx+0x30]
	push eax
	push dword [ebp-0xD4]
	lea ecx, [ebp-0xAC]
	call absolute 0x42E05C
	cmp eax, -1
	jz @end
	cmp dword [0xB21728], 1
	jnz @end
	inc dword [0x509CB4]
@end:
	retn
]])

local DualLaunch = mem.asmproc([[
	call absolute ]] .. LaunchBolt .. [[;
	cmp dword []] .. Dual .. [[], 0
	jz @done
	mov dword []] .. Dual .. [[], 0
	push esi
	push edi
	mov esi, []] .. (Dual + 4) .. [[]
	lea edi, [ebp-0x88]
	mov ecx, 9
	rep movsd
	pop edi
	pop esi
	add dword [ebp-0xA0], 0x20
	push dword [ebp-0xA0]
	push dword [ebp-0xA4]
	push dword [ebp-0xA8]
	mov ecx, 0x6F3A08
	call absolute 0x4980BA
	mov word [ebp-0x90], ax
	call absolute ]] .. LaunchBolt .. [[;
@done:
	jmp absolute 0x42D3AB
]])
mem.asmpatch(0x4265D8, "jmp absolute " .. DualLaunch)

mem.autohook(0x42609E, function(d)
	u4[Dual] = 0       -- the case is shared with the dragon breath (137)
	local slot = 0x51D820 + u4[d.ebp - 0xC8] * 0x14
	if u2[slot] ~= BLASTER_SPELL then return end
	local pl = Party.PlayersArray[u2[slot + 2]]
	if not pl then return end
	local gun = blasterOf(pl)
	if not gun then return end
	local st = state(gun)
	if st.Cell <= 0 then
		-- out of power: no shot; a bash at a monster in reach
		pl:SetRecoveryDelay(B.EmptyRecovery)
		local mi = bashTarget(u2[slot + 0xC])
		if mi then
			Pending[#Pending + 1] = {Kind = "Bash", pi = pl:GetIndex(), mi = mi}
			Game.ShowStatusText(string.format(Tx"%s's blaster is out of power - %s bashes with it", pl.Name, pl.Name), 2)
		else
			Game.ShowStatusText(string.format(Tx"%s's blaster is out of power", pl.Name), 2)
			evt.PlaySound{358}
		end
		u2[slot] = 0
		d:push(0x42D45D)
		return true
	end
	local use = B.CellFull / capacity(gun, st)
	-- Overclock (Technicians, MMMWE_Resources.lua): no recovery, twice the power
	local overclock = MF.OverclockShot and MF.OverclockShot(pl)
	if overclock then
		use = use * 2
		-- the recovery the game gives this shot right after (GetAttackDelay, MMMWE_Main.lua)
		B.OverclockNow = pl:GetIndex()
	end
	local left, leftSlot = dualGun(pl)
	drainCell(pl, gun, st, pl.ItemMainHand, use, left and Tx"right-hand blaster" or "blaster")
	-- the left-hand pistol fires too while its cell lasts
	if left then
		local lst = state(left)
		if lst.Cell > 0 then
			local luse = B.CellFull / capacity(left, lst)
			if overclock then luse = luse * 2 end
			if blasterMastery(pl) >= 4 then luse = luse * B.Dual.GMLeftCellUse end
			drainCell(pl, left, lst, leftSlot, luse, Tx"left-hand blaster")
			u4[Dual], u4[Dual + 4] = 1, left["?ptr"]
		end
	end
	if st.Tiers[2] >= 4 and random() < B.RapidChance then
		Pending[#Pending + 1] = {Kind = "Rapid", pi = pl:GetIndex()}
	end
end)

local HitVec = mem.StaticAlloc(12)
local function forcedHit(pi, mi, dmg, kind)
	B.Forced, B.ForcedKind = dmg, kind
	local ok, err = pcall(mem.call, 0x436E26, 2, pi * 8 + 4, mi, HitVec)
	B.Forced, B.ForcedKind = nil, nil
	return ok
end

-- a hit of fixed damage by character pi on monster mi, carried out on the next tick
-- (energy shield Nova and Spike, MMMWE_EnergyShield.lua; Plasma Grenade); kind: the damage
-- kind it counts as (default Energy)
function MF.QueueForcedHit(pi, mi, dmg, kind)
	if dmg and dmg > 0 then
		Pending[#Pending + 1] = {Kind = "Chain", pi = pi, mi = mi, dmg = floor(dmg), dmgKind = kind or const.Damage.Energy}
	end
end

-- Disruptor 4: an eradicated target's neighbours take half the hit (MMMWE_Main.lua)
function MF.BlasterChain(pl, mon, damage)
	local st = blasterOf(pl) and state(blasterOf(pl))
	if not st or st.Tiers[3] < 4 then return end
	local dmg = floor(damage * B.ChainShare)
	if dmg <= 0 then return end
	for i = 0, Map.Monsters.count - 1 do
		local m = Map.Monsters[i]
		if m ~= mon and m.HP > 0 and m.Hostile and m.AIState ~= const.AIState.Removed
				and monsterDistance(m, mon.X, mon.Y, mon.Z) <= B.ChainRadius + (m.BodyRadius or 0) then
			Pending[#Pending + 1] = {Kind = "Chain", pi = pl:GetIndex(), mi = i, dmg = dmg, dmgKind = const.Damage.Energy}
		end
	end
end

---------------------------------------------------------------------------
-- Recharge Item: the spell (on a blaster in the backpack) and the potion
---------------------------------------------------------------------------

-- restore pct % of a blaster's cell; returns true if it was a blaster
function MF.BlasterRecharge(item, pct)
	if not BLASTERS[item.Number] and not SHIELDS[item.Number] then return false end   -- also a shield's charge
	local st = state(item)
	st.Cell = min(B.CellFull, st.Cell + floor(pct * 2 + 0.5))
	item.MaxCharges = st.Cell
	return true
end

-- the spell: at 0x428B9C ecx is the target item; a wand check follows. A blaster is
-- recharged here and the spell succeeds (0x42C1F6).
mem.autohook(0x428B9C, function(d)
	local ptr = d.ecx
	local num = i4[ptr]
	if not BLASTERS[num] and not SHIELDS[num] then return end
	local mastery = i4[d.ebp - 0xC]
	local skill = i4[d.ebp - 0x3C]
	local se = Merge.Tables and Merge.Tables.SpellsExtra and Merge.Tables.SpellsExtra[28]
	local base = {30, 50, 70, 80}
	if se then
		base = {se.Var1Normal or 30, se.Var1Expert or 50, se.Var1Master or 70, se.Var1GM or 80}
	end
	local pct = min(100, (base[min(4, max(1, mastery))] or 30) + skill)
	-- the item struct at ptr
	for _, pl in Party do
		for idx, it in pl.Items do
			if it["?ptr"] == ptr then
				MF.BlasterRecharge(it, pct)
				Game.ShowStatusText(string.format("%s: %d%%", SHIELDS[it.Number] and Tx"Shield charge" or Tx"Power cell", floor(it.MaxCharges / 2)), 2)
			end
		end
	end
	d:push(0x42C1F6)
	return true
end)

---------------------------------------------------------------------------
-- tick: pending hits, rapid cycling, self-recharge, notes
---------------------------------------------------------------------------

function events.Tick()
	B.OverclockNow = nil
	checkLonePistols()
	if #Pending > 0 then
		local q = Pending
		Pending = {}
		for _, r in ipairs(q) do
			local pl = Party.PlayersArray[r.pi]
			if r.Kind == "Rapid" then
				if pl then pl:SetRecoveryDelay(0) end
			elseif r.Kind == "Bash" then
				local m = Map.Monsters[r.mi]
				if m and m.HP > 0 then forcedHit(r.pi, r.mi, random(B.BashMin, B.BashMax)) end
			elseif r.Kind == "Chain" then
				local m = Map.Monsters[r.mi]
				if m and m.HP > 0 then forcedHit(r.pi, r.mi, r.dmg, r.dmgKind) end
			end
		end
	end

	local pl = Party:GetCurrentPlayer()
	setNotes(pl ~= nil and SplitSkill(pl.Skills[const.Skills.Blaster]) > 0)

	-- Power cell 4: +1% per game hour for every such blaster the party carries
	if vars then
		local last = vars.BlasterCellTime
		if not last or last > Game.Time then
			vars.BlasterCellTime = Game.Time
		elseif Game.Time - last >= const.Hour then
			local hours = floor((Game.Time - last) / const.Hour)
			vars.BlasterCellTime = last + hours * const.Hour
			for _, p in Party do
				for _, it in p.Items do
					if BLASTERS[it.Number] and it.Charges >= OFFSET then
						local st = view(it.Charges, it.MaxCharges)
						if st.Tiers[4] >= 4 and st.Cell < B.CellFull then
							it.MaxCharges = min(B.CellFull, st.Cell + hours * B.SelfRechargePerHour)
						end
					end
				end
			end
		end
	end
end

---------------------------------------------------------------------------
-- ore in the world: prices of the MM7 ores, ore at blacksmiths
-- (random loot: ItemsExtra.txt continent factors of the ores)
---------------------------------------------------------------------------

-- (01.12.26) weapons are reinforced with ore (MMMWE_WeaponReinforce.lua) and base stats grow
-- only from rare items, barrels and potions, so blacksmiths stock much more ore, the common
-- grades the most: each refill rolls each grade of the shop's range (by its best item) on its
-- own. It was one roll of 15% for 1-2 pieces of one grade.
B.ShopOreChance  = 1          -- a weapon shop's refill: chance to stock ore at all (test: 1)
B.ShopOreByGrade = {          -- [grade] = {chance, pieces at most}
	{0.75, 4},   -- Iron
	{0.60, 3},   -- Siertal
	{0.45, 3},   -- Phylt
	{0.35, 2},   -- Kergar
	{0.25, 2},   -- Erudine
	{0.15, 1},   -- Stalt
}
B.ShopOreMaxSlots = 4         -- places of the stock ore may take at most (one item always stays)

function events.GameInitialized2()
	-- the MM7 ores have value 0 in Items.txt (sold for "n/a" or 1 gold): same as the MM8 ones
	for k = 0, 5 do
		local mm7, mm8 = Game.ItemsTxt[1488 + k], Game.ItemsTxt[686 + k]
		if mm7.Value <= 0 then mm7.Value = mm8.Value end
	end
end

-- grade range by the shop's best item (shop tier)
local function shopOreRange(best)
	if best < 300 then return 1, 2
	elseif best < 1000 then return 2, 3
	elseif best < 3000 then return 3, 4
	elseif best < 8000 then return 4, 5
	end
	return 5, 6
end

local function looksLikeBlacksmith(items)
	local weapons, total, best, used = 0, 0, 0, {}
	for i = 0, 11 do
		local it = items[i]
		if it.Number > 0 then
			total = total + 1
			used[#used + 1] = i
			local txt = Game.ItemsTxt[it.Number]
			if txt.EquipStat <= 2 and txt.Skill ~= const.Skills.Blaster then weapons = weapons + 1 end
			best = max(best, txt.Value)
		end
	end
	return total > 0 and weapons * 2 >= total, best, used, total, weapons
end

-- the ore takes the place of items in stock: the empty places of the table are beyond the
-- ones the shop shows
local function stockOre(items, best, used)
	local base = (Merge.Vars and Merge.Vars.Continent == 2) and 1488 or 686
	local stock = {}
	local lo, hi = shopOreRange(best)
	for g = lo, hi do
		local c = B.ShopOreByGrade[g]
		if B.ShopDebug or random() < c[1] then
			for _ = 1, random(1, c[2]) do stock[#stock + 1] = g end
		end
	end
	for n = 1, min(#stock, B.ShopOreMaxSlots, #used - 1) do
		local slot = table.remove(used, random(1, #used))
		local it = items[slot]
		it.Number = base + stock[n] - 1
		it.Bonus, it.Bonus2, it.BonusStrength, it.Charges, it.MaxCharges = 0, 0, 0, 0, 0
		it.Identified = true
		it.Broken = false
		if B.ShopDebug then
			Game.ShowStatusText(string.format(Tx"%s put in stock (place %d of %d)", Game.ItemsTxt[it.Number].Name, slot, #used + n))
		end
	end
end

-- A shop's refill: 0x4BAFFB and 0x4BB000 call the routines that fill the standard and the
-- special items. The item numbers of all assortments are noted before, and the assortment
-- that changed is this shop's. Only weapon shops (house type 1, the dialog's house at
-- [[0x519328]+1Ch]) get ore.
local ShopSnapshot
mem.autohook(0x4BAFFB, function(d)
	ShopSnapshot = {}
	pcall(function()
		for i, items in Game.ShopItems do
			local t = {}
			for k = 0, 11 do t[k] = items[k].Number end
			ShopSnapshot[i] = t
		end
	end)
end)

mem.autohook(0x4BB005, function(d)
	local snap = ShopSnapshot
	ShopSnapshot = nil
	local ok, house = pcall(function() return u4[u4[0x519328] + 0x1C] end)
	local htype = ok and Game.Houses[house] and Game.Houses[house].Type
	if htype ~= 1 or not snap then
		if B.ShopDebug then Game.ShowStatusText(string.format(Tx"Shop refilled: house %s, type %s", tostring(house), tostring(htype))) end
		return
	end
	local found, changed = nil, 0
	pcall(function()
		for i, items in Game.ShopItems do
			local t = snap[i]
			if t then
				for k = 0, 11 do
					if items[k].Number ~= t[k] then found = found or i; changed = changed + 1 break end
				end
			end
		end
	end)
	if B.ShopDebug then
		Game.ShowStatusText(string.format(Tx"Weapon shop refilled: house %d, stock %s (%d changed)", house, tostring(found), changed))
	end
	if not found or changed ~= 1 then return end
	if random() >= B.ShopOreChance then return end
	local items = Game.ShopItems[found]
	local smith, best, used = looksLikeBlacksmith(items)
	if smith then stockOre(items, best, used) end
end)

-- Buying ore at a blacksmith: the merchant text (0x49000D: item, shop kind, house, ...)
-- answers "n/a" for anything that isn't a weapon; for ore it is asked as a magic shop (3),
-- which prices it. The price paid was right already.
mem.autohook(0x4B8041, function(d)
	local ok, num = pcall(function() return i4[u4[d.esp]] end)
	if ok and ORE[num] and u4[d.esp + 4] == 1 then u4[d.esp + 4] = 3 end
end)

-- console test: Merge.Functions.TestShopOre() - every shop refills on its next visit,
-- every blacksmith refill gets ore, and the status line tells what happened.
-- Merge.Functions.TestShopOre(false) goes back to normal.
function MF.TestShopOre(on)
	if on == false then
		B.ShopOreChance, B.ShopDebug = B.ShopOreChanceNormal or B.ShopOreChance, false
		return Tx"shop ore test off"
	end
	B.ShopOreChanceNormal = B.ShopOreChanceNormal or B.ShopOreChance
	B.ShopOreChance, B.ShopDebug = 1, true
	for i in Game.ShopNextRefill do Game.ShopNextRefill[i] = 0 end
	return Tx"shop ore test on: enter a blacksmith"
end

-- console: Merge.Functions.BlasterInfo()
function MF.BlasterInfo(pl)
	pl = pl or Party:GetCurrentPlayer()
	local gun = blasterOf(pl)
	if not gun then return Tx"no blaster in the main hand" end
	local st = state(gun)
	local s = {}
	for i, e in ipairs(st.Stack) do s[#s + 1] = SPEC_SHORT[e.Spec] .. (e.Fine and "+" or "") end
	return string.format(Tx"%s: E%d C%d D%d P%d (levels %.1f/%.1f/%.1f/%.1f), order %s, work %d, cell %.1f%%, recovery %d, shots per cell %d",
		pl.Name, st.Tiers[1], st.Tiers[2], st.Tiers[3], st.Tiers[4],
		st.Levels[1], st.Levels[2], st.Levels[3], st.Levels[4], table.concat(s, " "),
		st.Work, st.Cell / 2, MF.BlasterRecovery(gun), floor(capacity(gun, st)))
end

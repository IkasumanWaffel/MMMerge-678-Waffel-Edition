--[[
	MMMWE_Drains.lua — stat, armor and resistance drains by monsters

	Some monsters drain the character they hit (melee or missile, when the hit does damage):
	  vampires                 Might or Endurance
	  MM6 bloodsuckers         Endurance, Intellect or Personality
	  MM8 nightmares           any of the seven stats
	  oozes                    Armor Class (Armor Corrosion)
	  elementals               the resistance of their element (Fire, Air, Water, Earth, Light)
	The monsters are listed in DRAINERS below.

	One drain:
	  stat        enough points to lower the stat bonus by 1
	  resistance  enough points to lower the damage reduction by 3 percentage points
	  Armor Class enough points to lower the physical resistance by 5% of its value
	              without corrosion
	Drains stack and last until an 8 hour rest, a Divine Restoration potion or Divine
	Intervention.

	Chance per damaging hit:
	  BASE_CHANCE x (monster level + 30) / (monster level + 30 + save)
	  save = the drained stat, the base resistance, or half the Armor Class (without
         corrosion; AC_SAVE)
	The monster level raises the chance as for the game's own conditions; a higher stat /
	resistance / AC resists better.

	The drains are kept in the extra debuff slots 20..32 (Structs/30_MergeStructs.lua):
	Power = the total amount drained, Skill = the number of drains, ExpireTime = a week
	ahead (renewed with each drain; the cures clear them). They are listed with the other
	debuffs and saved with the game. CalcStatBonusByMagic subtracts them.
--]]

local MF = Merge.Functions
local Tx, Tn = Merge.Functions.Text, Merge.Functions.TextKey
local ST = const.Stats

---------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------

local ENABLED       = true
local BASE_CHANCE   = 25      -- % per damaging hit before the save
local STAT_STEP     = 1       -- stat bonus points per drain
local RES_STEP      = 0.03    -- damage reduction per resistance drain
local AC_STEP       = 0.05    -- share of the uncorroded physical resistance per corrosion
local AC_SAVE       = 0.5     -- share of the Armor Class that counts as the save against corrosion
local DURATION      = 7 * const.Day   -- "until rest": long, renewed with every drain

local STATS = {Tn"Might", Tn"Intellect", Tn"Personality", Tn"Endurance", Tn"Accuracy", Tn"Speed", Tn"Luck"}

-- debuff slot of each drain
local SLOT = {
	Might = 20, Intellect = 21, Personality = 22, Endurance = 23, Accuracy = 24, Speed = 25,
	Luck = 26, ArmorClass = 27, Fire = 28, Air = 29, Water = 30, Earth = 31, Light = 32,
}
local FIRST_SLOT, LAST_SLOT = 20, 32

local RES_STAT = {Fire = ST.FireResistance, Air = ST.AirResistance, Water = ST.WaterResistance,
	Earth = ST.EarthResistance, Light = ST.LightResistance}

-- monster id -> list of drains (one is picked at random per proc)
local DRAINERS = {}
local ODDS = {}       -- monster id -> {Base = %, ACSave = share of AC} (else BASE_CHANCE, AC_SAVE)
local function add(ids, what, odds)
	for _, id in ipairs(ids) do DRAINERS[id] = what; ODDS[id] = odds end
end
add({52, 53, 54, 415, 416, 417},       {"Might", "Endurance"})                  -- vampires
add({487, 488, 489},                   {"Endurance", "Intellect", "Personality"}) -- MM6 bloodsuckers
add({151, 152, 153},                   STATS)                                   -- MM8 nightmares
-- (25.11.26) oozes: corrosion is what they are about, so it comes more often and armor
-- resists it less (with BASE_CHANCE and half the AC as the save a well-armored party saw it
-- on one ooze hit in ten or fewer)
add({310, 311, 312, 589, 590, 591},    {"ArmorClass"}, {Base = 50, ACSave = 0.25})  -- oozes
add({73, 74, 75, 240, 531},            {"Fire"})                                -- fire elementals
add({82, 83, 84, 234, 525},            {"Air"})                                 -- air elementals
add({76, 77, 78, 246, 534},            {"Water"})                               -- water elementals
add({79, 80, 81, 235, 236, 237, 528},  {"Earth"})                               -- earth elementals
add({241, 242, 243},                   {"Light"})                               -- light elementals
MF.DrainMonsters = DRAINERS

---------------------------------------------------------------------------

local function debuffs(pl)
	return Game.PlayersExtra[pl:GetIndex()].Debuffs
end

local function active(b)
	return b.ExpireTime > Game.Time and b.Power > 0
end

local function statValue(pl, name)
	return pl["Get" .. name](pl)
end

-- points that lower the stat bonus of value v by STAT_STEP
local function statDrainAmount(v)
	local bonus = Game.GetStatisticEffect(v)
	for d = 1, v do
		if Game.GetStatisticEffect(v - d) <= bonus - STAT_STEP then return d end
	end
	return 0
end

-- damage reduction of a resistance value (the resistance curve)
local function reduction(r)
	if r <= 0 then return 0 end
	local p = 1 - 30 / (r + 30)
	return 0.5 * p + 0.25 * p^2 + 0.125 * p^3 + 0.0625 * p^4
end

-- points of resistance r that lower its damage reduction by RES_STEP (at most r)
local function resDrainAmount(r)
	if r <= 0 then return 0 end
	local target = reduction(r) - RES_STEP
	for d = 1, r do
		if reduction(r - d) <= target then return d end
	end
	return r
end

-- physical resistance (0..1) of pl at armor class ac: Might and the armor step against a hit
-- equal to the armor's HR (01.12.26: K / (K + AC), MF.ArmorStep in MMMWE_ArmorEffects.lua;
-- corrosion takes AC as a whole, like the stats screen sees it)
local function armorK()
	return MF.PhysArmorSettings and MF.PhysArmorSettings.K or 200
end
local function physRes(pl, ac)
	local strengthDR = 1 - Game.GetStatisticEffect(pl:GetMight()) * 0.01
	local k = armorK()
	return 1 - strengthDR * k / math.max(k + ac, 1), strengthDR
end

-- total corrosion for n corrosions: the AC at which phys res is (1 - AC_STEP*n) of the
-- uncorroded value
local function corrosionFor(pl, acClean, n)
	local base, strengthDR = physRes(pl, acClean)
	local target = base * (1 - AC_STEP * n)
	if target <= 0 then return acClean end
	-- 1 - s * K / (K + ac) = target  ->  ac = s * K / (1 - target) - K
	local k = armorK()
	local ac = strengthDR * k / (1 - target) - k
	return math.max(0, math.min(acClean, math.floor(acClean - ac + 0.5)))
end

---------------------------------------------------------------------------
-- applying a drain
---------------------------------------------------------------------------

local function saveValue(pl, what, b, odds)
	if RES_STAT[what] then return math.max(pl:GetBaseResistance(RES_STAT[what]), 0) end
	if what == "ArmorClass" then
		return (pl:GetArmorClass() + (active(b) and b.Power or 0)) * (odds and odds.ACSave or AC_SAVE)
	end
	return math.max(statValue(pl, what), 0)
end

local function applyDrain(pl, what)
	local b = debuffs(pl)[SLOT[what]]
	local cur = active(b) and b.Power or 0
	local count = active(b) and b.Skill or 0
	local amount
	if RES_STAT[what] then
		amount = cur + resDrainAmount(pl:GetResistance(RES_STAT[what]))
	elseif what == "ArmorClass" then
		local acClean = pl:GetArmorClass() + cur
		amount = corrosionFor(pl, acClean, count + 1)
		-- (25.11.26) the formula gives nothing where it doesn't hold (a party with no AC): then
		-- 5% of the clean AC a corrosion
		if amount <= cur and acClean > cur then
			amount = math.min(acClean, cur + math.max(1, math.ceil(acClean * AC_STEP)))
		end
	else
		amount = cur + statDrainAmount(statValue(pl, what))
	end
	if amount <= cur then return false end
	b.Power = math.min(amount, 32767)
	b.Skill = count + 1
	b.ExpireTime = Game.Time + DURATION
	return true, amount - cur
end

local LABEL = {ArmorClass = Tx"armor is corroded", Fire = Tx"Fire resistance is drained",
	Air = Tx"Air resistance is drained", Water = Tx"Water resistance is drained",
	Earth = Tx"Earth resistance is drained", Light = Tx"Light resistance is drained"}

-- the monster behind the hit the party is taking right now
local function attackingMonster()
	if not WhoHitPlayer then return nil end
	local who = WhoHitPlayer()
	if type(who) ~= "table" then return nil end
	if who.Monster then return who.Monster end
	local o = who.Object
	if o and o.Owner and o.Owner % 8 == 3 then
		local i = math.floor(o.Owner / 8)
		if i < Map.Monsters.count then return Map.Monsters[i] end
	end
end

-- DrainTest(true) from the console reports every roll of a draining monster,
-- DrainTest("always") also makes every roll succeed, DrainTest(false) ends it
local TEST = false
function DrainTest(mode)
	TEST = mode or false
	Message(TEST and ("Drain test on" .. (TEST == "always" and ": every damaging hit drains" or ""))
		or "Drain test off")
end

local function report(fmt, ...)
	local s = string.format(fmt, ...)
	MF.LogInfo("[Drain] %s", s)
	if TEST then Game.ShowStatusText(s) end
end

local function onHit(t)
	if not ENABLED or not t.Player then return end
	local mon = attackingMonster()
	local list = mon and DRAINERS[mon.Id]
	if not list then return end
	local pl = t.Player
	if (t.Result or 0) <= 0 then
		if TEST then report("%s: no damage taken, no drain roll", pl.Name) end
		return
	end
	local what = list[math.random(#list)]
	local b = debuffs(pl)[SLOT[what]]
	local level = math.max(mon.Level or 1, 1)
	local odds = ODDS[mon.Id]
	local save = saveValue(pl, what, b, odds)
	local chance = (odds and odds.Base or BASE_CHANCE) * (level + 30) / (level + 30 + save)
	local roll = math.random() * 100
	if TEST == "always" then roll = 0 end
	if roll >= chance then
		if TEST then report("%s: %s roll failed (%.1f%% chance, monster %d level %d, save %d)", pl.Name, what, chance, mon.Id, level, save) end
		return
	end
	if MF.ChainShrugsOff and MF.ChainShrugsOff(pl) then   -- MMMWE_ArmorEffects.lua
		if TEST then MF.LogInfo("[Drain] %s: %s shrugged off by chain mail", pl.Name, what) end
		return
	end
	local ok, amount = applyDrain(pl, what)
	if ok then
		Game.ShowStatusText(string.format(Tx"%s's %s!", pl.Name,
			LABEL[what] or string.format(Tx"%s is drained", Tx(what))))
		MF.LogInfo("[Drain] %s: %s -%d (monster %d, chance %.1f%%)", pl.Name, what, amount, mon.Id, chance)
	elseif TEST then
		report("%s: %s roll succeeded but the drain amount is 0", pl.Name, what)
	end
end

-- Registered once, after the first map has loaded: MMMWE_Main.lua (GameInitialized2),
-- MMMWE_ArmorEffects.lua and MMMWE_Resources.lua (first LoadMap) register their damage
-- handlers before that, so t.Result is the damage actually taken and dodged, blocked or
-- parried hits don't drain.
local hooked = false
function events.AfterLoadMap()
	if hooked then return end
	hooked = true
	events.CalcDamageToPlayer = onHit
end

-- DrainInfo() from the console: the active drains of the party
function DrainInfo()
	local out = {}
	for i = 0, Party.count - 1 do
		local pl = Party[i]
		local d, parts = debuffs(pl), {}
		for what, slot in pairs(SLOT) do
			local b = d[slot]
			if active(b) then parts[#parts + 1] = string.format("%s -%d (x%d)", what, b.Power, b.Skill) end
		end
		table.sort(parts)
		out[#out + 1] = pl.Name .. ": " .. (#parts > 0 and table.concat(parts, ", ") or "none")
	end
	local s = table.concat(out, "\n")
	print(s)
	return s
end

---------------------------------------------------------------------------
-- effect on the stats
---------------------------------------------------------------------------

local SLOT_OF_STAT = {
	[ST.Might] = SLOT.Might, [ST.Intellect] = SLOT.Intellect, [ST.Personality] = SLOT.Personality,
	[ST.Endurance] = SLOT.Endurance, [ST.Accuracy] = SLOT.Accuracy, [ST.Speed] = SLOT.Speed,
	[ST.Luck] = SLOT.Luck, [ST.ArmorClass] = SLOT.ArmorClass,
	[ST.FireResistance] = SLOT.Fire, [ST.AirResistance] = SLOT.Air,
	[ST.WaterResistance] = SLOT.Water, [ST.EarthResistance] = SLOT.Earth,
	[ST.LightResistance] = SLOT.Light,
}

function events.CalcStatBonusByMagic(t)
	local slot = SLOT_OF_STAT[t.Stat]
	if not slot or not t.Player then return end
	local b = debuffs(t.Player)[slot]
	if active(b) then
		t.Result = t.Result - b.Power
	end
end

---------------------------------------------------------------------------
-- cures
---------------------------------------------------------------------------

local function clearDrains(pl)
	local d = debuffs(pl)
	for i = FIRST_SLOT, LAST_SLOT do
		local b = d[i]
		b.ExpireTime, b.Power, b.Skill = 0, 0, 0
	end
end
MF.ClearDrains = clearDrains

local function clearParty()
	for i = 0, Party.count - 1 do clearDrains(Party[i]) end
end

-- 8 hour rest: the party's rest-and-heal routine (0x48FE9C, also used by Party.RestAndHeal)
mem.hookfunction(0x48FE9C, 1, 0, function(d, def, this)
	local r = def(this)
	pcall(clearParty)
	return r
end)

-- Divine Restoration (potion 252): its effect is defined by the potion scripts (Global),
-- which load later, so it is wrapped (again whenever it was replaced) from the tick below
local DR = 252 - 220
local wrapper
local function wrapDivineRestoration()
	if evt.PotionEffects[DR] == wrapper and wrapper then return end
	local orig = evt.PotionEffects[DR]
	wrapper = function(IsDrunk, Target, Power, ...)
		local r
		if orig then r = orig(IsDrunk, Target, Power, ...) end
		if IsDrunk and Target then clearDrains(Target) end
		return r
	end
	evt.PotionEffects[DR] = wrapper
end

-- Divine Intervention: a cast raises the caster's DevineInterventionCasts
local lastDI = {}
function events.Tick()
	wrapDivineRestoration()
	for i = 0, Party.count - 1 do
		local pl = Party[i]
		local id = pl:GetIndex()
		local n = pl.DevineInterventionCasts
		if lastDI[id] and n > lastDI[id] then
			clearParty()
		end
		lastDI[id] = n
	end
end

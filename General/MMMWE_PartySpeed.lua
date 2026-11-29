--[[
	MMMWE_PartySpeed.lua - the party walks as fast as its Speed allows (25.11.26)

	The party's walking speed (MM8 0xB20EAC, the party's "walk speed", read by the indoor and
	outdoor movement code at 0x4718F8 / 0x4729CE every frame) follows its characters.
	(30.11.26) Each character still standing (dead, petrified and eradicated ones don't count)
	gives a pace:
	  100% + the Speed bonus (Game.GetStatisticEffect of Speed) x S.PerPoint
	       - the armor's weight: S.Armor[skill] for a full set of Leather / Chain / Plate, by the
	         same slot shares as the damage kinds (body armor 50%, helm and boots 15%, gauntlets
	         and belt 10%), less by S.ArmorRelief[rank] of the character's skill in that armor
	         (Grand Master: none);
	  a Weak character's Speed bonus counts half (S.WeakBonus).
	The party walks at the average pace, x the Haste spell (S.Haste[mastery]), between S.Min and
	S.Max (150%). Running and flying go by the same value, so they scale alike.
	(25.11.26) Slowing: MF.PartySlow(mult, seconds) (the monster ability Slow,
	MMMWE_MonsterAbilities.lua) multiplies the speed by mult for that many seconds of game time
	in real-time terms (const.RTSecond); a new slow replaces a weaker or shorter one.
	MF.PartySpeedInfo() -> the speed in % and whether the party is slowed (the speed widget,
	Global/MMMWE_HPSPDisplay.lua); MF.PartySpeedReport() -> each character's pace, for the console.
--]]

local MF = Merge.Functions
local floor, max, min = math.floor, math.max, math.min

local S = {
	PerPoint = 0.0125,   -- +1.25% per point of the Speed bonus (+40: +50%)
	WeakBonus = 0.5,     -- a Weak character's Speed bonus counts half
	Armor = {Leather = 0.03, Chain = 0.08, Plate = 0.15},   -- a full set's weight
	ArmorRelief = {[1] = 0, [2] = 0.25, [3] = 0.5, [4] = 1}, -- by the rank in that armor
	Haste = {[1] = 1.15, [2] = 1.20, [3] = 1.25, [4] = 1.30}, -- by the spell's mastery
	Min = 0.60, Max = 1.50,
	Every = 32,          -- ticks between updates
}
MF.PartySpeedSettings = S

local WALK = 0xB20EAC
-- (29.11.26) the game's own walk speed: read once at start-up, where the game sets it from its
-- settings (0x46461A, 384 by default). The value lives in Party.bin, so a save keeps whatever this
-- script wrote: taking the base from there again after a load multiplied it once more with every
-- save and load (a save of 107% walked at several times the speed). Now the saved value is ignored
-- and the save gets the plain one (BeforeSaveGame).
local DEFAULT_WALK = 384
local Base

local function standing(pl)
	local c, C = pl.Conditions, const.Condition
	return c[C.Dead] == 0 and c[C.Stoned] == 0 and c[C.Eradicated] == 0
end

local function armorWeight(pl)
	if not MF.ArmorSetShare then return 0 end
	local w = 0
	for name, full in pairs(S.Armor) do
		local skill = const.Skills[name]
		local share = skill and MF.ArmorSetShare(pl, skill) or 0
		if share > 0 then
			local _, rank = SplitSkill(pl:GetSkill(skill))
			w = w + full * share * (1 - (S.ArmorRelief[rank] or 0))
		end
	end
	return w
end

-- a character's pace (1 = 100%), and its parts
local function pace(pl)
	local bonus = Game.GetStatisticEffect(pl:GetSpeed())
	local weak = pl.Conditions[const.Condition.Weak] ~= 0
	if weak and bonus > 0 then bonus = bonus * S.WeakBonus end
	local ok, arm = pcall(armorWeight, pl)
	arm = ok and arm or 0
	return 1 + bonus * S.PerPoint - arm, bonus, arm, weak
end

local function averagePace()
	local sum, n = 0, 0
	for i = 0, Party.count - 1 do
		local pl = Party[i]
		if standing(pl) then
			sum = sum + pace(pl)
			n = n + 1
		end
	end
	return n > 0 and sum / n or 1
end

local function hasteMul()
	local ok, m = pcall(function()
		local b = Party.SpellBuffs[const.PartyBuff.Haste]
		if b.ExpireTime > Game.Time then return S.Haste[min(4, max(1, b.Skill))] or S.Haste[1] end
		return 1
	end)
	return ok and m or 1
end

local Slow   -- {Mul, Till}

local function slowMul()
	if Slow and Game.Time < Slow.Till then return Slow.Mul end
	Slow = nil
	return 1
end

local function mult()
	return max(S.Min, min(S.Max, averagePace() * hasteMul())) * slowMul()
end
MF.PartySpeedMult = mult

function MF.PartySpeedInfo()
	local ok, m = pcall(mult)
	return floor((ok and m or 1) * 100 + 0.5), slowMul() < 1
end

function MF.PartySpeedReport()
	local t = {}
	for i = 0, Party.count - 1 do
		local pl = Party[i]
		local p, bonus, arm, weak = pace(pl)
		t[#t + 1] = string.format("%s: %d%% (Speed bonus %+d%s, armor -%d%%)%s", pl.Name,
			floor(p * 100 + 0.5), bonus, weak and ", Weak" or "", floor(arm * 100 + 0.5),
			standing(pl) and "" or " (not counted)")
	end
	t[#t + 1] = string.format("Haste x%.2f, slow x%.2f -> %d%%", hasteMul(), slowMul(), (MF.PartySpeedInfo()))
	return table.concat(t, "\n")
end

local function update()
	if not Base or Base <= 0 then Base = DEFAULT_WALK end
	local v = floor(Base * mult() + 0.5)
	if v ~= mem.i4[WALK] then mem.i4[WALK] = v end
end

function MF.PartySlow(mul, seconds)
	local till = Game.Time + floor(seconds * const.RTSecond)
	if Slow and Game.Time < Slow.Till and Slow.Mul <= mul and Slow.Till >= till then return end
	Slow = {Mul = math.min(mul, Slow and Game.Time < Slow.Till and Slow.Mul or 1), Till = till}
	pcall(update)
end

function events.LeaveMap() Slow = nil end

local acc = 0
function events.Tick()
	acc = acc + 1
	if acc < S.Every then return end
	acc = 0
	pcall(update)
end

function events.AfterLoadMap() pcall(update) end

-- before any save is loaded: the game's own value
function events.GameInitialized2()
	local v = mem.i4[WALK]
	Base = (v > 0 and v < 4 * DEFAULT_WALK) and v or DEFAULT_WALK
end

-- the save keeps the plain speed; the next tick sets the party's own again
function events.BeforeSaveGame()
	if Base and Base > 0 then mem.i4[WALK] = Base end
end

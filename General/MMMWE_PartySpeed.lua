--[[
	MMMWE_PartySpeed.lua - the party walks as fast as its Speed allows (25.11.26)

	The party's walking speed (MM8 0xB20EAC, the party's "walk speed", read by the indoor and
	outdoor movement code at 0x4718F8 / 0x4729CE every frame) follows the average Speed bonus
	(Game.GetStatisticEffect of each character's Speed) of the characters still standing (dead,
	petrified and eradicated ones don't count):
	  speed = the game's own walk speed x (100% + average bonus x S.PerPoint), between S.Min and
	  S.Max: +1% per point, up to +40% (140%) at an average bonus of +40; a negative average slows
	  the party, down to 80%.
	(30.11.26) Each Weak character (of those still standing) slows the party by S.WeakPerChar
	(10%): two Weak characters walk at 80% of the speed above.
	Running and flying go by the same value, so they scale alike.
	(25.11.26) Slowing: MF.PartySlow(mult, seconds) (the monster ability Slow,
	MMMWE_MonsterAbilities.lua) multiplies the speed by mult for that many seconds of game time
	in real-time terms (const.RTSecond); a new slow replaces a weaker or shorter one.
	MF.PartySpeedInfo() -> the speed in % and whether the party is slowed (the speed widget,
	Global/MMMWE_HPSPDisplay.lua).
--]]

local MF = Merge.Functions
local floor, max, min = math.floor, math.max, math.min

local S = {
	PerPoint = 0.01,
	WeakPerChar = 0.10,  -- (30.11.26) each Weak character slows the party by 10%
	Min = 0.80, Max = 1.40,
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

local function averageBonus()
	local sum, n = 0, 0
	local C = const.Condition
	for i = 0, Party.count - 1 do
		local pl = Party[i]
		local c = pl.Conditions
		if c[C.Dead] == 0 and c[C.Stoned] == 0 and c[C.Eradicated] == 0 then
			sum = sum + Game.GetStatisticEffect(pl:GetSpeed())
			n = n + 1
		end
	end
	return n > 0 and sum / n or 0
end

local Slow   -- {Mul, Till}

local function slowMul()
	if Slow and Game.Time < Slow.Till then return Slow.Mul end
	Slow = nil
	return 1
end

-- (30.11.26) the Weak among the characters still standing
local function weakCount()
	local n = 0
	local C = const.Condition
	for i = 0, Party.count - 1 do
		local c = Party[i].Conditions
		if c[C.Dead] == 0 and c[C.Stoned] == 0 and c[C.Eradicated] == 0 and c[C.Weak] ~= 0 then
			n = n + 1
		end
	end
	return n
end
MF.PartyWeakCount = weakCount

local function weakMul()
	return max(0, 1 - weakCount() * S.WeakPerChar)
end

local function mult()
	return max(S.Min, min(S.Max, 1 + averageBonus() * S.PerPoint)) * weakMul() * slowMul()
end
MF.PartySpeedMult = mult

function MF.PartySpeedInfo()
	local ok, m = pcall(mult)
	return floor((ok and m or 1) * 100 + 0.5), slowMul() < 1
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

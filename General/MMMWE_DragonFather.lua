--[[
	MMMWE_DragonFather.lua (02.12.26) - the Power of the Dragon Father, after Heroes III's combination
	artifact: eleven parts (the nine of HoMM 3, the Dragon Ruby Gauntlet and, 03.12.26, the Dragon
	Belt), each an item of its own (ITEMS.txt 2260-2270; their own bonuses are in
	Global\ExtraArtifacts.lua).

	Worn by one character, the parts add set bonuses:
	  3 parts    Dragon's Kin: +5 to all seven stats
	  5 parts    Dragon's Will: immune to Afraid, Asleep and Paralyzed
	  all eleven Dragon's Hide: +10 to all resistances

	With all eleven worn, Ctrl + right-click on a worn part fuses them into the Power of the Dragon
	Father (again: unfuses). Fused, the parts give way to the set's own bonuses: +30 to all seven
	stats, Fire, Air, Water and Earth resistance +15, the Flame Tongue's fire (kept) and the Dragon's
	Ward: monster spells of the first seven of each school can't touch the party. The armor's and
	the crown's drawbacks are gone. Taking a part off unfuses the set.

	The crown's spell points +10% (not fused) are here too (the game's GetFullSP, 0x48DA18).
	Each part's card shows the set and how much of it its wearer has.
--]]

local MF = Merge.Functions
local Tx = MF.Text
local S = const.Stats

local D = {
	Parts = {2260, 2261, 2262, 2263, 2264, 2265, 2266, 2267, 2268, 2269, 2270},
	Kin = 3, KinStats = 5,                 -- 3 parts: +5 to the seven stats
	Will = 5,                              -- 5 parts: the immunities below
	WillImmune = {const.MonsterBonus.Afraid, const.MonsterBonus.Asleep, const.MonsterBonus.Paralyze},
	HideResist = 10,                       -- all parts: +10 to all resistances
	FusedStats = 30,                       -- fused: +30 to the seven stats
	FusedResist = 15,                      --   and Fire, Air, Water, Earth +15
	WardCircles = 7,                       --   the Ward: spells 1-7 of each school
	Crown = 2264, CrownSP = 1.1,           -- the crown's spell points
	FuseSound = 12050,
}
MF.DragonFatherSettings = D

local PART = {}
for _, n in ipairs(D.Parts) do PART[n] = true end
local ALL = #D.Parts
MF.IsDragonFatherPart = function(n) return PART[n] == true end

local SEVEN = {S.Might, S.Intellect, S.Personality, S.Endurance, S.Accuracy, S.Speed, S.Luck}
local RESIST = {}
for _, k in ipairs{"FireResistance", "AirResistance", "WaterResistance", "EarthResistance",
		"MindResistance", "BodyResistance", "SpiritResistance", "LightResistance", "DarkResistance"} do
	if S[k] then RESIST[S[k]] = true end
end
local ELEMENTS = {[S.FireResistance] = true, [S.AirResistance] = true, [S.WaterResistance] = true,
	[S.EarthResistance] = true}
local IS_SEVEN = {}
for _, k in ipairs(SEVEN) do IS_SEVEN[k] = true end

---------------------------------------------------------------------------
-- who wears what
---------------------------------------------------------------------------

local function rosterOf(pl)
	return (pl["?ptr"] - Party.PlayersArray["?ptr"]) / Party.PlayersArray[0]["?size"]
end

-- number of different parts pl wears (not broken)
local function partsWorn(pl)
	local seen, n = {}, 0
	for _, idx in pl.EquippedItems do
		if idx > 0 and idx <= pl.Items.limit then
			local it = pl.Items[idx]
			if PART[it.Number] and not it.Broken and not seen[it.Number] then
				seen[it.Number] = true
				n = n + 1
			end
		end
	end
	return n
end
MF.DragonFatherPartsWorn = partsWorn

local function fusedList()
	vars.DragonFatherFused = vars.DragonFatherFused or {}
	return vars.DragonFatherFused
end

local function isFused(roster)
	return vars and vars.DragonFatherFused and vars.DragonFatherFused[roster] == true or false
end
MF.DragonFatherFused = isFused

-- ExtraArtifacts.lua: the parts of a fused set give no bonuses of their own
function MF.ItemBonusSuppressed(roster, n)
	return PART[n] == true and isFused(roster)
end

local function recount(roster)
	if Game.CountItemBonuses then Game.CountItemBonuses(roster) end
end

local function partyFused()
	if not vars or not vars.DragonFatherFused then return false end
	for i = 0, Party.count - 1 do
		if isFused(Party.PlayersIndexes[i]) then return true end
	end
	return false
end

---------------------------------------------------------------------------
-- bonuses
---------------------------------------------------------------------------

function events.CalcStatBonusByItems(t)
	local roster = t.PlayerIndex
	local pl = t.Player or (roster and Party.PlayersArray[roster])
	if not pl or not roster then return end
	if not (IS_SEVEN[t.Stat] or RESIST[t.Stat]) then return end
	if isFused(roster) then
		if IS_SEVEN[t.Stat] then t.Result = t.Result + D.FusedStats
		elseif ELEMENTS[t.Stat] then t.Result = t.Result + D.FusedResist end
		return
	end
	local n = partsWorn(pl)
	if n >= D.Kin and IS_SEVEN[t.Stat] then t.Result = t.Result + D.KinStats end
	if n >= ALL and RESIST[t.Stat] then t.Result = t.Result + D.HideResist end
end

local WILL = {}
for _, k in ipairs(D.WillImmune) do WILL[k] = true end

function events.DoBadThingToPlayer(t)
	if not WILL[t.Thing] or t.Allow == false then return end
	local roster = t.PlayerIndex
	local pl = roster and Party.PlayersArray[roster] or t.Player
	if pl and not isFused(roster or rosterOf(pl)) and partsWorn(pl) >= D.Will then
		t.Allow = false
	end
end

-- the Dragon's Ward: a fused set keeps the lower monster spells off the whole party
function events.PlayerAttacked(t, attacker)
	if t.Handled or type(attacker) ~= "table" then return end
	local sp = attacker.Spell
	if not sp or sp < 1 or sp > 99 or not attacker.Monster then return end
	if (sp - 1) % 11 >= D.WardCircles then return end
	if not partyFused() then return end
	t.Handled = true
	Game.ShowStatusText(Tx"The Dragon's Ward turns the spell aside")
end

-- the crown's spell points (not for the class resources, MMMWE_Resources.lua answers those first)
mem.hookfunction(0x48DA18, 1, 0, function(d, def, this)
	local r = def(this)
	local ok, v = pcall(function()
		local pl, roster = MF.GetPlayerFromPtr(this)
		if not pl or isFused(roster) then return end
		local idx = pl.ItemHelm
		if idx > 0 and pl.Items[idx].Number == D.Crown and not pl.Items[idx].Broken then
			return math.floor(r * D.CrownSP)
		end
	end)
	return ok and v or r
end)

---------------------------------------------------------------------------
-- fusing: Ctrl + right-click on a worn part
---------------------------------------------------------------------------

local LastClick = 0

local function wornBy(pl, item)
	local p = item["?ptr"]
	for _, idx in pl.EquippedItems do
		if idx > 0 and idx <= pl.Items.limit and pl.Items[idx]["?ptr"] == p then return true end
	end
	return false
end

local function toggle(pl)
	local roster = rosterOf(pl)
	if isFused(roster) then
		fusedList()[roster] = nil
		recount(roster)
		evt.PlaySound{D.FuseSound}
		Game.ShowStatusText(string.format(Tx"%s unfuses the Dragon Father's set", pl.Name))
		return
	end
	local n = partsWorn(pl)
	if n < ALL then
		Game.ShowStatusText(string.format(Tx"Fusing needs all %d parts worn (%d of %d)", ALL, n, ALL))
		evt.PlaySound{358}
		return
	end
	fusedList()[roster] = true
	recount(roster)
	evt.PlaySound{D.FuseSound}
	Game.ShowStatusText(string.format(Tx"%s bears the Power of the Dragon Father!", pl.Name))
	if MF.CheerFace then MF.CheerFace(pl) end   -- (02.12.26)
	if MF.DragonFatherOnFuse then pcall(MF.DragonFatherOnFuse, pl) end   -- the quest, when it comes
end

function events.GetItemByRightClick(t)
	local it = t.Item
	if not it or not PART[it.Number] or not Keys.IsPressed(const.Keys.CTRL) then return end
	if os.clock() - LastClick < 0.5 then LastClick = os.clock() return end
	LastClick = os.clock()
	local pl = Party[math.max(Game.CurrentPlayer, 0)]
	if pl and wornBy(pl, it) then toggle(pl) end
end

-- a fused set falls apart when a part is taken off or breaks
local Clock = 0
function events.Tick()
	if os.clock() - Clock < 0.5 then return end
	Clock = os.clock()
	if not vars or not vars.DragonFatherFused then return end
	for roster in pairs(vars.DragonFatherFused) do
		local pl = Party.PlayersArray[roster]
		if pl and partsWorn(pl) < ALL then
			vars.DragonFatherFused[roster] = nil
			recount(roster)
			Game.ShowStatusText(string.format(Tx"The Dragon Father's set falls apart on %s", pl.Name))
		end
	end
end

---------------------------------------------------------------------------
-- the card: the set and how much of it the current character wears
---------------------------------------------------------------------------

local GRAY, WHITE = "\f33808", "\f00000"
local MARK = "\n\n\f00000"   -- where the set's lines start (cut off before they are written again)

function MF.DragonSetNotes(n)
	if not PART[n] then return end
	local it = Game.ItemsTxt[n]
	local text = it.Notes
	local cut = text:find(MARK, 1, true)
	if cut then text = text:sub(1, cut - 1) end
	local pl = Party[math.max(Game.CurrentPlayer, 0)]
	local worn = pl and partsWorn(pl) or 0
	local fused = pl and isFused(rosterOf(pl))
	local function line(on, s) return (on and "" or GRAY) .. s .. (on and "" or WHITE) end
	local L = {}
	if fused then
		L[1] = MARK .. Tx"Power of the Dragon Father: fused"
		L[2] = string.format(Tx"+%d to all seven stats, Fire, Air, Water and Earth Resistance +%d. Dragon's Ward: monster spells of the first %d of each school don't touch the party. Ctrl + right-click a part to unfuse.",
			D.FusedStats, D.FusedResist, D.WardCircles)
	else
		L[1] = MARK .. string.format(Tx"Power of the Dragon Father: %d of %d parts worn", worn, ALL)
		L[2] = line(worn >= D.Kin, string.format(Tx"%d parts: +%d to all seven stats", D.Kin, D.KinStats))
		L[3] = line(worn >= D.Will, string.format(Tx"%d parts: immune to Afraid, Asleep and Paralyzed", D.Will))
		L[4] = line(worn >= ALL, string.format(Tx"%d parts: +%d to all resistances; Ctrl + right-click a part to fuse them", ALL, D.HideResist))
	end
	text = text .. table.concat(L, "\n")
	if it.Notes ~= text then it.Notes = text end
end

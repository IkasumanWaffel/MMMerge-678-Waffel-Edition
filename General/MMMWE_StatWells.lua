--[[
	MMMWE_StatWells.lua (02.12.26) - MM7's wells of permanent stats give +5 instead of +2.

	The originals (map events, mm7.T.lod) gave +2 to a base stat once per character for the whole
	game (a player bit). Now each well gives +5 once per character until its map refills; after
	a refill every character may drink again. The autonote of the well is kept.

	  Might        Erathia (7out03, event 203)
	  Intellect    Deyja (7out05, 203)
	  Personality  Mount Nighon (out10, 203)
	  Endurance    Avlee (out14, 205)
	  Accuracy     Harmondale (7out02, 228)
	  Speed        Tatalia (7out13, 204)
	  Luck         Emerald Island (7out01, 114): kept as it was - 8 drinks a month for the
	               party, only for characters with base Luck below 15 - but +5 instead of +2
--]]

local MF = Merge.Functions
local Tx = MF.Text

local W = {
	Amount = 5,
	Wells = {
		["7out03.odm"] = {Event = 203, Stat = "Might",       Autonote = 264},
		["7out05.odm"] = {Event = 203, Stat = "Intellect",   Autonote = 270},
		["out10.odm"]  = {Event = 203, Stat = "Personality", Autonote = 278},
		["out14.odm"]  = {Event = 205, Stat = "Endurance",   Autonote = 286},
		["7out02.odm"] = {Event = 228, Stat = "Accuracy"},
		["7out13.odm"] = {Event = 204, Stat = "Speed",       Autonote = 283},
	},
	Luck = {Map = "7out01.odm", Event = 114, Var = 2, Drinks = 8, Below = 15},
}
MF.StatWellSettings = W

local TEXT = {
	Might       = Tx"+%d Might (Permanent)",
	Intellect   = Tx"+%d Intellect (Permanent)",
	Personality = Tx"+%d Personality (Permanent)",
	Endurance   = Tx"+%d Endurance (Permanent)",
	Accuracy    = Tx"+%d Accuracy (Permanent)",
	Speed       = Tx"+%d Speed (Permanent)",
	Luck        = Tx"+%d Luck (Permanent)",
}

-- (02.12.26) the pleased face of a character who gains something: evt.Add{"Exp", 0} plays the
-- game's own face animation (the user's line after a well drink). pl: a party member (default
-- the current one)
function MF.CheerFace(pl)
	local i
	if pl then
		for k = 0, Party.count - 1 do
			if Party[k]["?ptr"] == pl["?ptr"] then i = k break end
		end
		if not i then return end
	end
	local old = evt.Player
	pcall(function()
		if i then evt.ForPlayer(i) end
		evt.Add{"Exp", 0}
	end)
	evt.Player = old
end

local function current()
	local i = math.max(Game.CurrentPlayer, 0)
	return Party[i], Party.PlayersIndexes[i]
end

local function refreshing()
	Game.ShowStatusText(evt.str[11] ~= "" and evt.str[11] or Tx"Refreshing!")
end

-- who has drunk since the map's last refill
local function drunk()
	local t = mapvars.StatWell
	if not t or t.Refill ~= Map.LastRefillDay then
		t = {Refill = Map.LastRefillDay, Used = {}}
		mapvars.StatWell = t
	end
	return t.Used
end

local function rewriteWell(w)
	Game.MapEvtLines:RemoveEvent(w.Event)
	evt.hint[w.Event] = evt.str[4]   -- "Drink from the Well"
	evt.map[w.Event] = function()
		local pl, roster = current()
		local used = drunk()
		if not pl or used[roster] then return refreshing() end
		used[roster] = true
		local f = w.Stat .. "Base"
		pl[f] = pl[f] + W.Amount
		if w.Autonote and not Party.AutonotesBits[w.Autonote] then
			evt.Add("AutonotesBits", w.Autonote)
		end
		Game.ShowStatusText(string.format(TEXT[w.Stat], W.Amount))
		evt.Add{"Exp",0}
	end
end

-- Emerald Island's luck well: its drinks refill each month (its own refill timer, rewritten)
local function rewriteLuck(L)
	Game.MapEvtLines:RemoveEvent(L.Event)
	evt.hint[L.Event] = evt.str[4]
	local function refill()
		local month = Game.Year * 12 + Game.Month
		if mapvars.LuckWellMonth ~= month then
			mapvars.LuckWellMonth = month
			Map.Vars[L.Var] = L.Drinks
		end
	end
	refill()
	evt.map[L.Event] = function()
		refill()
		local pl = current()
		if not pl or pl.LuckBase >= L.Below or Map.Vars[L.Var] < 1 then return refreshing() end
		Map.Vars[L.Var] = Map.Vars[L.Var] - 1
		pl.LuckBase = pl.LuckBase + W.Amount
		Game.ShowStatusText(string.format(TEXT.Luck, W.Amount))
		evt.Add{"Exp",0}
	end
end

function events.AfterLoadMap()
	local name = (Map.Name or ""):lower()
	local ok, err = pcall(function()
		if W.Wells[name] then rewriteWell(W.Wells[name]) end
		if name == W.Luck.Map then rewriteLuck(W.Luck) end
	end)
	if not ok and MF.LogWarning then MF.LogWarning("MMMWE stat wells: " .. tostring(err)) end
end

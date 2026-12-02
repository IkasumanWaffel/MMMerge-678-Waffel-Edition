--[[
	MMMWE_RepHerald.lua - the town herald: Diplomacy's ways of buying back Standing (29.11.26)

	A herald (NPC 717, an unused "contest winner" row, renamed) sits in the map's town hall, or in
	its temple where there is no town hall (as the bank clerk does in banks, MMMWE_BankLoans.lua).
	Reputation.lua keeps the two tracks: Standing for each continent, the Alignment for the world,
	and each town's memory of the party's crimes there.

	  Make amends (the party's diplomat at Novice or better): pay to clear this town's memory of
	    the party's crimes: H.AmendsGold gold a point of memory, H.AmendsCut% cheaper a level of
	    Diplomacy (at most H.AmendsMaxCut%).
	  A public apology (Envoy, Grand Master): once a month on each continent, H.EnvoyStanding
	    Standing back on the continent for H.EnvoyGold gold.

	State: vars.MMMWE_Rep.Envoy = {[continent] = the day of the last apology}
--]]

local MF = Merge.Functions
local Tx = MF.Text
local floor, max, min = math.floor, math.max, math.min

local H = {
	Herald = 717, HeraldPic = 963,
	AmendsGold = 25, AmendsCut = 5, AmendsMaxCut = 75,
	EnvoyStanding = 50, EnvoyGold = 5000, EnvoyDays = 28,
}
MF.RepHeraldSettings = H

local function cont() return Merge.Vars and Merge.Vars.Continent or 1 end
local function today() return floor(Game.Time / const.Day) end

local function memory() return MF.RepMemory and MF.RepMemory(Map.MapStatsIndex) or 0 end

local function amendsCost()
	local l, m = 0, 0
	if MF.DiplomacyBest then l, m = MF.DiplomacyBest() end
	local cut = min(H.AmendsMaxCut, H.AmendsCut * l) / 100
	return max(1, floor(memory() * H.AmendsGold * (1 - cut))), m
end

local function envoyReady()
	local R = MF.ReputationStore and MF.ReputationStore()
	if not R then return false end
	R.Envoy = R.Envoy or {}
	local last = R.Envoy[cont()]
	return not last or today() - last >= H.EnvoyDays, R
end

---------------------------------------------------------------------------
-- the herald
---------------------------------------------------------------------------

local function prepareHerald()
	local npc = Game.NPC[H.Herald]
	local name = Tx"Town Herald"
	if npc.Name ~= name then npc.Name = name end
	npc.Pic = H.HeraldPic
	for i = 0, 5 do npc.Events[i] = 0 end
end

local function isTownHall(house)
	local t = Game.Houses[house].Type
	return t == const.HouseType["Town Hall"] or const.HouseTypeInv[t] == "Town Hall"
end

-- (29.11.26) a house shows at most H.MaxInHouse people: the game crashes past that (Free
-- Haven's High Council has six already; reported by liam0014)
H.MaxInHouse = 6

local function peopleIn(house)
	local n = 0
	for i, npc in Game.NPC do
		if i ~= H.Herald and npc.House == house then n = n + 1 end
	end
	return n
end

---------------------------------------------------------------------------
-- (30.11.26) Free Haven: the High Council is full and the temple lies in ruins until the
-- party rebuilds it (MM6's priest promotion: QBit 1130 rebuilt, 1129 the quest still open,
-- 1131 the chalice quest after it; Maps/outc2.lua). Till then the herald lives in the house
-- shaped like a guild by the water that has no door of its own (model "magic richW_1"):
-- its door gets event FH.Event and leads into house FH.House (a spare "Placeholder" row of
-- 2DEvents.txt, named and pictured here). Then he moves to Temple Stone.
local FH = {Map = "outc2.odm", House = 743, Event = 400, Model = "magic richW_1", Facet = 56,
	DoorTexture = "gbdor", Picture = 439, Temple = 326}
H.FreeHaven = FH

local function freeHavenTempleOpen()
	local Q = Party.QBits
	return Q[1131] or (Q[1130] and not Q[1129]) or false
end

local function freeHavenDoor(on)
	for _, m in Map.Models do
		if m.Name == FH.Model then
			local door = m.Facets[FH.Facet]
			if not door or (door.BitmapId >= 0 and Game.BitmapsLod.Bitmaps[door.BitmapId].Name:lower() ~= FH.DoorTexture) then
				door = nil
				for _, f in m.Facets do
					if f.BitmapId >= 0 and Game.BitmapsLod.Bitmaps[f.BitmapId].Name:lower() == FH.DoorTexture then door = f break end
				end
			end
			if door then
				door.Event = on and FH.Event or 0
				if on then door.Bits = bit.bor(door.Bits, 0x02000000) end   -- triggered by a click
			end
			return
		end
	end
end

local function freeHavenHouse()
	if freeHavenTempleOpen() then
		freeHavenDoor(false)
		return peopleIn(FH.Temple) < H.MaxInHouse and FH.Temple or nil
	end
	local h = Game.Houses[FH.House]
	h.Name = Tx"Herald's House"
	h.Picture = FH.Picture
	evt.house[FH.Event] = FH.House
	evt.map[FH.Event] = function() evt.EnterHouse{FH.House} end
	freeHavenDoor(true)
	return FH.House
end

-- the town halls first, then the temples; the first with room
local function mapHouse()
	if (Map.Name or ""):lower() == FH.Map then return freeHavenHouse() end
	local halls, temples = {}, {}
	for i, v in Game.HousesExtra do
		if v.Map == Map.MapStatsIndex then
			if isTownHall(i) then halls[#halls + 1] = i
			elseif Game.Houses[i].Type == const.HouseType.Temple then temples[#temples + 1] = i end
		end
	end
	for _, list in ipairs{halls, temples} do
		for _, h in ipairs(list) do
			if peopleIn(h) < H.MaxInHouse then return h end
		end
	end
end

local function placeHerald(house)
	if not house then
		-- no room anywhere on this map: out of the house he sat in, wherever that was
		if Game.NPC[H.Herald].House ~= 0 then evt.MoveNPC{H.Herald, 0} end
		return
	end
	prepareHerald()
	if Game.NPC[H.Herald].House ~= house then evt.MoveNPC{H.Herald, house} end
end

function events.LoadMap()
	local ok, err = pcall(function() placeHerald(mapHouse()) end)
	if not ok and MF.LogWarning then MF.LogWarning("MMMWE town herald: " .. tostring(err)) end
end

Greeting{
	Name = "MMMWE_RepHerald_Greet",
	NPC = H.Herald,
	GetGreeting = function()
		local s = Tx"\"Hear ye! What this town says of you, it says to me first.\""
		local m = memory()
		if m > 0 then
			s = s .. "\n\n" .. string.format(Tx"The town still talks of your crimes here (%d).", floor(m + 0.5))
		end
		if MF.RepStanding and MF.RepAlignmentWord then
			s = s .. "\n\n" .. string.format(Tx"Standing on this continent: %d. Alignment: %s (%d).",
				floor(MF.RepStanding() + 0.5), MF.RepAlignmentWord(), floor(MF.RepAlignment() + 0.5))
		end
		return s
	end,
}

Quest{
	Name = "MMMWE_RepHerald_Amends",
	NPC = H.Herald,
	Slot = 0,
	Quest = false,
	CanShow = function()
		local _, m = amendsCost()
		return memory() > 0 and m >= 1
	end,
	GetTopic = function() return string.format(Tx"Make amends (%d gold)", (amendsCost())) end,
	Execute = function(t)
		local cost = amendsCost()
		if Party.Gold < cost then
			Message(string.format(Tx"\"Amends cost %d gold, friend, and you don't have it.\"", cost))
			return
		end
		Party.Gold = Party.Gold - cost
		local R = MF.ReputationStore()
		R.Memory[Map.MapStatsIndex] = nil
		if MF.ReputationRecalc then MF.ReputationRecalc(true) end
		local _, _, who = MF.DiplomacyBest()
		evt.Add{"Exp", 0}   -- (02.12.26) a pleased face
		Message(string.format(Tx"[%s pays the injured, says the right words in the right ears.] \"Consider it forgotten. This town, at least, will.\"", who and who.Name or Tx"Your diplomat"))
	end,
}

Quest{
	Name = "MMMWE_RepHerald_Envoy",
	NPC = H.Herald,
	Slot = 1,
	Quest = false,
	CanShow = function()
		local _, m = 0, 0
		if MF.DiplomacyBest then _, m = MF.DiplomacyBest() end
		return m >= 4 and (MF.RepStanding and MF.RepStanding() > -500) and envoyReady()
	end,
	GetTopic = function() return string.format(Tx"A public apology (%d gold)", H.EnvoyGold) end,
	Execute = function(t)
		local ready, R = envoyReady()
		if not ready then return end
		if Party.Gold < H.EnvoyGold then
			Message(string.format(Tx"\"Proclamations cost %d gold to cry in every square, and you don't have it.\"", H.EnvoyGold))
			return
		end
		Party.Gold = Party.Gold - H.EnvoyGold
		R.Envoy[cont()] = today()
		MF.RepDeed("Standing", -H.EnvoyStanding, {Source = 3})
		local _, _, who = MF.DiplomacyBest()
		evt.Add{"Exp", 0}   -- (02.12.26)
		Message(string.format(Tx"[The herald cries %s's apology and the party's gifts in every town of the land.] \"They'll be talking of your good grace for a month, mark me.\"", who and who.Name or Tx"your diplomat"))
	end,
}

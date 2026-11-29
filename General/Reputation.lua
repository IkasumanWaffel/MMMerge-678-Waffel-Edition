local LogId = "Reputation"
local Log = Log
Log(Merge.Log.Info, "Init started: %s", LogId)
local MF, MM, MO, MT, MV = Merge.Functions, Merge.ModSettings, Merge.Offsets, Merge.Tables, Merge.Vars

local abs, ceil, floor, max, min = math.abs, math.ceil, math.floor, math.max, math.min
local asmpatch, asmproc, autohook, autohook2 = mem.asmpatch, mem.asmproc, mem.autohook, mem.autohook2
local hook, nop2, u4 = mem.hook, mem.nop2, mem.u4
local strlen, strsplit = string.len, string.split
local function Tx(s) return MF.Text and MF.Text(s) or s end

local ContSet
local rep_set
local NewCode

local function ProcessReputationTxt()
	local table_file = "Data/Tables/Reputation.txt"
	local header1 = "# World\9Note\9WorldLimUp\9WorldLimBot\9WorldDecMult"
		.. "\9WorldDecFlat\9WorldDecMin\9WorldDec2Mult\9WorldDec2Flat"
		.. "\9WorldDec2Min\9WorldDecLimUp\9WorldDecLimBot"
		.. "\9DonateWorldLim\9DonateWorldNegLim"
	local header2 = "# Cont\9Note\9WorldRep\9ContRep\9MapRep\9WorldGain"
		.. "\9ContGain\9MapGain\9RepGuards\9RepShops\9RepNPC\9LimUp"
		.."\9LimBot\9ContLimUp\9ContLimBot\9MapLimUp\9MapLimBot"
		.. "\9ContDecMult\9ContDecFlat\9ContDecMin\9ContDec2Mult"
		.. "\9ContDec2Flat\9ContDec2Min\9ContDecLimUp\9ContDecLimBot"
		.. "\9MapDecMult\9MapDecFlat\9MapDecMin\9MapDec2Mult"
		.. "\9MapDec2Flat\9MapDec2Min\9MapDecLimUp\9MapDecLimBot"
		.. "\9TradeMult\9DonateCostMult\9DonateMod\9DonateNegMod"
		.. "\9DonateLim\9DonateNegLim\9DonateNegLim2\9DonateMapLim"
		.. "\9DonateMapNegLim\9DonateMapNegLim2\9DonateContLim"
		.. "\9DonateContNegLim\9DonateContNegLim2\9DonateWorldGain"
		.. "\9DonateContGain\9DonateMapGain\9DonateSpells\9Ranks"
		.. "\9BHWorldGain\9BHContGain\9BHMapGain\9PenKillPeas"
		.. "\9PenKillGuard\9FineKillPeasFlat\9FineKillGuardFlat"
		.. "\9FineKillPeasLvlMult\9FineKillGuardLvlMult"
		.. "\9FineKillPeasRepMult\9FineKillGuardRepMult\9PenStealSShop"
		.. "\9PenStealSPeas\9PenStealSGuard\9PenStealUShop"
		.. "\9PenStealUPeas\9PenStealUGuard\9PenStealCShop"
		.. "\9PenStealCPeas\9PenStealCGuard\9FineStealCShop"
		.. "\9FineStealCPeas\9FineStealCGuard\9BegPen\9BribePen"
		.. "\9ThreatPen\9BegFailPen\9BribeFailPen\9ThreatFailPen"
	local header3 = "# Map\9Note\9WorldRep\9ContRep\9MapRep\9WorldGain"
		.. "\9ContGain\9MapGain\9RepGuards\9RepShops\9RepNPC\9LimUp"
		.. "\9LimBot\9MapLimUp\9MapLimBot\9MapDecMult\9MapDecFlat"
		.. "\9MapDecMin\9MapDec2Mult\9MapDec2Flat\9MapDec2Min"
		.. "\9MapDecLimUp\9MapDecLimBot\9TradeMult\9DonateCostMult"
		.. "\9DonateMod\9DonateNegMod\9DonateLim\9DonateNegLim"
		.. "\9DonateNegLim2\9DonateMapLim\9DonateMapNegLim"
		.. "\9DonateMapNegLim2\9DonateWorldGain\9DonateContGain"
		.. "\9DonateMapGain\9DonateSpells\9Ranks\9BHWorldGain"
		.. "\9BHContGain\9BHMapGain\9PenKillPeas\9PenKillGuard"
		.. "\9FineKillPeasFlat\9FineKillGuardFlat\9FineKillPeasLvlMult"
		.. "\9FineKillGuardLvlMult\9FineKillPeasRepMult"
		.. "\9FineKillGuardRepMult\9PenStealSShop\9PenStealSPeas"
		.. "\9PenStealSGuard\9PenStealUShop\9PenStealUPeas"
		.. "\9PenStealUGuard\9PenStealCShop\9PenStealCPeas"
		.. "\9PenStealCGuard\9FineStealCShop\9FineStealCPeas"
		.. "\9FineStealCGuard\9BegPen\9BribePen\9ThreatPen\9BegFailPen"
		.. "\9BribeFailPen\9ThreatFailPen"

	MT.Reputation = MT.Reputation or {}
	MT.Reputation.Worlds = MT.Reputation.Worlds or {}
	MT.Reputation.Continents = MT.Reputation.Continents or {}
	MT.Reputation.Maps = MT.Reputation.Maps or {}
	local rep_txt = io.open(table_file, "r")
	if not rep_txt then
		Log(Merge.Log.Warning, "No Reputation.txt found, creating one.")
		rep_txt = io.open(table_file, "w")
		rep_txt:write(header1 .. "\n")
		rep_txt:write("1\9Enroth\9\9\9\n\n")
		rep_txt:write(header2 .. "\n")
		rep_txt:write("1\9Jadame\n")
		rep_txt:write("2\9Antagarich\n")
		rep_txt:write("3\9Enroth\n")
		rep_txt:write("4\9Between Time\n\n")
		rep_txt:write(header3 .. "\n")
		MT.Reputation.Worlds[1] = {}
		MT.Reputation.Continents[1] = {}
		MT.Reputation.Continents[2] = {}
		MT.Reputation.Continents[3] = {}
		MT.Reputation.Continents[4] = {}
	else
		local iter = rep_txt:lines()
		if iter() ~= header1 then
			Log(Merge.Log.Error, "Reputation.txt first header differs from expected one, table is ignored. Regenerate or fix it.")
			io.close(rep_txt)
			return false
		end
		local line_num = 1
		local eff_lines_w = 0
		local eff_lines_c = 0
		local eff_lines_m = 0
		for line in iter do
			line_num = line_num + 1
			local words = strsplit(line, "\9")
			if not words[1] or strlen(words[1]) == 0 then
				Log(Merge.Log.Info, "Reputation.txt line %d first field is empty, end worlds reputation block",
					line_num)
				break
			end
			local world = tonumber(words[1])
			if not world then
				Log(Merge.Log.Warning,
					"Reputation.txt line %d first field is not a number. Ignoring line.",
					line_num)
			else
				MT.Reputation.Worlds[world] = {
					WorldLimUp = tonumber(words[3]),
					WorldLimBot = tonumber(words[4]),
					WorldDecMult = tonumber(words[5]),
					WorldDecFlat = tonumber(words[6]),
					WorldDecMin = tonumber(words[7]),
					WorldDec2Mult = tonumber(words[8]),
					WorldDec2Flat = tonumber(words[9]),
					WorldDec2Min = tonumber(words[10]),
					WorldDecLimUp = tonumber(words[11]),
					WorldDecLimBot = tonumber(words[12]),
					DonateWorldLim = tonumber(words[13]),
					DonateWorldNegLim = tonumber(words[14]),
				}
				eff_lines_w = eff_lines_w + 1
			end
		end
		if iter() ~= header2 then
			Log(Merge.Log.Error, "Reputation.txt second header differs from expected one, table is ignored. Regenerate or fix it.")
			io.close(rep_txt)
			return false
		end
		line_num = line_num + 1
		for line in iter do
			line_num = line_num + 1
			local words = strsplit(line, "\9")
			if not words[1] or strlen(words[1]) == 0 then
				Log(Merge.Log.Info, "Reputation.txt line %d first field is empty, end continents reputation block",
					line_num)
				break
			end
			local cont = tonumber(words[1])
			if not cont then
				Log(Merge.Log.Warning,
					"Reputation.txt line %d first field is not a number. Ignoring line.",
					line_num)
			else
				MT.Reputation.Continents[cont] = {
					UseRep = (MF.NeSettingNum(words[3], 0) or MF.NeSettingNum(words[4], 0)
						or MF.NeSettingNum(words[5], 0)) and true,
					RepWorld = tonumber(words[3]),
					RepCont = tonumber(words[4]),
					RepMap = tonumber(words[5]),
					WorldGain = tonumber(words[6]),
					ContGain = tonumber(words[7]),
					MapGain = tonumber(words[8]),
					RepGuards = tonumber(words[9]),
					RepShops = tonumber(words[10]),
					RepNPC = words[11] == "x",
					LimUp = tonumber(words[12]),
					LimBot = tonumber(words[13]),
					ContLimUp = tonumber(words[14]),
					ContLimBot = tonumber(words[15]),
					MapLimUp = tonumber(words[16]),
					MapLimBot = tonumber(words[17]),
					ContDecMult = tonumber(words[18]),
					ContDecFlat = tonumber(words[19]),
					ContDecMin = tonumber(words[20]),
					ContDec2Mult = tonumber(words[21]),
					ContDec2Flat = tonumber(words[22]),
					ContDec2Min = tonumber(words[23]),
					ContDecLimUp = tonumber(words[24]),
					ContDecLimBot = tonumber(words[25]),
					MapDecMult = tonumber(words[26]),
					MapDecFlat = tonumber(words[27]),
					MapDecMin = tonumber(words[28]),
					MapDec2Mult = tonumber(words[29]),
					MapDec2Flat = tonumber(words[30]),
					MapDec2Min = tonumber(words[31]),
					MapDecLimUp = tonumber(words[32]),
					MapDecLimBot = tonumber(words[33]),
					TradeMult = tonumber(words[34]),
					DonateCMult = tonumber(words[35]),
					DonateMod = tonumber(words[36]),
					DonateNegMod = tonumber(words[37]),
					DonateLim = tonumber(words[38]),
					DonateNegLim = tonumber(words[39]),
					DonateNegLim2 = tonumber(words[40]),
					DonateMapLim = tonumber(words[41]),
					DonateMapNegLim = tonumber(words[42]),
					DonateMapNegLim2 = tonumber(words[43]),
					DonateContLim = tonumber(words[44]),
					DonateContNegLim = tonumber(words[45]),
					DonateContNegLim2 = tonumber(words[46]),
					DonateWorldGain = tonumber(words[47]),
					DonateContGain = tonumber(words[48]),
					DonateMapGain = tonumber(words[49]),
					DonateSpells = tonumber(words[50]),
					RepRanks = tonumber(words[51]),
					BHWorldGain = tonumber(words[52]),
					BHContGain = tonumber(words[53]),
					BHMapGain = tonumber(words[54]),
					PenKillPeas = tonumber(words[55]),
					PenKillGuard = tonumber(words[56]),
					FineKillPeasFlat = tonumber(words[57]),
					FineKillGuardFlat = tonumber(words[58]),
					FineKillPeasLvlMult = tonumber(words[59]),
					FineKillGuardLvlMult = tonumber(words[60]),
					FineKillPeasRepMult = tonumber(words[61]),
					FineKillGuardRepMult = tonumber(words[62]),
					PenStealSShop = tonumber(words[63]),
					PenStealSPeas = tonumber(words[64]),
					PenStealSGuard = tonumber(words[65]),
					PenStealUShop = tonumber(words[66]),
					PenStealUPeas = tonumber(words[67]),
					PenStealUGuard = tonumber(words[68]),
					PenStealCShop = tonumber(words[69]),
					PenStealCPeas = tonumber(words[70]),
					PenStealCGuard = tonumber(words[71]),
					FineStealCShop = tonumber(words[72]),
					FineStealCPeas = tonumber(words[73]),
					FineStealCGuard = tonumber(words[74]),
					BegPen = tonumber(words[75]),
					BribePen = tonumber(words[76]),
					ThreatPen = tonumber(words[77]),
					BegFailPen = tonumber(words[78]),
					BribeFailPen = tonumber(words[79]),
					ThreatFailPen = tonumber(words[80])
				}
				eff_lines_c = eff_lines_c + 1
			end
		end
		if iter() ~= header3 then
			Log(Merge.Log.Error, "Reputation.txt third header differs from expected one, table is ignored. Regenerate or fix it.")
			io.close(rep_txt)
			return false
		end
		line_num = line_num + 1
		for line in iter do
			line_num = line_num + 1
			local words = strsplit(line, "\9")
			if not words[1] or strlen(words[1]) == 0 then
				Log(Merge.Log.Info, "Reputation.txt line %d first field is empty, end maps reputation block",
					line_num)
				break
			end
			local map1 = tonumber(words[1])
			if not map1 then
				Log(Merge.Log.Warning,
					"Reputation.txt line %d first field is not a number. Ignoring line.",
					line_num)
			else
				MT.Reputation.Maps[map1] = {
					UseRep = (MF.NeSettingNum(words[3], 0) or MF.NeSettingNum(words[4], 0)
						or MF.NeSettingNum(words[5], 0)) and true,
					RepWorld = tonumber(words[3]),
					RepCont = tonumber(words[4]),
					RepMap = tonumber(words[5]),
					WorldGain = tonumber(words[6]),
					ContGain = tonumber(words[7]),
					MapGain = tonumber(words[8]),
					RepGuards = tonumber(words[9]),
					RepShops = tonumber(words[10]),
					RepNPC = words[11] == "x",
					LimUp = tonumber(words[12]),
					LimBot = tonumber(words[13]),
					MapLimUp = tonumber(words[14]),
					MapLimBot = tonumber(words[15]),
					MapDecMult = tonumber(words[16]),
					MapDecFlat = tonumber(words[17]),
					MapDecMin = tonumber(words[18]),
					MapDec2Mult = tonumber(words[19]),
					MapDec2Flat = tonumber(words[20]),
					MapDec2Min = tonumber(words[21]),
					MapDecLimUp = tonumber(words[22]),
					MapDecLimBot = tonumber(words[23]),
					TradeMult = tonumber(words[24]),
					DonateCMult = tonumber(words[25]),
					DonateMod = tonumber(words[26]),
					DonateNegMod = tonumber(words[27]),
					DonateLim = tonumber(words[28]),
					DonateNegLim = tonumber(words[29]),
					DonateNegLim2 = tonumber(words[30]),
					DonateMapLim = tonumber(words[31]),
					DonateMapNegLim = tonumber(words[32]),
					DonateMapNegLim2 = tonumber(words[33]),
					DonateWorldGain = tonumber(words[34]),
					DonateContGain = tonumber(words[35]),
					DonateMapGain = tonumber(words[36]),
					DonateSpells = tonumber(words[37]),
					RepRanks = tonumber(words[38]),
					BHWorldGain = tonumber(words[39]),
					BHContGain = tonumber(words[40]),
					BHMapGain = tonumber(words[41]),
					PenKillPeas = tonumber(words[42]),
					PenKillGuard = tonumber(words[43]),
					FineKillPeasFlat = tonumber(words[44]),
					FineKillGuardFlat = tonumber(words[45]),
					FineKillPeasLvlMult = tonumber(words[46]),
					FineKillGuardLvlMult = tonumber(words[47]),
					FineKillPeasRepMult = tonumber(words[48]),
					FineKillGuardRepMult = tonumber(words[49]),
					PenStealSShop = tonumber(words[50]),
					PenStealSPeas = tonumber(words[51]),
					PenStealSGuard = tonumber(words[52]),
					PenStealUShop = tonumber(words[53]),
					PenStealUPeas = tonumber(words[54]),
					PenStealUGuard = tonumber(words[55]),
					PenStealCShop = tonumber(words[56]),
					PenStealCPeas = tonumber(words[57]),
					PenStealCGuard = tonumber(words[58]),
					FineStealCShop = tonumber(words[59]),
					FineStealCPeas = tonumber(words[60]),
					FineStealCGuard = tonumber(words[61]),
					BegPen = tonumber(words[62]),
					BribePen = tonumber(words[63]),
					ThreatPen = tonumber(words[64]),
					BegFailPen = tonumber(words[65]),
					BribeFailPen = tonumber(words[66]),
					ThreatFailPen = tonumber(words[67])
				}
				eff_lines_m = eff_lines_m + 1
			end
		end
	end
	io.close(rep_txt)
end

---------------------------------------
-- Base functions
local function reputation_read()
	return mem.call(0x47603F)
end
NPCFollowers.GetPartyReputation = reputation_read
MF.GetReputation = reputation_read
MF.ReputationRead = reputation_read
local GetPartyReputation = reputation_read

MO.ReputationWrite = asmproc([[
cmp dword ptr [0x6F39A0], 2
mov eax, 0x6CF09C
jz @outdoor
mov eax, 0x6F3CCC
@outdoor:
add eax, 8
mov dword ptr [eax], ecx
retn]])

local function reputation_write(value)
	mem.call(MO.ReputationWrite, 1, value)
end
MF.ReputationWrite = reputation_write

-- Scope: 0 - local; 1 - map; 2 - continent; 3 - world
local function reputation_set(value, source, scope, target)
	Log(Merge.Log.Info, "%s: ReputationSet [%d:%d] %f, source %d", LogId, scope or -1, target or -1, value, source or -1)
	if not scope or scope == 0 then
		reputation_write(value)
	elseif scope == 1 then
		if not target then return end
		local src = MT.Reputation.Maps[target] or MT.Reputation.Continents[MF.GetContinent(target)]
		local lb, lu = src.MapLimBot, src.MapLimUp
		value = max(min(value, lu), lb)
		vars.GlobalReputation.Maps[target] = value
	elseif scope == 2 then
		if not target then return end
		local rep = vars.GlobalReputation.Continents[target] or 0
		local src = MT.Reputation.Continents[target]
		local lb, lu = src.ContLimBot, src.ContLimUp
		value = max(min(value, lu), lb)
		vars.GlobalReputation.Continents[target] = value
	elseif scope == 3 then
		if not target then return end
		local rep = vars.GlobalReputation.Worlds[target] or 0
		local src = MT.Reputation.Worlds[target]
		local lb, lu = src.WorldLimBot, src.WorldLimUp
		value = max(min(value, lu), lb)
		vars.GlobalReputation.Worlds[target] = value
	else
	end
end

---------------------------------------
-- (29.11.26, Waffel Edition) two tracks (the reputation overhaul):
--   Standing: law and order, one value for each continent (crimes raise it, good works lower it,
--     it fades towards +-StandFloor);
--   Alignment: Light (-) or Dark (+), one value for the whole world (path choices, promotions and
--     sided quests; it doesn't fade);
--   the town's memory: what the party's crimes in that town cost, fading by MemoryWeekly a week.
-- Both kept on a ten times finer scale (-500..500, ranks every 50); the game reads
--   (Standing + memory - half the Alignment x the map's side) / 10,
-- written where it keeps its reputation, so prices, guards, ranks and the bank work as before.
-- Higher is worse (or Dark), as in the game. The map sides: Data/Tables/Reputation sides.txt.
-- Reputation changes from the maps' and global events (evt.Add "Reputation" and the like,
-- ExtEvt.lua) go to Standing (x10), unless the event is listed in
-- Data/Tables/Reputation deeds.txt: then its own track and amount replace them.
-- State: vars.MMMWE_Rep = {Standing = {[cont]}, Alignment, Memory = {[map]}, Debt = {[cont]}, Once}
local REP = {
	Scale = 10, Lim = 500, MemoryLim = 500,
	StandFloor = 50,            -- fading stops at +-50
	MemoryWeekly = 10,          -- the town's memory fades by 10 a week
	SideShare = 0.5,            -- half the Alignment x the map's side
	AlignmentCut = {[2] = 0.25, [3] = 0.5, [4] = 1},  -- Diplomacy: the other side's maps hold it less
	DonateStanding = -5, DonateStandingLim = -50,     -- a temple donation, down to -50
	DonateAlignment = 5, DonateAlignmentLim = 50,     -- a Light / Dark temple's, to -+50
	DoorsShut = 200,            -- the other side's temples and guilds close (rank 4)
}
MF.ReputationTracks = REP

-- kept for other scripts: the dark side's maps (Side 1 below)
local DARK_MAPS = {
	["out06.odm"] = true, ["d19.blv"] = true,
	["7out05.odm"] = true, ["7d26.blv"] = true, ["t04.blv"] = true,
	["t02.blv"] = true, ["d03.blv"] = true, ["d04.blv"] = true,
	["out10.odm"] = true,
	["6t1.blv"] = true, ["6t6.blv"] = true, ["6t7.blv"] = true,
	["cd3.blv"] = true,
}
MF.ReputationDarkMaps = DARK_MAPS
local function dark_map()
	return DARK_MAPS[string.lower(Map.Name or "")] or false
end
MF.ReputationDarkMap = dark_map

-- the daily fading of Standing (in the game's units: 1 point every BadDays / GoodDays days, to
-- BadFloor / GoodFloor); MMMWE_Diplomacy.lua changes the days for the party's diplomat
local DECAY = {BadDays = 28, BadFloor = 5, GoodDays = 56, GoodFloor = -5}
local reputation_decay   -- below (the daily fading)
MF.ReputationDecay = DECAY

---------------------------------------
-- the map sides and the deeds (Data/Tables)
local SIDES, DEEDS = {}, {}
for k in pairs(DARK_MAPS) do SIDES[k] = 1 end

local function load_tables()
	local f = io.open("Data/Tables/Reputation sides.txt", "r")
	if f then
		for line in f:lines() do
			local name, side = line:match("^([^#\t][^\t]*)\t([%-%d%.]+)")
			if name and tonumber(side) then SIDES[name:lower()] = tonumber(side) end
		end
		f:close()
	else
		Log(Merge.Log.Warning, "%s: no Reputation sides.txt, only the dark maps take a side", LogId)
	end
	f = io.open("Data/Tables/Reputation deeds.txt", "r")
	if f then
		local n = 0
		for line in f:lines() do
			local w = strsplit(line:gsub("\r$", ""), "\9")
			if w[1] == "global.evt" and tonumber(w[2]) and (w[5] == "Standing" or w[5] == "Alignment") then
				local amount = tonumber((w[6] or ""):match("^[+]?(%-?%d+)"))
				if amount then
					DEEDS[tonumber(w[2])] = {Track = w[5], Amount = amount, Deed = w[3]}
					n = n + 1
				end
			end
		end
		f:close()
		Log(Merge.Log.Info, "%s: %d deeds from Reputation deeds.txt", LogId, n)
	else
		Log(Merge.Log.Warning, "%s: no Reputation deeds.txt, events' reputation goes to Standing", LogId)
	end
end
MF.ReputationSides, MF.ReputationDeeds = SIDES, DEEDS

local function map_side(name)
	return SIDES[string.lower(name or Map.Name or "")] or 0
end
MF.ReputationMapSide = map_side

local function map_name(index)
	local ok, name = pcall(function() return Game.MapStats[index].FileName end)
	return ok and name or nil
end

---------------------------------------
-- the state
local function rep_store()
	local R = vars.MMMWE_Rep
	if not R then
		R = {Standing = {}, Alignment = 0, Memory = {}, Debt = {}, Once = {}}
		vars.MMMWE_Rep = R
	end
	R.Standing, R.Memory, R.Debt, R.Once = R.Standing or {}, R.Memory or {}, R.Debt or {}, R.Once or {}
	R.Alignment = R.Alignment or 0
	return R
end
MF.ReputationStore = rep_store

local function clamp(v, lim) return max(-lim, min(lim, v)) end

function MF.RepStanding(cont) return rep_store().Standing[cont or MV.Continent] or 0 end
function MF.RepAlignment() return rep_store().Alignment end
function MF.RepMemory(map) return rep_store().Memory[map or MV.Map] or 0 end

-- -5..5: the Alignment's rank (- Light, + Dark), one every 50
local function alignment_rank(a)
	a = a or rep_store().Alignment
	local r = min(5, floor(abs(a) / 50))
	return a < 0 and -r or r
end
MF.RepAlignmentRank = alignment_rank

local ALIGN_WORDS = {[-2] = "Light", [-1] = "leaning Light", [0] = "Neutral", [1] = "leaning Dark", [2] = "Dark"}
function MF.RepAlignmentWord(a)
	a = a or rep_store().Alignment
	local r = alignment_rank(a)
	local k = r <= -4 and -2 or r <= -1 and -1 or r >= 4 and 2 or r >= 1 and 1 or 0
	return Tx(ALIGN_WORDS[k])
end

-- the diplomat's share taken off the other side's hold (Expert and up)
local function alignment_cut()
	local m = MF.DiplomacyMastery and MF.DiplomacyMastery() or 0
	return REP.AlignmentCut[min(m, 4)] or 0
end

-- what the map sees, x10
local function seen10(mapIndex, cont, name)
	local R = rep_store()
	mapIndex, cont = mapIndex or MV.Map, cont or MV.Continent
	local term = -REP.SideShare * R.Alignment * map_side(name)
	if term > 0 then term = term * (1 - alignment_cut()) end
	return (R.Standing[cont] or 0) + (R.Memory[mapIndex] or 0) + term
end
MF.ReputationSeen10 = seen10

local function reputation_recalc(save)
	local src = MT.Reputation.Maps[MV.Map] or MT.Reputation.Continents[MV.Continent]
	if not src or not src.UseRep then return end
	local old = reputation_read()
	local v = seen10() / REP.Scale
	v = v >= 0 and floor(v + 0.5) or -floor(-v + 0.5)
	local res = max(min(v, src.LimUp or 50), src.LimBot or -50)
	if save then
		reputation_write(res)
	end
	return res, old
end
MF.ReputationRecalc = reputation_recalc

local function changed(new, old)
	if new and old and new ~= old then
		events.call("ReputationChanged", {CurrentValue = new, PreviousValue = old})
	end
	return new, old
end

---------------------------------------
-- a deed: track "Standing" or "Alignment", amount x10 (+ worse / Dark, - better / Light)
-- opt: Cont (Standing's continent), Crime (also the town's memory and the crime debt), Map (the
-- town for that), NoSoften (no Diplomacy cut on bad Standing), Once (a key: only the first time)
local function rep_deed(track, amount, opt)
	opt = opt or {}
	amount = tonumber(amount) or 0
	if amount == 0 then return end
	local R = rep_store()
	if opt.Once then
		if R.Once[opt.Once] then return end
		R.Once[opt.Once] = true
	end
	local t = {Track = track, Amount = amount, Opt = opt}
	events.call("ReputationDeed", t)
	track, amount = t.Track, t.Amount
	if track == "Alignment" then
		R.Alignment = clamp(R.Alignment + amount, REP.Lim)
	else
		if amount > 0 and not opt.NoSoften and MF.DiplomacyPenaltyPct then
			amount = amount * (1 - MF.DiplomacyPenaltyPct() / 100)
		end
		local c = opt.Cont or MV.Continent
		R.Standing[c] = clamp((R.Standing[c] or 0) + amount, REP.Lim)
		if opt.Crime and amount > 0 then
			local m = opt.Map or MV.Map
			R.Memory[m] = min(REP.MemoryLim, (R.Memory[m] or 0) + amount)
			R.Debt[c] = (R.Debt[c] or 0) + amount
		end
	end
	Log(Merge.Log.Info, "%s: deed %s %+.1f -> Standing %.1f, Alignment %.1f", LogId, track, amount,
		R.Standing[opt.Cont or MV.Continent] or 0, R.Alignment)
	if MV.Map then return changed(reputation_recalc(true)) end
end
MF.RepDeed = rep_deed

-- console: Merge.Functions.RepInfo()
function MF.RepInfo()
	local R = rep_store()
	return string.format("Standing %.0f / %.0f / %.0f, Alignment %.0f (%s), memory here %.0f, side %.1f, seen %.0f (game %d)",
		R.Standing[1] or 0, R.Standing[2] or 0, R.Standing[3] or 0, R.Alignment, MF.RepAlignmentWord(),
		R.Memory[MV.Map] or 0, map_side(), seen10(), reputation_read())
end

-- a fine paid or a sentence served: half of what the crimes cost comes back, the town forgets
function MF.RepCrimePaid(cont, mapIndex)
	local R = rep_store()
	cont = cont or MV.Continent
	local d = R.Debt[cont] or 0
	if d > 0 then R.Standing[cont] = clamp((R.Standing[cont] or 0) - d / 2, REP.Lim) end
	R.Debt[cont] = 0
	R.Memory[mapIndex or MV.Map] = nil
	return changed(reputation_recalc(true))
end

-- the event running now (ExtEvt.lua's reputation hooks ask): its command's event number,
-- 0x7FFF for Lua's own evt calls; global or map
local GEI = offsets and offsets.GlobalEventInfo or 0x5DB750
local CurEvtCmd = mem.StaticAlloc(4)
mem.u4[CurEvtCmd] = 0
mem.asmhook(0x443895, "mov dword ptr [" .. CurEvtCmd .. "], esi")
local function current_event()
	local p = mem.u4[CurEvtCmd]
	if p == 0 then return end
	local ok, id = pcall(function() return mem.u2[p + 1] end)
	if not ok then return end
	return id, mem.u4[GEI] ~= 0
end
MF.ReputationCurrentEvent = current_event

local lastDeedEvt, lastDeedTime
-- Source: 1 - bounty hunt; 2 - evt; 3 - script
-- Scope: 0 - local; 1 - map (the town's memory); 2 - continent; 3 - world (as 0)
-- value: the game's units (x10 here), + worse, - better
local function reputation_add(value, source, scope, target, norecalc)
	Log(Merge.Log.Info, "%s: ReputationAdd [%d:%d] %f, source %d", LogId, scope or -1, target or -1, value, source or -1)
	if source == 2 then
		local id, global = current_event()
		local deed = id and global and DEEDS[id]
		if deed then
			-- one deed for the event, however many reputation commands it runs at once
			if lastDeedEvt == id and lastDeedTime == Game.Time then return end
			lastDeedEvt, lastDeedTime = id, Game.Time
			return rep_deed(deed.Track, deed.Amount, {Source = 2})
		end
	end
	value = value * REP.Scale
	if scope == 1 then
		local R = rep_store()
		if not target then return end
		R.Memory[target] = max(0, min(REP.MemoryLim, (R.Memory[target] or 0) + value))
		if target == MV.Map and not norecalc then return changed(reputation_recalc(true)) end
		return
	end
	local cont = scope == 2 and target or MV.Continent
	return rep_deed("Standing", value, {Cont = cont, Source = source, NoSoften = source == 3})
end
MF.ReputationAdd = reputation_add

local function reputation_sub(value, source, scope, target, norecalc)
	return reputation_add(-value, source, scope, target, norecalc)
end
MF.ReputationSub = reputation_sub
MF.ReputationSubtract = reputation_sub

---------------------------------------
-- Hooks
---------------------------------------
-- Reputation Max Rank
local function get_reputation_max_rank()
	local rep_ranks = rep_set.RepRanks
	if not rep_ranks then
		return 0
	elseif rep_ranks == 1 then
		return 5
	elseif rep_ranks == 3 then
		return 5
	elseif rep_ranks == 4 then
		return 6
	end
end
MF.GetReputationMaxRank = get_reputation_max_rank
-- Reputation Min Rank
local function get_reputation_min_rank()
	local rep_ranks = rep_set.RepRanks
	if not rep_ranks then
		return 0
	elseif rep_ranks == 1 then
		return -5
	elseif rep_ranks == 3 then
		return -5
	elseif rep_ranks == 4 then
		return -5
	end
end
MF.GetReputationMinRank = get_reputation_min_rank

-- Reputation Rank
local function get_reputation_rank(reputation)
	reputation = reputation or reputation_read()
	local t = {Reputation = reputation, Rank = 0}
	local rep_ranks = rep_set.RepRanks
	local max_rank, min_rank = get_reputation_max_rank(), get_reputation_min_rank()
	if not rep_ranks then
		t.Rank = 0
	elseif rep_ranks == 1 then
		--max_rank, min_rank = 5, -5
		if reputation <= -25 then
			t.Rank = -5
		elseif reputation <= -20 then
			t.Rank = -4
		elseif reputation <= -15 then
			t.Rank = -3
		elseif reputation <= -10 then
			t.Rank = -2
		elseif reputation < -5 then
			t.Rank = -1
		elseif reputation >= 25 then
			t.Rank = 5
		elseif reputation >= 20 then
			t.Rank = 4
		elseif reputation >= 15 then
			t.Rank = 3
		elseif reputation >= 10 then
			t.Rank = 2
		elseif reputation > 5 then
			t.Rank = 1
		end
	elseif rep_ranks == 3 then
		--max_rank, min_rank = 5, -5
		if reputation <= -1000 then
			t.Rank = -5
		elseif reputation <= -800 then
			t.Rank = -4
		elseif reputation <= -600 then
			t.Rank = -3
		elseif reputation <= -400 then
			t.Rank = -2
		elseif reputation <= -200 then
			t.Rank = -1
		elseif reputation >= 1000 then
			t.Rank = 5
		elseif reputation >= 800 then
			t.Rank = 4
		elseif reputation >= 600 then
			t.Rank = 3
		elseif reputation >= 400 then
			t.Rank = 2
		elseif reputation >= 200 then
			t.Rank = 1
		end
	elseif rep_ranks == 4 then
		--max_rank, min_rank = 6, -5
		if reputation <= -1000 then
			t.Rank = -5
		elseif reputation <= -800 then
			t.Rank = -4
		elseif reputation <= -600 then
			t.Rank = -3
		elseif reputation <= -400 then
			t.Rank = -2
		elseif reputation <= -200 then
			t.Rank = -1
		elseif reputation >= 1000 then
			t.Rank = 6
		elseif reputation >= 800 then
			t.Rank = 5
		elseif reputation >= 600 then
			t.Rank = 4
		elseif reputation >= 400 then
			t.Rank = 3
		elseif reputation >= 200 then
			t.Rank = 2
		elseif reputation > 0 then
			t.Rank = 1
		end
	end
	events.call("GetReputationRank", t)
	t.Rank = max(min(t.Rank, max_rank), min_rank)
	return t.Rank
end
MF.GetReputationRank = get_reputation_rank

---------------------------------------
-- Reputation Rank Str
NewCode = asmpatch(0x493753, [[
nop
nop
nop
nop
nop
test eax, eax
jz @std
retn
@std:
cmp ecx, 0x19
jl absolute 0x49375E
]])

hook(NewCode, function(d)
	local t = {
		Reputation = d.ecx,
		Ptr = 0
	}
	t.Rank = MF.GetReputationRank(t.Reputation)
	events.call("GetReputationRankStr", t)
	d.eax = t.Ptr
end)

---------------------------------------
-- (29.11.26) the quick reference's Reputation line, written anew once the game has formatted it:
-- "Reputation: Neutral (-25), Light (-20)" - the rank with the value this map sees on the finer
-- scale, and the Alignment's side (Light, Dark or Neutral) with its value. Green for good
-- repute, red from the game's bad (above 5), white between, as the game colours it. (Merge's
-- own line had the colour slot filled with the reputation value: the digit seen before the rank.)
local QUICKREF_GOOD, QUICKREF_BAD = 2016, 63488   -- RGB565 (0, 255, 0), (255, 0, 0)
-- Fame moves right to make room: the game's "\r261%s: %d" becomes "\r165%s: %d" (\r counts from
-- the right edge)
local FameFmt = mem.StaticAlloc(16)
mem.copy(FameFmt, "\r165%s: %d\0", 11)
asmpatch(0x41ABDB, "push " .. FameFmt)
local function rep_round(v) return v >= 0 and floor(v + 0.5) or -floor(-v + 0.5) end
local function align_side_word()
	local r = alignment_rank()
	return Tx(r < 0 and "Light" or r > 0 and "Dark" or "Neutral")
end
autohook(0x41ABA9, function(d)
	local ok, err = pcall(function()
		local label = mem.string(mem.u4[0x601718])
		local game = reputation_read()
		local okr, rank = pcall(MF.GetReputationRankStr, game)
		if not okr or not rank then rank = "" end
		local text = string.format("%s (%d), %s (%d)", rank, rep_round(seen10()), align_side_word(),
			rep_round(rep_store().Alignment))
		local s
		if game < 0 then
			s = string.format("%s: \f%05d%s\f00000", label, QUICKREF_GOOD, text)
		elseif game > 5 then
			s = string.format("%s: \f%05d%s\f00000", label, QUICKREF_BAD, text)
		else
			s = string.format("%s: %s", label, text)
		end
		s = s:sub(1, 250)
		mem.copy(d.esi, s, #s)
		mem.u1[d.esi + #s] = 0
	end)
	if not ok then Log(Merge.Log.Warning, "%s: quick reference: %s", LogId, tostring(err)) end
end)

---------------------------------------
-- Temple Donation events
--   Donation cost
autohook(0x4B5B3D, function(d)
	local t = {Cost = d.ecx}
	t.HouseId = MF.GetCurrentHouse()
	events.call("DonationCost", t)
	d.ecx = t.Cost
end)

-- (29.11.26) a donation: Standing -5 down to -50; a Dark temple's (C bit 1) also moves Alignment
-- 5 towards Dark, a temple on a Light map's 5 towards Light, to 50 either way
local function temple_side(house)
	if bit.band(house.C, 1) > 0 then return 1 end
	if map_side() < 0 then return -1 end
	return 0
end
MF.ReputationTempleSide = temple_side

local function donation_reputation(HouseId)
	local house = Game.Houses[HouseId]
	local R = rep_store()
	local old = reputation_read()
	local c = MV.Continent
	local st = R.Standing[c] or 0
	if st > REP.DonateStandingLim then
		R.Standing[c] = max(REP.DonateStandingLim, st + REP.DonateStanding)
	end
	local side = temple_side(house)
	local a, lim = R.Alignment, REP.DonateAlignmentLim
	if side > 0 and a < lim then
		R.Alignment = min(lim, a + REP.DonateAlignment)
	elseif side < 0 and a > -lim then
		R.Alignment = max(-lim, a - REP.DonateAlignment)
	end
	local new = reputation_recalc(true)
	return new, old
end

--   Donation Reputation change
NewCode = asmpatch(0x4B5B4C, [[
mov ecx, dword ptr [0x518678]
nop
nop
nop
nop
nop
]], 0x4B5B74 - 0x4B5B4C)

hook((NewCode or 0x4B5B4C) + 6, function(d)
	local t = {}
	t.CurrentValue, t.PreviousValue = donation_reputation(d.ecx)
	if t.CurrentValue ~= t.PreviousValue then
		events.call("ReputationChanged", t)
	end
end)

--[=[
NewCode = asmpatch(0x4B5B62, [[
nop
nop
nop
nop
nop
cmp ecx, edx
jg @rep
push ecx
push ecx
jmp absolute 0x4B5B74
@rep:
sub ecx, edi
mov edi, dword ptr [eax+8]
cmp ecx, edx
mov dword ptr [eax+8], ecx
jge @end
mov dword ptr [eax+8], edx
@end:
mov eax, dword ptr [eax+8]
push edi
push eax
nop
nop
nop
nop
nop
]])
nop2(0x4B5B67, 0x4B5B74)

hook(NewCode, function(d)
	local t = {Limit = -5, Subtractor = 1, Reputation = d.ecx}
	events.call("DonationReputationChange", t)
	d.edx = t.Limit
	d.edi = t.Subtractor
end)

hook(NewCode + 0x24, function(d)
	local t = {CurrentValue = d.eax, PreviousValue = d.edi}
	events.call("ReputationChanged", t)
end)
]=]

--   Donation Spell
--     ecx/byte[ebp-1] - amount of donations prev. made
--     edx - day of the week (0..6) (also SkillValue-1)
--NewCode = asmpatch(0x4B5B96, [[
--;pop eax
--;pop edi
NewCode = asmpatch(0x4B5B96, [[
nop
nop
nop
nop
nop
test eax, eax
jnz @spell
mov edi, dword ptr [0x519350]
mov al, byte ptr [ebp-1]
jmp absolute 0x4B5BBD
@spell:
push ebx
push 0x30
push edx
mov edi, dword ptr [0x519350]
lea edx, [edi-1]
]])
nop2(0x4B5B9B, 0x4B5BAB)

--hook(NewCode + 2, function(d)
hook(NewCode, function(d)
	local t = {
		Spell = 0x56, SkillLevel = d.edx + 1, SkillMastery = 3,
		--Reputation = d.eax, PreviousReputation = d.edi,
		Reputation = reputation_read(),
		DonationsMade = d.ecx, DonationsRequired = d.edx,
		Caster = Game.CurrentPlayer, Cast = d.ecx >= d.edx
	}
	t.Rank = MF.GetReputationRank(t.Reputation)
	events.call("DonationSpell", t)
	d.eax = t.Cast and 1 or 0
	d.ecx = t.Spell
	d.edx = JoinSkill(t.SkillLevel, t.SkillMastery)
end)

---------------------------------------
-- Merchant reputation effect
autohook2(0x4902B9, function(d)
	local t = {RepTradeEffect = d.eax}
	events.call("ReputationTradeEffect", t)
	if tonumber(MM.ReputationMaxTradeEffect) then
		t.RepTradeEffect = max(t.RepTradeEffect, -tonumber(MM.ReputationMaxTradeEffect))
	end
	d.eax = t.RepTradeEffect
end)

---------------------------------------
-- Functions and events
---------------------------------------

local function ChangeGuardsState(State)
	for i,v in Map.Monsters do
		if v.Group == 38 or v.Group == 55 then -- default groups for map guards.
			v.Hostile = State
		end
	end
end

local function GetFameBase()
	local CurCont = TownPortalControls.MapOfContinent(Map.MapStatsIndex)
	if MV.Continent == 4 then
		return Party[0].Experience
	else
		local Total = 0

		for k,v in pairs(vars.ContinentFame) do
			Total = Total + v
		end

		local res = Party[0].Experience - Total + (vars.ContinentFame[MV.Continent] or 0)
		vars.ContinentFame[MV.Continent] = res

		return res
	end
end

local function GetPartyFame()
	return Party.GetFame()
end
NPCFollowers.GetPartyFame = GetPartyFame

local function StoreReputation()
--[[
	local CurCont = TownPortalControls.MapOfContinent(Map.MapStatsIndex)

	local cur_rep = vars.GlobalReputation.Continents[CurCont]
	cur_rep = (cur_rep and (cur_rep - ceil(cur_rep)) or 0) + GetPartyReputation()
	vars.GlobalReputation.Continents[CurCont] = cur_rep
]]
end

function events.GetFameBase(t)
	t.Base = GetFameBase() or 0
end

local PEASANT = const.Bolster.Creed.Peasant
function events.MonsterKilled(mon, monIndex, defaultHandler, killer)

	if not (rep_set.UseRep or rep_set.PenKillPeas or rep_set.PenKillGuard) then
		return
	end

	-- affect reputation only if monster killed by party or party ally,
	-- and monster was not reanimated.
	if (killer.Type == 4 or killer.Type == 3 and killer.Monster.Ally == 9999)
			and mon.Ally ~= 9999 then
		local CurCont = TownPortalControls.MapOfContinent(Map.MapStatsIndex)
		local MonExtra = Game.Bolster.MonstersSource[mon.Id]
		local ContRep = vars.GlobalReputation.Continents[CurCont]

		evt.ForPlayer(0)

		-- (29.11.26) a crime: Standing +30 for a townsman, +50 for a guard, and the town remembers
		local pen = 0
		if MonExtra.Creed == PEASANT and rep_set.PenKillPeas
				and mon.NameId ~= 123 then -- Q
			pen = 30
		end
		if (mon.Group == 38 or mon.Group == 55) and rep_set.PenKillGuard then
			pen = 50
		end
		local rep_changed = pen > 0
		if rep_changed then
			MF.RepDeed("Standing", pen, {Crime = true})
			local PartyRep = GetPartyReputation()

			if rep_set.RepGuards and PartyRep >= rep_set.RepGuards then
				ChangeGuardsState(true)
			end

			return
		end

		-- (15.11.26) the bounty's reputation is given when the reward is claimed (BountyHunt.lua);
		-- the kill-time bonus here never ran (BountyHunt.lua marks the hunt done first)

	end

end

function events.ClickShopTopic(t)

	if not rep_set.UseRep then
		return
	end

	local Rep = GetPartyReputation()
	if Rep > 0 then
		local cHouse = Game.Houses[t.HouseId]

		if t.Topic == const.ShopTopics.Donate and cHouse.C == 0 then

		--	local Amount = Game.Houses[t.HouseId].Val
		--	local cGold = Party.Gold
		--	if Party.Gold >= Amount then
		--		if Rep > 0 then
		--			Party.Gold = cGold - math.min((math.floor(Amount*Rep/5)), cGold) + Amount
		--		end

		--		if rep_set.RepGuards and Rep < rep_set.RepGuards then
		--			ChangeGuardsState(false)
		--		end
		--	end

		elseif table.find({const.HouseType.Boats, const.HouseType.Stables, const.HouseType.Temple}, cHouse.Type) then
			return

		elseif rep_set.RepShops and Rep > rep_set.RepShops then
			t.Handled = true
			ShowBanText()

		end
	end
end

function events.BeforeSaveGame()
	--StoreReputation()
end

function events.LeaveMap()
	--StoreReputation()
end

-- (15.11.26) saves of the old scales: Enroth's continent value / 40; Jadame's continent value
-- held a fifth of every change, so / 8 (the map and world shares are dropped); Antagarich
-- stays as it was
local function convert_old_reputation()
	if not vars or vars.ReputationScale == 25 then return end
	local GR = vars.GlobalReputation
	if GR then
		local function clamp(v) return max(-50, min(50, v)) end
		GR.Continents = GR.Continents or {}
		if GR.Continents[3] then GR.Continents[3] = clamp(GR.Continents[3] / 40) end
		if GR.Continents[1] then GR.Continents[1] = clamp(GR.Continents[1] / 8) end
		GR.Maps = GR.Maps or {}
		for k in pairs(GR.Maps) do
			local c = MF.GetContinent and MF.GetContinent(k)
			if c == 1 or c == 3 then GR.Maps[k] = nil end
		end
		GR.Worlds = {}
	end
	vars.ReputationScale = 25
	vars.ReputationDecayDay = floor(Game.Time / const.Day)
end

-- (29.11.26) the two tracks, once for a save made before them:
--   Alignment from what the party did: MM7's path (QBits 611 Light / 612 Dark) +-50, the path
--     quests (Reputation deeds.txt: QBits 623-625 and 630 Dark, 627-629 and 631 Light) +-50 each,
--     the second promotions of MM7's paths (their QBits) +-100 each;
--   Standing: each continent's value x10, Antagarich's from the average of its maps' values
--     (each town keeps what it holds above that as its memory), with the share of those path
--     quests and promotions taken back out (they gave good repute, the Dark promotions bad).
local CONV = {
	Path = {[611] = -50, [612] = 50},
	PathQuests = {[623] = 50, [624] = 50, [625] = 50, [630] = 50,
		[627] = -50, [628] = -50, [629] = -50, [631] = -50},
	PathQuestRep = -5,   -- what each gave before, in the game's units
	LightPromos = {795, 1005, 1011, 789, 792, 798, 1002, 870},
	DarkPromos = {796, 1006, 1012, 790, 793, 799, 1003, 787, 1009, 874},
	PromoRep = 10,
}
local function convert_to_tracks()
	if vars.MMMWE_Rep then return end
	local R = rep_store()
	local GR = vars.GlobalReputation or {}
	local QB = Party.QBits
	local a, back = 0, 0   -- back: what the converted deeds gave Antagarich's Standing (x10)
	for q, v in pairs(CONV.Path) do if QB[q] then a = a + v end end
	for q, v in pairs(CONV.PathQuests) do
		if QB[q] then a, back = a + v, back + CONV.PathQuestRep * REP.Scale end
	end
	for _, q in ipairs(CONV.LightPromos) do
		if QB[q] then a, back = a - 100, back - CONV.PromoRep * REP.Scale end
	end
	for _, q in ipairs(CONV.DarkPromos) do
		if QB[q] then a, back = a + 100, back + CONV.PromoRep * REP.Scale end
	end
	R.Alignment = clamp(a, REP.Lim)
	for c = 1, 3 do
		R.Standing[c] = clamp(((GR.Continents or {})[c] or 0) * REP.Scale, REP.Lim)
	end
	-- Antagarich: one value for the continent, the towns' extra as their memory
	local sum, n, maps = 0, 0, {}
	for k, v in pairs(GR.Maps or {}) do
		if MF.GetContinent and MF.GetContinent(k) == 2 and type(v) == "number" then
			sum, n = sum + v, n + 1
			maps[k] = v
		end
	end
	if n > 0 then
		local avg = sum / n
		R.Standing[2] = avg * REP.Scale
		for k, v in pairs(maps) do
			if v > avg then R.Memory[k] = min(REP.MemoryLim, (v - avg) * REP.Scale) end
		end
	end
	R.Standing[2] = clamp((R.Standing[2] or 0) - back, REP.Lim)
	GR.Maps = {}
	R.FadeDay = floor(Game.Time / const.Day)
	Log(Merge.Log.Info, "%s: converted to two tracks: Alignment %d, Standing %.0f / %.0f / %.0f",
		LogId, R.Alignment, R.Standing[1], R.Standing[2], R.Standing[3])
end
MF.ReputationConvertToTracks = convert_to_tracks

function events.LoadMap()
	convert_old_reputation()
	convert_to_tracks()
	reputation_decay()
	reputation_recalc(true)
end

function events.AfterLoadMap()

	local CurCont = MV.Continent

	ContSet = Game.ContinentSettings[MV.Continent]
	rep_set = MT.Reputation.Maps[MV.Map] or MT.Reputation.Continents[MV.Continent]

	if not rep_set.UseRep then
		return
	end

	vars.GlobalReputation.Continents[CurCont] = vars.GlobalReputation.Continents[CurCont] or 0

	local State

	-- Separate reputation by continents
	--local CurRep = ceil(vars.GlobalReputation.Continents[CurCont])
	local CurRep = reputation_read()

	--evt.Set{"Reputation", CurRep}

	-- Make guards aggressive
	if rep_set.RepGuards then
		State = CurRep >= rep_set.RepGuards
		ChangeGuardsState(State)
	end

end

local ht = const.HouseType

-- (29.11.26) the other side's doors: at Alignment REP.DoorsShut (rank 4) or beyond, the temples
-- and guilds of the other side refuse the party; a Master diplomat is let in, at double the
-- price (healing, donations, the guild's goods)
local doubleHouse
local function house_side(house)
	if house.Type == ht.Temple then return temple_side(house) end
	if house.Type == ht["Light Guild"] then return -1 end
	if house.Type == ht["Dark Guild"] then return 1 end
	return 0
end
MF.ReputationHouseSide = house_side

local function doors_shut(HouseId)
	local house = Game.Houses[HouseId]
	if not house then return false end
	local side = house_side(house)
	if side == 0 then return false end
	local a = rep_store().Alignment
	return a * side <= -REP.DoorsShut
end
MF.ReputationDoorsShut = doors_shut

function events.OnEnterShop(t)
	doubleHouse = nil
	if not doors_shut(t.HouseId) then return end
	if (MF.DiplomacyMastery and MF.DiplomacyMastery() or 0) >= 3 then
		doubleHouse = t.HouseId
		Game.ShowStatusText(Tx"Your diplomat talks you in, at double the price.")
	else
		t.Banned = 1
		Game.ShowStatusText(Tx"They serve the other side here, and they won't serve you.")
	end
end

function events.CalcEconomyPrice(t)
	if doubleHouse and (t.Kind == "Heal" or t.Kind == "DarkHeal" or t.Kind == "Buy" or t.Kind == "BaseBuy")
			and MF.GetCurrentHouse and MF.GetCurrentHouse() == doubleHouse then
		t.Result = t.Result * 2
	end
end

-- Close shops for party with bad reputation
function events.OnEnterShop(t)
	if t.Banned and t.Banned ~= 0 then return end
	if rep_set.RepShops then
		local house = Game.Houses[t.HouseId]
		if table.find({ht.Boats, ht.Stables, ht.Temple}, house.Type) then
			return
		end
		t.Banned = GetPartyReputation() >= rep_set.RepShops
	end
end

function events.ReputationTradeEffect(t)
	if not rep_set.UseRep then
		return
	end
	if rep_set.TradeMult then
		t.RepTradeEffect = ceil(t.RepTradeEffect * rep_set.TradeMult)
	end
end

function events.ReputationChanged(t)
	if rep_set and rep_set.RepGuards then
		State = t.CurrentValue >= rep_set.RepGuards
		ChangeGuardsState(State)
	end
end

function events.DonationCost(t)
	if not rep_set.UseRep then
		return
	end
	local cur_rep = GetPartyReputation()
	if cur_rep <= 0 then
		return
	end
	local house = Game.Houses[t.HouseId]
	if bit.band(house.C, 1) == 0 then
		local amount = house.Val
		-- Default multiplier was 0.2
		if rep_set.DonateCMult then
			t.Cost = max(amount, floor(amount * cur_rep * rep_set.DonateCMult))
		end
	end
end

function events.DonationCost(t)
	if doubleHouse and t.HouseId == doubleHouse then t.Cost = t.Cost * 2 end
end

--[[
function events.DonationReputationChange(t)
	if rep_set.DonateMod then
		t.Subtractor = -rep_set.DonateMod
	end
	if rep_set.DonateLim then
		t.Limit = rep_set.DonateLim
	end
end
]]

function events.DonationSpell(t)
	if not rep_set.DonateSpells then
		return
	end
	if rep_set.DonateSpells == 2 then
		if t.Reputation <= -25 then
			t.Spell = 85
		elseif t.Reputation <= -20 then
			t.Spell = 86
		elseif t.Reputation <= -15 then
			t.Spell = 75
		elseif t.Reputation <= -10 then
			t.Spell = 50
		else
			t.Cast = false
		end
	elseif rep_set.DonateSpells == 3 then
		if t.Rank <= -5 then
			t.Spell = 85
		elseif t.Rank == -4 then
			t.Spell = 86
		elseif t.Rank == -3 then
			t.Spell = 83
		else
			t.Cast = false
		end
	elseif rep_set.DonateSpells == 4 then
		if t.Rank <= -5 then
			t.Spell = 85
		elseif t.Rank == -4 then
			t.Spell = 86
		elseif t.Rank == -3 then
			t.Spell = 75
		elseif t.Rank == -2 then
			t.Spell = 50
		else
			t.Cast = false
		end
	end
	Log(Merge.Log.Info, "%s: Reputation %d, Rank %d, Temple Spell %d",
		LogId, t.Reputation, t.Rank, t.Spell)
end

local function get_reputation_rank_str(t)
	if not rep_set.RepRanks then
		return
	end
	if rep_set.RepRanks == 1 then
		if t.Rank > 4 then
			t.Ptr = u4[0x601448 + 379 * 4]
		elseif t.Rank > 0 then
			t.Ptr = u4[0x601448 + 392 * 4]
		elseif t.Rank > -1 then
			t.Ptr = u4[0x601448 + 399 * 4]
		elseif t.Rank > -5 then
			t.Ptr = u4[0x601448 + 402 * 4]
		else
			t.Ptr = u4[0x601448 + 434 * 4]
		end
	elseif rep_set.RepRanks == 3 then
		if t.Rank > -6 and t.Rank < 6 then
			t.Ptr = u4[0x601448 + (515 + t.Rank) * 4]
		else
			t.Ptr = u4[0x601448 + 515 * 4]
		end
	elseif rep_set.RepRanks == 4 then
		if t.Rank == 1 then
			t.Ptr = u4[0x601448 + 392 * 4]
		elseif t.Rank > -6 and t.Rank < 1 then
			t.Ptr = u4[0x601448 + (515 + t.Rank) * 4]
		elseif t.Rank > 1 and t.Rank < 7 then
			t.Ptr = u4[0x601448 + (514 + t.Rank) * 4]
		else
			t.Ptr = u4[0x601448 + 515 * 4]
		end
	end
end

events.GetReputationRankStr = get_reputation_rank_str

MF.GetReputationRankStr = function(rep)
	rep = rep or reputation_read()
	local t = {Rank = get_reputation_rank(rep), Reputation = rep}
	get_reputation_rank_str(t)
	if t.Ptr > 0 then
		return mem.string(t.Ptr)
	end
end

local function calc_dec_reputation(rep, dec_mult, dec_flat, dec_min, lim_bot, lim_up, days)
	if not days or days < 1 then
		return rep
	end
	--Log(Merge.Log.Info, "calc_dec_rep: %f, %f, %f, %d, %d, %d", dec_mult, dec_flat, dec_min, lim_bot, lim_up, days)
	dec_mult = dec_mult or 0
	dec_flat = dec_flat or 0
	dec_min = dec_min or 0
	if lim_bot and rep < lim_bot then
		--Log(Merge.Log.Info, "calc_dec_rep: bottom; %f, %f, %f", dec_mult, dec_flat, dec_min)
		dec_flat = -dec_flat
		dec_min = -dec_min
		for i = 1, days do
			--Log(Merge.Log.Info, "calc_dec_rep: [%d] %f", i, rep)
			if rep >= lim_bot then
				rep = lim_bot
				break
			end
			local new_rep = rep
			if dec_flat ~= 0 then
				new_rep = new_rep - dec_flat
				if new_rep >= lim_bot then
					rep = lim_bot
					break
				end
			end
			--Log(Merge.Log.Info, "calc_dec_rep: [%d] flat: %f", i, new_rep)
			if dec_mult ~= 0 then
				new_rep = new_rep * (1 - dec_mult)
				if new_rep >= lim_bot then
					rep = lim_bot
					break
				end
			end
			--Log(Merge.Log.Info, "calc_dec_rep: [%d] mult: %f", i, new_rep)
			if dec_min ~= 0 then
				if rep - new_rep > dec_min then
					rep = rep - dec_min
					if rep >= lim_bot then
						rep = lim_bot
						break
					end
				else
					rep = new_rep
				end
			else
				rep = new_rep
			end
		end
	elseif lim_up and rep > lim_up then
		--Log(Merge.Log.Info, "calc_dec_rep: upper")
		for i = 1, days do
			if rep <= lim_up then
				rep = lim_up
				break
			end
			local new_rep = rep
			if dec_flat ~= 0 then
				new_rep = new_rep - dec_flat
				if new_rep <= lim_up then
					rep = lim_up
					break
				end
			end
			if dec_mult ~= 0 then
				new_rep = new_rep * (1 - dec_mult)
				if new_rep <= lim_up then
					rep = lim_up
					break
				end
			end
			if dec_min ~= 0 then
				if rep - new_rep < dec_min then
					rep = rep - dec_min
					if rep <= lim_up then
						rep = lim_up
						break
					end
				else
					rep = new_rep
				end
			else
				rep = new_rep
			end
		end
	end
	return rep
end
MF.CalcDecRep = calc_dec_reputation

-- (29.11.26) the daily fading: Standing above +StandFloor fades by 10 every DECAY.BadDays days,
-- below -StandFloor by 10 every DECAY.GoodDays days (MMMWE_Diplomacy.lua sets the days for the
-- party's diplomat); the towns' memories by MemoryWeekly a week; Alignment stays
reputation_decay = function()
	if not vars then return end
	local R = rep_store()
	local today = floor(Game.Time / const.Day)
	local last = R.FadeDay
	R.FadeDay = today
	if not last or today <= last then return end
	local days = today - last
	local fl, step = REP.StandFloor, REP.Scale
	for c, v in pairs(R.Standing) do
		if v > fl then
			R.Standing[c] = max(fl, v - step * days / DECAY.BadDays)
		elseif v < -fl then
			R.Standing[c] = min(-fl, v + step * days / DECAY.GoodDays)
		end
	end
	local mem_fade = REP.MemoryWeekly * days / 7
	for k, v in pairs(R.Memory) do
		v = v - mem_fade
		R.Memory[k] = v > 0 and v or nil
	end
	changed(reputation_recalc(true))
end

function events.NewDay(t)
	reputation_decay()
end

function events.GameInitialized2()
	ProcessReputationTxt()
	load_tables()
end

Log(Merge.Log.Info, "Init finished: %s", LogId)


-- MMMWE (23.11.26): the current map's reputation settings, for other scripts (MMMWE_Werewolves.lua)
function MF.ReputationSettings() return rep_set end

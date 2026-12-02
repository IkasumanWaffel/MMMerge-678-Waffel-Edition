--[[
	MMMWE_LegendaryMastery.lua — the fifth mastery, Legendary (07.11.26)

	One skill per character can be raised above Grand Master. The requirements:
	  - the character's class is a second promotion (Game.ClassesExtra[class].Step == 2: the
	    light, dark and neutral second promotions, and the custom classes' last stage),
	  - Grand Master of the skill and its base level at least LEGEND.SkillLevel (20),
	  - character level at least LEGEND.CharLevel (100),
	  - no other Legendary skill.
	The Grand Master teachers of the skill teach it (Global\MMMWE_LegendaryTeachers.lua): the
	topic "Legendary <skill>" shows in place of their Grand Master topic while the selected
	character is a Grand Master of that skill.

	For the game a Legendary skill stays a Grand Master skill: the skill value is not changed
	(no new mastery bit), so nothing of the game's own code or of the Merge's skill tables
	(indexed 1..4) can see a mastery 5. The Legendary skill is kept in the save game,
	vars.MMMWE_Legendary[roster index] = skill id, and holds while the skill is at Grand
	Master. Its passive ability is the scripts' (LEGEND.Passives, the effects in the scripts of
	each skill).

	Shown: the Skills screen writes "<skill> Legend" instead of "<skill> Grand" (the four lists:
	weapons, magic, armor, misc); the skill's popup tells the passive ability after the Grand
	Master line.

	Functions:
	  MF.LegendarySkill(pl)           the skill id or nil
	  MF.IsLegendary(pl, skill)       true when that skill of pl is Legendary
	  MF.LegendaryProblems(pl, skill) a list of the unmet requirements (empty: can learn)
	  MF.MakeLegendary(pl, skill, force)  learn it (force: skip the requirements); returns ok, problems
	  MF.ClearLegendary(pl)           forget it (console, tests)
	  MF.LegendarySettings            the settings below
	Event: events.LegendaryLearned(t) {Player, Skill}
--]]

local MF = Merge.Functions
local Tx, Tn = Merge.Functions.Text, Merge.Functions.TextKey

local LEGEND = {
	Word        = Tx"Legend",    -- in place of "Grand" on the Skills screen
	Name        = Tx"Legendary", -- the mastery's name in texts
	SkillLevel  = 20,          -- the skill's base level needed
	CharLevel   = 100,         -- the character's base level needed
	PromoStep   = 2,           -- Game.ClassesExtra[class].Step: the second promotion
	Gold        = 0,           -- the teachers' price
	-- the passive ability of each Legendary skill: [skill id] = {Name = ..., Text = ...}
	Passives    = {},
}
MF.LegendarySettings = LEGEND

local GM = const.GM or 4

local function store()
	vars.MMMWE_Legendary = vars.MMMWE_Legendary or {}
	return vars.MMMWE_Legendary
end

-- the roster index (Party.PlayersArray) of a character, from its pointer (called often)
local function rosterIndex(pl)
	local arr = Party.PlayersArray
	local p = pl and pl["?ptr"]
	if not p then return end
	local i = (p - arr["?ptr"]) / arr[0]["?size"]
	if i >= 0 and i == math.floor(i) then return i end
end

local function baseSkill(pl, skill)
	-- (08.11.26) the new skills (Dual-Wield 41, Robe 42) are kept by MMMWE_ExtraSkills.lua
	local lvl, mas = SplitSkill(MF.SkillValue and MF.SkillValue(pl, skill) or pl.Skills[skill])
	return lvl or 0, mas or 0
end

function MF.LegendarySkill(pl)
	local s = vars and vars.MMMWE_Legendary
	if not pl or not s or next(s) == nil then return end
	local i = rosterIndex(pl)
	local skill = i and s[i]
	if skill and select(2, baseSkill(pl, skill)) >= GM then
		return skill
	end
end

function MF.IsLegendary(pl, skill)
	return skill ~= nil and MF.LegendarySkill(pl) == skill
end

local function skillName(skill)
	local ex = MF.ExtraSkills
	if skill >= 39 then return ex and ex.Names[skill] or ("skill " .. tostring(skill)) end
	return Game.SkillNames[skill] or ("skill " .. tostring(skill))
end
MF.LegendarySkillName = skillName

function MF.LegendaryProblems(pl, skill)
	local out = {}
	local cur = MF.LegendarySkill(pl)
	if cur and cur ~= skill then
		out[#out + 1] = string.format(Tx"already %s in %s, and only one skill can be", LEGEND.Name, skillName(cur))
	end
	local ce = Game.ClassesExtra and Game.ClassesExtra[pl.Class]
	if not ce or (ce.Step or 0) < LEGEND.PromoStep then
		out[#out + 1] = Tx"not of a second promotion class"
	end
	local lvl, mas = baseSkill(pl, skill)
	if mas < GM then
		out[#out + 1] = Tx"not a Grand Master of " .. skillName(skill)
	elseif lvl < LEGEND.SkillLevel then
		out[#out + 1] = string.format(Tx"%s at %d of %d", skillName(skill), lvl, LEGEND.SkillLevel)
	end
	if (pl.LevelBase or 0) < LEGEND.CharLevel then
		out[#out + 1] = string.format(Tx"level %d of %d", pl.LevelBase or 0, LEGEND.CharLevel)
	end
	return out
end

function MF.MakeLegendary(pl, skill, force)
	local bad = MF.LegendaryProblems(pl, skill)
	if #bad > 0 and not force then return false, bad end
	local i = rosterIndex(pl)
	if not i then return false, {"no roster index"} end
	store()[i] = skill
	events.call("LegendaryLearned", {Player = pl, Skill = skill})
	if MF.CheerFace then MF.CheerFace(pl) end   -- (02.12.26)
	return true, bad
end

function MF.ClearLegendary(pl)
	local i = rosterIndex(pl)
	if i then store()[i] = nil end
end

-- the Skills screen: the four lists write "<name> <mastery>" into 0x5DF0E0 before drawing the
-- line; the player is [ebp-0x48], the skill [ebp-0x20] (as the Merge's patches there use them)
local LINE_BUF = 0x5DF0E0
local function skillLine(d)
	local p, skill = mem.u4[d.ebp - 0x48], mem.i4[d.ebp - 0x20]
	if p == 0 or skill < 0 or skill > 48 then return end
	local ok, pl = pcall(function()
		local idx = (p - Party.PlayersArray["?ptr"]) / Party.PlayersArray[0]["?size"]
		return Party.PlayersArray[idx]
	end)
	if not ok or not pl or not MF.IsLegendary(pl, skill) then return end
	local s = skillName(skill) .. " " .. LEGEND.Word
	mem.copy(LINE_BUF, s .. "\0", #s + 1)
end
for _, p in ipairs{0x418E5F, 0x41920C, 0x4195AC, 0x41994F} do
	mem.autohook(p, skillLine)
end

-- the skill popup: a "Legendary" line of its own after the Grand Master line (08.11.26), its
-- label coloured as the game colours the others: red when the class can't reach Grand Master
-- in the skill (no promotion can either), yellow while the requirements aren't met, white when
-- they are (or the skill is Legendary already). The popup is built by 0x4171E0 (esi - the
-- player's index, ebx - the skill; [ebp-8] - the widest mastery label, the columns are
-- [ebp-8] + 3 and + 10) into a buffer returned at 0x417650 (esi).
local LABEL = "Legendary"
local LabelPtr = MF.cstring(LABEL)
local u4, i4 = mem.u4, mem.i4
local FONT = 0x5DB938

local function legendRow(skill)
	return LEGEND.Passives[skill]
end

-- the label's width counts in the column of the labels
mem.autohook(0x417249, function(d)
	if not legendRow(d.ebx) then return end
	local ok, w = pcall(mem.call, 0x449C7B, 2, u4[FONT], LabelPtr)
	if ok and w > i4[d.ebp - 8] then i4[d.ebp - 8] = w end
end)

local function rgb(r, g, b)
	return mem.call(0x40F247, 2, r, g, b)
end

-- the best mastery the class (or a promotion of it) can reach in the skill, as the popup's
-- other lines are coloured (RemoveClassLimits.lua's CanLearnSkill)
local function bestCap(pl, skill, idx)
	local function cap(class)
		local t = {Skill = skill, Class = class, Player = pl, PlayerIndex = idx,
			MaxLevel = MF.ClassSkillCap and MF.ClassSkillCap(class, skill) or Game.Classes.Skills[class][skill],
			Mastery = -1}
		events.call("ShowSkillDescr", t)
		return t.MaxLevel or 0
	end
	local best = cap(pl.Class)
	if MF.GetAllPromos then
		local promos = {}
		pcall(MF.GetAllPromos, promos, pl.Class)
		for _, c in pairs(promos) do best = math.max(best, cap(c)) end
	end
	return best
end

mem.autohook(0x417650, function(d)
	local skill = d.ebx
	local p = legendRow(skill)
	local buf = d.esi
	if not p or buf == 0 then return end
	local pp = u4[d.ebp - 4]
	local ok, pl, idx = pcall(function()
		local idx = (pp - Party.PlayersArray["?ptr"]) / Party.PlayersArray[0]["?size"]
		return Party.PlayersArray[idx], idx
	end)
	if not ok or not pl then return end
	local color
	if MF.IsLegendary(pl, skill) then
		color = rgb(255, 255, 255)
	elseif (function() local ok, c = pcall(bestCap, pl, skill, idx); return ok and c or GM end)() < GM then
		color = rgb(255, 0, 0)
	elseif #MF.LegendaryProblems(pl, skill) > 0 then
		color = rgb(255, 255, 0)
	else
		color = rgb(255, 255, 255)
	end
	local w = i4[d.ebp - 8]
	local line = string.format("\f%05d%s\t%03d:\t%03d%s - %s\t000\n", color, LABEL, w + 3, w + 10, p.Name, p.Text)
	-- right after the Grand Master line (the fourth "\t000\n"; the "Bonus" line comes after it)
	local cur = mem.string(buf)
	local at, n, from = nil, 0, 1
	while true do
		local i, j = cur:find("\t000\n", from, true)
		if not i then break end
		n, from = n + 1, j + 1
		if n == 4 then at = j break end
	end
	local out
	if at then
		out = cur:sub(1, at) .. line .. cur:sub(at + 1)
	else
		out = cur .. "\n" .. line
	end
	if #out < 8000 then
		mem.copy(buf, out .. "\0", #out + 1)
	end
end)

-- (the Grand Master texts stay the game's; earlier versions added the ability to them)
function MF.LegendaryDescribe() end

-- console: who is Legendary in what
function MF.LegendaryInfo()
	local lines = {}
	for i = 0, Party.Count - 1 do
		local pl = Party[i]
		local skill = MF.LegendarySkill(pl)
		lines[#lines + 1] = string.format("%s: %s", pl.Name, skill and (LEGEND.Name .. " " .. skillName(skill)) or "none")
	end
	local s = table.concat(lines, "\n")
	print(s)
	return s
end

--[[
	MMMWE_Diplomacy.lua - MM6's Diplomacy skill back, built around reputation (28.11.26)

	The skill itself is extra skill 44 (MMMWE_ExtraSkills.lua: name, texts, class caps, learned in
	taverns); its teachers are in Global\MMMWE_ExtraSkillTeachers.lua. Here are its effects.

	Diplomacy level: the skill level, plus 4 for a Counselor or a Negotiator and 8 for a Barrister
	among the hirelings (their descriptions always said so), for a character who knows the skill.
	The party's diplomat: the conscious character with the best Diplomacy (rank first, then level).

	  Beg / Threat / Bribe (Novice and up; the speaker's own Diplomacy): the three topics townsfolk
	    show when the party's reputation or fame isn't to their liking (NPCFollowers.lua) now work.
	    The chance: BTB.Base% + the Personality effect x BTB.StatMul (Might for threats) + the
	    Diplomacy level x BTB.PerPoint[rank] (+BTB.BribeBonus% for a bribe), BTB.Min..BTB.Max%.
	    A townsman whose nature doesn't take that approach (NPC BTB.txt) always refuses.
	    Success: the townsman talks for the rest of this visit; a bribe costs the hireling fee of
	    his profession. Failure: his "no" line, and the topic can't be tried on him again today.
	    Reputation (Reputation.txt BegPen .. ThreatFailPen, else BTB.Pen below): a little for
	    stooping to it, more for failing.
	  Fines (Novice): every new fine (stealing and the like, Party.Fine) is FinePerPoint% lower
	    per level of the party's diplomat, at most FineMax%.
	  Softer penalties (Expert): a reputation loss from events (crimes, failed pleas) is
	    PenaltyPerPoint% smaller per level, at most PenaltyMax%.
	  Reputation lasts (Master): good repute fades DecayPerPoint% slower and bad repute that much
	    faster per level (Reputation.lua's daily fading, MF.ReputationDecay); Grand Master: good
	    repute doesn't fade at all, and a failed plea costs nothing.
	  The warlocks of Thunderfist (Global\MMMWE_WarlockPeace.lua) hear a Master diplomat even
	    when the party did nothing for them (MF.DiplomacyMastery).

	Console: Merge.Functions.DiplomacyInfo()
--]]

local MF = Merge.Functions
local Tx = Merge.Functions.Text
local floor, max, min, random = math.floor, math.max, math.min, math.random

local EXTRA = MF.ExtraSkills
local DIPLOMACY = EXTRA and EXTRA.Skills.Diplomacy or 44

local D = {
	HirelingBonus   = {[78] = 4, [49] = 4, [79] = 8},   -- Counselor, Negotiator, Barrister
	FinePerPoint    = 2,   FineMax    = 50,   -- %
	PenaltyPerPoint = 2,   PenaltyMax = 50,   -- %
	DecayPerPoint   = 5,                      -- % per level, Master
	NoGoodDecayDays = 1e9,                    -- Grand Master: good repute stays
}
local BTB = {
	Base = 20, StatMul = 2, BribeBonus = 30, Min = 5, Max = 95,
	PerPoint = {[1] = 2, [2] = 3, [3] = 4, [4] = 5},
	-- reputation for stooping to it / for failing, when Reputation.txt leaves them empty
	Pen = {BegPen = 0, BribePen = 0, ThreatPen = 1, BegFailPen = 1, BribeFailPen = 1, ThreatFailPen = 2},
	Topics = {Beg = 1766, Threat = 1767, Bribe = 1768},
}
MF.DiplomacySettings = D
MF.DiplomacyBTB = BTB

---------------------------------------------------------------------------
-- the skill
---------------------------------------------------------------------------

local function hirelingBonus()
	local b = 0
	if MF.HasNPCProfession then
		for prof, v in pairs(D.HirelingBonus) do
			local ok, has = pcall(MF.HasNPCProfession, prof)
			if ok and has then b = b + v end
		end
	end
	return b
end

-- a character's Diplomacy: level (with the hirelings) and rank (0 = not learned)
function MF.DiplomacyOf(pl)
	if not pl or not MF.GetExtraSkill then return 0, 0 end
	local lvl, mas = SplitSkill(MF.GetExtraSkill(pl, DIPLOMACY))
	lvl, mas = lvl or 0, mas or 0
	if mas <= 0 then return 0, 0 end
	return lvl + hirelingBonus(), mas
end

-- the party's diplomat: the best conscious one
function MF.DiplomacyBest()
	local bl, bm, who = 0, 0, nil
	for i = 0, Party.Count - 1 do
		local pl = Party[i]
		local ok, conscious = pcall(pl.IsConscious, pl)
		if not ok or conscious then
			local l, m = MF.DiplomacyOf(pl)
			if m > bm or (m == bm and l > bl) then bl, bm, who = l, m, pl end
		end
	end
	return bl, bm, who
end

function MF.DiplomacyMastery()
	local _, m = MF.DiplomacyBest()
	return m
end

-- the Skills screen shows the hirelings' points
function events.GetSkill(t)
	if t.Skill ~= DIPLOMACY then return end
	local lvl, mas = SplitSkill(t.Result)
	if (mas or 0) > 0 then
		local b = hirelingBonus()
		if b > 0 then t.Result = JoinSkill(lvl + b, mas) end
	end
end

---------------------------------------------------------------------------
-- fines (Novice)
---------------------------------------------------------------------------

local lastFine

function MF.DiplomacyFinePct()
	local l, m = MF.DiplomacyBest()
	if m < 1 then return 0 end
	return min(D.FineMax, D.FinePerPoint * l)
end

-- (29.11.26) MMMWE_Crime.lua shows another continent's bounty: no discount on the switch
function MF.DiplomacyFineBaseline() lastFine = Party.Fine end

local function checkFine()
	local f = Party.Fine
	if lastFine and f > lastFine then
		local cut = floor((f - lastFine) * MF.DiplomacyFinePct() / 100)
		if cut > 0 then
			f = f - cut
			Party.Fine = f
		end
	end
	lastFine = f
end

---------------------------------------------------------------------------
-- softer penalties (Expert): reputation losses from events (evt.Add "Reputation", ExtEvt.lua)
---------------------------------------------------------------------------

function MF.DiplomacyPenaltyPct()
	local l, m = MF.DiplomacyBest()
	if m < 2 then return 0 end
	return min(D.PenaltyMax, D.PenaltyPerPoint * l)
end

local wrapped = false
local function wrapReputationAdd()
	if wrapped or not MF.ReputationAdd then return end
	wrapped = true
	local orig = MF.ReputationAdd
	MF.ReputationAdd = function(value, source, ...)
		-- a higher value is worse repute; source 2: an event
		if source == 2 and type(value) == "number" and value > 0 then
			local pct = MF.DiplomacyPenaltyPct()
			if pct > 0 then value = value * (1 - pct / 100) end
		end
		return orig(value, source, ...)
	end
end

---------------------------------------------------------------------------
-- reputation lasts (Master, Grand Master): Reputation.lua's daily fading
---------------------------------------------------------------------------

-- (Reputation.lua loads after this file: its table is taken on first use)
local DECAY, BASE

local function refreshDecay()
	if not DECAY then
		DECAY = MF.ReputationDecay
		if not DECAY then return end
		BASE = {BadDays = DECAY.BadDays, GoodDays = DECAY.GoodDays}
	end
	local l, m = MF.DiplomacyBest()
	local bad, good = BASE.BadDays, BASE.GoodDays
	if m >= 3 then
		local k = 1 + D.DecayPerPoint * l / 100
		bad, good = bad / k, good * k
	end
	if m >= 4 then good = D.NoGoodDecayDays end
	DECAY.BadDays, DECAY.GoodDays = bad, good
end
MF.DiplomacyRefreshDecay = refreshDecay

---------------------------------------------------------------------------
-- Beg, Threat, Bribe
---------------------------------------------------------------------------

local function currentPlayer()
	local i = Game.CurrentPlayer
	if not i or i < 0 or i >= Party.Count then i = 0 end
	return Party[i]
end

local function today() return floor(Game.Time / const.Day) end

local function npcInfo()
	local npc = GetCurrentNPC()
	local extra = npc and mapvars.MapNPCNews and mapvars.MapNPCNews[npc]
	if not extra then return end
	local prof = Game.NPCProf[Game.NPC[npc].Profession]
	local pers = Game.NPCPersonalities and prof and Game.NPCPersonalities[prof.Personality]
	if not pers then return end
	return npc, extra, prof, pers
end

local function statEffect(pl, kind)
	local ok, v = pcall(function()
		return Game.GetStatisticEffect(kind == "Threat" and pl:GetMight() or pl:GetPersonality())
	end)
	return ok and v or 0
end

function MF.DiplomacyPleaChance(pl, kind)
	local l, m = MF.DiplomacyOf(pl)
	local c = BTB.Base + BTB.StatMul * statEffect(pl, kind) + l * (BTB.PerPoint[m] or 0)
	if kind == "Bribe" then c = c + BTB.BribeBonus end
	return max(BTB.Min, min(BTB.Max, floor(c)))
end

local function penalty(key)
	local rs = MF.ReputationSettings and MF.ReputationSettings()
	local v = rs and rs[key]
	if v == nil then v = BTB.Pen[key] end
	return v or 0
end

local function text(npc, pers, key, fallback)
	local s = pers[key]
	if type(s) ~= "string" or s == "" or s == "n/a" or s == "0" then s = fallback end
	if NPCFollowers and NPCFollowers.PrepareBTBString then
		local ok, r = pcall(NPCFollowers.PrepareBTBString, npc, s)
		if ok and r then s = r end
	end
	return s
end

-- the townsman talks now: his topics as if he had been willing
local function openUp(npc, extra)
	extra.BTBVisit = true
	local N = Game.NPC[npc]
	if NPCFollowers then
		pcall(NPCFollowers.ClearEvents, N)
		pcall(NPCFollowers.SetHireTopic, npc)
		if NPCFollowers.SetNewsTopics then pcall(NPCFollowers.SetNewsTopics, npc) end
	end
	if RefillNPCTopics then pcall(RefillNPCTopics) end
end

local function plea(kind)
	local npc, extra, prof, pers = npcInfo()
	if not npc then return end
	local pl = currentPlayer()
	extra.BTBTried = extra.BTBTried or {}
	if extra.BTBTried[kind] == today() then
		Message(string.format(Tx"%s won't listen to that again today.", Game.NPC[npc].Name))
		return
	end
	local cost = kind == "Bribe" and (prof.Cost or 0) or 0
	if cost > 0 and Party.Gold < cost then
		Message(string.format(Tx"%s wants %d gold, and you don't have it.", Game.NPC[npc].Name, cost))
		return
	end
	local accepts = pers["Accept" .. kind]
	local chance = MF.DiplomacyPleaChance(pl, kind)
	if accepts and random(100) <= chance then
		if cost > 0 then Party.Gold = Party.Gold - cost end
		local pen = penalty(kind .. "Pen")
		if pen ~= 0 then evt.Add("Reputation", pen) end
		openUp(npc, extra)
		Message(text(npc, pers, kind .. "Success", Tx"All right, all right. What do you want?"))
	else
		extra.BTBTried[kind] = today()
		extra.BTBRefused = true   -- he stays shut this visit, whatever the cost in reputation does to his mood
		if NPCFollowers and NPCFollowers.SetBTBTopics then pcall(NPCFollowers.SetBTBTopics, npc) end
		local _, m = MF.DiplomacyOf(pl)
		local pen = penalty(kind .. "FailPen")
		if pen ~= 0 and m < 4 then evt.Add("Reputation", pen) end
		Message(text(npc, pers, kind .. "Fail", Tx"I don't think so. Leave me alone."))
	end
end
MF.DiplomacyPlea = plea

function events.ExitNPC(npc)
	npc = npc or GetCurrentNPC()
	local extra = npc and mapvars.MapNPCNews and mapvars.MapNPCNews[npc]
	if extra then extra.BTBVisit, extra.BTBRefused = nil, nil end
end

---------------------------------------------------------------------------
-- hooks
---------------------------------------------------------------------------

function events.GameInitialized2()
	wrapReputationAdd()
end

-- evt.Global is made anew on entering a game (Core\evt.lua): the topics are set then, as
-- NPCFollowers.lua sets its own
function events.LoadMapScripts(WasInGame)
	if WasInGame or not evt.Global then return end
	for kind, topic in pairs(BTB.Topics) do
		Game.GlobalEvtLines:RemoveEvent(topic)
		evt.Global[topic] = function() plea(kind) end
	end
end

-- before Reputation.lua's own LoadMap and NewDay handlers (this file loads first): the fading
-- rates of today's diplomat
function events.LoadMap()
	wrapReputationAdd()
	refreshDecay()
	lastFine = Party.Fine
end

function events.NewDay()
	refreshDecay()
end

local tick = 0
function events.Tick()
	checkFine()
	tick = tick + 1
	if tick >= 64 then
		tick = 0
		refreshDecay()
	end
end

function MF.DiplomacyInfo()
	local l, m, who = MF.DiplomacyBest()
	local s = string.format("diplomat %s: level %d, rank %d; fines -%d%%, penalties -%d%%",
		who and who.Name or "-", l, m, MF.DiplomacyFinePct(), MF.DiplomacyPenaltyPct())
	refreshDecay()
	if DECAY then
		s = s .. string.format(", bad repute fades 1/%.1f days, good 1/%.1f days", DECAY.BadDays, DECAY.GoodDays)
	end
	local pl = currentPlayer()
	s = s .. string.format("; %s: beg %d%%, threat %d%%, bribe %d%%", pl.Name,
		MF.DiplomacyPleaChance(pl, "Beg"), MF.DiplomacyPleaChance(pl, "Threat"), MF.DiplomacyPleaChance(pl, "Bribe"))
	return s
end

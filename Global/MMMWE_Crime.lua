--[[
	MMMWE_Crime.lua - warnings, crimes, bounties and arrests, after Oblivion and Skyrim (29.11.26)

	Townsfolk: town guards (monster groups 38 and 55, as Reputation.lua), peasants (Bolster creed
	Peasant) and the towns' animals (MF.IsTownAnimal, MMMWE_TownAnimals.lua), while they are not
	hostile to the party.

	Friendly fire: the first hit the party (or its summons) lands on one of them is taken as an
	accident: the hit lands, but whoever the game turned hostile over it is calmed again, and the
	victim says it's on the party's side. A second hit on the same one within C.WarnWindow is
	assault: the hostility stays and the crime is reported.

	Crimes (with a witness: the victim itself if it lives, or any other townsman within
	C.WitnessRange of it):
	  assault         C.Assault gold
	  murder          C.Murder (a guard: C.MurderGuard, an animal: C.AnimalKill)
	  theft           what Stealing.lua already fines (Party.Fine)
	  resisting arrest  +C.ResistShare of the bounty, at least C.ResistMin
	Killing one who is hostile isn't a crime, unless the party made it hostile by assault.
	(Reputation.lua still takes its reputation for killing townsfolk and guards.)

	The bounty: one per continent (vars.MMMWE_Bounty). The game's own fine (Party.Fine, which
	Stealing.lua adds to, Diplomacy trims and an MM7 town hall takes payment of) always shows the
	current continent's bounty: whatever changes it changes the bounty.

	Arrest: while the party has a bounty here, a guard who isn't hostile and comes within
	C.ArrestRange stops the party (not in a fight: no hostile monster within C.FightRange):
	  Pay the fine     the bounty in gold; the bounty is cleared and the town calms down
	  Go to jail       a day per C.GoldPerDay gold of bounty (C.JailMin..C.JailMax), then the same
	  Resist arrest    the guards of the map turn hostile; the bounty grows; no more arrests here
	                   until the party leaves the map
	  Talk your way out  the party's diplomat (Expert and up, MMMWE_Diplomacy.lua): his plea
	                   chance; success takes 25% (Expert), 50% (Master) or all (Grand Master) off;
	                   one try per bounty
	Walking away from the guard: he asks again after C.AskAgain.

	Console: Merge.Functions.CrimeInfo()
--]]

local MF = Merge.Functions
local Tx = Merge.Functions.Text
local floor, max, min, sqrt = math.floor, math.max, math.min, math.sqrt

local C = {
	WarnWindow    = const.Minute * 30,   -- game time (about a minute of play)
	WitnessRange  = 2500,
	Assault       = 100,
	Murder        = 1000,
	MurderGuard   = 2000,
	AnimalKill    = 100,
	ResistShare   = 0.25, ResistMin = 200,
	-- (29.11.26) Standing (Reputation.lua, x10); murder's is Reputation.lua's own (+30 / +50)
	AssaultStanding = 5, AnimalStanding = 5, ResistStanding = 20,
	ArrestRange   = 1200,
	FightRange    = 2000,
	AskAgain      = const.Minute * 30,
	GoldPerDay    = 100, JailMin = 1, JailMax = 30,
	TalkOff       = {[2] = 0.25, [3] = 0.5, [4] = 1},
	GuardNPC      = 714,                 -- "Andrew YC Pupedis", an unused contest winner row
	GuardPic      = {[1] = 1213, [2] = 931, [3] = 931},   -- Jadame, Antagarich, Enroth
	GuardGroups   = {[38] = true, [55] = true},
}
MF.CrimeSettings = C

---------------------------------------------------------------------------
-- townsfolk
---------------------------------------------------------------------------

local PEASANT = const.Bolster and const.Bolster.Creed and const.Bolster.Creed.Peasant

local function alive(m)
	return m.HP > 0 and m.AIState ~= const.AIState.Removed and m.AIState ~= const.AIState.Dead
		and m.AIState ~= const.AIState.Dying
end

local function isGuard(m) return C.GuardGroups[m.Group] == true end

local function kind(m)
	if isGuard(m) then return "Guard" end
	local src = Game.Bolster and Game.Bolster.MonstersSource and Game.Bolster.MonstersSource[m.Id]
	if PEASANT and src and src.Creed == PEASANT then return "Peasant" end
	if MF.IsTownAnimal and MF.IsTownAnimal(m) then return "Animal" end
end

local function dist2(a, b) return (a.X - b.X) ^ 2 + (a.Y - b.Y) ^ 2 end

---------------------------------------------------------------------------
-- the bounty
---------------------------------------------------------------------------

local function cont() return Merge.Vars and Merge.Vars.Continent or 1 end

local function store()
	vars.MMMWE_Bounty = vars.MMMWE_Bounty or {}
	return vars.MMMWE_Bounty
end

-- the continent Party.Fine shows
local function viewCont()
	vars.MMMWE_BountyView = vars.MMMWE_BountyView or cont()
	return vars.MMMWE_BountyView
end

local function syncFine()
	store()[viewCont()] = Party.Fine
end

local function bounty()
	syncFine()
	return Party.Fine
end
MF.CrimeBounty = bounty

local function setBounty(v)
	Party.Fine = max(0, floor(v))
	syncFine()
	if MF.DiplomacyFineBaseline then MF.DiplomacyFineBaseline() end
end

-- a crime adds through Party.Fine: Diplomacy trims it there like any fine
local function addBounty(v)
	Party.Fine = Party.Fine + floor(v)
end

local function switchContinent()
	local c = cont()
	if c == viewCont() then return end
	syncFine()
	vars.MMMWE_BountyView = c
	Party.Fine = store()[c] or 0
	if MF.DiplomacyFineBaseline then MF.DiplomacyFineBaseline() end
end

---------------------------------------------------------------------------
-- friendly fire and crimes
---------------------------------------------------------------------------

local warned = {}      -- [monster index] = Game.Time of the warning
local assaulted = {}   -- [monster index] = true: made hostile by the party's assault
local snapshot         -- townsfolk not hostile before the hit being handled
local warning          -- the hit being handled is a warning

local WARN_LINES = {
	Guard   = {Tx"Watch it! We're on your side!", Tx"Careful! Hit me again and you'll answer for it!"},
	Peasant = {Tx"Hey! I'm not one of them!", Tx"Ow! Watch where you swing that!"},
	Animal  = {Tx"*yelps and backs away*", Tx"*hisses at you*"},
}

local function say(m, k)
	local lines = WARN_LINES[k]
	local name = Game.MonstersTxt[m.Id].Name
	Game.ShowStatusText(string.format("%s: %s", name, lines[math.random(#lines)]))
end

local function witnessed(victim, victimIndex, survives)
	if survives then return true end
	local r2 = C.WitnessRange ^ 2
	for i = 0, Map.Monsters.count - 1 do
		local m = Map.Monsters[i]
		if i ~= victimIndex and alive(m) and not m.Hostile and kind(m) and dist2(m, victim) <= r2 then
			return true
		end
	end
	return false
end

-- (29.11.26) and its Standing (Reputation.lua's two tracks, x10), remembered by the town
local function crime(amount, text, standing)
	addBounty(amount)
	if standing and MF.RepDeed then MF.RepDeed("Standing", standing, {Crime = true}) end
	Game.ShowStatusText(text)
end

local function byParty(t)
	local a = t.Attacker
	if not a then return false end
	if a.Player then return true end
	local m = a.Monster
	return m and m.Ally == 9999 or false   -- the party's summons
end

function events.MonsterAttacked(t, attacker)
	snapshot, warning = nil, nil
	local m = t.Monster
	if not m or m.Hostile or not alive(m) or not byParty(t) then return end
	local k = kind(m)
	if not k then return end
	local i = t.MonsterIndex
	if warned[i] and Game.Time - warned[i] <= C.WarnWindow then
		-- the second hit: assault
		warned[i] = nil
		assaulted[i] = true
		if witnessed(m, i, true) then
			crime(C.Assault, string.format(Tx"Assault on %s! Bounty: %d gold", Game.MonstersTxt[m.Id].Name, C.Assault), C.AssaultStanding)
		end
		return
	end
	warned[i] = Game.Time
	warning = {Index = i, Kind = k}
	snapshot = {}
	for j = 0, Map.Monsters.count - 1 do
		local o = Map.Monsters[j]
		if not o.Hostile and alive(o) and kind(o) then snapshot[#snapshot + 1] = j end
	end
end

function events.AfterMonsterAttacked(t, attacker)
	if not warning then return end
	local w, list = warning, snapshot
	snapshot, warning = nil, nil
	for _, j in ipairs(list) do
		local o = Map.Monsters[j]
		if o.Hostile and alive(o) then
			o.Hostile = false
			pcall(function() o.ShowAsHostile = false end)
		end
	end
	local m = Map.Monsters[w.Index]
	if alive(m) then say(m, w.Kind) end
end

function events.MonsterKilled(mon, monIndex, defaultHandler, killer)
	if not killer then return end
	local byPartyKill = killer.Type == 4 or killer.Type == 3 and killer.Monster and killer.Monster.Ally == 9999
	if not byPartyKill or mon.Ally == 9999 then return end
	local k = kind(mon)
	if not k then return end
	if mon.Hostile and not assaulted[monIndex] then return end   -- self-defence
	assaulted[monIndex], warned[monIndex] = nil, nil
	if not witnessed(mon, monIndex, false) then return end
	local name = Game.MonstersTxt[mon.Id].Name
	if k == "Animal" then
		crime(C.AnimalKill, string.format(Tx"You killed %s! Bounty: %d gold", name, C.AnimalKill), C.AnimalStanding)
	else
		local v = k == "Guard" and C.MurderGuard or C.Murder
		crime(v, string.format(Tx"Murder of %s! Bounty: %d gold", name, v))
	end
end

---------------------------------------------------------------------------
-- the arrest
---------------------------------------------------------------------------

local resisted = false   -- this map visit
local nextAsk = 0
local talked = {}        -- [continent] = the bounty the diplomat already argued
local inArrest = false

local function calmTown()
	for i = 0, Map.Monsters.count - 1 do
		local m = Map.Monsters[i]
		if alive(m) and kind(m) and m.Hostile then
			m.Hostile = false
			pcall(function() m.ShowAsHostile = false end)
		end
	end
	assaulted, warned = {}, {}
end

local function guardsHostile()
	for i = 0, Map.Monsters.count - 1 do
		local m = Map.Monsters[i]
		if alive(m) and isGuard(m) then
			m.Hostile = true
			pcall(function() m.ShowAsHostile = true end)
		end
	end
end

local function jailDays(b)
	return max(C.JailMin, min(C.JailMax, math.ceil(b / C.GoldPerDay)))
end

local function contName()
	return ({Tx"Jadame", Tx"Antagarich", Tx"Enroth"})[cont()] or Tx"this land"
end

Greeting{
	Name = "MMMWE_Crime_GuardGreet",
	NPC = C.GuardNPC,
	GetGreeting = function()
		local b = bounty()
		if b <= 0 then return Tx"\"Move along.\"" end
		return string.format(Tx"\"Stop right there! You have committed crimes against the people of %s. Pay the court a fine of %d gold, or serve your sentence.\"", contName(), b)
	end,
}

Quest{
	Name = "MMMWE_Crime_Pay",
	NPC = C.GuardNPC,
	Slot = 0,
	Quest = false,
	CanShow = function() return bounty() > 0 end,
	GetTopic = function() return string.format(Tx"Pay the fine (%d gold)", bounty()) end,
	Execute = function(t)
		local b = bounty()
		if Party.Gold < b then
			Message(string.format(Tx"\"You don't have %d gold. Then it's the jail for you, or worse.\"", b))
			return
		end
		Party.Gold = Party.Gold - b
		setBounty(0)
		if MF.RepCrimePaid then MF.RepCrimePaid(cont()) end
		calmTown()
		Message(Tx"\"Good. Your fine is paid. Now go, and keep out of trouble.\"")
	end,
}

Quest{
	Name = "MMMWE_Crime_Jail",
	NPC = C.GuardNPC,
	Slot = 1,
	Quest = false,
	CanShow = function() return bounty() > 0 end,
	GetTopic = function() return string.format(Tx"Go to jail (%d days)", jailDays(bounty())) end,
	Execute = function(t)
		local days = jailDays(bounty())
		Game.Time = Game.Time + days * const.Day
		setBounty(0)
		if MF.RepCrimePaid then MF.RepCrimePaid(cont()) end
		calmTown()
		Message(string.format(Tx"[You spend %d days behind bars, on bread and water. Then the door swings open.] \"Your debt to the people is paid. Don't let me see you here again.\"", days))
	end,
}

Quest{
	Name = "MMMWE_Crime_Talk",
	NPC = C.GuardNPC,
	Slot = 2,
	Quest = false,
	CanShow = function()
		local b = bounty()
		if b <= 0 or talked[cont()] == b or not MF.DiplomacyBest then return false end
		local _, m = MF.DiplomacyBest()
		return m >= 2
	end,
	GetTopic = function() return Tx"Talk your way out" end,
	Execute = function(t)
		local b = bounty()
		local l, m, who = MF.DiplomacyBest()
		local chance = MF.DiplomacyPleaChance and MF.DiplomacyPleaChance(who, "Beg") or 0
		if math.random(100) <= chance then
			local nb = floor(b * (1 - (C.TalkOff[m] or 0)))
			setBounty(nb)
			talked[cont()] = nb
			if nb <= 0 then
				calmTown()
				Message(string.format(Tx"[%s explains, apologises and explains again.] \"...Fine. A misunderstanding, then. Off with you, and no more of it.\"", who.Name))
			else
				Message(string.format(Tx"[%s argues your case.] \"You talk well, I'll give you that. %d gold, then, and not a coin less.\"", who.Name, nb))
			end
		else
			talked[cont()] = b
			Message(string.format(Tx"[%s tries to talk the guard round.] \"Save it for the magistrate. Pay, or come quietly.\"", who.Name))
		end
	end,
}

Quest{
	Name = "MMMWE_Crime_Resist",
	NPC = C.GuardNPC,
	Slot = 3,
	Quest = false,
	CanShow = function() return bounty() > 0 end,
	GetTopic = function() return Tx"Resist arrest" end,
	Execute = function(t)
		local b = bounty()
		addBounty(max(C.ResistMin, b * C.ResistShare))
		if MF.RepDeed then MF.RepDeed("Standing", C.ResistStanding, {Crime = true}) end
		resisted = true
		guardsHostile()
		Message(Tx"\"Then pay with your blood!\"")
	end,
}

local function fightNear()
	local r2 = C.FightRange ^ 2
	for i = 0, Map.Monsters.count - 1 do
		local m = Map.Monsters[i]
		if m.Hostile and alive(m) and dist2(m, Party) <= r2 then return true end
	end
	return false
end

local function guardNear()
	local r2 = C.ArrestRange ^ 2
	for i = 0, Map.Monsters.count - 1 do
		local m = Map.Monsters[i]
		if isGuard(m) and not m.Hostile and alive(m) and dist2(m, Party) <= r2 then return m end
	end
end

local function tryArrest()
	if resisted or inArrest or Game.CurrentScreen ~= 0 or Game.Time < nextAsk then return end
	if bounty() <= 0 then return end
	if not guardNear() or fightNear() then return end
	nextAsk = Game.Time + C.AskAgain
	local npc = Game.NPC[C.GuardNPC]
	npc.Name = Tx"Guard"
	npc.Pic = C.GuardPic[cont()] or C.GuardPic[2]
	for i = 0, 5 do npc.Events[i] = 0 end
	inArrest = true
	evt.SpeakNPC{C.GuardNPC}
end

function events.ExitNPC(npc)
	if npc == C.GuardNPC then inArrest = false end
end

---------------------------------------------------------------------------
-- hooks
---------------------------------------------------------------------------

function events.LoadMap()
	switchContinent()
	resisted, inArrest = false, false
	warned, assaulted = {}, {}
	nextAsk = Game.Time + const.Minute * 5   -- a moment to look around first
end

local tick = 0
function events.Tick()
	if not vars or Game.CurrentScreen == nil then return end
	syncFine()
	tick = tick + 1
	if tick >= 30 then
		tick = 0
		local ok, err = pcall(tryArrest)
		if not ok then inArrest = false; if MF.LogWarning then MF.LogWarning("Crime: %s", tostring(err)) end end
	end
end

function MF.CrimeInfo()
	local t = {}
	for c, v in pairs(store()) do t[#t + 1] = string.format("%s: %d", tostring(c), v) end
	return string.format("bounties %s; showing continent %s; resisted here: %s",
		table.concat(t, ", "), tostring(viewCont()), tostring(resisted))
end

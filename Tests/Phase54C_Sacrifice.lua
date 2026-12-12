-- Run from the workspace root with standalone Lua 5.1, outside the game.
if AppPath then return end

local MF = {
	SummoningPageEligible = function() return true end,
	Text = function(s) return s end,
	LogInit1 = function() end,
}
Merge = {Functions = MF, Tables = {}}
events = {}
const = {
	Minute = 256, Skills = {}, Damage = {Fire=0, Air=1, Water=2, Earth=3, Light=9, Dark=10},
	Screens = {Game=0}, AIState = {Active=1, Dead=5, Dying=4, Removed=11},
	MonsterBuff = {Charm=1,Summoned=2,Enslave=11}, MonsterImmune = 65000,
}
local schools = {"Fire", "Air", "Water", "Earth", "Light", "Dark"}
for i, school in ipairs(schools) do const.Skills[school] = i end
local live, legacyCalls, procCalls, kills, awarded, effects, warnings
MF.QueueForcedHit = function() legacyCalls = legacyCalls + 1 end
MF.QueueElementalHit = function() procCalls = procCalls + 1 end
MF.LogWarning = function() warnings = warnings + 1 end
MF.PlaySummoningEffect = function(key, m)
	assert(key == "Sacrifice" and m.HP == 704)
	effects = effects + 1
end
Game = {
	Time=100, CurrentScreen=0, ClassesExtra={[36]={Kind=5, Step=2}}, ShowStatusText=function() end,
	MonstersTxt=setmetatable({}, {__index=function(_, id) return {Name="Creature "..id} end}),
	PlaceMonTxt={count=3, [1]="Lesser Earth Elemental", [2]="Tree"},
}
Map = {}
local pl = {
	Name="Tester", Class=36, Skills={}, GetIndex=function() return 7 end,
	GetSkill=function() return 20 end, IsConscious=function() return true end,
	SetRecoveryDelay=function(self, delay) self.RecoveryDelay=delay end,
}
for _,school in ipairs(schools) do pl.Skills[const.Skills[school]]=20 end
Party = {count=1, PlayersIndexes={[0]=7}, PlayersArray={[7]=pl}}
function SplitSkill(n) return n,4 end
local nextAddress = 0
mem = {dll={}, u4={}, StaticAlloc=function(size)
	nextAddress=nextAddress+size
	return nextAddress
end, call=function(addr, cc, a, b)
	if addr == 0x402E78 then
		assert(cc==2 and b==7*8+4)
		assert(live[a].HP==0)
		live[a].AIState=const.AIState.Dying
		kills=kills+1
		events.MonsterKilled(live[a],a)
	elseif addr == 0x438751 then
		assert(cc==2 and b==1 and live[a])
	elseif addr == 0x424D5B then
		assert(cc==1)
		awarded=awarded+a
	else
		error("Unexpected native call")
	end
end}
function events.cocalls(name, t)
	assert(name=="MonsterKillExp", "Sacrifice should not fire attack or spell handlers")
	assert(t.Monster==live[t.MonsterIndex])
	t.Exp=t.Exp+2
end

local main=assert(io.open("General/MMMWE_Main.lua","rb"))
local code=main:read("*a")
main:close()
local first=assert(code:find("local resPercentCache = {}",1,true))
local last=assert(code:find("-- autohook at 0x4259CF",first,true))
assert(loadstring("local MF = Merge.Functions\n"..code:sub(first,last-1)))()
-- Load the production status intercept, damage handler and reporter without
-- creating Win32 overlay resources in this standalone test.
local combatLog=assert(io.open("Global/MMMWE_CombatLog.lua","rb"))
local logCode=combatLog:read("*a")
combatLog:close()
local init=assert(logCode:find("-- INITIALIZATION",1,true))
assert(loadstring(logCode:sub(1,init-1), "@Global/MMMWE_CombatLog.lua"))()
events.CalcDamageToMonster = function()
	error("Sacrifice must not replay CalcDamageToMonster")
end
assert(loadfile("General/MMMWE_Summoning.lua"))()
assert(loadfile("General/MMMWE_SummoningSacrifice.lua"))()

local function actor(i, id, hp, res, ally, hostile)
	local m={
		["?ptr"]=0x2000+i, Id=id, NameId=0, HP=hp, FullHP=hp, Exp=10,
		Ally=ally, Group=0, Summoner=0, AIState=1, Hostile=hostile,
		X=10*i, Y=0, Z=20, StartX=10*i, StartY=0, StartZ=20,
		IsAgainst=function() return 0 end,
		GotHit=function(self, ref, reset) assert(self.HP>0 and ref==60 and not reset) end,
	}
	for _, s in ipairs(schools) do m[s.."Resistance"]=res end
	live[i]=m
	return m
end

local function setup(school, outdoor)
	events.BeforeLoadMap()
	for i in pairs(MMStatusOverlay.messages or {}) do MMStatusOverlay.messages[i]=nil end
	legacyCalls, procCalls, kills, awarded, effects, warnings = 0, 0, 0, 0, 0, 0
	pl.SP, pl.RecoveryDelay = 100, 0
	Map.Name = outdoor and "mock.odm" or "mock.blv"
	Map.IsOutdoor = function() return outdoor end
	live = {count=1}
	Map.Monsters = live
	local m = actor(0,79,704,0,9999,false)
	m.Summoner=60
	m.SpellBuffs={[2]={ExpireTime=2000}}
	vars={MMMWE_Summons={[7]={Map=Map.Name,Index=0,Id=m.Id,HP=m.FullHP,School=school,Until=2000}}}
	return m
end

MF.SetSacrificeDiagnostics(true)
for _, outdoor in ipairs{false,true} do
	for _, school in ipairs(schools) do
		local servant=setup(school,outdoor)
		local normal=actor(1,111,2000,0,0,true)
		local moderate=actor(2,112,2000,50,0,true)
		local high=actor(3,113,100,200,0,true)
		local immune=actor(4,114,2000,65000,0,true)
		local friendly=actor(5,115,2000,0,0,false)
		local ally=actor(6,116,2000,0,9999,true)
		live.count=7
		-- Distinguish the requested school from every other damage kind.
		for _, other in ipairs(schools) do if other~=school then immune[other.."Resistance"]=0 end end
		local ok, info=MF.UseSummonCommand(pl,"Sacrifice")
		assert(ok and info.Damage==512 and info.Targets==4)
		assert(pl.SP==90 and pl.RecoveryDelay==100 and servant.AIState==11 and effects==1)
		assert(normal.HP==2000 and moderate.HP==2000 and high.HP==100)
		assert(not MF.UseSummonCommand(pl,"Sacrifice"))
		events.Tick()
		assert(normal.HP==1488 and moderate.HP==1719 and high.HP==0 and immune.HP==2000)
		assert(friendly.HP==2000 and ally.HP==2000 and legacyCalls==0 and procCalls==0)
		assert(kills==1 and awarded==12 and pl.SP==90 and effects==1 and warnings==0)
		local log=MMStatusOverlay.messages
		local kind=const.Damage[school]
		assert(log[4].text=="Tester sacrifices Creature 79" and log[4].damageKind==nil)
		assert(log[3].text=="Sacrifice hits Creature 111 for 512 "..school.." damage" and log[3].damageKind==kind)
		assert(log[2].text=="Sacrifice hits Creature 112 for 281 "..school.." damage" and log[2].damageKind==kind)
		assert(log[1].text=="Sacrifice hits Creature 113 for 132 "..school.." damage" and log[1].damageKind==kind)
		assert(log[0].text=="Creature 114 is immune to "..school.." damage" and log[0].damageKind==kind)
		assert(log[5]==nil)
		local report=MF.GetSacrificeDiagnostics()
		assert(report:find("4 eligible, 3 damaged, 1 immune, 0 invalidated",1,true))
		assert(report:find("[3] Creature 113 (ID 113)",1,true))
		assert(report:find("resistance 200 | immune false | multiplier",1,true))
		assert(report:find("final queued damage 132",1,true))
		events.Tick()
		assert(normal.HP==1488 and moderate.HP==1719 and kills==1)
		assert(log[0].text=="Creature 114 is immune to "..school.." damage" and log[5]==nil)
	end
end

local servant=setup("Dark",true)
local m=actor(1,111,2000,65000,0,true)
live.count=2
assert(MF.UseSummonCommand(pl,"Sacrifice") and pl.SP==90 and servant.HP==0)
events.Tick()
assert(m.HP==2000 and effects==1 and kills==0)
assert(MF.GetSacrificeDiagnostics():find("1 eligible, 0 damaged, 1 immune",1,true))

servant=setup("Fire",false)
assert(not MF.UseSummonCommand(pl,"Sacrifice") and pl.SP==100 and servant.HP==704)
assert(next(MMStatusOverlay.messages)==nil)

-- A death in the slot is detectable even if its replacement has the same fingerprint.
setup("Fire",false)
m=actor(1,111,2000,0,0,true)
live.count=2
assert(MF.UseSummonCommand(pl,"Sacrifice"))
events.MonsterKilled(m,1)
local replacement=actor(1,111,2000,0,0,true)
events.Tick()
assert(replacement.HP==2000 and MF.GetSacrificeDiagnostics():find("1 invalidated",1,true))
assert(MMStatusOverlay.messages[0].text=="Tester sacrifices Creature 79" and not MMStatusOverlay.messages[1])

setup("Fire",false)
actor(1,111,2000,0,0,true)
live.count=2
assert(MF.UseSummonCommand(pl,"Sacrifice"))
replacement=actor(1,112,2000,0,0,true)
events.Tick()
assert(replacement.HP==2000)

setup("Fire",true)
m=actor(1,111,2000,0,0,true)
live.count=2
assert(MF.UseSummonCommand(pl,"Sacrifice"))
events.BeforeLoadMap() -- same map name, but a different load generation
events.Tick()
assert(m.HP==2000 and not MF.GetSacrificeDiagnostics())

-- A consumed servant's removed slot still supplies its faction relation, if
-- it remains the same actor. Other targets continue if that slot is reused.
servant=setup("Fire",false)
local hostile=actor(1,111,2000,0,0,true)
local neutral=actor(2,112,2000,0,0,true)
local friendly=actor(3,113,2000,0,0,true)
local charmed=actor(4,114,2000,0,0,true)
local enslaved=actor(5,115,2000,0,0,true)
local servantOnly=actor(6,116,2000,50,0,false)
local dead=actor(7,117,2000,0,0,true)
local newlyHostile=actor(8,118,2000,0,0,false)
local partyRelation=actor(9,119,2000,0,0,false)
servantOnly.IsAgainst=function(_,other)
	if other then assert(other==servant); return 2 end
	return 0
end
partyRelation.IsAgainst=function() return 2 end
live.count=10
assert(MF.UseSummonCommand(pl,"Sacrifice") and pl.SP==90 and servant.HP==0)
assert(not MF.GetActiveSummon(pl))
neutral.Hostile=false
friendly.Ally=9999
charmed.SpellBuffs={[1]={ExpireTime=Game.Time+1000}}
enslaved.SpellBuffs={[11]={ExpireTime=Game.Time+1000}}
dead.HP,dead.AIState=0,const.AIState.Dead
newlyHostile.Hostile=true
events.Tick()
assert(hostile.HP==1488 and servantOnly.HP==1719 and partyRelation.HP==1488)
assert(neutral.HP==2000 and friendly.HP==2000 and charmed.HP==2000 and enslaved.HP==2000)
assert(dead.HP==0 and newlyHostile.HP==2000)
assert(MF.GetSacrificeDiagnostics():find("8 eligible, 3 damaged, 0 immune, 5 invalidated",1,true))
assert(pl.SP==90 and effects==1 and not MF.GetActiveSummon(pl))

servant=setup("Fire",true)
hostile=actor(1,111,2000,0,0,true)
servantOnly=actor(2,112,2000,0,0,false)
servantOnly.IsAgainst=function(_,other)
	if other then assert(other==servant); return 2 end
	return 0
end
live.count=3
assert(MF.UseSummonCommand(pl,"Sacrifice"))
actor(0,999,2000,0,9999,false) -- reuse the consumed source's slot
events.Tick()
assert(hostile.HP==1488 and servantOnly.HP==2000 and pl.SP==90)

setup("Fire",false)
m=actor(1,111,2000,0,0,true)
live.count=2
assert(MF.UseSummonCommand(pl,"Sacrifice"))
events.LeaveMap()
Map.Name="next.odm"
events.Tick()
assert(m.HP==2000 and not MF.GetSacrificeDiagnostics() and pl.SP==90)

setup("Fire",false)
MF.SetSacrificeDiagnostics(false)
m=actor(1,111,2000,0,0,true)
live.count=2
assert(MF.UseSummonCommand(pl,"Sacrifice"))
m.FireResistance=65000
events.Tick()
assert(m.HP==2000 and not MF.GetSacrificeDiagnostics())
MF.QueueForcedHit(7,1,123,0)
assert(legacyCalls==1 and procCalls==0)

pl.Name="Chandra"
servant=setup("Earth",false)
servant.NameId=1
m=actor(1,111,2000,0,0,true)
m.NameId, m.EarthResistance, live.count=2, const.MonsterImmune, 2
assert(MF.UseSummonCommand(pl,"Sacrifice"))
events.Tick()
assert(m.HP==2000 and pl.SP==90)
assert(MMStatusOverlay.messages[1].text=="Chandra sacrifices Lesser Earth Elemental")
assert(MMStatusOverlay.messages[0].text=="Tree is immune to Earth damage")

setup("Fire",false)
m=actor(1,111,2000,0,0,true)
m.NameId, m.EarthResistance, live.count=2, const.MonsterImmune, 2
assert(MF.UseSummonCommand(pl,"Sacrifice"))
events.Tick()
assert(m.HP==1488 and MMStatusOverlay.messages[0].text=="Sacrifice hits Tree for 512 Fire damage")

local report=MF.ReportSacrificeOutcome
MF.ReportSacrificeOutcome=function() error("Overlay unavailable") end
setup("Fire",false)
m=actor(1,111,100,0,0,true)
live.count=2
assert(MF.UseSummonCommand(pl,"Sacrifice"))
events.Tick()
assert(m.HP==0 and kills==1 and awarded==12 and pl.SP==90)
MF.ReportSacrificeOutcome=report
print("Phase 5.4C Sacrifice resistance, deferred targeting and Combat Log checks passed")

-- A stage-2 Earth summon supplies its boosted HP to the unchanged commands.
setup("Earth",true)
Game.ClassesExtra[42]={Kind=5,Step=2}
pl.Class,pl.LevelBase,pl.Skills=42,50,{[const.Skills.Earth]=20}
Party.X,Party.Y,Party.Z=0,0,20
function SummonMonster(id,x,y,z)
	local i=live.count
	local m=actor(i,id,1,0,0,false)
	m.X,m.Y,m.Z=x,y,z
	m.Attack1,m.SpellBuffs={}, {[2]={ExpireTime=0}}
	live.count=i+1
	return m,i
end
MF.PlaySummoningEffect=function(key,m)
	assert(m.FullHP==774)
	if key=="Sacrifice" then assert(m.HP==774); effects=effects+1 end
end
assert(MF.SummonElemental(pl,"Earth"))
servant=MF.GetActiveSummon(pl)
assert(servant.FullHP==774 and servant.HP==774 and pl.SP==50)
servant.HP,pl.RecoveryDelay=500,0
assert(MF.GetSummonCommandInfo(pl,"Reinforce").Heal==270)
assert(MF.UseSummonCommand(pl,"Reinforce") and servant.HP==770 and pl.SP==40)
pl.RecoveryDelay=0
assert(MF.GetSummonCommandInfo(pl,"Reinforce").Heal==4)
assert(MF.UseSummonCommand(pl,"Reinforce") and servant.HP==774 and pl.SP==30)
local resisted=actor(2,111,2000,50,0,true)
local immune=actor(3,112,2000,const.MonsterImmune,0,true)
live.count=4
pl.RecoveryDelay=0
assert(MF.GetSummonCommandInfo(pl,"Sacrifice").Damage==547)
assert(MF.UseSummonCommand(pl,"Sacrifice") and pl.SP==20 and servant.HP==0)
events.Tick()
assert(resisted.HP==1699 and immune.HP==2000 and effects==1 and not MF.GetActiveSummon(pl))
assert(legacyCalls==0 and procCalls==0)
print("Phase 5.7 Reinforce and resistance-adjusted Sacrifice inherited spawn HP")

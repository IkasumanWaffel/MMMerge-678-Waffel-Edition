-- Run from the workspace root with Lua 5.1.
-- Native structs and event callbacks are mocked, including the EAX input.
-- MMExtension sets AppPath before loading game scripts. Exit before assigning
-- any mock globals if this test is accidentally placed in Scripts/General.
if AppPath then return end

local schools = {"Fire", "Air", "Water", "Earth", "Light", "Dark"}
local expected = {
 Fire={300, 70, 149, 119}, Air={320, 70, 119, 95}, Water={260, 70, 149, 119},
 Earth={180, 70, 186, 149}, Light={260, 80, 142, 113}, Dark={240, 100, 149, 119},
}
local tickNow, outdoor = 100, false
local hook, hookCount, spawnFails
local PLAY = 0
Merge = {Functions = {SummoningPageEligible = function() return true end}, Tables = {}}
events = {}
vars = {}
const = {
 Minute=256, Skills={}, Damage={}, Screens={Game=PLAY},
 AIState={Stand=0, Active=1, MeleeAttack=2, Dead=3, Dying=4, Removed=11, Pursue=7},
 MonsterImmune=65000, MonsterBuff={Summoned=2},
}
for i,school in ipairs(schools) do
 const.Skills[school]=i
 const.Damage[school]=i-1
end
local tpls = {}
for i,id in ipairs{73,82,76,79,241,397} do
 local school=schools[i]
 tpls[id]={Name=school, AIType=1, MoveSpeed=25+i, AttackRecovery=expected[school][2]}
end
Game = {
 CurrentScreen=PLAY, Time=tickNow, MonstersTxt=tpls,
 ClassesExtra={[36]={Kind=5, Step=2}}, ShowStatusText=function() end,
}
local p = {
 Name="Tester", Class=36, LevelBase=10, SP=200, RecoveryDelay=0, Skills={1,1,1,1,1,1},
 GetIndex=function() return 7 end,
 GetSkill=function(self,skill) return self.Skills[skill] end,
 IsConscious=function() return true end,
 SetRecoveryDelay=function(self,delay) self.RecoveryDelay=delay end,
}
Party = {count=1, PlayersIndexes={[0]=7}, PlayersArray={[7]=p}, X=0, Y=0, Z=0}
Map = {IsOutdoor=function() return outdoor end}
function SplitSkill(val) if val>=400 then return val-400,4 end; return val,1 end
function SummonMonster(id,x,y,z)
 if spawnFails then return end
 local i=Map.Monsters.count
 local m={
  Id=id, X=x, Y=y, Z=z, HP=10, FullHP=10, AIState=0, Attack1={},
  SpellBuffs={[2]={ExpireTime=0}}, ["?ptr"]=0x1200+i, SpeedX=11,
  -- Simulate two initializers with distinct template velocities.
  MoveSpeed=tpls[id].MoveSpeed, Velocity=outdoor and tpls[id].MoveSpeed or 1,
 }
 Map.Monsters[i]=m
 Map.Monsters.count=i+1
 return m,i
end
local instruction=string.char(0x89,0x83,0x84,0,0,0)
mem={
 string=function(addr,len) assert(addr==0x404091 and len==6); return instruction end,
 autohook=function(addr,fn)
  assert(addr==0x404091)
  hook,hookCount=fn,(hookCount or 0)+1
 end,
}
assert(loadfile("General/MMMWE_Summoning.lua"))()
local mf=Merge.Functions
events.GameInitialized2()
assert(hook and hookCount==1)

local function assignment(m,raw)
 local cpu={ebx=m["?ptr"],eax=raw}
 hook(cpu)
 return cpu.eax
end

for _,kind in ipairs{"indoors","outdoors"} do
 outdoor=kind=="outdoors"
 Map.Name=outdoor and "test.odm" or "test.blv"
 Map.Monsters={count=0}
 for _,school in ipairs(schools) do
  local v=expected[school]
  p.RecoveryDelay,p.SP=0,200
  assert(mf.SummonElemental(p,school))
  local m,d=mf.GetActiveSummon(p)
  assert(m.MoveSpeed==v[1] and m.Velocity==v[1] and m.SpeedX==11,school)
  assert(tpls[m.Id].MoveSpeed~=v[1] and tpls[m.Id].AttackRecovery==v[2],school)
  m.AIState=const.AIState.MeleeAttack
  assert(assignment(m,149)==v[3])
  assert(m.AttackRecovery==d.Stats.Recovery,"hook should change EAX only")
  p.RecoveryDelay=0
  assert(mf.UseSummonCommand(p,"Empower"))
  assert(assignment(m,149)==v[4],school)
  -- Same-map saves from the earlier version can contain template velocity.
  m.MoveSpeed,m.Velocity,m.AttackRecovery=2,3,47
  local savedStats=d.Stats
  d.Stats=nil
  events.AfterLoadMap()
  assert(m.MoveSpeed==v[1] and m.Velocity==v[1] and m.AttackRecovery==47,school)
  assert(mf.GetActiveSummon(p)==m)
  d.Stats=savedStats
  local info=mf.SummonInfo(p)
  assert(info:find(kind,1,true) and info:find("Velocity "..v[1],1,true))
  assert(info:find("Native template AttackRecovery: "..v[2],1,true))
  assert(info:find("Monster level: live 10; saved spawn 10",1,true))
  assert(info:find("live cooldown remaining 47",1,true))
  assert(info:find("applied "..v[4],1,true))
  m.Velocity=1
  events.Tick()
  assert(m.Velocity==v[1] and m.SpeedX==11)
  if school=="Air" then
   assert(assignment(m,2)==1,"round combined 0.64 once")
   assert(assignment(m,298)==191,"apply to the native Slow-adjusted input")
  end
  Game.Time=d.Empower.Until
  assert(assignment(m,149)==v[3] and d.LastMeleeRecovery.EmpowerMultiplier==1)
  events.Tick()
  assert(d.Empower==nil and m.Attack1.DamageAdd==savedStats.Add)
  Game.Time=tickNow
 end
 local m=mf.GetActiveSummon(p)
 events.LeaveMap()
 assert(m.AIState==const.AIState.Removed and not mf.GetActiveSummon(p))
end

p.RecoveryDelay,p.SP=0,200
assert(mf.SummonElemental(p,"Earth"))
local m,d=mf.GetActiveSummon(p)
m.AIState=const.AIState.MeleeAttack
assert(assignment(m,0)==0 and assignment(m,0xFFFFFFFF)==0xFFFFFFFF)
assert(assignment(m,0x7FFFFFFF)==0x7FFFFFFF)
assert(assignment({["?ptr"]=0x1200},149)==149,"removed servant or unrelated pointer")
Game.TurnBased=true
m.Velocity=180
assert(assignment(m,149)==149)
Game.TurnBased=false
Game.LoadingScreen=true
assert(assignment(m,149)==149)
Game.LoadingScreen=false
m.AIState=const.AIState.Pursue
assert(assignment(m,149)==149)
m.AIState=const.AIState.MeleeAttack
m.Ally=0
assert(assignment(m,149)==149)
m.Ally=9999
local sameMap=Map.Name
Map.Name="elsewhere"
assert(assignment(m,149)==149)
Map.Name=sameMap
d.LastMeleeRecovery={Native=149,Applied=119,Empowered=true}
assert(mf.SummonInfo(p):find("school multiplier not recorded",1,true))
spawnFails=true
p.RecoveryDelay=0
assert(not mf.SummonElemental(p,"Fire") and mf.GetActiveSummon(p)==m and p.SP==180)

spawnFails=false
local other={}
for k,v in pairs(p) do other[k]=v end
other.Name,other.SP,other.GetIndex="Other",200,function() return 8 end
Party.count,Party.PlayersIndexes[1],Party.PlayersArray[8]=2,8,other
assert(mf.SummonElemental(other,"Air"))
local air=mf.GetActiveSummon(other)
air.AIState=const.AIState.MeleeAttack
other.RecoveryDelay=0
assert(mf.UseSummonCommand(other,"Empower"))
assert(assignment(air,149)==95 and assignment(m,149)==186,"servants have independent multipliers")

-- A signature mismatch leaves the native path alone.
instruction="changed"
assert(loadfile("General/MMMWE_Summoning.lua"))()
events.GameInitialized2()
assert(hookCount==1 and mf.SummonInfo(p):find("hook: unavailable",1,true))

-- The command still hands off the original raw damage in Phase 5.4C.
local queued
mf.MonsterResistanceMultiplier=function() return 1 end
mf.QueueSummonSacrifice=function(...) queued={...}; return true end
local target=Map.Monsters.count
Map.Monsters[target]={HP=50, Ally=0, AIState=0, Hostile=true, X=10,Y=0,Z=0,
 EarthResistance=65000, ["?ptr"]=0x9000}
Map.Monsters.count=target+1
local hp=m.HP
p.Skills[const.Skills.Earth]=401
assert(mf.UseSummonCommand(p,"Sacrifice"))
assert(queued[1]==7 and queued[2][1]==target and queued[3]==math.floor(hp/2+8))
assert(queued[4]=="Earth" and p.SP==170 and m.AIState==const.AIState.Removed)
print("Phase 5.4B movement, cooldown, identity, diagnostics and load regression checks passed")

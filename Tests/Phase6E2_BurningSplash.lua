-- Phase 6E.2. Model the verified native frame wrapper, never call a resolver directly.
if AppPath then return end
local MF={}
Merge={Functions=MF}
events={}
const={AIState={Dead=5,Dying=4,Removed=11},Damage={Fire=0},
 MonsterBuff={Charm=4,Enslave=6},MonsterImmune=65000,Screens={Game=0},ObjectRefKind={Monster=3}}
Game={Version=8,TurnBased=true,CurrentScreen=0,Time=100,MonstersTxt={[75]={Name="Fire"},[1]={Name="Foe"}}}
assert(loadfile("General/MMMWE_SummoningSacrifice.lua"))()
events={}

local rawHook,frameHook,foreign,sigMismatch
local list,round,phase=0x521568,0x509C98,0x509C9C
local registers={[list]=0,[round]=2,[phase]=2}
local inNative, nativeCalls, reactionCalls, killEvents, xp, sp, recovery=false,0,0,0,0,100,0
local behavior
local sourceSlot=0
local birth={}
local record={School="Fire",Stats={SummonTier=4}}
local caster, primary, attacker
local warnings,logs={},{}
mem={i4=registers,hooks={},MovedCode={},
 string=function(p,n)
  local bytes=({
   [0x438F0E]={0x50,0x51,0x56,0xB9,0xF0,0xD8,0x51,0,0xE8,0x36,0xCA,0xFE,0xFF},
   [0x461451]={0xE8,0x5B,0x06,0xFA,0xFF,0xE8,0x63,0x8F,0,0,0xEB,0x07},
   [0x46A3EA]={0xE9,0x3F,0xC5,0xFC,0xFF},
   [0x436E1D]={0x83,0x25,0x68,0x15,0x52,0,0,0xC9,0xC3}})[p]
  assert(bytes and #bytes==n)
  return sigMismatch and p==0x436E1D and "" or string.char(unpack(bytes))
 end,
 autohook=function(p,fn) assert(p==0x438F0E); rawHook=fn end,
 hookcall=function(p,nreg,nstack,fn)
  assert(p==0x461456 and nreg==0 and nstack==0 and not foreign)
  frameHook=fn
 end,
 call=function(p,cc,index,ref)
  assert(not inNative and p==0x402E78 and cc==2 and ref==3 and Map.Monsters[index].HP==0)
  killEvents=killEvents+1
  local m=Map.Monsters[index]
  events.MonsterKilled(m,index)
  -- Model the installed allied MonsterKilled consumer.
  xp=xp+m.Experience
  if behavior then behavior(index,m) end
 end}
local function actor(i,x,res,opts)
 opts=opts or {}
 local m={Id=i==0 and 75 or 1,NameId=0,HP=opts.HP or 100,Experience=opts.Exp or 11,
  Ally=i==0 and 9999 or opts.Ally or 0,Group=0,Summoner=0,AIState=1,FireResistance=res,
  ["?ptr"]=100+i,X=x,Y=0,Z=opts.Z or 0,StartX=x,StartY=0,StartZ=0,SpellBuffs={},Relation=opts.Relation or 1}
 function m:IsAgainst()
  if self.Fail then error("injected hostility failure") end
  return self.Relation
 end
 function m:GotHit(ref,reset)
  assert(not inNative and ref==3 and not reset)
  reactionCalls=reactionCalls+1
  if behavior then behavior(i,self) end
 end
 Map.Monsters[i]=m
 Map.Monsters.count=math.max(Map.Monsters.count,i+1)
 return m
end
MF.GetSummonRangedSource=function(i)
 if i==sourceSlot and caster and caster.HP>0 and caster.AIState~=11 then return caster,record end
end
MF.SummonLifecycle={ActorBirth=function(i) return birth[i] end}
MF.LogWarning=function(_,reason) warnings[#warnings+1]=reason end
MF.MonsterResistanceMultiplier=function(r)
 assert(r<65000)
 local p=r/(r+30)
 return 1-(.5*p+.25*p^2+.125*p^3+.0625*p^4)
end
MF.ReportSummonPassive=function(school,source,name,damage)
 assert(not inNative and school=="Fire" and source=="Fire" and name=="Foe")
 logs[#logs+1]=damage
end
function WhoHitMonster() return attacker,1 end
local function init()
 assert(loadfile("General/MMMWE_SummoningPassives.lua"))()
 events.GameInitialized2()
 assert(rawHook)
 MF.SetSummonPassiveDiagnostics(true)
end
init()
assert(frameHook and MF.GetSummonPassiveDiagnostics().TurnBasedSplash)

local roll,count=1,0
local random=math.random
math.random=function(n) assert(n==100); count=count+1; return roll end
local function reset(tb)
 events.BeforeLoadMap()
 Game.TurnBased=tb~=false
 registers[list],registers[round],registers[phase]=0,2,2
 Game.Paused,Game.LoadingScreen=false,false
 Map={Name="mock.blv",Monsters={count=0}}
 birth,behavior,logs={},nil,{}
 reactionCalls,killEvents,xp,count=0,0,0,0
 caster,primary=actor(0,-20,0),actor(1,0,0)
 sourceSlot=0
 record={School="Fire",Stats={SummonTier=4}}
 return actor(2,50,0)
end

local function attack(loss,opts)
 opts=opts or {}
 local a=opts.Repeat or {Monster=caster,MonsterIndex=opts.SourceIndex or 0,MonsterAction=opts.Action or 0,
  Object=opts.Object,Spell=opts.Spell,Player=opts.Player}
 attacker=a
 local cpu={eax=opts.Raw or 100,ecx=0,esi=101}
 if not opts.Miss then rawHook(cpu) end
 primary.HP=math.max(0,primary.HP-loss)
 if loss>0 and primary.HP==0 then events.MonsterKilled(primary,1) end
 local t={MonsterIndex=1,Handled=opts.Handled}
 events.AfterMonsterAttacked(t,attacker)
 events.AfterMonsterAttacked(t,attacker)
 return a,cpu.eax
end

local function frame(work,busy)
 local before=nativeCalls
 registers[list]=2
 local result=frameHook({},function()
  nativeCalls=nativeCalls+1
  inNative=true
  work()
  inNative=false
  registers[list]=busy and 1 or 0
  return 0x521A1C
 end)
 assert(result==0x521A1C and nativeCalls==before+1 and sp==100 and recovery==0)
end

for tier,chance in ipairs{0,10,15,20,25} do
 for _,delta in ipairs{0,1} do
  local m=reset()
  record.Stats.SummonTier=tier
  roll=math.max(1,chance+delta)
  frame(function() attack(9); events.Tick(); assert(m.HP==100) end)
  assert(m.HP==(tier>1 and delta==0 and 70 or 100))
  assert(count==(tier>1 and 1 or 0))
 end
end
roll=1

local function refused(loss,opts,setup)
 local m=reset()
 if setup then setup() end
 frame(function() attack(loss,opts) end)
 assert(m.HP==100 and count==0)
end
refused(0,{Miss=true})
refused(0,{})
refused(3,{Raw=0})
refused(3,{},function() primary.FireResistance=65000 end)
refused(4,{Action=2,Spell=11})
refused(4,{Action=3})
refused(4,{Object={Spell=11}})
refused(4,{Player={}}) -- player-attributed Sacrifice cannot create a primary token
refused(4,{SourceIndex=25}) -- ordinary, unregistered allied and Reanimate sources lack a registry match
refused(4,{Handled=true})
refused(4,{},function() caster.AIState=11 end)

local m=reset()
attack(4) -- a turn-based callback outside the verified frame never queues work
events.Tick()
assert(m.HP==100 and count==0)
local closest=actor(3,10,65000)
local tied=actor(4,-50,0)
local fourth=actor(5,51,0)
local neutral=actor(6,1,0,{Relation=0})
local friendly=actor(7,2,0,{Ally=9999})
local vertical=actor(8,0,0,{Z=251})
local charmed=actor(9,3,0)
local enslaved=actor(10,4,0)
charmed.SpellBuffs[4]={ExpireTime=101}
enslaved.SpellBuffs[6]={ExpireTime=101}
m.FireResistance=50
tied.HP=11
primary.HP=5
frame(function()
 local a,raw=attack(5,{Raw=101,Object={Spell=0}})
 assert(raw==101 and primary.HP==0 and m.HP==100)
 local t=MF.GetSummonPassiveDiagnostics()
 assert(t.HPLost==5 and t.SplashTargets=="3,2,4" and math.abs(t.SplashRaw-30.3)<1e-10)
 attack(0,{Repeat=a,Raw=101})
end)
assert(m.HP==83 and tied.HP==0 and closest.HP==100 and fourth.HP==100)
assert(neutral.HP==100 and friendly.HP==100 and vertical.HP==100 and charmed.HP==100 and enslaved.HP==100)
assert(count==1 and killEvents==1 and xp==11 and #logs==2 and logs[1]==17 and logs[2]==11)
assert(MF.GetSummonPassiveDiagnostics().SplashSettlement==0x46145B)

m=reset()
frame(function()
 attack(7,{Raw=108}) -- already modified native raw (for example by Empower)
 local first=MF.GetSummonPassiveDiagnostics().SplashAttack
 attack(8,{Raw=40})
 assert(MF.GetSummonPassiveDiagnostics().SplashAttack~=first)
end)
assert(m.HP==56 and count==2 and reactionCalls==2) -- round(32.4) + 12

for _,change in ipairs{
 function() caster.HP=0 end,
 function() events.MonsterKilled(caster,0) end, -- a revived source still lost its original death version
 function() caster.AIState=11 end,
 function() birth[0]={} end,
 function() record={School="Fire",Stats={SummonTier=4}} end,
 function() events.BeforeLoadMap() end,
 function() events.LeaveMap() end,
 function() events.LeaveGame() end,
 function() events.TurnBasedStopped(); events.TurnBasedStarted() end,
 function() Game.TurnBased=false end,
 function() registers[phase]=1 end,
 function() registers[round]=3 end,
} do
 m=reset()
 frame(function() attack(9); change() end)
 events.Tick()
 assert(m.HP==100)
end
m=reset()
frame(function() attack(9) end,true)
registers[list]=0
frame(function() end)
assert(m.HP==100) -- abandoned rather than replayed

for _,change in ipairs{
 function(t) t.X=300 end,
 function(t) t.HP=0; events.MonsterKilled(t,3); actor(3,20,0) end,
 function(t) t.AIState=11 end,
 function() birth[3]={}; actor(3,20,0) end,
 function(t) t.SpellBuffs[4]={ExpireTime=101} end,
 function(t) t.SpellBuffs[6]={ExpireTime=101} end,
 function(t) t.Relation=0 end,
} do
 m=reset()
 m.X=10
 local invalidated=actor(3,20,0)
 local survivor=actor(4,30,0)
 fourth=actor(5,40,0)
 behavior=function(i)
  if i~=2 then return end
  change(invalidated)
  -- Even an unrelated event callback cannot nest the raw attack passive.
  attack(1)
 end
 frame(function() attack(8) end)
 assert(Map.Monsters[3].HP==100 and survivor.HP==70 and fourth.HP==100 and count==1)
end

m=reset()
m.Fail=true
frame(function() attack(10) end)
assert(m.HP==100 and #warnings==1)
m.Fail=false
behavior=function() error("injected native reaction failure") end
frame(function() attack(10) end)
assert(m.HP==70 and #warnings==2) -- committed HP change never retried
behavior=nil
frame(function() end)
assert(m.HP==70)
frame(function() attack(10) end)
assert(m.HP==40)

m=reset(false)
frame(function() attack(3) end)
assert(m.HP==100)
events.Tick()
assert(m.HP==70 and MF.GetSummonPassiveDiagnostics().SplashSettlement=="Tick")
events.Tick()
assert(m.HP==70)

frameHook=nil
foreign=true
mem.hooks[0x461456]=true
init()
assert(not frameHook and not MF.GetSummonPassiveDiagnostics().TurnBasedSplash)
m=reset(false)
attack(10)
events.Tick()
assert(m.HP==70)
foreign,sigMismatch=false,true
mem.hooks[0x461456]=nil
init()
assert(not frameHook and not MF.GetSummonPassiveDiagnostics().TurnBasedSplash)
math.random=random
print("Phase 6E.2 verified-boundary, Burning Splash damage, lifecycle and attribution mocks passed")

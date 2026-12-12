-- Standalone Lua 5.1. Mock MM8's ordinary pre-resistance and post-attack events.
if AppPath then return end
local MF={}
Merge={Functions=MF}
events={}
const={AIState={Dead=5,Dying=4,Removed=11}, Damage={Light=9,Dark=10,Fire=0,Water=2},
 MonsterKind={Undead=1,Elemental=8},Bolster={MonsterType={Unknown=0,Construct=20}},
 MonsterBuff={Slow=7},MonsterImmune=65000,Minute=256,Screens={Game=0},ObjectRefKind={Monster=3}}
local hook
mem={string=function(p,n,binary)
 assert(p==0x438F0E and n==13 and binary)
 return string.char(0x50,0x51,0x56,0xB9,0xF0,0xD8,0x51,0,0xE8,0x36,0xCA,0xFE,0xFF)
end,autohook=function(p,fn) assert(p==0x438F0E); hook=fn end}
local classes={[397]=1,[79]=8,[262]=20,[10]=14,[11]=14}
Game={Time=100,CurrentScreen=0,Bolster={MonstersSource={}},
 MonstersTxt=setmetatable({},{__index=function(_,id) return {Name="Creature "..id} end}),
 IsMonsterOfKind=function(id,k) return classes[id]==k and 1 or 0 end}
for id,kind in pairs(classes) do Game.Bolster.MonstersSource[id]={Type=kind} end
local source={Id=243,HP=100,FullHP=150,["?ptr"]=100}
local record={School="Light",Stats={Mastery=4,SummonTier=5}}
local foe={Id=397,HP=100,Ally=0,["?ptr"]=101,AIState=1}
Map={Name="mock.odm",Monsters={count=2,[0]=source,[1]=foe}}
local attacker
function WhoHitMonster() return attacker,1 end
MF.GetSummonRangedSource=function(i) if i==0 then return source,record end end
local log={}
MF.ReportSummonPassive=function(...) log[#log+1]={...} end
assert(loadfile("General/MMMWE_SummoningPassives.lua"))()
events.GameInitialized2()
assert(hook)
MF.SetSummonPassiveDiagnostics(true)

for i=1,5 do
 assert(MF.GetSummonPassive("Air",i).RecoveryMultiplier==(i==5 and .70 or .80))
 assert(MF.SummonSwiftnessMultiplier(i)==(i==5 and .70 or .80))
 assert(MF.SummonStoneResistance(90,i)==(i==5 and 140 or 120))
end
assert(MF.SummonStoneResistance(130,5)==150)
MF.SetSummonPassiveStage("A",false)
assert(MF.SummonSwiftnessMultiplier(5)==.80 and MF.SummonStoneResistance(90,5)==120)
MF.SetSummonPassiveStage("A",true)
print("Phase 5.4E.5 Stage A statistical profiles passed")

local function begin(school,tier,ranged)
 record.School,record.Stats.SummonTier=school,tier
 attacker={Monster=source,MonsterIndex=0,MonsterAction=0,Object=ranged and {}}
 local cpu={eax=100,ecx=const.Damage[school],esi=101}
 hook(cpu)
 return cpu
end
local function done(hp)
 foe.HP=hp
 events.AfterMonsterAttacked({MonsterIndex=1},attacker)
 events.AfterMonsterAttacked({MonsterIndex=1},attacker)
end
for tier,expected in ipairs{110,115,120,125,135} do
 foe.HP=100
 local cpu=begin("Light",tier,tier%2==1)
 assert(cpu.eax==expected and attacker.SummonUndeadBane)
 hook(cpu)
 assert(cpu.eax==expected)
 done(80)
end
foe.Id,foe.HP=10,100
assert(begin("Light",5).eax==100 and not attacker.SummonUndeadBane)
done(80)
MF.SetSummonPassiveStage("B",false)
foe.Id,foe.HP=397,100
assert(begin("Light",5,true).eax==100)
done(80)
MF.SetSummonPassiveStage("B",true)

for tier,expected in ipairs{0,2,4,6,8} do
 source.HP,foe.Id,foe.HP=100,10,40
 assert(begin("Dark",tier,tier%2==1).eax==100)
 done(-60)
 assert(source.HP==100+expected)
end
for _,excluded in ipairs{397,79,262,999} do
 source.HP,foe.Id,foe.HP=100,excluded,100
 begin("Dark",5,true)
 done(50)
 assert(source.HP==100)
end
source.HP,foe.Id,foe.HP=149,10,100
begin("Dark",5,true)
done(50)
assert(source.HP==150 and MF.GetSummonPassiveDiagnostics().Healed==1)
assert(log[#log][1]=="Dark" and log[#log][4]==1)
print("Phase 5.4E.5 Stage B pre-resistance and capped Life Drain passed")

local originalRandom=math.random
local rng=1
math.random=function(n) assert(n==100); return rng end
local slow={ExpireTime=0,Skill=0,Power=0}
function slow:Set(time,skill,power) self.ExpireTime,self.Skill,self.Power=time,skill,power end
local statusRolls,passes=0,true
foe.SpellBuffs={[7]=slow}
foe.CalcHitByEffect=function(_,kind)
 assert(kind==2)
 statusRolls=statusRolls+1
 return passes
end
for tier,minutes in ipairs{0,1,1.5,2,3} do
 foe.HP,foe.WaterResistance,slow.ExpireTime=100,0,0
 begin("Water",tier)
 done(70)
 assert(slow.ExpireTime==(minutes>0 and Game.Time+minutes*const.Minute or 0))
end
assert(statusRolls==4)
foe.HP,foe.WaterResistance,slow.ExpireTime=100,65000,0
begin("Water",5)
done(80)
assert(statusRolls==4 and slow.ExpireTime==0)
foe.HP,foe.WaterResistance,passes=100,40,false
begin("Water",5)
done(80)
assert(statusRolls==5 and slow.ExpireTime==0 and MF.GetSummonPassiveDiagnostics().SlowResisted)
foe.HP,passes,slow.ExpireTime,slow.Power=100,true,Game.Time+5,3
begin("Water",5)
done(80)
assert(slow.ExpireTime==Game.Time+5 and slow.Power==3)
foe.HP,slow.Power,rng=100,2,26
begin("Water",5)
done(80)
assert(slow.ExpireTime==Game.Time+5 and statusRolls==6)
rng=25
foe.HP=100
begin("Water",5)
done(100)
assert(statusRolls==6)
foe.HP=100
begin("Water",5)
done(70)
assert(slow.ExpireTime==Game.Time+3*const.Minute and statusRolls==7)
print("Phase 5.4E.5 Stage C proc, status save and Slow refresh passed")

local reactions,kills=0,0
local function splashFoe(i,x,res,hostility,ally,hp)
 local m={Id=10,NameId=0,HP=hp or 100,Ally=ally or 0,Group=0,["?ptr"]=100+i,
  AIState=1,X=x,Y=0,Z=0,StartX=x,StartY=0,StartZ=0,FireResistance=res,
  IsAgainst=function() return hostility end,
  GotHit=function(self,ref,reset)
   assert(self.HP>0 and ref==3 and reset==false)
   reactions=reactions+1
   local cpu={eax=100,ecx=0,esi=101}
   hook(cpu) -- secondary native callbacks cannot start another proc
   assert(cpu.eax==100)
  end}
 Map.Monsters[i]=m
 return m
end
foe.X,foe.Y,foe.Z=0,0,0
local one=splashFoe(2,30,0,1,0,20)
local immune=splashFoe(3,10,65000,1)
local resisted=splashFoe(4,20,50,1)
local fourth=splashFoe(5,40,0,1)
local neutral=splashFoe(6,5,0,0)
local friendly=splashFoe(7,4,0,1,9999)
local distant=splashFoe(8,251,0,1)
Map.Monsters.count=9
mem.call=function(addr,cc,index,ref)
 assert(addr==0x402E78 and cc==2 and ref==3 and Map.Monsters[index].HP==0)
 kills=kills+1
 events.MonsterKilled(Map.Monsters[index],index)
end
MF.MonsterResistanceMultiplier=function(r)
 assert(r<65000)
 local p=r/(r+30)
 return 1-(.5*p+.25*p^2+.125*p^3+.0625*p^4)
end
foe.HP=100
begin("Fire",5)
done(40)
assert(one.HP==20 and resisted.HP==100)
events.Tick()
assert(one.HP==0 and resisted.HP==84 and immune.HP==100 and fourth.HP==100)
assert(neutral.HP==100 and friendly.HP==100 and distant.HP==100 and foe.HP==40)
assert(reactions==1 and kills==1)
local d=MF.GetSummonPassiveDiagnostics()
assert(d.SplashQueued==3 and d.SplashDamaged==2 and d.SplashDamage==36 and d.SplashImmune==1)
events.Tick()
assert(reactions==1 and kills==1)

-- A death in the chosen slot invalidates even a structurally identical replacement.
foe.HP=100
begin("Fire",5)
done(40)
events.MonsterKilled(resisted,4)
local replacement=splashFoe(4,20,50,1)
events.Tick()
assert(replacement.HP==100 and fourth.HP==70)
foe.HP,fourth.HP=100,100
begin("Fire",5)
done(40)
events.BeforeLoadMap()
events.Tick()
assert(fourth.HP==100)
MF.SetSummonPassiveStage("D",false)
begin("Fire",5)
done(40)
events.Tick()
assert(fourth.HP==100)
math.random=originalRandom
print("Phase 5.4E.5 Stage D isolated splash, resistance and identity passed")

-- Standalone Lua 5.1. Native scheduler and allocation writes are supplied by the fixture.
if AppPath then return end
local MF={}
Merge={Functions=MF,Tables={}}
local function noop() end
MF.LogInit1,MF.LogInit2,MF.LogInfo=noop,noop,noop
function Log() end
local status
local handlers={}
events=setmetatable({},{__newindex=function(_,key,fn)
 handlers[key]=handlers[key] or {}
 table.insert(handlers[key],fn)
end})
local function fire(key,...)
 for _,fn in ipairs(handlers[key] or {}) do fn(...) end
end
local uniqueSchools={"Fire","Air","Water","Earth","Light","Dark"}
local skills,damage={},{}
for i,school in ipairs(uniqueSchools) do skills[school],damage[school]=i,i-1 end
damage.Phys=6
const={Minute=256,Skills=skills,Damage=damage,MonsterImmune=65000,MonsterBuff={Summoned=2},
 Screens={Game=0,SpellBook=8},ObjectRefKind={Object=2,Party=4,Monster=3},
 AIState={Stand=0,Active=1,MeleeAttack=2,RangedAttack=3,Dying=4,Dead=5,Pursue=6,Removed=11,
 Fidget=9,RangedAttack2=12,CastSpell=13,RangedAttack4=18},
 FaceAnimation={SetQuickSpell=12},Keys={F5=116,F6=117,F7=118,F8=119}}
local state,queue=0x509C98,0x509CB8
local native={[state+12]=1,[state+16]=99,[queue]=4,[0x519350]=1,
 [0x4067DA]=0x10000,[0x406830]=0x10100}
local reader=setmetatable({},{__index=function(_,addr) return native[addr] or 0 end,
 __newindex=function() error("attempted native queue or reference write") end})
mem={i4=reader,u4=reader,u2=reader,u1={},autohook=noop,
 string=function(addr)
  if addr==0x4067D8 then return string.char(0x39,0x0D) end
  if addr==0x40682D then return string.char(0x8B,0x14,0x95) end
 end}
local capacity,allocationFault=80
local countProperty={__index=function(t,k) if k=="Count" then return t.count end end,
 __newindex=function(t,k,v) if k=="Count" then rawset(t,"count",v) else rawset(t,k,v) end end}
Map={Name="mock.blv",Monsters=setmetatable({count=0},countProperty),Objects={count=0}}
vars={}
local function monster(id,i,x,y,z)
 return {Id=id,AIState=1,HP=20,Attack1={},SpellBuffs={[2]={ExpireTime=0}},["?ptr"]=5000+i,["?size"]=972,
  X=x,Y=y,Z=z,StartX=x,StartY=y,StartZ=z}
end
mem.call=function(addr,cc,id,x,y,z)
 if addr==0x462D28 then return x end
 assert(addr==0x4BA076 and cc==2)
 local i=Map.Monsters.count
 if i>=capacity then return end
 Map.Monsters[i],Map.Monsters.count=monster(id,i,x,y,z),i+1
end
mem.copy=function(to,from)
 local dest,src=Map.Monsters[to-5000],Map.Monsters[from-5000]
 for k in pairs(dest) do if k~="?ptr" then dest[k]=nil end end
 for k,v in pairs(src) do if k~="?ptr" then dest[k]=v end end
end
local f=assert(io.open("Structs/After/Functions.lua"))
local wrapper=assert(f:read("*a"):match("(SummonMonsterLifecycleVersion = 2.-)function SummonItem"))
f:close()
assert(loadstring("local mmver,offsets,MonTxtProps=8,{SummonMonster=0x4BA076},{}\n"..wrapper))()
local nativeWrapper=SummonMonster
function SummonMonster(...)
 local m,i=nativeWrapper(...)
 if m then
  m.Bolstered=true
  if allocationFault then allocationFault(m,i) end
 end
 return m,i
end
local recoveryCalls, recoveryFault, effectCalls=0,false,0
local onRecovery,onEffect
local function player(id,class)
 local p={Name="Summoner "..id,Class=class,LevelBase=1,SP=200,RecoveryDelay=0,Skills={},Attrs={},Tier=1,["?ptr"]=2000+id,
  GetIndex=function() return id end,GetSkill=function(self,k) return self.Skills[k]+64*math.min(4,self.Tier) end,
  IsConscious=function(self) return not self.Unconscious end,ShowFaceAnimation=noop}
 function p:SetRecoveryDelay(delay)
  assert(delay==100)
  recoveryCalls=recoveryCalls+1
  if onRecovery then onRecovery(self) end
  if recoveryFault then error("native completion failure") end
 end
 for i=1,6 do p.Skills[i]=15 end
 return p
end
local a,b=player(7,40),player(36,72)
local players=setmetatable({[7]=a,[36]=b},{__call=function(_,_,last)
 if last==nil then return 7,a elseif last==7 then return 36,b end
end})
Party={[0]=a,[1]=b,count=2,PlayersIndexes={[0]=7,[1]=36},PlayersArray=players,X=0,Y=0,Z=0}
Game={Version=8,Time=100,CurrentScreen=0,CurrentPlayer=0,TurnBased=true,TurnBasedPhase=2,
 TurnBasedDelays={[0]=0,[1]=0},ClassesExtra={[40]={Kind=5,Step=2},[72]={Kind=5,Step=0}},KeyCodes={},
 MonstersTxt=setmetatable({},{__index=function(_,id) return {AIType=1,Name="Creature "..id} end}),
 PlaySound=noop,ShowStatusText=function(s) status=s end}
MF.IsCustomClass=function(c) return c==72 end
MF.SummoningPageEligible=function(p) return p.Class==40 or p.Class==72 end
MF.IsLegendary=function(p) return p.Tier==5 end
MF.GetCurrentPlayer=function() return Game.CurrentPlayer end
MF.PlaySummoningEffect=function(key,m)
 effectCalls=effectCalls+1
 if onEffect then onEffect(key,m) end
end
function SplitSkill(raw) return raw%64,math.floor(raw/64) end
function DoGameAction() error("virtual slot fell through to attack") end
function CastQuickSpell() error("virtual slot reached native spell casting") end
for _,name in ipairs{"MMMWE_Summoning", "MMMWE_SummoningTurnBased", "MMMWE_SummonLifecycle",
 "ExtraQuickSpells", "MMMWE_SummoningNativeQuickslot", "MMMWE_SummoningDetails"} do
 dofile("General/"..name..".lua")
end
local quick,lifecycle=ExtraQuickSpells,MF.SummonLifecycle
quick.NativeSummoningReady=true
local function opportunity(slot)
 native[queue],native[0x519350],Game.CurrentPlayer=4+slot*8,slot+1,slot
 native[state+16]=native[state+16]-1
end
local function hot(slot)
 local input
 if slot==0 then
  input={Action=25,Param=0,Param2=0}
  fire("Action",input)
  assert(input.Action==0 and input.Handled)
 else
  input={Key=Merge.Tables.ExtraKeyBinds[slot].Key}
  fire("KeyDown",input)
  assert(input.Handled)
 end
end
if ...=="fixture" then
 return {MF=MF,A=a,B=b,Fire=fire,Opportunity=opportunity,Hot=hot,Native=native,Queue=queue,
  RecoveryCalls=function() return recoveryCalls end, Effects=function() return effectCalls end,
  OnRecovery=function(fn) onRecovery=fn end, OnEffect=function(fn) onEffect=fn end}
end
assert(lifecycle.Available() and not MF.SummonTurnTrace and not MF.SummonLifecycleDiagnostic)
assert(not MF.CanAssignSummoningAbility(b,"Empower") and not MF.CanAssignSummoningAbility(b,"Sacrifice"))
assert(MF.CanAssignSummoningAbility(b,"Dismiss"))
local cost={20,25,35,50,65}
local expectedId={
 Fire={73,74,75,75,75},Air={82,83,84,84,84},Water={76,77,78,78,78},Earth={79,80,81,81,81},
 Light={241,242,243,243,243},Dark={397,398,269,289,566}}
for tier=1,5 do
 for _,school in ipairs(uniqueSchools) do
  opportunity(0)
  a.Tier,a.SP=tier,200
  local before=recoveryCalls
  local old=MF.GetActiveSummon(a)
  assert(MF.GetSummoningAbilityAvailability(a,school) and MF.ActivateSummoningAbility(a,school))
  local m,d=MF.GetActiveSummon(a)
  assert(m.Id==expectedId[school][tier] and m.HP==d.HP and m.Bolstered and m.Level==1)
  assert(d.Stats.SummonTier==tier and d.Stats.Mastery==math.min(tier,4) and d.Stats.CombatLevel==1+math.floor(15*tier/4))
  assert(d.Stats.NatureBond.BonusPercent==10 and d.Until==100+math.floor(40*256*1.1*(tier==5 and 1.2 or 1)+.5))
  assert(a.SP==200-cost[tier] and recoveryCalls==before+1)
  assert(not old or old.AIState==11)
  assert(not MF.SummonElemental(a,school) and not MF.UseSummonCommand(a,"Dismiss"))
 end
end
local doom,original=MF.GetActiveSummon(a)
assert(doom.Id==566 and original.Stats.CombatLevel==19)
opportunity(1)
b.Class=3
assert(not MF.SummonElemental(b,"Fire"))
b.Class,b.Skills[1]=72,0
assert(not MF.SummonElemental(b,"Fire") and not MF.GetSummoningAbilityAvailability(b,"Fire"))
b.Skills[1],b.SP=15,19
assert(not MF.SummonElemental(b,"Fire"))
b.SP=200
assert(MF.SummonElemental(b,"Fire"))
local fireServant,fireRecord=MF.GetActiveSummon(b)
assert(fireRecord.Stats.NatureBond==nil and doom.HP>0 and doom.Summoner~=fireServant.Summoner)
assert(not MF.GetSummoningAbilityAvailability(b,"Sacrifice"))

-- A paused virtual page reserves the original opportunity and commits after Exit.
opportunity(0)
Game.CurrentScreen,Game.Paused,Game.OODialogPtr=8,true,123
a.SP=200
assert(MF.QueueSummon(a,"Earth") and not MF.QueueSummonCommand(a,"Dismiss"))
fire("Tick")
assert(a.SP==200 and doom.HP>0)
Game.CurrentScreen,Game.Paused=0,false
local before=recoveryCalls
onRecovery=function() assert(not MF.ActivateSummoningAbility(a,"Light")); assert(doom.AIState==11) end
onEffect=function() error("optional effect failure") end
fire("Tick")
onRecovery,onEffect=nil,nil
local old,saved=MF.GetActiveSummon(a)
assert(old.Id==81 and a.SP==135 and recoveryCalls==before+1)
assert(MF.GetActiveSummon(b)==fireServant)
old.HP,saved.Empower=11,{Until=120}
opportunity(0)
a.SP=200
before=recoveryCalls
local n=Map.Monsters.count
local previousCapacity=capacity
capacity=n
assert(not MF.SummonElemental(a,"Light") and Map.Monsters.count==n)
capacity=previousCapacity
allocationFault=function() error("Bolster failed") end
assert(not MF.SummonElemental(a,"Light"))
allocationFault=nil
MF.ConfigureSummonSpell=function() error("configuration failed") end
assert(not MF.SummonElemental(a,"Light"))
MF.ConfigureSummonSpell=function() opportunity(1) end
assert(not MF.SummonElemental(a,"Light"))
MF.ConfigureSummonSpell=nil
assert(MF.GetActiveSummon(a)==old and vars.MMMWE_Summons[7]==saved)
assert(old.HP==11 and saved.Empower.Until==120 and a.SP==200 and recoveryCalls==before)

-- Dismiss leaves the same ticket opportunity available for a school cast.
opportunity(0)
a.SP=200
local retiredIndex=saved.Index
native[state+12],native[queue+16]=2,retiredIndex*8+3
Map.Objects[0],Map.Objects.count={TypeIndex=1,Owner=retiredIndex*8+3,Target=0},1
onEffect=function(key) if key=="Dismiss" then assert(not MF.UseSummonCommand(a,"Dismiss")) end end
assert(not MF.RemoveSummon(b))
assert(MF.RemoveSummon(a) and not MF.UseSummonCommand(a,"Dismiss"))
onEffect=nil
assert(old.AIState==11 and a.SP==200 and recoveryCalls==before)
assert(not SummonMonster(241,0,0,0,false,retiredIndex))
assert(MF.SummonElemental(a,"Light"))
local _,light=MF.GetActiveSummon(a)
assert(light.Index~=retiredIndex and old.AIState==11 and recoveryCalls==before+1 and a.SP==135)
native[state+12],native[queue+16],Map.Objects.count=1,nil,0
assert(lifecycle.SlotStatus(retiredIndex))

for q=0,4 do assert(quick.SetSummoningSlot(a,q,uniqueSchools[q+1])) end
for q=0,4 do
 local school=uniqueSchools[q+1]
 opportunity(0)
 a.SP=200
 local prior=recoveryCalls
 hot(q)
 local _,d=MF.GetActiveSummon(a)
 assert(d.School==school and a.SP==135 and recoveryCalls==prior+1)
 hot(q)
 hot((q+1)%5)
 assert(a.SP==135 and recoveryCalls==prior+1)
end

-- A mode/load boundary invalidates a queued spell, without changing saved spawn stats.
opportunity(0)
Game.CurrentScreen,Game.Paused,Game.OODialogPtr=8,true,456
assert(MF.QueueSummon(a,"Air"))
Game.TurnBased=false
fire("TurnBasedStopped")
Game.TurnBased=true
fire("TurnBasedStarted")
Game.CurrentScreen,Game.Paused=0,false
local record=vars.MMMWE_Summons[7]
fire("Tick")
assert(vars.MMMWE_Summons[7]==record)
Game.CurrentScreen,Game.Paused,Game.OODialogPtr=8,true,789
assert(MF.QueueSummon(a,"Air"))
fire("BeforeLoadMap")
Game.CurrentScreen,Game.Paused=0,false
fire("AfterLoadMap")
fire("Tick")
assert(vars.MMMWE_Summons[7]==record and MF.GetActiveSummon(a))
assert(not MF.ActivateSummoningAbility(a,"Sacrifice"))

-- Native recovery errors occur after publication, so disable the school path
-- without a retry or refund. Independent real-time casting still works.
opportunity(0)
a.SP=200
before=recoveryCalls
recoveryFault=true
assert(MF.SummonElemental(a,"Dark") and recoveryCalls==before+1 and a.SP==135)
assert(MF.GetActiveSummon(a).Id==566)
opportunity(0)
assert(not MF.SummonElemental(a,"Air") and recoveryCalls==before+1 and a.SP==135)
recoveryFault,Game.TurnBased=false,false
fire("TurnBasedStopped")
assert(MF.SummonElemental(a,"Earth") and a.SP==70 and recoveryCalls==before+2)
assert(effectCalls>0)
print("Phase 6D.2 production Summoning passed")

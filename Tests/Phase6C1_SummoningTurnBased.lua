-- Standalone Lua 5.1. Run from the workspace root, outside MM8.
if AppPath then return end

local MF, handlers = {}, {}
Merge={Functions=MF,Tables={}}
local function noop() end
local refusalLogs={}
MF.LogInit1,MF.LogInit2=noop,noop
MF.LogInfo=function(format,...)
 if format=="Summoning TB Recall %s refused: %s | %s" then
  refusalLogs[#refusalLogs+1]=string.format(format,...)
 end
end
function Log() end
function table.find(t,value) for k,v in pairs(t) do if v==value then return k end end end
events=setmetatable({},{__newindex=function(_,name,fn)
 local list=handlers[name] or {}
 list[#list+1]=fn
 handlers[name]=list
end})
local function fire(name,...)
 for _, fn in ipairs(handlers[name] or {}) do fn(...) end
end
local START,HEAD=0x509C98,0x509CB8
local native,words={},{}
local function reader(storage)
 return setmetatable({},{__index=function(_,addr) return storage[addr] or 0 end,
  __newindex=function() error("adapter wrote native memory") end})
end
mem={i4=reader(native),u4=reader(native),u2=reader(words),u1={},autohook=noop,
 call=function(addr,_,_,value) assert(addr==0x462D28); return value end}
const={Minute=256,Skills={Fire=1,Air=2,Water=3,Earth=4,Light=5,Dark=6},
 Damage={Fire=0,Air=1,Water=2,Earth=3,Phys=4,Light=9,Dark=10},Screens={Game=0,SpellBook=8},
 ObjectRefKind={Object=2,Party=4,Monster=3},MonsterBuff={Summoned=2},MonsterImmune=65000,
 AIState={Stand=0,Active=1,MeleeAttack=2,RangedAttack=3,Dying=4,Dead=5,Pursue=6,Removed=11,
  Fidget=9,RangedAttack2=12,CastSpell=13,RangedAttack4=18},
 FaceAnimation={SetQuickSpell=12},Keys={F5=116,F6=117,F7=118,F8=119}}
local status, casts, attacks, heals, wrapperCalls = nil,0,0,0,0
local mode, reenter, reenterEffect, lastDelay
local function actor(id)
 return {Name="Summoner",Class=36,LevelBase=10,SP=200,RecoveryDelay=0,Attrs={},Skills={10,10,10,10,10,10},["?ptr"]=2000+id,
  GetIndex=function() return id end,GetSkill=function() return 10 end,
  IsConscious=function(self) return not self.Unconscious end,ShowFaceAnimation=noop,
  SetRecoveryDelay=function(self,delay)
   assert(delay==100 or delay==50)
   lastDelay=delay
   self.RecoveryDelay=delay
   wrapperCalls=wrapperCalls+1
   if Game.TurnBased then
    if reenter then reenter() end
    if mode=="error" then error("simulated failure after commitment") end
    if mode=="other" then
     native[HEAD],Game.CurrentPlayer,native[0x519350]=12,1,2
    elseif mode=="return" then
     native[START+16]=native[START+16]-10
     self.RecoveryDelay=0
    elseif mode=="unchanged" then self.RecoveryDelay=0
    else native[HEAD+4]=delay end
   end
  end}
end
local p,q=actor(7),actor(36)
local roster=setmetatable({[7]=p,[36]=q},{__call=function(_,_,last)
 if last==nil then return 7,p elseif last==7 then return 36,q end
end})
Party={count=2,[0]=p,[1]=q,PlayersIndexes={[0]=7,[1]=36},PlayersArray=roster,X=0,Y=0,Z=0}
vars={}
Map={Name="mock.odm",Monsters={count=0},Objects={count=0}}
Game={Time=100,CurrentScreen=0,CurrentPlayer=0,TurnBasedDelays={[0]=0,[1]=0},KeyCodes={},
 ClassesExtra={[36]={Kind=5,Step=2}},
 MonstersTxt=setmetatable({},{__index=function(_,id) return {AIType=1,Name="Creature "..id} end}),
 ShowStatusText=function(s) status=s end,PlaySound=noop,GlobalTxt={[72]="Empty"}}
MF.SummoningPageEligible=function() return true end
MF.GetCurrentPlayer=function() return Game.CurrentPlayer end
function SplitSkill(raw) return raw,1 end
function GetMonsterTarget() return 3,231 end
function SummonMonster(id,x,y,z)
 local i=Map.Monsters.count
 local m={Id=id,X=x,Y=y,Z=z,["?ptr"]=5000+i,AIState=1,Attack1={},SpellBuffs={[2]={ExpireTime=0}}}
 Map.Monsters[i],Map.Monsters.count=m,i+1
 return m,i
end
MF.PlaySummoningEffect=function(key)
 if key=="Reinforce" then
  heals=heals+1
  if reenterEffect then reenterEffect() end
 end
end
function DoGameAction(action) assert(action==23); attacks=attacks+1 end
function CastQuickSpell() casts=casts+1 end
local marks,effects={},{}
local recordEffect=MF.PlaySummoningEffect
MF.PlaySummoningEffect=function(key) effects[key]=(effects[key] or 0)+1; recordEffect(key) end
MF.SummonTurnTrace={Mark=function(s) marks[#marks+1]=s end}

for _,name in ipairs{"MMMWE_Summoning","MMMWE_SummoningTurnBased","MMMWE_SummoningDetails",
 "ExtraQuickSpells","MMMWE_SummoningNativeQuickslot"} do
 assert(loadfile("General/"..name..".lua"))()
end
-- Slot key bindings are registered by the script. Skip UI setup and native hook installation.
local Quick, trial=ExtraQuickSpells,MF.SummoningTurnBased
Quick.NativeSummoningReady=true
local function key(slot)
 local t={Key=Merge.Tables.ExtraKeyBinds[slot].Key}
 fire("KeyDown",t)
 assert(t.Handled)
end
local function nativeKey(param)
 local t={Action=25,Param=param or 0,Param2=0}
 fire("Action",t)
 return t
end
local function setHead(ref,rec,slot,budget)
 native[HEAD],native[HEAD+4],native[START+16]=ref,rec,budget
 Game.CurrentPlayer,native[0x519350]=slot,slot+1
end
local function nextOpportunity()
 native[START+16]=native[START+16]-1
 native[HEAD],native[HEAD+4],Game.CurrentPlayer,native[0x519350]=4,0,0,1
 p.RecoveryDelay=0
 fire("Tick")
end
local function activation()
 return MF.ActivateSummoningAbility(p,"Reinforce")
end
assert(MF.SummonElemental(p,"Earth"))
local m=assert(MF.GetActiveSummon(p))
local expected=math.floor(m.FullHP*.35)
assert(expected>1)
wrapperCalls,p.SP,p.RecoveryDelay=0,200,0
Game.TurnBased,Game.TurnBasedPhase=true,2
native[START],native[START+12],native[START+24]=1,1,4
setHead(4,0,0,99)
m.HP=1
assert(not activation() and wrapperCalls==0 and p.SP==200)
assert(MF.SetSummoningTurnBasedTrial(true,true))

local function refuse(change,restore)
 change()
 local hp,sp,calls=m.HP,p.SP,wrapperCalls
 assert(not activation(), "expected refusal")
 assert(wrapperCalls==calls and p.SP==sp and m.HP==hp)
 restore()
end
assert(MF.GetSummoningAbilityAvailability(p,"Reinforce"))
assert(not MF.ActivateSummoningAbility(q,"Reinforce"))
refuse(function() m.HP=0 end,function() m.HP=1 end)
local record=vars.MMMWE_Summons[7]
refuse(function() vars.MMMWE_Summons[7]=nil end,function() vars.MMMWE_Summons[7]=record end)
refuse(function() m.HP=m.FullHP end,function() m.HP=1 end)
refuse(function() p.SP=9 end,function() assert(p.SP==9); p.SP=200 end)
refuse(function() p.Unconscious=true end,function() p.Unconscious=false end)
refuse(function() Game.TurnBasedPhase=3 end,function() Game.TurnBasedPhase=2 end)
refuse(function() setHead(3,0,0,99) end,function() setHead(4,0,0,99) end)
refuse(function() Game.CurrentPlayer=1 end,function() Game.CurrentPlayer=0 end)
refuse(function() Party.PlayersIndexes[0]=36 end,function() Party.PlayersIndexes[0]=7 end)
refuse(function() Party[0]=q end,function() Party[0]=p end)
refuse(function() native[HEAD+4]=1 end,function() native[HEAD+4]=0 end)
refuse(function() p.RecoveryDelay=1 end,function() p.RecoveryDelay=0 end)
refuse(function() Game.TurnBasedDelays[0]=1 end,function() Game.TurnBasedDelays[0]=0 end)
refuse(function() native[START+28]=1 end,function() native[START+28]=0 end)
refuse(function() native[START+24]=5 end,function() native[START+24]=4 end)
refuse(function() native[HEAD+8]=1 end,function() native[HEAD+8]=0 end)
refuse(function() native[0x51D81C]=1 end,function() native[0x51D81C]=0 end)
refuse(function() native[0x521568]=1 end,function() native[0x521568]=0 end)
refuse(function() words[0x51D820+9*0x14]=24 end,function() words[0x51D820+9*0x14]=0 end)
refuse(function() Game.Paused=true end,function() Game.Paused=false end)
refuse(function() Game.CurrentScreen=20 end,function() Game.CurrentScreen=0 end)
refuse(function() Game.LoadingScreen=true end,function() Game.LoadingScreen=false end)
refuse(function()
 native[START+12],native[HEAD+16]=2,3
 m.AIState,m.CurrentActionStep,m.CurrentActionLength=2,1,60
end,function() native[START+12]=1; m.AIState=1 end)
for _,ability in ipairs{"Fire","Air","Water","Earth","Light","Dark","Recall","Empower","Sacrifice","Dismiss"} do
 assert(not MF.GetSummoningAbilityAvailability(p,ability))
 assert(not MF.ActivateSummoningAbility(p,ability))
end
for slot=0,4 do assert(Quick.SetSummoningSlot(p,slot,"Reinforce")) end

-- A spellbook reservation survives its native pause, with no spend until Exit.
Game.CurrentScreen,Game.Paused,Game.OODialogPtr=8,true,123
assert(MF.GetSummoningAbilityAvailability(p,"Reinforce"))
assert(MF.QueueSummonCommand(p,"Reinforce"))
assert(not MF.QueueSummonCommand(p,"Reinforce") and not activation())
fire("Tick")
assert(p.SP==200 and m.HP==1)
Game.CurrentScreen,Game.Paused,Game.OODialogPtr=0,false,0
assert(not activation(), "quickslot cannot steal the queued action")
mode="other"
reenter=function()
 assert(m.HP==1+expected and p.SP==190)
 assert(not activation())
end
fire("Tick")
reenter=nil
assert(wrapperCalls==1 and p.SP==190 and m.HP==1+expected and heals==1)
assert(marks[1]:find("wrapper=1 delay=100",1,true) and marks[2]:find("wrapperReturned=true",1,true))
assert(not activation())

-- Native slot and all extra bindings consume their assigned input with shared readiness.
mode="unchanged"
for slot=0,4 do
 nextOpportunity()
 m.HP=m.FullHP-1
 local before=p.SP
 local function route()
  if slot==0 then
   local t=nativeKey()
   assert(t.Handled and t.Action==0)
  else key(slot) end
 end
 route()
 assert(p.SP==before-10 and m.HP==m.FullHP and wrapperCalls==slot+2)
 m.HP=m.FullHP-1
 route()
 if slot==0 then key(1) else assert(nativeKey().Handled) end
 assert(p.SP==before-10 and wrapperCalls==slot+2 and m.HP==m.FullHP-1)
end
nextOpportunity()
Game.TurnBasedPhase=3
local before=p.SP
assert(nativeKey().Handled)
for slot=1,4 do key(slot) end
assert(not nativeKey(1).Handled and attacks==0 and casts==0 and p.SP==before)
Game.TurnBasedPhase=2

-- Observed scheduler movement can return the same roster within the same round.
nextOpportunity()
mode="return"
m.HP=1
local presentationCalls=0
reenterEffect=function() presentationCalls=presentationCalls+1; assert(not activation()) end
assert(activation())
reenterEffect=nil
assert(presentationCalls==1)
assert(native[START]==1 and Game.CurrentPlayer==0)
local afterFirst=p.SP
assert(activation() and p.SP==afterFirst-10 and native[START]==1)

-- Stale spellbook tickets are refused after selection, reload or mode loss.
local function stale(invalidate)
 nextOpportunity()
 m.HP=1
 local calls,sp=wrapperCalls,p.SP
 Game.CurrentScreen,Game.Paused,Game.OODialogPtr=8,true,321
 assert(MF.QueueSummonCommand(p,"Reinforce"))
 invalidate()
 Game.CurrentScreen,Game.Paused,Game.OODialogPtr=0,false,0
 fire("Tick")
 assert(wrapperCalls==calls and p.SP==sp and m.HP==1 and status)
end
stale(function() Game.CurrentPlayer=1; fire("Tick"); Game.CurrentPlayer=0 end)
stale(function() fire("BeforeLoadMap") end)
stale(function() Game.TurnBased=false; fire("TurnBasedStopped"); Game.TurnBased=true; fire("TurnBasedStarted") end)
stale(function() MF.SetSummoningTurnBasedTrial(false); MF.SetSummoningTurnBasedTrial(true,true) end)

-- A throwing recovery wrapper cannot undo the cast or permit a second cast.
nextOpportunity()
mode="error"
m.HP=1
local calls,sp=wrapperCalls,p.SP
assert(activation())
assert(m.HP==1+expected and p.SP==sp-10 and wrapperCalls==calls+1)
assert(not trial.IsEnabled("Reinforce") and not activation())
assert(MF.SetSummoningTurnBasedTrial(true))
p.RecoveryDelay=0
assert(not activation() and wrapperCalls==calls+1)
Game.TurnBased=false
p.RecoveryDelay=0
m.HP=1
assert(activation() and m.HP==1+expected and p.SP==sp-20 and wrapperCalls==calls+2)
print("Phase 6C.1 Reinforce readiness, transaction, routing and lifetime gates passed")

-- Phase 6C.2. The two new gates are independent and default off.
Game.TurnBased=true
fire("TurnBasedStarted")
nextOpportunity()
mode="unchanged"
p.SP=200
local function empower() return MF.ActivateSummoningAbility(p,"Empower") end
local function recall() return MF.RecallSummon(p) end
assert(not empower() and not recall())
assert(not MF.SetSummoningTurnBasedTrial(true,true,"Dismiss"))
assert(MF.SetSummoningTurnBasedTrial(true,true,"Empower"))
assert(trial.IsEnabled("Reinforce") and not trial.IsEnabled("Recall"))
local function refuseCommand(fn,reason)
 local before,calls,hp,x,y,z=p.SP,wrapperCalls,m.HP,m.X,m.Y,m.Z
 local ok,why=fn()
 assert(not ok and (not reason or why==reason),tostring(why))
 assert(p.SP==before and wrapperCalls==calls and m.HP==hp and m.X==x and m.Y==y and m.Z==z)
end
Game.ClassesExtra[36].Step=0
refuseCommand(empower,"Requires promotion")
Game.ClassesExtra[36].Step=1
p.SP=14
refuseCommand(empower,"Not enough spell points")
p.SP=200
local base=record.Stats
record.Stats=nil
refuseCommand(empower,"Servant base damage is unavailable")
record.Stats=base
local add=math.min(255,base.Add+math.max(1,math.floor((base.Dice*(base.Sides+1)/2+base.Add)*.25+.5)))
m.Spell,m.Spell2,m.SpellSkill,m.Spell2Skill,m.SpellChance,m.Spell2Chance=26,29,101,103,10,15
local details=table.concat(MF.GetSummoningDetailText(MF.GetSummoningAbilityInfo(p,"Empower")),"\n")
assert(details:find("Turn-based basic attack recovery modifier is unavailable.",1,true))
assert(details:find("First promotion",1,true))

-- New commands reach the existing spellbook reservation and quickslot dispatch.
Game.CurrentScreen,Game.Paused,Game.OODialogPtr=8,true,123
assert(MF.QueueSummonCommand(p,"Empower"))
assert(not MF.QueueSummonCommand(p,"Reinforce"))
Game.CurrentScreen,Game.Paused,Game.OODialogPtr=0,false,0
local firstTime=Game.Time
calls=wrapperCalls
reenter=function()
 assert(m.Attack1.DamageAdd==add and p.SP==185)
 assert(not activation() and not empower())
end
fire("Tick")
reenter=nil
assert(record.Empower.Until==firstTime+5*const.Minute and m.Attack1.DamageAdd==add)
assert(p.SP==185 and lastDelay==100 and wrapperCalls==calls+1 and effects.Empower==1)
assert(not empower())

Game.Time=firstTime+100
nextOpportunity()
assert(Quick.SetSummoningSlot(p,0,"Empower"))
assert(nativeKey().Handled and nativeKey().Handled)
assert(record.Empower.Until==Game.Time+5*const.Minute and p.SP==170 and effects.Empower==2)
assert(m.Attack1.DamageAdd==add and wrapperCalls==calls+2)
assert(m.Spell==26 and m.Spell2==29 and m.SpellSkill==101 and m.Spell2Skill==103
 and m.SpellChance==10 and m.Spell2Chance==15)

-- The same buff survives mode transitions; native initiative never uses its RT scale.
local untilTime=record.Empower.Until
m.AIState=const.AIState.RangedAttack
assert(MF.ScaleSummonRangedRecovery(record.Index,m["?ptr"],100)==100)
Game.TurnBased=false
fire("TurnBasedStopped")
assert(record.Empower.Until==untilTime and MF.ScaleSummonRangedRecovery(record.Index,m["?ptr"],100)==100)
assert(record.LastRangedRecovery.SchoolMultiplier==1.25 and record.LastRangedRecovery.EmpowerMultiplier==.80)
Game.Time,p.RecoveryDelay=untilTime-1,0
assert(empower())
assert(p.SP==155 and record.Empower.Until==Game.Time+5*const.Minute and effects.Empower==3)
untilTime=record.Empower.Until
Game.TurnBased=true
fire("TurnBasedStarted")
assert(record.Empower.Until==untilTime and MF.ScaleSummonRangedRecovery(record.Index,m["?ptr"],100)==100)
m.AIState=const.AIState.Stand
Game.Time=untilTime-1
fire("Tick")
assert(m.Attack1.DamageAdd==add)
Game.Time=untilTime
fire("Tick")
assert(record.Empower==nil and m.Attack1.DamageAdd==base.Add)
assert(m.Attack1.DamageDiceCount==base.Dice and m.Attack1.DamageDiceSides==base.Sides)

-- Recall requires an idle queued servant and revalidates after native book exit.
assert(MF.SetSummoningTurnBasedTrial(true,true,"Recall"))
nextOpportunity()
local monRef=record.Index*8+3
local monEntry=HEAD+16
native[START+12],native[monEntry],native[monEntry+4]=2,monRef,21
m.VelocityX,m.VelocityY,m.VelocityZ=0,0,0
m.X,m.Y,m.Z=120,28,12
Party.X,Party.Y,Party.Z=60,85,5
for _,state in ipairs{const.AIState.Pursue,const.AIState.MeleeAttack,const.AIState.RangedAttack,
 const.AIState.CastSpell,const.AIState.RangedAttack2,const.AIState.RangedAttack4} do
 m.AIState,m.CurrentActionStep,m.CurrentActionLength=state,1,80
 refuseCommand(recall)
end
m.AIState=const.AIState.Stand
m.VelocityZ=1
local logCount=#refusalLogs
for _=1,20 do assert(not MF.GetSummoningAbilityAvailability(p,"Recall")) end
assert(#refusalLogs==logCount)
refuseCommand(recall)
assert(#refusalLogs==logCount+1 and refusalLogs[#refusalLogs]:find("Recall movement",1,true))
m.VelocityZ=0
native[monEntry+8],native[monEntry+12]=80,3
assert(MF.GetSummoningAbilityAvailability(p,"Recall"))
m.AIState=const.AIState.Fidget
assert(MF.GetSummoningAbilityAvailability(p,"Recall"))
m.AIState=const.AIState.Stand
native[START+12]=1
refuseCommand(recall)
native[START+12]=2
Map.Objects[0],Map.Objects.count={TypeIndex=1,Type=540,Owner=monRef,Target=1851,Spell=0,AttackType=0},1
refuseCommand(recall)
local info=MF.GetSummonRecallDiagnostics(p)
assert(info.Reason=="owned_live_object" and info.OwnedObjects[1].Type==540)
native[0x521568],words[0x52156C],words[0x52156E]=2,monRef,2
info=MF.GetSummonRecallDiagnostics(p)
assert(info.Reason=="pending_attack" and #info.OwnedAttacks==2 and info.OwnedAttacks[2].Source==2)
refuseCommand(recall)
native[0x521568]=0
Map.Objects[0].TypeIndex=0
Game.CurrentScreen,Game.Paused,Game.OODialogPtr=8,true,222
assert(MF.QueueSummonCommand(p,"Recall"))
Game.CurrentScreen,Game.Paused,Game.OODialogPtr=0,false,0
calls,sp=wrapperCalls,p.SP
m.VelocityX=1
fire("Tick")
assert(wrapperCalls==calls and p.SP==sp and m.X==120)
m.VelocityX=0

assert(Quick.SetSummoningSlot(p,2,"Recall"))
mode="return"
reenter=function()
 assert(m.X==Party.X and p.SP==sp)
 assert(not empower() and not activation() and not recall())
end
key(2)
reenter=nil
assert(p.SP==sp and wrapperCalls==calls+1 and lastDelay==50 and effects.Recall==1)
assert(m.X==Party.X and m.Y==Party.Y and m.Z==Party.Z)
assert(m.GuardX==Party.X and m.GuardY==Party.Y and m.GuardZ==Party.Z)
assert(m.AIState==const.AIState.Active and native[monEntry+4]==21
 and native[monEntry+8]==80 and native[monEntry+12]==3)
assert(native[START]==1 and Game.CurrentPlayer==0)
mode="unchanged"
assert(empower() and p.SP==sp-15 and wrapperCalls==calls+2 and lastDelay==100)
refuseCommand(recall)

-- A fault disables only the affected command. The spent ticket blocks other commands too.
nextOpportunity()
mode="error"
assert(recall() and not trial.IsEnabled("Recall") and trial.IsEnabled("Empower"))
assert(wrapperCalls==calls+3 and lastDelay==50 and p.SP==sp-15)
p.RecoveryDelay=0
refuseCommand(empower)
Game.TurnBased=false
p.RecoveryDelay=0
assert(recall() and wrapperCalls==calls+4 and lastDelay==50 and p.SP==sp-15)

-- Each hotkey resolves the command it owns through the same transaction.
Game.TurnBased=true
fire("TurnBasedStarted")
assert(MF.SetSummoningTurnBasedTrial(true,true,"Recall"))
mode="unchanged"
for _,case in ipairs{{"Empower",15,100},{"Recall",0,50}} do
 local command,cost,delay=unpack(case)
 for slot=0,4 do
  nextOpportunity()
  p.SP=200
  local before=wrapperCalls
  if Quick.GetSummoningSlot(p,slot)~=command then assert(Quick.SetSummoningSlot(p,slot,command)) end
  if slot==0 then assert(nativeKey().Handled) else key(slot) end
  assert(wrapperCalls==before+1 and lastDelay==delay and p.SP==200-cost)
  if slot==0 then assert(nativeKey().Handled) else key(slot) end
  assert(wrapperCalls==before+1 and p.SP==200-cost)
 end
end
nextOpportunity()
Game.CurrentScreen,Game.Paused,Game.OODialogPtr=8,true,741
assert(MF.QueueSummonCommand(p,"Empower"))
fire("BeforeLoadMap")
Game.CurrentScreen,Game.Paused,Game.OODialogPtr=0,false,0
calls,sp=wrapperCalls,p.SP
fire("Tick")
assert(wrapperCalls==calls and p.SP==sp)

nextOpportunity()
m.X=Party.X+100
Game.CurrentScreen,Game.Paused,Game.OODialogPtr=8,true,742
assert(MF.QueueSummonCommand(p,"Recall"))
Game.CurrentScreen,Game.Paused,Game.OODialogPtr=0,false,0
fire("Tick")
assert(wrapperCalls==calls+1 and lastDelay==50 and p.SP==sp and m.X==Party.X)
assert(attacks==0 and casts==0)

-- Reproduce the live models and their idle phase-2 snapshots, using only
-- actual MapMonster movement fields. The old SpeedX/Y/Z check saw nil here.
local defaultSplit=SplitSkill
for _,fixture in ipairs{{"Fire",3,75,300,9,96},{"Dark",4,289,240,69,64}} do
 local school,tier,id,velocity,queueRecovery,length=unpack(fixture)
 Game.TurnBased=false
 fire("TurnBasedStopped")
 p.RecoveryDelay,p.SP=0,200
 SplitSkill=function(raw) return raw,tier end
 assert(MF.SummonElemental(p,school))
 SplitSkill=defaultSplit
 local servant,data=MF.GetActiveSummon(p)
 assert(servant.Id==id and servant.Velocity==velocity and servant.SpeedX==nil)
 servant.AIState,servant.VelocityX,servant.VelocityY,servant.VelocityZ=const.AIState.Stand,0,0,0
 servant.CurrentActionStep,servant.CurrentActionLength=0,length
 Game.TurnBased=true
 fire("TurnBasedStarted")
 nextOpportunity()
 native[monEntry],native[monEntry+4],native[monEntry+8],native[monEntry+12]=data.Index*8+3,queueRecovery,length,3
 for _,step in ipairs{0,54} do
  servant.CurrentActionStep=step
  assert(MF.GetSummoningAbilityAvailability(p,"Recall"))
  info=MF.GetSummonRecallDiagnostics(p)
  assert(info.Ready and info.ConfiguredVelocity==velocity and info.CurrentActionStep==step)
  assert(info.QueueEntries[1].Recovery==queueRecovery and info.QueueEntries[1].Raw8==length and info.QueueEntries[1].Raw12==3)
  assert(info.TargetKind==3 and info.TargetIndex==231)
 end
 calls,sp=wrapperCalls,p.SP
 assert(recall() and wrapperCalls==calls+1 and lastDelay==50 and p.SP==sp)
 assert(servant.CurrentActionStep==54 and servant.CurrentActionLength==length and native[monEntry+4]==queueRecovery)
end
print("Phase 6C.2 Empower and Recall gates, effects, readiness, lifecycle and recovery passed")

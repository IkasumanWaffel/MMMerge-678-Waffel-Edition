local f=assert(loadfile("Tests/Phase6D2_ProductionSummoning.lua"))("fixture")
local MF,pl,trial=f.MF,f.A,f.MF.SummoningTurnBased
local log, warnings, kills, xp, dispatch, onKill, onXP = {}, {}, 0, 0
MF.LogWarning=function(fmt,...) warnings[#warnings+1]=fmt:format(...) end
MF.ReportSacrificeOutcome=function(name,kind,damage,immune)
 log[#log+1]={Name=name,Type=kind,Damage=damage,Immune=immune}
end
const.MonsterBuff.Charm,const.MonsterBuff.Enslave=1,11
local file=assert(io.open("General/MMMWE_Main.lua","rb"))
local code=file:read("*a"); file:close()
local first=assert(code:find("local resPercentCache = {}",1,true))
local last=assert(code:find("-- autohook at 0x4259CF",first,true))
assert(loadstring("local MF=Merge.Functions\n"..code:sub(first,last-1)))()
dofile("General/MMMWE_SummoningSacrifice.lua")
local oldCall=mem.call
mem.call=function(addr,cc,i,ref,...)
 if addr==0x402E78 then
  assert(cc==2 and ref==pl:GetIndex()*8+4)
  local m=Map.Monsters[i]
  assert(m.HP==0 and m.Ally~=9999)
  kills=kills+1
  m.AIState=const.AIState.Dying
  f.Fire("MonsterKilled",m,i)
  if onKill then onKill(i) end
 elseif addr==0x424D5B then
  assert(cc==1)
  xp=xp+i
 elseif addr==0x438751 then
  assert(cc==2 and Map.Monsters[i].Ally~=9999 and ref==1)
 else return oldCall(addr,cc,i,ref,...) end
end
rawset(events,"cocalls",function(name,t)
 assert(name=="MonsterKillExp" and t.Monster==Map.Monsters[t.MonsterIndex])
 if onXP then onXP(t) end
end)
MF.QueueForcedHit=function() error("Sacrifice reached forced hit path") end
MF.QueueElementalHit=MF.QueueForcedHit
local source,record
local function createTarget(id,hp,resistance,x,z)
 local i=Map.Monsters.count
 local m={Id=id, NameId=0, ["?ptr"]=5000+i, HP=hp, FullHP=hp, Exp=11, Ally=0, Group=0,
  Summoner=0, Hostile=true, AIState=0, SpellBuffs={}, X=x or 100,Y=0,Z=z or 0,
  StartX=x or 100,StartY=0,StartZ=z or 0,BodyHeight=55,BodyRadius=20,FireResistance=resistance}
 function m:IsAgainst(other)
  if other then assert(other==source); return self.ServantHostile and 1 or 0 end
  return self.PartyHostile and 1 or 0
 end
 function m:GotHit(owner) assert(owner==pl:GetIndex()*8+4 and self.HP>0) end
 Map.Monsters[i],Map.Monsters.count=m,i+1
 return m,i
end
local state=0x509C98
local fireSkill=const.Skills.Fire
local nativeGetSkill=pl.GetSkill
function pl:GetSkill(id)
 if id==fireSkill then return self.EffectiveFire or self.Skills[id] end
 return nativeGetSkill(self,id)
end
local function learn(tier)
 pl.Tier,pl.Skills[fireSkill],pl.EffectiveFire=tier,15+64*math.min(4,tier),nil
end
local function setup(tier)
 for i=0,Map.Monsters.count-1 do Map.Monsters[i]=nil end
 Map.Monsters.count=0
 vars.MMMWE_Summons={}
 f.Fire("BeforeLoadMap")
 Game.CurrentPlayer,Game.CurrentScreen,Game.TurnBased,Game.TurnBasedPhase=0,0,true,2
 pl.SP,pl.RecoveryDelay=100,0
 learn(tier or 4)
 for slot=0,4 do ExtraQuickSpells.ClearSummoningSlot(pl,slot) end
 pl.Unconscious,Game.Paused=false,false
 f.Native[state+12],f.Native[state+16],f.Native[0x521568]=1,99,0
 f.Native[0x51D820]=0
 onKill,onXP=nil,nil
 log,warnings,kills,xp,dispatch={},{},0,0,0
 f.OnRecovery(nil)
 f.Opportunity(0)
 assert(MF.SummonElemental(pl,"Fire"))
 source,record=MF.GetActiveSummon(pl)
 source.X,source.Y,source.Z=0,0,0
 source.HP,source.BodyRadius,source.BodyHeight=40,30,55
 pl.SP=100
 f.Opportunity(0)
 f.Native[state+12]=2
 f.Native[f.Queue+16]=record.Index*8+3
 f.Native[f.Queue+20]=70
 MF.SummonActionTrace={RetireServant=function(i,d)
  assert(i==record.Index and d==record and source.AIState==11)
  dispatch=dispatch+1
 end}
end
local function refuse(reason)
 local n,fx=f.RecoveryCalls(),f.Effects()
 local ok,why=MF.ActivateSummoningAbility(pl,"Sacrifice")
 assert(not ok and (not reason or why==reason),tostring(why))
 assert(f.RecoveryCalls()==n and f.Effects()==fx and kills==0 and #log==0)
end

local masteryReason="Requires Grandmaster in the servant's magic school"
for _,tb in ipairs{false,true} do
 for tier=1,5 do
  setup(4)
  local target=createTarget(110,1000,0)
  Game.TurnBased=tb
  if not tb then f.Fire("TurnBasedStopped") end
  learn(tier)
  local a=MF.GetSummoningAbilityInfo(pl,"Sacrifice")
  local ready,why=MF.GetSummoningAbilityAvailability(pl,"Sacrifice")
  local recovery,effects=f.RecoveryCalls(),f.Effects()
  assert(ready==(tier>=4) and a.Ready==ready and a.Reason==why)
  assert(table.concat(MF.GetSummoningDetailText(a),"\n"):find("Requires learned Grandmaster or Legendary",1,true))
  if tier<4 then
   assert(why==masteryReason)
   local ok,reason=MF.UseSummonCommand(pl,"Sacrifice")
   assert(not ok and reason==masteryReason)
   local slot=tb and 0 or 4
   assert(ExtraQuickSpells.SetSummoningSlot(pl,slot,"Sacrifice"))
   f.Hot(slot) -- The fixture raises if the virtual slot falls through to a native action.
   f.Fire("Tick")
   assert(pl.SP==100 and MF.GetActiveSummon(pl)==source and source.HP==40 and target.HP==1000
    and f.RecoveryCalls()==recovery and f.Effects()==effects)
  else
   local ok,info=MF.UseSummonCommand(pl,"Sacrifice")
   assert(ok and info.Damage==20+30*tier and pl.SP==90 and not MF.GetActiveSummon(pl))
   assert(target.HP==(tb and 980-30*tier or 1000))
   f.Fire("Tick")
   assert(target.HP==980-30*tier and f.RecoveryCalls()==recovery+1)
  end
 end
 setup(4)
 local target=createTarget(110,1000,0)
 Game.TurnBased=tb
 if not tb then f.Fire("TurnBasedStopped") end
 Game.ClassesExtra[pl.Class].Step=1
 assert(MF.GetSummoningAbilityInfo(pl,"Sacrifice").Reason=="Requires promotion")
 refuse("Requires promotion")
 Game.ClassesExtra[pl.Class].Step=2
 learn(3)
 pl.EffectiveFire=60+64*4 -- Model an item-inflated effective value, even with synthetic GM bits.
 assert(MF.GetSummoningAbilityInfo(pl,"Sacrifice").Reason==masteryReason)
 refuse(masteryReason)
 assert(pl.SP==100 and source.HP==40 and target.HP==1000)
end

setup(4)
local ready,slot=trial.Check(pl,"Sacrifice",false)
assert(ready and slot==0)
refuse("No hostile monsters in range")
assert(pl.SP==100 and MF.GetActiveSummon(pl)==source)
local neutral=createTarget(111,999,0); neutral.Hostile=false
local friendly=createTarget(112,999,0); friendly.Ally=9999
local charm=createTarget(113,999,0); charm.SpellBuffs[1]={ExpireTime=200}
local enslaved=createTarget(114,999,0); enslaved.SpellBuffs[11]={ExpireTime=200}
local distant=createTarget(115,999,0,451)
local high=createTarget(116,999,0,449,200)
refuse("No hostile monsters in range")
local near=createTarget(117,999,30,449,62) -- collision allowances and seven units of vertical gap
local immune=createTarget(118,999,65000)
local doomed,deadIndex=createTarget(119,100,0)
local moved=createTarget(120,999,0)
local removed=createTarget(121,999,0)
local reanimated,reanimatedIndex=createTarget(122,999,0)
local replaced,replacedIndex=createTarget(123,999,0)
local relation=createTarget(124,999,0); relation.Hostile=false; relation.ServantHostile=true
local invalidatedFriendly=createTarget(125,999,0)
onKill=function(i)
 assert(i==deadIndex and pl.SP==90 and not MF.GetActiveSummon(pl))
 assert(not MF.ActivateSummoningAbility(pl,"Sacrifice"))
 moved.X=600
 removed.AIState=11
 f.Fire("MonsterKilled",reanimated,reanimatedIndex)
 invalidatedFriendly.SpellBuffs[11]={ExpireTime=200}
 local new={}
 for k,v in pairs(replaced) do new[k]=v end
 new.Id=333
 Map.Monsters[replacedIndex]=new
end
local n=f.RecoveryCalls()
f.OnRecovery(function()
 assert(near.HP==905 and doomed.HP==0 and xp==11,"explosion must precede recovery")
end)
assert(ExtraQuickSpells.SetSummoningSlot(pl,0,"Sacrifice"))
f.Hot(0)
assert(pl.SP==90 and source.AIState==11 and source.HP==0 and kills==1 and xp==11 and dispatch==1)
assert(f.RecoveryCalls()==n+1 and #log==4 and log[1].Damage==94 and log[2].Immune and log[2].Damage==0)
assert(relation.HP==859 and near.HP==905)
for _,m in ipairs{neutral,friendly,charm,enslaved,distant,high,immune,moved,removed,reanimated,replaced,invalidatedFriendly} do
 assert(m.HP==999)
end
assert(Map.Monsters[replacedIndex].HP==999)
local reusable,why=MF.SummonLifecycle.SlotStatus(record.Index)
assert(not reusable and why=="initiative")
f.Fire("Tick")
assert(kills==1 and xp==11 and near.HP==905 and f.RecoveryCalls()==n+1)
f.OnRecovery(nil)
f.Opportunity(0)
assert(MF.SummonElemental(pl,"Earth"))
local _,nextRecord=MF.GetActiveSummon(pl)
assert(nextRecord.Index~=record.Index and Map.Monsters[record.Index]==source)

setup(5)
local target=createTarget(130,1000,120)
Game.CurrentScreen,Game.Paused,Game.OODialogPtr=8,true,100
assert(MF.QueueSummonCommand(pl,"Sacrifice"))
f.Fire("BeforeLoadMap")
Game.CurrentScreen,Game.Paused=0,false
local beforeStale=f.RecoveryCalls()
f.Fire("Tick")
assert(pl.SP==100 and target.HP==1000 and source.HP==40 and f.RecoveryCalls()==beforeStale)
pl.SP=9
refuse("Not enough spell points")
pl.SP=100
learn(3)
refuse("Requires Grandmaster in the servant's magic school")
learn(5)
source.HP=0; refuse("No active servant"); source.HP=40
source.AIState=11; refuse("No active servant"); source.AIState=0
source.Summoner=4; refuse("No active servant"); source.Summoner=pl:GetIndex()*8+4
Game.TurnBasedPhase=3; refuse("Wait for this summoner's turn"); Game.TurnBasedPhase=2
f.Opportunity(1); refuse("Wait for this summoner's turn"); f.Opportunity(0)
f.Native[0x51D820]=2; refuse("Wait for the current action to finish"); f.Native[0x51D820]=0
source.AIState,source.CurrentActionStep,source.CurrentActionLength=2,1,16
refuse("Wait for the current action to finish"); source.AIState=0
local ticket=assert(trial.Reserve(pl,"Sacrifice",false))
refuse("Wait for the current action to finish")
f.Opportunity(0)
assert(not trial.Commit(ticket,pl,"Sacrifice"))
local prepare=MF.PrepareSummonSacrifice
MF.PrepareSummonSacrifice=function() error("precommit injection") end
refuse("Sacrifice is currently unavailable")
assert(pl.SP==100 and target.HP==1000 and source.HP==40 and #warnings==1)
MF.PrepareSummonSacrifice=prepare
assert(MF.GetSummonCommandInfo(pl,"Sacrifice").Damage==170)
Game.CurrentScreen,Game.Paused,Game.OODialogPtr=8,true,101
assert(MF.QueueSummonCommand(pl,"Sacrifice"))
assert(target.HP==1000 and pl.SP==100)
Game.CurrentScreen,Game.Paused=0,false
f.Fire("Tick")
assert(target.HP==940 and pl.SP==90 and dispatch==1)

setup(4)
local a=createTarget(131,100,0)
local b=createTarget(132,1000,0)
onKill=function()
 source.Id=800 -- model/slot identity replaced during the first target's callback
end
assert(MF.ActivateSummoningAbility(pl,"Sacrifice"))
assert(a.HP==0 and b.HP==1000 and xp==0 and kills==1 and pl.SP==90)

setup(4)
local victim=createTarget(133,100,0)
local carry=createTarget(134,1000,0)
onKill=function() error("postcommit injection") end
n=f.RecoveryCalls()
assert(MF.ActivateSummoningAbility(pl,"Sacrifice"))
assert(victim.HP==0 and carry.HP==1000 and pl.SP==90 and source.HP==0 and f.RecoveryCalls()==n)
assert(#warnings==1 and not trial.IsEnabled("Sacrifice"))
f.Fire("Tick")
f.Opportunity(0)
assert(not MF.ActivateSummoningAbility(pl,"Sacrifice") and kills==1)
-- The process-local failure latch leaves the real-time command available.
Game.TurnBased=false
f.Fire("TurnBasedStopped")
assert(MF.SummonElemental(pl,"Fire"))
source,record=MF.GetActiveSummon(pl)
source.X,source.Y,source.Z=0,0,0
onKill=nil
assert(MF.ActivateSummoningAbility(pl,"Sacrifice") and carry.HP==1000)
f.Fire("Tick")
assert(carry.HP<1000)

-- A fresh adapter models a restarted process after the failure latch.
dofile("General/MMMWE_SummoningTurnBased.lua")
trial=MF.SummoningTurnBased
setup(4)
local immuneOnly=createTarget(135,800,65000)
n=f.RecoveryCalls()
f.OnRecovery(function()
 assert(immuneOnly.HP==800 and source.AIState==11 and pl.SP==90)
 error("native recovery injection")
end)
assert(ExtraQuickSpells.SetSummoningSlot(pl,4,"Sacrifice"))
f.Hot(4)
assert(kills==0 and xp==0 and #log==1 and log[1].Immune and dispatch==1)
assert(pl.SP==90 and f.RecoveryCalls()==n+1 and #warnings==1 and not trial.IsEnabled("Sacrifice"))
f.Opportunity(0)
assert(not MF.ActivateSummoningAbility(pl,"Sacrifice") and f.RecoveryCalls()==n+1)

-- Exercise real production action-hook callbacks and ensure a retired token
-- cannot change a subsequent refill, even if its identity lookup still returns.
local r=assert(loadfile("Tests/Phase6D3B_ActionCorrelation.lua"))("production fixture")
local trace=Merge.Functions.SummonActionTrace
local writes=0
mem.i4=setmetatable({},{
 __index=function(_,addr) return r.Relative[addr] or r.Raw[addr] end,
 __newindex=function(_,addr,value) r.Raw[addr]=value; writes=writes+1 end,
})
assert(trace.StartRecovery(function() return 56,0.8 end))
r.SetQueue(1,2,0,0)
r.Pair(r.Refill,0,function() r.SetQueue(1,2,70,70) end)
r.SetQueue(1,2,0,0)
r.Action(0,r.Air,2,r.Melee)
trace.RetireServant(1,r.Records[1])
r.Pair(r.Refill,0,function() r.SetQueue(1,2,70,70) end)
assert(writes==0)

print("Phase 6E.1 turn-based Sacrifice transaction, damage, XP, lifecycle and failure mocks passed")

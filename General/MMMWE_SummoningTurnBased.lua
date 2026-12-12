-- Native player action adapter for Summoning and servant commands.
local MF = Merge.Functions
local Tx = MF.Text or function(s) return s end
local Trial = {}
MF.SummoningTurnBased = Trial

local STATE, QUEUE, QUEUE_LIMIT = 0x509C98, 0x509CB8, 64
local PARTY, MONSTER = const.ObjectRefKind.Party, const.ObjectRefKind.Monster
local ATTACK_LIST, ATTACK_LIMIT, OBJECT = 0x521568, 100, const.ObjectRefKind.Object
local GAME, BOOK = const.Screens.Game, const.Screens.SpellBook
local BUSY = Tx"Wait for the current action to finish"
local NOT_YOUR_TURN = Tx"Wait for this summoner's turn"
local ai = const.AIState
local attackAnimation = {
 [ai.MeleeAttack]=true, [ai.RangedAttack]=true, [ai.RangedAttack2]=true,
 [ai.CastSpell]=true, [ai.RangedAttack4]=true,
}

local supported = {Reinforce=true, Empower=true, Recall=true, Sacrifice=true}
local summonKeys = {Fire=true, Air=true, Water=true, Earth=true, Light=true, Dark=true}
local enabled, diagnostics = {}, {}
local summoningFailed,sacrificeFailed
local mapName, mode, mapGeneration, modeGeneration = nil, false, 0, 0
local epoch, cursor = 0
local ticket, advancing, awaitingReady

local function invalidate()
 cursor, ticket, awaitingReady = nil, nil, nil
end

local function mapChanged()
 mapGeneration = mapGeneration+1
 invalidate()
end

local function modeChanged()
 modeGeneration = modeGeneration+1
 invalidate()
end

-- Only native scheduler progression releases a consumed opportunity.
-- Repainting, changing dialogs, or selecting another portrait cannot release it.
local function observe()
 local name = Map.Name
 if name~=mapName then mapName=name; mapChanged() end
 local turnBased = Game.TurnBased and true or false
 if turnBased~=mode then mode=turnBased; modeChanged() end
 if not mode or not vars or Game.LoadingScreen or not name or name=="" then
  if ticket and ticket.State=="reserved" then ticket=nil end
  return
 end
 local count = mem.i4[STATE+12]
 local phase, round, budget = Game.TurnBasedPhase, mem.i4[STATE], mem.i4[STATE+16]
 local ref, recovery
 if count>0 and count<=QUEUE_LIMIT then ref,recovery=mem.u4[QUEUE],mem.i4[QUEUE+4] end
 local nextCursor = table.concat({phase,round,budget,ref or "-",recovery or "-"},":")
 if cursor~=nextCursor then
  cursor=nextCursor
  epoch=epoch+1
  ticket=nil
 end
 return ref,recovery,phase,budget,count
end

local function nativeBusy(count)
 -- The low scheduler flags denote waiting on animation or projectile work.
 if mem.i4[STATE+28]~=0 or mem.u4[STATE+24]%4~=0 or mem.i4[QUEUE+8]~=0
  or mem.u4[0x51D81C]~=0 or mem.i4[0x521568]~=0 then return true end
 -- Ten native cast records of 0x14 bytes. Spell 0 is an unused record.
 for i=0,9 do
  if mem.u2[0x51D820+i*0x14]~=0 then return true end
 end
 for i=1,count-1 do
  local ref=mem.u4[QUEUE+i*16]
  if ref%8==MONSTER then
   local index=math.floor(ref/8)
   local m=index<Map.Monsters.count and Map.Monsters[index]
   if m and m.HP>0 and attackAnimation[m.AIState] and m.CurrentActionStep<m.CurrentActionLength then return true end
  end
 end
 return false
end

local function ready(pl,preview)
 local ref, recovery, phase, budget, count = observe()
 if not ref or phase~=2 or budget<=0 or ref%8~=PARTY then return nil,NOT_YOUR_TURN end
 local slot=math.floor(ref/8)
 local selected=Game.CurrentPlayer
 local actor=slot<Party.count and Party[slot]
 local roster=actor and Party.PlayersIndexes[slot]
 if not pl or not actor or slot~=selected or roster~=pl:GetIndex() or actor["?ptr"]~=pl["?ptr"] then
  return nil,NOT_YOUR_TURN
 end
 local screen=Game.CurrentScreen
 -- The native book pauses the timer; only the adventure screen may commit.
 if screen~=GAME and not (preview and screen==BOOK) or (screen==GAME and Game.Paused) then return nil,BUSY end
 if not pl:IsConscious() or recovery~=0 or pl.RecoveryDelay~=0
  or Game.TurnBasedDelays[slot]~=0 or nativeBusy(count) then return nil,BUSY end
 return slot,roster
end

function Trial.IsEnabled(key)
 if key=="Sacrifice" then
  local lifecycle=MF.SummonLifecycle
  return not sacrificeFailed and enabled.Sacrifice~=false and lifecycle and lifecycle.Available()
   and type(lifecycle.CanTrackRemoval)=="function" and type(lifecycle.IsRetired)=="function"
   and type(lifecycle.ActorBirth)=="function" and type(MF.PrepareSummonSacrifice)=="function"
   and type(MF.ResolveTurnBasedSacrifice)=="function" and type(MF.ValidatePreparedSacrifice)=="function"
   and type(MF.IsLiveSacrificeTarget)=="function"
   and type(MF.MonsterResistanceMultiplier)=="function" or false
 end
 if summonKeys[key] or key=="Dismiss" then
  local lifecycle=MF.SummonLifecycle
  return lifecycle and lifecycle.Available and lifecycle.Available()
   and (key=="Dismiss" or not summoningFailed) or false
 end
 return enabled[key]==true
end

function MF.SetSummoningTurnBasedLifecycleTrace(on)
 diagnostics.Summon,diagnostics.Dismiss=on==true,on==true
end

-- Existing two-argument calls continue to control Reinforce.
function MF.SetSummoningTurnBasedTrial(on, trace, key)
 key=key or "Reinforce"
 if not supported[key] then return false,Tx"Real-time only" end
 if key=="Sacrifice" then enabled[key]=on==true else enabled[key]=on==true or nil end
 diagnostics[key]=trace==true or nil
 if not enabled[key] and ticket and ticket.Key==key and ticket.State=="reserved" then ticket=nil end
 return Trial.IsEnabled(key)
end

function Trial.Check(pl,key,preview,reservation)
 if not Trial.IsEnabled(key) then return false,Tx"Real-time only" end
 if advancing and reservation~=advancing then return false,BUSY end
 local slot,roster=ready(pl,preview)
 if slot==nil then return false,roster end
 if reservation then
  if ticket~=reservation or ticket.State~="reserved" or ticket.Epoch~=epoch or ticket.Slot~=slot
   or ticket.Roster~=roster or ticket.Key~=key or ticket.MapGeneration~=mapGeneration
   or ticket.ModeGeneration~=modeGeneration
   or (Game.CurrentScreen==BOOK and ticket.Dialog~=Game.OODialogPtr) then return false,NOT_YOUR_TURN end
 elseif ticket then return false,BUSY end
 return true,slot,roster
end

-- Native attack-list entries store a 16-bit source ref. Object refs are resolved
-- through the same Owner field that native damage dispatch reads at 0x436976.
local function ownedAttacks(ref,count)
 local found={}
 for i=0,count-1 do
  local source=mem.u2[ATTACK_LIST+4+i*2]
  local owner=source
  if source%8==OBJECT then
   local slot=math.floor(source/8)
   local object=slot<Map.Objects.count and Map.Objects[slot]
   owner=object and object.Owner
  end
  if owner==ref then found[#found+1]={Slot=i, Source=source, Owner=owner} end
 end
 return found
end

local function checkRecall(m,index,info)
 local living=m~=nil and type(index)=="number" and index>=0 and index<Map.Monsters.count and m.HP>0
 if info then info.Checks.LivingServant=living end
 if not living then return false,"invalid_servant" end
 local state=m.AIState
 local offensive=attackAnimation[state]==true
 local idle=state==ai.Stand or state==ai.Active or state==ai.Fidget
 -- Native MapMonster component fields are distinct from configured Velocity.
 local vx,vy,vz=m.VelocityX,m.VelocityY,m.VelocityZ
 local stationary=vx==0 and vy==0 and vz==0
 local reason
 if offensive then reason="offensive_action"
 elseif not idle then reason="non_idle_state"
 elseif not stationary then reason="movement" end
 if reason and not info then return false,reason end

 local ref=index*8+MONSTER
 local count=mem.i4[STATE+12]
 local queueValid=count>=1 and count<=QUEUE_LIMIT
 local matches=0
 if queueValid then
  for i=0,count-1 do
   local entry=QUEUE+i*16
   if mem.u4[entry]==ref then
    matches=matches+1
    -- +8/+12 describe scheduling setup. They can survive the action that set
    -- them, whereas phase-2 offensive dispatch uses live AI state and timing.
    if info then
     info.QueueEntries[matches]={Slot=i, Recovery=mem.i4[entry+4],
      Raw8=mem.i4[entry+8], Raw12=mem.i4[entry+12]}
    end
   end
  end
 end
 if not reason then
  if not queueValid then reason="invalid_queue_count"
  elseif matches==0 then reason="missing_queue_entry"
  elseif matches~=1 then reason="duplicate_queue_entry" end
 end
 if reason and not info then return false,reason end

 local attackCount=mem.i4[ATTACK_LIST]
 local attackCountValid=attackCount>=0 and attackCount<=ATTACK_LIMIT
 local attacks
 if attackCountValid and attackCount>0 then attacks=ownedAttacks(ref,attackCount) end
 local hasPending=attacks~=nil and #attacks>0
 if not reason then
  if not attackCountValid then reason="invalid_attack_list"
  elseif hasPending then reason="pending_attack" end
 end
 if reason and not info then return false,reason end

 -- Unheld servant projectiles can survive past their own initiative.
 local hasObject=false
 for i=0,Map.Objects.count-1 do
  local object=Map.Objects[i]
  if object.TypeIndex~=0 and object.Owner==ref then
   if not info then return false,"owned_live_object" end
   hasObject=true
   local objects=info.OwnedObjects
   objects[#objects+1]={Slot=i, Ptr=object["?ptr"], Type=object.Type, TypeIndex=object.TypeIndex,
    Owner=object.Owner, Target=object.Target, Spell=object.Spell, Action=object.AttackType}
  end
 end
 if hasObject and not reason then reason="owned_live_object" end
 if info then
  info.AIState,info.Velocity=m.AIState,m.Velocity
  info.VelocityX,info.VelocityY,info.VelocityZ=vx,vy,vz
  info.CurrentActionStep,info.CurrentActionLength=m.CurrentActionStep,m.CurrentActionLength
  info.QueueCount,info.MatchingEntries=count,matches
  info.AttackListCount,info.OwnedAttacks=attackCount,attacks or {}
  info.Checks={LivingServant=living, Idle=idle, NoOffensiveAction=not offensive, Stationary=stationary,
   QueueCountValid=queueValid, OneQueueEntry=matches==1, AttackCountValid=attackCountValid,
   NoOwnedAttack=not hasPending, NoOwnedObject=not hasObject}
  if GetMonsterTarget then info.TargetKind,info.TargetIndex=GetMonsterTarget(index) end
 end
 return reason==nil,reason
end

function Trial.CanRecall(m,index)
 return checkRecall(m,index)
end

function Trial.RecallDiagnosticsEnabled()
 return diagnostics.Recall==true
end

function Trial.RecallDiagnostics(m,index,roster,configuredVelocity)
 local info={Map=Map.Name, Index=index, Roster=roster, Id=m and m.Id, Ptr=m and m["?ptr"],
  ConfiguredVelocity=configuredVelocity, QueueEntries={}, OwnedObjects={}, OwnedAttacks={}, Checks={}}
 info.Ready,info.Reason=checkRecall(m,index,info)
 return info
end

function Trial.FormatRecallDiagnostics(info)
 local function fields(...)
  local result={}
  for i=1,select("#",...) do
   local value=select(i,...)
   result[i]=value==nil and "-" or tostring(value)
  end
  return table.concat(result,"/")
 end
 local out={
  "Recall "..(info.Reason or "ready"), "map="..tostring(info.Map),
  "identity(index/id/ptr/roster)="..fields(info.Index,info.Id,info.Ptr,info.Roster),
  "ai="..fields(info.AIState), "speed(configured/live/x/y/z)="..fields(info.ConfiguredVelocity,
   info.Velocity,info.VelocityX,info.VelocityY,info.VelocityZ),
  "animation="..fields(info.CurrentActionStep,info.CurrentActionLength),
  "target="..fields(info.TargetKind,info.TargetIndex),
  "queue(total/matches)="..fields(info.QueueCount,info.MatchingEntries),
  "attackList(total/owned)="..fields(info.AttackListCount,#info.OwnedAttacks),
  "ownedObjects="..#info.OwnedObjects,
 }
 for _,entry in ipairs(info.QueueEntries) do
  out[#out+1]="queueEntry(slot/recovery/+8/+12)="..fields(entry.Slot,entry.Recovery,entry.Raw8,entry.Raw12)
 end
 for _,entry in ipairs(info.OwnedAttacks) do
  out[#out+1]="pending(slot/source/owner)="..fields(entry.Slot,entry.Source,entry.Owner)
 end
 for _,object in ipairs(info.OwnedObjects) do
  out[#out+1]="object(slot/ptr/type/typeIndex/owner/target/spell/action)="..fields(object.Slot,object.Ptr,
   object.Type,object.TypeIndex,object.Owner,object.Target,object.Spell,object.Action)
 end
 local checks={}
 for key,value in pairs(info.Checks) do checks[#checks+1]=key.."="..tostring(value) end
 table.sort(checks)
 out[#out+1]="checks="..table.concat(checks,",")
 return table.concat(out," | ")
end

function Trial.Reserve(pl,key,preview)
 local ok,slot,roster=Trial.Check(pl,key,preview)
 if not ok then return nil,slot end
 ticket={State="reserved",Epoch=epoch,Slot=slot,Roster=roster,Key=key,
  MapGeneration=mapGeneration,ModeGeneration=modeGeneration,Dialog=preview and Game.OODialogPtr}
 return ticket
end

function Trial.Release(reservation)
 if not reservation or reservation.State~="reserved" then return end
 if ticket==reservation then ticket=nil end
 if advancing==reservation then advancing=nil end
end

-- Hold the common lock while allocation and configuration can run callbacks.
function Trial.Prepare(reservation,pl,key)
 local ok,why=Trial.Check(pl,key,false,reservation)
 if not ok then return false,why end
 advancing=reservation
 return true
end

-- A console-only transaction borrows the same readiness and reentry guard.
-- Releasing it leaves the native player opportunity available.
function Trial.CanRetireLifecycleProvisional(reservation)
 return reservation~=nil and reservation==advancing and reservation.MapGeneration==mapGeneration
  and reservation.Map==Map.Name and not Game.LoadingScreen
end

function Trial.OwnsLifecycleDiagnostic(reservation,pl,diagnostic)
 local matches=reservation~=nil and reservation==advancing and reservation.Diagnostic==diagnostic
  and reservation.Player==pl and reservation.MapGeneration==mapGeneration
  and reservation.ModeGeneration==modeGeneration
 if not matches or not diagnostic.IsArmed() then return false end
 local slot,roster=ready(pl,false)
 return slot==reservation.Slot and roster==reservation.Roster and reservation.Epoch==epoch
end

function Trial.RunLifecycleDiagnostic(pl,key,diagnostic)
 if diagnostic~=MF.SummonLifecycleDiagnostic or not diagnostic or not diagnostic.IsArmed() then return false,BUSY end
 if advancing or ticket then return false,BUSY end
 local slot,roster=ready(pl,false)
 if slot==nil then return false,roster end
 local reservation={Diagnostic=diagnostic,Player=pl,Slot=slot,Roster=roster,Epoch=epoch,Map=Map.Name,
  MapGeneration=mapGeneration,ModeGeneration=modeGeneration}
 advancing=reservation
 local called,ok,detail=pcall(MF.RunSummonLifecycleOperation,pl,key,diagnostic,reservation)
 advancing=nil
 if not called then
  if MF.LogWarning then pcall(MF.LogWarning,"Lifecycle diagnostic: %s",tostring(ok)) end
  return false,BUSY
 end
 return ok,detail
end

function Trial.Commit(reservation,pl,key)
 local ok,why=Trial.Check(pl,key,false,reservation)
 if not ok then return false,why end
 reservation.State="committing"
 advancing=reservation
 return true
end

function Trial.IsCurrentSacrifice(reservation)
 return advancing==reservation and reservation.State=="committing" and reservation.Key=="Sacrifice"
  and reservation.MapGeneration==mapGeneration and reservation.ModeGeneration==modeGeneration
  and Map.Name==mapName and Game.TurnBased and not Game.LoadingScreen
end

function Trial.FailCommittedSacrifice(reservation,why)
 if advancing~=reservation or reservation.State~="committing" then return end
 reservation.State="consumed"
 sacrificeFailed=true
 if MF.LogWarning then pcall(MF.LogWarning,"Summoning TB Sacrifice failed after commit: %s",tostring(why)) end
 advancing=nil
end

local function mark(message)
 local trace=MF.SummonTurnTrace
 if trace and trace.Mark then pcall(trace.Mark,message) end
 if MF.LogInfo then pcall(MF.LogInfo,"Summoning TB %s",message) end
end

function Trial.Finish(reservation,pl,recovery,spBefore,effectDetail,present)
 if advancing~=reservation or reservation.State~="committing" then return end
 if reservation.Key=="Sacrifice" and not Trial.IsCurrentSacrifice(reservation) then
  Trial.FailCommittedSacrifice(reservation,"native action context changed before recovery")
  return
 end
 reservation.State="consumed"
 local key=reservation.Key
 local trace=diagnostics[key] or (summonKeys[key] and diagnostics.Summon)
 if trace then
  mark(string.format("%s epoch=%d slot=%d roster=%d SP=%d>%d %s wrapper=1 delay=%d",
   key,reservation.Epoch,reservation.Slot,reservation.Roster,spBefore,pl.SP,effectDetail,recovery))
 end
 local ok,why=pcall(pl.SetRecoveryDelay,pl,recovery)
 if not ok then
  if summonKeys[key] then summoningFailed=true
  elseif key=="Sacrifice" then sacrificeFailed=true
  else enabled[key]=nil end
  if MF.LogWarning then pcall(MF.LogWarning,"Summoning TB %s recovery failed after commit: %s",key,tostring(why)) end
 end
 if trace then
  mark(string.format("%s epoch=%d wrapperReturned=%s head=%d phase=%d",
   key,reservation.Epoch,tostring(ok),mem.u4[QUEUE],Game.TurnBasedPhase))
  if ok and Game.TurnBased then awaitingReady=reservation.Epoch end
 end
 pcall(present)
 advancing=nil
end

function Trial.FinishFree(reservation,present)
 if advancing~=reservation or reservation.State~="committing" then return end
 if diagnostics.Dismiss then
  mark(string.format("Dismiss epoch=%d slot=%d roster=%d wrapper=0 delay=0",
   reservation.Epoch,reservation.Slot,reservation.Roster))
 end
 pcall(present)
 if ticket==reservation then ticket=nil end
 advancing=nil
end

function events.Tick()
 if (not ticket and not awaitingReady) or advancing then return end
 observe()
 if ticket and ticket.State=="reserved" then
  local pl=Party.PlayersArray[ticket.Roster]
  if not Trial.Check(pl,ticket.Key,true,ticket) then ticket=nil end
 end
 if awaitingReady and epoch~=awaitingReady and not ticket and Game.CurrentScreen==GAME then
  local selected=Game.CurrentPlayer
  local pl=selected>=0 and selected<Party.count and Party[selected]
  local slot,roster=ready(pl,false)
  if slot~=nil then
   local prior=awaitingReady
   awaitingReady=nil
   mark(string.format("Next ready after=%d epoch=%d slot=%d roster=%d",prior,epoch,slot,roster))
  end
 end
end

function events.BeforeLoadMap() mapChanged() end
function events.LeaveMap() mapChanged() end
function events.LeaveGame() mapChanged() end
function events.TurnBasedStarted() modeChanged() end
function events.TurnBasedStopped() modeChanged() end

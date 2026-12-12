-- MM8 servant retirement and guarded allocation. No per-frame native scans.
local MF=Merge.Functions
local Lifecycle={}
MF.SummonLifecycle=Lifecycle

local STATE,QUEUE,QUEUE_LIMIT=0x509C98,0x509CB8,64
local ATTACK_LIST,ATTACK_LIMIT=0x521568,100
local CANDIDATE_COUNT,CANDIDATE_LIST,CANDIDATE_LIMIT=0x4067D8,0x40682D,500
local REMOVED=const.AIState.Removed
local MONSTER,OBJECT=const.ObjectRefKind.Monster,const.ObjectRefKind.Object
local generation,serial=0,0
local attempt,retired,births

local function reset()
 generation=generation+1
 attempt,retired,births=nil,{},{}
end
reset()

function Lifecycle.Available()
 return Game.Version==8 and SummonMonsterLifecycleVersion==2
end

function Lifecycle.Enabled()
 return Lifecycle.Available() and not Game.LoadingScreen and Map.Name and Map.Name~=""
end

local function identity(index,m)
 return {Generation=generation,Map=Map.Name,Index=index,Ptr=m["?ptr"],Id=m.Id,
  X=m.StartX,Y=m.StartY,Z=m.StartZ}
end

local function matches(d,m)
 return d and d.Generation==generation and d.Map==Map.Name and m and d.Ptr==m["?ptr"] and d.Id==m.Id
  and d.X==m.StartX and d.Y==m.StartY and d.Z==m.StartZ
end

function Lifecycle.CanTrackRemoval(m,index)
 return Lifecycle.Enabled() and m and type(index)=="number" and index%1==0
  and index>=0 and index<Map.Monsters.count and Map.Monsters[index]["?ptr"]==m["?ptr"]
end

function Lifecycle.TrackRemoval(m,index)
 if not Lifecycle.CanTrackRemoval(m,index) then return end
 serial=serial+1
 local record=identity(index,m)
 record.Serial,record.Ally,record.Summoner=serial,m.Ally,m.Summoner
 record.TurnBased=Game.TurnBased or (retired[index] and retired[index].TurnBased)
 retired[index]=record
 return record
end

function Lifecycle.IsRetired(record,m)
 return record and retired[record.Index]==record and matches(record,m)
  and record.Ally==m.Ally and record.Summoner==m.Summoner and m.HP==0 and m.AIState==REMOVED
end

function Lifecycle.ActorBirth(index)
 return births[index]
end

local function referenceSnapshot()
 -- Decode the two relocated operands on the installed Merge scheduler.
 if not mem.string or mem.string(CANDIDATE_COUNT,2,true)~="\057\013"
  or mem.string(CANDIDATE_LIST,3,true)~="\139\020\149" then return nil,"unsupported candidate reader" end
 local countPtr,listPtr=mem.u4[CANDIDATE_COUNT+2],mem.u4[CANDIDATE_LIST+3]
 if countPtr==0 or listPtr==0 then return nil,"unresolved candidate array" end
 local count,queueCount,attackCount=mem.i4[countPtr],mem.i4[STATE+12],mem.i4[ATTACK_LIST]
 if count<0 or count>CANDIDATE_LIMIT or (Game.TurnBased and (queueCount<1 or queueCount>QUEUE_LIMIT))
  or attackCount<0 or attackCount>ATTACK_LIMIT then return nil,"incomplete native reference arrays" end
 local busy={}
 for i=0,count-1 do busy[mem.u4[listPtr+4*i]]="candidate" end
 local function add(ref,kind)
  if ref%8==MONSTER then busy[math.floor(ref/8)]=kind end
 end
 if Game.TurnBased then
  for i=0,queueCount-1 do add(mem.u4[QUEUE+i*16],"initiative") end
 end
 local objects=Map.Objects
 local objectCount=objects and objects.count
 if type(objectCount)~="number" or objectCount<0 or objectCount%1~=0 then return nil,"incomplete object array" end
 for i=0,attackCount-1 do
  local source=mem.u2[ATTACK_LIST+4+i*2]
  if source%8==OBJECT then
   local j=math.floor(source/8)
   local object=j<objectCount and objects[j]
   if not object or type(object.Owner)~="number" then return nil,"unresolved pending attack object" end
   add(object.Owner,"pending attack from owned object")
  else add(source,"pending native attack") end
 end
 for i=0,objectCount-1 do
  local object=objects[i]
  if not object or object.TypeIndex==nil then return nil,"incomplete object array" end
  if object.TypeIndex~=0 then
   if type(object.Owner)~="number" or type(object.Target)~="number" then return nil,"unresolved live object" end
   add(object.Owner,"owned live object")
   add(object.Target,"targeted by live object")
  end
 end
 return busy
end

local function slotStatus(index,m,busy,reason,editorPlacement)
 if not m then return false,"invalid slot" end
 local old=retired[index]
 if m.AIState~=REMOVED then
  return editorPlacement and not old or false,"slot is occupied"
 end
 if old and (not matches(old,m) or old.Ally~=m.Ally or old.Summoner~=m.Summoner) then
  return false,"retired instance changed outside the shared allocator"
 end
 if not Game.TurnBased and old and old.TurnBased then return false,"await turn-based retirement verification" end
 if not Game.TurnBased and not old then return true end
 if not busy then return false,reason end
 if busy[index] then return false,busy[index] end
 return true
end

function Lifecycle.SlotStatus(index,editorPlacement)
 if not Lifecycle.Enabled() then return false,"lifecycle inactive" end
 local m=type(index)=="number" and index%1==0 and index>=0 and index<Map.Monsters.count and Map.Monsters[index]
 local busy,reason
 if m and m.AIState==REMOVED and (Game.TurnBased or retired[index]) then busy,reason=referenceSnapshot() end
 return slotStatus(index,m,busy,reason,editorPlacement)
end

function Lifecycle.Begin(place,token)
 local n=Map.Monsters.count
 local plan={Generation=generation,Map=Map.Name,Count=n,Explicit=place~=nil and place~=false}
 if plan.Explicit and (type(place)~="number" or place%1~=0 or place<0 or place>=n) then return end
 local first,last=0,n-1
 if plan.Explicit then first,last=place,place end
 plan.EditorPlacement=plan.Explicit and not Game.TurnBased and Editor and Editor.WorkMode
 local busy,reason,scanned
 for index=first,last do
  local m=Map.Monsters[index]
  if m.AIState==REMOVED or plan.EditorPlacement then
   if m.AIState==REMOVED and (Game.TurnBased or retired[index]) and not scanned then
    busy,reason=referenceSnapshot(); scanned=true
   end
   if slotStatus(index,m,busy,reason,plan.EditorPlacement) then
    plan.Place,plan.Previous=index,identity(index,m)
    plan.PriorBirth,plan.PriorRetirement=births[index],retired[index]
    break
   end
  end
 end
 if plan.Explicit and plan.Place==nil then return end
 if attempt and attempt.Token==token then attempt.Plan=plan end
 return plan
end

local function registerBirth(plan,index,m)
 local receipt=identity(index,m)
 births[index]=receipt
 plan.Receipt=receipt
end

function Lifecycle.OnAppend(plan,m)
 if plan.Generation~=generation or plan.Map~=Map.Name or not Lifecycle.Enabled() or Map.Monsters.count~=plan.Count+1
  or Map.Monsters[plan.Count]["?ptr"]~=m["?ptr"] then return false end
 registerBirth(plan,plan.Count,m)
 return true
end

-- Recheck the selected destination after the native call and any callbacks.
function Lifecycle.CopyDestination(plan)
 if plan.Generation~=generation or plan.Map~=Map.Name or not Lifecycle.Enabled() then return false end
 if Map.Monsters.count~=plan.Count+1 then return not plan.Explicit end
 local index=plan.Place
 if index==nil then return true end
 local m=index<Map.Monsters.count and Map.Monsters[index]
 if births[index]==plan.PriorBirth and retired[index]==plan.PriorRetirement
  and matches(plan.Previous,m) and Lifecycle.SlotStatus(index,
   plan.EditorPlacement and not Game.TurnBased and Editor and Editor.WorkMode) then return true,index end
 return not plan.Explicit
end

function Lifecycle.OnCopy(plan,m,index)
 births[plan.Count]=nil
 registerBirth(plan,index,m)
 retired[index]=nil
end

function Lifecycle.Rollback(plan)
 local receipt=plan and plan.Receipt
 if not Lifecycle.Enabled() or not receipt or births[receipt.Index]~=receipt or receipt.Index>=Map.Monsters.count then return end
 local m=Map.Monsters[receipt.Index]
 if matches(receipt,m) and m.AIState~=REMOVED then
  Lifecycle.TrackRemoval(m,receipt.Index)
  m.HP,m.AIState=0,REMOVED
 end
end

function Lifecycle.Allocate(id,x,y,z,treasure)
 if not Lifecycle.Enabled() or attempt then return end
 local token={}
 local active={Token=token}
 attempt=active
 local ok,m,index=pcall(SummonMonster,id,x,y,z,treasure,nil,token)
 attempt=nil
 local plan=active.Plan
 if ok and m and m.Id==id and Lifecycle.Valid(plan,m,index) then
  return m,index,plan
 end
 Lifecycle.Rollback(plan)
 if not ok then error(m) end
end

function Lifecycle.Valid(plan,m,index)
 local receipt=plan and plan.Receipt
 return Lifecycle.Enabled() and receipt and receipt.Index==index and births[index]==receipt
  and index<Map.Monsters.count and m and m.AIState~=REMOVED
  and matches(receipt,m) and matches(receipt,Map.Monsters[index])
end

function events.BeforeLoadMap() reset() end
function events.LeaveMap() reset() end
function events.LeaveGame() reset() end

-- Process-lifetime owner of the native action and refill hooks.
local MF=Merge.Functions
local Trace={}
MF.SummonActionTrace=Trace

local STATE,QUEUE,LIMIT=0x509C98,0x509CB8,64
local ACTION,REFILL=0x406D51,0x4066C1
local paired={
 {REFILL,0x406C4E,0x4066BF,"8B CE E8 88 05 00 00 EB 4D 3B C1",0,"refill"},
 {ACTION,0x406D61,0x406D4E,"57 8B CE E8 0B 00 00 00 47 3B 7E 0C 7C F2",4,"action"},
}
local dispatch={
 {0x406F0F,0x402720,0x406F0A,"B9 68 15 52 00 E8 0C B8 FF FF 8B 55 08","melee"},
 {0x406EC4,0x404B13,0x406EC2,"8B CB E8 4A DC FF FF EB 49","bolt"},
 {0x406E87,0x404D67,0x406E85,"8B CB E8 DB DE FF FF E9 83 00 00 00","spell"},
}
local states={[0]="stand",[1]="active",[2]="melee",[3]="primary",[6]="pursuit",[7]="flee",
 [9]="fidget",[12]="secondary",[13]="spell1",[18]="spell2"}
local offensive={[2]="melee",[3]="primary",[12]="secondary",[13]="spell1",[18]="spell2"}
local enabled,installed,attempted=false,false,false
local productionDisabled,productionFailed,productionReported=false,false,false
local mapGen,modeGen,serial,rows,writes=0,0,0,0,0
local opts,active,refill,lastRound,tokens,previous,unchanged,countdowns
local stop
local basic={melee=true,primary=true,secondary=true}

local function reset()
 active,refill,lastRound=nil,nil,nil
 tokens,previous,unchanged,countdowns={},{},{},{}
end
reset()

local function bytes(hex)
 return (hex:gsub("%x%x ?",function(s) return string.char(tonumber(s,16)) end))
end
local function checkBytes(addr,hex)
 local s=bytes(hex)
 local actual=mem.string(addr,#s,true)
 if actual~=s then
  local display=actual and actual:gsub(".",function(c) return ("%02X "):format(c:byte()) end) or "unreadable"
  return ("0x%X expected [%s] actual [%s]"):format(addr,hex,display)
 end
end
local function log(fmt,...)
 if not opts.Limit then return end
 if rows>=opts.Limit then
  if opts.Calculate then opts.Limit=nil else stop() end
  return
 end
 rows=rows+1
 MF.LogInfo("SummonActionTrace "..fmt,...)
end

local function context()
 if Game.TurnBased and not Game.LoadingScreen and Map.Name~="" and mem.i4[STATE+4]==2 then
  local n=mem.i4[STATE+12]
  if n>=0 and n<=LIMIT then return n,mem.i4[STATE] end
 end
end

local function entry(i)
 local p=QUEUE+16*i
 return mem.u4[p],mem.i4[p+4],mem.u4[p+8],mem.u4[p+12]
end
local function snapshot(i)
 local ref,rec,anim,marker=entry(i)
 local index=math.floor(ref/8)
 if ref%8~=3 or index>=Map.Monsters.count then return end
 local m,d=MF.GetSummonRangedSource(index)
 if not m then
  if d or not opts.Watch[index] then return end
  m=Map.Monsters[index]
 end
 local template=Game.MonstersTxt[m.Id]
 return {
  Map=Map.Name, MapGen=mapGen, ModeGen=modeGen, Index=index, Ref=ref, Queue=i,
  Ptr=m["?ptr"], Id=m.Id, Owner=m.Summoner, Record=d, X=m.StartX,Y=m.StartY,Z=m.StartZ,
  School=d and d.School, Tier=d and d.Stats and (d.Stats.SummonTier or d.Stats.Mastery),
  AI=m.AIState, Step=m.CurrentActionStep, Length=m.CurrentActionLength,
  Recovery=rec, Anim=anim, Marker=marker, Template=template and template.AttackRecovery,
  Slow=m.SpellBuffs[const.MonsterBuff.Slow].ExpireTime,
  Empower=(d and d.Empower and d.Empower.Until) or 0,
 }
end

local function same(a,b)
 return a and b and a.Map==b.Map and a.MapGen==b.MapGen and a.ModeGen==b.ModeGen and a.Ref==b.Ref
  and a.Ptr==b.Ptr and a.Id==b.Id and a.Record==b.Record and a.Owner==b.Owner
  and a.X==b.X and a.Y==b.Y and a.Z==b.Z
end
local function key(s)
 return ("%s:%d/%d roundRef=%d slot=%d queue=%d ptr=%X id=%d roster=%s instance=%s school=%s tier=%s"):format(
  s.Map,s.MapGen,s.ModeGen,s.Ref,s.Index,s.Queue,s.Ptr,s.Id,
  s.Record and tostring(math.floor(s.Owner/8)) or "-",tostring(s.Record or "-"),
  s.School or "-",tostring(s.Tier or "-"))
end

local function actionBefore(d)
 local n,round=context()
 active=nil
 if not n or d.ecx~=STATE or d.edi>=n then return end
 local index=mem.u4[d.esp]
 if index~=d.edi then return end
 local a=snapshot(index)
 if not a then return end
 active={Actor=a, Round=round}
 local old=previous[a.Index]
 if same(old,a) and offensive[old.AI] and old.AI~=a.AI then
  log("action-replaced round=%d phase=2 %s prior=%s now=%s dispatch=unobserved",
   round,key(a),offensive[old.AI],states[a.AI] or tostring(a.AI))
 end
end

local function observeDispatch(kind,d)
 local a=active and active.Actor
 if not a and not opts.Probes.action then
  local n,round=context()
  if not n then return end
  local actor
  for i=0,n-1 do
   local s=snapshot(i)
   if s and s.Index==d.ebx then
    if actor then return end
    actor=s
   end
  end
  if actor then
   local selector=kind=="melee" and 0 or mem.u4[d.esp+4]
   log("dispatch-only round=%d phase=2 %s route=%s selector=%d ai=%d step=%d/%d",
    round,key(actor),kind,selector,actor.AI,actor.Step,actor.Length)
  end
  return
 end
 if not a or d.ebx~=a.Index or not same(a,snapshot(a.Queue)) then return end
 local selector=kind=="melee" and 0 or mem.u4[d.esp+4]
 local classification=kind=="melee" and "melee"
  or kind=="bolt" and (selector==0 and "primary" or selector==1 and "secondary")
  or kind=="spell" and (selector==2 and "spell1" or selector==3 and "spell2")
 if not classification or classification~=offensive[a.AI] or active.Dispatch then
  active.Ambiguous=true
  return
 end
 active.Dispatch,active.Selector=classification,selector
end

local function actionAfter()
 local c=active
 active=nil
 if not c then return end
 local a=c.Actor
 local n=context()
 local after=n and a.Queue<n and snapshot(a.Queue)
 if not same(a,after) then
  tokens[a.Index],previous[a.Index]=nil,nil
  return
 end
 previous[a.Index]=after
 if not c.Dispatch and (a.AI==after.AI or not offensive[a.AI]) then return end
 local kind=c.Dispatch or offensive[a.AI]
 local outcome=c.Ambiguous and "ambiguous" or c.Dispatch and "dispatched" or "no-dispatch"
 serial=serial+1
 log("action=%d round=%d phase=2 %s class=%s selector=%s outcome=%s ai=%d>%d step=%d/%d>%d/%d queueAnim=%d marker=%d",
  serial,c.Round,key(a),kind,tostring(c.Selector or "-"),outcome,a.AI,after.AI,
  a.Step,a.Length,after.Step,after.Length,a.Anim,a.Marker)
 if outcome=="dispatched" and a.Record and tokens[a.Index]==nil then
  tokens[a.Index]={Actor=a, Id=serial, Kind=kind, Round=c.Round}
 else
  -- Multiple dispatches for one instance before a refill are ambiguous.
  tokens[a.Index]=false
 end
end

local function zeroEntries(n)
 local result,seen={},{}
 for i=0,n-1 do
  local a=snapshot(i)
  if a then
   if seen[a.Index] then result[a.Index]=nil
   elseif a.Recovery==0 then result[a.Index]=a end
   seen[a.Index]=true
  end
 end
 return result
end

local function refillBefore(d)
 local n,round=context()
 if not n or d.ecx~=STATE then reset(); return end
 if lastRound~=round then unchanged={} end
 if opts.Limit and next(countdowns) then
  for i=0,n-1 do
   local s=snapshot(i)
   local sample=s and countdowns[s.Index]
   if sample and (not same(sample.Actor,s) or s.Recovery~=sample.Assigned) then
    countdowns[s.Index]=nil
    if same(sample.Actor,s) then
     log("countdown action=%d round=%d %s assigned=%d remaining=%d",
      sample.Action,round,key(s),sample.Assigned,s.Recovery)
    end
   end
  end
 end
 refill={Entries=zeroEntries(n), Round=round, Initialization=lastRound~=round, Tokens=tokens}
 lastRound=round
 tokens={}
end

local function adjustRecovery(round,before,after,token)
 local n,nowRound=context()
 if not n or nowRound~=round or after.Queue>=n then return end
 local live=snapshot(after.Queue)
 if not same(before,live) or live.Recovery~=after.Recovery then return end
 local empowered=Game.Time<live.Empower
 local final,factor=opts.Calculate(live.Recovery,live.School,live.Tier,empowered)
 if type(final)~="number" or final%1~=0 or final<1 or final>2147483647 then return end
 local p=QUEUE+16*live.Queue
 -- Native refill has returned. This callback runs synchronously before the
 -- scheduler continues, so no additional queue operation is needed.
 if not same(live,snapshot(live.Queue)) or mem.u4[p]~=live.Ref or mem.i4[p+4]~=live.Recovery then return end
 if final~=live.Recovery then
  mem.i4[p+4]=final
  writes=writes+1
 end
 if opts.Limit then countdowns[live.Index]={Actor=live,Assigned=final,Action=token.Id} end
 log("recovery action=%d round=%d phase=2 %s class=%s native=%d factor=%.4f final=%d slow=%d empower=%s",
  token.Id,round,key(live),token.Kind,live.Recovery,factor,final,live.Slow,tostring(empowered))
end

local function refillAfter()
 local c=refill
 refill=nil
 local n,round=context()
 if not c or not n or round~=c.Round then return end
 local after,seen={},{}
 for i=0,n-1 do
  local s=snapshot(i)
  if s then
   after[s.Index]=not seen[s.Index] and s or nil
   seen[s.Index]=true
  end
 end
 for index,a in pairs(c.Entries) do
  local s,t=after[index],c.Tokens[index]
  local valid=same(a,s)
  local match=not c.Initialization and t and t.Round==round and same(t.Actor,a)
   and valid and s.Recovery>0
  local result=not valid and "identity-changed" or s.Recovery==0 and "unchanged"
   or match and "matched" or c.Initialization and "first-or-round-init" or "unrelated"
  if s and not valid then s=nil end
  local repeated=result=="unchanged" and not t and same(unchanged[index],a)
   and unchanged[index].AI==a.AI and unchanged[index].Marker==a.Marker
  unchanged[index]=result=="unchanged" and a or nil
  if not repeated then
   log("refill round=%d phase=2 %s result=%s action=%s class=%s rec=0>%s template=%s slow=%d empower=%s ai=%d state=%s anim=%d marker=%d",
    round,key(a),result,match and tostring(t.Id) or "-",match and t.Kind or "-",
    s and tostring(s.Recovery) or "-",tostring(a.Template or "-"),a.Slow,
    tostring(Game.Time<a.Empower),a.AI,states[a.AI] or "-",a.Anim,a.Marker)
  end
  if match and enabled and opts.Calculate and basic[t.Kind] then
   c.Tokens[index]=nil
   adjustRecovery(round,a,s,t)
  end
 end
 for index,t in pairs(c.Tokens) do
  if t and (c.Initialization or not same(t.Actor,c.Entries[index])
   or not same(t.Actor,after[index]) or after[index].Recovery<=0) then
   log("action-unmatched action=%d round=%d %s class=%s",t.Id,round,key(t.Actor),t.Kind)
  end
 end
end

local function guarded(fn,...)
 if not enabled then return end
 local ok,err=pcall(fn,...)
 if not ok then
  if opts.Calculate then productionFailed=true end
  stop()
  MF.LogWarning("SummonActionTrace stopped: %s",tostring(err))
 end
end

local function checkSite(site)
 local addr,target,start,signature=unpack(site)
 local err=checkBytes(start,signature)
 if err then return err end
 local actual=addr+5+mem.i4[addr+1]
 if actual~=target then return ("0x%X CALL target expected 0x%X actual 0x%X"):format(addr,target,actual) end
 for i=addr-4,addr+4 do
  if mem.hooks[i] or (mem.MovedCode and mem.MovedCode[i]) then
   return ("0x%X CALL overlaps occupied hook or relocation at 0x%X"):format(addr,i)
  end
 end
end

local function verifyCallees(selected)
 if selected.action then
  local err=checkBytes(0x406D61,"55 8B EC 83 EC 4C 8B 45 08")
   or checkBytes(0x406F24,"5F 5E 5B C9 C2 04 00")
  if err then return err end
 end
 if not selected.refill then return end
 local err=checkBytes(0x406C4E,"53 33 DB 39 59 0C 56")
  or checkBytes(0x406CBB,"89 06 43 83 C6 10 3B 59 0C 7C 94 5E 5B C3")
  or checkBytes(0x406C9C,"8B 92")
  or checkBytes(0x406CA2,"89 16 83 B8 50 01 00 00 00")
  or checkBytes(0x406BD3,"8D 04 40 C1 E0 05 8B 80")
  or checkBytes(0x406BDF,"C1 E7 04 8B CE 89 44 37 24")
 if err then return err end
 local row=Game.MonstersTxt[0]
 local base=row and row["?ptr"]
 for _,addr in ipairs({0x406C9E,0x406BDB}) do
  local actual=mem.u4[addr]
  if not base or actual~=base+0x58 then
   return ("0x%X template operand expected %s actual 0x%X liveBase=%s"):format(
    addr,base and ("0x%X"):format(base+0x58) or "unavailable",actual,
    base and ("0x%X"):format(base) or "unavailable")
  end
 end
end

local function installPair(site,before,after)
 local addr,target,_,_,stackBytes=unpack(site)
 local saved,reported,reportedWrite
 local trampoline=mem.autohook2(addr,function(d,ret)
  guarded(function()
   local s=saved
   saved=nil
   assert(s and ret==addr+5 and d.esp==s.esp+stackBytes and d.edi==s.edi
    and d.esi==s.esi and d.ebp==s.ebp and d.ebx==s.ebx,"native return context changed")
   if context() and not reported then
    reported=true
    log("return-check site=%X continuation=%X stackDelta=%d eax=%X ecx=%X edx=%X flagsBefore=%X flagsAfter=%X",
     addr,ret,d.esp-s.esp,d.eax or 0,d.ecx,d.edx or 0,s.flags,d.eflags or 0)
   end
   local n,eax,ecx,edx,flags=writes,d.eax,d.ecx,d.edx,d.eflags
   after()
   if writes~=n then
    assert(d.eax==eax and d.ecx==ecx and d.edx==edx and d.eflags==flags
     and d.esp==s.esp+stackBytes and d.edi==s.edi and d.esi==s.esi
     and d.ebp==s.ebp and d.ebx==s.ebx,"recovery callback changed native context")
    if not reportedWrite then
     reportedWrite=true
     log("recovery preserved native return site=%X continuation=%X stackDelta=%d flags=%X",
      addr,ret,d.esp-s.esp,flags or 0)
    end
   end
  end)
 end,5)
 assert(mem.u1[trampoline]==0xE8 and trampoline+5+mem.i4[trampoline+1]==target
  and mem.u1[addr]==0xE9 and addr+5+mem.i4[addr+1]==trampoline,"relocated CALL mismatch")
 mem.autohook(addr,function(d,nextAddr)
  guarded(function()
   assert(nextAddr==trampoline and not saved,"unexpected or nested native entry")
   saved={esp=d.esp,edi=d.edi,esi=d.esi,ebp=d.ebp,ebx=d.ebx,flags=d.eflags or 0}
   before(d)
  end)
  if not enabled then saved=nil end
 end,5)
end

local function probeSelection(requested)
 if type(requested)~="table" or #requested==0 then return nil,"select at least one named probe" end
 local selected={}
 for _,name in ipairs(requested) do
  if name~="refill" and name~="action" and name~="melee" and name~="bolt" and name~="spell" then
   return nil,"unknown probe "..tostring(name)
  end
  selected[name]=true
 end
 local ordered={}
 for _,name in ipairs({"refill","action","melee","bolt","spell"}) do
  if selected[name] then ordered[#ordered+1]=name end
 end
 return selected,table.concat(ordered,",")
end

local function preflight(selected)
 if Game.Version~=8 or not mem.autohook or not mem.autohook2 or not mem.hooks
  or type(MF.GetSummonRangedSource)~="function" then return false,"unsupported runtime" end
 local err=verifyCallees(selected)
 if not err then
  for _,site in ipairs(paired) do
   if selected[site[6]] then err=checkSite(site); if err then break end end
  end
 end
 if not err then
  for _,site in ipairs(dispatch) do
   if selected[site[5]] then err=checkSite(site); if err then break end end
  end
 end
 if err then return false,err end
 return true
end

function Trace.Preflight(requested)
 local selected,why=probeSelection(requested)
 if not selected then return false,why end
 return preflight(selected)
end

local function start(watch,limit,requested,calculate)
 if enabled then return false,"already running" end
 local selected,label=probeSelection(requested)
 if not selected then return false,label end
 if installed and installed~=label then return false,"restart before changing the native probe selection" end
 local selection={}
 for _,index in ipairs(watch or {}) do
  if type(index)~="number" or index<0 or index%1~=0 then return false,"invalid watch index" end
  selection[index]=true
 end
 if not calculate then limit=limit or 500 end
 if limit~=nil and (type(limit)~="number" or limit<1 or limit>3000 or limit%1~=0) then
  return false,"invalid row limit"
 end
 if not installed then
  if attempted then return false,"restart after failed probe installation" end
  local valid,why=preflight(selected)
  if not valid then return false,why end
  attempted=true
  local ok,err=pcall(function()
   if selected.refill then installPair(paired[1],refillBefore,refillAfter) end
   if selected.action then installPair(paired[2],actionBefore,actionAfter) end
   for _,site in ipairs(dispatch) do
    local addr,target,kind=site[1],site[2],site[5]
    if selected[kind] then
     -- The MMExtension CALL fast path returns nil and passes the original
     -- callee to the callback. Its wrapper pushes the original continuation.
     mem.autohook(addr,function(d,nextAddr)
      guarded(function()
       assert(nextAddr==target,"dispatch CALL target changed")
       observeDispatch(kind,d)
      end)
     end,5)
    end
   end
  end)
  if not ok then
   return false,"installation incomplete; restart required: "..tostring(err)
  end
  installed=label
 end
 opts={Watch=selection,Limit=limit,Probes=selected,Calculate=calculate}
 rows=0
 reset()
 enabled=true
 return true,label
end

stop=function()
 enabled=false
 reset()
end

function Trace.Start(watch,limit,requested)
 return start(watch,limit,requested)
end

function Trace.StartRecovery(calculate,limit,watch)
 if type(calculate)~="function" then return false,"invalid recovery calculator" end
 if productionDisabled then return false,"explicitly disabled" end
 return start(watch,limit,{"refill","action","melee","bolt","spell"},calculate)
end

function Trace.Stop()
 if enabled and not opts.Calculate then stop(); return true end
end

function Trace.StopRecovery()
 if enabled and opts.Calculate then stop(); return true end
end

function Trace.DisableProduction()
 productionDisabled=true
 if enabled and opts.Calculate then stop() end
 return true,"explicitly disabled"
end
function Trace.EnableProduction()
 productionDisabled=false
 productionFailed=false
 productionReported=false
 return Trace.InitializeProduction()
end
function Trace.InitializeProduction()
 if productionDisabled then return false,"explicitly disabled" end
 if productionFailed then return false,"initialization previously failed; explicit enable required to retry" end
 if enabled and opts.Calculate then return true,"already active" end
 local recovery=MF.SummonTurnRecovery
 local ok,why
 if not recovery or type(recovery.Calculate)~="function" then
  why="recovery calculator unavailable"
 else
  local safe
  safe,ok,why=pcall(Trace.StartRecovery,recovery.Calculate)
  if not safe then why,ok=ok,false end
 end
 if not ok and not productionReported then
  productionFailed=true
  productionReported=true
  MF.LogWarning("Summoner turn-based recovery unavailable: %s",tostring(why))
 end
 return ok,why
end
function Trace.TraceProduction(limit)
 if not enabled or not opts.Calculate then return false,"recovery modifier unavailable" end
 if type(limit)~="number" or limit%1~=0 or limit<1 or limit>3000 then
  return false,"invalid row limit"
 end
 rows,opts.Limit=0,limit
 return true
end
function MF.IsSummonTurnRecoveryAvailable()
 return enabled and opts and opts.Calculate~=nil and not productionDisabled
end

-- A consumed servant's native slot may still be present in initiative.
function Trace.RetireServant(index,record)
 local function discard(list)
  local token=list and list[index]
  if token and token.Actor.Record==record then list[index]=nil end
 end
 discard(tokens)
 if refill then discard(refill.Tokens) end
 if active and active.Actor.Index==index and active.Actor.Record==record then active=nil end
 local old=previous[index]
 if old and old.Record==record then previous[index]=nil end
 old=unchanged[index]
 if old and old.Record==record then unchanged[index]=nil end
 local sample=countdowns[index]
 if sample and sample.Actor.Record==record then countdowns[index]=nil end
end

function events.TurnBasedStarted() modeGen=modeGen+1; reset() end
function events.TurnBasedStopped() modeGen=modeGen+1; reset() end
function events.BeforeLoadMap() mapGen=mapGen+1; reset() end
function events.LeaveMap() mapGen=mapGen+1; reset() end
function events.AfterLoadMap() if not enabled then Trace.InitializeProduction() end end
function events.LeaveGame() stop() end

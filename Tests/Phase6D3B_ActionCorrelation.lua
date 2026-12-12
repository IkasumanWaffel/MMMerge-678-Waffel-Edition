local STATE,QUEUE=0x509C98,0x509CB8
local ACTION,REFILL=0x406D51,0x4066C1
local MELEE,BOLT,SPELL=0x406F0F,0x406EC4,0x406E87
local reports,warnings,raw,code,relative={},{},{},{},{}
local before,after={},{}
local MF={
 LogInfo=function(fmt,...) reports[#reports+1]=fmt:format(...) end,
 LogWarning=function(fmt,...) warnings[#warnings+1]=fmt:format(...) end,
}
Merge={Functions=MF}
events={}
const={MonsterBuff={Slow=7}}
Game={Version=8,TurnBased=true,Time=50,
 MonstersTxt={[0]={["?ptr"]=0x12000000},[84]={AttackRecovery=70},[566]={AttackRecovery=70}}}
Map={Name="mock.blv",Monsters={count=4}}

local records={}
local function actor(i,id,school,tier)
 local m={Id=id,["?ptr"]=0x900+i,Summoner=i*8+4,StartX=1,StartY=2,StartZ=3,
  AIState=0,CurrentActionStep=1,CurrentActionLength=64,SpellBuffs={[7]={ExpireTime=0}}}
 Map.Monsters[i]=m
 records[i]={School=school,Stats={SummonTier=tier}}
 return m
end
local air=actor(1,84,"Air",4)
local dark=actor(2,566,"Dark",5)
local retired={}
function MF.GetSummonRangedSource(i)
 if not retired[i] and records[i] then return Map.Monsters[i],records[i] end
 return nil,records[i]
end

local function put(addr,hex)
 for h in hex:gmatch("%x%x") do code[addr]=tonumber(h,16); addr=addr+1 end
end
put(0x406D4E,"57 8B CE E8 0B 00 00 00 47 3B 7E 0C 7C F2")
put(0x4066BF,"8B CE E8 88 05 00 00 EB 4D 3B C1")
put(0x406F0A,"B9 68 15 52 00 E8 0C B8 FF FF 8B 55 08")
put(0x406EC2,"8B CB E8 4A DC FF FF EB 49")
put(0x406E85,"8B CB E8 DB DE FF FF E9 83 00 00 00")
put(0x406D61,"55 8B EC 83 EC 4C 8B 45 08")
put(0x406F24,"5F 5E 5B C9 C2 04 00")
put(0x406C4E,"53 33 DB 39 59 0C 56")
put(0x406CBB,"89 06 43 83 C6 10 3B 59 0C 7C 94 5E 5B C3")
put(0x406C9C,"8B 92 88 95 5E 00 89 16 83 B8 50 01 00 00 00")
put(0x406BD3,"8D 04 40 C1 E0 05 8B 80")
put(0x406BDF,"C1 E7 04 8B CE 89 44 37 24")
local targets={[ACTION]=0x406D61,[REFILL]=0x406C4E,[MELEE]=0x402720,[BOLT]=0x404B13,[SPELL]=0x404D67}
for addr,target in pairs(targets) do relative[addr+1]=target-addr-5 end
local function readonly(read)
 return setmetatable({},{
  __index=function(_,p) return read(p) end,
  __newindex=function() error("memory write attempted") end,
 })
end
local failAt
mem={hooks={},MovedCode={},
 string=function(p,n)
  local out={}
  for i=p,p+n-1 do out[#out+1]=string.char(code[i] or 0) end
  return table.concat(out)
 end,
 u1=readonly(function(p) return code[p] end),
 i4=readonly(function(p) return relative[p] or raw[p] end),
 u4=readonly(function(p) return raw[p] end),
 autohook2=function(p,fn,size)
  assert(size==5 and (p==ACTION or p==REFILL))
  if failAt==p then error("simulated installation failure") end
  local relocated=p+0x100000
  after[p]=fn
  code[p],code[relocated]=0xE9,0xE8
  relative[p+1]=relocated-p-5
  relative[relocated+1]=targets[p]-relocated-5
  return relocated
 end,
 autohook=function(p,fn,size)
  assert(size==5 and targets[p])
  before[p]=fn
  if p~=ACTION and p~=REFILL then return end
  return targets[p]
 end}
local path=(...=="production fixture" and "General" or "Phase 6D3/Scripts/General").."/MMMWE_SummoningActionTrace.lua"
assert(loadfile(path))()
local trace=MF.SummonActionTrace
local function setQueue(a,b,ar,br)
 for i,v in ipairs({{a,ar},{b,br}}) do
  local p=QUEUE+16*(i-1)
  raw[p],raw[p+4],raw[p+8],raw[p+12]=v[1]*8+3,v[2],64,1
 end
end
local function pair(p,index,callee)
 local d={ecx=STATE,edi=index,esp=0x100,esi=STATE,ebp=0x400,ebx=33,eflags=0x200202}
 raw[d.esp]=index
 assert(before[p](d,p+0x100000)==nil)
 callee()
 if p==ACTION then d.esp=d.esp+4 end
 d.eax,d.edx,d.eflags=17,29,0x200246
 assert(after[p](d,p+5)==nil)
 assert(d.eax==17 and d.edx==29 and d.ecx==STATE and d.eflags==0x200246)
end
local function action(index,m,state,site,selector,duplicate)
 m.AIState=state
 pair(ACTION,index,function()
  if site then
   raw[0x104]=selector
   local d={ebx=raw[QUEUE+16*index]/8-3/8,esp=0x100}
   before[site](d,targets[site])
   assert(raw[0x104]==selector and d.esp==0x100)
   if duplicate then before[site](d,targets[site]) end
  end
  m.AIState=0
 end)
end
local function found(literal)
 for _,row in ipairs(reports) do if row:find(literal,1,true) then return true end end
end
raw[STATE],raw[STATE+4],raw[STATE+12]=1,2,2
if ...=="fixture" or ...=="production fixture" then
 raw[0x406C9E],raw[0x406BDB]=0x12000058,0x12000058
 return {
  State=STATE, Queue=QUEUE, Melee=MELEE, Bolt=BOLT, Spell=SPELL, Refill=REFILL,
  Air=air, Dark=dark, Raw=raw, Code=code, Records=records, Retired=retired,
  Actor=actor, SetQueue=setQueue, Pair=pair, Action=action, Found=found,
  Before=before, After=after, Relative=relative,
 }
end
raw[0x406C9E]=0x12000059
raw[0x406BDB]=0x12000058
local all={"refill","action","melee","bolt","spell"}
setQueue(1,2,0,0)
assert(next(before)==nil and not trace.Start())
local ok,why=trace.Preflight({"refill"})
assert(not ok and why:find("0x406C9E template operand expected 0x12000058 actual 0x12000059 liveBase=0x12000000",1,true))
raw[0x406C9E]=0x12000058
raw[0x406BDB]=0x12000059
ok,why=trace.Preflight({"refill"})
assert(not ok and why:find("0x406BDB",1,true))
raw[0x406BDB]=0x12000058
assert(trace.Preflight({"refill"}) and next(before)==nil)
mem.hooks[REFILL]=true
assert(not trace.Start(nil,nil,all) and next(before)==nil)
mem.hooks[REFILL]=nil
code[MELEE]=0x90
local ok,why=trace.Start(nil,nil,all)
assert(not ok and why:find("0x406F0A expected",1,true) and next(before)==nil)
assert(trace.Preflight({"refill"}))
code[MELEE]=0xE8
assert(trace.Start(nil,nil,{"refill"}))
assert(before[REFILL] and after[REFILL] and not before[ACTION] and not before[MELEE])
pair(REFILL,0,function() setQueue(1,2,70,70) end)
assert(found("result=first-or-round-init") and found("stackDelta=0"))
trace.Stop()
assert(not trace.Start(nil,nil,all))

local function restart()
 before,after={},{}
 for addr,target in pairs(targets) do
  code[addr]=0xE8
  relative[addr+1]=target-addr-5
 end
 assert(loadfile(path))()
 trace=MF.SummonActionTrace
end
restart()
failAt=ACTION
assert(not trace.Start(nil,nil,all) and before[REFILL] and before[MELEE]==nil)
reports={}
pair(REFILL,0,function() end)
assert(#reports==0 and not trace.Start(nil,nil,{"refill"}))
failAt=nil
restart()
setQueue(1,2,0,0)
assert(trace.Start(nil,nil,{"bolt"}))
raw[0x104]=1
before[BOLT]({ebx=2,esp=0x100},targets[BOLT])
assert(found("dispatch-only") and found("route=bolt selector=1") and not before[ACTION])
trace.Stop()
restart()
assert(trace.Start(nil,nil,all))
pair(REFILL,0,function() setQueue(1,2,70,70) end)

reports={}
setQueue(1,2,0,0)
action(0,air,2,MELEE)
action(1,dark,12,BOLT,1)
setQueue(2,1,0,0)
records[1].Empower={Until=65}
air.SpellBuffs[7].ExpireTime=90
pair(REFILL,0,function() setQueue(2,1,70,140) end)
assert(found("result=matched action=1 class=melee rec=0>140 template=70 slow=90 empower=true"))
assert(found("result=matched action=2 class=secondary rec=0>70"))
assert(found("site=406D51 continuation=406D56 stackDelta=4"))
pair(REFILL,0,function() end)
assert(not found("action-unmatched"))

setQueue(1,2,0,0)
action(0,air,3,BOLT,0) -- Dispatch is independent of physical contact or HP loss.
action(1,dark,13,SPELL,2)
records[1].Empower.Until=75
pair(REFILL,0,function() setQueue(1,2,70,70) end)
assert(found("class=primary rec=0>70") and found("class=spell1 rec=0>70"))
setQueue(1,2,0,0)
action(0,air,18,SPELL,3)
action(1,dark,2,nil) -- animation canceled before native enqueue
Game.Time=80
pair(REFILL,0,function() setQueue(1,2,70,70) end)
assert(found("class=melee selector=- outcome=no-dispatch"))
assert(found("class=spell2 rec=0>70 template=70 slow=90 empower=false"))
assert(found("result=unrelated action=-"))

reports={}
setQueue(1,2,0,0)
action(0,air,2,MELEE,nil,true)
action(1,dark,2,MELEE)
retired[2]=true
pair(REFILL,0,function() setQueue(1,2,0,0) end)
assert(found("outcome=ambiguous") and found("result=unchanged") and found("action-unmatched"))
assert(not found("result=matched"))
pair(REFILL,0,function() setQueue(1,2,70,70) end)
assert(found("result=unrelated action=-") and not found("result=matched"))
retired[2]=false
reports={}
action(1,dark,12,BOLT,1)
dark=actor(2,566,"Dark",5) -- same physical address and model, different saved instance
pair(REFILL,0,function() setQueue(1,2,70,70) end)
assert(not found("result=matched") and found("action-unmatched"))

for _,reset in ipairs({events.BeforeLoadMap,events.TurnBasedStopped,events.TurnBasedStarted}) do
 reports={}
 setQueue(1,2,0,0)
 action(0,air,2,MELEE)
 reset()
 pair(REFILL,0,function() setQueue(1,2,70,70) end)
 assert(not found("result=matched") and found("result=first-or-round-init"))
end
trace.Stop()
reports={}
pair(REFILL,0,function() end)
assert(#reports==0)
print("Phase 6D.3B action-to-refill observations passed")

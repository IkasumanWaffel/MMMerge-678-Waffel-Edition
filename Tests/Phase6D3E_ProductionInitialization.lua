local ACTION,REFILL=0x406D51,0x4066C1
local MELEE,BOLT,SPELL=0x406F0F,0x406EC4,0x406E87

local function makeRuntime(options)
 options=options or {}
 local code,relative,raw,installed,logs={}, {}, {}, {}, {}
 raw[0x406C9E],raw[0x406BDB]=0x12000058,0x12000058
 local targets={[ACTION]=0x406D61,[REFILL]=0x406C4E,[MELEE]=0x402720,
  [BOLT]=0x404B13,[SPELL]=0x404D67}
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
 for addr,target in pairs(targets) do relative[addr+1]=target-addr-5 end
 local function view(read)
  return setmetatable({}, {__index=function(_,p) return read(p) end,
   __newindex=function() error("read-only mock view") end})
 end
 local function install(addr,fn,size,paired)
  assert(size==5)
  installed[#installed+1]=addr
  if options.FailAt==addr then error("simulated hook install failure") end
  if paired then
   local relocated=addr+0x100000
   code[addr],code[relocated]=0xE9,0xE8
   relative[addr+1]=relocated-addr-5
   relative[relocated+1]=targets[addr]-relocated-5
   return relocated
  end
  return targets[addr]
 end
 Game={Version=options.Version or 8,TurnBased=true,LoadingScreen=false,Time=0,
  MonstersTxt={[0]={ ["?ptr"]=0x12000000 }}}
 Map={Name="test.blv",Monsters={count=0}}
 Merge={Functions={LogInfo=function() error("production emitted diagnostic info") end,
  LogWarning=function(fmt,...) logs[#logs+1]=fmt:format(...) end,
  GetSummonRangedSource=function() return nil end}}
 events={}
 mem={hooks={},MovedCode={},string=function(addr,n)
   local out={}
   for i=addr,addr+n-1 do out[#out+1]=string.char(code[i] or 0) end
   return table.concat(out)
  end,
  u1=view(function(p) return code[p] end),
  i4=view(function(p) return relative[p] or raw[p] end),
  u4=view(function(p) return raw[p] end),
  autohook2=function(addr,fn,size) return install(addr,fn,size,true) end,
  autohook=function(addr,fn,size) return install(addr,fn,size,false) end}
 if options.ForeignAt then mem.hooks[options.ForeignAt]=true end
 for addr,value in pairs(options.BadBytes or {}) do code[addr]=value end
 assert(loadfile("General/MMMWE_SummoningActionTrace.lua"))()
 assert(loadfile("General/MMMWE_SummoningTurnRecovery.lua"))()
 return Merge.Functions.SummonActionTrace,Merge.Functions.SummonTurnRecovery,events,installed,logs
end

local trace,recovery,events,installed,logs=makeRuntime()
events.AfterLoadMap()
assert(Merge.Functions.IsSummonTurnRecoveryAvailable())
assert(#installed==7,"production should install two paired hooks and three dispatch hooks once")
events.AfterLoadMap()
assert(#installed==7,"repeated initialization must reuse owned hooks")
events.BeforeLoadMap(); events.AfterLoadMap()
events.TurnBasedStopped(); events.TurnBasedStarted(); events.AfterLoadMap()
assert(#installed==7 and Merge.Functions.IsSummonTurnRecoveryAvailable(),"map and mode transitions preserve active owner")
assert(recovery.Disable())
assert(not Merge.Functions.IsSummonTurnRecoveryAvailable())
events.BeforeLoadMap(); events.AfterLoadMap()
events.TurnBasedStopped(); events.TurnBasedStarted(); events.AfterLoadMap()
assert(not Merge.Functions.IsSummonTurnRecoveryAvailable(),"explicit disable must survive transitions")
assert(recovery.Enable())
assert(Merge.Functions.IsSummonTurnRecoveryAvailable() and #installed==7,"enable must resume owned hooks")
events.LeaveGame(); events.AfterLoadMap()
assert(Merge.Functions.IsSummonTurnRecoveryAvailable() and #installed==7,"leave/reload lifecycle reuses the process owner")
assert(#logs==0,"successful initialization should remain quiet")
local value,factor=recovery.Calculate(140,"Air",5,true)
assert(value==78 and factor==0.56,"production calculator retains accepted combined rounding")

local _,_,badEvents,badHooks,badLogs=makeRuntime({Version=7})
badEvents.AfterLoadMap()
assert(#badHooks==0 and #badLogs==1,"unsupported runtime fails closed and reports once")
badEvents.BeforeLoadMap(); badEvents.AfterLoadMap()
assert(#badHooks==0 and #badLogs==1,"failed startup does not retry or flood on map transition")

local _,_,foreignEvents,foreignHooks,foreignLogs=makeRuntime({ForeignAt=REFILL})
foreignEvents.AfterLoadMap()
assert(#foreignHooks==0 and #foreignLogs==1,"foreign hook ownership fails closed")
foreignEvents.BeforeLoadMap(); foreignEvents.AfterLoadMap()
assert(#foreignHooks==0 and #foreignLogs==1,"foreign ownership refusal is latched")

local _,_,signatureEvents,signatureHooks,signatureLogs=makeRuntime({BadBytes={[0x406D4E]=0x90}})
signatureEvents.AfterLoadMap()
assert(#signatureHooks==0 and #signatureLogs==1,"signature mismatch fails closed")

local _,_,partialEvents,partialHooks,partialLogs=makeRuntime({FailAt=ACTION})
partialEvents.AfterLoadMap()
assert(#partialHooks>0 and #partialLogs==1,"partial install is reported and left inactive")
partialEvents.BeforeLoadMap(); partialEvents.AfterLoadMap()
assert(#partialLogs==1,"partial installation is not repeatedly attempted")

print("Phase 6D.3E production startup, ownership, transitions, disable and fail-closed mocks passed")

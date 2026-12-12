-- Standalone Lua 5.1. Native instructions are checked separately against MM8.exe.
if AppPath then return end

local MF={}
Merge={Functions=MF}
local firstPartyHandler
events={AddFirst=function(name,handler)
	assert(name=="PlayerAttacked")
	firstPartyHandler=handler
end}
const={AIState={Dying=4,Dead=5,Removed=11},ObjectRefKind={Monster=3,Party=4},MonsterImmune=65000}
Game={ObjListBin=function(_,i)
	if i==nil then return 0,{Id=535} end
	if i==0 then return 1,{Id=540} end
end}
local hooks, invalid, invalidSecondary={}, false, false
local signatures={
	[0x404CC3]={0xE8,0x94,0x93,0x02,0},
	[0x438471]={0x51,0x53,0x55,0x56,0x8B,0xF1},
	[0x40389B]={0x89,0x8B,0x84,0,0,0},
	[0x403A6C]={0x89,0x83,0x84,0,0,0},
	[0x4021A4]={0xE8,0x6A,0x29,0,0},
	[0x406EC4]={0xE8,0x4A,0xDC,0xFF,0xFF},
}
mem={u4={},u2={},u1={},i4={},string=function(addr,n,binary)
	assert(binary and #signatures[addr]==n)
	return (invalid or (invalidSecondary and addr==0x403A6C)) and "" or string.char(unpack(signatures[addr]))
end,hookcall=function(addr,cc,n,handler)
	assert(addr==0x404CC3 and cc==2 and n==3)
	hooks.launch=handler
end,hookfunction=function(addr,cc,n,handler)
	assert(addr==0x438471 and cc==2 and n==0)
	hooks.impact=handler
end,autohook=function(addr,handler)
	assert(addr==0x40389B or addr==0x403A6C)
	hooks[addr==0x40389B and "recovery" or "recovery2"]=handler
end}
Map={Monsters={count=4},Objects={count=0}}
local record,source={Id=289},{Id=289}
local function foe(ally,hostile)
	return {Id=111, HP=100, AIState=1, Ally=ally, Hostile=hostile, NameId=0,
		Group=0, StartX=0, StartY=10, StartZ=0, IsAgainst=function() return 0 end}
end
Map.Monsters[1],Map.Monsters[2],Map.Monsters[3]=foe(0,true),foe(9999,true),foe(0,false)
MF.GetSummonRangedSource=function(index)
	if index==0 then return source,record end
end
MF.ScaleSummonRangedRecovery=function(index,ptr,raw)
	assert(index==0 and ptr==100 and raw==100)
	return 80
end
assert(loadfile("General/MMMWE_SummoningRanged.lua"))()
assert(MF.SummonPrimaryMissile(289)==0)
events.GameInitialized2()
assert(MF.SummonPrimaryMissile(289)==11 and MF.SummonPrimaryMissile(566)==0)
for i=241,243 do assert(MF.SummonPrimaryMissile(i)==10) end

local frame,parent,ptr=1000,2000,3000
mem.u4[frame],mem.u4[ptr+0x58]=parent,3
mem.u1[ptr+0x61],mem.u2[ptr]=0,540
local allocations,damage=0,0
local outcome
local function alloc(p,pitch,a,s,f)
	assert(p==ptr and pitch==23 and a==1 and s==4000 and f==0)
	allocations=allocations+1
	Map.Objects[0]={Owner=mem.u4[p+0x58],Spell=0,SpellSkill=mem.i4[p+0x4C] or 0,
		Type=mem.u2[p],AttackType=mem.u1[p+0x61]}
	Map.Objects.count=1
	return 0
end
local function hit(slot,target)
	assert(slot==0)
	damage=damage+1
	if MF.ObserveSummonProjectileRoll and outcome then
		MF.ObserveSummonProjectileRoll(record,outcome~="miss")
	end
	if target==11 and (not outcome or outcome=="damage") then Map.Monsters[1].HP=Map.Monsters[1].HP-20 end
end
local function launch(site,target)
	mem.u4[frame+4]=site
	mem.u4[parent-4],mem.u4[parent+8]=0,0
	mem.u4[site==0x4021A9 and parent-4 or parent+8]=target
	mem.i4[ptr+0x4C]=0 -- native launcher resets the field for each new object
	local direction=0x4400
	mem.u4[direction+0x20]=target
	if record and record.Id==566 then
		-- The secondary launcher must use its aim record even if the
		-- surrounding frame has a different packed ref.
		mem.u4[parent-4],mem.u4[parent+8]=4,4
	end
	return hooks.launch({ebp=frame,edi=direction},alloc,ptr,23,1,4000,0)
end
local function impact(target)
	hooks.impact({},hit,0,target)
end

for _,site in ipairs{0x4021A9,0x406EC9} do
	assert(launch(site,4)==-1 and launch(site,19)==-1 and launch(site,27)==-1)
	assert(launch(site,11)==0)
	impact(11)
	impact(11)
	assert(launch(site,11)==0)
	impact(4) -- party intercepts shot
	assert(launch(site,11)==0)
	impact(19) -- allied servant intercepts shot
	assert(launch(site,11)==0)
	impact(6) -- wall
end
assert(allocations==8 and damage==2 and Map.Monsters[1].HP==60)
assert(launch(0x111111,11)==-1)

assert(launch(0x4021A9,11)==0)
events.MonsterKilled(Map.Monsters[1],1)
Map.Monsters[1]=foe(0,true) -- same fingerprint, new occupant
impact(11)
assert(launch(0x4021A9,11)==0)
record={Id=289} -- owner replaced its servant while the bolt was flying
impact(11)
assert(launch(0x4021A9,11)==0)
events.BeforeLoadMap()
impact(11) -- a marker restored without its launch record does no damage
assert(damage==2)

record={Id=243}
mem.u2[ptr]=535
assert(launch(0x406EC9,11)==0)
impact(11)
assert(damage==3)
source=nil
assert(launch(0x406EC9,11)==-1)
record=nil
assert(launch(0x406EC9,4)==0)
impact(4) -- unrelated native missile keeps its ordinary dispatch
assert(damage==4)

mem.u4[frame-8]=0
local cpu={ebp=frame,ebx=100,ecx=100}
hooks.recovery(cpu)
assert(cpu.ecx==80)

-- Use the installed spread calculation with deterministic RNG and a native
-- launch frame. Confirm the same four draws and the boulder/hostile baseline.
local file=assert(io.open("General/MMMWE_Main.lua","rb"))
local main=file:read("*a")
file:close()
local first=assert(main:find("local ArrowProjectiles",1,true))
local last=assert(main:find("function Speedometer()",first,true))
local draws=0
local fakeMath=setmetatable({random=function(a,b) draws=draws+1; return b end},{__index=math})
local state={StoreC={[8]=0,[9]=0}}
local env=setmetatable({MF=MF,math=fakeMath,vars=state},{__index=_G})
local spread=setfenv(assert(loadstring(main:sub(first,last-1).."return modifyProjectile")),env)()
local function aim(projectile, owner, launchHook, idRegister)
	local direction=0x4400
	mem.u2[ptr],mem.u4[ptr+0x58]=projectile,owner
	mem.i4[ptr+0x48],mem.i4[direction+0x18]=0,100
	local d={ebp=ptr+0x74,edi=direction,ecx=idRegister or 0x6A0000,eax=4000,edx=200}
	draws=0
	spread(d,true,launchHook)
	assert(draws==4)
	return mem.i4[direction+0x18]-100,d.edx-200,d.eax
end
source,record={}, {Id=289,School="Dark"}
local yaw,pitch,speed=aim(540,3,true)
assert(yaw==4 and pitch==8 and speed>4000)
local dy,dp,ds=aim(540,11,true)
assert(dy==8 and dp==16 and ds==speed,"ordinary Dark projectile changed")
dy,dp,ds=aim(565,11,true,565)
assert(dy==24 and dp==16 and ds==speed,"boulder correction changed")
dy,dp=aim(540,3,false)
assert(dy==8 and dp==16,"another launch hook changed")
state.StoreC[8],state.StoreC[9]=200,300
dy,dp,ds=aim(540,3,true)
assert(dy==4 and dp==8 and ds==speed)
MF.SetSummonProjectilePrecision(false)
dy,dp,ds=aim(540,3,true)
assert(dy==96 and dp==128 and ds==speed)
dy,dp=aim(535,3,true)
assert(dy==96 and dp==128)
MF.SetSummonProjectilePrecision(true)
record={Id=243,School="Light"}
dy,dp=aim(535,3,true)
assert(dy==4 and dp==8)
dy,dp=aim(540,3,true)
assert(dy==96 and dp==128,"model/type mismatch narrowed")
MF.SetSummonProjectileDiagnostics(true)
aim(535,3,true)
assert(launch(0x4021A9,11)==0)
outcome="miss"
impact(11)
assert(launch(0x4021A9,11)==0)
outcome="immune"
Map.Monsters[1].LightResistance=65000
impact(11)
assert(launch(0x4021A9,11)==0)
outcome="damage"
Map.Monsters[1].LightResistance=0
impact(11)
assert(launch(0x4021A9,11)==0)
impact(4)
assert(launch(0x4021A9,11)==0)
Map.Objects[0].TypeIndex=0
events.Tick()
assert(launch(0x4021A9,11)==0)
events.BeforeLoadMap()
local diag=MF.GetSummonProjectileDiagnostics()
assert(diag.Launched==6 and diag.ValidContacts==3 and diag.HitRollFailures==1 and diag.ImmuneOrNoDamage==1)
assert(diag.ImmuneHits==1 and diag.DamagingHits==1 and diag.RejectedImpacts==1 and diag.NoContact==1)
assert(diag.DiscardedOnTransition==1 and diag.UnclassifiedContacts==0)
assert(diag.LastYaw==4 and diag.LastPitch==8 and diag.MaxAbsYaw==4 and diag.MaxAbsPitch==8 and diag.LastObject==535)
MF.SetSummonProjectilePrecision(false)
MF.SetSummonProjectileDiagnostics(true)
aim(535,3,true)
assert(launch(0x406EC9,11)==0)
local baseline=MF.GetSummonProjectileDiagnostics()
assert(baseline.Launched==1 and baseline.LastPrecision==false and baseline.LastYaw==96 and baseline.LastPitch==128)
-- The native player-damage route may arrive without calling direct impact.
local function hitParty(object)
	local t={Handled=false}
	firstPartyHandler(t,{Object=object,ObjectIndex=0})
	return t.Handled
end
local ownBolt=Map.Objects[0]
assert(hitParty(ownBolt))
baseline=MF.GetSummonProjectileDiagnostics()
assert(baseline.PartyInterceptions==1 and baseline.PartyDamageBlocks==1 and baseline.RejectedImpacts==1)
assert(hitParty({Type=535,SpellSkill=0,Owner=11})==false)
assert(hitParty({Type=565,SpellSkill=0,Owner=11})==false)
assert(hitParty(nil)==false)
events.LeaveMap()
assert(hitParty(ownBolt),"a restored marked bolt must remain harmless")
baseline=MF.GetSummonProjectileDiagnostics()
assert(baseline.PartyInterceptions==1 and baseline.PartyDamageBlocks==2 and baseline.DiscardedOnTransition==0)
MF.SetSummonProjectilePrecision(true)
MF.SetSummonProjectileDiagnostics(false)
assert(not MF.GetSummonProjectileDiagnostics().Launched and not MF.ObserveSummonProjectileRoll)

-- A Legendary Doom Knight keeps Attack 1 melee and uses a guarded action 1.
record={Id=566,School="Dark",Stats={Id=566,School="Dark",SummonTier=5}}
const.Damage={Dark=10}
source={Attack1={DamageDiceCount=7,DamageDiceSides=8,DamageAdd=44},Attack2={}}
MF.ConfigureSummonSecondaryAttack(source,record.Stats)
assert(source.Attack2Chance==20 and source.Attack2.Missile==11 and source.Attack2.Type==10)
assert(source.Attack2.DamageDiceCount==7 and source.Attack2.DamageDiceSides==8 and source.Attack2.DamageAdd==44)
source.Attack1.DamageAdd=30
MF.ConfigureSummonSecondaryAttack(source,record.Stats)
assert(source.Attack2.DamageAdd==30)
mem.u2[ptr],mem.u1[ptr+0x61]=540,1
local before=damage
assert(launch(0x4021A9,4)==-1 and launch(0x406EC9,19)==-1)
assert(launch(0x4021A9,11)==0 and hitParty(Map.Objects[0]))
impact(11)
assert(damage==before)
assert(launch(0x406EC9,11)==0)
impact(11)
impact(11)
assert(damage==before+1)
mem.u1[ptr+0x61]=0
assert(launch(0x4021A9,11)==-1)
local trace=MF.GetSummonSecondaryAttackTrace(record)
assert(trace.Attempts==5 and trace.Launched==2 and trace.Rejected==3)
assert(trace.LastRejection=="owner, object or attack slot mismatch")
structs={MapMonster={["?size"]=0x3CC}}
Map.Monsters["?ptr"]=100
MF.ScaleSummonRangedRecovery=function(index, monster, raw, secondary)
	assert(index==0 and monster==100 and raw==100 and secondary)
	return 80
end
local d={ebx=100,eax=100}
hooks.recovery2(d)
assert(d.eax==80)

invalidSecondary=true
hooks={}
assert(loadfile("General/MMMWE_SummoningRanged.lua"))()
events.GameInitialized2()
local profile=MF.GetSummonSecondaryAttack(record.Stats)
assert(hooks.launch and not hooks.recovery2 and profile.Eligible and not profile.RecoveryHook)

invalid=true
hooks={}
assert(loadfile("General/MMMWE_SummoningRanged.lua"))()
events.GameInitialized2()
assert(MF.SummonPrimaryMissile(289)==0 and not next(hooks))
print("Phase 5.4E ranged dispatch, friendly-fire, identity and signature checks passed")
print("Phase 5.4E.3 projectile precision and diagnostic counters passed")

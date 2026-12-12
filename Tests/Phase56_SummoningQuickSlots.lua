-- Standalone Lua 5.1. Mock MMExtension, native cast calls and roster-backed attrs.
if AppPath then return end

local MF, handlers = {}, {}
Merge={Functions=MF,Tables={},Offsets={CanPlayerCastSpell=9876},Log={}}
local function noop() end
MF.LogInit1,MF.LogInit2,MF.LogInfo= noop,noop,noop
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
local schools={"Fire","Air","Water","Earth","Light","Dark"}
local keys={"Fire","Air","Water","Earth","Light","Dark","Recall","Reinforce","Empower","Sacrifice","Dismiss"}
const={Minute=256,Skills={},Damage={Fire=0,Air=1,Water=2,Earth=3,Phys=4,Light=9,Dark=10},
	Screens={Game=0,SpellBook=8},AIState={MeleeAttack=2,Active=1,Stand=0,Pursue=6,Dying=4,Dead=5,Removed=11},
	MonsterBuff={Summoned=2},MonsterImmune=65000,FaceAnimation={SetQuickSpell=12},
	Keys={F5=116,F6=117,F7=118,F8=119}}
for i,school in ipairs(schools) do const.Skills[school]=i end
local attrs={[7]={ExtraQuickSpells={[1]=2,[2]=77}},[19]={}}
local function actor(roster,class)
	local p={["?ptr"]=1000+roster,Class=class,Skills={},Spells={[2]=true,[77]=true},
		Name="Caster",SP=1000,LevelBase=10,RecoveryDelay=0,QuickSpell=8,
		GetIndex=function() return roster end,IsConscious=function() return true end,
		SetRecoveryDelay=function(self,n) self.RecoveryDelay=n end,GetSkill=function(self,id) return self.Skills[id] end,
		ShowFaceAnimation=function(_,animation) assert(animation==12) end}
	for i in ipairs(schools) do p.Skills[i]=415 end
	return setmetatable(p,{__index=function(_,key) if key=="Attrs" then return attrs[roster] end end})
end
local a,b=actor(7,20),actor(19,30)
local roster=setmetatable({[7]=a,[19]=b},{__call=function(_,_,last)
	if last==nil then return 7,a elseif last==7 then return 19,b end
end})
Party={count=2,[0]=a,[1]=b,PlayersIndexes={[0]=7,[1]=19},PlayersArray=roster,X=30,Y=0,Z=0}
MF.GetCurrentPlayer=function() return Game.CurrentPlayer end
MF.SummoningPageEligible=function(p) return p.Class==20 or p.Class==30 or p.Class==31 end
MF.IsCustomClass=function(c) return c==30 or c==31 end
MF.IsLegendary=function(p,skill) return p.Legendary==skill end
MF.Text=function(s) return s=="Recall" and "Localized Recall" or s end
function RGB() return 0 end
function SplitSkill(raw) return raw%100,math.floor(raw/100) end
Map={Name="mock.odm",Monsters={count=0}}
vars={}
local status,sounds,nativeCasts,attacks,nativeChecks=nil,0,{},0,0
local templates=setmetatable({},{__index=function(_,id) return {AIType=1,Name="Creature "..id} end})
Game={Time=100,CurrentScreen=0,CurrentPlayer=0,KeyCodes={},MonstersTxt=templates,
	ClassesExtra={[20]={Kind=5,Step=2},[30]={Kind=1,Step=2},[31]={Kind=1,Step=1}},
	GlobalTxt={[72]="Empty"},SpellsTxt=setmetatable({},{__index=function(_,id)
		assert(type(id)=="number")
		return {Name="Spell "..id}
	end}),
	ShowStatusText=function(s) status=s end,PlaySound=function() sounds=sounds+1 end}
local allocation=0
mem={u4={[0x517B1C]=2},u1={},u2={},autohook=noop,
	string=function(ptr) return ({[100]="stssu",[200]="sbsu07a",[300]="sbsu07b"})[ptr] or "" end,
	fill=noop,StaticAlloc=function() allocation=allocation+1; return 10000+2000*allocation end,
	call=function(addr,_,_,value)
		if addr==0x462D28 then return value end
		assert(addr==9876 and type(value)=="number")
		nativeChecks=nativeChecks+1
		return 1
	end}
mem.u1[a["?ptr"]+0x1c44]=0
local effects,spawned={},0
MF.PlaySummoningEffect=function(key) effects[#effects+1]=key end
function SummonMonster(id,x,y,z)
	local i=Map.Monsters.count
	local m={Id=id,X=x,Y=y,Z=z,["?ptr"]=2000+i,AIState=1,Attack1={},SpellBuffs={[2]={ExpireTime=0}}}
	Map.Monsters[i],Map.Monsters.count=m,i+1
	spawned=spawned+1
	return m,i
end
function CastQuickSpell(slot,id)
	assert(type(id)=="number")
	nativeCasts[#nativeCasts+1]={slot,id}
end
function DoGameAction(action) assert(action==23); attacks=attacks+1 end
MF.IsClassAbility=function(_,id) return id==77 end
local kitReady=true
MF.ClassAbilityUsable=function() return kitReady end
local buttons,art,rails={},{},0
CustomUI={CreateButton=function(t)
	local button={IUpSrc=t.IconUp,IUpPtr=100,Active=true,Wt=37,Ht=46,X=t.X,Y=t.Y,Action=t.Action}
	buttons[#buttons+1]=button
	return button
end,CreateText=function(t)
	return {Text=t.Text,Y=t.Y,X=t.X,Ht=12,Wt=20,UpdateSize=noop}
end,CreateIcon=noop,NewSettingsPage=function() return 123 end,
	LoadIcon=function(name)
		art[#art+1]=name
		return ({stssu=100,sbsu07a=200,sbsu07b=300})[name] or 0
	end,ShowIcon=function() rails=rails+1 end,ShowText=noop}
mem.u2[100+0x18],mem.u2[100+0x1A]=37,46
for _,ptr in ipairs({200,300}) do
	mem.u2[ptr+0x18],mem.u2[ptr+0x1A]=2,2
	mem.u4[ptr+0x30],mem.u4[ptr+0x40]=ptr+1000,ptr+2000
	for i=0,3 do mem.u1[ptr+1000+i]=i; mem.u2[ptr+2000+2*i]=ptr+i end
end
local pictures={}
Game.Screen={RedMask=1,GreenMask=2,BlueMask=4,DrawPcx=function(_,x,y,pcx)
	local ptr=pcx["?ptr"]
	assert(x>=0 and y>=130 and mem.u2[ptr+0x14]==24 and mem.u2[ptr+0x16]==24)
	pictures[#pictures+1]=mem.u2[mem.u4[ptr+0x24]]
end}
for _,file in ipairs({"MMMWE_Summoning","MMMWE_SummoningDetails","ExtraQuickSpells"}) do
	assert(loadfile("General/"..file..".lua"))()
end
-- Leave unrelated native Summoner executable hooks out of the stub.
for i=2,#handlers.GameInitialized2 do handlers.GameInitialized2[i]() end
local Quick=ExtraQuickSpells
local function hot(slot)
	local t={Key=Merge.Tables.ExtraKeyBinds[slot].Key}
	fire("KeyDown",t)
	assert(t.Handled)
end

hot(1)
assert(nativeCasts[1][2]==2 and nativeChecks==1 and not attrs[7].MMMWE_SummoningQuickSlots)
hot(2)
assert(nativeCasts[2][2]==77 and nativeChecks==1)
kitReady=false
hot(2)
assert(attacks==1 and #nativeCasts==2)
kitReady=true
Merge.Tables.ExtraKeyBinds[4].Key=128
a.SP,a.RecoveryDelay=0,99
for i,key in ipairs(keys) do
	local slot=(i-1)%4+1
	assert(Quick.SetSummoningSlot(a,slot,key))
	assert(Quick.GetSummoningSlot(a,slot)==key and attrs[7].ExtraQuickSpells[slot]==0)
	hot(slot)
	assert(attacks==1 and #nativeCasts==2)
end
assert(a.SP==0 and a.RecoveryDelay==99 and spawned==0)
a.RecoveryDelay=0
assert(Quick.SetSummoningSlot(a,1,"Fire"))
hot(1)
assert(status=="Not enough spell points")
assert(Quick.SetSummoningSlot(a,1,"Fire") and Quick.GetSummoningSlot(a,1)==nil)
a.Skills[const.Skills.Fire]=0
assert(not Quick.SetSummoningSlot(a,1,"Fire"))
a.Skills[const.Skills.Fire]=415
b.Class=31
assert(not Quick.SetSummoningSlot(b,1,"Sacrifice"))
assert(Quick.SetSummoningSlot(b,1,"Empower"))
b.Class=4
assert(not Quick.SetSummoningSlot(b,2,"Recall"))
b.Class=30

assert(Quick.SetSummoningSlot(a,1,"Fire"))
Game.CurrentScreen=8
buttons[1].Action() -- ordinary assignment replaces the virtual key
assert(Quick.GetSummoningSlot(a,1)==nil and attrs[7].ExtraQuickSpells[1]==2 and a.QuickSpell==8)
buttons[1].Action() -- selecting the assigned spell again clears it
assert(attrs[7].ExtraQuickSpells[1]==0)
assert(Quick.SetSummoningSlot(a,1,"Recall"))
ShowSlotSpellName(1)
assert(status=="Localized Recall" and sounds>0)
MF.GetSummoningIconResource=function(key,ready)
	if key=="Recall" then return ready and "sbsu07a" or "sbsu07b" end
end
Quick.DrawSummoningSlots(a,true)
assert(rails==4 and pictures[#pictures]==300)
Quick.DrawSummoningSlots(a,false)
assert(rails==4 and allocation==1 and pictures[#pictures]==300)

Game.CurrentScreen=0
a.SP=1000
Game.TurnBased,Game.TurnBasedPhase=true,3
local beforeSP=a.SP
hot(1)
assert(attacks==1 and a.SP==beforeSP and status=="No active servant")
Game.TurnBased,Game.TurnBasedPhase=false,0
for i,school in ipairs(schools) do
	local slot=(i-1)%4+1
	if Quick.GetSummoningSlot(a,slot)==school then Quick.SetSummoningSlot(a,slot,school) end
	assert(Quick.SetSummoningSlot(a,slot,school))
	a.RecoveryDelay=0
	local before=a.SP
	hot(slot)
	local _,record=MF.GetActiveSummon(a)
	assert(record.School==school and a.SP==before-50 and spawned==i and effects[#effects]=="Summon")
end
a.Legendary=const.Skills.Dark
a.RecoveryDelay=0
hot(2)
local servant,d=MF.GetActiveSummon(a)
assert(d.Id==566 and a.SP==635 and spawned==7)
Game.TurnBased,Game.TurnBasedPhase=true,3
a.RecoveryDelay=0
hot(2)
assert(attacks==1 and spawned==7 and a.SP==635 and status:find("real-time",1,true))
Game.TurnBased,Game.TurnBasedPhase=false,0

local hitCount=0
MF.QueueSummonSacrifice=function(_,targets,raw,school)
	assert(#targets==1 and raw>0 and school=="Dark")
	hitCount=hitCount+1
	return true
end
MF.MonsterResistanceMultiplier=noop
local function command(key,slot,cost)
	if Quick.GetSummoningSlot(a,slot)~=key then assert(Quick.SetSummoningSlot(a,slot,key)) end
	local sp,n=a.SP,#effects
	a.RecoveryDelay=0
	hot(slot)
	assert(a.SP==sp-cost and #effects==n+1 and effects[#effects]==key)
end
command("Recall",1,0)
assert(servant.X==Party.X)
if Quick.GetSummoningSlot(a,2)~="Reinforce" then assert(Quick.SetSummoningSlot(a,2,"Reinforce")) end
a.RecoveryDelay=0
hot(2)
assert(status=="Servant already at full HP")
servant.HP=servant.HP-10
command("Reinforce",2,10)
assert(servant.HP==servant.FullHP)
command("Empower",3,15)
assert(d.Empower)
if Quick.GetSummoningSlot(a,4)~="Sacrifice" then assert(Quick.SetSummoningSlot(a,4,"Sacrifice")) end
a.RecoveryDelay=0
hot(4)
assert(hitCount==0 and status=="No hostile monsters in range")
local i=Map.Monsters.count
Map.Monsters[i]={HP=100,Ally=0,AIState=1,Hostile=true,X=servant.X,Y=0,Z=0,BodyHeight=0}
Map.Monsters.count=i+1
command("Sacrifice",4,10)
assert(hitCount==1 and not MF.GetActiveSummon(a))
a.RecoveryDelay=0
hot(4)
assert(hitCount==1 and status=="No active servant")
assert(Quick.SetSummoningSlot(a,4,"Water"))
hot(4)
command("Dismiss",4,0)
assert(not MF.GetActiveSummon(a))

-- Save the same roster attribute tables the game serializes; restore a copy.
local function copy(t)
	local out={}
	for k,v in pairs(t) do out[k]=type(v)=="table" and copy(v) or v end
	return out
end
local saved=copy(attrs)
attrs=copy(saved)
Party[0],Party[1],Party.PlayersIndexes[0],Party.PlayersIndexes[1]=b,a,19,7
Game.CurrentPlayer=0
assert(Quick.GetSummoningSlot(Party[0],1)=="Empower" and Quick.GetSummoningSlot(Party[1],4)=="Dismiss")
b.Class=4
hot(1)
assert(status=="Summoning unavailable" and b.SP==1000)
b.Class=30
Party.count=1 -- remove a from the party while retaining the roster record
assert(Quick.GetSummoningSlot(b,1)=="Empower")
Party.count=2
Game.CurrentPlayer=1
assert(Quick.GetSummoningSlot(Party[1],4)=="Dismiss")
assert(Quick.SetSummoningSlot(a,1,"Fire"))
a.Skills[const.Skills.Fire]=0
a.RecoveryDelay=0
hot(1)
assert(Quick.GetSummoningSlot(a,1)=="Fire" and status=="Learn the corresponding magic school first")
a.Skills[const.Skills.Fire]=415
attrs[7].MMMWE_SummoningQuickSlots[4]="RetiredAbility"
attrs[7].ExtraQuickSpells[4]=77
hot(4)
assert(status=="Unknown Summoning ability" and attacks==1 and #nativeCasts==2)
assert(Quick.SetSummoningSlot(a,4,nil) and attrs[7].ExtraQuickSpells[4]==0)
assert(a.QuickSpell==8 and b.QuickSpell==8)
print("Phase 5.6 mixed quickslots, roster persistence, native isolation and thumbnails passed")

-- Phase 5.6C starts with the same four-slot baseline and a separate native broker.
local signatures={
	[0x42E80A]="391DD8374F00", [0x421601]="0FB688451C0000",
	[0x42E8AF]="A130E3510033FF", [0x421615]="A130E35100",
	[0x42E8C2]="C7048534E3510019000000", [0x421626]="C7048534E3510019000000",
	[0x431DED]="8887451C0000", [0x431E4A]="889E451C0000",
}
local hooks, badSignature, failHook = {}, true, false
local iconString=mem.string
mem.string=function(addr,n,binary)
	if not binary then return iconString(addr) end
	if badSignature and addr==0x421601 then return "" end
	local bytes=signatures[addr]:gsub("%x%x",function(hex) return string.char(tonumber(hex,16)) end)
	assert(#bytes==n)
	return bytes
end
mem.autohook=function(addr,fn,n)
	assert((addr==0x42E80A and n==6) or (addr==0x421601 and n==7))
	if failHook and addr==0x421601 then error("test hook failure") end
	hooks[addr]=fn
end
assert(loadfile("General/MMMWE_SummoningNativeQuickslot.lua"))()
local nativeInit=handlers.GameInitialized2[#handlers.GameInitialized2]
local function route(addr,player,dest)
	local nextAddress
	local d={eax=player["?ptr"],push=function(_,p) assert(not nextAddress); nextAddress=p end}
	assert(hooks[addr](d)==(dest and true or nil) and nextAddress==dest)
end
mem.u4[0x519350]=2
nativeInit()
assert(not Quick.NativeSummoningReady and not next(hooks))
assert(not Quick.SetSummoningSlot(a,0,"Fire") and a.QuickSpell==8)
badSignature,failHook=false,true
nativeInit()
assert(not Quick.NativeSummoningReady and not hooks[0x421601])
route(0x42E80A,a)
failHook=false
nativeInit()
assert(Quick.NativeSummoningReady and Quick.SlotAt(12,390)==0)
local function action(id,param)
	local t={Action=id,Param=param or 0,Param2=0,Handled=false}
	fire("Action",t)
	return t
end
route(0x42E80A,a)
route(0x421601,a)
assert(action(25).Action==25 and action(23).Action==23)

a.SP,a.RecoveryDelay=0,0
for _,key in ipairs(keys) do
	assert(Quick.SetSummoningSlot(a,0,key) and Quick.GetSummoningSlot(a,0)==key)
	assert(a.QuickSpell==0 and attrs[7].ExtraQuickSpells[0]==nil)
	assert(action(25).Action==0 and a.SP==0)
end
a.Skills[const.Skills.Fire]=0
assert(not Quick.SetSummoningSlot(a,0,"Fire"))
a.Skills[const.Skills.Fire]=415
b.Class=31
assert(not Quick.SetSummoningSlot(b,0,"Sacrifice"))
b.Class=30
assert(Quick.SetSummoningSlot(a,0,"Fire"))
route(0x42E80A,a,0x42E8AF)
route(0x421601,a,0x421615)
route(0x421601,b)
assert(action(25,1).Action==25 and action(23).Action==23) -- alternate and attack
mem.u4[0x519350]=1
route(0x42E80A,a)
assert(action(25).Action==25)
mem.u4[0x519350]=2
Game.TurnBased,Game.TurnBasedPhase=true,3
route(0x42E80A,a,0x42E8AF)
assert(action(25).Handled and status:find("real-time",1,true))
Game.TurnBased,Game.TurnBasedPhase=false,0
assert(action(25).Handled and status=="Not enough spell points")

a.SP=250
local effectsBefore,spawnsBefore=#effects,spawned
assert(action(25).Action==0 and a.SP==200 and #effects==effectsBefore+1 and spawned==spawnsBefore+1)
assert(action(25).Action==0 and a.SP==200 and spawned==spawnsBefore+1) -- native repeat during recovery
a.RecoveryDelay=0
assert(Quick.SetSummoningSlot(a,0,"Recall"))
ShowSlotSpellName(0)
assert(status=="Localized Recall")
Quick.DrawSummoningSlots(a,false)
assert(pictures[#pictures]==200)
Quick.DrawSummoningSlots(a,true)
assert(rails==9 and pictures[#pictures]==200)

assert(Quick.SetSummoningSlot(b,0,"Reinforce"))
attrs=copy(attrs)
Party[0],Party[1],Party.PlayersIndexes[0],Party.PlayersIndexes[1]=a,b,7,19
Game.CurrentPlayer=0
mem.u4[0x519350]=1
assert(Quick.GetSummoningSlot(Party[0],0)=="Recall" and Quick.GetSummoningSlot(Party[1],0)=="Reinforce")
Game.CurrentScreen=8
route(0x42E80A,a)
assert(action(25).Action==25)
MF.IsSummoningPageOpen=function() return true end
action(88)
assert(Quick.GetSummoningSlot(a,0)=="Recall")
MF.IsSummoningPageOpen=function() return false end
assert(action(88).Action==88 and not Quick.GetSummoningSlot(a,0))
a.QuickSpell=77 -- the ordinary engine write runs after the Lua Action event
assert(a.QuickSpell==77 and Quick.GetSummoningSlot(b,0)=="Reinforce")
assert(Quick.SetSummoningSlot(a,0,"Recall") and a.QuickSpell==0)
assert(Quick.SetSummoningSlot(a,0,"Recall") and not Quick.GetSummoningSlot(a,0))
assert(Quick.SetSummoningSlot(a,0,"Recall"))
assert(action(88,88).Action==88 and not Quick.GetSummoningSlot(a,0) and a.QuickSpell==0)
Game.CurrentScreen=0
attrs[7].MMMWE_SummoningQuickSlots[0]="RetiredAbility"
route(0x42E80A,a,0x42E8AF)
assert(action(25).Action==0 and status=="Unknown Summoning ability")
assert(attacks==1 and #nativeCasts==2)
print("Phase 5.6C native slot 0 routing, assignment, refusal, spend and presentation mocks passed")

-- Phase 5.7 compares equal-rank casters, including a custom class sharing Druid Kind.
local druidStages={[36]=0,[37]=1,[38]=2,[40]=2,[42]=2}
for class,stage in pairs(druidStages) do Game.ClassesExtra[class]={Kind=5,Step=stage} end
MF.SummoningPageEligible=function(p) return druidStages[p.Class]~=nil or p.Class==30 end
Game.ClassesExtra[30]={Kind=5,Step=2}
a.Class,b.Class=36,30
for class,stage in pairs(druidStages) do
	a.Class=class
	for tier=1,5 do
		for i,school in ipairs(schools) do
			local nativeSkill=math.min(tier,4)*100+15
			a.Skills[i],b.Skills[i]=nativeSkill,nativeSkill
			a.Legendary,b.Legendary=nil,nil
			if tier==5 then a.Legendary,b.Legendary=i,i end
			local druid,custom=MF.GetSummonStats(a,school),MF.GetSummonStats(b,school)
			assert(not custom.NatureBond and druid.NatureBond.PromotionStage==stage)
			assert(druid.NatureBond.BonusPercent==stage*5)
			assert(druid.HP==math.floor(custom.HP*(20+stage)/20))
			local duration=(tier==5 and 48 or 40)*const.Minute
			assert(druid.Duration==math.floor(duration*(20+stage)/20+.5))
			for _,key in ipairs({"AC","Dice","Add","Sides","CombatLevel","Speed","Recovery","Cost",
				"Resistance","PrimaryMissile","Mastery","SummonTier","DamageType","Power","Id"}) do
				assert(druid[key]==custom[key],key)
			end
		end
	end
end
a.Class=42
a.Skills[const.Skills.Fire]=416
assert(MF.GetSummonStats(a,"Fire").HP==182) -- 166.4 floors before the 10% multiplier
a.LevelBase=3700
assert(MF.GetSummonStats(a,"Earth").HP==30000)
a.LevelBase=10

local water=const.Skills.Water
a.Class,a.Legendary,a.SP=37,water,1000
local preview=MF.GetSummonStats(a,"Water")
assert(preview.HP==241 and preview.Duration==12902)
a.RecoveryDelay=0
Game.CurrentScreen=8
assert(MF.QueueSummon(a,"Water") and a.SP==1000)
Game.CurrentScreen=0
fire("Tick")
local bookMonster,bookRecord=MF.GetActiveSummon(a)
assert(a.SP==935 and bookMonster.FullHP==preview.HP and bookRecord.Stats.Duration==preview.Duration)
for slot=0,4 do
	if Quick.GetSummoningSlot(a,slot)=="Water" then assert(Quick.SetSummoningSlot(a,slot,nil)) end
	assert(Quick.SetSummoningSlot(a,slot,"Water"))
	a.RecoveryDelay=0
	local before=a.SP
	if slot==0 then assert(action(25).Handled) else hot(slot) end
	local m,d=MF.GetActiveSummon(a)
	assert(a.SP==before-65 and m.FullHP==preview.HP and d.Stats.Duration==preview.Duration)
	assert(d.Stats.NatureBond.PromotionStage==1 and d.Until==Game.Time+preview.Duration)
end
local waterServant,waterRecord=MF.GetActiveSummon(a)
a.Class=38
local onPromotion=MF.GetActiveSummonInfo(a)
assert(onPromotion.NatureBond.PromotionStage==1 and MF.GetSummonStats(a,"Water").NatureBond.PromotionStage==2)
onPromotion.NatureBond.PromotionStage=0
assert(waterRecord.Stats.NatureBond.PromotionStage==1)
a.Class=30
vars=copy(vars)
waterServant.FullHP,waterServant.HP=482,240 -- reapply saved baseline from a bolstered copy
fire("AfterLoadMap")
local afterLoad=MF.GetActiveSummonInfo(a)
assert(afterLoad.FullHP==241 and afterLoad.HP==120 and afterLoad.Remaining==12902)
assert(afterLoad.NatureBond.BonusPercent==5 and not MF.GetSummonStats(a,"Water").NatureBond)
a.RecoveryDelay=0
assert(action(25).Handled)
local older,olderRecord=MF.GetActiveSummon(a)
assert(older.FullHP==230 and not olderRecord.Stats.NatureBond)
a.Class=42
fire("AfterLoadMap")
assert(older.FullHP==230 and not MF.GetActiveSummonInfo(a).NatureBond)
assert(MF.GetSummonStats(a,"Water").HP==253)
for class,stage in pairs(druidStages) do
	a.Class,a.RecoveryDelay,a.SP=class,0,100
	assert(MF.SummonElemental(a,"Water"))
	local m,d=MF.GetActiveSummon(a)
	assert(m.FullHP==({[0]=230,241,253})[stage] and d.Stats.NatureBond.PromotionStage==stage)
	assert(d.Until==Game.Time+({[0]=12288,12902,13517})[stage] and a.SP==35)
end
print("Phase 5.7 native Druid profiles, rounding, saved baselines and all five quickslots passed")

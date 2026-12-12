-- Standalone Lua 5.1. Keep test scripts outside the game's auto-load folders.
if AppPath then return end

local MF, handlers = {}, {}
Merge={Functions=MF,Tables={}}
local function subscribe(name, fn)
	local list=handlers[name] or {}
	list[#list+1]=fn
	handlers[name]=list
end
events=setmetatable({AddFirst=subscribe},{__newindex=function(_,name,fn) subscribe(name,fn) end})
local function fire(name,...)
	for _, fn in ipairs(handlers[name] or {}) do fn(...) end
end
const={Minute=256,Skills={},Damage={Fire=0,Air=1,Water=2,Earth=3,Phys=4,Light=9,Dark=10},
	Screens={Game=0,SpellBook=8},AIState={Active=1,Dying=4,Dead=5,Removed=11},
	ObjectRefKind={Monster=3,Party=4}, MonsterBuff={Summoned=2},MonsterImmune=65000,
	Keys={RBUTTON=2,ESCAPE=27,TAB=9},Actions={Exit=113}}
local schools={"Fire","Air","Water","Earth","Light","Dark"}
local commands={"Recall","Reinforce","Empower","Sacrifice","Dismiss"}
for i,school in ipairs(schools) do const.Skills[school]=i end
local function player(index)
	return {["?ptr"]=1000+index,Name="Caster "..index,Class=20,Skills=setmetatable({},{__index=function() return 0 end}),
		SP=200,RecoveryDelay=0,LevelBase=10,SpellBookPage=0,
		GetIndex=function() return index end,IsConscious=function(self) return not self.Down end,
		GetSkill=function(self,id) return self.Skills[id] end,SetRecoveryDelay=function(self,n) self.RecoveryDelay=n end}
end
local pl, other=player(0),player(1)
Party={count=2,[0]=pl,[1]=other,PlayersIndexes={[0]=0,[1]=1},PlayersArray={[0]=pl,[1]=other},X=0,Y=0,Z=0}
vars,Map={},{Name="mock.odm",Monsters={count=0}}
function SplitSkill(raw) return raw%100,math.floor(raw/100) end
function JoinSkill(rank,mastery) return mastery*100+rank end
function RGB(r,g,b) return r*65536+g*256+b end
MF.IsLegendary=function(p,skill) return p.Legendary==skill end
MF.IsCustomClass=function(id) return id==30 end
MF.CustomClassKit=function() return {Key="Summoner"} end
MF.Text=function(s)
	if s=="Summon a Water Elemental to fight for you." then
		return "Localized water description."
	end
	if s=="Nature's Bond" then return "Localized Nature's Bond" end
	return s
end
local templates=setmetatable({[566]={Name="Doom Knight",AIType=1}},
	{__index=function(_,id) return {Name="Creature "..id,AIType=1} end})
local bodyDraw,titleDraw,costDraw,borders={},{},{},{}
local function font(height,drawn)
	return {
		Height=height, GetLineWidth=function(_,s) return #s*6 end,
		WordWrap=function(_,s,rect)
			assert(#s<=768 and rect[3]>0)
			local lines,line={},""
			for word in s:gmatch("%S+") do
				if line~="" and (#line+1+#word)*6>rect[3] then lines[#lines+1]=line; line="" end
				line=line=="" and word or line.." "..word
			end
			lines[#lines+1]=line
			return table.concat(lines,"\n")
		end,
		Draw=function(_,s,r,x,y,_,_,bottom)
			assert(#s*6+x<=r[3] and x>=0 and y>=0 and r[2]+y+height<=bottom)
			drawn[#drawn+1]=s
		end,
		DrawLimited=function(_,s) drawn[#drawn+1]=s end,
	}
end
local dlg,bitmap=100,300
local spellData={
	[11]={Name="Incinerate",DamageType=0},[18]={Name="Lightning Bolt",DamageType=1},
	[26]={Name="Ice Bolt",DamageType=2},[29]={Name="Acid Burst",DamageType=2},
	[39]={Name="Blades",DamageType=3},[90]={Name="Toxic Cloud",DamageType=10},
}
local objectIds={535,540,1100,1101,2060,2061,3030,3031,3060,3061,4050,4051,9010,9011}
Game={Time=100,CurrentScreen=8,CurrentPlayer=0,OODialogPtr=dlg,
	ClassesExtra={[20]={Kind=5,Step=2},[30]={Kind=1,Step=1}},
	MonstersTxt=templates,SpellsTxt=spellData,SpellObjId={[11]=1100,[18]=2060,[26]=3030,[29]=3060,[39]=4050,[90]=9010},
	ObjListBin=function(_,i)
		i=(i or 0)+1
		if objectIds[i] then return i,{Id=objectIds[i]} end
	end,
	FontArrus=font(18,titleDraw),FontSmallnum=font(12,bodyDraw),FontComic=font(14,costDraw),
	IconsLod={Bitmaps={count=1,[0]={["?ptr"]=bitmap}}},
	Screen={["?ptr"]=500,ClipLeft=0,ClipTop=0,ClipRight=640,ClipBottom=480,
		SetClipRect=function() end,DrawMessageBoxBorder=function(_,x,y,w,h)
			assert(w>=64 and h>=64 and x>=0 and y>=0)
			borders[#borders+1]={x,y,w,h}
		end}}
local signature={
	[0x404CC3]={0xE8,0x94,0x93,0x02,0},[0x438471]={0x51,0x53,0x55,0x56,0x8B,0xF1},
	[0x40389B]={0x89,0x8B,0x84,0,0,0},[0x4021A4]={0xE8,0x6A,0x29,0,0},
	[0x406EC4]={0xE8,0x4A,0xDC,0xFF,0xFF},[0x403A6C]={0x89,0x83,0x84,0,0,0},
	[0x404E56]={0xE8,0x01,0x92,0x02,0},[0x46AC2D]={0xE8,0x3F,0xD8,0xFC,0xFF},
	[0x438E6F]={0x85,0xC0,0x0F,0x84,0x90,0x01,0,0},
	[0x438F0E]={0x50,0x51,0x56,0xB9,0xF0,0xD8,0x51,0,0xE8,0x36,0xCA,0xFE,0xFF},
}
local function noop() end
mem={u4=setmetatable({[dlg]=0x4E9AF0,[0x405FC7]=0x404DB9},{__index=function() return 0 end}),
	i4={[dlg+0x124]=0},u2={[bitmap+0x18]=640,[bitmap+0x1A]=480},u1={},
	call=noop,hookfunction=noop,hookcall=noop,autohook=noop,
	string=function(addr,n) assert(n==#signature[addr]); return string.char(unpack(signature[addr])) end}
for id in pairs(spellData) do mem.u1[0x406017+id-2]=0 end
function WhoHitMonster() end
function GetMonsterTarget() end
CustomUI={ShowIcon=noop,ShowText=noop}
local mx,my,rmb=0,0,false
Mouse={GetPos=function() return mx,my end}
Keys={IsPressed=function() return rmb end}

for _,name in ipairs({"Passives","Ranged","Spells"}) do
	assert(loadfile("General/MMMWE_Summoning"..name..".lua"))()
end
fire("GameInitialized2")
for _,name in ipairs({"","Details","Page"}) do
	assert(loadfile("General/MMMWE_Summoning"..name..".lua"))()
end
local function ability(key,p)
	local a=assert(MF.GetSummoningAbilityInfo(p or pl,key))
	return a,table.concat(MF.GetSummoningDetailText(a),"\n")
end
assert(not MF.GetSummoningAbilityInfo(pl,"Native Magic Arrow"))
local costs={20,25,35,50,65}
local expectedPassives={"Burning Splash","Swiftness","Chilling Touch","Stone Resilience","Undead Bane","Life Drain"}
for i,school in ipairs(schools) do
	local locked,body=ability(school)
	assert(not locked.Ready and not locked.Preview and body:find("Learn the corresponding magic school first",1,true))
	if school=="Water" then assert(body:find("Localized water description.",1,true)) end
	for tier=1,5 do
		pl.Skills[i]=math.min(tier,4)*100+40
		pl.Legendary=tier==5 and i or nil
		local a,text=ability(school)
		local p=a.Preview
		assert(a.Ready and #a.Progression==5 and p.SummonTier==tier and p.Cost==costs[tier])
		assert(p.Id==a.Progression[tier].Id and p.HP>0 and p.CombatLevel>0)
		assert(p.Passive.Name==expectedPassives[i] and p.Passive.Enabled and text:find(p.Passive.Description,1,true))
		assert(p.Resistances[school]==const.MonsterImmune and text:find("Move speed "..p.Speed,1,true))
		if school=="Water" and tier>=4 then
			assert(p.NativeSpell.Name=="Ice Bolt" and p.NativeSpell2.Name=="Acid Burst")
			assert(text:find("Spell 2 rolls only",1,true) and text:find("rank "..p.NativeSpell2.Rank,1,true))
		elseif school=="Dark" and tier==5 then
			assert(p.SecondaryAttack.Object==540 and text:find("Dark Bolt",1,true))
		end
	end
end
pl.SP=0
assert(ability("Water").Reason=="Not enough spell points")
pl.SP,pl.Down=200,true
assert(not ability("Water").Ready)
pl.Down=false
Game.TurnBased=true
assert(not ability("Water").Ready)
Game.TurnBased=false
pl.RecoveryDelay=1
assert(not ability("Water").Ready)
pl.RecoveryDelay=0
for _,key in ipairs(commands) do assert(ability(key).Reason=="No active servant") end
assert(not vars.MMMWE_Summons,"reading metadata must not initialize save state")
other.Class=30
assert(ability("Sacrifice",other).Reason=="Requires promotion")

local servant={Id=78,HP=60,FullHP=100,Ally=9999,Summoner=4,Level=10,AIState=1,NameId=0,
	X=0,Y=0,Z=0,Attack1={DamageDiceCount=5,DamageDiceSides=8,DamageAdd=10,Type=2},
	SpellBuffs={[2]={ExpireTime=2000}}}
local saved={Map=Map.Name,Index=0,Id=78,HP=100,Until=2000,School="Water"}
Map.Monsters[0],Map.Monsters.count=servant,1
vars.MMMWE_Summons={[0]=saved}
saved.Until=nil
assert(ability("Empower").Reason=="No active servant")
saved.Until=2000
local a,text=ability("Empower")
assert(a.Active.HP==60 and not a.Command.BaseAttack and text:find("Original attack statistics unavailable",1,true))
saved.Stats={Dice=5,Sides=8,Add=10,Mastery=3,Skill=12,School="Water"}
saved.Empower={Until=600}
local a,text=ability("Empower")
assert(a.Command.EmpoweredAttack.Add==18 and a.Command.Remaining==500)
assert(text:find("Base attack 5d8+10. Empowered 5d8+18.",1,true))
assert(ability("Reinforce").Command.Heal==35)
servant.HP=100
assert(ability("Reinforce").Reason=="Servant already at full HP")
servant.HP=60
MF.QueueSummonSacrifice,MF.MonsterResistanceMultiplier=noop,noop
local a,text=ability("Sacrifice")
assert(a.Command.Damage==350 and a.Command.Targets==0 and a.Command.DamageType==2)
assert(a.Reason=="No hostile monsters in range" and text:find("Consume your servant",1,true))
assert(ability("Dismiss").Command.Cost==0)
local water=ability("Water")
assert(water.Preview.Skill==40 and water.Preview.SummonTier==4 and not water.Active)
local regular={Key="Water",X=50,Y=80}
MF.DrawSummoningDetails(regular,pl,640,480)
local labels={}
for _,line in ipairs(regular.Layout.Lines) do
	if line.Tone=="mastery" or line.Tone=="current" then labels[line.Label]=line end
end
assert(labels["Novice:"].X==labels["Grandmaster:"].X and labels["Grandmaster:"].Tone=="current")
assert(labels["Novice:"].Before>0 and regular.Layout.Width<=460)
assert(costDraw[#costDraw]=="Spell Points: 50")
MF.DrawSummoningDetails({Key="Dismiss",X=450,Y=80},pl,640,480)
assert(costDraw[#costDraw]=="Spell Points: 0")
assert(MF.QueueSummon(pl,"Water"))
assert(ability("Water").Reason=="A summon is already queued")
assert(ability("Dismiss").Reason=="A summon or command is already queued")
MF.CancelQueuedSummon()

-- Full native-style layout calls, including a long translated description.
local translation=MF.GetSummoningAbilityInfo
MF.GetSummoningAbilityInfo=function(p,key)
	local a=translation(p,key)
	a.Description=a.Description.."\n"..string.rep("A very long translated description. ",70)..string.rep("x",280)
	return a
end
local popup={Key="Water",X=630,Y=470}
MF.DrawSummoningDetails(popup,pl,640,480)
local l=popup.Layout
assert(l.Scroll and l.X+l.Width<=640 and l.Y+l.Height<=480)
assert(titleDraw[#titleDraw]=="Summon Water Elemental")
assert(bodyDraw[#bodyDraw]=="Scroll while holding RMB")
MF.ScrollSummoningDetails(popup,999)
assert(popup.FirstLine==l.LastStart)
MF.DrawSummoningDetails(popup,pl,640,480)
assert(costDraw[#costDraw]=="Spell Points: 50")
MF.ScrollSummoningDetails(popup,-999)
assert(popup.FirstLine==1)
MF.GetSummoningAbilityInfo=translation

-- Production WindowMessage handlers on the fallback page. Clicking a greyed
-- out summon still shows its details. Track left and right separately.
local casts,exit=0,0
local queueSummon=MF.QueueSummon
MF.QueueSummon=function() casts=casts+1; return true end
MF.QueueSummonCommand=MF.QueueSummon
function DoGameAction() exit=exit+1 end
local function message(msg,x,y)
	mx,my=x or mx,y or my
	local t={Msg=msg}
	fire("WindowMessage",t)
	return t.Handled
end
local function frame(draw)
	local before=#borders
	fire("FGInterfaceUpd")
	assert(#borders==before+(draw and 1 or 0))
end
assert(not message(0x204,90,140))
assert(MF.OpenSummoningPage())
pl.SP=0
for i,school in ipairs(schools) do
	rmb=true
	assert(message(0x204,86+((i-1)%2)*225,136+math.floor((i-1)/2)*48))
	frame(true)
	mx,my=590,479
	frame(true)
	rmb=false
	assert(message(0x205))
	frame(false)
end
for i in ipairs(commands) do
	rmb=true
	assert(message(0x204,i<=3 and 76+(i-1)*150 or 151+(i-4)*150,i<=3 and 306 or 345))
	frame(true)
	rmb=false
	assert(message(0x205))
end
assert(casts==0 and exit==0 and pl.SP==0 and pl.RecoveryDelay==0 and pl.SpellBookPage==0)
rmb=true
assert(message(0x204,90,140))
Game.CurrentPlayer=1
frame(false)
rmb=false
assert(message(0x205))
Game.CurrentPlayer=0
assert(MF.OpenSummoningPage())
rmb=true
assert(message(0x204,90,140))
Game.CurrentScreen=0
frame(false)
rmb=false
assert(message(0x205))
Game.CurrentScreen=8
assert(MF.OpenSummoningPage())
rmb=true
assert(message(0x204,90,140))
assert(not message(0x201,610,4)) -- native tab closes the virtual page
frame(false)
rmb=false
assert(message(0x205))
assert(MF.OpenSummoningPage())
rmb=true
assert(message(0x204,90,140))
rmb=false
frame(false) -- the release happened outside the game window
rmb=true
assert(message(0x204,90,140))
frame(true)
assert(not message(0x0008)) -- loss of focus clears both page and held popup
frame(false)
rmb=false
assert(MF.OpenSummoningPage())
assert(message(0x201,90,140) and message(0x202,90,140) and casts==1 and exit==1)

-- The stock slot rail delegates to the existing Page mouse capture, while
-- normal spellbook views only capture RMB over a virtual assignment.
local slotKey,writes=nil,0
ExtraQuickSpells={
	SlotAt=function(x,y) if x<37 and y>=280 and y<326 then return 1 end end,
	GetSummoningSlot=function(p,slot) assert(p==pl and slot==1); return slotKey end,
	SetSummoningSlot=function(p,slot,key)
		assert(p==pl and slot==1 and key=="Fire")
		slotKey=slotKey~=key and key or nil
		writes=writes+1
		return true
	end,
}
assert(MF.GetSummoningIconResource("Dark",true)=="sbsu06a")
assert(MF.GetSummoningIconResource("Sacrifice",false)=="sbsu10b")
assert(MF.OpenSummoningPage())
rmb=true
assert(message(0x204,90,140))
frame(true)
rmb=false
assert(message(0x205))
assert(message(0x201,12,290) and message(0x202,90,140) and writes==0)
assert(message(0x201,12,290) and message(0x202,12,290) and writes==1 and slotKey=="Fire")
rmb=true
assert(message(0x204,12,290))
frame(true)
rmb=false
assert(message(0x205))
assert(casts==1 and exit==1)
MF.CloseSummoningPage()
rmb=true
assert(message(0x204,12,290))
frame(true)
pl.SpellBookPage=1
frame(false)
rmb=false
assert(message(0x205))
pl.SpellBookPage=0
assert(not message(0x204,90,140))
assert(not message(0x201,12,290)) -- actual ordinary slot button keeps this click

local slot0
ExtraQuickSpells.SlotAt=function(x,y) if x<37 and y>=380 and y<426 then return 0 end end
ExtraQuickSpells.GetSummoningSlot=function(p,slot) assert(p==pl and slot==0); return slot0 end
ExtraQuickSpells.SetSummoningSlot=function(p,slot,key)
	assert(p==pl and slot==0 and key=="Fire")
	slot0=key
	return true
end
assert(MF.OpenSummoningPage())
rmb=true
assert(message(0x204,90,140))
frame(true)
rmb=false
assert(message(0x205))
assert(message(0x201,12,390) and message(0x202,12,390) and slot0=="Fire")
MF.CloseSummoningPage()
rmb=true
assert(message(0x204,12,390))
frame(true)
rmb=false
assert(message(0x205))
assert(not message(0x201,12,390) and casts==1 and exit==1)
Game.ClassesExtra[36],Game.ClassesExtra[37],Game.ClassesExtra[42]={Kind=5,Step=0},{Kind=5,Step=1},{Kind=5,Step=2}
other.Class=30
Game.ClassesExtra[30].Kind=5
pl.Class=36
local _,baseText=ability("Water")
assert(baseText:find("Localized Nature's Bond: Druid promotions",1,true))
pl.Class,pl.Legendary,pl.Skills[const.Skills.Water]=37,const.Skills.Water,415
local druid,bondText=ability("Water")
assert(druid.NatureBond.PromotionStage==1 and druid.Preview.HP==241 and druid.Preview.Duration==12902)
assert(bondText:find("Localized Nature's Bond: +5% servant max HP and lifetime",1,true)
	and bondText:find("241 max HP",1,true) and bondText:find("50.4 game minutes",1,true)
	and bondText:find("Chilling Touch",1,true) and bondText:find("Ice Bolt",1,true))
local druidPopup={Key="Water",X=50,Y=80}
MF.DrawSummoningDetails(druidPopup,pl,640,480)
local bondDrawn=false
for _,line in ipairs(druidPopup.Layout.Lines) do
	if line.Label=="Localized Nature's Bond:" then bondDrawn=true end
end
assert(bondDrawn and druidPopup.Layout.Height<=464)
pl.Class,pl.Skills[const.Skills.Water]=42,0
local locked,lockedText=ability("Water")
assert(not locked.Preview and lockedText:find("+10% servant max HP and lifetime",1,true))
other.Skills[const.Skills.Water]=415
local custom,customText=ability("Water",other)
assert(custom.Preview and not custom.NatureBond and not customText:find("Nature's Bond",1,true))

-- Draw both page variants against the same production readiness and RMB APIs.
local pageFile=assert(io.open("General/MMMWE_SummoningPage.lua","rb"))
local source=pageFile:read("*a")
pageFile:close()
local first=assert(source:find("local SCHOOLS",1,true))
local last=assert(source:find("local function drawPage",first,true))
local drawn={}
local env=setmetatable({MF=MF, Tx=MF.Text, opened={Artwork=false},
	inRect=function(x,y,l,t,w,h) return x>=l and x<l+w and y>=t and y<t+h end,
	bitmapSize=function(p) return p[2],p[3] end,
	text=function(s,_,_,_,_,_,color) drawn[s]=color end}, {__index=_G})
local loadArtwork,drawTextPage,artwork=setfenv(assert(loadstring(source:sub(first,last-1)
	.."return loadArtwork, drawTextPage, ARTWORK")),env)()
env.icon=function(name)
	local i=tonumber(name:sub(5,6))
	return {name,artwork[i][4],artwork[i][5]}
end
local function checkPage(index,ready,reason)
	local key=artwork[index][1]
	local icons,states=loadArtwork({Player=pl})
	assert(#icons==11 and states[key].Reason==reason)
	assert(not not states[key].Ready==ready)
	assert(icons[index][1]==MF.GetSummoningIconResource(key,ready and env.pressedSchool~=key))
	local a=ability(key)
	assert(not not a.Ready==ready and a.Reason==reason)
	mx,my=0,0
	drawn={}
	drawTextPage({Player=pl})
	assert(drawn[a.Title]==(ready and RGB(255,220,100) or RGB(120,105,80)))
	for _,entry in ipairs(artwork) do assert(drawn[MF.GetSummoningAbilityName(entry[1])]) end
end
pl.Class,pl.SP,pl.RecoveryDelay=42,200,0
checkPage(1,true)
checkPage(9,true)
env.pressedSchool="Fire"
checkPage(1,true)
env.pressedSchool=nil
pl.RecoveryDelay=20
checkPage(1,false,"The summoner is not ready")
checkPage(9,false,"Summoner not ready")
assert(MF.CanAssignSummoningAbility(pl,"Empower") and MF.CanAssignSummoningAbility(pl,"Fire"))
pl.RecoveryDelay,pl.Down=0,true
checkPage(1,false,"The summoner is not ready")
checkPage(9,false,"Summoner not ready")
pl.Down,pl.SP=false,0
checkPage(1,false,"Not enough spell points")
checkPage(9,false,"Not enough spell points")
pl.SP=200
local fireSkill=pl.Skills[const.Skills.Fire]
pl.Skills[const.Skills.Fire]=0
checkPage(1,false,"Learn the corresponding magic school first")
assert(not MF.CanAssignSummoningAbility(pl,"Fire"))
pl.Skills[const.Skills.Fire]=fireSkill
pl.Class=36
checkPage(9,false,"Requires promotion")
checkPage(10,false,"Requires promotion")
pl.Class=42
local records=vars.MMMWE_Summons
vars.MMMWE_Summons=nil
checkPage(9,false,"No active servant")
assert(MF.CanAssignSummoningAbility(pl,"Empower"))
vars.MMMWE_Summons=records
assert(queueSummon(pl,"Fire"))
checkPage(1,false,"A summon is already queued")
checkPage(9,false,"A summon or command is already queued")
MF.CancelQueuedSummon()
Game.TurnBased=true
checkPage(1,false,"Summoning is real-time only")
checkPage(9,false,"Real-time only")
Game.TurnBased=false
checkPage(1,true)
assert(bondText:find("surviving targets",1,true) and not bondText:find("living targets",1,true))
print("Phase 5.5 Summoning metadata, native layout and RMB lifecycle mocks passed")

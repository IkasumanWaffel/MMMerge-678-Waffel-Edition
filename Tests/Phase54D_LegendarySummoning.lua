-- Standalone Lua 5.1 test. Keep out of the game's auto-load directories.
if AppPath then return end

local expected = {
 Fire={75,75,744,136,35,300}, Air={84,84,744,153,30,320},
 Water={78,78,930,170,27,260}, Earth={81,81,1488,255,20,180},
 Light={243,243,1069,187,23,260}, Dark={289,566,1023,170,31,240},
}
local schools={"Fire","Air","Water","Earth","Light","Dark"}
local darkModels={397,398,269,289}
local darkCosts={20,25,35,50}
local mf={SummoningPageEligible=function() return true end}
Merge={Functions=mf,Tables={}}
const={
 Minute=256, Skills={}, Damage={Fire=0,Air=1,Water=2,Earth=3,Light=9,Dark=10},
 Screens={Game=0}, AIState={Stand=0,Active=1,MeleeAttack=2,RangedAttack=3,Dead=5,Dying=4,Removed=11},
 MonsterImmune=65000,MonsterBuff={Summoned=2},
}
for i,school in ipairs(schools) do const.Skills[school]=i end
local templates={[566]={Name="Doom Knight",AIType=1,AttackRecovery=70,MoveSpeed=300}}
setmetatable(templates,{__index=function(_,id) return {Name="Monster "..id,AIType=1} end})
Game={Time=100,CurrentScreen=0,ClassesExtra={[36]={Kind=5,Step=2}},
 MonstersTxt=templates,ShowStatusText=function() end}
vars,events={},{}
Map={Name="mock.odm",Monsters={count=0}}
local pl={Name="Tester",Class=36,LevelBase=100,Skills={},SP=100,RecoveryDelay=0,HP=60,
 GetIndex=function() return 7 end,IsConscious=function() return true end,
 SetRecoveryDelay=function(self,n) self.RecoveryDelay=n end,
 GetSkill=function(self,id) return self.Skills[id] end}
Party={count=1,PlayersIndexes={[0]=7},PlayersArray={[7]=pl},X=0,Y=0,Z=0}
function SplitSkill(v) return v%100,math.floor(v/100) end
function SummonMonster(id,x,y,z,treasure)
 assert(treasure==false)
 local i=Map.Monsters.count
 local m={Id=id,X=x,Y=y,Z=z,["?ptr"]=1000+i,AIState=1,
  Attack1={Missile=1},Bonus=23,BonusMul=2,Attack2Chance=20,SpellChance=40,Spell2Chance=20,
  Special=1,Exp=4200,SpellBuffs={[2]={ExpireTime=0}}}
 Map.Monsters[i],Map.Monsters.count=m,i+1
 return m,i
end
local effects={}
mf.PlaySummoningEffect=function(key,servant,school) effects[#effects+1]={key,servant.Id,school} end
local legendary
local function isLegendary(player,skill)
 assert(player==pl and type(skill)=="number")
 return skill==legendary
end
mf.IsLegendary=isLegendary
assert(loadfile("General/MMMWE_Summoning.lua"))()
assert(loadfile("General/MMMWE_SummoningPage.lua"))
assert(loadfile("Global/MMMWE_SummonDisplay.lua"))

local dark=const.Skills.Dark
for rank=1,4 do
 pl.Skills[dark]=rank*100+40
 legendary=dark
 if rank==4 then mf.IsLegendary=nil end
 local normal=assert(mf.GetSummonStats(pl,"Dark"))
 assert(normal.Id==darkModels[rank] and normal.Mastery==rank and normal.SummonTier==rank)
 assert(normal.Cost==darkCosts[rank] and normal.Power==40*rank)
end
mf.IsLegendary=isLegendary
pl.Skills[dark]=540
assert(not mf.GetSummonStats(pl,"Dark"),"native mastery 5 must remain invalid")
for _,school in ipairs(schools) do
 local id=const.Skills[school]
 local check=expected[school]
 pl.Skills[id]=440
 legendary=nil
 local normal=assert(mf.GetSummonStats(pl,school))
 legendary=id
 local t=assert(mf.GetSummonStats(pl,school))
 assert(normal.Id==check[1] and normal.Duration==90*const.Minute and normal.Cost==50)
 assert(t.Mastery==4 and t.SummonTier==5 and t.Power==200 and t.Skill==40)
 assert(t.Id==check[2] and t.HP==check[3] and t.AC==check[4] and t.Dice==check[5])
 assert(t.Add==58 and t.Duration==108*const.Minute and t.Cost==65 and t.Resistance==90)
 pl.SP,pl.RecoveryDelay=64,0
 local previous=mf.GetActiveSummon(pl)
 assert(not mf.SummonElemental(pl,school) and pl.SP==64 and mf.GetActiveSummon(pl)==previous)
 pl.SP=65
 assert(mf.SummonElemental(pl,school) and pl.SP==0 and pl.RecoveryDelay==100)
 local m,d=mf.GetActiveSummon(pl)
 local info=mf.GetActiveSummonInfo(pl)
 assert(info.Mastery==4 and info.SummonTier==5 and info.Remaining==t.Duration)
 assert(m.MoveSpeed==check[6] and m.Velocity==check[6] and d.Until==Game.Time+t.Duration)
 assert(m[school.."Resistance"]==65000 and m.MindResistance==65000 and m.Attack1.Type==const.Damage[school])
 assert(m.SpellBuffs[2].Skill==1 and effects[#effects][1]=="Summon")
end

-- Check the Dark template overrides and saving across Legendary status changes.
local knight,record=mf.GetActiveSummon(pl)
local baseline,untilT=record.Stats,record.Until
assert(knight.Id==566 and knight.BodyResistance==65000 and knight.LightResistance==0)
assert(knight.Bonus==0 and knight.BonusMul==0 and knight.Attack2Chance==0 and knight.Attack1.Missile==0)
assert(knight.SpellChance==0 and knight.Spell2Chance==0 and knight.Special==0 and knight.Exp==0)
assert(templates[566].MoveSpeed==300 and templates[566].AttackRecovery==70)
pl.SP,pl.RecoveryDelay=100,0
assert(mf.UseSummonCommand(pl,"Empower"))
local empowered=knight.Attack1.DamageAdd
legendary=nil
knight.FullHP,knight.HP=2046,1023
events.AfterLoadMap()
assert(mf.GetActiveSummon(pl)==knight and record.Stats==baseline and record.Until==untilT)
assert(knight.FullHP==1023 and knight.HP==512 and knight.Attack1.DamageAdd==empowered)
assert(mf.GetActiveSummonInfo(pl).SummonTier==5)
Game.Time=record.Empower.Until
events.Tick()
assert(knight.Attack1.DamageAdd==baseline.Add and mf.GetSummonStats(pl,"Dark").Id==289)

pl.SP,pl.RecoveryDelay=100,0
mf.SummonPrimaryMissile=function(id) return id==289 and 11 or 0 end
assert(mf.SummonElemental(pl,"Dark"))
local lich,old=mf.GetActiveSummon(pl)
assert(lich.Attack1.Missile==11 and lich.Attack1.Type==10 and lich.Attack1.DamageAdd==old.Stats.Add)
lich.AIState=const.AIState.RangedAttack
assert(mf.ScaleSummonRangedRecovery(old.Index,lich["?ptr"],250)==250)
pl.RecoveryDelay=0
assert(mf.UseSummonCommand(pl,"Empower"))
assert(mf.ScaleSummonRangedRecovery(old.Index,lich["?ptr"],250)==200)
assert(mf.ScaleSummonRangedRecovery(old.Index,0,250)==250)
Game.Time=old.Empower.Until
events.Tick()
assert(mf.ScaleSummonRangedRecovery(old.Index,lich["?ptr"],250)==250)
assert(lich.Attack1.Missile==11 and lich.Attack1.DamageAdd==old.Stats.Add)
old.Stats.SummonTier,old.Stats.Power=nil,nil -- pre-5.4D record
legendary=dark
lich.Attack1.Missile=0 -- an active Lich saved before ranged support
events.AfterLoadMap()
assert(lich.Id==289 and mf.GetActiveSummonInfo(pl).SummonTier==4 and mf.GetSummonStats(pl,"Dark").Id==566)
assert(lich.Attack1.Missile==11 and lich.Attack1.DamageAdd==old.Stats.Add)

-- A record with no saved baseline retains its creature and live attack stats.
local oldStats=old.Stats
old.Stats=nil
lich.FullHP,lich.HP=1870,935
events.AfterLoadMap()
assert(lich.Id==289 and lich.HP==468 and lich.FullHP==935 and lich.Attack1.DamageAdd==oldStats.Add)
assert(old.Stats==nil and mf.GetActiveSummonInfo(pl).SummonTier==nil)
lich.HP,old.Stats=935,oldStats

-- Exercise the production artwork selection and tooltip with mocked drawing.
local file=assert(io.open("General/MMMWE_SummoningPage.lua","rb"))
local source=file:read("*a")
file:close()
local first=assert(source:find("local SCHOOLS",1,true))
local last=assert(source:find("local function drawPage",first,true))
local drawn={}
local env=setmetatable({MF=mf, Tx=function(s) return s end, opened={Artwork=true},
 Mouse={GetPos=function() return 150,230 end}, EXIT_W=50, TAB_X=591, SCREEN_H=480,
 inRect=function(x,y,l,t,w,h) return x>=l and x<l+w and y>=t and y<t+h end,
 bitmapSize=function(p) return p[3],p[4] end, RGB=function() return 0 end,
 clipped=function(_,_,_,_,fn) fn() end, opaque=function() end,
 text=function(s) drawn[#drawn+1]=s end}, {__index=_G})
local loadArtwork,drawArtworkPage,artwork=setfenv(assert(loadstring(source:sub(first,last-1)
 .."return loadArtwork, drawArtworkPage, ARTWORK")),env)()
env.icon=function(name)
 local i=tonumber(name:sub(5,6))
 return {i,name:sub(7),artwork[i][4],artwork[i][5]}
end
local context={Player=pl}
pl.SP=64
pl.RecoveryDelay=0
local icons,infos=loadArtwork(context)
assert(icons[6][2]=="b" and infos.Dark.Info.Cost==65)
pl.SP=65
icons,infos=loadArtwork(context)
assert(icons[6][2]=="a")
drawArtworkPage(context,icons,infos)
assert(drawn[1]:find("Legendary",1,true) and drawn[1]:find("65 SP",1,true))
assert(drawn[2]:find("Doom Knight",1,true) and drawn[2]:find("108.0 min",1,true))

local overlayFile=assert(io.open("Global/MMMWE_SummonDisplay.lua","rb"))
local overlay=overlayFile:read("*a")
overlayFile:close()
first=assert(overlay:find("local function collectRows",1,true))
last=assert(overlay:find("local function hide",first,true))
Party[0]=pl
local overlayEnv=setmetatable({MF=mf, Tx=env.Tx, damageNames={[10]="Dark"},
 GOLD=1, WHITE=2, hpColor=function() return 2 end,
 duration=function(t) return tostring(t) end}, {__index=_G})
local collectRows=setfenv(assert(loadstring(overlay:sub(first,last-1).."return collectRows")),overlayEnv)()
local rows,key=collectRows()
assert(rows[1][1][1][1]=="Monster 289" and not key:find("Legendary",1,true))
local snapshot=mf.GetActiveSummonInfo
mf.GetActiveSummonInfo=function()
 local info=snapshot(pl)
 info.CreatureName,info.SummonTier="Doom Knight",5
 return info
end
rows,key=collectRows()
assert(rows[1][1][1][1]=="Doom Knight (Legendary)" and key:find("Legendary",1,true))
mf.GetActiveSummonInfo=snapshot

-- Current mastery applies only to Sacrifice's skill term, even on an old Lich.
mf.MonsterResistanceMultiplier=function() return 1 end
local queued
mf.QueueSummonSacrifice=function(...) queued={...}; return true end
local target=Map.Monsters.count
Map.Monsters[target]={HP=50,Ally=0,AIState=1,Hostile=true,X=10,Y=0,Z=0,["?ptr"]=9000}
Map.Monsters.count=target+1
pl.SP,pl.RecoveryDelay=50,0
assert(mf.GetSummonCommandInfo(pl,"Sacrifice").Damage==867)
legendary=const.Skills.Fire
assert(mf.GetSummonCommandInfo(pl,"Sacrifice").Damage==787)
legendary=dark
assert(mf.UseSummonCommand(pl,"Sacrifice") and pl.SP==40 and pl.HP==60)
assert(queued[1]==7 and queued[2][1]==target and queued[3]==867 and queued[4]=="Dark")
assert(effects[#effects][1]=="Sacrifice" and effects[#effects][2]==289 and effects[#effects][3]=="Dark")

-- Combat Level is a spawn snapshot for each school and tier.
pl.LevelBase=1
for _,school in ipairs(schools) do
 local skill=const.Skills[school]
 for tier=1,5 do
  pl.Skills[skill]=math.min(tier,4)*100+15
  legendary=tier==5 and skill or nil
  local t=assert(mf.GetSummonStats(pl,school))
  assert(t.Level==1 and t.CombatLevel==1+math.floor(15*tier/4) and t.Power==15*tier)
 end
end
pl.LevelBase=250
assert(mf.GetSummonStats(pl,"Dark").CombatLevel==255)

local accuracy, signaturesOK,hookCount=nil,true,0
local melee
local bytes={
 [0x438E6A]=string.char(0xE8,0x32,0xC9,0xFE,0xFF),
 [0x42586E]=string.char(0x0F,0xB6,0x4E,0x34,0x8D,0x4C,0x4B,0x0A,0x99,0xF7,0xF9),
 [0x404091]=string.char(0x89,0x83,0x84,0,0,0),
}
local frame=100
mem={u4={},i4={[frame+0x0C]=0},
 string=function(addr,n,binary)
  assert(binary and #bytes[addr]==n)
  return addr==0x42586E and not signaturesOK and "" or bytes[addr]
 end,
 autohook=function(addr,fn)
  if addr==0x425872 then accuracy,hookCount=fn,hookCount+1
  else assert(addr==0x404091); melee=fn end
 end}
events.GameInitialized2()
assert(accuracy and hookCount==1)
pl.LevelBase,pl.SP,pl.RecoveryDelay=1,100,0
legendary=const.Skills.Light
assert(mf.SummonElemental(pl,"Light"))
local light,saved=mf.GetActiveSummon(pl)
local info=mf.GetActiveSummonInfo(pl)
assert(info.NativeMonsterLevel==1 and info.CombatLevel==19 and info.Power==75)
local maxHP,armor,dice,expires=light.FullHP,light.ArmorClass,light.Attack1.DamageDiceCount,saved.Until
pl.LevelBase,pl.Skills[legendary],legendary=50,420,nil
events.AfterLoadMap()
assert(mf.GetActiveSummonInfo(pl).CombatLevel==19)
assert(light.Level==1 and light.FullHP==maxHP and light.ArmorClass==armor
 and light.Attack1.DamageDiceCount==dice and saved.Until==expires)
Map.IsOutdoor=function() return true end
templates[243]={Name="Greater Light Elemental",AttackRecovery=80}
mf.SetSummonAccuracyDiagnostics(true)

local function hit(action,ret,ptr,random)
 mem.u4[frame+4],mem.u4[frame+0x10]=ret,action
 local cpu={ebp=frame,esi=ptr,ecx=light.Level,eax=random,ebx=40,edx=600}
 accuracy(cpu)
 assert(cpu.eax==random and cpu.ebx==40 and cpu.edx==600 and light.Level==1)
 return cpu.ecx
end
local ptr=light["?ptr"]
assert(hit(0,0x438E6F,ptr,1)==19)
assert(hit(0,0x438E6F,ptr,50)==19) -- same action for direct and projectile Attack 1
assert(hit(1,0x438E6F,ptr,50)==19)
assert(hit(2,0x438E6F,ptr,50)==1 and hit(0,0x438E70,ptr,50)==1 and hit(0,0x438E6F,0,50)==1)
local diag=mf.SummonInfo(pl)
assert(diag:find("Saved Combat Level: 19; effective summoning power: 75",1,true))
assert(diag:find("Accuracy hook: installed",1,true))
assert(diag:find("effective AC 40, roll 51/88 + 0: passed",1,true))
mem.i4[frame+0x0C]=9
assert(hit(0,0x438E6F,ptr,39)==19)
assert(mf.SummonInfo(pl):find("roll 40/88 + 9: passed",1,true))

saved.Stats.CombatLevel=nil -- old record with a Legendary spawn baseline
assert(hit(0,0x438E6F,ptr,50)==19)
saved.Stats.SummonTier,saved.Stats.Power=nil,nil -- old native tier only
assert(hit(0,0x438E6F,ptr,50)==16 and mf.GetActiveSummonInfo(pl).Power==60)
saved.Stats=nil -- no reliable power or native baseline
assert(hit(0,0x438E6F,ptr,50)==1 and mf.GetActiveSummonInfo(pl).CombatLevel==1)
mf.SetSummonAccuracyDiagnostics(false)
assert(not mf.SummonInfo(pl):find("Last hit roll",1,true))
local observed
mf.ObserveSummonProjectileRoll=function(d,result) assert(d==saved); observed=result end
assert(hit(0,0x438E6F,ptr,1)==1 and observed==false)
assert(hit(0,0x438E6F,ptr,45)==1 and observed==true)
mf.ObserveSummonProjectileRoll=nil
signaturesOK=false
events.GameInitialized2()
assert(hookCount==1 and mf.SummonInfo(pl):find("Accuracy hook: unavailable",1,true))
assert(loadfile("General/MMMWE_SummoningPassives.lua"))()
pl.LevelBase,pl.Skills[const.Skills.Air],pl.SP,pl.RecoveryDelay=100,440,200,0
legendary=const.Skills.Air
assert(mf.GetSummonStats(pl,"Air").Passive.RecoveryMultiplier==.70)
assert(mf.SummonElemental(pl,"Air"))
local air,airRecord=mf.GetActiveSummon(pl)
local airCPU={eax=100,ebx=air["?ptr"]}
air.AIState=const.AIState.MeleeAttack
melee(airCPU)
assert(airCPU.eax==70 and air.Velocity==320)
legendary=nil
pl.RecoveryDelay=0
assert(mf.UseSummonCommand(pl,"Empower"))
airCPU.eax=100
melee(airCPU)
assert(airCPU.eax==56 and mf.GetActiveSummonInfo(pl).Passive.Tier==5)
Game.Time=airRecord.Empower.Until
events.Tick()
airCPU.eax=100
melee(airCPU)
assert(airCPU.eax==70)
pl.RecoveryDelay,pl.Skills[const.Skills.Earth]=0,440
legendary=const.Skills.Earth
assert(mf.SummonElemental(pl,"Earth"))
local earth=mf.GetActiveSummon(pl)
assert(earth.PhysResistance==140 and earth.ArmorClass==255 and earth.FullHP==1488)
legendary=nil
events.AfterLoadMap()
assert(earth.PhysResistance==140)
pl.SP,pl.RecoveryDelay=100,0
assert(mf.SummonElemental(pl,"Earth"))
assert(mf.GetActiveSummon(pl).PhysResistance==120)
print("Phase 5.4D progression, save, spellbook and overlay checks passed")
print("Phase 5.4E.2 Combat Level formula, accuracy scope and diagnostics checks passed")

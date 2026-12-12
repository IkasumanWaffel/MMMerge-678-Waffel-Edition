-- Standalone Lua 5.1. Mock native attack events without creating the overlay window.
if AppPath then return end

local MF={Text=function(s) return s end, LogInit1=function() end}
Merge={Functions=MF}
events={}
const={MonsterImmune=65000,Damage={Fire=0,Water=2,Light=9,Dark=10}}
local light={Id=243,Name="Greater Light Elemental",["?ptr"]=110}
local lich={Id=289,Name="Lich",["?ptr"]=111}
local fire={Id=75,Name="Greater Fire Elemental",["?ptr"]=112}
local ordinary={Id=75,Name="Greater Fire Elemental",["?ptr"]=113}
local tree={Id=981,Name="Tree",HP=100,Ally=0,["?ptr"]=115}
local pl={Name="Chandra",GetSlot=function() return 0 end}
Map={Name="woods.odm",Monsters={count=5,[0]=light,[1]=lich,[2]=fire,[3]=ordinary,[4]=tree}}
Party={Players={[0]=pl}}
local nativeStatus
Game={ShowStatusText=function(text) nativeStatus=text end}
mem={dll={},u4={},StaticAlloc=function() return 100 end}
local live={[0]={School="Light"},[1]={School="Dark"},[2]={School="Fire"}}
MF.GetSummonRangedSource=function(i)
    if live[i] then return Map.Monsters[i],live[i] end
end
local attacker
function WhoHitMonster() return attacker,4 end
local file=assert(io.open("Global/MMMWE_CombatLog.lua","rb"))
local code=file:read("*a")
file:close()
local init=assert(code:find("-- INITIALIZATION",1,true))
local time=0
local env=setmetatable({os={clock=function() return time end}},{__index=_G})
local flush=setfenv(assert(loadstring(code:sub(1,init-1).."return checkDamageFlush")),env)()

local function latest()
    local messages=MMStatusOverlay.messages
    return messages and messages[0]
end
local function hit(i, kind, amount, object, duplicate, bane, action)
    attacker={Monster=Map.Monsters[i],MonsterIndex=i,MonsterAction=action or 0,Object=object,
        ObjectIndex=object and object.Index,SummonUndeadBane=bane}
    local event={Caller=0x438F1B,MonsterIndex=4,Monster=tree,DamageKind=kind,Result=100}
    events.CalcDamageToMonster(event)
    if duplicate then events.CalcDamageToMonster(event) end
    tree.HP=tree.HP-amount
    events.AfterMonsterAttacked({MonsterIndex=4},attacker)
    events.AfterMonsterAttacked({MonsterIndex=4},attacker)
end

hit(0,9,17,{},true)
assert(latest().text=="Greater Light Elemental hits Tree for 17 Light damage" and latest().damageKind==9)
assert(MMStatusOverlay.messages[1]==nil)
hit(2,0,9)
assert(latest().text=="Greater Fire Elemental hits Tree for 9 Fire damage" and latest().damageKind==0)
tree.DarkResistance=65000
hit(1,10,0,{})
assert(latest().text=="Tree is immune to Dark damage" and latest().damageKind==10)
tree.DarkResistance=200
local previous=latest()
hit(1,10,0,{})
assert(latest()==previous,"nonimmune zero damage is not an immunity")
hit(3,0,6)
assert(latest()==previous,"unregistered monster must not log")
attacker={Monster=light,MonsterIndex=0,MonsterAction=0}
events.AfterMonsterAttacked({MonsterIndex=4},attacker)
assert(latest()==previous,"native misses never reached the damage event")

-- A lethal roll of 100 against 3 remaining HP logs 3 HP removed.
tree.HP=3
hit(1,10,100,{})
assert(latest().text=="Lich hits Tree for 3 Dark damage" and latest().damageKind==10)
tree.HP=100
attacker={Monster=light,MonsterIndex=0,MonsterAction=0}
events.CalcDamageToMonster({Caller=0x438F1B,MonsterIndex=4,Monster=tree,DamageKind=9,Result=10})
local otherTree={Id=982,Name="Another tree",NameId=1,HP=20,Ally=0,["?ptr"]=115}
Map.Monsters[4]=otherTree
previous=latest()
events.AfterMonsterAttacked({MonsterIndex=4},attacker)
assert(latest()==previous,"replaced slot must not be reported")
Map.Monsters[4]=tree

MF.ReportSacrificeOutcome("Tree",0,182,false)
assert(latest().text=="Sacrifice hits Tree for 182 Fire damage" and latest().damageKind==0)
attacker=nil
events.CalcDamageToMonster({Player=pl,MonsterIndex=4,DamageKind=0,Result=12})
events.CalcDamageToMonster({Player=pl,MonsterIndex=4,DamageKind=9,Result=7,IsSecondary=true})
time=1
flush()
assert(latest().text=="Chandra hits Tree for 19 damage (12 Fire, 7 Light (enchant))")
hit(0,9,10,{},false,true)
assert(latest().text=="Greater Light Elemental hits Tree for 10 Light damage (Undead Bane)")
MF.ReportSummonPassive("Dark","Lich","Tree",6)
assert(latest().text=="Lich restores 6 HP with Life Drain on Tree" and latest().damageKind==10)
MF.ReportSummonPassive("Water","Water Elemental","Tree")
assert(latest().text=="Water Elemental slows Tree with Chilling Touch" and latest().damageKind==const.Damage.Water)
MF.ReportSummonPassive("Fire","Fire Elemental","Tree",5)
assert(latest().text=="Fire Elemental (Burning Splash) hits Tree for 5 Fire damage" and latest().damageKind==0)
local boss="\f65095Veyla the Speaker\f00000"
MF.ReportSummonPassive("Water","Greater Water Elemental",boss)
assert(latest().text=="Greater Water Elemental slows Veyla the Speaker with Chilling Touch" and latest().damageKind==2)
MF.ReportSacrificeOutcome(boss,10,0,true)
assert(latest().text=="Veyla the Speaker is immune to Dark damage" and latest().damageKind==10)
local status="\f65095Target 65095\f00000"
Game.ShowStatusText(status)
assert(latest().text=="Target 65095" and nativeStatus==status)
previous=latest()
Game.ShowStatusText("\f00000")
assert(latest()==previous)
live[0].School="Water"
light.Name="Greater Water Elemental"
tree.HP=100
MF.GetSummonSpellImpact=function(slot, source, target)
    if slot==6 and source==0 and target==4 then return "Ice Bolt" end
end
hit(0,2,12,{Index=6},true,false,2)
assert(latest().text=="Greater Water Elemental hits Tree for 12 Water damage (Ice Bolt)" and latest().damageKind==2)
previous=latest()
hit(0,2,12,{Index=7},false,false,2)
assert(latest()==previous)
tree.WaterResistance=65000
hit(0,2,0,{Index=6},false,false,2)
assert(latest().text=="Tree is immune to Water damage" and latest().damageKind==2)
tree.WaterResistance=0
MF.GetSummonSpellImpact=function(slot, source, target)
    if slot==8 and source==0 and target==4 then return "Acid Burst" end
end
hit(0,2,21,{Index=8},true,false,3)
assert(latest().text=="Greater Water Elemental hits Tree for 21 Water damage (Acid Burst)")
print("Phase 5.4E.4 servant melee, projectile, immunity and Combat Log regressions passed")

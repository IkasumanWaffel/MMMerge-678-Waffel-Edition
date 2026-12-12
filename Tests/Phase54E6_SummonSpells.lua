-- Standalone Lua 5.1. Mock MMExtension cast and impact callbacks.
if AppPath then return end

local MF, handlers, hooks = {}, {}, {}
Merge = {Functions = MF}
events = setmetatable({AddFirst = function(name, fn)
	local list = handlers[name] or {}
	table.insert(list, 1, fn)
	handlers[name] = list
end}, {__newindex = function(_, name, fn)
	local list = handlers[name] or {}
	list[#list + 1] = fn
	handlers[name] = list
end})
local function fire(name, ...)
	for _, fn in ipairs(handlers[name]) do fn(...) end
end
const = {ObjectRefKind={Monster=3, Party=4}, AIState={Dying=4, Dead=5, Removed=11},
	Damage={Fire=0, Air=1, Water=2, Earth=3, Dark=10}}
local ids = {535, 540, 1100, 1101, 2060, 2061, 3030, 3031, 3060, 3061, 4050, 4051, 9010, 9011}
Game = {
	ObjListBin=function(_, i)
		i = (i or 0) + 1
		if ids[i] then return i, {Id=ids[i]} end
	end,
	SpellsTxt={
		[11]={Name="Incinerate",DamageType=0}, [18]={Name="Lightning Bolt",DamageType=1},
		[26]={Name="Ice Bolt",DamageType=2}, [29]={Name="Acid Burst",DamageType=2},
		[39]={Name="Blades",DamageType=3}, [90]={Name="Toxic Cloud",DamageType=10},
	},
	SpellObjId={[11]=1100,[18]=2060,[26]=3030,[29]=3060,[39]=4050,[90]=9010},
}
local signatures = {
	[0x404CC3]={0xE8,0x94,0x93,0x02,0}, [0x438471]={0x51,0x53,0x55,0x56,0x8B,0xF1},
	[0x40389B]={0x89,0x8B,0x84,0,0,0}, [0x4021A4]={0xE8,0x6A,0x29,0,0},
	[0x406EC4]={0xE8,0x4A,0xDC,0xFF,0xFF}, [0x404E56]={0xE8,0x01,0x92,0x02,0},
	[0x46AC2D]={0xE8,0x3F,0xD8,0xFC,0xFF},
	[0x403A6C]={0x89,0x83,0x84,0,0,0},
	[0x438E6F]={0x85,0xC0,0x0F,0x84,0x90,0x01,0,0},
}
mem = {u4={[1032]=11,[0x405FC7]=0x404DB9},u1={},
	string=function(addr, n, binary)
		assert(binary and #signatures[addr]==n)
		return string.char(unpack(signatures[addr]))
	end,
	hookfunction=function(addr, _, _, fn) hooks[addr]=fn end,
	hookcall=function() end, autohook=function(addr, fn) hooks[addr]=fn end,
}
for id in pairs(Game.SpellObjId) do mem.u1[0x406017+id-2]=0 end
structs = {MapObject={["?size"]=112}}
local removed = 0
Map = {
	Name="trial.odm", Objects={count=1, ["?ptr"]=2000}, Monsters={count=5},
	RemoveObject=function(index)
		assert(index==0)
		Map.Objects[index].TypeIndex=0
		removed=removed+1
	end,
}
local function monster(id, ally, hostile, ptr)
	return {Id=id, HP=100, AIState=1, Ally=ally, Hostile=hostile, NameId=0,
		Group=0, StartX=0, StartY=10, StartZ=0, ["?ptr"]=ptr, IsAgainst=function() return 0 end}
end
local source = monster(78,9999,false,3000)
local foe = monster(100,0,true,4000)
Map.Monsters[0],Map.Monsters[1]=source,foe
Map.Monsters[2],Map.Monsters[3]=monster(78,9999,true,5000),monster(101,0,false,6000)
local record = {Id=78, School="Water", Stats={School="Water", Skill=40, Mastery=4, SummonTier=5}}
local currentRecord = record
MF.GetSummonRangedSource=function(i)
	if i==0 and currentRecord then return source, currentRecord end
end
local aimKind, aimIndex = 3, 1
function GetMonsterTarget() return aimKind, aimIndex end
function JoinSkill(rank, mastery) return rank + ({0, 0x400, 0x800, 0x1000})[mastery] end
local hitAttacker, hitTarget
function WhoHitMonster() return hitAttacker, hitTarget end

assert(loadfile("General/MMMWE_SummoningRanged.lua"))()
assert(loadfile("General/MMMWE_SummoningSpells.lua"))()
local nativeCalls, ordinaryCasts = 0, 0
events.MonsterCastSpell=function(t) if not t.Handled then ordinaryCasts=ordinaryCasts+1 end end
assert(not MF.GetSummonSpellProfile(record.Stats).Eligible)
fire("GameInitialized2")
local chances = {0, 10, 15, 12, 14}
for tier=1,5 do
	local p=MF.GetSummonSpellProfile({School="Water", Skill=15, Mastery=math.min(tier,4), SummonTier=tier})
	assert(p.Id==26 and p.DamageType==2 and p.Name=="Ice Bolt" and p.SelectionChance==chances[tier])
	assert(p.Eligible==(tier>1) and p.Mastery==math.min(tier,4))
	assert(p.AlwaysHitsOnContact==(tier>1))
	assert(p.Rank==(tier==5 and 9 or tier>1 and 7 or nil))
end
assert(MF.GetSummonSpellProfile({School="Water", Skill=1, Mastery=2}).Rank==1)
assert(MF.GetSummonSpellProfile({School="Water", Skill=255, Mastery=4, SummonTier=5}).Rank==153)
assert(MF.GetSummonSpellProfile({School="Water", Skill=900, Mastery=4, SummonTier=5}).Rank==255)
assert(not MF.GetSummonSpellProfile({School="Water", Skill=20, Mastery=5}))
assert(not MF.GetSummonSpellProfile({School="Light", Skill=20, Mastery=4}))
assert(MF.GetSummonSpellProfile({School="Water", Skill=20, Mastery=4}).SelectionChance==12)
assert(not MF.GetSummonSpellProfile({School="Water", Skill=20, Mastery=3},true))
MF.ConfigureSummonSpell(source, record.Stats)
assert(source.Spell==26 and source.SpellSkill==0x1018 and source.SpellChance==14 and source.Spell2Chance==13)

local function canCast(result)
	local t={MonsterIndex=0, Spell=26, Allow=result}
	fire("CanMonsterCastSpell",t)
	return t.Allow
end
local function cast(index, objectType, action, spell)
	local t={MonsterIndex=index or 0, Spell=spell or 26,
		Skill=action==3 and source.Spell2Skill or source.SpellSkill,
		Action=action or 2, Direction={["?ptr"]=1000}, Handled=false}
	t.CallDefault=function()
		nativeCalls=nativeCalls+1
		local o={["?ptr"]=2000, Owner=3, Target=0, Type=objectType or Game.SpellObjId[t.Spell], TypeIndex=9,
			Spell=t.Spell, AttackType=2, SpellSkill=t.Skill}
		Map.Objects[0]=o
		return o
	end
	fire("MonsterCastSpell", t)
	return t.Handled
end
assert(canCast(1)==1 and canCast(0)==0)
assert(not cast(4) and ordinaryCasts==1)
for _, target in ipairs({{4,0},{3,2},{3,3}}) do
	aimKind,aimIndex=target[1],target[2]
	assert(canCast(1)==0 and cast() and nativeCalls==0)
end
aimKind,aimIndex=3,1
mem.u4[1032]=4
assert(cast() and nativeCalls==0) -- direction changed after the AI precheck
mem.u4[1032]=11
assert(cast(0,3030,3) and nativeCalls==0)
assert(cast(0,3035) and removed==1)

local hits, expectedSpell=0,"Ice Bolt"
local function nativeImpact(slot, target)
	assert(slot==0 and target==11)
	assert(MF.GetSummonSpellImpact(slot,0,1)==expectedSpell)
	assert(not MF.GetSummonSpellImpact(slot,0,2))
	local evt={MonsterIndex=1}
	fire("MonsterAttacked",evt,{Object=Map.Objects[0], ObjectIndex=slot, MonsterIndex=0})
	assert(not evt.Handled)
	hitAttacker={ObjectIndex=slot,MonsterIndex=0,MonsterAction=Map.Objects[slot].AttackType}
	hitTarget=1
	local result={eax=0}
	hooks[0x438E6F](result)
	assert(result.eax==1)
	hitAttacker.ObjectIndex=1
	result.eax=0
	hooks[0x438E6F](result)
	assert(result.eax==0)
	hitAttacker.ObjectIndex=slot
	hitAttacker.MonsterAction=0
	hooks[0x438E6F](result)
	assert(result.eax==0)
	hitAttacker,hitTarget=nil,nil
	hits=hits+1
end
local function impact(target)
	hooks[0x438471]({},nativeImpact,0,target)
end
assert(cast() and Map.Objects[0].Target==11)
impact(11)
impact(11)
assert(hits==1 and not MF.GetSummonSpellImpact(0,0,1))
for _, contact in ipairs({4,19,27,6}) do
	cast()
	impact(contact)
	impact(11)
end
assert(hits==1)

cast()
local partyEvent={}
fire("PlayerAttacked",partyEvent,{Object=Map.Objects[0],ObjectIndex=0})
assert(partyEvent.Handled)
impact(11)
cast()
fire("MonsterKilled",foe,1)
impact(11) -- even when the replacement slot has identical visible fields
cast()
currentRecord={}
impact(11)
currentRecord=record
cast()
fire("BeforeLoadMap")
impact(11)
local bypass={MonsterIndex=1}
fire("MonsterAttacked",bypass,{Object=Map.Objects[0],ObjectIndex=0,MonsterIndex=0})
assert(bypass.Handled and hits==1)

local ordinary=Map.Objects[0]
ordinary.Target=0
hooks[0x438471]({},function() hits=hits+1 end,0,11)
local player={}
fire("PlayerAttacked",player,{Object=ordinary,ObjectIndex=0})
assert(not player.Handled and hits==2)
ordinary.Owner,ordinary.Target=4,11
fire("PlayerAttacked",player,{Object=ordinary,ObjectIndex=0})
assert(not player.Handled)

local profiles = {{11,"Fire"},{18,"Air"},{39,"Earth"},{90,"Dark"},{29,"Water",3}}
for _, trial in ipairs(profiles) do
	local id, school, action = unpack(trial)
	record.Stats = {Id=school=="Dark" and 289 or 78, School=school, Skill=40, Mastery=4}
	MF.ConfigureSummonSpell(source,record.Stats)
	assert(MF.GetSummonSpellProfile(record.Stats,action==3).AlwaysHitsOnContact)
	expectedSpell = Game.SpellsTxt[id].Name
	assert(cast(0,nil,action,id))
	assert(Map.Objects[0].AttackType==(action or 2) and Map.Objects[0].Target==11)
	impact(11)
	impact(11)
end
assert(hits==7)
local outside={eax=0}
hooks[0x438E6F](outside)
assert(outside.eax==0)
assert(not MF.GetSummonSpellProfile({Id=566,School="Dark",Skill=40,Mastery=4,SummonTier=5}))
record.Stats={School="Water",Skill=40,Mastery=4,SummonTier=5}
Game.SpellObjId[29]=0
fire("GameInitialized2")
MF.ConfigureSummonSpell(source,record.Stats)
assert(source.SpellChance==25 and source.Spell2Chance==0)
MF.ConfigureSummonSpell(source,nil)
assert(source.SpellChance==0 and source.Spell2Chance==0)
Game.SpellObjId[26]=0
fire("GameInitialized2")
MF.ConfigureSummonSpell(source,record.Stats)
assert(not MF.GetSummonSpellProfile(record.Stats).Eligible and source.SpellChance==0)
print("Phase 5.4E.6 single-contact spell profiles, Spell 2, identity and save/load mocks passed")

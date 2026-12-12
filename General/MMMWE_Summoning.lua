--[[
 MMMWE_Summoning.lua - Phase 5.4E.5: Druid / custom Summoner servants.
 Install alongside the existing Phase 3 MMMWE_SummoningPage.lua in Scripts/General.
 No native spell IDs, skills, monster templates or native summons are changed.
 Console: Merge.Functions.SummonElemental(Party[0], "Earth")
          print(Merge.Functions.SummonInfo(Party[0]))
          print(Merge.Functions.SummonRangeInfo(Party[0]))
 Turn-based commands require the separate, opt-in player action adapter.
--]]
local MF = Merge.Functions
local Tx = MF.Text or function(s) return s end
local S = {
 Fire  = {Ids={73,74,75,75,75}, HP=.8, Damage=1.3, AC=.8, Speed=300, Recovery=80},
 Air   = {Ids={82,83,84,84,84}, HP=.8, Damage=1.1, AC=.9, Speed=320, Recovery=65},
 Water = {Ids={76,77,78,78,78}, HP=1, Damage=1, AC=1, Speed=260, Recovery=85},
 Earth = {Ids={79,80,81,81,81}, HP=1.6, Damage=.75, AC=1.5, Speed=180, Recovery=100},
 Light = {Ids={241,242,243,243,243}, HP=1.15, Damage=.85, AC=1.1, Speed=260, Recovery=85},
 Dark  = {Ids={397,398,269,289,566}, HP=1.1, Damage=1.15, AC=1, Speed=240, Recovery=90},
}
local COST = {20,25,35,50,65}
local NATIVE_GM, LEGENDARY_TIER = 4, 5
local RECOVERY, FOLLOW = 100, 2500
local MAX_HP = 30000
-- Installed native Druid promotion entries. Class Kind can also be used by kits.
local DRUID_STAGE = {
 [36]=0, -- Druid
 [37]=1, -- Great Druid
 [38]=2, -- Master Druid
 [40]=2, -- Arch Druid
 [42]=2, -- Warlock
}
-- Active command tuning. Time values are in game minutes.
local COMMAND = {
 Recall={Cost=0, Stage=0, Recovery=50},
 Reinforce={Cost=10, Stage=0, Recovery=100},
 Empower={Cost=15, Stage=1, Recovery=100},
 Sacrifice={Cost=10, Stage=2, Recovery=100},
 Dismiss={Cost=0, Stage=0, Recovery=0},
}
local HEAL_SHARE, EMPOWER_DAMAGE, EMPOWER_RECOVERY = .35, 1.25, .80
local SCHOOL_RECOVERY = {Fire=1.00, Air=.80, Water=1.00, Earth=1.25, Light=.95, Dark=1.00}
local EMPOWER_TIME = 5 * const.Minute
local SACRIFICE_RADIUS, SACRIFICE_HP, SACRIFICE_SKILL = 400, .50, 2
local pending

local RES = {"Fire","Air","Water","Earth","Mind","Spirit","Body","Light","Dark","Phys"}
local function earthPhysicalResistance(t)
 return MF.SummonStoneResistance and MF.SummonStoneResistance(t.Resistance,t.SummonTier or t.Mastery)
  or math.min(150,t.Resistance+30)
end
local function resistance(t,key)
 if key==t.School or key=="Mind" or (t.School=="Dark" and key=="Body") then return const.MonsterImmune end
 if t.School=="Dark" and key=="Light" then return 0 end
 if t.School=="Earth" and key=="Phys" then return earthPhysicalResistance(t) end
 return t.Resistance
end
local function registry()
 if not vars then return end
 vars.MMMWE_Summons = vars.MMMWE_Summons or {}
 return vars.MMMWE_Summons
end
local function owner(pl)
 if not pl then return end
 local pi = pl:GetIndex()
 for slot=0,Party.count-1 do
  if Party.PlayersIndexes[slot] == pi then return pi,slot end
 end
end
local function eligible(pl)
 return MF.SummoningPageEligible and MF.SummoningPageEligible(pl)
end
function MF.GetSummonNatureBond(pl)
 local class=pl and pl.Class
 local stage=DRUID_STAGE[class]
 if stage==nil or (MF.IsCustomClass and MF.IsCustomClass(class)) then return end
 return {PromotionStage=stage, BonusPercent=stage*5}
end
local function stageOf(pl)
 local class=pl.Class
 if MF.IsCustomClass and MF.IsCustomClass(class) then
  local e=Game.ClassesExtra and Game.ClassesExtra[class]
  return e and e.Step or 0
 end
 local ce=Game.ClassesExtra or (Merge.Tables and Merge.Tables.ClassesExtra)
 local inv=Merge.Tables and Merge.Tables.ClassPromotionsInv
 local stage=0
 for _=1,8 do
  local e=ce and ce[class]
  if e and e.Kind and e.Kind~=0 then return stage+(e.Step or 0) end
  local prev=inv and inv[class] and inv[class][1]
  if prev==nil or prev==class then break end
  stage=stage+1; class=prev
 end
 return stage
end
local function log(err)
 if MF.LogWarning then MF.LogWarning("Summoning: %s", tostring(err)) end
end
local function progression(pl,skillId)
 local skill,mastery=SplitSkill(pl:GetSkill(skillId))
 if skill<1 or mastery<1 or mastery>NATIVE_GM then return end
 local tier=mastery
 if mastery==NATIVE_GM and MF.IsLegendary and MF.IsLegendary(pl,skillId) then
  tier=LEGENDARY_TIER
 end
 return skill,mastery,tier
end
local function combatLevel(level,power)
 return math.min(255,level+math.floor(power/4))
end
local function savedCombatStats(d)
 local base=d.Stats
 if not base then return end
 local tier=base.SummonTier or base.Mastery
 local power=base.Power or (base.Skill and tier and base.Skill*tier)
 return base.CombatLevel or (base.Level and power and combatLevel(base.Level,power)),power
end
local function stats(pl, school)
 local s = S[school]
 if not s or not eligible(pl) then return nil, Tx"Summoning unavailable" end
 local skillId = const.Skills[school]
 local raw = pl.Skills[skillId]
 if raw == 0 then return nil, Tx"Learn the corresponding magic school first" end
 local skill, mastery, tier = progression(pl,skillId)
 if not skill then return nil, Tx"Invalid magic skill" end
 local L = math.max(1, pl.LevelBase)
 local sm = skill * tier
 local bond = MF.GetSummonNatureBond(pl)
 local classPercent = 100 + (bond and bond.BonusPercent or 0)
 local baseHP = math.floor((30+5*L+2*sm)*s.HP)
 local hp = math.min(MAX_HP,math.floor(baseHP*classPercent/100))
 local legendaryPercent = tier==LEGENDARY_TIER and 120 or 100
 local duration = math.floor((10+2*skill)*const.Minute*legendaryPercent*classPercent/10000+.5)
 local id = s.Ids[tier]
 return {School=school, Id=id, Skill=skill, Mastery=mastery, SummonTier=tier, Power=sm,
  CombatLevel=combatLevel(L,sm),
  Level=math.min(255,L), HP=hp, NatureBond=bond,
  AC=math.floor((10+.6*L+.5*sm)*s.AC),
  Dice=math.min(255,math.max(1,math.floor((1+L/10+sm/12)*s.Damage))),
  Add=math.min(255,math.floor(L/4+sm/6)), Sides=8,
  Cost=COST[tier], Duration=duration,
  Speed=s.Speed, Recovery=s.Recovery, Resistance=math.min(100,10+2*skill),
  Name=Game.MonstersTxt[id].Name}
end
function MF.GetSummonStats(pl,school)
 local t,why=stats(pl,school)
 if t and MF.GetSummonPassive then t.Passive=MF.GetSummonPassive(school,t.SummonTier) end
 if t and MF.GetSummonSpellProfile then
  t.NativeSpell=MF.GetSummonSpellProfile(t)
  t.NativeSpell2=MF.GetSummonSpellProfile(t,true)
 end
 if t and MF.GetSummonSecondaryAttack then t.SecondaryAttack=MF.GetSummonSecondaryAttack(t) end
 if t then
  t.DamageType=const.Damage[school]
  t.PrimaryMissile=MF.SummonPrimaryMissile and MF.SummonPrimaryMissile(t.Id) or 0
  t.Resistances={}
  for _,key in ipairs(RES) do t.Resistances[key]=resistance(t,key) end
 end
 return t,why
end
function MF.GetSummonProgression(school)
 local s=S[school]
 if not s then return end
 local rows={}
 for tier,id in ipairs(s.Ids) do
  rows[tier]={Tier=tier,Id=id,CreatureName=Game.MonstersTxt[id].Name,Cost=COST[tier]}
 end
 return rows
end
-- Identify only our own saved records, never scan/delete native allied elementals.
-- The Bolster loader rewrites FullHP and attack stats for ordinary monsters.
-- Ownership is the saved slot + model + party allegiance + roster summoner,
-- corroborated by the original summoned buff OR the original maximum HP.
-- Never adopt an unregistered native summon, even if it has the same model.
local function matching(pi,d)
 if not d or d.Map ~= Map.Name or type(d.Index)~="number" or d.Index < 0 or d.Index >= Map.Monsters.count then return end
 local m=Map.Monsters[d.Index]
 if m.Id ~= d.Id or m.Ally ~= 9999 or m.Summoner ~= pi*8+4
    or m.AIState == const.AIState.Removed then return end
 local expiry=m.SpellBuffs[const.MonsterBuff.Summoned].ExpireTime
 if expiry==d.Until or m.FullHP==d.HP then return m end
end
-- BeforeMonsterBolster also fires for templates (Monster=nil); leave those alone.
-- Protect only a registered live servant, not other allied monsters or templates.
function events.BeforeMonsterBolster(t)
 if not t.Monster then return end
 local r=registry()
 if not r then return end
 for pi,d in pairs(r) do
  if d.Map==Map.Name and d.Index==t.Id then
   local m=matching(pi,d)
   if m and m["?ptr"]==t.Monster["?ptr"] then t.Handled=true; return end
  end
 end
end
local function remove(m,index)
 local lifecycle=MF.SummonLifecycle or MF.SummonLifecycleDiagnostic
 if lifecycle and type(lifecycle.TrackRemoval)=="function" and index~=nil then lifecycle.TrackRemoval(m,index) end
 m.HP=0
 m.AIState=const.AIState.Removed
end
local function activeSummon(pl,r)
 local pi=owner(pl)
 local d=pi and r and r[pi]
 if not d or type(d.Until)~="number" then return end
 local m=matching(pi,d)
 if m and m.HP>0 and m.AIState~=const.AIState.Dead and m.AIState~=const.AIState.Dying and Game.Time<d.Until then return m,d end
end
function MF.GetActiveSummon(pl)
 return activeSummon(pl,registry())
end
-- Validate a native attacker against the same ownership and lifetime rules.
function MF.GetSummonRangedSource(index)
 if index<0 or index>=Map.Monsters.count then return end
 local m=Map.Monsters[index]
 local ref=m and m.Summoner
 if not ref or ref<4 or ref%8~=4 or m.Ally~=9999 then return end
 local roster=(ref-4)/8
 local r=vars and vars.MMMWE_Summons
 local d=r and r[roster]
 if not d or d.Index~=index or not matching(roster,d) then return end
 local pl=Party.PlayersArray[roster]
 local active=activeSummon(pl,r)
 if active and eligible(pl) then return active,d end
 return nil,d
end
local function summonName(m)
 local placed=Game.PlaceMonTxt
 local nameId=m.NameId
 local name=placed and nameId and nameId>0 and nameId<placed.count and placed[nameId]
 if name and name~="" then return name end
 return Game.MonstersTxt[m.Id].Name
end
-- A scalar snapshot for UI consumers. Do not initialize the save registry
-- here, and resolve the current map slot on every read.
function MF.GetActiveSummonInfo(pl)
 local m,d=activeSummon(pl,vars and vars.MMMWE_Summons)
 if not m then return end
 -- Gameplay can recover a saved servant using its original max HP. The UI
 -- waits for AfterLoadMap to restore the summon marker before showing it.
 if m.SpellBuffs[const.MonsterBuff.Summoned].ExpireTime~=d.Until then return end
 local attack=m.Attack1
 local now=Game.Time
 local empowered=d.Empower and d.Empower.Until>now
 local base=d.Stats
 local bond=base and base.NatureBond
 local combat,power=savedCombatStats(d)
 local tier=base and (base.SummonTier or base.Mastery)
 return {
  CreatureName=summonName(m), SummonerName=pl.Name, School=d.School, HP=m.HP, FullHP=m.FullHP, ArmorClass=m.ArmorClass,
  Mastery=base and base.Mastery, SummonTier=tier,
  NatureBond=bond and {PromotionStage=bond.PromotionStage, BonusPercent=bond.BonusPercent},
  Passive=MF.GetSummonPassive and MF.GetSummonPassive(d.School,tier),
  NativeSpell=MF.GetSummonSpellProfile and MF.GetSummonSpellProfile(base),
  NativeSpell2=MF.GetSummonSpellProfile and MF.GetSummonSpellProfile(base,true),
  SecondaryAttack=MF.GetSummonSecondaryAttack and MF.GetSummonSecondaryAttack(base),
  NativeMonsterLevel=m.Level, CombatLevel=combat or m.Level, Power=power,
  DamageDiceCount=attack.DamageDiceCount, DamageDiceSides=attack.DamageDiceSides,
  DamageAdd=attack.DamageAdd, DamageType=attack.Type, Remaining=d.Until-now,
  EmpowerRemaining=empowered and (d.Empower.Until-now) or nil,
 }
end
function MF.RemoveSummon(pl)
 if Game.TurnBased then return MF.UseSummonCommand(pl,"Dismiss") end
 local pi=owner(pl)
 local r=registry()
 if not pi or not r then return false end
 local m=matching(pi,r[pi])
 if m then remove(m,r[pi].Index) end
 r[pi]=nil
 return m~=nil
end
local function ready(pl,school,preview,reservation)
 if pending then return nil,Tx"A summon is already queued" end
 local pi=owner(pl)
 if not pi or not vars then return nil, Tx"Summoner is not in the party" end
 local screen=Game.CurrentScreen
 if Game.LoadingScreen or (screen==const.Screens.Game and Game.Paused)
  or (screen~=const.Screens.Game and not (preview and screen==const.Screens.SpellBook)) then
  return nil, Tx"Return to the game before summoning" end
 local t,why=stats(pl,school)
 if not t then return nil,why end
 if Game.TurnBased then
  local trial=MF.SummoningTurnBased
  if not trial or not trial.IsEnabled(school) then return nil,Tx"Summoning is real-time only" end
  local ok,reason=trial.Check(pl,school,preview,reservation)
  if not ok then return nil,reason end
 elseif not pl:IsConscious() or pl.RecoveryDelay>0 then
  if preview then return nil,Tx"The summoner is not ready" end
  return nil,pl:IsConscious() and Tx"The summoner is recovering" or Tx"The summoner is incapacitated"
 end
 if pl.SP<t.Cost then return nil, Tx"Not enough spell points" end
 return t,pi
end
local function playEffect(key,m,school)
 if MF.PlaySummoningEffect then pcall(MF.PlaySummoningEffect,key,m,school) end
end
local function syncMovement(m,school)
 local s=S[school]
 if not s then return end
 -- Native movement reads Velocity. Spawn, Bolster and frame initialization
 -- can seed it separately from MoveSpeed. Keep both base fields in sync.
 if m.MoveSpeed~=s.Speed then m.MoveSpeed=s.Speed end
 if m.Velocity~=s.Speed then m.Velocity=s.Speed end
end
local function stoneResistance(m,t)
 if t and t.Resistance then
  m.PhysResistance=earthPhysicalResistance(t)
 end
end
local function configure(m,t,pi,untilT)
 m.Level,m.FullHP,m.HP,m.ArmorClass=t.Level,t.HP,t.HP,t.AC
 m.Exp,m.Bonus,m.BonusMul=0,0,0
 m.TreasureItemPercent,m.TreasureDiceCount,m.TreasureDiceSides=0,0,0
 m.TreasureItemLevel,m.TreasureItemType=0,0
 m.SpellChance,m.Spell2Chance,m.Special=0,0,0
 if MF.ConfigureSummonSpell then MF.ConfigureSummonSpell(m,t) end
 m.Attack2Chance=0
 -- Keep servant damage. The guarded ranged module selects approved missiles.
 m.Attack1.Type=const.Damage[t.School]
 m.Attack1.Missile=MF.SummonPrimaryMissile and MF.SummonPrimaryMissile(t.Id) or 0
 m.Attack1.DamageDiceCount,m.Attack1.DamageDiceSides,m.Attack1.DamageAdd=t.Dice,t.Sides,t.Add
 if MF.ConfigureSummonSecondaryAttack then MF.ConfigureSummonSecondaryAttack(m,t) end
 syncMovement(m,t.School)
 m.AttackRecovery=t.Recovery
 m.Fly=0
 m.AIType=Game.MonstersTxt[79].AIType -- aggressive, not the Light elemental's suicidal AI
 for _,k in ipairs(RES) do m[k.."Resistance"]=resistance(t,k) end
 m.Ally,m.Group,m.Summoner=9999,0,pi*8+4
 m.Hostile,m.ShowAsHostile=false,false
 m.GuardX,m.GuardY,m.GuardZ=Party.X,Party.Y,Party.Z
 local b=m.SpellBuffs[const.MonsterBuff.Summoned]
 b.ExpireTime,b.Power,b.Skill=untilT,1,1
end
local function createServant(t,pi,commit,diagnostic,ticket)
 local r=registry()
 local oldRecord=r[pi]
 local old=matching(pi,oldRecord)
 -- Spawn at the party's validated position rather than across a wall.
 -- No treasure: SummonMonster's fifth argument must be false.
 local lifecycle=MF.SummonLifecycle
 local guarded=lifecycle and lifecycle.Available and lifecycle.Available()
 local ok,m,mi,receipt
 if diagnostic then
  ok,m,mi=pcall(diagnostic.Allocate,ticket,t.Id,Party.X,Party.Y,Party.Z,false)
 elseif guarded then
  ok,m,mi,receipt=pcall(lifecycle.Allocate,t.Id,Party.X,Party.Y,Party.Z,false)
 else
  ok,m,mi=pcall(SummonMonster,t.Id,Party.X,Party.Y,Party.Z,false)
 end
 if not ok or not m then log(m or "monster allocation failed"); return false,Tx"Unable to summon here" end
 local function discard()
  if receipt then lifecycle.Rollback(receipt)
  elseif not diagnostic or MF.SummoningTurnBased.CanRetireLifecycleProvisional(ticket) then remove(m,mi) end
 end
 if type(mi)~="number" then discard(); return false,Tx"Missing summon index" end
 local untilT=Game.Time+t.Duration
 local success,err=pcall(configure,m,t,pi,untilT)
 if not success then
  discard()
  log(err); return false,Tx"Unable to configure summon"
 end
 if (commit or diagnostic) and (r[pi]~=oldRecord or (old and not matching(pi,oldRecord))
  or (receipt and not lifecycle.Valid(receipt,m,mi))
  or (diagnostic and not MF.SummoningTurnBased.OwnsLifecycleDiagnostic(ticket,ticket.Player,diagnostic))) then
  discard()
  return false,Tx"Wait for this summoner's turn"
 end
 if commit then
  local committed,why=commit()
  if not committed then discard(); return false,why end
 end
 -- Only replace the previous servant after the new one was configured successfully.
 if old and old["?ptr"]~=m["?ptr"] then remove(old,oldRecord.Index) end
 local d={Map=Map.Name,Index=mi,Id=t.Id,HP=t.HP,Until=untilT,School=t.School,Stats=t}
 r[pi]=d
 return true,m,d
end
local function summonElemental(pl,school,reservation)
 local t,pi=ready(pl,school,false,reservation)
 if not t then return false,pi end
 local trial=Game.TurnBased and MF.SummoningTurnBased
 local spBefore=pl.SP
 local commit
 if trial then
  local why
  if not reservation then
   reservation,why=trial.Reserve(pl,school,false)
   if not reservation then return false,why end
  end
  local prepared
  prepared,why=trial.Prepare(reservation,pl,school)
  if not prepared then trial.Release(reservation); return false,why end
  commit=function()
   local current,reason=ready(pl,school,false,reservation)
   if not current then return false,reason end
   if current.Id~=t.Id or current.Power~=t.Power or current.Level~=t.Level
    or current.HP~=t.HP or current.Duration~=t.Duration then return false,Tx"Summoning requirements changed" end
   return trial.Commit(reservation,pl,school)
  end
 end
 local ok,m,d=createServant(t,pi,commit)
 if not ok then
  if trial then trial.Release(reservation) end
  return false,m
 end
 pl.SP=pl.SP-t.Cost
 local function present()
  Game.ShowStatusText(string.format(Tx"%s summons %s",pl.Name,t.Name))
  playEffect("Summon",m)
 end
 if trial then trial.Finish(reservation,pl,RECOVERY,spBefore,
  string.format("summon=%d index=%d expires=%.0f",d.Id,d.Index,d.Until),present)
 else
  pl:SetRecoveryDelay(RECOVERY)
  present()
 end
 return true,t
end
function MF.SummonElemental(pl,school)
 return summonElemental(pl,school)
end

function MF.RunSummonLifecycleOperation(pl,key,diagnostic,ticket)
 local trial=MF.SummoningTurnBased
 if not trial or not trial.OwnsLifecycleDiagnostic(ticket,pl,diagnostic) then return false end
 if not eligible(pl) then return false,Tx"Summoning unavailable" end
 if key=="Dismiss" then
  local m,d=activeSummon(pl,vars and vars.MMMWE_Summons)
  if not m then return false,Tx"No active servant" end
  remove(m,d.Index)
  vars.MMMWE_Summons[ticket.Roster]=nil
  return true,d
 end
 local t,why=stats(pl,key)
 if not t then return false,why end
 if pl.SP<t.Cost then return false,Tx"Not enough spell points" end
 local ok,m,d=createServant(t,ticket.Roster,nil,diagnostic,ticket)
 if not ok then return false,m end
 return true,d
end
-- Stats is the immutable spawn baseline. AttackRecovery is a live countdown,
-- not a template interval; never capture or restore it as an Empower stat.
local function empoweredAdd(base)
 local average=base.Dice*(base.Sides+1)/2+base.Add
 local bonus=math.max(1,math.floor(average*(EMPOWER_DAMAGE-1)+.5))
 return math.min(255,base.Add+bonus)
end
local function applyEmpowerDamage(m,d)
 local base=d.Stats
 if not base then return end
 m.Attack1.DamageDiceCount=base.Dice
 m.Attack1.DamageDiceSides=base.Sides
 m.Attack1.DamageAdd=empoweredAdd(base)
 if MF.ConfigureSummonSecondaryAttack then MF.ConfigureSummonSecondaryAttack(m,base) end
end
local function restoreEmpower(m,d)
 if not d.Empower then return end
 local base=d.Stats
 if base then
  m.Attack1.DamageDiceCount=base.Dice
  m.Attack1.DamageDiceSides=base.Sides
  m.Attack1.DamageAdd=base.Add
  if MF.ConfigureSummonSecondaryAttack then MF.ConfigureSummonSecondaryAttack(m,base) end
 end
 d.Empower=nil
 -- Let the current attack countdown finish naturally.
end
local function empower(m,d)
 d.Empower={Until=Game.Time+EMPOWER_TIME}
 applyEmpowerDamage(m,d)
end
-- MM8.exe: melee attack setup (AIState=2 at 0x40403A), then native
-- cooldown assignment at 0x404091: mov [ebx+84h],eax.
-- Change EAX exactly once before the write, only for our live servants.
-- Fail closed if another patch has changed the instruction.
local recoveryHook=false
local recoveryHookDetail="not initialized"
local function recoveryMultipliers(d)
 local empowered=d.Empower and Game.Time<d.Empower.Until
 local school=SCHOOL_RECOVERY[d.School] or 1
 if d.School=="Air" and MF.SummonSwiftnessMultiplier then
  local base=d.Stats
  school=MF.SummonSwiftnessMultiplier(base and (base.SummonTier or base.Mastery))
 end
 return school, empowered and EMPOWER_RECOVERY or 1
end
local function scaledRecovery(d,raw,key)
 local school,empower=recoveryMultipliers(d)
 local adjusted=math.min(0x7FFFFFFF,math.max(1,math.floor(raw*(school*empower)+.5)))
 d[key]={Native=raw,Applied=adjusted,SchoolMultiplier=school,
  EmpowerMultiplier=empower,Empowered=empower~=1}
 return adjusted
end
function MF.ScaleSummonRangedRecovery(index,ptr,raw,secondary)
 if raw<=0 or raw>=0x80000000 or Game.TurnBased or Game.LoadingScreen then return raw end
 local m,d=MF.GetSummonRangedSource(index)
 local state=secondary and const.AIState.RangedAttack2 or const.AIState.RangedAttack
 if m and m["?ptr"]==ptr and m.AIState==state then
  if secondary then
   local profile=MF.GetSummonSecondaryAttack and MF.GetSummonSecondaryAttack(d.Stats)
   if not profile or not profile.Eligible then return raw end
   if MF.ObserveSummonSecondarySetup then MF.ObserveSummonSecondarySetup(d) end
  end
  return scaledRecovery(d,raw,"LastRangedRecovery")
 end
 return raw
end
local function meleeRecovery(ptr,raw)
 if raw<=0 or Game.TurnBased or Game.LoadingScreen then return raw end
 local r=registry()
 if not r then return raw end
 for pi,d in pairs(r) do
  local m=matching(pi,d)
  if m and m["?ptr"]==ptr and m.HP>0 and Game.Time<d.Until
      and m.AIState==const.AIState.MeleeAttack then
   return scaledRecovery(d,raw,"LastMeleeRecovery")
  end
 end
 return raw
end

local accuracyHook,accuracyDetail=false,"not initialized"
local accuracyDiagnostics=false
local lastRoll=setmetatable({},{__mode="k"})
function MF.SetSummonAccuracyDiagnostics(enabled)
 accuracyDiagnostics=not not enabled
 if not accuracyDiagnostics then lastRoll=setmetatable({},{__mode="k"}) end
end
local function signed32(n)
 return n>=0x80000000 and n-0x100000000 or n
end
local function adjustAccuracy(d)
 -- 0x438E6A is the monster-vs-monster roll. Both ordinary melee and
 -- Attack 1 bolts arrive as action 0, Attack 2 as action 1.
 if mem.u4[d.ebp+4]~=0x438E6F or mem.u4[d.ebp+0x10]>1 or Game.LoadingScreen then return end
 local r=vars and vars.MMMWE_Summons
 if not r then return end
 for pi,record in pairs(r) do
  local m=matching(pi,record)
  if m and m["?ptr"]==d.esi and m.HP>0 and Game.Time<record.Until
      and m.AIState~=const.AIState.Dead and m.AIState~=const.AIState.Dying then
   local pl=Party.PlayersArray[pi]
   if not owner(pl) or not eligible(pl) then return end
   local native=d.ecx
   local combat=savedCombatStats(record)
   d.ecx=combat or native
   local observer=MF.ObserveSummonProjectileRoll
   if accuracyDiagnostics or observer then
    local ac=signed32(d.ebx)
    local rng=signed32(d.eax)
    local bonus=mem.i4[d.ebp+0x0C]
    local sides=ac+2*d.ecx+10
    if sides>0 then
     local residue=math.abs(rng)%sides
     if rng<0 then residue=-residue end
     local hit=residue+1+bonus>ac+5
     if accuracyDiagnostics then
      lastRoll[record]={Native=native,Combat=d.ecx,AC=ac,Bonus=bonus,Roll=residue+1,
       Sides=sides,Hit=hit}
     end
     if observer then observer(record,hit) end
    end
   end
   return
  end
 end
end
local function installAccuracyHook()
 local site=0x425872
 local function matches(addr,...)
  local bytes=string.char(...)
  return mem.string(addr,#bytes,true)==bytes
 end
 local ok,err=pcall(function()
  assert(matches(0x438E6A,0xE8,0x32,0xC9,0xFE,0xFF),"unexpected monster hit caller")
  assert(matches(0x42586E,0x0F,0xB6,0x4E,0x34,0x8D,0x4C,0x4B,0x0A,0x99,0xF7,0xF9),
   "unexpected native level read or roll")
  -- RNG already ran and native ECX holds the attacker's actual level.
  -- Substitute only the register read by LEA, keeping the monster live data.
  mem.autohook(site,adjustAccuracy)
 end)
 accuracyHook=ok
 accuracyDetail=ok and "verified instruction at 0x425872" or tostring(err)
 if not ok then log("Servant accuracy hook unavailable: "..accuracyDetail) end
end
function events.GameInitialized2()
 installAccuracyHook()
 local addr=0x404091
 local expected=string.char(0x89,0x83,0x84,0,0,0)
 -- Read binary instruction bytes including embedded NULs.
 local actual=mem.string(addr,6,true)
 if actual~=expected then
  local hex={}
  for i=1,#(actual or "") do hex[i]=string.format("%02X",actual:byte(i)) end
  recoveryHookDetail="unexpected bytes at 0x404091: "..table.concat(hex," ")
  log("Servant melee recovery hook unavailable: "..recoveryHookDetail)
  return
 end
 local ok,err=pcall(mem.autohook,addr,function(d)
  -- EAX is signed; negative native counters must remain unchanged.
  local raw=d.eax
  if raw>=0x80000000 then return end
  d.eax=meleeRecovery(d.ebx,raw)
 end)
 recoveryHook=ok
 recoveryHookDetail=ok and "verified instruction at 0x404091" or tostring(err)
 if not ok then log(err) end
end
local function canSacrificeWithSchool(pl,school)
 local skillId=const.Skills[school]
 if not skillId then return false end
 local rank,mastery=SplitSkill(pl.Skills[skillId] or 0)
 return rank>0 and mastery==NATIVE_GM
end
local function sacrificeDamage(pl,m,d)
 local skill,_,tier=progression(pl,const.Skills[d.School])
 local power=skill and skill*tier or 0
 return math.max(1,math.floor(m.HP*SACRIFICE_HP+power*SACRIFICE_SKILL))
end
-- IsAgainst is the engine's aggression relation (0..4), unlike the
-- transient Hostile bit. Consider enemies of the party OR of this servant.
-- Do not target party allies, dead/removed actors or the servant itself.
local function aggression(foe, other)
 local ok,value=pcall(function()
  if other then return foe:IsAgainst(other) end
  return foe:IsAgainst()
 end)
 return ok and type(value)=="number" and value or 0
end
local function targetGeometry(m,foe)
 local dx,dy=foe.X-m.X,foe.Y-m.Y
 -- Distance between body volumes: overlapping vertical intervals have zero gap.
 local dz=math.max(0,foe.Z-(m.Z+math.max(0,m.BodyHeight or 0)),m.Z-(foe.Z+math.max(0,foe.BodyHeight or 0)))
 local r=SACRIFICE_RADIUS+math.max(0,m.BodyRadius or 0)+math.max(0,foe.BodyRadius or 0)
 return math.sqrt(dx*dx+dy*dy+dz*dz),r
end
local function sacrificeTargets(m, diagnostic, turnBased)
 local targets, rows={},{}
 for i=0,Map.Monsters.count-1 do
  local foe=Map.Monsters[i]
  if foe["?ptr"]~=m["?ptr"] and foe.HP>0 and foe.Ally~=9999
      and foe.AIState~=const.AIState.Removed and foe.AIState~=const.AIState.Dead
      and foe.AIState~=const.AIState.Dying
      and (not turnBased or MF.IsLiveSacrificeTarget(foe)) then
   local distance,r=targetGeometry(m,foe)
   -- Avoid calling the native relation routine for distant monsters every UI frame.
   if distance<=r or diagnostic then
    local party,servant=aggression(foe),aggression(foe,m)
    local hostile=foe.Hostile or party>0 or servant>0
    if hostile and distance<=r then targets[#targets+1]=i end
    if diagnostic then rows[#rows+1]={Index=i,Id=foe.Id,Distance=distance,Radius=r,Hostile=foe.Hostile,Party=party,Servant=servant,Target=hostile and distance<=r} end
   end
  end
 end
 return targets,rows
end
function MF.SummonRangeInfo(pl)
 local m=MF.GetActiveSummon(pl)
 if not m then return "No active Summoner servant" end
 local targets,rows=sacrificeTargets(m,true)
 table.sort(rows,function(a,b) return a.Distance<b.Distance end)
 local out={string.format("Sacrifice: %d target(s); servant at %d,%d,%d",#targets,m.X,m.Y,m.Z)}
 for i=1,math.min(12,#rows) do
  local v=rows[i]
  out[#out+1]=string.format("[%d] ID %d dist %.0f / %.0f Hostile=%s Party=%d Servant=%d target=%s",v.Index,v.Id,v.Distance,v.Radius,tostring(v.Hostile),v.Party,v.Servant,tostring(v.Target))
 end
 return table.concat(out,"\n")
end
local function commandInfo(pl,key,reservation)
 local a=COMMAND[key]
 if not a or not eligible(pl) or not owner(pl) then return nil,Tx"Summoning unavailable" end
 local t={Cost=a.Cost,Stage=a.Stage,Recovery=a.Recovery,Unlocked=stageOf(pl)>=a.Stage}
 local m,d=activeSummon(pl,vars and vars.MMMWE_Summons)
 local trial,turnReady,turnReason=MF.SummoningTurnBased
 t.TurnBasedTrial=trial and trial.IsEnabled(key)
 if Game.TurnBased then
  if trial and m and t.Unlocked then turnReady,turnReason=trial.Check(pl,key,true,reservation) end
 end
 if not t.Unlocked then t.Reason=Tx"Requires promotion"
 elseif not m then t.Reason=Tx"No active servant"
 elseif Game.TurnBased and not turnReady then t.Reason=turnReason or Tx"Real-time only"
 elseif not pl:IsConscious() or pl.RecoveryDelay>0 then t.Reason=Tx"Summoner not ready"
 elseif pl.SP<a.Cost then t.Reason=Tx"Not enough spell points"
 elseif key=="Sacrifice" and not canSacrificeWithSchool(pl,d.School) then
  t.Reason=Tx"Requires Grandmaster in the servant's magic school"
 elseif key=="Reinforce" and m.HP>=m.FullHP then t.Reason=Tx"Servant already at full HP"
 elseif Game.TurnBased and key=="Empower"
  and (not d.Stats or not d.Stats.Dice or not d.Stats.Sides or not d.Stats.Add) then
  t.Reason=Tx"Servant base damage is unavailable"
 elseif Game.TurnBased and key=="Recall" then
  local safe,reason=trial.CanRecall(m,d.Index)
  if not safe then
   t.RecallBlock=reason
   t.Reason=Tx"Wait for the servant to finish its action"
  end
 elseif key=="Sacrifice" and not Game.TurnBased and (not MF.QueueSummonSacrifice or not MF.MonsterResistanceMultiplier) then
  t.Reason=Tx"Sacrifice is currently unavailable"
 end
 if key=="Reinforce" then t.HealShare=HEAL_SHARE end
 if key=="Empower" then t.Duration,t.RecoveryMultiplier=EMPOWER_TIME,EMPOWER_RECOVERY end
 if key=="Sacrifice" then t.Radius=SACRIFICE_RADIUS end
 if m then
  if key=="Reinforce" then
   t.HP,t.FullHP=m.HP,m.FullHP
   t.Heal=math.min(m.FullHP-m.HP,math.max(1,math.floor(m.FullHP*HEAL_SHARE)))
  end
  if key=="Empower" then
   t.Empowered=d.Empower and Game.Time<d.Empower.Until or false
   local base=d.Stats
   if base and base.Dice and base.Sides and base.Add then
    t.BaseAttack={Dice=base.Dice,Sides=base.Sides,Add=base.Add}
    t.EmpoweredAttack={Dice=base.Dice,Sides=base.Sides,Add=empoweredAdd(base)}
   end
   if t.Empowered then t.Remaining=d.Empower.Until-Game.Time end
  end
  if key=="Sacrifice" then
   local checkTurnTargets=Game.TurnBased and type(MF.IsLiveSacrificeTarget)=="function"
   t.Damage=sacrificeDamage(pl,m,d); t.Targets=#sacrificeTargets(m,false,checkTurnTargets)
   t.DamageType=const.Damage[d.School]
   if t.Targets==0 and not t.Reason then t.Reason=Tx"No hostile monsters in range" end
  end
 end
 t.Usable=not t.Reason
 return t
end
function MF.GetSummonCommandInfo(pl,key) return commandInfo(pl,key) end
function MF.GetSummonRecallDiagnostics(pl)
 local trial=MF.SummoningTurnBased
 if not trial then return end
 local m,d=activeSummon(pl,vars and vars.MMMWE_Summons)
 local school=d and S[d.School]
 return trial.RecallDiagnostics(m,d and d.Index,owner(pl),school and school.Speed)
end
function MF.SummonRecallInfo(pl)
 local info=MF.GetSummonRecallDiagnostics(pl)
 if info then return MF.SummoningTurnBased.FormatRecallDiagnostics(info) end
end
local function logRecallRefusal(pl,key,route,why)
 local trial=MF.SummoningTurnBased
 if key~="Recall" or not Game.TurnBased or not trial or not trial.RecallDiagnosticsEnabled() or not MF.LogInfo then return end
 pcall(function() MF.LogInfo("Summoning TB Recall %s refused: %s | %s",route,why,MF.SummonRecallInfo(pl)) end)
end

local function turnBasedSacrifice(pl,reservation,trial)
 local key="Sacrifice"
 local why
 if not reservation then
  reservation,why=trial.Reserve(pl,key,false)
  if not reservation then return false,why end
 end
 local ok
 ok,why=trial.Prepare(reservation,pl,key)
 if not ok then trial.Release(reservation); return false,why end

 local lifecycle=MF.SummonLifecycle
 local called,plan,refusal=pcall(function()
  local info,reason=commandInfo(pl,key,reservation)
  if not info or not info.Usable then return nil,info and info.Reason or reason end
  local m,d=MF.GetActiveSummon(pl)
  if not m or not lifecycle.CanTrackRemoval(m,d.Index) then return nil,Tx"No active servant" end
  local targets=sacrificeTargets(m,false,true)
  if #targets==0 then return nil,Tx"No hostile monsters in range" end
  local origin={X=m.X,Y=m.Y,Z=m.Z,BodyHeight=m.BodyHeight,BodyRadius=m.BodyRadius}
  local hp=m.HP
  local function inRange(foe)
   local distance,radius=targetGeometry(origin,foe)
   return distance<=radius
  end
  local raw=sacrificeDamage(pl,m,d)
  local blast=MF.PrepareSummonSacrifice(reservation.Roster,targets,raw,d.School,d.Index,inRange)
  if not blast then return nil,Tx"Sacrifice is currently unavailable" end
  local name=summonName(m)
  if not MF.ValidatePreparedSacrifice(blast,m) then return nil,Tx"No hostile monsters in range" end
  local current,record=MF.GetActiveSummon(pl)
  if record~=d or not current or current["?ptr"]~=m["?ptr"] or current.HP~=hp
   or current.X~=origin.X or current.Y~=origin.Y or current.Z~=origin.Z
   or current.BodyRadius~=origin.BodyRadius or current.BodyHeight~=origin.BodyHeight
   or not canSacrificeWithSchool(pl,d.School) or stageOf(pl)<info.Stage or pl.SP<info.Cost
   or sacrificeDamage(pl,current,d)~=raw or not lifecycle.CanTrackRemoval(current,d.Index) then
   return nil,Tx"Summoning requirements changed"
  end
  return {Monster=m,Record=d,Registry=vars.MMMWE_Summons,Blast=blast,Info=info,
   SP=pl.SP,HP=hp,Raw=raw,Targets=#targets,Name=name}
 end)
 if not called or not plan then
  trial.Release(reservation)
  if not called then
   if MF.LogWarning then pcall(MF.LogWarning,"Summoning TB Sacrifice preparation failed: %s",tostring(plan)) end
   return false,Tx"Sacrifice is currently unavailable"
  end
  return false,refusal
 end
 ok,why=trial.Commit(reservation,pl,key)
 if not ok then trial.Release(reservation); return false,why end

 local m,d=plan.Monster,plan.Record
 local function current() return trial.IsCurrentSacrifice(reservation) end
 local success,err=pcall(function()
  local retirement=assert(lifecycle.TrackRemoval(m,d.Index),"source retirement unavailable")
  -- The allocator retains the slot while native references still exist.
  m.HP,m.AIState=0,const.AIState.Removed
  plan.Registry[reservation.Roster]=nil
  pl.SP=plan.SP-plan.Info.Cost
  local trace=MF.SummonActionTrace
  if trace and trace.RetireServant then trace.RetireServant(d.Index,d) end
  playEffect(key,m,d.School)
  pcall(function() Game.ShowStatusText(string.format(Tx"%s sacrifices %s",pl.Name,plan.Name)) end)
  assert(MF.ResolveTurnBasedSacrifice(plan.Blast,current,retirement),"blast context invalidated")
 end)
 if not success then
  trial.FailCommittedSacrifice(reservation,err)
  return true,plan.Info
 end
 trial.Finish(reservation,pl,plan.Info.Recovery,plan.SP,
  string.format("source=%d index=%d sourceHP=%d raw=%d targets=%d",d.Id,d.Index,plan.HP,plan.Raw,plan.Targets),
  function() end)
 return true,plan.Info
end

local function useSummonCommand(pl,key,reservation)
 if Game.CurrentScreen~=const.Screens.Game or Game.LoadingScreen or Game.Paused then
  return false,Tx"Return to the game before commanding a servant"
 end
 if Game.TurnBased and pending then return false,Tx"A summon or command is already queued" end
 local t,why=commandInfo(pl,key,reservation)
 if not t or not t.Usable then return false,(t and t.Reason) or why end
 if Game.TurnBased and key=="Sacrifice" then
  return turnBasedSacrifice(pl,reservation,MF.SummoningTurnBased)
 end
 local m,d=MF.GetActiveSummon(pl)
 local pi=owner(pl)
 if not m then return false,Tx"No active servant" end
 local trial,spBefore,effectDetail
 if Game.TurnBased then
  trial=MF.SummoningTurnBased
  if not reservation then
   reservation,why=trial.Reserve(pl,key,false)
   if not reservation then return false,why end
  end
  spBefore=pl.SP
  local ok
  ok,why=trial.Commit(reservation,pl,key)
  if not ok then trial.Release(reservation); return false,why end
 end
 if key=="Recall" then
  if trial then effectDetail=string.format("pos=%d/%d/%d>%d/%d/%d",m.X,m.Y,m.Z,Party.X,Party.Y,Party.Z) end
  m.X,m.Y,m.Z=Party.X,Party.Y,Party.Z
  m.GuardX,m.GuardY,m.GuardZ=Party.X,Party.Y,Party.Z
  -- Do not clear paralysis, stoning, etc. by setting Active unconditionally.
  if m.AIState==const.AIState.Pursue or m.AIState==const.AIState.Stand then m.AIState=const.AIState.Active end
 elseif key=="Reinforce" then
  local hpBefore=m.HP
  m.HP=math.min(m.FullHP,hpBefore+t.Heal)
  if trial then effectDetail=string.format("HP=%d>%d",hpBefore,m.HP) end
 elseif key=="Empower" then
  local addBefore=m.Attack1.DamageAdd
  empower(m,d)
  if trial then effectDetail=string.format("Add=%d>%d expires=%.0f",addBefore,m.Attack1.DamageAdd,d.Empower.Until) end
 elseif key=="Sacrifice" then
  local targets=sacrificeTargets(m)
  if #targets==0 then return false,Tx"No hostile monsters in range" end
  if not MF.QueueSummonSacrifice(pi,targets,t.Damage,d.School,d.Index) then return false,Tx"Damage queue unavailable" end
  local name=summonName(m)
  playEffect(key,m,d.School)
  MF.RemoveSummon(pl)
  Game.ShowStatusText(string.format(Tx"%s sacrifices %s",pl.Name,name))
 elseif key=="Dismiss" then
  if trial then
   remove(m,d.Index)
   vars.MMMWE_Summons[pi]=nil
   trial.FinishFree(reservation,function()
    playEffect(key,m)
    Game.ShowStatusText(string.format(Tx"%s: %s",pl.Name,Tx(key)))
   end)
   return true,t
  else
   playEffect(key,m)
   MF.RemoveSummon(pl)
  end
 end
 pl.SP=pl.SP-t.Cost
 if trial then
  trial.Finish(reservation,pl,t.Recovery,spBefore,effectDetail,function()
   playEffect(key,m)
   Game.ShowStatusText(string.format(Tx"%s: %s",pl.Name,Tx(key)))
  end)
  return true,t
 end
 if t.Recovery>0 then pl:SetRecoveryDelay(t.Recovery) end
 if key~="Sacrifice" then Game.ShowStatusText(string.format(Tx"%s: %s",pl.Name,Tx(key))) end
 if key~="Sacrifice" and key~="Dismiss" then playEffect(key,m) end
 return true,t
end
function MF.UseSummonCommand(pl,key)
 local ok,why=useSummonCommand(pl,key)
 if not ok then logRecallRefusal(pl,key,"activation",why) end
 return ok,why
end
function MF.RecallSummon(pl) return MF.UseSummonCommand(pl,"Recall") end
function MF.SummonInfo(pl)
 local m,d=MF.GetActiveSummon(pl)
 if not m then return "No active Summoner servant" end
 local e=d.Empower
 local attack=m.Attack1
 local base=d.Stats
 local combat,power=savedCombatStats(d)
 local school,empower=recoveryMultipliers(d)
 local last=d.LastMeleeRecovery
 local lastLine="Last melee assignment: no attack recorded"
 if last then
  if last.SchoolMultiplier and last.EmpowerMultiplier then
   lastLine=string.format("Last melee assignment: native %d x school %.2f x Empower %.2f -> applied %d",
    last.Native,last.SchoolMultiplier,last.EmpowerMultiplier,last.Applied)
  else
   lastLine=string.format("Last melee assignment (legacy): native %d -> applied %d (%s; school multiplier not recorded)",
    last.Native,last.Applied,last.Empowered and "empowered" or "normal")
  end
 end
 local lines={string.format("%s: ID %d, index %d, HP %d/%d, AC %d, %.1f minutes left",d.School,m.Id,d.Index,m.HP,m.FullHP,m.ArmorClass,(d.Until-Game.Time)/const.Minute),
  string.format("Monster level: live %d; saved spawn %s",m.Level,base and tostring(base.Level or "unknown") or "unknown"),
  string.format("Saved Combat Level: %s; effective summoning power: %s",
   combat or "unknown (uses native level)",power or "unknown"),
  "Accuracy hook: "..(accuracyHook and "installed" or "unavailable").." ("..accuracyDetail..")",
  string.format("Map: %s (%s)",Map.Name,Map.IsOutdoor() and "outdoors" or "indoors"),
  string.format("Movement: configured MoveSpeed %d; live MoveSpeed %d, Velocity %d",S[d.School] and S[d.School].Speed or m.MoveSpeed,m.MoveSpeed,m.Velocity),
  string.format("Live attack: %dd%d+%d; live cooldown remaining %d",attack.DamageDiceCount,attack.DamageDiceSides,attack.DamageAdd,m.AttackRecovery),
  string.format("Base attack: %dd%d+%d",base and base.Dice or attack.DamageDiceCount,base and base.Sides or attack.DamageDiceSides,base and base.Add or attack.DamageAdd),
  string.format("Native template AttackRecovery: %d; current school multiplier %.2f, Empower multiplier %.2f",
   Game.MonstersTxt[m.Id].AttackRecovery,school,empower),
  "Melee recovery hook: "..(recoveryHook and "installed" or "unavailable").." ("..recoveryHookDetail..")",
  lastLine,
  e and string.format("Empower: %.2f game minutes remaining",math.max(0,e.Until-Game.Time)/const.Minute) or "Empower: inactive"}
 local ranged=d.LastRangedRecovery
 if ranged then
  lines[#lines+1]=string.format("Last ranged assignment: native %d x school %.2f x Empower %.2f -> applied %d",
   ranged.Native,ranged.SchoolMultiplier,ranged.EmpowerMultiplier,ranged.Applied)
 end
 local roll=lastRoll[d]
 if roll then
  lines[#lines+1]=string.format("Last hit roll: native level %d -> %d, effective AC %d, roll %d/%d + %d: %s",
   roll.Native,roll.Combat,roll.AC,roll.Roll,roll.Sides,roll.Bonus,roll.Hit and "passed" or "missed")
 end
 lines[#lines+1]=string.format("Primary missile: %d",attack.Missile or 0)
 local spell=MF.GetSummonSpellProfile and MF.GetSummonSpellProfile(base)
 if spell then
  lines[#lines+1]=string.format("Native spell: %s, rank %s, mastery %d, chance %d%% (%s)",
   spell.Name,spell.Rank or "-",spell.Mastery,m.SpellChance,spell.Eligible and "enabled" or "disabled")
 end
 local spell2=MF.GetSummonSpellProfile and MF.GetSummonSpellProfile(base,true)
 if spell2 then
  lines[#lines+1]=string.format("Native spell 2: %s, rank %s, mastery %d, chance %d%% (%s)",
   spell2.Name,spell2.Rank or "-",spell2.Mastery,m.Spell2Chance,spell2.Eligible and "enabled" or "disabled")
 end
 local secondary=MF.GetSummonSecondaryAttack and MF.GetSummonSecondaryAttack(base)
 if secondary then
  lines[#lines+1]=string.format("Secondary attack: %s, live missile %d, object %d, chance %d%%; recovery hook %s",
   secondary.Name,m.Attack2.Missile,secondary.Object,m.Attack2Chance,secondary.RecoveryHook and "installed" or "unavailable")
  local trace=MF.GetSummonSecondaryAttackTrace and MF.GetSummonSecondaryAttackTrace(d) or {}
  lines[#lines+1]=string.format("Secondary attack: setups %d, launch attempts %d, launched %d, rejected %d%s",
   trace.Setups or 0,trace.Attempts or 0,trace.Launched or 0,trace.Rejected or 0,
   trace.LastRejection and ("; last rejection: "..trace.LastRejection) or "")
 end
 return table.concat(lines,"\n")
end
-- Queue from the virtual spellbook and execute only after native Exit completes.
function MF.IsSummoningAbilityKey(key)
 return S[key]~=nil or COMMAND[key]~=nil
end
function MF.CanAssignSummoningAbility(pl,key)
 if not owner(pl) or not eligible(pl) then return false,Tx"Summoning unavailable" end
 if S[key] then
  local t,why=stats(pl,key)
  return t~=nil,why
 end
 local command=COMMAND[key]
 if not command then return false,Tx"Unknown Summoning ability" end
 if stageOf(pl)<command.Stage then return false,Tx"Requires promotion" end
 return true
end
function MF.ActivateSummoningAbility(pl,key)
 if pending then
  local why=Tx"A summon or command is already queued"
  logRecallRefusal(pl,key,"activation",why)
  return false,why
 end
 if S[key] then return MF.SummonElemental(pl,key) end
 if COMMAND[key] then return MF.UseSummonCommand(pl,key) end
 return false,Tx"Unknown Summoning ability"
end
function MF.CancelQueuedSummon()
 if pending and pending.Ticket then MF.SummoningTurnBased.Release(pending.Ticket) end
 pending=nil
end
local function checkQueuedSummon(pl,school)
 local t,result=ready(pl,school,true)
 return t~=nil,result
end
function MF.GetSummonAvailability(pl,school)
 local ok,reason=checkQueuedSummon(pl,school)
 if ok then return true end
 return false,reason
end
function MF.GetSummonCommandAvailability(pl,key)
 local t,why=MF.GetSummonCommandInfo(pl,key)
 if pending then return false,Tx"A summon or command is already queued",t end
 return t and t.Usable or false,t and t.Reason or why,t
end
function MF.GetSummoningAbilityAvailability(pl,key)
 if S[key] then return MF.GetSummonAvailability(pl,key) end
 return MF.GetSummonCommandAvailability(pl,key)
end
function MF.QueueSummon(pl,school)
 local ok,pi=checkQueuedSummon(pl,school)
 if not ok then return false,pi end
 local reservation,why
 if Game.TurnBased then
  reservation,why=MF.SummoningTurnBased.Reserve(pl,school,true)
  if not reservation then return false,why end
 end
 pending={Owner=pi,School=school,Map=Map.Name,Dialog=Game.OODialogPtr,Ticket=reservation}
 return true
end
local function queueSummonCommand(pl,key)
 if pending then return false,Tx"A summon or command is already queued" end
 local ok,why=MF.GetSummonCommandAvailability(pl,key)
 if not ok then return false,why end
 local reservation
 if Game.TurnBased then
  reservation,why=MF.SummoningTurnBased.Reserve(pl,key,true)
  if not reservation then return false,why end
 end
 pending={Owner=owner(pl),Command=key,Map=Map.Name,Dialog=Game.OODialogPtr,Ticket=reservation}
 return true
end
function MF.QueueSummonCommand(pl,key)
 local ok,why=queueSummonCommand(pl,key)
 if not ok then logRecallRefusal(pl,key,"spellbook",why) end
 return ok,why
end
function events.Tick()
 if pending then
  if pending.Map~=Map.Name or Game.LoadingScreen then MF.CancelQueuedSummon()
  elseif Game.CurrentScreen==const.Screens.Game and not Game.Paused then
   local q=pending; pending=nil
   local pl=Party.PlayersArray[q.Owner]
   local ok,why
   if q.Ticket then
    if Game.TurnBased then
     if q.School then ok,why=summonElemental(pl,q.School,q.Ticket)
     else
      ok,why=useSummonCommand(pl,q.Command,q.Ticket)
      if not ok then logRecallRefusal(pl,q.Command,"spellbook exit",why) end
     end
    else why=Tx"Wait for this summoner's turn" end
    MF.SummoningTurnBased.Release(q.Ticket)
   elseif Game.TurnBased and MF.SummoningTurnBased and MF.SummoningTurnBased.IsEnabled(q.Command or q.School) then
    why=Tx"Real-time only"
   else ok,why=MF.ActivateSummoningAbility(pl,q.Command or q.School) end
   if not ok then Game.ShowStatusText(why) end
  elseif Game.CurrentScreen~=const.Screens.SpellBook or Game.OODialogPtr~=pending.Dialog then MF.CancelQueuedSummon() end
 end
 if Game.LoadingScreen or Game.CurrentScreen~=const.Screens.Game or Game.Paused then return end
 local r=registry()
 if not r then return end
 for pi,d in pairs(r) do
  if d.Map==Map.Name then
   local m=matching(pi,d)
   local pl=Party.PlayersArray[pi]
   if not m then r[pi]=nil
   elseif m.HP<=0 or Game.Time>=d.Until or not owner(pl) or not eligible(pl) then
    remove(m,d.Index); r[pi]=nil
   else
    if d.Empower and Game.Time>=d.Empower.Until then restoreEmpower(m,d) end
    syncMovement(m,d.School)
    m.GuardX,m.GuardY,m.GuardZ=Party.X,Party.Y,Party.Z
    local dx,dy,dz=m.X-Party.X,m.Y-Party.Y,m.Z-Party.Z
    if not Game.TurnBased and dx*dx+dy*dy+dz*dz>FOLLOW*FOLLOW then
     m.X,m.Y,m.Z=Party.X,Party.Y,Party.Z
     m.AIState=const.AIState.Active
    end
   end
  end
 end
end
function events.LeaveMap()
 MF.CancelQueuedSummon()
 local r=registry()
 if not r then return end
 for pi,d in pairs(r) do
  if d.Map==Map.Name then
   local m=matching(pi,d)
   if m then remove(m) end
   r[pi]=nil
  end
 end
end
function events.AfterLoadMap()
 MF.CancelQueuedSummon()
 -- Preserve a valid saved summon on the same map; discard stale records.
 local r=registry()
 if not r then return end
 for pi,d in pairs(r) do
  local m=matching(pi,d)
  if d.Map~=Map.Name or not m then r[pi]=nil
  elseif m.HP<=0 or Game.Time>=d.Until then remove(m); r[pi]=nil
  else
   -- If the saved servant was already bolstered before installing this fix,
   -- restore its scaled template while preserving the saved health fraction.
   if m.FullHP~=d.HP then
    local fraction=math.min(1,m.HP/math.max(1,m.FullHP))
    local t=d.Stats
    if t and t.Id==d.Id then
     local ok,err=pcall(configure,m,t,pi,d.Until)
     if not ok then log(err) end
    end
    -- Older records without a baseline still have their original maximum
    -- HP. Their other spawn stats cannot be recovered from today's skill.
    m.FullHP=d.HP
    m.HP=math.max(1,math.floor(d.HP*fraction+.5))
   end
   syncMovement(m,d.School)
   if d.School=="Earth" and MF.SummonStoneResistance then stoneResistance(m,d.Stats) end
   m.Attack1.Missile=MF.SummonPrimaryMissile and MF.SummonPrimaryMissile(m.Id) or 0
   if MF.ConfigureSummonSpell then MF.ConfigureSummonSpell(m,d.Stats)
   else m.SpellChance,m.Spell2Chance=0,0 end
   if MF.ConfigureSummonSecondaryAttack then MF.ConfigureSummonSecondaryAttack(m,d.Stats)
   else m.Attack2Chance=0 end
   local buff=m.SpellBuffs[const.MonsterBuff.Summoned]
   buff.ExpireTime,buff.Power,buff.Skill=d.Until,1,1
   if d.Empower then
    if Game.Time>=d.Empower.Until then restoreEmpower(m,d)
    else applyEmpowerDamage(m,d) end
   end
  end
 end
end

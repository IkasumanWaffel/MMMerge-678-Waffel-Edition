-- Phase 5.4E.5. Passives belong to the registered servant's saved spawn tier.
local MF = Merge.Functions
local Tx = MF.Text or function(s) return s end
local profiles = {
	Air = {Stage="A", Name="Swiftness", Description="Attacks recover faster.",
		Eligibility="Air servant attacks", RecoveryMultiplier={.80,.80,.80,.80,.70}},
	Earth = {Stage="A", Name="Stone Resilience", Description="Increases Physical resistance.",
		Eligibility="Earth servants", PhysicalResistanceBonus={30,30,30,30,50}, PhysicalResistanceCap=150},
	Light = {Stage="B", Name="Undead Bane", Description="Basic attacks deal more Light damage to Undead.",
		Eligibility="Basic attacks against Undead", DamageMultiplier={1.10,1.15,1.20,1.25,1.35}},
	Dark = {Stage="B", Name="Life Drain", Description="Heals the servant for part of the damage it deals.",
		Eligibility="Basic attacks against creatures other than Undead, Elementals or Constructs",
		HealFraction={0,.05,.10,.15,.20}},
	Water = {Stage="C", Name="Chilling Touch", Description="Damaging basic attacks can Slow their target.",
		Eligibility="Damaging basic attacks against surviving targets that fail a Water status save",
		ProcChance={0,10,15,20,25}, DurationMinutes={0,1,1.5,2,3}},
	Fire = {Stage="D", Name="Burning Splash", Description="Damaging basic attacks can splash Fire damage onto nearby enemies.",
		Eligibility="Damaging basic attacks with additional hostiles nearby",
		ProcChance={0,10,15,20,25}, SplashFraction=.30, Radius=250, MaxTargets=3},
}
local stages = {A=true,B=true,C=true,D=true}
local diagnostics, last
local installed=false
local settlementInstalled, settlementAttempted=false,false

function MF.SetSummonPassiveStage(stage, enabled)
	if stages[stage]==nil then return false end
	stages[stage]=not not enabled
	return true
end

function MF.GetSummonPassive(school, tier)
	local p=profiles[school]
	if not p or not tier or tier<1 or tier>5 then return end
	local info={Tier=tier, Stage=p.Stage, Enabled=stages[p.Stage] and (p.Stage=="A" or installed)}
	for key,value in pairs(p) do
		if type(value)=="table" then info[key]=value[tier]
		elseif key=="Name" or key=="Description" or key=="Eligibility" then info[key]=Tx(value)
		else info[key]=value end
	end
	if not stages.A and school=="Air" then info.RecoveryMultiplier=profiles.Air.RecoveryMultiplier[1] end
	if not stages.A and school=="Earth" then info.PhysicalResistanceBonus=profiles.Earth.PhysicalResistanceBonus[1] end
	return info
end

function MF.SummonSwiftnessMultiplier(tier)
	return profiles.Air.RecoveryMultiplier[stages.A and tier or 1] or profiles.Air.RecoveryMultiplier[1]
end

function MF.SummonStoneResistance(resistance,tier)
	local p=profiles.Earth
	return math.min(p.PhysicalResistanceCap,resistance+(p.PhysicalResistanceBonus[stages.A and tier or 1]
		or p.PhysicalResistanceBonus[1]))
end

function MF.SetSummonPassiveDiagnostics(enabled)
	diagnostics=not not enabled
	last=nil
end

function MF.GetSummonPassiveDiagnostics()
	local copy={Installed=installed,TurnBasedSplash=settlementInstalled}
	for k,v in pairs(last or {}) do copy[k]=v end
	return copy
end

local AI=const.AIState
local min,max,floor=math.min,math.max,math.floor
local hits=setmetatable({},{__mode="k"})
local blasts, deaths={},{}
local applyingSplash=false
local frameCall, attackList, round, phase=0x461456,0x521568,0x509C98,0x509C9C
local activeBatch
local generation, attackSerial=0,0
local function alive(m)
	return m and m.HP>0 and m.Ally~=9999
		and m.AIState~=AI.Dead and m.AIState~=AI.Dying and m.AIState~=AI.Removed
end
local function name(m)
	local names,id=Game.PlaceMonTxt,m.NameId
	local placed=names and id and id>0 and id<names.count and names[id]
	return placed and placed~="" and placed or Game.MonstersTxt[m.Id].Name
end
local function report(hit, target, amount, sourceName)
	if MF.ReportSummonPassive then
		pcall(function() MF.ReportSummonPassive(hit.School,sourceName or name(hit.Source),target,amount) end)
	end
end
local function ofKind(mon, kind)
	local value=kind and Game.IsMonsterOfKind and Game.IsMonsterOfKind(mon.Id,kind)
	return value and value~=0
end
local function canDrain(mon)
	local kinds=const.MonsterKind
	local types=const.Bolster and const.Bolster.MonsterType
	local bolster=Game.Bolster and Game.Bolster.MonstersSource
	local classification=bolster and bolster[mon.Id]
	if not kinds or not types or not Game.IsMonsterOfKind or not classification or not classification.Type
		or classification.Type==types.Unknown then return false end
	return not (ofKind(mon,kinds.Undead) or ofKind(mon,kinds.Elemental) or ofKind(mon,types.Construct))
end

local function beforeResistance(d)
	if applyingSplash or d.eax<=0 or d.eax>=0x80000000 or Game.LoadingScreen
		or not MF.GetSummonRangedSource or not WhoHitMonster then return end
	local attacker,index=WhoHitMonster()
	if not attacker or not attacker.Monster or attacker.Player or not index
		or type(attacker.MonsterIndex)~="number"
		or (attacker.MonsterAction~=0 and attacker.MonsterAction~=1) or hits[attacker] then return end
	local source,record=MF.GetSummonRangedSource(attacker.MonsterIndex)
	if not source or source["?ptr"]~=attacker.Monster["?ptr"] then return end
	local school=record.School
	local p=profiles[school]
	if not p or p.Stage=="A" or not stages[p.Stage] or d.ecx~=const.Damage[school] then return end
	local target=Map.Monsters[index]
	if not alive(target) or target["?ptr"]~=d.esi then return end
	local base=record.Stats
	local tier=base and (base.SummonTier or base.Mastery)
	if not tier or tier<1 or tier>5 then return end
	local batch
	if school=="Fire" and Game.TurnBased then
		batch=activeBatch
		if not batch or batch.Generation~=generation or batch.Seen[attacker] or not MF.IsLiveSacrificeTarget
			or (attacker.Object and attacker.Object.Spell~=0)
			or (attacker.Spell and attacker.Spell~=0)
			or target.FireResistance>=const.MonsterImmune then return end
		batch.Seen[attacker]=true
		attackSerial=attackSerial+1
	end
	local hit={Map=Map.Name, Index=index, Id=target.Id, NameId=target.NameId, Ptr=d.esi,
		Raw=d.eax, HP=target.HP, Source=source, SourceIndex=attacker.MonsterIndex,
		Record=record, School=school, Tier=tier, X=target.X,Y=target.Y,Z=target.Z,
		Batch=batch, Generation=generation}
	if batch then
		local lifecycle=MF.SummonLifecycle
		hit.Lifecycle=lifecycle
		hit.SourceBirth=lifecycle and lifecycle.ActorBirth(hit.SourceIndex)
		hit.SourceDeaths=deaths[hit.SourceIndex]
		hit.PrimaryBirth=lifecycle and lifecycle.ActorBirth(index)
	end
	hits[attacker]=hit
	if diagnostics then
		hit.Trace={Stage=p.Stage, School=school, Tier=tier, Raw=hit.Raw}
		if batch then hit.Trace.SplashAttack=attackSerial end
		last=hit.Trace
	end
	if school=="Light" and const.MonsterKind and ofKind(target,const.MonsterKind.Undead) then
		d.eax=floor(hit.Raw*p.DamageMultiplier[tier]+.5)
		attacker.SummonUndeadBane=d.eax>hit.Raw
		if hit.Trace then hit.Trace.AdjustedRaw=d.eax end
	elseif school=="Dark" then
		hit.CanDrain=canDrain(target)
	end
end

local afterDamage = {}
afterDamage.Dark=function(hit,target,loss)
	if not hit.CanDrain then return end
	local source=hit.Source
	local heal=min(source.FullHP-source.HP,floor(loss*profiles.Dark.HealFraction[hit.Tier]))
	if heal<=0 then return end
	source.HP=source.HP+heal
	if hit.Trace then hit.Trace.Healed=heal end
	report(hit,name(target),heal)
end

local function proc(hit)
	local chance=profiles[hit.School].ProcChance[hit.Tier]
	return chance>0 and math.random(100)<=chance
end

afterDamage.Water=function(hit,target)
	if not alive(target) or not proc(hit) then return end
	if target.WaterResistance>=const.MonsterImmune or not target:CalcHitByEffect(const.Damage.Water) then
		if hit.Trace then hit.Trace.SlowResisted=true end
		return
	end
	local buff=target.SpellBuffs[const.MonsterBuff.Slow]
	local expires=Game.Time+floor(profiles.Water.DurationMinutes[hit.Tier]*const.Minute+.5)
	if buff.ExpireTime>=expires or (buff.ExpireTime>Game.Time and (buff.Skill>3 or buff.Power>2)) then return end
	buff:Set(expires,3,2)
	if hit.Trace then hit.Trace.SlowUntil=expires end
	report(hit,name(target))
end

local function liveSource(hit)
	if Game.LoadingScreen or Map.Name~=hit.Map then return end
	if hit.School=="Fire" and (hit.Generation~=generation or (not not Game.TurnBased)~=(hit.Batch~=nil)
		or (hit.Batch and deaths[hit.SourceIndex]~=hit.SourceDeaths)
		or (hit.Lifecycle and hit.Lifecycle.ActorBirth(hit.SourceIndex)~=hit.SourceBirth)) then return end
	local source,record=MF.GetSummonRangedSource(hit.SourceIndex)
	if source and record==hit.Record and source["?ptr"]==hit.Source["?ptr"] then return source end
end

local function distance2(hit,m)
	local dx,dy,dz=m.X-hit.X,m.Y-hit.Y,m.Z-hit.Z
	return dx*dx+dy*dy+dz*dz
end

local function fireTarget(hit, index)
	if index==hit.Index or index==hit.SourceIndex or index>=Map.Monsters.count then return end
	local m=Map.Monsters[index]
	if not alive(m) or m:IsAgainst()<=0 then return end
	if hit.Batch and not MF.IsLiveSacrificeTarget(m) then return end -- includes active Charm and Enslave
	local d2=distance2(hit,m)
	if d2<=profiles.Fire.Radius^2 then return m,d2 end
end

afterDamage.Fire=function(hit)
	if not MF.MonsterResistanceMultiplier or not proc(hit) then return end
	local targets={}
	for index=0,Map.Monsters.count-1 do
		local m,d2=fireTarget(hit,index)
		if m then
			targets[#targets+1]={Index=index, Ptr=m["?ptr"], Id=m.Id, NameId=m.NameId,
				Ally=m.Ally, Group=m.Group, Summoner=m.Summoner, Deaths=deaths[index],
				X=m.StartX,Y=m.StartY,Z=m.StartZ, Distance=d2,
				Birth=hit.Lifecycle and hit.Lifecycle.ActorBirth(index)}
		end
	end
	if #targets==0 then return end
	table.sort(targets,function(a,b)
		if a.Distance==b.Distance then return a.Index<b.Index end
		return a.Distance<b.Distance
	end)
	hit.Targets=targets
	local queue=hit.Batch and hit.Batch.Pending or blasts
	queue[#queue+1]=hit
	if hit.Trace then
		hit.Trace.SplashQueued=min(#targets,profiles.Fire.MaxTargets)
		hit.Trace.SplashRaw=hit.Raw*profiles.Fire.SplashFraction
		local slots={}
		for i=1,hit.Trace.SplashQueued do slots[i]=targets[i].Index end
		hit.Trace.SplashTargets=table.concat(slots,",")
	end
end

local function batchValid(batch)
	return batch.Generation==generation and Game.TurnBased and not Game.LoadingScreen
		and not Game.Paused and Game.CurrentScreen==const.Screens.Game
		and mem.i4[round]==batch.Round and mem.i4[phase]==batch.Phase and mem.i4[attackList]==0
end

local function splash(hit)
	local p=profiles.Fire
	local raw=hit.Raw*p.SplashFraction
	local total,count,immune=0,0,0
	for i=1,min(#hit.Targets,p.MaxTargets) do
		if not stages.D or (hit.Batch and not batchValid(hit.Batch)) then break end
		local source=liveSource(hit)
		if not source then break end
		local t=hit.Targets[i]
		local m=fireTarget(hit,t.Index)
		if m and m["?ptr"]==t.Ptr and m.Id==t.Id and m.NameId==t.NameId
			and m.Ally==t.Ally and m.Group==t.Group and m.Summoner==t.Summoner
			and m.StartX==t.X and m.StartY==t.Y and m.StartZ==t.Z and deaths[t.Index]==t.Deaths
			and (not hit.Lifecycle or hit.Lifecycle.ActorBirth(t.Index)==t.Birth) then
			local resistance=m.FireResistance
			if resistance>=const.MonsterImmune then
				immune=immune+1
			else
				local damage=min(m.HP,floor(raw*MF.MonsterResistanceMultiplier(resistance)+.5))
				if damage>0 then
					local targetName=name(m)
					local sourceName=hit.Batch and MF.ReportSummonPassive and name(source)
					m.HP=m.HP-damage
					total,count=total+damage,count+1
					if not hit.Batch then report(hit,targetName,damage) end
					-- No party attack dispatcher or XP award. Keep monster
					-- attribution and the native death or flinch response.
					local ref=hit.SourceIndex*8+const.ObjectRefKind.Monster
					if m.HP<=0 then mem.call(0x402E78,2,t.Index,ref)
					else m:GotHit(ref,false) end
					if hit.Batch then report(hit,targetName,damage,sourceName) end
				end
			end
		end
	end
	if hit.Trace then
		hit.Trace.SplashDamage,hit.Trace.SplashDamaged,hit.Trace.SplashImmune=total,count,immune
	end
end

local function warn(err)
	if MF.LogWarning then pcall(MF.LogWarning,"SummoningPassives: %s",tostring(err)) end
end

local function settle(batch)
	for _,hit in ipairs(batch) do
		if hit.Trace then hit.Trace.SplashSettlement=hit.Batch and frameCall+5 or "Tick" end
		applyingSplash=true
		local ok,err=pcall(splash,hit)
		applyingSplash=false
		if not ok then
			if hit.Trace then hit.Trace.SplashFailed=true end
			warn(err)
		end
	end
end

function events.Tick()
	if #blasts==0 or Game.TurnBased or Game.LoadingScreen or Game.Paused or Game.CurrentScreen~=const.Screens.Game then return end
	local batch=blasts
	blasts={}
	settle(batch)
end

function events.MonsterKilled(_,index)
	if index~=nil then deaths[index]=(deaths[index] or 0)+1 end
end

local function clear()
	generation=generation+1
	hits,blasts,deaths=setmetatable({},{__mode="k"}),{},{}
	last=nil
end
events.BeforeLoadMap=clear
events.LeaveMap=clear
events.LeaveGame=clear

local function changeMode()
	generation=generation+1
	blasts={}
end
events.TurnBasedStarted=changeMode
events.TurnBasedStopped=changeMode

function events.AfterMonsterAttacked(t,attacker)
	local hit=hits[attacker]
	if not hit then return end
	hits[attacker]=nil
	if t.Handled or Map.Name~=hit.Map or hit.Index~=t.MonsterIndex or hit.Index>=Map.Monsters.count then return end
	local target=Map.Monsters[hit.Index]
	if target["?ptr"]~=hit.Ptr or target.Id~=hit.Id or target.NameId~=hit.NameId then return end
	if hit.Batch and (hit.Batch~=activeBatch
		or (hit.Lifecycle and hit.Lifecycle.ActorBirth(hit.Index)~=hit.PrimaryBirth)) then return end
	local loss=hit.HP-max(0,target.HP)
	if hit.Trace then hit.Trace.HPLost=loss end
	local effect=afterDamage[hit.School]
	if not effect or loss<=0 then return end
	if not liveSource(hit) then return end
	local ok,err=pcall(effect,hit,target,loss)
	if not ok then warn(err) end
end

local function installSettlement()
	assert(not (mem.hooks and mem.hooks[frameCall]) and not (mem.MovedCode and mem.MovedCode[frameCall]),
		"object update call already owned")
	assert(mem.string(frameCall-5,12,true)=="\232\091\006\250\255\232\099\143\000\000\235\007",
		"unexpected frame object update")
	assert(mem.string(0x46A3EA,5,true)=="\233\063\197\252\255"
		and mem.string(0x436E1D,9,true)=="\131\037\104\021\082\000\000\201\195",
		"unexpected attack-list return")
	-- The frame calls the object updater without arguments. Its tail jump runs
	-- the attack list through its final clear before returning to 0x46145B.
	-- Keep the existing action/refill hooks out of damage settlement.
	mem.hookcall(frameCall,0,0,function(_,original)
		if activeBatch or applyingSplash or not Game.TurnBased or Game.LoadingScreen then return original() end
		local batch={Generation=generation, Round=mem.i4[round], Phase=mem.i4[phase], Seen={}, Pending={}}
		activeBatch=batch
		local ok,result=pcall(original)
		activeBatch=nil
		if not ok then error(result,0) end
		if #batch.Pending>0 and batchValid(batch) then settle(batch.Pending) end
		return result
	end)
end

function events.GameInitialized2()
	local pushSite=0x438F0E
	local expected=string.char(0x50,0x51,0x56,0xB9,0xF0,0xD8,0x51,0x00,0xE8,0x36,0xCA,0xFE,0xFF)
	local ok,err=pcall(function()
		assert(mem.string(pushSite,#expected,true)==expected,"unexpected monster damage call")
		-- Preserve the actual native resistance call and return address so the
		-- existing MMExtension damage context and Combat Log still see it.
		mem.autohook(pushSite,function(d)
			local raw=d.eax
			local safe,reason=pcall(beforeResistance,d)
			if not safe then
				d.eax=raw
				warn(reason)
			end
		end)
	end)
	installed=ok
	if not ok then warn(err) end
	if installed and Game.Version==8 and not settlementAttempted then
		settlementAttempted=true
		settlementInstalled,err=pcall(installSettlement)
		if not settlementInstalled then warn(err) end
	end
end

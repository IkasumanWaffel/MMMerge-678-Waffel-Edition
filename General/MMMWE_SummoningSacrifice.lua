-- Phase 5.4C. A servant blast resolves against its own targets, outside
-- the player attack dispatcher and the general forced-hit queue.
local MF = Merge.Functions
local Tx = MF.Text or function(s) return s end
local AI = const.AIState
local pending, deathVersion, mapVersion = {}, {}, 0
local diagnostics, lastReport

local function alive(m)
	return m and m.HP > 0 and m.Ally ~= 9999
		and m.AIState ~= AI.Dying and m.AIState ~= AI.Dead and m.AIState ~= AI.Removed
end

local function actorSnapshot(m, index, lifecycle)
	return {
		Index = index, Ptr = m["?ptr"], Id = m.Id, NameId = m.NameId,
		Ally = m.Ally, Group = m.Group, Summoner = m.Summoner,
		StartX = m.StartX, StartY = m.StartY, StartZ = m.StartZ,
		DeathVersion = deathVersion[index],
		Lifecycle = lifecycle, Birth = lifecycle and lifecycle.ActorBirth(index),
	}
end

local function sameActor(m, target)
	return m and m["?ptr"] == target.Ptr and m.Id == target.Id and m.NameId == target.NameId
		and m.Ally == target.Ally and m.Group == target.Group and m.Summoner == target.Summoner
		and m.StartX == target.StartX and m.StartY == target.StartY and m.StartZ == target.StartZ
		and (not target.Lifecycle or target.Lifecycle.ActorBirth(target.Index) == target.Birth)
end

local function targetName(m)
	local nameId = m.NameId
	local names = Game.PlaceMonTxt
	local name = names and nameId and nameId > 0 and nameId < names.count and names[nameId]
	if name and name ~= "" then return name end
	return Game.MonstersTxt[m.Id].Name
end

local function reportOutcome(report, m, kind, final, immune)
	report(targetName(m), kind, final, immune)
end

function MF.SetSacrificeDiagnostics(enabled)
	diagnostics = not not enabled
	lastReport = nil
end

function MF.GetSacrificeDiagnostics()
	return lastReport
end

function MF.PrepareSummonSacrifice(owner, indices, raw, school, sourceIndex, inRange)
	local kind = const.Damage[school]
	if not MF.MonsterResistanceMultiplier or kind == nil then return false end
	local source = sourceIndex and Map.Monsters[sourceIndex]
	local lifecycle = inRange and MF.SummonLifecycle
	local blast = {
		Map = Map.Name, Version = mapVersion, Owner = owner, Raw = raw,
		School = school, Field = school .. "Resistance", Kind = kind, Targets = {},
		Source = source and actorSnapshot(source, sourceIndex, lifecycle), InRange = inRange,
		Diagnostics = diagnostics,
	}
	for _, index in ipairs(indices) do
		local m = Map.Monsters[index]
		local target = actorSnapshot(m, index, lifecycle)
		if diagnostics then target.Name = targetName(m) end
		blast.Targets[#blast.Targets + 1] = target
	end
	return blast
end

function MF.QueueSummonSacrifice(owner, indices, raw, school, sourceIndex)
	local blast = MF.PrepareSummonSacrifice(owner, indices, raw, school, sourceIndex)
	if not blast then return false end
	pending[#pending + 1] = blast
	return true
end

local function currentMap(blast)
	return blast.Version == mapVersion and blast.Map == Map.Name and not Game.LoadingScreen
		and (not blast.Guard or blast.Guard())
end

local function consumedSource(saved, retirement)
	if not saved or saved.Index >= Map.Monsters.count
		or deathVersion[saved.Index] ~= saved.DeathVersion then return end
	local m = Map.Monsters[saved.Index]
	if sameActor(m, saved) and m.HP == 0 and m.AIState == AI.Removed
		and (not saved.Lifecycle or saved.Lifecycle.IsRetired(retirement, m)) then return m end
end

local function against(m, other)
	local ok, value
	if other then ok, value = pcall(m.IsAgainst, m, other)
	else ok, value = pcall(m.IsAgainst, m) end
	return ok and type(value) == "number" and value > 0
end

local function hasBuff(m, id)
	local buff = id and m.SpellBuffs and m.SpellBuffs[id]
	return buff and buff.ExpireTime > Game.Time
end

function MF.IsLiveSacrificeTarget(m)
	return alive(m) and not hasBuff(m, const.MonsterBuff.Charm) and not hasBuff(m, const.MonsterBuff.Enslave)
end

local function resolve(blast, target, liveSource)
	if not currentMap(blast) or target.Index >= Map.Monsters.count
		or deathVersion[target.Index] ~= target.DeathVersion then return end
	local m = Map.Monsters[target.Index]
	if not MF.IsLiveSacrificeTarget(m) or not sameActor(m, target) then return end
	local source = liveSource
	if blast.InRange then
		source = source or consumedSource(blast.Source, blast.Retirement)
		if not source or not blast.InRange(m) then return end
	end
	if m.Hostile or against(m) then return m end

	-- Native IsAgainst reads faction and buff fields on both actor structs.
	-- The removed source can supply that relation until its slot is reused.
	source = source or consumedSource(blast.Source)
	if source and against(m, source) then return m end
end

function MF.ValidatePreparedSacrifice(blast, source)
	if not blast or not blast.InRange or not blast.Source
		or not currentMap(blast) or not sameActor(source, blast.Source)
		or deathVersion[blast.Source.Index] ~= blast.Source.DeathVersion then return false end
	for _, target in ipairs(blast.Targets) do
		if resolve(blast, target, source) then return true end
	end
	return false
end

local function sameKill(blast, target)
	if not currentMap(blast) or target.Index >= Map.Monsters.count
		or not sameActor(Map.Monsters[target.Index], target) then return false end
	return not blast.Guard or (deathVersion[target.Index] == (target.DeathVersion or 0) + 1
		and consumedSource(blast.Source, blast.Retirement) ~= nil)
end

local function nativeReaction(blast, target, m)
	local index = target.Index
	local killer = blast.Owner * 8 + 4
	if m.HP > 0 then
		m:GotHit(killer, false)
		if not blast.Guard or (currentMap(blast) and sameActor(Map.Monsters[index], target)
			and deathVersion[index] == target.DeathVersion) then
			mem.call(0x438751, 2, index, 1) -- native party-hit aggression update
		end
		return
	end

	-- The existing MMExtension hook dispatches MonsterKilled from here.
	mem.call(0x402E78, 2, index, killer)
	if not sameKill(blast, target) then return end
	mem.call(0x438751, 2, index, 1)

	-- Mirror the party kill's per-monster XP event and award entry point
	-- without entering its weapon, resistance or damage event dispatch.
	if m.Exp ~= 0 then
		local xp = {Exp = m.Exp, MonsterIndex = index, Monster = m, Handled = false}
		events.cocalls("MonsterKillExp", xp)
		if not xp.Handled and xp.Exp ~= 0 and currentMap(blast)
			and (not blast.Guard or (sameKill(blast, target) and m.HP <= 0)) then
			mem.call(0x424D5B, 1, xp.Exp)
		end
	end
end

local function applyBlast(blast)
	local damaged, immune, skipped = 0, 0, 0
	local lines = blast.Diagnostics and {} or nil
	local report = MF.ReportSacrificeOutcome
	for _, target in ipairs(blast.Targets) do
		local m = resolve(blast, target)
		local resistance, multiplier, final, isImmune
		local hp
		if m then
			hp = m.HP
			resistance = m[blast.Field]
			isImmune = resistance >= const.MonsterImmune
			multiplier = isImmune and 0 or MF.MonsterResistanceMultiplier(resistance)
			final = math.floor(blast.Raw * multiplier + 0.5)
			local name
			if blast.Guard and report and (isImmune or final > 0) then
				local named, value = pcall(targetName, m)
				if named then name = value end
			end
			if isImmune then immune = immune + 1 end
			if final > 0 then
				m.HP = math.max(0, m.HP - final)
				damaged = damaged + 1
			end
			-- Resolve the name before native death can change the monster slot.
			if not blast.Guard and report and (isImmune or final > 0) then
				pcall(reportOutcome, report, m, blast.Kind, final, isImmune)
			end
			if final > 0 then
				local ok, err = pcall(nativeReaction, blast, target, m)
				if not ok and blast.Guard then error(err, 0) end
				if not ok and MF.LogWarning then MF.LogWarning("Sacrifice native reaction: %s", tostring(err)) end
			end
			if name then pcall(report, name, blast.Kind, final, isImmune) end
		else
			skipped = skipped + 1
		end
		if lines then
			local label = string.format("[%d] %s (ID %d)", target.Index, target.Name, target.Id)
			if resistance then
				lines[#lines + 1] = string.format("%s | %s (%d) | raw %d | resistance %d | immune %s | multiplier %.6f | final queued damage %d",
					label, blast.School, blast.Kind, blast.Raw, resistance, tostring(isImmune), multiplier, final)
				if blast.Guard then lines[#lines] = lines[#lines] .. string.format(" | HP %d>%d", hp, math.max(0, hp-final)) end
			else
				lines[#lines + 1] = string.format("%s | %s (%d) | raw %d | target invalidated | final queued damage 0",
					label, blast.School, blast.Kind, blast.Raw)
			end
		end
	end
	if lines and diagnostics and currentMap(blast) then
		table.insert(lines, 1, string.format("Sacrifice: %d eligible, %d damaged, %d immune, %d invalidated",
			#blast.Targets, damaged, immune, skipped))
		lastReport = table.concat(lines, "\n")
		if blast.Guard and MF.LogInfo then MF.LogInfo("%s", lastReport) end
	end
end

function MF.ResolveTurnBasedSacrifice(blast, guard, retirement)
	if not blast or not blast.InRange or blast.Resolved or not guard()
		or not currentMap(blast) or not consumedSource(blast.Source, retirement) then return false end
	blast.Resolved, blast.Guard, blast.Retirement = true, guard, retirement
	applyBlast(blast)
	return true
end

function events.Tick()
	if #pending == 0 or Game.CurrentScreen ~= const.Screens.Game or Game.LoadingScreen or Game.Paused then return end
	local blasts = pending
	pending = {}
	for _, blast in ipairs(blasts) do
		if currentMap(blast) then applyBlast(blast) end
	end
end

function events.MonsterKilled(_, index)
	if index ~= nil then deathVersion[index] = (deathVersion[index] or 0) + 1 end
end

local function clear()
	pending, deathVersion, lastReport = {}, {}, nil
	mapVersion = mapVersion + 1
end
events.LeaveMap = clear
events.BeforeLoadMap = clear
events.LeaveGame = clear

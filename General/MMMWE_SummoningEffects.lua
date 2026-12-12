-- Phase 5.2 cosmetic effects for successful summons and servant commands.
local MF = Merge.Functions

local EFFECTS = {
	Summon = {Spell = "SummonElemental", Color = 0xD9EDFF},
	Recall = {Spell = "TownPortal", Color = 0xA4C8FF},
	Reinforce = {Spell = "Heal", Color = 0xD0FFFF},
	Empower = {Spell = "Bless", Color = 0xFFE0A0},
	Dismiss = {Sound = 165, Color = 0xB49FEE}, -- native teleport sample
}

-- Native impact samples paired with world-space particles. No spell objects
-- are needed, including for spells whose native impact has no sprite group.
local SACRIFICE = {
	Fire  = {Sound = 10051, Color = 0xFF7040},
	Air   = {Sound = 11080, Color = 0xC5E7FF},
	Water = {Sound = 12031, Color = 0x4DCFEA},
	Earth = {Sound = 13071, Color = 0xC99D57},
	Light = {Sound = 17001, Color = 0xFFF3BA},
	Dark  = {Sound = 18081, Color = 0xA380DC},
}

local function playSound(servant, effect)
	local sound = effect.Sound or Game.SpellSounds[const.Spells[effect.Spell]]
	if sound and sound > 0 then
		local ref = servant:GetIndex() * 8 + const.ObjectRefKind.Monster
		Game.PlaySound(sound, ref)
	end
end

local function showParticles(servant, color)
	-- The native portrait frames have no MapMonster target. Use the same
	-- world-space particle renderer that Merge uses for monster healing.
	servant:ShowSpellEffect(color)
end

function MF.PlaySummoningEffect(key, servant, school)
	local effect = key == "Sacrifice" and SACRIFICE[school] or EFFECTS[key]
	if not effect then return end

	-- A renderer failure should still allow the sound, and vice versa.
	local visualOK, visualError = pcall(showParticles, servant, effect.Color)
	local soundOK, soundError = pcall(playSound, servant, effect)
	if MF.LogWarning then
		if not visualOK then
			pcall(MF.LogWarning, "SummoningEffects: %s particles: %s", key, tostring(visualError))
		end
		if not soundOK then
			pcall(MF.LogWarning, "SummoningEffects: %s sound: %s", key, tostring(soundError))
		end
	end
end

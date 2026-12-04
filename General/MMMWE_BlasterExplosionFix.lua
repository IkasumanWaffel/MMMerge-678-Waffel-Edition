--[[
	MMMWE_BlasterExplosionFix.lua - objects the engine does not draw indoors

	The engine draws some objects of ObjList.txt only as a light flash (the blaster impact, 556)
	or not at all (the boulder that cyclopes, trolls and boulders throw, 565) on indoor maps,
	whatever sprite or flags they are given, so those ids themselves are treated specially there.
	Every new such object is turned into a copy of it with an unused id (ObjList.txt), which the
	engine draws like any other object:
	  556 blaster explosion -> 12050 (damage was dealt at impact; no longer a flying missile)
	  565 Cyclops Projectile -> 12052 "Cyclops Projectile (indoors)" (27.11.26), the same flags,
	      speed and sprite.
	(04.12.26) The engine's impact code (0x46A631, a switch on the object's id) has no case for
	565 of its own, but the Merge gives it one (DamageTweaks.lua, 0x46A72D): the boulder bursts
	like a fireball (0x46AB1E: it becomes object id + 1, 566, which deals the splash damage).
	The copy fell to the default, which does nothing: indoors the boulder stuck where it hit and
	hurt no one. 12052 is now sent to the same case as 565, as 565 (the impact is 566, not 12053).
--]]

-- after "sub eax, 12000" in the switch's last chain: 12010 keeps its case, 12052 bursts as 565
mem.asmpatch(0x46B3A1, [[
	sub eax, 0xA
	jz absolute 0x46B3AA
	cmp eax, 12052 - 12010
	jnz absolute 0x46B6A5
	mov ecx, 0x235
	jmp absolute 0x46AB1E
]], 0x46B3AA - 0x46B3A1)

local SWAP = {
	[556] = {To = 12050, NotMissile = true},
	[565] = {To = 12052},
}

local MF = Merge.Functions

local function findIndex(id)
	for i, o in Game.ObjListBin do
		if o.Id == id then return i end
	end
end

local active = false

function events.GameInitialized2()
	for from, s in pairs(SWAP) do
		s.Index = findIndex(s.To)
		if s.Index then
			active = true
		else
			MF.LogWarning("BlasterExplosionFix: ObjList.txt has no object %d, %d stays as it is", s.To, from)
		end
	end
end

function events.Tick()
	if not active or Map.IsOutdoor() then return end
	for i = 0, Map.Objects.count - 1 do
		local o = Map.Objects[i]
		local s = SWAP[o.Type]
		if s and s.Index then
			o.Type = s.To
			o.TypeIndex = s.Index
			if s.NotMissile then
				o.Missile = false   -- an explosion, not a flying weapon missile
			end
		end
	end
end

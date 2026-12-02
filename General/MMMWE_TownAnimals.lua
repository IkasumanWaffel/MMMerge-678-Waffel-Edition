--[[
	MMMWE_TownAnimals.lua - domestic animals in the towns of all three continents (26.11.26)

	(28.11.26) Horses (658-660, rendered from a 3D model: Tools/horse_model.py, horse_sprites.py)
	(02.12.26) Six coats (658-663: chestnut, Shire, leopard Appaloosa, palomino, blanket Appaloosa,
	buckskin), rendered in Blender from the CC0 "Horse Rigged All Gaits" model: Tools/horse_sprites_blender.py
	stand tied at the town's stables: STABLE_HORSES next to each stable door (a model facet whose
	event opens a house of the Stables type, evt.house), in a row along the wall, facing out from it, and wander a little
	around that post (MoveType short; past STABLE_LEASH they turn and walk back), on the townsfolk's side like the other animals.
	MM7 has cats, chickens, dogs and rats that were never placed (monsters 463-474, A/B/C
	each); Waffel Edition put some in Harmondale, Erathia and the Tularean Forest by hand.
	This script brings them to the other outdoor towns, chosen by each town's people and
	ways (warlocks, necromancers and elves keep cats, farmers chickens, hunters dogs, ports
	rats), with a few animal-like creatures where they fit (young couatls with the lizardmen,
	bats in the dark towns, dragonflies in the swamps).

	On every refill of a listed map with at least MIN_PEASANTS townsfolk (peasant monsters),
	COUNT animals are placed next to random townsfolk, peaceful like them (their group and
	ally). The variant (A/B/C: three colourings, palettes 545 / 2101 / 2102) is random.
	(27.11.26) A map whose own monster list already has domestic animals (Harmondale, Erathia,
	the Tularean Forest) keeps them, each given a random colouring of its own kind, and gets
	only EXTRA more, of the kinds that suit the town.
	TOWNS[map] = {{kind, weight}, ...}; kind = the A line's monster id, Variants = false for
	a creature with one line only.
	mapvars.MMMWE_TownAnimals is set once the map has been handled.
	(27.11.26) Every animal takes the side of the townsfolk: its Ally is set to the Hostile.txt
	class of a peasant of the town, so the engine judges it by the peasants' relations instead
	of its own class (a wild dragonfly or couatl class is hostile to the party and the
	peasants). Saves made before this get it on their next visit (mapvars.MMMWE_TownAnimalsSide).
	Spoken to, an animal answers with a line of its own (SpeakWithMonster: the game would show
	its group's street talk, the same as the townsfolk's) - LINES[kind].
--]]

local MF = Merge.Functions
local random, floor, min, max = math.random, math.floor, math.min, math.max

local CAT, CHICKEN, DOG, RAT = 463, 466, 469, 472
local HORSE = 658                           -- 658-663 (02.12.26): chestnut, Shire, leopard, palomino, blanket, buckskin
local HORSES = 6
local COUATL, BAT, DRAGONFLY = 7, 205, 226
local DOMESTIC = {}                         -- 463..474
for i = 463, 474 do DOMESTIC[i] = true end
for i = HORSE, HORSE + HORSES - 1 do DOMESTIC[i] = true end

local STABLE_HORSES = {2, 3}                -- horses at each stable door: at least, at most
local STABLE_GAP, STABLE_SPACING = 330, 220 -- out from the door, and between the horses
local STABLE_LEASH = 350                    -- a stable horse past this from its post walks back to it
local MIN_PEASANTS = 3
local COUNT = {4, 12}                       -- at least, at most; else townsfolk / 2
local SPREAD = {120, 420}                   -- distance from the townsfolk
local EXTRA = {2, 5}                        -- added where the map has animals of its own

local TOWNS = {
	-- Antagarich
	["7out02.odm"] = {{CHICKEN, 2}, {CAT, 1}, {RAT, 1}},                        -- Harmondale (has its own)
	["7out03.odm"] = {{DOG, 2}, {CAT, 1}, {RAT, 1}},                            -- Erathia (has its own)
	["7out04.odm"] = {{CAT, 3}, {CHICKEN, 1}},                                  -- Tularean Forest (has its own)
	["7out01.odm"] = {{CHICKEN, 3}, {DOG, 2}, {CAT, 1}},                        -- Emerald Island
	["7out05.odm"] = {{CAT, 3}, {RAT, 3}, {BAT, 1}},                            -- Deyja
	["7out06.odm"] = {{CAT, 3}, {DOG, 1}, {CHICKEN, 1}},                        -- Bracada Desert
	["7out13.odm"] = {{DOG, 2}, {CHICKEN, 2}, {RAT, 2}, {DRAGONFLY, 1}},        -- Tatalia
	["out09.odm"]  = {{CHICKEN, 2}, {CAT, 2}, {DOG, 1}},                        -- Evenmorn Island
	["out10.odm"]  = {{CAT, 4}, {RAT, 2}},                                      -- Mount Nighon
	["out11.odm"]  = {{DOG, 2}, {CHICKEN, 2}},                                  -- The Barrow Downs
	["out14.odm"]  = {{CAT, 3}, {CHICKEN, 2}, {DOG, 1}},                        -- AvLee
	-- Jadame
	["out01.odm"]  = {{CHICKEN, 3}, {COUATL, 2}},                               -- Dagger Wound Island
	["out02.odm"]  = {{DOG, 3}, {CAT, 2}, {CHICKEN, 2}, {RAT, 1}},              -- Ravenshore
	["out03.odm"]  = {{DOG, 2}, {CHICKEN, 2}, {CAT, 1}},                        -- Alvar
	["out04.odm"]  = {{DOG, 2}, {RAT, 2}},                                      -- Ironsand Desert
	["out05.odm"]  = {{DOG, 3}, {CHICKEN, 1}},                                  -- Garrote Gorge
	["out06.odm"]  = {{CAT, 3}, {RAT, 3}, {BAT, 1}},                            -- Shadowspire
	["out13.odm"]  = {{RAT, 3}, {CAT, 2}, {DOG, 1}},                            -- Regna
	-- Enroth
	["oute3.odm"]  = {{CHICKEN, 3}, {DOG, 2}, {CAT, 2}},                        -- New Sorpigal
	["outc2.odm"]  = {{CAT, 3}, {DOG, 2}, {RAT, 2}, {CHICKEN, 1}},              -- Free Haven
	["outd1.odm"]  = {{CAT, 3}, {DOG, 2}, {CHICKEN, 1}},                        -- Silver Cove
	["outd2.odm"]  = {{DOG, 2}, {CHICKEN, 2}, {RAT, 2}},                        -- Bootleg Bay
	["outd3.odm"]  = {{DOG, 3}, {CAT, 2}, {CHICKEN, 2}},                        -- Castle Ironfist
	["outb2.odm"]  = {{DOG, 3}, {CHICKEN, 2}, {CAT, 1}},                        -- Blackshire
	["outb1.odm"]  = {{CAT, 3}, {RAT, 3}},                                      -- Kriegspire
	["oute2.odm"]  = {{CAT, 2}, {CHICKEN, 2}, {DOG, 1}},                        -- Misty Islands
	["outa1.odm"]  = {{CHICKEN, 2}, {DOG, 2}},                                  -- Sweet Water
	["outa2.odm"]  = {{CHICKEN, 2}, {DOG, 1}},                                  -- Paradise Valley
	["outc1.odm"]  = {{DOG, 3}, {CHICKEN, 1}},                                  -- Frozen Highlands
	["outc3.odm"]  = {{RAT, 3}, {CAT, 2}, {DRAGONFLY, 1}},                      -- Mire of the Damned
}
MF.TownAnimals = TOWNS

-- creatures with one line only (no A/B/C colourings of their own)
local SINGLE = {[COUATL] = true, [BAT] = true, [DRAGONFLY] = true}

local Tx = MF.Text or function(t) return t end
local LINES = {
	[CAT] = {
		"The cat blinks at you slowly, then goes back to washing its paw.",
		"Mrrrow? The cat rubs against your boots and leaves a tuft of fur behind.",
		"The cat stares at something only it can see, just past your left shoulder.",
		"Purrr... The cat lets you scratch it exactly twice, then bites.",
		"The cat yawns, showing every tooth. You are clearly not worth the trouble.",
		"Mew! The cat inspects your pack for anything that smells of fish.",
	},
	[DOG] = {
		"Woof! The dog wags its tail so hard that its whole back half wags along.",
		"The dog sniffs your boots very thoroughly. Whatever you stepped in, it approves.",
		"The dog drops a stick at your feet and looks up at you with enormous hope.",
		"Grrr... woof! The dog decides you are a friend after all and licks your hand.",
		"The dog rolls over and shows you its belly. The adventure can wait.",
		"Arf! The dog runs a circle around the party, then another one, just to be sure.",
	},
	[CHICKEN] = {
		"Bawk! The chicken eyes your rations with obvious interest.",
		"The chicken scratches at the dirt, finds nothing and seems to blame you for it.",
		"Cluck-cluck... The chicken studies you with one eye, then with the other.",
		"Bawk-bawk-BAWK! The chicken has an opinion and wants the whole town to hear it.",
		"The chicken pecks at the buckle of your boot. It was shiny; it had to be checked.",
	},
	[HORSE] = {
		"The horse snorts and nudges your shoulder, looking for an apple.",
		"The horse flicks an ear towards you and goes back to cropping the grass.",
		"The horse stamps a hoof and shakes its mane. Someone ought to brush it.",
		"The horse regards you with a large, patient eye, then sighs through its nose.",
		"Hrrrm! The horse whickers softly and lets you stroke its neck.",
	},
	[RAT] = {
		"Squeak! The rat freezes, twitches its whiskers and darts under a barrel.",
		"The rat sits up on its hind legs and sniffs in the direction of your purse.",
		"The rat gnaws at something you would rather not identify.",
		"Squeak-squeak. The rat looks well fed. Somebody's grain store must be lighter.",
	},
	[COUATL] = {
		"The young couatl coils its feathered body and hisses a soft greeting.",
		"Ssss... The couatl fans out its bright wings, showing off for the villagers.",
		"The couatl tastes the air with its forked tongue. You smell of faraway places.",
	},
	[BAT] = {
		"The bat hangs upside down and squeaks something too high to hear.",
		"The bat flutters twice around your head and vanishes into the shadows.",
		"The bat folds its wings and watches you with tiny glittering eyes.",
	},
	[DRAGONFLY] = {
		"The dragonfly hovers before your nose, wings humming, then zips away.",
		"Bzzz... The dragonfly lands on your sleeve for a moment to rest.",
		"The dragonfly snaps a midge out of the air. The swamp has one pest fewer.",
	},
}
MF.TownAnimalLines = LINES

-- (29.11.26) a town's animal on the townsfolk's side (MMMWE_Crime.lua: warnings and crimes)
function MF.IsTownAnimal(m)
	return m and (DOMESTIC[m.Id] or SINGLE[m.Id] and m.Ally ~= 0) and true or false
end

local function warn(fmt, ...)
	if MF.LogWarning then MF.LogWarning("town animals: " .. fmt, ...) end
end

local function isPeasant(id)
	local k = const.MonsterKind and const.MonsterKind.Peasant
	local r = k and Game.IsMonsterOfKind(id, k)
	return r ~= nil and r ~= 0 and r ~= false
end

-- the Hostile.txt class whose relations a townsman (and his animals) follow
local function side(f)
	if f.Ally ~= 0 then return f.Ally end
	return floor((f.Id + 2) / 3)
end

local function befriend(m, f)
	m.Group = f.Group
	m.Ally = side(f)
	m.Hostile = false
	pcall(function() m.ShowAsHostile = false end)
	pcall(function() m.HostileType = 0 end)
end

-- the doors of the map's stables: {x, y, z, nx, ny} (the facet's middle and its outward normal)
local function stableDoors()
	local stable = const.HouseType and const.HouseType.Stables
	if not stable or not evt.house or Game.Version ~= 8 then return {} end
	local events = {}
	local function check(ev, hid)
		local h = type(hid) == "number" and hid > 0 and hid < Game.Houses.count and Game.Houses[hid]
		if h and h.Type == stable then events[ev] = true end
	end
	-- the map's own events: EnterHouse commands (0x02) in the loaded .evt (MM8: buffer 0x5C9830,
	-- size at 0x5C7024; a command is len u1, event u2, line u1, cmd u1, then its parameters)
	local buf, size = 0x5C9830, mem.u4[0x5C7024]
	for _, l in Game.MapEvtLines do
		local o = l.Offset
		if o >= 0 and o + 9 <= size and mem.u1[buf + o + 4] == 2 then
			check(l.Event, mem.u4[buf + o + 5])
		end
	end
	-- doors made in the map's Lua script (evt.HouseDoor)
	for ev, hid in pairs(evt.house) do check(ev, hid) end
	if not next(events) then return {} end
	local doors = {}
	for _, m in Map.Models do
		local best = {}                                          -- one door per event and building: its widest wall facet
		for _, f in m.Facets do
			if events[f.Event] then
				local nx, ny = f.NormalX / 65536, f.NormalY / 65536
				local l = math.sqrt(nx * nx + ny * ny)
				local w = (f.MaxX - f.MinX) + (f.MaxY - f.MinY)
				if l > 0.3 and (not best[f.Event] or w > best[f.Event][6]) then
					best[f.Event] = {(f.MinX + f.MaxX) / 2, (f.MinY + f.MaxY) / 2, f.MinZ, nx / l, ny / l, w}
				end
			end
		end
		for _, d in pairs(best) do doors[#doors + 1] = d end
	end
	return doors
end

local function nearest(list, x, y)
	local best, bd
	for _, f in ipairs(list) do
		local d = (f.X - x) ^ 2 + (f.Y - y) ^ 2
		if not bd or d < bd then best, bd = f, d end
	end
	return best
end

local function insideModel(x, y)
	for _, m in Map.Models do
		if x > m.MinX and x < m.MaxX and y > m.MinY and y < m.MaxY then return true end
	end
end

-- horses tied in a row in front of each stable door
local function placeHorses(folk)
	local n, doors = 0, stableDoors()
	for _, d in ipairs(doors) do
		local x0, y0, z0, nx, ny = unpack(d)
		if insideModel(x0 + nx * STABLE_GAP, y0 + ny * STABLE_GAP) then
			nx, ny = -nx, -ny                                    -- the facet faced into the building
		end
		local tx, ty = -ny, nx                                   -- along the wall
		local k = random(STABLE_HORSES[1], STABLE_HORSES[2])
		local dir = floor(math.atan2(ny, nx) / (2 * math.pi) * 2048) % 2048   -- facing out, away from the wall
		for i = 1, k do
			local off = (i - (k + 1) / 2) * STABLE_SPACING
			local x, y = floor(x0 + nx * STABLE_GAP + tx * off), floor(y0 + ny * STABLE_GAP + ty * off)
			local ok, z = pcall(Map.GetGroundLevel, x, y)
			z = ok and z or z0
			local id = HORSE + random(0, HORSES - 1)
			local ok2, m = pcall(SummonMonster, id, x, y, z, true)
			if ok2 and m then
				pcall(m.LoadFramesAndSounds, m)
				local f = nearest(folk, x, y)
				if f then befriend(m, f) else m.Hostile = false end
				m.MoveType = 0                                   -- short wandering around its post
				m.GuardX, m.GuardY, m.GuardZ, m.GuardRadius = x, y, z, 0
				m.Direction = dir
				n = n + 1
			end
		end
	end
	return n, #doors
end

local function pick(pool)
	local sum = 0
	for _, e in ipairs(pool) do sum = sum + e[2] end
	local r = random() * sum
	for _, e in ipairs(pool) do
		r = r - e[2]
		if r < 0 then return e[1] end
	end
	return pool[1][1]
end

local function place()
	local name = (Map.Name or ""):lower()
	local pool = TOWNS[name]
	if not pool or mapvars.MMMWE_TownAnimals then return end
	if Game.MonstersTxt.count <= RAT + 2 then return end

	local folk, pets, own = {}, {}, 0
	for i = 0, Map.Monsters.count - 1 do
		local m = Map.Monsters[i]
		if m.HP > 0 and m.AIState ~= const.AIState.Removed then
			if DOMESTIC[m.Id] then
				-- the map's own animal: same kind, a random colouring
				local base = m.Id - (m.Id - CAT) % 3
				local id = base + random(0, 2)
				if id ~= m.Id then
					m.Id = id
					pcall(m.LoadFramesAndSounds, m)
				end
				pets[#pets + 1] = m
				own = own + 1
			elseif isPeasant(m.Id) then
				folk[#folk + 1] = m
			end
		end
	end
	mapvars.MMMWE_TownAnimals = true
	mapvars.MMMWE_TownAnimalsSide = true
	if #folk > 0 then
		for _, m in ipairs(pets) do befriend(m, folk[random(#folk)]) end
	end
	if #folk < MIN_PEASANTS then return end

	local n = own > 0 and random(EXTRA[1], EXTRA[2]) or min(COUNT[2], max(COUNT[1], floor(#folk / 2)))
	local placed = 0
	for _ = 1, n do
		local f = folk[random(#folk)]
		local kind = pick(pool)
		local id = SINGLE[kind] and kind or kind + random(0, 2)
		local a = random() * 2 * math.pi
		local d = random(SPREAD[1], SPREAD[2])
		local x, y = f.X + floor(math.cos(a) * d), f.Y + floor(math.sin(a) * d)
		local ok, m = pcall(SummonMonster, id, x, y, f.Z, true)
		if ok and m then
			pcall(m.LoadFramesAndSounds, m)
			befriend(m, f)
			placed = placed + 1
		elseif not ok then
			warn("SummonMonster: %s", tostring(m))
		end
	end
	if MF.LogInfo then MF.LogInfo("town animals: %d placed on %s (%d townsfolk, %d of its own recoloured)", placed, name, #folk, own) end
end

-- a map handled before the animals took the townsfolk's side: the domestic animals, and the
-- couatls, bats and dragonflies that share a group with the townsfolk (placed by this script)
local function migrate()
	local name = (Map.Name or ""):lower()
	if not TOWNS[name] or not mapvars.MMMWE_TownAnimals or mapvars.MMMWE_TownAnimalsSide then return end
	mapvars.MMMWE_TownAnimalsSide = true
	local folk, byGroup, list = {}, {}, {}
	for i = 0, Map.Monsters.count - 1 do
		local m = Map.Monsters[i]
		if m.HP > 0 and m.AIState ~= const.AIState.Removed then
			if isPeasant(m.Id) then
				folk[#folk + 1] = m
				byGroup[m.Group] = byGroup[m.Group] or m
			elseif DOMESTIC[m.Id] or SINGLE[m.Id] then
				list[#list + 1] = m
			end
		end
	end
	if #folk == 0 then return end
	local n = 0
	for _, m in ipairs(list) do
		local f = byGroup[m.Group]
		if f or DOMESTIC[m.Id] then
			befriend(m, f or folk[random(#folk)])
			n = n + 1
		end
	end
	if MF.LogInfo then MF.LogInfo("town animals: %d set to the townsfolk's side on %s", n, name) end
end

-- the stable horses, once per refill of a town (their own flag, so towns visited before get them too)
local function horses()
	local name = (Map.Name or ""):lower()
	if not TOWNS[name] then return end
	if mapvars.MMMWE_StableHorses2 then                         -- tied still by an earlier version: let them wander
		for i = 0, Map.Monsters.count - 1 do
			local m = Map.Monsters[i]
			if m.Id >= HORSE and m.Id < HORSE + HORSES and m.MoveType == 5 then m.MoveType = 0 end
		end
		return
	end
	if Game.MonstersTxt.count < HORSE + HORSES then return end
	local folk = {}
	for i = 0, Map.Monsters.count - 1 do
		local m = Map.Monsters[i]
		if m.Id >= HORSE and m.Id < HORSE + HORSES then      -- horses an earlier version let loose among the folk
			m.AIState = const.AIState.Removed
			m.HP = 0
		end
		if m.HP > 0 and m.AIState ~= const.AIState.Removed and isPeasant(m.Id) then folk[#folk + 1] = m end
	end
	local n, doors = placeHorses(folk)
	if n > 0 then mapvars.MMMWE_StableHorses2 = true end        -- no stable found: looked for again next time
	if MF.LogInfo then MF.LogInfo("town animals: %d horses at %d stable doors of %s", n, doors, name) end
end

function events.AfterLoadMap()
	for _, f in ipairs({migrate, place, horses}) do        -- the stable horses last: not counted as the town's own
		local ok, err = pcall(f)
		if not ok then warn("%s", tostring(err)) end
	end
end

-- the stable horses' leash: one past STABLE_LEASH from its post (GuardX/Y) and not busy turns
-- back towards it and walks (AIState Active: the game's own wandering walk, along Direction)
local nextLeash = 0
local LEASH_STATES = {[const.AIState.Stand] = true, [const.AIState.Active] = true,
	[const.AIState.Fidget] = true, [const.AIState.Pursue] = true}
function events.Tick()
	if not mapvars.MMMWE_StableHorses2 then return end
	if Game.Time < nextLeash and nextLeash - Game.Time <= const.RTSecond then return end
	nextLeash = Game.Time + const.RTSecond / 2
	for i = 0, Map.Monsters.count - 1 do
		local m = Map.Monsters[i]
		if m.Id >= HORSE and m.Id < HORSE + HORSES and m.HP > 0 and not m.Hostile and LEASH_STATES[m.AIState] then
			local dx, dy = m.GuardX - m.X, m.GuardY - m.Y
			if dx * dx + dy * dy > STABLE_LEASH * STABLE_LEASH then
				m.Direction = floor(math.atan2(dy, dx) / (2 * math.pi) * 2048) % 2048
				if m.AIState ~= const.AIState.Active then
					m.AIState = const.AIState.Active
					m.CurrentActionLength = const.RTSecond * 2
					m.CurrentActionStep = 0
				end
			end
		end
	end
end

function events.LeaveMap() nextLeash = 0 end

-- an animal of the town speaks for itself instead of repeating the townsfolk's street talk
function events.SpeakWithMonster(t)
	local m = t.Monster
	if not m or m.Hostile then return end
	local kind
	if m.Id >= HORSE and m.Id < HORSE + HORSES then
		kind = HORSE
	elseif DOMESTIC[m.Id] then
		kind = m.Id - (m.Id - CAT) % 3
	elseif SINGLE[m.Id] and m.Ally ~= 0 and TOWNS[(Map.Name or ""):lower()] then
		kind = m.Id
	end
	local list = kind and LINES[kind]
	if list then t.Result = Tx(list[random(#list)]) end
end

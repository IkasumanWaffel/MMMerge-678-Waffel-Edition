--[[
	MMMWE_SmithApprentice.lua - the blacksmith's apprentice (01.12.26)

	An apprentice (NPC 715, an unused "contest winner" row, renamed) waits in the weapon shop the
	party enters (EnterHouse) and, on each map, in its first weapon shop with room. He explains
	the smiths' work of MMMWE_WeaponReinforce.lua: reinforcement, ore, requirements and scaling,
	the master smiths, and (01.12.26) infuses weapons with gems: "Infusing a weapon" opens one topic
	per infusion for the weapon the current character holds (Shift: the bow), and "Take out" on the
	infusion it has.

	A house shows at most A.MaxInHouse people: the game crashes past that (see
	MMMWE_RepHerald.lua).
--]]

local MF = Merge.Functions
local Tx = MF.Text

local A = {
	NPC = 715, Pic = 934,  -- (01.12.26) Grant Valandir's face (NPC 352, Emerald Island)
	-- Emerald Island's apprentice is Grant himself, who lives in the back of Tor's shop; the
	-- others get a first name of NPC names.txt, fixed per shop
	Named = {["7out01.odm"] = "Grant Valandir"},   -- Emerald Island (out01 is Dagger Wound)
	-- the game shows 4 topics of an NPC (Game.DialogTopicsLimit); he has 6, so the limit is
	-- raised while he talks and put back for everyone else
	Topics = 6,
	Skip = {Grant = true},
	MaxInHouse = 6,
	WeaponShop = 1,       -- house type
	Infusion = true,      -- (01.12.26) infusion is in: his Infuse topics (MMMWE_WeaponReinforce.lua)
}
MF.SmithApprenticeSettings = A

local function nameFor(house)
	local own = A.Named[(Map.Name or ""):lower()]
	if own then return own end
	local list = {}
	for _, s in ipairs(Game.NPCNames and Game.NPCNames.M or {}) do
		if s ~= "" and not A.Skip[s] then list[#list + 1] = s end
	end
	if #list == 0 then return Tx"Blacksmith's Apprentice" end
	return string.format(Tx"%s the Apprentice", list[(house * 7919) % #list + 1])
end

local function prepare(house)
	local npc = Game.NPC[A.NPC]
	local name = nameFor(house)
	if npc.Name ~= name then npc.Name = name end
	npc.Pic = A.Pic
	for i = 0, 5 do npc.Events[i] = 0 end
end

local function peopleIn(house)
	local n = 0
	for i, npc in Game.NPC do
		if i ~= A.NPC and npc.House == house then n = n + 1 end
	end
	return n
end

local function isWeaponShop(house)
	local h = house and house > 0 and Game.Houses[house]
	return h and h.Type == A.WeaponShop or false
end

local function place(house)
	if not house then return end
	prepare(house)
	if Game.NPC[A.NPC].House ~= house then evt.MoveNPC{A.NPC, house} end
end

-- the weapon shop entered, if it has room
function events.EnterHouse(i)
	local ok, err = pcall(function()
		if isWeaponShop(i) and peopleIn(i) < A.MaxInHouse then place(i) end
	end)
	if not ok and MF.LogWarning then MF.LogWarning("MMMWE smith's apprentice: " .. tostring(err)) end
end

-- each map: its first weapon shop with room
function events.LoadMap()
	local ok, err = pcall(function()
		for i, v in Game.HousesExtra do
			if v.Map == Map.MapStatsIndex and isWeaponShop(i) and peopleIn(i) < A.MaxInHouse then
				place(i)
				return
			end
		end
	end)
	if not ok and MF.LogWarning then MF.LogWarning("MMMWE smith's apprentice: " .. tostring(err)) end
end

local DefaultLimit
function events.ShowNPCTopics(i)
	local ok, err = pcall(function()
		DefaultLimit = DefaultLimit or Game.DialogTopicsLimit
		local want = i == A.NPC and math.max(A.Topics, DefaultLimit) or DefaultLimit
		if Game.DialogTopicsLimit ~= want then Game.DialogTopicsLimit = want end
	end)
	if not ok and MF.LogWarning then MF.LogWarning("MMMWE smith's apprentice: " .. tostring(err)) end
end

---------------------------------------------------------------------------
-- what he says
---------------------------------------------------------------------------

local function settings() return MF.WeaponReinforceSettings or {} end

Greeting{
	Name = "MMMWE_SmithApprentice_Greet",
	NPC = A.NPC,
	GetGreeting = function()
		return Tx"\"Master's busy at the anvil, but I can tell you how the work goes. Ask away, and mind the sparks.\""
	end,
}

local function topic(slot, name, title, text)
	Quest{
		Name = "MMMWE_SmithApprentice_" .. name,
		NPC = A.NPC,
		Slot = slot,
		Quest = false,
		CanShow = function() return name ~= "Infusion" or A.Infusion end,
		GetTopic = function() return title end,
		Execute = function() Message(type(text) == "function" and text() or text) end,
	}
end

topic(0, "Reinforce", Tx"Reinforcing a weapon", function()
	local R = settings()
	return string.format(Tx"\"Hold the weapon you want worked and ask the master: Reinforce, at the bottom of his list. Every level makes the blade's own blow a tenth stronger and adds to your aim: +1 a level, +2 on the famous weapons. Common weapons go to +%d, artifacts, relics and the like to +%d.\n\nEach level wants ore and gold. Iron for +1 and +2, Siertal for +3 and +4, Phylt for +5 and +6, Kergar for +7 and +8, two Erudine for +9 and a single Stalt for +10. The even levels take two pieces. The gold is a tenth of the weapon's price for every level it reaches.\n\nMy master works up to +%d. Past that, and on the famous weapons, only a master smith will do. Hold Shift when you ask, and he works on your bow instead.\n\nIf you know the Repair craft yourself, use the ore on the one holding the weapon and do the work in the field, no gold, common weapons only. Hold Ctrl, and the ore is smelted instead.\"",
		R.RegularMax or 10, R.UniqueMax or 5, R.ShopMax or 6)
end)

topic(1, "Ore", Tx"Ore", Tx"\"Six grades of ore there are: Iron, Siertal, Phylt, Kergar, Erudine and Stalt, each rarer than the one before. We keep some in stock, the common grades most of all; a shop selling better weapons gets better ore. The rest you dig out of the rocks and the mines, or find on those who did.\n\nTwo pieces of one grade can be smelted into one of the next, if your hands know Repair well enough: Siertal wants a Novice at 3, Stalt a Grand Master at 15. Use the ore on someone with Ctrl held down.\"")

topic(2, "Requirements", Tx"Requirements and scaling", Tx"\"A weapon asks something of the one who swings it: strength or a sure eye, and practice with it. The finer the weapon, the more it asks. Only what is truly yours counts there: no spell, potion or ring makes you worthy of a blade. A staff is happy with strength, a sharp mind or a strong spirit, whichever you have most of.\n\nFall short and the weapon fights you: half its bite, none of its aim, fewer parries, slower swings, fewer telling blows, and a famous weapon keeps its gifts to itself.\n\nMeet it, and the weapon grows with you. Heavy blades and hammers draw on Might, light blades, spears and bows on Accuracy, staves on the mind or the spirit as well. Look at a weapon's card to see what it asks and what it draws on. Reinforcing it sharpens that too, at +4 and again at +8. Crossbows take nothing from you: they hit as hard as they are built to.\"")

topic(3, "Masters", Tx"Master smiths", Tx"\"Master smiths work past +6 and on the famous weapons. In Enroth there's the one in Paradise Valley. In Antagarich, Celeste has one and so does the Pit, if you're welcome there. Here in Jadame, the Island of Regna has one, and the smiths of Garrote Gorge and Balthazar's Lair will take your work once they count you as allies.\"")

topic(5, "Infusion", Tx"About infusion", Tx"\"That's my part of the trade: setting a gem into a common weapon so it suits the one who swings it. The reinforcing stays as it was.\n\nA warm gem makes it Heavy: it draws far more on Might and nothing on the eye. A blue one makes it Sharp: the other way round. A purple one, Arcane: it draws on the mind or the spirit, like a staff, for those who think more than they lift. A green one, Raw: hits harder at once, grows little with you, and asks a third less. A diamond, Refined: a bit more of both Might and Accuracy, but a lighter blow.\n\nThe gem must be worth at least half the weapon's price, and I ask a quarter of it in gold. A new gem replaces the old infusion; taking one out costs the same gold. Famous weapons I won't touch, and a crossbow takes only Raw. If your hands know Repair as a Master, set the gem yourself: use it on the one holding the weapon.\"")

-- the work: a branch with one topic per infusion and Back
local function current()
	return Party[math.max(Game.CurrentPlayer, 0)]
end

Quest{
	Name = "MMMWE_SmithApprentice_InfuseMenu",
	NPC = A.NPC, Slot = 4, Quest = false,
	CanShow = function() return A.Infusion and MF.WeaponInfusions ~= nil end,
	Texts = {Topic = Tx"Infusing a weapon"},
	Execute = function() QuestBranchScreen("Infuse") end,
}

for k = 1, 5 do
	Quest{
		Name = "MMMWE_SmithApprentice_Infuse" .. k,
		NPC = A.NPC, Branch = "Infuse", Slot = k - 1, Quest = false,
		CanShow = function() return MF.WeaponInfusions ~= nil end,
		GetTopic = function()
			local x = MF.WeaponInfusions[k]
			local pl = current()
			local gold = MF.WeaponUninfuseCost(pl)
			local it = gold and select(2, MF.WeaponUninfuseCost(pl))
			if it and MF.WeaponInfusion(it) == k then
				return string.format(Tx"Take out %s (%d gold)", x.Name, gold)
			end
			local p = MF.WeaponInfusePlan(pl, k, true)
			if p then return string.format(Tx"%s: %s, %d gold", x.Name, Game.ItemsTxt[p.Gem].Name, p.Gold) end
			return string.format(Tx"%s (can't)", x.Name)
		end,
		Execute = function()
			local pl = current()
			local gold, it = MF.WeaponUninfuseCost(pl)
			if it and MF.WeaponInfusion(it) == k then MF.WeaponUninfuse(pl) return end
			local p, why = MF.WeaponInfusePlan(pl, k, true)
			if not p then Message(why) return end
			MF.WeaponInfuse(pl, k)
		end,
	}
end

Quest{
	Name = "MMMWE_SmithApprentice_InfuseBack",
	NPC = A.NPC, Branch = "Infuse", Slot = 5, Quest = false,
	Texts = {Topic = Tx"Back"},
	Execute = function() ExitQuestBranch() end,
}

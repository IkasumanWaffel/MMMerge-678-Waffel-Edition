-- mock test of MMMWE_WeaponReinforce.lua: loads the real script with the game stubbed, then
-- compares the character screen's range with what the roll hooks make of the same rolls, and
-- the damage of a hit under three formulas (vanilla, 02.12.26 flat, 03.12.26 multiplier)
local SCRIPT = arg[1]
debug.setmetatable(0, {__index = {div = function(a, b) return a // b end}})

-- the stat effect as the character screen showed it: 51 +11, 55 +12, 60 +13, 65 +14, 84 +17,
-- 105 +20, 115 +21, 125 +22, 400 +40 (fitted; between the points one step per 5, 7 or 10)
local STEPS = {{0, 0}, {5, 1}, {10, 3}, {15, 5}, {20, 7}, {25, 8}, {30, 9}, {35, 10}, {50, 11},
	{55, 12}, {60, 13}, {65, 14}, {70, 15}, {77, 16}, {84, 17}, {91, 18}, {98, 19}, {105, 20},
	{115, 21}, {125, 22}, {150, 24}, {175, 26}, {200, 28}, {250, 31}, {300, 34}, {350, 37}, {400, 40}}
local function effect(v)
	local e = 0
	for _, s in ipairs(STEPS) do if v >= s[1] then e = s[2] end end
	return e
end

local ITEMS = dofile("/tmp/mock/items.lua")
local KEYS = {}
for k in pairs(ITEMS) do KEYS[#KEYS + 1] = k end
table.sort(KEYS)
local POS = {}
for i, k in ipairs(KEYS) do POS[k] = i end
local ItemsTxt = setmetatable({}, {__index = ITEMS, __call = function(self, _, k)
	local i = k and POS[k] or 0
	local n = KEYS[i + 1]
	if n then return n, ITEMS[n] end
end})

local HOOKS = {}
local function any() return setmetatable({}, {__index = function() return any() end, __call = function() return any() end,
	__newindex = function() end}) end

const = {Skills = {Staff = 0, Sword = 1, Dagger = 2, Axe = 3, Spear = 4, Bow = 5, Mace = 6, Blaster = 7,
	Shield = 8, Unarmed = 33}, Stats = {MeleeDamageBase = 1}, Screens = {House = 13}}
Game = {ItemsTxt = ItemsTxt, GetStatisticEffect = effect, CurrentPlayer = 0, HouseScreen = 0}
setmetatable(Game, {__index = function() return any() end})
events = setmetatable({}, {__newindex = function() end, __index = function() return function() end end})
mem = setmetatable({autohook = function(addr, f) HOOKS[addr] = f end, StaticAlloc = function() return 0x1000 end,
	u4 = setmetatable({}, {__index = function() return 0 end, __newindex = function() end})},
	{__index = function() return function() end end})
Merge = {Functions = {Text = function(s) return s end, LogInfo = function() end, LogWarning = function() end}}
function SplitSkill(v) return v % 64, v // 64 end
function RGB() return 0 end
Tx = Merge.Functions.Text
CustomUI = nil

-- players
local SIZE = 0x1D28
local players = {}
Party = {PlayersArray = setmetatable({["?ptr"] = 0x10000}, {__index = function(t, i)
	if i == 0 then return {["?size"] = SIZE} end
	return players[i] end})}
Party.PlayersArray[0] = nil
local function newPlayer(idx, s)
	local p = {Items = {}, ItemMainHand = 0, ItemExtraHand = 0, ItemBow = 0, Skills = {}}
	for k, v in pairs(s) do p[k] = v end
	function p:GetMight() return self.M end
	function p:GetAccuracy() return self.A end
	function p:GetIntellect() return self.I end
	function p:GetPersonality() return self.P end
	players[idx] = p
	rawset(Party.PlayersArray, idx, nil)
	return p
end

local ok, err = pcall(dofile, SCRIPT)
if not ok then print("LOAD ERROR", err) os.exit(1) end
local MF = Merge.Functions
assert(HOOKS[0x48C806] and HOOKS[0x48C920] and HOOKS[0x48CB77], "roll hooks not installed")

local function weapon(n, level)
	return {Number = n, Charges = level and level > 0 and (9000 + level) or 0, Broken = false}
end
local function equip(p, hand, n, level)
	local slot = #p.Items + 1
	p.Items[slot] = weapon(n, level)
	if hand == "Main" then p.ItemMainHand = slot elseif hand == "Extra" then p.ItemExtraHand = slot else p.ItemBow = slot end
end

-- one roll through the hook of a hand: dice part in the register, bonus in eax
local function hooked(pi, hand, dice, bonus)
	local base = 0x10000
	local d = {eax = bonus}
	local addr, reg, plReg = 0x48C806, "esi", "edi"
	if hand == "Extra" then addr, reg = 0x48C920, "ebx" elseif hand == "Bow" then addr, reg, plReg = 0x48CB77, "esi", "ebx" end
	d[reg], d[plReg] = dice, base + pi * SIZE
	HOOKS[addr](d)
	return d[reg] + d.eax
end

return {MF = MF, newPlayer = newPlayer, equip = equip, hooked = hooked, effect = effect, ITEMS = ITEMS, players = players}

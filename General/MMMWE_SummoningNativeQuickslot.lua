local MF = Merge.Functions
local Quick = ExtraQuickSpells
local Tx = MF.Text or function(s) return s end
local ADVENTURE, BOOK = const.Screens.Game, const.Screens.SpellBook
local ACTIVATE, ASSIGN = 25, 88
local NATIVE_CURRENT_PLAYER = 0x519350
local QUICK_KEY, QUEUE_KEY = 0x42E80A, 0x42E8AF
local SHIFT_CLICK, QUEUE_CLICK = 0x421601, 0x421615

local function selectedPlayer()
	local slot = Game.CurrentPlayer
	if slot >= 0 and slot < Party.count and mem.u4[NATIVE_CURRENT_PLAYER] == slot + 1 then
		return Party[slot]
	end
end

local function redirectKey(d)
	if Quick.NativeSummoningReady and Game.CurrentScreen == ADVENTURE
		and Quick.GetSummoningSlot(selectedPlayer(), 0) ~= nil then
		d:push(QUEUE_KEY)
		return true
	end
end

local function redirectShiftClick(d)
	if not Quick.NativeSummoningReady or Game.CurrentScreen ~= ADVENTURE then return end
	local player = selectedPlayer()
	if player and d.eax == player["?ptr"] and Quick.GetSummoningSlot(player, 0) ~= nil then
		d:push(QUEUE_CLICK)
		return true
	end
end

local function install()
	local signatures = {
		{QUICK_KEY, 0x39, 0x1D, 0xD8, 0x37, 0x4F, 0},
		{SHIFT_CLICK, 0x0F, 0xB6, 0x88, 0x45, 0x1C, 0, 0},
		{QUEUE_KEY, 0xA1, 0x30, 0xE3, 0x51, 0, 0x33, 0xFF},
		{QUEUE_CLICK, 0xA1, 0x30, 0xE3, 0x51, 0},
		{0x42E8C2, 0xC7, 0x04, 0x85, 0x34, 0xE3, 0x51, 0, ACTIVATE, 0, 0, 0},
		{0x421626, 0xC7, 0x04, 0x85, 0x34, 0xE3, 0x51, 0, ACTIVATE, 0, 0, 0},
		{0x431DED, 0x88, 0x87, 0x45, 0x1C, 0, 0},
		{0x431E4A, 0x88, 0x9E, 0x45, 0x1C, 0, 0},
	}
	for _, signature in ipairs(signatures) do
		local expected = string.char(unpack(signature, 2))
		assert(mem.string(signature[1], #expected, true) == expected,
			string.format("unexpected instruction at 0x%X", signature[1]))
	end
	mem.autohook(QUICK_KEY, redirectKey, 6)
	mem.autohook(SHIFT_CLICK, redirectShiftClick, 7)
end

function events.GameInitialized2()
	if Quick.NativeSummoningReady then return end
	local ok, why = pcall(install)
	Quick.NativeSummoningReady = ok
	if not ok and MF.LogWarning then
		MF.LogWarning("Summoning native quickslot unavailable: %s", tostring(why))
	end
end

function events.Action(t)
	if not Quick.NativeSummoningReady or t.Handled then return end
	local screen = Game.CurrentScreen
	if t.Action == ACTIVATE and t.Param == 0 and t.Param2 == 0 and screen == ADVENTURE then
		local player = selectedPlayer()
		local key = Quick.GetSummoningSlot(player, 0)
		if key == nil then return end

		-- Other UI handlers can reset Handled. Consume the action itself before casting.
		t.Action, t.Param, t.Param2, t.Handled = 0, 0, 0, true
		if Game.Paused then return end
		local ok, why
		if MF.ActivateSummoningAbility then ok, why = MF.ActivateSummoningAbility(player, key) end
		if not ok then Game.ShowStatusText(why or Tx"Summoning unavailable") end
	elseif t.Action == ASSIGN and screen == BOOK
		and (not MF.IsSummoningPageOpen or not MF.IsSummoningPageOpen()) then
		-- Stock action 88 writes or clears the ordinary byte for the selected character.
		local player = selectedPlayer()
		if player then Quick.ClearSummoningSlot(player, 0) end
	end
end

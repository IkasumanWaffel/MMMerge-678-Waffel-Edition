-- Phase 5.3: read-only servant statistics on the adventure screen.
local MF = Merge.Functions
local Tx = MF.Text or function(s) return s end
local user32, gdi32, kernel32 = mem.dll.user32, mem.dll.gdi32, mem.dll.kernel32
local ffiOK, ffi = pcall(require, "ffi")
local floor, ceil, min, max = math.floor, math.ceil, math.min, math.max

local POLL_MS = 150
local GAME_W, GAME_H, BASE_H = 640, 480, 1200
local MAX_BOTTOM = 360 -- leave room for the party display
local WHITE, GOLD, OUTLINE = 0xFFFFFF, 0xA0E0FF, 0x505050 -- Win32 BGR
local CLASS = "MMMWE_SummonDisplay"
local WS_OVERLAY = 0x080800A8 -- NOACTIVATE, LAYERED, TOOLWINDOW, TRANSPARENT, TOPMOST
local SW_HIDE, SW_SHOWNA, ULW_ALPHA = 0, 8, 2
local BLACKNESS, WHITENESS = 0x00000042, 0x00FF0062

local enabled, fontSize, top = true, 22, 110
local nextPoll, missedFrames, sawAdventure = 0, 0, false
local hwnd, hInstance, classAtom = 0, 0, 0
local font, fontPixels, measureDC = 0, 0, 0
local scratch, rect, point, size, source, blend, bitsOut
local black, white
local visible, lastKey, lastError

local damageNames = {}
for name, id in pairs(const.Damage) do
	if type(id) == "number" then damageNames[id] = name end
end
damageNames[const.Damage.Phys] = "Physical"

-- Use HPSPDisplay's thresholds and colors.
local function hpColor(hp, full)
	if full <= 0 then return 0x666666 end
	local ratio = hp / full
	if ratio > 1 then return 0x00FF00 end
	if ratio > 0.50 then return WHITE end
	if ratio > 0.25 then return 0x00FFFF end
	return 0x0000FF
end

local function duration(ticks)
	local seconds = ceil(max(0, ticks) * 60 / const.Minute)
	return string.format("%d:%02d", floor(seconds / 60), seconds % 60)
end

local function collectRows()
	local rows, key = {}, {}
	local snapshot = MF.GetActiveSummonInfo
	if not snapshot then return rows, "" end
	for slot = 0, Party.count - 1 do
		local info = snapshot(Party[slot])
		if info then
			local name = info.CreatureName
			if info.SummonTier == 5 then name = string.format(Tx"%s (%s)", name, Tx"Legendary") end
			local hp = string.format(Tx"HP %d/%d", info.HP, info.FullHP)
			local attack = string.format(Tx"%dd%d%+d %s", info.DamageDiceCount,
				info.DamageDiceSides, info.DamageAdd, Tx(damageNames[info.DamageType] or "?"))
			local time = string.format(Tx"  Left %s", duration(info.Remaining))
			local empower = info.EmpowerRemaining and string.format(Tx"  Empower %s", duration(info.EmpowerRemaining))
			local owner = string.format(Tx"  AC %d  |  %s", info.ArmorClass, info.SummonerName)
			local color = hpColor(info.HP, info.FullHP)
			local entry = {
				{{name, GOLD}},
				{{hp, color}, {owner, WHITE}},
				{{attack .. time, WHITE}},
			}
			if empower then entry[3][2] = {empower, GOLD} end
			rows[#rows + 1] = entry
			key[#key + 1] = table.concat({name, hp, color, owner, attack, time, empower or ""}, "\0")
		end
	end
	return rows, table.concat(key, "\1")
end

local function hide()
	if visible and hwnd ~= 0 then user32.ShowWindow(hwnd, SW_HIDE) end
	visible, lastKey, nextPoll = false, nil, 0
end

local function setOptions(show, fontValue, topValue)
	local pixels = min(32, max(14, floor(fontValue)))
	local y = min(220, max(50, floor(topValue)))
	if enabled == show and fontSize == pixels and top == y then return end
	enabled, fontSize, top = show, pixels, y
	if not show then hide()
	else lastKey, nextPoll = nil, 0 end
end
MF.SetSummonDisplayOptions = setOptions
if MF.ApplyOverlayFonts then MF.ApplyOverlayFonts() end

local function ensureScratch()
	if scratch then return end
	local buf = mem.malloc(88)
	assert(buf and buf ~= 0, "could not allocate overlay buffers")
	scratch = buf
	mem.fill(scratch, 88, 0)
	-- The first 40 bytes hold either WNDCLASSA or BITMAPINFOHEADER.
	rect, point, size = scratch + 40, scratch + 56, scratch + 64
	source, blend, bitsOut = scratch + 72, scratch + 80, scratch + 84
	mem.u4[blend] = 0x01FF0000 -- source alpha, constant alpha 255
end

local function ensureWindow(owner)
	if hwnd ~= 0 and user32.IsWindow(hwnd) ~= 0 then return end
	hwnd, visible = 0, false
	if classAtom == 0 then
		local user = kernel32.GetModuleHandleA("user32.dll")
		local proc = kernel32.GetProcAddress(user, "DefWindowProcA")
		assert(proc ~= 0, "DefWindowProcA unavailable")
		hInstance = kernel32.GetModuleHandleA(0)
		mem.fill(scratch, 40, 0)
		mem.u4[scratch + 4] = proc
		mem.u4[scratch + 16] = hInstance
		mem.u4[scratch + 36] = mem.topointer(CLASS)
		classAtom = user32.RegisterClassA(scratch)
		assert(classAtom ~= 0, "RegisterClassA failed")
	end
	hwnd = user32.CreateWindowExA(WS_OVERLAY, CLASS, CLASS, 0x80000000,
		0, 0, 0, 0, owner, 0, hInstance, 0)
	assert(hwnd ~= 0, "CreateWindowExA failed")
end

local function ensureFont(pixels)
	if font ~= 0 and fontPixels == pixels then return end
	local charset = MF.FontCharset and MF.FontCharset() or 1
	local face = MF.FontFace and MF.FontFace("Sovngarde", "Book Antiqua") or "Book Antiqua"
	local newFont = gdi32.CreateFontA(pixels, 0, 0, 0, 400, 0, 0, 0, charset, 0, 0, 4, 0, face)
	assert(newFont ~= 0, "CreateFontA failed")
	if font ~= 0 then gdi32.DeleteObject(font) end
	font, fontPixels = newFont, pixels
end

local function releaseSurface(s)
	if not s then return end
	gdi32.SelectObject(s.dc, s.original)
	gdi32.DeleteObject(s.bitmap)
	gdi32.DeleteDC(s.dc)
end

local function createSurface(w, h)
	local dc = gdi32.CreateCompatibleDC(0)
	assert(dc ~= 0, "CreateCompatibleDC failed")
	mem.fill(scratch, 40, 0)
	mem.u4[scratch] = 40
	mem.i4[scratch + 4], mem.i4[scratch + 8] = w, -h
	mem.u2[scratch + 12], mem.u2[scratch + 14] = 1, 32
	mem.u4[bitsOut] = 0
	local bmp = gdi32.CreateDIBSection(dc, scratch, 0, bitsOut, 0, 0)
	local pixels = mem.u4[bitsOut]
	local original = bmp ~= 0 and gdi32.SelectObject(dc, bmp) or 0
	if original == 0 or original == -1 or original == 0xFFFFFFFF or pixels == 0 then
		gdi32.DeleteDC(dc)
		if bmp ~= 0 then gdi32.DeleteObject(bmp) end
		error("CreateDIBSection failed")
	end
	return {dc = dc, bitmap = bmp, pixels = pixels, original = original, w = w, h = h}
end

local function ensureSurfaces(w, h)
	if black and white and black.w >= w and black.h >= h then return end
	w = ceil(max(w, black and black.w or 0) / 32) * 32
	h = ceil(max(h, black and black.h or 0) / 32) * 32
	releaseSurface(black)
	releaseSurface(white)
	black, white = nil, nil
	black = createSurface(w, h)
	white = createSurface(w, h)
end

-- CombatLog's black/white alpha recovery, over the servant text block only.
local function recoverPixel(dark, light)
	dark, light = dark % 0x1000000, light % 0x1000000
	if dark == 0 and light == 0xFFFFFF then return 0 end
	if dark == light then return dark + 0xFF000000 end
	local b, g, r = dark % 256, floor(dark / 256) % 256, floor(dark / 65536)
	local wb, wg, wr = light % 256, floor(light / 256) % 256, floor(light / 65536)
	local alpha = floor(255 - ((wb-b) + (wg-g) + (wr-r)) / 3 + 0.5)
	return dark + min(255, max(0, alpha, b, g, r)) * 0x1000000
end

local function recoverAlpha(w, h)
	gdi32.GdiFlush()
	local stride = black.w
	if ffiOK then
		local dst, src = ffi.cast("uint32_t*", black.pixels), ffi.cast("uint32_t*", white.pixels)
		for y = 0, h - 1 do
			for i = y * stride, y * stride + w - 1 do
				dst[i] = recoverPixel(tonumber(dst[i]), tonumber(src[i]))
			end
		end
	else
		for y = 0, h - 1 do
			for i = y * stride * 4, (y * stride + w - 1) * 4, 4 do
				local p = black.pixels + i
				mem.u4[p] = recoverPixel(mem.u4[p], mem.u4[white.pixels + i])
			end
		end
	end
end

local function layout(rows, lineHeight, gap)
	if measureDC == 0 then measureDC = gdi32.CreateCompatibleDC(0) end
	assert(measureDC ~= 0, "could not measure overlay text")
	local old = gdi32.SelectObject(measureDC, font)
	local runs, width, y = {}, 0, 2
	for _, entry in ipairs(rows) do
		for _, line in ipairs(entry) do
			local x = 2
			for _, run in ipairs(line) do
				runs[#runs + 1] = {text = run[1], color = run[2], x = x, y = y}
				mem.i4[size] = 0
				gdi32.GetTextExtentPoint32A(measureDC, run[1], #run[1], size)
				x = x + mem.i4[size]
			end
			width = max(width, x + 3)
			y = y + lineHeight
		end
		y = y + gap
	end
	gdi32.SelectObject(measureDC, old)
	return runs, width, y - gap + 2
end

local function render(surface, fill, runs, w, h)
	local dc = surface.dc
	gdi32.PatBlt(dc, 0, 0, w, h, fill)
	local old = gdi32.SelectObject(dc, font)
	gdi32.SetBkMode(dc, 1)
	gdi32.SetTextColor(dc, OUTLINE)
	for _, run in ipairs(runs) do
		for dx = -1, 1 do
			for dy = -1, 1 do
				if dx ~= 0 or dy ~= 0 then gdi32.TextOutA(dc, run.x + dx, run.y + dy, run.text, #run.text) end
			end
		end
	end
	for _, run in ipairs(runs) do
		gdi32.SetTextColor(dc, run.color)
		gdi32.TextOutA(dc, run.x, run.y, run.text, #run.text)
	end
	gdi32.SelectObject(dc, old)
end

local function draw(owner, rows, textKey)
	ensureScratch()
	if user32.GetClientRect(owner, rect) == 0 then hide(); return end
	local w, h = mem.i4[rect + 8], mem.i4[rect + 12]
	if w <= 0 or h <= 0 then hide(); return end
	mem.i4[point], mem.i4[point + 4] = 0, 0
	if user32.ClientToScreen(owner, point) == 0 then hide(); return end
	local px, py = mem.i4[point], mem.i4[point + 4]
	local key = table.concat({w, h, px, py, fontSize, top, textKey}, "\2")
	if visible and hwnd ~= 0 and user32.IsWindow(hwnd) ~= 0 and key == lastKey then return end

	local scale = min(w / GAME_W, h / GAME_H)
	local gameTop = floor(h - GAME_H * scale)
	local pixels = max(8, floor(fontSize * GAME_H / BASE_H * scale))
	local lineHeight, gap = ceil(pixels * 1.3) + 1, max(2, floor(pixels / 3))
	local x = max(2, floor(12 * scale))
	ensureFont(pixels)
	local runs, width, height = layout(rows, lineHeight, gap)
	local y = max(gameTop + 2, min(gameTop + floor(top * scale), gameTop + floor(MAX_BOTTOM * scale) - height))
	width, height = min(width, w - x), min(height, h - y)
	if width <= 0 or height <= 0 then hide(); return end

	ensureSurfaces(width, height)
	ensureWindow(owner)
	render(black, BLACKNESS, runs, width, height)
	render(white, WHITENESS, runs, width, height)
	recoverAlpha(width, height)
	mem.i4[point], mem.i4[point + 4] = px + x, py + y
	mem.i4[size], mem.i4[size + 4] = width, height
	if user32.UpdateLayeredWindow(hwnd, 0, point, size, black.dc, source, 0, blend, ULW_ALPHA) == 0 then
		error("UpdateLayeredWindow failed: " .. tostring(kernel32.GetLastError()))
	end
	if not visible then user32.ShowWindow(hwnd, SW_SHOWNA) end
	visible, lastKey, lastError = true, key, nil
end

local function adventure()
	return enabled and Game.CurrentScreen == const.Screens.Game and not Game.LoadingScreen
end

function events.AfterDrawNoDialogs()
	if not adventure() then hide(); return end
	local owner = mem.u4[offsets.MainWindow]
	if owner == 0 or user32.GetForegroundWindow() ~= owner or user32.IsIconic(owner) ~= 0 then
		hide()
		return
	end
	sawAdventure = true
	local now = timeGetTime()
	if now < nextPoll then return end
	nextPoll = now + POLL_MS
	local ok, err = pcall(function()
		local rows, key = collectRows()
		if #rows == 0 then
			if visible then hide(); nextPoll = now + POLL_MS end
			return
		end
		draw(owner, rows, key)
	end)
	if not ok then
		hide()
		nextPoll = now + POLL_MS
		if err ~= lastError and MF.LogWarning then MF.LogWarning("SummonDisplay: %s", tostring(err)) end
		lastError = err
	end
end

-- Clear immediately for known interruptions. Match the other overlays'
-- three-frame fallback if the no-dialog render event stops firing.
function events.AfterDrawDialogs() hide() end
function events.ShowMovie() hide() end
function events.BeforeLoadMap() hide() end
function events.LeaveMap() hide() end
function events.AfterLoadMap() hide() end
function events.WindowMessage(t)
	if t.Msg == 0x001C and t.WParam == 0 then hide() end -- WM_ACTIVATEAPP
end

function events.PostRender()
	missedFrames = sawAdventure and 0 or missedFrames + 1
	sawAdventure = false
	if visible and (not adventure() or missedFrames >= 3) then hide() end
end

function events.LeaveGame()
	hide()
	if hwnd ~= 0 then user32.DestroyWindow(hwnd) end
	if classAtom ~= 0 then user32.UnregisterClassA(CLASS, hInstance) end
	releaseSurface(black)
	releaseSurface(white)
	if measureDC ~= 0 then gdi32.DeleteDC(measureDC) end
	if font ~= 0 then gdi32.DeleteObject(font) end
	if scratch then mem.free(scratch) end
	hwnd, classAtom, font, fontPixels, measureDC = 0, 0, 0, 0, 0
	scratch, black, white = nil, nil, nil
	if MF.SetSummonDisplayOptions == setOptions then MF.SetSummonDisplayOptions = nil end
end

-- Status Text History Overlay — last N messages, _G persistence, any resolution
-- v2: Added permanent enchantment damage from Concurrent Enchantments
local LogId = "CombatLog"
local MF = Merge.Functions
local Tx, Tn = Merge.Functions.Text, Merge.Functions.TextKey
MF.LogInit1(LogId)

local user32 = mem.dll.user32
local gdi32 = mem.dll.gdi32
local kernel32 = mem.dll.kernel32

--====================================================
-- CONFIG
--====================================================
local CONFIG = {
    baseW    = 1920,
    baseH    = 1200,
    gameW    = 640,
    gameH    = 480,

    fontSize = 16,
    maxMessages = 10,
    lineSpacing = 20,

    anchor = "absolute",
    ax = 1480,
    ay = 620,
    gx = 160,
    gy = 144,

    textW = 300,
    textH = 18,

    newestColor = 0xFFFFFF,
    oldestColor = 0x666666,

	LogClearDelay = 20	--Time in real-time seconds before the log widget is cleared
}

--====================================================
-- WIN32 CONSTANTS
--====================================================
local WS_EX_LAYERED     = 0x00080000
local WS_EX_TRANSPARENT = 0x00000020
local WS_EX_TOPMOST     = 0x00000008
local WS_POPUP          = 0x80000000
local ULW_ALPHA         = 0x00000002
local SW_HIDE           = 0
local SW_SHOWNA         = 8
local CS_HREDRAW        = 0x0002
local CS_VREDRAW        = 0x0001
local SWP_NOACTIVATE    = 0x0010
local SWP_NOSIZE        = 0x0001
local SWP_NOMOVE        = 0x0002
local COLOR_KEY         = 0x1A001A
local DT_SINGLELINE     = 0x00000020
local DT_NOCLIP         = 0x00000100
local DT_LEFT           = 0x00000000
local DIB_RGB_COLORS    = 0
local ANTIALIASED_QUALITY = 4   -- grayscale (5 is ClearType: coloured fringes)

local MOUSEEVENTF_RIGHTDOWN = 0x0008
local MOUSEEVENTF_RIGHTUP   = 0x0010

--====================================================
-- _G PERSISTENCY
--====================================================
if not _G.MMStatusOverlay then
    _G.MMStatusOverlay = {}
end
local G = _G.MMStatusOverlay

-- Prefer LuaJIT for pixel processing, with an MMExtension memory-access fallback.
local ffiOK, ffi = pcall(require, "ffi")

local function loadOverlayState()
    if vars and vars.CombatLogActive ~= nil then
        return vars.CombatLogActive
    end
    return true
end

local overlayActive    = loadOverlayState()
local overlayHwnd      = 0
local hFont            = 0
local classAtom        = 0
local classNamePtr     = 0
local lastFontKey      = ""

if G.hwnd and G.hwnd ~= 0 and user32.IsWindow(G.hwnd) ~= 0 then
    overlayHwnd = G.hwnd
    hFont = G.font or 0
    classAtom = G.classAtom or 0
    classNamePtr = G.classNamePtr or 0
end

local messages = G.messages or {}
local lastMessageTime = os.clock()

local rectBuf    = mem.StaticAlloc(16)
local clientRect = mem.StaticAlloc(16)
local drawRect   = mem.StaticAlloc(16)
local pointBuf   = mem.StaticAlloc(8)
local bitmapInfo = mem.StaticAlloc(40)
local bitsOut    = mem.StaticAlloc(4) -- MM8 is a 32-bit process
local dstPoint   = mem.StaticAlloc(8)
local srcPoint   = mem.StaticAlloc(8)
local windowSize = mem.StaticAlloc(8)
local blend      = mem.StaticAlloc(4)
local textSize   = mem.StaticAlloc(8)
-- BLENDFUNCTION: AC_SRC_OVER, flags 0, constant alpha 255, AC_SRC_ALPHA
mem.u4[blend] = 0x01FF0000
mem.u4[srcPoint], mem.u4[srcPoint + 4] = 0, 0
local lastPX, lastPY, lastW, lastH = -1, -1, -1, -1
local needRedraw = true

local dialogActive   = false
local afterDrawFired = false
local cutsceneActive = false
local mouseEvent = nil
local postRenderFallback = 0
-- frames in a row without AfterDrawNoDialogs before the log counts a dialog as open and
-- hides itself (a single skipped frame used to clear and redraw it: flicker)
local DIALOG_FRAMES = 3
local missedFrames = 0

local screenW     = 0
local screenH     = 0
local gameScale   = 1
local gameOffsetX = 0
local gameOffsetY = 0
local baseScaleX  = 1
local baseScaleY  = 1
local baseScaleUI = 1   -- game UI scale: uniform, centered horizontally (same as MMMWE_HPSPDisplay)

local toBaseX = CONFIG.baseW / CONFIG.gameW
local toBaseY = CONFIG.baseH / CONFIG.gameH

--====================================================
-- ShowStatusText INTERCEPT
--====================================================
local originalShowStatusText = Game.ShowStatusText

local function pushMessage(text, damageKind)
    if not overlayActive or not text then return end
    -- Win32 DrawText does not interpret MM8's inline StrColor tokens.
    -- Keep native text intact for the caller and use the log's line color.
    text = text:gsub("\f%d%d%d%d%d", "")
    if text == "" then return end
    local n = CONFIG.maxMessages
    for i = n - 1, 1, -1 do
        messages[i] = messages[i - 1]
    end
    messages[0] = {text = text, damageKind = damageKind}
    G.messages = messages
    needRedraw = true
	lastMessageTime = os.clock()
end

Game.ShowStatusText = function(text, duration)
    pushMessage(tostring(text))
    if originalShowStatusText then
        originalShowStatusText(text, duration)
    end
end

--====================================================
-- DAMAGE TO MONSTER DATA INTERCEPT
--====================================================
local damageTypes = {
    [0]  = "Fire",    [1]  = "Air",     [2]  = "Water",   [3]  = "Earth",
    [4]  = "Phys",    [5]  = "Magic",   [6]  = "Spirit",  [7]  = "Mind",
    [8]  = "Body",    [9]  = "Light",   [10] = "Dark",    [12] = "Energy",
    [50] = "Dragon",
    -- physical damage dealt by the party, split by MMMWE_DamageKinds.lua (t.PhysDamageKind)
    [101] = "Slashing", [102] = "Piercing", [103] = "Blunt",
}
local PHYS_KIND_KEY = {Slashing = 101, Piercing = 102, Blunt = 103}

-- Color per damage type (BGR format for Win32 SetTextColor)
local damageTypeColors = {
    [0]  = 0x365AFF,   -- Fire: orange-red
    [1]  = 0x66E0FF,   -- Air: warm yellow
    [2]  = 0xFFB64F,   -- Water: sky blue
    [3]  = 0x4AC38B,   -- Earth: leaf green
    [4]  = 0xC8C8C8,   -- Phys: light gray
    [5]  = 0xFF00CC,   -- Magic: magenta
    [6]  = 0x3AA4FF,   -- Spirit: amber
    [7]  = 0xFF8C8A,   -- Mind: periwinkle
    [8]  = 0xC67FFF,   -- Body: pink
    [9]  = 0xD2F4FF,   -- Light: warm ivory
    [10] = 0xB890A0,   -- Dark: dusky lilac
    [12] = 0xD0C220,   -- Energy: teal
    [50] = 0x0033AA,   -- Dragon: dark red
    [101] = 0xE0E0E0,  -- Slashing: near white
    [102] = 0xA8C8D8,  -- Piercing: light tan
    [103] = 0xA0A0A0,  -- Blunt: mid gray
}

local function postServantDamage(sourceName, monsterName, damageKind, damage, immune, passive)
    if not overlayActive then return end
    local kind = Tx(damageTypes[damageKind] or "?")
    if immune then
        pushMessage(string.format(Tx"%s is immune to %s damage", monsterName, kind), damageKind)
    elseif damage > 0 then
        local amount = string.format("%d %s", damage, kind)
        local message = string.format(Tx"%s hits %s for %s damage", sourceName, monsterName, amount)
        if passive then message = string.format(Tx"%s (%s)", message, passive) end
        pushMessage(message, damageKind)
    end
end

-- Sacrifice resolves outside native attack dispatch.
function MF.ReportSacrificeOutcome(monsterName, damageKind, damage, immune)
    postServantDamage(Tx"Sacrifice", monsterName, damageKind, damage, immune)
end

function MF.ReportSummonPassive(school, source, target, amount)
    if not overlayActive then return end
    if school == "Dark" then
        pushMessage(string.format(Tx"%s restores %d HP with Life Drain on %s", source, amount, target), const.Damage.Dark)
    elseif school == "Water" then
        pushMessage(string.format(Tx"%s slows %s with Chilling Touch", source, target), const.Damage.Water)
    elseif school == "Fire" then
        local label = string.format(Tx"%s (%s)", source, Tx"Burning Splash")
        postServantDamage(label, target, const.Damage.Fire, amount, false)
    end
end

local function getMonsterName(monsterIndex)
    local name = "?"
    pcall(function()
        local mon = Map.Monsters[monsterIndex]
        if mon then name = mon.Name or "?" end
    end)
    if name == "?" or name == "" then
        pcall(function()
            local mon = Map.Monsters[monsterIndex]
            if mon then name = Game.MonstersTxt[mon.Id].Name or "?" end
        end)
    end
    return name
end

local function getPlayerName(playerIndex)
    local name = "?"
    pcall(function()
        local p = Party.Players[playerIndex]
        if p then name = p.Name or "?" end
    end)
    return name
end

-- MM8's ordinary monster-vs-monster attack reaches this return address for
-- both melee and bolts after the hit roll passes. The event's Player field
-- uses the party-attack frame layout, so use MMExtension's attacker context.
local MVM_ATTACK_RETURN = 0x438F1B
local servantHits = setmetatable({}, {__mode="k"})

local function observeServantDamage(t)
    if t.Caller ~= MVM_ATTACK_RETURN or not MF.GetSummonRangedSource or not WhoHitMonster then return end
    local attacker, index = WhoHitMonster()
    if not attacker or not attacker.Monster or attacker.Player or type(index) ~= "number"
        or index ~= t.MonsterIndex or type(attacker.MonsterIndex) ~= "number" then return end
    local action = attacker.MonsterAction
    local spell
    if (action == 2 or action == 3) and MF.GetSummonSpellImpact then
        spell = MF.GetSummonSpellImpact(attacker.ObjectIndex, attacker.MonsterIndex, index)
    end
    if action ~= 0 and action ~= 1 and not spell then return end
    local source, record = MF.GetSummonRangedSource(attacker.MonsterIndex)
    if not source or source["?ptr"] ~= attacker.Monster["?ptr"] then return end
    local target = t.Monster
    if not target or target.HP <= 0 or target.Ally == 9999 then return end
    if not servantHits[attacker] then
        local kind = t.DamageKind
        local school = record.School
        local resistance = school and const.Damage[school] == kind and target[school .. "Resistance"]
        servantHits[attacker] = {
            Map=Map.Name, Index=index, Ptr=target["?ptr"], Id=target.Id, NameId=target.NameId,
            HP=target.HP, Source=getMonsterName(attacker.MonsterIndex),
            Target=getMonsterName(index), Kind=kind,
            Spell=spell,
            Immune=resistance and resistance >= const.MonsterImmune,
        }
    end
    return true
end

function events.AfterMonsterAttacked(t, attacker)
    local hit = servantHits[attacker]
    if not hit then return end
    servantHits[attacker] = nil
    if not overlayActive or t.Handled or Map.Name ~= hit.Map or t.MonsterIndex ~= hit.Index
        or hit.Index >= Map.Monsters.count then return end
    local target = Map.Monsters[hit.Index]
    if target["?ptr"] ~= hit.Ptr or target.Id ~= hit.Id or target.NameId ~= hit.NameId then return end
    local loss = hit.HP - math.max(0, target.HP)
    postServantDamage(hit.Source, hit.Target, hit.Kind, loss, hit.Immune and loss == 0,
        hit.Spell or (attacker.SummonUndeadBane and Tx"Undead Bane"))
end

-- Damage is collected per ATTACK: every CalcDamageToMonster call of one player against one
-- monster that arrives within ATTACK_WINDOW seconds (the weapon hit, then each weapon's
-- enchantment, including the permanent ones MMMWE_ConcurrentEnchantments.lua deals directly).
-- The attack is posted as soon as a different player / monster is hit or the window passes,
-- as ONE line ("Alice hits Goblin for 17 damage (12 Phys, 5 Fire)"), so a dual-wield hit
-- with two enchantments can't push its own parts (or other players' hits) out of the log.
local ATTACK_WINDOW = 0.15          -- seconds (real time)
local KIND_ORDER = {101, 102, 103, 4, 12, 0, 1, 2, 3, 6, 7, 8, 9, 10, 5, 50}   -- Phys first, then the rest

local attack = nil                  -- {key, playerName, monsterName, parts = {[kind] = part}, last}

local function postAttack(a)
    local parts, total, biggest = {}, 0, nil
    local listed = {}
    local function add(kind, part)
        if listed[kind] then return end
        listed[kind] = true
        parts[#parts + 1] = string.format("%d %s%s", part.damage,
            damageTypes[kind] or "?", part.enchant and " (enchant)" or "")
        total = total + part.damage
        if not biggest or part.damage > a.parts[biggest].damage then biggest = kind end
    end
    for _, kind in ipairs(KIND_ORDER) do
        if a.parts[kind] then add(kind, a.parts[kind]) end
    end
    for kind, part in pairs(a.parts) do add(kind, part) end   -- kinds not in KIND_ORDER
    if total <= 0 then return end
    local msg
    if #parts == 1 then
        msg = string.format(Tx"%s hits %s for %s damage", a.playerName, a.monsterName, parts[1])
    else
        msg = string.format(Tx"%s hits %s for %d damage (%s)", a.playerName, a.monsterName,
            total, table.concat(parts, ", "))
    end
    pushMessage(msg, biggest)
end

local function addPart(a, kind, damage, enchant)
    local part = a.parts[kind]
    if part then
        part.damage = part.damage + damage
        part.enchant = part.enchant and enchant
    else
        a.parts[kind] = {damage = damage, enchant = enchant}
    end
end

-- Permanent-enchantment damage that MMMWE_ConcurrentEnchantments.lua took off the monster
-- directly (different element from the temporary enchantment)
local function takePermHits(a, playerIdx, monIdx)
    local q = _G.CE_PermHitQueue
    if not q or #q == 0 then return end
    for i = #q, 1, -1 do
        local ph = q[i]
        if ph.monsterIndex == monIdx and (ph.playerIndex or playerIdx) == playerIdx then
            addPart(a, ph.damageKind, ph.damage, true)
            table.remove(q, i)
        end
    end
end

local function flushDamageAccum()
    if attack then
        if overlayActive then
            postAttack(attack)
        end
        attack = nil
    end
    -- leftovers that belong to no attack (posted on their own)
    local q = _G.CE_PermHitQueue
    if q and #q > 0 then
        if overlayActive then
            for _, ph in ipairs(q) do
                local a = {playerName = getPlayerName(ph.playerIndex or 0),
                    monsterName = getMonsterName(ph.monsterIndex), parts = {}}
                addPart(a, ph.damageKind, ph.damage, true)
                postAttack(a)
            end
        end
        _G.CE_PermHitQueue = {}
    end
end

function events.CalcDamageToMonster(t)
    if not overlayActive then return end
    if observeServantDamage(t) then return end
    local pl = nil
    pcall(function() pl = t.Player end)
    if not pl then return end

    local playerIdx = nil
    pcall(function() playerIdx = pl:GetSlot() end)
    if not playerIdx or type(playerIdx) ~= "number" then return end
    if playerIdx < 0 or playerIdx > 4 then return end

    local monIdx = nil
    pcall(function() monIdx = t.MonsterIndex end)
    if monIdx == nil then
        pcall(function() monIdx = t.Monster end)
    end
    if type(monIdx) == "table" or type(monIdx) == "userdata" then
        local realIdx = nil
        pcall(function() realIdx = monIdx.Index end)
        monIdx = realIdx
    end

    local key = tostring(playerIdx) .. "_" .. tostring(monIdx)
    local now = os.clock()
    if attack and (attack.key ~= key or now - attack.last > ATTACK_WINDOW) then
        flushDamageAccum()
    end
    if not attack then
        attack = {key = key, playerName = getPlayerName(playerIdx),
            monsterName = getMonsterName(monIdx), parts = {}}
    end
    attack.last = now

    -- the permanent-enchantment part comes right before this call, even when this
    -- call's own damage was fully resisted
    takePermHits(attack, playerIdx, monIdx)

    local result = nil
    pcall(function() result = t.Result end)
    if result and result > 0 then
        local dmgKind = 0
        pcall(function() dmgKind = t.DamageKind or 0 end)
        if dmgKind == 4 and t.PhysDamageKind and PHYS_KIND_KEY[t.PhysDamageKind] then
            dmgKind = PHYS_KIND_KEY[t.PhysDamageKind]   -- Slashing / Piercing / Blunt
        end
        addPart(attack, dmgKind, result, t.IsSecondary == true)
    end
end

local function checkDamageFlush()
    if attack and os.clock() - attack.last > ATTACK_WINDOW then
        flushDamageAccum()
    end
end

--====================================================
-- WINDOW
--====================================================
local function createFont()
    local actualSize = math.max(8, math.floor(CONFIG.fontSize * baseScaleY))
    local key = tostring(actualSize)
    if key == lastFontKey and hFont ~= 0 then return end
    if hFont ~= 0 then gdi32.DeleteObject(hFont) end
    hFont = gdi32.CreateFontA(actualSize, 0, 0, 0, 400, 0, 0, 0, (Merge.Functions.FontCharset and Merge.Functions.FontCharset() or 1), 0, 0, ANTIALIASED_QUALITY, 0, Merge.Functions.FontFace and Merge.Functions.FontFace("Sovngarde", "Book Antiqua") or "Book Antiqua")
    lastFontKey = key
    G.font = hFont
end

-- (07.11.26) font size from the Extra Settings menu (MMMWE_OverlaySettings.lua), at the
-- 1920x1200 base: the line spacing, line height and width follow it
MF.CombatLogConfig = CONFIG
MF.CombatLogDefaults = MF.CombatLogDefaults or {Font = CONFIG.fontSize, Spacing = CONFIG.lineSpacing,
    Height = CONFIG.textH, Width = CONFIG.textW}
function MF.SetCombatLogFontSize(size)
    local d = MF.CombatLogDefaults
    local k = size / d.Font
    CONFIG.fontSize = size
    CONFIG.lineSpacing = math.floor(d.Spacing * k + 0.5)
    CONFIG.textH = math.floor(d.Height * k + 0.5)
    CONFIG.textW = math.floor(d.Width * k + 0.5)
    createFont()
    needRedraw = true
end
if MF.ApplyOverlayFonts then MF.ApplyOverlayFonts() end

local function createWindow()
    local hUser32 = kernel32.GetModuleHandleA("user32.dll")
    local defProc = kernel32.GetProcAddress(hUser32, "DefWindowProcA")
    if not defProc or defProc == 0 then return false end

    if classAtom == 0 then
        if classNamePtr == 0 then
            classNamePtr = mem.StaticAlloc(16)
            mem.copy(classNamePtr, "MMStatus\0", 9)
        end
        local wc = mem.StaticAlloc(40)
        mem.u4[wc + 0]  = CS_HREDRAW + CS_VREDRAW
        mem.u4[wc + 4]  = defProc
        mem.u4[wc + 8]  = 0
        mem.u4[wc + 12] = 0
        mem.u4[wc + 16] = 0
        mem.u4[wc + 20] = 0
        mem.u4[wc + 24] = 0
        mem.u4[wc + 28] = gdi32.CreateSolidBrush(COLOR_KEY)
        mem.u4[wc + 32] = 0
        mem.u4[wc + 36] = classNamePtr
        classAtom = user32.RegisterClassA(wc)
    end

    overlayHwnd = user32.CreateWindowExA(
        WS_EX_LAYERED + WS_EX_TRANSPARENT + WS_EX_TOPMOST,
        classNamePtr, classNamePtr, WS_POPUP,
        0, 0, 0, 0, 0, 0, 0, 0)
    if overlayHwnd == 0 then return false end

    -- Do NOT call SetLayeredWindowAttributes: it prevents UpdateLayeredWindow
    -- from working until WS_EX_LAYERED is reset. Show only after a valid frame.
    user32.ShowWindow(overlayHwnd, SW_HIDE)

    createFont()
    G.hwnd = overlayHwnd
    G.classAtom = classAtom
    G.classNamePtr = classNamePtr
    lastPX, lastPY, lastW, lastH = -1, -1, -1, -1
    needRedraw = true
    messages = {}
    G.messages = messages
    return true
end

local function ensureWindow()
    if overlayHwnd ~= 0 and user32.IsWindow(overlayHwnd) ~= 0 then
        return true
    end
    overlayHwnd = 0
    G.hwnd = 0
    return createWindow()
end

local function init()
    local ok, fn = pcall(function() return user32.mouse_event end)
    if ok and fn then mouseEvent = fn end
    if overlayHwnd ~= 0 and user32.IsWindow(overlayHwnd) ~= 0 then
        return true
    end
    return createWindow()
end

--====================================================
-- DRAW WIDGET
--====================================================
local brushes = {}     -- [color] = brush, kept (only a few colours are used)
local function fillRect(hdc, x, y, w, h, color)
    local b = brushes[color]
    if not b or b == 0 then
        b = gdi32.CreateSolidBrush(color)
        brushes[color] = b
    end
    mem.u4[rectBuf + 0]  = x
    mem.u4[rectBuf + 4]  = y
    mem.u4[rectBuf + 8]  = x + w
    mem.u4[rectBuf + 12] = y + h
    user32.FillRect(hdc, rectBuf, b)
end

-- Two cached DIBs: draw the same glyphs against black and white, then
-- recover coverage and premultiplied RGB from their difference. No window colour key.
local blackSurface, whiteSurface = {}, {}
local function getMemDC(surface, w, h)
    if surface.dc and surface.w >= w and surface.h >= h then return surface.dc end
    -- grow with room to spare, so a slightly longer line doesn't make new bitmaps
    w = math.max(w, surface.w or 0, 64) + 64
    h = math.max(h, surface.h or 0, 64) + 32
    if surface.dc then
        gdi32.SelectObject(surface.dc, surface.old)
        gdi32.DeleteObject(surface.bmp)
        gdi32.DeleteDC(surface.dc)
        surface.dc, surface.bmp, surface.bits = nil, nil, nil
    end
    local dc = gdi32.CreateCompatibleDC(0)
    if dc == 0 then return 0 end
    for i = 0, 36, 4 do mem.u4[bitmapInfo + i] = 0 end
    mem.u4[bitmapInfo] = 40
    mem.i4[bitmapInfo + 4] = w
    mem.i4[bitmapInfo + 8] = -h
    mem.u2[bitmapInfo + 12] = 1
    mem.u2[bitmapInfo + 14] = 32
    mem.u4[bitmapInfo + 20] = w * h * 4
    mem.u4[bitsOut] = 0
    local bmp = gdi32.CreateDIBSection(dc, bitmapInfo, DIB_RGB_COLORS, bitsOut, 0, 0)
    local pixels = mem.u4[bitsOut]
    if bmp == 0 or pixels == 0 then
        if bmp ~= 0 then gdi32.DeleteObject(bmp) end
        gdi32.DeleteDC(dc)
        return 0
    end
    local old = gdi32.SelectObject(dc, bmp)
    if old == 0 or old == -1 or old == 0xFFFFFFFF then
        gdi32.DeleteObject(bmp)
        gdi32.DeleteDC(dc)
        return 0
    end
    surface.dc, surface.bmp, surface.old = dc, bmp, old
    surface.w, surface.h, surface.bits = w, h, pixels
    return dc
end

-- For a composited pixel B on black and W on white, W-B is the
-- uncovered fraction. B already contains premultiplied RGB. GDI rounding
-- and gamma may differ slightly by channel, so average and clamp coverage.
local function recoverPixel(dark, light)
    dark, light = dark % 0x1000000, light % 0x1000000
    if dark == 0 and light == 0xFFFFFF then return 0 end
    if dark == light then return dark + 0xFF000000 end
    local b, g, r = dark % 256, math.floor(dark / 256) % 256, math.floor(dark / 65536)
    local wb, wg, wr = light % 256, math.floor(light / 256) % 256, math.floor(light / 65536)
    local a = math.floor(255 - ((wb-b) + (wg-g) + (wr-r)) / 3 + 0.5)
    a = math.min(255, math.max(0, a, b, g, r))
    return dark + a * 0x1000000
end

local function setPixelAlpha(w, h)
    gdi32.GdiFlush()
    local stride = blackSurface.w
    if ffiOK then
        local black = ffi.cast("uint32_t*", blackSurface.bits)
        local white = ffi.cast("uint32_t*", whiteSurface.bits)
        for y = 0, h - 1 do
            local row = y * stride
            for i = row, row + w - 1 do
                black[i] = recoverPixel(tonumber(black[i]), tonumber(white[i]))
            end
        end
    else
        for y = 0, h - 1 do
            local row = y * stride * 4
            for i = row, row + (w - 1) * 4, 4 do
                local bp, wp = blackSurface.bits + i, whiteSurface.bits + i
                mem.u4[bp] = recoverPixel(mem.u4[bp], mem.u4[wp])
            end
        end
    end
end

-- a DC only for measuring the lines
local measureDC = 0
local function textWidth(text)
    if measureDC == 0 then measureDC = gdi32.CreateCompatibleDC(0) end
    if measureDC == 0 then return 0 end
    gdi32.SelectObject(measureDC, hFont)
    mem.u4[textSize], mem.u4[textSize + 4] = 0, 0
    gdi32.GetTextExtentPoint32A(measureDC, text, #text, textSize)
    return mem.i4[textSize]
end

local OUTLINE_COLOR = 0x505050

local function drawText(hdc, text, x, y, w, h, color)
    -- 8-directional contour
    gdi32.SetTextColor(hdc, OUTLINE_COLOR)
    for dx = -1, 1 do
        for dy = -1, 1 do
            if dx ~= 0 or dy ~= 0 then
                mem.u4[drawRect + 0]  = x + dx
                mem.u4[drawRect + 4]  = y + dy
                mem.u4[drawRect + 8]  = x + dx + w
                mem.u4[drawRect + 12] = y + dy + h
                user32.DrawTextA(hdc, text, #text, drawRect,
                    DT_LEFT + DT_SINGLELINE + DT_NOCLIP)
            end
        end
    end
    -- Main text
    gdi32.SetTextColor(hdc, color)
    mem.u4[drawRect + 0]  = x
    mem.u4[drawRect + 4]  = y
    mem.u4[drawRect + 8]  = x + w
    mem.u4[drawRect + 12] = y + h
    user32.DrawTextA(hdc, text, #text, drawRect,
        DT_LEFT + DT_SINGLELINE + DT_NOCLIP)
end


local function clearOverlay()
    -- Hiding an alpha window clears it without a GDI repaint or background flash.
    if overlayHwnd ~= 0 and user32.IsWindow(overlayHwnd) ~= 0 then
        user32.ShowWindow(overlayHwnd, SW_HIDE)
    end
end

local function syncPosition()
    local gameHwnd = mem.u4[offsets.MainWindow]
    if not gameHwnd or gameHwnd == 0 then return end
    if user32.IsWindow(gameHwnd) == 0 then return end

    user32.GetClientRect(gameHwnd, clientRect)
    local w = mem.u4[clientRect + 8]
    local h = mem.u4[clientRect + 12]
    mem.u4[pointBuf + 0] = 0
    mem.u4[pointBuf + 4] = 0
    user32.ClientToScreen(gameHwnd, pointBuf)
    local px = mem.u4[pointBuf + 0]
    local py = mem.u4[pointBuf + 4]

    if px ~= lastPX or py ~= lastPY or w ~= lastW or h ~= lastH then
        lastPX, lastPY, lastW, lastH = px, py, w, h
        -- placed and sized to the text block by UpdateLayeredWindow (drawOverlay)
        user32.SetWindowPos(overlayHwnd, -1, 0, 0, 0, 0, SWP_NOACTIVATE + SWP_NOMOVE + SWP_NOSIZE)
        screenW = w
        screenH = h

        -- Y: game window scale (retains game viewport vertical positioning)
        gameScale = math.min(w / CONFIG.gameW, h / CONFIG.gameH)
        gameOffsetY = math.floor(h - CONFIG.gameH * gameScale)
        baseScaleY = gameScale * CONFIG.gameH / CONFIG.baseH

        -- X: full window width scale
        gameOffsetX = 0
        baseScaleX = screenW / CONFIG.baseW

        -- game UI: uniform scale, centered horizontally (used by anchor = "game")
        baseScaleUI = gameScale * CONFIG.gameW / CONFIG.baseW

        needRedraw = true
        createFont()
    end
end


local function simulateRightClick()
    if not mouseEvent then return end
    pcall(function()
        mouseEvent(MOUSEEVENTF_RIGHTDOWN, 0, 0, 0, 0)
        mouseEvent(MOUSEEVENTF_RIGHTUP, 0, 0, 0, 0)
    end)
end

local function screenScale(val)
    return math.max(1, math.floor(val * baseScaleX))
end

local function getLineColor(idx, total, baseColor)
    local bc = baseColor or CONFIG.newestColor
    if total <= 1 then return bc end
    local t = idx / (total - 1)
    local nr = bc % 256
    local ng = math.floor(bc / 256) % 256
    local nb = math.floor(bc / 65536) % 256
    local orr = CONFIG.oldestColor % 256
    local og = math.floor(CONFIG.oldestColor / 256) % 256
    local ob = math.floor(CONFIG.oldestColor / 65536) % 256
    local r = math.floor(nr + (orr - nr) * t)
    local g = math.floor(ng + (og - ng) * t)
    local b = math.floor(nb + (ob - nb) * t)
    return r + g * 256 + b * 65536
end

local function drawOverlay()
    if not ensureWindow() then return end
    syncPosition()
    checkDamageFlush()

	-- Clear old entries in the log after some time
    if overlayActive and messages[0] then
        if os.clock() - lastMessageTime > CONFIG.LogClearDelay then
            messages = {}
            G.messages = messages
            clearOverlay()
            needRedraw = false
            return
        end
    end

    if not overlayActive then
        if needRedraw then
            needRedraw = false
            clearOverlay()
        end
        return
    end

    -- draw only when something changed (a message, a move or resize, the toggle, a dialog
    -- closed): redrawing every frame made the text flicker
    if not needRedraw then return end
    needRedraw = false
    if not messages[0] then clearOverlay(); return end
    if screenW <= 0 or screenH <= 0 then needRedraw = true; return end

    local ch = math.max(1, math.floor(CONFIG.textH * baseScaleY))
    local lineH = math.max(1, math.floor(CONFIG.lineSpacing * baseScaleY))

    local cw, sx, sy
    if CONFIG.anchor == "game" then
        -- game coordinates (640x480): the game UI is scaled uniformly and centered,
        -- so X is measured from the screen center with the same scale
        local baseX = (CONFIG.gx - CONFIG.gameW / 2) * toBaseX
        local baseY = CONFIG.gy * toBaseY
        cw = math.max(1, math.floor(CONFIG.textW * baseScaleUI))
        sx = math.floor(screenW / 2 + baseX * baseScaleUI)
        sy = math.floor(gameOffsetY + baseY * baseScaleY)
    else
        -- absolute (1920x1200): X follows the full window width
        cw = screenScale(CONFIG.textW)
        sx = math.floor(gameOffsetX + CONFIG.ax * baseScaleX)
        sy = math.floor(gameOffsetY + CONFIG.ay * baseScaleY)
    end

    local n = CONFIG.maxMessages

    -- the layered window covers only the block the lines take (with the outline's pixel
    -- around it), so the per-pixel alpha pass and the upload stay small at any resolution
    local lines, maxW = {}, 0
    for i = 0, n - 1 do
        local entry = messages[i]
        local msg = entry and (type(entry) == "string" and entry or entry.text)
        if msg and msg ~= "" then
            lines[#lines + 1] = i
            maxW = math.max(maxW, cw, textWidth(msg))
        end
    end
    if #lines == 0 then clearOverlay(); return end
    local PAD = 2
    local bx = math.max(0, sx - PAD)
    local by = math.max(0, sy - PAD)
    local bw = math.min(screenW, sx + maxW + PAD) - bx
    local bh = math.min(screenH, sy + lines[#lines] * lineH + ch + PAD) - by
    if bw <= 0 or bh <= 0 then clearOverlay(); return end
    -- line positions inside the block
    local ox, oy = sx - bx, sy - by

    local ok, err = pcall(function()
        local w, h = bw, bh
        local hdc = getMemDC(blackSurface, w, h)
        local whiteDC = getMemDC(whiteSurface, w, h)
        if hdc == 0 or whiteDC == 0 then error("CreateDIBSection / memory DC failed") end
        local function render(dc, background)
            fillRect(dc, 0, 0, w, h, background)

            local oldFont = gdi32.SelectObject(dc, hFont)
            gdi32.SetBkMode(dc, 1)

            for i = 0, n - 1 do
                local entry = messages[i]
                if entry then
                    local msg, dk
                    if type(entry) == "string" then
                        msg = entry
                    else
                        msg = entry.text
                        dk = entry.damageKind
                    end
                    if msg and msg ~= "" then
                        local ly = oy + i * lineH
                        local baseColor = (dk ~= nil and damageTypeColors[dk]) or CONFIG.newestColor
                        local color = getLineColor(i, n, baseColor)
                        drawText(dc, msg, ox, ly, cw, ch, color)
                    end
                end
            end

            gdi32.SelectObject(dc, oldFont)
        end
        render(hdc, 0x000000)
        render(whiteDC, 0xFFFFFF)
        setPixelAlpha(w, h)
        -- screen coordinates may be negative on a left or upper monitor: wrapped as u4
        mem.u4[dstPoint], mem.u4[dstPoint + 4] = (lastPX + bx) % 0x100000000, (lastPY + by) % 0x100000000
        mem.i4[windowSize], mem.i4[windowSize + 4] = w, h
        local result = user32.UpdateLayeredWindow(overlayHwnd, 0,
            dstPoint, windowSize, hdc, srcPoint, 0, blend, ULW_ALPHA)
        if result == 0 then
            local code = kernel32.GetLastError()
            error("UpdateLayeredWindow failed, Win32 error " .. tostring(code))
        end
        if user32.IsWindowVisible(overlayHwnd) == 0 then
            user32.ShowWindow(overlayHwnd, SW_SHOWNA)
        end
    end)

    if not ok then
        MF.LogWarning("%s: draw error: %s", LogId, tostring(err))
        clearOverlay()
    end
end

--====================================================
-- INITIALIZATION
--====================================================
if not init() then
    MF.LogWarning("%s: Init failed", LogId)
    return
end

MF.LogInfo("%s: Loaded. active=%s hwnd=%s",
    LogId, tostring(overlayActive), tostring(overlayHwnd))

--====================================================
-- ShowMovie: hide widget when cutscenes are shown
--====================================================
function events.ShowMovie(t)
    cutsceneActive = true
    clearOverlay()
end

--====================================================
-- PostRender
--====================================================
function events.PostRender()
    if cutsceneActive and Game.CurrentScreen ~= 16 then
        cutsceneActive = false
        needRedraw = true
    end

    if cutsceneActive then
        afterDrawFired = false
        return
    end

    if not afterDrawFired then
        missedFrames = missedFrames + 1
        if not dialogActive and missedFrames >= DIALOG_FRAMES then
            dialogActive = true
            clearOverlay()
        end
        if postRenderFallback > 0 then
            postRenderFallback = postRenderFallback - 1
            drawOverlay()
        end
    else
        missedFrames = 0
        if dialogActive then
            dialogActive = false
            needRedraw = true
        end
        postRenderFallback = 0
    end
    afterDrawFired = false
end

--====================================================
-- AfterDrawNoDialogs
--====================================================
function events.AfterDrawNoDialogs()
    afterDrawFired = true
    missedFrames = 0
    if cutsceneActive then return end
    if dialogActive then
        dialogActive = false
        needRedraw = true
        simulateRightClick()
    end
    drawOverlay()
end

--====================================================
-- AfterLoadMap
--====================================================
function events.AfterLoadMap()
    overlayActive = loadOverlayState()
    dialogActive = false
    afterDrawFired = false
    cutsceneActive = false
    needRedraw = true
    lastPX, lastPY, lastW, lastH = -1, -1, -1, -1
    ensureWindow()
    postRenderFallback = 300
    flushDamageAccum()
end

--====================================================
-- B: toggle on/off
--====================================================
function events.KeyDown(t)
    if t.Key == const.Keys.B then
        overlayActive = not overlayActive
        if vars then
            vars.CombatLogActive = overlayActive
        end
        dialogActive = false
        cutsceneActive = false
        needRedraw = true
        if not overlayActive then
            messages = {}
            G.messages = messages
            clearOverlay()
        end
        simulateRightClick()
        Game.ShowStatusText(Tx"Combat Log " ..
            (overlayActive and "ON" or "OFF"))
    end
end

MF.LogInit2(LogId)

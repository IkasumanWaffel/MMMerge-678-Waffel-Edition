--[[
	MMMWE_SummoningPage.lua -- Phase 5.1: virtual Summoning spellbook artwork

	Install in Scripts/General/ (the repository's General/ directory).
	Phase 3: six summon abilities and five commands, delegated to MMMWE_Summoning.lua.
	No new native skill or spell ID is used.

	MM8.exe (supplied build): the spellbook object is constructed at 0x4CA1A0,
	with VMT 0x4E9AF0 and 12 tab pointers at +0x158. The native background bitmap
	index at +0x124 is drawn at (0,0) in 0x4CA20C. We read those fields only after
	checking the current OO dialog's VMT. The actual native SpellBookPage,
	Spells[], selection and QuickSpell are never written by this module.

	The extra tab occupies an unused *visual* slot, not the associated school.
	The native book remains open beneath the virtual page. Draw a clipped copy
	of its empty background and retain the other native tabs. WindowMessage and
	Action intercept clicks/keys while the virtual page is visible; the extra
	quick-spell UI buttons are temporarily disabled by their Lua conditions.

	The Phase 3 text layout remains available if dedicated artwork cannot load.
	Custom classes are recognized by kit.Key == "Summoner" once registered;
	TEST_ALL_CUSTOM permits testing the page before Phase 4 without editing
	MMMWE_CustomClasses.lua. Leave it false in normal play.

	Console (with the spellbook open):
	  print(Merge.Functions.SummoningPageInfo())
	  Merge.Functions.OpenSummoningPage()
	  Merge.Functions.CloseSummoningPage()
]]

local MF, MT = Merge.Functions, Merge.Tables
local Tx = MF.Text or function(s) return s end
local u4, i4, u2 = mem.u4, mem.i4, mem.u2

local ENABLED = true
local TEST_ALL_CUSTOM = false
local DEBUG = false
if not ENABLED then return end

local BOOK = const.Screens.SpellBook
local DRUID = const.ClassKind and const.ClassKind.Druid or 5
local BOOK_VMT, TAB_ARRAY, BACKGROUND_INDEX = 0x4E9AF0, 0x158, 0x124
local TAB_X, SCREEN_W, SCREEN_H = 591, 640, 480
local CLIP_ENABLED = 0x40104 -- Game.Screen: SetClipRect sets this dword
local TAB_Y = {[0] = 0, 40, 80, 120, 159, 198, 237, 276, 315, 354, 393, 432}
local NATIVE_UP = {[0] = "stfu", "stau", "stwu", "steu", "stsu", "stmu",
	"stbu", "stlu", "stdu", "stdeu", "stvu", "stdru"}
-- Prefer empty standard magic-school positions. This does not claim their IDs.
local SLOT_ORDER = {8, 7, 6, 5, 4, 3, 2, 1, 0, 9, 10, 11}
local PAGE_ART = "sbsu000"
local TAB_UP, TAB_DOWN = "stsuu", "stsud"
local EXIT_X, EXIT_Y, EXIT_W, EXIT_H = 0, 430, 50, 50
local ACTION_TAB, ACTION_EXIT = 0x57, 0x71

-- All state is session-local. Do not put virtual page IDs into save data.
local opened, captures = nil, {}
local pressedSchool
local pressedQuickSlot
local rightReleased
local nativeQuickDetail
local wrapped = setmetatable({}, {__mode = "k"})
local renderFailed = false

local function log(fmt, ...)
	if DEBUG and MF.LogInfo then MF.LogInfo("SummoningPage: " .. fmt, ...) end
end

local function warning(fmt, ...)
	if MF.LogWarning then MF.LogWarning("SummoningPage: " .. fmt, ...) end
end

local function inRect(x, y, l, t, w, h)
	return x >= l and x < l + w and y >= t and y < t + h
end

local function currentPlayer()
	local i = Game.CurrentPlayer
	if i and i >= 0 and i < Party.count then return Party[i], i end
end

-- Follow the family lookup used by MMMWE_Resources.lua. Custom classes must
-- explicitly select the Summoner kit, rather than inheriting Druid privileges.
local function eligible(pl)
	if not pl then return false end
	local class = pl.Class
	if MF.IsCustomClass and MF.IsCustomClass(class) then
		if TEST_ALL_CUSTOM then return true end
		local kit = MF.CustomClassKit and MF.CustomClassKit(class)
		return type(kit) == "table" and kit.Key == "Summoner"
	end
	local ce = Game.ClassesExtra or MT.ClassesExtra
	local cur = class
	for _ = 1, 8 do
		local e = ce and ce[cur]
		if e and e.Kind and e.Kind ~= 0 then return e.Kind == DRUID end
		local inv = MT.ClassPromotionsInv and MT.ClassPromotionsInv[cur]
		if not inv or inv[1] == nil or inv[1] == cur then break end
		cur = inv[1]
	end
	return false
end
MF.SummoningPageEligible = eligible

local function tabHeight(slot)
	return math.min(39, (TAB_Y[slot + 1] or SCREEN_H) - TAB_Y[slot])
end

local function tabHit(c, x, y)
	return c and inRect(x, y, TAB_X, TAB_Y[c.Slot], SCREEN_W - TAB_X, tabHeight(c.Slot))
end

-- Read the native tab pointers instead of inferring visibility from class
-- mastery caps. Also require an unlearned skill, to avoid taking a tab which
-- is temporarily absent while the native dialog is being built.
local function context()
	if Game.CurrentScreen ~= BOOK or Game.LoadingScreen then return nil, "not in spellbook" end
	local pl, i = currentPlayer()
	if not eligible(pl) then return nil, "not a Druid or Summoner" end
	local dlg = Game.OODialogPtr
	if not dlg or dlg == 0 or u4[dlg] ~= BOOK_VMT then
		return nil, "native spellbook VMT not recognized"
	end
	local slot
	for _, n in ipairs(SLOT_ORDER) do
		if u4[dlg + TAB_ARRAY + n * 4] == 0 and pl.Skills[const.Skills.Fire + n] == 0 then
			slot = n
			break
		end
	end
	if slot == nil then return nil, "no vacant native tab position" end
	return {Player = pl, PlayerPtr = pl["?ptr"], PartySlot = i, Dialog = dlg,
		Slot = slot, NativePage = pl.SpellBookPage}
end

local function close(reason)
	if opened then log("closed (%s)", reason or "requested") end
	opened = nil
	pressedSchool = nil
	pressedQuickSlot = nil
	nativeQuickDetail = nil
end

local function sync()
	local c, why = context()
	if opened and (not c or opened.Dialog ~= c.Dialog or opened.PlayerPtr ~= c.PlayerPtr
			or opened.Slot ~= c.Slot or opened.NativePage ~= c.NativePage) then
		close(why or "character, native page or dialog changed")
	end
	if captures.right and Keys and Keys.IsPressed and not Keys.IsPressed(const.Keys.RBUTTON) then
		captures.right = nil
		rightReleased = true
		if opened then opened.Detail = nil end
		nativeQuickDetail=nil
	end
	if nativeQuickDetail then
		local pl=currentPlayer()
		if not pl or Game.CurrentScreen~=BOOK or Game.LoadingScreen or Game.OODialogPtr~=nativeQuickDetail.Dialog
			or pl["?ptr"]~=nativeQuickDetail.PlayerPtr or pl.SpellBookPage~=nativeQuickDetail.NativePage
			or ExtraQuickSpells.GetSummoningSlot(pl,nativeQuickDetail.Slot)~=nativeQuickDetail.Key then
			nativeQuickDetail=nil
		end
	end
	return c, why
end

function MF.IsSummoningPageOpen()
	sync()
	return opened ~= nil
end

function MF.CloseSummoningPage()
	close("requested")
end

local function bitmapSize(p)
	if not p or p == 0 then return 0, 0 end
	return u2[p + 0x18], u2[p + 0x1A]
end

local function icon(name)
	if not CustomUI or not CustomUI.LoadIcon then return end
	local p = CustomUI.LoadIcon(name)
	if type(p) ~= "number" or p == 0 then return end
	-- CustomUI returns the pending bitmap if an image could not be loaded.
	if mem.string(p):lower() ~= name:lower() then return end
	local w, h = bitmapSize(p)
	if w > 0 and h > 0 and w <= SCREEN_W and h <= SCREEN_H then return p end
end

local function background(c, useNative)
	if not useNative then
		local art = icon(PAGE_ART)
		local w, h = bitmapSize(art)
		if w == SCREEN_W and h == SCREEN_H then return art, PAGE_ART, w, h end
	end
	local idx = i4[c.Dialog + BACKGROUND_INDEX]
	local a = Game.IconsLod.Bitmaps
	if idx >= 0 and idx < a.count then
		local p = a[idx]["?ptr"]
		local w, h = bitmapSize(p)
		if w >= TAB_X and h >= SCREEN_H then return p, "native", w, h end
	end
	-- Existing Waffel full-screen art, if the native book background is smaller.
	local p = icon("CCEditor")
	local w, h = bitmapSize(p)
	if w >= TAB_X and h >= SCREEN_H then return p, "CCEditor fallback", w, h end
	return nil, "no full-size background", w, h
end

local function open(c)
	if not c then return false end
	if not CustomUI or not CustomUI.ShowText or not CustomUI.ShowIcon or not Game.Screen then
		return false, "CustomUI drawing functions unavailable"
	end
	if renderFailed then return false, "rendering disabled after an error; restart to retry" end
	local p, why = background(c)
	if not p then return false, why end
	opened = c
	log("opened for %s in visual slot %d", c.Player.Name, c.Slot)
	return true
end

function MF.OpenSummoningPage()
	local c, why = sync()
	if not c then return false, why end
	return open(c)
end

function MF.SummoningPageInfo()
	local c, why = sync()
	if not c then return "SummoningPage: " .. (why or "unavailable") end
	local p, kind, w, h = background(c)
	return string.format("SummoningPage: %s; player=%s; visual slot=%d, y=%d; native page=%d; background=%s (%dx%d); dialog=0x%X",
		opened and "open" or "closed", c.Player.Name, c.Slot, TAB_Y[c.Slot],
		c.NativePage, kind, w or 0, h or 0, c.Dialog)
end

-- Draw opaque using the same routine as the native spellbook (0x4CA239).
-- SetClipRect is an existing MMExtension method. The native implementation also
-- changes a flag at +0x40104, so restore that flag and all four bounds even if
-- the drawing callback raises a Lua error. Never clip or draw outside 640x480.
local function clipped(l, t, r, b, fn)
	local s = Game.Screen
	local p = s["?ptr"]
	local sl, st, sr, sb = s.ClipLeft, s.ClipTop, s.ClipRight, s.ClipBottom
	local flag = u4[p + CLIP_ENABLED]
	local ok, err = pcall(function()
		s:SetClipRect(l, t, r, b)
		fn()
	end)
	local rok, rerr = pcall(function()
		s:SetClipRect(sl, st, sr, sb)
		u4[p + CLIP_ENABLED] = flag
	end)
	if not rok then error(rerr, 0) end
	if not ok then error(err, 0) end
end

local function opaque(p, x, y)
	mem.call(0x4A3CD5, 1, Game.Screen["?ptr"], x, y, p)
end

local function text(s, font, x, y, w, h, color, shadow)
	CustomUI.ShowText(s, font, x, y, 3, w, h, 0, 0, color, shadow, false)
end

local function drawNativeTabUp(c)
	local n = c.NativePage
	local name = NATIVE_UP[n]
	if not name or n == c.Slot or u4[c.Dialog + TAB_ARRAY + n * 4] == 0 then return end
	local p = icon(name)
	if p then
		clipped(TAB_X, TAB_Y[n], SCREEN_W, TAB_Y[n] + tabHeight(n), function()
			CustomUI.ShowIcon(p, TAB_X, TAB_Y[n])
		end)
	end
end

local function drawTab(c)
	local y = TAB_Y[c.Slot]
	local p = icon(opened and TAB_DOWN or TAB_UP)
	local w, h = bitmapSize(p)
	local dedicated = w == 48 and h == 39
	if not dedicated then p = icon(opened and "stdd" or "stdu") end
	clipped(TAB_X, y, SCREEN_W, y + tabHeight(c.Slot), function()
		if p then CustomUI.ShowIcon(p, TAB_X, y) end
		if not dedicated then
			text("SUM", Game.Lucida_fnt, TAB_X, y + 9, SCREEN_W - TAB_X, 20,
				opened and RGB(255, 255, 255) or RGB(255, 220, 100), RGB(0, 0, 0))
		end
	end)
end

local SCHOOLS = {"Fire", "Air", "Water", "Earth", "Light", "Dark"}
local COMMANDS = {"Recall","Reinforce","Empower","Sacrifice","Dismiss"}
local COMMAND_HINT = {Recall="Return servant to party", Reinforce="Restore 35% maximum HP", Empower="Boost damage and attack speed for 5 minutes", Sacrifice="Destroy servant to damage nearby foes", Dismiss="Remove servant"}
local MASTERY_LABEL = {"N", "E", "M", "GM"}
local function summonDetail(info)
 return string.format(Tx"%s: %d HP, %dd%d+%d, %.1f min",info.Name,info.HP,
  info.Dice,info.Sides,info.Add,info.Duration/const.Minute)
end
-- Opaque crops include the parchment. Match their origins to the page texture.
-- Draw and hit-test in the same stacking order where crop margins overlap.
local ARTWORK = {
	{"Fire",        58, 343,  89,  97},
	{"Air",         61, 162,  62, 110},
	{"Water",      205, 158,  79, 115},
	{"Earth",      195, 325,  81, 111},
	{"Light",      183,  53,  97,  77},
	{"Dark",       120, 219,  81, 128},
	{"Recall",     345,  50, 122,  80},
	{"Reinforce",  352, 168, 112, 125},
	{"Empower",    481, 113,  87,  99},
	{"Sacrifice",  352, 346, 168,  98},
	{"Dismiss",    464, 240, 120, 109},
}
local ART_INDEX={}
for i,entry in ipairs(ARTWORK) do ART_INDEX[entry[1]]=i end
function MF.GetSummoningIconResource(key,ready)
	local i=ART_INDEX[key]
	if i then return string.format("sbsu%02d%s",i,ready and "a" or "b") end
end
local function abilityRect(i)
 return 85 + ((i-1)%2)*225, 135 + math.floor((i-1)/2)*48, 215, 45
end
local function commandRect(i)
 if i<=3 then return 75+(i-1)*150, 305, 145, 35 end
 return 150+(i-4)*150, 344, 145, 35
end
local function isCommand(key)
 return COMMAND_HINT[key]~=nil
end
local function abilityAt(x,y)
 if opened and opened.Artwork then
  for i = #ARTWORK, 1, -1 do
   local key, l, t, w, h = unpack(ARTWORK[i])
   if inRect(x,y,l,t,w,h) then return key end
  end
  return
 end
 for i,school in ipairs(SCHOOLS) do
  if inRect(x,y,abilityRect(i)) then return school end
 end
 for i,key in ipairs(COMMANDS) do
  if inRect(x,y,commandRect(i)) then return key end
 end
end
local function abilityState(player,key)
 local ready, reason, info
 if MF.GetSummoningAbilityAvailability then ready,reason,info=MF.GetSummoningAbilityAvailability(player,key) end
 if not isCommand(key) and MF.GetSummonStats then info=MF.GetSummonStats(player,key) end
 return {Ready=ready, Reason=reason, Info=info}
end

local function commandHint(key,state)
 if state.Reason then return state.Reason end
 local info=state.Info
 if state.Ready and info then
  if key=="Sacrifice" then return string.format(Tx"%d raw damage, %d target(s)",info.Damage,info.Targets) end
  if key=="Reinforce" then return string.format(Tx"Restore %d HP",info.Heal) end
  if key=="Empower" and Game.TurnBased then return Tx"Boost basic attack damage for 5 minutes" end
 end
 return Tx(COMMAND_HINT[key])
end

local function drawTextPage(c)
 local gold,white,shadow=RGB(255,220,100),RGB(255,255,255),RGB(0,0,0)
 local grey=RGB(120,105,80)
 text(Tx"Summoning",Game.Arrus_fnt, 60,35,470,28,gold,shadow)
 text(c.Player.Name,Game.Lucida_fnt,60,70,470,22,white,shadow)
 text(string.format(Tx"Spell points: %d",c.Player.SP),Game.Lucida_fnt,60,105,470,22,white,shadow)
 local mx,my=Mouse.GetPos()
 local hoverState
 for i,school in ipairs(SCHOOLS) do
  local x,y,w,h=abilityRect(i)
  local state=abilityState(c.Player,school)
  local t=state.Info
  local hovered=inRect(mx,my,x,y,w,h)
  if hovered then hoverState=state end
  local name=school=="Dark" and Tx"Summon Undead" or string.format(Tx"Summon %s Elemental",Tx(school))
  local color=state.Ready and (hovered and white or gold) or grey
  text(name,Game.Lucida_fnt,x,y,w,22,color,shadow)
  local label=t and (t.SummonTier==5 and Tx"Legendary" or MASTERY_LABEL[t.Mastery])
  text(t and string.format("%s  |  %d SP",label,t.Cost) or Tx"Not learned",Game.Lucida_fnt,x,y+23,w,22,color,shadow)
 end
 text(Tx"Servant commands",Game.Arrus_fnt,60,280,470,24,gold,shadow)
 for i,key in ipairs(COMMANDS) do
  local x,y,w,h=commandRect(i)
  local state=abilityState(c.Player,key)
  local t=state.Info
  local hovered=inRect(mx,my,x,y,w,h)
  if hovered then hoverState=state end
  local color=state.Ready and (hovered and white or gold) or grey
  text(Tx(key),Game.Lucida_fnt,x,y,w,19,color,shadow)
  text(t and (t.Unlocked and string.format("%d SP",t.Cost) or Tx"Locked") or Tx"Unavailable",Game.Lucida_fnt,x,y+17,w,18,color,shadow)
 end
 local hover=abilityAt(mx,my)
 local t=hoverState and hoverState.Info
 if hoverState and isCommand(hover) then
  text(commandHint(hover,hoverState),Game.Lucida_fnt,55,390,480,22,white,shadow)
 elseif hoverState then
  text(hoverState.Reason or (t and summonDetail(t)) or Tx"Not learned",Game.Lucida_fnt,55,390,480,22,white,shadow)
 else
  local m,d
  if MF.GetActiveSummon then m,d=MF.GetActiveSummon(c.Player) end
  text(d and string.format(Tx"Active servant: %s (%d/%d HP)",d.School,m.HP,m.FullHP) or Tx"No active servant",Game.Lucida_fnt,55,390,480,22,white,shadow)
 end
 text(Tx"Click an available ability to cast.",Game.Lucida_fnt,55,415,480,22,white,shadow)
end

local function loadArtwork(c)
	local icons, states = {}, {}
	for i, entry in ipairs(ARTWORK) do
		local key, _, _, w, h = unpack(entry)
		local state = abilityState(c.Player,key)
		local p = icon(MF.GetSummoningIconResource(key, state.Ready and pressedSchool ~= key))
		local iw, ih = bitmapSize(p)
		if iw ~= w or ih ~= h then return end
		icons[i], states[key] = p, state
	end
	return icons, states
end

local function drawArtworkPage(c, icons, states)
	clipped(EXIT_W, 0, TAB_X, SCREEN_H, function()
		for i, entry in ipairs(ARTWORK) do
			opaque(icons[i], entry[2], entry[3])
		end
	end)

	local mx, my = Mouse.GetPos()
	local key = abilityAt(mx, my)
	local quickSlot=not key and ExtraQuickSpells and ExtraQuickSpells.SlotAt and ExtraQuickSpells.SlotAt(mx,my)
	local state = key and states[key]
	local info = state and state.Info
	local title, detail
	if key and isCommand(key) then
		title = Tx(key)
		detail = commandHint(key,state)
	elseif key then
		title = key == "Dark" and Tx"Summon Undead" or string.format(Tx"Summon %s Elemental", Tx(key))
		if info and info.SummonTier == 5 then title = string.format(Tx"%s (%s)", title, Tx"Legendary") end
		detail = state.Reason or (info and summonDetail(info)) or Tx"Not learned"
	elseif quickSlot then
		local assigned=ExtraQuickSpells.GetSummoningSlot(c.Player,quickSlot)
		title=assigned and MF.GetSummoningAbilityName and MF.GetSummoningAbilityName(assigned)
			or (quickSlot==0 and Tx"Quickspell" or string.format(Tx"Extra quickslot %d",quickSlot))
		local chosen=opened.QuickChoice and MF.GetSummoningAbilityName and MF.GetSummoningAbilityName(opened.QuickChoice)
		detail=chosen and string.format(Tx"Click to assign or clear %s.",chosen)
			or Tx"Right-click an ability to select it for assignment."
	else
		title = c.Player.Name
		local m, d
		if MF.GetActiveSummon then m, d = MF.GetActiveSummon(c.Player) end
		detail = d and string.format(Tx"Active servant: %s (%d/%d HP)", d.School, m.HP, m.FullHP)
			or Tx"No active servant"
	end
	local cost = info and string.format(Tx"%d SP", info.Cost)
	local sp = string.format(Tx"Spell points: %d", c.Player.SP)
	title = title .. (cost and "  |  " .. cost or "") .. "  |  " .. sp
	clipped(EXIT_W, 446, TAB_X, SCREEN_H, function()
		local shadow = RGB(0, 0, 0)
		text(title, Game.Lucida_fnt, 55, 446, 530, 17, RGB(255, 220, 100), shadow)
		text(detail, Game.Lucida_fnt, 55, 463, 530, 17, RGB(255, 255, 255), shadow)
	end)
end

local function drawPage(c)
	local p, why = background(c)
	if not p then error(why, 0) end
	local icons, infos
	if why == PAGE_ART then icons, infos = loadArtwork(c) end
	if not icons and why == PAGE_ART then p, why = background(c, true) end
	if not p then error(why, 0) end
	local artwork = icons ~= nil
	if artwork ~= (opened.Artwork == true) then pressedSchool = nil end
	opened.Artwork = artwork

	clipped(0, 0, TAB_X, EXIT_Y, function() opaque(p, 0, 0) end)
	clipped(EXIT_W, EXIT_Y, TAB_X, SCREEN_H, function() opaque(p, 0, 0) end)
	drawNativeTabUp(c)
	if artwork then drawArtworkPage(c, icons, infos)
	else drawTextPage(c) end
end

-- ExtraQuickSpells.lua polls its CustomUI buttons rather than relying solely on
-- the native Action queue. Suppress those controls while our page is visible.
-- Keep the existing condition, and do not touch any quick-spell values.
local function guardQuickButtons()
	if not CustomUI or not CustomUI.ActiveElements then return end
	local s = CustomUI.ActiveElements[BOOK]
	if not s or not s.Buttons then return end
	for _, layer in pairs(s.Buttons) do
		for _, b in pairs(layer) do
			if type(b.IUpSrc) == "string" and b.IUpSrc:lower() == "stssu"
					and (not wrapped[b] or wrapped[b] ~= b.Cond) then
				local old = b.Cond
				local function guard(self)
					if opened or captures.left then
						self.Pressed, self.MouseOver = false, false
						return false
					end
					return not old or old(self)
				end
				b.Cond, wrapped[b] = guard, guard
			end
		end
	end
end

function events.BGInterfaceUpd()
	if Game.CurrentScreen == BOOK then
		sync()
		guardQuickButtons()
	end
end

function events.FGInterfaceUpd()
	local c = sync()
	if (not c and not nativeQuickDetail) or renderFailed then return end
	local ok, err = pcall(function()
		if opened then
			drawPage(c)
			if ExtraQuickSpells and ExtraQuickSpells.DrawSummoningSlots then
				ExtraQuickSpells.DrawSummoningSlots(c.Player,true)
			end
		end
		if c then drawTab(c) end
	end)
	if not ok then
		close("rendering error")
		renderFailed = true -- fail closed: do not leave invisible clickable UI
		warning("drawing disabled for this session: %s", tostring(err))
	else
		local detail=opened and opened.Detail or nativeQuickDetail
		if not detail then return end
		local drawn, err = pcall(MF.DrawSummoningDetails, detail, currentPlayer(), SCREEN_W, SCREEN_H)
		if not drawn then
			if opened then opened.Detail=nil end
			nativeQuickDetail=nil
			warning("ability details could not be drawn: %s", tostring(err))
		end
	end
end

-- Use the existing MMExtension WindowMessage event before the native WndProc.
-- Mouse.GetPos returns logical game coordinates, including MMPatch scaling.
-- Consume both halves of a virtual click, even when it closes our page.
local MOUSE_MSG = {
	[0x201] = {"left", "down"}, [0x202] = {"left", "up"}, [0x203] = {"left", "double"},
	[0x204] = {"right", "down"}, [0x205] = {"right", "up"}, [0x206] = {"right", "double"},
	[0x207] = {"middle", "down"}, [0x208] = {"middle", "up"}, [0x209] = {"middle", "double"},
}
local function consume(t)
	t.Handled, t.Result = true, 0
end

function events.WindowMessage(t)
	-- A lost focus/capture must not leave the interface swallowing a later click.
	if t.Msg == 0x0008 or t.Msg == 0x001F or t.Msg == 0x0215 then
		captures = {}
		rightReleased = nil
		close("focus/capture changed")
		return
	end
	local m = MOUSE_MSG[t.Msg]
	if not m then
		if (opened or nativeQuickDetail) and (t.Msg == 0x20A or t.Msg == 0x20E) then
			sync()
			local detail=opened and opened.Detail or nativeQuickDetail
			if detail and t.Msg == 0x20A and MF.ScrollSummoningDetails then
				local delta = math.floor((t.WParam or 0) / 65536) % 65536
				if delta ~= 0 then MF.ScrollSummoningDetails(detail, delta >= 32768 and 3 or -3) end
			end
			if opened or detail then consume(t) end
		end
		return
	end
	local button, phase = m[1], m[2]
	if button == "right" and rightReleased then
		rightReleased = nil
		if phase == "up" then consume(t); return end
	end
	if captures[button] then
		if phase == "up" then
            captures[button] = nil
			if button == "right" then
				rightReleased = nil
				if opened then opened.Detail = nil end
				nativeQuickDetail=nil
			end
			if button == "left" and pressedQuickSlot then
				local slot=pressedQuickSlot
				pressedQuickSlot=nil
				local c=sync()
				local x,y=Mouse.GetPos()
				if opened and c and ExtraQuickSpells.SlotAt(x,y)==slot then
					local ok,why=ExtraQuickSpells.SetSummoningSlot(c.Player,slot,opened.QuickChoice)
					if not ok then Game.ShowStatusText(why or Tx"Summoning unavailable") end
				end
			elseif button == "left" and pressedSchool then
                local school = pressedSchool
                pressedSchool = nil
                local c = sync()
                local x,y = Mouse.GetPos()
                if opened and c and abilityAt(x,y) == school and MF.QueueSummon then
                    local ok,why
                    if isCommand(school) then
                        if MF.QueueSummonCommand then ok,why=MF.QueueSummonCommand(c.Player,school) end
                    else ok,why=MF.QueueSummon(c.Player,school) end
                    if ok then
                        close("summon queued")
                        DoGameAction(const.Actions.Exit,0,0)
                    else Game.ShowStatusText(why or Tx"Summoning unavailable") end
                end
            end
        end
        consume(t)
        return
	end
	local c = sync()
	if not opened and not renderFailed and button=="right" and phase~="up" and Game.CurrentScreen==BOOK
		and not Game.LoadingScreen and MF.DrawSummoningDetails and MF.IsSummoningAbilityKey
		and ExtraQuickSpells and ExtraQuickSpells.SlotAt then
		local pl=currentPlayer()
		local x,y=Mouse.GetPos()
		local slot=ExtraQuickSpells.SlotAt(x,y)
		local key=pl and slot and ExtraQuickSpells.GetSummoningSlot(pl,slot)
		if MF.IsSummoningAbilityKey(key) then
			nativeQuickDetail={Key=key,X=x,Y=y,Slot=slot,PlayerPtr=pl["?ptr"],
				Dialog=Game.OODialogPtr,NativePage=pl.SpellBookPage}
			captures.right=true
			consume(t)
			return
		end
	end
	if not c or renderFailed then return end
	local x, y = Mouse.GetPos()
	if phase == "up" then return end
	if button == "left" and tabHit(c, x, y) then
		captures.left = true
		consume(t)
		if phase ~= "double" then
			if opened then close("Summoning tab clicked")
			else
				local ok, why = open(c)
				if not ok then
					warning("cannot open: %s", tostring(why))
					Game.ShowStatusText(Tx"Summoning page unavailable")
				end
			end
		end
		return
	end
	if not opened then return end
	if button == "left" and (x >= TAB_X or inRect(x, y, EXIT_X, EXIT_Y, EXIT_W, EXIT_H)) then
		-- Let the actual native tab/Exit button process this same click.
		close("native tab or Exit clicked")
		return
	end
	captures[button] = true
	local slot=ExtraQuickSpells and ExtraQuickSpells.SlotAt and ExtraQuickSpells.SlotAt(x,y)
	if button == "left" and phase == "down" then
		if slot then pressedQuickSlot=slot else pressedSchool=abilityAt(x,y) end
	end
	if button == "right" and MF.DrawSummoningDetails then
		local key
		if slot then
			key=ExtraQuickSpells.GetSummoningSlot(c.Player,slot)
		else
			key=abilityAt(x,y)
			if key then opened.QuickChoice=key end
		end
		if key and (not MF.IsSummoningAbilityKey or MF.IsSummoningAbilityKey(key)) then
			opened.Detail = {Key=key, X=x, Y=y}
		end
	end
	consume(t)
end

function events.KeyDown(t)
	if not MF.IsSummoningPageOpen() then return end
	local k = t.Key
	if k == const.Keys.ESCAPE then
		close("Escape")
	elseif k == const.Keys.TAB or (k >= 49 and k <= 53) then
		-- Return to the ordinary book before a possible native player switch.
		close("native navigation key")
		return
	end
	-- No native spell selection, quick assignment or cast from the virtual page.
	t.Key, t.Handled = 0, true
end

-- Backup for queued native actions and mouse handling in patched builds.
-- Set Action itself to 0 as well: InterfaceManager.lua may reset Handled.
function events.Action(t)
	if Game.CurrentScreen ~= BOOK then return end
	local c = sync()
	local captured = captures.left or captures.middle or (opened and captures.right)
	if not c and not captured then return end
	if opened and not captured and (t.Action == ACTION_TAB or t.Action == ACTION_EXIT) then
		close("native navigation action")
		return
	end
	if opened or captured then
		t.Action, t.Param, t.Param2, t.Handled = 0, 0, 0, true
	end
end

function events.Tick()
	if opened or nativeQuickDetail then sync() end
end

function events.LeaveMap()
	close("leaving map")
	captures = {}
	rightReleased = nil
end

function events.GameInitialized2()
	guardQuickButtons()
	if MF.LogInfo then MF.LogInfo("SummoningPage: Phase 5.1 virtual spellbook page loaded") end
end

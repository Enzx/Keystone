-- Keystone_ActionBars: the totem bar, bar.totem (§4.8.3), for shamans on a client with the game's multi-cast bar.
-- Six LibActionButton buttons in one row, always six cells wide: the page's summon spell, the four totem slots of
-- the multi-cast page (OtherModel.TotemAction) and the recall spell; nothing can be dragged onto them. Over each
-- slot a flyout lists that slot's totems and "no totem", over the summon button one lists the pages whose summon
-- spell is known: both are secure, opened, filled and closed in restricted snippets, so they work in combat, one
-- open at a time, and using a button of the bar closes them. Which slots, pages and buttons show is read out of
-- combat only (the totem info may be secret in combat). The art is the game's own totem bar's, read at runtime off
-- its frames (texture and coordinates, decision 10); where it can't be read the buttons wear the Blizzard look's
-- icon frame. The bar has no looks of Keystone's. Keys: CLICK bindings through the binding mode.
local _, AB = ...
local Model, OM, O, K = AB.Model, AB.OtherModel, AB.Other, AB.K
local OPT, G = O.OPT, O.G

local Totem = { id = "totem", secure = true, looks = false, keys = true, advanced = { "font", "background", "border" } }
local T = { buttons = {}, keyOf = {}, ownRing = {} } -- this file's: also the owner of its LibActionButton callback

O.Declare("totem", {
  OPT.Header("hLayout", "Layout"),
  OPT.Size(30),
  OPT.Spacing(4),
  OPT.Alpha(),
  OPT.Header("hContent", "Content"),
  { field = "page", type = "range", label = "Totem page", min = 1, max = OM.TOTEM_PAGES, step = 1, default = 1,
    hint = "the set of totems the summon button calls; also picked on its flyout" },
  OPT.Hotkeys(false),
  OPT.Header("hClicks", "Clicks"),
  OPT.ClickThrough(),
  OPT.Header("hShow", "Visibility"),
  OPT.Visibility("totem"),
  OPT.Header("hAdvanced", "Advanced"),
  OPT.VisMacro(),
})

-- The game's data ------------------------------------------------------------------------------------------------------
local function barIndex()
  local C = G("C_ActionBar")
  local f = (C and C.GetMultiCastBarIndex) or G("GetMultiCastBarIndex")
  local i = K.Num(f and f())
  if i and i > 0 then return i end
  return nil
end

local function summonSpell(page)
  local t = G("TOTEM_MULTI_CAST_SUMMON_SPELLS")
  return type(t) == "table" and t[page] or nil
end

local function recallSpell()
  local t = G("TOTEM_MULTI_CAST_RECALL_SPELLS")
  return type(t) == "table" and t[1] or nil
end

local function slotOrder()
  local t = G("SHAMAN_TOTEM_PRIORITIES")
  if type(t) == "table" and #t == OM.TOTEM_SLOTS then return t end
  return OM.SLOT_ORDER
end

local function known(spell)
  if not spell then return false end
  local f = G("IsPlayerSpell")
  if f then return f(spell) and true or false end
  local SB, E = G("C_SpellBook"), G("Enum")
  if SB and SB.IsSpellInSpellBook and E and E.SpellBookSpellBank then
    return SB.IsSpellInSpellBook(spell, E.SpellBookSpellBank.Player, false) and true or false
  end
  f = G("IsSpellKnown")
  return f ~= nil and f(spell) and true or false
end

local function spellTexture(spell)
  local C = G("C_Spell")
  if C and C.GetSpellTexture then return C.GetSpellTexture(spell) end
  local f = G("GetSpellTexture")
  return f and f(spell)
end

local function totemSpells(slot)
  local f = G("GetMultiCastTotemSpells")
  if not f then return 0 end
  return select("#", f(slot))
end

function Totem.available()
  if not G("HasMultiCastActionBar") or not barIndex() then return false, "this client has no totem bar" end
  local _, class = UnitClass("player")
  if class ~= "SHAMAN" then return false, "for shamans" end
  if not AB.LAB then return false, "the button library is missing" end
  return true
end

-- The game's art ----------------------------------------------------------------------------------------------------------
-- A texture of the game's frame f: its field named by one of keys (a texture, or a frame holding one), else, with a
-- layer, its first texture on that layer.
local function region(f, keys, layer)
  if type(f) ~= "table" or not f.GetRegions then return nil end
  for _, k in ipairs(keys) do
    local r = rawget(f, k)
    if type(r) == "table" and r.GetObjectType then
      if r:GetObjectType() == "Texture" then return r end
      if r.GetRegions then
        for _, sub in ipairs({ r:GetRegions() }) do
          if sub:GetObjectType() == "Texture" then return sub end
        end
      end
    end
  end
  if layer then
    for _, r in ipairs({ f:GetRegions() }) do
      if r:GetObjectType() == "Texture" and r:GetDrawLayer() == layer then return r end
    end
  end
  return nil
end

-- What a texture shows (atlas, or file and coordinates) and its size against its frame's.
local function capture(r, f)
  if not r then return nil end
  local atlas = r.GetAtlas and r:GetAtlas()
  local file = r:GetTexture()
  if not atlas and not file then return nil end
  local fw, rw = (K.Num(f and f:GetWidth()) or 0), (K.Num(r:GetWidth()) or 0)
  return { atlas = atlas, file = file, coords = { r:GetTexCoord() }, ratio = (fw > 0 and rw > 0) and rw / fw or 1 }
end

local function paint(tex, art)
  if art.atlas then
    tex:SetAtlas(art.atlas)
  else
    tex:SetTexture(art.file)
    tex:SetTexCoord(unpack(art.coords))
  end
end

local ICON_FRAME = "UI-HUD-ActionBar-IconFrame"

local art
local function readArt()
  if art then return art end
  art = { empty = {}, ring = {} }
  for slot = 1, OM.TOTEM_SLOTS do
    local f = G("MultiCastSlotButton" .. slot)
    art.empty[slot] = capture(region(f, { "background" }, "BACKGROUND"), f)
    art.ring[slot] = capture(region(f, { "overlayTex", "overlay" }), f)
  end
  for key, name in pairs({ summon = "MultiCastSummonSpellButton", recall = "MultiCastRecallSpellButton" }) do
    local f = G(name)
    art.ring[key] = capture(region(f, { "overlayTex", "overlay" }), f)
  end
  local fly = G("MultiCastFlyoutFrame")
  art.flyout = capture(region(fly, { "middle" }), fly)
  local open = G("MultiCastFlyoutFrameOpenButton")
  local arrow = region(open, { "normalTexture" }) or (open and open.GetNormalTexture and open:GetNormalTexture())
  art.arrow = capture(arrow, open)
  return art
end

-- The slot's empty art under the icon, and the ring over the button.
local function dress(b, key)
  local a = readArt()
  local native = (K.Num(b:GetWidth()) or 45)
  local empty = type(key) == "number" and a.empty[key]
  if empty then
    local t = b:CreateTexture(nil, "BACKGROUND", nil, -8)
    paint(t, empty)
    t:SetAllPoints(b)
  end
  local ring = a.ring[key]
  if ring or K.HasAtlas(ICON_FRAME) then
    local t = b:CreateTexture(nil, "OVERLAY")
    if ring then
      paint(t, ring)
      t:SetSize(native * ring.ratio, native * ring.ratio)
      t:SetPoint("CENTER", b, "CENTER", 0, 0)
    else
      t:SetAtlas(ICON_FRAME)
      t:SetAllPoints(b)
    end
    T.ownRing[b] = true
  end
end

-- The library puts its template art back on every update: the slot's own art stays in view.
local function style(b)
  if not T.keyOf[b] then return end
  if b.SlotBackground then b.SlotBackground:Hide() end
  if b.SlotArt then b.SlotArt:Hide() end
  if T.ownRing[b] then
    local n = b:GetNormalTexture()
    if n then n:SetAlpha(0) end
  end
end

-- Flyouts --------------------------------------------------------------------------------------------------------------
-- Sizes in the buttons' own units (the header is scaled to the button size).
local ENTRY, PAD, GAP, ARROW_W, ARROW_H, FLY_W = 26, 4, 2, 26, 12, 34

-- Closes the open flyout (the header's).
local CLOSE = [[
  local fly = self:GetFrameRef("flyTotems")
  if fly and fly:IsShown() then fly:Hide() end
  fly = self:GetFrameRef("flyPages")
  if fly and fly:IsShown() then fly:Hide() end
  self:SetAttribute("openFlyout", nil)
  self:CallMethod("FadeArrows")
]]

-- An arrow over a slot: the slot's totems and "no totem" (spell 0), for the slot's action now; again: closed.
local OPEN_SLOT = ([[
  local header = self:GetFrameRef("header")
  local id = self:GetAttribute("flyid")
  local open = header:GetAttribute("openFlyout")
  header:RunAttribute("closeFlyouts")
  if open == id then return end
  local fly = header:GetFrameRef("flyTotems")
  local opener = self:GetParent()
  local slot = self:GetAttribute("slot")
  local action = opener:GetAttribute("action")
  local limit = fly:GetAttribute("entries") or 0
  local n = select("#", GetMultiCastTotemSpells(slot)) + 1
  if n > limit then n = limit end
  for i = 1, limit do
    local e = fly:GetFrameRef("entry" .. i)
    if i <= n then
      local spell = 0
      if i > 1 then spell = select(i - 1, GetMultiCastTotemSpells(slot)) end
      e:SetAttribute("action", action)
      e:SetAttribute("spell", spell)
      e:SetAttribute("slot", slot)
      e:Show()
      e:CallMethod("Paint")
    else
      e:Hide()
    end
  end
  fly:SetHeight(%d + n * %d + (n - 1) * %d)
  fly:ClearAllPoints()
  fly:SetPoint("BOTTOM", self, "TOP", 0, 0)
  fly:Show()
  fly:CallMethod("Paint", slot)
  header:SetAttribute("openFlyout", id)
  header:CallMethod("FadeArrows")
]]):format(2 * PAD, ENTRY, GAP)

-- The arrow over the summon button: the known pages (set up out of combat).
local OPEN_PAGES = [[
  local header = self:GetFrameRef("header")
  local id = self:GetAttribute("flyid")
  local open = header:GetAttribute("openFlyout")
  header:RunAttribute("closeFlyouts")
  if open == id then return end
  local fly = header:GetFrameRef("flyPages")
  fly:ClearAllPoints()
  fly:SetPoint("BOTTOM", self, "TOP", 0, 0)
  fly:Show()
  fly:CallMethod("Paint", "summon")
  header:SetAttribute("openFlyout", id)
  header:CallMethod("FadeArrows")
]]

-- A page picked: the header's page state (the buttons follow), the setting remembers it.
local PICK_PAGE = [[
  local header = self:GetFrameRef("header")
  local page = self:GetAttribute("page")
  header:SetAttribute("state-page", page)
  header:CallMethod("PagePicked", page)
  header:RunAttribute("closeFlyouts")
]]

local function themeColor(token, alpha)
  local ctx = AB.ctx
  if ctx and ctx.Theme then return ctx:Theme():C(token, alpha) end
  return 0.1, 0.1, 0.12, alpha or 1
end

local function paintFlyout(fly)
  local a = readArt()
  if a.flyout then paint(fly.bg, a.flyout) else fly.bg:SetColorTexture(themeColor("surface2", 0.9)) end
end

local function makeFlyout(bar, ref)
  local fly = CreateFrame("Frame", nil, bar.header, "SecureHandlerBaseTemplate")
  fly:SetWidth(FLY_W)
  fly:SetHeight(2 * PAD + ENTRY)
  fly:SetFrameLevel(bar.header:GetFrameLevel() + 20)
  fly:Hide()
  fly.entries = {}
  fly:SetAttribute("entries", 0)
  fly.bg = fly:CreateTexture(nil, "BACKGROUND")
  fly.bg:SetAllPoints(fly)
  fly.Paint = paintFlyout
  bar.header:SetFrameRef(ref, fly)
  return fly
end

local function addEntry(fly, template)
  local i = #fly.entries + 1
  local e = CreateFrame("Button", nil, fly, template)
  e:SetSize(ENTRY, ENTRY)
  e:SetPoint("BOTTOM", fly, "BOTTOM", 0, PAD + (i - 1) * (ENTRY + GAP))
  e:RegisterForClicks("AnyUp")
  e:Hide()
  e.icon = e:CreateTexture(nil, "ARTWORK")
  e.icon:SetAllPoints(e)
  e:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
  e:SetScript("OnLeave", function() local tip = G("GameTooltip") if tip then tip:Hide() end end)
  fly.entries[i] = e
  fly:SetFrameRef("entry" .. i, e)
  fly:SetAttribute("entries", i)
  return e
end

local function tooltip(owner, spell)
  local tip = G("GameTooltip")
  if not (tip and O.TooltipOK()) then return end
  tip:SetOwner(owner, "ANCHOR_RIGHT")
  if K.IsSecret(spell) or (spell and spell ~= 0) then
    tip:SetSpellByID(spell)
  else
    tip:SetText(G("MULTI_CAST_TOOLTIP_NO_TOTEM") or "No totem", 1, 1, 1)
  end
  tip:Show()
end

local function paintEntry(e)
  local spell = e:GetAttribute("spell")
  if K.IsSecret(spell) or (spell and spell ~= 0) then
    e.icon:SetTexture(spellTexture(spell))
    e.icon:SetTexCoord(0, 1, 0, 1)
  else
    local empty = readArt().empty[e:GetAttribute("slot")]
    if empty then paint(e.icon, empty) else e.icon:SetColorTexture(0, 0, 0, 0.6) end
  end
end

local function addTotemEntry(bar)
  local fly = T.flyTotems
  local e = addEntry(fly, "SecureActionButtonTemplate")
  e:SetAttribute("type", "multispell")
  -- Once, on release, whatever Cast on key press says (the entry takes up clicks only).
  e:SetAttribute("useOnKeyDown", false)
  e.Paint = paintEntry
  e:SetScript("OnEnter", function(self) tooltip(self, self:GetAttribute("spell")) end)
  -- Picking a totem closes the flyout, after the pick.
  SecureHandlerWrapScript(e, "OnClick", bar.header, [[ return nil, "close" ]], [[ owner:RunAttribute("closeFlyouts") ]])
end

local function addPageEntry(bar)
  local e = addEntry(T.flyPages, "SecureHandlerClickTemplate")
  e:SetFrameRef("header", bar.header)
  e:SetAttribute("_onclick", PICK_PAGE)
  e:SetScript("OnEnter", function(self) tooltip(self, summonSpell(self:GetAttribute("page"))) end)
end

-- The arrow that opens a flyout over a button: shown while the mouse is over the button or the arrow, or its
-- flyout is open.
local function fadeArrow(a)
  local open = T.header:GetAttribute("openFlyout") == a.flyid
  a:SetAlpha((open or a.opener:IsMouseOver() or a:IsMouseOver()) and 1 or 0)
end

local function fadeArrows()
  for _, a in ipairs(T.arrows or {}) do fadeArrow(a) end
end

local function addArrow(bar, b, id, snippet, slot)
  local a = CreateFrame("Button", nil, b, "SecureHandlerClickTemplate")
  a:SetSize(ARROW_W, ARROW_H)
  a:SetPoint("BOTTOM", b, "TOP", 0, 0)
  a:RegisterForClicks("AnyUp")
  a:SetFrameRef("header", bar.header)
  a:SetAttribute("flyid", id)
  if slot then a:SetAttribute("slot", slot) end
  a:SetAttribute("_onclick", snippet)
  local t = a:CreateTexture(nil, "ARTWORK")
  t:SetAllPoints(a)
  local look = readArt().arrow
  if look then
    paint(t, look)
  elseif K.HasAtlas("UI-HUD-ActionBar-Flyout") then
    t:SetAtlas("UI-HUD-ActionBar-Flyout")
  else
    t:SetColorTexture(themeColor("accent", 0.8))
  end
  a.flyid, a.opener = id, b
  local function fade() fadeArrow(a) end
  b:HookScript("OnEnter", fade)
  b:HookScript("OnLeave", fade)
  a:HookScript("OnEnter", fade)
  a:HookScript("OnLeave", fade)
  a:SetAlpha(0)
  T.arrows[#T.arrows + 1] = a
  return a
end

-- Building ----------------------------------------------------------------------------------------------------------------
local NAMES = { summon = "KeystoneTotemSummon", recall = "KeystoneTotemRecall" }
local function buttonName(key) return NAMES[key] or ("KeystoneTotemButton" .. key) end
local function label(key)
  if key == "summon" then return "Totem bar: Call totems" end
  if key == "recall" then return "Totem bar: Recall totems" end
  return "Totem bar: " .. OM.SLOT_NAMES[key] .. " totem"
end

-- Each button's action on every page: the page's summon spell, the slot's action, the recall spell.
local function setStates()
  local index = barIndex()
  if not index then return end
  for key, b in pairs(T.buttons) do
    for page = 1, OM.TOTEM_PAGES do
      if key == "summon" or key == "recall" then
        local spell = key == "summon" and summonSpell(page) or recallSpell()
        if spell then b:SetState(page, "spell", spell) else b:SetState(page, "empty") end
      else
        b:SetState(page, "action", OM.TotemAction(index, page, key))
      end
    end
  end
end

function Totem.build(bar)
  local LAB, header = AB.LAB, bar.header
  T.arrows, T.header = {}, header
  header.FadeArrows = fadeArrows
  header:SetAttribute("_onstate-page", [[ control:ChildUpdate("state", newstate) ]])
  header:SetAttribute("closeFlyouts", CLOSE)
  header.PagePicked = function(_, page)
    page = tonumber(page)
    if page and AB.ctx and AB.ctx.active then AB.ctx:Set("totem_page", page) end
  end
  T.flyTotems = makeFlyout(bar, "flyTotems")
  T.flyPages = makeFlyout(bar, "flyPages")
  local keys = OM.TotemLayout({}, slotOrder())
  for i, key in ipairs(keys) do
    local name = buttonName(key)
    local b = LAB:CreateButton(name, name, header)
    b:DisableDragNDrop(true)
    T.buttons[key], T.keyOf[b] = b, key
    if not bar.native then bar.native = (K.Num(b:GetWidth()) or 45) end
    dress(b, key)
    -- Using a button of the bar closes the flyouts (nothing returned: the click goes on as it was).
    SecureHandlerWrapScript(b, "OnClick", header, [[ owner:RunAttribute("closeFlyouts") ]])
    if key == "summon" then
      addArrow(bar, b, "pages", OPEN_PAGES)
    elseif key ~= "recall" then
      addArrow(bar, b, "slot" .. key, OPEN_SLOT, key)
    end
    AB:RegisterButton(b, { bar = "totem", index = i, label = label(key), kind = "totem",
      target = function() return Model.ClickBinding(name) end })
  end
  for _ = 1, OM.TOTEM_PAGES do addPageEntry(bar) end
  setStates()
end

-- Layout (out of combat) ------------------------------------------------------------------------------------------------
-- Which slots the character has, in display order; nil while the game's answer can't be read.
local function readSlots()
  if InCombatLockdown() then return nil end
  local info, spells = G("GetTotemInfo"), G("GetMultiCastTotemSpells")
  if not (info and spells) then return nil end
  local shown, any = {}, false
  for _, slot in ipairs(slotOrder()) do
    local have = info(slot)
    local spell = spells(slot)
    if K.IsSecret(have) or K.IsSecret(spell) then return nil end
    shown[slot] = (have and spell) and true or false
    any = any or shown[slot]
  end
  return shown, any
end

local function pageNow()
  return OM.TotemPage(AB.ctx:Get("totem_page"), function(p) return known(summonSpell(p)) end)
end

-- The flyouts' entries: enough for the slot with the most totems; the page flyout's known pages.
local function fillFlyouts(bar)
  SecureHandlerExecute(bar.header, [[ self:RunAttribute("closeFlyouts") ]])
  local need = 0
  for slot = 1, OM.TOTEM_SLOTS do need = math.max(need, totemSpells(slot) + 1) end
  for _ = #T.flyTotems.entries + 1, need do addTotemEntry(bar) end
  local n = 0
  for page = 1, OM.TOTEM_PAGES do
    local spell = summonSpell(page)
    if known(spell) then
      n = n + 1
      local e = T.flyPages.entries[n]
      e:SetAttribute("page", page)
      e.icon:SetTexture(spellTexture(spell))
      e:Show()
    end
  end
  for i = n + 1, #T.flyPages.entries do T.flyPages.entries[i]:Hide() end
  T.flyPages:SetHeight(2 * PAD + math.max(1, n) * ENTRY + math.max(0, n - 1) * GAP)
end

local function geometry() return AB:Value("totem", "size"), AB:Value("totem", "spacing") end

function Totem.size()
  return OM.TotemSize(geometry())
end

function Totem.layout(bar)
  local shown, any = readSlots()
  local header = bar.header
  local size, spacing = geometry()
  local scale = size / (bar.native or 45)
  header:SetScale(scale)
  local w, h = OM.TotemSize(size, spacing)
  header:SetSize(w / scale, h / scale)
  if not shown then return end -- read again after combat (PLAYER_REGEN_ENABLED)
  fillFlyouts(bar)
  local page = pageNow()
  local want = { summon = any and known(summonSpell(page)), recall = any and known(recallSpell()) }
  for slot, on in pairs(shown) do want[slot] = on end
  local keys, cells = OM.TotemLayout(want, slotOrder())
  for _, key in ipairs(keys) do
    local b, cell = T.buttons[key], cells[key]
    if cell then
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", header, "TOPLEFT", (cell - 1) * (size + spacing) / scale, 0)
      b:SetAttribute("statehidden", nil)
      b:Show()
    else
      b:Hide()
      b:SetAttribute("statehidden", true)
      b:ClearAllPoints()
    end
  end
  if tonumber(header:GetAttribute("state-page")) ~= page then header:SetAttribute("state-page", page) end
  for _, b in pairs(T.buttons) do
    if b:IsShown() then b:UpdateAction() end
  end
end

function Totem.configure(_, quiet)
  -- The library's UpdateConfig sets an attribute on the secure buttons: out of combat only.
  AB:Secure("config:totem", function()
    local config = AB:LabConfig("totem")
    -- A slot without a totem keeps its button; no macro names or equipped edges on totems.
    config.showGrid = true
    config.hideElements.macro, config.hideElements.equipped, config.hideElements.borderIfEmpty = true, true, true
    config.keyBoundTarget = false
    for _, b in pairs(T.buttons) do
      b:UpdateConfig(config)
      if b.config then b.config.cooldownCount = config.cooldownCount end
      if config.cooldownCount ~= nil and b.cooldown and b.cooldown.SetHideCountdownNumbers then
        b.cooldown:SetHideCountdownNumbers(not config.cooldownCount)
      end
      style(b)
    end
  end, quiet)
end

function Totem.clicks()
  local through = AB.ctx:Get("totem_clickThrough")
  for _, b in pairs(T.buttons) do b:EnableMouse(not through) end
  for _, a in ipairs(T.arrows or {}) do a:EnableMouse(not through) end
end

Totem.fields = { page = function() O.Layout(Totem, true) end }

function Totem.enable(ctx)
  local function again() O.Layout(Totem, true) end
  ctx:RegisterEvent("UPDATE_MULTI_CAST_ACTIONBAR", again, { coalesce = 0.1 })
  ctx:RegisterEvent("PLAYER_ENTERING_WORLD", again)
  ctx:RegisterEvent("PLAYER_REGEN_ENABLED", again)
  ctx:RegisterEvent("LEARNED_SPELL_IN_SKILL_LINE", again, { coalesce = 0.2 })
  ctx:RegisterEvent("SPELLS_CHANGED", again, { coalesce = 0.2 })
  if AB.LAB then AB.LAB.RegisterCallback(T, "OnButtonUpdate", function(_, b) style(b) end) end
end

function Totem.disable(ctx)
  if AB.LAB then AB.LAB.UnregisterCallback(T, "OnButtonUpdate") end
  local bar = AB.Bars.totem
  if bar and bar.header then
    ctx:Secure(function() SecureHandlerExecute(bar.header, [[ self:RunAttribute("closeFlyouts") ]]) end)
  end
end

O.Register(Totem)

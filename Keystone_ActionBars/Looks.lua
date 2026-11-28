-- Keystone_ActionBars: the buttons' looks and texts (docs/ACTIONBARS.md §4.4.2, §4.4.3). AB.Look.LOOKS are the looks a
-- bar's panel offers after the host's Match theme (Blizzard, Bronze, Minimal, Masque); AB.Look.Apply draws one on a
-- bar's buttons (action, pet and stance buttons alike: it works on the templates' regions where they have them).
-- LibActionButton puts its template art back on every button update, so each drawn button is drawn again from the
-- library's OnButtonUpdate callback (Look.Refresh; the other bars' files call it after their own updates). Only
-- textures, their colors and points change: allowed in combat. Masque, when it is loaded, skins the buttons of a bar
-- that picks it (a group per bar under "Keystone"). AB.Text fills LibActionButton's text config from the three text
-- blocks every bar shares (hotkey, count, macro name; decision 4), with the bar's Advanced font over them.
local _, AB = ...
local Model, BM, K = AB.Model, AB.ButtonModel, AB.K

local Look = {}
AB.Look = Look

-- The client checks, at call time (never at load).
local BLIZZARD_ART = "UI-HUD-ActionBar-IconFrame"
local function hasArt() return K.HasAtlas(BLIZZARD_ART) end
local function masque() return LibStub("Masque", true) end

-- After Match theme (the host's, always first): the game's art, Bronze, Minimal, and Masque while it is loaded.
Look.LOOKS = {
  { key = "blizzard", label = "Blizzard", hint = "the game's own action button art, on every theme", available = hasArt },
  { key = "bronze", label = "Bronze", hint = "WoW: Forever's action-bar style: a bronze edge round every button" },
  { key = "minimal", label = "Minimal", hint = "the icons alone, no frame; empty slots only with Empty buttons" },
  { key = "masque", label = "Masque", hint = "your Masque skin: a group per bar under Keystone",
    available = function() return masque() ~= nil end },
}

-- Texts (§4.4.3) -------------------------------------------------------------------------------------------------------
local TEXT_FIELDS = { "font", "size", "style", "color", "place", "justify" }
-- The 3x3 place picker's values for the button texts, the middle cell "c".
local TEXT_SPOTS = K.Spots("c")
local function textBlock(prefix, label, defaults)
  return K.Options.Text(prefix, { label = label, fields = TEXT_FIELDS, places = TEXT_SPOTS, defaults = defaults,
    refresh = "texts",
    hints = { size = "in the button's own size: the text grows and shrinks with Button size" } })
end
-- Each text's block right after the toggle that shows it (Content); the count, always shown, in Look (DESIGN-LANGUAGE
-- §9.1).
AB:Add("content", { textBlock("hotkey", "Hotkey text", { size = 14, color = "BFBFBF", place = "tr", justify = "RIGHT" }) },
  "hotkeys")
AB:Add("content", { textBlock("macro", "Macro name text", { size = 10, place = "b", justify = "CENTER" }) }, "macros")
AB:Add("look", { textBlock("count", "Count text", { size = 16, place = "br", justify = "RIGHT" }) })

-- Whether each text of a bar wears a drop shadow (the library sets fonts, not shadows): bar id -> { hotkey, count,
-- macro }.
local shadows = {}
local ROLES = { hotkey = "number", count = "number", macro = "body" }
local PREFIXES = { "hotkey", "count", "macro" }

local function textConfig(ctx, Theme, prefix, file)
  local t = ctx:TextValues(prefix)
  local own = file or (type(t.font) == "string" and t.font ~= "" and K:FontPath(t.font)) or nil
  local path, roleFlags = Theme:ElementFont(ROLES[prefix], own, true)
  local flags, shadow = Model.TextFlags(t.style)
  if flags == nil then
    -- Keystone's: the Appearance text style, else the role's own outline (text over the game).
    local st = Theme:TextStyle(nil)
    if st then flags, shadow = st.flags, st.shadow else flags, shadow = roleFlags, false end
  end
  local r, g, b
  if type(t.color) == "string" and t.color ~= "" then r, g, b = K.HexToRGB(t.color) else r, g, b = Theme:C("text") end
  return BM.TextConfig(t, path, flags, { r, g, b }), shadow and true or false
end

-- Fills config.text for a bar (Bars.lua: AB:LabConfig). Sizes are in the button's own units: the bar's header is
-- scaled to its button size, so the texts scale with the buttons.
function AB.Text(id, config)
  local ctx = AB.ctx
  if not (ctx and config) then return end
  local Theme = ctx:Theme()
  local bar = AB.Bars[id]
  local adv = bar and bar.advanced
  local file = adv and type(adv.font) == "string" and adv.font ~= "" and K:FontPath(adv.font) or nil
  local text, s = {}, {}
  for _, prefix in ipairs(PREFIXES) do text[prefix], s[prefix] = textConfig(ctx, Theme, prefix, file) end
  config.text = text
  shadows[id] = s
end

-- A text change waits for combat to end without a toast (its configuration sets an attribute, §4.10).
AB.Routes.texts = function() AB:ConfigureAll(true) end

-- Drawing ----------------------------------------------------------------------------------------------------------------
-- Per button: what Apply decided (drawn), the textures Keystone added and the template's regions (art), and the
-- regions' own state from before the first change (saved in art), put back for the game's art.
local drawn = setmetatable({}, { __mode = "k" })
local arts = setmetatable({}, { __mode = "k" })
local SHADOW_COLOR = { 0, 0, 0, 0.9 }

local function region(b, key, getter)
  local r = b[key]
  if r == nil and getter and b[getter] then r = b[getter](b) end
  if r == nil and b.GetName then
    local name = b:GetName()
    if name then r = rawget(_G, name .. key) end
  end
  return r
end

local function artOf(b)
  local a = arts[b]
  if a then return a end
  a = { r = {
    icon = b.icon or region(b, "Icon"),
    mask = b.IconMask,
    normal = region(b, "NormalTexture", "GetNormalTexture"),
    slot = b.SlotBackground,
    slotArt = b.SlotArt,
    highlight = region(b, "HighlightTexture", "GetHighlightTexture"),
    checked = b.GetCheckedTexture and region(b, "CheckedTexture", "GetCheckedTexture") or nil,
    pushed = region(b, "PushedTexture", "GetPushedTexture"),
    cooldown = b.cooldown or region(b, "Cooldown"),
  } }
  -- Keystone's edge, slot and rings sit at BACKGROUND -8 to -4: an icon drawn that low goes above them while a look of
  -- Keystone's is drawn (and back for the game's art).
  local icon = a.r.icon
  if icon and icon.GetDrawLayer then
    local layer, sub = icon:GetDrawLayer()
    if layer == "BACKGROUND" and (sub or 0) <= -4 then a.iconLayer = { layer, sub } end
  end
  arts[b] = a
  return a
end

-- A region's state, to put back later: its points and size; with what = "coords" its texture coordinates too (the
-- icon: its texture is the action's), with "art" its texture (atlas, or file and coordinates) and blend mode.
local function snap(r, what)
  local s = { points = {}, w = r.GetWidth and r:GetWidth(), h = r.GetHeight and r:GetHeight() }
  for i = 1, (r.GetNumPoints and r:GetNumPoints() or 0) do s.points[i] = { r:GetPoint(i) } end
  if what ~= "points" and r.GetTexCoord then s.coords = { r:GetTexCoord() } end
  if what == "art" then
    s.atlas = r.GetAtlas and r:GetAtlas() or nil
    s.file = r.GetTexture and r:GetTexture() or nil
    s.blend = r.GetBlendMode and r:GetBlendMode() or nil
  end
  return s
end

local function unsnap(r, s)
  if s.atlas then
    r:SetAtlas(s.atlas)
  elseif s.file then
    r:SetTexture(s.file)
  end
  if (s.atlas or s.file) and r.SetVertexColor then r:SetVertexColor(1, 1, 1, 1) end
  if s.coords and #s.coords == 8 and not s.atlas then r:SetTexCoord(unpack(s.coords)) end
  if s.blend and r.SetBlendMode then r:SetBlendMode(s.blend) end
  r:ClearAllPoints()
  for _, p in ipairs(s.points) do r:SetPoint(unpack(p)) end
  if #s.points < 2 and s.w and s.w > 0 then r:SetSize(s.w, s.h) end
end

-- The template's frame and slot art: hidden (alpha 0) under the looks of Keystone's.
local TEMPLATE_ART = { "normal", "slot", "slotArt" }
local SAVED = { icon = "coords", highlight = "art", checked = "art", pushed = "art", cooldown = "points" }
local function remember(a)
  if a.saved then return end
  a.saved = {}
  for key, what in pairs(SAVED) do
    local r = a.r[key]
    if r then a.saved[key] = snap(r, what) end
  end
end

-- The template's own art again: the regions as they were, Keystone's textures hidden.
local function putBack(a)
  local r, saved = a.r, a.saved
  if not saved then return end
  for key in pairs(SAVED) do
    if r[key] and saved[key] then unsnap(r[key], saved[key]) end
  end
  if r.icon and r.mask and r.icon.AddMaskTexture then r.icon:AddMaskTexture(r.mask) end
  if r.icon and a.iconLayer then r.icon:SetDrawLayer(a.iconLayer[1], a.iconLayer[2]) end
  for _, key in ipairs(TEMPLATE_ART) do
    if r[key] then r[key]:SetAlpha(1) end
  end
  a.saved = nil
end

local function ownTexture(b, a, key, sub)
  local t = a[key]
  if not t then
    t = b:CreateTexture(nil, "BACKGROUND", nil, sub)
    a[key] = t
  end
  return t
end

local function hideOwn(a)
  if a.edge then a.edge:Hide() end
  if a.fill then a.fill:Hide() end
  if a.bronze then a.bronze:SetShown(false) end
end

local function inside(t, b, l, top, rr, bottom)
  t:ClearAllPoints()
  t:SetPoint("TOPLEFT", b, "TOPLEFT", l, -top)
  t:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -rr, bottom)
end

local function setShadow(fs, on)
  if not (fs and fs.SetShadowOffset) then return end
  if on then
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(unpack(SHADOW_COLOR))
  else
    fs:SetShadowOffset(0, 0)
  end
end

local function drawTexts(b, barId)
  local s = barId and shadows[barId]
  if not s then return end
  setShadow(b.HotKey, s.hotkey)
  setShadow(b.Count, s.count)
  setShadow(b.Name, s.macro)
end

-- Draws a button's look as Apply decided it (drawn[b]). Called by Apply and again after the library's own updates.
local function draw(b)
  local d = drawn[b]
  if not d then return end
  local p, a = d.parts, artOf(b)
  drawTexts(b, d.bar)
  if p.masque then
    hideOwn(a)
    return
  end
  if p.game then
    putBack(a)
    hideOwn(a)
    return
  end
  remember(a)
  local r, c, px = a.r, d.colors, d.px
  local inset = p.inset * px
  if r.icon then
    local crop = p.crop
    r.icon:SetTexCoord(crop, 1 - crop, crop, 1 - crop)
    if r.mask and not p.mask and r.icon.RemoveMaskTexture then r.icon:RemoveMaskTexture(r.mask) end
    inside(r.icon, b, inset, inset, inset, inset)
    if a.iconLayer then r.icon:SetDrawLayer("BACKGROUND", -3) end
  end
  for _, key in ipairs(TEMPLATE_ART) do
    if r[key] then r[key]:SetAlpha(0) end
  end
  if r.cooldown then inside(r.cooldown, b, inset, inset, inset, inset) end

  -- The edge and the slot behind the icon (it shows where the icon doesn't: an empty slot).
  local slot = p.slot
  if p.look == "minimal" and b.config then slot = b.config.showGrid and "faint" or "none" end
  -- Bronze: the bar kit's rings (W.BronzeBox, the track ring included: the empty slot's dark), BACKGROUND -8 to -4.
  if p.edge == "bronze" then
    local W = AB.ctx:UI()
    if not a.bronze then a.bronze = W.BronzeBox(b, { layer = "BACKGROUND", sublevel = -8 }) end
    W.PlaceBronze(a.bronze, 0, px)
    a.bronze:SetShown(true)
  elseif a.bronze then
    a.bronze:SetShown(false)
  end
  local edge = ownTexture(b, a, "edge", -8)
  edge:SetShown(p.edge == "theme")
  if p.edge == "theme" then
    edge:SetColorTexture(unpack(c.edge))
    edge:SetAllPoints(b)
  end
  local fill = ownTexture(b, a, "fill", -7)
  local fillColor = (slot == "theme" and c.fill) or (slot == "faint" and c.faint) or nil
  fill:SetShown(fillColor ~= nil)
  if fillColor then
    fill:SetColorTexture(unpack(fillColor))
    inside(fill, b, inset, inset, inset, inset)
  end

  -- Highlight, checked and pushed in the accent, over the icon's area.
  if p.states == "accent" then
    local ac = c.accent
    if r.highlight then
      r.highlight:SetColorTexture(ac[1], ac[2], ac[3], 0.3)
      if r.highlight.SetBlendMode then r.highlight:SetBlendMode("ADD") end
      inside(r.highlight, b, inset, inset, inset, inset)
    end
    if r.checked then
      r.checked:SetColorTexture(ac[1], ac[2], ac[3], 0.4)
      if r.checked.SetBlendMode then r.checked:SetBlendMode("BLEND") end
      inside(r.checked, b, inset, inset, inset, inset)
    end
    if r.pushed then
      r.pushed:SetColorTexture(0, 0, 0, 0.35)
      if r.pushed.SetBlendMode then r.pushed:SetBlendMode("BLEND") end
      inside(r.pushed, b, inset, inset, inset, inset)
    end
  end
end

-- A button drawn again (the other bars' files call this after the game's templates redrew their buttons).
function Look.Refresh(b)
  if drawn[b] then draw(b) end
end

-- Masque -------------------------------------------------------------------------------------------------------------------
local MASQUE_TYPES = { pet = "Pet", stance = "Stance" }
local groups = {}                                   -- bar id -> Masque group
local inGroup = setmetatable({}, { __mode = "k" })  -- button -> its group

local function groupFor(MSQ, barId)
  local g = groups[barId]
  if not g then
    local def = Model.Def(barId)
    g = MSQ:Group("Keystone", def and def.label or tostring(barId), barId)
    groups[barId] = g
  end
  return g
end

local function leaveMasque(b)
  local g = inGroup[b]
  if not g then return end
  inGroup[b] = nil
  pcall(g.RemoveButton, g, b)
  if b.MasqueSkinned then b.MasqueSkinned = nil end
  -- The library puts its own art back (and its update draws Keystone's look again).
  if b.UpdateAction then b:UpdateAction(true) end
end

local function joinMasque(MSQ, b, kind, barId)
  local g = groupFor(MSQ, barId)
  if inGroup[b] == g then return end
  if inGroup[b] then pcall(inGroup[b].RemoveButton, inGroup[b], b) end
  if b.AddToMasque then b:AddToMasque(g) else g:AddButton(b, nil, MASQUE_TYPES[kind] or "Action") end
  inGroup[b] = g
end

-- Apply ---------------------------------------------------------------------------------------------------------------------
-- The theme's colors a look draws with, read once per Apply.
local function colors(Theme)
  local function c(token, alpha) local r, g, b, a = Theme:C(token, alpha) return { r, g, b, a or 1 } end
  return { edge = c("borderStrong"), fill = c("surface1", 0.9), faint = c("surface0", 0.5), accent = c("accent") }
end

-- Draws a look on a bar's buttons. look: nil (Match theme) or a LOOKS key; kind: "action" for the action bars, else
-- the bar's id ("pet", "stance"); advanced: the element's Advanced choices (the font is AB.Text's); bar: AB.Bars[id].
function Look.Apply(buttons, look, kind, advanced, bar)
  local ctx = AB.ctx
  if not (ctx and buttons) then return end
  local Theme, W = ctx:Theme(), ctx:UI()
  local barId = bar and bar.id
  local MSQ = masque()
  local parts = BM.LookParts(look, {
    themeBlizzard = Theme:FrameStyle("bar").look == "blizzard",
    hasArt = hasArt(),
    grid = (barId and AB:Value(barId, "grid")) or AB:Revealed(),
    masque = MSQ ~= nil,
  })
  local cs = colors(Theme)
  for _, b in ipairs(buttons) do
    drawn[b] = { parts = parts, kind = kind, bar = barId, px = W.Px(b, 1), colors = cs }
    if parts.masque then joinMasque(MSQ, b, kind, barId or "bars") else leaveMasque(b) end
    draw(b)
  end
end

-- The area -----------------------------------------------------------------------------------------------------------------
local fontPending = false

AB:Area("looks", {
  Enable = function(ctx)
    local LAB = AB.LAB
    if LAB and LAB.RegisterCallback then
      LAB.RegisterCallback(Look, "OnButtonUpdate", function(_, b) if drawn[b] then draw(b) end end)
    end
    -- A font registered after the bars were drawn (LibSharedMedia): the texts again, once.
    local LSM = LibStub("LibSharedMedia-3.0", true)
    if LSM and LSM.RegisterCallback then
      LSM.RegisterCallback(Look, "LibSharedMedia_Registered", function(_, mediatype)
        if mediatype ~= "font" or fontPending then return end
        fontPending = true
        ctx:After(0.2, function()
          fontPending = false
          AB:ConfigureAll()
        end)
      end)
    end
  end,
  Disable = function()
    local LAB = AB.LAB
    if LAB and LAB.UnregisterCallback then LAB.UnregisterCallback(Look, "OnButtonUpdate") end
    local LSM = LibStub("LibSharedMedia-3.0", true)
    if LSM and LSM.UnregisterCallback then LSM.UnregisterCallback(Look, "LibSharedMedia_Registered") end
    fontPending = false
    -- Masque's groups emptied: the buttons are Keystone's again when the plugin comes back.
    for b, g in pairs(inGroup) do
      pcall(g.RemoveButton, g, b)
      if b.MasqueSkinned then b.MasqueSkinned = nil end
      inGroup[b] = nil
    end
  end,
})

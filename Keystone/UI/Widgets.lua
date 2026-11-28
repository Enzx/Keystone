-- Keystone: widget kit. Every widget reads theme tokens and restyles itself on theme change.
--
-- Every control that holds a value answers the same two methods: SetValue(v) shows a value without calling the
-- control's change handler (pages load stored values with it), and GetValue() returns what it shows. Toggle:
-- true/false; Slider: a number; Dropdown, Segmented, NavList and the 3x3 place picker: the value of the item
-- picked; EditBox: its text; ColorSwatch: a hex color.
local _, ns = ...
local Util, Compat, Theme, Media, Anim = ns.Util, ns.Compat, ns.Theme, ns.Media, ns.Anim
local W = {}
ns.Widgets = W

local WHITE = Media.WHITE
local math_max = math.max
-- Every control a page draws answers SetEnabled(on). Buttons (Keystone's and Blizzard's, the toggle, the
-- dropdown, the color swatch) have it from the game; sliders and edit boxes add it below. Keystone's controls
-- show the disabled state at this opacity; Blizzard's draw their own disabled art where they have it.
local DISABLED_ALPHA = 0.4
W.DISABLED_ALPHA = DISABLED_ALPHA

-- Pixel snapping ------------------------------------------------------------------------------
function W.Px(frame, n)
  if PixelUtil and PixelUtil.GetNearestPixelSize and frame then
    return PixelUtil.GetNearestPixelSize(n, frame:GetEffectiveScale(), n)
  end
  return n
end

-- Text -------------------------------------------------------------------------------------------
function W.ApplyFont(fs, role)
  role = role or fs._role or "body"
  local path, size, flags = Theme:Font(role)
  if role == "overlay" then Theme:SetFont(fs, path, size, flags) else fs:SetFont(path, size, flags) end
end

function W.Text(parent, role, color, layer)
  local fs = parent:CreateFontString(nil, layer or "OVERLAY")
  fs._role, fs._color = role or "body", color or "text"
  fs:SetWordWrap(false)
  Theme:Style(fs, function(o)
    W.ApplyFont(o, o._role)
    o:SetTextColor(Theme:C(o._color))
  end)
  return fs
end

function W.SetTextColor(fs, token)
  fs._color = token
  fs:SetTextColor(Theme:C(token))
end

function W.SetRole(fs, role)
  fs._role = role
  W.ApplyFont(fs, role)
end

-- Backdrops --------------------------------------------------------------------------------------
-- kind picks the theme's frame style: "panel", "toast", "control" (default), "small", "bar", or "flat"
-- (always a 1 px solid frame, for overlays).
local function backdropFor(frame, style)
  if style.pixel then
    local px = W.Px(frame, 1)
    return { bgFile = style.bgFile, edgeFile = WHITE, edgeSize = px, insets = { left = px, right = px, top = px, bottom = px } }
  end
  local i = style.inset
  return {
    bgFile = style.bgFile, edgeFile = style.edgeFile, edgeSize = style.edgeSize, tile = style.tile, tileSize = style.tileSize,
    insets = { left = i, right = i, top = i, bottom = i },
  }
end

local function backdropColors(o)
  local style = o._ksStyle
  local transparent = o._bg == "transparent"
  if o._ksWindow or o._ksNoBackdrop then
    -- Blizzard window: its nine-slice draws the frame, the panel's art/fill draws the background.
    o:SetBackdropColor(0, 0, 0, 0)
    o:SetBackdropBorderColor(0, 0, 0, 0)
    return
  end
  if o._ksArt or style.noBg then
    o:SetBackdropColor(0, 0, 0, 0) -- panel art covers the background, or there is none
  elseif style.tintBg or transparent then
    o:SetBackdropColor(Theme:C(o._bg, o._bgAlpha))
  else
    -- Untinted art: show the texture's own colors, at the panel opacity when asked for.
    local a = o._bgAlpha == "panel" and (Theme:UI().alpha or 0.94) or (type(o._bgAlpha) == "number" and o._bgAlpha or 1)
    o:SetBackdropColor(1, 1, 1, a)
  end
  if not o._border or style.noBorder then
    o:SetBackdropBorderColor(0, 0, 0, 0)
  elseif style.tintBorder then
    o:SetBackdropBorderColor(Theme:C(o._border))
  else
    o:SetBackdropBorderColor(1, 1, 1, 1)
  end
end

-- Border art is cut into corners and edges (8 pieces of edgeSize each). A frame smaller than two corners
-- can't hold it: the side pieces get a negative length and stick out (seen on the XP bar). Such frames
-- get a crisp 1 px border instead, re-checked whenever the frame changes size.
function W.FitStyle(style, w, h)
  if style.pixel or not w or not h or w <= 0 or h <= 0 then return style end
  local need = 2 * (style.edgeSize or 1) + 2
  if w >= need and h >= need then return style end
  local fitted = {}
  for k, v in pairs(style) do fitted[k] = v end
  fitted.pixel, fitted.edgeFile, fitted.inset, fitted.tintBorder = true, WHITE, 1, true
  return fitted
end

-- The frame style a backdrop wears: its kind's, with a panel's own background and border (W.SetShell) in place of
-- the player's Appearance choices.
local shellUI = setmetatable({}, { __mode = "k" })
local function frameStyle(o)
  local shell = o._ksShell
  if not (shell and (shell.background or shell.border)) then return Theme:FrameStyle(o._kind) end
  local ui = shellUI[o] or {}
  shellUI[o] = ui
  local base = Theme:UI()
  ui.panelBackground = shell.background or base.panelBackground
  ui.panelBorder = shell.border or base.panelBorder
  return Theme:FrameStyle(o._kind, nil, ui)
end

local function applyBackdrop(o)
  o._ksStyle = W.FitStyle(frameStyle(o), o:GetWidth(), o:GetHeight())
  o:SetBackdrop(backdropFor(o, o._ksStyle))
  backdropColors(o)
end

function W.Backdrop(f, bg, border, bgAlpha, kind)
  f._bg, f._border, f._bgAlpha = bg, border, bgAlpha
  f._kind = kind or f._kind or "control"
  if not f._ksBackdropStyled then
    f._ksBackdropStyled = true
    Theme:Style(f, applyBackdrop)
    f:HookScript("OnSizeChanged", function(self)
      local style = self._ksStyle
      local fitted = W.FitStyle(frameStyle(self), self:GetWidth(), self:GetHeight())
      if style and fitted.pixel ~= style.pixel then applyBackdrop(self) end
    end)
  else
    if kind and kind ~= f._ksStyleKind then applyBackdrop(f) else backdropColors(f) end
  end
  f._ksStyleKind = f._kind
end

function W.Fill(parent, token, layer, alpha)
  local t = parent:CreateTexture(nil, layer or "BACKGROUND")
  t._token, t._alpha = token, alpha
  Theme:Style(t, function(o) o:SetColorTexture(Theme:C(o._token, o._alpha)) end)
  return t
end

function W.SetFill(tex, token, alpha)
  tex._token, tex._alpha = token, alpha
  tex:SetColorTexture(Theme:C(token, alpha))
end

function W.Circle(parent, size, token, layer)
  local t = W.Fill(parent, token, layer or "ARTWORK")
  t:SetSize(size, size)
  local mask = parent:CreateMaskTexture()
  mask:SetTexture(Media.CIRCLE_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  mask:SetAllPoints(t)
  t:AddMaskTexture(mask)
  return t
end

function W.Divider(parent)
  local t = W.Fill(parent, "borderSubtle", "ARTWORK")
  t:SetHeight(1)
  return t
end

-- Tooltips -----------------------------------------------------------------------------------------
-- A control's tooltip: its title and one wrapped line, drawn by the tooltip builder (UI/Tooltip.lua) in the theme's
-- tooltip roles, to the right of the control. Set again to change the text; title nil shows none.
function W.Tip(frame, title, text)
  frame._tipTitle, frame._tipText = title, text
  if frame._ksTip then return end
  frame._ksTip = true
  frame:HookScript("OnEnter", function(self)
    if not self._tipTitle then return end
    local tip = ns.Tooltip:New(self, { anchor = "right" })
    tip:Title(self._tipTitle)
    if self._tipText and self._tipText ~= "" then tip:Line(self._tipText, "label", true) end
    tip:Show()
  end)
  frame:HookScript("OnLeave", function(self) ns.Tooltip.Hide(self) end)
end

-- A panel's frame, shadow and art drawn again after a flag they read changed.
local function restylePanel(f)
  Theme:Restyle(f)
  if f.shadow then Theme:Restyle(f.shadow) end
  if f.art then Theme:Restyle(f.art) end
end

-- A panel shown inside another one (the XP bar on the status bar) draws no frame, shadow or background.
function W.SetEmbedded(f, on)
  on = on and true or false
  if f._ksEmbedded == on then return end
  f._ksEmbedded = on
  restylePanel(f)
end

-- A panel's own shell (an element's look and its Advanced choices, UI/Elements.lua): shell = { frameless = true }
-- draws no frame (the element brings its own look); background and border replace the theme's and the player's
-- Appearance choices for this panel, and show a frame even where it would be frameless. They are texture values
-- (Media.ParseTexture): a LibSharedMedia name as before, ":none", and for the background a picture (drawn as the
-- panel's art), for the border ":line" or one of the game's frames ("layout:Dialog"). nil gives the panel back to
-- the theme.
function W.SetShell(f, shell)
  if shell and not (shell.frameless or shell.background or shell.border) then shell = nil end
  local old = f._ksShell
  if old == nil and shell == nil then return end
  if old and shell and old.frameless == shell.frameless and old.background == shell.background
    and old.border == shell.border then return end
  f._ksShell = shell and { frameless = shell.frameless and true or nil, background = shell.background, border = shell.border } or nil
  restylePanel(f)
end

-- Panel -------------------------------------------------------------------------------------------
-- opts: name, title, width, height, strata, closable, movable, onMoved(frame), onClose, kind ("panel" | "toast"),
--       bare (a frameless holder for an element with its own art, like the XP bar: no frame on textured themes)
-- Titled panels can wear Blizzard's window (nine-slice frame with title bar, UIPanelCloseButton) when the
-- theme or the user's "Window frame" setting asks for it and the client has the layout.
function W.Panel(parent, opts)
  opts = opts or {}
  local f = CreateFrame("Frame", opts.name, parent or UIParent, "BackdropTemplate")
  f:SetSize(opts.width or 320, opts.height or 200)
  f:SetFrameStrata(opts.strata or "MEDIUM")
  f:SetClampedToScreen(true)

  local shadow = CreateFrame("Frame", nil, f, "BackdropTemplate")
  shadow:SetPoint("TOPLEFT", -3, 3)
  shadow:SetPoint("BOTTOMRIGHT", 3, -3)
  shadow:SetFrameLevel(math_max(0, f:GetFrameLevel() - 1))
  shadow:SetBackdrop({ edgeFile = WHITE, edgeSize = 3 })
  shadow:SetBackdropBorderColor(0, 0, 0, 0.35)
  f.shadow = shadow

  local kind = opts.kind or "panel"
  local titled = opts.title ~= false
  f._panelKind = kind
  W.Backdrop(f, "surface1", "borderSubtle", "panel", kind)

  -- Frame chrome ------------------------------------------------------------------------------------
  -- The game's nine-slice layout this panel wears now (Blizzard window, Dialog, tooltip border) and its
  -- geometry, or nil for a backdrop frame. titleBar layouts carry their own title bar and close button.
  -- Bare panels hold an element that draws its own art (the XP bar): on textured themes they draw no
  -- frame at all (dialog or tooltip art can't fit them, and the element brings its own); flat themes
  -- keep their 1 px frame.
  -- Embedded panels (W.SetEmbedded) sit inside another panel, which draws the frame.
  -- A shell with its own background or border (W.SetShell) always shows them; a frameless shell draws nothing.
  local function frameless()
    if f._ksEmbedded then return true end
    local shell = f._ksShell
    if shell and (shell.background or shell.border) then return false end
    if shell and shell.frameless then return true end
    return opts.bare and not Theme:FrameStyle(kind).pixel
  end
  -- A frame too small for the layout's corners (Theme.LayoutFits) wears the theme's plain frame style instead.
  -- A shell with its own background or border wears the frame its border names (bare panels too), else none.
  local function window()
    if f._nineBroken or f._ksEmbedded then return nil end
    local shell = f._ksShell
    local layout, geom
    if shell and (shell.background or shell.border) then
      layout = frameStyle(f).layout
      geom = layout and Theme.WINDOWS[layout]
    else
      if opts.bare then return nil end
      layout, geom = Theme:PanelLayout(kind, titled)
    end
    if geom and not Theme.LayoutFits(geom, f:GetWidth(), f:GetHeight()) then return nil end
    return geom, layout
  end
  -- Content insets: left, top (below any title bar for windows), right, bottom.
  local function insets()
    local w = window()
    if w then return w.l, w.t, w.r, w.b end
    local i = Theme:FrameInset(kind)
    return i, i, i, i
  end

  local function applyNine(layout)
    if not f.nine then
      local ok, nine = pcall(CreateFrame, "Frame", nil, f, "NineSlicePanelTemplate")
      if not ok or not nine then f._nineBroken = true return false end
      nine:SetAllPoints()
      f.nine = nine
    end
    if f.nineLayout ~= layout then
      if not pcall(NineSliceUtil.ApplyLayoutByName, f.nine, layout) then f._nineBroken = true return false end
      f.nineLayout = layout
      -- Keystone draws the background itself (art, tiled texture or color), so a layout's own center
      -- (the tooltip's) stays hidden, as Mappy does with the tooltip border.
      if f.nine.Center then f.nine.Center:Hide() end
    end
    return true
  end

  -- Runs after the backdrop's own style (same object, registered later).
  Theme:Style(f, function(o)
    local w, layout = window()
    if w and not applyNine(layout) then w = nil end
    if f.nine then
      f.nine:SetShown(w ~= nil)
      f.nine:SetFrameLevel(f:GetFrameLevel())
    end
    o._ksWindow = w
    o._ksNoBackdrop = frameless()
    if o._ksStyle then backdropColors(o) end
  end)
  Theme:Style(shadow, function(o) o:SetShown(Theme:Chrome("shadow") and window() == nil and not frameless()) end)

  -- Background inside the frame: panel art (quest log paper, parchment, spellbook pages), or a fill when a
  -- nine-slice layout draws the frame (they have no background of their own): the theme's tiled
  -- background texture (dialog marble) or its panel color.
  local fill = f:CreateTexture(nil, "BACKGROUND", nil, 6)
  local art = f:CreateTexture(nil, "BACKGROUND", nil, 7)
  f.art, f.fill = art, fill
  Theme:Style(art, function(o)
    local l, t, r, b = insets()
    for _, tex in ipairs({ o, fill }) do
      tex:ClearAllPoints()
      tex:SetPoint("TOPLEFT", l, -t)
      tex:SetPoint("BOTTOMRIGHT", -r, b)
    end
    local spec = kind == "panel" and not opts.bare and not f._ksEmbedded and Theme:PanelArt()
    -- A shell's own picture as its background (an element's Advanced choice).
    local shell = f._ksShell
    if shell and shell.background and not f._ksEmbedded then
      local st = frameStyle(f)
      if st.picture then spec = st.picture elseif st.noBg then spec = nil end
    end
    local shown = spec and Media:ApplyArt(o, spec) or false
    if shown then
      o:SetVertexColor(1, 1, 1)
      o:SetAlpha(Theme:UI().alpha or 0.94)
    end
    o:SetShown(shown)
    local fs = frameStyle(f)
    if fs.noBg then
      fill:SetColorTexture(0, 0, 0, 0)
    elseif fs.tintBg or fs.bgFile == WHITE then
      fill:SetColorTexture(Theme:C("surface1", "panel"))
    else
      fill:SetTexture(fs.bgFile, "REPEAT", "REPEAT")
      fill:SetHorizTile(true)
      fill:SetVertTile(true)
      fill:SetVertexColor(1, 1, 1, Theme:UI().alpha or 0.94)
    end
    fill:SetShown(window() ~= nil and not shown)
    if f._ksArt ~= shown then
      f._ksArt = shown
      if f._ksStyle then backdropColors(f) end
    end
  end)

  if titled then
    local head = CreateFrame("Frame", nil, f)
    local bg = W.Fill(head, "surface2", "BACKGROUND")
    bg:SetAllPoints()
    local line = W.Divider(head)
    line:SetPoint("BOTTOMLEFT")
    line:SetPoint("BOTTOMRIGHT")
    local gem = W.Fill(head, "accent", "ARTWORK")
    gem:SetSize(7, 7)
    gem:SetRotation(math.rad(45))
    local title = W.Text(head, "title", "title")
    f.head, f.title, f.gem = head, title, gem

    local function close()
      f:Hide()
      if opts.onClose then opts.onClose(f) end
    end
    if opts.closable then
      local x = W.Button(head, "x", "ghost", close)
      x:SetSize(22, 18)
      x:SetPoint("RIGHT", -4, 0)
      f.closeButton = x
    end

    Theme:Style(head, function(h)
      local w = window()
      h:ClearAllPoints()
      title:ClearAllPoints()
      if w and w.titleBar then
        -- Blizzard window: the title sits centered in the nine-slice's title bar.
        h:SetPoint("TOPLEFT", w.l, 0)
        h:SetPoint("TOPRIGHT", -(w.r + 22), 0)
        h:SetHeight(w.t)
        bg:Hide()
        line:Hide()
        gem:Hide()
        title:SetPoint("LEFT", h, "LEFT", 22, -1)
        title:SetPoint("RIGHT", h, "RIGHT", 0, -1)
        title:SetJustifyH("CENTER")
      else
        -- Textured frames (dialog borders, nine-slice layouts) need the title bar inside their art.
        local inset = w and w.t or Theme:FrameInset(kind)
        local filled, showGem = Theme:Chrome("header"), Theme:Chrome("gem")
        h:SetPoint("TOPLEFT", inset, -inset)
        h:SetPoint("TOPRIGHT", -inset, -inset)
        h:SetHeight(Theme:M("titlebar"))
        bg:SetShown(filled)
        line:SetShown(filled)
        gem:SetShown(showGem)
        gem:ClearAllPoints()
        gem:SetPoint("LEFT", h, "LEFT", Theme:M("pad"), 0)
        if showGem then
          title:SetPoint("LEFT", gem, "RIGHT", 8, 0)
        else
          title:SetPoint("LEFT", h, "LEFT", Theme:M("pad"), 0)
        end
        title:SetPoint("RIGHT", h, "RIGHT", -34, 0)
        title:SetJustifyH("LEFT")
      end
      if opts.closable then
        -- Blizzard's close button with Blizzard's window; ours otherwise.
        local bar = w and w.titleBar and w or nil
        if bar and not f.blizzardClose and not f._noBlizzardClose then
          local ok, b = pcall(CreateFrame, "Button", nil, f, "UIPanelCloseButton")
          if ok and b then
            b:SetScript("OnClick", close)
            f.blizzardClose = b
          else
            f._noBlizzardClose = true
          end
        end
        local blizzard = bar and f.blizzardClose
        if blizzard then
          blizzard:ClearAllPoints()
          blizzard:SetPoint("TOPRIGHT", bar.closeX, bar.closeY)
          blizzard:SetFrameLevel(f:GetFrameLevel() + 20)
        end
        if f.blizzardClose then f.blizzardClose:SetShown(blizzard and true or false) end
        f.closeButton:SetShown(not blizzard)
      end
    end)
    title:SetText(opts.title or "")
    if opts.movable then
      f:SetMovable(true)
      head:EnableMouse(true)
      head:RegisterForDrag("LeftButton")
      head:SetScript("OnDragStart", function() f:StartMoving() end)
      head:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        if opts.onMoved then opts.onMoved(f) end
      end)
    end
  end

  local body = CreateFrame("Frame", nil, f)
  f.body = body
  Theme:Style(body, function(b)
    local pad = Theme:M("pad")
    local w = window()
    b:ClearAllPoints()
    if w and w.titleBar then
      b:SetPoint("TOPLEFT", f, "TOPLEFT", w.l + pad, -(w.t + pad))
      b:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -(w.r + pad), w.b + pad)
      return
    end
    local inset = w and w.l or Theme:FrameInset(kind)
    local edge = pad + inset - 1
    if f.head then
      b:SetPoint("TOPLEFT", f.head, "BOTTOMLEFT", pad - 1, -pad)
    else
      b:SetPoint("TOPLEFT", f, "TOPLEFT", edge, -edge)
    end
    b:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -edge, edge)
  end)

  -- A size change across the size the layout needs (a menu given more rows, a panel sized after it was made)
  -- switches between the layout and the plain frame: every part that asks window() is styled again.
  f:HookScript("OnSizeChanged", function()
    if (window() ~= nil) == (f._ksWindow ~= nil) then return end
    local parts = { f, shadow, art, body }
    if f.head then parts[#parts + 1] = f.head end
    for _, part in ipairs(parts) do Theme:Restyle(part) end
  end)

  function f:SetTitle(text) if self.title then self.title:SetText(text) end end
  return f
end

-- Blizzard controls -------------------------------------------------------------------------------------
-- With Theme:Controls() == "blizzard", widgets are built from the game's own templates (the options window's
-- look), the same ones Questie's options use on this client: UIPanelButtonTemplate, SettingsCheckboxTemplate,
-- OptionsSliderTemplate with the Minimal_SliderBar atlases, InputBoxTemplate, WowStyle1DropdownTemplate.
-- Each keeps the methods Keystone's pages call; a template that's missing falls back to Keystone's widget.
local function native() return Theme:Controls() == "blizzard" end
W.IsNative = native

local function tryCreate(objectType, parent, template)
  local ok, f = pcall(CreateFrame, objectType, nil, parent, template)
  if ok then return f end
end

local function hasAtlas(name)
  return C_Texture ~= nil and C_Texture.GetAtlasInfo ~= nil and C_Texture.GetAtlasInfo(name) ~= nil
end

local function nativeButton(parent, text, kind, onClick)
  local b = tryCreate("Button", parent, "UIPanelButtonTemplate")
  if not b then return nil end
  b._native, b.kind, b.minWidth = true, kind or "default", 0
  b:SetHeight(22)
  function b:Refresh() end
  -- The template's font is the game's own, which Keystone's font scale doesn't change: nothing to measure again.
  function b:Remeasure() end
  function b:SetLabel(t)
    self:SetText(t or "")
    self.label = self:GetFontString()
    local w = self.GetTextWidth and self:GetTextWidth() or (self.label and self.label:GetStringWidth()) or 40
    self:SetWidth(math_max(self.minWidth, w + 26))
  end
  function b:SetSelected(on)
    self.selected = on and true or false
    if on then self:LockHighlight() else self:UnlockHighlight() end
  end
  function b:SetLoading(on)
    if on then
      self._idleText = self:GetText()
      self:SetText("...")
      self:Disable()
    else
      self:SetText(self._idleText or self:GetText() or "")
      self:Enable()
    end
  end
  b:SetScript("OnClick", function(self, button) if onClick then onClick(self, button) end end)
  b:SetLabel(text)
  return b
end

-- Button --------------------------------------------------------------------------------------------
-- kind: "default" | "primary" | "ghost" | "danger"
-- keystoneOnly: always Keystone's button (the fallback dropdown is built on one).
function W.Button(parent, text, kind, onClick, keystoneOnly)
  -- Ghost buttons (tabs, close, "+N more") stay Keystone's: Blizzard has no quiet button.
  if kind ~= "ghost" and not keystoneOnly and native() then
    local nb = nativeButton(parent, text, kind, onClick)
    if nb then return nb end
  end
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  b.kind = kind or "default"
  b:SetMotionScriptsWhileDisabled(true)
  b.label = W.Text(b, "body", b.kind == "primary" and "textInverse" or "text")
  b.label:SetPoint("CENTER", 0, 0)
  b.minWidth = 0

  function b:Refresh()
    local enabled = self:IsEnabled()
    local bg, border, alpha
    if self.kind == "primary" then
      bg = (self.hover and enabled) and "accentHover" or "accent"
      border = "accent"
    elseif self.kind == "ghost" then
      bg = (self.hover and enabled) and "surface3" or "transparent"
      border = nil
    elseif self.kind == "danger" then
      bg = (self.hover and enabled) and "surface4" or "surface3"
      border = "danger"
    else
      bg = ((self.hover or self.pressed) and enabled) and "surface4" or "surface3"
      border = "borderStrong"
    end
    if self.selected then bg, border = "accentMuted", "accent" end
    W.Backdrop(self, bg, border, alpha)
    self:SetAlpha(enabled and 1 or DISABLED_ALPHA)
    self.label:ClearAllPoints()
    self.label:SetPoint("CENTER", 0, (self.pressed and enabled) and -1 or 0)
    if self.kind == "primary" and not self.selected then
      W.SetTextColor(self.label, "textInverse")
    elseif self.kind == "ghost" and not self.selected then
      W.SetTextColor(self.label, self.hover and "text" or "text2")
    else
      W.SetTextColor(self.label, self.kind == "danger" and "danger" or "text")
    end
  end

  -- The width follows the label (SetLabel, and again on every restyle, since a new font or font scale changes
  -- the label's width) unless the caller set one after the label (close button, a dropdown): that one is kept.
  local rawSetHeight, rawSetSize, rawSetWidth = b.SetHeight, b.SetSize, b.SetWidth
  function b:Remeasure()
    if self.fixedWidth then return end
    -- In a theme change the label's own restyle may not have run yet: measure it in the new font.
    W.ApplyFont(self.label, self.label._role)
    rawSetWidth(self, math_max(self.minWidth, self.label:GetStringWidth() + 20))
  end
  function b:SetLabel(t)
    self.label:SetText(t or "")
    self.fixedWidth = nil
    self:Remeasure()
  end

  function b:SetSelected(on)
    self.selected = on and true or false
    self:Refresh()
  end

  function b:SetLoading(on)
    self.loading = on
    if on then
      if not self.dots then
        self.dots = W.Text(self, "body", self.kind == "primary" and "textInverse" or "text2")
        self.dots:SetPoint("CENTER")
        self.dots:SetText("...")
        local ag = self.dots:CreateAnimationGroup()
        ag:SetLooping("BOUNCE")
        local a = ag:CreateAnimation("Alpha")
        a:SetFromAlpha(1)
        a:SetToAlpha(0.25)
        a:SetDuration(0.45)
        self.dotsAnim = ag
      end
      self.label:SetAlpha(0)
      self.dots:Show()
      self.dotsAnim:Play()
      self:Disable()
    else
      self.label:SetAlpha(1)
      if self.dots then self.dots:Hide() self.dotsAnim:Stop() end
      self:Enable()
    end
    self:Refresh()
  end

  b:SetScript("OnEnter", function(self) self.hover = true self:Refresh() end)
  b:SetScript("OnLeave", function(self) self.hover = false self.pressed = false self:Refresh() end)
  b:SetScript("OnMouseDown", function(self) self.pressed = true self:Refresh() end)
  b:SetScript("OnMouseUp", function(self) self.pressed = false self:Refresh() end)
  b:SetScript("OnEnable", function(self) self:Refresh() end)
  b:SetScript("OnDisable", function(self) self:Refresh() end)
  b:SetScript("OnClick", function(self, button)
    if ns.Theme:UI().sound and ns.Theme:Intensity() == "expressive" then Media:Play("click") end
    if onClick then onClick(self, button) end
  end)
  -- The height follows the theme's row metric unless the caller sets one (close button, small Reset, segment
  -- tabs): that height is kept through restyles.
  function b:SetHeight(h) self.fixedHeight = h rawSetHeight(self, h) end
  function b:SetWidth(w) self.fixedWidth = w rawSetWidth(self, w) end
  function b:SetSize(w, h) self.fixedWidth, self.fixedHeight = w, h rawSetSize(self, w, h) end
  Theme:Style(b, function(o)
    rawSetHeight(o, o.fixedHeight or Theme:M("row"))
    o:Remeasure()
    o:Refresh()
  end)
  b:SetLabel(text)
  return b
end

-- Toggle ----------------------------------------------------------------------------------------------
-- onChange(checked, toggle) runs after a click; t:SetOnChange(fn) replaces it. (A Blizzard checkbox flips
-- itself before its click handler runs, so pages never flip toggles by hand.) SetValue/GetValue take and give
-- true or false; SetChecked/GetChecked, the game's names for a checkbox, do the same.
function W.Toggle(parent, onChange)
  if native() then
    local c = tryCreate("CheckButton", parent, "SettingsCheckboxTemplate") or tryCreate("CheckButton", parent, "UICheckButtonTemplate")
    if c then
      c._native, c._onChange = true, onChange
      local rawGet, rawSet = c.GetChecked, c.SetChecked
      function c:GetValue() return rawGet(self) and true or false end
      function c:SetValue(v) rawSet(self, v and true or false) end
      c.GetChecked, c.SetChecked = c.GetValue, c.SetValue
      function c:Refresh() end
      function c:SetOnChange(fn) self._onChange = fn end
      c:SetScript("OnClick", function(self)
        if self._onChange then self._onChange(self:GetValue(), self) end
      end)
      return c
    end
  end
  local t = CreateFrame("Button", nil, parent, "BackdropTemplate")
  t._onChange = onChange
  function t:SetOnChange(fn) self._onChange = fn end
  t:SetSize(30, 16)
  t:SetMotionScriptsWhileDisabled(true)
  local knob = W.Circle(t, 10, "text2", "OVERLAY")
  t.knob = knob
  t.checked = false
  function t:Refresh()
    local on = self.checked
    W.Backdrop(self, on and "accent" or "surface4", on and "accent" or "borderStrong", nil, "small")
    W.SetFill(knob, on and "textInverse" or "text2")
    knob:ClearAllPoints()
    if on then knob:SetPoint("RIGHT", -3, 0) else knob:SetPoint("LEFT", 3, 0) end
    self:SetAlpha(self:IsEnabled() and 1 or DISABLED_ALPHA)
  end
  function t:SetValue(v) self.checked = v and true or false self:Refresh() end
  function t:GetValue() return self.checked end
  t.SetChecked, t.GetChecked = t.SetValue, t.GetValue
  t:SetScript("OnClick", function(self)
    self:SetValue(not self.checked)
    if self._onChange then self._onChange(self.checked, self) end
  end)
  t:SetScript("OnEnable", function(self) self:Refresh() end)
  t:SetScript("OnDisable", function(self) self:Refresh() end)
  Theme:Style(t, function(o) o:Refresh() end)
  return t
end

-- Slider ------------------------------------------------------------------------------------------------
-- A disabled slider doesn't drag; the minimal atlases have no disabled art, so both families dim.
local function sliderSetEnabled(self, on)
  if on then self:Enable() else self:Disable() end
  self:SetAlpha(on and 1 or DISABLED_ALPHA)
end

-- SetValue shows a value without calling onChange (the frame's own SetValue fires OnValueChanged, which the
-- handlers below skip while silent); after() runs once it is shown. GetValue is the frame's own.
local function silentSetValue(s, after)
  local raw = s.SetValue
  function s:SetValue(v)
    self.silent = true
    raw(self, v)
    self.silent = false
    if after then after() end
  end
end

-- The options window's minimal slider: OptionsSliderTemplate without its labels and frame, redrawn with the
-- Minimal_SliderBar atlases (as Questie's options do on this client).
local function nativeSlider(parent, minV, maxV, step, onChange)
  if not hasAtlas("Minimal_SliderBar_Button") then return nil end
  local s = tryCreate("Slider", parent, "OptionsSliderTemplate")
  if not s then return nil end
  s._native = true
  s:SetOrientation("HORIZONTAL")
  s:SetMinMaxValues(minV, maxV)
  s:SetValueStep(step or 1)
  s:SetObeyStepOnDrag(true)
  s:SetHeight(16)
  for _, key in ipairs({ "Text", "Low", "High", "NineSlice" }) do
    if s[key] then s[key]:Hide() end
  end
  if s.SetBackdrop then pcall(s.SetBackdrop, s, nil) end
  local thumb = s:GetThumbTexture()
  if thumb then
    thumb:SetAtlas("Minimal_SliderBar_Button", true)
    thumb:SetSize(16, 16)
  end
  local left = s:CreateTexture(nil, "BACKGROUND")
  left:SetAtlas("Minimal_SliderBar_Left", true)
  left:SetPoint("LEFT", 0, 0)
  local right = s:CreateTexture(nil, "BACKGROUND")
  right:SetAtlas("Minimal_SliderBar_Right", true)
  right:SetPoint("RIGHT", 0, 0)
  local middle = s:CreateTexture(nil, "BACKGROUND")
  middle:SetAtlas("_Minimal_SliderBar_Middle", false)
  middle:SetPoint("LEFT", left, "RIGHT", 0, 0)
  middle:SetPoint("RIGHT", right, "LEFT", 0, 0)
  middle:SetHeight(left:GetHeight())
  s:SetScript("OnValueChanged", function(self, value, userInput)
    if userInput ~= false and not self.silent and onChange then onChange(value, self) end
  end)
  silentSetValue(s)
  s.SetEnabled = sliderSetEnabled
  return s
end

function W.Slider(parent, minV, maxV, step, onChange)
  if native() then
    local ns_ = nativeSlider(parent, minV, maxV, step, onChange)
    if ns_ then return ns_ end
  end
  local s = CreateFrame("Slider", nil, parent)
  s:SetOrientation("HORIZONTAL")
  s:SetHeight(16)
  s:SetMinMaxValues(minV, maxV)
  s:SetValueStep(step or 1)
  s:SetObeyStepOnDrag(true)
  s:SetHitRectInsets(0, 0, -4, -4)
  local track = W.Fill(s, "surface4", "BACKGROUND")
  track:SetHeight(4)
  track:SetPoint("LEFT")
  track:SetPoint("RIGHT")
  local fill = W.Fill(s, "accent", "ARTWORK")
  fill:SetHeight(4)
  fill:SetPoint("LEFT", track, "LEFT")
  local thumb = s:CreateTexture(nil, "OVERLAY")
  thumb:SetSize(12, 12)
  thumb:SetColorTexture(Theme:C("text"))
  local mask = s:CreateMaskTexture()
  mask:SetTexture(Media.CIRCLE_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  mask:SetAllPoints(thumb)
  thumb:AddMaskTexture(mask)
  s:SetThumbTexture(thumb)
  Theme:Style(thumb, function(o) o:SetColorTexture(Theme:C("text")) end)

  local function updateFill()
    local lo, hi = s:GetMinMaxValues()
    local w = s:GetWidth()
    local k = hi > lo and (s:GetValue() - lo) / (hi - lo) or 0
    fill:SetWidth(math_max(0.01, w * k))
  end
  s:SetScript("OnValueChanged", function(self, value, userInput)
    updateFill()
    if userInput ~= false and not self.silent and onChange then onChange(value, self) end
  end)
  s:SetScript("OnSizeChanged", updateFill)
  silentSetValue(s, updateFill)
  s.SetEnabled = sliderSetEnabled
  return s
end

-- EditBox -------------------------------------------------------------------------------------------------
-- opts: mono, onCommit(text), onChange(text), commitOnEnter (only Enter commits; clicking away doesn't)
-- Its colors follow the theme like every other widget's: Refresh paints them from the theme in effect, on every
-- theme change, focus change and SetInvalid.
function W.EditBox(parent, opts)
  opts = opts or {}
  local e = native() and tryCreate("EditBox", parent, "InputBoxTemplate")
  if e then
    -- Blizzard's input box draws its own dark frame on every theme: light text, the theme's danger color while
    -- the input is invalid.
    e._native = true
    e:SetHeight(22)
    function e:Refresh()
      if self.invalid then self:SetTextColor(Theme:C("danger")) else self:SetTextColor(1, 1, 1) end
    end
    Theme:Style(e, function(o) o:Refresh() end)
  else
    e = CreateFrame("EditBox", nil, parent, "BackdropTemplate")
    e:SetTextInsets(8, 8, 0, 0)
    e._role = opts.mono and "number" or "body"
    function e:Refresh()
      local border = self.invalid and "danger" or (self:HasFocus() and "accent" or "borderStrong")
      W.Backdrop(self, "surface3", border)
      self:SetTextColor(Theme:C("text"))
      if self.SetHighlightColor then self:SetHighlightColor(Theme:C("accent", 0.35)) end
    end
    Theme:Style(e, function(o)
      o:SetHeight(Theme:M("row"))
      W.ApplyFont(o, o._role)
      o:Refresh()
    end)
  end
  e:SetAutoFocus(false)
  function e:SetInvalid(on) self.invalid = on and true or false self:Refresh() end
  function e:SetValue(text) self:SetText(text ~= nil and tostring(text) or "") end
  function e:GetValue() return self:GetText() end
  e:SetScript("OnEditFocusGained", function(self) self.before = self:GetText() self:Refresh() end)
  e:SetScript("OnEditFocusLost", function(self)
    self:Refresh()
    if opts.onCommit and not opts.commitOnEnter and self:GetText() ~= self.before then opts.onCommit(self:GetText(), self) end
  end)
  e:SetScript("OnEnterPressed", function(self)
    if opts.onCommit and opts.commitOnEnter and self:GetText() ~= self.before then opts.onCommit(self:GetText(), self) end
    self:ClearFocus()
  end)
  e:SetScript("OnEscapePressed", function(self)
    if self.before then self:SetText(self.before) end
    self:ClearFocus()
  end)
  e:SetScript("OnTextChanged", function(self, user)
    if user and opts.onChange then opts.onChange(self:GetText(), self) end
  end)
  -- Disabled: no focus by click or keyboard (losing focus first commits what was typed, as clicking away does).
  function e:SetEnabled(on)
    on = on and true or false
    if not on and self:HasFocus() then self:ClearFocus() end
    if self.Enable then
      if on then self:Enable() else self:Disable() end
    end
    self:EnableMouse(on)
    self:SetAlpha(on and 1 or DISABLED_ALPHA)
  end
  return e
end

-- Color swatch --------------------------------------------------------------------------------------------
-- onChange(hex) runs for every color the picker shows (and with the old color when it is cancelled).
-- SetValue(hex)/GetValue(): the hex shown (RRGGBB, no #).
function W.ColorSwatch(parent, onChange)
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  b:SetSize(24, 16)
  local sw = b:CreateTexture(nil, "ARTWORK")
  sw:SetPoint("TOPLEFT", 1, -1)
  sw:SetPoint("BOTTOMRIGHT", -1, 1)
  W.Backdrop(b, "surface3", "borderStrong", nil, "small")
  function b:SetValue(hex)
    self.value = hex
    sw:SetColorTexture(Util.HexToRGB(hex or "FFFFFF"))
  end
  function b:GetValue() return self.value end
  -- SetEnabled is the button's own; the swatch shows it by dimming.
  b:SetScript("OnEnable", function(self) self:SetAlpha(1) end)
  b:SetScript("OnDisable", function(self) self:SetAlpha(DISABLED_ALPHA) end)
  local function pick(r, g, bb)
    local hex = Util.RGBToHex(r, g, bb)
    b:SetValue(hex)
    if onChange then onChange(hex) end
  end
  b:SetScript("OnClick", function(self)
    local r, g, bb = Util.HexToRGB(self.value or "FFFFFF")
    Compat.OpenColorPicker(r, g, bb, pick, pick)
  end)
  b:SetValue(nil)
  return b
end

-- Status dot ----------------------------------------------------------------------------------------------------
W.STATE_TOKENS = {
  active = "success", enabled = "success", disabled = "textMuted", inactive = "textMuted",
  suppressed = "warning", reload = "warning", blocked = "danger", failed = "danger", errored = "danger",
  working = "info",
}
W.STATE_LABELS = {
  active = "Enabled", disabled = "Disabled", inactive = "Inactive", suppressed = "Suppressed", reload = "Reload pending",
  blocked = "Blocked", failed = "Failed", errored = "Errored", working = "Working",
}

function W.Dot(parent, size)
  local holder = CreateFrame("Frame", nil, parent)
  holder:SetSize(size or 8, size or 8)
  local dot = W.Circle(holder, size or 8, "success", "ARTWORK")
  dot:SetPoint("CENTER")
  local ag = holder:CreateAnimationGroup()
  ag:SetLooping("BOUNCE")
  local a = ag:CreateAnimation("Alpha")
  a:SetFromAlpha(1)
  a:SetToAlpha(0.3)
  a:SetDuration(0.6)
  function holder:SetState(state)
    W.SetFill(dot, W.STATE_TOKENS[state] or "textMuted")
    dot:SetAlpha((state == "disabled" or state == "inactive") and 0.6 or 1)
    if state == "working" and not Theme:ReducedMotion() then ag:Play() else ag:Stop() end
  end
  return holder
end

-- Segmented control ---------------------------------------------------------------------------------------------
-- items = { {value=, text=} }; onSelect(value) after a click.
function W.Segmented(parent, items, onSelect)
  local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  W.Backdrop(f, "surface3", "borderStrong")
  f.buttons = {}
  for _, item in ipairs(items) do
    local b = W.Button(f, item.text, "ghost", function()
      f:SetValue(item.value)
      if onSelect then onSelect(item.value) end
    end)
    b.value = item.value
    f.buttons[#f.buttons + 1] = b
  end
  -- Placed here, now and after every theme change.
  Theme:Style(f, function(o)
    local h = Theme:M("row")
    o:SetHeight(h)
    local px = 2
    for _, b in ipairs(o.buttons) do
      -- The buttons' own restyle may run after this one: their widths for the new font first.
      b:Remeasure()
      b:SetHeight(h - 4)
      b:ClearAllPoints()
      b:SetPoint("LEFT", o, "LEFT", px, 0)
      px = px + b:GetWidth() + 2
    end
    o:SetWidth(px)
  end)
  function f:SetValue(value)
    self.value = value
    for _, b in ipairs(self.buttons) do b:SetSelected(b.value == value) end
  end
  function f:GetValue() return self.value end
  -- Same method as every other control: the choices don't take clicks, and the control dims.
  function f:SetEnabled(on)
    on = on and true or false
    for _, b in ipairs(self.buttons) do b:SetEnabled(on) end
    self:SetAlpha(on and 1 or DISABLED_ALPHA)
  end
  return f
end

-- Scroll area -------------------------------------------------------------------------------------------------------
function W.Scroll(parent)
  local sf = CreateFrame("ScrollFrame", nil, parent)
  local content = CreateFrame("Frame", nil, sf)
  content:SetSize(1, 1)
  sf:SetScrollChild(content)
  sf.content = content
  local thumb = W.Fill(sf, "borderStrong", "OVERLAY")
  thumb:SetWidth(3)
  function sf:UpdateThumb()
    local viewH, contentH = self:GetHeight(), content:GetHeight()
    if contentH <= viewH + 1 or viewH <= 0 then thumb:Hide() return end
    thumb:Show()
    local h = math_max(16, viewH * viewH / contentH)
    local maxScroll = contentH - viewH
    local y = (self:GetVerticalScroll() / maxScroll) * (viewH - h)
    thumb:SetHeight(h)
    thumb:ClearAllPoints()
    thumb:SetPoint("TOPRIGHT", self, "TOPRIGHT", 0, -y)
  end
  function sf:SetContentHeight(h)
    content:SetWidth(math_max(1, self:GetWidth()))
    content:SetHeight(math_max(1, h))
    local maxScroll = math_max(0, h - self:GetHeight())
    if self:GetVerticalScroll() > maxScroll then self:SetVerticalScroll(maxScroll) end
    self:UpdateThumb()
  end
  sf:EnableMouseWheel(true)
  sf:SetScript("OnMouseWheel", function(self, delta)
    local maxScroll = math_max(0, content:GetHeight() - self:GetHeight())
    self:SetVerticalScroll(Util.Clamp(self:GetVerticalScroll() - delta * 40, 0, maxScroll))
    self:UpdateThumb()
  end)
  sf:SetScript("OnSizeChanged", function(self, w)
    content:SetWidth(math_max(1, w))
    self:UpdateThumb()
  end)
  return sf
end

-- Dropdown + menu --------------------------------------------------------------------------------------------------------
local menu
local function getMenu()
  if menu then return menu end
  menu = W.Panel(UIParent, { name = "KeystoneMenu", title = false, width = 200, height = 100, strata = "FULLSCREEN_DIALOG" })
  menu:Hide()
  menu:EnableMouse(true)
  tinsert(UISpecialFrames, "KeystoneMenu")
  menu.scroll = W.Scroll(menu)
  menu.scroll:SetPoint("TOPLEFT", 4, -4)
  menu.scroll:SetPoint("BOTTOMRIGHT", -4, 4)
  menu.rows = {}
  pcall(menu.RegisterEvent, menu, "GLOBAL_MOUSE_DOWN")
  menu:SetScript("OnEvent", function(self)
    if self:IsShown() and not self:IsMouseOver() and not (self.owner and self.owner:IsMouseOver()) then self:Hide() end
  end)
  return menu
end

-- items = { {value=, text=, disabled=} }
function W.OpenMenu(owner, items, current, onPick)
  local m = getMenu()
  if m:IsShown() and m.owner == owner then m:Hide() return end
  m.owner = owner
  local rowH = Theme:M("row")
  local content = m.scroll.content
  for i, item in ipairs(items) do
    local row = m.rows[i]
    if not row then
      row = W.Button(content, "", "ghost")
      row.label:ClearAllPoints()
      row.label:SetPoint("LEFT", 8, 0)
      row.label:SetPoint("RIGHT", -8, 0)
      row.label:SetJustifyH("LEFT")
      m.rows[i] = row
    end
    row:SetLabel(item.text or tostring(item.value))
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 0, -(i - 1) * rowH)
    row:SetPoint("TOPRIGHT", -6, -(i - 1) * rowH)
    row:SetHeight(rowH)
    row:SetSelected(item.value == current)
    if item.disabled then row:Disable() else row:Enable() end
    row:SetScript("OnClick", function()
      m:Hide()
      onPick(item)
    end)
    row:Show()
  end
  for i = #items + 1, #m.rows do m.rows[i]:Hide() end
  local visible = math.min(#items, 12)
  m:SetWidth(math_max(owner:GetWidth(), 160))
  m:SetHeight(visible * rowH + 8)
  m:ClearAllPoints()
  m:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -2)
  m:Show()
  m.scroll:SetContentHeight(#items * rowH)
  m.scroll:SetVerticalScroll(0)
end

-- getItems() -> items; onSelect(value) after a pick. SetValue(value)/GetValue(): the value shown.
-- The options window's dropdown (WowStyle1DropdownTemplate, the modern menu with radio entries).
local function nativeDropdown(parent, getItems, onSelect)
  local d = tryCreate("DropdownButton", parent, "WowStyle1DropdownTemplate")
  if not d or not d.SetupMenu then return nil end
  d._native = true
  d:SetupMenu(function(_, root)
    local items = getItems()
    -- A long list scrolls (20 entries in view), as Keystone's own menu does past 12, instead of running off the screen.
    if #items > 20 and root.SetScrollMode then root:SetScrollMode(20 * 20) end
    for _, item in ipairs(items) do
      local value = item.value
      root:CreateRadio(item.text or tostring(value),
        function() return d.value == value end,
        function()
          d.value = value
          if onSelect then onSelect(value) end
        end, value)
    end
  end)
  -- Showing a stored value regenerates the menu so the button shows the matching entry's text.
  function d:SetValue(value)
    self.value = value
    if self.GenerateMenu then self:GenerateMenu() end
  end
  function d:GetValue() return self.value end
  function d:SetLabel() end
  function d:Refresh() end
  return d
end

function W.Dropdown(parent, getItems, onSelect)
  if native() then
    local nd = nativeDropdown(parent, getItems, onSelect)
    if nd then return nd end
  end
  local d = W.Button(parent, "", "default", nil, true)
  d.label:ClearAllPoints()
  d.label:SetPoint("LEFT", 8, 0)
  d.label:SetPoint("RIGHT", -22, 0)
  d.label:SetJustifyH("LEFT")
  local arrow = d:CreateTexture(nil, "OVERLAY")
  arrow:SetTexture(Media.ARROW)
  arrow:SetSize(12, 12)
  arrow:SetPoint("RIGHT", -6, 0)
  arrow:SetRotation(-math.pi / 2)
  arrow:SetDesaturated(true)
  Theme:Style(arrow, function(o) o:SetVertexColor(Theme:C("text2")) end)
  function d:SetLabel(t) self.label:SetText(t or "") end
  -- A dropdown's width is its caller's, not its label's.
  function d:Remeasure() end
  function d:SetValue(value)
    self.value = value
    for _, item in ipairs(getItems()) do
      if item.value == value then self.label:SetText(item.text or tostring(value)) return end
    end
    self.label:SetText(value ~= nil and tostring(value) or "")
  end
  function d:GetValue() return self.value end
  d:SetScript("OnClick", function(self)
    W.OpenMenu(self, getItems(), self.value, function(item)
      self:SetValue(item.value)
      if onSelect then onSelect(item.value) end
    end)
  end)
  return d
end

-- Status bar ------------------------------------------------------------------------------------------------------
-- Blizzard look (classic themes): the game's own status bar art, drawn as Bartender4 draws it and as
-- XPForever's Classic style uses it on this client. The fill stays a solid color (Blizzard's fill texture
-- leaves a dark, growing gap at the start), 3 px in from the frame's pointed ends.
W.BAR_ART = {
  frame = "UI-HUD-ExperienceBar-Frame",
  background = "UI-HUD-ExperienceBar-Background",
  prediction = "UI-HUD-ExperienceBar-Fill-Prediction",
  divider = "ui-hud-experiencebar-divider",
}
-- WoW: Forever's bar (as Bartender4 measures it): 17 px tall, 3 x 10 px dividers (20 segments there). The solid
-- fill sits in the dark track between the rails (about a fifth of the height each) and 3 px in from the
-- pointed ends; everything scales with the bar's height.
local BAR_ART_HEIGHT, BAR_END_INSET, BAR_RAIL = 17, 3, 0.2
local DIVIDER_W, DIVIDER_H = 3, 10

-- Looks (holder:SetLook): nil follows the theme (its "bar" frame style, or the Blizzard art when the theme asks for
-- it); "blizzard" is the game's bar art whatever the theme (the theme's frame when the client lacks it); "bronze" is
-- WoW: Forever's action-bar style drawn from color textures (edge rings from the outside in: a black line, two
-- pixels of bronze, a one pixel bevel, light top and left, dark bottom and right, then the dark track; the fill sits
-- inside, segment lines in bronze); "minimal" is the fill on a faint track, with no frame.
W.BAR_LOOKS = { blizzard = true, bronze = true, minimal = true }
W.BRONZE = {
  outer = { 0, 0, 0 }, edge = { 0.66, 0.49, 0.28 }, light = { 0.93, 0.78, 0.5 }, dark = { 0.24, 0.16, 0.08 },
  track = { 0.06, 0.05, 0.04, 0.95 }, pad = 4,
}
-- The rings from the outside in: the color's key in W.BRONZE, its inset in pixels, and a shift that moves only its top
-- left corner in (the dark ring shifted over the light one leaves the light on the top and left: the bevel).
local BRONZE_RINGS = { { "outer", 0 }, { "edge", 1 }, { "light", 3 }, { "dark", 3, 1 }, { "track", 4 } }
W.BRONZE_RINGS = BRONZE_RINGS

-- Bronze on any frame (a bar, a button, a cell, a square or round minimap): one texture per ring, drawn by
-- W.PlaceBronze. opts: round (each ring masked to a circle), track (false: no dark track ring, the frame's own content
-- fills the middle), parent (where the textures go; default the frame), layer (default BACKGROUND), sublevel (the
-- outer ring's; the others follow it; default -7). Returns the box: box:SetShown(on); box:SetTrackAlpha(alpha) colors
-- the track ring again at that opacity (nil: W.BRONZE.track's; colors only, nothing moves: fine in combat);
-- W.PlaceBronze(box, inset, px, opts) places and colors it again (after a size or scale change, it follows the frame
-- by its anchors anyway).
function W.BronzeBox(frame, opts)
  opts = opts or {}
  local parent = opts.parent or frame
  local box = { frame = frame, rings = {}, round = opts.round and true or false }
  local sub = opts.sublevel or -7
  for _, ring in ipairs(BRONZE_RINGS) do
    if ring[1] ~= "track" or opts.track ~= false then
      local t = parent:CreateTexture(nil, opts.layer or "BACKGROUND", nil, math.min(7, sub + #box.rings))
      if box.round then
        local mask = parent:CreateMaskTexture()
        mask:SetTexture(Media.CIRCLE_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(t)
        t:AddMaskTexture(mask)
      end
      box.rings[#box.rings + 1] = { tex = t, ring = ring }
    end
  end
  function box:SetShown(on)
    for _, r in ipairs(self.rings) do r.tex:SetShown(on and true or false) end
  end
  function box:SetTrackAlpha(alpha)
    self.trackAlpha = alpha
    local c = W.BRONZE.track
    for _, r in ipairs(self.rings) do
      if r.ring[1] == "track" then r.tex:SetColorTexture(c[1], c[2], c[3], alpha or c[4] or 1) end
    end
  end
  W.PlaceBronze(box, 0)
  return box
end

-- Places a bronze box's rings on its frame: inset moves them all in from the frame's edge (negative: out past it, as
-- round minimaps draw them around the map), px is the size of one of the rings' pixels (a button's scale). Both in
-- the frame's units; defaults 0 and 1. opts.trackAlpha: the track ring's opacity from now on (as box:SetTrackAlpha;
-- unset, the one set last, else W.BRONZE.track's).
function W.PlaceBronze(box, inset, px, opts)
  inset, px = inset or 0, px or 1
  if opts and opts.trackAlpha ~= nil then box.trackAlpha = opts.trackAlpha end
  local B = W.BRONZE
  for _, r in ipairs(box.rings) do
    local t, ring = r.tex, r.ring
    local c = B[ring[1]]
    local n, shift = (inset + ring[2]) * px, (ring[3] or 0) * px
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", box.frame, "TOPLEFT", n + shift, -(n + shift))
    t:SetPoint("BOTTOMRIGHT", box.frame, "BOTTOMRIGHT", -n, n)
    local a = c[4] or 1
    if ring[1] == "track" and box.trackAlpha ~= nil then a = box.trackAlpha end
    t:SetColorTexture(c[1], c[2], c[3], a)
  end
end

-- The mode a bar draws in for a look on this client: "blizzard", "bronze", "minimal" or "theme". Pure but for the
-- client checks passed in: themeBlizzard (the theme's bars wear the art), hasArt (the client has it).
function W.BarMode(look, themeBlizzard, hasArt)
  if look == "bronze" or look == "minimal" then return look end
  if (look == "blizzard" or (look == nil and themeBlizzard)) and hasArt then return "blizzard" end
  return "theme"
end

function W.StatusBar(parent)
  local holder = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  W.Backdrop(holder, "surface0", "borderSubtle", nil, "bar")
  local bar = CreateFrame("StatusBar", nil, holder)
  -- A texture from the start: the gloss and the spark anchor to the fill, and a bar without one has no fill to
  -- anchor to (the anchor then lands on the screen: a gloss over half of it, seen in-game 2026-11-25).
  bar:SetStatusBarTexture(WHITE)
  bar:SetMinMaxValues(0, 1)
  bar:SetValue(0)
  local artBg = holder:CreateTexture(nil, "BACKGROUND", nil, 1)
  artBg:SetAllPoints()
  -- Bronze rings (W.BronzeBox) and the minimal look's track, made the first time a look needs them.
  local bronze, faint
  -- The frame art goes over the fill: on a child frame above the bar.
  local over = CreateFrame("Frame", nil, holder)
  over:SetAllPoints()
  local artFrame = over:CreateTexture(nil, "OVERLAY")
  artFrame:SetAllPoints()
  -- Segment dividers (holder:SetSegments): Blizzard's divider art in the Blizzard look; elsewhere an
  -- "engraving" (dark line, light edge), subtle on the empty track and visible on colored fills; bronze in Bronze.
  holder.segments = 0
  holder.mode = "theme"
  local artDividers, lines = {}, {}
  local function layoutDividers()
    local w, h = holder:GetWidth(), holder:GetHeight()
    if not w or w <= 0 or not h or h <= 0 then return end
    local n = holder.segments or 0
    local blizzard = holder.mode == "blizzard" and hasAtlas(W.BAR_ART.divider)
    local bronze = holder.mode == "bronze"
    local scale = h / BAR_ART_HEIGHT
    for i = 1, math.max(n - 1, #artDividers, #lines) do
      local on = i < n
      local d = artDividers[i]
      if blizzard and on and not d then
        d = over:CreateTexture(nil, "OVERLAY", nil, 1)
        d:SetAtlas(W.BAR_ART.divider)
        artDividers[i] = d
      end
      if d then
        d:SetShown(blizzard and on)
        d:SetSize(math.max(1, DIVIDER_W * scale), math.max(1, DIVIDER_H * scale))
        d:ClearAllPoints()
        d:SetPoint("CENTER", holder, "LEFT", w * i / n, 0)
      end
      local l = lines[i]
      if not blizzard and on and not l then
        l = { dark = over:CreateTexture(nil, "OVERLAY"), light = over:CreateTexture(nil, "OVERLAY") }
        lines[i] = l
      end
      if l then
        if bronze then
          local B = W.BRONZE
          l.dark:SetColorTexture(B.dark[1], B.dark[2], B.dark[3], 1)
          l.light:SetColorTexture(B.edge[1], B.edge[2], B.edge[3], 0.9)
        else
          l.dark:SetColorTexture(0, 0, 0, 0.55)
          l.light:SetColorTexture(1, 1, 1, 0.12)
        end
        local x = bar:GetWidth() * i / math.max(n, 1)
        for k, tex in pairs({ l.dark, l.light }) do
          tex:SetShown(not blizzard and on)
          tex:SetWidth(1)
          tex:ClearAllPoints()
          tex:SetPoint("TOP", bar, "TOPLEFT", x + (k - 1), 0)
          tex:SetPoint("BOTTOM", bar, "BOTTOMLEFT", x + (k - 1), 0)
        end
      end
    end
  end
  -- Places the fill for the bar's current size (Blizzard look: inside the track, between the rails).
  local function layoutArt()
    if holder.mode == "blizzard" then
      local w, h = holder:GetWidth(), holder:GetHeight()
      if w and w > 0 and h and h > 0 then
        local rail = math.floor(h * BAR_RAIL + 0.5)
        bar:ClearAllPoints()
        bar:SetPoint("TOPLEFT", BAR_END_INSET, -rail)
        bar:SetPoint("BOTTOMRIGHT", -BAR_END_INSET, rail)
      end
    end
    layoutDividers()
  end
  holder:HookScript("OnSizeChanged", layoutArt)
  function holder:SetSegments(n)
    self.segments = n or 0
    layoutDividers()
  end
  local gloss = bar:CreateTexture(nil, "OVERLAY")
  gloss:SetColorTexture(1, 1, 1, 0.08)
  local spark = bar:CreateTexture(nil, "OVERLAY")
  spark:SetColorTexture(1, 1, 1, 0.55)
  spark:SetWidth(2)
  -- Gloss (the fill's top half) and spark (its right end) follow the fill; anchored again whenever the bar's
  -- texture changes, in case the client hands out a new fill texture.
  local function anchorToFill()
    local fill = bar:GetStatusBarTexture()
    gloss:ClearAllPoints()
    spark:ClearAllPoints()
    if not fill then
      gloss:Hide()
      spark:Hide()
      return
    end
    gloss:SetPoint("TOPLEFT", fill, "TOPLEFT")
    gloss:SetPoint("BOTTOMRIGHT", fill, "RIGHT")
    spark:SetPoint("TOP", fill, "TOPRIGHT")
    spark:SetPoint("BOTTOM", fill, "BOTTOMRIGHT")
  end
  anchorToFill()
  holder.bar, holder.spark = bar, spark

  -- The look in effect on this client (W.BarMode).
  function holder:LookMode()
    return W.BarMode(self.look, Theme:FrameStyle("bar").look == "blizzard",
      hasAtlas(W.BAR_ART.frame) and hasAtlas(W.BAR_ART.background))
  end
  -- True when the bar wears Blizzard's art now (its look or the theme asks for it, and the client has it).
  function holder:BlizzardLook() return self:LookMode() == "blizzard" end

  -- The fill's texture: the bar's own choice (Advanced), else the solid fill in Blizzard's art, else the theme's.
  local function fillTexture(o, mode)
    local chosen = o.texture and Media:Fetch("statusbar", o.texture)
    if chosen then return chosen end
    if mode == "blizzard" then return WHITE end
    return Theme:Texture("statusbar")
  end

  local function placeRings()
    if not bronze then bronze = W.BronzeBox(holder) else W.PlaceBronze(bronze, 0) end
  end

  -- Runs after the backdrop's own style (same object, registered later), and again on SetLook.
  local function restyle(o)
    local mode = o:LookMode()
    o.mode = mode
    o.blizzardOn = mode == "blizzard"
    o._ksNoBackdrop = mode ~= "theme"
    if o._ksStyle then backdropColors(o) end
    artBg:SetShown(mode == "blizzard")
    artFrame:SetShown(mode == "blizzard")
    if mode == "bronze" then placeRings() end
    if bronze then bronze:SetShown(mode == "bronze") end
    if mode == "minimal" and not faint then
      faint = holder:CreateTexture(nil, "BACKGROUND", nil, -8)
      faint:SetAllPoints()
    end
    if faint then
      faint:SetShown(mode == "minimal")
      faint:SetColorTexture(Theme:C("surface0", 0.5))
    end
    bar:ClearAllPoints()
    if mode == "blizzard" then
      artBg:SetAtlas(W.BAR_ART.background)
      artFrame:SetAtlas(W.BAR_ART.frame)
      over:SetFrameLevel(bar:GetFrameLevel() + 2)
      bar:SetPoint("TOPLEFT", BAR_END_INSET, 0)
      bar:SetPoint("BOTTOMRIGHT", -BAR_END_INSET, 0)
    elseif mode == "bronze" then
      local pad = W.BRONZE.pad
      over:SetFrameLevel(bar:GetFrameLevel() + 2)
      bar:SetPoint("TOPLEFT", pad, -pad)
      bar:SetPoint("BOTTOMRIGHT", -pad, pad)
    elseif mode == "minimal" then
      bar:SetAllPoints()
    else
      local i = Theme:FrameInset("bar") -- inside the bar frame's border (1 px for flat themes)
      bar:SetPoint("TOPLEFT", i, -i)
      bar:SetPoint("BOTTOMRIGHT", -i, i)
    end
    bar:SetStatusBarTexture(fillTexture(o, mode))
    layoutArt()
    anchorToFill()
    local hasFill = bar:GetStatusBarTexture() ~= nil
    gloss:SetShown(hasFill and (mode == "theme" or mode == "bronze"))
    spark:SetShown(hasFill)
    if o.colorToken then bar:SetStatusBarColor(Theme:C(o.colorToken)) elseif o.color then bar:SetStatusBarColor(unpack(o.color)) end
  end
  Theme:Style(holder, restyle)

  -- look: nil (the theme's), "blizzard", "bronze" or "minimal"; texture: a status bar texture's LibSharedMedia name
  -- for the fill (nil: the look's or the theme's).
  function holder:SetLook(look, texture)
    look = W.BAR_LOOKS[look] and look or nil
    if texture == "" then texture = nil end
    if self.look == look and self.texture == texture then return end
    self.look, self.texture = look, texture
    restyle(self)
  end
  holder.colorToken = "accent"
  function holder:SetColorToken(token) self.colorToken, self.color = token, nil bar:SetStatusBarColor(Theme:C(token)) end
  function holder:SetColor(r, g, b) self.colorToken, self.color = nil, { r, g, b } bar:SetStatusBarColor(r, g, b) end
  function holder:SetSmooth(value, duration)
    local from = bar:GetValue()
    Anim:Tween(bar, from, value, duration or Theme:Motion("slow"), function(v) bar:SetValue(v) end)
  end
  function holder:SetValueNow(value) Anim:Stop(bar) bar:SetValue(value) end
  return holder
end

-- Places, auras and the light under the mouse: shared by the elements that draw them ----------------------------------
-- The 3x3 place picker's values (widget = "spots", OptionsGen.SpotCells): K.Spots (Core/Util.lua, pure, there at a
-- plugin's file load), the eight outer cells and the element's own middle cell when given. A new list each call.
function W.SPOTS(middle) return ns.Util.Spots(middle) end

-- An aura icon's parts, made once as the client's aura container makes the icon (inside the container's
-- initializeFrame, before the game locks the icon away from addon code: nothing here reads an aura or a theme
-- binding). From the back: a dark edge (Edge), the icon cropped square (Icon), the dispel color the game paints by
-- the debuff's type (Dispel), the swipe in its own holder (CooldownHolder, Cooldown) so its alpha can hide it, and the
-- texts on holders above the swipe (TextHolder with Count, CountdownHolder with Countdown) in the number face.
-- style: edge (the dark edge in icon units, default 2), crop (default 0.08), dispel (true: the dispel texture),
-- count (true or a font size, default 14: the stack count), countdown (true or a font size, default 12: a time-left
-- text the caller fills), mouse (false: the icon takes no mouse; clicks and the tooltip stay the frame's).
-- Returns the button. The caller adds what only it has (SetTooltipAnchorPoint, SetCancelAuraButtons, its sizes).
function W.SetupAuraIcon(button, style)
  style = style or {}
  local edge, crop = style.edge or 2, style.crop or 0.08
  if style.mouse == false then button:EnableMouse(false) end
  button.Edge = button:CreateTexture(nil, "BACKGROUND")
  button.Edge:SetAllPoints()
  button.Edge:SetColorTexture(0, 0, 0, 0.9)
  button.Icon = button:CreateTexture(nil, "ARTWORK")
  button.Icon:SetPoint("TOPLEFT", edge, -edge)
  button.Icon:SetPoint("BOTTOMRIGHT", -edge, edge)
  button.Icon:SetTexCoord(crop, 1 - crop, crop, 1 - crop)
  if style.dispel and button.AddDispelTypeTexture then
    button.Dispel = button:CreateTexture(nil, "BORDER")
    button.Dispel:SetAllPoints()
    button.Dispel:SetTexture(WHITE)
    button.Dispel:Hide()
    local styles = Enum and Enum.CustomAuraButtonDispelTypeTextureStyle
    button:AddDispelTypeTexture(button.Dispel, {
      showWhenHarmful = true,
      showWithoutDispelType = true,
      style = styles and styles.PreserveAsset or nil,
    })
  end
  button.CooldownHolder = CreateFrame("Frame", nil, button)
  button.CooldownHolder:SetAllPoints(button.Icon)
  local cd = CreateFrame("Cooldown", nil, button.CooldownHolder, "CooldownFrameTemplate")
  cd:SetAllPoints()
  cd:SetReverse(true)
  cd:SetDrawEdge(false)
  cd:SetDrawBling(false)
  cd:SetHideCountdownNumbers(true)
  cd.noCooldownCount, cd.noOCC = true, true -- cooldown text addons: Keystone shows its own time left, or none
  button.Cooldown = cd
  if button.SetIcon then button:SetIcon(button.Icon) end
  if button.SetDurationCooldown then button:SetDurationCooldown(cd) end
  local level = cd:GetFrameLevel() + 1
  local path, flags = Theme:ElementFont("number", nil, true)
  if style.count then
    button.TextHolder = CreateFrame("Frame", nil, button)
    button.TextHolder:SetAllPoints()
    button.TextHolder:SetFrameLevel(level)
    button.Count = button.TextHolder:CreateFontString(nil, "OVERLAY")
    button.Count:SetPoint("BOTTOMRIGHT", -1, 2)
    button.Count:SetJustifyH("RIGHT")
    -- The font before the container sees the text: it sets the stack count as soon as it has the font string.
    button.Count:SetFont(path, type(style.count) == "number" and style.count or 14, flags)
    if button.SetApplicationCount then button:SetApplicationCount(button.Count) end
  end
  if style.countdown then
    button.CountdownHolder = CreateFrame("Frame", nil, button)
    button.CountdownHolder:SetAllPoints()
    button.CountdownHolder:SetFrameLevel(level)
    button.Countdown = button.CountdownHolder:CreateFontString(nil, "OVERLAY")
    button.Countdown:SetPoint("TOP", 0, -2)
    button.Countdown:SetFont(path, type(style.countdown) == "number" and style.countdown or 12, flags)
  end
  return button
end

-- The light under the mouse (K.Options.HoverLight): the frame lit from its top, fading out towards its bottom, added
-- to what is under it. Call it when the mouse comes (on = true) and goes (false), and again after the settings
-- changed. get(key) reads the plugin's values (the settings, or a store's); opts.prefix is the preset's prefix (its
-- keys are Presets.Keys("hover", prefix): hoverLight, hoverStrength, hoverColor by default), opts.parent the frame
-- the light is drawn on (default the frame itself: put it on a frame above the bars), opts.layer its layer (default
-- BACKGROUND, under that frame's texts). The strength is the gradient's own top alpha (a gradient sets the corner
-- colors, alpha included, so SetAlpha wouldn't dim it): a 0-1 share (a percent above 1 is read as one).
-- Returns the light (a texture), made on the first call.
function W.HoverLight(frame, get, on, opts)
  opts = opts or {}
  local light = frame._ksHoverLight
  if not light then
    light = (opts.parent or frame):CreateTexture(nil, opts.layer or "BACKGROUND")
    light:SetAllPoints(frame)
    light:SetTexture(WHITE)
    light:SetBlendMode("ADD")
    light:Hide()
    frame._ksHoverLight = light
  end
  local keys = ns.Presets.Keys("hover", opts.prefix or "hover")
  on = on and get(keys.on) ~= false
  if on then
    local strength = tonumber(get(keys.strength)) or 0.25
    if strength > 1 then strength = strength / 100 end
    strength = math.max(0, math.min(1, strength))
    local color = get(keys.color) or "FFFFFF"
    if light.strength ~= strength or light.color ~= color then
      light.strength, light.color = strength, color
      local r, g, b = Util.HexToRGB(color)
      if CreateColor and light.SetGradient then
        light:SetGradient("VERTICAL", CreateColor(r, g, b, 0), CreateColor(r, g, b, strength))
      else
        light:SetVertexColor(r, g, b, strength / 2) -- no gradients: an even light of the same total
      end
    end
  end
  light:SetShown(on and true or false)
  return light
end

-- Section label --------------------------------------------------------------------------------------------------------
function W.SectionLabel(parent, text)
  local fs = W.Text(parent, "small", "textMuted")
  fs:SetText(text and text:upper() or "")
  return fs
end

-- Section header: a title with a line running to the right, like the options window's sections.
-- Blizzard controls: GameFontNormalMed1 (gold) and the Options_HorizontalDivider atlas; else Keystone's.
-- W.SECTION_H is its height (an expander's too), for the pages that place one by hand.
W.SECTION_H = 26
function W.Section(parent, text)
  local h = CreateFrame("Frame", nil, parent)
  h:SetHeight(W.SECTION_H)
  local title, line
  if native() then
    title = h:CreateFontString(nil, "OVERLAY")
    if not pcall(title.SetFontObject, title, "GameFontNormalMed1") then title:SetFontObject("GameFontNormal") end
    line = h:CreateTexture(nil, "ARTWORK")
    if hasAtlas("Options_HorizontalDivider") then
      line:SetAtlas("Options_HorizontalDivider", true)
    else
      line:SetColorTexture(0.6, 0.5, 0.3, 0.6)
      line:SetHeight(1)
    end
  else
    title = W.Text(h, "title", "title")
    line = W.Fill(h, "borderSubtle", "ARTWORK")
    line:SetHeight(1)
  end
  title:SetPoint("LEFT", 0, 0)
  line:SetPoint("LEFT", title, "RIGHT", 10, 0)
  line:SetPoint("RIGHT", h, "RIGHT", 0, 0)
  h.title, h.line = title, line
  function h:SetText(t) self.title:SetText(t or "") end
  h:SetText(text)
  return h
end

-- Expander: a section header that opens and closes the content under it. onToggle(expanded).
function W.Expander(parent, text, onToggle)
  local b = CreateFrame("Button", nil, parent)
  b:SetHeight(W.SECTION_H)
  local arrow = b:CreateTexture(nil, "ARTWORK")
  arrow:SetTexture(Media.ARROW)
  arrow:SetSize(14, 14)
  arrow:SetPoint("LEFT", 0, 0)
  arrow:SetDesaturated(true)
  local section = W.Section(b, text)
  section:SetPoint("LEFT", arrow, "RIGHT", 4, 0)
  section:SetPoint("RIGHT", b, "RIGHT", 0, 0)
  local hint = W.Text(b, "small", "textMuted")
  hint:SetPoint("RIGHT", b, "RIGHT", 0, 0)
  b.arrow, b.section, b.hint = arrow, section, hint
  Theme:Style(arrow, function(o) o:SetVertexColor(Theme:C("text2")) end)
  function b:SetExpanded(on)
    self.expanded = on and true or false
    -- The chat expand arrow points right (the dropdown turns it -90 degrees to point down): right when
    -- closed, down when open.
    arrow:SetRotation(self.expanded and -math.pi / 2 or 0)
  end
  function b:SetText(t) section:SetText(t) end
  -- Short note at the right edge (e.g. "3 changed"); the divider line stops before it.
  function b:SetHint(t)
    hint:SetText(t or "")
    section.line:ClearAllPoints()
    section.line:SetPoint("LEFT", section.title, "RIGHT", 10, 0)
    section.line:SetPoint("RIGHT", hint, "LEFT", (t and t ~= "") and -10 or 0, 0)
  end
  b:SetScript("OnClick", function(self)
    self:SetExpanded(not self.expanded)
    if onToggle then onToggle(self.expanded) end
  end)
  b:SetExpanded(false)
  return b
end

-- Category list (the options window's left column): items = { {value, text} }, onSelect(value).
-- SetValue(value)/GetValue(): the entry selected. Entries are a row tall, in the density in effect.
-- The selected entry is marked with the options list's own art when the client has it.
function W.NavList(parent, items, onSelect, width)
  local f = CreateFrame("Frame", nil, parent)
  f:SetWidth(width or 160)
  f.buttons = {}
  local blizz = native()
  local activeAtlas = blizz and hasAtlas("Options_List_Active") and "Options_List_Active"
  local hoverAtlas = blizz and hasAtlas("Options_List_Hover") and "Options_List_Hover"
  for _, item in ipairs(items) do
    local b = CreateFrame("Button", nil, f)
    b.value = item.value
    local sel = b:CreateTexture(nil, "BACKGROUND")
    sel:SetAllPoints()
    if activeAtlas then sel:SetAtlas(activeAtlas) else W.SetFill(sel, "accentMuted") end
    sel:Hide()
    local hover = b:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    if hoverAtlas then hover:SetAtlas(hoverAtlas) else hover:SetColorTexture(1, 1, 1, 0.06) end
    local text
    if blizz then
      text = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    else
      text = W.Text(b, "body", "text2")
    end
    text:SetPoint("LEFT", 10, 0)
    text:SetPoint("RIGHT", -6, 0)
    text:SetJustifyH("LEFT")
    text:SetText(item.text)
    b.sel, b.text = sel, text
    b:SetScript("OnClick", function()
      f:SetValue(item.value)
      if onSelect then onSelect(item.value) end
    end)
    f.buttons[#f.buttons + 1] = b
  end
  Theme:Style(f, function(o)
    local h, y = Theme:M("row"), 0
    for _, b in ipairs(o.buttons) do
      b:SetHeight(h)
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", 0, -y)
      b:SetPoint("TOPRIGHT", 0, -y)
      y = y + h + 2
    end
    o:SetHeight(math_max(1, y))
  end)
  function f:GetValue() return self.value end
  function f:SetValue(value)
    self.value = value
    for _, b in ipairs(self.buttons) do
      local on = b.value == value
      b.sel:SetShown(on)
      if blizz then
        if on then b.text:SetFontObject("GameFontHighlight") else b.text:SetFontObject("GameFontNormal") end
      else
        W.SetTextColor(b.text, on and "text" or "text2")
      end
    end
  end
  return f
end

-- Keystone: widget kit. Every widget reads theme tokens and restyles itself on theme change.
local _, ns = ...
local Util, Compat, Theme, Media, Anim = ns.Util, ns.Compat, ns.Theme, ns.Media, ns.Anim
local W = {}
ns.Widgets = W

local WHITE = Media.WHITE
local math_max = math.max

-- Pixel snapping ------------------------------------------------------------------------------
function W.Px(frame, n)
  if PixelUtil and PixelUtil.GetNearestPixelSize and frame then
    return PixelUtil.GetNearestPixelSize(n, frame:GetEffectiveScale(), n)
  end
  return n
end

-- Text -------------------------------------------------------------------------------------------
function W.ApplyFont(fs, role)
  local path, size, flags = Theme:Font(role or fs._role or "body")
  fs:SetFont(path, size, flags)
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
  if o._ksArt then
    o:SetBackdropColor(0, 0, 0, 0) -- panel art covers the background
  elseif style.tintBg or transparent then
    o:SetBackdropColor(Theme:C(o._bg, o._bgAlpha))
  else
    -- Untinted art: show the texture's own colors, at the panel opacity when asked for.
    local a = o._bgAlpha == "panel" and (Theme:UI().alpha or 0.94) or (type(o._bgAlpha) == "number" and o._bgAlpha or 1)
    o:SetBackdropColor(1, 1, 1, a)
  end
  if not o._border then
    o:SetBackdropBorderColor(0, 0, 0, 0)
  elseif style.tintBorder then
    o:SetBackdropBorderColor(Theme:C(o._border))
  else
    o:SetBackdropBorderColor(1, 1, 1, 1)
  end
end

function W.Backdrop(f, bg, border, bgAlpha, kind)
  f._bg, f._border, f._bgAlpha = bg, border, bgAlpha
  f._kind = kind or f._kind or "control"
  if not f._ksBackdropStyled then
    f._ksBackdropStyled = true
    Theme:Style(f, function(o)
      o._ksStyle = Theme:FrameStyle(o._kind)
      o:SetBackdrop(backdropFor(o, o._ksStyle))
      backdropColors(o)
    end)
  else
    if kind and kind ~= f._ksStyleKind then
      f._ksStyle = Theme:FrameStyle(f._kind)
      f:SetBackdrop(backdropFor(f, f._ksStyle))
    end
    backdropColors(f)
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
function W.Tip(frame, title, text)
  frame._tipTitle, frame._tipText = title, text
  if frame._ksTip then return end
  frame._ksTip = true
  frame:HookScript("OnEnter", function(self)
    if not self._tipTitle then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(self._tipTitle, 1, 1, 1)
    if self._tipText and self._tipText ~= "" then GameTooltip:AddLine(self._tipText, 0.64, 0.66, 0.71, true) end
    GameTooltip:Show()
  end)
  frame:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

-- Panel -------------------------------------------------------------------------------------------
-- opts: name, title, width, height, strata, closable, movable, onMoved(frame), onClose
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
  Theme:Style(shadow, function(o) o:SetShown(Theme:Chrome("shadow")) end)

  local kind = opts.kind or "panel"
  f._panelKind = kind
  W.Backdrop(f, "surface1", "borderSubtle", "panel", kind)

  -- Panel art: a picture stretched inside the frame art (quest log paper, parchment, spellbook pages).
  local art = f:CreateTexture(nil, "BACKGROUND", nil, 7)
  f.art = art
  Theme:Style(art, function(o)
    local spec = kind == "panel" and Theme:PanelArt()
    local inset = Theme:FrameInset(kind)
    o:ClearAllPoints()
    o:SetPoint("TOPLEFT", inset, -inset)
    o:SetPoint("BOTTOMRIGHT", -inset, inset)
    local shown = spec and Media:ApplyArt(o, spec) or false
    if shown then
      o:SetVertexColor(1, 1, 1)
      o:SetAlpha(Theme:UI().alpha or 0.94)
    end
    o:SetShown(shown)
    if f._ksArt ~= shown then
      f._ksArt = shown
      if f._ksStyle then backdropColors(f) end
    end
  end)

  if opts.title ~= false then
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
    title:SetPoint("RIGHT", head, "RIGHT", -34, 0)
    title:SetJustifyH("LEFT")
    f.head, f.title, f.gem = head, title, gem
    Theme:Style(head, function(h)
      -- Textured frames (dialog borders) need the title bar inside their art.
      local inset = Theme:FrameInset(kind)
      local filled, showGem = Theme:Chrome("header"), Theme:Chrome("gem")
      h:ClearAllPoints()
      h:SetPoint("TOPLEFT", inset, -inset)
      h:SetPoint("TOPRIGHT", -inset, -inset)
      h:SetHeight(Theme:M("titlebar"))
      bg:SetShown(filled)
      line:SetShown(filled)
      gem:SetShown(showGem)
      gem:ClearAllPoints()
      gem:SetPoint("LEFT", h, "LEFT", Theme:M("pad"), 0)
      title:ClearAllPoints()
      if showGem then
        title:SetPoint("LEFT", gem, "RIGHT", 8, 0)
      else
        title:SetPoint("LEFT", h, "LEFT", Theme:M("pad"), 0)
      end
      title:SetPoint("RIGHT", h, "RIGHT", -34, 0)
    end)
    title:SetText(opts.title or "")
    if opts.closable then
      local close = W.Button(head, "x", "ghost", function()
        f:Hide()
        if opts.onClose then opts.onClose(f) end
      end)
      close:SetSize(22, 18)
      close:SetPoint("RIGHT", -4, 0)
      f.closeButton = close
    end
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
    local inset = Theme:FrameInset(kind)
    local edge = pad + inset - 1
    b:ClearAllPoints()
    if f.head then
      b:SetPoint("TOPLEFT", f.head, "BOTTOMLEFT", pad - 1, -pad)
    else
      b:SetPoint("TOPLEFT", f, "TOPLEFT", edge, -edge)
    end
    b:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -edge, edge)
  end)

  function f:SetTitle(text) if self.title then self.title:SetText(text) end end
  return f
end

-- Button --------------------------------------------------------------------------------------------
-- kind: "default" | "primary" | "ghost" | "danger"
function W.Button(parent, text, kind, onClick)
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
    self:SetAlpha(enabled and 1 or 0.4)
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

  function b:SetLabel(t)
    self.label:SetText(t or "")
    self:SetWidth(math_max(self.minWidth, self.label:GetStringWidth() + 20))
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
  Theme:Style(b, function(o)
    o:SetHeight(Theme:M("row"))
    o:Refresh()
  end)
  b:SetLabel(text)
  return b
end

-- Toggle ----------------------------------------------------------------------------------------------
function W.Toggle(parent, onChange)
  local t = CreateFrame("Button", nil, parent, "BackdropTemplate")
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
    self:SetAlpha(self:IsEnabled() and 1 or 0.4)
  end
  function t:SetChecked(v) self.checked = v and true or false self:Refresh() end
  function t:GetChecked() return self.checked end
  t:SetScript("OnClick", function(self)
    self:SetChecked(not self.checked)
    if onChange then onChange(self.checked, self) end
  end)
  t:SetScript("OnEnable", function(self) self:Refresh() end)
  t:SetScript("OnDisable", function(self) self:Refresh() end)
  Theme:Style(t, function(o) o:Refresh() end)
  return t
end

-- Slider ------------------------------------------------------------------------------------------------
function W.Slider(parent, minV, maxV, step, onChange)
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
  function s:SetValueSilent(v)
    self.silent = true
    self:SetValue(v)
    self.silent = false
    updateFill()
  end
  return s
end

-- EditBox -------------------------------------------------------------------------------------------------
-- opts: mono, onCommit(text), onChange(text)
function W.EditBox(parent, opts)
  opts = opts or {}
  local e = CreateFrame("EditBox", nil, parent, "BackdropTemplate")
  e:SetAutoFocus(false)
  e:SetTextInsets(8, 8, 0, 0)
  e._role = opts.mono and "number" or "body"
  function e:Refresh()
    local border = self.invalid and "danger" or (self:HasFocus() and "accent" or "borderStrong")
    W.Backdrop(self, "surface3", border)
  end
  function e:SetInvalid(on) self.invalid = on and true or false self:Refresh() end
  Theme:Style(e, function(o)
    o:SetHeight(Theme:M("row"))
    W.ApplyFont(o, o._role)
    o:SetTextColor(Theme:C("text"))
    o:Refresh()
  end)
  e:SetScript("OnEditFocusGained", function(self) self.before = self:GetText() self:Refresh() end)
  e:SetScript("OnEditFocusLost", function(self)
    self:Refresh()
    if opts.onCommit and self:GetText() ~= self.before then opts.onCommit(self:GetText(), self) end
  end)
  e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  e:SetScript("OnEscapePressed", function(self)
    if self.before then self:SetText(self.before) end
    self:ClearFocus()
  end)
  e:SetScript("OnTextChanged", function(self, user)
    if user and opts.onChange then opts.onChange(self:GetText(), self) end
  end)
  return e
end

-- Color swatch --------------------------------------------------------------------------------------------
function W.ColorSwatch(parent, getHex, setHex)
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  b:SetSize(24, 16)
  local sw = b:CreateTexture(nil, "ARTWORK")
  sw:SetPoint("TOPLEFT", 1, -1)
  sw:SetPoint("BOTTOMRIGHT", -1, 1)
  W.Backdrop(b, "surface3", "borderStrong", nil, "small")
  function b:Refresh() sw:SetColorTexture(Util.HexToRGB(getHex() or "FFFFFF")) end
  b:SetScript("OnClick", function()
    local r, g, bb = Util.HexToRGB(getHex() or "FFFFFF")
    Compat.OpenColorPicker(r, g, bb,
      function(nr, ng, nb) setHex(Util.RGBToHex(nr, ng, nb)) b:Refresh() end,
      function(cr, cg, cb) setHex(Util.RGBToHex(cr, cg, cb)) b:Refresh() end)
  end)
  b:Refresh()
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
-- items = { {value=, text=} }
function W.Segmented(parent, items, onSelect)
  local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  W.Backdrop(f, "surface3", "borderStrong")
  f.buttons = {}
  local x = 2
  for _, item in ipairs(items) do
    local b = W.Button(f, item.text, "ghost", function()
      f:SetSelected(item.value)
      if onSelect then onSelect(item.value) end
    end)
    b.value = item.value
    b:SetPoint("LEFT", f, "LEFT", x, 0)
    x = x + b:GetWidth() + 2
    f.buttons[#f.buttons + 1] = b
  end
  Theme:Style(f, function(o)
    local h = Theme:M("row")
    o:SetHeight(h)
    local px = 2
    for _, b in ipairs(o.buttons) do
      b:SetHeight(h - 4)
      b:ClearAllPoints()
      b:SetPoint("LEFT", o, "LEFT", px, 0)
      px = px + b:GetWidth() + 2
    end
    o:SetWidth(px)
  end)
  function f:SetSelected(value)
    self.value = value
    for _, b in ipairs(self.buttons) do b:SetSelected(b.value == value) end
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

-- getItems() -> items; onSelect(value)
function W.Dropdown(parent, getItems, onSelect)
  local d = W.Button(parent, "", "default")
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
  function d:SetValue(value)
    self.value = value
    for _, item in ipairs(getItems()) do
      if item.value == value then self.label:SetText(item.text or tostring(value)) return end
    end
    self.label:SetText(value ~= nil and tostring(value) or "")
  end
  d:SetScript("OnClick", function(self)
    W.OpenMenu(self, getItems(), self.value, function(item)
      self:SetValue(item.value)
      if onSelect then onSelect(item.value) end
    end)
  end)
  return d
end

-- Status bar ------------------------------------------------------------------------------------------------------
function W.StatusBar(parent)
  local holder = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  W.Backdrop(holder, "surface0", "borderSubtle", nil, "bar")
  local bar = CreateFrame("StatusBar", nil, holder)
  Theme:Style(bar, function(o)
    local i = Theme:FrameInset("bar") -- inside the bar frame's art (1 px for flat themes)
    o:ClearAllPoints()
    o:SetPoint("TOPLEFT", i, -i)
    o:SetPoint("BOTTOMRIGHT", -i, i)
  end)
  bar:SetMinMaxValues(0, 1)
  bar:SetValue(0)
  Theme:Style(bar, function(o) o:SetStatusBarTexture(Theme:Texture("statusbar")) end)
  local gloss = bar:CreateTexture(nil, "OVERLAY")
  gloss:SetPoint("TOPLEFT", bar:GetStatusBarTexture(), "TOPLEFT")
  gloss:SetPoint("BOTTOMRIGHT", bar:GetStatusBarTexture(), "RIGHT")
  gloss:SetColorTexture(1, 1, 1, 0.08)
  local spark = bar:CreateTexture(nil, "OVERLAY")
  spark:SetColorTexture(1, 1, 1, 0.55)
  spark:SetWidth(2)
  spark:SetPoint("TOP", bar:GetStatusBarTexture(), "TOPRIGHT")
  spark:SetPoint("BOTTOM", bar:GetStatusBarTexture(), "BOTTOMRIGHT")
  holder.bar, holder.spark = bar, spark
  holder.colorToken = "accent"
  function holder:SetColorToken(token) self.colorToken = token bar:SetStatusBarColor(Theme:C(token)) end
  function holder:SetColor(r, g, b) self.colorToken = nil bar:SetStatusBarColor(r, g, b) end
  function holder:SetSmooth(value, duration)
    local from = bar:GetValue()
    Anim:Tween(bar, from, value, duration or Theme:Motion("slow"), function(v) bar:SetValue(v) end)
  end
  function holder:SetValueNow(value) Anim:Stop(bar) bar:SetValue(value) end
  Theme:Style(holder, function(o) if o.colorToken then bar:SetStatusBarColor(Theme:C(o.colorToken)) end end)
  return holder
end

-- Section label --------------------------------------------------------------------------------------------------------
function W.SectionLabel(parent, text)
  local fs = W.Text(parent, "small", "textMuted")
  fs:SetText(text and text:upper() or "")
  return fs
end

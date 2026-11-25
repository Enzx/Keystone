-- Keystone: builds option pages from a plugin's declarative `options`.
local _, ns = ...
local Util, Theme, W, Settings, Registry, Feedback = ns.Util, ns.Theme, ns.Widgets, ns.Settings, ns.Registry, ns.Feedback
local OptionsGen = { pages = {} }
ns.OptionsGen = OptionsGen

local LABEL_W, CONTROL_X = 150, 160
-- Below this width the label column shrinks (the detail pane next to the plugin list can be narrow).
local WIDE = 460

local function makeRow(page, opt, pluginId, y)
  local rowH = Theme:M("row")
  local row = CreateFrame("Frame", nil, page)
  row:SetPoint("TOPLEFT", 0, -y)
  row:SetPoint("RIGHT", page, "RIGHT", 0, 0)
  row.opt = opt

  local label = W.Text(row, "body", "text2")
  label:SetPoint("TOPLEFT", 0, -(rowH / 2 - 6))
  label:SetWidth(LABEL_W)
  label:SetJustifyH("LEFT")
  label:SetText(opt.label or opt.key)
  if opt.scope == "character" or opt.scope == "global" then
    local badge = W.Text(row, "small", "textMuted")
    badge:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -2)
    badge:SetText(opt.scope == "character" and "THIS CHARACTER" or "ALL PROFILES")
  end

  local note = W.Text(row, "small", "textMuted")
  note:SetJustifyH("LEFT")
  local reset = W.Button(row, "Reset", "ghost", function() Settings:Set(pluginId, opt.key, nil) end)
  reset:SetHeight(16)
  local err = W.Text(row, "small", "danger")
  err:SetJustifyH("LEFT")
  err:Hide()

  local function set(value)
    local ok, msg = Settings:Set(pluginId, opt.key, value)
    if not ok then
      err:SetText("x " .. tostring(msg) .. " - not saved")
      err:Show()
      if row.control then Feedback:Error(row.control) end
      if row.control and row.control.SetInvalid then row.control:SetInvalid(true) end
    else
      err:Hide()
      if row.control and row.control.SetInvalid then row.control:SetInvalid(false) end
    end
  end

  local c
  local t = opt.type
  if t == "toggle" then
    c = W.Toggle(row, function(v) set(v) end)
    c:SetPoint("TOPLEFT", CONTROL_X, -(rowH - 16) / 2)
    function row:Load() c:SetChecked(Settings:Get(pluginId, opt.key)) end
  elseif t == "range" then
    c = W.Slider(row, opt.min or 0, opt.max or 100, opt.step or 1, function(v) set(v) end)
    c:SetPoint("TOPLEFT", CONTROL_X, -(rowH - 16) / 2)
    c:SetWidth(180)
    local val = W.Text(row, "number", "text")
    val:SetPoint("LEFT", c, "RIGHT", 10, 0)
    local fmt = (opt.step and opt.step < 1) and "%.2f" or "%d"
    c:HookScript("OnValueChanged", function(_, v) val:SetText(fmt:format(v)) end)
    function row:Load()
      local v = Settings:Get(pluginId, opt.key) or opt.min or 0
      c:SetValueSilent(v)
      val:SetText(fmt:format(v))
    end
  elseif t == "select" and opt.widget == "spots" then
    c = OptionsGen.Spots(row, opt, function(v) set(v) end)
    c:SetPoint("TOPLEFT", CONTROL_X, 0)
    row.controlH = c:GetHeight()
    function row:Load() c:SetValue(Settings:Get(pluginId, opt.key)) end
  elseif t == "select" or t == "media" then
    c = W.Dropdown(row, function() return Settings:Values(opt) end, function(v) set(v) end)
    c:SetPoint("TOPLEFT", CONTROL_X, 0)
    c:SetWidth(200)
    function row:Load() c:SetValue(Settings:Get(pluginId, opt.key)) end
  elseif t == "color" then
    c = W.ColorSwatch(row, function() return Settings:Get(pluginId, opt.key) end, function(hex) set(hex) end)
    c:SetPoint("TOPLEFT", CONTROL_X, -(rowH - 16) / 2)
    local hex = W.Text(row, "number", "text2")
    hex:SetPoint("LEFT", c, "RIGHT", 8, 0)
    function row:Load()
      c:Refresh()
      hex:SetText("#" .. tostring(Settings:Get(pluginId, opt.key) or ""))
    end
  elseif t == "text" then
    c = W.EditBox(row, { mono = opt.mono, onCommit = function(text) set(text) end })
    c:SetPoint("TOPLEFT", CONTROL_X, 0)
    c:SetWidth(opt.width or 240)
    function row:Load() c:SetText(tostring(Settings:Get(pluginId, opt.key) or "")) c:SetInvalid(false) end
  elseif t == "execute" then
    c = W.Button(row, opt.buttonText or opt.label or "Run", "default", function()
      local plugin = Registry.plugins[pluginId]
      if opt.func then ns.Guard:Try(plugin and plugin.ctx, "execute", opt.func, plugin and plugin.ctx) end
    end)
    c:SetPoint("TOPLEFT", CONTROL_X, 0)
    label:SetText("")
    function row:Load() end
  end
  row.control = c
  note:SetWordWrap(false)
  err:SetWordWrap(false)
  reset:SetPoint("LEFT", note, "RIGHT", 6, 0)
  err:SetPoint("TOPLEFT", note, "BOTTOMLEFT", 0, -3)

  -- Lays the row out for the page's width: the label column shrinks on narrow pages, and controls and
  -- notes stay inside the page (a note that still doesn't fit ends in "...").
  local controlY = select(5, c:GetPoint(1)) or 0
  local baseWidth = c:GetWidth()
  function row:Fit(width)
    if not width or width <= 0 then return end
    local x = width >= WIDE and CONTROL_X or math.max(104, math.floor(width * 0.36))
    label:SetWidth(x - 10)
    c:ClearAllPoints()
    c:SetPoint("TOPLEFT", x, controlY)
    if (t == "select" and opt.widget ~= "spots") or t == "media" or t == "text" or t == "range" then
      c:SetWidth(math.max(80, math.min(baseWidth, width - x - (t == "range" and 50 or 8))))
    end
    note:ClearAllPoints()
    note:SetPoint("TOPLEFT", x, -((self.controlH or rowH) + 3))
    self.noteMax = math.max(60, width - x - 60)
    err:SetWidth(math.max(60, width - x - 8))
    if self.noteText then
      note:SetWidth(math.max(20, math.min(note:GetStringWidth() + 2, self.noteMax)))
    end
  end

  function row:Refresh()
    if self.Load then self:Load() end
    if t == "execute" then note:SetText(opt.hint or "") reset:Hide() return end
    local inherited = Settings:IsInherited(pluginId, opt.key)
    local text
    if Settings:NeedsReload(pluginId, opt.key) then
      text = "Reload required to apply"
      W.SetTextColor(note, "warning")
    elseif inherited then
      text = opt.inheritLabel or (opt.theme and ("inherited from theme (" .. opt.theme .. ")")) or "default"
      W.SetTextColor(note, "textMuted")
    else
      text = "custom value"
      W.SetTextColor(note, "text2")
    end
    if opt.hint then text = text .. "  ·  " .. opt.hint end
    self.noteText = text
    note:SetWidth(2000)
    note:SetText(text)
    note:SetWidth(math.max(20, math.min(note:GetStringWidth() + 2, self.noteMax or 340)))
    reset:SetShown(not inherited)
  end

  local h = math.max(rowH, row.controlH or 0) + 18
  if opt.scope == "character" or opt.scope == "global" then h = math.max(h, rowH + 18) end
  row:SetHeight(h)
  return row, h + 8
end

-- Places around a frame as a 3x3 grid (the middle: the frame's own place). values: the option's, keyed tl, t, tr,
-- l, default, r, bl, b, br.
local SPOT_GRID = { "tl", "t", "tr", "l", "default", "r", "bl", "b", "br" }
function OptionsGen.Spots(parent, opt, onPick)
  local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  W.Backdrop(f, "surface1", "borderStrong")
  local bw, bh, gap, pad = 16, 9, 2, 3
  f:SetSize(pad * 2 + bw * 3 + gap * 2, pad * 2 + bh * 3 + gap * 2)
  local text = {}
  for _, v in ipairs(Settings:Values(opt)) do text[v.value] = v.text end
  f.cells = {}
  for i, value in ipairs(SPOT_GRID) do
    local b = CreateFrame("Button", nil, f)
    b:SetSize(bw, bh)
    b:SetPoint("TOPLEFT", pad + ((i - 1) % 3) * (bw + gap), -(pad + math.floor((i - 1) / 3) * (bh + gap)))
    b.fill = W.Fill(b, value == "default" and "surface2" or "surface3")
    b.fill:SetAllPoints()
    b.value = value
    b:SetScript("OnClick", function() f:SetValue(value) onPick(value) end)
    W.Tip(b, text[value] or value)
    f.cells[#f.cells + 1] = b
  end
  function f:SetValue(v)
    self.value = v
    for _, b in ipairs(self.cells) do
      W.SetFill(b.fill, b.value == v and "accent" or (b.value == "default" and "surface2" or "surface3"))
    end
  end
  return f
end

-- An option page: rows for options (headers become section labels, hidden options are left out unless the
-- list is the plugin's own choice, see List). Refreshes itself when the plugin's settings change.
local function buildPage(parent, pluginId, options, showHidden)
  local page = CreateFrame("Frame", nil, parent)
  page:SetPoint("TOPLEFT")
  page:SetPoint("RIGHT")
  page.rows = {}
  local y = 0
  local function build(list)
    for _, opt in ipairs(list or {}) do
      if opt.hidden and not showHidden then
        -- shown by the plugin where it belongs (a frame's own settings)
      elseif opt.type == "group" or opt.type == "header" then
        local lbl = W.Section(page, opt.label or "")
        lbl:SetPoint("TOPLEFT", 0, -(y + 6))
        lbl:SetPoint("RIGHT", page, "RIGHT", -8, 0)
        y = y + 34
        if opt.type == "group" then build(opt.children) end
      elseif opt.key or opt.type == "execute" then
        opt.key = opt.key or ("_exec" .. #page.rows)
        local row, h = makeRow(page, opt, pluginId, y)
        page.rows[#page.rows + 1] = row
        y = y + h
      end
    end
  end
  build(options)
  page:SetHeight(math.max(1, y))
  function page:Fit()
    local w = self:GetWidth()
    for _, r in ipairs(self.rows) do r:Fit(w) end
  end
  function page:Refresh()
    self:Fit()
    for _, r in ipairs(self.rows) do r:Refresh() end
  end
  page:SetScript("OnSizeChanged", function(self) self:Fit() end)
  ns.Bus:Listen(nil, "KS_SETTING_CHANGED", function(_, id)
    if id == pluginId and page:IsVisible() then page:Refresh() end
  end)
  page:Refresh()
  return page
end

-- A page for a list of the plugin's options chosen by the plugin (hidden ones included): its settings for one
-- element, say. The caller keeps and reuses it.
function OptionsGen:List(parent, pluginId, options)
  return buildPage(parent, pluginId, options, true)
end

-- Build (once) and return the option page for a plugin, parented to `parent`.
-- Pages are cached per plugin and share one holder: only the requested one may stay shown, or two
-- plugins' settings draw on top of each other.
function OptionsGen:Page(parent, pluginId)
  for id, other in pairs(self.pages) do
    if id ~= pluginId and other:GetParent() == parent then other:Hide() end
  end
  local page = self.pages[pluginId]
  if page then
    page:SetParent(parent)
    page:Show()
    page:ClearAllPoints()
    page:SetPoint("TOPLEFT")
    page:SetPoint("RIGHT")
    page:Refresh()
    return page
  end
  page = buildPage(parent, pluginId, Settings:Options(pluginId), false)
  self.pages[pluginId] = page
  return page
end

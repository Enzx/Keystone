-- Keystone: builds option pages from a plugin's declarative `options`.
local _, ns = ...
local Theme, W, Settings, Registry, Feedback, Layout = ns.Theme, ns.Widgets, ns.Settings, ns.Registry, ns.Feedback, ns.Layout
local OptionsGen = { pages = {} }
ns.OptionsGen = OptionsGen

local LABEL_W, CONTROL_X = 150, 160
-- Below this width the label column shrinks (the detail pane next to the plugin list can be narrow).
local WIDE = 460
-- A section header: 26 px tall, 6 px below the row above it, in a 34 px step.
local HEADER_TOP, HEADER_STEP = 6, 34
-- Sections that start collapsed until the player opens them (DESIGN-LANGUAGE §9: Advanced is collapsed).
local COLLAPSED_FIRST = { Advanced = true }
-- "plugin.key" of options whose type no row can draw, so the warning is logged once.
local warnedType = {}

-- Page plan and sections (pure: plain tables in and out, so the specs can cover them) ------------------------

-- The page from top to bottom. Each entry is one of
--   { kind = "header", label }                 starts a section that runs to the next header
--   { kind = "group", label, depth, section, last }   last: index of the group's last entry
--   { kind = "row", opt, depth, section }
-- section is the index of the entry's header, nil before the first header (those rows always show); depth
-- counts the groups around an entry. Hidden options are left out unless showHidden, and so is a group with
-- nothing left to show.
function OptionsGen.Plan(options, showHidden)
  local plan, section = {}, nil
  local function add(list, depth)
    for _, opt in ipairs(list or {}) do
      if opt.hidden and not showHidden then
        -- shown by the plugin where it belongs (a frame's own settings)
      elseif opt.type == "header" then
        plan[#plan + 1] = { kind = "header", label = opt.label or "" }
        section = #plan
      elseif opt.type == "group" then
        local at = #plan + 1
        plan[at] = { kind = "group", label = opt.label or "", depth = depth, section = section }
        add(opt.children, depth + 1)
        if #plan == at then plan[at] = nil else plan[at].last = #plan end
      elseif opt.key or opt.type == "execute" then
        plan[#plan + 1] = { kind = "row", opt = opt, depth = depth, section = section }
      end
    end
  end
  add(options, 0)
  return plan
end

-- How many options in a section hold a value the player set (changed: key -> true).
function OptionsGen.SectionChanges(plan, section, changed)
  local n = 0
  for _, e in ipairs(plan) do
    if e.kind == "row" and e.section == section and e.opt.key and changed[e.opt.key] then n = n + 1 end
  end
  return n
end

-- Whether a section is open: the player's choice (stored: label -> open), else open unless it is one that
-- starts collapsed. collapsed: whether it starts collapsed, when the caller decides (nil: by its label).
function OptionsGen.SectionOpen(label, stored, collapsed)
  local v = stored and stored[label]
  if v ~= nil then return v end
  if collapsed == nil then collapsed = COLLAPSED_FIRST[label] end
  return not collapsed
end

-- Keeps a choice in stored only while it differs from the section's default, as the Appearance page keeps
-- its Advanced section (nothing stored for a page nobody changed).
function OptionsGen.RememberSection(stored, label, open, collapsed)
  if collapsed == nil then collapsed = COLLAPSED_FIRST[label] or false end
  if open == not collapsed then stored[label] = nil else stored[label] = open and true or false end
end

-- Section choices live in the profile's UI state (ui.sections[pluginId][label]), not in the plugin's settings:
-- they are how the page looks, not how the plugin behaves.
local function sectionChoices(pluginId)
  local ui = ns.Storage.profile and ns.Storage.profile.ui
  local all = ui and ui.sections
  return all and all[pluginId]
end

local function rememberSection(pluginId, label, open, collapsed)
  local ui = ns.Storage.profile and ns.Storage.profile.ui
  if not ui then return end
  ui.sections = ui.sections or {}
  local mine = ui.sections[pluginId] or {}
  ui.sections[pluginId] = mine
  OptionsGen.RememberSection(mine, label, open, collapsed)
  if next(mine) == nil then ui.sections[pluginId] = nil end
  if next(ui.sections) == nil then ui.sections = nil end
end

-- The Details section of the plugin detail pane (the resolver's explanation) is remembered like a section, per
-- plugin or adapter, and starts collapsed. It is kept under an id of its own (ui.sections["keystone.details"]
-- [nodeId]) so it can't meet a section of the same label on a plugin's page.
local DETAILS_ID = "keystone.details"
function OptionsGen:DetailsOpen(nodeId)
  return OptionsGen.SectionOpen(nodeId, sectionChoices(DETAILS_ID), true)
end
function OptionsGen:RememberDetails(nodeId, open)
  rememberSection(DETAILS_ID, nodeId, open, true)
end

-- Rows --------------------------------------------------------------------------------------------------------

-- A row for one option. depth: how many groups it sits in (its label is indented that much); the control column
-- stays where it is on every row. The page places the row (page:Layout) and reads row.step, its height plus the
-- gap below. Everything that follows the row metric is placed in row:SetMetrics, which the page calls again
-- when the density changes.
local function makeRow(page, opt, pluginId, depth)
  local rowH, indent, top = 0, 0, 0 -- set by row:SetMetrics
  local row = CreateFrame("Frame", nil, page)
  row.opt = opt

  local label = W.Text(row, "body", "text2")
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
    -- The error line under the note changes the row's height (a saved value also refreshes the page).
    row:Measure()
    page:Layout()
  end

  -- align: where the control sits in the row's first line ("center": a 16 px control centered on it, "label":
  -- text on the label's line, else at the top).
  local c, unsupported, align
  local t = opt.type
  if t == "toggle" then
    c = W.Toggle(row, function(v) set(v) end)
    align = "center"
    function row:Load() c:SetValue(Settings:Get(pluginId, opt.key)) end
  elseif t == "range" then
    c = W.Slider(row, opt.min or 0, opt.max or 100, opt.step or 1, function(v) set(v) end)
    align = "center"
    c:SetWidth(180)
    local val = W.Text(row, "number", "text")
    val:SetPoint("LEFT", c, "RIGHT", 10, 0)
    local fmt = (opt.step and opt.step < 1) and "%.2f" or "%d"
    c:HookScript("OnValueChanged", function(_, v) val:SetText(fmt:format(v)) end)
    function row:Load()
      local v = Settings:Get(pluginId, opt.key) or opt.min or 0
      c:SetValue(v)
      val:SetText(fmt:format(v))
    end
  elseif t == "select" and opt.widget == "spots" then
    c = OptionsGen.Spots(row, opt, function(v) set(v) end)
    row.controlH = c:GetHeight()
    function row:Load() c:SetValue(Settings:Get(pluginId, opt.key)) end
  elseif t == "select" or t == "media" then
    c = W.Dropdown(row, function() return Settings:Values(opt) end, function(v) set(v) end)
    c:SetWidth(200)
    function row:Load() c:SetValue(Settings:Get(pluginId, opt.key)) end
  elseif t == "color" then
    c = W.ColorSwatch(row, function(hex) set(hex) end)
    align = "center"
    local hex = W.Text(row, "number", "text2")
    hex:SetPoint("LEFT", c, "RIGHT", 8, 0)
    function row:Load()
      local v = Settings:Get(pluginId, opt.key)
      c:SetValue(v)
      hex:SetText("#" .. tostring(v or ""))
    end
  elseif t == "text" and opt.widget == "visibility" then
    -- Grows and shrinks with what the picker shows (the conditions, the custom rules box).
    c = OptionsGen.VisibilityPicker(row, opt, function(rule) set(rule) end, function()
      if row.SetControlHeight then row:SetControlHeight(c:GetHeight()) end
    end)
    row.controlH = c:GetHeight()
    function row:Load() c:SetValue(Settings:Get(pluginId, opt.key)) c:SetInvalid(false) end
  elseif t == "text" then
    c = W.EditBox(row, { mono = opt.mono, onCommit = function(text) set(text) end })
    c:SetWidth(opt.width or 240)
    function row:Load() c:SetValue(Settings:Get(pluginId, opt.key)) c:SetInvalid(false) end
  elseif t == "execute" then
    c = W.Button(row, opt.buttonText or opt.label or "Run", "default", function()
      local plugin = Registry.plugins[pluginId]
      if opt.func then ns.Guard:Try(plugin and plugin.ctx, "execute", opt.func, plugin and plugin.ctx) end
    end)
    label:SetText("")
    function row:Load() end
  else
    -- A type this page has no control for: the row says so, and the rest of the page still works.
    c = W.Text(row, "small", "textMuted")
    align = "label"
    c:SetText(("control type '%s' is not supported"):format(tostring(t)))
    function row:Load() end
    unsupported = true
    local wkey = pluginId .. "." .. tostring(opt.key)
    if not warnedType[wkey] then
      warnedType[wkey] = true
      ns.Telemetry:Log("WARN", pluginId, ("option %s has type '%s', which the options page can't show"):format(tostring(opt.key), tostring(t)))
    end
  end
  row.control = c
  -- The note wraps to as many lines as it needs; the row grows to hold it.
  note:SetWordWrap(true)
  err:SetWordWrap(true)
  err:SetPoint("TOPLEFT", note, "BOTTOMLEFT", 0, -3)

  -- Places what follows the row metric (the first line's height) and the indent (groups' indent follows pad
  -- and gap): the label, the control's height in the row, where the note starts. Fit then places them across.
  local controlY, controlX = 0, CONTROL_X
  local function placeNote()
    note:ClearAllPoints()
    note:SetPoint("TOPLEFT", controlX, -(top + 3))
  end
  function row:SetMetrics(indentUnit)
    rowH, indent = Theme:M("row"), depth * indentUnit
    top = math.max(rowH, self.controlH or 0)
    label:ClearAllPoints()
    label:SetPoint("TOPLEFT", indent, -(rowH / 2 - 6))
    label:SetWidth(LABEL_W - indent)
    controlY = (align == "center" and -(rowH - 16) / 2) or (align == "label" and -(rowH / 2 - 6)) or 0
    controlX = CONTROL_X
    c:ClearAllPoints()
    c:SetPoint("TOPLEFT", controlX, controlY)
    placeNote()
    self.measured = nil
  end

  -- A control whose height changes (the visibility picker) moves the note and grows the row.
  function row:SetControlHeight(h)
    self.controlH = h
    if rowH == 0 then return end -- not placed yet: SetMetrics reads it
    top = math.max(rowH, h)
    placeNote()
    self.measured = nil
    self:Measure()
    page:Layout()
  end

  -- Lays the row out for the page's width: the label column shrinks on narrow pages, and controls and
  -- notes stay inside the page.
  local baseWidth = c:GetWidth()
  local stretches = (t == "select" and opt.widget ~= "spots") or t == "media" or (t == "text" and opt.widget == nil)
    or t == "range"
  function row:Fit(width)
    if not width or width <= 0 then return end
    local x = width >= WIDE and CONTROL_X or math.max(104, math.floor(width * 0.36))
    controlX = x
    label:SetWidth(math.max(20, x - 10 - indent))
    c:ClearAllPoints()
    c:SetPoint("TOPLEFT", x, controlY)
    if stretches then
      c:SetWidth(math.max(80, math.min(baseWidth, width - x - (t == "range" and 50 or 8))))
    elseif c.Fit then
      c:Fit(math.max(160, width - x - 8))
    end
    placeNote()
    self.noteMax = math.max(60, width - x - 60)
    err:SetWidth(math.max(60, width - x - 8))
    self:Measure()
  end

  -- Sizes the note to its text (up to the room it has, wrapping beyond that) and the row to the note and the
  -- error line. A row whose note is one line keeps the height rows always had.
  function row:Measure()
    local text, maxW = note:GetText() or "", self.noteMax or 340
    local errText = err:IsShown() and (err:GetText() or "") or ""
    local key = maxW .. "|" .. text .. "|" .. errText
    if self.measured == key then return end
    self.measured = key
    note:SetWidth(2000)
    local oneLine = note:GetStringHeight()
    note:SetWidth(math.max(20, math.min(note:GetStringWidth() + 2, maxW)))
    local extra = math.max(0, note:GetStringHeight() - oneLine)
    if errText ~= "" then extra = extra + 3 + err:GetStringHeight() end
    -- Reset stays beside the note's first line.
    reset:ClearAllPoints()
    reset:SetPoint("LEFT", note, "TOPRIGHT", 6, -oneLine / 2)
    local h = top + 18 + extra
    self:SetHeight(h)
    self.step = h + 8
  end

  function row:Refresh()
    if self.Load then self:Load() end
    -- An option another one switches off: muted, its control inert, and the reason (if any) as its hint.
    local off, reason = Settings:IsDisabled(pluginId, opt)
    if c.SetEnabled then c:SetEnabled(not off) end
    W.SetTextColor(label, off and "textMuted" or "text2")
    local hint = (off and reason) or opt.hint
    local text
    if t == "execute" or unsupported then
      text = hint or ""
      reset:Hide()
    else
      local inherited = Settings:IsInherited(pluginId, opt.key)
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
      if hint then text = text .. "  ·  " .. hint end
      reset:SetShown(not inherited)
      reset:SetEnabled(not off)
    end
    note:SetText(text)
    self:Measure()
  end

  return row
end

-- Places as a 3x3 grid: around a frame, or on an icon. The option's values are keyed tl, t, tr, l, r, bl, b, br
-- for the eight outer cells; the middle cell is its one value that is none of those (the frame's own place, a
-- panel of its own, the icon's middle). A cell the option has no value for is drawn faint and takes no click. The
-- name of the place picked stands beside the grid.
local SPOT_GRID = { "tl", "t", "tr", "l", false, "r", "bl", "b", "br" }
local SPOT_KEYS = {}
for _, k in ipairs(SPOT_GRID) do if k then SPOT_KEYS[k] = true end end

-- The grid's cells for a list of values ({ value, text }): nine of { value, text } in grid order, false for a cell
-- without a value.
function OptionsGen.SpotCells(values)
  local text, middle = {}, nil
  for _, v in ipairs(values) do
    text[v.value] = v.text
    if not SPOT_KEYS[v.value] and middle == nil then middle = v.value end
  end
  local cells = {}
  for i, key in ipairs(SPOT_GRID) do
    local value = key or middle
    cells[i] = (value ~= nil and text[value] ~= nil) and { value = value, text = text[value], middle = not key } or false
  end
  return cells
end

function OptionsGen.Spots(parent, opt, onPick)
  local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  W.Backdrop(f, "surface1", "borderStrong")
  local bw, bh, gap, pad = 16, 9, 2, 3
  f:SetSize(pad * 2 + bw * 3 + gap * 2, pad * 2 + bh * 3 + gap * 2)
  f.caption = W.Text(f, "small", "text2")
  f.caption:SetPoint("LEFT", f, "RIGHT", 8, 0)
  f.cells = {}
  for i, cell in ipairs(OptionsGen.SpotCells(Settings:Values(opt))) do
    local b = CreateFrame("Button", nil, f)
    b:SetSize(bw, bh)
    b:SetPoint("TOPLEFT", pad + ((i - 1) % 3) * (bw + gap), -(pad + math.floor((i - 1) / 3) * (bh + gap)))
    b.rest = cell and (cell.middle and "surface2" or "surface3") or "surface1"
    b.fill = W.Fill(b, b.rest)
    b.fill:SetAllPoints()
    if cell then
      b.value, b.text = cell.value, cell.text
      b:SetScript("OnClick", function() f:SetValue(cell.value) onPick(cell.value) end)
      W.Tip(b, cell.text)
    else
      b:EnableMouse(false)
    end
    f.cells[#f.cells + 1] = b
  end
  function f:SetValue(v)
    self.value = v
    local name = ""
    for _, b in ipairs(self.cells) do
      local picked = b.value ~= nil and b.value == v
      if picked then name = b.text or "" end
      W.SetFill(b.fill, picked and "accent" or b.rest)
    end
    self.caption:SetText(name)
  end
  function f:GetValue() return self.value end
  -- Same method as every other control: disabled cells don't take clicks, and the grid dims.
  function f:SetEnabled(on)
    on = on and true or false
    for _, b in ipairs(self.cells) do if b.value ~= nil then b:SetEnabled(on) end end
    self:SetAlpha(on and 1 or W.DISABLED_ALPHA)
  end
  return f
end

-- The visibility picker: the row of a rule-text option with widget = "visibility" (K.Options.Visibility). The
-- rule string is still what is stored; Layout.VisibilityPick and Layout.VisibilityRule map it to what the picker
-- shows and back. First line: the "Show" choice and Fade when idle; under it the conditions as checkboxes (for
-- Always only while Fade when idle is on: they keep the element at full opacity), or for Custom rules the typed
-- rule and the language in one line. A rule the picker can't express opens as Custom rules, unchanged.
-- onCommit(rule) stores a rule; onResize() runs when the picker's height changed (the row grows with it).
local CHECK_COLUMN = 150 -- the width of a column of condition checkboxes
local CAPTIONS = {
  always = "full opacity while any of these is true",
  only = "shown while any of these is true",
  except = "hidden while any of these is true",
}

local function copyState(s)
  local conds = {}
  for k, v in pairs(s.conds or {}) do conds[k] = v end
  return { mode = s.mode, conds = conds, fade = s.fade and true or false }
end

function OptionsGen.VisibilityPicker(parent, opt, onCommit, onResize)
  local f = CreateFrame("Frame", nil, parent)
  f.state = { mode = "always", conds = {}, fade = false }
  f.fitWidth = 340

  local function commit()
    local rule = Layout.VisibilityRule(f.state)
    if rule and rule ~= f.rule then
      f.rule = rule
      onCommit(rule)
    end
  end

  f.mode = W.Dropdown(f, function() return Layout.VISIBILITY_MODES end, function(v)
    f.state.mode = v
    if v == "custom" then
      -- The rule stays as it is until the player types one.
      f.typed = f.rule
      f.custom:SetValue(f.rule)
    end
    f:Update()
    commit()
  end)
  f.mode:SetWidth(140)
  f.mode:SetPoint("TOPLEFT")
  f.fade = W.Toggle(f, function(v)
    f.state.fade = v and true or false
    f:Update()
    commit()
  end)
  f.fadeLabel = W.Text(f, "body", "text2")
  f.fadeLabel:SetText("Fade when idle")

  f.caption = W.Text(f, "small", "textMuted")
  f.caption:SetJustifyH("LEFT")
  f.checks = {}
  for _, c in ipairs(Layout.VISIBILITY_CONDITIONS) do
    local key = c.key
    local toggle = W.Toggle(f, function(v)
      f.state.conds[key] = v and true or nil
      commit()
    end)
    local label = W.Text(f, "body", "text2")
    label:SetText(c.label)
    label:SetPoint("LEFT", toggle, "RIGHT", 6, 0)
    f.checks[#f.checks + 1] = { key = key, toggle = toggle, label = label }
  end

  f.custom = W.EditBox(f, { mono = true, onCommit = function(text)
    f.typed = text
    onCommit(text)
  end })
  f.syntax = W.Text(f, "small", "textMuted")
  f.syntax:SetJustifyH("LEFT")
  f.syntax:SetWordWrap(true)
  f.syntax:SetText(ns.Presets.VISIBILITY_HINT)

  -- Shows the parts the mode uses and places them for the width the row gives (f.fitWidth).
  function f:Update()
    local s, rowH, gap = self.state, Theme:M("row"), Theme:M("gap")
    local w = math.max(160, self.fitWidth)
    self:SetWidth(w)
    local custom = s.mode == "custom"
    self.fade:SetShown(not custom)
    self.fadeLabel:SetShown(not custom)
    self.fade:ClearAllPoints()
    self.fade:SetPoint("LEFT", self.mode, "RIGHT", Theme:M("pad"), 0)
    self.fadeLabel:ClearAllPoints()
    self.fadeLabel:SetPoint("LEFT", self.fade, "RIGHT", 6, 0)
    local y = rowH
    local listed = not custom and (s.mode ~= "always" or s.fade)
    self.caption:SetShown(listed)
    for _, c in ipairs(self.checks) do
      c.toggle:SetShown(listed)
      c.label:SetShown(listed)
    end
    if listed then
      self.caption:SetText(CAPTIONS[s.mode] or "")
      self.caption:ClearAllPoints()
      self.caption:SetPoint("TOPLEFT", 0, -(y + gap))
      y = y + gap + self.caption:GetStringHeight()
      local cols = math.max(1, math.min(3, math.floor(w / CHECK_COLUMN)))
      local colW = math.floor(w / cols)
      for i, c in ipairs(self.checks) do
        local col, line = (i - 1) % cols, math.floor((i - 1) / cols)
        c.toggle:ClearAllPoints()
        c.toggle:SetPoint("LEFT", self, "TOPLEFT", col * colW, -(y + gap + line * rowH + rowH / 2))
        c.label:SetWidth(colW - c.toggle:GetWidth() - 10)
      end
      y = y + gap + math.ceil(#self.checks / cols) * rowH
    end
    self.custom:SetShown(custom)
    self.syntax:SetShown(custom)
    if custom then
      self.custom:ClearAllPoints()
      self.custom:SetPoint("TOPLEFT", 0, -(y + gap))
      self.custom:SetWidth(math.min(w, opt.width or 300))
      y = y + gap + self.custom:GetHeight()
      self.syntax:ClearAllPoints()
      self.syntax:SetPoint("TOPLEFT", 0, -(y + 4))
      self.syntax:SetWidth(w)
      y = y + 4 + self.syntax:GetStringHeight()
    end
    local h = math.ceil(y)
    if h ~= self:GetHeight() then
      self:SetHeight(h)
      if onResize then onResize() end
    end
  end

  -- Shows a stored rule. The picker keeps what the player is building while the rule is the one it stands for
  -- (Except when with nothing ticked yet stores "show", which would read back as Always), and keeps Custom rules
  -- while the rule is the one typed or shown there.
  function f:SetValue(rule)
    rule = rule ~= nil and tostring(rule) or ""
    local s = self.state
    local keep
    if s.mode == "custom" then keep = rule == self.rule or rule == self.typed
    else keep = Layout.VisibilityRule(s) == rule end
    if not keep then
      self.state = copyState(Layout.VisibilityPick(rule))
      s = self.state
      self.typed = nil
    end
    self.rule = rule
    self.mode:SetValue(s.mode)
    self.fade:SetValue(s.fade)
    for _, c in ipairs(self.checks) do c.toggle:SetValue(s.conds[c.key]) end
    self.custom:SetValue(rule)
    self:Update()
  end
  function f:GetValue() return self.rule end

  -- A rule that wasn't saved marks the custom box, where it was typed.
  function f:SetInvalid(on) self.custom:SetInvalid(on) end

  function f:SetEnabled(on)
    on = on and true or false
    self.mode:SetEnabled(on)
    self.fade:SetEnabled(on)
    self.custom:SetEnabled(on)
    W.SetTextColor(self.fadeLabel, on and "text2" or "textMuted")
    for _, c in ipairs(self.checks) do
      c.toggle:SetEnabled(on)
      W.SetTextColor(c.label, on and "text2" or "textMuted")
    end
  end

  -- The row's width for the control; the checkboxes take as many columns as fit.
  function f:Fit(width)
    if not width or width == self.fitWidth then return end
    self.fitWidth = width
    self:Update()
  end

  -- Row heights follow the density.
  Theme:Style(f, function(o) o:Update() end)
  return f
end

-- Pages ---------------------------------------------------------------------------------------------------------

-- An option page: rows for options, headers as sections that collapse, groups with their children indented
-- (hidden options are left out unless the list is the plugin's own choice, see List). Refreshes itself when
-- the plugin's settings change. Rows can change height (wrapped notes, a section closing): the page's height
-- follows, so a caller that sizes a scroll area from it can watch the page's OnSizeChanged.
local function buildPage(parent, pluginId, options, showHidden)
  local page = CreateFrame("Frame", nil, parent)
  page:SetPoint("TOPLEFT")
  page:SetPoint("RIGHT")
  page.rows = {}
  local plan = OptionsGen.Plan(options, showHidden)
  -- Set by page:ApplyMetrics from the density in effect.
  local groupEndGap = 0
  -- items[i]: the frame drawn for plan[i]; closes[i]: how many groups end after it.
  local items, closes = {}, {}

  for i, e in ipairs(plan) do
    if e.kind == "header" then
      local label = e.label
      local h = W.Expander(page, label, function(open)
        rememberSection(pluginId, label, open)
        page:Layout()
      end)
      h.step, h.offsetY = HEADER_STEP, HEADER_TOP
      items[i] = h
    elseif e.kind == "group" then
      -- A group's label is lesser than a section's (small capitals, no line), and a thin line runs down the
      -- left of its children to its last one, so the rows after it don't read as part of it.
      local g = CreateFrame("Frame", nil, page)
      g.label = W.SectionLabel(g, e.label)
      g.guide = W.Fill(g, "borderSubtle", "ARTWORK")
      g.guide:SetWidth(1)
      g.offsetY = 0
      items[i] = g
      closes[e.last] = (closes[e.last] or 0) + 1
    else
      local row = makeRow(page, e.opt, pluginId, e.depth)
      row.offsetY = 0
      page.rows[#page.rows + 1] = row
      items[i] = row
    end
  end

  -- What follows the density: a group's height and indent, each row's metrics. The page is built with the
  -- metrics in effect and placed again when they change (Compact density on a page built Comfortable).
  local function metricKey() return Theme:M("row") .. ":" .. Theme:M("pad") .. ":" .. Theme:M("gap") end
  function page:ApplyMetrics()
    self.metrics = metricKey()
    local indent = Theme:M("pad") + Theme:M("gap")
    local groupStep = Theme:M("row")
    groupEndGap = Theme:M("gap")
    for i, e in ipairs(plan) do
      local item = items[i]
      if e.kind == "group" then
        -- The line runs from under the label to the bottom of the group's last entry (always a row: empty
        -- groups are left out of the plan), wherever the layout puts them.
        local x = e.depth * indent
        item:SetHeight(groupStep)
        item.step = groupStep
        item.label:ClearAllPoints()
        item.label:SetPoint("LEFT", x, 0)
        item.guide:ClearAllPoints()
        item.guide:SetPoint("TOPLEFT", item, "BOTTOMLEFT", x + 2, 0)
        item.guide:SetPoint("BOTTOMLEFT", items[e.last], "BOTTOMLEFT", x + 2, 0)
      elseif e.kind == "row" then
        item:SetMetrics(indent)
      end
      item.y = nil -- placed again by the next Layout
    end
    self.fitWidth = nil
  end
  page:ApplyMetrics()

  -- Places what is shown from the top: a collapsed section shows only its header (with how many of its
  -- options the player changed), and everything below moves up.
  local changed = setmetatable({}, { __index = function(_, key) return not Settings:IsInherited(pluginId, key) end })
  function page:Layout()
    local choices = sectionChoices(pluginId)
    local y, open = 0, true
    for i, e in ipairs(plan) do
      local item = items[i]
      if e.kind == "header" then
        open = OptionsGen.SectionOpen(e.label, choices)
        item:SetExpanded(open)
        local n = open and 0 or OptionsGen.SectionChanges(plan, i, changed)
        item:SetHint(n > 0 and (n .. " changed") or "")
      end
      local shown = e.kind == "header" or open
      item:SetShown(shown)
      if shown then
        if item.y ~= y then
          item.y = y
          item:ClearAllPoints()
          item:SetPoint("TOPLEFT", 0, -(y + item.offsetY))
          item:SetPoint("RIGHT", page, "RIGHT", e.kind == "header" and -8 or 0, 0)
        end
        y = y + item.step
        if closes[i] then y = y + groupEndGap * closes[i] end
      end
    end
    self:SetHeight(math.max(1, y))
  end

  function page:Fit()
    local w = self:GetWidth()
    self.fitWidth = w
    for _, r in ipairs(self.rows) do r:Fit(w) end
  end
  function page:Refresh()
    if self.metrics ~= metricKey() then self:ApplyMetrics() end
    self:Fit()
    for _, r in ipairs(self.rows) do r:Refresh() end
    self:Layout()
  end
  page:SetScript("OnSizeChanged", function(self, w)
    -- Only a new width needs the rows laid out again; the height is the page's own doing.
    if w ~= self.fitWidth then
      self:Fit()
      self:Layout()
    end
  end)
  ns.Bus:Listen(nil, "KS_SETTING_CHANGED", function(_, id)
    if id == pluginId and page:IsVisible() then page:Refresh() end
  end)
  -- A new font or font scale changes how much text fits a line: measure again (now if shown, else when shown).
  ns.Bus:Listen(nil, "KS_THEME_CHANGED", function()
    for _, r in ipairs(page.rows) do r.measured = nil end
    if page:IsVisible() then page:Refresh() end
  end)
  -- A page kept by its caller (ctx:OptionList) and shown again after a density change catches up then.
  page:HookScript("OnShow", function(self)
    if self.metrics ~= metricKey() then self:Refresh() end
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

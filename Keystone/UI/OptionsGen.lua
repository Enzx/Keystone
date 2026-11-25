-- Keystone: builds option pages from a plugin's declarative `options`.
local _, ns = ...
local Util, Theme, W, Settings, Registry, Feedback = ns.Util, ns.Theme, ns.Widgets, ns.Settings, ns.Registry, ns.Feedback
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
-- starts collapsed.
function OptionsGen.SectionOpen(label, stored)
  local v = stored and stored[label]
  if v ~= nil then return v end
  return not COLLAPSED_FIRST[label]
end

-- Keeps a choice in stored only while it differs from the section's default, as the Appearance page keeps
-- its Advanced section (nothing stored for a page nobody changed).
function OptionsGen.RememberSection(stored, label, open)
  if open == not COLLAPSED_FIRST[label] then stored[label] = nil else stored[label] = open and true or false end
end

-- Section choices live in the profile's UI state (ui.sections[pluginId][label]), not in the plugin's settings:
-- they are how the page looks, not how the plugin behaves.
local function sectionChoices(pluginId)
  local ui = ns.Storage.profile and ns.Storage.profile.ui
  local all = ui and ui.sections
  return all and all[pluginId]
end

local function rememberSection(pluginId, label, open)
  local ui = ns.Storage.profile and ns.Storage.profile.ui
  if not ui then return end
  ui.sections = ui.sections or {}
  local mine = ui.sections[pluginId] or {}
  ui.sections[pluginId] = mine
  OptionsGen.RememberSection(mine, label, open)
  if next(mine) == nil then ui.sections[pluginId] = nil end
  if next(ui.sections) == nil then ui.sections = nil end
end

-- Rows --------------------------------------------------------------------------------------------------------

-- A row for one option. indent: how far its label sits in (inside groups); the control column stays where it
-- is on every row. The page places the row (page:Layout) and reads row.step, its height plus the gap below.
local function makeRow(page, opt, pluginId, indent)
  local rowH = Theme:M("row")
  local row = CreateFrame("Frame", nil, page)
  row.opt = opt

  local label = W.Text(row, "body", "text2")
  label:SetPoint("TOPLEFT", indent, -(rowH / 2 - 6))
  label:SetWidth(LABEL_W - indent)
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

  local c, unsupported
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
  else
    -- A type this page has no control for: the row says so, and the rest of the page still works.
    c = W.Text(row, "small", "textMuted")
    c:SetPoint("TOPLEFT", CONTROL_X, -(rowH / 2 - 6))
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
  local top = math.max(rowH, row.controlH or 0)
  note:SetPoint("TOPLEFT", CONTROL_X, -(top + 3))

  -- Lays the row out for the page's width: the label column shrinks on narrow pages, and controls and
  -- notes stay inside the page.
  local controlY = select(5, c:GetPoint(1)) or 0
  local baseWidth = c:GetWidth()
  function row:Fit(width)
    if not width or width <= 0 then return end
    local x = width >= WIDE and CONTROL_X or math.max(104, math.floor(width * 0.36))
    label:SetWidth(math.max(20, x - 10 - indent))
    c:ClearAllPoints()
    c:SetPoint("TOPLEFT", x, controlY)
    if (t == "select" and opt.widget ~= "spots") or t == "media" or t == "text" or t == "range" then
      c:SetWidth(math.max(80, math.min(baseWidth, width - x - (t == "range" and 50 or 8))))
    end
    note:ClearAllPoints()
    note:SetPoint("TOPLEFT", x, -(top + 3))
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
  -- Same method as every other control: disabled cells don't take clicks, and the grid dims.
  function f:SetEnabled(on)
    on = on and true or false
    for _, b in ipairs(self.cells) do b:SetEnabled(on) end
    self:SetAlpha(on and 1 or W.DISABLED_ALPHA)
  end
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
  local indent = Theme:M("pad") + Theme:M("gap")
  local groupStep, groupEndGap = Theme:M("row"), Theme:M("gap")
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
      g:SetHeight(groupStep)
      local x = e.depth * indent
      local lbl = W.SectionLabel(g, e.label)
      lbl:SetPoint("LEFT", x, 0)
      g.guide = W.Fill(g, "borderSubtle", "ARTWORK")
      g.guide:SetWidth(1)
      g.guideX = x + 2
      g.step, g.offsetY = groupStep, 0
      items[i] = g
      closes[e.last] = (closes[e.last] or 0) + 1
    else
      local row = makeRow(page, e.opt, pluginId, e.depth * indent)
      row.offsetY = 0
      page.rows[#page.rows + 1] = row
      items[i] = row
    end
  end

  -- Each group's line runs from under its label to the bottom of its last entry (always a row: empty groups
  -- are left out of the plan), wherever the layout puts them.
  for i, e in ipairs(plan) do
    if e.kind == "group" then
      local g = items[i]
      g.guide:SetPoint("TOPLEFT", g, "BOTTOMLEFT", g.guideX, 0)
      g.guide:SetPoint("BOTTOMLEFT", items[e.last], "BOTTOMLEFT", g.guideX, 0)
    end
  end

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

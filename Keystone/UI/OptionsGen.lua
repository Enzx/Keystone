-- Keystone: builds option pages from a plugin's declarative `options`.
local _, ns = ...
local Theme, W, Settings, Registry, Feedback, Layout = ns.Theme, ns.Widgets, ns.Settings, ns.Registry, ns.Feedback, ns.Layout
local OptionsGen = { pages = {} }
ns.OptionsGen = OptionsGen

-- A row: the label column's width, where the controls start, and the widths controls take at most (a dropdown, a
-- texture picker or the visibility picker's choice; a slider; a text box).
local LABEL_W, CONTROL_X, CONTROL_W, SLIDER_W, TEXT_W = 150, 160, 200, 180, 240
-- Below this width the label column shrinks (the detail pane next to the plugin list can be narrow).
local WIDE = 460
-- A section header: W.SECTION_H (26 px) tall, 6 px below the row above it, in a 34 px step.
local HEADER_TOP = 6
local HEADER_STEP = HEADER_TOP + (W and W.SECTION_H or 26) + 2
OptionsGen.CONTROL_X, OptionsGen.CONTROL_W = CONTROL_X, CONTROL_W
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
-- counts the groups around an entry. Options with hidden = true are left out unless showHidden, and so is a group
-- with nothing left to show. An option (row, group or header) whose hidden is a function(ctx, get) -> bool is kept
-- on every page, with the function as entry.hide and the option as entry.from: the page asks it each time it lays
-- itself out (OptionsGen.Gone).
function OptionsGen.Plan(options, showHidden)
  local plan, section = {}, nil
  local function add(list, depth)
    for _, opt in ipairs(list or {}) do
      local hide = type(opt.hidden) == "function" and opt.hidden or nil
      local at = #plan + 1
      if (opt.hidden and not hide and not showHidden) or opt.type == "data" then
        -- shown by the plugin where it belongs (a frame's own settings); data options have no row at all
      elseif opt.type == "header" then
        plan[at] = { kind = "header", label = opt.label or "" }
        section = at
      elseif opt.type == "group" then
        plan[at] = { kind = "group", label = opt.label or "", depth = depth, section = section }
        add(opt.children, depth + 1)
        if #plan == at then plan[at] = nil else plan[at].last = #plan end
      elseif opt.key or opt.type == "execute" or opt.type == "element" then
        plan[at] = { kind = "row", opt = opt, depth = depth, section = section }
      end
      if hide and plan[at] then plan[at].hide, plan[at].from = hide, opt end
    end
  end
  add(options, 0)
  return plan
end

-- Which entries of a plan are hidden now: gone[i] = true for an entry with a hide function that isHidden(entry)
-- says is hidden, everything in a hidden group or under a hidden header, and a group or header left with no row
-- shown. Pure: isHidden is the caller's.
function OptionsGen.Gone(plan, isHidden)
  local gone, any = {}, false
  for i, e in ipairs(plan) do
    if e.hide and not gone[i] and isHidden(e) then
      gone[i], any = true, true
      if e.kind == "group" then
        for j = i + 1, e.last do gone[j] = true end
      elseif e.kind == "header" then
        for j = i + 1, #plan do
          if plan[j].kind == "header" then break end
          gone[j] = true
        end
      end
    end
  end
  if not any then return gone end
  for i, e in ipairs(plan) do
    if not gone[i] and (e.kind == "group" or e.kind == "header") then
      local last, rows, shown = e.last, 0, false
      if e.kind == "header" then
        last = #plan
        for j = i + 1, #plan do
          if plan[j].kind == "header" then last = j - 1 break end
        end
      end
      for j = i + 1, last do
        if plan[j].kind == "row" then
          rows = rows + 1
          if not gone[j] then shown = true break end
        end
      end
      if rows > 0 and not shown then gone[i] = true end
    end
  end
  return gone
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

-- Values and words (pure) -------------------------------------------------------------------------------------------

-- How a range shows its value: "fraction" for a 0-1 value (opacity and the like: min >= 0 and max <= 1, or
-- percent = "fraction" for a multiplier such as a scale), "percent" for a value already in percent (percent = true:
-- the text block's percent sizes), nil for a plain number.
function OptionsGen.PercentKind(opt)
  if opt.percent == "fraction" then return "fraction" end
  if (opt.min or 0) >= 0 and opt.max ~= nil and opt.max <= 1 then return "fraction" end
  if opt.percent then return "percent" end
  return nil
end

-- A range's value as the row shows it: "40%", "150%", "12", "0.25".
function OptionsGen.FormatValue(opt, v)
  v = tonumber(v) or 0
  local kind = OptionsGen.PercentKind(opt)
  if kind then
    local scale = kind == "fraction" and 100 or 1
    local pct, step = v * scale, (opt.step or 1) * scale
    if step < 1 then return (("%.1f"):format(pct):gsub("%.0$", "")) .. "%" end
    return ("%d%%"):format(math.floor(pct + 0.5))
  end
  if opt.step and opt.step < 1 then return ("%.2f"):format(v) end
  return ("%d"):format(math.floor(v + 0.5))
end

-- The row's label: the option's, without a "(%)" the value already shows.
function OptionsGen.Label(opt)
  local text = tostring(opt.label or opt.key or "")
  if opt.type == "range" and OptionsGen.PercentKind(opt) then text = text:gsub("%s*%(%%%)%s*$", "") end
  return text
end

-- A theme token in the player's words, for the note of an option that takes it while unset ("color.text" -> "the
-- theme's text color").
local TOKEN_WORDS = {
  text = "text color", text2 = "secondary text color", textMuted = "muted text color", accent = "accent color",
  success = "good color", warning = "fair color", danger = "poor color", info = "info color",
  borderSubtle = "border color", borderStrong = "border color", border = "border color",
}
function OptionsGen.ThemeWords(token)
  local section, key = tostring(token or ""):match("^(%w+)%.(%w+)")
  if not section then section, key = "color", tostring(token or "") end
  if section == "color" then
    local words = TOKEN_WORDS[key] or (key:find("^surface") and "background color") or "colors"
    return "the theme's " .. words
  elseif section == "font" then
    return "the theme's " .. (key == "number" and "number" or key) .. " text size"
  elseif section == "metric" then
    return "the theme's spacing"
  end
  return "the theme's"
end

-- An order (widget = "order"): the stored text "a, b | c" as the items before and after the divider. Items the text
-- doesn't name join the end of the second side, in the items' order; unknown names are left out. items: { value, text }.
function OptionsGen.OrderParse(text, items)
  local known = {}
  for _, it in ipairs(items or {}) do known[it.value] = true end
  text = tostring(text or "")
  local first, second = text:match("^(.-)|(.*)$")
  if not first then first, second = text, "" end
  local a, b, seen = {}, {}, {}
  for _, side in ipairs({ { first, a }, { second, b } }) do
    for id in side[1]:gmatch("[^,%s|]+") do
      if known[id] and not seen[id] then
        seen[id] = true
        side[2][#side[2] + 1] = id
      end
    end
  end
  for _, it in ipairs(items or {}) do
    if not seen[it.value] then b[#b + 1] = it.value end
  end
  return a, b
end

function OptionsGen.OrderText(a, b)
  local first, second = table.concat(a or {}, ", "), table.concat(b or {}, ", ")
  if first == "" then return "| " .. second end
  if second == "" then return first .. " |" end
  return first .. " | " .. second
end

-- Moves the item at index i of the flat list (the first side, the divider as false, the second side) by d (-1 up, 1
-- down). Returns the two sides, or nil when it can't move.
function OptionsGen.OrderMove(a, b, i, d)
  local flat = {}
  for _, v in ipairs(a) do flat[#flat + 1] = v end
  flat[#flat + 1] = false
  for _, v in ipairs(b) do flat[#flat + 1] = v end
  local j = i + d
  if not flat[i] or j < 1 or j > #flat then return nil end
  flat[i], flat[j] = flat[j], flat[i]
  local na, nb, side = {}, {}, nil
  side = na
  for _, v in ipairs(flat) do
    if v == false then side = nb else side[#side + 1] = v end
  end
  return na, nb
end

-- A look's name for an element row (type = "element"): "Bronze", "Match theme", "Custom (from Bronze)".
function OptionsGen.LookName(offered, stored, edited)
  local current = ns.Elements and ns.Elements.Effective(offered, stored) or stored
  local name = ns.Elements and ns.Elements.THEME_LABEL or "Match theme"
  for _, l in ipairs(offered or {}) do if l.key == current then name = l.label end end
  if edited then return "Custom (from " .. name .. ")" end
  return name
end

-- Live values: a slider being dragged or a color picker being moved reports every step. A row applies at most one
-- value a frame, the latest; the page lays itself out again on the next frame after its settings changed.
local function nextFrame(fn)
  if C_Timer and C_Timer.After then C_Timer.After(0, fn) else fn() end
end
OptionsGen.NextFrame = nextFrame

-- An element row's panel id (K.Options.Element): opt.panel, or what opt.panel(ctx, get) returns (protected; nil
-- when it throws or gives no id). get: the values the page shows (nil: the plugin's settings).
function OptionsGen.ElementPanel(opt, pluginId, get)
  local id = opt.panel
  if type(id) == "function" then
    local plugin = Registry.plugins[pluginId]
    local ok, v = Settings:Run(pluginId, opt, "panel", plugin and plugin.ctx,
      get or function(k) return Settings:Get(pluginId, k) end)
    id = ok and v or nil
  end
  if type(id) ~= "string" or id == "" then return nil end
  return id
end

-- Element rows: the mover's style popover on that element, from a settings page.
function OptionsGen.OpenElement(panelId)
  if InCombatLockdown() or not panelId then return false end
  local Layout = ns.Layout
  local p = Layout and Layout.panels[panelId]
  if not p or p.hidden then return false end
  if ns.Manager and ns.Manager.frame and ns.Manager.frame:IsShown() then ns.Manager.frame:Hide() end
  if not Layout.moving then Layout:SetMoverMode(true) end
  if Layout.moving and ns.StylePopover then ns.StylePopover:Open(panelId) end
  return true
end

-- Rows --------------------------------------------------------------------------------------------------------

-- A row for one option. depth: how many groups it sits in (its label is indented that much); the control column
-- stays where it is on every row. The page places the row (page:Layout) and reads row.step, its height plus the
-- gap below. Everything that follows the row metric is placed in row:SetMetrics, which the page calls again
-- when the density changes. The row reads and writes its value through the page's store (page.store, see
-- OptionsGen:List); none: the plugin's settings.
local function makeRow(page, opt, pluginId, depth)
  local function get(key)
    local store = page.store
    if store then return store.Get(key) end
    return Settings:Get(pluginId, key)
  end
  -- Writes a value of this option, or of another of the plugin's (an order's inline show toggles).
  local function write(value, key)
    key = key or opt.key
    local store = page.store
    if not store then return Settings:Set(pluginId, key, value) end
    local o = key == opt.key and opt or Settings:Find(pluginId, key)
    if not o then return false, "unknown setting" end
    local ok, v = Settings:Check(o, value, pluginId)
    if not ok then return false, v end
    return store.Set(key, v)
  end
  local function disabled(o)
    local store = page.store
    if store and store.IsDisabled then return store.IsDisabled(o) end
    return Settings:IsDisabled(pluginId, o, get)
  end
  local rowH, indent, top = 0, 0, 0 -- set by row:SetMetrics
  local row = CreateFrame("Frame", nil, page)
  row.opt = opt

  local label = W.Text(row, "body", "text2")
  label:SetJustifyH("LEFT")
  label:SetText(OptionsGen.Label(opt))
  if opt.scope == "character" or opt.scope == "global" then
    local badge = W.Text(row, "small", "textMuted")
    badge:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -2)
    badge:SetText(opt.scope == "character" and "THIS CHARACTER" or "ALL PROFILES")
  end

  local note = W.Text(row, "small", "textMuted")
  note:SetJustifyH("LEFT")
  -- The option's own note (opt.note: "Target and Party have their own"), on a line of its own under the row's.
  local extra = W.Text(row, "small", "text2")
  extra:SetJustifyH("LEFT")
  extra:Hide()
  local reset = W.Button(row, "Reset", "ghost", function()
    write(nil)
    if page.store then page:Refresh() end
  end)
  reset:SetHeight(16)
  local err = W.Text(row, "small", "danger")
  err:SetJustifyH("LEFT")
  err:Hide()

  local function set(value)
    local ok, msg = write(value)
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

  -- A live value (a slider step, a color the picker shows): applied on the next frame, the latest one only; let go
  -- of the slider and it is applied at once.
  local pending, queued
  local function flush()
    local v = pending
    pending = nil
    if v ~= nil then set(v) end
  end
  local function live(v)
    pending = v
    if queued then return end
    queued = true
    nextFrame(function()
      queued = false
      flush()
    end)
  end

  -- align: where the control sits in the row's first line ("center": a 16 px control centered on it, "label":
  -- text on the label's line, else at the top).
  local c, unsupported, align, noValue
  local t = opt.type
  if t == "toggle" then
    c = W.Toggle(row, function(v) set(v) end)
    align = "center"
    function row:Load() c:SetValue(get(opt.key)) end
  elseif t == "range" then
    c = W.Slider(row, opt.min or 0, opt.max or 100, opt.step or 1, function(v) live(v) end)
    align = "center"
    c:SetWidth(SLIDER_W)
    local val = W.Text(row, "number", "text")
    val:SetPoint("LEFT", c, "RIGHT", 10, 0)
    c:HookScript("OnValueChanged", function(_, v) val:SetText(OptionsGen.FormatValue(opt, v)) end)
    c:HookScript("OnMouseUp", flush)
    function row:Load()
      -- A slider being dragged keeps its thumb: the refresh its own change brings would set it back a step.
      if pending ~= nil or (c.IsDraggingThumb and c:IsDraggingThumb()) then return end
      local v = get(opt.key) or opt.min or 0
      c:SetValue(v)
      val:SetText(OptionsGen.FormatValue(opt, v))
    end
  elseif t == "select" and opt.widget == "spots" then
    c = OptionsGen.Spots(row, opt, function(v) set(v) end)
    row.controlH = c:GetHeight()
    function row:Load() c:SetValue(get(opt.key)) end
  elseif t == "select" and opt.widget == "segmented" then
    c = W.Segmented(row, Settings:Values(opt), function(v) set(v) end)
    function row:Load() c:SetValue(get(opt.key)) end
  elseif t == "select" or t == "media" then
    c = W.Dropdown(row, function() return Settings:Values(opt) end, function(v) set(v) end)
    c:SetWidth(CONTROL_W)
    -- A media option with nothing set shows its "Theme default" choice.
    function row:Load()
      local v = get(opt.key)
      if v == nil and t == "media" then v = "" end
      c:SetValue(v)
    end
  elseif t == "texture" then
    c = OptionsGen.TexturePicker(row, opt, function(v) set(v) end)
    c:SetWidth(CONTROL_W)
    function row:Load() c:SetValue(get(opt.key)) end
  elseif t == "color" then
    c = W.ColorSwatch(row, function(v) live(v) end)
    align = "center"
    local hex = W.Text(row, "number", "text2")
    hex:SetPoint("LEFT", c, "RIGHT", 8, 0)
    function row:Load()
      if pending ~= nil then return end -- the picker is still open on a color not applied yet
      local v = get(opt.key)
      c:SetValue(v)
      hex:SetText("#" .. tostring(v or ""))
    end
  elseif t == "text" and opt.widget == "visibility" then
    -- Grows and shrinks with what the picker shows (the conditions, the custom rules box).
    c = OptionsGen.VisibilityPicker(row, opt, function(rule) set(rule) end, function()
      if row.SetControlHeight then row:SetControlHeight(c:GetHeight()) end
    end)
    row.controlH = c:GetHeight()
    function row:Load() c:SetValue(get(opt.key)) c:SetInvalid(false) end
  elseif t == "text" and opt.widget == "order" then
    c = OptionsGen.Order(row, opt, {
      commit = function(text) set(text) end,
      get = get,
      write = function(key, v)
        local ok = write(v, key)
        if ok and page.store then page:Refresh() end
      end,
      disabled = function(key)
        local o = Settings:Find(pluginId, key)
        if not o then return false end
        return disabled(o)
      end,
      resize = function() if row.SetControlHeight then row:SetControlHeight(c:GetHeight()) end end,
    })
    row.controlH = c:GetHeight()
    function row:Load() c:SetValue(get(opt.key)) end
  elseif t == "text" then
    c = W.EditBox(row, { mono = opt.mono, onCommit = function(text) set(text) end })
    c:SetWidth(opt.width or TEXT_W)
    function row:Load() c:SetValue(get(opt.key)) c:SetInvalid(false) end
  elseif t == "execute" then
    c = W.Button(row, opt.buttonText or opt.label or "Run", "default", function()
      local plugin = Registry.plugins[pluginId]
      if opt.func then ns.Guard:Try(plugin and plugin.ctx, "execute", opt.func, plugin and plugin.ctx) end
    end)
    label:SetText("")
    noValue = true
    function row:Load() end
  elseif t == "element" then
    -- An element's look (K.Options.Element): its name and the button that opens the mover at the element's style
    -- popover. Stores nothing.
    c = CreateFrame("Frame", nil, row)
    c:SetSize(CONTROL_W + 120, 22)
    c.change = W.Button(c, opt.buttonText or "Change...", "default", function()
      if not OptionsGen.OpenElement(OptionsGen.ElementPanel(opt, pluginId, get)) then Feedback:Error(c.change) end
    end)
    c.change:SetPoint("LEFT")
    c.name = W.Text(c, "body", "text")
    c.name:SetPoint("LEFT", c.change, "RIGHT", 10, 0)
    c.name:SetJustifyH("LEFT")
    function c:SetEnabled(on) self.change:SetEnabled(on) end
    noValue = true
    function row:Load()
      local Layout, Elements = ns.Layout, ns.Elements
      local id = OptionsGen.ElementPanel(opt, pluginId, get)
      local p = id and Layout and Layout.panels[id]
      local entry = id and Elements and Elements:Entry(id)
      local edited = false
      if p and type(p.spec.edited) == "function" then
        local ok, yes = ns.Guard:Try(p.ctx, "edited", p.spec.edited)
        edited = ok and yes and true or false
      end
      local offered = id and Elements and Elements:OfferedFor(id) or {}
      c.name:SetText(OptionsGen.LookName(offered, entry and entry.look, edited))
    end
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
  row.elementRow = t == "element"
  -- The notes wrap to as many lines as they need; the row grows to hold them.
  note:SetWordWrap(true)
  extra:SetWordWrap(true)
  err:SetWordWrap(true)

  -- Places what follows the row metric (the first line's height) and the indent (groups' indent follows pad
  -- and gap): the label, the control's height in the row, where the note starts. Fit then places them across.
  local controlY, controlX = 0, CONTROL_X
  local function placeNote()
    note:ClearAllPoints()
    note:SetPoint("TOPLEFT", controlX, -(top + 3))
    extra:ClearAllPoints()
    extra:SetPoint("TOPLEFT", note, "BOTTOMLEFT", 0, -3)
    err:ClearAllPoints()
    err:SetPoint("TOPLEFT", extra:IsShown() and extra or note, "BOTTOMLEFT", 0, -3)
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

  -- A control whose height changes (the visibility picker, an order) moves the note and grows the row.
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
  local stretches = (t == "select" and opt.widget ~= "spots" and opt.widget ~= "segmented") or t == "media"
    or t == "texture" or (t == "text" and opt.widget == nil) or t == "range"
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
    extra:SetWidth(math.max(60, width - x - 8))
    err:SetWidth(math.max(60, width - x - 8))
    self:Measure()
  end

  -- Sizes the note to its text (up to the room it has, wrapping beyond that) and the row to the notes and the
  -- error line. A row whose note is one line keeps the height rows always had.
  function row:Measure()
    local text, maxW = note:GetText() or "", self.noteMax or 340
    local extraText = extra:IsShown() and (extra:GetText() or "") or ""
    local errText = err:IsShown() and (err:GetText() or "") or ""
    local key = maxW .. "|" .. text .. "|" .. extraText .. "|" .. errText
    if self.measured == key then return end
    self.measured = key
    note:SetWidth(2000)
    local oneLine = note:GetStringHeight()
    note:SetWidth(math.max(20, math.min(note:GetStringWidth() + 2, maxW)))
    local more = math.max(0, note:GetStringHeight() - oneLine)
    if extraText ~= "" then more = more + 3 + extra:GetStringHeight() end
    if errText ~= "" then more = more + 3 + err:GetStringHeight() end
    -- Reset stays beside the note's first line.
    reset:ClearAllPoints()
    reset:SetPoint("LEFT", note, "TOPRIGHT", 6, -oneLine / 2)
    local h = top + 18 + more
    self:SetHeight(h)
    self.step = h + 8
  end

  function row:Refresh()
    if self.Load then self:Load() end
    -- An option another one switches off: muted, its control inert, and the reason (if any) as its hint. An element
    -- row is muted in combat (the mover can't open) and while its element isn't on the screen.
    local off, reason = disabled(opt)
    if not off and t == "element" then
      local id = OptionsGen.ElementPanel(opt, pluginId, get)
      local p = id and ns.Layout and ns.Layout.panels[id]
      if InCombatLockdown() then off, reason = true, "not in combat"
      elseif not p or p.hidden then off, reason = true, "not on the screen now" end
    end
    if c.SetEnabled then c:SetEnabled(not off) end
    W.SetTextColor(label, off and "textMuted" or "text2")
    local hint = (off and reason) or opt.hint
    local text
    local store = page.store
    if noValue or unsupported then
      text = hint or ""
      reset:Hide()
    else
      local inherited
      if store then inherited = store.IsInherited(opt.key) else inherited = Settings:IsInherited(pluginId, opt.key) end
      if Settings:NeedsReload(pluginId, opt.key) then
        text = "Reload required to apply"
        W.SetTextColor(note, "warning")
      elseif inherited then
        text = (store and store.InheritLabel and store.InheritLabel(opt)) or opt.inheritLabel
          or (opt.theme and OptionsGen.ThemeWords(opt.theme)) or "default"
        W.SetTextColor(note, "textMuted")
      else
        text = "custom value"
        W.SetTextColor(note, "text2")
      end
      if hint then text = text .. "  ·  " .. hint end
      local word = store and store.Note and store.Note(opt)
      if word then text = text .. "  ·  " .. word end
      reset:SetShown(not inherited)
      reset:SetEnabled(not off)
    end
    note:SetText(text)
    -- The option's own note, on every page (plugin pages and store pages alike).
    local own = opt.note ~= nil and Settings:Note(pluginId, opt, get) or nil
    extra:SetText(own or "")
    if extra:IsShown() ~= (own ~= nil) then
      extra:SetShown(own ~= nil)
      placeNote()
    end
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

-- The texture picker: the row of a texture option (type = "texture": K.Options.Texture, K.Options.Border, the style
-- popover's Advanced, the Appearance page). A button showing the choice, a small preview and its name; a click opens
-- the art browser (UI/ArtBrowser.lua) on the option's kind with a tab per source, and a pick there is stored at once.
-- Option fields it reads: kind, sources, none, label (the browser's title), ownTheme (Theme default is the theme's
-- own, without the Appearance choices). onPick(value) stores a value.
function OptionsGen.TexturePicker(parent, opt, onPick)
  local kind = opt.kind or "background"
  local b
  b = W.Button(parent, "", "default", function()
    ns.ArtBrowser:Choose({ title = opt.label, kind = kind, sources = opt.sources, none = opt.none, value = b.value,
      ownTheme = opt.ownTheme, onPick = function(v)
        b:SetValue(v)
        onPick(v)
      end })
  end, true)
  b.preview = CreateFrame("Frame", nil, b)
  b.preview:SetSize(26, 14)
  b.preview:SetPoint("LEFT", 6, 0)
  b.swatch = b.preview:CreateTexture(nil, "ARTWORK")
  b.swatch:SetAllPoints()
  b.more = W.Text(b, "body", "text2")
  b.more:SetPoint("RIGHT", -8, 0)
  b.more:SetText("...")
  b.name = W.Text(b, "body", "text")
  b.name:SetJustifyH("LEFT")
  b.name:SetPoint("LEFT", b.preview, "RIGHT", 6, 0)
  b.name:SetPoint("RIGHT", b.more, "LEFT", -4, 0)
  function b:SetValue(v)
    self.value = v
    self.name:SetText(ns.Media.TextureLabel(v))
    if kind == "border" then
      self.swatch:Hide()
      ns.Media:ApplyBorder(self.preview, v, { size = 6, ownTheme = opt.ownTheme })
    else
      local shown = ns.Media:ApplyArt(self.swatch, v, { kind = kind, ownTheme = opt.ownTheme,
        color = kind == "statusbar" and Theme:Hex("accent") or nil })
      self.swatch:SetShown(shown)
    end
  end
  function b:GetValue() return self.value end
  -- The preview follows the theme (Theme default, the accent on a bar texture).
  Theme:Style(b.preview, function() b:SetValue(b.value) end)
  return b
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

-- The order picker: the row of a text option with widget = "order" (the status bar's cells). The stored text keeps
-- its form ("a, b | c": the items before the divider, then those after it); the picker shows one row per item with
-- up and down buttons, and the divider as a row of its own that items move across. opt.items = { { value, text } }
-- (or a function returning them); opt.sides = { first, second } names the two sides (default "Left" and "Right");
-- opt.shows(value) -> settingKey, when given, puts that item's show toggle inline (a toggle of the plugin's own).
-- hooks: commit(text) stores an order, get(key) reads a value, write(key, value) stores a show toggle,
-- disabled(key) -> off whether that toggle is muted, resize() after the picker's height changed.
local ORDER_BTN = 22

function OptionsGen.Order(parent, opt, hooks)
  local f = CreateFrame("Frame", nil, parent)
  f.fitWidth = 340
  f.rows = {}
  local function items()
    local list = opt.items
    if type(list) == "function" then
      local ok, res = pcall(list)
      list = ok and res or nil
    end
    return type(list) == "table" and list or {}
  end
  local function textOf(value)
    for _, it in ipairs(items()) do if it.value == value then return it.text or tostring(value) end end
    return tostring(value)
  end
  local sides = type(opt.sides) == "table" and opt.sides or { "Left", "Right" }

  local function row(i)
    local r = f.rows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, f)
    r.label = W.Text(r, "body", "text")
    r.label:SetJustifyH("LEFT")
    r.caption = W.SectionLabel(r, "")
    r.line = W.Fill(r, "borderSubtle", "ARTWORK")
    r.line:SetHeight(1)
    r.up = W.Button(r, "Up", "ghost", function() f:Move(r.index, -1) end)
    r.down = W.Button(r, "Down", "ghost", function() f:Move(r.index, 1) end)
    r.show = W.Toggle(r, function(v) if r.showKey then hooks.write(r.showKey, v) end end)
    W.Tip(r.show, "Shown", "turn this item on or off")
    f.rows[i] = r
    return r
  end

  -- Lays the rows out from the parsed order: a caption row for each side, its items under it.
  function f:Update()
    local rowH = Theme:M("row")
    local w = math.max(200, self.fitWidth)
    self:SetWidth(w)
    local list = {}
    list[#list + 1] = { caption = sides[1] }
    for i, v in ipairs(self.a or {}) do list[#list + 1] = { value = v, index = i } end
    list[#list + 1] = { caption = sides[2], divider = true }
    local base = #(self.a or {}) + 1
    for i, v in ipairs(self.b or {}) do list[#list + 1] = { value = v, index = base + i } end
    local last = base + #(self.b or {})
    for i, e in ipairs(list) do
      local r = row(i)
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", 0, -(i - 1) * rowH)
      r:SetSize(w, rowH)
      r.index = e.index
      local isItem = e.value ~= nil
      r.label:SetShown(isItem)
      r.caption:SetShown(not isItem)
      r.line:SetShown(not isItem)
      r.up:SetShown(isItem)
      r.down:SetShown(isItem)
      if isItem then
        r.label:SetText(textOf(e.value))
        r.up:SetHeight(ORDER_BTN - 4)
        r.down:SetHeight(ORDER_BTN - 4)
        r.down:ClearAllPoints()
        r.down:SetPoint("RIGHT", r, "RIGHT", 0, 0)
        r.up:ClearAllPoints()
        r.up:SetPoint("RIGHT", r.down, "LEFT", -4, 0)
        r.up:SetEnabled(self.enabled ~= false and e.index > 1)
        r.down:SetEnabled(self.enabled ~= false and e.index < last)
        local key = type(opt.shows) == "function" and (function()
          local ok, k = pcall(opt.shows, e.value)
          return ok and type(k) == "string" and k or nil
        end)() or nil
        r.showKey = key
        r.show:SetShown(key ~= nil)
        r.label:ClearAllPoints()
        if key then
          r.show:ClearAllPoints()
          r.show:SetPoint("LEFT", r, "LEFT", 0, 0)
          r.show:SetValue(hooks.get(key))
          r.show:SetEnabled(self.enabled ~= false and not hooks.disabled(key))
          r.label:SetPoint("LEFT", r.show, "RIGHT", 6, 0)
        else
          r.label:SetPoint("LEFT", r, "LEFT", 0, 0)
        end
        r.label:SetPoint("RIGHT", r.up, "LEFT", -6, 0)
        W.SetTextColor(r.label, self.enabled == false and "textMuted" or "text")
      else
        r.show:Hide()
        r.showKey = nil
        r.caption:SetText((e.caption or ""):upper())
        r.caption:ClearAllPoints()
        r.caption:SetPoint("LEFT", r, "LEFT", 0, 0)
        r.line:ClearAllPoints()
        r.line:SetPoint("LEFT", r.caption, "RIGHT", 8, 0)
        r.line:SetPoint("RIGHT", r, "RIGHT", 0, 0)
      end
      r:Show()
    end
    for i = #list + 1, #self.rows do self.rows[i]:Hide() end
    local h = #list * rowH
    if h ~= self:GetHeight() then
      self:SetHeight(h)
      if hooks.resize then hooks.resize() end
    end
  end

  function f:Move(index, d)
    if not index or self.enabled == false then return end
    local a, b = OptionsGen.OrderMove(self.a, self.b, index, d)
    if not a then return end
    self.a, self.b = a, b
    self.text = OptionsGen.OrderText(a, b)
    self:Update()
    hooks.commit(self.text)
  end

  function f:SetValue(text)
    self.text = text
    self.a, self.b = OptionsGen.OrderParse(text, items())
    self:Update()
  end
  function f:GetValue() return self.text end
  function f:SetEnabled(on)
    self.enabled = on and true or false
    self:Update()
  end
  function f:Fit(width)
    if not width or width == self.fitWidth then return end
    self.fitWidth = width
    self:Update()
  end
  Theme:Style(f, function(o) if o.a then o:Update() end end)
  f:SetHeight(1)
  return f
end

-- Pages ---------------------------------------------------------------------------------------------------------

-- An option page: rows for options, headers as sections that collapse, groups with their children indented
-- (hidden options are left out unless the list is the plugin's own choice, see List). Refreshes itself on the next
-- frame after the plugin's settings change. Rows can change height (wrapped notes, a section closing): the page's
-- height follows, so a caller that sizes a scroll area from it can watch the page's OnSizeChanged.
-- It listens only while it is shown (a page shown again refreshes), and its listeners belong to the plugin's ctx
-- when the plugin is running (ctx), so the plugin's teardown removes them; page:Release() removes them too.
local function buildPage(parent, pluginId, options, showHidden, store, ctx)
  local page = CreateFrame("Frame", nil, parent)
  page:SetPoint("TOPLEFT")
  page:SetPoint("RIGHT")
  page.rows = {}
  page.store = store
  local plugin = Registry.plugins[pluginId]
  page.ctx = ctx or (plugin and plugin.ctx) or nil
  local plan = OptionsGen.Plan(options, showHidden)
  -- Set by page:ApplyMetrics from the density in effect.
  local groupEndGap = 0
  -- items[i]: the frame drawn for plan[i]; closers[i]: the groups that end after it.
  local items, closers = {}, {}
  local hasElements, hasHide = false, false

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
      closers[e.last] = closers[e.last] or {}
      table.insert(closers[e.last], i)
    else
      local row = makeRow(page, e.opt, pluginId, e.depth)
      row.offsetY = 0
      if row.elementRow then hasElements = true end
      page.rows[#page.rows + 1] = row
      items[i] = row
    end
    if e.hide then hasHide = true end
  end
  -- Options hidden by a function (hidden = function(ctx, get)), asked with the values the page shows; one that throws
  -- counts as shown.
  local function pageGet(key)
    local store = page.store
    if store then return store.Get(key) end
    return Settings:Get(pluginId, key)
  end
  local function isHidden(e)
    local ok, yes = Settings:Run(pluginId, e.from, "hidden", page.ctx, pageGet)
    return ok and yes and true or false
  end
  local NONE = {}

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
        item.guideX, item.guideTo = x + 2, nil -- the line is placed by Layout, to the last entry it shows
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
  local changed = setmetatable({}, { __index = function(_, key)
    local s = page.store
    if s then return not s.IsInherited(key) end
    return not Settings:IsInherited(pluginId, key)
  end })
  function page:Layout()
    -- Rows fitted one by one (page:Fit) may grow before the ones after them are measured: placed once, after.
    if self.fitting then return end
    local choices = sectionChoices(pluginId)
    local gone = hasHide and OptionsGen.Gone(plan, isHidden) or NONE
    local y, open = 0, true
    local shownAt = {}
    for i, e in ipairs(plan) do
      local item = items[i]
      if e.kind == "header" then
        open = OptionsGen.SectionOpen(e.label, choices)
        item:SetExpanded(open)
        local n = open and 0 or OptionsGen.SectionChanges(plan, i, changed)
        item:SetHint(n > 0 and (n .. " changed") or "")
      end
      local shown = not gone[i] and (e.kind == "header" or open)
      shownAt[i] = shown
      item:SetShown(shown)
      if shown then
        if item.y ~= y then
          item.y = y
          item:ClearAllPoints()
          item:SetPoint("TOPLEFT", 0, -(y + item.offsetY))
          item:SetPoint("RIGHT", page, "RIGHT", e.kind == "header" and -8 or 0, 0)
        end
        y = y + (item.step or 0)
      end
      -- The gap after each shown group, wherever its last shown entry is.
      for _, g in ipairs(closers[i] or NONE) do
        if shownAt[g] then y = y + groupEndGap end
      end
    end
    -- Each shown group's line runs down to the last entry it shows.
    for i, e in ipairs(plan) do
      if e.kind == "group" and shownAt[i] then
        local item, to = items[i], i
        for j = e.last, i + 1, -1 do
          if shownAt[j] then to = j break end
        end
        if item.guideTo ~= to then
          item.guideTo = to
          item.guide:ClearAllPoints()
          item.guide:SetPoint("TOPLEFT", item, "BOTTOMLEFT", item.guideX or 0, 0)
          item.guide:SetPoint("BOTTOMLEFT", items[to], "BOTTOMLEFT", item.guideX or 0, 0)
        end
      end
    end
    self:SetHeight(math.max(1, y))
  end

  function page:Fit()
    local w = self:GetWidth()
    self.fitWidth = w
    self.fitting = true
    for _, r in ipairs(self.rows) do r:Fit(w) end
    self.fitting = nil
  end
  function page:Refresh()
    self.dirty = nil
    self.refreshedAt = GetTime and GetTime() or nil
    if self.Relisten then self:Relisten() end
    if self.metrics ~= metricKey() then self:ApplyMetrics() end
    self:Fit()
    for _, r in ipairs(self.rows) do r:Refresh() end
    self:Layout()
  end
  -- A refresh on the next frame, once however many settings changed in this one (a slider's step, a Reset all).
  function page:QueueRefresh()
    if self.dirty then return end
    self.dirty = true
    nextFrame(function()
      if not self.dirty then return end -- refreshed meanwhile
      if self:IsVisible() then self:Refresh() else self.dirty = nil self.stale = true end
    end)
  end
  page:SetScript("OnSizeChanged", function(self, w)
    -- Only a new width needs the rows laid out again; the height is the page's own doing.
    if w ~= self.fitWidth then
      self:Fit()
      self:Layout()
    end
  end)

  -- Listening, only while shown. A new font or font scale changes how much text fits a line: measure again.
  local function onSetting(_, id)
    if id == pluginId then page:QueueRefresh() end
  end
  local function onTheme()
    for _, r in ipairs(page.rows) do r.measured = nil end
    page:QueueRefresh()
  end
  local function onCombat() page:QueueRefresh() end
  local listening, listenOwner = false, nil
  local function listen(on)
    local Bus = ns.Bus
    if listening then
      Bus:Unlisten(listenOwner, "KS_SETTING_CHANGED", onSetting)
      Bus:Unlisten(listenOwner, "KS_THEME_CHANGED", onTheme)
      if hasElements then
        Bus:UnregisterEvent(listenOwner, "PLAYER_REGEN_DISABLED", onCombat)
        Bus:UnregisterEvent(listenOwner, "PLAYER_REGEN_ENABLED", onCombat)
      end
      listening, listenOwner = false, nil
    end
    if not on then return end
    local owner = page:ListenOwner()
    listening, listenOwner = true, owner
    Bus:Listen(owner, "KS_SETTING_CHANGED", onSetting)
    Bus:Listen(owner, "KS_THEME_CHANGED", onTheme)
    if hasElements then
      Bus:RegisterEvent(owner, "PLAYER_REGEN_DISABLED", onCombat)
      Bus:RegisterEvent(owner, "PLAYER_REGEN_ENABLED", onCombat)
    end
  end
  page.listen = listen
  -- Whose listeners they are: the plugin's ctx while it runs (its teardown removes them), else the host's.
  function page:ListenOwner()
    local owner = self.ctx
    if owner and not owner.active then owner = nil end
    return owner
  end
  -- A page shown while its plugin turned on or off listens again under the right owner at its next refresh. The
  -- plugin turned off and on again in one pass (a plan change) keeps the same ctx, but its teardown took the
  -- listeners: listening again then too.
  local function heard()
    for _, l in ipairs(ns.Bus.messages["KS_SETTING_CHANGED"] or NONE) do
      if l.fn == onSetting and l.owner == listenOwner then return true end
    end
    return false
  end
  function page:Relisten()
    if self:IsVisible() and (not listening or listenOwner ~= self:ListenOwner() or not heard()) then listen(true) end
  end
  page:HookScript("OnShow", function(self)
    listen(true)
    -- Shown again: what changed while it was hidden, and a density change since, show now.
    if self.stale or self.metrics ~= metricKey() then
      self.stale = nil
      self:Refresh()
    end
  end)
  page:HookScript("OnHide", function(self)
    listen(false)
    self.stale = true
  end)
  -- Hidden for good (its plugin went off, its element was removed): no listeners left.
  function page:Release()
    listen(false)
    self:Hide()
  end
  page:Refresh()
  if page:IsVisible() then listen(true) end
  return page
end

-- A page for a list of the plugin's options chosen by the plugin (hidden ones included): its settings for one
-- element, say. The caller keeps and reuses it. store, when given, holds the values the rows show and change in
-- place of the plugin's settings (a set of values the plugin keeps itself, such as one of the unit frames'
-- layouts); the rows still check each value against its option first:
--   Get(key) -> value                the value in effect
--   Set(key, value) -> ok, message   value nil: back to what it takes when unset
--   IsInherited(key) -> bool         nothing set here (no Reset, and the note says where the value comes from)
--   InheritLabel(opt) -> text        optional: that note ("same as Default")
--   IsDisabled(opt) -> off, reason   optional: the row's dependency, with these values (default: the option's own
--                                    requires and disabled, read through Get)
--   Note(opt) -> text or nil          optional: a word added after the row's note ("applies after combat")
-- The page refreshes on the plugin's setting changes, as every page does; a store that keeps its values in one of
-- the plugin's settings gets that for free. page.store may be replaced (a page shown again for another set of
-- values); refresh the page after.
function OptionsGen:List(parent, pluginId, options, store)
  return buildPage(parent, pluginId, options, true, store)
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
    -- Shown again, it refreshed already (OnShow) unless it never was hidden.
    if page.refreshedAt == nil or page.refreshedAt ~= GetTime() then page:Refresh() end
    return page
  end
  page = buildPage(parent, pluginId, Settings:Options(pluginId), false)
  self.pages[pluginId] = page
  return page
end

-- A set of a plugin's option pages in one holder (ctx:OptionPages): its frame settings, one page per frame or
-- per layout, say. set:Show(sig, keys, store) shows the page for a signature (made the first time from those option
-- keys, in that order, hidden ones included, unknown ones skipped; store as for List, and a later Show may pass
-- another), hides the others and returns it; onHeight(h) runs with the shown page's height whenever it changes.
-- set:Drop(sig) releases and forgets one page (sig a function: every page whose signature it says yes to), for values
-- no longer there (a deleted layout); returns how many. set:Release() hides them all and drops them (the plugin's
-- teardown removes their listeners in any case).
function OptionsGen:Pages(ctx, holder, onHeight)
  local set = { pages = {} }
  local function follow(page)
    if set.shown == page and onHeight then onHeight(page:GetHeight()) end
  end
  function set:Show(sig, keys, store)
    sig = sig ~= nil and sig or ""
    for s, page in pairs(self.pages) do
      if s ~= sig then page:Hide() end
    end
    local page = self.pages[sig]
    if not page then
      local opts = {}
      for _, key in ipairs(type(keys) == "table" and keys or {}) do
        local o = Settings:Find(ctx.id, key)
        if o then opts[#opts + 1] = o end
      end
      page = buildPage(holder, ctx.id, opts, true, store, ctx)
      page:HookScript("OnSizeChanged", follow)
      self.pages[sig] = page
    else
      page.store = store
    end
    self.shown = page
    page:ClearAllPoints()
    page:SetPoint("TOPLEFT")
    page:SetPoint("RIGHT")
    page:Show()
    page:Refresh()
    follow(page)
    return page
  end
  function set:Drop(sig)
    local match = type(sig) == "function" and sig or function(s) return s == sig end
    local n = 0
    for s, page in pairs(self.pages) do
      if match(s) then
        page:Release()
        self.pages[s] = nil
        if self.shown == page then self.shown = nil end
        n = n + 1
      end
    end
    return n
  end
  function set:Release()
    for _, page in pairs(self.pages) do page:Release() end
    self.pages, self.shown = {}, nil
  end
  return set
end

-- Keystone_ActionBars: the pure part of the foundation (docs/ACTIONBARS.md §4.2-§4.6). No game API: the specs run it
-- in LuaJIT (Keystone/tests/specs/ActionBars.lua). The bar set, button slots and names, a bar's size and grid, the
-- arrangements' default places, the split of a visibility rule into a secure driver and a host fade, the macro text
-- check, LibActionButton's config from the settings, and the text style flags.
local _, ns = ...
local Model = {}
ns.Model = Model

Model.BUTTONS = 12   -- buttons on a page
Model.STATES = 18    -- every button gets states 1-18 (11, 12 and 16-18 for whatever a takeover hands out)

-- The thirteen action bars (decision 1), named as the game names them. page: the game's action page; binding: the
-- game's binding name ("%d" the button), nil for the bars without one (Keystone's binding mode binds them with CLICK);
-- toggle: the place of the bar in GetActionBarToggles() (bars 2-8 follow the game's "Action Bars" toggles while
-- unset); on: the default without that (decision 2); perRow: the default buttons per row.
Model.BARS = {
  { id = "bar1", label = "Bar 1", page = 1, binding = "ACTIONBUTTON%d", on = true, perRow = 12 },
  { id = "bar2", label = "Bar 2", page = 6, binding = "MULTIACTIONBAR1BUTTON%d", toggle = 1, on = true, perRow = 12 },
  { id = "bar3", label = "Bar 3", page = 5, binding = "MULTIACTIONBAR2BUTTON%d", toggle = 2, on = true, perRow = 12 },
  { id = "bar4", label = "Bar 4", page = 3, binding = "MULTIACTIONBAR3BUTTON%d", toggle = 3, on = false, perRow = 1 },
  { id = "bar5", label = "Bar 5", page = 4, binding = "MULTIACTIONBAR4BUTTON%d", toggle = 4, on = false, perRow = 1 },
  { id = "bar6", label = "Bar 6", page = 13, binding = "MULTIACTIONBAR5BUTTON%d", toggle = 5, on = false, perRow = 12 },
  { id = "bar7", label = "Bar 7", page = 14, binding = "MULTIACTIONBAR6BUTTON%d", toggle = 6, on = false, perRow = 12 },
  { id = "bar8", label = "Bar 8", page = 15, binding = "MULTIACTIONBAR7BUTTON%d", toggle = 7, on = false, perRow = 12 },
  { id = "page2", label = "Bar 1, page 2", page = 2, on = false, perRow = 12 },
  { id = "class1", label = "Class bar 1", page = 7, on = false, perRow = 12 },
  { id = "class2", label = "Class bar 2", page = 8, on = false, perRow = 12 },
  { id = "class3", label = "Class bar 3", page = 9, on = false, perRow = 12 },
  { id = "class4", label = "Class bar 4", page = 10, on = false, perRow = 12 },
}

-- The other bars (§4.8, built in PetBar, StanceBar, TotemBar, BagBar and MicroMenu): what the foundation needs to
-- know of them (their toggles, panels and default places). buttons, perRow, size and spacing (or w and h for a
-- fixed panel) are only the default place's guess at their size; each bar's own file sizes its panel.
Model.EXTRA = {
  { id = "pet", label = "Pet bar", buttons = 10, perRow = 10, size = 30, spacing = 2 },
  { id = "stance", label = "Stance bar", hint = "for classes with forms or stances", buttons = 4, perRow = 10, size = 30,
    spacing = 2 },
  { id = "totem", label = "Totem bar", hint = "shamans", buttons = 6, perRow = 6, size = 30, spacing = 4 },
  { id = "bags", label = "Bag bar", buttons = 5, perRow = 6, size = 40, spacing = 0 },
  { id = "micro", label = "Micro menu", w = 11 * 32 + 10, h = 40 },
  { id = "queue", label = "Group finder eye", w = 45, h = 45 },
}

local BY_ID = {}
for _, d in ipairs(Model.BARS) do d.action = true BY_ID[d.id] = d end
for _, d in ipairs(Model.EXTRA) do BY_ID[d.id] = d end

-- A bar's definition (an action bar's or another bar's), or nil.
function Model.Def(id) return BY_ID[id] end
function Model.IsActionBar(id) local d = BY_ID[id] return d ~= nil and d.action == true end

-- Names and keys ------------------------------------------------------------------------------------------------------
function Model.PanelId(id) return "bar." .. id end
function Model.Key(id, field) return id .. "_" .. field end
-- "bar2_size" -> "bar2", "size"; nil for a key that isn't a bar's.
function Model.SplitKey(key)
  if type(key) ~= "string" then return nil end
  local id, field = key:match("^(%w+)_(.+)$")
  if id and BY_ID[id] then return id, field end
  return nil
end

-- A button's slot is unique across bars: (page - 1) * 12 + i, 1-180 (pages 1-15).
function Model.Slot(page, i) return (page - 1) * Model.BUTTONS + i end
function Model.ButtonName(def, i) return "KeystoneActionButton" .. Model.Slot(def.page, i) end
function Model.HeaderName(id) return "KeystoneActionBar_" .. id end

-- Which of the page's 12 actions button i shows with the bar's First button (offset 1-12); past the 12th it wraps.
function Model.ActionIndex(offset, i)
  offset = math.max(1, math.min(Model.BUTTONS, math.floor(tonumber(offset) or 1)))
  return (offset - 1 + i - 1) % Model.BUTTONS + 1
end
-- The action slot button i shows on page p.
function Model.Action(page, offset, i) return (page - 1) * Model.BUTTONS + Model.ActionIndex(offset, i) end

-- The game's binding name for button i of a bar (nil: the bar has none), and the CLICK binding of a button frame.
function Model.Binding(def, i)
  if not (def and def.binding) then return nil end
  return def.binding:format(i)
end
function Model.ClickBinding(name) return "CLICK " .. name .. ":Keybind" end

-- Size and grid -------------------------------------------------------------------------------------------------------
local EPS = 1e-6

-- The bar's size for n buttons, perRow per row, at button size and spacing: c columns (no more than buttons), r rows.
function Model.BarSize(n, perRow, size, spacing)
  n = math.max(1, math.floor(n or 1))
  perRow = math.max(1, math.floor(perRow or n))
  local c = math.min(perRow, n)
  local r = math.ceil(n / perRow)
  return c * size + (c - 1) * spacing, r * size + (r - 1) * spacing
end

-- The grid the mover's grip draws (decision 3): how many buttons fit across and down a size; buttons at most 12.
-- Returns perRow, rows, buttons.
function Model.FitGrid(w, h, size, spacing)
  local step = size + spacing
  local perRow = math.max(1, math.min(Model.BUTTONS, math.floor((w + spacing) / step + EPS)))
  local rows = math.max(1, math.min(Model.BUTTONS, math.floor((h + spacing) / step + EPS)))
  return perRow, rows, math.min(Model.BUTTONS, perRow * rows)
end

-- Each button's offset from the bar's top left corner ({ x, y }, y downward), for n buttons, perRow per row.
-- order: "ltr" (left to right), "rtl" (right to left) or "mid" (each row centred, a short last row too); firstRow:
-- "top" (the first buttons in the top row) or "bottom".
function Model.Grid(n, perRow, size, spacing, order, firstRow)
  n = math.max(1, math.floor(n or 1))
  perRow = math.max(1, math.floor(perRow or n))
  local cols = math.min(perRow, n)
  local rows = math.ceil(n / perRow)
  local step = size + spacing
  local width = cols * size + (cols - 1) * spacing
  local out = {}
  for i = 1, n do
    local r, c = math.floor((i - 1) / perRow), (i - 1) % perRow
    local inRow = math.min(perRow, n - r * perRow)
    local x
    if order == "rtl" then
      x = (cols - 1 - c) * step
    elseif order == "mid" then
      local rowWidth = inRow * size + (inRow - 1) * spacing
      x = (width - rowWidth) / 2 + c * step
    else
      x = c * step
    end
    local y = (firstRow == "bottom" and (rows - 1 - r) or r) * step
    out[i] = { x = x, y = y }
  end
  return out
end

-- Default places (the Arrangement, §4.11) --------------------------------------------------------------------------------
Model.ARRANGEMENTS = {
  { value = "game", text = "Like the game" },
  { value = "wide", text = "Two bars wide" },
  { value = "stacked", text = "Three stacked" },
}
Model.BASE_Y = 36  -- Bar 1's bottom: above the XP bar's default (BOTTOM, y 4, 26 tall)
local GAP, EDGE = 4, 4
-- The bars that stack up from the bottom centre, in order (bars 4 and 5 go to the right edge, or beside the stack).
local STACK = { "bar1", "bar2", "bar3", "bar6", "bar7", "bar8", "page2", "class1", "class2", "class3", "class4" }

-- A bar's size and whether it is on, at the defaults (36 px buttons, 2 px spacing, 12 buttons, the default per row).
function Model.DefaultDims(id)
  local d = BY_ID[id]
  if not d then return 0, 0, false end
  if d.action then
    local w, h = Model.BarSize(Model.BUTTONS, d.perRow, 36, 2)
    return w, h, d.on
  end
  if d.w then return d.w, d.h, true end
  local w, h = Model.BarSize(d.buttons, d.perRow, d.size, d.spacing)
  return w, h, true
end

local function place(point, x, y, w, h)
  return { point = point, rel = "UIParent", relPoint = point, x = x, y = y, w = w, h = h }
end

-- Every bar's default place for an arrangement ("game", "wide", "stacked"; anything else is "game"). dims(id) gives
-- a bar's size now and whether it is on (default Model.DefaultDims): bars that are on stack first, so turning a bar on
-- puts it at the top of the stack, and the pet, stance and totem bars sit above the bars that are on. Returns
-- id -> { point, rel, relPoint, x, y, w, h } (UIParent).
function Model.DefaultPlaces(arrangement, dims)
  dims = dims or Model.DefaultDims
  local size = {}
  local function d(id)
    local s = size[id]
    if not s then
      local w, h, on = dims(id)
      s = { w = w or 0, h = h or 0, on = on ~= false }
      size[id] = s
    end
    return s
  end
  local order = {}
  for _, id in ipairs(STACK) do if d(id).on then order[#order + 1] = id end end
  for _, id in ipairs(STACK) do if not d(id).on then order[#order + 1] = id end end
  local out = {}
  local y, top, width = Model.BASE_Y, Model.BASE_Y, 0
  if arrangement == "wide" then
    local i = 1
    while i <= #order do
      local a, b = order[i], order[i + 1]
      local sa, sb = d(a), b and d(b)
      local total = sa.w + (sb and (GAP + sb.w) or 0)
      out[a] = place("BOTTOM", -total / 2 + sa.w / 2, y, sa.w, sa.h)
      if sb then out[b] = place("BOTTOM", total / 2 - sb.w / 2, y, sb.w, sb.h) end
      y = y + math.max(sa.h, sb and sb.h or 0) + GAP
      if sa.on or (sb and sb.on) then
        top = y
        width = math.max(width, total)
      end
      i = i + 2
    end
  else
    for _, id in ipairs(order) do
      local s = d(id)
      out[id] = place("BOTTOM", 0, y, s.w, s.h)
      y = y + s.h + GAP
      if s.on then
        top = y
        width = math.max(width, s.w)
      end
    end
  end
  local s4, s5 = d("bar4"), d("bar5")
  if arrangement == "stacked" then
    -- Beside the stack: Bar 4 to its right, Bar 5 to its left, bottoms level with Bar 1's.
    out.bar4 = place("BOTTOM", width / 2 + GAP + s4.w / 2, Model.BASE_Y, s4.w, s4.h)
    out.bar5 = place("BOTTOM", -(width / 2 + GAP + s5.w / 2), Model.BASE_Y, s5.w, s5.h)
  else
    out.bar4 = place("RIGHT", -EDGE, 0, s4.w, s4.h)
    out.bar5 = place("RIGHT", -EDGE - (s4.on and (s4.w + GAP) or 0), 0, s5.w, s5.h)
  end
  -- Above the bars that are on: the stance bar at the left, the pet bar at the right, the totem bar over them.
  width = math.max(width, 1)
  local st, tt, pt = d("stance"), d("totem"), d("pet")
  out.stance = place("BOTTOM", -width / 2 + st.w / 2, top, st.w, st.h)
  out.pet = place("BOTTOM", width / 2 - pt.w / 2, top, pt.w, pt.h)
  out.totem = place("BOTTOM", 0, top + math.max(st.h, pt.h) + GAP, tt.w, tt.h)
  -- The bottom right corner: the micro menu, the bag bar above it, the group finder eye left of the bags.
  local bg, mc, qu = d("bags"), d("micro"), d("queue")
  out.micro = place("BOTTOMRIGHT", -EDGE, EDGE, mc.w, mc.h)
  out.bags = place("BOTTOMRIGHT", -EDGE, EDGE + mc.h + GAP, bg.w, bg.h)
  out.queue = place("BOTTOMRIGHT", -EDGE - bg.w - GAP, EDGE + mc.h + GAP, qu.w, qu.h)
  return out
end

function Model.DefaultPlace(arrangement, id, dims) return Model.DefaultPlaces(arrangement, dims)[id] end

-- Visibility (§4.6) -----------------------------------------------------------------------------------------------------
local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
local function split(s, sep)
  local out = {}
  for part in (s .. sep):gmatch("(.-)" .. sep) do out[#out + 1] = trim(part) end
  return out
end

-- The host's rule language ("[combat] show; [mod:alt] show; fade") as clauses { conds = { ... }, action }, or nil and
-- why: the host's own reading (K.ParseVisibility), through the plugin's K (ns.K, Plugin.lua), asked when a rule is
-- split.
local function parseRule(s) return ns.K.ParseVisibility(s) end

-- The rule's conditions as macro conditions: each a list of alternatives (any of them), each alternative the
-- conditions it needs together. "noparty" is two alternatives in macro terms.
local MACRO = {
  combat = { { "combat" } }, nocombat = { { "nocombat" } },
  group = { { "group" } }, nogroup = { { "nogroup" } },
  raid = { { "group:raid" } }, noraid = { { "nogroup:raid" } },
  party = { { "group:party", "nogroup:raid" } }, noparty = { { "nogroup" }, { "group:raid" } },
  mounted = { { "mounted" } }, nomounted = { { "nomounted" } },
  target = { { "@target", "exists" } }, notarget = { { "@target", "noexists" } },
  mod = { { "mod" } }, nomod = { { "nomod" } },
  ["mod:alt"] = { { "mod:alt" } }, ["nomod:alt"] = { { "nomod:alt" } },
  ["mod:shift"] = { { "mod:shift" } }, ["nomod:shift"] = { { "nomod:shift" } },
  ["mod:ctrl"] = { { "mod:ctrl" } }, ["nomod:ctrl"] = { { "nomod:ctrl" } },
}
-- Conditions macros don't have: read now (bake) and built again when they change (§4.6 rule 2).
Model.BAKED = { "instance", "instance:dungeon", "instance:raid", "instance:battleground", "resting", "role:tank",
  "role:healer", "role:damage" }
local BAKED = {}
for _, c in ipairs(Model.BAKED) do BAKED[c] = true end

local function base(c)
  if c:sub(1, 2) == "no" then
    local b = c:sub(3)
    if BAKED[b] or b == "mouseover" then return b, true end
  end
  return c, false
end

-- The unit a clause names (@target) goes first in it.
local function ordered(alt)
  local out = {}
  for _, c in ipairs(alt) do if c:sub(1, 1) == "@" then out[#out + 1] = c end end
  for _, c in ipairs(alt) do if c:sub(1, 1) ~= "@" then out[#out + 1] = c end end
  return out
end

local function clauseText(conds, action)
  if #conds == 0 then return action end
  return "[" .. table.concat(conds, ",") .. "] " .. action
end

local function joined(prefix, parts)
  local all = {}
  if type(prefix) == "string" and trim(prefix) ~= "" then all[1] = trim(prefix) end
  for _, p in ipairs(parts) do all[#all + 1] = p end
  return table.concat(all, "; ")
end

-- Splits a bar's visibility rule (the host's language) into what holds in combat and what only fades (§4.6):
--   driver  macro conditions for RegisterStateDriver(header, "vis", driver): "show" or "hide"
--   host    a rule for ctx:SetPanelVisibility that never hides (opacity only)
--   fade    the idle fade to pass with it ({ idleAlpha, delay })
-- bake(name) answers a condition macros don't have ("resting", "role:healer", ...) now. prefix: macro clauses that
-- come first (the paging editor's "Hide this bar" entries, the pet bar's "[nopet] hide"). macro: the bar's own
-- Visibility macro, which replaces the rule for the driver (the host rule is then "show"). idleAlpha: the plugin's
-- Idle opacity (default 0.3).
function Model.SecureVisibility(rule, bake, prefix, macro, idleAlpha)
  local normal = { idleAlpha = idleAlpha or 0.3, delay = 4 }
  if type(macro) == "string" and trim(macro) ~= "" then
    return joined(prefix, { trim(macro) }), "show", normal
  end
  local rules = parseRule(rule)
  if not rules then return joined(prefix, { "show" }), "show", normal end
  bake = bake or function() return false end
  local mouse = false
  for _, r in ipairs(rules) do
    for _, c in ipairs(r.conds) do
      if base(c) == "mouseover" then mouse = true end
    end
  end
  -- The driver: each clause's macro conditions, up to the first that always holds.
  local parts, final = {}, false
  for _, r in ipairs(rules) do
    if final then break end
    local action = r.action == "hide" and "hide" or "show"
    local alts, drop = { {} }, false
    for _, c in ipairs(r.conds) do
      local b, neg = base(c)
      if b == "mouseover" then
        -- Under the mouse: a clause that shows counts as true, one that hides as false (rule 4).
        if action == "hide" then drop = true end
      elseif BAKED[b] then
        local v = bake(b) and true or false
        if neg then v = not v end
        if not v then drop = true end
      elseif MACRO[c] then
        local nextAlts = {}
        for _, alt in ipairs(alts) do
          for _, add in ipairs(MACRO[c]) do
            local a = {}
            for _, x in ipairs(alt) do a[#a + 1] = x end
            for _, x in ipairs(add) do a[#a + 1] = x end
            nextAlts[#nextAlts + 1] = a
          end
        end
        alts = nextAlts
      else
        drop = true
      end
      if drop then break end
    end
    if not drop then
      for _, alt in ipairs(alts) do
        parts[#parts + 1] = clauseText(ordered(alt), action)
        if #alt == 0 then final = true break end
      end
    end
  end
  if not final then parts[#parts + 1] = "show" end
  -- The host: the rule with every hide read as show (as fade, with Mouse over it).
  local host = {}
  for _, r in ipairs(rules) do
    local action = r.action
    if action == "hide" then action = mouse and "fade" or "show" end
    host[#host + 1] = clauseText(r.conds, action)
  end
  local fade = mouse and { idleAlpha = 0, delay = 0.5 } or normal
  return joined(prefix, parts), table.concat(host, "; "), fade
end

-- Macro text a player typed (a bar's Visibility macro, a custom paging text): one line, at most 500 characters,
-- clauses separated by ";", each optional [conditions] groups (balanced, not nested) and one word. Empty is fine.
Model.MACRO_MAX = 500
function Model.ValidMacro(text)
  if text == nil or text == "" then return true end
  if type(text) ~= "string" then return false, "expected text" end
  if #text > Model.MACRO_MAX then return false, "at most " .. Model.MACRO_MAX .. " characters" end
  if text:find("[\r\n]") then return false, "one line" end
  local depth = 0
  for ch in text:gmatch("[%[%]]") do
    if ch == "[" then
      if depth > 0 then return false, "brackets can't be nested" end
      depth = 1
    else
      if depth == 0 then return false, "a ] without its [" end
      depth = 0
    end
  end
  if depth ~= 0 then return false, "a [ without its ]" end
  local clauses = split(text, ";")
  if clauses[#clauses] == "" then clauses[#clauses] = nil end
  for _, clause in ipairs(clauses) do
    local rest = clause:gsub("%b[]", "")
    rest = trim(rest)
    if rest == "" then return false, "each part needs a word after its conditions" end
    if not rest:match("^[%w_:%-%.]+$") then return false, "cannot read '" .. clause .. "'" end
  end
  return true
end

-- LibActionButton (§4.4.1) -----------------------------------------------------------------------------------------------
local function rgb(hex, fallback)
  if type(hex) ~= "string" then hex = fallback end
  hex = hex:gsub("#", "")
  if not hex:match("^%x%x%x%x%x%x") then hex = fallback end
  return { tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255 }
end
Model.RANGE_COLOR, Model.POWER_COLOR = "CC1A1A", "8080FF"
local FLYOUT = { UP = "UP", DOWN = "DOWN", LEFT = "LEFT", RIGHT = "RIGHT" }

-- LibActionButton's config from the settings (a new table each time). v: range ("off", "button", "hotkey"),
-- rangeColor, powerColor (hex), showTooltip, tooltipCombat, hotkeys, macros, equipped, grid, flyout,
-- cooldownNumbers ("game", "on", "off"), castAnim, keyBoundTarget (the game's binding name, or nil), text (the text
-- blocks' config, Looks.lua; nil: the library's own).
function Model.LabConfig(v)
  v = v or {}
  local range = "hotkey"
  if v.range == "off" then range = "none" elseif v.range == "button" then range = "button" end
  local tooltip = "enabled"
  if v.showTooltip == false then tooltip = "disabled" elseif v.tooltipCombat == false then tooltip = "nocombat" end
  local cooldown
  if v.cooldownNumbers == "on" then cooldown = true elseif v.cooldownNumbers == "off" then cooldown = false end
  return {
    outOfRangeColoring = range,
    tooltip = tooltip,
    colors = { range = rgb(v.rangeColor, Model.RANGE_COLOR), mana = rgb(v.powerColor, Model.POWER_COLOR) },
    hideElements = { macro = v.macros == false, hotkey = v.hotkeys == false, equipped = v.equipped == false,
      border = false, borderIfEmpty = false },
    showGrid = v.grid and true or false,
    flyoutDirection = FLYOUT[v.flyout] or "UP",
    cooldownCount = cooldown,
    actionButtonUI = true,
    spellCastVFX = v.castAnim ~= false,
    keyBoundTarget = v.keyBoundTarget or false,
    keyBoundClickButton = "Keybind",
    text = v.text,
  }
end

-- A text style's font flags and whether a 1 px shadow goes with it (the host's TEXT_STYLES keys); nil for
-- "keystone" or nothing (the Appearance text style: the caller asks the theme).
local FLAGS = {
  none = { "", false }, outline = { "OUTLINE", false }, thick = { "THICKOUTLINE", false },
  shadow = { "", true }, outlineShadow = { "OUTLINE", true },
}
function Model.TextFlags(style)
  local f = FLAGS[style or ""]
  if not f then return nil end
  return f[1], f[2]
end

-- Settings ---------------------------------------------------------------------------------------------------------------
-- The routes a setting's refresh may name (Plugin.lua, AB.Routes; the host calls them as P.routes): the foundation's,
-- then paging's, the looks', and the other bars'. The specs check every option names one of these.
Model.ROUTES = { "layout", "buttons", "config", "alpha", "clicks", "visibility", "bars", "arrangement",
  "paging", "targets", "modclick", "texts", "pet", "stance", "totem", "bags", "micro", "queue" }

-- The settings page's parts (AB.Parts), in the house's order, with the header each starts with. Buttons is the
-- plugin's own section: how the buttons answer (range and power tints, lock, key press, key bindings). The
-- arrangement sits under Content with the bars it places, Key bindings under Buttons (settings review 2026-11-28).
Model.PARTS = {
  { key = "look", label = "Look" }, { key = "content", label = "Content" }, { key = "buttons", label = "Buttons" },
  { key = "clicks", label = "Clicks" },
  { key = "visibility", label = "Visibility" }, { key = "advanced", label = "Advanced" },
}

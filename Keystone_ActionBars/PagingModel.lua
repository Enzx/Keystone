-- Keystone_ActionBars: the pure part of paging and targeting (docs/ACTIONBARS.md §2.3, §4.5, §4.6). No game API: the
-- specs run it in LuaJIT (Keystone/tests/specs/ActionBarsPaging.lua). The forms each class pages by, the page
-- choices, a bar's paging data (its default, a stored table read over it, one field changed, an imported table
-- cleaned), the page driver and the visibility clauses its "Hide this bar" entries become, and the target drivers of
-- mouse-over casting and auto-assist.
--
-- A bar's paging data (the <id>_paging setting, stored as a table, replaced on every change):
--   { taken = "game" | "none" | "hide", ctrl = p, alt = p, shift = p, pageKeys = bool,
--     forms = { [CLASS] = { [formId] = p } }, default = page, customOn = bool, custom = "macro text" }
-- p is 0 (don't change), a page (1-10, 13-15) or -1 (hide this bar); default is a page. A field the stored table
-- lacks takes the bar's default (PagingModel.Default), so each row of the editor has its own Reset.
local _, ns = ...
local PM = {}
ns.PagingModel = PM

PM.KEEP, PM.HIDE = 0, -1

-- The forms and stances each class pages by on this client (§2.3): the bonus bar the game raises while the form is
-- up (the game's own page is 6 + bonus), the spell that makes it, and the page Bar 1 shows by default. Prowling is
-- not a form of its own: Cat Form while stealthed ("[bonusbar:1,stealth]"), checked before Cat Form.
PM.FORMS = {
  DRUID = {
    { id = "cat", label = "Cat Form", spell = 768, bonus = 1, page = 7 },
    { id = "prowl", label = "Prowling (Cat Form)", spell = 5215, bonus = 1, stealth = true, page = 0 },
    { id = "bear", label = "Bear Form", spell = 5487, bonus = 3, page = 9 },
    { id = "moonkin", label = "Moonkin Form", spell = 24858, bonus = 4, page = 10 },
  },
  ROGUE = {
    { id = "stealth", label = "Stealth", spell = 1784, bonus = 1, page = 7 },
  },
  WARRIOR = {
    { id = "battle", label = "Battle Stance", spell = 2457, bonus = 1, page = 7 },
    { id = "defensive", label = "Defensive Stance", spell = 71, bonus = 2, page = 8 },
    { id = "berserker", label = "Berserker Stance", spell = 2458, bonus = 3, page = 9 },
  },
}
-- Every form once, in the classes' order (the editor declares a row for each).
PM.FORM_LIST = {}
local FORM_OF = {} -- class -> form id -> form
for _, class in ipairs({ "DRUID", "ROGUE", "WARRIOR" }) do
  FORM_OF[class] = {}
  for _, f in ipairs(PM.FORMS[class]) do
    FORM_OF[class][f.id] = f
    PM.FORM_LIST[#PM.FORM_LIST + 1] = f
  end
end

-- The forms of a class, or an empty list.
function PM.Forms(class) return PM.FORMS[class or ""] or {} end

-- Page choices --------------------------------------------------------------------------------------------------------
-- The pages a bar can show, named after the bar that shows each by default ("Page 6 (Bar 2)").
local function pageNames()
  local names = {}
  local bars = ns.Model and ns.Model.BARS or {}
  for _, d in ipairs(bars) do names[d.page] = d.label end
  return names
end
local NAMES = pageNames()
PM.PAGES = {}
for page = 1, 15 do
  if NAMES[page] then PM.PAGES[#PM.PAGES + 1] = page end
end
local IS_PAGE = {}
for _, p in ipairs(PM.PAGES) do IS_PAGE[p] = true end

-- "Otherwise": a page. Every other row: don't change, a page, or hide the bar.
PM.PAGE_CHOICES = {}
for _, p in ipairs(PM.PAGES) do
  PM.PAGE_CHOICES[#PM.PAGE_CHOICES + 1] = { value = p, text = ("Page %d (%s)"):format(p, NAMES[p]) }
end
PM.PAGE_VALUES = { { value = PM.KEEP, text = "Don't change" } }
for _, c in ipairs(PM.PAGE_CHOICES) do PM.PAGE_VALUES[#PM.PAGE_VALUES + 1] = c end
PM.PAGE_VALUES[#PM.PAGE_VALUES + 1] = { value = PM.HIDE, text = "Hide this bar" }

PM.TAKEN_VALUES = {
  { value = "game", text = "The game's bar" },
  { value = "none", text = "Don't change" },
  { value = "hide", text = "Hide this bar" },
}
local TAKEN = { game = true, none = true, hide = true }
PM.MODIFIERS = { "ctrl", "alt", "shift" }

local function int(v)
  v = tonumber(v)
  if not v or v ~= math.floor(v) then return nil end
  return v
end
-- A row's value (0, a page, -1), or nil.
function PM.RowPage(v)
  v = int(v)
  if v == PM.KEEP or v == PM.HIDE or (v and IS_PAGE[v]) then return v end
  return nil
end
-- A page ("Otherwise"), or nil.
function PM.Page(v)
  v = int(v)
  if v and IS_PAGE[v] then return v end
  return nil
end

-- Data -------------------------------------------------------------------------------------------------------------
local function copy(t)
  local out = {}
  for k, v in pairs(t or {}) do out[k] = v end
  return out
end

-- A bar's paging when nothing is set (a new table each time; nil for a bar that isn't an action bar). Bar 1 pages
-- like the game (decision 5): taken over, the page keys and each form of the class at the game's page (Prowling
-- off). Every other bar stays on its own page.
function PM.Default(id, class)
  local def = ns.Model and ns.Model.Def(id)
  if not (def and def.action) then return nil end
  local d = { taken = "none", ctrl = PM.KEEP, alt = PM.KEEP, shift = PM.KEEP, pageKeys = false, forms = {},
    default = def.page, customOn = false, custom = "" }
  if id == "bar1" then
    d.taken, d.pageKeys = "game", true
    local list = {}
    for _, f in ipairs(PM.Forms(class)) do list[f.id] = f.page end
    if class and PM.FORMS[class] then d.forms[class] = list end
  end
  return d
end

-- The data in effect: the stored table (cleaned, or nil) over the bar's default, field by field (a form's page per
-- class and form).
function PM.Effective(stored, id, class)
  local d = PM.Default(id, class)
  if not d then return nil end
  if type(stored) ~= "table" then return d end
  for _, k in ipairs({ "taken", "ctrl", "alt", "shift", "pageKeys", "default", "customOn", "custom" }) do
    if stored[k] ~= nil then d[k] = stored[k] end
  end
  local own = type(stored.forms) == "table" and stored.forms[class]
  if class and type(own) == "table" then
    local list = copy(d.forms[class])
    for k, v in pairs(own) do list[k] = v end
    d.forms[class] = list
  end
  return d
end

-- The editor's fields: "taken", "ctrl", "alt", "shift", "pageKeys", "default", "customOn", "custom", and
-- "form:<id>" (a form of the class). Field reads one from the data, IsSet says whether a stored table has it.
function PM.Field(data, field, class)
  if type(data) ~= "table" or type(field) ~= "string" then return nil end
  local form = field:match("^form:(.+)$")
  if form then
    local list = type(data.forms) == "table" and data.forms[class]
    return type(list) == "table" and list[form] or nil
  end
  return data[field]
end
function PM.IsSet(stored, field, class) return PM.Field(stored, field, class) ~= nil end

-- A new stored table with one field set (value nil: back to the bar's default); nil when nothing is left set.
-- The table given is not changed (stored tables are replaced, never changed in place).
function PM.Set(stored, field, value, class)
  local out = copy(type(stored) == "table" and stored or nil)
  if field == "custom" and value == "" then value = nil end
  local form = type(field) == "string" and field:match("^form:(.+)$")
  if form then
    if not class then return next(out) and out or nil end
    local forms = copy(type(out.forms) == "table" and out.forms or nil)
    local list = copy(type(forms[class]) == "table" and forms[class] or nil)
    list[form] = value
    forms[class] = next(list) and list or nil
    out.forms = next(forms) and forms or nil
  else
    out[field] = value
  end
  return next(out) and out or nil
end

-- A clean copy of a stored or imported table (the option's clean): known fields with allowed values, known
-- classes and their forms (every class is kept, not only the player's: a profile serves every character), the
-- custom text if it reads as macro text (Model.ValidMacro, at most 500 characters).
function PM.Clean(v)
  local out = {}
  if type(v) ~= "table" then return out end
  if TAKEN[v.taken] then out.taken = v.taken end
  for _, m in ipairs(PM.MODIFIERS) do out[m] = PM.RowPage(v[m]) end
  if type(v.pageKeys) == "boolean" then out.pageKeys = v.pageKeys end
  out.default = PM.Page(v.default)
  if type(v.customOn) == "boolean" then out.customOn = v.customOn end
  if type(v.custom) == "string" and v.custom ~= "" then
    local valid = ns.Model and ns.Model.ValidMacro
    if not valid or valid(v.custom) then out.custom = v.custom end
  end
  if type(v.forms) == "table" then
    local forms = {}
    for class, list in pairs(v.forms) do
      local known = FORM_OF[class]
      if known and type(list) == "table" then
        local keep = {}
        for form, p in pairs(list) do
          if known[form] then keep[form] = PM.RowPage(p) end
        end
        if next(keep) then forms[class] = keep end
      end
    end
    if next(forms) then out.forms = forms end
  end
  return out
end

-- The driver (§4.5.2) ---------------------------------------------------------------------------------------------
local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end

-- The page driver and the visibility clauses for one bar's data (effective, PM.Effective) and the player's class:
--   page    macro conditions to pages for RegisterStateDriver(header, "page", page); "possess" asks the snippet for
--           the page the game hands out
--   prefix  "[...] hide" clauses for the start of the bar's visibility driver (nil: none): the rows set to "Hide
--           this bar", in the same order. A hide below a row that pages is guarded by that row's negation, so the
--           first row that holds wins, top to bottom (Ctrl paging beats Bear Form hiding).
-- Priority: taken over, Ctrl, Alt, Shift, Bar 1 page keys, the forms (Prowling before Cat Form), Otherwise. Custom
-- paging, while on and not empty, is the page driver as typed and the rows make no clauses.
function PM.Driver(data, class)
  data = data or {}
  if data.customOn and type(data.custom) == "string" and trim(data.custom) ~= "" then
    return trim(data.custom), nil
  end
  local pages, hides, guards = {}, {}, {}
  local function page(cond, p) pages[#pages + 1] = "[" .. cond .. "] " .. tostring(p) end
  local function hide(cond)
    local all = { cond }
    for _, g in ipairs(guards) do all[#all + 1] = g end
    hides[#hides + 1] = "[" .. table.concat(all, ",") .. "] hide"
  end
  if data.taken == "game" then
    page("possessbar", "possess")
    page("shapeshift", "possess")
    guards[#guards + 1] = "nopossessbar"
    guards[#guards + 1] = "noshapeshift"
  elseif data.taken == "hide" then
    hide("possessbar")
    hide("shapeshift")
  end
  for _, m in ipairs(PM.MODIFIERS) do
    local p = PM.RowPage(data[m]) or PM.KEEP
    if p == PM.HIDE then
      hide("mod:" .. m)
    elseif p ~= PM.KEEP then
      page("mod:" .. m, p)
      guards[#guards + 1] = "nomod:" .. m
    end
  end
  if data.pageKeys then
    for i = 2, 6 do page("bar:" .. i, i) end
    -- The game's own page keys turn pages 1-6: off them is page 1.
    guards[#guards + 1] = "bar:1"
  end
  -- Forms: Prowling first; a form's bonus bar is up alone, so only Prowling guards Cat Form.
  local list = type(data.forms) == "table" and data.forms[class] or {}
  local forms, stealthPaged = {}, {}
  for _, f in ipairs(PM.Forms(class)) do if f.stealth then forms[#forms + 1] = f end end
  for _, f in ipairs(PM.Forms(class)) do if not f.stealth then forms[#forms + 1] = f end end
  for _, f in ipairs(forms) do
    local p = PM.RowPage(type(list) == "table" and list[f.id]) or PM.KEEP
    local cond = "bonusbar:" .. f.bonus .. (f.stealth and ",stealth" or "")
    if p == PM.HIDE then
      if not f.stealth and stealthPaged[f.bonus] then cond = cond .. ",nostealth" end
      hide(cond)
    elseif p ~= PM.KEEP then
      page(cond, p)
      if f.stealth then stealthPaged[f.bonus] = true end
    end
  end
  pages[#pages + 1] = tostring(PM.Page(data.default) or 1)
  return table.concat(pages, "; "), (#hides > 0) and table.concat(hides, "; ") or nil
end

-- Targets (mouse-over casting and auto-assist, §1.2 #64, #65) -----------------------------------------------------------
-- The target drivers of a bar: help (helpful spells), harm (harmful ones) and any (spells that are both or neither);
-- each a macro-condition string ending in "nil" (the button's own target), or nil when the bar needs none. o:
-- mouseover, assist (the bar's toggles), key ("ALT", "CTRL", "SHIFT" or "NONE": Mouse-over casting key), selfCast,
-- focusCast (the clicks' toggles: a unit set on the button would override the game's self- and focus-cast keys, so
-- they come first).
function PM.TargetDrivers(o)
  o = o or {}
  if not (o.mouseover or o.assist) then return nil, nil, nil end
  local mod = ""
  local key = type(o.key) == "string" and o.key:upper() or "NONE"
  if key == "ALT" or key == "CTRL" or key == "SHIFT" then mod = ",mod:" .. key:lower() end
  local help, harm, any = {}, {}, {}
  if o.selfCast then help[#help + 1] = "[mod:SELFCAST] player" end
  if o.focusCast then
    local focus = "[mod:FOCUSCAST,@focus,exists,nodead] focus"
    help[#help + 1] = focus
    harm[#harm + 1] = focus
  end
  if o.mouseover then
    help[#help + 1] = "[@mouseover,exists,help" .. mod .. "] mouseover"
    harm[#harm + 1] = "[@mouseover,exists,nodead,harm" .. mod .. "] mouseover"
    any[#any + 1] = "[@mouseover,exists,nodead" .. mod .. "] mouseover"
  end
  if o.assist then
    help[#help + 1] = "[help] nil"
    help[#help + 1] = "[@targettarget,exists,help] targettarget"
    harm[#harm + 1] = "[harm] nil"
    harm[#harm + 1] = "[@targettarget,exists,harm] targettarget"
  end
  local function driver(parts)
    parts[#parts + 1] = "nil"
    return table.concat(parts, "; ")
  end
  return driver(help), driver(harm), (#any > 0) and driver(any) or nil
end

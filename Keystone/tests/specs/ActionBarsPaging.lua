-- Action bars: paging and targeting (Keystone_ActionBars/PagingModel.lua; docs/ACTIONBARS.md §4.5, §5.4): the forms,
-- the page choices, a bar's default paging, the page driver and the hides it hands the visibility driver, the
-- cleaning of a stored or imported table, the editor's field edits, the target drivers, and the plugin's paging
-- options and snippets (every file of the plugin loaded offline). Offline-only: the plugin loads on demand.
local root = debug.getinfo(1, "S").source:match("^@(.-)Keystone[/\\]tests[/\\]specs[/\\][^/\\]+%.lua$") or ""

-- The plugin's own files in TOC order, loaded into a fresh namespace with a stand-in K (as the foundation's spec).
local function loadPlugin(ns)
  local fh = assert(io.open(root .. "Keystone_ActionBars/Keystone_ActionBars.toc", "r"))
  local files = {}
  for line in fh:lines() do
    line = line:gsub("\r$", ""):gsub("^%s+", ""):gsub("%s+$", "")
    if line:match("%.lua$") and not line:match("^#") and not line:match("^Libs[/\\]") then
      files[#files + 1] = (line:gsub("\\", "/"))
    end
  end
  fh:close()
  local K = { Options = ns.Presets, Format = ns.Format, Spots = ns.Util.Spots, ParseVisibility = ns.Layout.ParseVisibility }
  function K:NewPlugin(id)
    self.plugin = { id = id }
    return self.plugin
  end
  local env = setmetatable({}, { __index = _G })
  env._G = env
  env.LibStub = setmetatable({}, { __call = function(_, name) if name == "Keystone-1.0" then return K end end })
  local AB = {}
  for _, f in ipairs(files) do
    local chunk = assert(loadfile(root .. "Keystone_ActionBars/" .. f))
    setfenv(chunk, env)
    chunk("Keystone_ActionBars", AB)
  end
  return K.plugin, AB
end

local WARRIOR_BAR1 = "[possessbar] possess; [shapeshift] possess; [bar:2] 2; [bar:3] 3; [bar:4] 4; [bar:5] 5; "
  .. "[bar:6] 6; [bonusbar:1] 7; [bonusbar:2] 8; [bonusbar:3] 9; 1"

KeystoneSpec("Action bars paging: forms and page choices", function(T, ns)
  local PM = ns.ActionBarsPaging
  T.eq(#PM.Forms("DRUID"), 4)
  T.eq(#PM.Forms("ROGUE"), 1)
  T.eq(#PM.Forms("WARRIOR"), 3)
  T.eq(PM.Forms("PRIEST"), {}, "no Shadowform paging on this client (#61)")
  T.eq(PM.Forms(nil), {})
  local ids = {}
  for _, f in ipairs(PM.FORM_LIST) do
    T.ok(not ids[f.id], "one form per id: " .. f.id)
    ids[f.id] = true
    T.ok(f.id:match("^%w+$") ~= nil, "a form id a key can end with")
    T.ok(f.bonus >= 1 and f.bonus <= 4, "a bonus bar of the forms")
    T.ok(f.page == 0 or f.page == 6 + f.bonus, f.id .. ": the game's page is 6 + its bonus bar")
  end
  T.eq(#PM.FORM_LIST, 8)
  local cat, prowl = PM.Forms("DRUID")[1], PM.Forms("DRUID")[2]
  T.eq({ cat.id, cat.spell, cat.page }, { "cat", 768, 7 })
  T.eq({ prowl.id, prowl.stealth, prowl.page }, { "prowl", true, 0 }, "Prowling is off by default")
  -- Pages: those the game gives a bar (1-10, 13-15), named after the bar that shows each.
  T.eq(PM.PAGES, { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 13, 14, 15 })
  T.eq(PM.PAGE_VALUES[1], { value = 0, text = "Don't change" })
  T.eq(PM.PAGE_VALUES[#PM.PAGE_VALUES], { value = -1, text = "Hide this bar" })
  T.eq(#PM.PAGE_VALUES, 15)
  local text = {}
  for _, c in ipairs(PM.PAGE_CHOICES) do text[c.value] = c.text end
  T.eq(text[1], "Page 1 (Bar 1)")
  T.eq(text[2], "Page 2 (Bar 1, page 2)")
  T.eq(text[3], "Page 3 (Bar 4)")
  T.eq(text[6], "Page 6 (Bar 2)")
  T.eq(text[7], "Page 7 (Class bar 1)")
  T.eq(text[15], "Page 15 (Bar 8)")
  T.eq(#PM.PAGE_CHOICES, 13, "Otherwise is always a page")
  T.eq({ PM.RowPage(7), PM.RowPage(-1), PM.RowPage(0), PM.RowPage(11), PM.RowPage(7.5), PM.RowPage("x") },
    { 7, -1, 0, nil, nil, nil })
  T.eq({ PM.Page(13), PM.Page(0), PM.Page(-1), PM.Page(16) }, { 13, nil, nil, nil })
end)

KeystoneSpec("Action bars paging: each bar's default", function(T, ns)
  local PM = ns.ActionBarsPaging
  local d = PM.Default("bar1", "WARRIOR")
  T.eq(d, { taken = "game", ctrl = 0, alt = 0, shift = 0, pageKeys = true, default = 1, customOn = false, custom = "",
    forms = { WARRIOR = { battle = 7, defensive = 8, berserker = 9 } } }, "Bar 1 pages like the game (decision 5)")
  d = PM.Default("bar1", "DRUID")
  T.eq(d.forms.DRUID, { cat = 7, prowl = 0, bear = 9, moonkin = 10 })
  T.eq(PM.Default("bar1", "ROGUE").forms, { ROGUE = { stealth = 7 } })
  T.eq(PM.Default("bar1", "PRIEST").forms, {}, "a class without forms")
  T.eq(PM.Default("bar1", nil).taken, "game")
  for _, id in ipairs({ "bar2", "bar3", "page2", "class1", "bar8" }) do
    d = PM.Default(id, "DRUID")
    T.eq({ d.taken, d.pageKeys, d.ctrl, d.forms, d.default }, { "none", false, 0, {}, ns.ActionBarsModel.Def(id).page },
      id .. " stays on its own page")
  end
  T.eq(PM.Default("pet", "WARRIOR"), nil, "not an action bar")
  T.eq(PM.Default("nosuch", "WARRIOR"), nil)
  T.ok(PM.Default("bar1", "DRUID") ~= PM.Default("bar1", "DRUID"), "a new table each time")
end)

KeystoneSpec("Action bars paging: the page driver, as §4.5.2's examples", function(T, ns)
  local PM = ns.ActionBarsPaging
  local page, prefix = PM.Driver(PM.Default("bar1", "WARRIOR"), "WARRIOR")
  T.eq(page, WARRIOR_BAR1, "a warrior's Bar 1 by default")
  T.eq(prefix, nil, "nothing hides")
  local druid = PM.Effective({ forms = { DRUID = { prowl = 8 } } }, "bar1", "DRUID")
  page = PM.Driver(druid, "DRUID")
  T.eq(page, "[possessbar] possess; [shapeshift] possess; [bar:2] 2; [bar:3] 3; [bar:4] 4; [bar:5] 5; [bar:6] 6; "
    .. "[bonusbar:1,stealth] 8; [bonusbar:1] 7; [bonusbar:3] 9; [bonusbar:4] 10; 1", "a druid with Prowl 8: Prowl first")
  T.eq({ PM.Driver(PM.Default("bar3", "WARRIOR"), "WARRIOR") }, { "5" }, "Bar 3 by default")
  T.eq((PM.Driver(PM.Default("bar1", "ROGUE"), "ROGUE")):match("%[bar:6%] 6; (.*)$"), "[bonusbar:1] 7; 1")
  T.eq((PM.Driver(PM.Default("bar1", "PRIEST"), "PRIEST")):match("%[bar:6%] 6; (.*)$"), "1", "no forms")
  -- The player's class picks the forms: a druid's rows don't page a warrior.
  page = PM.Driver(PM.Effective({ forms = { DRUID = { bear = 2 } } }, "bar1", "WARRIOR"), "WARRIOR")
  T.eq(page, WARRIOR_BAR1)
end)

KeystoneSpec("Action bars paging: modifiers before the page keys, before the forms", function(T, ns)
  local PM = ns.ActionBarsPaging
  local data = PM.Effective({ shift = 3, ctrl = 6, alt = 0 }, "bar1", "WARRIOR")
  local page = PM.Driver(data, "WARRIOR")
  local start = "[possessbar] possess; [shapeshift] possess; [mod:ctrl] 6; [mod:shift] 3; [bar:2] 2; [bar:3] 3"
  T.eq(page:sub(1, #start), start)
  T.ok(page:find("[mod:alt]", 1, true) == nil, "Don't change makes no clause")
  page = PM.Driver(PM.Effective({ alt = 13, taken = "none", pageKeys = false, default = 2 }, "bar2", "WARRIOR"),
    "WARRIOR")
  T.eq(page, "[mod:alt] 13; 2", "another bar: its modifier, then Otherwise")
  page = PM.Driver(PM.Effective({ pageKeys = true }, "bar2", "ROGUE"), "ROGUE")
  T.eq(page, "[bar:2] 2; [bar:3] 3; [bar:4] 4; [bar:5] 5; [bar:6] 6; 6", "Bar 1 page keys on another bar")
  page = PM.Driver(PM.Effective({ forms = { ROGUE = { stealth = 10 } } }, "bar2", "ROGUE"), "ROGUE")
  T.eq(page, "[bonusbar:1] 10; 6", "a form on another bar")
end)

KeystoneSpec("Action bars paging: Hide this bar goes to the visibility driver, guarded", function(T, ns)
  local PM = ns.ActionBarsPaging
  -- Bear Form hides Bar 3: nothing pages before it there.
  local page, prefix = PM.Driver(PM.Effective({ forms = { DRUID = { bear = -1 } } }, "bar3", "DRUID"), "DRUID")
  T.eq({ page, prefix }, { "5", "[bonusbar:3] hide" })
  -- Taken over: hide.
  page, prefix = PM.Driver(PM.Effective({ taken = "hide" }, "bar2", "WARRIOR"), "WARRIOR")
  T.eq({ page, prefix }, { "6", "[possessbar] hide; [shapeshift] hide" }, "hide while possessing (#36)")
  -- On Bar 1 a hide below a row that pages only holds where that row doesn't: the first that holds wins.
  page, prefix = PM.Driver(PM.Effective({ ctrl = 6, forms = { DRUID = { bear = -1 } } }, "bar1", "DRUID"), "DRUID")
  T.eq(prefix, "[bonusbar:3,nopossessbar,noshapeshift,nomod:ctrl,bar:1] hide")
  T.ok(page:find("[bonusbar:3]", 1, true) == nil, "the hidden form pages nothing")
  T.ok(page:find("[mod:ctrl] 6", 1, true) ~= nil)
  -- A modifier that hides comes before the page keys and forms: unguarded by them, in order.
  page, prefix = PM.Driver(PM.Effective({ alt = -1, shift = -1 }, "bar1", "WARRIOR"), "WARRIOR")
  T.eq(prefix, "[mod:alt,nopossessbar,noshapeshift] hide; [mod:shift,nopossessbar,noshapeshift] hide")
  T.ok(page:find("mod:", 1, true) == nil)
  -- Prowling pages, Cat Form hides: Cat Form only while not stealthed.
  local data = PM.Effective({ taken = "none", pageKeys = false, forms = { DRUID = { prowl = 8, cat = -1 } } }, "bar1", "DRUID")
  page, prefix = PM.Driver(data, "DRUID")
  T.eq(prefix, "[bonusbar:1,nostealth] hide")
  T.eq(page, "[bonusbar:1,stealth] 8; [bonusbar:3] 9; [bonusbar:4] 10; 1")
  -- Prowling hides, Cat Form pages.
  data = PM.Effective({ taken = "none", pageKeys = false, forms = { DRUID = { prowl = -1 } } }, "bar1", "DRUID")
  page, prefix = PM.Driver(data, "DRUID")
  T.eq({ page, prefix }, { "[bonusbar:1] 7; [bonusbar:3] 9; [bonusbar:4] 10; 1", "[bonusbar:1,stealth] hide" })
end)

KeystoneSpec("Action bars paging: custom paging replaces the rows", function(T, ns)
  local PM = ns.ActionBarsPaging
  local data = PM.Effective({ customOn = true, custom = "  [mod:alt] 6; 1 ", forms = { DRUID = { bear = -1 } } },
    "bar1", "DRUID")
  T.eq({ PM.Driver(data, "DRUID") }, { "[mod:alt] 6; 1" }, "as typed; the rows' hides are left out")
  data = PM.Effective({ customOn = false, custom = "[mod:alt] 6; 1" }, "bar1", "WARRIOR")
  T.eq((PM.Driver(data, "WARRIOR")), WARRIOR_BAR1, "kept while off")
  data = PM.Effective({ customOn = true, custom = "   " }, "bar1", "WARRIOR")
  T.eq((PM.Driver(data, "WARRIOR")), WARRIOR_BAR1, "an empty text is no custom paging")
  T.eq((PM.Driver({}, nil)), "1", "nothing at all: page 1")
end)

KeystoneSpec("Action bars paging: a stored or imported table is cleaned", function(T, ns)
  local PM = ns.ActionBarsPaging
  T.eq(PM.Clean(nil), {})
  T.eq(PM.Clean("x"), {})
  local v = PM.Clean({ taken = "game", ctrl = 6, alt = -1, shift = 0, pageKeys = true, default = 13, customOn = true,
    custom = "[mod:alt] 6; 1", forms = { WARRIOR = { battle = 7 }, DRUID = { cat = 10, prowl = -1 } } })
  T.eq(v, { taken = "game", ctrl = 6, alt = -1, shift = 0, pageKeys = true, default = 13, customOn = true,
    custom = "[mod:alt] 6; 1", forms = { WARRIOR = { battle = 7 }, DRUID = { cat = 10, prowl = -1 } } },
    "everything known is kept, every class's forms too")
  v = PM.Clean({ taken = "vehicle", ctrl = 11, alt = 99, shift = "6", default = -1, pageKeys = "yes", extra = 1,
    customOn = 1, forms = { PRIEST = { shadowform = 7 }, DRUID = { cat = 12, tree = 7, bear = 9 }, WARRIOR = "x" } })
  T.eq(v, { shift = 6, forms = { DRUID = { bear = 9 } } },
    "unknown keys, pages, classes and forms dropped; a number as text read")
  T.eq(PM.Clean({ default = 0 }).default, nil, "Otherwise is a page, not Don't change")
  T.eq(PM.Clean({ ctrl = 7.5 }).ctrl, nil)
  T.eq(PM.Clean({ custom = "[combat 6; 1" }).custom, nil, "unbalanced brackets")
  T.eq(PM.Clean({ custom = ("[mod:alt] 6; "):rep(50) .. "1" }).custom, nil, "over 500 characters")
  T.eq(PM.Clean({ custom = "" }).custom, nil)
  T.eq(PM.Clean({ custom = 5 }).custom, nil)
  T.eq(PM.Clean({ forms = { DRUID = { cat = 99 } } }).forms, nil, "a class left with nothing is dropped")
  local input = { forms = { DRUID = { bear = 9 } } }
  T.ok(PM.Clean(input).forms ~= input.forms, "a new table")
end)

KeystoneSpec("Action bars paging: the editor's fields over the default", function(T, ns)
  local PM = ns.ActionBarsPaging
  -- Effective: the stored table over the bar's default, field by field.
  local d = PM.Effective({ ctrl = 6, forms = { DRUID = { bear = -1 } } }, "bar1", "DRUID")
  T.eq({ d.ctrl, d.taken, d.forms.DRUID.bear, d.forms.DRUID.cat }, { 6, "game", -1, 7 })
  T.eq(PM.Effective(nil, "bar2", "DRUID"), PM.Default("bar2", "DRUID"))
  T.eq(PM.Effective({}, "pet", "DRUID"), nil)
  -- Set: one field in a new table; nil puts the default back; nothing left is nil.
  local s = PM.Set(nil, "ctrl", 6, "DRUID")
  T.eq(s, { ctrl = 6 })
  local s2 = PM.Set(s, "form:bear", -1, "DRUID")
  T.eq(s2, { ctrl = 6, forms = { DRUID = { bear = -1 } } })
  T.eq(s, { ctrl = 6 }, "the table given is not changed")
  local s3 = PM.Set(s2, "form:bear", nil, "DRUID")
  T.eq(s3, { ctrl = 6 }, "a class with nothing set goes")
  T.eq(PM.Set(s3, "ctrl", nil, "DRUID"), nil, "nothing set: unset")
  local other = PM.Set({ forms = { WARRIOR = { battle = 3 } } }, "form:cat", 10, "DRUID")
  T.eq(other.forms, { WARRIOR = { battle = 3 }, DRUID = { cat = 10 } }, "another class's forms are kept")
  T.eq(PM.Set(nil, "custom", "", "DRUID"), nil, "an empty macro is unset")
  T.eq(PM.Field(d, "form:cat", "DRUID"), 7)
  T.eq(PM.Field(d, "pageKeys", "DRUID"), true)
  T.eq({ PM.IsSet(s2, "form:bear", "DRUID"), PM.IsSet(s2, "form:cat", "DRUID"), PM.IsSet(s2, "ctrl"), PM.IsSet(nil, "ctrl") },
    { true, false, true, false })
end)

KeystoneSpec("Action bars paging: mouse-over casting and auto-assist drivers", function(T, ns)
  local PM = ns.ActionBarsPaging
  T.eq({ PM.TargetDrivers({}) }, {}, "neither on: no drivers")
  T.eq({ PM.TargetDrivers({ selfCast = true, focusCast = true }) }, {}, "self- and focus-cast alone need none")
  local help, harm, any = PM.TargetDrivers({ mouseover = true, key = "NONE" })
  T.eq({ help, harm, any }, { "[@mouseover,exists,help] mouseover; nil", "[@mouseover,exists,nodead,harm] mouseover; nil",
    "[@mouseover,exists,nodead] mouseover; nil" })
  help, harm, any = PM.TargetDrivers({ mouseover = true, key = "ALT" })
  T.eq(help, "[@mouseover,exists,help,mod:alt] mouseover; nil", "Mouse-over casting key")
  T.ok(harm:find("mod:alt", 1, true) and any:find("mod:alt", 1, true))
  help, harm, any = PM.TargetDrivers({ assist = true })
  T.eq({ help, harm, any }, { "[help] nil; [@targettarget,exists,help] targettarget; nil",
    "[harm] nil; [@targettarget,exists,harm] targettarget; nil", nil }, "auto-assist")
  help, harm = PM.TargetDrivers({ mouseover = true, assist = true, selfCast = true, focusCast = true, key = "SHIFT" })
  T.eq(help, "[mod:SELFCAST] player; [mod:FOCUSCAST,@focus,exists,nodead] focus; "
    .. "[@mouseover,exists,help,mod:shift] mouseover; [help] nil; [@targettarget,exists,help] targettarget; nil",
    "the game's self- and focus-cast keys first, then the mouse, then assist")
  T.eq(harm, "[mod:FOCUSCAST,@focus,exists,nodead] focus; [@mouseover,exists,nodead,harm,mod:shift] mouseover; "
    .. "[harm] nil; [@targettarget,exists,harm] targettarget; nil", "no self-cast for a harmful spell")
  T.eq((PM.TargetDrivers({ mouseover = true, key = "META" })), "[@mouseover,exists,help] mouseover; nil")
end)

KeystoneSpec("Action bars paging: the plugin's paging options and snippets", function(T, ns)
  local M = ns.ActionBarsModel
  local P, AB = loadPlugin(ns)
  local byKey, order = {}, {}
  local function walk(list)
    for _, o in ipairs(list) do
      if o.type == "group" then walk(o.children) elseif o.key then byKey[o.key] = o order[#order + 1] = o.key end
    end
  end
  walk(P.options)
  -- The Clicks rows, where §4.12 puts them.
  local at = {}
  for i, k in ipairs(order) do at[k] = i end
  T.eq(at.selfCastKey, at.selfCast + 1, "Self-cast key right after Self-cast with a key")
  T.eq(at.focusCastKey, at.focusCast + 1)
  T.eq(at.mouseoverKey, at.rightSelf + 1)
  T.eq({ byKey.selfCastKey.requires, byKey.focusCastKey.requires }, { "selfCast", "focusCast" })
  T.eq({ byKey.selfCastKey.refresh, byKey.focusCastKey.refresh, byKey.mouseoverKey.refresh },
    { "modclick", "modclick", "targets" })
  T.eq(byKey.mouseoverKey.default, "NONE")
  T.ok(not byKey.selfCastKey.hidden and not byKey.mouseoverKey.hidden, "on the settings page")
  -- Each action bar's paging: a hidden data setting cleaned by the model.
  for _, d in ipairs(M.BARS) do
    local o = byKey[d.id .. "_paging"]
    T.ok(o and o.type == "data" and o.hidden and o.refresh == "paging", d.id .. "_paging")
    T.eq(o.clean({ ctrl = 6, bogus = true }), { ctrl = 6 })
  end
  T.eq(byKey.pet_paging, nil, "only the action bars page")
  -- The editor's rows: hidden, one per form.
  for _, k in ipairs({ "pgTaken", "pgCtrl", "pgAlt", "pgShift", "pgPageKeys", "pgDefault", "pgCustomOn", "pgCustom",
    "pgForm_cat", "pgForm_prowl", "pgForm_bear", "pgForm_moonkin", "pgForm_stealth", "pgForm_battle",
    "pgForm_defensive", "pgForm_berserker" }) do
    T.ok(byKey[k] and byKey[k].hidden, k .. " is a hidden row")
  end
  T.eq(byKey.pgForm_prowl.label, "Prowling (Cat Form)")
  T.eq(byKey.pgCustom.validate("[combat 6"), false, "the macro text is checked")
  -- Routes and hooks.
  for _, r in ipairs({ "paging", "targets", "modclick" }) do T.ok(type(AB.Routes[r]) == "function", "route " .. r) end
  T.ok(type(AB.VisibilityPrefix) == "function" and type(AB.Paging.Apply) == "function")
  T.eq(AB.PagingEditor.label, "Paging")
  T.ok(type(AB.PagingEditor.Build) == "function" and type(AB.PagingEditor.Refresh) == "function")
  T.eq(AB.VisibilityPrefix("pet"), nil)
  -- The restricted snippets read as Lua (they run as functions with these arguments).
  for name, body in pairs(AB.Paging.SNIPPETS) do
    T.ok(loadstring("local self, newstate, message, control = ...\n" .. body) ~= nil, "snippet " .. name .. " reads")
  end
end)

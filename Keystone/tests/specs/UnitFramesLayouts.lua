-- Unit frames: layouts and the frame editor's pure parts (Keystone_UnitFrames/LayoutModel.lua). Offline-only.
local function set(...)
  local s = {}
  for _, k in ipairs({ ... }) do s[k] = true end
  return s
end

local function tester(truths)
  return function(cond) return truths[cond] == true end
end

local function sample()
  return { n = 3, list = {
    { id = "L1", name = "Battleground", when = { match = "all", conds = set("instance:battleground") }, values = { look = "minimal" } },
    { id = "L2", name = "Healer", when = { match = "all", conds = set("role:healer", "instance:dungeon", "instance:raid") },
      values = { ["all-party.width"] = 180, healthText = "missing" } },
    { id = "L3", name = "Fight", when = { match = "all", conds = set("combat") }, values = { healthColor = "health" } },
  } }
end

KeystoneSpec("Unit frames: a layout's condition", function(T, ns)
  local M = ns.UnitModel
  local healer = { match = "all", conds = set("role:healer", "instance:dungeon", "instance:raid") }
  T.ok(M.LayoutHolds(healer, tester(set("role:healer", "instance:raid"))), "healer in a raid: both groups hold")
  T.ok(not M.LayoutHolds(healer, tester(set("role:healer", "noinstance"))), "healer in the world: Where doesn't")
  T.ok(not M.LayoutHolds(healer, tester(set("role:tank", "instance:dungeon"))), "a tank in a dungeon: Role doesn't")
  local any = { match = "any", conds = set("role:healer", "instance:battleground") }
  T.ok(M.LayoutHolds(any, tester(set("instance:battleground"))), "any group: one group is enough")
  T.ok(not M.LayoutHolds(any, tester(set("role:tank"))))
  T.ok(not M.LayoutHolds({ match = "all", conds = {} }, tester(set("combat"))), "no chip: never by itself")
  T.ok(not M.LayoutHolds({ match = "any", conds = {} }, tester(set("combat"))))
  T.ok(not M.LayoutHolds(nil, tester({})), "no condition at all")
  T.ok(M.LayoutHolds({ match = "all", conds = set("combat", "nocombat") }, tester(set("nocombat"))),
    "two chips of one group: either will do")

  T.eq(M.LayoutWhenText(healer), "Healer and (Dungeon or Raid)")
  T.eq(M.LayoutWhenText(any), "Healer or Battleground", "any: or between the groups")
  T.eq(M.LayoutWhenText({ match = "all", conds = set("instance:dungeon", "instance:raid") }), "Dungeon or Raid",
    "one group: no brackets")
  T.eq(M.LayoutWhenText({ match = "all", conds = {} }), "")
  T.ok(M.LayoutsUse(sample(), "combat") and not M.LayoutsUse(sample(), "mount"), "which chip groups the layouts use")
  -- No arena on this client: no chip for it.
  for cond in pairs(M.LAYOUT_CHIP) do T.ok(not cond:find("arena"), cond) end
end)

KeystoneSpec("Unit frames: which layout is in use", function(T, ns)
  local M = ns.UnitModel
  local d = sample()
  T.eq(M.ActiveLayout(d, tester({})), "default", "nothing holds: Default")
  T.eq(M.ActiveLayout(d, tester(set("combat"))), "L3")
  T.eq(M.ActiveLayout(d, tester(set("combat", "instance:battleground"))), "L1", "the first that holds, by order")
  T.eq(M.ActiveLayout(M.LayoutMove(d, "L3", -2), tester(set("combat", "instance:battleground"))), "L3",
    "moved up, tried first")
  T.eq(M.ActiveLayout(d, tester(set("combat")), "L2"), "L2", "picked with Use this layout now")
  T.eq(M.ActiveLayout(d, tester(set("combat")), "default"), "default", "Default picked")
  T.eq(M.ActiveLayout(d, tester(set("combat")), "L2", "L1"), "L1", "the editor's wins over the picked one")
  T.eq(M.ActiveLayout(d, tester(set("combat")), "L9"), "L3", "a picked layout that's gone doesn't count")
  T.eq(M.ActiveLayout(nil, tester(set("combat"))), "default", "no layouts")
end)

KeystoneSpec("Unit frames: layouts are cleaned and changed by copy", function(T, ns)
  local M = ns.UnitModel
  local opts = { look = { "tiles", "minimal" }, healthText = { "missing", "percent" } }
  local function check(key, v)
    if key == "all-party.width" then
      if type(v) ~= "number" then return false end
      return true, math.max(70, math.min(320, v))
    end
    local values = opts[key]
    if not values then return false, "unknown" end
    for _, x in ipairs(values) do if x == v then return true, v end end
    return false
  end
  local dirty = { n = "x", list = {
    { id = "L4", name = "  Raid\nnight  ", when = { match = "weird", conds = { combat = true, ["instance:arena"] = true, resting = 1 } },
      values = { look = "minimal", healthText = "nope", layouts = {}, bogus = 1, ["all-party.width"] = 999 } },
    { id = "L4", name = "twin" },
    { id = "X1", name = "bad id" },
    "not a layout",
    { id = "L7", name = string.rep("n", 60), when = { match = "any", conds = set("party") } },
  } }
  local c = M.CleanLayouts(dirty, check)
  T.eq(#c.list, 2, "a twin id, a bad id and a non-table are dropped")
  T.eq(c.n, 7, "the id counter covers every id")
  local l = c.list[1]
  T.eq(l.name, "Raidnight", "control characters out, trimmed")
  T.eq(l.when, { match = "all", conds = { combat = true } }, "known chips only, true only; match all unless any")
  T.eq(l.values, { look = "minimal", ["all-party.width"] = 320 }, "each value through its option's check")
  T.eq(#c.list[2].name, M.LAYOUT_NAME_MAX, "long names cut")
  T.eq(c.list[2].when.match, "any")
  T.eq(M.CleanLayouts("junk", check), { n = 0, list = {} })
  local many = { list = {} }
  for i = 1, 20 do many.list[i] = { id = "L" .. i, name = "n" .. i } end
  T.eq(#M.CleanLayouts(many, check).list, M.LAYOUT_MAX, "at most LAYOUT_MAX")

  local d = sample()
  local before = d.list[2]
  local added, id = M.LayoutAdd(d, "Healer", before)
  T.eq(id, "L4")
  T.eq(added.list[4].name, "Healer 2", "a free name")
  T.eq(added.list[4].values, before.values, "a copy takes the values")
  T.ok(added.list[4].values ~= before.values, "as a copy")
  T.eq(#d.list, 3, "the old data is unchanged")
  local fresh = M.LayoutAdd(d, nil, nil)
  T.eq(fresh.list[4].name, "Layout")
  T.eq(fresh.list[4].values, {})
  local renamed = M.LayoutRename(d, "L2", "Healing")
  T.eq(renamed.list[2].name, "Healing")
  T.eq(d.list[2].name, "Healer", "renamed by copy")
  T.ok(renamed.list[1] == d.list[1], "what didn't change is shared")
  T.eq(M.LayoutRename(d, "L2", "   "), nil, "an empty name is refused")
  T.eq(#M.LayoutDelete(d, "L1").list, 2)
  T.eq(M.LayoutDelete(d, "L9"), nil)
  T.eq(M.LayoutMove(d, "L1", -1).list[1].id, "L1", "kept inside the list")
  T.eq(M.LayoutMove(d, "L1", 5).list[3].id, "L1")
  local v = M.LayoutSetValue(d, "L3", "nameFormat", "full")
  T.eq(v.list[3].values, { healthColor = "health", nameFormat = "full" })
  T.eq(d.list[3].values.nameFormat, nil)
  T.eq(M.LayoutSetValue(v, "L3", "healthColor", nil).list[3].values, { nameFormat = "full" }, "nil: back to Default")
  T.eq(M.LayoutSetCond(d, "L3", "mounted", true).list[3].when.conds, set("combat", "mounted"))
  T.eq(M.LayoutSetCond(d, "L3", "combat", false).list[3].when.conds, {})
  T.eq(M.LayoutSetCond(d, "L3", "arena", true), nil, "no such chip")
  T.eq(M.LayoutSetMatch(d, "L3", "any").list[3].when.match, "any")
  local full = { list = {} }
  for i = 1, M.LAYOUT_MAX do full.list[i] = { id = "L" .. i, name = "n" .. i, when = { conds = {} }, values = {} } end
  T.eq(M.LayoutAdd(full, "x"), nil, "no room")
end)

KeystoneSpec("Unit frames: settings through a layout", function(T, ns)
  local M = ns.UnitModel
  local default = { look = "tiles", healthText = "curpct", auraFilter = "all", ["all-big.width"] = nil }
  local stored = { ["target.look"] = "bronze" }
  local function get(k) return stored[k] end
  local function base(k)
    if k == "auraBuffs" then return default.auraFilter end
    if k == "target.width" then return stored["all-big.width"] or 160 end
    return default[k]
  end
  local follows = { auraBuffs = "auraFilter", ["player.look"] = "look", ["target.look"] = "look",
    ["target.width"] = "all-big.width" }
  local over = { look = "minimal", auraFilter = "mine", ["all-big.width"] = 200 }
  T.eq(M.LayerGet("look", over, get, follows, base), "minimal", "the layout's own value")
  T.eq(M.LayerGet("healthText", over, get, follows, base), "curpct", "else Default's")
  T.eq(M.LayerGet("target.look", over, get, follows, base), "bronze", "Default's stored value beats following")
  T.eq(M.LayerGet("player.look", over, get, follows, base), "minimal", "an unset copy follows the layout's setting")
  T.eq(M.LayerGet("auraBuffs", over, get, follows, base), "mine", "a per-kind setting follows the layout's for both")
  T.eq(M.LayerGet("target.width", over, get, follows, base), 200, "a frame's size follows its kind's in the layout")
  T.eq(M.LayerGet("auraBuffs", nil, get, follows, base), "all", "Default: the setting's own inheritance")
  stored.auraBuffs = "off"
  T.eq(M.LayerGet("auraBuffs", over, get, follows, base), "off", "set apart in Default: kept in the layout")

  -- A frame resolves through the layout as through the settings (Model.Resolve).
  local function raw(k) local v = over[k] if v == nil then v = stored[k] end return v end
  local function all(k) return M.LayerGet(k, over, get, follows, base) end
  T.eq(M.Resolve(M.BY_ID.player, "look", raw, all), "minimal")
  T.eq(M.Resolve(M.BY_ID.target, "look", raw, all), "bronze", "a frame's own choice in Default stays its own")
  T.eq(M.Resolve(M.BY_ID.focus, "width", raw, all), 200, "the layout's kind size")
  over["target.look"] = "tiles"
  T.eq(M.Resolve(M.BY_ID.target, "look", raw, all), "tiles", "the layout's own choice for the frame")
end)

KeystoneSpec("Unit frames: what waits for combat to end", function(T, ns)
  local M = ns.UnitModel
  local options = {
    { key = "look", geometry = true },
    { key = "healthColor" },
    { key = "showTarget", refresh = "frames" },
    { key = "auraBuffSize", refresh = "auras" },
    { key = "visibility", refresh = "visibility" },
    { type = "group", children = { { key = "castColor" }, { key = "classIconPlace", geometry = true } } },
    { key = "player.healthColor", copy = true, geometry = true },
  }
  local held = M.HeldKeys({ options, M.SIZE_OPTS })
  for _, k in ipairs({ "look", "showTarget", "auraBuffSize", "classIconPlace", "width", "hpH", "castH" }) do
    T.ok(held[k], k .. " waits")
  end
  for _, k in ipairs({ "healthColor", "visibility", "castColor", "player.healthColor" }) do
    T.ok(not held[k], k .. " changes at once")
  end
  T.eq(M.LayerFor("target.look", held, "L2", "default"), "default", "a held copy: the layout the frames have")
  T.eq(M.LayerFor("all-big.width", held, "L2", "default"), "default")
  T.eq(M.LayerFor("target.healthColor", held, "L2", "default"), "L2", "the rest: the layout in use")
end)

KeystoneSpec("Unit frames: the texts' settings blocks", function(T, ns)
  -- As Options.lua declares them (frameText): flat text blocks whose fields are own options, with a part and a tab.
  local M, O = ns.UnitModel, ns.Presets
  local options = {}
  local function add(list) for _, o in ipairs(list) do options[#options + 1] = o end end
  add(O.Text("name", { flat = true, label = "Name text", fields = { "font", "style", "color" }, part = "name",
    common = { own = true }, over = { font = { tab = { text = 5 } }, style = { tab = { text = 6 } }, color = { tab = { text = 7 } } } }))
  add(O.Text("auraTime", { flat = true, label = "Time left", fields = { "font", "size", "style", "color", "place" }, percent = true,
    places = ns.Util.Spots("middle"), defaults = { color = "FFFFFF", place = "t" }, part = { "buffs", "debuffs" }, refresh = "auras",
    common = { own = true, restyle = false, frames = { "big" } } }))
  T.eq(options[1].key .. " " .. options[1].label, "nameFont Name text font")
  T.eq(options[5].key .. " " .. options[5].label, "auraTimeSize Time left size (%)")
  T.ok(options[5].percent, "the aura texts' sizes are a share of the usual size")
  T.eq(options[8].key .. " " .. options[8].widget .. " " .. options[8].default, "auraTimePlace spots t")
  local held = M.HeldKeys({ options })
  for _, k in ipairs({ "auraTimeFont", "auraTimeSize", "auraTimeStyle", "auraTimeColor", "auraTimePlace" }) do
    T.ok(held[k], k .. " waits for combat to end, as the aura settings do")
  end
  for _, k in ipairs({ "nameFont", "nameStyle", "nameColor" }) do T.ok(not held[k], k .. " changes at once") end
  T.eq(#M.PartProblems({ options }), 0, "every field is in an editor part")
  local facts = M.OptionFacts({ options })
  T.ok(facts.restyle.nameFont and not facts.restyle.auraTimeFont, "names restyle the frames; aura texts refresh the rows")
  T.eq(facts.refresh.auraTimePlace, "auras")
  -- The size on an icon: the usual size at the icon's scale, times the share (Theme.TextSize, never under 6).
  T.eq(ns.Theme.TextSize(100, true, M.AURA_TIME_TEXT * 1.5), 21)
  T.eq(ns.Theme.TextSize(50, true, M.AURA_STACK_TEXT * 0.5), 6, "never under 6")
end)

KeystoneSpec("Unit frames: the editor's drags", function(T, ns)
  local M = ns.UnitModel
  local r = { l = 100, r = 400, t = 300, b = 240 }
  T.eq(M.SpotAt(110, 295, r), "tl")
  T.eq(M.SpotAt(250, 295, r), "t")
  T.eq(M.SpotAt(390, 250, r), "br")
  T.eq(M.SpotAt(105, 270, r), "l")
  T.eq(M.SpotAt(250, 270, r), nil, "the middle: the layout's own place")
  T.eq(M.SpotAt(50, 400, r), "tl", "outside: the nearest cells")
  T.eq(M.SpotAt(500, 270, r), "r")

  T.eq(M.AuraSpotAt(120, 310, r), "tl")
  T.eq(M.AuraSpotAt(240, 310, r), "tl", "no centred row: the nearer corner")
  T.eq(M.AuraSpotAt(260, 230, r), "br")
  T.eq(M.AuraSpotAt(390, 270, r), "r")
  T.eq(M.AuraSpotAt(250, 270, r), "panel", "the middle: its own panel")
  T.eq(M.AuraSpotAt(250, 600, r), "panel", "well away: its own panel")

  local name = { l = 160, r = 400, t = 300, b = 276 }
  T.eq(M.CastDropAt(250, 310, r, name), "above")
  T.eq(M.CastDropAt(250, 200, r, name), "below")
  T.eq(M.CastDropAt(250, 290, r, name), "name")
  T.eq(M.CastDropAt(250, 290, r, nil), "above", "no name tile: the nearer edge")
  T.eq(M.CastDropAt(120, 250, r, name), "below")
  T.eq(M.CastDropAt(700, 270, r, name), "panel", "well away: its own panel")

  T.eq({ M.SplitBars(20, 10, 4, { 6, 40 }, { 0, 20 }) }, { 24, 6 }, "down: health takes from power")
  T.eq({ M.SplitBars(20, 10, -6, { 6, 40 }, { 0, 20 }) }, { 14, 16 }, "up: power takes from health")
  T.eq({ M.SplitBars(20, 10, 30, { 6, 40 }, { 0, 20 }) }, { 30, 0 }, "power runs out: health grows only by it")
  T.eq({ M.SplitBars(20, 10, -30, { 6, 40 }, { 0, 20 }) }, { 10, 20 }, "power's most: the rest stays")
  T.eq({ M.SplitBars(38, 4, 6, { 6, 40 }, { 0, 20 }) }, { 40, 2 }, "health's most")
  T.eq(M.DragSize(160, 23.6, 70, 320), 184)
  T.eq(M.DragSize(160, -200, 70, 320), 70)
end)

KeystoneSpec("Unit frames: the editor's parts from the option declarations", function(T, ns)
  local M = ns.UnitModel
  local options = {
    { key = "look", own = true, part = "frame" },
    { key = "healthColor", own = true, part = "health" },
    { key = "portrait", own = true, part = "portrait", frames = { "big" } },
    { key = "castPlace", own = true, part = "cast", frames = { "cast" } },
    { key = "auraHeadText", type = "header", part = { "buffs", "debuffs" }, frames = { "big" } },
    { key = "auraTimeShown", own = true, part = { "buffs", "debuffs" }, frames = { "big" } },
    { key = "auraParty", part = "debuffs", frames = { "party" } },
    { key = "classIconPlace", own = true, part = "class" },
    { key = "player.look", copy = true, own = true, part = "frame" },
  }
  local lists = { options, M.SIZE_OPTS }
  local function parts(scope, has)
    local out = {}
    for _, p in ipairs(M.EditorParts(lists, M.BY_ID[scope] or M.PARTY_BY_ID.party1, scope, has)) do
      out[#out + 1] = p.key .. ":" .. table.concat(p.keys, ",")
    end
    return table.concat(out, " ")
  end
  T.eq(parts("player"), "frame:look,width,iconSize health:healthColor,hpH,valueSize power:ppH,valueSize name:nameSize "
    .. "portrait:portrait class:classIconPlace cast:castPlace,castH buffs:auraHeadText,auraTimeShown "
    .. "debuffs:auraHeadText,auraTimeShown", "declaration order, each size after the setting it names (else last); a header alone is no part")
  T.eq(parts("pet"), "frame:look,width,iconSize health:healthColor,hpH,valueSize power:ppH,valueSize name:nameSize class:classIconPlace",
    "a small frame: no portrait, cast bar or auras")
  T.eq(parts("party"), "frame:look,width,iconSize health:healthColor,hpH,valueSize power:ppH,valueSize name:nameSize "
    .. "class:classIconPlace debuffs:auraParty", "the party's debuffs")
  T.eq(parts("player", function(p) return p.key ~= "portrait" end):find("portrait"), nil, "parts the frame lacks")
  for _, problem in ipairs(M.PartProblems({ options, M.SIZE_OPTS })) do
    T.ok(problem:find(": after ", 1, true), "only the sizes' places, which this short list lacks: " .. problem)
  end
  -- The main switch first, a setting placed after another, a part's own frames, a header with nothing under it.
  local moved = {
    { key = "look", part = "frame" },
    { key = "showPlayer", part = "frame", lead = true, frames = { "player" } },
    { key = "headParty", type = "header", part = "frame", frames = { "party" } },
    { key = "partySpacing", part = "frame", frames = { "party" } },
    { key = "headShow", type = "header", part = "frame" },
    { key = "visibility", part = "frame" },
    { key = "headMore", type = "header", part = "frame" },
    { key = "filter", part = { "buffs", "debuffs" }, frames = { "big", "party" }, partFrames = { buffs = { "big" } } },
    { key = "size", part = "frame", after = "look" },
  }
  local function keysOf(scope, part)
    return table.concat((M.EditorPartKeys({ moved }, part, M.BY_ID[scope] or M.PARTY_BY_ID.party1, scope)), ",")
  end
  T.eq(keysOf("player", "frame"), "showPlayer,look,size,headShow,visibility", "lead first, after in place, empty headers out")
  T.eq(keysOf("party", "frame"), "look,size,headParty,partySpacing,headShow,visibility")
  T.eq({ keysOf("party", "buffs"), keysOf("party", "debuffs"), keysOf("pet", "debuffs") }, { "", "filter", "" },
    "partFrames narrows one part")
  T.eq(M.PartProblems({ { { key = "z", part = "frame", after = "nothing" } } }), { "z: after nothing, which no option is" })
  local problems = table.concat(M.PartProblems({ { { key = "a", own = true }, { key = "b", part = "tail" } } }), "; ")
  T.ok(problems:find("a: own, but in no editor part", 1, true), problems)
  T.ok(problems:find("b: no editor part tail", 1, true), problems)
end)

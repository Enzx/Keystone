-- Unit frames: the Tiles look and frame styles (Keystone_UnitFrames/Model.lua). Offline-only.
KeystoneSpec("Unit frames: Tiles geometry", function(T, ns)
  local M = ns.UnitModel
  local s = { width = 160, hpH = 20, ppH = 10, nameSize = 12, valueSize = 11 }
  local g = M.TilesGeometry(s, { portrait = true, beside = true, side = "LEFT", column = true })
  T.eq(g.nameH, 24, "name tile: text size plus room")
  T.eq(g.statsH, 4 + 8 + 20 + 12, "bars tile: border, insets, health, gap, power")
  T.eq(g.level.x, 0)
  T.eq(g.level.w, 28, "level tile")
  T.eq(g.portrait.x, 25, "the portrait overlaps the level tile by its border")
  T.eq(g.portrait.h, g.nameH + g.statsH - 2, "the portrait is as tall as name and bars together")
  T.eq(g.name.x, g.portrait.x + g.portrait.w - 3)
  T.eq(g.stats.y, g.nameH - 2, "the bars tile meets the name tile")
  T.eq(g.total.w, g.name.x + 160)
  T.eq(g.core.x, g.portrait.x, "the core starts at the portrait, the level tile hangs outside")
  T.eq(g.health.h, 20)
  T.eq(g.power.y, g.health.y + 22)
  T.eq(g.column.x, g.health.x + g.health.w, "the percent column after the bars")
  T.eq(g.health.w + g.column.w, 160 - 8 - 4, "bars and column fill the tile's inside")

  local r = M.TilesGeometry(s, { portrait = true, beside = true, side = "RIGHT", column = true })
  T.eq(r.level.x + r.level.w, r.total.w, "mirrored: the level on the right")

  -- The outer column: faction, level, class from the top, sharing the frame's height.
  local c = M.TilesGeometry(s, { portrait = true, slots = { "faction", "level", "class" }, side = "LEFT" })
  local H = c.total.h
  T.eq(c.slots.faction.y, 0)
  T.eq(c.slots.level, c.level, "the level is one of them")
  T.eq(c.slots.class.y + c.slots.class.h, H, "the column fills the frame's height")
  T.eq(c.slots.level.y, c.slots.faction.y + c.slots.faction.h - 2, "tiles overlap by their border")
  T.eq(c.slots.class.w, c.slots.level.w, "all as wide as the level")
  local two = M.TilesGeometry(s, { portrait = true, slots = { "level", "class" }, side = "RIGHT" })
  T.eq(two.slots.level.y, 0, "party: level on top, class under it")
  T.eq(two.slots.class.x + two.slots.class.w, two.total.w, "mirrored with the frame")
  T.eq(M.TilesGeometry(s, { portrait = true, slots = { "level" } }).level.h, c.nameH, "one tile: the name's height")
  local nolevel = M.TilesGeometry(s, { portrait = true, slots = { "faction", "class" } })
  T.eq(nolevel.level, nil, "level off: faction and class keep the column")
  T.eq(nolevel.slots.class.y + nolevel.slots.class.h, nolevel.total.h)
  T.eq(r.portrait.x + r.portrait.w, r.level.x + 3)
  T.eq(r.name.x, 0)
  T.eq(r.column.x, r.stats.x + 2 + r.ip, "mirrored: the percent column first")
  T.eq(r.health.x, r.column.x + r.column.w)
  T.eq(r.side, "RIGHT")

  local small = M.TilesGeometry({ width = 110, hpH = 12, ppH = 0, nameSize = 11, valueSize = 10 }, { small = true, portrait = true, beside = true })
  T.eq(small.portrait, nil, "small frames: no portrait")
  T.eq(small.level, nil, "small frames: the level on the name")
  T.eq(small.power, nil, "power height 0: no power bar")
  T.eq(small.statsH, 4 + 6 + 12)
  T.eq(small.total.w, 110)
end)

KeystoneSpec("Unit frames: frame styles", function(T, ns)
  local M = ns.UnitModel
  T.eq(M.KindOf(M.BY_ID.player), "big")
  T.eq(M.KindOf(M.BY_ID.targettarget), "small")
  T.eq(M.KindOf(M.PARTY_BY_ID.party2), "party")
  T.eq(M.KindOf(M.PARTY_BY_ID.partypet1), "small", "party pets are small frames")
  T.eq(M.ScopeOf(M.PARTY_BY_ID.party1target), "party", "they follow the party's choices")
  T.eq(M.ScopeOf(M.BY_ID.focus), "focus")
  T.eq(M.OwnKey("player", "look"), "player.look")
  T.eq(M.KindKey("big", "width"), "all-big.width")

  local store = {}
  local function get(k) return store[k] end
  local function all(k) return ({ look = "tiles", level = "beside" })[k] end
  local player, party = M.BY_ID.player, M.PARTY_BY_ID.party3
  T.eq(M.Resolve(player, "width", get, all), 160, "the kind's default size")
  T.eq(M.Resolve(party, "width", get, all), 142)
  store["all-big.width"] = 200
  T.eq(M.Resolve(player, "width", get, all), 200, "All frames: the kind's size")
  T.eq(M.Resolve(M.BY_ID.target, "width", get, all), 200)
  T.eq(M.Resolve(party, "width", get, all), 142, "other kinds keep theirs")
  store["player.width"] = 240
  T.eq(M.Resolve(player, "width", get, all), 240, "This frame: its own size")
  T.eq(M.Resolve(M.BY_ID.target, "width", get, all), 200)
  store["party.width"] = 99
  T.eq(M.Resolve(party, "width", get, all), 142, "the party's sizes are its kind's")
  T.eq(M.Resolve(player, "look", get, all), "tiles", "everything else: the setting for all frames")
  store["party.look"] = "bronze"
  T.eq(M.Resolve(party, "look", get, all), "bronze", "the party's own look")
  T.eq(M.Resolve(M.PARTY_BY_ID.partypet1, "look", get, all), "bronze", "its pets follow it")
  T.eq(M.Resolve(player, "look", get, all), "tiles")
end)

KeystoneSpec("Unit frames: icon spots", function(T, ns)
  local M = ns.UnitModel
  local g = { side = "LEFT", level = {}, portrait = {}, slots = { level = {}, class = {}, faction = {} } }
  T.eq(M.DefaultSpot("class", g), "slot", "its tile in the outer column")
  T.eq(M.DefaultSpot("faction", g), "slot")
  T.eq(M.DefaultSpot("class", { side = "LEFT" }), "inName", "no column: in the name tile")
  T.eq(M.DefaultSpot("faction", { side = "LEFT", portrait = {} }), "tl", "no column: the portrait's outer top corner")
  T.eq(M.DefaultSpot("faction", { side = "RIGHT", portrait = {} }), "tr")
  T.eq(M.DefaultSpot("faction", { side = "LEFT" }), "tr", "no portrait: the far end of the name tile")
  T.eq(M.DefaultSpot("state", g), "tr")
  T.eq(M.DefaultSpot("raid", g), "t")
  T.eq(M.DefaultSpot("role", g), "nameRight", "the role: in the name tile, at its right end")
  for _, m in ipairs(M.TEST_PARTY) do T.ok(m.role, "every test member has a role") end

  local c = { x = 10, y = 0, w = 200, h = 60 }
  local out, up, down = M.SpotLayout("tl", c, { { 20, 20 } })
  T.eq(out[1].x, 14)
  T.eq(out[1].y, -11, "straddles the top edge")
  T.eq(up, 11)
  T.eq(down, 0)
  out = M.SpotLayout("t", c, { { 20, 20 }, { 40, 10 } })
  T.eq(out[1].x, 10 + 100 - (20 + 3 + 40) / 2, "two icons centered side by side")
  T.eq(out[2].x, out[1].x + 23)
  out = M.SpotLayout("br", c, { { 20, 20 } })
  T.eq(out[1].x, 10 + 200 - 20 - 4)
  T.eq(out[1].y, 60 - 9)
  out = M.SpotLayout("l", c, { { 20, 20 } })
  T.eq(out[1].x, 10 - 12, "on the left edge")
  T.eq(out[1].y, 20)
end)

KeystoneSpec("Unit frames: first and last names", function(T, ns)
  local M = ns.UnitModel
  T.eq(M.NameText("first", "Nx", "Priest"), "Nx")
  T.eq(M.NameText("full", "Nx", "Priest"), "Nx Priest")
  T.eq(M.NameText("initial", "Nx", "Priest"), "Nx P.")
  T.eq(M.NameText("full", "Defias Pillager", nil), "Defias Pillager", "no surname: the name alone")
  T.eq(M.NameText("initial", "Nx", ""), "Nx")
  T.eq(M.NameText("initial", "Nx", "\195\137lan"), "Nx \195\137.", "an accented initial stays whole")
end)

KeystoneSpec("Unit frames: the cost of a cast", function(T, ns)
  local M = ns.UnitModel
  local costs = { { type = 0, cost = 0 }, { type = 0, cost = 310 }, { type = 3, cost = 40 } }
  T.eq(M.PowerCost(costs, 0), 310, "the bar's power")
  T.eq(M.PowerCost(costs, 3), 40)
  T.eq(M.PowerCost(costs, 1), nil, "costs none of the bar's power")
  local c, t = M.PowerCost(costs, nil)
  T.eq(c, 310, "type hidden: the first real cost")
  T.eq(t, 0)
  T.eq(M.PowerCost(nil, 0), nil)
  T.eq(M.PowerCost({ { type = 0, cost = "x" } }, 0), nil, "a cost the game hides is no cost")
end)

KeystoneSpec("Unit frames: Tiles party slots", function(T, ns)
  local M = ns.UnitModel
  local slots, W, H = M.PartyTiles(4, "vertical", 10, { 170, 60 }, { 110, 40 }, { 110, 40 })
  T.eq(#slots, 4)
  T.eq(slots[1].target.x, 174, "the target right of the member")
  T.eq(slots[1].pet.x, 60, "the pet under the member, at its far end")
  T.eq(slots[1].pet.y, 64)
  T.eq(slots[2].y, 104 + 10)
  T.eq(W, 170 + 4 + 110)
  T.eq(H, 4 * 104 + 3 * 10)
  slots, W, H = M.PartyTiles(4, "horizontal", 8, { 170, 60 }, nil, nil)
  T.eq(slots[2].x, 178)
  T.eq(W, 4 * 170 + 3 * 8)
  T.eq(H, 60)
end)

KeystoneSpec("Unit frames: color rules", function(T, ns)
  local M = ns.UnitModel
  local function near(a, b, msg) T.ok(math.abs(a - b) < 0.01, (msg or "") .. " " .. tostring(a) .. " ~ " .. tostring(b)) end
  T.eq(M.ColorPoints({ 1, 1, 1 }, nil, nil), nil, "a plain color: no rule")
  local grad = M.ColorPoints(nil, nil, nil)
  local r, g = M.EvalPoints(grad, 1)
  near(r, 0.2, "full: green") near(g, 0.75)
  r, g = M.EvalPoints(grad, 0)
  near(r, 0.85, "empty: red") near(g, 0.15)
  r, g = M.EvalPoints(grad, 0.5)
  near(r, 0.95, "half: yellow") near(g, 0.8)
  local low = M.ColorPoints({ 0, 0, 1 }, 0.3, { 1, 0, 0 })
  local b
  r, g, b = M.EvalPoints(low, 0.2)
  T.eq(r, 1, "below the threshold: the low color") T.eq(b, 0)
  r, g, b = M.EvalPoints(low, 0.31)
  near(b, 1, "above: the base color") near(r, 0)
  r, g, b = M.EvalPoints(low, 0.3)
  near(b, 1, "at the threshold: the base color")
  local both = M.ColorPoints(nil, 0.25, { 0.5, 0, 0.5 })
  r = M.EvalPoints(both, 0.1)
  T.eq(r, 0.5, "gradient with a low threshold: low color below")
  r, g = M.EvalPoints(both, 0.75)
  local gr, gg = M.EvalPoints(grad, 0.75)
  near(r, gr, "gradient above the threshold") near(g, gg)
  T.eq(M.ColorPoints({ 1, 1, 1 }, 0, { 1, 0, 0 }), nil, "a threshold at 0: no rule")
  T.ok(M.PointsKey(low) ~= M.PointsKey(both), "distinct rules, distinct curves")
  r = M.EvalPoints(grad, 0 / 0)
  near(r, 0.85, "NaN reads as empty")
  r = M.EvalPoints(grad, 2)
  near(r, 0.2, "clamped")
end)

KeystoneSpec("Unit frames: per-frame facts from the option declarations", function(T, ns)
  local M = ns.UnitModel
  local options = {
    { type = "header", label = "Look" },
    { key = "look", type = "select", own = true, tab = { look = "gallery" } },
    { key = "portrait", type = "select", own = true, tab = { look = 1 }, frames = { "big" } },
    { key = "trail", type = "toggle", restyle = true },
    { key = "rangeFade", type = "toggle", refresh = "range" },
    { key = "castPos", type = "select", own = true, refresh = "frames", tab = { cast = 1 }, frames = { "cast" } },
    { key = "quiet", type = "toggle", own = true, restyle = false, tab = { text = 1 } },
    { type = "group", label = "Party", children = {
      { key = "partySpacing", type = "range", tab = { layout = 2 }, frames = { "party" } },
      { key = "sideColumn", type = "toggle", own = true, tab = { layout = 1 }, frames = { "big", "party" } },
    } },
    { key = "combatIcon", type = "toggle", own = true, tab = { icons = 1 }, frames = { "player" } },
    { key = "comboPoints", type = "toggle", own = true, tab = { icons = 2 }, frames = { "combo" } },
    -- Shown only in the frame settings panel: hidden from the page, still a frame's own setting.
    { key = "auraHead", type = "header", label = "Buffs", hidden = true, tab = { auras = 1 }, frames = { "big" } },
    { key = "auraBuffs", type = "select", hidden = true, own = true, restyle = false, refresh = "frames",
      tab = { auras = 2 }, frames = { "big" } },
    -- Style.lua's copies carry their base's fields, so they are marked and never counted twice.
    { key = "player.portrait", type = "select", hidden = true, copy = true, own = true, tab = { look = 1 } },
  }
  local facts = M.OptionFacts({ options, M.SIZE_OPTS })
  T.eq(table.concat(facts.own, " "), "look portrait castPos quiet sideColumn combatIcon comboPoints auraBuffs",
    "declaration order, copies left out, panel-only options in")
  T.eq(facts.restyle.auraBuffs, nil, "an aura row isn't the look")
  T.eq(facts.restyle.trail, true, "marked restyle")
  T.eq(facts.refresh.rangeFade, "range", "what else a change refreshes")
  T.eq(facts.restyle.rangeFade, nil)
  T.eq(facts.refresh.castPos, "frames", "an own option can refresh more than its look")
  T.eq(facts.restyle.castPos, true)
  T.eq(facts.refresh.trail, nil)
  T.eq(facts.restyle.portrait, true, "an own option restyles without saying")
  T.eq(facts.restyle.quiet, nil, "restyle = false opts out")
  T.eq(facts.restyle.partySpacing, nil)
  T.eq(facts.restyle.castH, true, "every size restyles")

  local function tabs(scope)
    local out = {}
    for _, t in ipairs(M.FrameTabs({ options, M.SIZE_OPTS }, M.BY_ID[scope] or M.PARTY_BY_ID.party1, scope)) do
      out[#out + 1] = t.key .. ":" .. table.concat(t.keys, ",")
    end
    return table.concat(out, " ")
  end
  T.eq(tabs("player"), "look:portrait layout:sideColumn size:width,hpH,ppH,nameSize,valueSize,iconSize,castH "
    .. "icons:combatIcon cast:castPos,castH auras:auraHead,auraBuffs text:quiet",
    "the gallery is no row; the cast bar's height on two tabs; a header is a row of the tab")
  T.eq(tabs("target"), "look:portrait layout:sideColumn size:width,hpH,ppH,nameSize,valueSize,iconSize,castH "
    .. "icons:comboPoints cast:castPos,castH auras:auraHead,auraBuffs text:quiet", "a flag of the frame (combo)")
  T.eq(tabs("party"), "layout:sideColumn,partySpacing size:width,hpH,ppH,nameSize,valueSize,iconSize text:quiet",
    "by place, not declaration order; empty tabs left out; no cast bar tab")
  T.eq(tabs("pet"), "size:width,hpH,ppH,nameSize,valueSize,iconSize text:quiet", "small frames")
  T.eq(M.ForFrame(nil, M.BY_ID.pet, "pet"), true, "no frames field: every frame")

  local frames = {}
  for _, scope in ipairs(M.SCOPES) do frames[#frames + 1] = { M.BY_ID[scope] or M.PARTY_BY_ID.party1, scope } end
  T.eq(#M.OptionProblems({ options, M.SIZE_OPTS }, frames), 0, "every own key in exactly one tab some frame has")
  local broken = {
    { key = "a", own = true },
    { key = "b", own = true, tab = { look = 1, text = 1 } },
    { key = "c", own = true, tab = { icons = 1 }, frames = { "nobody" } },
    { key = "d", tab = { look = 1 } },
    { key = "e", tab = { nope = 1 } },
    { key = "f", refresh = "everything" },
  }
  local problems = table.concat(M.OptionProblems({ broken }, frames), "; ")
  T.ok(problems:find("a: own, in 0 tabs", 1, true), "an own key in no tab")
  T.ok(problems:find("b: own, in 2 tabs", 1, true), "an own key in two tabs")
  T.ok(problems:find("c: own, but no frame lists it", 1, true), "an own key no frame shows")
  T.ok(problems:find("share look#1", 1, true), "two keys at one place")
  T.ok(problems:find("e: no tab nope", 1, true), "an unknown tab")
  T.ok(problems:find("f: no refresh everything", 1, true), "a refresh nothing does")
end)

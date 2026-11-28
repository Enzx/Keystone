-- Unit frames: text presets, level text, the inside layout of a frame, combo pips, aura rows (Keystone_UnitFrames/Model.lua).
KeystoneSpec("Unit frames: range", function(T, ns)
  local M = ns.UnitModel
  T.eq(M.InRange({ self = true }), true)
  T.eq(M.InRange({ group = true, range = true }), true)
  T.eq(M.InRange({ group = true, range = nil }), false)
  T.eq(M.InRange({ range = false, spells = { 1 }, count = 1 }), true, "not in the group: the group answer doesn't count")
  T.eq(M.InRange({ spells = { 0 }, count = 1, near = true }), false, "a spell answer wins over the 28 yard check")
  T.eq(M.InRange({ spells = { false }, count = 1 }), false)
  T.eq(M.InRange({ spells = { 0, 1 }, count = 2 }), true, "in melee: Charge says no, Heroic Strike says yes")
  T.eq(M.InRange({ spells = { nil, 0 }, count = 2, near = true }), false, "a spell that can't tell is skipped")
  T.eq(M.InRange({ near = true }), true)
  T.eq(M.InRange({ near = false }), false)
  T.eq(M.InRange({}), true, "nothing to go by: shown in full")
  local secret = {}
  local function isSecret(v) return v == secret end
  T.eq(M.InRange({ group = true, range = secret }, isSecret), secret, "a hidden answer passes through")
  T.eq(M.InRange({ spells = { secret }, count = 1 }, isSecret), secret)
  T.eq(M.InRange({ spells = { secret, 1 }, count = 2 }, isSecret), true, "a readable yes wins")
  T.eq(M.RANGE_SPELLS.MAGE.enemy[1], 133)
end)

KeystoneSpec("Unit frames: aura rows", function(T, ns)
  local M = ns.UnitModel
  local d = M.AuraDefault("target")
  T.eq(d.rel, "unit.target")
  T.eq(d.relPoint, "TOPLEFT")
  T.eq(d.y, 14, "above the combo pips")
  T.eq(M.AuraDefault("focus").y, 6)
  T.eq(M.AuraPanelId("focus"), "unit.focus.auras")

  -- An attached row's opacity from its frame's panel's: opaque through the idle fade, gone with a hidden frame.
  T.eq(M.AuraRowAlpha(1, 0.5), 1)
  T.eq(M.AuraRowAlpha(0.5, 0.5), 1, "idle: the row stays opaque")
  T.eq(M.AuraRowAlpha(0.75, 0.5), 1, "on the way to idle")
  T.eq(M.AuraRowAlpha(0.25, 0.5), 0.5, "below the idle opacity only a frame turning invisible goes: the row follows")
  T.eq(M.AuraRowAlpha(0, 0.5), 0, "invisible with the frame")
  T.eq(M.AuraRowAlpha(0.25, 1), 0.25, "no idle fade: the row follows the panel")
  T.eq(M.AuraRowAlpha(0.25, 0), 1, "idle opacity 0: shown while the panel shows at all")
  T.eq(M.AuraRowAlpha(0, 0), 0)
  T.eq(M.AuraRowAlpha(nil, 0.5), 1, "no alpha known: opaque")

  -- In its own panel: the panel is as big as its rows.
  local function row(perRow, rows, size, gap) return { perRow = perRow, rows = rows, size = size or 20, gap = gap or 2 } end
  local w, h = M.AuraPanelSize(row(10, 1), row(10, 1))
  T.eq(w, 218, "ten icons of 20 with gaps of 2")
  T.eq(h, 42, "a line each and a gap between")
  w, h = M.AuraPanelSize(nil, row(4, 3))
  T.eq(w, 86, "one kind alone")
  T.eq(h, 64)
  w, h = M.AuraPanelSize(row(10, 1), row(10, 2, 30, 3))
  T.eq(w, 327, "as wide as the longer row")
  T.eq(h, 20 + 3 + 63, "the bigger gap between the kinds")

  -- Its corner dragged in the mover: the icons per row and rows that fit the new size.
  local g = M.AuraPanelFit(218, 42, row(10, 1), row(10, 1))
  T.eq(g.buffs.perRow, 10, "the same size: nothing changes")
  T.eq(g.buffs.rows, 1)
  T.eq(g.debuffs.rows, 1)
  g = M.AuraPanelFit(218, 64, row(10, 1), row(10, 2))
  T.eq(g.buffs.rows, 1, "the same size keeps an uneven split")
  T.eq(g.debuffs.rows, 2)
  g = M.AuraPanelFit(130, 42, row(10, 1), row(10, 1))
  T.eq(g.buffs.perRow, 6, "narrower: fewer per row")
  T.eq(g.debuffs.perRow, 6)
  T.eq(g.buffs.rows, 1, "the height didn't change: the rows stay")
  g = M.AuraPanelFit(218, 70, row(10, 1), row(10, 1))
  T.eq(g.buffs.perRow, 10, "the width didn't change: per row stays")
  T.eq(g.buffs.rows, 2, "taller by a line: buffs get it first")
  T.eq(g.debuffs.rows, 1)
  g = M.AuraPanelFit(218, 90, row(10, 1), row(10, 1))
  T.eq(g.buffs.rows, 2, "taller by two lines: one each")
  T.eq(g.debuffs.rows, 2)
  g = M.AuraPanelFit(218, 50, row(10, 2), row(10, 2))
  T.eq(g.debuffs.rows, 1, "shorter: debuffs give a line up first")
  T.eq(g.buffs.rows, 1)
  g = M.AuraPanelFit(218, 5, row(10, 2), row(10, 2))
  T.eq(g.buffs.rows + g.debuffs.rows, 2, "never below a line each")
  g = M.AuraPanelFit(2000, 2000, nil, row(4, 1))
  T.eq(g.buffs, nil, "a kind not in the panel")
  T.eq(g.debuffs.perRow, M.AURA_PER_ROW_MAX, "no more than the settings allow")
  T.eq(g.debuffs.rows, M.AURA_ROWS_MAX)
  T.eq(next(M.AuraPanelFit(100, 100, nil, nil)), nil, "no rows in the panel")

  -- The places on the grid: the side of the frame each stands for, and where a corner's row starts.
  local side, from = M.AuraSpot("tl")
  T.eq(side, "above")
  T.eq(from, true, "top left: from the left")
  side, from = M.AuraSpot("tr")
  T.eq(side .. " " .. tostring(from), "above false")
  side, from = M.AuraSpot("br")
  T.eq(side .. " " .. tostring(from), "below false")
  side, from = M.AuraSpot("l")
  T.eq(side, "left")
  T.eq(from, nil, "beside the frame: Icons fill decides")
  T.eq((M.AuraSpot("panel")), "panel")
  T.eq((M.AuraSpot("nonsense")), "above", "an unknown place: the default")
  for _, it in ipairs(M.AURA_PLACES) do T.ok(M.AuraSpot(it.value), it.value .. " has a side") end
  for _, it in ipairs(ns.Util.Spots("middle")) do T.ok(M.AURA_TEXT_POINT[it.value], it.value .. " has a point on the icon") end
  T.eq(M.AuraTextPoint("t", "br").point, "TOP")
  T.eq(M.AuraTextPoint("middle", "br").point, "CENTER")
  T.eq(M.AuraTextPoint("nonsense", "br").point, "BOTTOMRIGHT", "an unknown place: the fallback")

  -- Which way rows grow, and the corner they start in.
  local up, fromLeft = M.AuraGrowth("above", "down", "auto")
  T.eq(up, true, "above the frame always up, whatever the setting")
  T.eq(fromLeft, true)
  up = M.AuraGrowth("below", "up", "auto")
  T.eq(up, false, "below always down")
  up, fromLeft = M.AuraGrowth("left", "auto", "auto")
  T.eq(up, false, "beside the frame: down from its top")
  T.eq(fromLeft, false, "left of the frame: filled from the right, away from it")
  up, fromLeft = M.AuraGrowth("right", "up", "auto")
  T.eq(up, true)
  T.eq(fromLeft, true)
  up, fromLeft = M.AuraGrowth("panel", "auto", "right")
  T.eq(up, true, "in a panel: up, as rows always grew there")
  T.eq(fromLeft, false)
  up, fromLeft = M.AuraGrowth("above", "auto", "left", false)
  T.eq(fromLeft, false, "a corner's own start decides, whatever Icons fill says")
  up, fromLeft = M.AuraGrowth("below", "auto", "right", true)
  T.eq(up, false)
  T.eq(fromLeft, true)
  T.eq(M.AuraCorner(true, true), "BOTTOMLEFT")
  T.eq(M.AuraCorner(false, false), "TOPRIGHT")
  local point, rel = M.AuraStack(true, false)
  T.eq(point .. " " .. rel, "BOTTOMRIGHT TOPRIGHT", "a second row above the first")

  -- How many in a row, and how long it is.
  T.eq(M.AuraPerRow(6, "above", 246, 20, 2), 6, "the setting")
  T.eq(M.AuraPerRow(0, "above", 246, 20, 2), 11, "0: as many as fit the frame's width")
  T.eq(M.AuraPerRow(0, "left", 246, 20, 2), 5, "beside the frame: half")
  T.eq(M.AuraPerRow(0, "below", 10, 20, 2), 1, "at least one")
  T.eq(M.AuraPerRow(0, "above", 246, 20, 2, true), 5, "sharing the line with the other kind: half")
  T.eq(M.AuraPerRow(6, "above", 246, 20, 2, true), 6, "a number set is kept")
  T.eq(M.AuraLineSize(10, 32, 2), 338)
  T.eq(M.AuraLineSize(1, 32, 2), 32)

  -- Time left: from when it shows, its color steps and the mover's samples.
  T.eq(M.AuraTimeFrom("off"), nil, "Off: no time")
  T.eq(M.AuraTimeFrom("10"), 10)
  T.eq(M.AuraTimeFrom("300"), 300)
  T.eq(M.AuraTimeFrom("always"), math.huge, "Always: from any time left")
  T.eq(M.AuraTimeFrom(nil), math.huge, "unset: always")
  for _, it in ipairs(M.AURA_TIME_SHOWN) do
    if it.value ~= "off" then T.ok(M.AuraTimeFrom(it.value) > M.AURA_TIME_WARN, it.value .. " shows before the red starts") end
  end
  local steps = M.AuraTimeSteps(60, false)
  T.eq(#steps, 2)
  T.eq(steps[1].at .. " " .. steps[1].color, "0 normal")
  T.eq(steps[2].at .. " " .. steps[2].color, "60 hidden")
  steps = M.AuraTimeSteps(30, true)
  T.eq(#steps, 3)
  T.eq(steps[1].at .. " " .. steps[1].color, "0 warn", "red in the last seconds")
  T.eq(steps[2].at .. " " .. steps[2].color, M.AURA_TIME_WARN .. " normal")
  T.eq(steps[3].at .. " " .. steps[3].color, "30 hidden")
  steps = M.AuraTimeSteps(math.huge, false)
  T.eq(#steps, 1, "always shown: never hidden")
  T.eq(steps[1].color, "normal")
  steps = M.AuraTimeSteps(math.huge, true)
  T.eq(#steps, 2)
  T.eq(steps[2].at .. " " .. steps[2].color, M.AURA_TIME_WARN .. " normal")
  T.eq(M.AuraTimeSample(1, 60), nil, "every other sample icon has a time")
  T.eq(M.AuraTimeSample(2, 60), 3, "the first inside the last seconds")
  T.eq(M.AuraTimeSample(4, 60), 16)
  T.eq(M.AuraTimeSample(4, 10), 10, "none past where the time starts to show")
  T.eq(M.AuraTimeSample(8, math.huge), 120, "always: longer ones too")
  T.eq(M.AuraTimeSample(12, math.huge), 3600)
  T.eq(M.AuraTimeSample(14, math.huge), 3, "and around again")
  T.eq(M.AuraTimeSample(2, nil), nil, "Off: no sample")

  -- The number format's rules, and the text they give.
  local rules = M.AuraTimeRules(false, "down")
  T.eq(#rules, 2, "seconds only")
  T.eq(rules[1].format, "%.1f")
  T.eq(rules[2].threshold, 1)
  T.eq(rules[2].rounding, "down")
  rules = M.AuraTimeRules(true, "down")
  T.eq(#rules, 4, "with minutes and hours")
  T.eq(rules[3].threshold, 60)
  T.eq(rules[3].components[1].div, 60, "minutes: the seconds divided first")
  T.eq(rules[4].threshold, 3600)
  T.eq(rules[4].components[1].div, 3600)
  T.eq(M.AuraTimeText(0.47, true), "0.4", "tenths in the last second, rounded down")
  T.eq(M.AuraTimeText(59.9, true), "59")
  T.eq(M.AuraTimeText(60, true), "1m")
  T.eq(M.AuraTimeText(119, true), "1m", "whole minutes, rounded down")
  T.eq(M.AuraTimeText(1800, true), "30m")
  T.eq(M.AuraTimeText(3600, true), "1h")
  T.eq(M.AuraTimeText(7300, true), "2h")
  T.eq(M.AuraTimeText(120, false), "120", "without the long format: seconds")

  -- Where an attached row's corner sits on a 200 x 50 frame (offsets from its top left, y up).
  local o = { up = true, fromLeft = true, width = 100, top = 6, bottom = 4, side = 4 }
  local c, x, y = M.AuraAttach("above", 200, 50, o)
  T.eq(c .. " " .. x .. " " .. y, "BOTTOMLEFT 0 6", "above: over the top left, clear of the pips")
  o.fromLeft = false
  c, x, y = M.AuraAttach("above", 200, 50, o)
  T.eq(c .. " " .. x .. " " .. y, "BOTTOMRIGHT 200 6", "filled from the right: from the top right")
  o.up, o.fromLeft = false, true
  c, x, y = M.AuraAttach("below", 200, 50, o)
  T.eq(c .. " " .. x .. " " .. y, "TOPLEFT 0 -54", "below: under the bottom edge")
  o.fromLeft = false
  c, x, y = M.AuraAttach("left", 200, 50, o)
  T.eq(c .. " " .. x .. " " .. y, "TOPRIGHT -4 0", "left, from the right: its right end by the frame")
  o.fromLeft = true
  c, x, y = M.AuraAttach("left", 200, 50, o)
  T.eq(c .. " " .. x .. " " .. y, "TOPLEFT -104 0", "left, from the left: a whole row's length away")
  o.up = true
  c, x, y = M.AuraAttach("right", 200, 50, o)
  T.eq(c .. " " .. x .. " " .. y, "BOTTOMLEFT 204 -50", "growing up beside the frame: level with its bottom")
  o.fromLeft = false
  c, x, y = M.AuraAttach("right", 200, 50, o)
  T.eq(c .. " " .. x .. " " .. y, "BOTTOMRIGHT 304 -50")

  -- The mover's samples, laid out as the game's flow layout does.
  local list, w, h = M.AuraFlow({ 30, 20, 20, 20, 20 }, 54, 2, 2)
  T.eq(#list, 4, "two lines at most: the last icon is left out")
  T.eq(list[2].x, 32)
  T.eq(list[3].x .. " " .. list[3].y, "0 32", "wrapped under the taller first line")
  T.eq(w, 52)
  T.eq(h, 52)
  list, w, h = M.AuraFlow({ 20, 20, 20 }, 64, 2)
  T.eq(#list, 3, "three fit in 64 exactly")
  T.eq(w .. " " .. h, "64 20")

  local f = M.AuraFilters("buffs", "all", false, false, 8)
  T.eq(f.mine.filter, "HELPFUL|PLAYER")
  T.eq(f.other.filter, "HELPFUL|!PLAYER")
  T.eq(f.other.count, 8)
  f = M.AuraFilters("buffs", "mine", false, false, 8)
  T.eq(f.other.count, 0, "only yours: no others' buffs on a friend")
  f = M.AuraFilters("debuffs", "mine", false, false, 8)
  T.eq(f.other.count, 8, "debuffs on a friend stay in full")
  f = M.AuraFilters("debuffs", "mine", true, false, 8)
  T.eq(f.other.count, 0, "only yours: no others' debuffs on an enemy")
  f = M.AuraFilters("buffs", "mine", true, false, 8)
  T.eq(f.other.count, 8, "an enemy's buffs stay in full")
  f = M.AuraFilters("debuffs", "all", true, true, 8)
  T.eq(f.mine.count, 0, "out of sight: no split by caster")
  T.eq(f.other.filter, "HARMFUL")
  T.eq(f.other.count, 8)
  f = M.AuraFilters("buffs", "off", false, false, 8)
  T.eq(f.mine.count + f.other.count, 0)
  f = M.AuraFilters("debuffs", "dispel", false, false, 8)
  T.eq(f.mine.filter, "HARMFUL|PLAYER|RAID", "only those you can remove: the game's RAID filter")
  T.eq(f.other.filter, "HARMFUL|!PLAYER|RAID")
  T.eq(f.other.count, 8)
  f = M.AuraFilters("debuffs", "dispel", true, false, 8)
  T.eq(f.other.filter, "HARMFUL|!PLAYER", "an enemy's debuffs stay in full")
  f = M.AuraFilters("debuffs", "dispel", false, true, 8)
  T.eq(f.mine.count + f.other.count, 0, "out of sight the game can't tell: none")
  T.eq(#M.AURA_SHOWN.debuffs, 4)
  T.eq(#M.AURA_SHOWN.buffs, 3, "buffs have nothing to remove")
end)

-- Offline-only: the plugin loads on demand in-game.
KeystoneSpec("Unit frames: health and power text presets", function(T, ns)
  local M = ns.UnitModel
  local F = ns.Format
  T.eq(M.ValueText("percent", 424, 1000), "42%")
  T.eq(M.ValueText("percent", 1000, 1000), "100%")
  T.eq(M.ValueText("current", 12345, 20000), "12.3K")
  T.eq(M.ValueText("both", 12345, 20000), "12.3K / 20K")
  T.eq(M.ValueText("curpct", 12345, 20000), "12.3K  62%")
  T.eq(M.ValueText("missing", 20000, 20000), "", "a full bar misses nothing")
  T.eq(M.ValueText("missing", 15000, 20000), F.MINUS .. "5K")
  T.eq(M.ValueText("off", 1, 2), "")
  T.eq(M.ValueText("percent", 0, 0), F.MISSING, "no maximum: a dash")
  T.eq(M.ValueText("current", 0, 0), "0", "a unit with no power shows 0")
  T.eq(M.HiddenPath("current"), "raw")
  T.eq(M.HiddenPath("curpct"), "percent")
  T.eq(M.HiddenPath("missing"), "missing", "missing: the game's own missing amount")
  T.eq(M.HiddenPath("max"), "raw")
  T.eq(M.HiddenPath("off"), nil)
  T.eq(M.ValueText("max", 12345, 20000), "20K")

  -- A unit without power shows no text.
  T.eq(M.NoPower(0), true)
  T.eq(M.NoPower(nil), true)
  T.eq(M.NoPower(100), false)

  -- The bar's text, given where the percent goes: in the column or off, the bar leaves it out.
  T.eq(M.BarPreset("curpct", "column", "percent"), "both", "the percent has its column: the bar shows current / max")
  T.eq(M.BarPreset("percent", "column", "percent"), "off")
  T.eq(M.BarPreset("curpct", "off", nil), "current")
  T.eq(M.BarPreset("percent", "off", nil), "off")
  T.eq(M.BarPreset("curpct", "inbar", nil), "curpct")
  T.eq(M.BarPreset("curpct", "column", "missing"), "curpct", "the column shows something else: the bar keeps its percent")
  T.eq(M.BarPreset("missing", "column", "percent"), "missing")
  for _, it in ipairs(M.COLUMN_TEXTS) do T.ok(M.ValueText(it.value, 500, 1000) ~= nil, it.value .. " is a preset") end

  -- The column is wider for a number than for the percent, and the bars give up that width.
  local s = { width = 200, hpH = 20, ppH = 8, nameSize = 12, valueSize = 12 }
  local narrow = M.TilesGeometry(s, { column = true })
  local wide = M.TilesGeometry(s, { column = true, columnWide = true })
  T.ok(wide.column.w > narrow.column.w, "a number needs more room than the percent")
  T.eq(wide.health.w + wide.column.w, narrow.health.w + narrow.column.w, "the frame keeps its width")
end)

KeystoneSpec("Unit frames: level text", function(T, ns)
  local M = ns.UnitModel
  T.eq(M.LevelText(60, "normal"), "60")
  T.eq(M.LevelText(61, "elite"), "61+")
  T.eq(M.LevelText(30, "rare"), "30R")
  T.eq(M.LevelText(30, "rareelite"), "30R+")
  T.eq(M.LevelText(-1, "normal"), "??")
  T.eq(M.LevelText(63, "worldboss"), "B")
end)

KeystoneSpec("Unit frames: frame layout", function(T, ns)
  local M = ns.UnitModel
  local g = M.Geometry(236, 52, { portrait = "LEFT", power = true, pad = 2 })
  T.eq(g.portrait.size, 48)
  T.eq(g.barX, 52, "bars start after the portrait and a 2 px gap")
  T.eq(g.barW, 182)
  T.eq(g.healthH + 1 + g.powerH, 48, "health, a 1 px line and power fill the inside")
  T.eq(g.powerH, 14)
  g = M.Geometry(236, 52, { portrait = "RIGHT", power = true, pad = 2 })
  T.eq(g.barX, 2)
  T.eq(g.portrait.x, 186)
  g = M.Geometry(120, 24, { power = true, pad = 2 })
  T.eq(g.powerH, 4, "small frames get a thin power line")
  T.eq(g.healthH, 15)
  T.eq(M.Geometry(120, 24, { pad = 2 }).powerH, 0)
end)

KeystoneSpec("Unit frames: frames, pips and cast time", function(T, ns)
  local M = ns.UnitModel
  T.eq(#M.FRAMES, 6)
  T.eq(M.BY_ID.target.default.point, "CENTER")
  T.eq(M.BY_ID.targettarget.default.rel, "unit.target", "target of target docks to the target")
  T.eq(M.CastDefault("target").rel, "unit.target")
  T.eq(M.CastDefault("player").rel, nil)
  local pips = M.Pips(5, 118, 3)
  T.eq(#pips, 5)
  T.eq(pips[1].x, 0)
  T.eq(pips[5].x + pips[5].w, 118, "the row fills its width")
  T.eq(M.CastTime(1.24), "1.2")
  T.eq(M.CastTime(12.6), "13")
  T.eq(M.CastTime(-1), "0.0")
  T.eq(M.FontSizes(12, true).name, 12)
  T.eq(M.FontSizes(12, false).name, 11, "small frames: one size less")
end)

KeystoneSpec("Unit frames: the cast time is formatted only when its text changes", function(T, ns)
  local M = ns.UnitModel
  -- Equal keys, equal texts, and the other way round, over half a minute in hundredths.
  local byKey, byText = {}, {}
  for i = 0, 3000 do
    local s = i / 100
    local key, text = M.CastTimeKey(s), M.CastTime(s)
    T.ok(byKey[key] == nil or byKey[key] == text, "one text per key at " .. s)
    T.ok(byText[text] == nil or byText[text] == key, "one key per text at " .. s)
    byKey[key], byText[text] = text, key
  end
  T.eq(M.CastTimeKey(1.24), M.CastTimeKey(1.2), "the same tenth")
  T.ok(M.CastTimeKey(1.26) ~= M.CastTimeKey(1.24), "the next tenth")
  T.ok(M.CastTimeKey(9.96) ~= M.CastTimeKey(10.2), "10.0 and 10 are different texts")
  T.eq(M.CastTimeKey(-1), M.CastTimeKey(0), "past the end: 0.0")
end)

KeystoneSpec("Unit frames: what a setting's change reaches", function(T, ns)
  local M = ns.UnitModel
  local base, scope, kind = M.KeyScope("player.look")
  T.eq(base, "look")
  T.eq(scope, "player", "a frame's own key: that frame")
  T.eq(kind, nil)
  base, scope, kind = M.KeyScope("all-small.hpH")
  T.eq(base, "hpH")
  T.eq(scope, nil)
  T.eq(kind, "small", "a kind's size: that kind")
  base, scope, kind = M.KeyScope("party.castPlace")
  T.eq(scope, "party")
  base, scope, kind = M.KeyScope("look")
  T.eq(base, "look")
  T.eq(scope, nil, "a setting for all frames: every frame")
  T.eq(kind, nil)

  T.eq(M.Concerns(M.BY_ID.player, "player", nil), true)
  T.eq(M.Concerns(M.BY_ID.target, "player", nil), false, "another frame's own setting")
  T.eq(M.Concerns(M.PARTY_BY_ID.party2target, "party", nil), true, "the party's own settings reach its targets")
  T.eq(M.Concerns(M.BY_ID.pet, nil, "small"), true)
  T.eq(M.Concerns(M.PARTY_BY_ID.partypet1, nil, "small"), true, "party pets are small frames")
  T.eq(M.Concerns(M.PARTY_BY_ID.party1, nil, "small"), false)
  T.eq(M.Concerns(M.BY_ID.focus, nil, "big"), true)
  T.eq(M.Concerns(M.BY_ID.focustarget, nil, nil), true, "every frame")
end)

KeystoneSpec("Unit frames: polled units and the test party", function(T, ns)
  local M = ns.UnitModel
  local changed, keep = M.PolledUnitChanged(nil, "Creature-1", false)
  T.eq(changed, true, "a first readable GUID: refresh in full")
  T.eq(keep, "Creature-1")
  changed, keep = M.PolledUnitChanged("Creature-1", "Creature-1", false)
  T.eq(changed, false, "the same unit: health and power only")
  changed = M.PolledUnitChanged("Creature-1", "Player-2", false)
  T.eq(changed, true, "someone else")
  local secret = {}
  changed, keep = M.PolledUnitChanged("Creature-1", secret, true)
  T.eq(changed, false, "a hidden GUID is not compared")
  T.eq(keep, nil, "and not kept")
  T.eq((M.PolledUnitChanged(keep, "Creature-1", false)), true, "the next readable one refreshes in full")

  T.eq(M.TestPartyKept(true, false), true, "the settings window is open")
  T.eq(M.TestPartyKept(false, true), true, "the mover is open")
  T.eq(M.TestPartyKept(nil, nil), false, "both closed: it ends")
end)

KeystoneSpec("Unit frames: looks and their pieces", function(T, ns)
  local M = ns.UnitModel
  T.eq(#M.LOOKS, 5)
  T.eq(M.LOOKS[1].value, "tiles", "Tiles first, the default")
  T.eq(M.LookKey("nope"), "tiles", "an unknown look is Tiles")
  T.eq(M.LookKey(nil), "tiles")
  T.eq(M.LookPieces("tiles", { big = true, portrait = true }).tiles, true)
  T.eq(M.CastLook("tiles", true), "tiles", "Tiles cast bars are tiles, never the theme's bar art")
  local p = M.LookPieces("theme", { big = true, portrait = true })
  T.eq(p.backdrop, true)
  T.eq(p.portrait, true)
  T.eq(p.art, nil)
  T.eq(M.LookPieces("theme", { big = false, portrait = true }).portrait, false, "small frames have no portrait")
  T.eq(M.LookPieces("theme", { big = true, portrait = false }).portrait, false, "Portrait: None")

  p = M.LookPieces("blizzard", { big = true, portrait = true, unitArt = true, barArt = true })
  T.eq(p.art, "unit")
  T.eq(p.backdrop, false)
  T.eq(p.nameAbove, true, "the name sits in the art's band")
  T.eq(p.ring, true)
  T.eq(p.blizzardBars, true)
  p = M.LookPieces("blizzard", { big = true, portrait = false, unitArt = true })
  T.eq(p.art, "unit", "no portrait: the art without its ring")
  T.eq(p.ring, false)
  p = M.LookPieces("blizzard", { big = true, portrait = true, unitArt = false, barArt = true })
  T.eq(p.art, nil, "missing unit art")
  T.eq(p.backdrop, true, "falls back to the theme's frame")
  T.eq(M.LookPieces("blizzard", { big = false, barArt = true }).art, "bar", "small frames: the status bar frame")
  T.eq(M.LookPieces("blizzard", { big = false, barArt = false }).backdrop, true)

  p = M.LookPieces("bronze", { big = true, portrait = true })
  T.eq(p.bevel, true)
  T.eq(p.backdrop, false)
  T.eq(p.track, "bronze")
  p = M.LookPieces("minimal", { big = true, portrait = true })
  T.eq(p.portrait, false, "Minimal keeps the screen center clear")
  T.eq(p.backdrop, false)
  T.eq(p.bevel, false)

  T.eq(M.CastLook("blizzard", true), "blizzard")
  T.eq(M.CastLook("blizzard", false), "theme", "cast bars without the art: the theme's bar")
  T.eq(M.CastLook("bronze", false), "bronze")
  T.eq(M.CastLook(nil, true), "tiles", "no look set: the default, Tiles")
  local r, g, b, a = M.AuraEdge("bronze")
  T.eq(r, M.BRONZE.edge[1])
  T.eq(a, 1)
  r, g, b, a = M.AuraEdge("theme")
  T.eq(r + g + b, 0, "black edge in Match theme")
  T.eq(a, 0.9)
end)

KeystoneSpec("Unit frames: geometry of each look", function(T, ns)
  local M = ns.UnitModel
  local function look(name, o) return M.LookPieces(name, o) end
  local big = { big = true, portrait = true, unitArt = true, barArt = true }

  -- Match theme: today's layout.
  local g = M.LookGeometry(look("theme", big), 236, 52, { side = "LEFT", themePad = 2 })
  local old = M.Geometry(236, 52, { portrait = "LEFT", power = true, pad = 2 })
  T.eq(g.barX, old.barX)
  T.eq(g.healthH, old.healthH)
  T.eq(g.powerY, 2 + old.healthH + 1, "power right under the health and a 1 px line")
  T.eq(g.portrait.y, 2)

  g = M.LookGeometry(look("bronze", big), 236, 52, { side = "LEFT" })
  T.eq(g.portrait.x, 4, "inside the bronze edge")
  T.eq(g.portrait.size, 44)
  T.eq(g.barX, 53, "the portrait's own edge, then a pixel of track")
  T.eq(g.barW, 179)

  g = M.LookGeometry(look("minimal", big), 236, 52, { side = "LEFT" })
  T.eq(g.portrait, nil)
  T.eq(g.barX, 0)
  T.eq(g.barW, 236)
  T.eq(g.powerH, 3, "a thin power line")
  T.eq(g.healthH, 48)
  T.eq(M.LookGeometry(look("minimal", big), 120, 24, {}).powerH, 2)

  g = M.LookGeometry(look("blizzard", { big = false, barArt = true }), 120, 24, {})
  T.eq(g.healthY, 5, "between the status bar frame's rails")
  T.eq(g.barX, 3, "in from its pointed ends")
  T.eq(g.barW, 114)
  T.eq(g.healthH + 1 + g.powerH, 14)
end)

KeystoneSpec("Unit frames: Blizzard art cut to the frame", function(T, ns)
  local M = ns.UnitModel
  local player, target = M.ART.player, M.ART.target
  T.eq(M.ART_FOR.focus, "target", "focus wears the target's art")
  T.eq(M.ART_FOR.pet, nil, "small frames: no unit art")

  -- At the art's own size nothing stretches.
  local g = M.ArtGeometry(198, 71, player, "LEFT", true)
  T.eq(g.scale, 1)
  T.eq(g.portrait.x, 4)
  T.eq(g.barX, 65)
  T.eq(g.barW, 124)
  T.eq(g.healthY, 25)
  T.eq(g.slices[2].w, 198 - 64 - 9)
  T.eq(g.mirrored, false)

  -- Wider: the caps keep their shape, the bar section stretches.
  g = M.ArtGeometry(236, 71, player, "LEFT", true)
  T.eq(g.slices[1].w, 64)
  T.eq(g.slices[3].x, 227)
  T.eq(g.barW, 162)
  T.eq(g.slices[1].u0, 0)
  T.eq(g.slices[3].u1, 1)

  -- Shorter: everything scales with the height, the ring stays round.
  g = M.ArtGeometry(236, 52, player, "LEFT", true)
  T.eq(g.scale, 52 / 71)
  T.eq(g.portrait.size, 60 * 52 / 71)
  T.eq(g.top, 0)

  -- Too narrow for both caps: they shrink and the art centers vertically.
  g = M.ArtGeometry(60, 71, player, "LEFT", true)
  T.ok(g.scale < 1, "caps scaled down")
  T.ok(g.top > 0, "centered vertically")
  T.ok(g.slices[2].w >= 8, "a middle remains")

  -- Without a portrait the far cap, mirrored, closes the near end.
  g = M.ArtGeometry(236, 71, player, "LEFT", false)
  T.eq(g.portrait, nil)
  T.eq(g.barX, 9)
  T.eq(g.barW, 218)
  T.eq(g.slices[1].u0, 1, "mirrored")
  T.eq(g.slices[1].u1, 189 / 198)

  -- The target's art on the right, as drawn: bars from its left end, portrait at the right.
  g = M.ArtGeometry(236, 67, target, "RIGHT", true)
  T.eq(g.barX, 4)
  T.eq(g.barW, 168)
  T.eq(g.portrait.x, 173, "the stretch goes into the bar section")
  T.eq(g.slices[1].x, 172, "the portrait cap at the right end")
  T.eq(g.slices[1].u0, 128 / 192, "not mirrored")
  T.eq(g.slices[1].u1, 1)
  T.eq(g.slices[3].x, 0)
  T.eq(g.slices[3].u0, 0)
  T.eq(g.mirrored, false)
  local boss = M.BossPlacement(g, target, "RIGHT", 99, 81)
  T.eq(boss.x, 173 + 58 + 15 - 99, "the dragon reaches out past the ring")
  T.eq(boss.y, 4 - 11)
  T.eq(boss.flip, false)

  -- Focus: the same art turned around.
  g = M.ArtGeometry(236, 67, target, "LEFT", true)
  T.eq(g.portrait.x, 5)
  T.eq(g.barX, 64)
  T.eq(g.mirrored, true)
  T.eq(g.slices[1].u0, 1, "the art's right end drawn on the left, flipped")
  boss = M.BossPlacement(g, target, "LEFT", 99, 81)
  T.eq(boss.x, 5 - 15)
  T.eq(boss.flip, true)
  T.eq(M.BossPlacement(M.ArtGeometry(236, 67, target, "LEFT", false), target, "LEFT", 99, 81), nil, "no portrait, no dragon")
  T.ok(M.BOSS_ART.elite[1]:find("Boss") ~= nil)
  T.eq(M.BOSS_ART.normal, nil)
end)

KeystoneSpec("Unit frames: party slots and defaults", function(T, ns)
  local M = ns.UnitModel
  T.eq(#M.PARTY, 5)
  T.eq(M.PARTY[1].unit, "player", "yourself first")
  T.eq(M.PARTY_BY_ID.party4.unit, "party4")
  T.eq(M.FramePanelId(M.PARTY_BY_ID.party2), "unit.party", "every member in the one party panel")
  T.eq(M.FramePanelId(M.BY_ID.target), "unit.target")
  T.eq(#M.PartyIds(false), 4)
  T.eq(M.PartyIds(false)[1], "party1")
  T.eq(#M.PartyIds(true), 5)
  T.eq(M.PartyIds(true)[1], "partyplayer")

  local d = M.PartyDefault("vertical", false, 8)
  T.eq(d.rel, nil, "not docked: nothing to loop with")
  T.eq(d.point, "LEFT")
  T.eq(d.w, 150)
  T.eq(d.h, 4 * 36 + 3 * 8)
  T.eq(M.PartyDefault("vertical", true, 8).h, 5 * 36 + 4 * 8, "room for yourself")
  d = M.PartyDefault("horizontal", false, 8)
  T.eq(d.w, 4 * 120 + 3 * 8)
  T.eq(d.h, 36)

  local s = M.PartySlots(150, 168, 4, "vertical", 8)
  T.eq(#s, 4)
  T.eq(s[1].y, 0)
  T.eq(s[1].h, 36)
  T.eq(s[2].y, 44)
  T.eq(s[4].y + s[4].h, 168, "the slots fill the panel")
  T.eq(s[3].w, 150)
  T.eq(s[3].x, 0)
  s = M.PartySlots(504, 36, 4, "horizontal", 8)
  T.eq(s[2].x, 128)
  T.eq(s[4].x + s[4].w, 504)
  T.eq(s[1].h, 36)
  s = M.PartySlots(150, 168, 5, "vertical", 8)
  T.eq(s[1].h, 27, "yourself too: each member a little smaller")
  T.ok(s[5].y + s[5].h <= 168, "still inside the panel")
  T.eq(M.PartySlots(10, 10, 4, "vertical", 40)[1].h, 1, "too small a panel: never below a pixel")

  -- Pets and targets.
  d = M.PartyDefault("vertical", false, 8, true, true)
  T.eq(d.w, 150 + 3 + 90, "room for the targets on the right")
  T.eq(d.h, 4 * (36 + 2 + 14) + 3 * 8, "and the pets under each member")
  d = M.PartyDefault("horizontal", false, 8, false, true)
  T.eq(d.w, 4 * (120 + 3 + 90) + 3 * 8)
  T.eq(d.h, 36)
  local c = M.PartyCell(150, 36, false, false)
  T.eq(c.member.w, 150)
  T.eq(c.member.h, 36)
  T.eq(c.pet, nil)
  T.eq(c.target, nil)
  c = M.PartyCell(243, 52, true, true)
  T.eq(c.member.w, 150, "default sizes come back at the default slot size")
  T.eq(c.member.h, 36)
  T.eq(c.target.x, 153)
  T.eq(c.target.w, 90)
  T.eq(c.target.h, 36, "the target is as tall as the member")
  T.eq(c.pet.y, 38)
  T.eq(c.pet.h, 14)
  T.eq(c.pet.w, 150, "the pet is as wide as the member")
  T.eq(c.target.x + c.target.w, 243, "the parts fill the slot")
  c = M.PartyCell(486, 104, true, true)
  T.eq(c.target.w, 180, "a bigger panel makes every part bigger")
  T.eq(c.pet.h, 28)
  T.eq(#M.PARTY_MINIS, 8)
  T.eq(M.PARTY_BY_ID.partypet2.unit, "partypet2")
  T.eq(M.PARTY_BY_ID.party3target.polled, true, "targets are polled")
  T.eq(M.FramePanelId(M.PARTY_BY_ID.party1target), M.PARTY_PANEL, "in the party panel")

  T.eq(M.PartyDriver(true), "[group:raid] hide; show")
  T.eq(M.PartyDriver(false), nil, "shown in a raid too")
  T.eq(M.PARTY_SELF_DRIVER, "[group] show; hide")
end)

KeystoneSpec("Unit frames: party text and debuffs", function(T, ns)
  local M = ns.UnitModel
  T.eq(M.FramePreset("curpct", "big"), "curpct")
  T.eq(M.FramePreset("curpct", "small"), "percent")
  T.eq(M.FramePreset("missing", "small"), "percent", "small frames keep the percent")
  T.eq(M.FramePreset("off", "small"), "off")
  T.eq(M.FramePreset("curpct", "party"), "percent", "too wide for a party member")
  T.eq(M.FramePreset("both", "party"), "percent")
  T.eq(M.FramePreset("missing", "party"), "missing", "healers keep the missing health")
  T.eq(M.FramePreset("current", "party"), "current")
  T.eq(M.FramePreset("off", "party"), "off")
  T.eq(M.FramePreset("custom", "party"), "custom", "party members follow a custom template")
  T.eq(M.FramePreset("custom", "small"), "percent")

  -- The custom health text.
  local parts = M.ParseTemplate("{cur} / {max}  {percent}")
  T.eq(#parts, 5)
  T.eq(M.TemplateText(parts, 12345, 20000), "12.3K / 20K  62%")
  T.eq(M.TemplateText(M.ParseTemplate("HP {missing}"), 700, 1000), "HP " .. M.F.MINUS .. "300")
  T.eq(M.TemplateText(M.ParseTemplate("{missing}"), 1000, 1000), "", "nothing missing while full")
  T.eq(M.TemplateText(M.ParseTemplate("{percent}"), 5, 0), M.F.MISSING, "no max: a dash")
  T.eq(M.TemplateText(M.ParseTemplate("plain"), 1, 2), "plain")
  T.eq(M.TemplateText(M.ParseTemplate(""), 1, 2), "")
  local ok, msg = M.ParseTemplate("{hp}")
  T.eq(ok, nil)
  T.ok(msg:find("unknown {hp}"), "names the bad token")
  T.eq((M.ParseTemplate("{cur")), nil, "an unclosed brace")
  T.eq((M.ParseTemplate("cur}")), nil)
  T.eq((M.ParseTemplate(string.rep("x", 41))), nil, "too long")
  T.ok(M.ParseTemplate(M.TEMPLATE_DEFAULT), "the default is valid")
  local fmt, args = M.TemplateFormat(M.ParseTemplate("{cur} / {max} {percent} {missing} 5%"))
  T.eq(fmt, "%s / %s %.0f%% " .. M.F.MISSING .. " 5%%", "hidden numbers: placeholders, a dash for {missing}, % escaped")
  T.eq(table.concat(args, ","), "cur,max,percent")

  local f = M.PartyDebuffFilters(false, false, 4)
  T.eq(f.dispel.filter, "HARMFUL|RAID", "yours to dispel first")
  T.eq(f.dispel.count, 4)
  T.eq(f.other.filter, "HARMFUL|!RAID")
  T.eq(f.other.count, 4)
  T.eq(M.PartyDebuffFilters(true, false, 4).other.count, 0, "only dispellable")
  f = M.PartyDebuffFilters(false, true, 4)
  T.eq(f.dispel.count, 0, "out of sight: no split")
  T.eq(f.other.filter, "HARMFUL")
  T.eq(f.other.count, 4)
  T.eq(M.PartyDebuffFilters(true, true, 4).other.count, 0)
  T.eq(M.PartyDebuffWidth(4, 20, 2), 86)
  T.eq(M.PartyDebuffWidth(1, 20, 2), 20)
end)

KeystoneSpec("Unit frames: the test party", function(T, ns)
  local M = ns.UnitModel
  local list = M.TEST_PARTY
  T.eq(#list, 4, "party1 to party4")
  local classes, powers, dead, offline, healed, typed = {}, {}, 0, 0, 0, {}
  for _, m in ipairs(list) do
    classes[m.class] = true
    powers[m.power] = true
    if m.dead then dead = dead + 1 end
    if m.offline then offline = offline + 1 end
    if m.heals and m.shield then healed = healed + 1 end
    T.ok(m.name and m.level and m.maxHealth and m.maxPower, "complete sample")
    T.ok(m.health >= 0 and m.health <= 1, "health is a share")
    for _, d in ipairs(m.debuffs) do
      typed[d.type] = true
      T.ok(M.DISPEL_COLORS[d.type] ~= nil, "a dispel color for " .. d.type)
    end
  end
  local n = 0
  for _ in pairs(classes) do n = n + 1 end
  T.eq(n, 4, "four classes")
  T.ok(powers.MANA and powers.RAGE and powers.ENERGY, "mana, rage and energy")
  T.eq(dead, 1)
  T.eq(offline, 1)
  T.eq(healed, 1, "one with incoming heals and a shield")
  T.ok(typed.Magic and typed.Curse and typed.Poison and typed.Disease and typed.none, "every dispel type, and one without")
end)

KeystoneSpec("Unit frames: the notes' words", function(T, ns)
  local M = ns.UnitModel
  T.eq(M.OwnersText({}), nil, "nobody has their own: no note")
  T.eq(M.OwnersText({ "Target" }), "Target has its own")
  T.eq(M.OwnersText({ "Target", "Party" }), "Target and Party have their own")
  T.eq(M.OwnersText({ "Player", "Target", "Party" }), "Player, Target and Party have their own")
  for _, scope in ipairs(M.SCOPES) do T.ok(type(M.SCOPE_TITLE[scope]) == "string", scope .. " has a name") end
end)

-- The plugin's options and routes, read from its files as the game loads them, on the offline host (as
-- tests/specs/Routes.lua loads every plugin): the settings rules over every option (DESIGN-LANGUAGE §9), the
-- vocabulary it shares with the raid frames, the notes, the editor's parts by declaration, and a burst of setting
-- changes done once on the next frame (A10).
KeystoneSpec("Unit frames: the options follow the settings rules, and changes run once a frame", function(T)
  local root = debug.getinfo(1, "S").source:match("^@(.-)Keystone[/\\]tests[/\\]specs[/\\][^/\\]+%.lua$") or ""
  local Host = assert(loadfile(root .. "Keystone/tests/host.lua"))(root)
  local h = Host.New()
  local sponge
  local mt = {}
  mt.__index = function() return sponge end
  mt.__call = function() return sponge end
  sponge = setmetatable({}, mt)
  local env = setmetatable({}, { __index = function(_, k)
    local v = h.env[k]
    if v ~= nil then return v end
    return sponge
  end })
  env._G = env
  env.CreateFrame = function() return sponge end
  env.LibStub = function() return h.K end
  local ns = {}
  for _, f in ipairs(Host.Toc("Keystone_UnitFrames").files) do
    local chunk = assert(loadfile(root .. f))
    setfenv(chunk, env)
    chunk("Keystone_UnitFrames", ns)
  end
  local P, M = ns.Plugin, ns.Model
  T.ok(P and type(P.routes) == "table" and type(P.commands) == "table", "the plugin, its routes and commands")
  T.ok(type(P.commands.edit) == "function", "/ks frames edit opens the frame editor")

  local byKey, order, sections, section, inVisibility = {}, {}, {}, nil, {}
  local function walk(list)
    for _, o in ipairs(list) do
      if o.type == "header" and not o.key then
        section = o.label
        sections[#sections + 1] = o.label
      elseif o.type == "group" then
        walk(o.children)
      elseif o.key then
        byKey[o.key] = o
        if not o.copy then order[#order + 1] = o.key end
        o.section = section
        if section == "Visibility" and not o.copy then inVisibility[#inVisibility + 1] = o.key end
        local hint = o.hint
        if type(hint) == "string" then
          T.ok(not hint:find("%. "), o.key .. ": no sentence inside a hint (" .. hint .. ")")
          T.ok(not hint:find("%.$"), o.key .. ": no period at a hint's end")
          T.ok(#hint <= 120, o.key .. ": a short hint (" .. #hint .. ")")
        end
        -- (the text blocks' percent Size rows are the host's labels, drawn without their "(%)")
        if not o.percent then T.ok(not tostring(o.label):find("%(%%%)"), o.key .. ": no (%) in a label") end
        if type(o.values) == "table" then
          for i, v in ipairs(o.values) do
            if v.value == "off" then T.eq(i, #o.values, o.key .. ": Off is the last choice") end
          end
        end
        T.eq(o.tab, nil, o.key .. ": no tab field (the frame settings panel is gone)")
        if type(o.requires) == "table" and o.requires.reason then
          T.ok(o.requires.reason:find("^turn on ") ~= nil or o.requires.reason:find("^set ") ~= nil, o.key .. ": " .. o.requires.reason)
        end
        if o.refresh ~= nil then T.ok(type(P.routes[o.refresh]) == "function", o.key .. ": route " .. tostring(o.refresh)) end
        if o.own and not o.copy then T.ok(type(o.note) == "function", o.key .. ": a note says which frames have their own") end
      end
    end
  end
  walk(P.options)
  T.eq(table.concat(sections, ","),
    "Look,Content,Frames,Party,Cast bars,Auras,Aura text,Indicators,Highlights,Visibility,Advanced", "the sections")
  T.eq(table.concat(inVisibility, ","),
    "visibility,idleAlpha,rangeFade,rangeAlpha,showTooltip,tooltipCombat,hideBlizzard,reset", "the Visibility rows")
  for _, gone in ipairs({ "customize", "posClass", "posFaction", "posState", "posRole", "posLeader", "posRaid", "posCombo",
      "castPos", "raidIcon", "auraHeadBuffs", "auraHeadDebuffs" }) do
    T.eq(byKey[gone], nil, gone .. " is gone (it resets)")
  end
  -- The vocabulary shared with the raid frames.
  for key, label in pairs({ hoverLight = "Light under the mouse", hoverStrength = "Light strength", hoverColor = "Light color",
      roleIcon = "Role icon", roleIconPlace = "Role icon place", leaderIcon = "Leader and assist",
      leaderIconPlace = "Leader and assist place", raidMarker = "Raid marker", raidMarkerPlace = "Raid marker place",
      incomingHeals = "Incoming heals", absorbs = "Shields", healthColor = "Health color",
      healthCustom = "Custom health color", bgAlpha = "Background opacity", tooltipCombat = "Tooltips in combat",
      rangeAlpha = "Out of range opacity" }) do
    T.eq(byKey[key] and byKey[key].label, label, key)
  end
  T.eq(byKey.healthColor.values[1].text, "Class color", "the class color's word")
  T.eq(byKey.bgAlpha.default, 0.85, "the preset's background opacity")
  T.eq(byKey.rangeAlpha.default, 0.4)
  T.eq(byKey.hoverStrength.max, 1, "the light's strength is a share")
  T.eq(byKey.hoverLight.section, "Highlights")
  local ix = {}
  for i, k in ipairs(order) do ix[k] = i end
  T.eq(ix.healthCustom, ix.healthColor + 1, "the custom color right under its select")
  T.eq(ix.healthTemplate, ix.healthText + 1, "the template right under Health text")
  T.eq(ix.powerText, ix.healthTemplate + 1, "Power text right after the health texts")
  T.eq(ix.valueFont, ix.powerText + 1, "the value text's block after the texts it writes")
  T.eq(byKey.nameFont.section, "Look", "the always-shown names' text in Look")
  -- Bar textures and the bar background: per frame, each in its part, unset by default (the look's).
  for key, want in pairs({ healthTexture = { "Health bar texture", "health", "Look" },
      powerTexture = { "Power bar texture", "power", "Look" }, castTexture = { "Cast bar texture", "cast", "Cast bars" } }) do
    local o = byKey[key]
    T.eq(o and { o.label, o.type, o.kind, o.default == nil, o.own, o.part, o.section },
      { want[1], "texture", "statusbar", true, true, want[2], want[3] }, key)
    local copy = byKey["target." .. key]
    T.eq(copy and { copy.type, copy.kind, copy.copy }, { "texture", "statusbar", true }, key .. ": the target's own copy")
  end
  T.eq(type(byKey.castTexture.disabled), "function", "Cast bar texture is muted while no cast bar is on")
  T.eq(M.PartProblems({ P.options, M.SIZE_OPTS }), {}, "every part field, own option and after field is right")
  T.eq({ byKey.barTrack.label, byKey.barTrack.default, byKey.barTrack.part, byKey.barTrack.own, #byKey.barTrack.values },
    { "Bar background", "dark", { "health", "power" }, true, 2 })
  T.eq({ byKey.barTrack.values[1].text, byKey.barTrack.values[2].text }, { "Dark", "Bar texture, dimmed" })
  T.eq({ byKey.barTrackAlpha.label, byKey.barTrackAlpha.default, byKey.barTrackAlpha.part, byKey.barTrackAlpha.own },
    { "Bar background opacity", 0.25, { "health", "power" }, true })
  T.eq(byKey.barTrackAlpha.requires,
    { key = "barTrack", is = "dimmed", reason = "set Bar background to Bar texture, dimmed first" })
  T.eq(byKey["party.barTrackAlpha"].requires.key, "party.barTrack", "a frame's copy follows the frame's own background")
  local ixT = {}
  for i, k in ipairs(order) do ixT[k] = i end
  T.eq(ixT.healthTexture, ixT.lowHealthColor + 1, "the health bar's texture after its colors")
  T.eq(ixT.powerTexture, ixT.lowPowerColor + 1, "the power bar's texture after its colors")
  T.eq({ ixT.barTrack, ixT.barTrackAlpha }, { ixT.powerTexture + 1, ixT.powerTexture + 2 }, "the background after both")
  local partKeys = {}
  for _, part in ipairs(M.EditorParts({ P.options, M.SIZE_OPTS }, M.BY_ID.target, "target")) do
    for _, k in ipairs(part.keys) do partKeys[k] = part.key end
  end
  local inParts = {}
  for _, part in ipairs(M.EditorParts({ P.options, M.SIZE_OPTS }, M.BY_ID.target, "target")) do
    for _, k in ipairs(part.keys) do inParts[k] = (inParts[k] and inParts[k] .. "," or "") .. part.key end
  end
  T.eq({ inParts.healthTexture, inParts.barTrack, inParts.barTrackAlpha, inParts.powerTexture, inParts.castTexture },
    { "health", "health,power", "health,power", "power", "cast" }, "the editor's parts list them")
  T.eq({ inParts.valueFont, inParts.valueSize }, { "health,power", "health,power" }, "the value text with both bars")
  -- Each frame's parts: only what the frame has; the frame's switch leads its Frame part; sizes sit by what they
  -- size; a part's headers only over rows.
  local function partsOf(scope)
    local out = {}
    for _, part in ipairs(M.EditorParts({ P.options, M.SIZE_OPTS }, M.BY_ID[scope] or M.PARTY_BY_ID.party1, scope)) do
      out[part.key] = part.keys
    end
    return out
  end
  for _, scope in ipairs({ "party", "pet", "targettarget", "focustarget" }) do
    local p = partsOf(scope)
    T.eq(p.cast, nil, scope .. ": no cast bar part")
    T.eq(p.buffs, nil, scope .. ": no buffs part")
  end
  T.eq(partsOf("pet").debuffs, nil, "a small frame has no aura rows")
  T.ok(partsOf("party").debuffs ~= nil, "the party's debuffs")
  for scope, switch in pairs({ target = "showTarget", pet = "showPet", party = "showParty" }) do
    T.eq(partsOf(scope).frame[1], switch, scope .. ": the frame's switch first")
  end
  local function after(keys, a, b)
    for i, k in ipairs(keys or {}) do if k == a then return keys[i + 1] == b end end
    return false
  end
  local tp = partsOf("target")
  T.ok(after(tp.health, "valueFont", "valueSize") and after(tp.power, "valueFont", "valueSize")
    and after(tp.name, "nameFont", "nameSize") and after(tp.cast, "castPlace", "castH") and after(tp.frame, "look", "width"),
    "each size by what it sizes")
  for key, keys in pairs(tp) do
    for i, k in ipairs(keys) do
      if byKey[k] and byKey[k].type == "header" then
        T.ok(keys[i + 1] and not (byKey[keys[i + 1]] and byKey[keys[i + 1]].type == "header"), key .. ": " .. k .. " heads a row")
      end
    end
  end
  -- The editor's Buffs part, by declaration: the kind's own, then the texts under their header, then Advanced.
  local keys
  for _, part in ipairs(M.EditorParts({ P.options, M.SIZE_OPTS }, M.BY_ID.target, "target")) do
    if part.key == "buffs" then keys = part.keys end
  end
  local at = {}
  for i, k in ipairs(keys or {}) do at[k] = i end
  T.ok(at.auraBuffs and at.auraHeadText and at.auraHeadMore and at.auraBuffs < at.auraHeadText
    and at.auraHeadText < at.auraTimeShown and at.auraStackPlace < at.auraHeadMore and at.auraHeadMore < at.auraBigMine,
    "the Buffs part reads in order: " .. table.concat(keys or {}, ","))

  -- A burst of changes: marked, then done once on the next frame.
  local timers, calls = {}, {}
  P.ctx = { active = true, After = function(_, _, fn) timers[#timers + 1] = fn return {} end,
    Secure = function(_, fn) fn() end, Get = function() return nil end, GetStored = function() return nil end }
  P.buttons, P.casts, P.auras, P.partyAuras = {}, {}, {}, {}
  for _, name in ipairs({ "ApplyFrames", "UpdateAll", "ApplyVisibility", "RefreshRange", "ClearColorCaches", "LayoutsChanged" }) do
    P[name] = function() calls[name] = (calls[name] or 0) + 1 end
  end
  local restyled = {}
  P.Restyle = function(_, scope, kind) restyled[#restyled + 1] = scope or (kind and "kind:" .. kind) or "all" end
  for _ = 1, 20 do
    P:OnSettingChanged(P.ctx, "target.healthColor")
    P:OnSettingChanged(P.ctx, "all-big.width")
    P.routes.visibility(P, P.ctx, "idleAlpha")
  end
  P.routes.frames(P, P.ctx, "showTarget")
  T.eq(#timers, 1, "one pass on the next frame")
  timers[1]()
  T.eq(calls.ApplyFrames, 1, "the frames once")
  T.eq(calls.ApplyVisibility, 1, "the visibility once")
  table.sort(restyled)
  T.eq(table.concat(restyled, ","), "kind:big,target", "each frame or kind restyled once")
  P.routes.layouts(P, P.ctx, "layouts")
  P.routes.frames(P, P.ctx, "showTarget")
  timers[2]()
  T.eq(calls.LayoutsChanged, 1, "the layouts do the rest themselves")
  T.eq(calls.ApplyFrames, 1, "nothing twice")
  P.ctx = nil
end)

KeystoneSpec("Unit frames: bar textures, pure", function(T, ns)
  local M = ns.UnitModel
  local function resolve(v) return v == "Keystone Soft" and "soft" or nil end
  T.eq(M.BarTexture(nil, false, resolve, "theme"), "theme", "unset: the theme's")
  T.eq(M.BarTexture(nil, true, resolve, "theme"), M.BLIZZARD_BAR_TEXTURE, "unset where the look draws Blizzard's bars")
  T.eq(M.BarTexture("Keystone Soft", true, resolve, "theme"), "soft", "a pick wins in every look")
  T.eq(M.BarTexture("Gone", false, resolve, "theme"), "theme", "a pick the client lacks: the look's")
  T.eq(M.BarTexture("Gone", true, resolve, "theme"), M.BLIZZARD_BAR_TEXTURE)
  T.eq(M.BarTexture("", false, resolve, "theme"), "theme", "an empty value is unset")
  T.eq(M.BarTexture("Keystone Soft", false, nil, "theme"), "theme", "nothing to resolve with: the look's")
  T.eq(M.TrackDim("dark", 0.3), nil, "Dark: the look's own track")
  T.eq(M.TrackDim(nil, 0.3), nil)
  T.eq(M.TrackDim("dimmed", 0.3), 0.3)
  T.eq(M.TrackDim("dimmed", nil), 0.25, "no opacity: the default")
  T.eq(M.TrackDim("dimmed", 4), 1, "kept to 0..1")
  T.eq(M.BAR_TRACKS[1].value, "dark", "Dark first, the default")
end)

-- P:Paint, the bars' colors and the cast bar's fill on recording stand-ins (the plugin's files loaded as the game
-- loads them): which texture each bar gets, the dimmed track's texture and tint, and the way back to Dark.
KeystoneSpec("Unit frames: the paint picks each bar's texture", function(T)
  local root = debug.getinfo(1, "S").source:match("^@(.-)Keystone[/\\]tests[/\\]specs[/\\][^/\\]+%.lua$") or ""
  local Host = assert(loadfile(root .. "Keystone/tests/host.lua"))(root)
  local h = Host.New()
  local sponge
  local mt = {}
  mt.__index = function() return sponge end
  mt.__call = function() return sponge end
  sponge = setmetatable({}, mt)
  local env = setmetatable({}, { __index = function(_, k)
    local v = h.env[k]
    if v ~= nil then return v end
    return sponge
  end })
  env._G = env
  env.CreateFrame = function() return sponge end
  env.LibStub = function() return h.K end
  local ns = {}
  for _, f in ipairs(Host.Toc("Keystone_UnitFrames").files) do
    local chunk = assert(loadfile(root .. f))
    setfenv(chunk, env)
    chunk("Keystone_UnitFrames", ns)
  end
  local P, M = ns.Plugin, ns.Model
  local byKey = {}
  local function walk(list)
    for _, o in ipairs(list) do
      if o.type == "group" then walk(o.children) elseif o.key then byKey[o.key] = o end
    end
  end
  walk(P.options)

  -- A stand-in that keeps the arguments of each method's last call (last.SetStatusBarTexture = { ... }).
  local function rec()
    local o = { last = {} }
    return setmetatable(o, { __index = function(_, k)
      if type(k) ~= "string" or not k:match("^%u") then return nil end -- a field, not a method
      return function(self, ...) self.last[k] = { ... } end
    end })
  end
  local function bar()
    local b = rec()
    b.track = rec()
    return b
  end
  local b = { def = M.BY_ID.player, trail = bar(), health = bar(), power = bar(), absorb = rec(),
    heals = { mine = rec(), others = rec() } }
  for _, k in ipairs({ "name", "level", "hp", "pct", "pp", "ppct", "tag" }) do b[k] = rec() end
  local values, pieces = {}, nil
  local restyled = 0
  local Theme = { Texture = function() return "themeTex" end, C = function() return 0.1, 0.2, 0.3 end,
    ApplyText = function() end, HudHex = function() return "FFFFFF" end,
    Restyle = function() restyled = restyled + 1 end }
  local media = { TexturePath = function(_, v, kind)
    T.eq(kind, "statusbar", "a bar texture's kind")
    return v == "Keystone Soft" and "soft" or nil
  end }
  P.ctx = { active = true, Theme = function() return Theme end, Media = function() return media end,
    Secure = function() end, UI = function() return sponge end }
  P.Opt = function(_, _, key)
    local v = values[key]
    if v == nil and byKey[key] then v = byKey[key].default end
    if v == nil then v = M.STYLE.big[key] end -- a size: the big frames' default
    return v
  end
  P.Get = function(_, key) return P:Opt(nil, key) end
  P.Pieces = function() return pieces end
  P.FrameText = function() return {}, false end
  P.PaintTiles = function() end
  local healthBars = { b.trail, b.health, b.heals.mine, b.heals.others, b.absorb }
  local function textures()
    local out = {}
    for i, sb in ipairs(healthBars) do out[i] = sb.last.SetStatusBarTexture[1] end
    return table.concat(out, ","), b.power.last.SetStatusBarTexture[1]
  end

  pieces = M.LookPieces("tiles", { big = true, portrait = true })
  P:Paint(b)
  local hTex, pTex = textures()
  T.eq({ hTex, pTex }, { "themeTex,themeTex,themeTex,themeTex,themeTex", "themeTex" }, "unset: the theme's everywhere")
  local tr = M.TRACKS.tiles
  T.eq(b.trail.track.last.SetColorTexture, { tr[1], tr[2], tr[3], tr[4] }, "Dark: the look's track")
  T.eq(b.power.track.last.SetColorTexture, { tr[1], tr[2], tr[3], tr[4] })
  T.eq(b.trail.track.dim, nil)

  values.healthTexture, values.powerTexture = "Keystone Soft", "Gone"
  P:Paint(b)
  hTex, pTex = textures()
  T.eq({ hTex, pTex }, { "soft,soft,soft,soft,soft", "themeTex" },
    "Health bar texture on the trail, heals and shields too; a power pick the client lacks: the theme's")

  pieces = M.LookPieces("blizzard", { big = true, portrait = true, unitArt = true, barArt = true })
  values.healthTexture, values.powerTexture = nil, nil
  P:Paint(b)
  hTex, pTex = textures()
  T.eq(pTex, M.BLIZZARD_BAR_TEXTURE, "Blizzard, unset: the game's bar texture")
  T.eq(b.health.last.SetStatusBarTexture[1], M.BLIZZARD_BAR_TEXTURE)
  values.powerTexture = "Keystone Soft"
  P:Paint(b)
  hTex, pTex = textures()
  T.eq({ b.health.last.SetStatusBarTexture[1], pTex }, { M.BLIZZARD_BAR_TEXTURE, "soft" }, "Blizzard with a pick: the pick")

  -- Bar background: Bar texture, dimmed: each track draws its bar's texture, tinted with the bar's color.
  values.barTrack, values.barTrackAlpha, values.healthTexture = "dimmed", 0.3, "Keystone Soft"
  P:Paint(b)
  T.eq(b.trail.track.last.SetTexture, { "soft" }, "the health track: the health bar's texture")
  T.eq(b.power.track.last.SetTexture, { "soft" }, "the power track: the power bar's texture")
  T.eq(b.trail.track.dim, 0.3)
  b.hBase, b.hPoints, b.hTapped = { 1, 0, 0 }, nil, nil
  P:PaintHealth(b, 50, 100)
  T.eq(b.trail.track.last.SetVertexColor, { 1, 0, 0, 0.3 }, "tinted with the health color")
  T.eq(b.health.last.SetStatusBarColor, { 1, 0, 0 })
  values.powerColor, values.powerCustom = "custom", "0000FF"
  P:PaintPower(b, "player", 0, 50, 100)
  T.eq(b.power.track.last.SetVertexColor, { 0, 0, 1, 0.3 }, "tinted with the power color")

  -- Back to Dark: a solid track again, its tint taken off, and the colors no longer reach it.
  values.barTrack = "dark"
  P:Paint(b)
  T.eq(b.trail.track.last.SetVertexColor, { 1, 1, 1, 1 }, "Dark: no tint left on the solid track")
  T.eq(b.trail.track.dim, nil)
  b.hBase = { 0, 1, 0 }
  P:PaintHealth(b, 50, 100)
  T.eq(b.trail.track.last.SetVertexColor, { 1, 1, 1, 1 }, "Dark: the health color stays off the track")

  -- The cast bar's fill (P:CastLook): a pick through the bar kit; unset or missing, the look's set after the kit's
  -- restyle (its own fill in Blizzard's art is flat white).
  local cb = { def = M.BY_ID.player, holder = rec(), bar = rec() }
  values.look, values.castTexture = "tiles", nil
  P:CastLook(cb)
  T.eq(cb.holder.last.SetLook[2], nil, "unset: no pick for the kit")
  T.eq(cb.bar.last.SetStatusBarTexture, { "themeTex" }, "unset: the theme's bar texture")
  values.look = "blizzard"
  P:CastLook(cb)
  T.eq(cb.bar.last.SetStatusBarTexture, { M.BLIZZARD_BAR_TEXTURE }, "unset in Blizzard: the game's, not the kit's white")
  values.castTexture = "Keystone Soft"
  cb.bar.last.SetStatusBarTexture = nil
  P:CastLook(cb)
  T.eq(cb.holder.last.SetLook[2], "Keystone Soft", "a pick: the bar kit draws it, and keeps it on its restyles")
  T.eq(cb.bar.last.SetStatusBarTexture, nil, "and nothing over it")
  values.castTexture = "Gone"
  P:CastLook(cb)
  T.eq(cb.holder.last.SetLook[2], nil, "a pick the client lacks: none")
  T.eq(cb.bar.last.SetStatusBarTexture, { M.BLIZZARD_BAR_TEXTURE })
  T.ok(restyled > 0, "the kit restyled before the fill is set")
  P.ctx = nil
end)

KeystoneSpec("Unit frames: Portrait 3D shows the unit's model, the picture where a model can't go", function(T)
  local root = debug.getinfo(1, "S").source:match("^@(.-)Keystone[/\\]tests[/\\]specs[/\\][^/\\]+%.lua$") or ""
  local Host = assert(loadfile(root .. "Keystone/tests/host.lua"))(root)
  local h = Host.New()
  local sponge
  local mt = {}
  mt.__index = function() return sponge end
  mt.__call = function() return sponge end
  sponge = setmetatable({}, mt)
  local world = { visible = true, guid = "Player-1", made = 0 }
  -- A stand-in that counts each method's calls and keeps the last arguments; a few methods answer.
  local function rec(fields)
    local o = { last = {}, calls = {}, shown = true, parent = nil }
    for k, v in pairs(fields or {}) do o[k] = v end
    return setmetatable(o, { __index = function(_, k)
      if type(k) ~= "string" or not k:match("^%u") then return nil end
      return function(self, ...)
        self.last[k] = { ... }
        self.calls[k] = (self.calls[k] or 0) + 1
        if k == "Show" then self.shown = true elseif k == "Hide" then self.shown = false
        elseif k == "SetParent" then self.parent = ... end
      end
    end })
  end
  local env = setmetatable({}, { __index = function(_, k)
    local v = h.env[k]
    if v ~= nil then return v end
    return sponge
  end })
  env._G = env
  env.CreateFrame = function(kind, _, parent)
    if kind ~= "PlayerModel" then return sponge end
    world.made = world.made + 1
    local m = rec({ parent = parent })
    m.IsShown = function(self) return self.shown end
    m.GetParent = function(self) return self.parent end
    m.shown = false
    return m
  end
  env.LibStub = function() return h.K end
  env.UnitIsVisible = function() return world.visible end
  env.UnitIsConnected = function() return true end
  env.UnitGUID = function() return world.guid end
  env.UnitClass = function() return "Priest", "PRIEST" end
  env.UnitIsPlayer = function() return true end
  local pictured = 0
  env.SetPortraitTexture = function() pictured = pictured + 1 end
  -- A hidden value: this host's own (the plugin reads K's tests when it loads).
  local hidden = {}
  h.K.IsSecret = function(v) return v == hidden end
  h.K.Readable = function(...)
    for i = 1, select("#", ...) do if select(i, ...) == hidden then return false end end
    return true
  end
  local ns = {}
  for _, f in ipairs(Host.Toc("Keystone_UnitFrames").files) do
    local chunk = assert(loadfile(root .. f))
    setfenv(chunk, env)
    chunk("Keystone_UnitFrames", ns)
  end
  local P = ns.Plugin
  local portraitOpt
  for _, o in ipairs(P.options) do if o.key == "portrait" then portraitOpt = o end end
  local offered = {}
  for _, v in ipairs(portraitOpt.values) do offered[#offered + 1] = v.value end
  T.eq(offered, { "2d", "3d", "class", "off" }, "3D is a Portrait choice")
  T.eq(portraitOpt.default, "2d", "the picture stays the default")

  local mode = "3d"
  P.Opt = function(_, _, key) if key == "portrait" then return mode end end
  local frame = { GetFrameLevel = function() return 5 end }
  local tex = rec({ parent = frame })
  tex.IsShown = function(self) return self.shown end
  tex.GetParent = function(self) return self.parent end
  local b = rec({ def = { id = "target" }, portrait = tex })

  P:DrawPortrait(b, "target")
  local m = b.model
  T.ok(m and m.shown, "a model, shown")
  T.eq(m.last.SetUnit, { "target" }, "of the unit")
  T.eq(m.last.SetAllPoints, { tex }, "over the portrait's square")
  T.ok(m.parent == frame, "with the portrait's parent")
  T.eq(m.last.SetFrameLevel, { 6 }, "one level up")
  T.eq(tex.last.SetAlpha, { 0 }, "the picture under it is clear")
  T.eq(pictured, 0, "no picture drawn")

  P:DrawPortrait(b, "target")
  T.eq(m.calls.SetUnit, 1, "a refresh of the same unit leaves the model (and its animation) alone")
  P:DrawPortrait(b, "target", true)
  T.eq(m.calls.SetUnit, 2, "the game's model change loads it again")
  world.guid = "Creature-2"
  P:DrawPortrait(b, "target")
  T.eq(m.calls.SetUnit, 3, "another unit loads it again")

  -- A hidden answer (in combat) still tries the model; a readable no draws the picture.
  world.visible = hidden
  P:DrawPortrait(b, "target")
  T.ok(m.shown, "shown when whether it's in view is hidden")
  world.visible = false
  P:DrawPortrait(b, "target")
  T.ok(not m.shown, "out of view: no model")
  T.eq(tex.last.SetAlpha, { 1 }, "the picture shows")
  T.eq(pictured, 1, "the picture is drawn")

  -- The Blizzard look's round portrait keeps the picture.
  world.visible = true
  b.ringOn = true
  P:DrawPortrait(b, "target")
  T.ok(not m.shown, "no model in the round portrait")
  b.ringOn = nil
  mode = "2d"
  P:DrawPortrait(b, "target")
  T.ok(not m.shown, "Portrait (2D): no model")
  T.eq(world.made, 1, "one model per frame, made once")
end)

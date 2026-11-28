-- XP bar statistics (Keystone_XPBar/Stats.lua). Offline-only: the plugin loads on demand in-game.
KeystoneSpec("XP stats: the active clock stops when idle", function(T, ns)
  local S = ns.XPStats
  local s, c = S.NewSession(0), S.NewClock(1000)
  S.Tick(s, c, 1060, true)
  T.eq(s.active, 60, "busy: a minute counts")
  S.Tick(s, c, 1200, false)
  T.eq(s.active, 200, "quiet for a while still counts (until IDLE_AFTER)")
  S.Tick(s, c, 2000, false)
  T.eq(s.active, 240, "stops IDLE_AFTER seconds after the last activity (1060 + 180)")
  S.Tick(s, c, 2100, true)
  T.eq(s.active, 240, "the gap while idle never counts")
  S.Tick(s, c, 2130, true)
  T.eq(s.active, 270)
end)

KeystoneSpec("XP stats: gains, level-ups and the rate window", function(T, ns)
  local S = ns.XPStats
  T.eq(S.Gain(nil, { xp = 5, max = 100, level = 2 }), 0, "first reading")
  T.eq(S.Gain({ xp = 90, max = 100, level = 2 }, { xp = 30, max = 120, level = 3 }), 40, "rest of the old level plus the new")
  local s = S.NewSession(0)
  T.eq(S.Rate(s, 600), nil, "no data")
  s.active = 30
  S.Record(s, 300)
  T.eq(S.Rate(s, 600), nil, "under a minute of active time")
  s.active = 120
  S.Record(s, 300)
  T.eq(S.Rate(s, 600), 600 / 120, "window longer than the session: per active second so far")
  s.active = 1000
  S.Record(s, 100)
  T.eq(S.Rate(s, 600), 100 / 600, "only gains inside the window")
  T.eq(S.Rate(s, 0), 700 / 1000, "whole session")
  T.eq(S.TimeToLevel(s, 0, 300, 1000), 700 / (700 / 1000))
end)

KeystoneSpec("XP stats: kills without quests and rested bonus", function(T, ns)
  local S = ns.XPStats
  T.eq(S.KillXP(100, 0, 0, 10000), 100, "plain kill")
  T.eq(S.KillXP(200, 0, 5000, 10000), 100, "rested: double XP, base is half")
  T.eq(S.KillXP(150, 0, 50, 10000), 100, "pool ran out during the kill: gain minus what was left")
  T.eq(S.KillXP(1100, 1000, 0, 10000), 100, "quest turn-in taken out")
  T.eq(S.KillXP(1000, 1000, 0, 10000), nil, "only the quest")
  T.eq(S.KillXP(3000, 0, 0, 10000), nil, "too big for a kill (discovery, reward)")
  local s = S.NewSession(0)
  for i = 1, 12 do S.AddKill(s, i) end
  T.eq(#s.kills, S.KILL_SAMPLES, "keeps the latest samples")
  T.eq(s.kills[1], 3)
end)

KeystoneSpec("XP stats: kills to level use the rested pool first", function(T, ns)
  local S = ns.XPStats
  local s = S.NewSession(0)
  T.eq(S.KillsToLevel(s, 0, 1000, 0), nil, "no kills yet")
  S.AddKill(s, 100)
  T.eq(S.KillsToLevel(s, 0, 1000, 0), 10)
  T.eq(S.KillsToLevel(s, 0, 1000, 1000), 5, "enough rested XP: every kill doubled")
  T.eq(S.KillsToLevel(s, 0, 1000, 200), 8, "200 rested: 2 doubled kills, then 6 plain")
end)

KeystoneSpec("XP stats: a level-up seen before UnitLevel catches up counts once", function(T, ns)
  local S = ns.XPStats
  local old = { xp = 900, max = 1000, level = 10 }
  local early = { xp = 50, max = 1000, level = 10 }
  T.eq(S.Gain(old, early), 150, "XP fell at the same level: rest of the old level plus the new")
  local more = { xp = 80, max = 1000, level = 10 }
  T.eq(S.Gain(early, more), 30, "a gain before the level catches up")
  local caught = { xp = 80, max = 1100, level = 11 }
  T.eq(S.Gain(more, caught), 0, "the new level alone adds nothing")
  T.eq(S.Gain(caught, { xp = 100, max = 1100, level = 11 }), 20, "after that, plain gains")
  T.eq(S.Gain(caught, { xp = 50, max = 1200, level = 12 }), 1070, "the next level-up counts in full")
end)

KeystoneSpec("XP stats: a level-up counted early is drawn at the new level", function(T, ns)
  local S = ns.XPStats
  local old = { xp = 900, max = 1000, level = 10 }
  local early = { xp = 50, max = 1000, level = 10 }
  S.Gain(old, early)
  T.eq(S.ShownLevel(old), 10)
  T.eq(S.ShownLevel(early), 11, "XP fell at the same level: the bar levels up now, no glide back")
  local caught = { xp = 50, max = 1100, level = 11 }
  S.Gain(early, caught)
  T.eq(S.ShownLevel(caught), 11, "the reading with the new level changes nothing")
end)

KeystoneSpec("XP stats: where the gain badge sits along the bar", function(T, ns)
  local S = ns.XPStats
  -- A 400 wide bar, a 60 wide badge.
  T.eq(S.BadgeX("fill", 0.5, 400, 60), 170, "centred on the fill's edge")
  T.eq(S.BadgeX("fill", 0.02, 400, 60), 0, "near the start: flush with it, not past it")
  T.eq(S.BadgeX("fill", 0.99, 400, 60), 340, "near the end: flush with it")
  T.eq(S.BadgeX("fill", 1.4, 400, 60), 340, "a fill past the end counts as the end")
  T.eq(S.BadgeX("start", 0.5, 400, 60), 0)
  T.eq(S.BadgeX("middle", 0.9, 400, 60), 170)
  T.eq(S.BadgeX("end", 0.1, 400, 60), 340)
  T.eq(S.BadgeX("start", 0, 40, 60), 0, "a bar narrower than the badge: from its start")
  T.eq(S.BadgeX("end", 0, 40, 60, 1000, 1024), -36, "and kept on the screen at its right edge")
  T.eq(S.BadgeX("start", 0, 40, 60, -10, 1024), 10, "and at its left edge")
  T.eq(S.BadgeX("fill", 0.5, 400, 60, 300, 1024), 170, "a bar well inside the screen isn't moved")
  T.eq(S.BadgeBelow(500, 32), false, "room above: above the bar")
  T.eq(S.BadgeBelow(10, 32), true, "a bar at the top of the screen: below it")
  T.eq(S.BadgeBelow(nil, 32), false, "unknown room: the usual place")
end)

KeystoneSpec("XP stats: Undo of a reset puts the old session back with what came since", function(T, ns)
  local S = ns.XPStats
  local old = S.NewSession(0)
  old.active = 600
  S.Record(old, 300)
  S.AddKill(old, 50)
  local new = S.NewSession(0)
  new.active = 120
  S.Record(new, 80)
  S.AddKill(new, 40)
  local merged = S.Merge(old, new)
  T.ok(merged == old, "the old session, changed")
  T.eq({ merged.active, merged.gained }, { 720, 380 }, "active time and gains add up")
  T.eq(merged.gains[2], { t = 720, xp = 80 }, "the new gains follow the old ones on the active clock")
  T.eq(merged.kills, { 50, 40 }, "the new kills are the latest")
  T.eq(S.Rate(merged, 60), 80 / 60, "the rate window sees them where they were made")
  T.ok(S.Valid(merged))
  local long = S.NewSession(0)
  long.active = 100
  S.Record(long, 10)
  local later = S.NewSession(0)
  later.active = S.HISTORY + 50
  S.Merge(long, later)
  T.eq(#long.gains, 0, "gains older than the history go, as Record trims them")
end)

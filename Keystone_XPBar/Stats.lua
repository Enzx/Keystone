-- Keystone XP bar: session statistics. Pure functions over a session table and an explicit clock, so the
-- offline specs can drive them (Keystone/tests/specs/XPStats.lua). Behaviour modelled on XPForever's
-- statistics (MIT, by Palanim), rebuilt for Keystone:
--
-- * XP/h runs on an "active clock" that only advances while the player is doing something (moving,
--   fighting, gaining XP). After IDLE_AFTER seconds without activity it stops, so AFK time and long
--   breaks in town don't lower the rate.
-- * Kills are recognised by subtracting quest turn-ins from XP gains; the rested bonus is taken out, so
--   "kills to level" stays right when the rested pool runs out.
local _, X = ...
local Stats = {}
X.Stats = Stats

Stats.IDLE_AFTER = 180       -- seconds without activity until the active clock stops
Stats.MIN_RATE_SECONDS = 60  -- no XP/h before this much active time
Stats.HISTORY = 3600         -- seconds of gains kept for the rate window
Stats.KILL_SAMPLES = 10      -- kills averaged for "kills to level"
Stats.MAX_KILL_SHARE = 0.25  -- a single gain above this share of a level is not a kill (discovery, rewards)

function Stats.NewSession(now)
  return { start = now, gained = 0, active = 0, gains = {}, kills = {} }
end

function Stats.Valid(session)
  return type(session) == "table" and type(session.active) == "number" and type(session.gains) == "table"
    and type(session.kills) == "table"
end

-- clock = { last = time of the last tick, lastActivity = time of the last activity }.
function Stats.NewClock(now) return { last = now, lastActivity = now } end

-- Advances the session's active time to `now`, unless the player has been idle. busy: moving or in combat.
-- An interval counts up to IDLE_AFTER seconds past the activity before it; activity starting now only
-- counts from now on, so the gap before it (AFK) never does.
function Stats.Tick(session, clock, now, busy)
  local idleSince = clock.lastActivity + Stats.IDLE_AFTER
  if clock.last < idleSince then
    session.active = session.active + math.max(0, math.min(now, idleSince) - clock.last)
  end
  clock.last = now
  if busy then clock.lastActivity = now end
end

-- XP gained between two readings { xp, max, level }; a level-up counts the rest of the old level.
-- At a level-up PLAYER_XP_UPDATE can arrive while UnitLevel still gives the old level: XP falls at the same
-- level. That is the level-up, counted then; the reading is marked `rolled` (carried on until the level
-- catches up), so the reading with the new level doesn't count the level a second time.
function Stats.Gain(before, after)
  if not before then return 0 end
  if after.level > before.level then
    if before.rolled then return after.xp - before.xp end
    return (before.max - before.xp) + after.xp
  end
  if after.xp < before.xp then
    after.rolled = true
    return (before.max - before.xp) + after.xp
  end
  after.rolled = before.rolled
  return after.xp - before.xp
end

-- The level the bar draws a reading at. A level-up counted early (the reading is `rolled`) is drawn at the new
-- level already: the bar plays its level-up then, instead of gliding back to the new level's value at the old
-- level first. The reading with the new level then changes nothing.
function Stats.ShownLevel(reading)
  return reading.rolled and reading.level + 1 or reading.level
end

-- Where along the bar the XP gain badge sits: its left edge, from the bar's left end. at: "fill" (the edge of the
-- fill, `fill` being 0..1), "start", "middle" or "end". The badge is centred on that point, kept over the bar
-- (flush with an end near it), then kept on the screen. All in the badge's units: barLeft is the bar's left edge
-- from the screen's, screenWidth the screen's width (both optional).
function Stats.BadgeX(at, fill, barWidth, badgeWidth, barLeft, screenWidth)
  local x
  if at == "start" then x = 0
  elseif at == "middle" then x = barWidth / 2
  elseif at == "end" then x = barWidth
  else x = math.max(0, math.min(fill or 0, 1)) * barWidth end
  local left = math.max(0, math.min(x - badgeWidth / 2, barWidth - badgeWidth))
  if barLeft and screenWidth then
    left = math.max(-barLeft, math.min(left, screenWidth - barLeft - badgeWidth))
  end
  return left
end

-- Whether the badge goes under the bar: when the room above it, up to the top of the screen, can't hold what the
-- badge needs (its height, the gap and how far it drifts). A bar at the top edge (the status bar there) has none.
function Stats.BadgeBelow(roomAbove, need)
  return roomAbove ~= nil and roomAbove < need
end

-- Stores a gain at the current active time and forgets gains older than the history.
function Stats.Record(session, amount)
  session.gained = session.gained + amount
  local now = session.active
  session.gains[#session.gains + 1] = { t = now, xp = amount }
  while session.gains[1] and session.gains[1].t < now - Stats.HISTORY do table.remove(session.gains, 1) end
end

-- A reset session put back (Undo): what the new one counted since follows the old one's, on its active clock (gains
-- and active time after the old ones, its kills as the latest), so nothing gained in between is lost. The history
-- is trimmed as Record trims it. Returns old, changed.
function Stats.Merge(old, new)
  local shift = old.active
  old.gained = old.gained + new.gained
  for _, g in ipairs(new.gains) do old.gains[#old.gains + 1] = { t = g.t + shift, xp = g.xp } end
  old.active = old.active + new.active
  for _, k in ipairs(new.kills) do Stats.AddKill(old, k) end
  while old.gains[1] and old.gains[1].t < old.active - Stats.HISTORY do table.remove(old.gains, 1) end
  return old
end

-- The part of a gain that came from a kill, without the rested bonus, or nil. While rested XP lasts a kill
-- gives double XP, the bonus taken from the pool: the base is half the gain, or the gain minus what was
-- left in the pool if it ran out during the kill.
function Stats.KillXP(gain, questPart, restedBefore, levelMax)
  local fromKill = gain - (questPart or 0)
  local base = math.max(fromKill / 2, fromKill - (restedBefore or 0))
  if base > 0 and base < levelMax * Stats.MAX_KILL_SHARE then return base end
  return nil
end

function Stats.AddKill(session, xp)
  session.kills[#session.kills + 1] = xp
  while #session.kills > Stats.KILL_SAMPLES do table.remove(session.kills, 1) end
end

-- XP per active second over the last `window` seconds (0 = the whole session), or nil without enough data.
function Stats.Rate(session, window)
  local active = session.active
  if active < Stats.MIN_RATE_SECONDS then return nil end
  if not window or window == 0 then
    return session.gained > 0 and session.gained / active or nil
  end
  local sum = 0
  for _, g in ipairs(session.gains) do
    if g.t >= active - window then sum = sum + g.xp end
  end
  if sum <= 0 then return nil end
  return sum / math.min(window, active)
end

function Stats.TimeToLevel(session, window, xp, max)
  local rate = Stats.Rate(session, window)
  return rate and (max - xp) / rate or nil
end

-- Kills to level from the average recent kill: double XP while the rested pool lasts, then normal XP.
function Stats.KillsToLevel(session, xp, max, rested)
  local n = #session.kills
  if n == 0 then return nil end
  local sum = 0
  for _, k in ipairs(session.kills) do sum = sum + k end
  local perKill = sum / n
  local needed = max - xp
  rested = rested or 0
  if 2 * rested >= needed then return math.ceil(needed / (2 * perKill)) end
  return math.ceil((needed - rested) / perKill)
end

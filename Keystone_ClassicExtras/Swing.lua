-- Keystone Classic extras: the pure parts of the swing timer (what a swing, a cast, a speed change or a parry
-- does to the timers, and what each bar shows at a given time), so the offline specs can cover them
-- (Keystone/tests/specs/ClassicExtras.lua).
--
-- Each hand ("main", "off", "ranged") has a timer: when its last swing or shot went off and how long until the
-- next. The plugin feeds it what the game tells it: the client's swing event, your own casts (Auto Shot, wand
-- Shoot, the abilities that land on the next swing, Slam), attack speed changes and parries. Every value handed
-- in here is already a plain number: the plugin drops what the game keeps secret before it gets this far.
local _, C = ...
local Swing = {}
C.Swing = Swing

Swing.HANDS = { "main", "off", "ranged" }
-- Two reports of the same swing (the swing event and the cast of the ability that made it) arrive this close.
Swing.SAME = 0.3
-- A next-swing ability that no swing event covered within this long counts as the swing itself.
Swing.SETTLE = 0.4
-- Auto Shot, wand Shoot, and the bow, gun, crossbow and thrown shots of the other classes.
Swing.RANGED_SPELLS = { [75] = true, [5019] = true, [2480] = true, [7918] = true, [7919] = true, [2764] = true, [3018] = true }
-- Base ranks; other ranks are matched by name (the plugin looks the names up in the game's own language).
Swing.NEXT_SWING_SPELLS = { 78, 845, 2973, 6807 } -- Heroic Strike, Cleave, Raptor Strike, Maul
Swing.RESET_SPELLS = { 1464 }                    -- Slam: the swing starts over when it lands
Swing.MELEE_CLASSES = { WARRIOR = true, ROGUE = true, HUNTER = true, PALADIN = true, SHAMAN = true, DRUID = true }

function Swing.New()
  return { main = {}, off = {}, ranged = {}, melee = false, autoRepeat = false }
end

-- A time in seconds from what the game gave: nil unless a plausible positive number. Milliseconds (a value too
-- large for a weapon) are turned into seconds.
function Swing.Seconds(v)
  if type(v) ~= "number" or v ~= v or v <= 0 then return nil end
  if v > 100 then v = v / 1000 end
  if v < 0.1 or v > 20 then return nil end
  return v
end

-- The swing's length: the attack speed when it can be read, otherwise the length the swing event carried.
function Swing.Duration(speed, eventDuration)
  return Swing.Seconds(speed) or Swing.Seconds(eventDuration)
end

-- Which hand a swing event means. kind: the event's swing type (0 main, 1 off, 2 ranged unless the client's
-- enum says otherwise, see map), nil when hidden. Without a readable type only one hand can be meant: the main
-- hand, when you don't dual wield and no Auto Shot or wand is running.
function Swing.Hand(kind, map, dual, autoRepeat)
  if kind ~= nil then return map and map[kind] or nil end
  if not dual and not autoRepeat then return "main" end
  return nil
end

-- What one of your own casts means for the timers: "ranged" (Auto Shot, wand Shoot, other shots), "next" (lands on the next
-- swing), "reset" (Slam) or nil. names: spell name -> "next" / "reset", for the other ranks.
function Swing.Classify(spellId, name, names)
  if spellId and Swing.RANGED_SPELLS[spellId] then return "ranged" end
  for _, id in ipairs(Swing.NEXT_SWING_SPELLS) do if spellId == id then return "next" end end
  for _, id in ipairs(Swing.RESET_SPELLS) do if spellId == id then return "reset" end end
  if name and names then return names[name] end
  return nil
end

-- A swing landed (or a shot went off) at now; the next is due after duration. A second report of the same swing
-- only updates the length. Returns true when it started a new swing.
function Swing.Start(state, hand, now, duration)
  local h = state[hand]
  if not h then return false end
  if h.start and now >= h.start and now - h.start < Swing.SAME then
    if duration then h.duration = duration end
    return false
  end
  h.start = now
  h.duration = duration or h.duration
  if hand == "main" and state.pending and math.abs(now - state.pending.at) < Swing.SETTLE then
    state.pending = nil -- the swing event covered the ability
  end
  return true
end

-- Slam landed: the main hand starts over from now, whatever it was doing.
function Swing.Reset(state, now, duration)
  local h = state.main
  h.start = now
  h.duration = duration or h.duration
  state.pending = nil
end

-- A next-swing ability went off at now. If the swing event already reported this swing, nothing to do; else it
-- waits SETTLE seconds for the swing event, then counts as the swing (Swing.Settle).
function Swing.Next(state, now, duration)
  local h = state.main
  if h.start and math.abs(now - h.start) < Swing.SETTLE then return "covered" end
  state.pending = { at = now, duration = duration }
  return "pending"
end

-- Counts a pending next-swing ability as the swing once no swing event came for it. Returns true when it did.
function Swing.Settle(state, now)
  local p = state.pending
  if not p or now - p.at < Swing.SETTLE then return false end
  state.pending = nil
  local h = state.main
  if h.start and math.abs(p.at - h.start) < Swing.SETTLE then return false end
  h.start = p.at
  h.duration = p.duration or h.duration
  return true
end

-- The attack speed changed (a haste effect came or went): the swing under way keeps the share it has done and
-- runs the rest at the new speed. Returns true when a running swing was rescaled.
function Swing.Rescale(state, hand, duration, now)
  local h = state[hand]
  if not h or not duration then return false end
  if not h.start or not h.duration or now - h.start >= h.duration then
    h.duration = duration
    return false
  end
  local done = (now - h.start) / h.duration
  h.start = now - done * duration
  h.duration = duration
  return true
end

-- You parried: the next main-hand swing comes sooner. 40% of the swing is cut from the time left, but no lower
-- than 20% of the swing; with less than that left nothing changes. Returns "cut", "floor" or nil.
function Swing.Parry(state, now)
  local h = state.main
  if not h.start or not h.duration then return nil end
  local left = h.start + h.duration - now
  if left <= 0 then return nil end
  local cut, floor = 0.4 * h.duration, 0.2 * h.duration
  local newLeft, how
  if left - cut >= floor then newLeft, how = left - cut, "cut"
  elseif left > floor then newLeft, how = floor, "floor"
  else return nil end
  h.start = h.start - (left - newLeft)
  return how
end

-- Whether this hand's auto attack is on: melee for both hands, Auto Shot or wand Shoot for ranged.
function Swing.Active(state, hand)
  if hand == "ranged" then return state.autoRepeat end
  return state.melee
end

-- The bar of one hand at now: the share of the swing done (0..1) and the seconds left, or nil when the bar is
-- off. A finished swing shows a full bar while that auto attack is still on and ready is set; otherwise it
-- hides.
function Swing.Show(state, hand, now, ready)
  local h = state[hand]
  if not h or not h.start or not h.duration then return nil end
  local left = h.start + h.duration - now
  if left > 0 then
    local done = (now - h.start) / h.duration
    if done < 0 then done = 0 end
    return done, left
  end
  if ready and Swing.Active(state, hand) then return 1, 0 end
  return nil
end

-- Whether anything still moves (a swing under way or an ability waiting): the bars need drawing every frame.
function Swing.Busy(state, now)
  if state.pending then return true end
  for _, hand in ipairs(Swing.HANDS) do
    local h = state[hand]
    if h.start and h.duration and h.start + h.duration > now then return true end
  end
  return false
end

-- The time left as shown on the bar: tenths below 10 seconds.
function Swing.TimeText(left)
  if not left or left <= 0 then return "0.0" end
  if left < 10 then return ("%.1f"):format(math.floor(left * 10 + 0.5) / 10) end
  return tostring(math.floor(left + 0.5))
end

-- Which bars get a lane: the hands turned on that the gear allows. opts: { main, off, ranged } (settings),
-- gear: { dual (an off-hand weapon), ranged (a ranged weapon or wand) }, off: hand -> true for bars the game
-- can't feed on this client.
function Swing.Lanes(opts, gear, off)
  local lanes = {}
  off = off or {}
  if opts.main and not off.main then lanes[#lanes + 1] = "main" end
  if opts.off and gear.dual and not off.off then lanes[#lanes + 1] = "off" end
  if opts.ranged and gear.ranged and not off.ranged then lanes[#lanes + 1] = "ranged" end
  return lanes
end

-- Whether two lane lists (from Swing.Lanes) are the same bars in the same order.
function Swing.SameLanes(a, b)
  if not a or not b or #a ~= #b then return false end
  for i = 1, #a do
    if a[i] ~= b[i] then return false end
  end
  return true
end

-- Whether the swing timer runs: "on" for every class; "auto" for melee classes and hunters, and any class with a
-- ranged weapon or wand (for those, only the ranged bar: see Swing.AutoHands). It has no "off": the plugin's switch
-- turns it off.
function Swing.Enabled(mode, class, ranged)
  if mode == "on" then return true end
  return (Swing.MELEE_CLASSES[class or ""] or ranged) and true or false
end

-- Which hands "auto" turns on for this class: all of them for melee classes, the ranged bar for the others.
function Swing.AutoHands(mode, class)
  if mode ~= "auto" or Swing.MELEE_CLASSES[class or ""] then return { main = true, off = true, ranged = true } end
  return { main = false, off = false, ranged = true }
end

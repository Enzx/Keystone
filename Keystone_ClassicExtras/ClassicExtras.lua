-- Keystone plugin: Classic extras. A swing timer for main hand, off hand and ranged, as its own panel in the
-- mover (SwingTimer.lua; the pure state machine is Swing.lua).
--
-- A regen spark (energy ticker, mana 5-second rule) was here until 0.3.0. It needed your power as a plain
-- number, which WoW: Forever hides from addons, so it was removed rather than worked around.
local _, C = ...
local K = LibStub("Keystone-1.0")
local P = K:NewPlugin("classic.extras")
P.title = "Classic Extras"
C.Plugin = P -- SwingTimer.lua adds the swing timer
C.SWING_PANEL = "classic.swing"

-- Everything below the Swing timer select matters only while the timer isn't off.
local TIMER_ON = { key = "swing", isNot = "off", reason = "turn on the swing timer first" }

-- Off when the toggle under key is off (an option's second condition, beside TIMER_ON).
local function needs(key, label)
  return function(ctx) return ctx ~= nil and not ctx:Get(key), "turn on " .. label .. " first" end
end

-- Sections follow the design language: the swing timer, Visibility, Advanced. refresh: what a change redoes
-- (SwingTimer.lua: SwingRefresh).
P.options = {
  K.Options.Header("Swing timer"),
  { key = "swing", type = "select", label = "Swing timer", default = "auto",
    values = { { value = "auto", text = "Automatic" }, { value = "on", text = "On" }, { value = "off", text = "Off" } },
    hint = "automatic: on for warriors, rogues, hunters, paladins, shamans and druids, and the ranged bar for anyone with a wand or ranged weapon",
    refresh = "lanes" },
  { key = "swingMain", type = "toggle", label = "Main hand", default = true, requires = TIMER_ON, refresh = "lanes" },
  { key = "swingOff", type = "toggle", label = "Off hand", default = true, hint = "when you dual wield", requires = TIMER_ON,
    refresh = "lanes" },
  { key = "swingRanged", type = "toggle", label = "Ranged", default = true, hint = "Auto Shot, wand Shoot, bows, guns and thrown",
    requires = TIMER_ON, refresh = "lanes" },
  { key = "mainColor", type = "color", label = "Main hand color", theme = "color.accent", requires = TIMER_ON,
    disabled = needs("swingMain", "Main hand"), refresh = "look" },
  { key = "offColor", type = "color", label = "Off hand color", theme = "color.info", requires = TIMER_ON,
    disabled = needs("swingOff", "Off hand"), refresh = "look" },
  { key = "rangedColor", type = "color", label = "Ranged color", theme = "color.success", requires = TIMER_ON,
    disabled = needs("swingRanged", "Ranged"), refresh = "look" },
  { key = "swingTime", type = "toggle", label = "Time left", default = true, hint = "seconds to the next swing on each bar",
    requires = TIMER_ON, refresh = "options" },
  K.Options.FontSize({ default = 10, hint = "the swing timer's time left", requires = TIMER_ON, disabled = needs("swingTime", "Time left"),
    refresh = "look" }),

  K.Options.Header("Visibility"),
  -- The swing timer's panel; its bars show only while you attack anyway.
  K.Options.Visibility("show", { requires = TIMER_ON, refresh = "visibility" }),
  K.Options.ResetPosition(C.SWING_PANEL, { requires = TIMER_ON }),

  K.Options.Header("Advanced"),
  { key = "swingReady", type = "toggle", label = "Full bar when ready", default = true, requires = TIMER_ON,
    hint = "while auto attack is on and the next swing is ready (out of range, say)", refresh = "options" },
  { key = "parryHaste", type = "toggle", label = "Parry haste", default = true, requires = TIMER_ON,
    disabled = needs("swingMain", "Main hand"), hint = "when you parry, your next main-hand swing comes sooner",
    refresh = "options" },
  { key = "nextSwing", type = "toggle", label = "Next-swing abilities", default = true, requires = TIMER_ON,
    disabled = needs("swingMain", "Main hand"), hint = "Heroic Strike, Cleave, Raptor Strike, Maul count as the swing; Slam starts it over",
    refresh = "options" },
}

-- Lifecycle -------------------------------------------------------------------------------------------------------
function P:OnEnable(ctx)
  self.ctx = ctx
  self:SwingEnable(ctx)
end

function P:OnDisable()
  self:SwingDisable()
end

-- What each option's change redoes, from its refresh field (P.options above).
local REFRESH = K.Options.Collect(P.options, "refresh")

function P:OnSettingChanged(ctx, key)
  local what = REFRESH[key]
  if what then self:SwingRefresh(ctx, what) end
end

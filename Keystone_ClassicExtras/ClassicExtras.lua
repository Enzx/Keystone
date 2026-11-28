-- Keystone plugin: Classic Extras. A swing timer for main hand, off hand and ranged, as its own panel in the
-- mover (SwingTimer.lua; the pure state machine is Swing.lua). The plugin's switch turns it off: it has no Off of its
-- own (owner, 2026-11-27), and it listens to your swings and casts only while it runs for this character.
--
-- A regen spark (energy ticker, mana 5-second rule) was here until 0.3.0. It needed your power as a plain
-- number, which WoW: Forever hides from addons, so it was removed rather than worked around.
local _, C = ...
local K = LibStub("Keystone-1.0")
local P = K:NewPlugin("classic.extras")
P.title = "Classic Extras"
C.Plugin = P -- SwingTimer.lua adds the swing timer
C.SWING_PANEL = "classic.swing"

-- Off when the toggle under key is off (an option's second condition).
local function needs(key, label)
  return function(_, get) return not get(key), "turn on " .. label .. " first" end
end

-- The Look row: the mover opens at the swing timer, which is there only while it runs for this character (the
-- preset adds "not in combat").
local function noPanel() return not P.swingOn, "set Swing timer to On first" end

-- Sections follow the design language (DESIGN-LANGUAGE §9.1): Look, Content, Visibility, Advanced. Each bar's color
-- sits right after the toggle that shows the bar, as its text block does (and as the unit frames' Cost shadow color
-- after Cost of your cast). refresh: the route a change runs (P.routes, SwingTimer.lua).
P.options = {
  K.Options.Header("Look"),
  K.Options.Element(C.SWING_PANEL, { disabled = noPanel }),

  K.Options.Header("Content"),
  { key = "swing", type = "select", label = "Swing timer", default = "auto",
    values = { { value = "auto", text = "Automatic" }, { value = "on", text = "On" } },
    hint = "Automatic: melee classes and hunters, others the ranged bar with a wand or bow; On: every class",
    refresh = "lanes" },
  { key = "swingMain", type = "toggle", label = "Main hand", default = true, refresh = "lanes" },
  { key = "mainColor", type = "color", label = "Main hand color", theme = "color.accent",
    disabled = needs("swingMain", "Main hand"), refresh = "look" },
  { key = "swingOff", type = "toggle", label = "Off hand", default = true, hint = "when you dual wield", refresh = "lanes" },
  { key = "offColor", type = "color", label = "Off hand color", theme = "color.info",
    disabled = needs("swingOff", "Off hand"), refresh = "look" },
  { key = "swingRanged", type = "toggle", label = "Ranged", default = true, hint = "Auto Shot, wand Shoot, bows, guns and thrown",
    refresh = "lanes" },
  { key = "rangedColor", type = "color", label = "Ranged color", theme = "color.success",
    disabled = needs("swingRanged", "Ranged"), refresh = "look" },
  { key = "swingTime", type = "toggle", label = "Time left", default = true, hint = "seconds to the next swing on each bar",
    refresh = "options" },
  -- The time left's text block (timeFont, timeSize, timeStyle, timeColor), right after the toggle that shows it; its
  -- size never more than the bar holds.
  K.Options.Text("time", { label = "Time left text", defaults = { size = 10 }, sizeRange = { min = 8, max = 20 },
    disabled = needs("swingTime", "Time left"), refresh = "look",
    hints = { size = "8 to 20, never more than the bar holds" },
    over = { color = { inherit = function() return P.ctx and P.ctx:Theme():HudHex("value") end,
      inheritLabel = "the theme's value color" } } }),

  K.Options.Header("Visibility"),
  -- The swing timer's panel; its bars show only while you attack anyway.
  K.Options.Visibility("show", { refresh = "visibility" }),
  K.Options.IdleOpacity({ refresh = "visibility" }),
  K.Options.ResetPosition(C.SWING_PANEL),

  K.Options.Header("Advanced"),
  { key = "swingReady", type = "toggle", label = "Full bar when ready", default = true,
    hint = "while auto attack is on and the next swing is ready (out of range, say)", refresh = "options" },
  { key = "parryHaste", type = "toggle", label = "Parry haste", default = true,
    disabled = needs("swingMain", "Main hand"), hint = "when you parry, your next main-hand swing comes sooner",
    refresh = "options" },
  { key = "nextSwing", type = "toggle", label = "Next-swing abilities", default = true,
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

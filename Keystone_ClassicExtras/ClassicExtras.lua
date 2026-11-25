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

-- Sections follow the design language: the swing timer, Visibility, Advanced.
P.options = {
  K.Options.Header("Swing timer"),
  { key = "swing", type = "select", label = "Swing timer", default = "auto",
    values = { { value = "auto", text = "Automatic" }, { value = "on", text = "On" }, { value = "off", text = "Off" } },
    hint = "automatic: on for warriors, rogues, hunters, paladins, shamans and druids, and the ranged bar for anyone with a wand or ranged weapon" },
  { key = "swingMain", type = "toggle", label = "Main hand", default = true },
  { key = "swingOff", type = "toggle", label = "Off hand", default = true, hint = "when you dual wield" },
  { key = "swingRanged", type = "toggle", label = "Ranged", default = true, hint = "Auto Shot, wand Shoot, bows, guns and thrown" },
  { key = "mainColor", type = "color", label = "Main hand color", theme = "color.accent" },
  { key = "offColor", type = "color", label = "Off hand color", theme = "color.info" },
  { key = "rangedColor", type = "color", label = "Ranged color", theme = "color.success" },
  { key = "swingTime", type = "toggle", label = "Time left", default = true, hint = "seconds to the next swing on each bar" },
  K.Options.FontSize({ default = 10, hint = "the swing timer's time left" }),

  K.Options.Header("Visibility"),
  K.Options.Visibility("show"), -- the swing timer's panel; its bars show only while you attack anyway
  K.Options.ResetPosition(C.SWING_PANEL),

  K.Options.Header("Advanced"),
  { key = "swingReady", type = "toggle", label = "Full bar when ready", default = true,
    hint = "while auto attack is on and the next swing is ready (out of range, say)" },
  { key = "parryHaste", type = "toggle", label = "Parry haste", default = true,
    hint = "when you parry, your next main-hand swing comes sooner" },
  { key = "nextSwing", type = "toggle", label = "Next-swing abilities", default = true,
    hint = "Heroic Strike, Cleave, Raptor Strike, Maul count as the swing; Slam starts it over" },
}

-- Lifecycle -------------------------------------------------------------------------------------------------------
function P:OnEnable(ctx)
  self.ctx = ctx
  self:SwingEnable(ctx)
end

function P:OnDisable()
  self:SwingDisable()
end

function P:OnSettingChanged(ctx, key)
  self:SwingSettingChanged(ctx, key)
end

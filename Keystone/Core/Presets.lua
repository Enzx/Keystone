-- Keystone: the settings every element shares, with one key, label, range and hint everywhere
-- (docs/DESIGN-LANGUAGE.md §9). Plugins reach them as K.Options while building their option lists:
--
--   P.options = {
--     K.Options.Header("Look"),
--     K.Options.FontSize(),
--     ...
--     K.Options.Header("Visibility"),
--     K.Options.Visibility("show"),
--     K.Options.IdleOpacity(),
--     K.Options.ResetPosition("status.bar"),
--   }
--
-- Every preset takes an optional table of overrides (label, default, hint, min, max, ...).
local _, ns = ...
local Presets = {}
ns.Presets = Presets

local function with(base, over)
  if over then for k, v in pairs(over) do base[k] = v end end
  return base
end

-- The sections, in the order every plugin page uses: Look, Content, the plugin's own, Clicks, Visibility.
Presets.SECTIONS = { "Look", "Content", "Clicks", "Visibility" }

function Presets.Header(label) return { type = "header", label = label } end

function Presets.FontSize(over)
  return with({ key = "fontSize", type = "range", label = "Font size", min = 8, max = 20, step = 1, default = 12 }, over)
end

function Presets.Tooltip(over)
  return with({ key = "showTooltip", type = "toggle", label = "Tooltip", default = true, hint = "hold Shift to see it anyway" }, over)
end

function Presets.BackgroundOpacity(over)
  return with({ key = "bgAlpha", type = "range", label = "Background opacity", min = 0, max = 1, step = 0.05, default = 0.85 }, over)
end

Presets.VISIBILITY_HINT = "combat, group, raid, instance, resting, mounted, target, mod:alt, mouseover; e.g. [combat] hide; show"

-- default: the rule text, e.g. "show" or "[combat] show; fade".
function Presets.Visibility(default, over)
  return with({ key = "visibility", type = "text", label = "Rules", default = default or "show", width = 300,
    validate = function(v) return ns.Layout.ValidateVisibility(v) end, hint = Presets.VISIBILITY_HINT }, over)
end

function Presets.IdleOpacity(over)
  return with({ key = "idleAlpha", type = "range", label = "Idle opacity", min = 0, max = 1, step = 0.05, default = 0.3 }, over)
end

-- Resets the given panels to their default places.
function Presets.ResetPosition(...)
  local ids = { ... }
  return { key = "reset", type = "execute", label = "Position", buttonText = "Reset position",
    func = function() for _, id in ipairs(ids) do ns.Layout:ResetPosition(id) end end }
end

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

-- The rule language in one line, shown under the picker's custom rules box.
Presets.VISIBILITY_HINT = "combat, group, raid, instance, resting, mounted, target, mouseover, mod, mod:alt, mod:shift, mod:ctrl (no before one negates it: nocombat); actions show, hide, fade; e.g. [combat] hide; show"

-- default: the rule text, e.g. "show" or "[combat] show; fade". Stored as that text; the page draws it as the
-- visibility picker (widget = "visibility", UI/OptionsGen.lua): a "Show" choice (Always, Only when, Except when,
-- Custom rules), Fade when idle and the conditions as checkboxes, with the typed rules under Custom rules.
function Presets.Visibility(default, over)
  return with({ key = "visibility", type = "text", widget = "visibility", label = "Show", default = default or "show",
    width = 300, validate = function(v) return ns.Layout.ValidateVisibility(v) end }, over)
end

function Presets.IdleOpacity(over)
  return with({ key = "idleAlpha", type = "range", label = "Idle opacity", min = 0, max = 1, step = 0.05, default = 0.3 }, over)
end

-- Resets the given panels to their default places. A table after the panel ids is the overrides, as for the
-- other presets: K.Options.ResetPosition("a.bar", "a.info", { requires = "showBar" }).
function Presets.ResetPosition(...)
  local ids = { ... }
  local over = type(ids[#ids]) == "table" and table.remove(ids) or nil
  return with({ key = "reset", type = "execute", label = "Position", buttonText = "Reset position",
    func = function() for _, id in ipairs(ids) do ns.Layout:ResetPosition(id) end end }, over)
end

-- One toggle per item, for a group of "what it shows" switches: key prefix .. item.id, label item.label, on by
-- default when on(item) is true. over is merged into every toggle (a shared requires, say). Returns a new list,
-- for a group's children:
--   { type = "group", label = "Shows", children = K.Options.ItemToggles(ITEMS, "show_", function(it) return it.on end) }
function Presets.ItemToggles(items, prefix, on, over)
  local list = {}
  for _, item in ipairs(items) do
    list[#list + 1] = with({ key = prefix .. item.id, type = "toggle", label = item.label, default = on(item) == true }, over)
  end
  return list
end

-- One field of every option in a plugin's option list, by key, through groups: the map a plugin's
-- OnSettingChanged routes by. K.Options.Collect(P.options, "refresh") -> { [key] = refresh, ... }; options
-- without the field are left out.
function Presets.Collect(options, field)
  local map = {}
  local function walk(list)
    for _, o in ipairs(list or {}) do
      if o.type == "group" then walk(o.children)
      elseif o.key and o[field] ~= nil then map[o.key] = o[field] end
    end
  end
  walk(options)
  return map
end

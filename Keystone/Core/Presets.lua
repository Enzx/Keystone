-- Keystone: the settings every element shares, with one key, label, range and hint everywhere
-- (docs/DESIGN-LANGUAGE.md §9). Plugins reach them as K.Options while building their option lists:
--
--   P.options = {
--     K.Options.Header("Look"),
--     K.Options.Text("text"),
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

function Presets.Header(label) return { type = "header", label = label } end

function Presets.Tooltip(over)
  return with({ key = "showTooltip", type = "toggle", label = "Tooltip", default = true, hint = "hold Shift to see it anyway" }, over)
end

-- Whether the element's tooltips show in combat; it needs the Tooltip toggle (K.Options.Tooltip) on.
function Presets.TooltipCombat(over)
  return with({ key = "tooltipCombat", type = "toggle", label = "Tooltips in combat", default = true, requires = "showTooltip",
    hint = "off: none while you fight" }, over)
end

-- The element's look on its own page: a row that stores nothing, drawn by the page (UI/OptionsGen.lua) as the name
-- of the look the panel wears and a "Change..." button that opens the mover at that panel's style popover. panelId:
-- the panel's id, or function(ctx, get) -> id for a row whose panel depends on the settings (get reads the values the
-- page shows). Muted in combat, where the mover can't open. opts: label (default "Look"), hint, and anything else for
-- the row; opts.disabled(ctx, get) -> off, reason is asked after the combat check, not in its place.
function Presets.Element(panelId, opts)
  local t = type(panelId)
  if not ((t == "string" and panelId ~= "") or t == "function") then
    error("K.Options.Element: a panel id (or a function returning one) is needed", 2)
  end
  local own = opts and opts.disabled
  local row = with({ type = "element", panel = panelId, label = "Look", hint = "pick it on the element, in the mover" }, opts)
  row.disabled = function(ctx, get)
    if InCombatLockdown ~= nil and InCombatLockdown() then return true, "not in combat" end
    if type(own) == "function" then return own(ctx, get) end
    return false
  end
  return row
end

function Presets.BackgroundOpacity(over)
  return with({ key = "bgAlpha", type = "range", label = "Background opacity", min = 0, max = 1, step = 0.05, default = 0.85 }, over)
end

-- The rule language in one line, shown under the picker's custom rules box.
Presets.VISIBILITY_HINT = "combat, group, party, raid, instance, instance:dungeon, instance:raid, instance:battleground, role:tank, role:healer, role:damage, resting, mounted, target, mouseover, mod, mod:alt, mod:shift, mod:ctrl (no before one negates it: nocombat); actions show, hide, fade; e.g. [combat] hide; show"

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

-- Settings blocks (ARCHITECTURE §7.9) --------------------------------------------------------------------------------
-- The compound settings every element needs the same way: a text (font, size, style, color, place, alignment), a
-- texture (picked in the art browser, with tint, opacity and fit) and a border (the same picker for borders, with
-- color, opacity and edge size). Each block is a group of ordinary options (opts.flat: the plain list) whose keys
-- come from a prefix (Presets.Key), so /ks get|set, import, Reset and the plugin's OnSettingChanged see each one.
-- ctx:ApplyText, ctx:ApplyTexture and ctx:ApplyBorder read a block back and draw it.
--
-- opts, for every block:
--   label     the group's label (default "Text", the kind's name, "Border"); in a flat list the start of each label
--   fields    which of the block's fields, in this order (defaults below)
--   defaults  { field = value }: each field's default
--   hints     { field = "..." }: each field's hint
--   over      { field = { ... } }: anything else for one field's option (fields of the plugin's own, an inherit)
--   common    { ... }: merged into every option of the block
--   requires, disabled, refresh, part, hidden, scope: passed to every option of the block (a field's own dependency,
--             such as Fit needing a picture, must also allow it)
--   flat      the list of options instead of a group

-- The key of one field of a block: prefix .. name ("name" .. "Font" = "nameFont"), or the name with a small first
-- letter when there is no prefix ("font").
function Presets.Key(prefix, name)
  if prefix == nil or prefix == "" then return name:sub(1, 1):lower() .. name:sub(2) end
  return prefix .. name
end

-- Each block's fields and the name its key ends with.
Presets.BLOCK_FIELDS = {
  text = { font = "Font", size = "Size", style = "Style", color = "Color", place = "Place", justify = "Justify" },
  texture = { texture = "Texture", color = "Color", alpha = "Alpha", fit = "Fit" },
  border = { texture = "Border", color = "BorderColor", alpha = "BorderAlpha", size = "BorderSize" },
  hover = { on = "Light", strength = "Strength", color = "Color" },
}

-- { field = key } for a block ("text", "texture", "border" or "hover") and a prefix.
function Presets.Keys(block, prefix)
  local out = {}
  for field, name in pairs(Presets.BLOCK_FIELDS[block] or {}) do out[field] = Presets.Key(prefix, name) end
  return out
end

-- The text styles a text block offers: Keystone's (the Appearance tab's Text style) first, then Theme.TEXT_STYLE_LIST.
Presets.KEYSTONE_STYLE = "keystone"
function Presets.TextStyleValues()
  local list = { { value = Presets.KEYSTONE_STYLE, text = "Keystone's (Appearance)" } }
  for _, it in ipairs(ns.Theme and ns.Theme.TEXT_STYLE_LIST or {}) do list[#list + 1] = { value = it.value, text = it.text } end
  return list
end
Presets.JUSTIFY_VALUES = { { value = "LEFT", text = "Left" }, { value = "CENTER", text = "Middle" }, { value = "RIGHT", text = "Right" } }
Presets.FIT_VALUES = {
  { value = "fit", text = "Fit" }, { value = "cover", text = "Cover" }, { value = "stretch", text = "Stretch" },
}
-- The 3x3 place picker's outer cells as anchor points; the middle cell (any other value) is CENTER.
Presets.SPOT_POINTS = { tl = "TOPLEFT", t = "TOP", tr = "TOPRIGHT", l = "LEFT", r = "RIGHT", bl = "BOTTOMLEFT", b = "BOTTOM", br = "BOTTOMRIGHT" }
function Presets.SpotPoint(value) return Presets.SPOT_POINTS[value] or "CENTER" end

local PASS = { "requires", "disabled", "refresh", "part", "hidden", "scope" }

-- Both dependencies must allow an option: the block's own (a field that needs another) and the caller's. Both get
-- (ctx, get): get(key) reads the values the page shows (Settings.Disabled).
local function both(a, b)
  if not a then return b end
  if not b then return a end
  return function(ctx, get)
    local off, why = a(ctx, get)
    if off then return off, why end
    off, why = b(ctx, get)
    if off then return off, why end
    return false
  end
end

-- A block's own dependency reads a key through the page's getter when it has one (a store page), else the settings.
local function read(ctx, get, key)
  if get then return get(key) end
  if ctx and ctx.Get then return ctx:Get(key) end
  return nil
end

local function lowerFirst(s) return s:sub(1, 1):lower() .. s:sub(2) end

-- Builds a block: make[field]() gives the field's option without key; short labels in a group, "<label> <short>" in
-- a flat list (a place is always "<label> place", DESIGN-LANGUAGE §9).
local function block(kind, prefix, opts, make, defaultFields, groupLabel)
  local keys = Presets.Keys(kind, prefix)
  local list = {}
  for _, field in ipairs(opts.fields or defaultFields) do
    local maker = make[field]
    if not maker then error(("K.Options: a %s block has no field '%s'"):format(kind, tostring(field)), 3) end
    local o = maker()
    o.key = keys[field]
    if opts.flat and not o.fullLabel then o.label = groupLabel .. " " .. lowerFirst(o.label) end
    o.fullLabel = nil
    if opts.hints and opts.hints[field] then o.hint = opts.hints[field] end
    for _, k in ipairs(PASS) do
      if opts[k] ~= nil then
        if k == "disabled" then o.disabled = both(o.disabled, opts.disabled) else o[k] = opts[k] end
      end
    end
    with(o, opts.common)
    with(o, opts.over and opts.over[field])
    list[#list + 1] = o
  end
  if opts.flat then return list end
  return { type = "group", label = groupLabel, children = list }
end

-- A text: font (Media's fonts, "Theme default" first: the role's), size (points; opts.percent: a share of the
-- element's usual size), style (Keystone's: the Appearance Text style, or one of Theme.TEXT_STYLES), color (the
-- theme's text color unless defaults.color), place (opts.places: the 3x3 grid's values) and justify. Default fields:
-- font, size, style, color. opts.sizeRange = { min, max, step } changes the size's range.
--   K.Options.Text("name", { label = "Name text", defaults = { size = 12 }, refresh = "fonts" })
function Presets.Text(prefix, opts)
  opts = opts or {}
  local d = opts.defaults or {}
  local label = opts.label or "Text"
  local make = {
    font = function()
      return { type = "media", mediatype = "font", label = "Font", default = d.font, inheritLabel = "the theme's font" }
    end,
    size = function()
      local pct, r = opts.percent and true or nil, opts.sizeRange or {}
      return { type = "range", label = pct and "Size (%)" or "Size", min = r.min or (pct and 50 or 6), max = r.max or (pct and 200 or 32),
        step = r.step or (pct and 5 or 1), default = d.size or (pct and 100 or 12), percent = pct,
        hint = pct and "of the usual size" or nil }
    end,
    style = function()
      return { type = "select", label = "Style", default = d.style or Presets.KEYSTONE_STYLE, values = Presets.TextStyleValues,
        hint = "outline, shadow or both; Keystone's: the Text style on the Appearance tab" }
    end,
    color = function()
      if d.color then return { type = "color", label = "Color", default = d.color } end
      return { type = "color", label = "Color", theme = "color.text", inheritLabel = "the theme's text color" }
    end,
    place = function()
      if type(opts.places) ~= "table" and type(opts.places) ~= "function" then
        error("K.Options.Text: the place field needs opts.places (the 3x3 grid's values)", 4)
      end
      return { type = "select", widget = "spots", label = label .. " place", fullLabel = true, values = opts.places, default = d.place }
    end,
    justify = function()
      return { type = "select", label = "Alignment", values = Presets.JUSTIFY_VALUES, default = d.justify or "CENTER" }
    end,
  }
  return block("text", prefix, opts, make, { "font", "size", "style", "color" }, label)
end

-- Whether a texture value is a picture (an atlas or a file), for the fields only a picture has.
local function pictureOnly(key)
  return function(ctx, get)
    local v = read(ctx, get, key)
    local p = ns.Media and ns.Media.ParseTexture(v)
    if not (p and (p.source == "atlas" or p.source == "file")) then return true, "pick a picture first" end
    return false
  end
end

-- A texture: the picker (type = "texture": opts.kind "statusbar", "background" (default) or "art", opts.sources to
-- offer fewer of the kind's sources, opts.none = false to take Off away), its tint (nil: its own colors), opacity,
-- and with opts.fit ("fit", "cover", "stretch" or true for "fit": its default) how a picture fills the area. Default
-- fields: texture, color, alpha (a bar texture: texture only), plus fit when opts.fit.
--   K.Options.Texture("fill", { kind = "art", fit = "cover", refresh = "draw" })
function Presets.Texture(prefix, opts)
  opts = opts or {}
  local d = opts.defaults or {}
  local kind = opts.kind or "background"
  local kinds = ns.Media and ns.Media.TEXTURE_KINDS or {}
  local label = opts.label or (kinds[kind] and kinds[kind].label) or "Texture"
  local key = Presets.Key(prefix, "Texture")
  local make = {
    texture = function()
      return { type = "texture", kind = kind, sources = opts.sources, none = opts.none, label = label, fullLabel = true, default = d.texture }
    end,
    color = function() return { type = "color", label = "Tint", default = d.color, inheritLabel = d.color == nil and "its own colors" or nil } end,
    alpha = function() return { type = "range", label = "Opacity", min = 0, max = 1, step = 0.05, default = d.alpha or 1 } end,
    fit = function()
      return { type = "select", label = "Fit", values = Presets.FIT_VALUES,
        default = d.fit or (type(opts.fit) == "string" and opts.fit) or "fit",
        hint = "Fit: all of it; Cover: fills the area, cut to its shape; Stretch: fills it, out of shape",
        disabled = pictureOnly(key) }
    end,
  }
  local fields = kind == "statusbar" and { "texture" } or { "texture", "color", "alpha" }
  if opts.fit and not opts.fields then fields[#fields + 1] = "fit" end
  return block("texture", prefix, opts, make, fields, label)
end

-- A border: the picker for borders (theme edge, Media's borders, the game's frames, a thin line, Off), its color (nil:
-- the theme's, or the art's own), opacity and the edge size of a Media border. Default fields: texture, color,
-- alpha; add "size" for the edge size.
--   K.Options.Border("pane", { fields = { "texture", "color", "alpha", "size" }, refresh = "draw" })
function Presets.Border(prefix, opts)
  opts = opts or {}
  local d = opts.defaults or {}
  local label = opts.label or "Border"
  local key = Presets.Key(prefix, "Border")
  local make = {
    texture = function()
      return { type = "texture", kind = "border", sources = opts.sources, none = opts.none, label = label, fullLabel = true, default = d.texture }
    end,
    color = function() return { type = "color", label = "Color", default = d.color, inheritLabel = d.color == nil and "the theme's, or the art's own" or nil } end,
    alpha = function() return { type = "range", label = "Opacity", min = 0, max = 1, step = 0.05, default = d.alpha or 1 } end,
    size = function()
      return { type = "range", label = "Edge size", min = 4, max = 32, step = 1, default = d.size or 16,
        hint = "a Media border's",
        disabled = function(ctx, get)
          local p = ns.Media and ns.Media.ParseTexture(read(ctx, get, key))
          if not (p and p.source == "media") then return true, "pick a border from the Media tab first" end
          return false
        end }
    end,
  }
  return block("border", prefix, opts, make, { "texture", "color", "alpha" }, label)
end

-- The light under the mouse (unit and raid frames): a toggle, its strength (a share, shown as a percent) and its
-- color, the last two muted until the toggle is on. Keys from the prefix (default "hover"): hoverLight, hoverStrength,
-- hoverColor (Presets.Keys("hover", prefix)); UI/Widgets.lua's W.HoverLight(frame, get) draws them. A flat list by
-- default ("Light under the mouse", "Light strength", "Light color"); opts.flat = false gives a group. opts:
-- defaults ({ on, strength, color }), hints, over, common, refresh, part, hidden, scope, disabled, and requires (for
-- the toggle; the other two follow the toggle).
--   for _, o in ipairs(K.Options.HoverLight("hover", { refresh = "hover" })) do P.options[#P.options + 1] = o end
function Presets.HoverLight(prefix, opts)
  opts = opts or {}
  local d = opts.defaults or {}
  local keys = Presets.Keys("hover", prefix or "hover")
  local fields = {
    { "on", { type = "toggle", label = "Light under the mouse", default = d.on ~= false,
      hint = "lit from its top, fading out towards its bottom" } },
    { "strength", { type = "range", label = "Light strength", min = 0.05, max = 1, step = 0.05, default = d.strength or 0.25,
      hint = "how bright the light is at the top; 100% is the full color", requires = keys.on } },
    { "color", { type = "color", label = "Light color", default = d.color or "FFFFFF",
      hint = "added to what is under it: a bright color shows best, black not at all", requires = keys.on } },
  }
  local list = {}
  for _, f in ipairs(fields) do
    local field, o = f[1], f[2]
    o.key = keys[field]
    if opts.hints and opts.hints[field] then o.hint = opts.hints[field] end
    for _, k in ipairs({ "refresh", "part", "hidden", "scope" }) do
      if opts[k] ~= nil then o[k] = opts[k] end
    end
    if field == "on" and opts.requires ~= nil then o.requires = opts.requires end
    if opts.disabled then o.disabled = both(o.disabled, opts.disabled) end
    with(o, opts.common)
    with(o, opts.over and opts.over[field])
    list[#list + 1] = o
  end
  if opts.flat == false then return { type = "group", label = opts.label or "Light under the mouse", children = list } end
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

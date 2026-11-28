-- Keystone: the profile's keys, described once. Every top-level key of a profile (KeystoneDB.profiles[name]) has one
-- entry here, and everything that handles profiles reads it instead of a list of its own:
--   default   the fresh value (Storage.PROFILE_DEFAULTS is made from these)
--   check     function(V) -> the import check for the key (V: Core/Share.lua's checks; Share.SCHEMA is made from these);
--             a key without one is never exported or imported
--   part      the import/export part it belongs to (Share.PARTS, in the order of Profile.PARTS)
--   reset     true: Reset everything puts it back to its default (Reset.KEYS); keep: entries it leaves as they are
--   apply     what has to draw again when the key is replaced (Profile:Reapply): "theme", "layout", "elements",
--             "settings", "skins", "features", "rebuild", or a list of them
-- Import, its Undo, Reset everything and its Undo all end in Profile:Reapply, the one re-apply path.
local _, ns = ...
local Util = ns.Util
local Profile = {}
ns.Profile = Profile

-- The parts the player picks on import and export, in their order.
Profile.PARTS = {
  { id = "appearance", label = "Appearance" },
  { id = "elements", label = "Element styles" },
  { id = "layout", label = "Panel positions" },
  { id = "presets", label = "Layout presets" },
  { id = "settings", label = "Plugin settings" },
  { id = "plugins", label = "Plugins, providers and skins" },
  { id = "addons", label = "Third-party addon choices" },
}

Profile.KEYS = {
  { key = "plugins", default = {}, part = "plugins", apply = "rebuild", -- id -> false when the player turned it off
    check = function(V) return V.map(V.id(), V.falseOnly(), 500) end },
  { key = "pins", default = {}, part = "plugins", apply = "rebuild", -- capability -> provider id
    check = function(V) return V.map(V.id(), V.id(), 200) end },
  { key = "thirdParty", default = {}, part = "addons", apply = "rebuild", -- addon name -> wanted on or off
    check = function(V) return V.map(V.str(64), V.bool(), 500) end },
  { key = "adapterFeatures", default = {}, part = "plugins", apply = "features", -- adapter id -> { feature -> value }
    check = function(V) return V.map(V.id(), V.map(V.str(64), V.bool(), 200), 200) end },
  { key = "skins", default = {}, part = "plugins", apply = { "skins", "rebuild" }, -- adapter id -> false: not themed
    check = function(V) return V.map(V.id(), V.falseOnly(), 200) end },
  { key = "data", default = {} }, -- plugin id -> free-form plugin data (ctx.db); never exported
  { key = "settings", default = {}, part = "settings", reset = true, apply = "settings", -- plugin id -> overrides
    check = function(V) return V.map(V.id(), V.map(V.key(), V.setting(V.LIMITS.str), 500), 200) end },
  { key = "layout", default = {}, part = "layout", apply = "layout", -- panel id -> { point, rel, ..., scale }
    reset = true, keep = { ["keystone.manager"] = true }, -- the Keystone window's place is not on the game screen
    check = function(V) return V.layout() end },
  { key = "layoutPresets", default = {}, part = "presets", -- name -> { layout = a copy of layout, saved = time() }
    check = function(V) return V.map(V.str(32), V.record({ layout = V.layout(), saved = V.num(0, 2 ^ 40) }), 50) end },
  { key = "elements", default = {}, part = "elements", reset = true, apply = "elements",
    -- panel id -> { look = key, advanced = { statusbar, font, background, border } } (UI/Elements.lua). A look the
    -- element doesn't offer, or media that isn't installed here, is drawn as the theme's.
    check = function(V)
      return V.map(V.id(), V.record({
        look = V.str(32, V.KEY),
        advanced = V.record({ statusbar = V.texture("statusbar"), font = V.str(64), background = V.texture("background"),
          border = V.texture("border") }),
      }), 500)
    end },
  { key = "ui", part = "appearance", reset = true, apply = "theme",
    default = {
      theme = "Modern Dark",
      accentMode = "theme",  -- theme | class | custom
      accent = "5B8CFF",
      density = "comfortable",
      intensity = "normal",  -- off | subtle | normal | expressive
      alpha = 0.94,
      fontScale = 1,
      reducedMotion = false,
      sound = false,
      colorblind = false,
      minimapButton = true,
      minimapAngle = 225,   -- degrees around the map, 0 = right, counter-clockwise
    },
    check = function(V)
      local name64 = V.str(64)
      return V.record({
        theme = name64,
        accentMode = V.enum({ "theme", "class", "custom" }),
        accent = V.hex(),
        density = V.enum({ "comfortable", "compact" }),
        intensity = V.enum({ "off", "subtle", "normal", "expressive" }),
        alpha = V.num(0.5, 1),
        fontScale = V.num(0.8, 1.4),
        reducedMotion = V.bool(), sound = V.bool(), colorblind = V.bool(),
        minimapButton = V.bool(), minimapAngle = V.num(0, 360),
        -- LibSharedMedia names, and for the panel border also a thin line, Off or one of the game's frames (texture
        -- values); a name that isn't installed here falls back to the theme's choice.
        panelBackground = V.texture("background", { "theme", "media" }), panelBorder = V.texture("border"),
        statusbar = V.texture("statusbar"), font = name64,
        -- Panel art: a texture value of kind "art" (a picture or Off) like every texture.
        panelArt = V.texture("art"),
        window = V.enum({ "blizzard", "plain" }),
        controls = V.enum({ "blizzard", "keystone" }),
        textStyle = V.enum({ "none", "outline", "thick", "shadow", "outlineShadow" }),
        -- Collapsed or opened sections of each plugin's settings page: plugin id -> section label -> true/false.
        sections = V.map(V.id(), V.map(name64, V.bool(), 100), 200),
      })
    end },
}

local BY_KEY = {}
for _, k in ipairs(Profile.KEYS) do BY_KEY[k.key] = k end
Profile.BY_KEY = BY_KEY

-- Pure views ---------------------------------------------------------------------------------------------------------
-- A fresh profile: every key's default, copied.
function Profile.Defaults()
  local out = {}
  for _, k in ipairs(Profile.KEYS) do out[k.key] = Util.DeepCopy(k.default or {}) end
  return out
end

-- The parts with their keys: { { id, label, keys = { ... } }, ... }, in Profile.PARTS order, keys in KEYS order.
function Profile.Parts()
  local out = {}
  for _, part in ipairs(Profile.PARTS) do
    local keys = {}
    for _, k in ipairs(Profile.KEYS) do if k.part == part.id then keys[#keys + 1] = k.key end end
    out[#out + 1] = { id = part.id, label = part.label, keys = keys }
  end
  return out
end

-- The keys Reset everything puts back, in KEYS order.
function Profile.ResetKeys()
  local out = {}
  for _, k in ipairs(Profile.KEYS) do if k.reset then out[#out + 1] = k.key end end
  return out
end

-- The import checks by key, built with V (Core/Share.lua).
function Profile.Schema(V)
  local out = {}
  for _, k in ipairs(Profile.KEYS) do if k.check then out[k.key] = k.check(V) end end
  return out
end

-- The re-apply steps for a set of replaced keys ({ key = true }), as a set.
function Profile.Steps(keys)
  local steps = {}
  for key in pairs(keys) do
    local k = BY_KEY[key]
    local apply = k and k.apply
    if type(apply) == "string" then steps[apply] = true
    elseif type(apply) == "table" then for _, a in ipairs(apply) do steps[a] = true end end
  end
  return steps
end

-- In game --------------------------------------------------------------------------------------------------------
-- Everything that reads the replaced keys draws again, in this order: the theme and every widget (KS_THEME_CHANGED;
-- element looks follow), the panels (a secure panel moves when combat ends, and the player is told so), the element
-- styles, the settings (each running plugin hears every value that changed: before.settings and charBefore are the
-- profile's and this character's settings stores as they were), the adapters whose skin was switched, the adapter
-- features, and the plan (in combat it waits until combat ends). keys: { key = true }; before: { key = the table
-- it replaced }.
function Profile:Reapply(keys, before, charBefore)
  before = before or {}
  local steps = Profile.Steps(keys)
  local L = ns.Lifecycle
  if steps.theme then ns.Theme:Changed() end
  if steps.layout then ns.Layout:ApplyAll(true) end
  if steps.elements and ns.Elements then ns.Elements:ApplyAll() end
  if steps.settings then ns.Settings:NotifyAll(before.settings or {}, charBefore) end
  if steps.skins then
    local now = ns.Storage.profile.skins
    for id in pairs(ns.Registry.adapters) do
      local was = (before.skins or {})[id] ~= false
      if was ~= (now[id] ~= false) and L.active[id] then L:DisableNode(id, "skin toggled") end
    end
  end
  if steps.features then
    for id in pairs(L.active) do
      if ns.Registry.adapters[id] then ns.Adapters:ApplyFeatures(id) end
    end
  end
  if steps.rebuild then
    if InCombatLockdown() then ns.Guard:Secure(nil, function() L:Rebuild() end) else L:Rebuild() end
  end
  local M = ns.Manager
  if M and M.frame and M.frame:IsShown() then M:Refresh() end
end

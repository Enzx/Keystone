-- Keystone unit frames: frame styles. Every frame can have its own choice for most settings, and every kind of
-- frame (big, party, small) its own sizes (Model.Resolve, UNITFRAMES §7). They are ordinary Keystone settings,
-- so import/export, checks and reset work as for every other setting, but they are hidden from the settings page:
-- the frame's settings panel in the mover shows them (FrameSettings.lua).
--
-- Keys: "player.look" (a frame's own choice; the party's members, pets and targets share "party.*"),
-- "all-big.width" (a kind's size, what "All frames" changes). Unset, each shows (and takes) the value it would
-- have from the setting for all frames.
local _, U = ...
local Model, P = U.Model, U.Plugin
local K = LibStub("Keystone-1.0")

-- Settings a frame can have its own choice for: the options marked own (sizes come from Model.SIZE_OPTS).
P.OWN_KEYS = Model.OptionFacts({ P.options }).own

local function findOption(key)
  local found
  local function walk(list)
    for _, o in ipairs(list) do
      if o.type == "group" then walk(o.children) elseif o.key == key then found = o end
    end
  end
  walk(P.options)
  return found
end

local function raw(key)
  return P.ctx and P.ctx:GetStored(key)
end

local function allFrames(key)
  return P.ctx and P.ctx:Get(key)
end

-- A size for a kind when "All frames" hasn't changed it: the kind's default.
local function sizeOption(key, so, inherit, label)
  return { key = key, type = "range", label = so.label, min = so.min, max = so.max, step = so.step, hint = so.hint,
    hidden = true, copy = true, inherit = inherit, inheritLabel = label }
end

-- The same keys as a set (the frame settings panel uses it too).
local OWN = {}
for _, k in ipairs(P.OWN_KEYS) do OWN[k] = true end
U.Shared.OWN = OWN

-- A frame's copy depends on the same frame's settings. A requires on an own setting points at the frame's copy of
-- it, which takes the value for all frames while unset, so the answer is right under "All frames" and "This frame"
-- alike; a requires on any other setting stays. disabled() gets the frame and a reader of its settings (see
-- reader in UnitFrames.lua).
local function scopedRequires(req, scope)
  local key = type(req) == "table" and req.key or req
  if not OWN[key] then return req end
  if type(req) ~= "table" then return Model.OwnKey(scope, req) end
  local copy = {}
  for k, v in pairs(req) do copy[k] = v end
  copy.key = Model.OwnKey(scope, key)
  return copy
end

local function scopedDisabled(disabled, def)
  return function(ctx) return disabled(ctx, function(key) return P:Opt(def, key) end, def) end
end

-- The hidden options, made once when the file loads (before the plugin's settings are first read).
local generated = {}
for _, kind in ipairs({ "big", "party", "small" }) do
  for _, so in ipairs(Model.SIZE_OPTS) do
    local k = so.key
    generated[#generated + 1] = sizeOption(Model.KindKey(kind, k), so, function() return Model.STYLE[kind][k] end, "default")
  end
end
for _, scope in ipairs(Model.SCOPES) do
  local def = Model.BY_ID[scope] or Model.PARTY_BY_ID.party1
  for _, key in ipairs(P.OWN_KEYS) do
    local base = findOption(key)
    if base then
      local o = {}
      for k, v in pairs(base) do o[k] = v end
      -- copy: not an option of its own to the per-frame facts (Model.OptionFacts, Model.FrameTabs).
      o.key, o.default, o.theme, o.hidden, o.copy = Model.OwnKey(scope, key), nil, nil, true, true
      o.inherit = function() return allFrames(key) end
      o.inheritLabel = "same as all frames"
      if base.requires ~= nil then o.requires = scopedRequires(base.requires, scope) end
      if base.disabled then o.disabled = scopedDisabled(base.disabled, def) end
      generated[#generated + 1] = o
    end
  end
  if scope ~= "party" then
    local kind = Model.KindOf(def)
    for _, so in ipairs(Model.SIZE_OPTS) do
      local k = so.key
      generated[#generated + 1] = sizeOption(Model.OwnKey(scope, k), so, function()
        local v = raw(Model.KindKey(kind, k))
        if v == nil then v = Model.STYLE[kind][k] end
        return v
      end, "same as all frames")
    end
  end
end
for _, o in ipairs(generated) do P.options[#P.options + 1] = o end

-- Resolved values, per frame and setting: P:Opt is asked on every update, and resolving builds the keys it reads.
-- Emptied whenever a setting changes or the theme does (P:ClearCaches); NONE stands for a setting that is nil.
local resolved = {}
local NONE = {}

-- A frame's setting: its own choice, its kind's size, or the setting for all frames (Model.Resolve). While a look
-- is previewed in the frame settings panel, that look (asked before the cache, so the cache never holds it).
function P:Opt(def, key)
  def = def.def or def
  local pv = key == "look" and self.lookPreview
  if pv then
    -- "All frames" reaches only the frames without a look of their own.
    local scope = Model.ScopeOf(def)
    if pv.scope == scope or (not pv.scope and raw(Model.OwnKey(scope, "look")) == nil) then return pv.look end
  end
  -- Only while the plugin is on: changes made while it is off are not announced to it.
  if not (self.ctx and self.ctx.active) then return Model.Resolve(def, key, raw, allFrames) end
  local values = resolved[def]
  if not values then
    values = {}
    resolved[def] = values
  end
  local v = values[key]
  if v == nil then
    v = Model.Resolve(def, key, raw, allFrames)
    values[key] = v == nil and NONE or v
    return v
  end
  if v == NONE then return nil end
  return v
end

-- Forgets what was worked out from the settings: resolved values here, the color rules and curves (Colors.lua).
-- Called on every setting change, a theme change and enable.
function P:ClearCaches()
  resolved = {}
  self:ClearColorCaches()
end

-- The frame's text style for Theme:SetFont: its own (or the unit frames' setting), nil for Keystone's.
function P:TextStyleOf(def)
  local style = self:Opt(def, "textStyle")
  if style == "keystone" then return nil end
  return style
end

-- The frame's sizes in one table (Model.TilesGeometry's s).
function P:Sizes(def)
  local s = {}
  for _, so in ipairs(Model.SIZE_OPTS) do s[so.key] = self:Opt(def, so.key) end
  return s
end

-- Which side the portrait (and the level tile) sits on: the frame's own default (the target's on the right) or
-- the one chosen.
function P:Side(def)
  local side = self:Opt(def, "portraitSide")
  if side == "left" then return "LEFT" elseif side == "right" then return "RIGHT" end
  return def.portrait or "LEFT"
end

-- A frame's own choices: keys set for its scope (for the panel's "N own" and "Reset this frame").
function P:OwnCount(scope)
  local n = 0
  for _ in pairs(self.ctx:CopyStored(scope .. ".")) do n = n + 1 end
  return n
end

function P:ResetOwn(scope)
  local keys = {}
  for k in pairs(self.ctx:CopyStored(scope .. ".")) do keys[#keys + 1] = k end
  for _, k in ipairs(keys) do self.ctx:Set(k, nil) end
  return #keys
end

-- The setting key behind a frame's own or kind setting ("player.look" -> "look"; "all-big.width" -> "width").
function P.BaseKey(key)
  return (Model.KeyScope(key))
end

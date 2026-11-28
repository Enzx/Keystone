-- Keystone unit frames: frame styles. Every frame can have its own choice for most settings, and every kind of
-- frame (big, party, small) its own sizes (Model.Resolve, UNITFRAMES §7). They are ordinary Keystone settings,
-- so import/export, checks and reset work as for every other setting, but they are hidden from the settings page:
-- the frame editor shows them under "This frame" (Editor.lua).
--
-- Keys: "player.look" (a frame's own choice; the party's members, pets and targets share "party.*"),
-- "all-big.width" (a kind's size, what "All frames" changes). Unset, each shows (and takes) the value it would
-- have from the setting for all frames.
local _, U = ...
local Model, P = U.Model, U.Plugin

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

-- Default's values (the plugin's settings), which the settings page and the generated options' inherited values
-- show. The frames read through the layout in use instead (P:Stored, P:Get in Layouts.lua).
local function raw(key)
  return P.ctx and P.ctx:GetStored(key)
end

local function allFrames(key)
  return P.ctx and P.ctx:Get(key)
end

-- What the layouts read through (Model.LayerGet): the setting another one takes its value from while unset. The
-- options' own follows fields (the per-kind aura settings take the setting for both kinds), and below each
-- generated copy's: a frame's own setting takes the one for all frames, a frame's own size its kind's.
local FOLLOWS = {}
U.Shared.FOLLOWS = FOLLOWS
local function collectFollows(list)
  for _, o in ipairs(list) do
    if o.type == "group" then collectFollows(o.children) elseif o.key and o.follows then FOLLOWS[o.key] = o.follows end
  end
end
collectFollows(P.options)

-- A size for a kind when "All frames" hasn't changed it: the kind's default.
local function sizeOption(key, so, inherit, label)
  return { key = key, type = "range", label = so.label, min = so.min, max = so.max, step = so.step, hint = so.hint,
    hidden = true, copy = true, inherit = inherit, inheritLabel = label, part = so.part, disabled = so.disabled }
end

-- The same keys as a set.
local OWN = {}
for _, k in ipairs(P.OWN_KEYS) do OWN[k] = true end
U.Shared.OWN = OWN

local function defOf(scope) return Model.BY_ID[scope] or Model.PARTY_BY_ID.party1 end

-- The setting a row changes in the frame editor: for all frames (mode "all"), or the frame's own (mode "own"; the
-- party's sizes are its kind's).
function P:ScopedKey(scope, mode, key)
  local def = defOf(scope)
  if Model.SIZE_KEY[key] then
    if mode == "own" and not def.party then return Model.OwnKey(scope, key) end
    return Model.KindKey(Model.KindOf(def), key)
  end
  if mode == "own" and OWN[key] then return Model.OwnKey(scope, key) end
  return key
end

-- A frame's copy depends on the same frame's settings. A requires on an own setting points at the frame's copy of
-- it, which takes the value for all frames while unset, so the answer is right under "All frames" and "This frame"
-- alike; a requires on any other setting stays. disabled() gets the frame and a reader of its settings through the
-- page's getter (the settings, or a layout's store in the editor), each key as this frame's (see reader in
-- Options.lua).
local function scopedRequires(req, scope)
  local key = type(req) == "table" and req.key or req
  if not OWN[key] then return req end
  if type(req) ~= "table" then return Model.OwnKey(scope, req) end
  local copy = {}
  for k, v in pairs(req) do copy[k] = v end
  copy.key = Model.OwnKey(scope, key)
  return copy
end

local function scopedDisabled(disabled, def, scope)
  return function(ctx, get)
    local function read(key)
      if get then return get(P:ScopedKey(scope, "own", key)) end
      return P:Opt(def, key)
    end
    return disabled(ctx, read, def)
  end
end

-- The note under a kind's size ("all-big.width"): which of its frames have their own size.
local function sizeNote(kind, key)
  return function(ctx, get)
    if not ctx then return nil end
    local id = get and get(Model.LAYOUT_ID_KEY)
    local over = id and P:LayoutValues(id) or nil
    local names = {}
    for _, scope in ipairs(Model.SCOPES) do
      local def = defOf(scope)
      local k = Model.OwnKey(scope, key)
      if not def.party and Model.KindOf(def) == kind and ((over and over[k] ~= nil) or ctx:GetStored(k) ~= nil) then
        names[#names + 1] = Model.SCOPE_TITLE[scope]
      end
    end
    return Model.OwnersText(names)
  end
end

-- The hidden options, made once when the file loads (before the plugin's settings are first read).
local generated = {}
for _, kind in ipairs({ "big", "party", "small" }) do
  for _, so in ipairs(Model.SIZE_OPTS) do
    local k = so.key
    local o = sizeOption(Model.KindKey(kind, k), so, function() return Model.STYLE[kind][k] end, "default")
    o.note = sizeNote(kind, k)
    generated[#generated + 1] = o
  end
end
for _, scope in ipairs(Model.SCOPES) do
  local def = Model.BY_ID[scope] or Model.PARTY_BY_ID.party1
  for _, key in ipairs(P.OWN_KEYS) do
    local base = findOption(key)
    if base then
      local o = {}
      for k, v in pairs(base) do o[k] = v end
      -- copy: not an option of its own to the per-frame facts (Model.OptionFacts, Model.EditorParts).
      o.key, o.default, o.theme, o.hidden, o.copy, o.note = Model.OwnKey(scope, key), nil, nil, true, true, nil
      o.inherit = function() return allFrames(key) end
      o.inheritLabel = "same as all frames"
      o.follows = key
      FOLLOWS[o.key] = key
      if base.requires ~= nil then o.requires = scopedRequires(base.requires, scope) end
      if base.disabled then o.disabled = scopedDisabled(base.disabled, def, scope) end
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
      FOLLOWS[Model.OwnKey(scope, k)] = Model.KindKey(kind, k)
    end
  end
end
for _, o in ipairs(generated) do P.options[#P.options + 1] = o end

-- Resolved values, per frame and setting: P:Opt is asked on every update, and resolving builds the keys it reads.
-- Emptied whenever a setting changes or the theme does (P:ClearCaches); NONE stands for a setting that is nil.
local resolved = {}
local NONE = {}

-- A frame's settings come from the layout in use (Layouts.lua): its own values over Default's.
local function stored(key) return P:Stored(key) end
local function viewed(key) return P:Get(key) end

-- A frame's setting: its own choice, its kind's size, or the setting for all frames (Model.Resolve). While a look
-- is previewed in the frame editor's gallery, that look (asked before the cache, so the cache never holds it).
function P:Opt(def, key)
  def = def.def or def
  local pv = key == "look" and self.previews.look
  if pv then
    -- "All frames" reaches only the frames without a look of their own.
    local scope = Model.ScopeOf(def)
    if pv.scope == scope or (not pv.scope and stored(Model.OwnKey(scope, "look")) == nil) then return pv.look end
  end
  -- Only while the plugin is on: changes made while it is off are not announced to it.
  if not (self.ctx and self.ctx.active) then return Model.Resolve(def, key, stored, viewed) end
  local values = resolved[def]
  if not values then
    values = {}
    resolved[def] = values
  end
  local v = values[key]
  if v == nil then
    v = Model.Resolve(def, key, stored, viewed)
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
  self:LayoutValuesChanged()
end

-- A text block's values for one frame (ctx:TextValues through the frame's settings, P:Opt; Options.lua's
-- frameText), outlined as text over the bars, for Theme:ApplyText. Also whether its color was picked, for this
-- frame or all frames: until then a look's own color (Blizzard's gold names) stays.
function P:FrameText(def, prefix, role)
  def = def.def or def
  local t = self.ctx:TextValues(prefix, { get = function(key) return self:Opt(def, key) end, role = role, over = true })
  return t, Model.Resolve(def, prefix .. "Color", stored, stored) ~= nil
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

-- The setting key behind a frame's own or kind setting ("player.look" -> "look"; "all-big.width" -> "width").
function P.BaseKey(key)
  return (Model.KeyScope(key))
end

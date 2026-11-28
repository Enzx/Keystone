-- Keystone: what the host does for an adapter beyond the lifecycle every node has (Core/Lifecycle.lua): activate()
-- and the implementations it returns, handed over through ctx:Provide; its features (switches the player sets per
-- profile, stored in profile.adapterFeatures); and its skin (UI/Skins.lua, switched off per profile in
-- profile.skins). Every call into the adapter's own code goes through Guard, against the adapter.
local _, ns = ...
local Guard, Storage, Registry = ns.Guard, ns.Storage, ns.Registry
local Adapters = {}
ns.Adapters = Adapters

-- Whom an adapter's errors count against: its ctx, or (not enabled yet) a stand-in with its id.
local function owner(id)
  local L = ns.Lifecycle
  local ctx = L and L.contexts[id]
  if ctx then return ctx end
  local def = Registry.adapters[id]
  return { id = id, title = def and def.title or id }
end

-- Runs activate() and hands over what it returns. true, or false and the failure's reason (the caller undoes the
-- half-done enable).
function Adapters:Activate(ctx, node)
  local def = ctx.def
  local impls = {}
  if def.activate then
    local ok, res = Guard:Try(ctx, "activate", def.activate, ctx)
    if not ok then return false, "activate() raised an error: " .. tostring(res):match("[^\n]*") end
    impls = type(res) == "table" and res or {}
  end
  for _, p in ipairs(node.provides or {}) do
    local impl = impls[p.name]
    if impl then
      local ok, err = Guard:Try(ctx, "provide " .. p.name, ctx.Provide, ctx, p.name, impl)
      if not ok then return false, tostring(err):match("[^\n]*") end
    end
  end
  return true
end

-- The adapter's features: { key = { label, get(), set(value) } }, from a table or a function (run through Guard);
-- {} when it has none or the function fails.
function Adapters:Features(id)
  local def = Registry.adapters[id]
  if not def or not def.features then return {} end
  if type(def.features) == "function" then
    local ok, res = Guard:Try(owner(id), "features", def.features)
    return ok and type(res) == "table" and res or {}
  end
  return type(def.features) == "table" and def.features or {}
end

-- Puts the profile's feature choices on a running adapter.
function Adapters:ApplyFeatures(id)
  local saved = Storage.profile.adapterFeatures[id]
  if not Registry.adapters[id] or not saved then return end
  local features = self:Features(id)
  for _, key in ipairs(ns.Util.SortedKeys(saved)) do
    local f = features[key]
    if f and type(f.set) == "function" then Guard:Try(owner(id), "feature " .. key, f.set, saved[key]) end
  end
end

-- Sets one feature on a running adapter and keeps the choice in the profile. true, or false and why.
function Adapters:SetFeature(id, key, value)
  local f = self:Features(id)[key]
  if not f or type(f.set) ~= "function" then return false, "no feature " .. tostring(key) end
  if not ns.Lifecycle.active[id] then return false, id .. " is not running" end
  local features = Storage.profile.adapterFeatures
  features[id] = features[id] or {}
  features[id][key] = value
  return Guard:Try(owner(id), "feature " .. key, f.set, value)
end

-- The adapter's skin on enable: applied on every theme change while the profile wants it, else put back (it may
-- have been switched off on another profile or in another session).
function Adapters:StartSkin(ctx, def)
  if not def.skin then return end
  if Storage.profile.skins[ctx.id] ~= false then
    ctx:Themed(nil, function(theme) ns.Skins:Run(ctx, def.skin, theme) end)
  else
    ns.Skins:Revert(ctx, def.skin)
  end
end

-- The target addon keeps running without its adapter: its settings go back.
function Adapters:StopSkin(ctx, def)
  if def and def.skin then ns.Skins:Revert(ctx, def.skin) end
end

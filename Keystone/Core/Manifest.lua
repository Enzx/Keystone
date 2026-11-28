-- Keystone: reads X-Keystone-* TOC fields (layer 1 manifest). Works on unloaded addons.
-- Pure apart from the injected `compat` table, so it is unit-testable.
local _, ns = ...
local Util, Semver = ns.Util, ns.Semver
local Manifest = {}
ns.Manifest = Manifest

Manifest.PREFIX = "X-Keystone-"
Manifest.ROLES = { plugin = true, adapters = true, media = true, core = true, dev = true }

local ipairs, tonumber = ipairs, tonumber

-- "chat.frame@^1, ui.skin@^1" -> { {name="chat.frame", spec="^1"}, {name="ui.skin", spec="^1"} }
function Manifest.ParseCapList(s)
  local out = {}
  for _, item in ipairs(Util.Split(s or "", ",")) do
    local name, spec = item:match("^([%w%._%-]+)@?(.*)$")
    if name then
      spec = Util.Trim(spec)
      out[#out + 1] = { name = name, spec = spec ~= "" and spec or nil }
    end
  end
  return out
end

-- "addon:Foo, plugin:bar.baz, other.id" -> { {kind="addon", target="Foo"}, ... }
function Manifest.ParseConflicts(s)
  local out = {}
  for _, item in ipairs(Util.Split(s or "", ",")) do
    local kind, target = item:match("^(%a+):(.+)$")
    if not kind then kind, target = "plugin", item end
    out[#out + 1] = { kind = kind, target = Util.Trim(target) }
  end
  return out
end

-- Build a manifest from a field getter: get("Id") returns the X-Keystone-Id value.
-- Returns nil when the addon is not a Keystone addon.
function Manifest.Build(addonName, get, addonVersion)
  local role = get("Role")
  local id = get("Id")
  if not id and not role then return nil end
  local m = { addon = addonName, errors = {} }
  m.role = role and Util.Trim(role):lower() or "plugin"
  if not Manifest.ROLES[m.role] then
    m.errors[#m.errors + 1] = "unknown X-Keystone-Role '" .. m.role .. "'"
  end
  m.id = id and Util.Trim(id) or addonName
  if not m.id:match("^%a[%w%._%-]*$") then
    m.errors[#m.errors + 1] = "invalid X-Keystone-Id '" .. m.id .. "'"
  end
  m.version = get("Version") or addonVersion or "0.0.0"
  if not Semver.Parse(m.version) then
    m.errors[#m.errors + 1] = "unparseable version '" .. tostring(m.version) .. "'"
  end
  m.api = get("Api")
  if m.api and not Semver.IsValidRange(m.api) then
    m.errors[#m.errors + 1] = "invalid X-Keystone-Api range '" .. m.api .. "'"
  end
  m.provides = Manifest.ParseCapList(get("Provides"))
  for _, p in ipairs(m.provides) do
    p.spec = p.spec or "1"
    if not Semver.Parse(p.spec) then
      m.errors[#m.errors + 1] = "provided capability " .. p.name .. " has invalid version '" .. p.spec .. "'"
    end
  end
  m.requires = Manifest.ParseCapList(get("Requires"))
  m.optional = Manifest.ParseCapList(get("Optional"))
  for _, list in ipairs({ m.requires, m.optional }) do
    for _, r in ipairs(list) do
      if r.spec and not Semver.IsValidRange(r.spec) then
        m.errors[#m.errors + 1] = "capability " .. r.name .. " has invalid range '" .. r.spec .. "'"
      end
    end
  end
  m.conflicts = Manifest.ParseConflicts(get("Conflicts"))
  m.priority = tonumber(get("Priority") or "") or 50
  m.category = get("Category") or "General"
  -- X-Keystone-Slash: the word of /ks <word>, which opens the plugin's page (UI/Slash.lua handles it).
  local slash = get("Slash")
  if slash then
    slash = Util.Trim(slash):lower()
    if slash:match("^%a[%w%-]*$") then m.slash = slash
    else m.errors[#m.errors + 1] = "invalid X-Keystone-Slash '" .. slash .. "' (one word of letters, digits and -)" end
  end
  return m
end

local LOADABLE_REASONS = { DEMAND_LOADED = true }

-- Scan every installed addon. `compat` supplies the WoW addon API (see Core/Compat.lua).
function Manifest.Scan(compat)
  local list = {}
  local player = compat.PlayerName()
  for i = 1, compat.GetNumAddOns() do
    local name, title, _, _, reason = compat.GetAddOnInfo(i)
    if name then
      local a = {
        index = i,
        name = name,
        title = title and title:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") or name,
        reason = reason,
        loaded = compat.IsAddOnLoaded(name) and true or false,
        lod = compat.IsAddOnLoadOnDemand(name) and true or false,
        enabled = (compat.GetAddOnEnableState(name, player) or 0) > 0,
        version = compat.GetAddOnMetadata(name, "Version"),
      }
      a.available = a.enabled and (a.loaded or reason == nil or LOADABLE_REASONS[reason] == true)
      a.manifest = Manifest.Build(name, function(field)
        local v = compat.GetAddOnMetadata(name, Manifest.PREFIX .. field)
        if v == "" then return nil end
        return v
      end, a.version)
      list[#list + 1] = a
    end
  end
  return list
end

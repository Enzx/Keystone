-- Keystone: import/export strings for profiles, layouts, presets and settings.
-- Data only: a strict serializer and parser (never load/loadstring), DEFLATE compression, printable encoding
-- and a checksum. A schema drops anything it does not recognise, so a shared string can change values but
-- never run code. The pure part (no WoW API) is covered by Keystone_Dev/Specs/Share.lua offline.
local _, ns = ...
local Util = ns.Util
local Share = {}
ns.Share = Share

local PREFIX = "!KS1!"
Share.PREFIX = PREFIX
Share.VERSION = 1
-- input: pasted characters; depth/nodes/str bound the parser so a hostile string can't stall the client.
Share.LIMITS = { input = 131072, depth = 12, nodes = 50000, str = 4096 }
local LIMITS = Share.LIMITS

-- Parts the user can pick; each maps to profile keys.
Share.PARTS = {
  { id = "appearance", label = "Appearance", keys = { "ui" } },
  { id = "elements", label = "Element styles", keys = { "elements" } },
  { id = "layout", label = "Panel positions", keys = { "layout" } },
  { id = "presets", label = "Layout presets", keys = { "layoutPresets" } },
  { id = "settings", label = "Plugin settings", keys = { "settings" } },
  { id = "plugins", label = "Plugins, providers and skins", keys = { "plugins", "pins", "skins", "adapterFeatures" } },
  { id = "addons", label = "Third-party addon choices", keys = { "thirdParty" } },
}
local PART_BY_ID = {}
for _, p in ipairs(Share.PARTS) do PART_BY_ID[p.id] = p end
Share.PART_BY_ID = PART_BY_ID

local function deflate()
  return (LibStub and LibStub("LibDeflate", true)) or LibDeflate
end

-- Serializer ---------------------------------------------------------------------------------------------
-- T / F            booleans
-- N<number>;       finite numbers
-- S<len>:<bytes>   strings
-- { key value ... } tables (string or number keys, sorted so output is stable)
local function keyLess(a, b)
  local ta, tb = type(a), type(b)
  if ta ~= tb then return ta == "number" end
  return a < b
end

local function numberText(v)
  local s = string.format("%.14g", v)
  if tonumber(s) ~= v then s = string.format("%.17g", v) end
  return s
end

local function write(v, out, depth, seen)
  local t = type(v)
  if t == "boolean" then
    out[#out + 1] = v and "T" or "F"
  elseif t == "number" then
    if v ~= v or v == math.huge or v == -math.huge then error("number out of range", 0) end
    out[#out + 1] = "N" .. numberText(v) .. ";"
  elseif t == "string" then
    out[#out + 1] = "S" .. #v .. ":" .. v
  elseif t == "table" then
    if depth >= LIMITS.depth then error("too deeply nested", 0) end
    if seen[v] then error("a table appears twice", 0) end
    seen[v] = true
    local keys = {}
    for k in pairs(v) do
      local tk = type(k)
      if tk ~= "string" and tk ~= "number" then error("unsupported key type " .. tk, 0) end
      keys[#keys + 1] = k
    end
    table.sort(keys, keyLess)
    out[#out + 1] = "{"
    for _, k in ipairs(keys) do
      write(k, out, depth + 1, seen)
      write(v[k], out, depth + 1, seen)
    end
    out[#out + 1] = "}"
    seen[v] = nil
  else
    error("cannot export a " .. t, 0)
  end
end

function Share.Serialize(v)
  local out = {}
  write(v, out, 0, {})
  return table.concat(out)
end

-- Returns value or nil, message.
function Share.Deserialize(s)
  if type(s) ~= "string" then return nil, "not a string" end
  local pos, nodes, n = 1, 0, #s
  local function fail(msg) error(("%s at byte %d"):format(msg, pos), 0) end
  local readValue
  readValue = function(depth)
    nodes = nodes + 1
    if nodes > LIMITS.nodes then fail("too many values") end
    local c = s:sub(pos, pos)
    if c == "T" then
      pos = pos + 1
      return true
    elseif c == "F" then
      pos = pos + 1
      return false
    elseif c == "N" then
      local e = s:find(";", pos + 1, true)
      if not e or e - pos > 32 then fail("bad number") end
      local num = tonumber(s:sub(pos + 1, e - 1))
      if not num or num ~= num or num == math.huge or num == -math.huge then fail("bad number") end
      pos = e + 1
      return num
    elseif c == "S" then
      local lenStr = s:match("^(%d+):", pos + 1)
      if not lenStr or #lenStr > 7 then fail("bad string") end
      local len = tonumber(lenStr)
      if len > LIMITS.str then fail("string too long") end
      local start = pos + #lenStr + 2
      if start + len - 1 > n then fail("truncated string") end
      pos = start + len
      return s:sub(start, start + len - 1)
    elseif c == "{" then
      if depth >= LIMITS.depth then fail("too deeply nested") end
      pos = pos + 1
      local t = {}
      while true do
        if pos > n then fail("unterminated table") end
        if s:sub(pos, pos) == "}" then
          pos = pos + 1
          return t
        end
        local k = readValue(depth + 1)
        local tk = type(k)
        if tk ~= "string" and tk ~= "number" then fail("bad key") end
        if t[k] ~= nil then fail("duplicate key") end
        t[k] = readValue(depth + 1)
      end
    end
    if c == "" then fail("unexpected end") end
    fail("unexpected '" .. c .. "'")
  end
  local ok, res = pcall(function()
    local v = readValue(0)
    if pos <= n then fail("trailing data") end
    return v
  end)
  if not ok then return nil, res end
  return res
end

-- Envelope -------------------------------------------------------------------------------------------------
function Share.Encode(payload)
  local LD = deflate()
  if not LD then return nil, "LibDeflate is missing" end
  local ok, body = pcall(Share.Serialize, payload)
  if not ok then return nil, body end
  local comp = LD:CompressDeflate(Util.Hash(body) .. body, { level = 9 })
  return PREFIX .. LD:EncodeForPrint(comp)
end

-- Returns the payload table or nil, message.
function Share.Decode(str)
  if type(str) ~= "string" then return nil, "nothing to read" end
  str = str:gsub("%s+", "") -- pasted text may be wrapped; the encoded alphabet has no whitespace
  if str == "" then return nil, "nothing to read" end
  if #str > LIMITS.input then return nil, "too long to be a Keystone string" end
  if str:sub(1, #PREFIX) ~= PREFIX then
    if str:match("^!KS%d+!") then return nil, "made by a newer Keystone; update to import it" end
    return nil, "not a Keystone string (it should start with " .. PREFIX .. ")"
  end
  local LD = deflate()
  if not LD then return nil, "LibDeflate is missing" end
  local comp = LD:DecodeForPrint(str:sub(#PREFIX + 1))
  local raw = comp and LD:DecompressDeflate(comp)
  if not raw or #raw < 8 then return nil, "the string is damaged or incomplete" end
  local sum, body = raw:sub(1, 8), raw:sub(9)
  if Util.Hash(body) ~= sum then return nil, "the string is damaged (checksum mismatch)" end
  local payload, err = Share.Deserialize(body)
  if not payload then return nil, "the string is damaged (" .. tostring(err) .. ")" end
  if type(payload) ~= "table" or type(payload.parts) ~= "table" then return nil, "not a Keystone export" end
  if payload.v ~= Share.VERSION then return nil, "unsupported export version " .. tostring(payload.v) end
  return payload
end

-- Schema ------------------------------------------------------------------------------------------------------
-- A check is fn(value, path, warn) -> ok, cleaned | false, message. Containers warn and drop bad children.
local V = {}
Share.V = V

local ID = "^[%w][%w%._%-]*$"
local KEY = "^[%a_][%w_]*$"

local function join(p, k) return p == "" and tostring(k) or (p .. "." .. tostring(k)) end

function V.bool()
  return function(v)
    if type(v) == "boolean" then return true, v end
    return false, "expected true/false"
  end
end

function V.falseOnly()
  return function(v)
    if v == false then return true, false end
    return false, "expected false"
  end
end

function V.num(lo, hi)
  return function(v)
    if type(v) ~= "number" then return false, "expected a number" end
    if v < lo or v > hi then return false, ("outside %s..%s"):format(lo, hi) end
    return true, v
  end
end

-- Plain text without control characters or '|' (WoW escape sequences).
function V.str(max, pattern)
  return function(v)
    if type(v) ~= "string" then return false, "expected text" end
    if #v == 0 or #v > max then return false, "length must be 1.." .. max end
    if v:find("[%c|]") then return false, "contains control characters or '|'" end
    if pattern and not v:find(pattern) then return false, "not a valid name" end
    return true, v
  end
end

function V.enum(list)
  local set = {}
  for _, x in ipairs(list) do set[x] = true end
  return function(v)
    if set[v] then return true, v end
    return false, "not one of " .. table.concat(list, ", ")
  end
end

function V.hex()
  return function(v)
    if not Util.IsHex(v) then return false, "expected a hex color like 5B8CFF" end
    return true, (v:gsub("#", ""):upper())
  end
end

-- Option values are checked against the plugin's option schema at import time (Share:CheckSettings).
function V.scalar(max)
  return function(v)
    local t = type(v)
    if t == "boolean" then return true, v end
    if t == "number" then return true, v end
    if t == "string" then
      if #v > max then return false, "text longer than " .. max end
      return true, v
    end
    return false, "expected a single value"
  end
end

function V.record(fields)
  return function(v, p, warn)
    if type(v) ~= "table" then return false, "expected a group of values" end
    local out = {}
    for k, val in pairs(v) do
      local check = type(k) == "string" and fields[k]
      if not check then
        warn(join(p, k), "unknown field, ignored")
      else
        local ok, res = check(val, join(p, k), warn)
        if ok then out[k] = res else warn(join(p, k), res) end
      end
    end
    return true, out
  end
end

function V.map(keyCheck, valueCheck, maxEntries)
  return function(v, p, warn)
    if type(v) ~= "table" then return false, "expected a list" end
    local out, count = {}, 0
    for _, k in ipairs(Util.SortedKeys(v)) do
      local okKey, keyMsg = keyCheck(k)
      if not okKey then
        warn(join(p, k), "bad name: " .. tostring(keyMsg))
      elseif count >= maxEntries then
        warn(p, "more than " .. maxEntries .. " entries, the rest ignored")
        break
      else
        local ok, res = valueCheck(v[k], join(p, k), warn)
        if ok then
          out[k] = res
          count = count + 1
        else
          warn(join(p, k), res)
        end
      end
    end
    return true, out
  end
end

-- Panel art: false (none) or { atlas } / { file = Interface path or fileID, coords = 8 numbers }, plus a name.
function V.art()
  local nameCheck = V.str(64)
  return function(v, p, warn)
    if v == false then return true, false end
    if type(v) ~= "table" then return false, "expected panel art or false" end
    local out = {}
    if v.atlas ~= nil then
      if type(v.atlas) ~= "string" or #v.atlas > 128 or not v.atlas:find("^[%w_%-%.!:]+$") then return false, "bad atlas name" end
      out.atlas = v.atlas
    elseif type(v.file) == "number" then
      if v.file < 1 or v.file ~= math.floor(v.file) then return false, "bad file id" end
      out.file = v.file
    elseif type(v.file) == "string" then
      if #v.file > 200 or not v.file:find("^[Ii][Nn][Tt][Ee][Rr][Ff][Aa][Cc][Ee][\\/][%w_%-\\/%.]+$") then return false, "file must be an Interface\\ path" end
      out.file = v.file
    else
      return false, "needs an atlas or a file"
    end
    if v.coords ~= nil and out.file then
      local c = v.coords
      local ok = type(c) == "table" and #c == 8
      for i = 1, 8 do ok = ok and type(c[i]) == "number" and c[i] >= -1 and c[i] <= 2 end
      if ok then out.coords = { c[1], c[2], c[3], c[4], c[5], c[6], c[7], c[8] } else warn(p .. ".coords", "ignored (expected 8 numbers)") end
    end
    if v.name ~= nil then
      local ok, n = nameCheck(v.name)
      if ok then out.name = n else warn(p .. ".name", n) end
    end
    return true, out
  end
end

local POINTS = { "CENTER", "TOP", "BOTTOM", "LEFT", "RIGHT", "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }
local id64 = V.str(64, ID)
local key64 = V.str(64, KEY)
local name64 = V.str(64)
local position = V.record({
  point = V.enum(POINTS), relPoint = V.enum(POINTS), rel = id64,
  x = V.num(-8192, 8192), y = V.num(-8192, 8192), w = V.num(1, 8192), h = V.num(1, 8192), scale = V.num(0.25, 4),
})
local layout = V.map(id64, position, 500)

Share.SCHEMA = {
  ui = V.record({
    theme = name64,
    accentMode = V.enum({ "theme", "class", "custom" }),
    accent = V.hex(),
    density = V.enum({ "comfortable", "compact" }),
    intensity = V.enum({ "off", "subtle", "normal", "expressive" }),
    alpha = V.num(0.5, 1),
    fontScale = V.num(0.8, 1.4),
    reducedMotion = V.bool(), sound = V.bool(), colorblind = V.bool(),
    -- LibSharedMedia names; a name that isn't installed here falls back to the theme's choice.
    panelBackground = name64, panelBorder = name64, statusbar = name64, font = name64,
    panelArt = V.art(),
    window = V.enum({ "blizzard", "plain" }),
    controls = V.enum({ "blizzard", "keystone" }),
    textStyle = V.enum({ "none", "outline", "thick", "shadow", "outlineShadow" }),
    -- Collapsed or opened sections of each plugin's settings page: plugin id -> section label -> true/false.
    sections = V.map(id64, V.map(name64, V.bool(), 100), 200),
  }),
  -- Element styles (UI/Elements.lua): panel id -> look key and the element's own media. A look the element doesn't
  -- offer, or media that isn't installed here, is drawn as the theme's.
  elements = V.map(id64, V.record({
    look = V.str(32, KEY),
    advanced = V.record({ statusbar = name64, font = name64, background = name64, border = name64 }),
  }), 500),
  layout = layout,
  layoutPresets = V.map(V.str(32), V.record({ layout = layout, saved = V.num(0, 2 ^ 40) }), 50),
  settings = V.map(id64, V.map(key64, V.scalar(LIMITS.str), 500), 200),
  plugins = V.map(id64, V.falseOnly(), 500),
  pins = V.map(id64, id64, 200),
  skins = V.map(id64, V.falseOnly(), 200),
  adapterFeatures = V.map(id64, V.map(name64, V.bool(), 200), 200),
  thirdParty = V.map(name64, V.bool(), 500),
}

-- parts: payload.parts. Returns clean parts and a list of "path: message" warnings.
function Share.Sanitize(parts)
  local warnings = {}
  local function warn(p, msg) warnings[#warnings + 1] = p .. ": " .. tostring(msg) end
  local out = {}
  for _, partId in ipairs(Util.SortedKeys(parts)) do
    local part, data = PART_BY_ID[partId], parts[partId]
    if not part then
      warn(tostring(partId), "unknown part, ignored")
    elseif type(data) ~= "table" then
      warn(partId, "expected a group of values")
    else
      local clean = {}
      for _, key in ipairs(part.keys) do
        if data[key] ~= nil then
          local ok, res = Share.SCHEMA[key](data[key], key, warn)
          if ok then clean[key] = res else warn(key, res) end
        end
      end
      for k in pairs(data) do
        if Util.IndexOf(part.keys, k) == nil then warn(join(partId, k), "unknown field, ignored") end
      end
      out[partId] = clean
    end
  end
  return out, warnings
end

-- Decode + sanitize. Returns { parts, meta, warnings, present = { partId... } } or nil, message.
function Share.Read(str)
  local payload, err = Share.Decode(str)
  if not payload then return nil, err end
  local parts, warnings = Share.Sanitize(payload.parts)
  local present = {}
  for _, p in ipairs(Share.PARTS) do
    if parts[p.id] then present[#present + 1] = p.id end
  end
  if #present == 0 then return nil, "the string contains nothing Keystone can import" end
  local meta = type(payload.meta) == "table" and payload.meta or {}
  return {
    parts = parts, warnings = warnings, present = present,
    meta = { keystone = type(meta.keystone) == "string" and meta.keystone:sub(1, 16) or nil,
      created = type(meta.created) == "number" and meta.created or nil },
  }
end

-- Collect / diff / apply (pure: they take the profile table) --------------------------------------------------
-- selected: set { partId = true }. meta: { keystone = version, created = time }.
function Share.Collect(profile, selected, meta)
  local parts = {}
  for _, p in ipairs(Share.PARTS) do
    if selected[p.id] then
      local data = {}
      for _, key in ipairs(p.keys) do data[key] = Util.DeepCopy(profile[key] or {}) end
      parts[p.id] = data
    end
  end
  return { v = Share.VERSION, meta = meta or {}, parts = parts }
end

local function flatten(v, prefix, out)
  if type(v) == "table" then
    for k, x in pairs(v) do flatten(x, join(prefix, k), out) end
  elseif v ~= nil then
    out[prefix] = v
  end
  return out
end

-- What a profile key would become: the incoming table with profile defaults filled in.
function Share.Effective(key, incoming, defaults)
  local v = Util.DeepCopy(incoming or {})
  if defaults and type(defaults[key]) == "table" then Util.MergeDefaults(v, defaults[key]) end
  return v
end

-- Returns a sorted list of { path, old, new } for the selected parts.
function Share.Diff(profile, parts, selected, defaults)
  local changes = {}
  for _, p in ipairs(Share.PARTS) do
    if selected[p.id] and parts[p.id] then
      for _, key in ipairs(p.keys) do
        local old = flatten(profile[key], key, {})
        local new = flatten(Share.Effective(key, parts[p.id][key], defaults), key, {})
        local paths = {}
        for path in pairs(old) do paths[path] = true end
        for path in pairs(new) do paths[path] = true end
        for path in pairs(paths) do
          if old[path] ~= new[path] then changes[#changes + 1] = { path = path, old = old[path], new = new[path] } end
        end
      end
    end
  end
  table.sort(changes, function(a, b) return a.path < b.path end)
  return changes
end

-- Replaces each selected part's keys. Returns an undo snapshot for Share.Restore.
function Share.Apply(profile, parts, selected, defaults)
  local snapshot = {}
  for _, p in ipairs(Share.PARTS) do
    if selected[p.id] and parts[p.id] then
      for _, key in ipairs(p.keys) do
        snapshot[key] = profile[key]
        profile[key] = Share.Effective(key, parts[p.id][key], defaults)
      end
    end
  end
  return snapshot
end

function Share.Restore(profile, snapshot)
  for key, v in pairs(snapshot) do profile[key] = v end
end

function Share.FormatValue(v)
  if v == nil then return "-" end
  if type(v) == "string" then
    if #v > 40 then v = v:sub(1, 37) .. "..." end
    return '"' .. v .. '"'
  end
  if type(v) == "number" then return numberText(v) end
  return tostring(v)
end

-- In-game glue (needs Storage, Settings, Theme, Layout, Lifecycle) ------------------------------------------------
function Share:Export(selected)
  return Share.Encode(Share.Collect(ns.Storage.profile, selected, { keystone = ns.VERSION, created = time() }))
end

-- Checks imported option values against each loaded plugin's option schema; normalizes or drops them.
-- Settings of plugins that are not loaded are kept and checked when the plugin loads (Settings:SanitizeStored).
function Share:CheckSettings(result)
  local part = result.parts.settings
  local settings = part and part.settings
  if not settings then return end
  local Settings = ns.Settings
  for id, values in pairs(settings) do
    if Settings:Options(id) then
      for key, value in pairs(values) do
        local opt = Settings:Find(id, key)
        local path = "settings." .. id .. "." .. key
        if not opt then
          values[key] = nil
          result.warnings[#result.warnings + 1] = path .. ": unknown setting, ignored"
        elseif (opt.scope or "profile") ~= "profile" then
          values[key] = nil
          result.warnings[#result.warnings + 1] = path .. ": not a profile setting, ignored"
        else
          local ok, v = Settings:Check(opt, value)
          if ok then values[key] = v else
            values[key] = nil
            result.warnings[#result.warnings + 1] = path .. ": " .. tostring(v)
          end
        end
      end
    else
      result.warnings[#result.warnings + 1] = "settings." .. id .. ": plugin not loaded, checked when it loads"
    end
  end
end

function Share:ReadString(str)
  local result, err = Share.Read(str)
  if not result then return nil, err end
  self:CheckSettings(result)
  return result
end

-- Re-applies everything that depends on the replaced profile keys.
function Share:Refresh(keys, before)
  if keys.ui then ns.Theme:Changed() end
  if keys.layout then ns.Layout:ApplyAll() end
  if keys.elements then ns.Elements:ApplyAll() end
  if keys.settings then ns.Settings:NotifyAll(before.settings or {}) end
  if keys.skins then
    for id in pairs(ns.Registry.adapters) do
      local was = before.skins and before.skins[id] ~= false
      if was ~= (ns.Storage.profile.skins[id] ~= false) and ns.Lifecycle.active[id] then
        ns.Lifecycle:DisableNode(id, "skin toggled")
      end
    end
  end
  if keys.adapterFeatures then
    for id in pairs(ns.Lifecycle.active) do ns.Lifecycle:ApplyAdapterFeatures(id) end
  end
  if keys.plugins or keys.pins or keys.skins or keys.thirdParty then ns.Lifecycle:Rebuild() end
  if ns.Manager.frame and ns.Manager.frame:IsShown() then ns.Manager:Refresh() end
end

-- Applies the selected parts with an Undo toast. Returns the number of changed values.
function Share:Import(result, selected)
  if InCombatLockdown() and (selected.layout or selected.plugins) then
    return nil, "can't change layout or plugins in combat"
  end
  local profile, defaults = ns.Storage.profile, ns.Storage.PROFILE_DEFAULTS
  local changes = Share.Diff(profile, result.parts, selected, defaults)
  local snapshot = Share.Apply(profile, result.parts, selected, defaults)
  local keys, labels = {}, {}
  for key in pairs(snapshot) do keys[key] = true end
  for _, p in ipairs(Share.PARTS) do
    if selected[p.id] and result.parts[p.id] then labels[#labels + 1] = p.label end
  end
  self:Refresh(keys, snapshot)
  ns.Feedback:Toast({
    text = "Imported " .. table.concat(labels, ", "),
    sub = #changes == 1 and "1 value changed" or (#changes .. " values changed"),
    kind = "success",
    action = { label = "Undo", fn = function()
      local current = {}
      for key in pairs(snapshot) do current[key] = profile[key] end
      Share.Restore(profile, snapshot)
      Share:Refresh(keys, current)
    end },
  })
  return #changes
end

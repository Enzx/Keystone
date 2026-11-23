-- Keystone: semantic version parsing and range matching. Pure Lua.
-- Versions: "1", "1.2", "1.2.3", "v3.9.117", "241" (missing parts = 0, extra parts ignored).
-- Ranges:  "^1", "^1.2", "~1.2", ">=3.9 <4", "1.2.x"-style partials ("1.2" = >=1.2.0 <1.3.0),
--          "*" (anything), alternatives joined with "||".
local _, ns = ...
local Semver = {}
ns.Semver = Semver

local tonumber, type, tostring, ipairs = tonumber, type, tostring, ipairs

function Semver.Parse(s)
  if type(s) == "number" then s = tostring(s) end
  if type(s) ~= "string" then return nil end
  local body = s:match("^%s*[vV]?(%d[%d%.]*)")
  if not body then return nil end
  local a, b, c = body:match("^(%d+)%.?(%d*)%.?(%d*)")
  if not a then return nil end
  return { tonumber(a), tonumber(b) or 0, tonumber(c) or 0 }
end

function Semver.Compare(a, b)
  for i = 1, 3 do
    if a[i] ~= b[i] then return a[i] < b[i] and -1 or 1 end
  end
  return 0
end

function Semver.ToString(v)
  if not v then return "?" end
  return v[1] .. "." .. v[2] .. "." .. v[3]
end

local function countParts(ver)
  local body = ver:match("^[vV]?([%d%.]+)") or ""
  local _, dots = body:gsub("%.", "")
  return math.min(dots + 1, 3)
end

-- One comparator token -> list of {op, version} constraints, or nil on error.
local function compileToken(tok)
  if tok == "*" or tok == "x" or tok == "" then return {} end
  local op, ver = tok:match("^([%^~<>=]*)(.+)$")
  if not ver then return nil end
  ver = ver:gsub("%.[xX*]", "")
  local v = Semver.Parse(ver)
  if not v then return nil end
  local parts = countParts(ver)
  if op == "^" then
    local upper
    if v[1] > 0 or parts == 1 then upper = { v[1] + 1, 0, 0 }
    elseif v[2] > 0 or parts == 2 then upper = { 0, v[2] + 1, 0 }
    else upper = { 0, 0, v[3] + 1 } end
    return { { ">=", v }, { "<", upper } }
  elseif op == "~" then
    if parts == 1 then return { { ">=", v }, { "<", { v[1] + 1, 0, 0 } } } end
    return { { ">=", v }, { "<", { v[1], v[2] + 1, 0 } } }
  elseif op == "" or op == "=" then
    if parts == 1 then return { { ">=", v }, { "<", { v[1] + 1, 0, 0 } } } end
    if parts == 2 then return { { ">=", v }, { "<", { v[1], v[2] + 1, 0 } } } end
    return { { "=", v } }
  elseif op == ">=" or op == ">" or op == "<=" or op == "<" then
    return { { op, v } }
  end
  return nil
end

local cache = {}

-- Compile a range string. Returns compiled range or nil, error.
function Semver.CompileRange(range)
  if range == nil then return { {} } end
  if cache[range] then return cache[range] end
  local alts = {}
  for alt in (range .. "||"):gmatch("(.-)||") do
    alt = alt:gsub("([<>=~%^]+)%s+", "%1")
    local constraints = {}
    local any = false
    for tok in alt:gmatch("%S+") do
      any = true
      local c = compileToken(tok)
      if not c then return nil, "invalid version range '" .. range .. "'" end
      for _, x in ipairs(c) do constraints[#constraints + 1] = x end
    end
    if any or #alts == 0 then alts[#alts + 1] = constraints end
  end
  cache[range] = alts
  return alts
end

local function check(v, c)
  local cmp = Semver.Compare(v, c[2])
  local op = c[1]
  if op == "=" then return cmp == 0
  elseif op == ">=" then return cmp >= 0
  elseif op == ">" then return cmp > 0
  elseif op == "<=" then return cmp <= 0
  elseif op == "<" then return cmp < 0 end
  return false
end

-- Does `version` (string or parsed) satisfy `range`? nil/"" range = anything.
function Semver.Satisfies(version, range)
  if range == nil or range == "" or range == "*" then return true end
  local v = type(version) == "table" and version or Semver.Parse(version)
  if not v then return false end
  local alts = Semver.CompileRange(range)
  if not alts then return false end
  for _, constraints in ipairs(alts) do
    local ok = true
    for _, c in ipairs(constraints) do
      if not check(v, c) then ok = false break end
    end
    if ok then return true end
  end
  return false
end

function Semver.IsValidRange(range)
  return Semver.CompileRange(range) ~= nil
end

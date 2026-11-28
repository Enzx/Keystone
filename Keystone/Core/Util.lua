-- Keystone: small pure-Lua helpers. No WoW API at load time (unit-testable).
local _, ns = ...
local Util = {}
ns.Util = Util

local type, pairs, tostring, tonumber = type, pairs, tostring, tonumber
local sort = table.sort
local strgsub, strgmatch, strformat, strbyte = string.gsub, string.gmatch, string.format, string.byte

function Util.Trim(s)
  if type(s) ~= "string" then return "" end
  local r = strgsub(s, "^%s+", "")
  r = strgsub(r, "%s+$", "")
  return r
end

-- Split on a single plain separator character; trims parts, drops empty ones.
function Util.Split(s, sep)
  local out = {}
  if type(s) ~= "string" or s == "" then return out end
  for part in strgmatch(s, "([^" .. sep .. "]+)") do
    part = Util.Trim(part)
    if part ~= "" then out[#out + 1] = part end
  end
  return out
end

-- The 3x3 place picker's values (widget = "spots") in grid order: the eight outer cells and, when given, the element's
-- own middle cell: a value ("middle", "c", "default"; its text "Middle") or { value, text } ("The layout's own place").
-- A new list each call. K.Spots and W.SPOTS are this.
local SPOT_TEXT = {
  { "tl", "Top left" }, { "t", "Top" }, { "tr", "Top right" }, { "l", "Left" }, false, { "r", "Right" },
  { "bl", "Bottom left" }, { "b", "Bottom" }, { "br", "Bottom right" },
}
function Util.Spots(middle)
  local out = {}
  for _, cell in ipairs(SPOT_TEXT) do
    if cell then
      out[#out + 1] = { value = cell[1], text = cell[2] }
    elseif type(middle) == "table" and middle.value ~= nil then
      out[#out + 1] = { value = middle.value, text = middle.text or "Middle" }
    elseif middle ~= nil then
      out[#out + 1] = { value = middle, text = "Middle" }
    end
  end
  return out
end

function Util.Wipe(t)
  for k in pairs(t) do t[k] = nil end
  return t
end

function Util.DeepCopy(v, seen)
  if type(v) ~= "table" then return v end
  seen = seen or {}
  if seen[v] then return seen[v] end
  local out = {}
  seen[v] = out
  for k, val in pairs(v) do out[Util.DeepCopy(k, seen)] = Util.DeepCopy(val, seen) end
  return out
end

-- Copy keys from defaults that are missing in dst (recursively for sub-tables).
function Util.MergeDefaults(dst, defaults)
  if type(defaults) ~= "table" then return dst end
  for k, v in pairs(defaults) do
    if dst[k] == nil then
      dst[k] = Util.DeepCopy(v)
    elseif type(dst[k]) == "table" and type(v) == "table" then
      Util.MergeDefaults(dst[k], v)
    end
  end
  return dst
end

function Util.SortedKeys(t)
  local keys = {}
  for k in pairs(t or {}) do keys[#keys + 1] = k end
  sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  return keys
end

function Util.Count(t)
  local n = 0
  for _ in pairs(t or {}) do n = n + 1 end
  return n
end

function Util.IndexOf(list, value)
  for i = 1, #list do if list[i] == value then return i end end
  return nil
end

function Util.Clamp(v, lo, hi)
  if v < lo then return lo elseif v > hi then return hi end
  return v
end

function Util.Round(v, step)
  step = step or 1
  return math.floor(v / step + 0.5) * step
end

-- "#5B8CFF" / "5B8CFF" / "5B8CFFCC" -> r, g, b, a (0..1)
function Util.HexToRGB(hex)
  if type(hex) ~= "string" then return 1, 1, 1, 1 end
  hex = strgsub(hex, "^#", "")
  local r = tonumber(hex:sub(1, 2), 16) or 255
  local g = tonumber(hex:sub(3, 4), 16) or 255
  local b = tonumber(hex:sub(5, 6), 16) or 255
  local a = #hex >= 8 and (tonumber(hex:sub(7, 8), 16) or 255) or 255
  return r / 255, g / 255, b / 255, a / 255
end

function Util.RGBToHex(r, g, b)
  return strformat("%02X%02X%02X", Util.Round((r or 1) * 255), Util.Round((g or 1) * 255), Util.Round((b or 1) * 255))
end

function Util.IsHex(s)
  return type(s) == "string" and s:match("^#?%x%x%x%x%x%x$") ~= nil
end

-- Values the client hands back "secret" (unit data on WoW: Forever) raise as soon as Lua compares, computes on or
-- branches on them. IsSecret(v) is true for such a value: the client's own issecretvalue where it has one, else a
-- protected compare (a client without the function has no secrets, so nothing fails it). Readable(...) is true
-- when none of its arguments is secret (none at all counts as readable). Ask before using a value the game gave;
-- a secret one may still go to a widget (SetText, SetValue, SetStatusBarColor) as it is.
local clientIsSecret = issecretvalue
local function selfEqual(v) return v == v end

function Util.IsSecret(v)
  if clientIsSecret then return clientIsSecret(v) and true or false end
  return not pcall(selfEqual, v)
end

function Util.Readable(...)
  for i = 1, select("#", ...) do
    if Util.IsSecret((select(i, ...))) then return false end
  end
  return true
end

-- Stable 32-bit string hash (djb2 variant), for de-duplicating errors.
function Util.Hash(s)
  local h = 5381
  s = tostring(s)
  for i = 1, #s do
    h = (h * 33 + strbyte(s, i)) % 4294967296
  end
  return strformat("%08x", h)
end

-- Format.Number (Core/Format.lua) for any value, nil and text included: the default count format of UI/Feedback.lua.
function Util.FormatNumber(n) return ns.Format.Number(tonumber(n) or 0) end

-- Keystone: shared number, time and money formats (docs/DESIGN-LANGUAGE.md §5). Pure, so the offline specs
-- cover it. Plugins reach it as K.Format. Only plain numbers go in: values the client returns "secret" can't be
-- formatted here (hand those to a widget, or show Format.MISSING).
local _, ns = ...
local Format = {}
ns.Format = Format

Format.MISSING = "\226\128\148" -- em dash: unknown, or hidden by the game
Format.MINUS = "\226\136\146"   -- true minus sign for deltas
Format.COIN = { gold = "ffd700", silver = "c7c7cf", copper = "eda55f" }

local floor, abs = math.floor, math.abs

local function round(n) return floor(n + 0.5) end

local function grouped(n)
  local s = tostring(abs(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
  return s
end

-- 1,234,567 (rounded). Uses the game's own separators when it has BreakUpLargeNumbers.
function Format.Number(n)
  n = round(n)
  if BreakUpLargeNumbers then return BreakUpLargeNumbers(n) end
  return (n < 0 and "-" or "") .. grouped(n)
end

-- 987, 1.2K, 12.3K, 123K, 4.56M, 7.8B: three significant figures at most.
function Format.Short(n)
  local sign = n < 0 and "-" or ""
  n = abs(n)
  if n < 1000 then return sign .. tostring(round(n)) end
  for _, unit in ipairs({ { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }) do
    if n >= unit[1] then
      local v = n / unit[1]
      local text
      if v >= 100 then text = tostring(floor(v))
      elseif v >= 10 then text = ("%.1f"):format(floor(v * 10 + 1e-6) / 10)
      else text = ("%.2f"):format(floor(v * 100 + 1e-6) / 100) end
      if text:find("%.") then text = text:gsub("0+$", ""):gsub("%.$", "") end
      return sign .. text .. unit[2]
    end
  end
end

-- v on a 0-100 scale: 42%, 9.5% below 10, never "100%" before it is full. decimals: a fixed number of decimals
-- instead (progress bars: 42.3%), cut rather than rounded up.
function Format.Percent(v, decimals)
  if v >= 100 then return "100%" end
  if decimals then
    local scale = 10 ^ decimals
    return ("%." .. decimals .. "f%%"):format(floor(v * scale + 1e-6) / scale)
  end
  if v < 10 then
    local text = ("%.1f"):format(floor(v * 10 + 0.5) / 10):gsub("%.0$", "")
    return text .. "%"
  end
  return ("%d%%"):format(math.min(99, round(v)))
end

-- Text in a color: hex is six hex digits without "#" (Theme:Hex, a color setting), text a plain string. Returns
-- "|cffRRGGBBtext|r", for a font string or a tooltip line; the one way plugins color part of a text.
function Format.Color(hex, text) return "|cff" .. hex .. text .. "|r" end

-- +1,240 / −20. good and poor: hex colors to wrap the text in (optional).
function Format.Delta(n, good, poor)
  local text = (n < 0 and Format.MINUS or "+") .. Format.Number(abs(n))
  local hex = n < 0 and poor or (n > 0 and good) or nil
  return hex and Format.Color(hex, text) or text
end

-- 45s, 12m, 1h 05m, 2d 3h.
function Format.Duration(seconds)
  seconds = math.max(0, round(seconds))
  if seconds < 60 then return seconds .. "s" end
  local minutes = round(seconds / 60)
  if minutes < 60 then return minutes .. "m" end
  if minutes < 24 * 60 then return ("%dh %02dm"):format(floor(minutes / 60), minutes % 60) end
  local hours = round(minutes / 60)
  return ("%dd %dh"):format(floor(hours / 24), hours % 24)
end

-- 0:45, 12:05, 1:02:05.
function Format.Countdown(seconds)
  seconds = math.max(0, round(seconds))
  local h, m, s = floor(seconds / 3600), floor(seconds / 60) % 60, seconds % 60
  if h > 0 then return ("%d:%02d:%02d"):format(h, m, s) end
  return ("%d:%02d"):format(m, s)
end

-- Copper with colored g/s/c. short: the two largest units only.
function Format.Money(copper, short)
  copper = floor(copper or 0)
  local sign = copper < 0 and "-" or ""
  copper = abs(copper)
  local g, s, c = floor(copper / 10000), floor(copper / 100) % 100, copper % 100
  local parts = {}
  local function add(v, unit, color, padded)
    parts[#parts + 1] = (padded and ("%02d"):format(v) or tostring(v)) .. "|cff" .. color .. unit .. "|r"
  end
  if g > 0 then
    parts[#parts + 1] = grouped(g) .. "|cff" .. Format.COIN.gold .. "g|r"
    add(s, "s", Format.COIN.silver, true)
    if not short then add(c, "c", Format.COIN.copper, true) end
  elseif s > 0 then
    add(s, "s", Format.COIN.silver)
    add(c, "c", Format.COIN.copper, true)
  else
    add(c, "c", Format.COIN.copper)
  end
  return sign .. table.concat(parts, " ")
end

-- 14:05, or 2:05 / 2:05 PM with use24 false (ampm: add the suffix).
function Format.Clock(h, m, use24, ampm)
  if use24 then return ("%02d:%02d"):format(h, m) end
  local h12 = h % 12
  if h12 == 0 then h12 = 12 end
  return ("%d:%02d"):format(h12, m) .. (ampm and (h < 12 and " AM" or " PM") or "")
end

-- An estimate: ~12.
function Format.Approx(text) return "~" .. tostring(text) end

-- A place on a zone map (x, y from 0 to 1, as the game gives them) in percent with a number of decimals (0 to 2,
-- default 1): "45.2, 67.8". nil when either isn't a number (unknown, or hidden by the game).
local COORDS = { [0] = "%.0f, %.0f", [1] = "%.1f, %.1f", [2] = "%.2f, %.2f" }
function Format.Coords(x, y, decimals)
  if type(x) ~= "number" or type(y) ~= "number" then return nil end
  return (COORDS[decimals] or COORDS[1]):format(x * 100, y * 100)
end

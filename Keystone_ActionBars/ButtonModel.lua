-- Keystone_ActionBars: the pure part of the looks, texts and keys (docs/ACTIONBARS.md §4.4.2, §4.4.3, §4.7). No game
-- API: the specs run it in LuaJIT (Keystone/tests/specs/ActionBarsButtons.lua). A key press as a binding chord, a
-- binding as Keystone's short key name, the binding a button answers, what each look shows, hides and crops, the
-- text blocks as LibActionButton's text config, and the override bindings to set for the game's binding names.
local _, ns = ...
local ButtonModel = {}
ns.ButtonModel = ButtonModel
local Model = ns.Model -- loaded before this file (TOC order)

-- Key chords (§4.7.2) -------------------------------------------------------------------------------------------------
-- Keys that are only modifiers (pressed alone they bind nothing), and what can't be bound from the binding mode: the
-- left and right mouse buttons click the buttons themselves.
local MODIFIERS = { LSHIFT = true, RSHIFT = true, SHIFT = true, LCTRL = true, RCTRL = true, CTRL = true, LALT = true,
  RALT = true, ALT = true, LMETA = true, RMETA = true, META = true }
local REFUSED = { UNKNOWN = true, LEFTBUTTON = true, RIGHTBUTTON = true, BUTTON1 = true, BUTTON2 = true }

-- The binding chord for a key, a mouse button or the wheel pressed with the modifiers held: "ALT-CTRL-SHIFT-" in that
-- order before the key. key: a key name as OnKeyDown gives it ("F", "NUMPAD1", "ESCAPE"), a mouse button as
-- OnMouseDown gives it ("MiddleButton", "Button4") or "MOUSEWHEELUP" / "MOUSEWHEELDOWN". nil for a modifier alone,
-- UNKNOWN, and the left and right mouse buttons.
function ButtonModel.KeyChord(key, alt, ctrl, shift)
  if type(key) ~= "string" or key == "" then return nil end
  local k = key:upper()
  if MODIFIERS[k] or REFUSED[k] then return nil end
  if k == "MIDDLEBUTTON" then k = "BUTTON3" end
  return (alt and "ALT-" or "") .. (ctrl and "CTRL-" or "") .. (shift and "SHIFT-" or "") .. k
end

-- Short key names (§4.7.4) --------------------------------------------------------------------------------------------
local SHORT = {
  MOUSEWHEELUP = "WU", MOUSEWHEELDOWN = "WD",
  NUMPADPLUS = "N+", NUMPADMINUS = "N-", NUMPADMULTIPLY = "N*", NUMPADDIVIDE = "N/", NUMPADDECIMAL = "N.",
  SPACE = "Sp", BACKSPACE = "Bs", ENTER = "Ent", TAB = "Tab", ESCAPE = "Esc", INSERT = "Ins", DELETE = "Del",
  HOME = "Hm", END = "End", PAGEUP = "PU", PAGEDOWN = "PD", UP = "Up", DOWN = "Dn", LEFT = "Lt", RIGHT = "Rt",
  CAPSLOCK = "Cap",
}
local MOD_LETTERS = { { "ALT-", "a" }, { "CTRL-", "c" }, { "SHIFT-", "s" }, { "META-", "m" } }

-- Keystone's short name for a binding: the modifiers as small letters before the key, in the order a, c, s ("SHIFT-1"
-- -> "s1", "CTRL-SHIFT-Q" -> "csQ", "ALT-BUTTON3" -> "aM3"); mouse buttons from the third on as M3, M4...; the wheel,
-- the number pad and the long key names shortened; anything else as the game names it. nil for nothing.
function ButtonModel.ShortKey(binding)
  if type(binding) ~= "string" or binding == "" then return nil end
  local rest, held = binding:upper(), {}
  local found = true
  while found do
    found = false
    for i, m in ipairs(MOD_LETTERS) do
      -- A key that is "-" itself ("SHIFT--") keeps its dash.
      if #rest > #m[1] and rest:sub(1, #m[1]) == m[1] then
        rest = rest:sub(#m[1] + 1)
        held[i] = true
        found = true
      end
    end
  end
  -- The letters in a, c, s order whatever order the binding wrote them in.
  local mods = ""
  for i, m in ipairs(MOD_LETTERS) do
    if held[i] then mods = mods .. m[2] end
  end
  local key = SHORT[rest]
  if not key then
    local n = rest:match("^BUTTON(%d+)$")
    if n and tonumber(n) >= 3 then key = "M" .. n end
  end
  if not key then
    local n = rest:match("^NUMPAD(%d)$")
    if n then key = "N" .. n end
  end
  return mods .. (key or rest)
end

-- Readable key text for a toast when the game's own (GetBindingText) isn't there: "SHIFT-F" -> "Shift-F".
function ButtonModel.KeyText(chord)
  if type(chord) ~= "string" then return "" end
  return (chord:gsub("ALT%-", "Alt-"):gsub("CTRL%-", "Ctrl-"):gsub("SHIFT%-", "Shift-"))
end

-- Bindings (§4.7.1) ---------------------------------------------------------------------------------------------------
-- The game's binding names of the bars that have one besides the action bars (Model.BARS has theirs).
ButtonModel.GAME_BINDINGS = { pet = "BONUSACTIONBUTTON%d", stance = "SHAPESHIFTBUTTON%d" }

-- The binding a button answers: the game's name for Bars 1-8, the pet and the stance bar ("MULTIACTIONBAR1BUTTON5",
-- "BONUSACTIONBUTTON3"), else Keystone's CLICK binding of the button frame ("CLICK KeystoneActionButton13:Keybind"):
-- Bar 1 page 2, the class bars and the totem bar.
function ButtonModel.BindingTarget(barId, index, buttonName)
  local def = Model and Model.Def(barId)
  if def and def.action then
    local name = Model.Binding(def, index)
    if name then return name end
  else
    local fmt = ButtonModel.GAME_BINDINGS[barId]
    if fmt then return fmt:format(index) end
  end
  if type(buttonName) ~= "string" then return nil end
  return "CLICK " .. buttonName .. ":Keybind"
end

-- A CLICK binding's frame name and mouse button ("CLICK KeystoneActionButton13:Keybind" -> name, "Keybind"); nil for
-- a game binding name.
function ButtonModel.ClickParts(target)
  if type(target) ~= "string" then return nil end
  local name, button = target:match("^CLICK (.+):([^:]+)$")
  if name then return name, button end
  return nil
end
function ButtonModel.IsClick(target) return ButtonModel.ClickParts(target) ~= nil end

-- The override bindings to set (§4.7.1): each button answering a game binding name gets that name's keys. list: {
-- { name = button frame name, click = mouse button or nil, keys = { key, ... } } }. Returns the plan (a list of
-- { key, name, click }, by key; a key once, the first button that asked for it) and its signature, so the bindings are
-- set again only when they changed.
function ButtonModel.OverridePlan(list)
  local plan, seen = {}, {}
  for _, e in ipairs(list or {}) do
    if type(e.name) == "string" then
      for _, key in ipairs(e.keys or {}) do
        if type(key) == "string" and key ~= "" and not seen[key] then
          seen[key] = true
          plan[#plan + 1] = { key = key, name = e.name, click = e.click }
        end
      end
    end
  end
  table.sort(plan, function(a, b) return a.key < b.key end)
  local parts = {}
  for i, p in ipairs(plan) do parts[i] = p.key .. "=" .. p.name .. ":" .. tostring(p.click) end
  return plan, table.concat(parts, ";")
end

-- The binding mode's toast: "F: Bar 2, button 5 (was Target nearest enemy)".
function ButtonModel.BindToast(keyText, label, was)
  local text = tostring(keyText) .. ": " .. tostring(label)
  if type(was) == "string" and was ~= "" then text = text .. " (was " .. was .. ")" end
  return text
end

-- Looks (§4.4.2) ------------------------------------------------------------------------------------------------------
ButtonModel.CROP = 0.08 -- the icon's cut edge in the cropped looks (0.08-0.92)

-- What a look draws on a button. look: nil (Match theme), "blizzard", "bronze", "minimal", "masque" (or anything, read
-- as Match theme). opts: themeBlizzard (the theme's bars wear the game's art: Match theme does too), hasArt (the
-- client has the game's button art), grid (empty buttons shown), masque (Masque is loaded). Returns:
--   look    the look in effect: "theme", "blizzard", "bronze", "minimal" or "masque"
--   game    the template's own art as it is (frame, slot, mask, highlight, pushed and checked art); the rest is unused
--   masque  Masque skins the button; Keystone draws nothing
--   crop    the icon's cut edge (0: the whole icon)
--   mask    the template's rounded icon mask stays on
--   edge    "theme" (1 px in the theme's border color), "bronze" (the bronze rings) or nil
--   inset   the icon's inset from the button's edge, in screen pixels
--   slot    what an empty slot shows: "theme" (the theme's surface), "bronze" (the dark track), "faint" or "none"
--   states  "accent": highlight, checked and pushed in the theme's accent; "game": the template's
function ButtonModel.LookParts(look, opts)
  opts = opts or {}
  local function theme()
    if opts.themeBlizzard and opts.hasArt then
      return { look = "theme", game = true, crop = 0, mask = true, inset = 0, slot = "game", states = "game" }
    end
    return { look = "theme", game = false, crop = ButtonModel.CROP, mask = false, edge = "theme", inset = 1,
      slot = "theme", states = "accent" }
  end
  if look == "blizzard" then
    if not opts.hasArt then return theme() end
    return { look = "blizzard", game = true, crop = 0, mask = true, inset = 0, slot = "game", states = "game" }
  elseif look == "bronze" then
    return { look = "bronze", game = false, crop = ButtonModel.CROP, mask = false, edge = "bronze", inset = 4,
      slot = "bronze", states = "accent" }
  elseif look == "minimal" then
    return { look = "minimal", game = false, crop = ButtonModel.CROP, mask = false, inset = 0,
      slot = opts.grid and "faint" or "none", states = "accent" }
  elseif look == "masque" then
    if not opts.masque then return theme() end
    return { look = "masque", game = false, masque = true, crop = 0, mask = true, inset = 0, slot = "none",
      states = "game" }
  end
  return theme()
end

-- Texts (§4.4.3) ------------------------------------------------------------------------------------------------------
-- A text's small step in from the button's edge at its anchor (button units), so a corner text sits inside the frame.
local IN_X, IN_Y = 2, 3
function ButtonModel.TextOffset(point)
  point = point or "CENTER"
  local x = point:find("LEFT") and IN_X or (point:find("RIGHT") and -IN_X or 0)
  local y = point:find("TOP") and -IN_Y or (point:find("BOTTOM") and IN_Y or 0)
  return x, y
end

-- One text's config for LibActionButton (its config.text.hotkey, .count or .macro): t holds the block's values
-- (size, point, justify), font and flags the resolved font file and outline, color { r, g, b }.
function ButtonModel.TextConfig(t, font, flags, color)
  t = t or {}
  local point = t.point or "CENTER"
  local x, y = ButtonModel.TextOffset(point)
  return {
    font = { font = font or false, size = tonumber(t.size) or 12, flags = flags or "" },
    color = { color and color[1] or 1, color and color[2] or 1, color and color[3] or 1 },
    position = { anchor = point, relAnchor = point, offsetX = x, offsetY = y },
    justifyH = t.justify or "CENTER",
  }
end

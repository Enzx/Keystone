-- Keystone: skins for third-party addons.
-- A settings skin changes values through the target addon's own settings (fonts by LibSharedMedia name,
-- colors, toggles), so the addon keeps drawing itself. Each value's original is kept per character
-- (KeystoneDB.chars[..].skinState) so turning the skin off restores it, and a value the user changes in
-- the target addon afterwards is theirs: Keystone stops managing it.
--
-- Adapter definition:
--   skin = {
--     entries = function(theme, ctx) return { { key, get(), set(value), want }, ... } end,
--     refresh = function(ctx) end,   -- redraw the target after values changed
--   }
-- A plain function skin(theme, ctx) is also accepted (frame styling); it can't be reverted without a reload.
local _, ns = ...
local Util = ns.Util
local Skins = {}
ns.Skins = Skins

function Skins.Equal(a, b)
  if type(a) ~= "table" or type(b) ~= "table" then return a == b end
  for k, v in pairs(a) do if not Skins.Equal(v, b[k]) then return false end end
  for k in pairs(b) do if a[k] == nil then return false end end
  return true
end

-- One managed value while the skin is on. rec = { original, applied } or { original, user = true }.
-- Returns action ("set" | "restore" | "none"), the new record, and the value to write.
function Skins.Plan(rec, current, want)
  if rec and rec.user then return "none", rec end
  if rec and not Skins.Equal(current, rec.applied) then
    -- Changed in the target addon since Keystone set it: the user's choice wins from now on.
    return "none", { original = rec.original, user = true }
  end
  if want == nil then
    -- Nothing to apply any more (e.g. the font pack was removed): put the original back.
    if rec then return "restore", nil, rec.original end
    return "none", nil
  end
  -- Not `rec and rec.original or current`: an original of false would be lost.
  local original
  if rec then original = rec.original else original = Util.DeepCopy(current) end
  local newRec = { original = original, applied = Util.DeepCopy(want) }
  if Skins.Equal(current, want) then return "none", newRec end
  return "set", newRec, want
end

-- One managed value when the skin is turned off. Returns action ("restore" | "none") and the value.
function Skins.RevertPlan(rec, current)
  if not rec or rec.user then return "none" end
  if Skins.Equal(current, rec.original) then return "none" end
  if Skins.Equal(current, rec.applied) then return "restore", rec.original end
  return "none"
end

-- Runtime ---------------------------------------------------------------------------------------------------
function Skins:State(id)
  local char = ns.Storage.char
  char.skinState = char.skinState or {}
  char.skinState[id] = char.skinState[id] or {}
  return char.skinState[id]
end

local function entriesFor(ctx, skin, theme)
  local ok, entries = ns.Guard:Try(ctx, "skin entries", skin.entries, theme, ctx)
  if not ok or type(entries) ~= "table" then return {} end
  return entries
end

local function write(ctx, e, value)
  return ns.Guard:Try(ctx, "skin " .. tostring(e.key), e.set, Util.DeepCopy(value))
end

-- Apply a skin for the current theme. Returns how many values were written.
function Skins:Run(ctx, skin, theme)
  if type(skin) == "function" then
    skin(theme, ctx)
    return 0
  end
  local state, written = self:State(ctx.id), 0
  for _, e in ipairs(entriesFor(ctx, skin, theme)) do
    local okGet, current = pcall(e.get)
    if okGet then
      local action, rec, value = Skins.Plan(state[e.key], current, e.want)
      state[e.key] = rec
      if action ~= "none" and write(ctx, e, value) then written = written + 1 end
    end
  end
  if written > 0 and skin.refresh then ns.Guard:Try(ctx, "skin refresh", skin.refresh, ctx) end
  return written
end

-- Put back every value Keystone still manages, and forget the skin's state.
function Skins:Revert(ctx, skin)
  if type(skin) ~= "table" then return 0 end
  local state, written = self:State(ctx.id), 0
  if next(state) == nil then return 0 end
  for _, e in ipairs(entriesFor(ctx, skin, ns.Theme)) do
    local okGet, current = pcall(e.get)
    if okGet then
      local action, value = Skins.RevertPlan(state[e.key], current)
      if action == "restore" and write(ctx, e, value) then written = written + 1 end
    end
  end
  ns.Storage.char.skinState[ctx.id] = nil
  if written > 0 and skin.refresh then ns.Guard:Try(ctx, "skin refresh", skin.refresh, ctx) end
  return written
end

-- How many values a skin manages and how many the user took over (for the detail pane).
function Skins:Summary(id)
  local state = ns.Storage.char and ns.Storage.char.skinState and ns.Storage.char.skinState[id]
  local managed, user = 0, 0
  for _, rec in pairs(state or {}) do
    if rec.user then user = user + 1 else managed = managed + 1 end
  end
  return managed, user
end

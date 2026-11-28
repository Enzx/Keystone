-- Keystone: element looks and per-element style (ARCHITECTURE §9.1).
--
-- A panel declares the looks it can wear and its few real options with its spec (ctx:Panel):
--   looks = { { key = "bronze", label = "Bronze", hint = "...", available = function() return true end }, ... }
--   quick = { "fontSize", "showLevel", ... }          the plugin's option keys the style popover shows
--   advanced = { "statusbar", "font", "background", "border" }   the per-element media it honours (any of these)
--   advancedArt = true                                its background and border may be any texture value (pictures,
--                                                     Off, the game's frames, a thin line), not only media names
--   applyLook = function(frame, look, advanced, preview) end   draws the look: look is a key, or nil for Match
--                                                     theme; advanced holds the choices, only those chosen:
--                                                     LibSharedMedia names, or with advancedArt texture values
--                                                     (Media.ParseTexture; W.SetShell draws them); preview is true
--                                                     while the look is a hovered one, not stored (a panel whose
--                                                     looks are presets draws the look's own values then:
--                                                     spec.edited in UI/StylePopover.lua)
-- "Match theme" is always offered first and is stored as no look. The player's choice is kept per profile in
-- elements[panelId] = { look = key, advanced = { statusbar = name, font = name, background = name, border = name } };
-- a missing entry, look or field means the theme's. The host calls applyLook when the panel is made (on enable),
-- when the choice changes (the popover, Undo, Reset, an import), on every theme change, and for a preview while
-- the player hovers a look. A look the panel no longer offers, or whose available() says no (its art is missing on
-- this client), is drawn as Match theme; the stored choice is kept.
--
-- The pure part (Offered, Effective, Clean, With, Count) takes plain tables, so the specs can cover it offline.
local _, ns = ...
local Util = ns.Util
local Elements = { previews = {}, waiting = {} }
ns.Elements = Elements

local THEME = "theme"
Elements.THEME = THEME
Elements.THEME_LABEL = "Match theme"
-- The per-element media, in the popover's order; each is a LibSharedMedia type of the same name.
Elements.ADVANCED = { "statusbar", "font", "background", "border" }
Elements.ADVANCED_LABELS = { statusbar = "Bar texture", font = "Font", background = "Background", border = "Border" }
-- The style popover's Advanced rows for the fields a panel honours, as options for its option page (OptionsGen:List):
-- a font option and texture pickers. Without full (spec.advancedArt) the textures are the theme's or Media's only,
-- as plugins that take LibSharedMedia names can draw them. Pure.
function Elements.AdvancedOptions(fields, full)
  local out = {}
  for _, f in ipairs(fields or {}) do
    if f == "font" then
      out[#out + 1] = { key = "font", type = "media", mediatype = "font", label = Elements.ADVANCED_LABELS.font }
    elseif Elements.ADVANCED_LABELS[f] then
      local o = { key = f, type = "texture", kind = f, label = Elements.ADVANCED_LABELS[f] }
      if not full then o.sources, o.none = { "theme", "media" }, false end
      out[#out + 1] = o
    end
  end
  return out
end
local IS_ADVANCED = {}
for _, k in ipairs(Elements.ADVANCED) do IS_ADVANCED[k] = true end

-- Pure ----------------------------------------------------------------------------------------------------------
-- The looks a panel offers, in order: Match theme first, then each declared look the client can draw, once.
-- isAvailable(look) -> bool asks the look's own check (the caller protects it). Returns { key, label, hint }s.
function Elements.Offered(looks, isAvailable)
  local out, seen = { { key = THEME, label = Elements.THEME_LABEL } }, { [THEME] = true }
  for _, l in ipairs(type(looks) == "table" and looks or {}) do
    if type(l) == "table" and type(l.key) == "string" and l.key ~= "" and not seen[l.key] then
      seen[l.key] = true
      if not isAvailable or isAvailable(l) then
        out[#out + 1] = { key = l.key, label = type(l.label) == "string" and l.label or l.key, hint = l.hint }
      end
    end
  end
  return out
end

-- The look drawn: the stored key while the panel offers it, else nil (Match theme).
function Elements.Effective(offered, stored)
  if type(stored) ~= "string" or stored == THEME then return nil end
  for _, l in ipairs(offered or {}) do
    if l.key == stored then return stored end
  end
  return nil
end

-- An entry as it is stored: no "Match theme" look, no empty or unknown advanced fields; nil when nothing is left.
function Elements.Clean(entry)
  if type(entry) ~= "table" then return nil end
  local out = {}
  if type(entry.look) == "string" and entry.look ~= "" and entry.look ~= THEME then out.look = entry.look end
  if type(entry.advanced) == "table" then
    local adv = {}
    for _, k in ipairs(Elements.ADVANCED) do
      local v = entry.advanced[k]
      if type(v) == "string" and v ~= "" then adv[k] = v end
    end
    if next(adv) then out.advanced = adv end
  end
  return next(out) and out or nil
end

-- The entry with one choice changed: field "look" or an advanced field; nil or "" goes back to the theme's.
-- The entry passed in is left as it was.
function Elements.With(entry, field, value)
  local e = Util.DeepCopy(type(entry) == "table" and entry or {})
  if field == "look" then
    e.look = value
  elseif IS_ADVANCED[field] then
    e.advanced = type(e.advanced) == "table" and e.advanced or {}
    e.advanced[field] = value
  end
  return Elements.Clean(e)
end

-- How many choices an entry holds (a look and each advanced field); fields: count only these advanced ones.
function Elements.Count(entry, fields)
  entry = Elements.Clean(entry)
  if not entry then return 0 end
  local n = entry.look and 1 or 0
  for _, k in ipairs(fields or Elements.ADVANCED) do
    if entry.advanced and entry.advanced[k] then n = n + 1 end
  end
  return n
end

-- In game ---------------------------------------------------------------------------------------------------------
local function store() return ns.Storage.profile.elements end

local function panel(id) return ns.Layout and ns.Layout.panels[id] end

-- Whether a panel has anything for the style popover (looks or quick options).
function Elements.HasStyle(spec)
  return type(spec) == "table" and ((type(spec.looks) == "table" and #spec.looks > 0)
    or (type(spec.quick) == "table" and #spec.quick > 0)) or false
end

-- The panel's offered looks; a look whose available() errors counts as missing (and is logged).
function Elements:OfferedFor(id)
  local p = panel(id)
  if not p then return Elements.Offered(nil) end
  return Elements.Offered(p.spec.looks, function(l)
    if type(l.available) ~= "function" then return true end
    local ok, yes = ns.Guard:Try(p.ctx, "look available", l.available)
    return ok and yes and true or false
  end)
end

-- The advanced fields a panel honours, in the popover's order.
function Elements:Fields(id)
  local p = panel(id)
  local want, out = {}, {}
  for _, k in ipairs(p and type(p.spec.advanced) == "table" and p.spec.advanced or {}) do want[k] = true end
  for _, k in ipairs(Elements.ADVANCED) do
    if want[k] then out[#out + 1] = k end
  end
  return out
end

function Elements:Entry(id) return store()[id] end

-- What the panel draws now: the look key (nil: Match theme) and the advanced choices it honours that can be drawn
-- here (a media name that is installed; with spec.advancedArt any texture value the client can draw; the others are
-- the theme's). A preview in progress wins over the stored look.
function Elements:Style(id)
  local entry = store()[id]
  local offered = self:OfferedFor(id)
  local look = self.previews[id]
  if look == nil then look = entry and entry.look end
  look = Elements.Effective(offered, look)
  local adv = {}
  local chosen = entry and entry.advanced
  if type(chosen) == "table" then
    local p = panel(id)
    local full = p and p.spec.advancedArt == true
    local Media = ns.Media
    for _, k in ipairs(self:Fields(id)) do
      local v = chosen[k]
      if type(v) == "string" and v ~= "" then
        local ok
        if k == "font" then ok = Media:Fetch("font", v) ~= nil
        else
          local parsed = Media.ParseTexture(v)
          if full then ok = parsed ~= nil and Media:TextureUsable(v, k)
          else ok = parsed ~= nil and parsed.source == "media" and Media:Fetch(k, v) ~= nil end
        end
        if ok then adv[k] = v end
      end
    end
  end
  return look, adv
end

-- Calls the owner to draw its panel's look (only while the plugin is on). A secure panel, or one a secure panel hangs
-- from (a pane holding unit frames), changes only out of combat: its look waits for combat to end (a theme change or
-- an import in combat).
function Elements:Apply(id)
  local p = panel(id)
  if not p or type(p.spec.applyLook) ~= "function" then return end
  if p.ctx and not p.ctx.active then return end
  if InCombatLockdown() and (p.secure or (ns.Layout.IsSecure and ns.Layout:IsSecure(p))) then
    self.waiting[id] = true
    return
  end
  self.waiting[id] = nil
  local look, adv = self:Style(id)
  ns.Guard:Try(p.ctx, "applyLook", p.spec.applyLook, p.frame, look, adv, self.previews[id] ~= nil)
end

function Elements:ApplyAll()
  if not ns.Layout then return end
  for id in pairs(ns.Layout.panels) do self:Apply(id) end
end

-- Stores a panel's entry (cleaned; nil: Match theme for everything) and draws it. Returns the entry it replaced.
function Elements:Set(id, entry)
  local s = store()
  local before = s[id]
  s[id] = Elements.Clean(entry)
  self:Apply(id)
  return before
end

-- Shows a look on the element without storing it (the popover's hover); key nil ends the preview.
function Elements:Preview(id, key)
  if self.previews[id] == key then return end
  self.previews[id] = key
  self:Apply(id)
end

-- Every element back to Match theme. Returns the entries removed, for Undo (RestoreAll).
function Elements:ResetAll()
  local before = Util.DeepCopy(store())
  Util.Wipe(store())
  self:ApplyAll()
  return before
end

function Elements:RestoreAll(saved)
  local s = store()
  Util.Wipe(s)
  for id, entry in pairs(saved or {}) do s[id] = Util.DeepCopy(entry) end
  self:ApplyAll()
end

function Elements:Init()
  -- After the widgets and the plugins' theme bindings have restyled (Theme:Changed sends this last).
  ns.Bus:Listen(nil, "KS_THEME_CHANGED", function() Elements:ApplyAll() end)
  ns.Bus:RegisterEvent(nil, "PLAYER_REGEN_ENABLED", function()
    local ids = {}
    for id in pairs(Elements.waiting) do ids[#ids + 1] = id end
    for _, id in ipairs(ids) do Elements:Apply(id) end
  end)
end

-- Keystone: public API object, reachable as LibStub("Keystone-1.0") or the global `Keystone`.
local ADDON, ns = ...
local Registry, Util = ns.Registry, ns.Util

-- The version is the TOC's (## Version), so it is written in one place.
ns.VERSION = (ns.Compat and ns.Compat.GetAddOnMetadata and ns.Compat.GetAddOnMetadata(ADDON or "Keystone", "Version")) or "0.0.0"
ns.API_VERSION = "1.0.0"

local K = LibStub:NewLibrary("Keystone-1.0", 1)
if not K then return end -- an equal or newer copy is already loaded
ns.K = K
Keystone = K

K.version = ns.VERSION
K.apiVersion = ns.API_VERSION

--- Create (or fetch) the Lua side of a plugin. The id must match X-Keystone-Id in its TOC.
--- Set fields on the returned object: title, defaults, charDefaults, globalDefaults, options,
--- and the hooks OnInitialize(ctx), OnEnable(ctx), OnDisable(ctx), OnSettingChanged(ctx, key, value).
function K:NewPlugin(id) return Registry:NewPlugin(id) end

--- Register an adapter for a third-party addon (see Core/Registry.lua for the fields).
function K:NewAdapter(id, def) return Registry:NewAdapter(id, def) end

--- Define the contract of a capability a plugin or adapter brings: K:DefineContract("map.pins", { exclusive = true,
--- methods = { "AddPin", "RemovePin" }, description = "..." }). Call it when the file loads, before OnEnable; every
--- provider of the capability may define it, with the same definition. ctx:Provide then checks the methods, ctx:Use
--- answers only them, and an exclusive capability gets one provider (loading a plugin that defines a contract makes
--- the host resolve again, ARCHITECTURE §3.4). An invalid definition, a different one for a contract already
--- defined, or one for a built-in contract (Compat/Contracts.lua) raises an error in the caller.
function K:DefineContract(name, def)
  local contract, problem = Registry:DefineContract(name, def)
  if not contract then error(problem, 2) end
end

function K:RegisterTheme(name, def) return ns.Theme:Register(name, def) end
function K:RegisterMedia(mediatype, name, path) return ns.Media:Register(mediatype, name, path) end

function K:GetState(id)
  local plan = ns.Lifecycle.plan
  local st = plan and plan.nodes[id]
  return st and st.state, st and st.reason
end

function K:IsActive(id) return ns.Lifecycle.active[id] == true end

--- Shared formats (Core/Format.lua), option presets (Core/Presets.lua) and tooltip helpers (UI/Tooltip.lua):
--- the design language's shared parts (docs/DESIGN-LANGUAGE.md). K.Options is the presets plugins build options
--- with; the host's own helpers in Presets (block keys, place points) stay inside.
K.Format = ns.Format
K.Options = {}
for _, name in ipairs({ "Header", "Text", "Texture", "Border", "Element", "Tooltip", "TooltipCombat", "BackgroundOpacity",
  "Visibility", "IdleOpacity", "HoverLight", "ResetPosition", "ItemToggles", "Collect" }) do
  K.Options[name] = ns.Presets[name]
end

--- A hex color ("5B8CFF", "#5B8CFF", or "5B8CFF80" with alpha) as r, g, b, a from 0 to 1; white when it isn't a
--- string. For color settings, which are stored as hex.
K.HexToRGB = ns.Util.HexToRGB

--- Whether a value the game returned is "secret" (can't be compared, computed on or branched on), and whether all
--- of several are readable: K.IsSecret(v) -> true/false, K.Readable(...) -> true when none is secret. The
--- client's issecretvalue where it has one, a protected compare elsewhere. Ask before using a unit query's answer.
K.IsSecret = ns.Util.IsSecret
-- The 3x3 place picker's values (widget = "spots") in grid order, with the element's own middle cell when given: a
-- value (its text "Middle") or { value, text }. Pure, so a plugin's options can use it at file load; W.SPOTS is it.
K.Spots = ns.Util.Spots
-- The visibility rule language read into clauses: "[combat] show; [mod:alt] show; fade" -> { { conds = { "combat" },
-- action = "show" }, ..., { conds = {}, action = "fade" } }; empty is { { conds = {}, action = "show" } }; nil and why
-- for a rule it can't read (UI/Layout.lua, Layout.ParseVisibility). Pure.
function K.ParseVisibility(s) return ns.Layout.ParseVisibility(s) end
K.Readable = ns.Util.Readable

--- The file of a font the player can pick (a "media" option with mediatype "font" stores its name), for SetFont
--- and Theme:SetFont; nil when no font of that name is registered (a font pack that isn't loaded).
function K:FontPath(name)
  if type(name) ~= "string" or name == "" then return nil end
  return ns.Media:Fetch("font", name)
end

--- This character's key in the saved variables (Storage.CharKey): name-surname on WoW: Forever, name-realm
--- elsewhere. For data a plugin keeps per character across the account (ctx.global); nil before the saved
--- variables load.
function K:CharKey() return ns.Storage.charKey end

--- A tooltip builder for addons that are not plugins (plugins use ctx:Tooltip).
function K:Tooltip(owner, opts) return ns.Tooltip:New(owner, opts) end

--- Core-owned Feedback, for addons that are not plugins.
function K:Feedback(kind, opts) return ns.Feedback:Fire(kind, opts or {}, nil) end

-- Reading the game safely ----------------------------------------------------------------------------------------
-- Values the client hands over may be "secret" on this client (they raise on the first comparison), and its calls
-- may be missing or refuse. These helpers never throw and never hand a secret value back where a plain one is asked.

--- A number the game gave, or nil when it is secret or not a number.
function K.Num(v)
  if type(v) ~= "number" or Util.IsSecret(v) then return nil end
  return v
end

--- A non-empty string the game gave, or nil when it is secret, empty or not a string.
function K.Str(v)
  if type(v) ~= "string" or Util.IsSecret(v) or v == "" then return nil end
  return v
end

local function passed(ok, ...)
  if ok then return ... end
end
--- fn(...)'s results, or nothing when fn is not a function or throws (the error is dropped: for game calls that may
--- refuse, not for a plugin's own code, which goes through ctx and Guard).
function K.SafeCall(fn, ...)
  if type(fn) ~= "function" then return nil end
  return passed(pcall(fn, ...))
end

--- Whether the client has an atlas (C_Texture.GetAtlasInfo); false where it can't say.
function K.HasAtlas(name)
  local C = C_Texture
  if type(name) ~= "string" or not (C and C.GetAtlasInfo) then return false end
  local info = K.SafeCall(C.GetAtlasInfo, name)
  return info ~= nil
end

--- The player's place on the zone map: x, y (0..1) and the map id; nil where the game gives none (an instance, a
--- secret value, no map).
function K.PlayerMapPosition()
  local M = C_Map
  if not (M and M.GetBestMapForUnit and M.GetPlayerMapPosition) then return nil end
  local map = K.Num(K.SafeCall(M.GetBestMapForUnit, "player"))
  if not map then return nil end
  local pos = K.SafeCall(M.GetPlayerMapPosition, map, "player")
  if not pos or type(pos.GetXY) ~= "function" then return nil end
  local x, y = K.SafeCall(pos.GetXY, pos)
  x, y = K.Num(x), K.Num(y)
  if not (x and y) or (x == 0 and y == 0) then return nil end
  return x, y, map
end

--- A unit's class color (CUSTOM_CLASS_COLORS first, then the game's): r, g, b, or nil when the game won't say
--- (a secret class, no class). unit may also be a class file name ("PRIEST").
function K.ClassColor(unit)
  local colors = CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS
  if not colors or type(unit) ~= "string" then return nil end
  local class = colors[unit] and unit or nil
  if not class and UnitClass then class = K.Str(select(2, K.SafeCall(UnitClass, unit))) end
  local c = class and colors[class]
  if c then return c.r, c.g, c.b end
  return nil
end

--- Whether the client knows an event: true or false when it can say (C_EventUtils.IsEventValid), nil when it can't
--- (then registering it decides: ctx:RegisterEvent returns false and why for an unknown one).
function K.EventValid(event)
  local U = C_EventUtils
  if type(event) ~= "string" or not (U and U.IsEventValid) then return nil end
  local ok, v = pcall(U.IsEventValid, event)
  if not ok or Util.IsSecret(v) then return nil end
  return v and true or false
end

-- The game's heal prediction calculator, made once (false: the client has none).
local calculator
local function healCalculator()
  if calculator == nil then
    calculator = false
    if CreateUnitHealPredictionCalculator and UnitGetDetailedHealPrediction then
      local ok, c = pcall(CreateUnitHealPredictionCalculator)
      if ok and c then
        pcall(function() c:SetIncomingHealClampMode(Enum.UnitIncomingHealClampMode.MissingHealth) end)
        calculator = c
      end
    end
  end
  return calculator or nil
end

local function detailedPrediction(unit, c)
  UnitGetDetailedHealPrediction(unit, "player", c)
  local maxV = c:GetMaximumHealth()
  local _, mine, others = c:GetIncomingHeals()
  local absorb, over = c:GetDamageAbsorbs()
  if type(absorb) == "nil" then absorb = 0 end
  return mine, others, absorb, maxV, over
end

local function plainPrediction(unit, maxV)
  maxV = maxV or UnitHealthMax(unit)
  local all, mine = UnitGetIncomingHeals(unit), UnitGetIncomingHeals(unit, "player")
  local others
  if Util.Readable(all, mine) then
    all, mine = all or 0, mine or 0
    others = math.max(0, all - mine)
  else
    mine, others = 0, all
  end
  local absorb = 0
  if UnitGetTotalAbsorbs then
    absorb = UnitGetTotalAbsorbs(unit)
    if type(absorb) == "nil" then absorb = 0 end
  end
  return mine, others, absorb, maxV, nil
end

local function predicted(ok, ...)
  if ok then return ... end
end

--- Incoming heals and shields on a unit, as the unit frames show them: mine (the player's heals), others (everyone
--- else's), absorb (damage shields), max (the health they are measured against) and over (whether the shields are
--- bigger than the missing health; nil where the client can't say). The game's calculator keeps the heals within the
--- missing health; without it, the plain totals. Any value may be secret: hand them to status bars
--- (SetMinMaxValues(0, max), SetValue), never compute on them. max: the maximum to use instead of the unit's (the
--- plain path only; the calculator says its own). nil when the client has neither.
function K.HealPrediction(unit, max)
  local c = healCalculator()
  if c then
    local ok, mine, others, absorb, maxV, over = pcall(detailedPrediction, unit, c)
    if ok then return mine, others, absorb, maxV, over end
  end
  if UnitGetIncomingHeals then return predicted(pcall(plainPrediction, unit, max)) end
  return nil
end

local function hiddenText(unit, mode)
  if mode == "percent" and UnitHealthPercent then
    return "%.0f%%", UnitHealthPercent(unit, false, CurveConstants and CurveConstants.ScaleTo100)
  elseif (mode == "missing" or mode == "deficit") and UnitHealthMissing and C_StringUtil and C_StringUtil.TruncateWhenZero
    and C_StringUtil.WrapString then
    return "%s", C_StringUtil.WrapString(C_StringUtil.TruncateWhenZero(UnitHealthMissing(unit)), ns.Format.MINUS)
  end
  local abbr = AbbreviateNumbers or tostring
  if mode == "current" then return "%s", abbr(UnitHealth(unit)) end
  if mode == "max" then return "%s", abbr(UnitHealthMax(unit)) end
  if mode == "both" then return "%s / %s", abbr(UnitHealth(unit)), abbr(UnitHealthMax(unit)) end
  if mode == "curpct" and UnitHealthPercent then
    return "%s  %.0f%%", abbr(UnitHealth(unit)), UnitHealthPercent(unit, false, CurveConstants and CurveConstants.ScaleTo100)
  end
  return nil
end

--- What a health text shows while the game keeps the numbers secret, through the game's own calls (nothing is
--- computed on them): a format and its values for fs:SetFormattedText(K.HiddenHealthText(unit, mode)). Modes:
--- "percent", "missing" (or "deficit": empty while full, a minus before it), "current", "max", "both" (current /
--- max), "curpct". nil when the client can't for that mode (show K.Format.MISSING then).
function K.HiddenHealthText(unit, mode)
  if type(unit) ~= "string" then return nil end
  return predicted(pcall(hiddenText, unit, mode))
end

--- Internal namespace for Keystone_Dev and tests only. Not a stable API.
function K:Internals() return ns end

-- Keystone: public API object, reachable as LibStub("Keystone-1.0") or the global `Keystone`.
local _, ns = ...
local Registry = ns.Registry

ns.VERSION = "0.1.0"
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
--- the design language's shared parts (docs/DESIGN-LANGUAGE.md).
K.Format = ns.Format
K.Options = ns.Presets

--- A hex color ("5B8CFF", "#5B8CFF", or "5B8CFF80" with alpha) as r, g, b, a from 0 to 1; white when it isn't a
--- string. For color settings, which are stored as hex.
K.HexToRGB = ns.Util.HexToRGB

--- Whether a value the game returned is "secret" (can't be compared, computed on or branched on), and whether all
--- of several are readable: K.IsSecret(v) -> true/false, K.Readable(...) -> true when none is secret. The
--- client's issecretvalue where it has one, a protected compare elsewhere. Ask before using a unit query's answer.
K.IsSecret = ns.Util.IsSecret
K.Readable = ns.Util.Readable

--- The text styles the player can pick (outline, shadow, both...), as a new list of { value, text }: the values of
--- a select option that chooses one. Theme:SetFont takes the value.
function K:TextStyles()
  local list = {}
  for i, it in ipairs(ns.Theme.TEXT_STYLE_LIST) do list[i] = it end
  return list
end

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

--- Internal namespace for Keystone_Dev and tests only. Not a stable API.
function K:Internals() return ns end

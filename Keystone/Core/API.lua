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
--- Set fields on the returned object: title, defaults, charDefaults, schema, migrations, options,
--- and the hooks OnInitialize(ctx), OnEnable(ctx), OnDisable(ctx), OnSettingChanged(ctx, key, value).
function K:NewPlugin(id) return Registry:NewPlugin(id) end

--- Register an adapter for a third-party addon (see Core/Registry.lua for the fields).
function K:NewAdapter(id, def) return Registry:NewAdapter(id, def) end

--- Define a capability contract: { major, exclusive, methods = {...}, events = {...}, description }.
function K:DefineContract(name, def) return Registry:DefineContract(name, def) end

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

--- A tooltip builder for addons that are not plugins (plugins use ctx:Tooltip).
function K:Tooltip(owner, opts) return ns.Tooltip:New(owner, opts) end

--- Core-owned Feedback, for addons that are not plugins.
function K:Feedback(kind, opts) return ns.Feedback:Fire(kind, opts or {}, nil) end

--- Internal namespace for Keystone_Dev and tests only. Not a stable API.
function K:Internals() return ns end

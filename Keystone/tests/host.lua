-- Offline host for the specs that need Keystone's lifecycle (tests/specs/Contracts.lua, Adapters.lua, Leaks.lua,
-- Host.lua, Routes.lua): a fresh namespace with the real core (Registry, Resolver, Profile, Storage, Telemetry, Guard,
-- Bus, Jobs, Context, Presets, CVars, Adapters, Lifecycle, public API), settings and skins, loaded in an environment
-- of stubbed game functions. The stubs go only as deep as these
-- files need: frames that keep their event registrations and scripts, timers that fire when the spec moves the
-- clock, hooksecurefunc, and a list of installed addons for discovery. The theme, layout and settings window are
-- stand-ins with no frames: what a plugin draws is not tested here, only what it registers and leaves behind.
-- Game settings (CVars) are a table (game.cvars) behind GetCVar and SetCVar.
--
--   local Host = assert(loadfile(root .. "Keystone/tests/host.lua"))(root)
--   local h = Host.New({ addons = { Host.Toc("Keystone_Adapters"), { name = "Questie", version = "12.12.0" } } })
--   h.env.Questie = { ... }   -- the globals the addon files see
--   h:Boot()                  -- discover, load the adapter bundle, resolve, enable
--
-- An addon entry: name, version, title, loaded (default: true unless it has files or load), enabled (default true),
-- meta (its TOC's ## fields), files (paths from the AddOns folder, run when it loads), load(h) (run when it loads).
local root = ...
local Host = {}

-- The host files the offline host runs, in the TOC's order: Core and Compat, but Compat.lua (the addon list and
-- client calls are stubbed below), Share.lua (import strings) and Boot.lua (the game's load events), and from UI the
-- settings and the adapter skins. The theme, layout and settings window are stand-ins (below).
local SKIP = { ["Core/Compat.lua"] = true, ["Core/Share.lua"] = true, ["Core/Boot.lua"] = true }
local UI = { ["UI/Settings.lua"] = true, ["UI/Skins.lua"] = true }
local CORE = {}
for line in assert(io.open(root .. "Keystone/Keystone.toc", "r")):lines() do
  local rel = line:gsub("\r$", ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("\\", "/")
  if ((rel:match("^Core/") or rel:match("^Compat/")) and rel:match("%.lua$") and not SKIP[rel]) or UI[rel] then
    CORE[#CORE + 1] = "Keystone/" .. rel
  end
end

-- An addon entry from a Keystone folder's TOC: its ## fields and the Lua files it lists.
function Host.Toc(folder)
  local fh = assert(io.open(root .. folder .. "/" .. folder .. ".toc", "r"))
  local a = { name = folder, meta = {}, files = {} }
  for line in fh:lines() do
    line = line:gsub("\r$", "")
    local key, value = line:match("^##%s*([%w%-_]+)%s*:%s*(.-)%s*$")
    if key then
      a.meta[key] = value
    elseif line:match("%.lua%s*$") and not line:match("^#") then
      a.files[#a.files + 1] = folder .. "/" .. (line:gsub("\\", "/"):gsub("^%s+", ""):gsub("%s+$", ""))
    end
  end
  fh:close()
  a.version = a.meta.Version
  a.title = a.meta.Title
  return a
end

local function newFrame(game)
  local f = { shown = true, scripts = {}, events = {}, units = {} }
  -- An event named NOPE_... is one this client doesn't have: refused, as the game refuses an unknown event.
  function f:RegisterEvent(event)
    if tostring(event):find("^NOPE_") then error("Attempt to register unknown event \"" .. event .. "\"") end
    self.events[event] = true
    return true
  end
  function f:UnregisterEvent(event) self.events[event] = nil end
  function f:RegisterUnitEvent(event, ...) self.events[event] = true self.units[event] = { ... } return true end
  function f:UnregisterAllEvents() self.events, self.units = {}, {} end
  function f:SetScript(name, fn) self.scripts[name] = fn end
  function f:GetScript(name) return self.scripts[name] end
  function f:HookScript(name, fn)
    local prev = self.scripts[name]
    self.scripts[name] = function(...)
      if prev then prev(...) end
      fn(...)
    end
    game.hooksInstalled = game.hooksInstalled + 1
  end
  function f:Show()
    if self.shown then return end
    self.shown = true
    if self.scripts.OnShow then self.scripts.OnShow(self) end
  end
  function f:Hide()
    if not self.shown then return end
    self.shown = false
    if self.scripts.OnHide then self.scripts.OnHide(self) end
  end
  function f:IsShown() return self.shown end
  game.frames[#game.frames + 1] = f
  return f
end

local function newTimer(game, seconds, fn, iterations)
  local t = { at = game.clock + seconds, every = seconds, left = iterations }
  t.fn = function() fn(t) end
  function t:Cancel() self.cancelled = true end
  function t:IsCancelled() return self.cancelled == true end
  game.timers[#game.timers + 1] = t
  return t
end

function Host.New(opts)
  opts = opts or {}
  local game = { clock = 0, ms = 0, frames = {}, timers = {}, hooksInstalled = 0, errors = {}, combat = false,
    cvars = opts.cvars or {}, cvarWrites = 0 }
  local env = setmetatable({}, { __index = _G })
  env._G = env
  env.CreateFrame = function() return newFrame(game) end
  env.C_Timer = {
    After = function(seconds, fn) newTimer(game, seconds, fn, 1) end,
    NewTimer = function(seconds, fn) return newTimer(game, seconds, fn, 1) end,
    NewTicker = function(seconds, fn, n) return newTimer(game, seconds, fn, n) end,
  }
  env.hooksecurefunc = function(a, b, c)
    local obj, method, fn = a, b, c
    if type(a) == "string" then obj, method, fn = env, a, b end
    local original = obj[method]
    obj[method] = function(...)
      local results = { original(...) }
      fn(...)
      return unpack(results)
    end
    game.hooksInstalled = game.hooksInstalled + 1
  end
  env.InCombatLockdown = function() return game.combat end
  env.GetCVar = function(name) return game.cvars[name] end
  env.SetCVar = function(name, value)
    if game.cvars[name] == nil then return false end
    game.cvars[name] = tostring(value)
    game.cvarWrites = game.cvarWrites + 1
    return true
  end
  env.debugprofilestop = function() return game.ms end
  env.time = os.time
  env.date = os.date
  env.wipe = function(t)
    for k in pairs(t) do t[k] = nil end
    return t
  end
  env.geterrorhandler = function()
    return function(msg) game.errors[#game.errors + 1] = msg end
  end
  local libs = {}
  env.LibStub = setmetatable({
    NewLibrary = function(_, name)
      if libs[name] then return nil end
      libs[name] = {}
      return libs[name]
    end,
  }, { __call = function(_, name) return libs[name] end })

  local h = { game = game, env = env, errors = game.errors, ns = {}, addonNs = {} }
  local ns = h.ns

  -- Runs one file the way the client does: (addon name, addon table) as its arguments, in the stubbed environment.
  function h:Load(path, addon, addonNs)
    local chunk = assert(loadfile(root .. path))
    setfenv(chunk, env)
    chunk(addon or "Keystone", addonNs or ns)
  end

  -- Installed addons, for discovery and LoadAddOn.
  local addons, byName = {}, {}
  for i, a in ipairs(opts.addons or {}) do
    if a.loaded == nil then a.loaded = not (a.files or a.load) end
    addons[i], byName[a.name] = a, a
  end
  h.addons = byName
  ns.Compat = {
    flavor = "classic",
    PlayerName = function() return "Tester" end,
    GetNumAddOns = function() return #addons end,
    GetAddOnInfo = function(i)
      local a = addons[i]
      return a.name, a.title or a.name, "", true, nil
    end,
    IsAddOnLoaded = function(name) return byName[name] ~= nil and byName[name].loaded end,
    IsAddOnLoadOnDemand = function(name) return byName[name] ~= nil and byName[name].files ~= nil end,
    GetAddOnEnableState = function(name) return (byName[name] and byName[name].enabled ~= false) and 2 or 0 end,
    GetAddOnMetadata = function(name, field)
      local a = byName[name]
      if not a then return nil end
      if field == "Version" then return a.version end
      return a.meta and a.meta[field]
    end,
    LoadAddOn = function(name)
      local a = byName[name]
      if not a then return false, "MISSING" end
      if a.loaded then return true end
      a.loaded = true
      h.addonNs[name] = h.addonNs[name] or {}
      for _, f in ipairs(a.files or {}) do h:Load(f, name, h.addonNs[name]) end
      if a.load then a.load(h) end
      return true
    end,
    EnableAddOn = function(name) if byName[name] then byName[name].enabled = true end end,
    DisableAddOn = function(name) if byName[name] then byName[name].enabled = false end end,
  }

  -- Stand-ins for the UI the lifecycle reaches. The theme keeps bindings as UI/Theme.lua does and answers what
  -- adapter skins ask; fontFace is what FontFace returns (nil: no font pack installed).
  local fontFace = opts.fontFace
  local Theme = { bindings = {} }
  function Theme:Bind(ctx, frame, fn)
    self.bindings[#self.bindings + 1] = { ctx = ctx, frame = frame, fn = fn }
    if ctx then ns.Guard:Try(ctx, "theme", fn, self, frame) else fn(self, frame) end
  end
  function Theme:Unbind(ctx)
    for i = #self.bindings, 1, -1 do
      if self.bindings[i].ctx == ctx then table.remove(self.bindings, i) end
    end
  end
  function Theme:CountBindings(ctx)
    local n = 0
    for _, b in ipairs(self.bindings) do if b.ctx == ctx then n = n + 1 end end
    return n
  end
  function Theme:FontFace(role) return fontFace and (fontFace .. " " .. role) end
  function Theme:C() return 0.1, 0.11, 0.12 end
  function Theme:UI() return { alpha = 0.94 } end
  function Theme:Tone() return "dark" end
  function Theme:TokenValue() return nil end
  ns.Theme = Theme
  ns.Layout = { panels = {}, HideOwned = function() end }
  for _, f in ipairs(CORE) do h:Load(f) end
  ns.Storage.db = { profiles = {}, chars = {}, global = { data = {}, settings = {} } }
  ns.Storage.char = { profile = "Default", data = {}, settings = {} }
  ns.Storage.db.chars.Tester = ns.Storage.char
  ns.Storage:UseProfile("Default")
  h.K = libs["Keystone-1.0"]
  h.L = ns.Lifecycle
  h.R = ns.Registry

  function h:Boot() self.L:Boot() end
  function h:Ctx(id) return self.L.contexts[id] end

  -- Sends a game event to every frame registered for it (unit events: only for their units).
  function h:Fire(event, ...)
    local unit = ...
    for _, f in ipairs(game.frames) do
      local units = f.units[event]
      if f.events[event] and f.scripts.OnEvent then
        local wanted = not units
        for _, u in ipairs(units or {}) do if u == unit then wanted = true end end
        if wanted then f.scripts.OnEvent(f, event, ...) end
      end
    end
  end

  -- Moves the clock: due timers fire (tickers again every period), and frames with OnUpdate get one call.
  function h:Advance(seconds)
    game.clock = game.clock + seconds
    game.ms = game.ms + seconds * 1000
    local i = 1
    while i <= #game.timers do
      local t = game.timers[i]
      if t.cancelled then
        table.remove(game.timers, i)
      elseif t.at <= game.clock then
        t.fn()
        if t.left then t.left = t.left - 1 end
        if t.cancelled or (t.left and t.left <= 0) then table.remove(game.timers, i) else t.at = t.at + t.every i = i + 1 end
      else
        i = i + 1
      end
    end
    for _, f in ipairs(game.frames) do
      if f.shown and f.scripts.OnUpdate then f.scripts.OnUpdate(f, seconds) end
    end
  end

  -- Timers that are still to fire.
  function h:PendingTimers()
    local n = 0
    for _, t in ipairs(game.timers) do if not t.cancelled then n = n + 1 end end
    return n
  end

  return h
end

return Host

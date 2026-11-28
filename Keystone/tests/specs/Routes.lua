-- Offline-only: the routes check over every plugin (ARCHITECTURE §3.8, P.routes). A plugin that declares
-- P.routes = { [name] = function(self, ctx, key) end } is called by the host on the route an option's refresh names;
-- every refresh must name one of its routes. Each plugin's files are run as the game runs them at load, on the
-- offline host (tests/host.lua), with whatever the game would have answered by a stand-in that answers everything
-- (frames, the client's tables), so only what the files declare at load is read: P.options and P.routes. A plugin
-- without P.routes dispatches by itself and is skipped.
local root = debug.getinfo(1, "S").source:match("^@(.-)Keystone[/\\]tests[/\\]specs[/\\][^/\\]+%.lua$") or ""
local Host = assert(loadfile(root .. "Keystone/tests/host.lua"))(root)

-- A value that answers everything: indexing, calling, comparing, concatenating, counting.
local sponge
local mt = {}
mt.__index = function() return sponge end
mt.__call = function() return sponge end
mt.__concat = function(a, b) return tostring(type(a) == "table" and "" or a) .. tostring(type(b) == "table" and "" or b) end
mt.__len = function() return 0 end
mt.__lt = function() return false end
mt.__le = function() return true end
mt.__unm = function() return 0 end
for _, op in ipairs({ "__add", "__sub", "__mul", "__div", "__mod", "__pow" }) do mt[op] = function() return 0 end end
mt.__tostring = function() return "" end
sponge = setmetatable({}, mt)

local function folders()
  local cmd = package.config:sub(1, 1) == "\\" and ('dir /b /ad "' .. (root == "" and "." or root:gsub("/", "\\")) .. '"')
    or ('ls -1 "' .. (root == "" and "." or root) .. '"')
  local out = {}
  local p = io.popen(cmd)
  if not p then return out end
  for line in p:lines() do
    line = line:gsub("\r$", "")
    if line:match("^Keystone_") then out[#out + 1] = line end
  end
  p:close()
  table.sort(out)
  return out
end

-- The libraries plugins embed register with a real LibStub (Keystone's copy, with CallbackHandler); Keystone-1.0 is
-- the host's own K.
local function libStub(h)
  local box = setmetatable({ strmatch = string.match }, { __index = _G })
  box._G = box
  for _, f in ipairs({ "Keystone/Libs/LibStub/LibStub.lua", "Keystone/Libs/CallbackHandler-1.0/CallbackHandler-1.0.lua" }) do
    local chunk = assert(loadfile(root .. f))
    setfenv(chunk, box)
    chunk()
  end
  local real = rawget(box, "LibStub")
  local K = h.K
  return setmetatable({
    NewLibrary = function(_, ...) return real:NewLibrary(...) end,
    GetLibrary = function(_, name, silent) if name == "Keystone-1.0" then return K end return real:GetLibrary(name, silent) end,
    IterateLibraries = function() return real:IterateLibraries() end,
  }, { __call = function(_, name, silent)
    if name == "Keystone-1.0" then return K end
    return real:GetLibrary(name, silent)
  end })
end

-- Loads one plugin's files at load time; returns its plugin object, or nil and what failed.
local function loadPlugin(h, folder)
  local toc = io.open(root .. folder .. "/" .. folder .. ".toc", "r")
  if not toc then return nil end
  toc:close()
  local a = Host.Toc(folder)
  local id = a.meta["X-Keystone-Id"]
  local role = (a.meta["X-Keystone-Role"] or "plugin"):lower()
  if not id or role ~= "plugin" then return nil end
  local env = setmetatable({}, { __index = function(_, k)
    local v = h.env[k]
    if v ~= nil then return v end
    return sponge
  end })
  env._G = env
  env.CreateFrame = function() return sponge end
  env.LibStub = h.libStub
  env.GetBuildInfo = function() return "1.15.8", "0", "Nov 27 2026", 16001 end
  local addonNs = {}
  for _, f in ipairs(a.files) do
    local chunk, err = loadfile(root .. f)
    if not chunk then return nil, f .. ": " .. tostring(err) end
    setfenv(chunk, env)
    local ok, e = pcall(chunk, folder, addonNs)
    if not ok then return nil, f .. ": " .. tostring(e) end
  end
  return h.R.plugins[id], nil, id
end

KeystoneSpec("Routes: every refresh names one of the plugin's routes", function(T)
  local h = Host.New()
  h.libStub = libStub(h)
  local missing = h.ns.Settings.MissingRoutes
  T.eq(missing({ { key = "a", refresh = "draw" } }, nil), {}, "no P.routes: the plugin dispatches by itself")
  T.eq(missing({ { key = "a", refresh = "draw" }, { type = "group", children = { { key = "b", refresh = "size" } } } },
    { draw = function() end }), { "b: size" }, "through groups")
  for _, folder in ipairs(folders()) do
    local P, err = loadPlugin(h, folder)
    if P and P.routes ~= nil then
      T.ok(type(P.routes) == "table", folder .. ": P.routes is a table")
      for name, fn in pairs(type(P.routes) == "table" and P.routes or {}) do
        T.ok(type(fn) == "function", folder .. ": route " .. tostring(name) .. " is a function")
      end
      T.eq(missing(P.options, P.routes), {}, folder .. ": every refresh has a route")
    elseif err then
      -- Every plugin must load here, or its routes go unchecked: a file that needs more of the game at load than the
      -- stand-in answers should do that work in OnEnable.
      T.ok(false, folder .. " could not be loaded offline: " .. err)
    end
  end
end)

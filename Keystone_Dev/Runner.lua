-- Keystone_Dev: tiny spec runner. Works in-game (/ks selftest) and in plain Lua 5.1 (Keystone/tests/run.lua).
-- Specs register with KeystoneSpec(name, fn, opts); fn(T, ns) gets assertions and Keystone's internals.
KeystoneSpecs = KeystoneSpecs or {}

function KeystoneSpec(name, fn, opts)
  KeystoneSpecs[#KeystoneSpecs + 1] = { name = name, fn = fn, ingame = opts and opts.ingame }
end

local function serialize(v)
  if type(v) == "string" then return string.format("%q", v) end
  if type(v) ~= "table" then return tostring(v) end
  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  local parts = {}
  for _, k in ipairs(keys) do parts[#parts + 1] = tostring(k) .. "=" .. serialize(v[k]) end
  return "{" .. table.concat(parts, ",") .. "}"
end

local function newT()
  local T = { count = 0 }
  function T.ok(v, msg)
    T.count = T.count + 1
    if not v then error((msg or "expected truthy value") .. " (got " .. tostring(v) .. ")", 2) end
  end
  function T.eq(actual, expected, msg)
    T.count = T.count + 1
    if serialize(actual) ~= serialize(expected) then
      error((msg and (msg .. ": ") or "") .. "expected " .. serialize(expected) .. ", got " .. serialize(actual), 2)
    end
  end
  function T.fails(fn, msg)
    T.count = T.count + 1
    if pcall(fn) then error((msg or "expected an error") , 2) end
  end
  return T
end

KeystoneDevRunner = {}

-- Runs specs; returns passed, failed, failures (list of "name: message"), assertions.
function KeystoneDevRunner.Run(ns, inGame)
  local passed, failed, failures, asserts = 0, 0, {}, 0
  for _, spec in ipairs(KeystoneSpecs) do
    if inGame or not spec.ingame then
      local T = newT()
      local ok, err = pcall(spec.fn, T, ns)
      asserts = asserts + T.count
      if ok then passed = passed + 1 else
        failed = failed + 1
        failures[#failures + 1] = spec.name .. ": " .. tostring(err)
      end
    end
  end
  return passed, failed, failures, asserts
end

-- Leak check for running plugins and adapters, used by the in-game leak test (Sandbox.lua) and offline
-- (Keystone/tests/specs/Leaks.lua). Each id is disabled and enabled `times` times. After every disable its ctx holds
-- nothing (Context:Counts: listeners, timers, jobs, provided capabilities, hook functions, theme bindings, panels on
-- screen, secure work queued); after every enable it holds what it held after the first, real hooks included, so
-- nothing stacks. L:Apply enables the node again, with the dependents its disable took down.
local NOTHING = { listeners = 0, timers = 0, jobs = 0, provided = 0, hooks = 0, themed = 0, panelsShown = 0, secureQueued = 0,
  commands = 0 }

local function toggle(T, L, id, times)
  local ctx, first = L.contexts[id], nil
  for i = 1, times do
    L:DisableNode(id, "leak test")
    local left = ctx:Counts()
    left.hooksInstalled = nil
    T.eq(left, NOTHING, id .. " leaves nothing behind when disabled")
    L:Apply()
    T.ok(L.active[id], id .. " enables again")
    local held = ctx:Counts()
    if i == 1 then first = held else T.eq(held, first, id .. " holds the same after every enable") end
  end
end

function KeystoneDevRunner.ToggleNodes(T, L, ids, times)
  for _, id in ipairs(ids) do
    local ok, err = pcall(toggle, T, L, id, times)
    L:Apply() -- a failed check must not leave the node, or the dependents its disable took down, turned off
    if not ok then error(err, 0) end
  end
end

-- In-game entry point used by /ks selftest.
KeystoneDev = KeystoneDev or {}
function KeystoneDev.Run()
  local K = LibStub("Keystone-1.0")
  local ns = K:Internals()
  local print = ns.Slash.Print
  local t0 = debugprofilestop()
  local passed, failed, failures, asserts = KeystoneDevRunner.Run(ns, true)
  for _, f in ipairs(failures) do print("|cffff5c6aFAIL|r " .. f) end
  local ms = debugprofilestop() - t0
  print(("self-test: %d passed, %d failed, %d assertions, %.0f ms"):format(passed, failed, asserts, ms))
  ns.Feedback:Toast({
    text = failed == 0 and "Self-test passed" or (failed .. " self-test" .. (failed > 1 and "s" or "") .. " failed"),
    sub = ("%d specs · %d assertions · %.0f ms"):format(passed + failed, asserts, ms),
    kind = failed == 0 and "success" or "error", priority = "high",
  })
end

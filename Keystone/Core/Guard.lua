-- Keystone: error isolation, error budget, sampled profiling, combat queue.
local _, ns = ...
local Telemetry = ns.Telemetry
local Guard = {
  budget = 5,          -- errors ...
  window = 60,         -- ... per this many seconds -> plugin is disabled for the session
  profile = true,      -- sampled timing on by default (cheap)
  sampleEvery = 50,
  sampleN = 0,
  hits = {},           -- owner id -> { timestamps }
  queue = {},          -- deferred protected work
  told = {},           -- owner id -> true once the user was told about an error
}
ns.Guard = Guard

local xpcall, debugprofilestop, debugstack, time = xpcall, debugprofilestop, debugstack, time

local function handler(err)
  return { msg = tostring(err), stack = debugstack and debugstack(2, 12, 0) or "" }
end

local function ownerId(owner) return owner and owner.id or "core" end

-- After xpcall: true and every result, or (the error recorded through Fail) false and its message. A function per
-- outcome, so no result is lost and no table is made for them.
local function finish(self, owner, label, ok, ...)
  if ok then return true, ... end
  local err = ...
  self:Fail(owner, label, err)
  return false, err and err.msg or "?"
end

local function timed(self, owner, label, t0, ok, ...)
  Telemetry:Perf(ownerId(owner), debugprofilestop() - t0, label)
  return finish(self, owner, label, ok, ...)
end

-- Run fn(...) isolated. Returns true and all of fn's results, or false and the error's message (the stack goes to
-- telemetry with it). One convention for every protected call in the host.
-- Note: WoW's xpcall (and LuaJIT's) forwards extra arguments to fn.
function Guard:Try(owner, label, fn, ...)
  if self.profile then
    self.sampleN = self.sampleN + 1
    if self.sampleN >= self.sampleEvery then
      self.sampleN = 0
      return timed(self, owner, label, debugprofilestop(), xpcall(fn, handler, ...))
    end
  end
  return finish(self, owner, label, xpcall(fn, handler, ...))
end

local function results(ok, ...)
  if ok then return ... end
end

-- Fire-and-forget variant for dispatch paths: fn's results, or nothing when it failed.
function Guard:Call(owner, label, fn, ...)
  return results(self:Try(owner, label, fn, ...))
end

function Guard:Fail(owner, label, err)
  local id = ownerId(owner)
  local msg = (label and (label .. ": ") or "") .. (err and err.msg or "?")
  Telemetry:Error(id, msg, err and err.stack, InCombatLockdown())
  -- Before Telemetry:Init nothing records it, so the game's error handler is the only place it shows. The host's
  -- own errors (no owner) go there too: a bug in Keystone itself must reach the developer, not only telemetry.
  if (BugGrabber or not Telemetry.db or not owner) and geterrorhandler then
    pcall(geterrorhandler(), "Keystone[" .. id .. "] " .. msg)
  end
  if not owner then return end
  local now = time()
  local hits = self.hits[id] or {}
  self.hits[id] = hits
  hits[#hits + 1] = now
  while hits[1] and now - hits[1] > self.window do table.remove(hits, 1) end
  if not self.told[id] and ns.Feedback and ns.Feedback.ready then
    self.told[id] = true
    ns.Feedback:Toast({ text = (owner.title or id) .. " hit an error", sub = msg:sub(1, 90), kind = "error", priority = "normal" })
  end
  if #hits >= self.budget and ns.Lifecycle then
    self.hits[id] = {}
    ns.Lifecycle:Fault(id, ("Error budget used: %d errors in %ds (%s)"):format(self.budget, self.window, msg:sub(1, 80)))
  end
end

-- Run now, or queue until combat ends. Returns true if it ran immediately.
-- Work queued while the owner is disabling (owner.disabling, set by Lifecycle around OnDisable/deactivate)
-- is cleanup: it is kept through teardown and runs when combat ends although the owner is no longer active.
function Guard:Secure(owner, fn)
  if InCombatLockdown() then
    self.queue[#self.queue + 1] = { owner = owner, fn = fn, keep = owner and owner.disabling or nil }
    return false
  end
  self:Try(owner, "secure", fn)
  return true
end

function Guard:FlushQueue()
  if #self.queue == 0 then return end
  local q = self.queue
  self.queue = {}
  for _, item in ipairs(q) do
    if item.keep or not item.owner or item.owner.active ~= false then
      self:Try(item.owner, "secure (deferred)", item.fn)
    end
  end
end

function Guard:DropQueued(owner)
  for i = #self.queue, 1, -1 do
    if self.queue[i].owner == owner and not self.queue[i].keep then table.remove(self.queue, i) end
  end
end

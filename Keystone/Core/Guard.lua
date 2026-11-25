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

-- Run fn(...) isolated. Returns ok, results...
-- Note: WoW's xpcall forwards extra arguments to fn.
function Guard:Try(owner, label, fn, ...)
  local sample = false
  if self.profile then
    self.sampleN = self.sampleN + 1
    if self.sampleN >= self.sampleEvery then self.sampleN = 0 sample = true end
  end
  if sample then
    local t0 = debugprofilestop()
    local ok, a, b, c, d = xpcall(fn, handler, ...)
    Telemetry:Perf(ownerId(owner), debugprofilestop() - t0, label)
    if not ok then self:Fail(owner, label, a) return false end
    return true, a, b, c, d
  end
  local ok, a, b, c, d = xpcall(fn, handler, ...)
  if not ok then self:Fail(owner, label, a) return false end
  return true, a, b, c, d
end

-- Fire-and-forget variant for dispatch paths.
function Guard:Call(owner, label, fn, ...)
  local _, a, b, c, d = self:Try(owner, label, fn, ...)
  return a, b, c, d
end

function Guard:Fail(owner, label, err)
  local id = ownerId(owner)
  local msg = (label and (label .. ": ") or "") .. (err and err.msg or "?")
  self.lastError = err -- read by Lifecycle right after a failed Try, to say why a plugin failed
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

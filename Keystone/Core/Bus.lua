-- Keystone: one event frame for everything + internal message bus.
-- Listener lists are copy-on-write, so (un)registering during dispatch is safe and dispatch allocates nothing.
local _, ns = ...
local Guard = ns.Guard
local Bus = {
  events = {},     -- event -> array of listeners { owner, fn, coalesce }
  messages = {},   -- message -> array of listeners
  unitFrames = {}, -- owner -> array of frames used for RegisterUnitEvent
  pool = {},
  invalid = {},    -- events the client rejected
}
ns.Bus = Bus

local frame = CreateFrame("Frame")
local unpack, select = unpack, select

local function fire(l, event, ...)
  if l.dead then return end
  -- Core listeners (no owner) are protected too: a throw would skip every later listener of the event.
  -- Guard records it as a "core" error and counts no budget for it.
  Guard:Call(l.owner, event, l.fn, event, ...)
end

-- A coalesced listener keeps the latest arguments of a burst in its own table, filled in place (store), so an event
-- makes no table; its flush function is made once, when it registers.
local function store(a, i, n, v, ...)
  if i > n then return end
  a[i] = v
  return store(a, i + 1, n, ...)
end

local function coalesced(l, event, ...)
  local a, n = l.args, select("#", ...)
  for i = n + 1, a.n do a[i] = nil end
  a.n = n
  store(a, 1, n, ...)
  l.event = event
  if l.pending then return end
  l.pending = true
  C_Timer.After(l.coalesce, l.flush)
end

local function coalescing(l)
  l.args = { n = 0 }
  l.flush = function()
    l.pending = false
    if not l.dead then fire(l, l.event, unpack(l.args, 1, l.args.n)) end
  end
  return l
end

frame:SetScript("OnEvent", function(_, event, ...)
  local list = Bus.events[event]
  if not list then return end
  for i = 1, #list do
    local l = list[i]
    if l.coalesce then coalesced(l, event, ...) else fire(l, event, ...) end
  end
end)

local function copyWithout(list, pred)
  local out = {}
  if list then
    for i = 1, #list do
      if pred(list[i]) then list[i].dead = true else out[#out + 1] = list[i] end
    end
  end
  return out
end

-- owner: a ctx (nil = core). opts.coalesce = seconds to merge bursts into one call (the last arguments win).
-- opts.probe = true: the caller is only finding out whether the client has the event, so an unknown one isn't logged.
-- Returns true, or false and why (the client doesn't know the event).
function Bus:RegisterEvent(owner, event, fn, opts)
  if self.invalid[event] then return false, "unknown event " .. tostring(event) .. " on this client" end
  local list = self.events[event]
  if not list then
    local ok, registered = pcall(frame.RegisterEvent, frame, event)
    if not ok or registered == false then
      self.invalid[event] = true
      if not (opts and opts.probe) then
        ns.Telemetry:Log("WARN", owner and owner.id or "core", "Unknown event " .. event .. " on this client")
      end
      return false, "unknown event " .. event .. " on this client"
    end
  end
  local new = {}
  if list then for i = 1, #list do new[i] = list[i] end end
  local l = { owner = owner, fn = fn, coalesce = opts and opts.coalesce }
  new[#new + 1] = l.coalesce and coalescing(l) or l
  self.events[event] = new
  return true
end

function Bus:UnregisterEvent(owner, event, fn)
  local frames = self.unitFrames[owner or self]
  if frames then
    for i = #frames, 1, -1 do
      local f = frames[i]
      if f.ksEvent == event and (fn == nil or f.ksFn == fn) then
        f:UnregisterAllEvents()
        f:SetScript("OnEvent", nil)
        table.remove(frames, i)
        self.pool[#self.pool + 1] = f
      end
    end
  end
  local list = self.events[event]
  if not list then return end
  local new = copyWithout(list, function(l) return l.owner == owner and (fn == nil or l.fn == fn) end)
  if #new == 0 then
    self.events[event] = nil
    frame:UnregisterEvent(event)
  else
    self.events[event] = new
  end
end

-- Per-listener frame so the client filters by unit before Lua runs. Returns true, or false and why (logged).
function Bus:RegisterUnitEvent(owner, event, units, fn)
  local f = table.remove(self.pool) or CreateFrame("Frame")
  if type(units) == "string" then units = { units } end
  local ok, err = pcall(f.RegisterUnitEvent, f, event, unpack(units))
  if not ok or err == false then
    self.pool[#self.pool + 1] = f
    ns.Telemetry:Log("WARN", owner and owner.id or "core", ("RegisterUnitEvent %s (%s) failed: %s"):format(tostring(event),
      table.concat(units, ", "), ok and "the client refused it" or tostring(err)))
    return false, ok and "the client refused it" or tostring(err)
  end
  f:SetScript("OnEvent", function(_, ev, ...) Guard:Call(owner, ev, fn, ev, ...) end)
  f.ksEvent, f.ksFn = event, fn -- lets UnregisterEvent find this frame
  local key = owner or self
  self.unitFrames[key] = self.unitFrames[key] or {}
  table.insert(self.unitFrames[key], f)
  return true
end

function Bus:Listen(owner, msg, fn)
  local list = self.messages[msg]
  local new = {}
  if list then for i = 1, #list do new[i] = list[i] end end
  new[#new + 1] = { owner = owner, fn = fn }
  self.messages[msg] = new
end

function Bus:Unlisten(owner, msg, fn)
  local list = self.messages[msg]
  if not list then return end
  local new = copyWithout(list, function(l) return l.owner == owner and (fn == nil or l.fn == fn) end)
  self.messages[msg] = #new > 0 and new or nil
end

function Bus:Send(msg, ...)
  local list = self.messages[msg]
  if not list then return end
  for i = 1, #list do fire(list[i], msg, ...) end
end

function Bus:UnregisterAll(owner)
  for event in pairs(self.events) do self:UnregisterEvent(owner, event) end
  for msg in pairs(self.messages) do self:Unlisten(owner, msg) end
  local frames = self.unitFrames[owner]
  if frames then
    for _, f in ipairs(frames) do
      f:UnregisterAllEvents()
      f:SetScript("OnEvent", nil)
      self.pool[#self.pool + 1] = f
    end
    self.unitFrames[owner] = nil
  end
end

-- Listener counts (used by the leak test).
function Bus:Count(owner)
  local n = 0
  for _, list in pairs(self.events) do
    for i = 1, #list do if owner == nil or list[i].owner == owner then n = n + 1 end end
  end
  for _, list in pairs(self.messages) do
    for i = 1, #list do if owner == nil or list[i].owner == owner then n = n + 1 end end
  end
  for key, frames in pairs(self.unitFrames) do
    if owner == nil or key == owner then n = n + #frames end
  end
  return n
end

-- Keystone: local-only diagnostics (KeystoneTelemetryDB). Nothing ever leaves the client.
local _, ns = ...
local Util = ns.Util
local Telemetry = {
  logs = {},         -- in-memory ring buffer (all levels)
  logMax = 200,
  bootStart = nil,
}
ns.Telemetry = Telemetry

local LEVELS = { TRACE = 1, DEBUG = 2, INFO = 3, WARN = 4, ERROR = 5 }
local BUCKETS = { 0.05, 0.1, 0.3, 1, 5, 16, math.huge } -- ms upper bounds
local MAX_ERRORS, MAX_SESSIONS, MAX_PERSISTED_LOGS = 50, 10, 200

function Telemetry:Init()
  if type(KeystoneTelemetryDB) ~= "table" then KeystoneTelemetryDB = {} end
  local db = KeystoneTelemetryDB
  db.errors = db.errors or {}
  db.sessions = db.sessions or {}
  db.logs = db.logs or {}
  db.trace = db.trace or false
  self.db = db
  self.session = {
    started = time(),
    client = (select(1, GetBuildInfo())) .. " / " .. tostring(select(4, GetBuildInfo())),
    boot = {},
    perf = {},
  }
  table.insert(db.sessions, self.session)
  while #db.sessions > MAX_SESSIONS do table.remove(db.sessions, 1) end
  self.bootStart = debugprofilestop()
end

function Telemetry:Mark(phase)
  if not self.session then return end
  local t = debugprofilestop() - (self.bootStart or 0)
  self.session.boot[#self.session.boot + 1] = { phase = phase, ms = math.floor(t * 10 + 0.5) / 10 }
end

function Telemetry:Log(level, source, msg)
  -- Dropped before it enters the ring buffer, so it never evicts a real entry.
  if level == "TRACE" and not (self.db and self.db.trace) then return end
  local entry = { t = time(), level = level, source = source or "core", msg = tostring(msg) }
  local logs = self.logs
  logs[#logs + 1] = entry
  if #logs > self.logMax then table.remove(logs, 1) end
  if (LEVELS[level] or 0) >= LEVELS.WARN and self.db then
    local p = self.db.logs
    p[#p + 1] = entry
    while #p > MAX_PERSISTED_LOGS do table.remove(p, 1) end
  end
end

function Telemetry:Error(source, msg, stack, inCombat)
  if not self.db then return end
  local firstFrame = stack and stack:match("[^\n]+") or ""
  local key = Util.Hash((source or "") .. "|" .. tostring(msg) .. "|" .. firstFrame)
  local errors = self.db.errors
  for _, e in ipairs(errors) do
    if e.key == key then
      e.count = e.count + 1
      e.last = time()
      return e
    end
  end
  local e = {
    key = key, source = source or "core", msg = tostring(msg), stack = stack,
    count = 1, first = time(), last = time(), combat = inCombat and true or false,
  }
  errors[#errors + 1] = e
  if #errors > MAX_ERRORS then
    table.sort(errors, function(a, b) return a.last > b.last end)
    while #errors > MAX_ERRORS do table.remove(errors) end
  end
  self:Log("ERROR", source, msg)
  return e
end

function Telemetry:Perf(source, ms, label)
  if not self.session then return end
  local p = self.session.perf[source]
  if not p then
    p = { calls = 0, total = 0, max = 0, buckets = {} }
    for i = 1, #BUCKETS do p.buckets[i] = 0 end
    self.session.perf[source] = p
  end
  p.calls = p.calls + 1
  p.total = p.total + ms
  if ms > p.max then p.max = ms p.maxLabel = label end
  for i = 1, #BUCKETS do
    if ms <= BUCKETS[i] then p.buckets[i] = p.buckets[i] + 1 break end
  end
end

-- Approximate percentile from the histogram (returns bucket upper bound in ms).
function Telemetry:Percentile(p, q)
  if not p or p.calls == 0 then return 0 end
  local target, acc = p.calls * q, 0
  for i = 1, #BUCKETS do
    acc = acc + p.buckets[i]
    if acc >= target then return BUCKETS[i] == math.huge and p.max or BUCKETS[i] end
  end
  return p.max
end

function Telemetry:SetPlan(plan)
  if not self.session then return end
  local summary = {}
  for id, st in pairs(plan.nodes) do summary[id] = st.state end
  self.session.plan = summary
end

function Telemetry:Clear()
  if not self.db then return end
  self.db.errors, self.db.logs = {}, {}
  self.db.sessions = { self.session }
  self.logs = {}
end

-- Plain-text report for bug reports (/ks report).
function Telemetry:Report(extra)
  local L = {}
  local function add(s) L[#L + 1] = s end
  add("Keystone report " .. date("%Y-%m-%d %H:%M"))
  add("client: " .. (self.session and self.session.client or "?"))
  if extra then for _, line in ipairs(extra) do add(line) end end
  add("")
  add("boot:")
  -- "took" is the time since the previous mark; "at" is since the core started loading.
  local prev = 0
  for _, b in ipairs(self.session and self.session.boot or {}) do
    add(("  %-22s took %7.1f ms   at %7.1f ms"):format(b.phase, b.ms - prev, b.ms))
    prev = b.ms
  end
  add("")
  add("perf (sampled):")
  for _, src in ipairs(Util.SortedKeys(self.session and self.session.perf or {})) do
    local p = self.session.perf[src]
    add(("  %-24s calls=%d total=%.1fms p95<=%.2fms max=%.2fms%s"):format(src, p.calls, p.total,
      self:Percentile(p, 0.95), p.max, p.maxLabel and (" (" .. p.maxLabel .. ")") or ""))
  end
  add("")
  add("errors:")
  for _, e in ipairs(self.db and self.db.errors or {}) do
    add(("  [%dx] %s: %s"):format(e.count, e.source, e.msg))
    if e.stack then add("      " .. (e.stack:match("[^\n]+") or "")) end
  end
  add("")
  add("recent warnings:")
  for i = math.max(1, #(self.db and self.db.logs or {}) - 20), #(self.db and self.db.logs or {}) do
    local l = self.db.logs[i]
    if l then add(("  %s %s %s: %s"):format(date("%H:%M:%S", l.t), l.level, l.source, l.msg)) end
  end
  -- This session's information lines (plugins' status notes), the latest ones.
  local info = {}
  for _, l in ipairs(self.logs or {}) do
    if l.level == "INFO" then info[#info + 1] = l end
  end
  if #info > 0 then
    add("")
    add("this session:")
    for i = math.max(1, #info - 25), #info do
      local l = info[i]
      add(("  %s %s: %s"):format(date("%H:%M:%S", l.t), l.source, l.msg))
    end
  end
  return table.concat(L, "\n")
end

-- Blocked actions ("Interface action failed because of an AddOn"): the game says which addon it blames and which
-- protected function was stopped. Kept with the errors (any addon's, not only Keystone's), so /ks report names it.
local blocked = CreateFrame("Frame")
for _, event in ipairs({ "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN" }) do pcall(blocked.RegisterEvent, blocked, event) end
blocked:SetScript("OnEvent", function(_, event, addon, func)
  local what = event == "ADDON_ACTION_FORBIDDEN" and "forbidden" or "blocked"
  local inCombat = InCombatLockdown() and true or false
  local msg = ("%s: %s%s"):format(what, tostring(func or "?"), inCombat and " (in combat)" or "")
  if Telemetry.db then
    Telemetry:Error(tostring(addon or "?"), msg, nil, inCombat)
  else
    Telemetry:Log("ERROR", tostring(addon or "?"), msg)
  end
end)

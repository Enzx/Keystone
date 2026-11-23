-- Keystone offline SavedVariables analyzer (Lua 5.1 / LuaJIT, outside the game).
--
--   cd Interface/AddOns
--   luajit Keystone/tools/analyze.lua                 -- finds ../../WTF/Account/*/SavedVariables/Keystone.lua
--   luajit Keystone/tools/analyze.lua <file|WTF dir> [--out report.md]
--
-- Reads KeystoneDB and KeystoneTelemetryDB and writes a Markdown report: boot time per session (Keystone's
-- own work, with the loading screen separated), plan changes between sessions, per-plugin performance
-- trends, errors, persisted warnings, and a profile health check (saved data for plugins that are no
-- longer installed, settings the user took over from skins). Saved files are loaded in an empty sandbox,
-- so only table constructors can run.
local A = {}

local BUCKETS = { 0.05, 0.1, 0.3, 1, 5, 16, math.huge } -- same as Core/Telemetry.lua

-- Loading ------------------------------------------------------------------------------------------------------
-- Returns the globals the file defines (as a table), or nil, message.
function A.LoadSource(src, name)
  if type(src) ~= "string" then return nil, "no data" end
  if src:sub(1, 1) == "\27" then return nil, "binary chunk refused" end
  local chunk, err = loadstring(src, "=" .. (name or "SavedVariables"))
  if not chunk then return nil, err end
  local env = {}
  setfenv(chunk, env)
  local ok, runErr = pcall(chunk)
  if not ok then return nil, runErr end
  return env
end

function A.LoadFile(path)
  local f, err = io.open(path, "rb")
  if not f then return nil, err end
  local src = f:read("*a")
  f:close()
  return A.LoadSource(src, path)
end

-- Sessions -------------------------------------------------------------------------------------------------------
local function percentile(p, q)
  if not p or (p.calls or 0) == 0 or type(p.buckets) ~= "table" then return 0 end
  local target, acc = p.calls * q, 0
  for i = 1, #BUCKETS do
    acc = acc + (p.buckets[i] or 0)
    if acc >= target then return BUCKETS[i] == math.huge and (p.max or 0) or BUCKETS[i] end
  end
  return p.max or 0
end
A.Percentile = percentile

local function markAt(boot, phase)
  for _, b in ipairs(boot or {}) do
    if b.phase == phase then return b.ms end
  end
end

-- Keystone's own boot time and the loading-screen wait. Sessions recorded before the "login" mark existed
-- (2026-11-23) can't separate discover's own time from the wait: there "own" is core loaded + discover..ready.
function A.BootTimes(boot)
  local core, ready = markAt(boot, "core loaded"), markAt(boot, "ready")
  if not core or not ready then return nil end
  local login = markAt(boot, "login (loading screen)")
  if login then return core + (ready - login), login - core, true end
  local discover = markAt(boot, "discover")
  if not discover then return nil end
  return core + (ready - discover), discover - core, false
end

function A.Sessions(tdb)
  local out = {}
  for i, s in ipairs(type(tdb) == "table" and tdb.sessions or {}) do
    local own, loading, exact = A.BootTimes(s.boot)
    out[#out + 1] = {
      index = i, started = s.started, client = s.client, own = own, loading = loading, exact = exact,
      plan = s.plan or {}, perf = s.perf or {},
    }
  end
  return out
end

local function sortedKeys(t)
  local keys = {}
  for k in pairs(t or {}) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  return keys
end
A.SortedKeys = sortedKeys

-- State changes from one session's plan to the next.
function A.PlanChanges(sessions)
  local changes = {}
  for i = 2, #sessions do
    local prev, cur = sessions[i - 1].plan, sessions[i].plan
    local ids = {}
    for id in pairs(prev) do ids[id] = true end
    for id in pairs(cur) do ids[id] = true end
    for _, id in ipairs(sortedKeys(ids)) do
      if prev[id] ~= cur[id] then
        changes[#changes + 1] = { session = i, started = sessions[i].started, id = id, from = prev[id], to = cur[id] }
      end
    end
  end
  return changes
end

-- Per source: totals across sessions plus the per-session series.
function A.PerfTrend(sessions)
  local bySource = {}
  for _, s in ipairs(sessions) do
    for source, p in pairs(s.perf) do
      local t = bySource[source]
      if not t then
        t = { source = source, calls = 0, total = 0, max = 0, sessions = {} }
        bySource[source] = t
      end
      t.calls = t.calls + (p.calls or 0)
      t.total = t.total + (p.total or 0)
      if (p.max or 0) > t.max then t.max, t.maxLabel = p.max, p.maxLabel end
      t.sessions[#t.sessions + 1] = { session = s.index, calls = p.calls or 0, total = p.total or 0, p95 = percentile(p, 0.95), max = p.max or 0 }
    end
  end
  local list = {}
  for _, t in pairs(bySource) do list[#list + 1] = t end
  table.sort(list, function(a, b) return a.total > b.total end)
  return list
end

-- Errors and logs ------------------------------------------------------------------------------------------------
function A.Errors(tdb)
  local list = {}
  for _, e in ipairs(type(tdb) == "table" and tdb.errors or {}) do list[#list + 1] = e end
  table.sort(list, function(a, b) return (a.count or 0) > (b.count or 0) end)
  return list
end

function A.LogSummary(tdb)
  local counts, recent = {}, {}
  local logs = type(tdb) == "table" and tdb.logs or {}
  for _, l in ipairs(logs) do
    local key = (l.source or "?") .. " " .. (l.level or "?")
    counts[key] = (counts[key] or 0) + 1
  end
  for i = math.max(1, #logs - 9), #logs do recent[#recent + 1] = logs[i] end
  return counts, recent
end

-- Profile health -------------------------------------------------------------------------------------------------
-- installed: set of plugin/adapter ids currently installed (nil = skip orphan checks).
function A.Profiles(db, installed)
  local out = {}
  if type(db) ~= "table" then return out end
  local users = {}
  for _, c in pairs(db.chars or {}) do
    local p = c.profile or "Default"
    users[p] = (users[p] or 0) + 1
  end
  for _, name in ipairs(sortedKeys(db.profiles)) do
    local p = db.profiles[name]
    local info = {
      name = name, characters = users[name] or 0,
      disabled = {}, pins = {}, panels = #sortedKeys(p.layout), presets = sortedKeys(p.layoutPresets),
      theme = p.ui and p.ui.theme, orphans = {},
    }
    for id, v in pairs(p.plugins or {}) do if v == false then info.disabled[#info.disabled + 1] = id end end
    table.sort(info.disabled)
    for _, cap in ipairs(sortedKeys(p.pins)) do info.pins[#info.pins + 1] = cap .. " -> " .. tostring(p.pins[cap]) end
    if installed then
      local seen = {}
      local function check(where, id)
        if not installed[id] and not seen[where .. id] then
          seen[where .. id] = true
          info.orphans[#info.orphans + 1] = where .. ": " .. id
        end
      end
      for _, id in ipairs(sortedKeys(p.plugins)) do check("plugins", id) end
      for _, id in ipairs(sortedKeys(p.data)) do check("data", id) end
      for _, id in ipairs(sortedKeys(p.settings)) do check("settings", id) end
      for _, id in ipairs(sortedKeys(p.skins)) do check("skins", id) end
      for _, id in ipairs(sortedKeys(p.adapterFeatures)) do check("adapterFeatures", id) end
      for _, cap in ipairs(sortedKeys(p.pins)) do check("pins", tostring(p.pins[cap])) end
    end
    out[#out + 1] = info
  end
  return out
end

-- Per character: skin values the user took over, and keys that look wrong.
function A.Characters(db)
  local out = {}
  if type(db) ~= "table" then return out end
  for _, key in ipairs(sortedKeys(db.chars)) do
    local c = db.chars[key]
    local userOwned, managed = 0, 0
    for _, state in pairs(c.skinState or {}) do
      for _, rec in pairs(state) do
        if rec.user then userOwned = userOwned + 1 else managed = managed + 1 end
      end
    end
    out[#out + 1] = {
      profile = c.profile or "Default", skinManaged = managed, skinUser = userOwned,
      noRealm = type(key) == "string" and key:sub(-1) == "-",
    }
  end
  return out
end

-- Installed ids from TOC and adapter sources ---------------------------------------------------------------------
function A.IdsFromToc(text)
  local id = text:match("##%s*X%-Keystone%-Id:%s*([%w%._%-]+)")
  return id
end

function A.IdsFromLua(text)
  local ids = {}
  for id in text:gmatch("NewAdapter%(%s*[\"']([%w%._%-]+)[\"']") do ids[#ids + 1] = id end
  for id in text:gmatch("NewPlugin%(%s*[\"']([%w%._%-]+)[\"']") do ids[#ids + 1] = id end
  return ids
end

-- Report -----------------------------------------------------------------------------------------------------------
local function fmtTime(t) return t and os.date("%Y-%m-%d %H:%M", t) or "?" end
local function fmtMs(v) return v and string.format("%.1f ms", v) or "-" end

function A.Analyze(env, installed)
  local db, tdb = env.KeystoneDB, env.KeystoneTelemetryDB
  local sessions = A.Sessions(tdb)
  local logCounts, recentLogs = A.LogSummary(tdb)
  return {
    sessions = sessions,
    planChanges = A.PlanChanges(sessions),
    perf = A.PerfTrend(sessions),
    errors = A.Errors(tdb),
    logCounts = logCounts, recentLogs = recentLogs,
    profiles = A.Profiles(db, installed),
    characters = A.Characters(db),
    hasDb = db ~= nil, hasTelemetry = tdb ~= nil,
  }
end

-- Escape a value for a Markdown table cell (one line).
local function cell(v)
  return (tostring(v):gsub("[\r\n]+", " "):gsub("|", "\\|"))
end

function A.Render(r, title)
  local L = {}
  local function add(s) L[#L + 1] = s or "" end
  add("# Keystone analysis" .. (title and (" - " .. title) or ""))
  add("")
  if not r.hasDb and not r.hasTelemetry then
    add("No Keystone data in this file.")
    return table.concat(L, "\n") .. "\n"
  end

  add("## Sessions")
  add("")
  if #r.sessions == 0 then add("No sessions recorded.") else
    add("| # | Started | Client | Keystone boot | Loading screen |")
    add("| --- | --- | --- | --- | --- |")
    local own, n, approx = 0, 0, false
    for _, s in ipairs(r.sessions) do
      add(("| %d | %s | %s | %s%s | %s |"):format(s.index, fmtTime(s.started), cell(s.client or "?"), fmtMs(s.own),
        (s.own and not s.exact) and " *" or "", fmtMs(s.loading)))
      if s.own then own, n = own + s.own, n + 1 end
      if s.own and not s.exact then approx = true end
    end
    add("")
    if n > 0 then add(("Average Keystone boot: %.1f ms over %d sessions."):format(own / n, n)) end
    if approx then add("`*` recorded before the login mark existed, so the first boot phase is not included.") end
  end
  add("")

  add("## Plan changes between sessions")
  add("")
  if #r.planChanges == 0 then add("None: every session resolved the same way.") else
    add("| Session | Started | Id | From | To |")
    add("| --- | --- | --- | --- | --- |")
    for _, c in ipairs(r.planChanges) do
      add(("| %d | %s | %s | %s | %s |"):format(c.session, fmtTime(c.started), cell(c.id), cell(c.from or "(new)"), cell(c.to or "(gone)")))
    end
  end
  add("")

  add("## Performance (sampled)")
  add("")
  if #r.perf == 0 then add("No samples. Turn sampling on with `/ks profile-cpu on`.") else
    add("| Source | Sessions | Calls | Total | Worst | Worst in |")
    add("| --- | --- | --- | --- | --- | --- |")
    for _, p in ipairs(r.perf) do
      add(("| %s | %d | %d | %.2f ms | %.2f ms | %s |"):format(cell(p.source), #p.sessions, p.calls, p.total, p.max, cell(p.maxLabel or "-")))
    end
    add("")
    for _, p in ipairs(r.perf) do
      if #p.sessions > 1 then
        local series = {}
        for _, s in ipairs(p.sessions) do series[#series + 1] = ("#%d p95<=%.2f"):format(s.session, s.p95) end
        add("- " .. cell(p.source) .. ": " .. table.concat(series, ", "))
      end
    end
  end
  add("")

  add("## Errors")
  add("")
  if #r.errors == 0 then add("None recorded.") else
    add("| Count | Source | Message | First | Last | In combat |")
    add("| --- | --- | --- | --- | --- | --- |")
    for _, e in ipairs(r.errors) do
      add(("| %d | %s | %s | %s | %s | %s |"):format(e.count or 1, cell(e.source or "?"), cell(e.msg or ""), fmtTime(e.first), fmtTime(e.last), e.combat and "yes" or "no"))
    end
  end
  add("")

  add("## Warnings and errors logged")
  add("")
  local keys = sortedKeys(r.logCounts)
  if #keys == 0 then add("None persisted.") else
    for _, k in ipairs(keys) do add(("- %s: %d"):format(cell(k), r.logCounts[k])) end
    add("")
    add("Most recent:")
    add("")
    for _, l in ipairs(r.recentLogs) do add(("- %s %s %s: %s"):format(fmtTime(l.t), cell(l.level or "?"), cell(l.source or "?"), cell(l.msg or ""))) end
  end
  add("")

  add("## Profiles")
  add("")
  for _, p in ipairs(r.profiles) do
    add("### " .. cell(p.name))
    add("")
    add(("- Used by %d character%s; theme %s; %d saved panel position%s."):format(p.characters, p.characters == 1 and "" or "s",
      cell(p.theme or "?"), p.panels, p.panels == 1 and "" or "s"))
    add("- Layout presets: " .. (#p.presets > 0 and cell(table.concat(p.presets, ", ")) or "none"))
    add("- Disabled by you: " .. (#p.disabled > 0 and cell(table.concat(p.disabled, ", ")) or "nothing"))
    add("- Pins: " .. (#p.pins > 0 and cell(table.concat(p.pins, ", ")) or "none"))
    if #p.orphans > 0 then
      add("- Saved data for ids that are not installed (safe to keep; removed only if you reset the profile):")
      for _, o in ipairs(p.orphans) do add("    - " .. cell(o)) end
    end
    add("")
  end

  add("## Characters")
  add("")
  local skinUsers, noRealm = 0, 0
  for _, c in ipairs(r.characters) do
    skinUsers = skinUsers + c.skinUser
    if c.noRealm then noRealm = noRealm + 1 end
  end
  add(("- %d character%s; %d skin setting%s taken over by you."):format(#r.characters, #r.characters == 1 and "" or "s",
    skinUsers, skinUsers == 1 and "" or "s"))
  if noRealm > 0 then
    add(("- %d character key%s ha%s no realm name (the client returned no realm at load). Characters with the same name on different realms would share settings."):format(
      noRealm, noRealm == 1 and "" or "s", noRealm == 1 and "s" or "ve"))
  end
  return table.concat(L, "\n") .. "\n"
end

-- Command line -------------------------------------------------------------------------------------------------------
local WINDOWS = package.config:sub(1, 1) == "\\"

local function listLines(cmd)
  local p = io.popen(cmd)
  if not p then return {} end
  local out = {}
  for line in p:lines() do
    line = line:gsub("\r$", "")
    if line ~= "" then out[#out + 1] = line end
  end
  p:close()
  return out
end

local function isDir(path)
  if WINDOWS then return #listLines('if exist "' .. path .. '\\*" echo yes') > 0 end
  return #listLines('[ -d "' .. path .. '" ] && echo yes') > 0
end

local function findSavedVariables(wtf)
  if WINDOWS then
    local out = {}
    for _, f in ipairs(listLines('dir /b /s "' .. wtf:gsub("/", "\\") .. '\\Account\\Keystone.lua" 2>nul')) do
      if f:lower():find("\\savedvariables\\keystone%.lua$") then out[#out + 1] = f end
    end
    return out
  end
  return listLines('find "' .. wtf .. '/Account" -path "*/SavedVariables/Keystone.lua" 2>/dev/null')
end

local function readFile(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a")
  f:close()
  return s
end

local function installedIds(addonsDir)
  local ids = {}
  local dirs = WINDOWS and listLines('dir /b /ad "' .. addonsDir:gsub("/", "\\") .. '" 2>nul')
    or listLines('ls -1 "' .. addonsDir .. '" 2>/dev/null')
  for _, d in ipairs(dirs) do
    if d:find("^Keystone") then
      local toc = readFile(addonsDir .. "/" .. d .. "/" .. d .. ".toc")
      local id = toc and A.IdsFromToc(toc)
      if id then ids[id] = true end
      local luaFiles = WINDOWS and listLines('dir /b "' .. (addonsDir .. "/" .. d):gsub("/", "\\") .. '\\*.lua" 2>nul')
        or listLines('ls -1 "' .. addonsDir .. "/" .. d .. '" 2>/dev/null | grep "\\.lua$"')
      for _, f in ipairs(luaFiles) do
        local src = readFile(addonsDir .. "/" .. d .. "/" .. f)
        for _, aid in ipairs(src and A.IdsFromLua(src) or {}) do ids[aid] = true end
      end
    end
  end
  return ids
end

local function main(args)
  local target, outPath
  local i = 1
  while args[i] do
    if args[i] == "--out" then outPath = args[i + 1] i = i + 2
    else target = args[i] i = i + 1 end
  end
  local here = (args[0] or ""):match("^(.*)[/\\]Keystone[/\\]tools[/\\]analyze%.lua$")
  local addonsDir = here and here ~= "" and here or "."
  target = target or (addonsDir .. "/../../WTF")
  local files = isDir(target) and findSavedVariables(target) or { target }
  if #files == 0 then
    io.stderr:write("no Keystone SavedVariables found under " .. target .. "\n")
    os.exit(1)
  end
  local installed = installedIds(addonsDir)
  local parts = {}
  for _, file in ipairs(files) do
    local env, err = A.LoadFile(file)
    if not env then
      parts[#parts + 1] = "# Keystone analysis\n\nCould not read " .. file .. ": " .. tostring(err) .. "\n"
    else
      local account = file:match("[/\\]Account[/\\]([^/\\]+)[/\\]") or file
      parts[#parts + 1] = A.Render(A.Analyze(env, installed), "account " .. account)
    end
  end
  local text = table.concat(parts, "\n")
  if outPath then
    local f = assert(io.open(outPath, "wb"))
    f:write(text)
    f:close()
    print("wrote " .. outPath)
  else
    io.write(text)
  end
end

if arg and arg[0] and arg[0]:match("analyze%.lua$") then main(arg) end
return A

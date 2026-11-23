-- Offline analyzer (Keystone/tools/analyze.lua). Runs only under tests/run.lua, not in-game.
local SAMPLE = [[
KeystoneDB = {
  ["profiles"] = { ["Default"] = {
    ["ui"] = { ["theme"] = "Graphite" },
    ["layout"] = { ["xp.bar"] = { ["x"] = 1 }, ["keystone.toasts"] = { ["x"] = 2 } },
    ["layoutPresets"] = { ["Raid"] = { ["layout"] = {} } },
    ["plugins"] = { ["chat.timestamps"] = false, ["old.plugin"] = false },
    ["pins"] = { ["chat.frame"] = "adapter.gone" },
    ["data"] = { ["xp.bar"] = {}, ["old.plugin"] = {} },
    ["settings"] = {}, ["skins"] = {}, ["adapterFeatures"] = {},
  } },
  ["chars"] = {
    ["A-Realm"] = { ["profile"] = "Default", ["skinState"] = { ["adapter.questie"] = {
      ["k1"] = { ["original"] = false, ["applied"] = true }, ["k2"] = { ["original"] = 1, ["user"] = true } } } },
    ["B-"] = { ["profile"] = "Default" },
  },
}
KeystoneTelemetryDB = {
  ["sessions"] = {
    { ["started"] = 100, ["client"] = "1.60.1 / 16001", ["plan"] = { ["xp.bar"] = "active", ["chat.timestamps"] = "active" },
      ["boot"] = { { ["phase"] = "core loaded", ["ms"] = 2 }, { ["phase"] = "discover", ["ms"] = 5000 }, { ["phase"] = "ready", ["ms"] = 5004 } },
      ["perf"] = { ["xp.bar"] = { ["calls"] = 10, ["total"] = 1.5, ["max"] = 0.4, ["maxLabel"] = "Update", ["buckets"] = { 5, 3, 2, 0, 0, 0, 0 } } } },
    { ["started"] = 200, ["client"] = "1.60.1 / 16001", ["plan"] = { ["xp.bar"] = "active", ["chat.timestamps"] = "disabled", ["new.one"] = "active" },
      ["boot"] = { { ["phase"] = "core loaded", ["ms"] = 2 }, { ["phase"] = "login (loading screen)", ["ms"] = 6000 },
        { ["phase"] = "discover", ["ms"] = 6001 }, { ["phase"] = "ready", ["ms"] = 6005 } },
      ["perf"] = { ["xp.bar"] = { ["calls"] = 4, ["total"] = 2.5, ["max"] = 2, ["maxLabel"] = "OnEvent", ["buckets"] = { 0, 0, 0, 3, 1, 0, 0 } } } },
  },
  ["errors"] = { { ["count"] = 1, ["source"] = "a", ["msg"] = "x" }, { ["count"] = 7, ["source"] = "b", ["msg"] = "y|z\nw" } },
  ["logs"] = { { ["level"] = "WARN", ["source"] = "xp.bar", ["msg"] = "m1" }, { ["level"] = "WARN", ["source"] = "xp.bar", ["msg"] = "m2" } },
}
]]

KeystoneSpec("Analyze: loads saved files in a sandbox", function(T, ns)
  local A = ns.Analyze
  local env = assert(A.LoadSource(SAMPLE, "sample"))
  T.ok(env.KeystoneDB and env.KeystoneTelemetryDB, "both tables")
  T.eq((A.LoadSource("os.exit(1)")), nil, "no globals reachable")
  T.eq((A.LoadSource("\27LJ...")), nil, "binary refused")
  T.eq((A.LoadSource("x = ")), nil, "syntax errors reported")
end)

KeystoneSpec("Analyze: boot time separates the loading screen", function(T, ns)
  local A = ns.Analyze
  local s = A.Sessions(assert(A.LoadSource(SAMPLE)).KeystoneTelemetryDB)
  T.eq({ s[1].own, s[1].loading, s[1].exact }, { 6, 4998, false }, "old sessions: approximate")
  T.eq({ s[2].own, s[2].loading, s[2].exact }, { 7, 5998, true })
  T.eq(A.BootTimes({ { phase = "core loaded", ms = 1 } }), nil, "incomplete boot")
end)

KeystoneSpec("Analyze: plan changes, perf trend, errors, logs", function(T, ns)
  local A = ns.Analyze
  local env = assert(A.LoadSource(SAMPLE))
  local r = A.Analyze(env, { ["xp.bar"] = true, ["chat.timestamps"] = true, ["adapter.questie"] = true })
  T.eq(r.planChanges, {
    { session = 2, started = 200, id = "chat.timestamps", from = "active", to = "disabled" },
    { session = 2, started = 200, id = "new.one", to = "active" },
  })
  T.eq(#r.perf, 1)
  T.eq({ r.perf[1].calls, r.perf[1].total, r.perf[1].max, r.perf[1].maxLabel }, { 14, 4, 2, "OnEvent" }, "label of the worst call overall")
  T.eq({ r.perf[1].sessions[1].p95, r.perf[1].sessions[2].p95 }, { 0.3, 5 })
  T.eq({ r.errors[1].count, r.errors[2].count }, { 7, 1 }, "most frequent first")
  T.eq(r.logCounts, { ["xp.bar WARN"] = 2 })
end)

KeystoneSpec("Analyze: profile health and characters", function(T, ns)
  local A = ns.Analyze
  local r = A.Analyze(assert(A.LoadSource(SAMPLE)), { ["xp.bar"] = true, ["chat.timestamps"] = true })
  local p = r.profiles[1]
  T.eq({ p.name, p.characters, p.panels, p.theme }, { "Default", 2, 2, "Graphite" })
  T.eq(p.presets, { "Raid" })
  T.eq(p.disabled, { "chat.timestamps", "old.plugin" })
  T.eq(p.orphans, { "plugins: old.plugin", "data: old.plugin", "pins: adapter.gone" })
  T.eq({ r.characters[1].skinManaged, r.characters[1].skinUser, r.characters[1].noRealm }, { 1, 1, false })
  T.eq(r.characters[2].noRealm, true)
end)

KeystoneSpec("Analyze: report escapes table cells", function(T, ns)
  local A = ns.Analyze
  local text = A.Render(A.Analyze(assert(A.LoadSource(SAMPLE)), nil), "test")
  T.ok(text:find("| 7 | b | y\\|z w |", 1, true), "pipes and newlines escaped")
  T.ok(text:find("Average Keystone boot: 6.5 ms over 2 sessions.", 1, true))
  T.ok(text:find("1 character key has no realm name", 1, true))
  T.ok(A.Render(A.Analyze({}, nil)):find("No Keystone data", 1, true))
end)

KeystoneSpec("Analyze: ids from TOC and Lua sources", function(T, ns)
  local A = ns.Analyze
  T.eq(A.IdsFromToc("## Interface: 16001\n## X-Keystone-Id: xp.bar\n"), "xp.bar")
  T.eq(A.IdsFromToc("## Title: x\n"), nil)
  T.eq(A.IdsFromLua('K:NewAdapter("adapter.a", {}) K:NewPlugin( \'p.b\' )'), { "adapter.a", "p.b" })
end)

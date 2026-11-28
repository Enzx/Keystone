-- Import/export: serializer, envelope, schema, diff and apply. Pure, runs offline.
local function sample()
  return {
    ui = { theme = "Graphite", accentMode = "custom", accent = "FF8800", density = "compact", intensity = "subtle",
      alpha = 0.9, fontScale = 1.1, reducedMotion = true, sound = false, colorblind = false,
      sections = { ["xp.bar"] = { Look = false, Advanced = true } } },
    layout = { ["xp.bar"] = { point = "BOTTOM", rel = "UIParent", relPoint = "BOTTOM", x = 0, y = 48, w = 512, h = 10 } },
    layoutPresets = { Raid = { layout = { ["xp.bar"] = { point = "TOP", x = 0, y = -8 } }, saved = 1700000000 } },
    settings = { ["chat.timestamps"] = { format = "%H:%M", brackets = true } },
    plugins = { ["xp.bar"] = false }, pins = { ["chat.frame"] = "adapter.prat" }, skins = {}, adapterFeatures = {},
    thirdParty = { ["Prat-3.0"] = true },
    elements = { ["xp.bar"] = { look = "bronze", advanced = { font = "Friz Quadrata TT" } } },
  }
end

local function all(ns)
  local s = {}
  for _, p in ipairs(ns.Share.PARTS) do s[p.id] = true end
  return s
end

KeystoneSpec("Share: serializer round-trips data", function(T, ns)
  local S = ns.Share
  local v = { a = 1, b = -2.5, c = "x;y{}S3:", d = true, e = false, [1] = "one", [2.5] = 0.1, nested = { deep = { 1, 2, 3 } } }
  local out = S.Serialize(v)
  T.eq(S.Deserialize(out), v)
  T.eq(S.Serialize(v), out, "output is stable")
  T.eq(S.Deserialize(S.Serialize(1 / 3)), 1 / 3, "doubles survive")
  T.eq(S.Deserialize(S.Serialize("")), "")
end)

KeystoneSpec("Share: serializer refuses what isn't data", function(T, ns)
  local S = ns.Share
  T.fails(function() S.Serialize({ f = function() end }) end, "functions")
  T.fails(function() S.Serialize({ [true] = 1 }) end, "boolean keys")
  T.fails(function() S.Serialize(0 / 0) end, "NaN")
  local loop = {}
  loop.self = loop
  T.fails(function() S.Serialize(loop) end, "cycles")
  local deep = {}
  local cur = deep
  for _ = 1, 20 do cur.x = {} cur = cur.x end
  T.fails(function() S.Serialize(deep) end, "nesting limit")
end)

KeystoneSpec("Share: parser rejects malformed input", function(T, ns)
  local D = ns.Share.Deserialize
  for _, bad in ipairs({ "", "X", "{", "{S1:a}", "S5:ab", "N1e999;", "Nabc;", "{S1:aTS1:aF}", "TT", "{T T}", ("{"):rep(20) }) do
    local v, err = D(bad)
    T.ok(v == nil and err, "should reject " .. bad)
  end
end)

KeystoneSpec("Share: encode/decode with checksum", function(T, ns)
  local S = ns.Share
  local payload = S.Collect(sample(), all(ns), { keystone = "0.1.0", created = 1700000000 })
  local str = assert(S.Encode(payload))
  T.ok(str:sub(1, 5) == "!KS1!", "prefix")
  T.ok(not str:find("[^%w%(%)!]"), "printable alphabet only")
  T.eq(S.Decode(str), payload)
  T.eq(S.Decode("  " .. str:sub(1, 40) .. "\n" .. str:sub(41) .. "\n"), payload, "whitespace from wrapping is ignored")
  local damaged = str:sub(1, 20) .. (str:sub(21, 21) == "a" and "b" or "a") .. str:sub(22)
  T.eq(S.Decode(damaged), nil, "one changed character is caught")
  T.eq(S.Decode(str:sub(1, #str - 10)), nil, "truncated")
  -- Valid compression around a wrong checksum: only the checksum can catch it.
  local LD = (LibStub and LibStub("LibDeflate", true)) or LibDeflate
  local forged = S.PREFIX .. LD:EncodeForPrint(LD:CompressDeflate("00000000" .. S.Serialize(payload)))
  local _, err = S.Decode(forged)
  T.ok(err and err:find("checksum"), tostring(err))
  _, err = S.Decode("hello")
  T.ok(err:find("not a Keystone string"), err)
  _, err = S.Decode("!KS2!abc")
  T.ok(err:find("newer"), err)
end)

KeystoneSpec("Share: schema keeps good values and drops the rest", function(T, ns)
  local S = ns.Share
  local parts, warnings = S.Sanitize({
    appearance = { ui = { theme = "Graphite", accent = "#ff8800", alpha = 7, density = "huge", evil = "x" } },
    layout = { layout = {
      ok = { point = "TOP", x = 10, y = -20, w = 100, h = 20 },
      ["bad|id"] = { point = "TOP" },
      weird = { point = "MIDDLE", x = "far", scale = 2 },
    } },
    settings = { settings = { ["chat.timestamps"] = { format = "%H", nested = { no = print }, data = { list = { { name = "A" } } } } } },
    plugins = { plugins = { a = false, b = true }, pins = { cap = "adapter.x" }, run = "code" },
    mystery = { x = 1 },
  })
  T.eq(parts.appearance.ui, { theme = "Graphite", accent = "FF8800" })
  T.eq(parts.layout.layout, { ok = { point = "TOP", x = 10, y = -20, w = 100, h = 20 }, weird = { scale = 2 } })
  -- A table of plain values passes (a data option's value; the plugin's option check decides what it means), one
  -- holding anything else does not.
  T.eq(parts.settings.settings, { ["chat.timestamps"] = { format = "%H", data = { list = { { name = "A" } } } } })
  T.eq(parts.plugins.plugins, { a = false })
  T.eq(parts.plugins.pins, { cap = "adapter.x" })
  T.eq(parts.mystery, nil)
  local text = table.concat(warnings, "\n")
  for _, needle in ipairs({ "ui.alpha", "ui.density", "ui.evil", "bad|id", "layout.weird.point", "layout.weird.x",
    "nested", "plugins.b", "plugins.run", "mystery" }) do
    T.ok(text:find(needle, 1, true), "warns about " .. needle)
  end
end)

KeystoneSpec("Share: settings page sections are checked", function(T, ns)
  local parts, warnings = ns.Share.Sanitize({ appearance = { ui = { sections = {
    ["xp.bar"] = { Look = false, Advanced = true, Info = "yes" },
    ["status.bar"] = "open",
    ["bad|id"] = { Look = true },
    ["chat.timestamps"] = { ["a|cffff0000b"] = true },
  } } } })
  T.eq(parts.appearance.ui, { sections = { ["xp.bar"] = { Look = false, Advanced = true }, ["chat.timestamps"] = {} } })
  local text = table.concat(warnings, "\n")
  for _, needle in ipairs({ "sections.xp.bar.Info", "sections.status.bar", "bad|id", "chat.timestamps.a|cffff0000b" }) do
    T.ok(text:find(needle, 1, true), "warns about " .. needle)
  end
  T.ok(not text:find("unknown field", 1, true), "sections is a known field")
end)

KeystoneSpec("Share: Read returns present parts and clean meta", function(T, ns)
  local S = ns.Share
  local sel = { layout = true, presets = true }
  local str = assert(S.Encode(S.Collect(sample(), sel, { keystone = "0.1.0", created = 5, extra = "x" })))
  local res = assert(S.Read(str))
  T.eq(res.present, { "layout", "presets" })
  T.eq(res.meta, { keystone = "0.1.0", created = 5 })
  T.eq(#res.warnings, 0)
end)

KeystoneSpec("Share: diff, apply and restore", function(T, ns)
  local S = ns.Share
  local defaults = { ui = { theme = "Modern Dark", accent = "5B8CFF", density = "comfortable" }, layout = {} }
  local profile = {
    ui = { theme = "Modern Dark", accent = "5B8CFF", density = "comfortable" },
    layout = { ["xp.bar"] = { point = "BOTTOM", x = 0, y = 40 }, old = { point = "TOP", x = 1, y = 1 } },
    settings = { keep = { a = 1 } },
  }
  local parts = {
    appearance = { ui = { theme = "Graphite" } },
    layout = { layout = { ["xp.bar"] = { point = "BOTTOM", x = 0, y = 48 } } },
  }
  local sel = { appearance = true, layout = true }
  local changes = S.Diff(profile, parts, sel, defaults)
  T.eq(changes, {
    { path = "layout.old.point", old = "TOP" }, { path = "layout.old.x", old = 1 }, { path = "layout.old.y", old = 1 },
    { path = "layout.xp.bar.y", old = 40, new = 48 },
    { path = "ui.theme", old = "Modern Dark", new = "Graphite" },
  })
  T.eq(S.Diff(profile, parts, { layout = true }, defaults)[1].path, "layout.old.point", "only selected parts")
  local before = { ui = profile.ui, layout = profile.layout }
  local snap = S.Apply(profile, parts, sel, defaults)
  T.eq(profile.ui, { theme = "Graphite", accent = "5B8CFF", density = "comfortable" }, "defaults fill the gaps")
  T.eq(profile.layout, { ["xp.bar"] = { point = "BOTTOM", x = 0, y = 48 } })
  T.eq(profile.settings, { keep = { a = 1 } }, "unselected keys untouched")
  T.ok(profile.ui ~= parts.appearance.ui, "applied values are copies")
  S.Restore(profile, snap)
  T.ok(profile.ui == before.ui and profile.layout == before.layout, "restore puts the old tables back")
end)

KeystoneSpec("Share: full round trip through every part", function(T, ns)
  local S = ns.Share
  local src = sample()
  local res = assert(S.Read(assert(S.Encode(S.Collect(src, all(ns), {})))))
  T.eq(#res.warnings, 0, "a real profile exports without warnings")
  local dst = { ui = {}, layout = {}, layoutPresets = {}, settings = {}, plugins = {}, pins = {}, skins = {}, adapterFeatures = {}, thirdParty = {},
    elements = {} }
  S.Apply(dst, res.parts, all(ns), {})
  T.eq(dst, src)
  T.eq(#S.Diff(dst, res.parts, all(ns), {}), 0, "nothing left to change")
end)

KeystoneSpec("Layout: preset names", function(T, ns)
  local V = ns.Layout.ValidPresetName
  T.eq(V("  Raid  "), "Raid")
  T.eq((V("")), nil)
  T.eq((V(("x"):rep(33))), nil)
  T.eq((V("a|cffff0000b")), nil)
  T.eq(V(("x"):rep(32)), ("x"):rep(32))
end)

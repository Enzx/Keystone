-- Run Keystone's pure-Lua specs outside the game (Lua 5.1 / LuaJIT):
--   cd Interface/AddOns && luajit Keystone/tests/run.lua
-- In-game specs (leak test) run with /ks selftest.
local root = (arg and arg[0] and arg[0]:match("^(.*)Keystone[/\\]tests[/\\]run%.lua$")) or ""

local ns = {}
local function load(path)
  local chunk = assert(loadfile(root .. path))
  chunk("Keystone", ns)
end

-- The files a TOC lists, in its order, as paths from the AddOns folder (Keystone/tests/host.lua reads TOCs the same
-- way): the list stays the game's, so a file added to a TOC is loaded here too.
local function tocFiles(folder)
  local out = {}
  for line in assert(io.open(root .. folder .. "/" .. folder .. ".toc", "r")):lines() do
    line = line:gsub("\r$", ""):gsub("^%s+", ""):gsub("%s+$", "")
    if line ~= "" and not line:match("^#") then out[#out + 1] = folder .. "/" .. line:gsub("\\", "/") end
  end
  return out
end

-- Without LibStub, LibDeflate only returns itself; Share falls back to the LibDeflate global.
LibDeflate = assert(loadfile(root .. "Keystone/Libs/LibDeflate/LibDeflate.lua"))()

-- The host's pure parts, loaded in the TOC's order. The job scheduler makes its driver frame and reads the clock at
-- load, and runs a job's callbacks through Guard: offline Telemetry, Guard and Jobs see a stub frame and a clock the
-- Jobs spec moves by hand (ns.TestGame); every other name is the real global. The rest of the host (the lifecycle,
-- the settings window, frames) runs on the offline host (Keystone/tests/host.lua) or only in the game.
local PURE = {
  ["Core/Util.lua"] = true, ["Core/Format.lua"] = true, ["Core/Semver.lua"] = true, ["Core/Manifest.lua"] = true,
  ["Core/Resolver.lua"] = true, ["Core/Profile.lua"] = true, ["Core/Storage.lua"] = true, ["Core/Presets.lua"] = true,
  ["Core/Share.lua"] = true, ["UI/Theme.lua"] = true, ["UI/Tooltip.lua"] = true, ["UI/Media.lua"] = true,
  ["UI/Widgets.lua"] = true, ["UI/Layout.lua"] = true, ["UI/Elements.lua"] = true, ["UI/Reset.lua"] = true,
  ["UI/Skins.lua"] = true, ["UI/ArtBrowser.lua"] = true, ["UI/Welcome.lua"] = true,
}
local STUBBED = { ["Core/Telemetry.lua"] = true, ["Core/Guard.lua"] = true, ["Core/Jobs.lua"] = true }

local game = { now = 0, frames = {} }
ns.TestGame = game
local stubs = setmetatable({
  CreateFrame = function()
    local f = { shown = true, scripts = {} }
    function f:Show() self.shown = true end
    function f:Hide() self.shown = false end
    function f:SetScript(name, fn) self.scripts[name] = fn end
    game.frames[#game.frames + 1] = f
    return f
  end,
  debugprofilestop = function() return game.now end,
  InCombatLockdown = function() return false end,
  time = os.time,
}, { __index = _G })
for _, f in ipairs(tocFiles("Keystone")) do
  local rel = f:sub(#"Keystone/" + 1)
  if PURE[rel] then
    load(f)
  elseif STUBBED[rel] then
    local chunk = assert(loadfile(root .. f))
    setfenv(chunk, stubs)
    chunk("Keystone", ns)
  end
end

-- The specs: Keystone_Dev's (its TOC's, but the sandbox plugins, which need the game), then the offline-only ones.
local specs = {}
for _, f in ipairs(tocFiles("Keystone_Dev")) do
  if f:match("%.lua$") and not f:match("/Sandbox%.lua$") then specs[#specs + 1] = f end
end
for _, name in ipairs({
  "Analyze", -- the analyzer runs outside the game
  "Jobs", -- it moves the stub clock above
  "XPStats", "StatusBar", "UnitFrames", "UnitFramesTiles", "ClassicExtras", "RaidFrames", -- plugins load on demand
  "Contracts", "Adapters", "Leaks", "Host", "Tocs", "Routes", -- on the offline host, tests/host.lua
  "Minimap", "Panes", "UnitFramesLayouts", "Conditions", "ActionBars", "ActionBarsPaging", "ActionBarsButtons",
  "ActionBarsOther", "CombatLog", "Chat", -- Combat Log and Chat load on demand too
}) do specs[#specs + 1] = "Keystone/tests/specs/" .. name .. ".lua" end
for _, f in ipairs(specs) do assert(loadfile(root .. f))() end

ns.Analyze = assert(loadfile(root .. "Keystone/tools/analyze.lua"))()
local xp = {}
assert(loadfile(root .. "Keystone_XPBar/Stats.lua"))("Keystone_XPBar", xp)
ns.XPStats = xp.Stats
local sb = {}
assert(loadfile(root .. "Keystone_StatusBar/Pack.lua"))("Keystone_StatusBar", sb)
ns.StatusPack = sb.Pack
local uf = {}
for _, f in ipairs({ "Model", "AuraModel", "LookModel", "PartyModel" }) do
  assert(loadfile(root .. "Keystone_UnitFrames/" .. f .. ".lua"))("Keystone_UnitFrames", uf)
end
assert(loadfile(root .. "Keystone_UnitFrames/LayoutModel.lua"))("Keystone_UnitFrames", uf)
uf.Model.F = ns.Format
ns.UnitModel = uf.Model
local ce = {}
assert(loadfile(root .. "Keystone_ClassicExtras/Swing.lua"))("Keystone_ClassicExtras", ce)
ns.Swing = ce.Swing
local rf = {}
assert(loadfile(root .. "Keystone_RaidFrames/Model.lua"))("Keystone_RaidFrames", rf)
ns.RaidModel = rf.Model
local mm = {}
assert(loadfile(root .. "Keystone_Minimap/Model.lua"))("Keystone_Minimap", mm)
ns.MinimapModel = mm.Model
local pn = {}
assert(loadfile(root .. "Keystone_Panes/Model.lua"))("Keystone_Panes", pn)
ns.PaneModel = pn.Model
local ab = {}
for _, f in ipairs({ "Model", "PagingModel", "ButtonModel", "OtherModel" }) do
  assert(loadfile(root .. "Keystone_ActionBars/" .. f .. ".lua"))("Keystone_ActionBars", ab)
end
ab.K = { ParseVisibility = ns.Layout.ParseVisibility } -- the host's rule reading, as Plugin.lua's K gives it
ns.ActionBarsModel, ns.ActionBarsPaging = ab.Model, ab.PagingModel
ns.ActionBarsButtons, ns.ActionBarsOther = ab.ButtonModel, ab.OtherModel

local passed, failed, failures, asserts = KeystoneDevRunner.Run(ns, false)
for _, f in ipairs(failures) do print("FAIL " .. f) end
print(("%d passed, %d failed, %d assertions"):format(passed, failed, asserts))
os.exit(failed == 0 and 0 or 1)

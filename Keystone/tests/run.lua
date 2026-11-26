-- Run Keystone's pure-Lua specs outside the game (Lua 5.1 / LuaJIT):
--   cd Interface/AddOns && luajit Keystone/tests/run.lua
-- In-game specs (leak test) run with /ks selftest.
local root = (arg and arg[0] and arg[0]:match("^(.*)Keystone[/\\]tests[/\\]run%.lua$")) or ""

local ns = {}
local function load(path)
  local chunk = assert(loadfile(root .. path))
  chunk("Keystone", ns)
end

-- Without LibStub, LibDeflate only returns itself; Share falls back to the LibDeflate global.
LibDeflate = assert(loadfile(root .. "Keystone/Libs/LibDeflate/LibDeflate.lua"))()

for _, f in ipairs({
  "Keystone/Core/Util.lua",
  "Keystone/Core/Format.lua",
  "Keystone/Core/Share.lua",
  "Keystone/UI/Skins.lua",
  "Keystone/UI/Theme.lua",
  "Keystone/UI/Tooltip.lua",
  "Keystone/UI/Media.lua",
  "Keystone/UI/ArtBrowser.lua",
  "Keystone/UI/Widgets.lua",
  "Keystone/Core/Storage.lua",
  "Keystone/Core/Semver.lua",
  "Keystone/Core/Manifest.lua",
  "Keystone/Core/Resolver.lua",
  "Keystone/UI/Layout.lua",
  "Keystone/UI/Elements.lua",
  "Keystone/UI/Welcome.lua",
  "Keystone/UI/Reset.lua",
  "Keystone/Core/Presets.lua",
}) do load(f) end

-- The job scheduler makes its driver frame and reads the clock at load, and runs a job's callbacks through Guard.
-- Offline these three files see a stub frame and a clock the Jobs spec moves by hand (ns.TestGame); every other
-- name is the real global.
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
for _, f in ipairs({ "Keystone/Core/Telemetry.lua", "Keystone/Core/Guard.lua", "Keystone/Core/Jobs.lua" }) do
  local chunk = assert(loadfile(root .. f))
  setfenv(chunk, stubs)
  chunk("Keystone", ns)
end

for _, f in ipairs({
  "Keystone_Dev/Runner.lua",
  "Keystone_Dev/Specs/Semver.lua",
  "Keystone_Dev/Specs/Manifest.lua",
  "Keystone_Dev/Specs/Resolver.lua",
  "Keystone_Dev/Specs/Visibility.lua",
  "Keystone_Dev/Specs/Share.lua",
  "Keystone_Dev/Specs/Skins.lua",
  "Keystone_Dev/Specs/Docking.lua",
  "Keystone_Dev/Specs/Storage.lua",
  "Keystone_Dev/Specs/Themes.lua",
  "Keystone_Dev/Specs/DesignLanguage.lua",
  "Keystone_Dev/Specs/Elements.lua",
  "Keystone_Dev/Specs/Reset.lua",
  "Keystone/tests/specs/Analyze.lua", -- offline-only (the analyzer runs outside the game)
  "Keystone/tests/specs/Jobs.lua", -- offline-only (it moves the stub clock above)
  "Keystone/tests/specs/XPStats.lua", -- offline-only (the XP bar plugin loads on demand)
  "Keystone/tests/specs/StatusBar.lua", -- offline-only (likewise)
  "Keystone/tests/specs/UnitFrames.lua", -- offline-only (likewise)
  "Keystone/tests/specs/UnitFramesTiles.lua", -- offline-only (likewise)
  "Keystone/tests/specs/ClassicExtras.lua", -- offline-only (likewise)
  "Keystone/tests/specs/RaidFrames.lua", -- offline-only (likewise)
  "Keystone/tests/specs/Contracts.lua", -- offline-only (on the stubbed host, tests/host.lua)
  "Keystone/tests/specs/Adapters.lua", -- offline-only (likewise)
  "Keystone/tests/specs/Leaks.lua", -- offline-only (likewise)
}) do assert(loadfile(root .. f))() end

ns.Analyze = assert(loadfile(root .. "Keystone/tools/analyze.lua"))()
local xp = {}
assert(loadfile(root .. "Keystone_XPBar/Stats.lua"))("Keystone_XPBar", xp)
ns.XPStats = xp.Stats
local sb = {}
assert(loadfile(root .. "Keystone_StatusBar/Pack.lua"))("Keystone_StatusBar", sb)
ns.StatusPack = sb.Pack
local uf = {}
assert(loadfile(root .. "Keystone_UnitFrames/Model.lua"))("Keystone_UnitFrames", uf)
uf.Model.F = ns.Format
ns.UnitModel = uf.Model
local ce = {}
assert(loadfile(root .. "Keystone_ClassicExtras/Swing.lua"))("Keystone_ClassicExtras", ce)
ns.Swing = ce.Swing
local rf = {}
assert(loadfile(root .. "Keystone_RaidFrames/Model.lua"))("Keystone_RaidFrames", rf)
ns.RaidModel = rf.Model

local passed, failed, failures, asserts = KeystoneDevRunner.Run(ns, false)
for _, f in ipairs(failures) do print("FAIL " .. f) end
print(("%d passed, %d failed, %d assertions"):format(passed, failed, asserts))
os.exit(failed == 0 and 0 or 1)

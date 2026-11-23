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
  "Keystone/Core/Share.lua",
  "Keystone/UI/Skins.lua",
  "Keystone/UI/Theme.lua",
  "Keystone/UI/Media.lua",
  "Keystone/UI/ArtBrowser.lua",
  "Keystone/UI/Widgets.lua",
  "Keystone/Core/Storage.lua",
  "Keystone/Core/Semver.lua",
  "Keystone/Core/Manifest.lua",
  "Keystone/Core/Resolver.lua",
  "Keystone/UI/Layout.lua",
}) do load(f) end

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
  "Keystone/tests/specs/Analyze.lua", -- offline-only (the analyzer runs outside the game)
}) do assert(loadfile(root .. f))() end

ns.Analyze = assert(loadfile(root .. "Keystone/tools/analyze.lua"))()

local passed, failed, failures, asserts = KeystoneDevRunner.Run(ns, false)
for _, f in ipairs(failures) do print("FAIL " .. f) end
print(("%d passed, %d failed, %d assertions"):format(passed, failed, asserts))
os.exit(failed == 0 and 0 or 1)

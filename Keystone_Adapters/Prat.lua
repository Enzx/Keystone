-- Prat-3.0: provides chat.frame (Prat draws into the default chat frames) and exposes its modules
-- as feature toggles, mirroring what Prat's own options screen does.
local _, A = ...
local K = LibStub("Keystone-1.0")

local function pratAddon() return Prat and Prat.Addon end

local function moduleFeatures()
  local addon = pratAddon()
  local out = {}
  if not addon or not addon.IterateModules then return out end
  for name, module in addon:IterateModules() do
    out[name] = {
      label = (name:gsub("^Prat_", "")),
      get = function() return module:IsEnabled() end,
      set = function(on)
        if Prat.db and Prat.db.profile and Prat.db.profile.modules then
          Prat.db.profile.modules[name] = on and 3 or 2
        end
        if module.db and module.db.profile then module.db.profile.on = on and true or false end
        if on then module:Enable() else module:Disable() end
      end,
    }
  end
  return out
end

K:NewAdapter("adapter.prat", {
  title = "Prat-3.0",
  target = "Prat-3.0",
  versions = ">=3.9 <4",
  version = "1.0.0",
  priority = 60,
  provides = { "chat.frame@1" },
  detect = function() return pratAddon() ~= nil end,
  activate = function() return { ["chat.frame"] = A.BlizzardChatImpl("Prat-3.0") } end,
  deactivate = function() A.ClearChatModifiers() end,
  features = moduleFeatures,
})

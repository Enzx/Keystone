-- Chattynator: provides chat.frame through Chattynator.API (non-destructive display modifiers).
local _, A = ...
local K = LibStub("Keystone-1.0")

local function api() return Chattynator and Chattynator.API end

local wrappers = {} -- fn -> Chattynator modifier

local function impl()
  local i = {}
  function i:AddModifier(fn)
    if wrappers[fn] then return end
    local w = function(data)
      if type(data) == "table" and type(data.text) == "string" then
        local ok, result = pcall(fn, data.text)
        if ok and type(result) == "string" then data.text = result end
      end
    end
    wrappers[fn] = w
    api().AddModifier(w)
  end
  function i:RemoveModifier(fn)
    local w = wrappers[fn]
    if not w then return end
    wrappers[fn] = nil
    api().RemoveModifier(w)
  end
  function i:Print(text, r, g, b)
    if api().AddMessageToWindowAndTab then api().AddMessageToWindowAndTab(1, 1, text, r, g, b) else print(text) end
  end
  function i:GetName() return "Chattynator" end
  return i
end

K:NewAdapter("adapter.chattynator", {
  title = "Chattynator",
  target = "Chattynator",
  versions = ">=200",
  version = "1.0.0",
  priority = 60,
  provides = { "chat.frame@1" },
  detect = function()
    local a = api()
    return a ~= nil and type(a.AddModifier) == "function" and type(a.RemoveModifier) == "function"
  end,
  activate = function() return { ["chat.frame"] = impl() } end,
  deactivate = function()
    for fn, w in pairs(wrappers) do
      api().RemoveModifier(w)
      wrappers[fn] = nil
    end
  end,
})

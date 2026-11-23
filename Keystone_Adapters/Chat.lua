-- chat.frame on the default chat frames (also used by Prat-3.0, which draws into the same frames).
-- Each ChatFrameN.AddMessage is wrapped once and never unwrapped (unwrapping could clobber another
-- addon that wrapped after us); with no modifiers registered the wrapper is a plain pass-through.
local _, A = ...
local K = LibStub("Keystone-1.0")

local wrapped = {}
local modifiers = {}

local function apply(text)
  for i = 1, #modifiers do
    local ok, result = pcall(modifiers[i], text)
    if ok and type(result) == "string" then text = result end
  end
  return text
end

local function wrapFrames()
  for i = 1, (NUM_CHAT_WINDOWS or 10) do
    local frame = _G["ChatFrame" .. i]
    if frame and frame ~= ChatFrame2 and not wrapped[frame] then
      local original = frame.AddMessage
      wrapped[frame] = original
      frame.AddMessage = function(self, text, ...)
        if #modifiers > 0 and type(text) == "string" then text = apply(text) end
        return original(self, text, ...)
      end
    end
  end
end

function A.BlizzardChatImpl(name)
  local impl = {}
  function impl:AddModifier(fn)
    wrapFrames()
    for i = 1, #modifiers do if modifiers[i] == fn then return end end
    modifiers[#modifiers + 1] = fn
  end
  function impl:RemoveModifier(fn)
    for i = #modifiers, 1, -1 do if modifiers[i] == fn then table.remove(modifiers, i) end end
  end
  function impl:Print(text, r, g, b) DEFAULT_CHAT_FRAME:AddMessage(text, r, g, b) end
  function impl:GetName() return name end
  return impl
end

function A.ClearChatModifiers()
  for i = #modifiers, 1, -1 do modifiers[i] = nil end
end

K:NewAdapter("adapter.blizzardchat", {
  title = "Default chat",
  version = "1.0.0",
  priority = 10, -- lowest: used only when no chat addon provides chat.frame
  provides = { "chat.frame@1" },
  activate = function() return { ["chat.frame"] = A.BlizzardChatImpl("Default chat") } end,
  deactivate = function() A.ClearChatModifiers() end,
})

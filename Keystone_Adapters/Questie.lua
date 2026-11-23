-- Questie: provides quest.db (ready state, quest update events, objective icons) via Questie.API.
-- Questie has no unregister API, so one internal callback fans out to Keystone listeners,
-- which can be removed again with :Off(token).
local _, A = ...
local K = LibStub("Keystone-1.0")

local function api() return Questie and Questie.API end

local listeners, readyListeners = {}, {}
local hooked, active = false, false
local nextToken = 0

local function hookOnce()
  if hooked then return end
  hooked = true
  api().RegisterForQuestUpdates(function(questId, objectiveIndex, reason)
    if not active then return end
    for _, fn in pairs(listeners) do pcall(fn, questId, objectiveIndex, reason) end
  end)
  api().RegisterOnReady(function()
    if not active then return end
    for token, fn in pairs(readyListeners) do
      readyListeners[token] = nil
      pcall(fn)
    end
  end)
end

local function impl()
  local i = {}
  function i:IsReady() return api().isReady == true end
  function i:OnReady(fn)
    if api().isReady then pcall(fn) return nil end
    nextToken = nextToken + 1
    readyListeners[nextToken] = fn
    return nextToken
  end
  function i:OnQuestUpdate(fn)
    nextToken = nextToken + 1
    listeners[nextToken] = fn
    return nextToken
  end
  function i:Off(token)
    listeners[token] = nil
    readyListeners[token] = nil
  end
  function i:GetObjectiveIconForUnit(guid)
    if api().GetQuestObjectiveIconForUnit then return api().GetQuestObjectiveIconForUnit(guid) end
  end
  function i:GetName() return "Questie" end
  return i
end

K:NewAdapter("adapter.questie", {
  title = "Questie",
  target = "Questie",
  versions = ">=10",
  version = "1.0.0",
  priority = 60,
  provides = { "quest.db@1" },
  detect = function()
    local a = api()
    return a ~= nil and type(a.RegisterForQuestUpdates) == "function" and type(a.RegisterOnReady) == "function"
  end,
  activate = function()
    hookOnce()
    active = true
    return { ["quest.db"] = impl() }
  end,
  deactivate = function()
    active = false
    wipe(listeners)
    wipe(readyListeners)
  end,
})

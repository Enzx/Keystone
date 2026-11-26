-- Questie: provides quest.db (ready state, quest update events, objective icons) via Questie.API, and skins
-- Questie's tracker through its own settings.
-- Questie has no unregister API, so one internal callback fans out to Keystone listeners,
-- which can be removed again with :Off(token).
-- No plugin uses quest.db yet: it is kept for the quest plugins planned on top of it, and the tracker skin works
-- without a consumer.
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
  versions = ">=10 <13", -- tested with 12.12 (Questie_Forever.toc); a new major version may change Questie.API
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
  -- Tracker skin through Questie's own settings: Keystone fonts (by LibSharedMedia name, only when the
  -- font pack is installed; sizes stay yours) and a Modern Dark background without the white border.
  skin = {
    entries = function(theme)
      local function setting(key, want)
        return {
          key = key, want = want,
          get = function() return Questie.db.profile[key] end,
          set = function(v) Questie.db.profile[key] = v end,
        }
      end
      -- Questie draws light text: on light themes (Parchment) keep its background dark.
      local r, g, b
      if theme.Tone and theme:Tone() == "light" then r, g, b = 0.11, 0.08, 0.055 else r, g, b = theme:C("surface1") end
      local round = function(x) return math.floor(x * 1000 + 0.5) / 1000 end
      local bg = { r = round(r), g = round(g), b = round(b), a = round(math.min(0.8, theme:UI().alpha or 0.8)) }
      local titleFace, bodyFace = theme:FontFace("title"), theme:FontFace("body")
      return {
        setting("trackerFontHeader", titleFace),
        setting("trackerFontZone", titleFace),
        setting("trackerFontQuest", bodyFace),
        setting("trackerFontObjective", bodyFace),
        setting("trackerBackdropEnabled", true),
        setting("currentBackdropEnabled", true),
        setting("trackerBorderEnabled", false),
        setting("currentBorderEnabled", false),
        setting("trackerBackdropColor", bg),
      }
    end,
    -- Same steps Questie's own options take after these settings change.
    refresh = function()
      local db = Questie.db.profile
      local base = QuestieLoader:ImportModule("TrackerBaseFrame").baseFrame
      if base then
        local c = db.trackerBackdropColor
        if db.trackerBackdropEnabled and not db.trackerBackdropFader then
          base:SetBackdropColor(c.r, c.g, c.b, c.a)
        else
          base:SetBackdropColor(0, 0, 0, 0)
        end
        if db.trackerBorderEnabled and not db.trackerBackdropFader then
          base:SetBackdropBorderColor(1, 1, 1, c.a)
        else
          base:SetBackdropBorderColor(1, 1, 1, 0)
        end
      end
      local tracker = QuestieLoader:ImportModule("QuestieTracker")
      tracker:UpdateFormatting()
      tracker:Update()
    end,
  },
})

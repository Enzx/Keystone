-- Keystone: built-in capability contracts. A plugin defines the contract of a capability it brings with
-- K:DefineContract (Core/API.lua); these are the core's own, and no plugin can replace them.
local _, ns = ...
local R = ns.Registry

local function define(name, def) assert(R:DefineContract(name, def, true)) end

-- Chat output. Modifiers are functions text -> text, applied before a line is displayed.
define("chat.frame", {
  exclusive = true,
  methods = { "AddModifier", "RemoveModifier", "Print", "GetName" },
  description = "The addon that draws chat. Prat-3.0, Chattynator or the default chat frames.",
})

-- Quest data/events from a quest addon.
define("quest.db", {
  exclusive = true,
  methods = { "IsReady", "OnReady", "OnQuestUpdate", "Off", "GetObjectiveIconForUnit", "GetName" },
  description = "Quest database and quest update events (Questie).",
})

-- Something that displays experience; shared so several displays can coexist. Embed(host)/Release/Placed/Visible
-- let a host like the status bar carry it; Snapshot returns the readings (XP/h, time to level) or nil.
define("xp.display", {
  exclusive = false,
  methods = { "Wake", "Embed", "Release", "Placed", "Visible", "Snapshot" },
  description = "An experience bar or display.",
})

-- Media packs register fonts/textures/sounds; no methods required.
define("media.pack", { exclusive = false, methods = {} })

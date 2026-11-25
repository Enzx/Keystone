-- Keystone: built-in capability contracts.
local _, ns = ...
local R = ns.Registry

-- Chat output. Modifiers are functions text -> text, applied before a line is displayed.
R:DefineContract("chat.frame", {
  major = 1,
  exclusive = true,
  methods = { "AddModifier", "RemoveModifier", "Print", "GetName" },
  description = "The addon that draws chat. Prat-3.0, Chattynator or the default chat frames.",
})

-- Quest data/events from a quest addon.
R:DefineContract("quest.db", {
  major = 1,
  exclusive = true,
  methods = { "IsReady", "OnReady", "OnQuestUpdate", "Off", "GetObjectiveIconForUnit", "GetName" },
  description = "Quest database and quest update events (Questie).",
})

-- Something that displays experience; shared so several displays can coexist. Embed(host)/Release/Placed/Visible
-- let a host like the status bar carry it; Snapshot returns the readings (XP/h, time to level) or nil.
R:DefineContract("xp.display", {
  major = 1,
  exclusive = false,
  methods = { "Wake", "Embed", "Release", "Placed", "Visible", "Snapshot" },
  description = "An experience bar or display.",
})

-- Media packs register fonts/textures/sounds; no methods required.
R:DefineContract("media.pack", { major = 1, exclusive = false, methods = {} })

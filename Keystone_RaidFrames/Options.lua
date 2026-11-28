-- Keystone raid frames: the plugin object, and the options with the role preset, their dependencies and the route
-- each one's change takes.
local _, R = ...
local Model = R.Model
local K = LibStub("Keystone-1.0")
local P = K:NewPlugin("raid.frames")
P.title = "Raid Frames"
R.Plugin = P
R.Shared = {} -- helpers more than one of the plugin's files uses

-- The role preset ----------------------------------------------------------------------------------------------
-- "Set up for" changes defaults, not choices: the settings below inherit from it while the player hasn't set them,
-- and once set they keep the player's value (the host stores only what differs from the inherited value; Reset
-- hands a setting back to the preset). "Your role" (the default) is the role you play: the group's assigned role,
-- else the one picked for this character (ctx:PlayerRole), Damage when there is none. The exact sizes under
-- Advanced inherit from Cell size the same way. P.ctx is set from OnInitialize on; before that (the page of a
-- plugin never enabled) the plain default applies.

-- The role the preset uses now: "healer", "tank" or "damage".
function P:SetupRole()
  local ctx = self.ctx
  if not ctx then return "damage" end
  local setupFor = ctx:Get("setupFor")
  return Model.ResolveRole(setupFor, setupFor == "role" and ctx.PlayerRole and (ctx:PlayerRole()) or nil)
end

local function fromRole(key)
  return function()
    if not P.ctx then return nil end
    return Model.RoleDefault(P:SetupRole(), key)
  end
end

local function fromSize(field)
  return function()
    local ctx = P.ctx
    if not ctx then return nil end
    return Model.Size(ctx:Get("size"))[field]
  end
end

local FROM_ROLE = "from Set up for"
local FROM_SIZE = "from Cell size"

-- The texts' color until one is picked: the theme's value color (Blizzard's names: white).
local THEME_COLOR = { color = { inherit = function() return P.ctx and P.ctx:Theme():HudHex("value") end,
  inheritLabel = "the theme's value color" } }

-- The 3x3 grid's places (K.Spots): the eight outer cells, and the middle where given.
local function spots(middle) return K.Spots(middle) end

-- The icons a cell can show, for the Indicators section: each a toggle and its place on the cell, picked on the
-- 3x3 grid (the unit frames use the same keys and labels). Icons at one place line up side by side
-- (Model.PlaceIcons).
local ICONS = {
  { key = "roleIcon", label = "Role icon", hint = "tank, healer or damage", place = "tl" },
  { key = "leaderIcon", label = "Leader and assist", hint = "the group leader's crown; in a raid the assistants' mark too",
    place = "tl" },
  { key = "raidMarker", label = "Raid marker", hint = "skull, cross and the others", place = "tr" },
  { key = "readyIcon", label = "Ready check", hint = "a check mark, a cross or a question mark while a ready check runs",
    place = "middle", middle = true },
}
local function iconToggles()
  local list = {}
  for _, item in ipairs(ICONS) do
    list[#list + 1] = { key = item.key, type = "toggle", label = item.label, default = true, hint = item.hint,
      refresh = "places" }
    list[#list + 1] = { key = item.key .. "Place", type = "select", widget = "spots", label = item.label .. " place",
      default = item.place, values = spots(item.middle and "middle" or nil),
      hint = item.middle and "on the cell; the middle is over the name" or "on the cell; icons at one place line up",
      requires = item.key, refresh = "places" }
  end
  return list
end

-- Every panel the raid frames can have, for Reset position: the one for the raid, and one per group and the pets'.
local PANEL_IDS = { Model.PANEL }
for _, key in ipairs(Model.HeaderKeys(true)) do PANEL_IDS[#PANEL_IDS + 1] = Model.GroupPanel(key) end
PANEL_IDS[#PANEL_IDS + 1] = { hint = "the raid's panel, or each group's" }

local function join(...)
  local out = {}
  for i = 1, select("#", ...) do
    for _, o in ipairs((select(i, ...))) do out[#out + 1] = o end
  end
  return out
end

-- Sections follow the design language: Look, Content, the raid frames' own (Layout, Auras, Highlights, Indicators),
-- Visibility, Advanced.
--
-- refresh names the route a change takes (P.routes, RaidFrames.lua); every route marks what is to be done and the
-- work runs once on the next frame, however many settings changed:
--   "cells"       every cell's look and contents (the aura containers' filters, the swipe), and the test raid
--   "preview"     the test raid only
--   "look"        the look: every panel's look in the style popover follows it, then as "places" (its edge)
--   "role"        Set up for: the power bar's events, the headers (the cell size), the places, every cell
--   "layout"      sizes, grouping, panels and places: the headers and the aura icons' places (out of combat), and
--                 every cell
--   "pets"        the pets' events, then as "layout"
--   "places"      where the icons and the aura icons go on each cell (the aura icons out of combat), every cell
--   "power"       the power bar's events, the places (its room at the bottom), every cell
--   "visibility"  the panels' visibility rules and idle fade
--   "blizzard"    hiding or giving back Blizzard's raid frames (out of combat)
-- The light under the mouse has none: it is drawn as the mouse comes.
P.options = join({
  K.Options.Header("Look"),
  -- The one panel, or with Panels: One per group the first group's (every raid panel wears the same look).
  K.Options.Element(function(_, get) return get("panels") == "group" and Model.GroupPanel(1) or Model.PANEL end),
  -- The look itself is picked in the style popover (Model.HOST_LOOKS); the popover's onLook stores it here.
  { key = "look", type = "select", label = "Look", default = "theme", values = Model.LOOKS, hidden = true,
    refresh = "look" },
  { key = "setupFor", type = "select", label = "Set up for", default = "role", values = Model.ROLES,
    hint = "the cell size, power bars, centre debuff and your buffs for the role; what you set yourself stays",
    refresh = "role" },
  -- The cell's size, then how it shrinks in bigger raids (the exact sizes are under Advanced).
  { key = "size", type = "select", label = "Cell size", default = "small", values = Model.SIZES,
    inherit = fromRole("size"), inheritLabel = FROM_ROLE,
    hint = "the size in a raid of up to 10; the exact width and height are under Advanced", refresh = "layout" },
  { key = "adapt", type = "toggle", label = "Smaller cells in big raids", default = true,
    hint = "above 10 members cells get smaller, above 25 smaller again", refresh = "layout" },
  { key = "healthColor", type = "select", label = "Health color", default = "class",
    values = { { value = "class", text = "Class color" }, { value = "theme", text = "Theme color" }, { value = "custom", text = "Custom" } },
    hint = "Class color: each member in its class's color; Theme color: the theme's green", refresh = "cells" },
  { key = "healthCustom", type = "color", label = "Custom health color", default = "3DB85C", refresh = "cells",
    requires = { key = "healthColor", is = "custom", reason = "set Health color to Custom first" } },
  -- Bar textures (texture values of kind statusbar, ARCHITECTURE §7.9): unset, the look's (P:StyleCell). The unit
  -- frames have the same keys and labels, per frame.
  { key = "healthTexture", type = "texture", kind = "statusbar", label = "Health bar texture",
    hint = "incoming heals and shields too; Theme default: the theme's, in Blizzard the game's", refresh = "cells" },
  { key = "powerTexture", type = "texture", kind = "statusbar", label = "Power bar texture",
    hint = "Theme default: the theme's bar texture, in Blizzard the game's", refresh = "cells",
    requires = { key = "power", isNot = "off", reason = "turn on Power bar first" } },
  K.Options.BackgroundOpacity({ refresh = "cells" }),
  -- The always-shown texts: the name sets the size the cell's layout is made for; the status words are a share of
  -- the name's size, one smaller.
  K.Options.Text("name", { label = "Name text", sizeRange = { min = 8, max = 16 }, defaults = { size = 10 }, refresh = "cells",
    hints = { size = "8 to 16, as the cell holds; in a raid of up to 10, one smaller above 25 members" },
    over = { size = { inherit = fromSize("font"), inheritLabel = FROM_SIZE, refresh = "layout" }, color = THEME_COLOR.color } }),
  K.Options.Text("status", { label = "Status text", percent = true, over = THEME_COLOR, refresh = "cells",
    hints = { font = "Dead, Ghost, Offline and AFK", size = "of the name's size, one smaller" } }),

  -- What a cell shows on and under its health bar; the aura icons have a section of their own.
  K.Options.Header("Content"),
  { key = "healthText", type = "select", label = "Health text", default = "off", values = Model.HEALTH_TEXTS,
    hint = "under the name; Missing is empty while the member is at full health", refresh = "cells" },
  K.Options.Text("healthText", { label = "Health text", percent = true, over = THEME_COLOR, refresh = "cells",
    requires = { key = "healthText", isNot = "off", reason = "turn on Health text first" },
    hints = { size = "of the name's size, one smaller" } }),
  { key = "incomingHeals", type = "toggle", label = "Incoming heals", default = true,
    hint = "heals being cast on the member after its health; yours brighter, others' softer", refresh = "cells" },
  { key = "absorbs", type = "toggle", label = "Shields", default = true,
    hint = "damage absorbed by shields, after the incoming heals", refresh = "cells" },
  { key = "power", type = "select", label = "Power bar", default = "off", values = Model.POWER_MODES,
    inherit = fromRole("power"), inheritLabel = FROM_ROLE,
    hint = "a thin bar under the health; Healers only: members whose role is healer", refresh = "power" },
  { key = "afk", type = "toggle", label = "AFK", default = false,
    hint = "the word AFK on members away from the keyboard, in the status text", refresh = "cells" },

  -- Who is in the grid and how it is arranged; the test raid shows it.
  K.Options.Header("Layout"),
  { key = "groupBy", type = "select", label = "Grouped by", default = "group", values = Model.GROUP_BY,
    hint = "Role: tanks, then healers, then damage; Role and Class fill the groups five at a time", refresh = "layout" },
  { key = "sortByName", type = "toggle", label = "Sort by name", default = false,
    hint = "members in each group in name order instead of raid order", refresh = "layout" },
  { key = "direction", type = "select", label = "Groups", default = "columns",
    values = { { value = "columns", text = "Side by side" }, { value = "rows", text = "Stacked" } },
    hint = "Side by side: each group a column; Stacked: each group a row", refresh = "layout" },
  { key = "spacing", type = "range", label = "Spacing", min = 0, max = 10, step = 1, default = 2,
    hint = "pixels between cells; groups get a little more", refresh = "layout" },
  { key = "panels", type = "select", label = "Panels", default = "one", values = Model.PANEL_MODES,
    hint = "One per group: each group and the pets placed on their own, starting where the one panel was",
    refresh = "layout" },
  { key = "pets", type = "toggle", label = "Pets", default = false,
    hint = "hunters' and warlocks' pets after the last group, up to " .. Model.PET_MAX, refresh = "pets" },
  { key = "showInParty", type = "toggle", label = "Show in a party", default = false,
    hint = "you and your party as group 1 when you're not in a raid", refresh = "layout" },
  { key = "test", type = "execute", label = "Test raid", buttonText = "Test raid",
    hint = "a made-up raid until the settings window and the mover are both closed, or combat starts",
    func = function() P:ToggleTestRaid() end },
  { key = "testSize", type = "select", label = "Test raid size", default = 10, values = Model.TEST_SIZES,
    hint = "members in the test raid", refresh = "preview" },

  -- The aura icons on a cell: each kind's switch, then its size, place and count.
  K.Options.Header("Auras"),
  { key = "centre", type = "select", label = "Centre debuff", default = "off", values = Model.CENTRE_MODES,
    inherit = fromRole("centre"), inheritLabel = FROM_ROLE,
    hint = "one debuff's icon in the middle of the cell, drawn by the game, in combat too", refresh = "cells" },
  { key = "centreSize", type = "range", label = "Centre debuff size", min = 10, max = 32, step = 1, default = 18,
    hint = "never taller than the cell", refresh = "places",
    requires = { key = "centre", isNot = "off", reason = "turn on Centre debuff first" } },
  { key = "buffs", type = "toggle", label = "Your buffs", default = false,
    inherit = fromRole("buffs"), inheritLabel = FROM_ROLE,
    hint = "small icons of every buff you cast on the member, Fortitude too: the game can't single out heals over time",
    refresh = "places" },
  { key = "buffsPlace", type = "select", widget = "spots", label = "Your buffs place", default = "br", values = spots(),
    hint = "on the cell, in a line from there; the middle is the centre debuff's", refresh = "places",
    requires = "buffs" },
  { key = "buffCount", type = "range", label = "Your buffs shown", min = 1, max = 4, step = 1, default = 3,
    hint = "at most this many icons on a cell", refresh = "places", requires = "buffs" },
  { key = "buffSize", type = "range", label = "Your buffs size", min = 6, max = 20, step = 1, default = 10,
    refresh = "places", requires = "buffs" },

  K.Options.Header("Highlights"),
  { key = "dispel", type = "select", label = "Debuff highlight", default = "mine",
    values = { { value = "mine", text = "Those you can remove" }, { value = "any", text = "Any magic, curse, disease or poison" },
               { value = "off", text = "Off" } },
    hint = "the cell's edge in the debuff's color: magic blue, curse purple, disease brown, poison green", refresh = "cells" },
  { key = "hlAggro", type = "toggle", label = "Aggro", default = true, hint = "a red edge on members enemies are attacking",
    refresh = "cells" },
  { key = "hlTarget", type = "toggle", label = "Your target", default = true, hint = "a light edge on the member you target",
    refresh = "cells" },
}, K.Options.HoverLight("hover"), {

  -- Each icon's toggle, then its place on the cell (flat, as the unit frames' Indicators).
  K.Options.Header("Indicators"),
}, iconToggles(), {

  K.Options.Header("Visibility"),
  K.Options.Visibility("show", { refresh = "visibility" }),
  K.Options.IdleOpacity({ refresh = "visibility" }),
  { key = "rangeFade", type = "toggle", label = "Fade out of range", default = true,
    hint = "members further than about 40 yards fade", refresh = "cells" },
  { key = "rangeAlpha", type = "range", label = "Out of range opacity", min = 0.1, max = 0.9, step = 0.05, default = 0.4,
    refresh = "cells", requires = "rangeFade" },
  K.Options.Tooltip(),
  K.Options.TooltipCombat(),
  { key = "hideBlizzard", type = "toggle", label = "Hide Blizzard's raid frames", default = true,
    hint = "they come back when this is off; the raid tools on the left stay", refresh = "blizzard" },
  K.Options.ResetPosition(unpack(PANEL_IDS)),

  -- The exact sizes Cell size gives, and the aura icons' swipe (under Advanced on the unit frames too).
  K.Options.Header("Advanced"),
  { key = "cellWidth", type = "range", label = "Cell width", min = 40, max = 160, step = 1, default = 72,
    inherit = fromSize("w"), inheritLabel = FROM_SIZE, hint = "in a raid of up to 10", refresh = "layout" },
  { key = "cellHeight", type = "range", label = "Cell height", min = 18, max = 80, step = 1, default = 30,
    inherit = fromSize("h"), inheritLabel = FROM_SIZE, hint = "in a raid of up to 10", refresh = "layout" },
  { key = "auraSwipe", type = "toggle", label = "Cooldown swipe", default = true,
    hint = "on the centre debuff and your buffs: the icon darkens as it runs out", refresh = "cells" },
})

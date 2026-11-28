-- Keystone_ActionBars: the last file. Assembles the options from the parts every file added (Plugin.lua: AB.Parts),
-- checks that every file gave what the others call, hands the routes and the /ks bars commands to the host
-- (P.routes, P.commands) and runs the lifecycle over the areas.
local _, AB = ...
local Model, K, P = AB.Model, AB.K, AB.Plugin

-- What the files give each other (Plugin.lua's contract): all of them ship in the TOC, so one missing is a bug,
-- caught here at load (the specs load every file offline).
local NEEDED = {
  { "AB.VisibilityPrefix", AB.VisibilityPrefix }, { "AB.Text", AB.Text },
  { "AB.Paging.Apply", AB.Paging and AB.Paging.Apply },
  { "AB.PagingEditor.Build", AB.PagingEditor and AB.PagingEditor.Build },
  { "AB.PagingEditor.Refresh", AB.PagingEditor and AB.PagingEditor.Refresh },
  { "AB.Look.Apply", AB.Look and AB.Look.Apply }, { "AB.Look.Refresh", AB.Look and AB.Look.Refresh },
  { "AB.Keys.Reassign", AB.Keys and AB.Keys.Reassign }, { "AB.Keys.Start", AB.Keys and AB.Keys.Start },
  { "AB.Keys.Hotkey", AB.Keys and AB.Keys.Hotkey }, { "AB.Other.Register", AB.Other and AB.Other.Register },
}
for _, n in ipairs(NEEDED) do
  if type(n[2]) ~= "function" then error("Keystone_ActionBars: " .. n[1] .. " is missing (a file left out of the TOC?)") end
end
if type(AB.Look.LOOKS) ~= "table" then error("Keystone_ActionBars: AB.Look.LOOKS is missing") end

-- The page, in the house's order: a header before each part that has options, the hidden ones last.
P.options = {}
for _, part in ipairs(Model.PARTS) do
  local list = AB.Parts[part.key]
  if #list > 0 then
    P.options[#P.options + 1] = K.Options.Header(part.label)
    for _, o in ipairs(list) do P.options[#P.options + 1] = o end
  end
end
local function hide(o)
  o.hidden = true
  for _, c in ipairs(o.type == "group" and o.children or {}) do hide(c) end
end
for _, o in ipairs(AB.Parts.hidden) do
  hide(o)
  P.options[#P.options + 1] = o
end

-- The routes every file declared (AB.Routes[name] = fn(ctx, key)), called by the host when a setting whose refresh
-- names one changes (ARCHITECTURE §3.8).
P.routes = {}
for name in pairs(AB.Routes) do
  P.routes[name] = function(_, ctx, key) return AB.Routes[name](ctx, key) end
end

-- /ks bars <sub> ...: the files' commands (AB.Commands); /ks bars alone opens the page (the TOC's X-Keystone-Slash).
P.commands = AB.Commands

function P:OnEnable(ctx)
  AB.ctx = ctx
  AB:ResetSecure()
  AB.revealed = {}
  if ctx:InMoverMode() then AB.revealed.mover = true end
  ctx:RegisterEvent("PLAYER_REGEN_ENABLED", function() AB.told = false end)
  ctx:Listen("KS_MOVER_MODE", function(_, on)
    AB:Reveal("mover", on)
    AB:Secure("mover", function() AB:RunAreas("Mover", false, on and true or false) end, true)
  end)
  AB:RunAreas("Enable", false, ctx)
  -- The game's frames whose counterparts the other bars' areas just made.
  AB:ApplyBlizzard()
end

function P:OnDisable(ctx)
  -- What an enable left queued for after combat is dropped by the host; what the areas queue now is kept.
  AB:ResetSecure()
  AB:RunAreas("Disable", true, ctx)
  AB.revealed = {}
end

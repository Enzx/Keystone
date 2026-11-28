-- Keystone_ActionBars: the micro menu and the group finder eye, bar.micro and bar.queue (§4.8.5).
--
-- Micro menu: the game's micro buttons this client has (OtherModel.MicroButtons, WoW: Forever's list) moved into the
-- panel and laid out in rows; Help sits on Store's cell and shows while Store is hidden. When the game takes the
-- micro menu elsewhere (an override bar: the game's MicroMenu given another parent), the buttons go with it, and
-- they come back when it returns; the game laying its buttons out again (UpdateMicroButtons, the menu's Layout) puts
-- them back in their cells.
--
-- Group finder eye: the game's QueueStatusButton in a panel of its own, put back when the game places it again
-- (its UpdatePosition and SetPoint post-hooked), its status popup on UIParent meanwhile. The rule with the minimap
-- plugin: the eye is this bar's; Keystone_Minimap never collects it (QueueStatusButton is in its list of the game's
-- own buttons, and MINIMAP.md leaves the eye out).
local _, AB = ...
local OM, O, K = AB.OtherModel, AB.Other, AB.K
local OPT, G = O.OPT, O.G

-- The micro menu ---------------------------------------------------------------------------------------------------
local Micro = { id = "micro", secure = false, looks = false, keys = false, grip = true,
  advanced = { "background", "border" } }
local MAX = 13
local gameOwns = false

O.Declare("micro", {
  OPT.Header("hLayout", "Layout"),
  OPT.PerRow(MAX, MAX),
  OPT.Scale(),
  OPT.Spacing(1),
  OPT.Alpha(),
  OPT.Header("hShow", "Visibility"),
  OPT.Visibility("micro"),
})

local function exists(name) return G(name) ~= nil end

function Micro.available()
  if #(OM.MicroButtons(exists)) == 0 then return false, "this client has no micro buttons" end
  return true
end

-- A parent of the game's that takes the menu away (an override bar): not UIParent, the menu's container, the panel,
-- or a parking place (the foundation parks the menu with its container: the container's parent then, a hidden frame
-- without a name).
local function taker(parent)
  if parent == nil then return false end
  local container = G("MicroMenuContainer")
  if parent == UIParent or parent == container then return false end
  if container and parent == container:GetParent() then return false end
  if not parent:IsShown() and not parent:GetName() then return false end
  local bar = AB.Bars.micro
  if bar and parent == bar.holder then return false end
  return true
end

-- A button given that parent goes with the game: to a taker, or to the menu while the menu is with one.
local function taken(parent)
  local menu = G("MicroMenu")
  if menu and parent == menu then return taker(menu:GetParent()) end
  return taker(parent)
end

local function measure()
  local ctx = AB.ctx
  local cells, shared = OM.MicroButtons(exists)
  local scale = (ctx:Get("micro_scale") or 100) / 100
  local sizes = {}
  for i, name in ipairs(cells) do
    local b = G(name)
    sizes[i] = { (K.Num(b:GetWidth()) or 32), (K.Num(b:GetHeight()) or 40) }
  end
  local flow, w, h = OM.Flow(sizes, ctx:Get("micro_perRow"), (ctx:Get("micro_spacing") or 0) / scale, "top")
  return cells, shared, flow, math.max(1, w), math.max(1, h), scale, sizes
end

function Micro.size()
  local _, _, _, w, h, scale = measure()
  return w * scale, h * scale
end

function Micro.fit(_, w)
  local cells, _, _, _, _, scale, sizes = measure()
  local total = 0
  for _, s in ipairs(sizes) do total = total + s[1] end
  local cell = (#sizes > 0 and total / #sizes or 32) * scale
  return OM.FitRow(w, cell, AB.ctx:Get("micro_spacing") or 0, math.max(1, #cells))
end

-- Help on Store's spot: shown while Store is hidden.
local function helpAndStore()
  local help, store = G(OM.HELP), G(OM.STORE)
  if help and store and O.IsAdopted(help) and not O.Blocked(help) then help:SetShown(not store:IsShown()) end
end

local function onTaken()
  gameOwns = true
  -- The others follow the menu too.
  Micro.release()
end

local ADOPT = { taken = taken, onTaken = onTaken }
local relayout

function Micro.layout(bar)
  if gameOwns then return end
  local cells, shared, flow, w, h, scale = measure()
  bar.holder:SetScale(scale)
  bar.holder:SetSize(w, h)
  local at = {}
  for i, name in ipairs(cells) do
    at[name] = flow[i]
    O.Adopt(AB.ctx, G(name), bar.holder, flow[i].x, flow[i].y, ADOPT)
  end
  for name, on in pairs(shared) do
    local cell = at[on]
    if cell then O.Adopt(AB.ctx, G(name), bar.holder, cell.x, cell.y, ADOPT) end
  end
  helpAndStore()
end

function Micro.release()
  for _, name in ipairs(OM.MICRO) do
    local b = G(name)
    if b and O.IsAdopted(b) then O.GiveBack(b) end
  end
end

-- The game laid its buttons out again, or the menu changed hands: back in their cells (nothing protected).
function relayout()
  local bar = AB.Bars.micro
  if not (bar and bar.on) or gameOwns then return end
  Micro.layout(bar)
  AB.ctx:RefitPanel(bar.panelId)
end

-- The game gave the menu or a button back: the panel takes them again.
local function returned(parent)
  if gameOwns and not taken(parent) then
    gameOwns = false
    relayout()
  end
end

local function menuParent(_, parent)
  local bar = AB.Bars.micro
  if not (bar and bar.on) then return end
  if taker(parent) then
    if not gameOwns then onTaken() end
  else
    returned(parent)
  end
end

function Micro.enable(ctx)
  gameOwns = false
  local menu = G("MicroMenu")
  if menu then
    ctx:Hook(menu, "SetParent", menuParent)
    if menu.Layout then ctx:Hook(menu, "Layout", relayout) end
  end
  if G("UpdateMicroButtons") then ctx:Hook("UpdateMicroButtons", relayout) end
  -- The game's bars back to normal (the override bar gone) without moving the menu itself.
  if G("ActionBarController_UpdateAll") then
    ctx:Hook("ActionBarController_UpdateAll", function() if menu then returned(menu:GetParent()) end end)
  end
  for _, name in ipairs(OM.MICRO) do
    local b = G(name)
    if b then O.Watch(b, function(_, parent) returned(parent) end) end
  end
  local store = G(OM.STORE)
  if store then
    ctx:HookScript(store, "OnShow", helpAndStore)
    ctx:HookScript(store, "OnHide", helpAndStore)
  end
end

function Micro.disable() gameOwns = false end

O.Register(Micro)

-- The group finder eye -----------------------------------------------------------------------------------------------
local Queue = { id = "queue", secure = false, looks = false, keys = false, alpha = false,
  advanced = { "background", "border" } }
local popupParent   -- the status popup's own parent, while it sits on UIParent

O.Declare("queue", {
  OPT.Header("hLayout", "Layout"),
  OPT.Scale("Eye scale"),
  OPT.Header("hShow", "Visibility"),
  OPT.Visibility("queue", "the eye itself shows only while you are queued"),
})

function Queue.available()
  if not G("QueueStatusButton") then return false, "this client has no group finder eye" end
  return true
end

local function eyeSize()
  local b = G("QueueStatusButton")
  return (K.Num(b:GetWidth()) or 45), (K.Num(b:GetHeight()) or 45)
end

function Queue.size()
  local w, h = eyeSize()
  local scale = (AB.ctx:Get("queue_scale") or 100) / 100
  return w * scale, h * scale
end

function Queue.layout(bar)
  local b = G("QueueStatusButton")
  local w, h = eyeSize()
  bar.holder:SetScale((AB.ctx:Get("queue_scale") or 100) / 100)
  bar.holder:SetSize(w, h)
  O.Adopt(AB.ctx, b, bar.holder, 0, 0)
  -- Its popup stays on UIParent, above the bars, not inside the panel.
  local popup = G("QueueStatusFrame")
  if popup and popupParent == nil and not O.Blocked(popup) then
    popupParent = popup:GetParent() or false
    if popupParent ~= UIParent then popup:SetParent(UIParent) end
  end
end

function Queue.release()
  local b = G("QueueStatusButton")
  if b and O.IsAdopted(b) then O.GiveBack(b) end
  local popup = G("QueueStatusFrame")
  if popup and popupParent ~= nil then
    if popupParent and popup:GetParent() ~= popupParent then popup:SetParent(popupParent) end
    popupParent = nil
  end
end

function Queue.enable(ctx)
  local b = G("QueueStatusButton")
  if b and b.UpdatePosition then ctx:Hook(b, "UpdatePosition", function(self) O.Place(self) end) end
end

O.Register(Queue)

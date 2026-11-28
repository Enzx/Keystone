-- Keystone_ActionBars: the bag bar, bar.bags (§4.8.4). The game's own backpack and bag buttons, the keyring and the
-- reagent bag where the client has them, moved into the panel in the game's order (OtherModel.BagOrder) and laid
-- out in rows (OtherModel.Flow); they keep their art and clicks. The game's bags bar lays its buttons out again now
-- and then, from places that can't be hooked: each button's SetPoint is post-hooked and puts it back in its cell
-- (AB.Other's adopting), nothing on the buttons is replaced. A button the bar doesn't show (One bag, Keyring off) and
-- every button when the bar or the plugin turns off goes back to its own parent and points.
local _, AB = ...
local OM, O, K = AB.OtherModel, AB.Other, AB.K
local OPT, G = O.OPT, O.G

local Bags = { id = "bags", secure = false, looks = false, keys = false, grip = true,
  advanced = { "background", "border" } }
local MAX = 7

local function noKeyring()
  if not G(OM.KEYRING) then return true, "this client has no keyring" end
  return false
end
local function noReagent()
  if not G(OM.REAGENT) then return true, "this client has no reagent bag" end
  return false
end

O.Declare("bags", {
  OPT.Header("hLayout", "Layout"),
  OPT.PerRow(MAX, 6),
  OPT.Scale(),
  OPT.Spacing(0),
  { field = "valign", type = "select", label = "Vertical alignment", default = "middle",
    values = { { value = "top", text = "Top" }, { value = "middle", text = "Middle" }, { value = "bottom", text = "Bottom" } },
    hint = "where a smaller button sits in its row" },
  OPT.Alpha(),
  OPT.Header("hContent", "Content"),
  { field = "oneBag", type = "toggle", label = "One bag", default = false, hint = "the backpack only, of your bags" },
  { field = "keyring", type = "toggle", label = "Keyring", default = true, disabled = noKeyring },
  { field = "reagent", type = "toggle", label = "Reagent bag", default = true, disabled = noReagent },
  OPT.Header("hShow", "Visibility"),
  OPT.Visibility("bags"),
})

Bags.fields = { valign = "layout", oneBag = "layout", keyring = "layout", reagent = "layout" }

function Bags.available()
  if not G(OM.BACKPACK) then return false, "this client has no bag buttons" end
  return true
end

local function has(name) return G(name) ~= nil end

-- The buttons shown, their cells (in the holder's units) and the holder's scale and size.
local function measure()
  local ctx = AB.ctx
  local names = OM.BagOrder({ oneBag = ctx:Get("bags_oneBag"), keyring = ctx:Get("bags_keyring"),
    reagent = ctx:Get("bags_reagent") }, has)
  local scale = (ctx:Get("bags_scale") or 100) / 100
  local sizes = {}
  for i, name in ipairs(names) do
    local b = G(name)
    sizes[i] = { (K.Num(b:GetWidth()) or 30), (K.Num(b:GetHeight()) or 30) }
  end
  local cells, w, h = OM.Flow(sizes, ctx:Get("bags_perRow"), (ctx:Get("bags_spacing") or 0) / scale, ctx:Get("bags_valign"))
  return names, cells, math.max(1, w), math.max(1, h), scale, sizes
end

function Bags.size()
  local _, _, w, h, scale = measure()
  return w * scale, h * scale
end

function Bags.fit(_, w)
  local names, _, _, _, scale, sizes = measure()
  local total = 0
  for _, s in ipairs(sizes) do total = total + s[1] end
  local cell = (#sizes > 0 and total / #sizes or 30) * scale
  return OM.FitRow(w, cell, AB.ctx:Get("bags_spacing") or 0, math.max(1, #names))
end

function Bags.layout(bar)
  local names, cells, w, h, scale = measure()
  local want = {}
  for _, name in ipairs(names) do want[name] = true end
  for _, name in ipairs(OM.AllBags()) do
    local b = G(name)
    if b and not want[name] and O.IsAdopted(b) then O.GiveBack(b) end
  end
  bar.holder:SetScale(scale)
  bar.holder:SetSize(w, h)
  for i, name in ipairs(names) do O.Adopt(AB.ctx, G(name), bar.holder, cells[i].x, cells[i].y, { show = true }) end
end

function Bags.release()
  for _, name in ipairs(OM.AllBags()) do
    local b = G(name)
    if b and O.IsAdopted(b) then O.GiveBack(b) end
  end
end

O.Register(Bags)

-- Keystone raid frames: the panels, the eight group headers and the pets' header with their buttons, and the layout:
-- header attributes, cell sizes and places.
--
-- On this client a group header can't make its buttons in combat (X-Perl), so every header gets its buttons when
-- the panel is built, out of combat, as its child1..childN: five per group (every way of grouping shows at most
-- five per header) and PET_MAX for the pets, so a header never needs one more. Changing a header (attributes,
-- button sizes, its parent and place) is done out of combat (ctx:Secure) with the header hidden, so it lays its
-- buttons out once, when it is shown again.
--
-- Panels: one for the raid (raid.frames, always made: it holds the headers and the test raid in that mode), or,
-- with "Panels: One per group", one per header (raid.group1..8, raid.pets), each sized to its group's box of the
-- grid and docked in a chain by default, so they start where the one panel was. Each panel has a holder (the
-- headers' parent, which the test raid makes invisible with its alpha) and a frame for the test raid's cells
-- above it: P.frames[key] = { panel = id, holder, preview, cells }, key "all" for the one panel, 1..8 and "pets".
local _, R = ...
local Model, P = R.Model, R.Plugin
local K = LibStub("Keystone-1.0")

-- Layout ----------------------------------------------------------------------------------------------------------
-- The cell size, font size and grid for a raid of n members (Model.CellSize, Model.Grid), with the pets' box when
-- they are on.
function P:Layout(n)
  local ctx = self.ctx
  local w, h, font = Model.CellSize(ctx:Get("cellWidth"), ctx:Get("cellHeight"), ctx:Get("nameSize"), n, ctx:Get("adapt"))
  local grid = Model.Grid({ w = w, h = h, spacing = ctx:Get("spacing"), direction = ctx:Get("direction"),
    groups = Model.GROUPS, perGroup = Model.PER_GROUP, pets = ctx:Get("pets") and Model.PET_COLUMNS or 0 })
  return { w = w, h = h, font = font, grid = grid, band = Model.Band(n) }
end

-- How many are in the group now (the real cells' size follows it). 0 when the game hides it.
function P:Members()
  local n = GetNumGroupMembers and GetNumGroupMembers()
  if not K.Readable(n) or type(n) ~= "number" then return 0 end
  return n
end

-- One panel per group ("Panels").
function P:PerGroup() return self.ctx:Get("panels") == "group" end

-- The box of header key (1..8, or the pets') in a layout; nil for the pets while they are off.
local function boxOf(L, key)
  if key == Model.PETS then return L.grid.pets end
  return L.grid.groups[key]
end

-- A panel's size: the whole grid for the one panel (key nil), a group's box for its own panel; for the test raid
-- while it shows, else for the real cells.
function P:PanelSize(key)
  local L = self.previewOn and self.previewLayout or self.layout
  if not L then return end
  if key == nil then return L.grid.width, L.grid.height end
  local box = boxOf(L, key)
  if box then return box.w, box.h end
  return L.w, L.h
end

-- Where header key goes: its parent and the top left of its box in that parent. The one place that decides both:
-- the one panel's holder at the group's place in the grid, or the group's own panel's holder at 0, 0.
function P:HeaderPlace(key, L)
  if self:PerGroup() and self.frames[key] then return self.frames[key].holder, 0, 0 end
  local box = boxOf(L, key)
  if not box then return self.frames.all.holder, 0, 0 end
  return self.frames.all.holder, box.x, box.y
end

-- The panels in use, by key ("all", or 1..8 and "pets" while they are on).
function P:PanelKeys()
  if not self:PerGroup() then return { "all" } end
  return Model.HeaderKeys(self.ctx:Get("pets"))
end

function P:PanelId(key) return key == "all" and Model.PANEL or Model.GroupPanel(key) end

-- Panel and headers -----------------------------------------------------------------------------------------------
-- A header button: clicks (left targets, right opens the unit menu), click-casting addons, the cell's parts, and
-- the hooks that follow the unit the header gives it. A pet's button gets no aura containers. Out of combat.
function P:InitButton(b, pet)
  b:SetAttribute("*type1", "target")
  b:SetAttribute("*type2", "togglemenu")
  b:RegisterForClicks("AnyUp")
  b.pet = pet or nil
  self:BuildCell(b)
  if not pet then
    self:BuildDispel(b)
    self:BuildAuras(b)
  end
  b:HookScript("OnAttributeChanged", function(btn, name, value)
    if name == "unit" then P:SetCellToken(btn, value) end
  end)
  b:HookScript("OnShow", function(btn) P:UpdateCell(btn) end)
  b:HookScript("OnEnter", function(btn)
    P.ctx:WakePanel(btn.panelId or Model.PANEL)
    P:SetHover(btn, true)
    P:ShowTip(btn)
  end)
  b:HookScript("OnLeave", function(btn)
    P:SetHover(btn, false)
    P.ctx:HideTooltip(btn)
  end)
  ClickCastFrames = ClickCastFrames or {}
  ClickCastFrames[b] = true
end

local function newHeader(name, holder, template, count, pet)
  local h = CreateFrame("Frame", name, holder, template)
  h:Hide()
  h:SetAttribute("template", "SecureUnitButtonTemplate")
  h:SetAttribute("templateType", "Button")
  h.buttons = {}
  for j = 1, count do
    local b = CreateFrame("Button", name .. "UnitButton" .. j, h, "SecureUnitButtonTemplate")
    P:InitButton(b, pet)
    h:SetAttribute("child" .. j, b)
    h.buttons[j] = b
    P.cells[#P.cells + 1] = b
  end
  return h
end

local PREVIEW_LEVEL = 10 -- the test raid's frame, in levels above its panel (see holderAndPreview)

-- A panel's holder (for the headers) and the test raid's frame above it. The test raid's frame takes the mouse
-- so clicks don't reach the hidden buttons below; it stays under the panel's mover box (the host puts that 20
-- levels above the panel), which must get the mouse to be dragged: the real cells reach level +9, the test
-- raid's cells +10 to +16.
local function holderAndPreview(f, id)
  local holder = CreateFrame("Frame", nil, f)
  holder:SetAllPoints(f)
  local preview = CreateFrame("Frame", nil, f)
  preview:SetAllPoints(f)
  preview:SetFrameLevel(f:GetFrameLevel() + PREVIEW_LEVEL)
  preview:EnableMouse(true)
  preview:Hide()
  return { panel = id, holder = holder, preview = preview, cells = {} }
end

-- The one panel's contents (its build function): a holder with the headers, and the test raid's frame above it.
-- Out of combat (it makes secure frames).
function P:BuildPanel(f)
  if self.frames then return end
  self.frames = { all = holderAndPreview(f, Model.PANEL) }
  local holder = self.frames.all.holder
  self.headers, self.cells = {}, {}
  for i = 1, Model.GROUPS do
    self.headers[i] = newHeader("KeystoneRaidGroup" .. i, holder, "SecureRaidGroupHeaderTemplate", Model.PER_GROUP)
  end
  self.headers[Model.PETS] = newHeader("KeystoneRaidPets", holder, "SecureRaidPetHeaderTemplate", Model.PET_MAX, true)
end

-- A group's own panel's contents.
function P:BuildGroupPanel(key, f)
  if self.frames[key] then return end
  self.frames[key] = holderAndPreview(f, Model.GroupPanel(key))
end

-- The one panel, and the groups' panels when they are in use (or were made before: they are bound again and
-- hidden). Made (or bound again) on every enable and on every layout change. Out of combat.
function P:MakePanels()
  local ctx = self.ctx
  -- A click in the mover opens the host's style popover (the looks and quick settings, P:StyleSpec).
  ctx:Panel(Model.PANEL, self:StyleSpec({
    title = "Raid frames", chrome = false, secure = true,
    default = { point = "TOPLEFT", rel = "UIParent", relPoint = "TOPLEFT", x = 24, y = -260 },
    build = function(f) P:BuildPanel(f) end,
    size = function() return P:PanelSize() end,
  }))
  local per, pets = self:PerGroup(), ctx:Get("pets")
  local direction, spacing = ctx:Get("direction"), ctx:Get("spacing")
  ctx:SetPanelHidden(Model.PANEL, per)
  if not per then ctx:ApplyPanelVisibility(Model.PANEL) end
  self.groupPanels = self.groupPanels or {}
  for _, key in ipairs(Model.HeaderKeys(true)) do
    local id = Model.GroupPanel(key)
    local want = per and (key ~= Model.PETS or pets) and true or false
    if want or self.groupPanels[id] then
      local default = Model.GroupPanelDefault(key, direction, spacing)
      ctx:Panel(id, self:StyleSpec({
        title = key == Model.PETS and "Raid pets" or ("Raid group " .. key), chrome = false, secure = true,
        default = default,
        build = function(f) P:BuildGroupPanel(key, f) end,
        size = function() return P:PanelSize(key) end,
      }))
      self.groupPanels[id] = true
      ctx:SetPanelDefault(id, default)
      ctx:SetPanelHidden(id, not want)
      if want then ctx:ApplyPanelVisibility(id) end
    end
  end
end

-- Every panel in use takes its size again.
function P:RefitPanels()
  local ctx = self.ctx
  ctx:RefitPanel(Model.PANEL)
  for id in pairs(self.groupPanels or {}) do ctx:RefitPanel(id) end
end

-- The visibility rules and idle fade on every panel in use.
function P:ApplyVisibility()
  for _, key in ipairs(self:PanelKeys()) do self.ctx:ApplyPanelVisibility(self:PanelId(key)) end
end

-- Attributes, parents, button sizes and places of every header, for the raid's size now; then the headers in use
-- shown. Out of combat only: callers go through ctx:Secure.
function P:ApplyHeaders()
  if not self.headers then return end
  local ctx = self.ctx
  self:MakePanels()
  local L = self:Layout(self:Members())
  self.layout = L
  local per, pets = self:PerGroup(), ctx:Get("pets")
  local direction, spacing = ctx:Get("direction"), ctx:Get("spacing")
  local point, xOffset, yOffset = Model.HeaderFlow(direction, spacing)
  local party, byName = ctx:Get("showInParty"), ctx:Get("sortByName")
  local o = { party = party, byName = byName, point = point, xOffset = xOffset, yOffset = yOffset }
  local groupBy = ctx:Get("groupBy")
  for _, key in ipairs(Model.HeaderKeys(true)) do
    local h = self.headers[key]
    h:Hide()
    local attrs = key == Model.PETS
      and Model.PetHeaderAttributes({ party = party, byName = byName, direction = direction, spacing = spacing })
      or Model.HeaderAttributes(key, groupBy, o)
    for _, a in ipairs(attrs) do h:SetAttribute(a[1], a[2]) end
    local parent, x, y = self:HeaderPlace(key, L)
    if h:GetParent() ~= parent then
      h:SetParent(parent)
      h:SetFrameLevel(parent:GetFrameLevel() + 1)
    end
    local panelId = per and Model.GroupPanel(key) or Model.PANEL
    for _, b in ipairs(h.buttons) do
      if b:GetFrameLevel() ~= h:GetFrameLevel() + 1 then
        b:SetFrameLevel(h:GetFrameLevel() + 1)
        self:LevelCell(b)
      end
      b.panelId = panelId
      b:SetSize(L.w, L.h)
      self:SizeCell(b, L.w, L.h, L.font)
      self:PlaceAuras(b)
    end
    h:ClearAllPoints()
    h:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    if key ~= Model.PETS or pets then h:Show() end
  end
  self:RefitPanels()
end

-- The raid grew or shrank past a band (10, 25): the cells take their new size, after combat if need be.
function P:CheckBand()
  if not self.layout then return end
  if Model.Band(self:Members()) == self.layout.band or not self.ctx:Get("adapt") then return end
  self.ctx:Secure(function() P:ApplyHeaders() end)
end

-- The headers off (disable). Out of combat.
function P:HideHeaders()
  for _, h in pairs(self.headers or {}) do h:Hide() end
end

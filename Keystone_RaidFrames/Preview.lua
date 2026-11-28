-- Keystone raid frames: the test raid. Header buttons can't show made-up units, so it is drawn on plain frames by
-- the same cell code (Cell.lua, and Auras.lua's samples), fed Model.TestRaid (and Model.TestPets when the pets are
-- on) and grouped by Model.Arrange the way the headers would group the members. Each panel in use draws its own
-- part, in the places of the grid: the one panel the whole raid, a group's own panel that group (P.frames[key],
-- Headers.lua). While it shows, the real cells are invisible (their holders' alpha: alpha isn't protected, so this
-- works in combat too) and the test raid's frames take the mouse.
--
-- It shows while the mover is on, and after "Test raid" until neither the settings window nor the mover is open
-- (Model.TestKept); combat starting ends it (RaidFrames.lua).
local _, R = ...
local Model, P = R.Model, R.Plugin

local POWER = { WARRIOR = "RAGE", ROGUE = "ENERGY" } -- every other test class shows mana

local function dispelColor(kind)
  local c = DebuffTypeColor and DebuffTypeColor[kind]
  if c then return c.r, c.g, c.b end
  c = Model.DISPEL_COLORS[kind]
  if c then return c[1], c[2], c[3] end
end

-- Test cell i of a panel's frames (fr: P.frames[key]), made the first time it's needed.
function P:PreviewCell(fr, i)
  local f = fr.cells[i]
  if not f then
    f = CreateFrame("Frame", nil, fr.preview)
    f.preview = true
    self:BuildCell(f)
    f.dispelArt = R.Shared.dispelArt(f.dispelHolder, f)
    self:BuildAuraSamples(f)
    fr.cells[i] = f
  end
  return f
end

-- One made-up member m (Model.TestRaid) or pet (Model.TestPets) on cell f, through the drawing calls real cells
-- use, by the settings.
function P:FillPreviewCell(f, m)
  local ctx = self.ctx
  local pet = f.pet
  local word = pet and Model.Status(false, m.dead)
    or Model.Status(m.offline, m.dead, m.ghost, m.afk and ctx:Get("afk"), m.feign, m.res)
  local gone = Model.GRAYED[word or ""]
  self:SetCellName(f, m.name)
  self:SetStatus(f, word)
  f.health:SetMinMaxValues(0, 1)
  f.health:SetValue(m.offline and 1 or m.health)
  if gone then self:PaintGray(f) else self:PaintHealth(f, self:HealthRGB(not pet and m.class or nil)) end
  local cur = math.floor(m.health * m.maxHealth + 0.5)
  self:SetHealthText(f, cur, m.maxHealth)

  local heals = ctx:Get("incomingHeals") and not gone and true or false
  local shields = ctx:Get("absorbs") and not gone and true or false
  for _, seg in ipairs({ f.mine, f.others, f.absorb }) do seg:SetMinMaxValues(0, 1) end
  f.mine:SetShown(heals)
  f.others:SetShown(heals)
  f.absorb:SetShown(shields)
  f.mine:SetValue(heals and m.heals and m.heals[1] or 0)
  f.others:SetValue(heals and m.heals and m.heals[2] or 0)
  f.absorb:SetValue(shields and m.shield or 0)

  local power = not pet and Model.PowerShown(ctx:Get("power"), m.role)
  if power ~= f.powerOn then
    f.powerOn = power
    self:LayoutCell(f)
  end
  if power then
    f.power:SetMinMaxValues(0, 1)
    f.power:SetValue(m.offline and 0 or 0.65)
    self:PaintPower(f, POWER[m.class] or "MANA")
  end

  self:SetRole(f, ctx:Get("roleIcon") and not pet and m.role or nil)
  self:SetLeader(f, ctx:Get("leaderIcon") and not pet and (m.leader and "leader" or m.assist and "assist") or nil)
  self:SetMarker(f, ctx:Get("raidMarker") and m.marker or nil)
  self:SetReady(f, ctx:Get("readyIcon") and not pet and m.ready or nil)
  self:SetAggro(f, ctx:Get("hlAggro") and m.aggro)
  self:SetTargeted(f, ctx:Get("hlTarget") and m.target)

  -- The debuff highlight as the game would draw it: the edge and tint in the debuff type's color.
  local mode = ctx:Get("dispel")
  local kind = not pet and m.dispel and mode ~= "off" and (mode == "any" or m.mine) and m.dispel or nil
  local r, g, b
  if kind then r, g, b = dispelColor(kind) end
  for _, t in ipairs(f.dispelArt) do
    if r then t:SetVertexColor(r, g, b) end
    t:SetShown(r ~= nil)
  end
  self:FillAuraSamples(f, not pet and m or nil)
  f:SetAlpha((m.far and ctx:Get("rangeFade")) and ctx:Get("rangeAlpha") or 1)
end

-- Lays the test raid out for its size and the settings, and fills every cell, in each panel in use: the one
-- panel's cells at their places in the grid, a group's own panel's at their places in the group's box.
function P:FillPreview()
  if not self.previewOn then return end
  local ctx = self.ctx
  local n = ctx:Get("testSize")
  local L = self:Layout(n)
  self.previewLayout = L
  local per = self:PerGroup()
  self:ShowPreviewFrames(true) -- the panels in use may have changed with the settings
  local raid = Model.TestRaid(n)
  local groups = Model.Arrange(raid, ctx:Get("groupBy"), ctx:Get("sortByName"))
  if L.grid.pets then groups[Model.PETS] = Model.ArrangePets(Model.TestPets(raid), ctx:Get("sortByName")) end
  local used = {}
  local function place(key, list, boxes, origin)
    local fr = self.frames[per and key or "all"]
    if not fr then return end
    local ox, oy = per and origin.x or 0, per and origin.y or 0
    for j, m in ipairs(list) do
      local box = boxes[j]
      if not box then break end
      used[fr] = (used[fr] or 0) + 1
      local f = self:PreviewCell(fr, used[fr])
      f.pet = key == Model.PETS or nil
      f:ClearAllPoints()
      f:SetPoint("TOPLEFT", fr.preview, "TOPLEFT", box.x - ox, -(box.y - oy))
      f:SetSize(L.w, L.h)
      self:SizeCell(f, L.w, L.h, L.font)
      self:FillPreviewCell(f, m)
      f:Show()
    end
  end
  for g = 1, Model.GROUPS do place(g, groups[g], L.grid.cells[g], L.grid.groups[g]) end
  if L.grid.pets then place(Model.PETS, groups[Model.PETS], L.grid.pets.cells, L.grid.pets) end
  for _, fr in pairs(self.frames or {}) do
    for i = (used[fr] or 0) + 1, #fr.cells do fr.cells[i]:Hide() end
  end
  self:RefitPanels()
end

-- The test raid's frames shown in the panels in use (and hidden in the others), the real cells' holders made
-- invisible while it shows.
function P:ShowPreviewFrames(on)
  local inUse = {}
  for _, key in ipairs(self:PanelKeys()) do inUse[key] = true end
  for key, fr in pairs(self.frames or {}) do
    fr.preview:SetShown((on and inUse[key]) and true or false)
    fr.holder:SetAlpha(on and 0 or 1)
  end
end

-- Shows or hides the test raid in place of the real cells.
function P:SetPreview(on)
  on = on and true or false
  if not self.frames then return end
  if on == (self.previewOn or false) then
    if on then self:FillPreview() end
    return
  end
  self.previewOn = on
  self:ShowPreviewFrames(on)
  if on then self:FillPreview() else self:RefitPanels() end
end

-- The test raid is up while the mover is on or "Test raid" is (and the plugin is enabled).
function P:SyncPreview()
  self:SetPreview(self.enabled and (self.moverOn or self.testOn))
end

function P:ToggleTestRaid()
  local ctx = self.ctx
  if not ctx or not self.enabled then return end
  if InCombatLockdown() then
    ctx:Feedback("toast", { text = "Can't show the test raid in combat", kind = "warning" })
    return
  end
  self.testOn = not self.testOn
  -- The button is on the settings page, so the window is open (it may have opened before the plugin was enabled,
  -- and so before its KS_SETTINGS_WINDOW): the test raid lasts until it and the mover are closed.
  if self.testOn then self.settingsShown = true end
  self:SyncPreview()
  ctx:Feedback("toast", { text = self.testOn and "Test raid on" or "Test raid off",
    sub = self.testOn and "Until you close the settings window and the mover" or nil, kind = "info", priority = "low" })
end

-- The test raid's end: the settings window and the mover both closed, or combat.
function P:EndTest()
  self.testOn = false
  self:SyncPreview()
end

-- Keystone status bar: the bar. Building it (the background and edge lines, the shell for a background and border
-- of its own, the cells, the XP bar's slot), the looks the style popover offers, reading the cells into the row, the
-- row's layout (Pack.Layout), the XP bar inside it, and the clicks the cells take themselves.
local _, S = ...
local Pack, P, Read, GET, ITEMS, BY_ID = S.Pack, S.Plugin, S.Read, S.GET, S.ITEMS, S.BY_ID

local CELL_ROUND = 4 -- cell widths grow in steps of this, so ticking numbers don't shake the row
local ICON_CROP = { 0.08, 0.92, 0.08, 0.92 }
local SIDES = { "TOP", "BOTTOM", "LEFT", "RIGHT" }
local VOLUME_STEP = 0.05

-- Building ---------------------------------------------------------------------------------------------------
function P:Build(f, ctx)
  local W = ctx:UI()
  self.frame = f
  f:SetClipsChildren(false)
  self.bg = W.Fill(f, "surface1", "BACKGROUND", ctx:Get("bgAlpha"))
  self.bg:SetAllPoints()
  self.edges = {}
  for _, side in ipairs(SIDES) do
    local t = W.Fill(f, "borderSubtle", "BORDER")
    if side == "TOP" or side == "BOTTOM" then
      t:SetPoint(side .. "LEFT")
      t:SetPoint(side .. "RIGHT")
      t:SetHeight(1)
    else
      t:SetPoint("TOP" .. side)
      t:SetPoint("BOTTOM" .. side)
      t:SetWidth(1)
    end
    self.edges[side] = t
  end
  -- The shell: a frame of the theme's kind that draws the Advanced background and border (texture values: a picture,
  -- Off, the game's frames, a thin line) when the player picks them; hidden while the bar draws its own.
  self.shell = W.Panel(f, { title = false, bare = true, strata = f:GetFrameStrata() })
  self.shell:SetAllPoints(f)
  self.shell:SetFrameLevel(f:GetFrameLevel())
  self.shell:Hide()
  self.xpSlot = CreateFrame("Frame", nil, f)
  self.xpSlot:SetFrameLevel(f:GetFrameLevel() + 1)
  self.xpSlot:Hide()
  self.cells = {}
  for _, item in ipairs(ITEMS) do self.cells[item.id] = self:Cell(f, item, W) end
  -- Full width follows the screen (resolution, UI scale).
  local lastW
  f:HookScript("OnSizeChanged", function(_, w)
    if P:FullWidth() and w ~= lastW then lastW = w P:Relayout() end
  end)
  -- The clock skips the cells while the bar is hidden: catch up as soon as it shows. Hidden out of combat, the
  -- secure buttons go with it (in combat they can't: PLAYER_REGEN_DISABLED put them away first when the rules
  -- may hide the bar).
  f:HookScript("OnShow", function() P:UpdateCells() P:PlaceSecure() end)
  f:HookScript("OnHide", function() if not InCombatLockdown() then P:HideSecure() end end)
end

function P:Cell(f, item, W)
  local cell = CreateFrame("Button", nil, f)
  cell.id = item.id
  cell:SetFrameLevel(f:GetFrameLevel() + 3)
  cell:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  cell.icon = cell:CreateTexture(nil, "ARTWORK")
  cell.icon:SetTexCoord(ICON_CROP[1], ICON_CROP[2], ICON_CROP[3], ICON_CROP[4])
  cell.label = W.Text(cell, "body", "text2")
  cell.text = W.Text(cell, "body", "text")
  cell.w = 0
  cell:Hide()
  cell:SetScript("OnEnter", function(c) P.ctx:WakePanel("status.bar") P:ShowTip(c) end)
  cell:SetScript("OnLeave", function(c) P.ctx:HideTooltip(c) end)
  cell:SetScript("OnClick", function(c, button) P:Click(c, button) end)
  if item.id == "volume" then
    cell:EnableMouseWheel(true)
    cell:SetScript("OnMouseWheel", function(c, delta)
      if not P.ctx:Get("clickMute") then return end
      local v = math.max(0, math.min(1, Read.MasterVolume() + delta * VOLUME_STEP))
      Read.SetCVar("Sound_MasterVolume", ("%.2f"):format(v))
      P:UpdateCells(false, { "volume" })
      P:ShowTip(c)
    end)
  end
  return cell
end

function P:OpenSettings() self.ctx:OpenSettings() end

-- The clicks a cell takes itself (the others go through the secure buttons, Secure.lua).
function P:Click(cell, button)
  if button == "RightButton" then return self:OpenSettings() end
  local ctx = self.ctx
  if cell.id == "fps" and ctx:Get("clickReload") then
    if InCombatLockdown() then
      ctx:Feedback("toast", { text = "Can't reload in combat", kind = "warning" })
    else
      ctx:Feedback("toast", { text = "Reload the interface?", kind = "info", priority = "high",
        action = { label = "Reload", fn = function() if not InCombatLockdown() then ReloadUI() end end } })
    end
  elseif cell.id == "volume" and ctx:Get("clickMute") then
    Read.SetCVar("Sound_EnableAllSound", Read.Muted() and "1" or "0")
    self:UpdateCells(false, { "volume" })
    self:ShowTip(cell)
  end
end

-- Look --------------------------------------------------------------------------------------------------------
-- The element looks the host's style popover offers after Match theme, and the bar's few real options there.
S.LOOKS = { { key = "minimal", label = "Minimal", hint = "the readings alone: no background, no edge line" } }
S.QUICK = { "edge", "height", "textFont", "textSize", "icons", "labels", "bgAlpha", "showXP" }

-- Called by the host with the look in use (nil: Match theme) and the element's Advanced choices (texture values).
function P:SetElementLook(look, advanced)
  self.look, self.advanced = look, advanced or {}
  self:ApplyLook()
end

function P:ApplyLook()
  if not self.frame then return end
  local ctx = self.ctx
  local W = ctx:UI()
  local adv = self.advanced or {}
  -- A background or border of its own (Advanced) is drawn by the shell, the other part left to the bar: its own
  -- fill under the background's opacity, its edge lines.
  local own = adv.background ~= nil or adv.border ~= nil
  if own then
    self.shell:SetFrameStrata(self.frame:GetFrameStrata())
    W.SetShell(self.shell, { background = adv.background or ":none", border = adv.border or ":none" })
  end
  self.shell:SetShown(own)
  W.SetFill(self.bg, "surface1", ctx:Get("bgAlpha"))
  self.bg:SetShown(self.look ~= "minimal" and adv.background == nil)
  local Theme = ctx:Theme()
  local t = ctx:TextValues("text", { role = "body" })
  local color = t.color
  for _, cell in pairs(self.cells) do
    t.color = color
    Theme:ApplyText(t, cell.text)
    t.color = nil
    Theme:ApplyText(t, cell.label)
  end
  self:ApplyEdges()
  self:UpdateCells(true)
end

-- Along an edge: one line on the inner side; floating: a frame all round; Minimal, or a border of its own: none.
function P:ApplyEdges()
  if not self.edges then return end
  local full = self:FullWidth()
  local edge = self.ctx:Get("edge")
  local none = self.look == "minimal" or (self.advanced ~= nil and self.advanced.border ~= nil)
  for side, t in pairs(self.edges) do
    if none then t:Hide()
    elseif full then t:SetShown(side == (edge == "TOP" and "BOTTOM" or "TOP")) else t:SetShown(true) end
  end
end

-- Cells and layout ------------------------------------------------------------------------------------------
function P:Groups()
  local left, right = Pack.ParseOrder(self.ctx:Get("order"), S.KNOWN)
  if not left then left, right = Pack.ParseOrder(S.DEFAULT_ORDER, S.KNOWN) end
  return left, right
end

-- Reads one cell; true when the row must be laid out again (it came, went or changed width).
function P:UpdateCell(item, icons, labels, iconSize)
  local ctx = self.ctx
  local cell = self.cells[item.id]
  local text, icon
  if ctx:Get("show_" .. item.id) then
    local ok, t, i = pcall(GET[item.id], self)
    if ok then text, icon = t, i end
  end
  local changed = false
  local shown = text ~= nil
  if shown ~= cell.on then cell.on, changed = shown, true end
  if shown then
    cell.text:SetText(text)
    cell.label:SetText(labels and item.short or "")
    cell.label:SetShown(labels)
    if icon and cell.iconPath ~= icon then
      cell.iconPath = icon
      cell.iconOk = cell.icon:SetTexture(icon) ~= false -- false: the file isn't on this client
    end
    local hasIcon = icons and icon ~= nil and cell.iconOk
    if hasIcon ~= cell.icon:IsShown() then changed = true end
    cell.icon:SetShown(hasIcon)
    cell.icon:SetSize(iconSize, iconSize)
    if self:Measure(cell, iconSize) then changed = true end
  end
  cell:SetShown(shown and not cell.dropped)
  return changed
end

-- Reads the cells ids names (nil: every cell); lays the row out again when a width or the set of cells changed (or
-- force).
function P:UpdateCells(force, ids)
  if not self.frame then return end
  local ctx = self.ctx
  local icons, labels = ctx:Get("icons"), ctx:Get("labels")
  local iconSize = math.max(10, ctx:Get("height") - 8)
  local changed = force
  if ids then
    for _, id in ipairs(ids) do
      if self:UpdateCell(BY_ID[id], icons, labels, iconSize) then changed = true end
    end
  else
    for _, item in ipairs(ITEMS) do
      if self:UpdateCell(item, icons, labels, iconSize) then changed = true end
    end
  end
  if changed then self:Relayout() end
end

-- The coordinates on their own quicker clock: only the text and its width.
function P:UpdateCoords()
  local cell = self.cells.coords
  local text = GET.coords()
  if not text then return end
  cell.text:SetText(text)
  if self:Measure(cell, math.max(10, self.ctx:Get("height") - 8)) then self:Relayout() end
end

-- Stores the cell's width; true when it changed. Widths grow at once and shrink only by a clear step, so
-- a clock or fps figure doesn't make the row twitch.
function P:Measure(cell, iconSize)
  local w = (cell.icon:IsShown() and (iconSize + 4) or 0) + (cell.label:IsShown() and (cell.label:GetStringWidth() + 4) or 0)
    + cell.text:GetStringWidth()
  w = math.ceil(w / CELL_ROUND) * CELL_ROUND
  if w > cell.w or w < cell.w - 2 * CELL_ROUND then
    cell.w = w
    return true
  end
  return false
end

function P:Relayout()
  local f = self.frame
  if not f or not self.cells then return end
  local ctx = self.ctx
  local height = ctx:Get("height")
  f:SetHeight(height)
  local leftIds, rightIds = self:Groups()
  local function widths(ids, out)
    local list = {}
    for _, id in ipairs(ids) do
      local cell = self.cells[id]
      if cell.on then list[#list + 1] = cell.w out[#out + 1] = cell end
    end
    return list
  end
  local leftCells, rightCells = {}, {}
  local lw, rw = widths(leftIds, leftCells), widths(rightIds, rightCells)
  local full = self:FullWidth()
  local xp
  if self.xpEmbedded then
    xp = { place = ctx:Get("xpPlace"), width = ctx:Get("xpWidth") }
  end
  local gap = math.floor(height * 0.6 + 0.5)
  local out = Pack.Layout({ left = lw, right = rw, gap = gap, pad = 8, width = full and f:GetWidth() or nil, xp = xp })
  if not full then f:SetWidth(out.width) end
  local iconSize = math.max(10, height - 8)
  local function placeCells(cells, slots)
    for i, cell in ipairs(cells) do
      local slot = slots[i]
      -- No slot: the row is too narrow for this cell (Pack.Layout left it out).
      cell.dropped = slot == nil
      if not slot then
        cell:Hide()
      else
        cell:Show()
        cell:ClearAllPoints()
        cell:SetPoint("TOPLEFT", f, "TOPLEFT", slot.x, 0)
        cell:SetSize(slot.w, height)
        cell.icon:ClearAllPoints()
        cell.icon:SetPoint("LEFT", cell, "LEFT", 0, 0)
        cell.label:ClearAllPoints()
        cell.label:SetPoint("LEFT", cell, "LEFT", cell.icon:IsShown() and (iconSize + 4) or 0, 0)
        cell.text:ClearAllPoints()
        if cell.label:IsShown() then cell.text:SetPoint("LEFT", cell.label, "RIGHT", 4, 0)
        else cell.text:SetPoint("LEFT", cell, "LEFT", cell.icon:IsShown() and (iconSize + 4) or 0, 0) end
      end
    end
  end
  placeCells(leftCells, out.left)
  placeCells(rightCells, out.right)
  local slot = self.xpSlot
  if out.xp then
    slot:ClearAllPoints()
    slot:SetPoint("TOPLEFT", f, "TOPLEFT", out.xp.x, -1)
    slot:SetSize(out.xp.w, height - 2)
    slot:Show()
  else
    slot:Hide()
  end
  self:PlaceSecure()
end

-- The XP bar inside the status bar --------------------------------------------------------------------------
-- The provider itself, not the proxy: SyncXP tells by identity when another one took over. Every method used here
-- is in the xp.display contract, which ctx:Provide checks.
function P:XPImpl()
  if not self.ctx:Get("showXP") then return nil end
  return self.ctx:UseRaw("xp.display")
end

function P:SyncXP()
  if not self.frame then return end
  local xp = self:XPImpl()
  local want = xp and xp.Visible()
  if want and self.xpEmbedded ~= xp then
    if self.xpEmbedded then self.xpEmbedded.Release() end
    self.xpEmbedded = xp
    self:Relayout()
    xp.Embed(self.xpSlot)
  elseif not want and self.xpEmbedded then
    local old = self.xpEmbedded
    self.xpEmbedded = nil
    old.Release()
    self:Relayout()
  end
end

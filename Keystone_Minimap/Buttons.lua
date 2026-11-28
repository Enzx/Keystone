-- Keystone minimap: other addons' minimap buttons, gathered off the map's edge into a drawer (opened from a button on
-- the map) or a bar (a panel of its own, placed in the mover, docked below the map at first).
--
-- Found on the map and the frames around it: LibDBIcon's buttons by name, and named buttons of button size whose names
-- say minimap button (Model.ButtonKind); the game's frames, map pins and the names the player leaves out stay. A
-- collected button keeps its own art and clicks; it is remembered as it was (parent, points, scale) and put back where
-- its addon had it when collecting stops or the plugin is turned off (LibDBIcon places its own again). A protected
-- button (one an addon made from a secure template) is never moved in combat: it is left where it is, and the scan,
-- the release or the layout that needed it runs again once combat ends (P:AfterCombat).
local _, M = ...
local Model, P = M.Model, M.Plugin
local K = LibStub("Keystone-1.0")

local GAP, PAD = 4, 4

local function g(name) return rawget(_G, name) end
local num = K.Num
-- Whether moving a button now would be blocked: a protected button in combat.
local function locked(button)
  return InCombatLockdown() and button.IsProtected ~= nil and button:IsProtected() and true or false
end
local function ldb() return LibStub and LibStub("LibDBIcon-1.0", true) end

-- Building ----------------------------------------------------------------------------------------------------------
function P:BuildDrawer(W)
  local b = CreateFrame("Button", nil, self.overlay, "BackdropTemplate")
  W.Backdrop(b, "surface2", "borderStrong", 0.9, "small")
  b:SetSize(20, 20)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  local count = P.FontString(b, W)
  count:SetPoint("CENTER")
  b:SetScript("OnClick", function(_, button)
    if button == "RightButton" then return P.ctx:OpenSettings() end
    P:ToggleDrawer()
    P:ShowDrawerTip(b)
  end)
  b:SetScript("OnEnter", function() P:Hover(true) P:ShowDrawerTip(b) end)
  b:SetScript("OnLeave", function() P.ctx:HideTooltip(b) P:Hover(false) end)
  b:Hide()
  self.drawerButton = b
  self.texts.drawerCount = count

  local d = CreateFrame("Frame", nil, self.frame, "BackdropTemplate")
  W.Backdrop(d, "surface1", "borderSubtle", "panel", "panel")
  d:SetFrameLevel(self.overlay:GetFrameLevel() + 5)
  d.Layout = function() end
  d:Hide()
  self.drawer = d
end

function P:ShowDrawerTip(owner)
  local tip = self:Tip(owner)
  tip:Title("Addon buttons")
  tip:Row("Gathered here", tostring(self:ButtonCount()))
  tip:Hint("LeftButton", nil, self.drawerOpen and "Close the drawer" or "Open the drawer")
  tip:Hint("RightButton", nil, "Settings")
  tip:Show()
end

-- The drawer --------------------------------------------------------------------------------------------------------
function P:ToggleDrawer()
  if self.drawerOpen then return self:CloseDrawer() end
  if self.ctx:Get("collect") ~= "drawer" or self:ButtonCount() == 0 then return end
  self:ScanButtons()
  self.drawerOpen = true
  self:PlaceDrawer()
  self.drawer:Show()
end

function P:CloseDrawer()
  self.drawerOpen = false
  if self.drawer then self.drawer:Hide() end
end

-- Beside the map, away from the screen edge it is near (Model.DrawerSide), past the Custom look's border.
function P:PlaceDrawer()
  local f, d = self.frame, self.drawer
  local cx, cy = f:GetCenter()
  local scale = f:GetEffectiveScale() / UIParent:GetEffectiveScale()
  local side = Model.DrawerSide(cx and cx * scale, cy and cy * scale, UIParent:GetWidth(), UIParent:GetHeight())
  local gap = 6 + (self.borderWidth or 0)
  d:ClearAllPoints()
  if side == "LEFT" then d:SetPoint("TOPRIGHT", f, "TOPLEFT", -gap, 0)
  elseif side == "RIGHT" then d:SetPoint("TOPLEFT", f, "TOPRIGHT", gap, 0)
  elseif side == "BOTTOM" then d:SetPoint("TOP", f, "BOTTOM", 0, -gap)
  else d:SetPoint("BOTTOM", f, "TOP", 0, gap) end
end

-- The bar -------------------------------------------------------------------------------------------------------------
-- A panel of its own, made the first time the bar is asked for in this enable.
function P:BarFrame()
  local ctx = self.ctx
  if not self.barMade then
    self.barMade = true
    self.bar = ctx:Panel("minimap.buttons", {
      title = "Minimap buttons", chrome = "bare", strata = "LOW",
      default = { point = "TOPRIGHT", rel = "minimap", relPoint = "BOTTOMRIGHT", x = 0, y = -6, w = 120, h = 34 },
      size = function() return P.barW or 34, P.barH or 34 end,
      visibility = ctx:Get("visibility"), fade = { idleAlpha = ctx:Get("idleAlpha"), delay = 4 },
      build = function(f) f.Layout = function() end end,
    })
    ctx:ApplyPanelVisibility("minimap.buttons")
  end
  ctx:SetPanelHidden("minimap.buttons", false)
  return self.bar
end

function P:ApplyBarVisibility()
  if self.barMade then self.ctx:ApplyPanelVisibility("minimap.buttons") end
end

-- Collecting ----------------------------------------------------------------------------------------------------------
function P:ButtonCount()
  local n = 0
  for button in pairs(self.collected or {}) do
    if button:IsShown() then n = n + 1 end
  end
  return n
end

-- Where collected buttons go now: the drawer, the bar, or nowhere (collecting is off).
function P:ButtonHome()
  local mode = self.ctx:Get("collect")
  if mode == "drawer" then return self.drawer end
  if mode == "bar" then return self:BarFrame() end
  return nil
end

function P:ApplyButtons()
  if not self.taken then return end
  if self:HoldsLocked() then return self:AfterCombat("buttons", function() P:ApplyButtons() end) end
  local ctx = self.ctx
  self:ReleaseButtons()
  self.skipNames = Model.ParseNames(ctx:Get("leaveOut"))
  local mode = ctx:Get("collect")
  if mode ~= "bar" and self.barMade then ctx:SetPanelHidden("minimap.buttons", true) end
  if mode ~= "drawer" then self:CloseDrawer() end
  if mode ~= "off" then self:ScanButtons() end
  self:LayoutButtons()
end

-- Whether a collected button can't be moved now (protected, in combat).
function P:HoldsLocked()
  for button in pairs(self.collected or {}) do
    if locked(button) then return true end
  end
  return false
end

-- Looks for buttons to collect on the map and the frames around it, and among LibDBIcon's.
function P:ScanButtons()
  if not self.taken or self.ctx:Get("collect") == "off" then return end
  local found = false
  local function consider(frame)
    if type(frame) ~= "table" or not frame.GetName or (self.collected and self.collected[frame]) then return end
    if frame.IsForbidden and frame:IsForbidden() then return end
    local name = frame:GetName()
    local kind = Model.ButtonKind(name, num(frame:GetWidth()), num(frame:GetHeight()), self.skipNames)
    if kind and self:Collect(frame, kind, name) then found = true end
  end
  for _, name in ipairs({ "Minimap", "MinimapBackdrop", "MinimapCluster" }) do
    local parent = g(name)
    if parent then
      for _, child in ipairs({ parent:GetChildren() }) do consider(child) end
    end
  end
  local lib = ldb()
  if lib and lib.GetButtonList then
    for _, name in ipairs(lib:GetButtonList()) do consider(lib:GetMinimapButton(name)) end
  end
  for _, piece in ipairs(Model.PIECES) do
    local frame = self:PieceCollected(piece.id) and self:PieceFrame(piece.id)
    if frame and not (self.collected and self.collected[frame]) and self:Collect(frame, "game", frame:GetName() or piece.id) then
      found = true
    end
  end
  if found then self:LayoutButtons() end
end

-- Scans again shortly after a login or an addon loading, once per burst.
function P:ScanSoon()
  if self.scanPending or not self.taken then return end
  self.scanPending = true
  self.ctx:After(1, function()
    P.scanPending = false
    P:ScanButtons()
  end)
end

-- Collects one button; false when it can't be now (collecting is off, or a protected button in combat: the scan runs
-- again after combat).
function P:Collect(button, kind, name)
  self.collected = self.collected or {}
  local home = self:ButtonHome()
  if not home then return false end
  if locked(button) then
    self:AfterCombat("scan", function() P:ScanButtons() end)
    return false
  end
  local s = P.Remember(button, "moved")
  P.Remember(button, "faded")
  s.kind, s.ldbName = kind, kind == "ldb" and name:sub(#Model.LDB_PREFIX + 1) or nil
  self.collected[button] = s
  if kind == "ldb" then
    -- Shown in full in the drawer (LibDBIcon's own fade-on-hover would keep it invisible there), and not dragged
    -- around a map it no longer sits on.
    s.fadeBefore = button.showOnMouseover
    local lib = ldb()
    if lib and s.fadeBefore then pcall(lib.ShowOnEnter, lib, s.ldbName, false) end
    button:RegisterForDrag()
  end
  button:SetParent(home)
  button:SetAlpha(1)
  local ctx = self.ctx
  if not (self.hookedButtons and self.hookedButtons[button]) then
    self.hookedButtons = self.hookedButtons or setmetatable({}, { __mode = "k" })
    self.hookedButtons[button] = true
    -- Its addon places it again now and then (LibDBIcon on Refresh): back into its cell.
    ctx:Hook(button, "SetPoint", function() P:PlaceButton(button) end)
    ctx:HookScript(button, "OnShow", function() P:LayoutButtons() end)
    ctx:HookScript(button, "OnHide", function() P:LayoutButtons() end)
    ctx:HookScript(button, "OnClick", function(b)
      local c = P.collected and P.collected[b]
      if c and c.kind == "game" then return end
      if P.ctx:Get("collect") == "drawer" and P.ctx:Get("drawerCloses") then P:CloseDrawer() end
    end)
  end
  return true
end

-- Gives every collected button back (the callers wait for combat to end while one is protected: ApplyButtons; the
-- plugin's GiveBack runs through ctx:Secure).
function P:ReleaseButtons()
  if not self.collected then return end
  local lib = ldb()
  for button, s in pairs(self.collected) do
    self.collected[button] = nil
    P.PutBack(button)
    if s.kind == "ldb" then
      button:RegisterForDrag("LeftButton")
      if lib then
        if s.fadeBefore then pcall(lib.ShowOnEnter, lib, s.ldbName, true) end
        pcall(lib.Refresh, lib, s.ldbName)
      end
    end
  end
  self:CloseDrawer()
  self.barW, self.barH = nil, nil
end

-- Lays the collected buttons out in rows (Model.Grid), by name, in the drawer or the bar.
function P:LayoutButtons()
  if not (self.taken and self.collected) then
    if self.drawerButton then self.drawerButton:Hide() end
    return
  end
  local ctx = self.ctx
  local home = self:ButtonHome()
  local list = {}
  for button in pairs(self.collected) do
    if button:IsShown() then list[#list + 1] = button end
  end
  -- The game's own first, then by name.
  local collected = self.collected
  table.sort(list, function(a, b)
    local ga, gb = collected[a].kind == "game", collected[b].kind == "game"
    if ga ~= gb then return ga end
    return (a:GetName() or "") < (b:GetName() or "")
  end)
  local size = ctx:Get("addonButtonSize")
  local cells, w, h = Model.Grid(#list, ctx:Get("perRow"), size, GAP, PAD)
  self.cells = self.cells or {}
  for k in pairs(self.cells) do self.cells[k] = nil end
  for i, button in ipairs(list) do
    self.cells[button] = cells[i]
    if locked(button) then
      self:AfterCombat("layout", function() P:LayoutButtons() end)
    else
      if home and button:GetParent() ~= home then button:SetParent(home) end
      self:PlaceButton(button)
    end
  end
  local mode = ctx:Get("collect")
  if mode == "drawer" then
    self.drawer:SetSize(math.max(w, 1), math.max(h, 1))
    if #list == 0 then self:CloseDrawer() end
  elseif mode == "bar" and self.barMade then
    self.barW, self.barH = math.max(w, size + 2 * PAD), math.max(h, size + 2 * PAD)
    ctx:RefitPanel("minimap.buttons")
  end
  local b = self.drawerButton
  local show = mode == "drawer" and #list > 0
  if b then
    b:SetSize(ctx:Get("buttonSize"), ctx:Get("buttonSize"))
    self.texts.drawerCount:SetText(tostring(#list))
    if show ~= b:IsShown() then
      b:SetShown(show)
      self:Restack()
    end
  end
end

-- One button into its cell, scaled to the Addon button size.
function P:PlaceButton(button)
  if self.placing then return end
  local cell = self.cells and self.cells[button]
  local s = self.collected and self.collected[button]
  if not (cell and s) then return end
  if locked(button) then return self:AfterCombat("layout", function() P:LayoutButtons() end) end
  local home = button:GetParent()
  local side = math.max(s.w or 0, s.h or 0)
  local scale = side > 0 and self.ctx:Get("addonButtonSize") / side or 1
  self:Quietly("placing", function()
    button:SetScale(scale)
    button:ClearAllPoints()
    button:SetPoint("CENTER", home, "TOPLEFT", cell.x / scale, -cell.y / scale)
  end)
end

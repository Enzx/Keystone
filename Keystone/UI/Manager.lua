-- Keystone: main window (/ks). Tabs: Plugins, Third-party, Appearance, Diagnostics.
local _, ns = ...
local Theme, W, Storage, Bus = ns.Theme, ns.Widgets, ns.Storage, ns.Bus
local Manager = { tab = "plugins", selected = nil }
ns.Manager = Manager

local function L() return ns.Lifecycle end
Manager.L = L

-- Window ---------------------------------------------------------------------------------------------
function Manager:Create()
  if self.frame then return self.frame end
  -- With the category column (Blizzard controls) the window needs more room for three columns.
  local defaultW, defaultH = W.IsNative() and 1080 or 860, W.IsNative() and 620 or 560
  local saved = Storage.profile.layout["keystone.manager"]
  local function savePlace(frame)
    local point, _, relPoint, x, y = frame:GetPoint(1)
    Storage.profile.layout["keystone.manager"] = { point = point, relPoint = relPoint, x = x, y = y,
      w = math.floor(frame:GetWidth() + 0.5), h = math.floor(frame:GetHeight() + 0.5) }
  end
  local f = W.Panel(UIParent, {
    name = "KeystoneManager", title = "Keystone",
    width = saved and saved.w or defaultW, height = saved and saved.h or defaultH, strata = "HIGH",
    closable = true, movable = true, onMoved = savePlace,
  })
  tinsert(UISpecialFrames, "KeystoneManager")
  f:SetToplevel(true)
  f:EnableMouse(true)
  if saved then f:SetPoint(saved.point, UIParent, saved.relPoint, saved.x, saved.y) else f:SetPoint("CENTER") end

  -- Resizable from the bottom-right corner (the chat window's size grabber art).
  f:SetResizable(true)
  ns.Compat.SetResizeBounds(f, 820, 480, 1800, 1200)
  local grip = CreateFrame("Button", nil, f)
  grip:SetSize(16, 16)
  grip:SetPoint("BOTTOMRIGHT", -3, 3)
  grip:SetFrameLevel(f:GetFrameLevel() + 30)
  grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
  grip:SetScript("OnMouseDown", function() f:StartSizing("BOTTOMRIGHT") end)
  grip:SetScript("OnMouseUp", function()
    f:StopMovingOrSizing()
    savePlace(f)
  end)
  W.Tip(grip, "Resize", "Drag to resize the Keystone window.")
  f:Hide()
  self.frame = f
  local body = f.body

  local tabItems = {
    { value = "plugins", text = "Plugins" }, { value = "thirdparty", text = "Third-party" },
    { value = "appearance", text = "Appearance" }, { value = "diagnostics", text = "Diagnostics" },
  }
  if W.IsNative() then
    -- The options window's layout: categories in a column on the left.
    self.tabs = W.NavList(body, tabItems, function(v) Manager:ShowTab(v) end, 150)
    self.tabs:SetPoint("TOPLEFT", 0, -4)
    self.navWidth = 150
    local rule = body:CreateTexture(nil, "ARTWORK")
    rule:SetColorTexture(1, 1, 1, 0.08)
    rule:SetWidth(1)
    rule:SetPoint("TOPLEFT", body, "TOPLEFT", self.navWidth + 8, 0)
    rule:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", self.navWidth + 8, 0)
  else
    self.tabs = W.Segmented(body, tabItems, function(v) Manager:ShowTab(v) end)
    self.tabs:SetPoint("TOPLEFT")
  end

  self.summary = W.Text(body, "small", "textMuted")
  self.summary:SetPoint("TOPRIGHT", 0, -6)

  self:CreateBanner(body)
  self.content = CreateFrame("Frame", nil, body)
  self.pages = {
    plugins = self:CreatePluginsPage(),
    thirdparty = self:CreateThirdPartyPage(),
    appearance = self:CreateAppearancePage(),
    diagnostics = self:CreateDiagnosticsPage(),
  }
  self:LayoutBody()
  Bus:Listen(nil, "KS_PLAN_CHANGED", function() Manager:QueueRefresh() end)
  Bus:Listen(nil, "KS_NODE_STATE", function() Manager:QueueRefresh() end)
  f:SetScript("OnShow", function() Manager:Refresh() end)
  return f
end

function Manager:LayoutBody()
  local body = self.frame.body
  self.content:ClearAllPoints()
  -- With the category column, content starts right of it and only the summary line sits above.
  local left = self.navWidth and (self.navWidth + 18) or 0
  local top = self.navWidth and 22 or (Theme:M("row") + 10)
  if self.banner:IsShown() then
    self.banner:ClearAllPoints()
    self.banner:SetPoint("TOPLEFT", body, "TOPLEFT", left, -top)
    self.banner:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, -top)
    top = top + self.banner:GetHeight() + 8
  end
  self.content:SetPoint("TOPLEFT", body, "TOPLEFT", left, -top)
  self.content:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)
end

function Manager:QueueRefresh()
  if self.queued or not self.frame or not self.frame:IsShown() then return end
  self.queued = true
  C_Timer.After(0, function() Manager.queued = false Manager:Refresh() end)
end

function Manager:Toggle(tab)
  self:Create()
  if self.frame:IsShown() and (not tab or tab == self.tab) then self.frame:Hide() return end
  if tab then self.tab = tab end
  self.frame:Show()
  self:ShowTab(self.tab)
end

function Manager:ShowTab(tab)
  self.tab = tab
  self.tabs:SetSelected(tab)
  for key, page in pairs(self.pages) do page:SetShown(key == tab) end
  self:Refresh()
end

function Manager:Refresh()
  if not self.frame or not self.frame:IsShown() then return end
  local c = L():Counts()
  self.summary:SetText(("%d of %d running  ·  profile %s  ·  v%s"):format(c.active, c.total, Storage.profileName, ns.VERSION))
  self:RefreshBanner()
  self:LayoutBody()
  local page = self.pages[self.tab]
  if page and page.Refresh then page:Refresh() end
end

-- Banner: reload plan + exclusive conflicts -------------------------------------------------------------
function Manager:CreateBanner(body)
  local b = CreateFrame("Frame", nil, body, "BackdropTemplate")
  b:SetHeight(46)
  W.Backdrop(b, "warning", "warning", 0.10)
  local icon = W.Text(b, "title", "warning")
  icon:SetPoint("TOPLEFT", 10, -8)
  icon:SetText("!")
  b.title = W.Text(b, "body", "text")
  b.title:SetPoint("TOPLEFT", 26, -8)
  b.text = W.Text(b, "small", "text2")
  b.text:SetPoint("TOPLEFT", b.title, "BOTTOMLEFT", 0, -3)
  b.text:SetPoint("RIGHT", b, "RIGHT", -260, 0)
  b.text:SetJustifyH("LEFT")
  b.apply = W.Button(b, "Apply & Reload", "primary", function() L():ApplyReload(Manager.bannerActions) end)
  b.apply:SetPoint("RIGHT", -10, 0)
  b.discard = W.Button(b, "Discard", "ghost", function() L():DiscardReloadPlan() end)
  b.discard:SetPoint("RIGHT", b.apply, "LEFT", -6, 0)
  b:Hide()
  self.banner = b
end

function Manager:RefreshBanner()
  local plan = L().plan
  local b = self.banner
  if not plan then b:Hide() return end
  local actions, lines = {}, {}
  for _, a in ipairs(plan.reloadActions) do
    actions[#actions + 1] = a
    lines[#lines + 1] = (a.op == "enable" and "Enable " or "Disable ") .. a.addon
  end
  local conflictText
  for _, issue in ipairs(plan.issues) do
    if issue.kind == "exclusive" and issue.fix and #actions == 0 then
      conflictText = issue.text
      for _, a in ipairs(issue.fix) do
        actions[#actions + 1] = a
        lines[#lines + 1] = "Disable " .. a.addon .. " (keep " .. issue.keep .. ")"
      end
    end
  end
  self.bannerActions = actions
  if #actions == 0 then b:Hide() return end
  b.title:SetText(conflictText and "Conflict found" or "Reload needed")
  b.text:SetText((conflictText and (conflictText .. "  ") or "") .. table.concat(lines, " · ") .. " (this character)")
  b.discard:SetShown(not conflictText)
  b.apply:SetLabel(conflictText and "Fix & Reload" or "Apply & Reload")
  b:Show()
end

-- Settings-panel entry ---------------------------------------------------------------------------------------------------
function Manager:RegisterSettingsEntry()
  local canvas = CreateFrame("Frame")
  local title = W.Text(canvas, "title", "text")
  title:SetPoint("TOPLEFT", 16, -16)
  title:SetText("Keystone")
  local desc = W.Text(canvas, "body", "text2")
  desc:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
  desc:SetText("Plugins, third-party addons, appearance and diagnostics live in the Keystone window.")
  local open = W.Button(canvas, "Open Keystone  (/ks)", "primary", function()
    if SettingsPanel and SettingsPanel:IsShown() then HideUIPanel(SettingsPanel) end
    if InterfaceOptionsFrame and InterfaceOptionsFrame:IsShown() then InterfaceOptionsFrame:Hide() end
    Manager:Toggle()
  end)
  open:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -14)
  self.settingsHandle = ns.Compat.RegisterSettingsCanvas(canvas, "Keystone")
end

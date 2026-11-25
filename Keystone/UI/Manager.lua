-- Keystone: main window (/ks). Tabs: Plugins, Third-party, Appearance, Diagnostics.
local _, ns = ...
local Util, Theme, W, Storage, Registry, Bus, Telemetry, Feedback =
  ns.Util, ns.Theme, ns.Widgets, ns.Storage, ns.Registry, ns.Bus, ns.Telemetry, ns.Feedback
local Manager = { tab = "plugins", selected = nil }
ns.Manager = Manager

local function L() return ns.Lifecycle end
local function stateOf(id)
  local plan = L().plan
  local st = plan and plan.nodes[id]
  return st and st.state or "inactive", st and st.reason, st and st.fix
end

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

-- Shared row pool for lists ------------------------------------------------------------------------------
local function listRow(parent)
  local r = CreateFrame("Button", nil, parent)
  r:SetHeight(40)
  r.bg = W.Fill(r, "surface3", "BACKGROUND")
  r.bg:SetAllPoints()
  r.bg:Hide()
  r.bar = W.Fill(r, "accent", "ARTWORK")
  r.bar:SetPoint("TOPLEFT", 0, -4)
  r.bar:SetPoint("BOTTOMLEFT", 0, 4)
  r.bar:SetWidth(2)
  r.bar:Hide()
  r.dot = W.Dot(r, 8)
  r.dot:SetPoint("TOPLEFT", 10, -10)
  r.name = W.Text(r, "body", "text")
  r.name:SetPoint("TOPLEFT", 26, -5)
  r.name:SetPoint("RIGHT", r, "RIGHT", -100, 0)
  r.name:SetJustifyH("LEFT")
  r.sub = W.Text(r, "small", "textMuted")
  r.sub:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -3)
  r.sub:SetPoint("RIGHT", r, "RIGHT", -50, 0)
  r.sub:SetJustifyH("LEFT")
  r.ver = W.Text(r, "small", "textMuted")
  r.ver:SetPoint("TOPRIGHT", -46, -7)
  r.toggle = W.Toggle(r)
  r.toggle:SetPoint("TOPRIGHT", -8, -6)
  r:SetScript("OnEnter", function(self) if not self.selected then self.bg:Show() end end)
  r:SetScript("OnLeave", function(self) if not self.selected then self.bg:Hide() end end)
  function r:SetSelected(on)
    self.selected = on
    self.bar:SetShown(on)
    W.SetFill(self.bg, on and "accentMuted" or "surface3")
    self.bg:SetShown(on)
  end
  return r
end

local function header(parent)
  local h = CreateFrame("Frame", nil, parent)
  h:SetHeight(24)
  h.text = W.SectionLabel(h, "")
  h.text:SetPoint("BOTTOMLEFT", 10, 4)
  return h
end

-- Plugins page -----------------------------------------------------------------------------------------------
function Manager:CreatePluginsPage()
  local page = CreateFrame("Frame", nil, self.content)
  page:SetAllPoints()
  local listBg = CreateFrame("Frame", nil, page, "BackdropTemplate")
  listBg:SetPoint("TOPLEFT")
  listBg:SetPoint("BOTTOMLEFT")
  listBg:SetWidth(340)
  W.Backdrop(listBg, "surface0", "borderSubtle", 0.5)
  local list = W.Scroll(listBg)
  list:SetPoint("TOPLEFT", 1, -1)
  list:SetPoint("BOTTOMRIGHT", -1, 1)
  page.list, page.rows, page.headers = list, {}, {}

  local detail = W.Scroll(page)
  detail:SetPoint("TOPLEFT", listBg, "TOPRIGHT", 14, 0)
  detail:SetPoint("BOTTOMRIGHT", -2, 0)
  page.detail = detail
  local d = detail.content
  page.dTitle = W.Text(d, "title", "text")
  page.dTitle:SetPoint("TOPLEFT", 0, -2)
  page.dState = W.Text(d, "small", "text2")
  page.dState:SetPoint("TOPLEFT", page.dTitle, "BOTTOMLEFT", 0, -4)
  page.dExplain = W.Text(d, "number", "text2")
  page.dExplain:SetPoint("TOPLEFT", page.dState, "BOTTOMLEFT", 0, -10)
  page.dExplain:SetPoint("RIGHT", d, "RIGHT", -10, 0)
  page.dExplain:SetJustifyH("LEFT")
  page.dExplain:SetJustifyV("TOP")
  page.dExplain:SetWordWrap(true)
  W.SetRole(page.dExplain, "small")
  page.actions = {}
  for i = 1, 3 do
    local b = W.Button(d, "", i == 1 and "primary" or "default")
    page.actions[i] = b
  end
  page.sectionLabel = W.SectionLabel(d, "")
  page.extraRows = {}
  page.optionsHolder = CreateFrame("Frame", nil, d)

  function page.Refresh() Manager:RefreshPlugins(page) end
  return page
end

local function nodeSub(n, state, reason)
  if state ~= "active" then return reason or W.STATE_LABELS[state] or state end
  if n.kind == "adapter" then
    local caps = {}
    for _, p in ipairs(n.provides or {}) do caps[#caps + 1] = p.name end
    return "Provides " .. table.concat(caps, ", ")
  end
  return n.category or ""
end

function Manager:RefreshPlugins(page)
  local nodes = L().nodes
  local plugins, adapters = {}, {}
  for _, n in ipairs(nodes) do
    if n.kind == "adapter" then adapters[#adapters + 1] = n else plugins[#plugins + 1] = n end
  end
  table.sort(plugins, function(a, b) return (a.title or a.id) < (b.title or b.id) end)
  table.sort(adapters, function(a, b) return (a.title or a.id) < (b.title or b.id) end)
  local caps = {}
  for name, c in pairs(Registry.contracts) do
    local providers = 0
    for _, n in ipairs(nodes) do
      for _, p in ipairs(n.provides or {}) do if p.name == name then providers = providers + 1 end end
    end
    if providers > 0 then caps[#caps + 1] = { name = name, contract = c, count = providers } end
  end
  table.sort(caps, function(a, b) return a.name < b.name end)

  local content = page.list.content
  local y, ri, hi = 0, 0, 0
  local function addHeader(text)
    hi = hi + 1
    local h = page.headers[hi] or header(content)
    page.headers[hi] = h
    h.text:SetText(text:upper())
    h:ClearAllPoints()
    h:SetPoint("TOPLEFT", 0, -y)
    h:SetPoint("RIGHT", content, "RIGHT")
    h:Show()
    y = y + 24
  end
  local function addRow(setup)
    ri = ri + 1
    local r = page.rows[ri] or listRow(content)
    page.rows[ri] = r
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", 0, -y)
    r:SetPoint("RIGHT", content, "RIGHT", -4, 0)
    r:Show()
    setup(r)
    y = y + 42
  end
  local function nodeRow(n)
    addRow(function(r)
      local state, reason = stateOf(n.id)
      r.dot:SetState(state)
      r.name:SetText(n.title or n.id)
      r.sub:SetText(nodeSub(n, state, reason))
      W.SetTextColor(r.sub, (state == "blocked" or state == "failed" or state == "errored") and "danger"
        or ((state == "suppressed" or state == "reload") and "warning" or "textMuted"))
      r.ver:SetText(n.version and ("v" .. n.version) or "")
      r.toggle:Show()
      local userOn = Storage.profile.plugins[n.id] ~= false
      r.toggle:SetChecked(userOn)
      r.toggle:SetOnChange(function(_, t)
        Manager:TogglePlugin(n, t:GetChecked())
      end)
      r:SetSelected(Manager.selected == n.id)
      r:SetScript("OnClick", function() Manager.selected = n.id Manager:Refresh() end)
    end)
  end
  addHeader("Plugins")
  for _, n in ipairs(plugins) do nodeRow(n) end
  if #plugins == 0 then
    addRow(function(r)
      r.dot:SetState("inactive")
      r.name:SetText("No plugins installed")
      r.sub:SetText("Plugins are addons with X-Keystone-Id in their TOC")
      r.ver:SetText("")
      r.toggle:Hide()
      r:SetSelected(false)
      r:SetScript("OnClick", nil)
    end)
  end
  addHeader("Adapters")
  for _, n in ipairs(adapters) do nodeRow(n) end
  addHeader("Capabilities")
  for _, c in ipairs(caps) do
    addRow(function(r)
      local entry = L().plan and L().plan.providers[c.name]
      local primary = entry and L().nodeById[entry.primary]
      r.dot:SetState(entry and "active" or "inactive")
      r.name:SetText(c.name)
      r.sub:SetText((c.contract.exclusive and "exclusive" or "shared") .. "  ·  " ..
        (primary and ("provided by " .. (primary.title or primary.id)) or "no provider running") ..
        (Storage.profile.pins[c.name] and "  ·  pinned" or ""))
      W.SetTextColor(r.sub, "textMuted")
      r.ver:SetText(c.count .. " candidate" .. (c.count == 1 and "" or "s"))
      r.toggle:Hide()
      r:SetSelected(Manager.selected == "cap:" .. c.name)
      r:SetScript("OnClick", function() Manager.selected = "cap:" .. c.name Manager:Refresh() end)
    end)
  end
  for i = ri + 1, #page.rows do page.rows[i]:Hide() end
  for i = hi + 1, #page.headers do page.headers[i]:Hide() end
  page.list:SetContentHeight(y + 8)

  if not self.selected and plugins[1] then self.selected = plugins[1].id end
  self:RefreshDetail(page)
end

function Manager:TogglePlugin(n, on)
  local before = Storage.profile.plugins[n.id]
  L():SetEnabled(n.id, on)
  local state = stateOf(n.id)
  Feedback:Toast({
    text = (n.title or n.id) .. (on and " enabled" or " disabled"),
    sub = (on and state ~= "active") and ("Not running: " .. (select(2, stateOf(n.id)) or state)) or "Applied instantly, no reload",
    kind = on and (state == "active" and "success" or "warning") or "info",
    action = { label = "Undo", fn = function()
      L():SetEnabled(n.id, before ~= false)
    end },
  })
end

function Manager:RefreshDetail(page)
  local d = page.detail.content
  for _, b in ipairs(page.actions) do b:Hide() end
  for _, r in ipairs(page.extraRows) do r:Hide() end
  page.optionsHolder:Hide()
  page.sectionLabel:Hide()
  local sel = self.selected
  if not sel then page.dTitle:SetText("") page.dState:SetText("") page.dExplain:SetText("") return end

  local y -- running offset below the explain text
  local function placeActions(list)
    local x = 0
    for i, a in ipairs(list) do
      local b = page.actions[i]
      b.kind = a.kind or (i == 1 and "primary" or "default")
      b:SetLabel(a.label)
      b:SetScript("OnClick", a.fn)
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", page.dExplain, "BOTTOMLEFT", x, -12)
      b:Refresh()
      b:Show()
      x = x + b:GetWidth() + 6
    end
  end
  local extraIndex = 0
  local function extraRow(anchor, offset)
    extraIndex = extraIndex + 1
    local r = page.extraRows[extraIndex]
    if not r then
      r = CreateFrame("Frame", nil, d)
      r:SetHeight(Theme:M("row") + 4)
      r.label = W.Text(r, "body", "text")
      r.label:SetPoint("LEFT", 0, 0)
      r.label:SetJustifyH("LEFT")
      r.sub = W.Text(r, "small", "textMuted")
      r.sub:SetPoint("LEFT", r.label, "RIGHT", 8, 0)
      r.toggle = W.Toggle(r)
      r.toggle:SetPoint("RIGHT", -10, 0)
      r.button = W.Button(r, "", "default")
      r.button:SetPoint("RIGHT", -10, 0)
      page.extraRows[extraIndex] = r
    end
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -(offset or 4))
    r:SetPoint("RIGHT", d, "RIGHT")
    r.toggle:Hide()
    r.toggle:Enable()
    r.button:Hide()
    r.sub:SetText("")
    W.SetTextColor(r.label, "text")
    r:Show()
    return r
  end

  local lastAnchor
  if sel:sub(1, 4) == "cap:" then
    local cap = sel:sub(5)
    local contract = Registry.contracts[cap] or {}
    page.dTitle:SetText(cap)
    page.dState:SetText((contract.exclusive and "Exclusive capability: one provider runs" or "Shared capability: all providers run"))
    page.dExplain:SetText(contract.description or "")
    page.sectionLabel:SetText("PROVIDERS")
    page.sectionLabel:ClearAllPoints()
    page.sectionLabel:SetPoint("TOPLEFT", page.dExplain, "BOTTOMLEFT", 0, -16)
    page.sectionLabel:Show()
    lastAnchor = page.sectionLabel
    local pin = Storage.profile.pins[cap]
    local entry = L().plan and L().plan.providers[cap]
    for _, n in ipairs(L().nodes) do
      for _, p in ipairs(n.provides or {}) do
        if p.name == cap then
          local r = extraRow(lastAnchor, lastAnchor == page.sectionLabel and 6 or 2)
          local state, reason = stateOf(n.id)
          local selected = entry and entry.primary == n.id
          r.label:SetText((n.title or n.id) .. (pin == n.id and "  (pinned)" or ""))
          r.sub:SetText(selected and "in use" or (reason or W.STATE_LABELS[state] or state))
          W.SetTextColor(r.sub, selected and "success" or "textMuted")
          if contract.exclusive and pin ~= n.id then
            r.button:SetLabel("Use this")
            r.button:SetScript("OnClick", function()
              L():Pin(cap, n.id)
              local st = stateOf(n.id)
              Feedback:Toast({
                text = cap .. " pinned to " .. (n.title or n.id),
                sub = st == "reload" and "Reload needed - see the banner" or "Applied",
                kind = st == "reload" and "warning" or "success",
              })
              Feedback:Attention(Manager.frame, "manager")
            end)
            r.button:Show()
          end
          lastAnchor = r
        end
      end
    end
    if pin then
      placeActions({ { label = "Clear pin", kind = "ghost", fn = function() L():Pin(cap, nil) end } })
    end
    page.detail:SetContentHeight(400)
    return
  end

  local n = L().nodeById[sel]
  if not n then self.selected = nil return end
  local state, reason, fix = stateOf(n.id)
  page.dTitle:SetText(n.title or n.id)
  page.dState:SetText((W.STATE_LABELS[state] or state) .. "  ·  " .. n.id .. "  ·  v" .. tostring(n.version))
  W.SetTextColor(page.dState, W.STATE_TOKENS[state] or "text2")
  page.dExplain:SetText(table.concat(L():Explain(n.id), "\n"))

  local acts = {}
  local userOn = Storage.profile.plugins[n.id] ~= false
  acts[#acts + 1] = { label = userOn and "Disable" or "Enable", kind = userOn and "default" or "primary",
    fn = function() Manager:TogglePlugin(n, not userOn) end }
  if state == "errored" or state == "failed" then
    acts[#acts + 1] = { label = "Retry", fn = function()
      L().failed[n.id], L().faulted[n.id] = nil, nil
      L():Rebuild()
    end }
  end
  if state == "suppressed" then
    for _, p in ipairs(n.provides or {}) do
      local c = Registry.contracts[p.name]
      if c and c.exclusive then
        acts[#acts + 1] = { label = "Use for " .. p.name, fn = function() L():Pin(p.name, n.id) end }
        break
      end
    end
  end
  placeActions(acts)
  lastAnchor = page.actions[1]

  if n.kind == "adapter" then
    local def = Registry.adapters[n.id]
    if def and def.skin then
      local r = extraRow(lastAnchor, 14)
      local _, userOwned = ns.Skins:Summary(n.id)
      r.label:SetText("Apply Keystone theme to " .. (def.target or "this addon")
        .. (userOwned > 0 and ("  (" .. userOwned .. " setting" .. (userOwned == 1 and "" or "s") .. " you changed are left alone)") or ""))
      r.toggle:SetChecked(Storage.profile.skins[n.id] ~= false)
      r.toggle:SetOnChange(function(_, t)
        if t:GetChecked() then Storage.profile.skins[n.id] = nil else Storage.profile.skins[n.id] = false end
        L():DisableNode(n.id, "skin toggled")
        L():Rebuild()
      end)
      r.toggle:Show()
      lastAnchor = r
    end
    local features = L():GetFeatures(n.id)
    local keys = Util.SortedKeys(features)
    if #keys > 0 then
      page.sectionLabel:SetText("FEATURES OF " .. (def.target or n.id):upper())
      page.sectionLabel:ClearAllPoints()
      page.sectionLabel:SetPoint("TOPLEFT", lastAnchor, "BOTTOMLEFT", 0, -16)
      page.sectionLabel:Show()
      lastAnchor = page.sectionLabel
      for _, key in ipairs(keys) do
        local f = features[key]
        local r = extraRow(lastAnchor, lastAnchor == page.sectionLabel and 6 or 2)
        r.label:SetText(f.label or key)
        local ok, value = pcall(f.get)
        r.toggle:SetChecked(ok and value)
        r.toggle:SetOnChange(function(_, t)
          if not L():SetFeature(n.id, key, t:GetChecked()) then
            t:SetChecked(not t:GetChecked())
            Feedback:Error(t)
          end
        end)
        r.toggle:SetEnabled(state == "active")
        r.toggle:Show()
        lastAnchor = r
      end
    end
    page.detail:SetContentHeight(200 + extraIndex * 30)
    return
  end

  local plugin = Registry.plugins[n.id]
  if plugin and plugin.options then
    page.sectionLabel:SetText("SETTINGS")
    page.sectionLabel:ClearAllPoints()
    page.sectionLabel:SetPoint("TOPLEFT", lastAnchor, "BOTTOMLEFT", 0, -18)
    page.sectionLabel:Show()
    page.optionsHolder:ClearAllPoints()
    page.optionsHolder:SetPoint("TOPLEFT", page.sectionLabel, "BOTTOMLEFT", 0, -10)
    page.optionsHolder:SetPoint("RIGHT", d, "RIGHT", -12, 0)
    local opts = ns.OptionsGen:Page(page.optionsHolder, n.id)
    page.optionsHolder:SetHeight(opts:GetHeight())
    page.optionsHolder:Show()
    page.detail:SetContentHeight(220 + page.dExplain:GetStringHeight() + opts:GetHeight())
  else
    if not plugin and n.kind == "plugin" then
      local r = extraRow(lastAnchor, 16)
      r.label:SetText("Settings appear once the plugin has loaded.")
      W.SetTextColor(r.label, "textMuted")
    end
    page.detail:SetContentHeight(260)
  end
end

-- Third-party page ------------------------------------------------------------------------------------------
function Manager:CreateThirdPartyPage()
  local page = CreateFrame("Frame", nil, self.content)
  page:SetAllPoints()
  local intro = W.Text(page, "small", "text2")
  intro:SetPoint("TOPLEFT", 0, 0)
  intro:SetPoint("RIGHT", page, "RIGHT")
  intro:SetJustifyH("LEFT")
  intro:SetWordWrap(true)
  intro:SetText("Choose which third-party addons run for characters on this profile. Changes are collected into a reload plan (banner above); nothing changes until you apply it.")
  local list = W.Scroll(page)
  list:SetPoint("TOPLEFT", 0, -34)
  list:SetPoint("BOTTOMRIGHT")
  page.list, page.rows = list, {}
  function page.Refresh() Manager:RefreshThirdParty(page) end
  return page
end

function Manager:RefreshThirdParty(page)
  local issuesByAddon = {}
  for _, issue in ipairs(L().plan and L().plan.issues or {}) do
    for _, a in ipairs(issue.addons or {}) do issuesByAddon[a] = issue end
  end
  local addons = {}
  for _, a in ipairs(L().addons) do
    local m = a.manifest
    if not m and not a.name:match("^Blizzard_") then addons[#addons + 1] = a end
  end
  table.sort(addons, function(x, y) return x.title:lower() < y.title:lower() end)
  local content = page.list.content
  for i, a in ipairs(addons) do
    local r = page.rows[i] or listRow(content)
    page.rows[i] = r
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", 0, -(i - 1) * 42)
    r:SetPoint("RIGHT", content, "RIGHT", -4, 0)
    r:Show()
    local want = Storage.profile.thirdParty[a.name]
    local desired = want == nil and a.enabled or want
    local pending = want ~= nil and want ~= a.enabled
    r.dot:SetState(pending and "reload" or (a.loaded and "active" or (a.enabled and "suppressed" or "disabled")))
    r.name:SetText(a.title)
    local issue = issuesByAddon[a.name]
    local sub
    if pending then sub = (want and "Will be enabled" or "Will be disabled") .. " after reload"
    elseif issue then sub = issue.text
    elseif a.loaded then sub = "Loaded"
    elseif a.enabled then sub = a.lod and "Load on demand" or ("Not loaded: " .. tostring(a.reason or "?"))
    else sub = "Turned off for this character" end
    r.sub:SetText(sub)
    W.SetTextColor(r.sub, pending and "warning" or (issue and (issue.kind == "exclusive" and "danger" or "warning") or "textMuted"))
    r.ver:SetText(a.version and ("v" .. a.version) or "")
    r.toggle:Show()
    r.toggle:SetChecked(desired)
    r.toggle:SetOnChange(function(_, t)
      L():SetThirdParty(a.name, t:GetChecked())
    end)
    r:SetSelected(false)
    r:SetScript("OnClick", nil)
  end
  for i = #addons + 1, #page.rows do page.rows[i]:Hide() end
  page.list:SetContentHeight(#addons * 42 + 8)
end

-- Theme gallery cards ----------------------------------------------------------------------------------
-- Each card draws its theme as it ships (frame, art, title font and colors, a button and a bar), at full
-- size and scaled down so border art keeps its proportions. Cards are built once: theme definitions don't
-- change at runtime; only the selection ring follows the current theme.
local CARD_W, CARD_H, CARD_GAP, CARD_COLS = 196, 132, 12, 3
local PREVIEW_SCALE = 0.62

local function rgb(hex, a)
  local r, g, b = Util.HexToRGB(hex)
  return r, g, b, a or 1
end

local function previewFont(fs, face, size, mono)
  local path = ns.Media:FontPath(face, mono)
  if not fs:SetFont(path, size, "") then fs:SetFont(ns.Media:FallbackFont(), size, "") end
end

function Manager:ThemeCard(parent, name, onPick)
  local d = Theme:Describe(name)
  local c = CreateFrame("Button", nil, parent, "BackdropTemplate")
  c:SetSize(CARD_W, CARD_H)
  c.themeName = name
  local hl = c:CreateTexture(nil, "HIGHLIGHT")
  hl:SetPoint("TOPLEFT", 1, -1)
  hl:SetPoint("BOTTOMRIGHT", -1, 1)
  hl:SetColorTexture(1, 1, 1, 0.05)

  -- Preview, drawn at full size and scaled down.
  local pv = CreateFrame("Frame", nil, c, "BackdropTemplate")
  pv:SetScale(PREVIEW_SCALE)
  local pw, ph = (CARD_W - 10) / PREVIEW_SCALE, (CARD_H - 44) / PREVIEW_SCALE
  pv:SetSize(pw, ph)
  pv:SetPoint("TOPLEFT", c, "TOPLEFT", 5 / PREVIEW_SCALE, -5 / PREVIEW_SCALE)
  pv:EnableMouse(false)

  local f, l, t, r, b = d.frame, 1, 1, 1, 1
  -- The Blizzard window, else the theme's own nine-slice layout (Dialog, tooltip border), else a backdrop.
  local window = d.window or f.layout
  local titleBar = false
  if window then
    local ok, nine = pcall(CreateFrame, "Frame", nil, pv, "NineSlicePanelTemplate")
    if ok and nine and pcall(NineSliceUtil.ApplyLayoutByName, nine, window) then
      nine:SetAllPoints()
      if nine.Center then nine.Center:Hide() end
      -- Scaled down, snapped pieces round differently and drift apart; draw them unsnapped (as Questie does).
      for _, region in ipairs({ nine:GetRegions() }) do
        if region.SetSnapToPixelGrid then
          region:SetSnapToPixelGrid(false)
          region:SetTexelSnappingBias(0)
        end
      end
      local g = Theme.WINDOWS[window]
      l, t, r, b = g.l, g.t, g.r, g.b
      titleBar = g.titleBar == true
    else
      window = nil
    end
  end
  if not window then
    local i = f.pixel and 1 or f.inset
    l, t, r, b = i, i, i, i
    if f.pixel then
      pv:SetBackdrop({ bgFile = ns.Media.WHITE, edgeFile = ns.Media.WHITE, edgeSize = 1, insets = { left = 1, right = 1, top = 1, bottom = 1 } })
    else
      pv:SetBackdrop({ bgFile = f.bgFile, edgeFile = f.edgeFile, edgeSize = f.edgeSize, tile = f.tile, tileSize = f.tileSize,
        insets = { left = i, right = i, top = i, bottom = i } })
    end
    if f.tintBg then pv:SetBackdropColor(rgb(d.hex("surface1"), 0.96)) else pv:SetBackdropColor(1, 1, 1, 1) end
    if f.tintBorder then pv:SetBackdropBorderColor(rgb(d.hex("borderSubtle"))) else pv:SetBackdropBorderColor(1, 1, 1, 1) end
  end
  local inner = { l = l, t = t, r = r, b = b }
  local function inside(tex)
    tex:SetPoint("TOPLEFT", pv, "TOPLEFT", inner.l, -inner.t)
    tex:SetPoint("BOTTOMRIGHT", pv, "BOTTOMRIGHT", -inner.r, inner.b)
  end
  local art = pv:CreateTexture(nil, "BACKGROUND", nil, 7)
  inside(art)
  local hasArt = d.art and ns.Media:ApplyArt(art, d.art) or false
  art:SetShown(hasArt)
  if hasArt and not window then pv:SetBackdropColor(0, 0, 0, 0) end
  if window and not hasArt then
    local fill = pv:CreateTexture(nil, "BACKGROUND", nil, 6)
    inside(fill)
    if f.tintBg or f.bgFile == ns.Media.WHITE then
      fill:SetColorTexture(rgb(d.hex("surface1"), 0.96))
    else
      fill:SetTexture(f.bgFile, "REPEAT", "REPEAT")
      fill:SetHorizTile(true)
      fill:SetVertTile(true)
    end
  end

  -- Title: centered in a Blizzard window's title bar, else in the theme's header strip.
  local title = pv:CreateFontString(nil, "OVERLAY")
  previewFont(title, d.titleFace, d.titleSize + 2)
  title:SetTextColor(rgb(d.hex("title")))
  title:SetText(name)
  local top = inner.t
  if titleBar then
    title:SetPoint("TOP", pv, "TOP", 0, -3)
  else
    local headH = 30
    if d.chrome.header then
      local strip = pv:CreateTexture(nil, "BORDER")
      strip:SetPoint("TOPLEFT", inner.l, -inner.t)
      strip:SetPoint("TOPRIGHT", -inner.r, -inner.t)
      strip:SetHeight(headH)
      strip:SetColorTexture(rgb(d.hex("surface2")))
    end
    local x = inner.l + 12
    if d.chrome.gem then
      local gem = pv:CreateTexture(nil, "ARTWORK")
      gem:SetSize(9, 9)
      gem:SetRotation(math.rad(45))
      gem:SetColorTexture(rgb(d.hex("accent")))
      gem:SetPoint("LEFT", pv, "TOPLEFT", x, -(inner.t + headH / 2))
      x = x + 18
    end
    title:SetPoint("LEFT", pv, "TOPLEFT", x, -(inner.t + headH / 2))
    top = inner.t + headH
  end

  -- Sample content: a line of text, a button and a bar.
  local text = pv:CreateFontString(nil, "OVERLAY")
  previewFont(text, d.bodyFace, 15)
  text:SetTextColor(rgb(d.hex("text")))
  text:SetText("Rested  ·  Level 42")
  text:SetPoint("TOPLEFT", pv, "TOPLEFT", inner.l + 14, -(top + 14))
  local sub = pv:CreateFontString(nil, "OVERLAY")
  previewFont(sub, d.bodyFace, 13)
  sub:SetTextColor(rgb(d.hex("text2")))
  sub:SetText("Sample text in this theme")
  sub:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -5)

  local button = pv:CreateTexture(nil, "ARTWORK")
  button:SetColorTexture(rgb(d.hex("accent")))
  button:SetSize(92, 26)
  button:SetPoint("BOTTOMLEFT", pv, "BOTTOMLEFT", inner.l + 14, inner.b + 14)
  local label = pv:CreateFontString(nil, "OVERLAY")
  previewFont(label, d.bodyFace, 13)
  label:SetTextColor(rgb(d.hex("textInverse")))
  label:SetText("Button")
  label:SetPoint("CENTER", button, "CENTER", 0, 0)

  local track = pv:CreateTexture(nil, "ARTWORK")
  track:SetColorTexture(rgb(d.hex("surface0"), 0.9))
  track:SetHeight(12)
  track:SetPoint("LEFT", button, "RIGHT", 14, 0)
  track:SetPoint("RIGHT", pv, "RIGHT", -(inner.r + 14), 0)
  local bar = pv:CreateTexture(nil, "OVERLAY")
  bar:SetTexture(d.statusbar)
  bar:SetVertexColor(rgb(d.hex("accent")))
  bar:SetPoint("TOPLEFT", track, "TOPLEFT")
  bar:SetPoint("BOTTOMLEFT", track, "BOTTOMLEFT")
  C_Timer.After(0, function() bar:SetWidth(math.max(1, track:GetWidth() * 0.62)) end)

  -- Name and one-line description under the preview (in the current theme's own text style).
  local nameText = W.Text(c, "body", "text")
  nameText:SetPoint("BOTTOMLEFT", 8, 20)
  nameText:SetPoint("RIGHT", -24, 0)
  nameText:SetJustifyH("LEFT")
  nameText:SetText(name)
  local blurb = W.Text(c, "small", "textMuted")
  blurb:SetPoint("BOTTOMLEFT", 8, 6)
  blurb:SetPoint("RIGHT", -8, 0)
  blurb:SetJustifyH("LEFT")
  blurb:SetText(d.blurb)
  local check = c:CreateTexture(nil, "OVERLAY")
  check:SetTexture(ns.Media.ICON_OK)
  check:SetSize(16, 16)
  check:SetPoint("BOTTOMRIGHT", -6, 18)
  c.check = check

  function c:SetSelected(on)
    self.check:SetShown(on)
    if on then
      W.Backdrop(self, "accentMuted", "accent", nil, "flat")
    else
      W.Backdrop(self, "surface0", "borderSubtle", 0.4, "flat")
    end
  end
  c:SetScript("OnClick", function() if onPick then onPick(name) end end)
  W.Tip(c, name, d.blurb)
  c:SetSelected(false)
  return c
end

function Manager:ThemeGallery(parent)
  local g = CreateFrame("Frame", nil, parent)
  g.cards = {}
  local function pick(name)
    local before = Theme:Name()
    if name == before then return end
    Theme:SetUI("theme", name)
    local sub
    if Theme:ControlsWanted() ~= Theme:Controls() then
      sub = "Its " .. (Theme:ControlsWanted() == "blizzard" and "Blizzard" or "Keystone") .. " controls appear after a reload"
    end
    Feedback:Toast({ text = "Theme: " .. name, sub = sub, kind = "success", action = { label = "Undo", fn = function()
      Theme:SetUI("theme", before)
      Manager:Refresh()
    end } })
    Manager:Refresh()
  end
  for i, name in ipairs(Theme:Gallery()) do
    local card = self:ThemeCard(g, name, pick)
    local col, row = (i - 1) % CARD_COLS, math.floor((i - 1) / CARD_COLS)
    card:SetPoint("TOPLEFT", col * (CARD_W + CARD_GAP), -row * (CARD_H + CARD_GAP))
    g.cards[#g.cards + 1] = card
  end
  local rows = math.ceil(#g.cards / CARD_COLS)
  g:SetSize(CARD_COLS * CARD_W + (CARD_COLS - 1) * CARD_GAP, rows * CARD_H + math.max(0, rows - 1) * CARD_GAP)
  function g:Refresh()
    local current = Theme:Name()
    for _, card in ipairs(self.cards) do card:SetSelected(card.themeName == current) end
  end
  return g
end

-- Appearance page ----------------------------------------------------------------------------------------------
-- Everyday choices on top (theme gallery, accent, size, feedback, profile); the rest under a collapsed
-- Advanced section (controls, window frame, panel art, opacity, textures, font).
local ADVANCED_DEFAULT_ALPHA = 0.94

-- How many advanced settings differ from their defaults (shown on the collapsed header).
function Manager.AdvancedChanges(ui)
  local n = 0
  for _, key in ipairs({ "controls", "window", "panelBackground", "panelBorder", "statusbar", "font", "textStyle" }) do
    if ui[key] ~= nil and ui[key] ~= "" then n = n + 1 end
  end
  if ui.panelArt ~= nil then n = n + 1 end
  if ui.alpha and math.abs(ui.alpha - ADVANCED_DEFAULT_ALPHA) > 0.001 then n = n + 1 end
  return n
end

function Manager:CreateAppearancePage()
  local page = CreateFrame("Frame", nil, self.content)
  page:SetAllPoints()
  local scroll = W.Scroll(page)
  scroll:SetAllPoints()
  local host = scroll.content
  local ui = function() return Theme:UI() end

  -- A column of rows and section headers inside a frame, top to bottom.
  local function column(frame)
    local col = { y = 0 }
    function col.row(labelText, build)
      local r = CreateFrame("Frame", nil, frame)
      r:SetPoint("TOPLEFT", 0, -col.y)
      r:SetPoint("RIGHT", frame, "RIGHT", -12, 0)
      r:SetHeight(Theme:M("row") + 6)
      local label = W.Text(r, "body", "text2")
      label:SetPoint("LEFT", 0, 0)
      label:SetText(labelText)
      r.control = build(r)
      r.control:SetPoint("LEFT", 180, 0)
      col.y = col.y + Theme:M("row") + 12
      return r
    end
    function col.section(text)
      local h = W.Section(frame, text)
      local gap = col.y > 0 and 6 or 0
      h:SetPoint("TOPLEFT", 0, -(col.y + gap))
      h:SetPoint("RIGHT", frame, "RIGHT", -12, 0)
      col.y = col.y + gap + 32
      return h
    end
    function col.block(f, height)
      f:SetPoint("TOPLEFT", 0, -col.y)
      col.y = col.y + height
    end
    return col
  end
  local main = column(host)

  -- Theme: the gallery, then accent and size.
  main.section("Theme")
  local gallery = self:ThemeGallery(host)
  main.block(gallery, gallery:GetHeight() + 14)

  local accentRow = main.row("Accent", function(r)
    return W.Segmented(r, { { value = "theme", text = "Theme" }, { value = "class", text = "Class color" }, { value = "custom", text = "Custom" } },
      function(v) Theme:SetUI("accentMode", v) end)
  end)
  local swatch = W.ColorSwatch(accentRow, function() return ui().accent end, function(hex)
    ui().accent = hex
    ui().accentMode = "custom"
    Theme:Changed()
    accentRow.control:SetSelected("custom")
  end)
  swatch:SetPoint("LEFT", accentRow.control, "RIGHT", 10, 0)
  local densityRow = main.row("Density", function(r)
    return W.Segmented(r, { { value = "comfortable", text = "Comfortable" }, { value = "compact", text = "Compact" } },
      function(v) Theme:SetUI("density", v) end)
  end)
  local scaleRow = main.row("Font scale", function(r)
    local s = W.Slider(r, 0.8, 1.4, 0.05, function(v) Theme:SetUI("fontScale", v) end)
    s:SetWidth(200)
    return s
  end)

  main.section("Feedback and accessibility")
  local intensityRow = main.row("Feedback", function(r)
    return W.Segmented(r, { { value = "off", text = "Off" }, { value = "subtle", text = "Subtle" }, { value = "normal", text = "Normal" }, { value = "expressive", text = "Expressive" } },
      function(v)
        Theme:SetUI("intensity", v)
        Feedback:Toast({ text = "Feedback intensity: " .. v, kind = "info", priority = "low" })
      end)
  end)
  local toggles = {}
  for _, def in ipairs({
    { key = "reducedMotion", label = "Reduced motion" },
    { key = "sound", label = "Sounds (SFX channel, muted in combat)" },
    { key = "colorblind", label = "Colorblind-safe status colors" },
  }) do
    toggles[def.key] = main.row(def.label, function(r)
      return W.Toggle(r, function(v) Theme:SetUI(def.key, v) end)
    end)
  end

  main.section("Profile and layout")
  local profileRow = main.row("Profile", function(r)
    return W.Dropdown(r, function()
      local items = {}
      for _, name in ipairs(Storage:ListProfiles()) do items[#items + 1] = { value = name, text = name } end
      return items
    end, function(v) Manager:SwitchProfile(v, false) end)
  end)
  profileRow.control:SetWidth(160)
  local newBox = W.EditBox(profileRow, { onCommit = function(text)
    text = Util.Trim(text)
    if text ~= "" then Manager:SwitchProfile(text, true) end
  end })
  newBox:SetWidth(140)
  newBox:SetPoint("LEFT", profileRow.control, "RIGHT", 10, 0)
  W.Tip(newBox, "New profile", "Type a name and press Enter to copy the current profile.")

  local presetRow = main.row("Layout preset", function(r)
    return W.Dropdown(r, function()
      local items = {}
      for _, name in ipairs(ns.Layout:ListPresets()) do items[#items + 1] = { value = name, text = name } end
      if #items == 0 then items[1] = { value = nil, text = "(none saved yet)" } end
      return items
    end, function(v)
      if not v then return end
      local ok, err = ns.Layout:LoadPreset(v)
      if not ok then Feedback:Toast({ text = "Preset not loaded", sub = err, kind = "warning" }) end
    end)
  end)
  presetRow.control:SetWidth(160)
  local presetBox = W.EditBox(presetRow, { onCommit = function(text, box)
    if Util.Trim(text) == "" then return end
    local ok, err = ns.Layout:SavePreset(text)
    box:SetInvalid(not ok)
    if ok then
      box:SetText("")
      presetRow.control:SetValue(Util.Trim(text))
    else
      Feedback:Toast({ text = "Preset not saved", sub = err, kind = "warning" })
    end
  end })
  presetBox:SetWidth(140)
  presetBox:SetPoint("LEFT", presetRow.control, "RIGHT", 10, 0)
  W.Tip(presetBox, "Save layout preset", "Type a name and press Enter to save the current panel positions.")
  local presetDelete = W.Button(presetRow, "Delete", "ghost", function()
    local name = presetRow.control.value
    if name and ns.Layout:DeletePreset(name) then presetRow.control:SetValue(nil) end
  end)
  presetDelete:SetPoint("LEFT", presetBox, "RIGHT", 6, 0)

  local buttons = CreateFrame("Frame", nil, host)
  buttons:SetSize(600, 30)
  main.block(buttons, 44)
  local mover = W.Button(buttons, "Mover mode", "default", function()
    Manager.frame:Hide()
    ns.Layout:SetMoverMode(true)
  end)
  mover:SetPoint("LEFT")
  local test = W.Button(buttons, "Test feedback", "default", function(b)
    Feedback:Toast({ text = "This is a toast", sub = "With an Undo action", kind = "success", action = { label = "Undo", fn = function() end } })
    Feedback:Attention(Manager.frame, "manager-test")
    Feedback:Delta(b, math.random(100, 900), " XP")
  end)
  test:SetPoint("LEFT", mover, "RIGHT", 8, 0)
  local share = W.Button(buttons, "Import / export", "default", function() Manager:ShowShare("export") end)
  share:SetPoint("LEFT", test, "RIGHT", 8, 0)

  -- Advanced (collapsed by default; remembered per account) ---------------------------------------------
  local expander = W.Expander(host, "Advanced", function(open)
    Storage.db.global.appearanceAdvanced = open or nil
    page.Refresh()
  end)
  expander:SetPoint("RIGHT", host, "RIGHT", -12, 0)
  main.block(expander, 34)
  local baseHeight = main.y

  local adv = CreateFrame("Frame", nil, host)
  adv:SetPoint("TOPLEFT", 0, -baseHeight)
  adv:SetPoint("RIGHT", host, "RIGHT")
  local a = column(adv)

  local controlsRow = a.row("Controls", function(parent)
    return W.Segmented(parent, { { value = "theme", text = "Theme default" }, { value = "blizzard", text = "Blizzard" }, { value = "keystone", text = "Keystone" } },
      function(v)
        Theme:UI().controls = v ~= "theme" and v or nil
        if Theme:ControlsWanted() ~= Theme:Controls() then
          Feedback:Toast({ text = "Controls change after a reload", sub = "Checkboxes, dropdowns and sliders are built once per session",
            kind = "info", action = { label = "Reload", fn = function() ReloadUI() end } })
        end
        page.Refresh()
      end)
  end)
  local windowRow = a.row("Window frame", function(parent)
    return W.Segmented(parent, { { value = "theme", text = "Theme default" }, { value = "blizzard", text = "Blizzard window" }, { value = "plain", text = "Plain" } },
      function(v) Theme:SetUI("window", v ~= "theme" and v or nil) page.Refresh() end)
  end)
  W.Tip(windowRow.control, "Window frame", "Blizzard window: the game's own frame with title bar and close button, as the options and profession windows have. Plain: the theme's own border.")
  local artRow = a.row("Panel art", function(parent)
    return W.Button(parent, "Choose...", "default", function() ns.ArtBrowser:Show() end)
  end)
  local artName = W.Text(artRow, "body", "text2")
  artName:SetPoint("LEFT", artRow.control, "RIGHT", 10, 0)
  local alphaRow = a.row("Panel opacity", function(r)
    local s = W.Slider(r, 0.6, 1, 0.01, function(v) Theme:SetUI("alpha", v) end)
    s:SetWidth(200)
    return s
  end)
  -- Texture and font overrides: "" = the theme's own choice.
  local mediaRows = {}
  for _, def in ipairs({
    { key = "panelBackground", label = "Panel background", mediatype = "background" },
    { key = "panelBorder", label = "Panel border", mediatype = "border" },
    { key = "statusbar", label = "Bar texture", mediatype = "statusbar" },
    { key = "font", label = "Font", mediatype = "font" },
  }) do
    local r = a.row(def.label, function(parent)
      return W.Dropdown(parent, function()
        local items = { { value = "", text = "Theme default" } }
        for _, name in ipairs(ns.Media:List(def.mediatype)) do items[#items + 1] = { value = name, text = name } end
        return items
      end, function(v) Theme:SetUI(def.key, v ~= "" and v or nil) page.Refresh() end)
    end)
    r.control:SetWidth(240)
    mediaRows[def.key] = r
  end
  -- Text over the game: outline, shadow or both, for every element (unit frames can override it).
  local textStyleRow = a.row("Text style", function(parent)
    return W.Dropdown(parent, function()
      local items = { { value = "", text = "Theme default" } }
      for _, it in ipairs(Theme.TEXT_STYLE_LIST) do items[#items + 1] = it end
      return items
    end, function(v) Theme:SetUI("textStyle", v ~= "" and v or nil) page.Refresh() end)
  end)
  textStyleRow.control:SetWidth(240)
  local resetAdvanced = W.Button(adv, "Reset advanced to theme", "ghost", function()
    local saved = {}
    for _, key in ipairs({ "controls", "window", "panelArt", "panelBackground", "panelBorder", "statusbar", "font", "alpha", "textStyle" }) do
      saved[key] = ui()[key]
      ui()[key] = nil
    end
    ui().alpha = ADVANCED_DEFAULT_ALPHA
    Theme:Changed()
    page.Refresh()
    Feedback:Toast({ text = "Advanced settings reset to the theme", kind = "success", action = { label = "Undo", fn = function()
      for key, v in pairs(saved) do ui()[key] = v end
      Theme:Changed()
      page.Refresh()
    end } })
  end)
  a.block(resetAdvanced, 34)
  adv:SetHeight(a.y)
  local advHeight = a.y

  function page.Refresh()
    local open = Storage.db.global.appearanceAdvanced == true
    expander:SetExpanded(open)
    adv:SetShown(open)
    local changed = Manager.AdvancedChanges(ui())
    expander:SetHint(changed > 0 and (changed .. " changed") or "")
    scroll:SetContentHeight(baseHeight + (open and advHeight or 0) + 10)

    gallery:Refresh()
    accentRow.control:SetSelected(ui().accentMode)
    swatch:Refresh()
    densityRow.control:SetSelected(ui().density)
    scaleRow.control:SetValueSilent(ui().fontScale or 1)
    intensityRow.control:SetSelected(ui().intensity)
    for key, r in pairs(toggles) do r.control:SetChecked(ui()[key]) end
    profileRow.control:SetValue(Storage.profileName)
    local current = presetRow.control.value
    presetRow.control:SetValue(current and Storage.profile.layoutPresets[current] and current or nil)

    controlsRow.control:SetSelected(ui().controls or "theme")
    windowRow.control:SetSelected(ui().window or "theme")
    local art = ui().panelArt
    if art == false then artName:SetText("none")
    elseif type(art) == "table" then artName:SetText(ns.ArtBrowser.LabelFor(art) .. (ns.Media:ArtAvailable(art) and "" or "  (not on this client: theme default used)"))
    else
      local themeArt = Theme:PanelArt()
      artName:SetText("theme default" .. (themeArt and (": " .. ns.ArtBrowser.LabelFor(themeArt)) or " (none)"))
    end
    alphaRow.control:SetValueSilent(ui().alpha or ADVANCED_DEFAULT_ALPHA)
    for key, r in pairs(mediaRows) do r.control:SetValue(ui()[key] or "") end
    textStyleRow.control:SetValue(ui().textStyle or "")
  end
  return page
end

function Manager:SwitchProfile(name, copy)
  if Storage:SetProfile(name, copy) then
    StaticPopupDialogs.KEYSTONE_RELOAD = StaticPopupDialogs.KEYSTONE_RELOAD or {
      text = "Keystone: switch profile now? The UI will reload.",
      button1 = ACCEPT, button2 = CANCEL, timeout = 0, whileDead = true, hideOnEscape = true,
      OnAccept = function() ReloadUI() end,
    }
    StaticPopup_Show("KEYSTONE_RELOAD")
  end
end

-- Diagnostics page --------------------------------------------------------------------------------------------------
function Manager:CreateDiagnosticsPage()
  local page = CreateFrame("Frame", nil, self.content)
  page:SetAllPoints()
  local bar = CreateFrame("Frame", nil, page)
  bar:SetPoint("TOPLEFT")
  bar:SetPoint("TOPRIGHT")
  bar:SetHeight(Theme:M("row"))
  local copy = W.Button(bar, "Copy report", "primary", function() Manager:ShowCopyBox(Telemetry:Report(Manager:ReportExtra())) end)
  copy:SetPoint("LEFT")
  local selftest = W.Button(bar, "Run self-test", "default", function() ns.Slash:Run("selftest") end)
  selftest:SetPoint("LEFT", copy, "RIGHT", 6, 0)
  local clear = W.Button(bar, "Clear", "ghost", function()
    Telemetry:Clear()
    Manager:Refresh()
    Feedback:Toast({ text = "Diagnostics cleared", kind = "info", priority = "low" })
  end)
  clear:SetPoint("LEFT", selftest, "RIGHT", 6, 0)
  local safe = W.Toggle(bar, function(v) Storage.db.safeModeNext = v or nil end)
  safe:SetPoint("RIGHT", -150, 0)
  local safeLabel = W.Text(bar, "small", "text2")
  safeLabel:SetPoint("LEFT", safe, "RIGHT", 6, 0)
  safeLabel:SetText("Safe mode next login")

  local scroll = W.Scroll(page)
  scroll:SetPoint("TOPLEFT", 0, -(Theme:M("row") + 10))
  scroll:SetPoint("BOTTOMRIGHT")
  local text = W.Text(scroll.content, "small", "text2")
  text:SetPoint("TOPLEFT", 0, 0)
  text:SetPoint("RIGHT", scroll.content, "RIGHT", -10, 0)
  text:SetJustifyH("LEFT")
  text:SetJustifyV("TOP")
  text:SetWordWrap(true)
  function page.Refresh()
    safe:SetChecked(Storage.db.safeModeNext)
    text:SetText(Telemetry:Report(Manager:ReportExtra()))
    scroll:SetContentHeight(text:GetStringHeight() + 20)
  end
  return page
end

function Manager:ReportExtra()
  local lines = { "keystone: " .. ns.VERSION .. " (API " .. ns.API_VERSION .. "), flavor " .. ns.Compat.flavor .. (L().safeMode and ", SAFE MODE" or "") }
  -- What the client has of the game's own frame art (decides how themes draw), checked live.
  local function yes(v) return v and "yes" or "no" end
  local util = NineSliceUtil
  local layouts = {}
  for _, name in ipairs({ "Dialog", "TooltipDefaultLayout", "ButtonFrameTemplateNoPortrait" }) do
    layouts[#layouts + 1] = name .. " " .. yes(util and util.GetLayout and util.GetLayout(name))
  end
  local atlases = {}
  for key, name in pairs(W.BAR_ART) do
    atlases[#atlases + 1] = key .. " " .. yes(C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name))
  end
  table.sort(atlases)
  lines[#lines + 1] = ("theme: %s, controls %s, window %s"):format(Theme:Name(), Theme:Controls(), Theme:WindowLayout("panel") or "plain")
  lines[#lines + 1] = "layouts: " .. table.concat(layouts, ", ")
  lines[#lines + 1] = "bar art: " .. table.concat(atlases, ", ")
  local plan = L().plan
  if plan then
    lines[#lines + 1] = "plan:"
    for _, id in ipairs(Util.SortedKeys(plan.nodes)) do
      local st = plan.nodes[id]
      lines[#lines + 1] = ("  %-28s %-10s %s"):format(id, st.state, st.reason or "")
    end
  end
  return lines
end

function Manager:ShowCopyBox(text)
  if not self.copyBox then
    local p = W.Panel(UIParent, { name = "KeystoneCopyBox", title = "Copy (Ctrl+C)", width = 640, height = 420, strata = "DIALOG", closable = true, movable = true })
    p:SetPoint("CENTER")
    tinsert(UISpecialFrames, "KeystoneCopyBox")
    local sf = CreateFrame("ScrollFrame", nil, p.body, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT")
    sf:SetPoint("BOTTOMRIGHT", -24, 0)
    local eb = CreateFrame("EditBox", nil, sf)
    eb:SetMultiLine(true)
    eb:SetAutoFocus(false)
    eb:SetWidth(580)
    W.ApplyFont(eb, "small")
    eb:SetTextColor(Theme:C("text"))
    eb:SetScript("OnEscapePressed", function() p:Hide() end)
    sf:SetScrollChild(eb)
    p.edit = eb
    self.copyBox = p
  end
  self.copyBox:Show()
  self.copyBox.edit:SetText(text)
  self.copyBox.edit:HighlightText()
  self.copyBox.edit:SetFocus()
end

-- Import / export window ----------------------------------------------------------------------------------------------
local PREVIEW_LINES = 80

function Manager:CreateShare()
  local Share = ns.Share
  local p = W.Panel(UIParent, { name = "KeystoneShare", title = "Import / export", width = 720, height = 500, strata = "DIALOG", closable = true, movable = true })
  p:SetPoint("CENTER")
  p:Hide()
  tinsert(UISpecialFrames, "KeystoneShare")
  local body = p.body
  p.selected = {}

  local mode = W.Segmented(body, { { value = "export", text = "Export" }, { value = "import", text = "Import" } },
    function(v) p:SetMode(v) end)
  mode:SetPoint("TOPLEFT")

  -- Part toggles (left column)
  local partsLabel = W.SectionLabel(body, "Parts")
  partsLabel:SetPoint("TOPLEFT", 0, -(Theme:M("row") + 16))
  p.toggles = {}
  local prev = partsLabel
  for _, part in ipairs(Share.PARTS) do
    local row = CreateFrame("Frame", nil, body)
    row:SetSize(220, 24)
    row:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, prev == partsLabel and -8 or -4)
    local t = W.Toggle(row, function(v)
      p.selected[part.id] = v or nil
      p:Update()
    end)
    t:SetPoint("LEFT")
    local label = W.Text(row, "body", "text2")
    label:SetPoint("LEFT", t, "RIGHT", 8, 0)
    label:SetPoint("RIGHT", row, "RIGHT")
    label:SetJustifyH("LEFT")
    label:SetText(part.label)
    row.toggle, row.label = t, label
    p.toggles[part.id] = row
    prev = row
  end

  -- String box (right, top)
  local boxHolder = CreateFrame("Frame", nil, body, "BackdropTemplate")
  W.Backdrop(boxHolder, "surface3", "borderStrong")
  boxHolder:SetPoint("TOPLEFT", 240, -(Theme:M("row") + 16))
  boxHolder:SetPoint("RIGHT", body, "RIGHT")
  boxHolder:SetHeight(130)
  local sf = CreateFrame("ScrollFrame", nil, boxHolder, "UIPanelScrollFrameTemplate")
  sf:SetPoint("TOPLEFT", 6, -6)
  sf:SetPoint("BOTTOMRIGHT", -26, 6)
  local eb = CreateFrame("EditBox", nil, sf)
  eb:SetMultiLine(true)
  eb:SetAutoFocus(false)
  eb:SetMaxLetters(Share.LIMITS.input)
  eb:SetWidth(420)
  W.ApplyFont(eb, "small")
  eb:SetTextColor(Theme:C("text"))
  eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  eb:SetScript("OnTextChanged", function(_, user)
    if not user or p.mode ~= "import" then return end
    -- Paste arrives in one change; debounce anyway so typing doesn't decode on every key.
    p.parseToken = (p.parseToken or 0) + 1
    local token = p.parseToken
    C_Timer.After(0.2, function() if token == p.parseToken then p:Parse() end end)
  end)
  sf:SetScrollChild(eb)
  p.edit = eb

  local status = W.Text(body, "small", "text2")
  status:SetPoint("TOPLEFT", boxHolder, "BOTTOMLEFT", 0, -8)
  status:SetPoint("RIGHT", body, "RIGHT")
  status:SetJustifyH("LEFT")
  p.status = status

  -- Preview (right, bottom)
  local preview = W.Scroll(body)
  preview:SetPoint("TOPLEFT", status, "BOTTOMLEFT", 0, -8)
  preview:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, Theme:M("row") + 10)
  local previewText = W.Text(preview.content, "small", "text2")
  previewText:SetPoint("TOPLEFT")
  previewText:SetPoint("RIGHT", preview.content, "RIGHT", -8, 0)
  previewText:SetJustifyH("LEFT")
  previewText:SetJustifyV("TOP")
  previewText:SetWordWrap(true)

  local action = W.Button(body, "Create string", "primary", function() p:Run() end)
  action.minWidth = 130
  action:SetPoint("BOTTOMRIGHT")
  local close = W.Button(body, "Close", "ghost", function() p:Hide() end)
  close:SetPoint("RIGHT", action, "LEFT", -6, 0)
  p.action = action

  local function setStatus(text, token)
    status:SetText(text or "")
    W.SetTextColor(status, token or "text2")
  end

  local function setPreview(lines)
    previewText:SetText(table.concat(lines, "\n"))
    preview:SetContentHeight(previewText:GetStringHeight() + 12)
    preview:SetVerticalScroll(0)
  end

  function p:SetMode(m)
    self.mode = m
    mode:SetSelected(m)
    self.result = nil
    wipe(self.selected)
    eb:SetText("")
    if m == "export" then
      action:SetLabel("Create string")
      for _, part in ipairs(Share.PARTS) do self.selected[part.id] = true end
      setStatus("Pick parts, then Create string and copy it with Ctrl+C.")
    else
      action:SetLabel("Import selected")
      setStatus("Paste a Keystone string (Ctrl+V). Nothing is changed until you press Import selected.")
      eb:SetFocus()
    end
    self:Update()
  end

  function p:Parse()
    local text = eb:GetText()
    if Util.Trim(text) == "" then
      self.result = nil
      setStatus("Paste a Keystone string (Ctrl+V).")
      self:Update()
      return
    end
    local result, err = Share:ReadString(text)
    self.result = result
    wipe(self.selected)
    if not result then
      setStatus("Can't read this: " .. tostring(err), "danger")
    else
      for _, id in ipairs(result.present) do self.selected[id] = true end
      local from = result.meta.keystone and (" from Keystone " .. result.meta.keystone) or ""
      local when = result.meta.created and (", made " .. date("%Y-%m-%d", result.meta.created)) or ""
      setStatus("Read " .. #result.present .. " part" .. (#result.present == 1 and "" or "s") .. from .. when .. ". Pick what to import.", "success")
    end
    self:Update()
  end

  function p:Update()
    local present = {}
    if self.mode == "import" and self.result then
      for _, id in ipairs(self.result.present) do present[id] = true end
    end
    local any = false
    for id, row in pairs(self.toggles) do
      local available = self.mode == "export" or present[id] or false
      row.toggle:SetEnabled(available)
      row.toggle:SetChecked(available and self.selected[id])
      W.SetTextColor(row.label, available and "text2" or "textMuted")
      if available and self.selected[id] then any = true end
    end
    local lines = {}
    if self.mode == "export" then
      action:SetEnabled(any)
      lines[1] = "Exports contain settings and positions only - never character names or chat."
    else
      action:SetEnabled(self.result ~= nil and any)
      if self.result then
        local changes = Share.Diff(Storage.profile, self.result.parts, self.selected, Storage.PROFILE_DEFAULTS)
        lines[#lines + 1] = (#changes == 0 and "No changes for the selected parts." or (#changes .. " value" .. (#changes == 1 and "" or "s") .. " will change:"))
        for i, c in ipairs(changes) do
          if i > PREVIEW_LINES then
            lines[#lines + 1] = ("... and %d more"):format(#changes - PREVIEW_LINES)
            break
          end
          lines[#lines + 1] = (("  %s:  %s  ->  %s"):format(c.path, Share.FormatValue(c.old), Share.FormatValue(c.new)):gsub("|", "||"))
        end
        if #self.result.warnings > 0 then
          lines[#lines + 1] = ""
          lines[#lines + 1] = ("|cff%sSkipped (%d):|r"):format(Theme:Hex("warning"), #self.result.warnings)
          for i, w in ipairs(self.result.warnings) do
            if i > PREVIEW_LINES then break end
            lines[#lines + 1] = "  " .. (w:gsub("|", "||"))
          end
        end
      end
    end
    setPreview(lines)
  end

  function p:Run()
    if self.mode == "export" then
      local str, err = ns.Share:Export(self.selected)
      if not str then setStatus("Export failed: " .. tostring(err), "danger") return end
      eb:SetText(str)
      eb:HighlightText()
      eb:SetFocus()
      setStatus(("%d characters - press Ctrl+C to copy."):format(#str), "success")
    else
      if not self.result then return end
      local n, err = ns.Share:Import(self.result, self.selected)
      if not n then setStatus("Not imported: " .. tostring(err), "danger") return end
      self:Hide()
    end
  end

  self.share = p
  return p
end

function Manager:ShowShare(mode)
  local p = self.share or self:CreateShare()
  p:Show()
  p:Raise()
  p:SetMode(mode or "export")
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

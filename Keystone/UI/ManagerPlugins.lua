-- Keystone window: the Plugins page (list and detail pane) and the Third-party page, with their shared row pool.
local _, ns = ...
local Manager = ns.Manager
local Util, Theme, W, Storage, Registry, Feedback =
  ns.Util, ns.Theme, ns.Widgets, ns.Storage, ns.Registry, ns.Feedback
local L = Manager.L

local function stateOf(id)
  local plan = L().plan
  local st = plan and plan.nodes[id]
  return st and st.state or "inactive", st and st.reason, st and st.fix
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
  -- What the player must act on (blocked, failed, a conflict, the fix): always in view, under the state.
  page.dProblem = W.Text(d, "small", "danger")
  page.dProblem:SetPoint("TOPLEFT", page.dState, "BOTTOMLEFT", 0, -8)
  page.dProblem:SetPoint("RIGHT", d, "RIGHT", -10, 0)
  page.dProblem:SetJustifyH("LEFT")
  page.dProblem:SetWordWrap(true)
  -- The resolver's explanation (capabilities provided and required, which one is selected) is for developers:
  -- on a plugin it sits in a collapsed Details section below the settings; a capability shows its description here.
  page.dExplain = W.Text(d, "number", "text2")
  page.dExplain:SetPoint("RIGHT", d, "RIGHT", -10, 0)
  page.dExplain:SetJustifyH("LEFT")
  page.dExplain:SetJustifyV("TOP")
  page.dExplain:SetWordWrap(true)
  W.SetRole(page.dExplain, "small")
  page.details = W.Expander(d, "Details", function(open)
    if page.detailsId then ns.OptionsGen:RememberDetails(page.detailsId, open) end
    Manager:RefreshDetail(page)
  end)
  page.details:SetPoint("RIGHT", d, "RIGHT", -12, 0)
  page.actions = {}
  -- Enable or disable, Retry or "Use for", and Reset all settings.
  for i = 1, 4 do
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
    h:SetHeight(Theme:M("row"))
    h:ClearAllPoints()
    h:SetPoint("TOPLEFT", 0, -y)
    h:SetPoint("RIGHT", content, "RIGHT")
    h:Show()
    y = y + Theme:M("row")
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
      r.toggle:SetValue(userOn)
      r.toggle:SetOnChange(function(_, t)
        Manager:TogglePlugin(n, t:GetValue())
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

-- An adapter's own rows: the switch for its Keystone theme (skin) and its features, drawn by the option page over
-- the adapter's state (page id "keystone.adapter"), so they read and reset like every other setting. Made once per
-- adapter and kept; again when its features change.
local ADAPTER_PAGE = "keystone.adapter"
local function adapterOptions(n, def, features, keys)
  local target = def.target or n.title or n.id
  local opts = {}
  if def.skin then
    opts[#opts + 1] = { key = "skin", type = "toggle", label = "Keystone theme", default = true,
      hint = "Keystone's theme on " .. target .. "'s windows" }
  end
  if #keys > 0 then
    local children = {}
    for _, key in ipairs(keys) do
      local f = features[key]
      children[#children + 1] = { key = "f:" .. key, type = "toggle", label = f.label or key,
        hint = type(f.hint) == "string" and f.hint or nil }
    end
    opts[#opts + 1] = { type = "group", label = "Features of " .. target, children = children }
  end
  return opts
end

local function adapterStore(n, def, features)
  local id = n.id
  local function feature(key) return features[key:sub(3)] end
  return {
    Get = function(key)
      if key == "skin" then return Storage.profile.skins[id] ~= false end
      local f = feature(key)
      if not f or type(f.get) ~= "function" then return nil end
      local ok, value = pcall(f.get)
      return ok and value and true or false
    end,
    Set = function(key, value)
      if key == "skin" then
        if value == false then Storage.profile.skins[id] = false else Storage.profile.skins[id] = nil end
        L():DisableNode(id, "skin toggled")
        L():Rebuild()
        return true
      end
      if not L():SetFeature(id, key:sub(3), value and true or false) then return false, "not applied" end
      return true
    end,
    -- A feature is the addon's own setting: no Reset, the note says where it lives.
    IsInherited = function(key)
      if key == "skin" then return Storage.profile.skins[id] == nil end
      return true
    end,
    InheritLabel = function(opt)
      if opt.key == "skin" then return "default" end
      return "a setting of " .. (def.target or n.title or id)
    end,
    IsDisabled = function(opt)
      if opt.key ~= "skin" and stateOf(id) ~= "active" then return true, "turn the adapter on first" end
      return false
    end,
    Note = function(opt)
      if opt.key ~= "skin" then return nil end
      local _, userOwned = ns.Skins:Summary(id)
      if userOwned > 0 then
        return userOwned .. " setting" .. (userOwned == 1 and "" or "s") .. " you changed there " .. (userOwned == 1 and "is" or "are") .. " left alone"
      end
      return nil
    end,
  }
end

function Manager:RefreshDetail(page)
  local d = page.detail.content
  for _, b in ipairs(page.actions) do b:Hide() end
  for _, r in ipairs(page.extraRows) do r:Hide() end
  page.optionsHolder:Hide()
  page.optionsPage = nil
  for _, ap in pairs(page.adapterPages or {}) do ap:Hide() end
  page.sectionLabel:Hide()
  page.dProblem:Hide()
  page.details:Hide()
  page.detailsId = nil
  local sel = self.selected
  if not sel then
    page.dTitle:SetText("") page.dState:SetText("") page.dExplain:SetText("")
    page.dExplain:Hide()
    return
  end

  local function placeActions(list, anchor)
    local x = 0
    for i, a in ipairs(list) do
      local b = page.actions[i]
      b.kind = a.kind or (i == 1 and "primary" or "default")
      b:SetLabel(a.label)
      b:SetScript("OnClick", a.fn)
      b:SetEnabled(a.enabled ~= false)
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", x, -12)
      b:Refresh()
      b:Show()
      x = x + b:GetWidth() + 6
    end
  end
  -- The Details section of a plugin or adapter: closed, only its header; open, the resolver's explanation.
  local function placeDetails(id, anchor, offset)
    page.detailsId = id
    local open = ns.OptionsGen:DetailsOpen(id)
    page.details:ClearAllPoints()
    page.details:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -(offset or 16))
    page.details:SetPoint("RIGHT", d, "RIGHT", -12, 0)
    page.details:SetExpanded(open)
    page.details:Show()
    page.dExplain:ClearAllPoints()
    page.dExplain:SetPoint("TOPLEFT", page.details, "BOTTOMLEFT", 0, -6)
    page.dExplain:SetPoint("RIGHT", d, "RIGHT", -10, 0)
    page.dExplain:SetShown(open)
    return open and (page.details:GetHeight() + 6 + page.dExplain:GetStringHeight()) or page.details:GetHeight()
  end
  local extraIndex = 0
  local function extraRow(anchor, offset)
    extraIndex = extraIndex + 1
    local r = page.extraRows[extraIndex]
    if not r then
      r = CreateFrame("Frame", nil, d)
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
    -- Sized on every use, so a density change since the row was made reaches it.
    r:SetHeight(Theme:M("row") + 4)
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

  -- The detail's height, measured from the top of the pane to the bottom of its last part (once the frames have
  -- their places; on the next frame too, as the first layout may not have them yet).
  local function fitTo(last, estimate)
    local function measure()
      local top, bottom = d:GetTop(), last and last:IsShown() and last:GetBottom()
      if top and bottom and top > bottom then return math.ceil(top - bottom) + 16 end
      return nil
    end
    page.detail:SetContentHeight(measure() or estimate)
    ns.OptionsGen.NextFrame(function()
      local h = measure()
      if h and page.detailsLast == last then page.detail:SetContentHeight(h) end
    end)
  end
  page.detailsLast = nil

  local lastAnchor
  if sel:sub(1, 4) == "cap:" then
    local cap = sel:sub(5)
    local contract = Registry.contracts[cap] or {}
    page.dTitle:SetText(cap)
    page.dState:SetText((contract.exclusive and "Exclusive capability: one provider runs" or "Shared capability: all providers run"))
    page.dExplain:SetText(contract.description or "")
    page.dExplain:ClearAllPoints()
    page.dExplain:SetPoint("TOPLEFT", page.dState, "BOTTOMLEFT", 0, -10)
    page.dExplain:SetPoint("RIGHT", d, "RIGHT", -10, 0)
    page.dExplain:Show()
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
      placeActions({ { label = "Clear pin", kind = "ghost", fn = function() L():Pin(cap, nil) end } }, page.dExplain)
    end
    page.detailsLast = lastAnchor
    fitTo(lastAnchor, 400)
    return
  end

  local n = L().nodeById[sel]
  if not n then self.selected = nil return end
  local state, reason, fix = stateOf(n.id)
  page.dTitle:SetText(n.title or n.id)
  page.dState:SetText((W.STATE_LABELS[state] or state) .. "  ·  " .. n.id .. "  ·  v" .. tostring(n.version))
  W.SetTextColor(page.dState, W.STATE_TOKENS[state] or "text2")
  page.dExplain:SetText(table.concat(L():Explain(n.id), "\n"))
  local problem = Manager.DetailProblem(state, reason, fix)
  local top = page.dState
  if problem then
    page.dProblem:SetText(problem)
    W.SetTextColor(page.dProblem, W.STATE_TOKENS[state] == "danger" and "danger" or "warning")
    page.dProblem:Show()
    top = page.dProblem
  end
  local plugin = n.kind ~= "adapter" and Registry.plugins[n.id] or nil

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
  if plugin and plugin.options then
    acts[#acts + 1] = { label = "Reset all settings", kind = "default",
      enabled = #ns.Settings:StoredList(n.id) > 0, fn = function() Manager:ConfirmResetAll(n, page) end }
  end
  placeActions(acts, top)
  lastAnchor = page.actions[1]
  local problemH = problem and (page.dProblem:GetStringHeight() + 8) or 0

  if n.kind == "adapter" then
    local def = Registry.adapters[n.id] or {}
    local features = L():GetFeatures(n.id)
    local keys = {}
    for _, key in ipairs(Util.SortedKeys(features)) do
      if type(features[key]) == "table" then keys[#keys + 1] = key end
    end
    if def.skin or #keys > 0 then
      page.adapterPages = page.adapterPages or {}
      local sig = n.id .. "|" .. table.concat(keys, ",")
      local ap = page.adapterPages[n.id]
      if not ap or ap.sig ~= sig then
        if ap then ap:Release() end
        ap = ns.OptionsGen:List(d, ADAPTER_PAGE, adapterOptions(n, def, features, keys), adapterStore(n, def, features))
        ap.sig = sig
        page.adapterPages[n.id] = ap
        ap:HookScript("OnSizeChanged", function(o)
          if page.detailsId == n.id and o:IsShown() then Manager:RefreshDetail(page) end
        end)
      end
      ap:ClearAllPoints()
      ap:SetPoint("TOPLEFT", lastAnchor, "BOTTOMLEFT", 0, -16)
      ap:SetPoint("RIGHT", d, "RIGHT", -12, 0)
      ap:Show()
      ap:Refresh()
      lastAnchor = ap
    end
    placeDetails(n.id, lastAnchor)
    page.detailsLast = page.dExplain:IsShown() and page.dExplain or page.details
    fitTo(page.detailsLast, 200 + problemH + (lastAnchor ~= page.actions[1] and lastAnchor:GetHeight() or 0) + 60)
    return
  end

  if plugin and plugin.options then
    page.sectionLabel:SetText("SETTINGS")
    page.sectionLabel:ClearAllPoints()
    page.sectionLabel:SetPoint("TOPLEFT", lastAnchor, "BOTTOMLEFT", 0, -18)
    page.sectionLabel:Show()
    page.optionsHolder:ClearAllPoints()
    page.optionsHolder:SetPoint("TOPLEFT", page.sectionLabel, "BOTTOMLEFT", 0, -10)
    page.optionsHolder:SetPoint("RIGHT", d, "RIGHT", -12, 0)
    local opts = ns.OptionsGen:Page(page.optionsHolder, n.id)
    -- Details goes under the settings and moves with the holder as the options page grows or shrinks.
    local detailsH = placeDetails(n.id, page.optionsHolder)
    -- The options page changes height by itself (a section opening or closing, notes wrapping at a new width,
    -- a dependent option's reason): the holder and the scroll area follow it while it is the one shown.
    page.optionsPage = opts
    page.fitOptions = function()
      page.optionsHolder:SetHeight(opts:GetHeight())
      page.detailsLast = page.dExplain:IsShown() and page.dExplain or page.details
      fitTo(page.detailsLast, 180 + problemH + opts:GetHeight() + detailsH)
    end
    if not opts.managerFollows then
      opts.managerFollows = true
      opts:HookScript("OnSizeChanged", function(o)
        if page.optionsPage == o then page.fitOptions() end
      end)
    end
    page.fitOptions()
    page.optionsHolder:Show()
  else
    if not plugin and n.kind == "plugin" then
      local r = extraRow(lastAnchor, 16)
      r.label:SetText("Settings appear once the plugin has loaded.")
      W.SetTextColor(r.label, "textMuted")
      lastAnchor = r
    end
    local detailsH = placeDetails(n.id, lastAnchor)
    page.detailsLast = page.dExplain:IsShown() and page.dExplain or page.details
    fitTo(page.detailsLast, 200 + problemH + detailsH)
  end
end

-- Reset all settings of one plugin, after the player confirms. Clears what Settings:StoredList finds (this
-- profile's values and this character's own; values kept for all profiles stay), each through Settings:Set as
-- a single reset does, so the plugin hears every change. The cleared values live on in the toast's Undo.
function Manager:ConfirmResetAll(n, page)
  local name = n.title or n.id
  self:Confirm(("Reset all settings of %s?\n\nIts settings on profile %s and this character's own go back to their defaults. Settings marked ALL PROFILES are kept. This can't be undone except with Undo on the notice that follows."):format(name, Storage.profileName),
    "Reset", function()
      -- Hidden while the keys are cleared one by one: the options page refreshes itself per change only while it
      -- is visible, so it is refreshed once, below, instead of once per key.
      page.optionsHolder:Hide()
      local cleared = ns.Settings:ResetAll(n.id)
      Manager:Refresh()
      Feedback:Toast({
        text = "Settings of " .. name .. " reset",
        sub = #cleared .. " setting" .. (#cleared == 1 and "" or "s") .. " back to default",
        kind = "info",
        action = { label = "Undo", fn = function()
          ns.Settings:Restore(n.id, cleared)
          Manager:Refresh()
        end },
      })
    end)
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
    r.toggle:SetValue(desired)
    r.toggle:SetOnChange(function(_, t)
      L():SetThirdParty(a.name, t:GetValue())
    end)
    r:SetSelected(false)
    r:SetScript("OnClick", nil)
  end
  for i = #addons + 1, #page.rows do page.rows[i]:Hide() end
  page.list:SetContentHeight(#addons * 42 + 8)
end

-- Keystone unit frames: a frame's settings, opened by clicking the frame in the mover (/ks move), docked to the
-- side of the screen away from the frame so it stays in view while it changes (UNITFRAMES §7, the approved
-- mockup docs/mockup/unitframes.html).
--
-- "All frames" changes the setting every frame follows (sizes: every frame of the same kind); "This frame" makes
-- the frame's own choice (the party's for party members). Tabs: Look (with a gallery: hover previews a look on
-- the frames, click picks it), Colors, Layout, Size, Icons, Cast bar, Auras (player, target and focus: buffs and
-- debuffs under headers of their own, the rarer settings under a collapsed Advanced), Text. Every change can be
-- undone here; "Reset this frame" drops the frame's own choices.
local _, U = ...
local Model, P = U.Model, U.Plugin
local K = LibStub("Keystone-1.0")

local PANEL_W = 470
local ID = "unit.frames"

local SCOPE_TITLE = { player = "Player", target = "Target", focus = "Focus", targettarget = "Target of target",
  focustarget = "Focus target", pet = "Pet", party = "Party" }
local KIND_WORDS = { big = "player, target and focus", party = "party", small = "small (targets of targets, pets)" }
-- The kind in the panel's title under "All frames": whose sizes it changes.
local KIND_TITLE = { big = "player, target, focus", party = "party", small = "small frame" }

local function defOf(scope) return Model.BY_ID[scope] or Model.PARTY_BY_ID.party1 end

-- The settings each tab lists for a frame (as setting names for all frames; mapped to the scope's keys below), from
-- the options' tab and frames fields.
function P:SettingsTabs(scope)
  return Model.FrameTabs({ self.options, Model.SIZE_OPTS }, defOf(scope), scope)
end

local OWN = U.Shared.OWN -- the own keys as a set (Style.lua)

-- The setting a row changes: for all frames, or the frame's own (the party's sizes are its kind's).
function P:ScopedKey(scope, mode, key)
  local def = defOf(scope)
  if Model.SIZE_KEY[key] then
    if mode == "own" and not def.party then return Model.OwnKey(scope, key) end
    return Model.KindKey(Model.KindOf(def), key)
  end
  if mode == "own" and OWN[key] then return Model.OwnKey(scope, key) end
  return key
end

-- The panel ------------------------------------------------------------------------------------------------------
function P:FrameSettingsPanel()
  if self.fs then return self.fs end
  local ctx = self.ctx
  local W = ctx:UI()
  local f = W.Panel(UIParent, { name = "KeystoneUnitFrameSettings", title = "Frame settings", width = PANEL_W, height = 600,
    strata = "DIALOG", closable = true, movable = true })
  f:Hide()
  tinsert(UISpecialFrames, "KeystoneUnitFrameSettings")
  local body = f.body
  local fs = { frame = f, lists = {}, undo = {}, mode = "all", tab = "look" }
  self.fs = fs

  fs.scopeSeg = W.Segmented(body, { { value = "all", text = "All frames" }, { value = "own", text = "This frame" } },
    function(v) fs.mode = v P:ShowFrameSettings() end)
  fs.scopeSeg:SetPoint("TOPLEFT")
  fs.note = W.Text(body, "small", "textMuted")
  fs.note:SetPoint("TOPLEFT", fs.scopeSeg, "BOTTOMLEFT", 0, -5)
  fs.note:SetPoint("RIGHT", body, "RIGHT")
  fs.note:SetJustifyH("LEFT")
  fs.note:SetWordWrap(true)

  fs.tabsHolder = CreateFrame("Frame", nil, body)
  fs.tabsHolder:SetPoint("TOPLEFT", fs.note, "BOTTOMLEFT", 0, -8)
  fs.tabsHolder:SetPoint("RIGHT", body, "RIGHT")
  fs.tabsHolder:SetHeight(ctx:Theme():M("row"))

  -- Look gallery: one button per look; hover previews it on the frames, click picks it.
  fs.gallery = CreateFrame("Frame", nil, body)
  fs.gallery:SetPoint("TOPLEFT", fs.tabsHolder, "BOTTOMLEFT", 0, -10)
  fs.gallery:SetPoint("RIGHT", body, "RIGHT")
  fs.gallery:SetHeight(28)
  fs.cards = {}
  local x = 0
  for _, l in ipairs(Model.LOOKS) do
    local c = W.Button(fs.gallery, l.text, "ghost", function() P:PickLook(l.value) end)
    c:SetPoint("LEFT", fs.gallery, "LEFT", x, 0)
    x = x + c:GetWidth() + 4
    c:HookScript("OnEnter", function() P:PreviewLook(l.value) end)
    c:HookScript("OnLeave", function() P:PreviewLook(nil) end)
    c.value = l.value
    fs.cards[#fs.cards + 1] = c
  end

  fs.scroll = W.Scroll(body)
  fs.scroll:SetPoint("TOPLEFT", fs.gallery, "BOTTOMLEFT", 0, -6)
  fs.scroll:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 34)

  fs.undoBtn = W.Button(body, "Undo", "default", function() P:UndoFrameSetting() end)
  fs.undoBtn:SetPoint("BOTTOMLEFT")
  fs.resetBtn = W.Button(body, "Reset this frame", "default", function()
    local n = P:ResetOwn(fs.scope)
    ctx:Feedback("toast", { text = (SCOPE_TITLE[fs.scope] or fs.scope) .. ": back to all frames",
      sub = n > 0 and ("%d own setting%s removed"):format(n, n == 1 and "" or "s") or "it had no own settings",
      kind = "info", priority = "low" })
    P:ShowFrameSettings()
  end)
  fs.resetBtn:SetPoint("LEFT", fs.undoBtn, "RIGHT", 6, 0)
  fs.doneBtn = W.Button(body, "Done", "primary", function() f:Hide() end)
  fs.doneBtn:SetPoint("BOTTOMRIGHT")

  f:HookScript("OnHide", function() P:PreviewLook(nil) end)
  self:ListenFrameSettings()
  return fs
end

-- The panel's listeners. The host drops them when the plugin is disabled and the panel is kept, so OnEnable
-- registers them again for a panel made before.
function P:ListenFrameSettings()
  local ctx, fs = self.ctx, self.fs
  local f = fs.frame
  ctx:Listen("KS_MOVER_MODE", function(_, on) if not on then f:Hide() end end)
  -- Undo: what each setting was before a change made while the panel is open.
  ctx:Listen("KS_SETTING_CHANGED", function(_, id, key)
    if id ~= ID or not f:IsShown() or fs.undoing then return end
    fs.undo[#fs.undo + 1] = { key = key, value = fs.shadow[key] }
    fs.shadow[key] = ctx:GetStored(key)
    P:RefreshFrameSettings()
  end)
end

function P:UndoFrameSetting()
  local fs = self.fs
  local last = fs and table.remove(fs.undo)
  if not last then return end
  fs.undoing = true
  self.ctx:Set(last.key, last.value)
  fs.undoing = false
  fs.shadow[last.key] = self.ctx:GetStored(last.key)
  self:RefreshFrameSettings()
end

-- Look gallery: hover previews (on the frames this would change), click picks.
function P:PreviewLook(look)
  local fs = self.fs
  if look then
    self.lookPreview = { look = look, scope = fs and fs.mode == "own" and fs.scope or nil }
  elseif not self.lookPreview then
    return
  else
    self.lookPreview = nil
  end
  for _, b in pairs(self.buttons) do self:ApplyLook(b) end
  self:RefitAll()
end

function P:PickLook(look)
  local fs = self.fs
  self.lookPreview = nil
  self.ctx:Set(self:ScopedKey(fs.scope, fs.mode, "look"), look)
end

-- Opens the panel for a frame (scope: a frame id or "party"); tab: which tab to show first.
function P:OpenFrameSettings(scope, tab)
  if InCombatLockdown() then return end
  local fs = self:FrameSettingsPanel()
  fs.scope = scope
  if tab then fs.tab = tab end
  fs.undo = {}
  fs.shadow = self.ctx:CopyStored()
  -- Docked to the side of the screen away from the frame.
  local f = fs.frame
  local panel = self.ctx:PanelFrame(scope == "party" and Model.PARTY_PANEL or Model.PanelId(scope))
  local cx = panel and panel:GetCenter()
  local right = not cx or cx * panel:GetEffectiveScale() / UIParent:GetEffectiveScale() < UIParent:GetWidth() / 2
  f:ClearAllPoints()
  f:SetHeight(math.min(640, UIParent:GetHeight() - 160))
  if right then f:SetPoint("RIGHT", UIParent, "RIGHT", -24, 0) else f:SetPoint("LEFT", UIParent, "LEFT", 24, 0) end
  f:Show()
  self:ShowFrameSettings()
end

-- Builds (or reuses) the list for the scope, mode and tab, and shows it.
function P:ShowFrameSettings()
  local fs, ctx = self.fs, self.ctx
  if not fs or not fs.scope then return end
  local W = ctx:UI()
  local scope = fs.scope
  local def = defOf(scope)
  -- The title says what the switch edits: this frame's own settings, or every frame's (and the kind's sizes).
  if fs.frame.title then
    if fs.mode == "own" then fs.frame.title:SetText(SCOPE_TITLE[scope] or scope)
    else fs.frame.title:SetText(("All frames (%s sizes)"):format(KIND_TITLE[Model.KindOf(def)])) end
  end
  -- The scope buttons: the party's own are "Party".
  local ownText = scope == "party" and "Party" or "This frame"
  for _, b in ipairs(fs.scopeSeg.buttons) do
    if b.value == "own" and b.SetLabel then b:SetLabel(ownText) end
  end
  fs.scopeSeg:SetSelected(fs.mode)

  local tabs = self:SettingsTabs(scope)
  local found = false
  for _, t in ipairs(tabs) do if t.key == fs.tab then found = true end end
  if not found then fs.tab = tabs[1].key end
  if fs.tabsFor ~= scope then
    if fs.tabs then fs.tabs:Hide() end
    fs.tabsCache = fs.tabsCache or {}
    local seg = fs.tabsCache[scope]
    if not seg then
      local items = {}
      for _, t in ipairs(tabs) do items[#items + 1] = { value = t.key, text = t.text } end
      seg = W.Segmented(fs.tabsHolder, items, function(v) fs.tab = v P:ShowFrameSettings() end)
      seg:SetPoint("TOPLEFT")
      fs.tabsCache[scope] = seg
    end
    fs.tabs, fs.tabsFor = seg, scope
    seg:Show()
  end
  fs.tabs:SetSelected(fs.tab)

  local tabKeys
  for _, t in ipairs(tabs) do if t.key == fs.tab then tabKeys = t.keys end end
  local listKey = scope .. "|" .. fs.mode .. "|" .. fs.tab
  for k, page in pairs(fs.lists) do if k ~= listKey then page:Hide() end end
  local page = fs.lists[listKey]
  if not page then
    local keys = {}
    for _, key in ipairs(tabKeys) do keys[#keys + 1] = self:ScopedKey(scope, fs.mode, key) end
    page = ctx:OptionList(fs.scroll.content, keys)
    fs.lists[listKey] = page
    -- The page changes height by itself (hints wrap, a dependent row gains its reason): the scroll area follows
    -- it while it is the one shown.
    page:HookScript("OnSizeChanged", function(pg)
      if fs.page == pg then fs.scroll:SetContentHeight(pg:GetHeight()) end
    end)
  end
  fs.page = page
  page:Show()
  page:Refresh()
  fs.scroll:SetContentHeight(page:GetHeight())
  fs.gallery:SetShown(fs.tab == "look")
  fs.scroll:ClearAllPoints()
  fs.scroll:SetPoint("TOPLEFT", fs.tab == "look" and fs.gallery or fs.tabsHolder, "BOTTOMLEFT", 0, -8)
  fs.scroll:SetPoint("BOTTOMRIGHT", fs.frame.body, "BOTTOMRIGHT", 0, 34)
  self:RefreshFrameSettings()
end

-- The note, the gallery's current look and the buttons' states.
function P:RefreshFrameSettings()
  local fs = self.fs
  if not fs or not fs.frame:IsShown() then return end
  local scope, def = fs.scope, defOf(fs.scope)
  local own = self:OwnCount(scope)
  local note
  if fs.mode == "all" then
    note = ("Changes every frame; sizes change every %s frame."):format(KIND_WORDS[Model.KindOf(def)])
  else
    note = scope == "party" and "Changes the party's own settings (its members, pets and targets)."
      or "Changes this frame's own settings only."
  end
  if own > 0 then note = note .. ("  It has %d own setting%s."):format(own, own == 1 and "" or "s") end
  fs.note:SetText(note)
  local current = Model.Resolve(def, "look", function(k) return self.ctx:GetStored(k) end,
    function(k) return self.ctx:Get(k) end)
  if fs.mode == "all" then current = self.ctx:Get("look") end
  for _, c in ipairs(fs.cards) do
    if c.SetSelected then c:SetSelected(c.value == current) end
  end
  fs.undoBtn:SetEnabled(#fs.undo > 0)
  fs.resetBtn:SetEnabled(own > 0)
  local page = fs.lists[scope .. "|" .. fs.mode .. "|" .. fs.tab]
  if page then fs.scroll:SetContentHeight(page:GetHeight()) end
end

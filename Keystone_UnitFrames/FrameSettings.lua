-- Keystone unit frames: a frame's settings, opened by clicking the frame in the mover (/ks move), docked to the
-- side of the screen away from the frame so it stays in view while it changes (UNITFRAMES §7, the approved
-- mockup docs/mockup/unitframes.html).
--
-- "All frames" changes the setting every frame follows (sizes: every frame of the same kind); "This frame" makes
-- the frame's own choice (the party's for party members). Tabs: Look (with a gallery: hover previews a look on
-- the frames, click picks it), Layout, Size, Icons, Cast bar, Text. Every change can be undone here; "Reset this
-- frame" drops the frame's own choices.
local _, U = ...
local Model, P = U.Model, U.Plugin
local K = LibStub("Keystone-1.0")

local PANEL_W = 470
local ID = "unit.frames"

local SCOPE_TITLE = { player = "Player", target = "Target", focus = "Focus", targettarget = "Target of target",
  focustarget = "Focus target", pet = "Pet", party = "Party" }
local KIND_WORDS = { big = "player, target and focus", party = "party", small = "small (targets of targets, pets)" }

local function defOf(scope) return Model.BY_ID[scope] or Model.PARTY_BY_ID.party1 end

-- The settings each tab lists for a frame (as setting names for all frames; mapped to the scope's keys below).
function P:SettingsTabs(scope)
  local def = defOf(scope)
  local kind = Model.KindOf(def)
  local big, party, small = kind == "big", kind == "party", kind == "small"
  local tabs = {}
  local function tab(key, text, keys) tabs[#tabs + 1] = { key = key, text = text, keys = keys } end
  local look = { "bgAlpha", "tileBand", "tileEdge" }
  if big then table.insert(look, 1, "portrait") end
  tab("look", "Look", look)
  tab("colors", "Colors", { "healthColor", "healthCustom", "lowHealth", "lowHealthAt", "lowHealthColor",
    "powerColor", "powerCustom", "lowPower", "lowPowerAt", "lowPowerColor" })
  local layout = {}
  if big then layout[#layout + 1] = "portraitSide" end
  if not small then
    layout[#layout + 1] = "sideColumn"
    layout[#layout + 1] = "level"
  end
  layout[#layout + 1] = "percent"
  if party then
    for _, k in ipairs({ "partyLayout", "partySpacing", "partySelf", "partyTargets", "partyPets", "partyHideRaid" }) do
      layout[#layout + 1] = k
    end
  end
  tab("layout", "Layout", layout)
  local size = {}
  for _, so in ipairs(Model.SIZE_OPTS) do
    if so.key ~= "castH" or def.cast then size[#size + 1] = so.key end
  end
  tab("size", "Size", size)
  local icons = {}
  if not def.mini then icons[#icons + 1] = "classIcon" icons[#icons + 1] = "posClass" end
  if big then icons[#icons + 1] = "factionIcon" icons[#icons + 1] = "posFaction" end
  if scope == "player" then icons[#icons + 1] = "combatIcon" icons[#icons + 1] = "posState" end
  if party or scope == "player" then icons[#icons + 1] = "roleIcon" icons[#icons + 1] = "posRole" end
  if big or party then icons[#icons + 1] = "leaderIcon" icons[#icons + 1] = "posLeader" end
  icons[#icons + 1] = "raidIcon"
  icons[#icons + 1] = "posRaid"
  if def.combo then icons[#icons + 1] = "comboPoints" icons[#icons + 1] = "posCombo" end
  tab("icons", "Icons", icons)
  if def.cast then
    tab("cast", "Cast bar", { "castPos", "castIcon", "castTime", "castH", "castColor", "channelColor", "lockedColor" })
  end
  tab("text", "Text", { "nameFormat", "textStyle", "healthText", "healthTemplate", "powerText" })
  return tabs
end

local OWN = {}
for _, k in ipairs(P.OWN_KEYS) do OWN[k] = true end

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
      sub = n > 0 and (n .. " own settings removed") or "it had none", kind = "info", priority = "low" })
    P:ShowFrameSettings()
  end)
  fs.resetBtn:SetPoint("LEFT", fs.undoBtn, "RIGHT", 6, 0)
  fs.doneBtn = W.Button(body, "Done", "primary", function() f:Hide() end)
  fs.doneBtn:SetPoint("BOTTOMRIGHT")

  f:HookScript("OnHide", function() P:PreviewLook(nil) end)
  ctx:Listen("KS_MOVER_MODE", function(_, on) if not on then f:Hide() end end)
  -- Undo: what each setting was before a change made while the panel is open.
  ctx:Listen("KS_SETTING_CHANGED", function(_, id, key)
    if id ~= ID or not f:IsShown() or fs.undoing then return end
    local store = K:Internals().Storage:SettingsStore(ID, "profile")
    fs.undo[#fs.undo + 1] = { key = key, value = fs.shadow[key] }
    fs.shadow[key] = store[key]
    P:RefreshFrameSettings()
  end)
  return fs
end

function P:UndoFrameSetting()
  local fs = self.fs
  local last = fs and table.remove(fs.undo)
  if not last then return end
  fs.undoing = true
  self.ctx:Set(last.key, last.value)
  fs.undoing = false
  fs.shadow[last.key] = K:Internals().Storage:SettingsStore(ID, "profile")[last.key]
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
  fs.shadow = {}
  for k, v in pairs(K:Internals().Storage:SettingsStore(ID, "profile")) do fs.shadow[k] = v end
  -- Docked to the side of the screen away from the frame.
  local f = fs.frame
  local panel = K:Internals().Layout.panels[scope == "party" and Model.PARTY_PANEL or Model.PanelId(scope)]
  local cx = panel and panel.frame:GetCenter()
  local right = not cx or cx * panel.frame:GetEffectiveScale() / UIParent:GetEffectiveScale() < UIParent:GetWidth() / 2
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
  if fs.frame.title then fs.frame.title:SetText((SCOPE_TITLE[scope] or scope) .. " settings") end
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
    local Settings = K:Internals().Settings
    local opts = {}
    for _, key in ipairs(tabKeys) do
      local o = Settings:Find(ID, self:ScopedKey(scope, fs.mode, key))
      if o then opts[#opts + 1] = o end
    end
    page = K:Internals().OptionsGen:List(fs.scroll.content, ID, opts)
    fs.lists[listKey] = page
  end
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
    note = scope == "party" and "Changes the party frames (their pets and targets too)." or "Changes only this frame."
  end
  if own > 0 then note = note .. ("  It has %d own setting%s."):format(own, own == 1 and "" or "s") end
  fs.note:SetText(note)
  local current = Model.Resolve(def, "look", function(k) return K:Internals().Storage:SettingsStore(ID, "profile")[k] end,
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

-- Keystone unit frames: the frame editor (UNITFRAMES §9, mockup docs/mockup/unitframe-editor.html). A window beside
-- the frames themselves: while it is open every frame shows sample values (as in the mover) under a layer of click
-- areas (EditorParts.lua), so a click on a part of a frame (its health bar, name, an icon, the cast bar, an aura
-- row) selects it and the window lists that part's settings, made from the same option declarations and rows as
-- the settings page. Icons, aura rows and the cast bar are dragged to their places, the line between the bars
-- changes their heights, and the frame's right edge its width.
--
-- On the left the layouts: Default (the plugin's settings) and the player's own, tried in their order, each with its
-- condition picked from chips. The layout selected is the one being changed and the one the frames show while the
-- editor is open; the line at the top says which one is in use outside it, live, with "Use this layout now" and
-- "Auto". Undo takes back each change made while the window is open (a run of changes to one setting is one). It is
-- the one place for a frame's own settings (UNITFRAMES §7): opened from the settings page, by clicking a frame in
-- the mover (at that frame, on Default) and with /ks frames edit; out of combat only, and it closes when combat
-- starts. The frame part leads with the look gallery: hovering a look previews it on the frames the change would
-- reach, a click picks it.
local _, U = ...
local Model, P = U.Model, U.Plugin

local DEFAULT = Model.LAYOUT_DEFAULT
local ID = "unit.frames"
local LISTS = { P.options, Model.SIZE_OPTS }
local WIDTH, HEIGHT, LEFT_W, GAP = 820, 600, 280, 14
local ROW_H = 34

local SCOPE_TITLE = Model.SCOPE_TITLE
local ROLE_ITEMS = {
  { value = "tank", text = "Tank" }, { value = "healer", text = "Healer" }, { value = "damage", text = "Damage" },
  { value = "off", text = "Off" },
}

local function defOf(scope) return Model.BY_ID[scope] or Model.PARTY_BY_ID.party1 end
local function scopeOfFrame(id)
  if Model.BY_ID[id] then return id end
  return "party"
end
P.EditorScopeOf = scopeOfFrame

function P:EditorShown() return self.editor ~= nil and self.editor.open == true end

-- The layout being changed, and its store for the rows (Layouts.lua), one per layout (a deleted layout's goes with
-- its pages, P:EditorPrune).
function P:EditorLayout() return self.editor and self.editor.layout or DEFAULT end
function P:EditorStore()
  local ed = self.editor
  ed.stores = ed.stores or {}
  local id = ed.layout
  if not ed.stores[id] then ed.stores[id] = self:LayoutStore(id) end
  return ed.stores[id]
end

-- The pages of rows (the host's ctx:OptionPages: one per layout, frame, mode and part, kept while the window is),
-- made when first needed: the host drops their listeners with the plugin, and OnDisable releases them.
function P:EditorPages()
  local ed = self.editor
  if not ed.pages then
    ed.pages = self.ctx:OptionPages(ed.scroll.content, function(h) ed.scroll:SetContentHeight(h) end)
  end
  return ed.pages
end

-- The pages and stores of layouts no longer there (deleted, or gone with an Undo or an import) are dropped (A11).
function P:EditorPrune()
  local ed = self.editor
  if not ed then return end
  local d = self:LayoutData()
  local function gone(id) return id ~= DEFAULT and not Model.LayoutFind(d, id) end
  for id in pairs(ed.stores or {}) do
    if gone(id) then ed.stores[id] = nil end
  end
  if ed.pages then
    ed.pages:Drop(function(sig) return gone(sig:match("^([^|]+)|") or DEFAULT) end)
  end
end

-- Sets a value the way a row would: checked, then through the layout's store. Used by the drags.
function P:EditorSet(key, value)
  local ok, v = self.ctx:CheckSetting(key, value)
  if not ok then return false end
  return self:EditorStore().Set(key, v)
end

-- The window -------------------------------------------------------------------------------------------------------
local function chipButton(W, parent, text, onClick)
  local b = W.Button(parent, text, "ghost", onClick)
  b:SetHeight(20)
  b.now = W.Circle(b, 5, "textMuted", "OVERLAY")
  b.now:SetPoint("TOPRIGHT", -2, -2)
  return b
end

function P:EditorWindow()
  if self.editor then return self.editor end
  local ctx = self.ctx
  local W, Theme = ctx:UI(), ctx:Theme()
  local f = W.Panel(UIParent, { name = "KeystoneUnitFrameEditor", title = "Frame editor", width = WIDTH, height = HEIGHT,
    strata = "DIALOG", closable = true, movable = true })
  f:Hide()
  tinsert(UISpecialFrames, "KeystoneUnitFrameEditor")
  local body = f.body
  local ed = { frame = f, layout = DEFAULT, scope = "player", part = "frame", mode = "all", undo = {}, rows = {},
    chips = {} }
  self.editor = ed

  -- Left: the layouts and the selected one's condition, scrolling when the list is long.
  ed.leftScroll = W.Scroll(body)
  ed.leftScroll:SetPoint("TOPLEFT")
  ed.leftScroll:SetPoint("BOTTOMLEFT", 0, 34)
  ed.leftScroll:SetWidth(LEFT_W + 8)
  local left = ed.leftScroll.content
  left:SetWidth(LEFT_W)
  ed.left = left
  ed.listLabel = W.SectionLabel(left, "Layouts")
  ed.listLabel:SetPoint("TOPLEFT")
  ed.listHint = W.Text(left, "small", "textMuted")
  ed.listHint:SetPoint("TOPLEFT", ed.listLabel, "BOTTOMLEFT", 0, -2)
  ed.listHint:SetText("tried from the top; the first whose condition holds is used")
  for i = 1, Model.LAYOUT_MAX + 1 do
    local r = CreateFrame("Button", nil, left)
    r:SetHeight(ROW_H)
    r:SetPoint("TOPLEFT", 0, -(30 + (i - 1) * (ROW_H + 2)))
    r:SetPoint("RIGHT", left, "RIGHT")
    r.bg = W.Fill(r, "surface2", "BACKGROUND")
    r.bg:SetAllPoints()
    r.bar = W.Fill(r, "accent", "ARTWORK")
    r.bar:SetPoint("TOPLEFT")
    r.bar:SetPoint("BOTTOMLEFT")
    r.bar:SetWidth(3)
    r.name = W.Text(r, "body", "text")
    r.name:SetPoint("TOPLEFT", 10, -4)
    r.name:SetPoint("RIGHT", r, "RIGHT", -70, 0)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r.when = W.Text(r, "small", "textMuted")
    r.when:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -2)
    r.when:SetPoint("RIGHT", r, "RIGHT", -8, 0)
    r.when:SetJustifyH("LEFT")
    r.when:SetWordWrap(false)
    r.state = W.Text(r, "small", "success")
    r.state:SetPoint("TOPRIGHT", -8, -5)
    r.dot = W.Circle(r, 6, "success", "OVERLAY")
    r.dot:SetPoint("RIGHT", r.state, "LEFT", -4, 0)
    r:SetScript("OnClick", function(self) if self.id then P:EditorPickLayout(self.id) end end)
    r:SetScript("OnEnter", function(self) if not self.selected then W.SetFill(self.bg, "surface3") end end)
    r:SetScript("OnLeave", function(self) if not self.selected then W.SetFill(self.bg, "surface2") end end)
    r:Hide()
    ed.rows[i] = r
  end

  ed.tools = CreateFrame("Frame", nil, left)
  ed.tools:SetHeight(48)
  ed.tools:SetPoint("LEFT")
  ed.tools:SetPoint("RIGHT")
  local function tool(text, fn, tip)
    local b = W.Button(ed.tools, text, "default", fn)
    if tip then W.Tip(b, text, tip) end
    return b
  end
  ed.newBtn = tool("New", function() P:EditorNew(nil) end, "an empty layout: Default's settings until you change some")
  ed.copyBtn = tool("Copy", function() P:EditorNew(ed.layout) end, "a copy of the selected layout, its changes and condition")
  ed.renameBtn = tool("Rename", function() P:EditorRename() end)
  ed.deleteBtn = tool("Delete", function() P:EditorDelete() end)
  ed.upBtn = tool("Up", function() P:MoveLayout(ed.layout, -1) end, "tried earlier")
  ed.downBtn = tool("Down", function() P:MoveLayout(ed.layout, 1) end, "tried later")
  ed.newBtn:SetPoint("TOPLEFT")
  ed.copyBtn:SetPoint("LEFT", ed.newBtn, "RIGHT", 4, 0)
  ed.renameBtn:SetPoint("LEFT", ed.copyBtn, "RIGHT", 4, 0)
  ed.deleteBtn:SetPoint("LEFT", ed.renameBtn, "RIGHT", 4, 0)
  ed.upBtn:SetPoint("TOPLEFT", ed.newBtn, "BOTTOMLEFT", 0, -4)
  ed.downBtn:SetPoint("LEFT", ed.upBtn, "RIGHT", 4, 0)
  ed.nameBox = W.EditBox(ed.tools, { commitOnEnter = true, onCommit = function(text)
    P:RenameLayout(ed.layout, text)
    ed.nameBox:Hide()
  end })
  ed.nameBox:SetWidth(LEFT_W)
  ed.nameBox:SetPoint("TOPLEFT", ed.upBtn, "BOTTOMLEFT", 0, -4)
  ed.nameBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() self:Hide() end)
  ed.nameBox:Hide()

  -- The condition: Match all or any, then the chips by group, each lit while it holds now.
  ed.cond = CreateFrame("Frame", nil, left)
  ed.cond:SetPoint("LEFT")
  ed.cond:SetPoint("RIGHT")
  ed.cond:SetHeight(220)
  ed.condLabel = W.SectionLabel(ed.cond, "Used when")
  ed.condLabel:SetPoint("TOPLEFT")
  ed.match = W.Segmented(ed.cond, { { value = "all", text = "All groups" }, { value = "any", text = "Any group" } },
    function(v) P:SetLayoutMatch(ed.layout, v) end)
  ed.match:SetPoint("TOPRIGHT", 0, 2)
  local y = 26
  for _, g in ipairs(Model.LAYOUT_CHIPS) do
    local label = W.Text(ed.cond, "small", "text2")
    label:SetPoint("TOPLEFT", 0, -(y + 4))
    label:SetText(g.label)
    local x = 70
    for _, c in ipairs(g.chips) do
      local cond = c.cond
      local b = chipButton(W, ed.cond, c.label, function(self)
        P:SetLayoutCond(ed.layout, cond, not self.picked)
      end)
      if x + b:GetWidth() > LEFT_W then
        x = 70
        y = y + 22
      end
      b:SetPoint("TOPLEFT", x, -y)
      x = x + b:GetWidth() + 4
      b.cond = cond
      b:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(c.label)
        GameTooltip:AddLine(P.LayoutTest(cond) and "true now" or "not now", 1, 1, 1)
        GameTooltip:AddLine(self.picked and "click to take it out" or "click to add it", 0.6, 0.6, 0.6)
        GameTooltip:Show()
      end)
      b:HookScript("OnLeave", function() GameTooltip:Hide() end)
      ed.chips[#ed.chips + 1] = b
    end
    y = y + 24
  end
  ed.whenText = W.Text(ed.cond, "small", "textMuted")
  ed.whenText:SetPoint("TOPLEFT", 0, -(y + 2))
  ed.whenText:SetWidth(LEFT_W)
  ed.whenText:SetJustifyH("LEFT")
  ed.whenText:SetWordWrap(true)
  y = y + 30
  ed.roleLabel = W.Text(ed.cond, "body", "text2")
  ed.roleLabel:SetPoint("TOPLEFT", 0, -(y + 4))
  ed.roleLabel:SetText("Your role")
  ed.role = W.Dropdown(ed.cond, function() return ROLE_ITEMS end, function(v)
    ctx:SetPlayerRole(v ~= "off" and v or nil)
    P:EditorRefresh()
  end)
  ed.role:SetWidth(120)
  ed.role:SetPoint("TOPLEFT", 80, -y)
  ed.roleHint = W.Text(ed.cond, "small", "textMuted")
  ed.roleHint:SetPoint("TOPLEFT", 0, -(y + 26))
  ed.roleHint:SetWidth(LEFT_W)
  ed.roleHint:SetJustifyH("LEFT")
  ed.roleHint:SetWordWrap(true)
  ed.cond:SetHeight(y + 60)
  ed.defaultText = W.Text(left, "small", "textMuted")
  ed.defaultText:SetWidth(LEFT_W)
  ed.defaultText:SetJustifyH("LEFT")
  ed.defaultText:SetWordWrap(true)
  ed.defaultText:SetText("Default is used when no layout above it holds. Every layout starts from Default and keeps only what it changes, so a change to Default reaches every layout that doesn't change that setting. The settings page and the mover change Default.")

  -- Right: what is in use outside the editor, the frame and part being changed, and the part's settings.
  local right = CreateFrame("Frame", nil, body)
  right:SetPoint("TOPLEFT", ed.leftScroll, "TOPRIGHT", GAP, 0)
  right:SetPoint("BOTTOMRIGHT", 0, 34)
  ed.right = right
  ed.inUse = W.Text(right, "body", "text")
  ed.inUse:SetPoint("TOPLEFT")
  ed.inUse:SetJustifyH("LEFT")
  ed.inUseDot = W.Circle(right, 7, "success", "OVERLAY")
  ed.inUse:SetPoint("TOPLEFT", 12, 0)
  ed.inUseDot:SetPoint("RIGHT", ed.inUse, "LEFT", -5, 0)
  ed.autoBtn = W.Button(right, "Auto", "default", function() P:UseLayout(nil) P:EditorRefresh() end)
  ed.autoBtn:SetPoint("TOPRIGHT", 0, 4)
  W.Tip(ed.autoBtn, "Auto", "the layouts' conditions pick the one in use again")
  ed.useBtn = W.Button(right, "Use this layout now", "default", function()
    P:UseLayout(ed.layout)
    ctx:Feedback("toast", { text = "Unit frames: " .. P:LayoutName(ed.layout), sub = "until you press Auto or reload",
      kind = "info", priority = "low" })
    P:EditorRefresh()
  end)
  ed.useBtn:SetPoint("RIGHT", ed.autoBtn, "LEFT", -4, 0)
  W.Tip(ed.useBtn, "Use this layout now", "for testing: this layout stays in use, whatever its condition, until Auto or a reload")
  ed.inUseWhy = W.Text(right, "small", "textMuted")
  ed.inUseWhy:SetPoint("TOPLEFT", 0, -18)
  ed.inUseWhy:SetPoint("RIGHT", right, "RIGHT")
  ed.inUseWhy:SetJustifyH("LEFT")

  ed.title = W.Text(right, "title", "text")
  ed.title:SetPoint("TOPLEFT", 0, -44)
  ed.title:SetJustifyH("LEFT")
  ed.frameDrop = W.Dropdown(right, function() return P:EditorFrameItems() end, function(v)
    ed.scope = v
    P:EditorShowPart()
  end)
  ed.frameDrop:SetWidth(150)
  ed.frameDrop:SetPoint("TOPLEFT", 0, -68)
  ed.partDrop = W.Dropdown(right, function() return P:EditorPartItems() end, function(v)
    ed.part = v
    P:EditorShowPart()
  end)
  ed.partDrop:SetWidth(170)
  ed.partDrop:SetPoint("LEFT", ed.frameDrop, "RIGHT", 6, 0)
  ed.modeSeg = W.Segmented(right, { { value = "all", text = "All frames" }, { value = "own", text = "This frame" } },
    function(v) ed.mode = v P:EditorShowPart() end)
  ed.modeSeg:SetPoint("LEFT", ed.partDrop, "RIGHT", 8, 0)
  ed.note = W.Text(right, "small", "textMuted")
  ed.note:SetPoint("TOPLEFT", ed.frameDrop, "BOTTOMLEFT", 0, -6)
  ed.note:SetPoint("RIGHT", right, "RIGHT")
  ed.note:SetJustifyH("LEFT")
  ed.note:SetWordWrap(true)

  -- The frame part's look gallery: one card per look; hovering previews it on the frames the change would reach,
  -- a click picks it (through the layout's store, as the rows).
  ed.gallery = CreateFrame("Frame", nil, right)
  ed.gallery:SetPoint("TOPLEFT", ed.note, "BOTTOMLEFT", 0, -8)
  ed.gallery:SetPoint("RIGHT", right, "RIGHT")
  ed.gallery:SetHeight(28)
  ed.cards = {}
  local x = 0
  for _, l in ipairs(Model.LOOKS) do
    local c = W.Button(ed.gallery, l.text, "ghost", function() P:EditorPickLook(l.value) end)
    c:SetPoint("LEFT", ed.gallery, "LEFT", x, 0)
    x = x + c:GetWidth() + 4
    c:HookScript("OnEnter", function() P:PreviewLook(l.value) end)
    c:HookScript("OnLeave", function() P:PreviewLook(nil) end)
    c.value = l.value
    ed.cards[#ed.cards + 1] = c
  end
  ed.galleryHint = W.Text(right, "small", "textMuted")
  ed.galleryHint:SetPoint("TOPLEFT", ed.gallery, "BOTTOMLEFT", 0, -2)
  ed.galleryHint:SetText("hover to preview on the frames, click to use")

  ed.scroll = W.Scroll(right)
  ed.scroll:SetPoint("TOPLEFT", ed.note, "BOTTOMLEFT", 0, -8)
  ed.scroll:SetPoint("BOTTOMRIGHT")

  -- Foot.
  ed.undoBtn = W.Button(body, "Undo", "default", function() P:EditorUndo() end)
  ed.undoBtn:SetPoint("BOTTOMLEFT")
  ed.resetBtn = W.Button(body, "Reset this part", "default", function() P:EditorResetPart() end)
  ed.resetBtn:SetPoint("LEFT", ed.undoBtn, "RIGHT", 6, 0)
  ed.hint = W.Text(body, "small", "textMuted")
  ed.hint:SetPoint("LEFT", ed.resetBtn, "RIGHT", 10, 0)
  ed.hint:SetText("click a part of a frame; drag icons, aura rows, the cast bar, the line between the bars")
  ed.doneBtn = W.Button(body, "Done", "primary", function() f:Hide() end)
  ed.doneBtn:SetPoint("BOTTOMRIGHT")

  f:HookScript("OnHide", function()
    P:PreviewLook(nil)
    P:CloseEditor("hide")
  end)
  self:ListenEditor()
  return ed
end

-- Look gallery: hover previews (on the frames this would change: under "This frame" that frame, under "All frames"
-- those without a look of their own), click picks.
function P:PreviewLook(look)
  local ed, pv = self.editor, self.previews
  if look then
    pv.look = { look = look, scope = ed and ed.mode == "own" and ed.scope or nil }
  elseif not pv.look then
    return
  else
    pv.look = nil
  end
  self:ClearCaches()
  self:Restyle()
end

function P:EditorPickLook(look)
  local ed = self.editor
  self.previews.look = nil
  self:EditorSet(self:ScopedKey(ed.scope, ed.mode, "look"), look)
end

-- The window's listeners. The host drops them when the plugin is disabled and the window is kept, so OnEnable
-- registers them again for a window made before.
local function refreshLater()
  local ed = P.editor
  if ed then ed.refreshQueued = nil end
  P:EditorRefresh()
end
function P:ListenEditor()
  local ctx, ed = self.ctx, self.editor
  ed.refreshQueued = nil
  -- Undo: what each setting was before a change made while the window is open (a layout's change is one change
  -- of the layouts setting). Changes to one setting one after another (a slider dragged, a color picked) are one
  -- step: the first one's value is kept. In a layout, one row's changes are a run (P.layoutEditKey, Layouts.lua);
  -- its other changes (a chip, a name) are steps of their own.
  ctx:Listen("KS_SETTING_CHANGED", function(_, id, key)
    if id ~= ID or not ed.open then return end
    if not ed.undoing then
      local run = key
      if key == "layouts" then run = P.layoutEditKey and ("layouts:" .. P.layoutEditKey) or nil end
      local last = ed.undo[#ed.undo]
      if not (run and last and last.run == run) then
        ed.undo[#ed.undo + 1] = { key = key, value = ed.shadow[key], run = run }
      end
      ed.shadow[key] = ctx:GetStored(key)
    end
    -- Refreshed once on the next frame, however many settings changed.
    if not ed.refreshQueued then
      ed.refreshQueued = true
      ctx:After(0, refreshLater)
    end
  end)
  ctx:RegisterEvent("PLAYER_REGEN_DISABLED", function() P:CloseEditor("combat") end)
end

-- Opens the editor (scope: a frame id or "party"; part: one of Model.EDITOR_PARTS; layout: the one to select, as a
-- click in the mover selects Default). Without a layout it starts on the one in use, so what the player sees is what
-- they change.
local function overlaysOn() P:EditorOverlays(true) end
function P:OpenEditor(scope, part, layout)
  local ctx = self.ctx
  if not (ctx and ctx.active) then return end
  if InCombatLockdown() then
    ctx:Feedback("toast", { text = "The frame editor opens out of combat", kind = "warning", priority = "low" })
    return
  end
  local ed = self:EditorWindow()
  if ctx:InMoverMode() then ctx:CloseMover() end
  if scope then ed.scope = scope end
  if part then ed.part = part end
  if not ed.open then
    ed.open = true
    ed.layout = self.layoutState.active or DEFAULT
    ed.undo = {}
    ed.shadow = ctx:CopyStored()
    ed.frame:ClearAllPoints()
    ed.frame:SetHeight(math.min(HEIGHT, UIParent:GetHeight() - 120))
    ed.frame:SetPoint("RIGHT", UIParent, "RIGHT", -24, 0)
    ed.frame:Show()
    -- The frames show sample values (as in the mover) and their panels show whatever their rules say.
    ctx:ShowPanels(true)
    self:SetPreviewOwner("editor", true)
    ctx:Secure(overlaysOn)
    ed.ticker = ctx:Ticker(1, function() P:EditorTick() end)
  end
  if layout and (layout == DEFAULT or Model.LayoutFind(self:LayoutData(), layout)) then ed.layout = layout end
  self:PinLayout(ed.layout)
  self:EditorShowPart()
end

-- reason: "mover" (the mover takes the previews over and shows Default), "combat", "hide", "disable".
function P:CloseEditor(reason)
  local ed = self.editor
  if not ed or not ed.open then return end
  local ctx = self.ctx
  ed.open = false
  if ed.ticker then ctx:CancelTimer(ed.ticker) ed.ticker = nil end
  self:EditorOverlays(false)
  if ed.frame:IsShown() then ed.frame:Hide() end
  ctx:ShowPanels(false)
  -- The samples stay while the mover has them (it takes over as it opens).
  if reason ~= "disable" then self:SetPreviewOwner("editor", false) end
  if reason ~= "disable" then self:PinLayout(reason == "mover" and DEFAULT or nil) end
end

-- Choosing --------------------------------------------------------------------------------------------------------
function P:EditorPickLayout(id)
  local ed = self.editor
  ed.layout = id
  ed.nameBox:Hide()
  self:PinLayout(id)
  self:EditorShowPart()
end

-- A part of a frame was clicked (EditorParts.lua) or picked from the lists.
function P:EditorSelect(scope, part)
  local ed = self.editor
  if not ed then return end
  ed.scope, ed.part = scope, part
  self:EditorShowPart()
end

function P:EditorFrameItems()
  local items = {}
  for _, def in ipairs(Model.FRAMES) do
    local on = self:Get(self.SHOW_KEY[def.id])
    items[#items + 1] = { value = def.id, text = def.title .. (on and "" or " (off)") }
  end
  items[#items + 1] = { value = "party", text = "Party" .. (self:Get("showParty") and "" or " (off)") }
  return items
end

function P:EditorPartList(scope)
  return Model.EditorParts(LISTS, defOf(scope), scope)
end

function P:EditorPartItems()
  local items = {}
  for _, p in ipairs(self:EditorPartList(self.editor.scope)) do items[#items + 1] = { value = p.key, text = p.label } end
  return items
end

-- The selected part's settings for the scope and mode, as the rows' keys.
function P:EditorKeys()
  local ed = self.editor
  for _, p in ipairs(self:EditorPartList(ed.scope)) do
    if p.key == ed.part then
      local keys = {}
      for _, key in ipairs(p.keys) do keys[#keys + 1] = self:ScopedKey(ed.scope, ed.mode, key) end
      return keys, p
    end
  end
  return nil
end

function P:EditorShowPart()
  local ed = self.editor
  if not ed or not ed.open then return end
  local ctx = self.ctx
  local keys, part = self:EditorKeys()
  if not keys then
    ed.part = "frame"
    keys, part = self:EditorKeys()
  end
  local listKey = ed.layout .. "|" .. ed.scope .. "|" .. ed.mode .. "|" .. ed.part
  local pages = self:EditorPages()
  local page = pages and pages:Show(listKey, keys, self:EditorStore())
  ed.page = page
  -- The frame part leads with the look gallery.
  local gallery = ed.part == "frame"
  ed.gallery:SetShown(gallery)
  ed.galleryHint:SetShown(gallery)
  ed.scroll:ClearAllPoints()
  ed.scroll:SetPoint("TOPLEFT", gallery and ed.galleryHint or ed.note, "BOTTOMLEFT", 0, -8)
  ed.scroll:SetPoint("BOTTOMRIGHT", ed.right, "BOTTOMRIGHT")
  ed.partKeys = keys
  ed.partLabel = part and part.label or ""
  self:EditorRefresh()
end

-- Layouts: new, copy, rename, delete -------------------------------------------------------------------------------
function P:EditorNew(fromId)
  local ctx = self.ctx
  local id = self:NewLayout(fromId)
  if not id then
    ctx:Feedback("toast", { text = "No room for another layout", sub = Model.LAYOUT_MAX .. " is the most", kind = "warning" })
    return
  end
  self:EditorPickLayout(id)
  self:EditorRename()
end

function P:EditorRename()
  local ed = self.editor
  if ed.layout == DEFAULT then return end
  ed.nameBox:SetValue(self:LayoutName(ed.layout))
  ed.nameBox:Show()
  ed.nameBox:SetFocus()
  ed.nameBox:HighlightText()
end

-- Undo instead of a question: the toast's Undo and the window's both bring it back.
function P:EditorDelete()
  local ed, ctx = self.editor, self.ctx
  if ed.layout == DEFAULT then return end
  local before = ctx:GetStored("layouts")
  local name = self:LayoutName(ed.layout)
  self:DeleteLayout(ed.layout)
  self:EditorPickLayout(DEFAULT)
  ctx:Feedback("toast", { text = "Layout " .. name .. " deleted", kind = "info",
    action = { label = "Undo", fn = function() ctx:Set("layouts", before) end } })
end

function P:EditorUndo()
  local ed = self.editor
  local last = ed and table.remove(ed.undo)
  if not last then return end
  ed.undoing = true
  self.ctx:Set(last.key, last.value)
  ed.undoing = false
  ed.shadow[last.key] = self.ctx:GetStored(last.key)
  if ed.layout ~= DEFAULT and not Model.LayoutFind(self:LayoutData(), ed.layout) then self:EditorPickLayout(DEFAULT) end
  self:EditorRefresh()
end

-- The part's settings back to Default's (in a layout) or to their defaults (in Default).
function P:EditorResetPart()
  local ed, ctx = self.editor, self.ctx
  local keys = ed.partKeys or {}
  if ed.layout == DEFAULT then
    for _, key in ipairs(keys) do
      if ctx:GetStored(key) ~= nil then ctx:Set(key, nil) end
    end
  else
    self:ClearLayoutValues(ed.layout, keys)
  end
end

-- Refreshing ---------------------------------------------------------------------------------------------------------
-- Something changed: a setting, the layout in use (Layouts.lua calls this).
function P:EditorChanged()
  self:EditorPrune()
  if self:EditorShown() then self:EditorRefresh() end
end

function P:EditorTick()
  if not self:EditorShown() then return end
  self:EditorRefresh()
  self:EditorOverlaysRefresh()
end

-- The layout the conditions would pick outside the editor, and why.
function P:EditorOutside()
  local st = self.layoutState
  local id = Model.ActiveLayout(self:LayoutData(), self.LayoutTest, st.forced, nil)
  local why
  if st.forced then why = "picked with Use this layout now, until Auto or a reload"
  elseif id == DEFAULT then why = "no layout's condition holds now"
  else why = "its condition holds now" end
  return id, why
end

function P:EditorRefresh()
  local ed = self.editor
  if not ed or not ed.open then return end
  local ctx = self.ctx
  local d = self:LayoutData()
  local list = d and d.list or {}
  local outside, why = self:EditorOutside()

  -- The list: Default first, then the layouts in their order.
  local entries = { { id = DEFAULT, name = "Default", when = "used when no layout below holds" } }
  for _, l in ipairs(list) do
    local text = Model.LayoutWhenText(l.when)
    entries[#entries + 1] = { id = l.id, name = l.name, when = text ~= "" and text or "no condition: only when picked" }
  end
  local n = 0
  for i, r in ipairs(ed.rows) do
    local e = entries[i]
    if e then
      n = i
      r.id = e.id
      r.name:SetText(e.name)
      r.when:SetText(e.when)
      local using = e.id == outside
      r.state:SetText(using and "in use" or "")
      r.dot:SetShown(using)
      r.selected = e.id == ed.layout
      ctx:UI().SetFill(r.bg, r.selected and "surface3" or "surface2")
      r.bar:SetShown(r.selected)
      r:Show()
    else
      r.id = nil
      r:Hide()
    end
  end
  ed.tools:ClearAllPoints()
  ed.tools:SetPoint("TOPLEFT", ed.left, "TOPLEFT", 0, -(30 + n * (ROW_H + 2) + 6))
  ed.tools:SetPoint("RIGHT", ed.left, "RIGHT")
  local isDefault = ed.layout == DEFAULT
  local l, at = Model.LayoutFind(d, ed.layout)
  ed.copyBtn:SetEnabled(#list < Model.LAYOUT_MAX)
  ed.newBtn:SetEnabled(#list < Model.LAYOUT_MAX)
  ed.renameBtn:SetEnabled(not isDefault)
  ed.deleteBtn:SetEnabled(not isDefault)
  ed.upBtn:SetEnabled(at ~= nil and at > 1)
  ed.downBtn:SetEnabled(at ~= nil and at < #list)
  local below = ed.nameBox:IsShown() and ed.nameBox or ed.upBtn
  ed.cond:ClearAllPoints()
  ed.cond:SetPoint("TOPLEFT", below, "BOTTOMLEFT", 0, -14)
  ed.cond:SetPoint("RIGHT", ed.left, "RIGHT")
  ed.defaultText:ClearAllPoints()
  ed.defaultText:SetPoint("TOPLEFT", below, "BOTTOMLEFT", 0, -14)
  ed.cond:SetShown(not isDefault and l ~= nil)
  ed.defaultText:SetShown(isDefault)
  local listH = 30 + n * (ROW_H + 2) + 6 + (ed.nameBox:IsShown() and 74 or 48) + 14
  ed.leftScroll:SetContentHeight(listH + (isDefault and 90 or ed.cond:GetHeight()))
  if l then
    ed.match:SetValue(l.when.match)
    for _, b in ipairs(ed.chips) do
      b.picked = l.when.conds[b.cond] == true
      b:SetSelected(b.picked)
      ctx:UI().SetFill(b.now, P.LayoutTest(b.cond) and "success" or "textMuted")
      b.now:SetAlpha(P.LayoutTest(b.cond) and 1 or 0.35)
    end
    local text = Model.LayoutWhenText(l.when)
    if text == "" then
      ed.whenText:SetText("No chip picked: used only while you pick it with Use this layout now.")
    else
      local holds = Model.LayoutHolds(l.when, P.LayoutTest)
      ed.whenText:SetText("Used when " .. text .. (holds and "  ·  holds now" or "  ·  not now")
        .. (self:LayoutCombatOnly(l.id) and ". Used only in combat: sizes, places and what is shown can't change then, so those settings are off here." or ""))
    end
  end
  local role, from = ctx:PlayerRole()
  ed.role:SetValue(ctx:PickedRole() or "off")
  ed.roleHint:SetText(from == "group" and ("the group gives you " .. role .. ", which comes first; yours is used when it gives none")
    or "Classic has no specs: pick the role you play on this character. A role the group gives you comes first")

  -- In use outside the editor.
  ed.inUse:SetText("In use: " .. self:LayoutName(outside))
  ed.inUseWhy:SetText(why .. (outside ~= ed.layout and ("; the frames show " .. self:LayoutName(ed.layout) .. " while the editor is open") or ""))
  ed.autoBtn:SetEnabled(self.layoutState.forced ~= nil)
  ed.useBtn:SetEnabled(self.layoutState.forced ~= ed.layout)

  -- The part.
  local title = self:LayoutName(ed.layout) .. "  ·  " .. (SCOPE_TITLE[ed.scope] or ed.scope) .. "  ·  " .. (ed.partLabel or "")
  ed.title:SetText(title)
  ed.frameDrop:SetValue(ed.scope)
  ed.partDrop:SetValue(ed.part)
  ed.modeSeg:SetValue(ed.mode)
  for _, b in ipairs(ed.modeSeg.buttons) do
    if b.value == "own" and b.SetLabel then b:SetLabel(ed.scope == "party" and "Party" or "This frame") end
  end
  local note
  if isDefault then
    note = ed.mode == "all" and "Default, for every frame: the same settings as the settings page."
      or "Default, this frame's own settings."
  else
    local over = self:LayoutValues(ed.layout) or {}
    local changed = 0
    for _, key in ipairs(ed.partKeys or {}) do if over[key] ~= nil then changed = changed + 1 end end
    local total = 0
    for _ in pairs(over) do total = total + 1 end
    note = ("%s changes %d setting%s from Default (%d here). Rows marked \"applies after combat\" wait for combat to end when the layout switches in a fight.")
      :format(self:LayoutName(ed.layout), total, total == 1 and "" or "s", changed)
  end
  ed.note:SetText(note)
  ed.undoBtn:SetEnabled(#ed.undo > 0)
  if ed.page then ed.scroll:SetContentHeight(ed.page:GetHeight()) end
  -- The gallery's card for the look the frame wears in the layout and mode shown.
  if ed.part == "frame" then
    local current = self:EditorStore().Get(self:ScopedKey(ed.scope, ed.mode, "look"))
    for _, c in ipairs(ed.cards) do
      if c.SetSelected then c:SetSelected(c.value == current) end
    end
  end
  self:EditorOverlaysRefresh()
end

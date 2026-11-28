-- Keystone: the style popover. In mover mode (/ks move), clicking a panel that declares looks or quick options
-- (UI/Elements.lua) and has no onMoverClick of its own opens it, docked to the side of the screen away from the
-- element so the element stays in view while it changes (as the unit frames' frame settings are).
--
-- From the top: the look gallery (hover previews a look live on the element, leaving puts it back, a click uses it
-- with an Undo toast), the element's quick options (the same rows as the settings page, so dependencies, hints and
-- per-row Reset work), a collapsed Advanced section with the element's own media (empty: the theme's; rows of the
-- option page too, over the element's style: a font and texture pickers, Elements.AdvancedOptions), and at the foot
-- Undo (every change made here, newest first), Reset to theme (this element's look and Advanced) and Done.
-- A panel may add actions of its own (spec.actions: a pane's Bring forward, Duplicate, Delete): a row of buttons
-- above the gallery. They make their own Undo toasts, so their setting changes don't go on the popover's Undo.
-- A panel may add a section of its own above Settings (spec.editor: a pane's layers):
--   editor = { label = "Layers", build = function(parent) return frame end, refresh = function(frame) end }
-- build makes the section once per panel (its height is its own: the popover lays out again when it changes);
-- refresh runs whenever the popover refreshes (a setting changed, Undo). Its setting changes are Undo steps here.
-- A panel whose looks are starting points for its own settings (a pane's look fills its layers) adds:
--   edited = function() return true end   its settings were changed away from the look ("Custom"): no card is
--                                          selected, the hint says so, and the look in use can be picked again
--   onLook = function(look) end            the player picked a look (nil: Reset to theme); its setting changes
--                                          (putting the look's own values back) are part of that one Undo step,
--                                          here and in the toast
-- One popover at a time; it closes with the mover, and nothing in it runs in combat (the mover is never on then).
local _, ns = ...
local Theme, W, Elements, Feedback = ns.Theme, ns.Widgets, ns.Elements, ns.Feedback
local Pop = { pages = {}, advPages = {}, owners = {} }
ns.StylePopover = Pop

-- The popover's width, its tallest (beyond it scrolls) and its distance from the screen's edge.
local POP_W, MAX_H, EDGE = 420, 620, 24
local CARD_H, CARD_GAP = 30, 6
-- The foot's height (Undo, Reset to theme, Done); under a section header the gap to its content, and after a block
-- the gap to the next header; the gallery's hint line.
local FOOT_H, UNDER_HEADER, AFTER_BLOCK, HINT_H = 34, 4, 8, 14

local function panel(id) return ns.Layout.panels[id] end

-- Building (once) -------------------------------------------------------------------------------------------------
function Pop:Build()
  if self.frame then return self.frame end
  local f = W.Panel(UIParent, { name = "KeystoneStylePopover", title = "Style", width = POP_W, height = 400,
    strata = "DIALOG", closable = true, movable = true })
  f:Hide()
  f:EnableMouse(true)
  f:SetToplevel(true)
  self.frame = f
  local body = f.body

  -- The panel's own actions, a row of buttons that wraps.
  self.actionsRow = CreateFrame("Frame", nil, body)
  self.actionsRow:SetPoint("TOPLEFT")
  self.actionsRow:SetPoint("RIGHT", body, "RIGHT")
  self.actionsRow:SetHeight(1)
  self.actionButtons = {}

  -- Look gallery: a card per look the element offers.
  self.lookHeader = W.Section(body, "Look")
  self.lookHeader:SetPoint("TOPLEFT")
  self.lookHeader:SetPoint("RIGHT", body, "RIGHT")
  self.gallery = CreateFrame("Frame", nil, body)
  self.gallery:SetPoint("TOPLEFT", self.lookHeader, "BOTTOMLEFT", 0, -4)
  self.gallery:SetPoint("RIGHT", body, "RIGHT")
  self.cards = {}
  self.galleryHint = W.Text(body, "small", "textMuted")
  self.galleryHint:SetPoint("TOPLEFT", self.gallery, "BOTTOMLEFT", 0, -4)
  self.galleryHint:SetPoint("RIGHT", body, "RIGHT")
  self.galleryHint:SetJustifyH("LEFT")
  self.galleryHint:SetText("hover to preview on the element, click to use")

  -- The panel's own section, Settings, then Advanced, in a scroll area.
  self.scroll = W.Scroll(body)
  local content = self.scroll.content
  self.editorHeader = W.Section(content, "")
  self.editorHeader:SetPoint("TOPLEFT")
  self.editorHeader:SetPoint("RIGHT", content, "RIGHT", -8, 0)
  self.editorHolder = CreateFrame("Frame", nil, content)
  self.editorHolder:SetPoint("TOPLEFT", self.editorHeader, "BOTTOMLEFT", 0, -4)
  self.editorHolder:SetPoint("RIGHT", content, "RIGHT", -8, 0)
  self.editorHolder:SetHeight(1)
  self.editors = {}
  self.settingsHeader = W.Section(content, "Settings")
  self.settingsHeader:SetPoint("TOPLEFT")
  self.settingsHeader:SetPoint("RIGHT", content, "RIGHT", -8, 0)
  self.pageHolder = CreateFrame("Frame", nil, content)
  self.pageHolder:SetPoint("TOPLEFT", self.settingsHeader, "BOTTOMLEFT", 0, -4)
  self.pageHolder:SetPoint("RIGHT", content, "RIGHT", -8, 0)
  self.pageHolder:SetHeight(1)

  self.advanced = W.Expander(content, "Advanced", function(open)
    Pop.advancedOpen = open
    Pop:Layout()
  end)
  self.advanced:SetPoint("RIGHT", content, "RIGHT", -8, 0)
  -- The Advanced rows: an option page per panel (Pop:ShowAdvanced), placed here.
  self.advHolder = CreateFrame("Frame", nil, content)
  self.advHolder:SetPoint("RIGHT", content, "RIGHT", -8, 0)
  self.advHolder:SetHeight(1)

  -- Foot: Undo and Reset to theme on the left, Done on the right.
  self.undoBtn = W.Button(body, "Undo", "default", function() Pop:Undo() end)
  self.undoBtn:SetPoint("BOTTOMLEFT")
  self.resetBtn = W.Button(body, "Reset to theme", "default", function() Pop:ResetElement() end)
  self.resetBtn:SetPoint("LEFT", self.undoBtn, "RIGHT", 6, 0)
  W.Tip(self.resetBtn, "Reset to theme", "This element's look and Advanced choices go back to Match theme.")
  self.doneBtn = W.Button(body, "Done", "primary", function() Pop:Close() end)
  self.doneBtn:SetPoint("BOTTOMRIGHT")

  f:HookScript("OnHide", function() Pop:Closed() end)
  -- Closes with the mover (Done, Cancel, Escape, combat starting) and when the element's plugin goes off.
  ns.Bus:Listen(nil, "KS_MOVER_MODE", function(_, on) if not on then Pop:Close() end end)
  -- A plugin turned off: its pages and sections here go (made again, for its next enable, when it opens again).
  ns.Bus:Listen(nil, "KS_NODE_STATE", function(_, id, state)
    if state == "enabled" then return end
    if Pop.pluginId == id then Pop:Close() end
    Pop:DropPlugin(id)
  end)
  -- Undo for the quick options: what each setting held before a change made while the popover is open. Changes to
  -- the same setting one after another (a slider dragged, a color picked) are one step: the value before the first.
  ns.Bus:Listen(nil, "KS_SETTING_CHANGED", function(_, id, key)
    if not f:IsShown() or id ~= Pop.pluginId or Pop.undoing then return end
    local p = panel(Pop.id)
    if not p or not p.ctx then return end
    local last = Pop.undo[#Pop.undo]
    if not (last and last.kind == "setting" and last.key == key) then
      Pop.undo[#Pop.undo + 1] = { kind = "setting", key = key, value = Pop.shadow[key] }
    end
    Pop.shadow[key] = p.ctx:GetStored(key)
    Pop:QueueRefresh()
  end)
  ns.Bus:Listen(nil, "KS_THEME_CHANGED", function() if f:IsShown() then Pop:Layout() end end)
  return f
end

-- Opening and closing -----------------------------------------------------------------------------------------------
function Pop:IsShown() return self.frame ~= nil and self.frame:IsShown() end

-- Opens the popover for a panel (only in mover mode, out of combat).
function Pop:Open(id)
  if InCombatLockdown() or not ns.Layout.moving then return end
  local p = panel(id)
  if not p or not Elements.HasStyle(p.spec) then return end
  local f = self:Build()
  if f:IsShown() and self.id ~= id then
    Elements:Preview(self.id, nil)
  end
  self.id, self.pluginId = id, p.ctx and p.ctx.id or nil
  self.undo = {}
  self.shadow = p.ctx and p.ctx:CopyStored() or {}
  self.advancedOpen = false
  f:SetTitle(p.spec.title or id)
  self:BuildActions(p)
  self:BuildGallery(p)
  self:ShowEditor(p)
  self:ShowPage(p)
  -- Docked to the side of the screen away from the element.
  local cx = p.frame:GetCenter()
  local right = not cx or cx * p.frame:GetEffectiveScale() / UIParent:GetEffectiveScale() < UIParent:GetWidth() / 2
  f:ClearAllPoints()
  if right then f:SetPoint("RIGHT", UIParent, "RIGHT", -EDGE, 0) else f:SetPoint("LEFT", UIParent, "LEFT", EDGE, 0) end
  f:Show()
  self:Refresh()
end

function Pop:Close()
  if self.frame and self.frame:IsShown() then self.frame:Hide() end
end

-- However it closed: the element shows its own look again.
function Pop:Closed()
  if self.id then Elements:Preview(self.id, nil) end
  self.id, self.pluginId = nil, nil
end

-- Drops what the popover keeps for a panel (its settings page, its Advanced page, the plugin's own section): the
-- panel was forgotten (Layout:Forget, a deleted pane) or its plugin went off. Made again when it opens next.
function Pop:Drop(id)
  if self.id == id then self:Close() end
  local page, adv, editor = self.pages[id], self.advPages[id], self.editors and self.editors[id]
  if page then if page.Release then page:Release() else page:Hide() end end
  if adv then if adv.Release then adv:Release() else adv:Hide() end end
  if editor then editor:Hide() end
  self.pages[id], self.advPages[id], self.owners[id] = nil, nil, nil
  if self.editors then self.editors[id] = nil end
end

function Pop:DropPlugin(pluginId)
  local ids = {}
  for id, owner in pairs(self.owners) do if owner == pluginId then ids[#ids + 1] = id end end
  for _, id in ipairs(ids) do self:Drop(id) end
end

-- Actions ---------------------------------------------------------------------------------------------------------------
-- spec.actions = { { label, hint, run(id), enabled(id) -> bool }, ... }: buttons that wrap to as many rows as needed.
local ACTION_H, ACTION_GAP = 24, 6

function Pop:BuildActions(p)
  local actions = type(p.spec.actions) == "table" and p.spec.actions or {}
  self.actions = actions
  for _, b in ipairs(self.actionButtons) do b:Hide() end
  local width = self.actionsRow:GetWidth()
  if not width or width <= 0 then width = POP_W - 2 * Theme:M("pad") - 8 end
  local x, y = 0, 0
  for i, a in ipairs(actions) do
    local b = self.actionButtons[i]
    if not b then
      b = W.Button(self.actionsRow, "", "default", function(btn) Pop:RunAction(btn.action) end)
      self.actionButtons[i] = b
    end
    b.action = a
    b:SetLabel(a.label or "?")
    b:SetHeight(ACTION_H)
    W.Tip(b, a.label, a.hint)
    if x > 0 and x + b:GetWidth() > width then x, y = 0, y + ACTION_H + ACTION_GAP end
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", self.actionsRow, "TOPLEFT", x, -y)
    x = x + b:GetWidth() + ACTION_GAP
    b:Show()
  end
  self.actionsRow:SetHeight(#actions > 0 and (y + ACTION_H) or 1)
end

-- Runs a panel's action. Its setting changes are its own (it offers Undo in a toast), not the popover's Undo steps.
function Pop:RunAction(a)
  local id = self.id
  local p = id and panel(id)
  if not a or not p or InCombatLockdown() or type(a.run) ~= "function" then return end
  self.undoing = true
  ns.Guard:Try(p.ctx, "popover action", a.run, id)
  self.undoing = false
  if self:IsShown() and self.id == id then
    self.shadow = p.ctx and p.ctx:CopyStored() or {}
    self:Refresh()
  end
end

-- The gallery ---------------------------------------------------------------------------------------------------------
-- Cards wrap to as many rows as they need; each is a button with the look's name, selected when it is the look in use.
function Pop:BuildGallery(p)
  local offered = Elements:OfferedFor(self.id)
  self.offered = offered
  local hasLooks = type(p.spec.looks) == "table" and #p.spec.looks > 0
  self.hasLooks = hasLooks
  for _, c in ipairs(self.cards) do c:Hide() end
  if not hasLooks then return end
  local width = self.gallery:GetWidth()
  if not width or width <= 0 then width = POP_W - 2 * Theme:M("pad") - 8 end
  local x, y = 0, 0
  for i, look in ipairs(offered) do
    local c = self.cards[i]
    if not c then
      -- Ghost buttons, as the unit frames' look gallery has: the look in use is marked as selected.
      c = W.Button(self.gallery, "", "ghost", function(btn) Pop:PickLook(btn.lookKey) end)
      c:HookScript("OnEnter", function(btn) Pop:PreviewLook(btn.lookKey) end)
      c:HookScript("OnLeave", function() Pop:PreviewLook(nil) end)
      self.cards[i] = c
    end
    c.lookKey = look.key
    c.minWidth = 92
    c:SetLabel(look.label)
    c:SetHeight(CARD_H)
    W.Tip(c, look.label, look.hint or (look.key == Elements.THEME and "the theme's own look for this element" or nil))
    if x > 0 and x + c:GetWidth() > width then x, y = 0, y + CARD_H + CARD_GAP end
    c:ClearAllPoints()
    c:SetPoint("TOPLEFT", self.gallery, "TOPLEFT", x, -y)
    x = x + c:GetWidth() + CARD_GAP
    c:Show()
  end
  self.gallery:SetHeight(y + CARD_H)
end

function Pop:PreviewLook(key)
  if not self.id or InCombatLockdown() then return end
  Elements:Preview(self.id, key)
end

-- Whether the panel's settings were changed away from its look (spec.edited).
function Pop:Edited(p)
  if not p or type(p.spec.edited) ~= "function" then return false end
  local ok, yes = ns.Guard:Try(p.ctx, "edited", p.spec.edited)
  return ok and yes and true or false
end

-- Runs the panel's onLook(look) and returns the settings it changed, { { key, value before }, ... }, or nil.
function Pop:LookHook(p, look)
  if not p or not p.ctx or type(p.spec.onLook) ~= "function" then return nil end
  local before = p.ctx:CopyStored()
  self.undoing = true
  ns.Guard:Try(p.ctx, "onLook", p.spec.onLook, look)
  self.undoing = false
  local after = p.ctx:CopyStored()
  local changed = {}
  for k, v in pairs(before) do if after[k] ~= v then changed[#changed + 1] = { k, v } end end
  for k in pairs(after) do if before[k] == nil then changed[#changed + 1] = { k, nil } end end
  if self.shadow then self.shadow = after end
  return #changed > 0 and changed or nil
end

-- Puts back the settings a look's onLook changed (an Undo of that step).
function Pop:PutBack(id, settings)
  local p = panel(id)
  if not settings or not p or not p.ctx then return end
  self.undoing = true
  for _, kv in ipairs(settings) do p.ctx:Set(kv[1], kv[2]) end
  self.undoing = false
  if self.id == id and self.shadow then
    for _, kv in ipairs(settings) do self.shadow[kv[1]] = p.ctx:GetStored(kv[1]) end
  end
end

-- Uses a look: stored, drawn, an Undo toast and an Undo step here. The look in use is picked again only when the
-- panel's settings were changed away from it (spec.edited): its onLook puts the look's own values back.
function Pop:PickLook(key)
  local id = self.id
  if not id or InCombatLockdown() then return end
  local p = panel(id)
  local before = Elements:Entry(id)
  local now = Elements.With(before, "look", key)
  Elements.previews[id] = nil
  local same = (before and before.look) == (now and now.look)
  if same and not self:Edited(p) then
    Elements:Apply(id) -- the look in use: only the preview ends
    return
  end
  local settings = self:LookHook(p, now and now.look or nil)
  if same then Elements:Apply(id) else Elements:Set(id, now) end
  self.undo[#self.undo + 1] = { kind = "element", entry = before, settings = settings }
  local label = Elements.THEME_LABEL
  for _, l in ipairs(self.offered or {}) do if l.key == key then label = l.label end end
  local title = (p and p.spec.title) or id
  Feedback:Toast({ text = title .. ": " .. label, kind = "success", action = { label = "Undo", fn = function()
    if InCombatLockdown() then return end
    Elements:Set(id, before)
    Pop:PutBack(id, settings)
    if Pop.id == id then Pop:Refresh() end
  end } })
  self:Refresh()
end

-- Advanced: one of the element's own media (nil: the theme's).
function Pop:SetAdvanced(field, name)
  local id = self.id
  if not id or InCombatLockdown() then return end
  local before = Elements:Entry(id)
  Elements:Set(id, Elements.With(before, field, name))
  self.undo[#self.undo + 1] = { kind = "element", entry = before }
  self:Refresh()
end

-- This element's look and Advanced choices back to the theme's, with an Undo toast (its quick options keep their
-- values: each row has its own Reset).
function Pop:ResetElement()
  local id = self.id
  if not id or InCombatLockdown() then return end
  local p = panel(id)
  local before = Elements:Entry(id)
  if not before and not self:Edited(p) then return end
  local settings = self:LookHook(p, nil)
  Elements:Set(id, nil)
  self.undo[#self.undo + 1] = { kind = "element", entry = before, settings = settings }
  local title = (p and p.spec.title) or id
  Feedback:Toast({ text = title .. ": back to Match theme", kind = "info", action = { label = "Undo", fn = function()
    if InCombatLockdown() then return end
    Elements:Set(id, before)
    Pop:PutBack(id, settings)
    if Pop.id == id then Pop:Refresh() end
  end } })
  self:Refresh()
end

-- Takes back the newest change made in the popover.
function Pop:Undo()
  local last = self.undo and table.remove(self.undo)
  if not last or InCombatLockdown() then return end
  if last.kind == "element" then
    Elements:Set(self.id, last.entry)
    self:PutBack(self.id, last.settings)
  else
    local p = panel(self.id)
    if p and p.ctx then
      self.undoing = true
      p.ctx:Set(last.key, last.value)
      self.undoing = false
      self.shadow[last.key] = p.ctx:GetStored(last.key)
    end
  end
  self:Refresh()
end

-- The panel's own section (spec.editor), made once per panel and kept ------------------------------------------------
function Pop:ShowEditor(p)
  for _, e in pairs(self.editors) do e:Hide() end
  self.editor, self.editorSpec = nil, nil
  local spec = type(p.spec.editor) == "table" and p.spec.editor or nil
  if not spec or type(spec.build) ~= "function" then return end
  local e = self.editors[self.id]
  if not e then
    local ok, made = ns.Guard:Try(p.ctx, "popover editor", spec.build, self.editorHolder)
    if not ok or type(made) ~= "table" then return end
    e = made
    self.editors[self.id] = e
    self.owners[self.id] = self.pluginId
    e:HookScript("OnSizeChanged", function(fr) if Pop.editor == fr then Pop:Layout() end end)
  end
  e:SetParent(self.editorHolder)
  e:ClearAllPoints()
  e:SetPoint("TOPLEFT")
  e:SetPoint("RIGHT")
  e:Show()
  self.editor, self.editorSpec = e, spec
  self.editorHeader:SetText(spec.label or "")
end

-- Settings and Advanced -------------------------------------------------------------------------------------------------
-- The quick options as a page of the plugin's own rows, made once per panel and kept.
function Pop:ShowPage(p)
  for _, page in pairs(self.pages) do page:Hide() end
  self.page = nil
  local keys = type(p.spec.quick) == "table" and p.spec.quick or {}
  if #keys > 0 and p.ctx then
    local page = self.pages[self.id]
    if not page then
      page = p.ctx:OptionList(self.pageHolder, keys)
      self.pages[self.id] = page
      self.owners[self.id] = self.pluginId
      page:HookScript("OnSizeChanged", function(pg) if Pop.page == pg then Pop:Layout() end end)
    end
    page:SetParent(self.pageHolder)
    page:ClearAllPoints()
    page:SetPoint("TOPLEFT")
    page:SetPoint("RIGHT")
    page:Show()
    page:Refresh()
    self.page = page
  end
  self.fields = Elements:Fields(self.id)
  self:ShowAdvanced(p)
end

-- The Advanced rows as an option page over the element's style (made once per panel and kept): a row's value is the
-- element's Advanced choice, its Reset gives the field back to the theme, and each change is an Undo step here.
-- They are host options, so the page belongs to no plugin ("keystone.style").
local STYLE_PAGE = "keystone.style"
function Pop:ShowAdvanced(p)
  for _, page in pairs(self.advPages) do page:Hide() end
  self.advPage = nil
  if #self.fields == 0 then return end
  local id = self.id
  local page = self.advPages[id]
  if not page then
    local function chosen(key)
      local e = Elements:Entry(id)
      return e and e.advanced and e.advanced[key] or nil
    end
    local store = {
      Get = chosen,
      Set = function(key, value)
        if Pop.id ~= id then return false, "the popover is on another element" end
        Pop:SetAdvanced(key, value)
        return true
      end,
      IsInherited = function(key) return chosen(key) == nil end,
      InheritLabel = function() return "theme default" end,
    }
    page = ns.OptionsGen:List(self.advHolder, STYLE_PAGE, Elements.AdvancedOptions(self.fields, p.spec.advancedArt == true), store)
    page:HookScript("OnSizeChanged", function(pg) if Pop.advPage == pg then Pop:Layout() end end)
    self.advPages[id] = page
    self.owners[id] = self.pluginId
  end
  page:SetParent(self.advHolder)
  page:ClearAllPoints()
  page:SetPoint("TOPLEFT")
  page:SetPoint("RIGHT")
  page:Show()
  page:Refresh()
  self.advPage = page
end

-- Places everything for what this element has, and sizes the popover to it (up to MAX_H; beyond, it scrolls).
function Pop:Layout()
  local f = self.frame
  if not f or not self.id then return end
  local body = f.body
  local hasActions = self.actions ~= nil and #self.actions > 0
  self.actionsRow:SetShown(hasActions)
  local top = hasActions and (self.actionsRow:GetHeight() + 10) or 0
  self.lookHeader:ClearAllPoints()
  self.lookHeader:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -top)
  self.lookHeader:SetPoint("RIGHT", body, "RIGHT")
  self.lookHeader:SetShown(self.hasLooks)
  self.gallery:SetShown(self.hasLooks)
  self.galleryHint:SetShown(self.hasLooks)
  if self.hasLooks then top = top + W.SECTION_H + UNDER_HEADER + self.gallery:GetHeight() + UNDER_HEADER + HINT_H + 10 end
  self.scroll:ClearAllPoints()
  self.scroll:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -top)
  self.scroll:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, FOOT_H)

  local y = 0
  local hasEditor = self.editor ~= nil
  self.editorHeader:SetShown(hasEditor)
  self.editorHolder:SetShown(hasEditor)
  if hasEditor then
    local h = self.editor:GetHeight()
    self.editorHolder:SetHeight(math.max(1, h))
    y = W.SECTION_H + UNDER_HEADER + h + AFTER_BLOCK
  end
  local hasPage = self.page ~= nil
  self.settingsHeader:SetShown(hasPage)
  self.pageHolder:SetShown(hasPage)
  self.settingsHeader:ClearAllPoints()
  self.settingsHeader:SetPoint("TOPLEFT", self.scroll.content, "TOPLEFT", 0, -y)
  self.settingsHeader:SetPoint("RIGHT", self.scroll.content, "RIGHT", -8, 0)
  if hasPage then
    local h = self.page:GetHeight()
    self.pageHolder:SetHeight(math.max(1, h))
    y = y + W.SECTION_H + UNDER_HEADER + h + AFTER_BLOCK
  end
  local fields = self.fields or {}
  self.advanced:SetShown(#fields > 0)
  self.advHolder:Hide()
  if #fields > 0 then
    self.advanced:ClearAllPoints()
    self.advanced:SetPoint("TOPLEFT", self.scroll.content, "TOPLEFT", 0, -y)
    self.advanced:SetPoint("RIGHT", self.scroll.content, "RIGHT", -8, 0)
    self.advanced:SetExpanded(self.advancedOpen)
    local n = Elements.Count(Elements:Entry(self.id), fields) - ((Elements:Entry(self.id) or {}).look and 1 or 0)
    self.advanced:SetHint(not self.advancedOpen and n > 0 and (n .. " changed") or "")
    y = y + W.SECTION_H + AFTER_BLOCK
    if self.advancedOpen and self.advPage then
      local h = self.advPage:GetHeight()
      self.advHolder:ClearAllPoints()
      self.advHolder:SetPoint("TOPLEFT", self.scroll.content, "TOPLEFT", 0, -y)
      self.advHolder:SetPoint("RIGHT", self.scroll.content, "RIGHT", -8, 0)
      self.advHolder:SetHeight(math.max(1, h))
      self.advHolder:Show()
      y = y + h + AFTER_BLOCK
    end
  end
  local chrome = f:GetHeight() - body:GetHeight()
  local want = chrome + top + y + FOOT_H + AFTER_BLOCK
  f:SetHeight(math.min(MAX_H, math.max(160, want), UIParent:GetHeight() - 120))
  self.scroll:SetContentHeight(y)
end

-- A refresh on the next frame, once however many settings changed in this one.
function Pop:QueueRefresh()
  if self.queued then return end
  self.queued = true
  ns.OptionsGen.NextFrame(function()
    Pop.queued = false
    Pop:Refresh()
  end)
end

-- The cards' selection, the Advanced choices, the buttons' states, the layout.
function Pop:Refresh()
  if not self:IsShown() or not self.id then return end
  local entry = Elements:Entry(self.id)
  local current = Elements.Effective(self.offered, entry and entry.look) or Elements.THEME
  local p = panel(self.id)
  local edited = self:Edited(p)
  local label = Elements.THEME_LABEL
  for _, l in ipairs(self.offered or {}) do if l.key == current then label = l.label end end
  for _, c in ipairs(self.cards) do
    if c:IsShown() then c:SetSelected(not edited and c.lookKey == current) end
  end
  self.galleryHint:SetText(edited and ("Custom (from " .. label .. "): click a look to start over")
    or "hover to preview on the element, click to use")
  if self.advPage then self.advPage:Refresh() end
  if self.editor and type(self.editorSpec.refresh) == "function" then
    ns.Guard:Try(p and p.ctx, "popover editor", self.editorSpec.refresh, self.editor)
  end
  self.undoBtn:SetEnabled(#self.undo > 0)
  self.resetBtn:SetEnabled(entry ~= nil or edited)
  for _, b in ipairs(self.actionButtons) do
    local a = b.action
    if b:IsShown() and a then
      local on = true
      if type(a.enabled) == "function" then
        local ok, yes = pcall(a.enabled, self.id)
        on = not ok or yes and true or false
      end
      b:SetEnabled(on)
    end
  end
  -- A row may depend on the look in use (a setting only one look has): its state follows the look.
  if self.page then self.page:Refresh() end
  self:Layout()
end

-- Keystone: the style popover. In mover mode (/ks move), clicking a panel that declares looks or quick options
-- (UI/Elements.lua) and has no onMoverClick of its own opens it, docked to the side of the screen away from the
-- element so the element stays in view while it changes (as the unit frames' frame settings are).
--
-- From the top: the look gallery (hover previews a look live on the element, leaving puts it back, a click uses it
-- with an Undo toast), the element's quick options (the same rows as the settings page, so dependencies, hints and
-- per-row Reset work), a collapsed Advanced section with the element's own media (empty: the theme's), and at the
-- foot Undo (every change made here, newest first), Reset to theme (this element's look and Advanced) and Done.
-- One popover at a time; it closes with the mover, and nothing in it runs in combat (the mover is never on then).
local _, ns = ...
local Theme, W, Elements, Feedback = ns.Theme, ns.Widgets, ns.Elements, ns.Feedback
local Pop = { pages = {} }
ns.StylePopover = Pop

local POP_W, MAX_H, EDGE = 420, 620, 24
local CARD_H, CARD_GAP = 30, 6
local FOOT_H = 34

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

  -- Settings, then Advanced, in a scroll area.
  self.scroll = W.Scroll(body)
  local content = self.scroll.content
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
  self.advRows = {}
  for _, field in ipairs(Elements.ADVANCED) do
    local r = CreateFrame("Frame", nil, content)
    r:SetPoint("RIGHT", content, "RIGHT", -8, 0)
    local label = W.Text(r, "body", "text2")
    label:SetPoint("LEFT", 0, 0)
    label:SetText(Elements.ADVANCED_LABELS[field])
    local d = W.Dropdown(r, function()
      local items = { { value = "", text = "Theme default" } }
      for _, name in ipairs(ns.Media:List(field)) do items[#items + 1] = { value = name, text = name } end
      return items
    end, function(v) Pop:SetAdvanced(field, v ~= "" and v or nil) end)
    d:SetWidth(220)
    d:SetPoint("LEFT", 150, 0)
    r.control, r.field = d, field
    self.advRows[field] = r
  end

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
  ns.Bus:Listen(nil, "KS_NODE_STATE", function(_, id, state)
    if state ~= "enabled" and Pop.pluginId == id then Pop:Close() end
  end)
  -- Undo for the quick options: what each setting held before a change made while the popover is open.
  ns.Bus:Listen(nil, "KS_SETTING_CHANGED", function(_, id, key)
    if not f:IsShown() or id ~= Pop.pluginId or Pop.undoing then return end
    local p = panel(Pop.id)
    if not p or not p.ctx then return end
    Pop.undo[#Pop.undo + 1] = { kind = "setting", key = key, value = Pop.shadow[key] }
    Pop.shadow[key] = p.ctx:GetStored(key)
    Pop:Refresh()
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
  self:BuildGallery(p)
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

-- Uses a look: stored, drawn, an Undo toast and an Undo step here.
function Pop:PickLook(key)
  local id = self.id
  if not id or InCombatLockdown() then return end
  local before = Elements:Entry(id)
  local now = Elements.With(before, "look", key)
  Elements.previews[id] = nil
  if (before and before.look) == (now and now.look) then
    Elements:Apply(id) -- the look in use: only the preview ends
    return
  end
  Elements:Set(id, now)
  self.undo[#self.undo + 1] = { kind = "element", entry = before }
  local label = Elements.THEME_LABEL
  for _, l in ipairs(self.offered or {}) do if l.key == key then label = l.label end end
  local title = (panel(id) and panel(id).spec.title) or id
  Feedback:Toast({ text = title .. ": " .. label, kind = "success", action = { label = "Undo", fn = function()
    if InCombatLockdown() then return end
    Elements:Set(id, before)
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
  local before = Elements:Entry(id)
  if not before then return end
  Elements:Set(id, nil)
  self.undo[#self.undo + 1] = { kind = "element", entry = before }
  local title = (panel(id) and panel(id).spec.title) or id
  Feedback:Toast({ text = title .. ": back to Match theme", kind = "info", action = { label = "Undo", fn = function()
    if InCombatLockdown() then return end
    Elements:Set(id, before)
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
end

-- Places everything for what this element has, and sizes the popover to it (up to MAX_H; beyond, it scrolls).
function Pop:Layout()
  local f = self.frame
  if not f or not self.id then return end
  local body = f.body
  local rowH = Theme:M("row")
  self.lookHeader:SetShown(self.hasLooks)
  self.gallery:SetShown(self.hasLooks)
  self.galleryHint:SetShown(self.hasLooks)
  local top = 0
  if self.hasLooks then top = 26 + 4 + self.gallery:GetHeight() + 4 + 14 + 10 end
  self.scroll:ClearAllPoints()
  self.scroll:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -top)
  self.scroll:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, FOOT_H)

  local y = 0
  local hasPage = self.page ~= nil
  self.settingsHeader:SetShown(hasPage)
  self.pageHolder:SetShown(hasPage)
  if hasPage then
    local h = self.page:GetHeight()
    self.pageHolder:SetHeight(math.max(1, h))
    y = 26 + 4 + h + 8
  end
  local fields = self.fields or {}
  self.advanced:SetShown(#fields > 0)
  for _, r in pairs(self.advRows) do r:Hide() end
  if #fields > 0 then
    self.advanced:ClearAllPoints()
    self.advanced:SetPoint("TOPLEFT", self.scroll.content, "TOPLEFT", 0, -y)
    self.advanced:SetPoint("RIGHT", self.scroll.content, "RIGHT", -8, 0)
    self.advanced:SetExpanded(self.advancedOpen)
    local n = Elements.Count(Elements:Entry(self.id), fields) - ((Elements:Entry(self.id) or {}).look and 1 or 0)
    self.advanced:SetHint(not self.advancedOpen and n > 0 and (n .. " changed") or "")
    y = y + 34
    if self.advancedOpen then
      for _, field in ipairs(fields) do
        local r = self.advRows[field]
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", self.scroll.content, "TOPLEFT", 0, -y)
        r:SetPoint("RIGHT", self.scroll.content, "RIGHT", -8, 0)
        r:SetHeight(rowH + 6)
        r:Show()
        y = y + rowH + 12
      end
    end
  end
  local chrome = f:GetHeight() - body:GetHeight()
  local want = chrome + top + y + FOOT_H + 8
  f:SetHeight(math.min(MAX_H, math.max(160, want), UIParent:GetHeight() - 120))
  self.scroll:SetContentHeight(y)
end

-- The cards' selection, the Advanced choices, the buttons' states, the layout.
function Pop:Refresh()
  if not self:IsShown() or not self.id then return end
  local entry = Elements:Entry(self.id)
  local current = Elements.Effective(self.offered, entry and entry.look) or Elements.THEME
  for _, c in ipairs(self.cards) do
    if c:IsShown() then c:SetSelected(c.lookKey == current) end
  end
  for field, r in pairs(self.advRows) do
    r.control:SetValue(entry and entry.advanced and entry.advanced[field] or "")
  end
  self.undoBtn:SetEnabled(#self.undo > 0)
  self.resetBtn:SetEnabled(entry ~= nil)
  -- A row may depend on the look in use (a setting only one look has): its state follows the look.
  if self.page then self.page:Refresh() end
  self:Layout()
end

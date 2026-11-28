-- Keystone Chat: the panel (docs/CHAT.md §3, §5, §6). A header with the views and their counts, the restriction
-- mark and the filter; under it the Channels view's channel and tag filters; the lines, newest at the bottom, in
-- rows as tall as their text; a bar counting the folded channels; a pill counting new lines while you read back.
-- The Whispers view has the conversations on its left. Lines are drawn at most once a frame, from the model.
local _, C = ...
local K = LibStub("Keystone-1.0")
local P, M = C.Plugin, C.Model
local F = K.Format

local HEADER_H, ROW_H, PAD = 20, 18, 4
C.HEADER_H = HEADER_H
local LINE_H = { compact = 17, cozy = 21 }
local GAP = { compact = 0, cozy = 3 }
local CONV_W = 132
local WHEEL_STEP = 3
local DOT_ICON = "|TInterface\\COMMON\\Indicator-Yellow:9:9|t"
local NEW_ICON = "|TInterface\\COMMON\\Indicator-Gray:9:9|t"
local MORE = "\194\187" -- »

local LOOKS = {
  { key = "blizzard", label = "Blizzard", hint = "the chat window's dark shade and the game's font, outlined" },
  { key = "bronze", label = "Bronze", hint = "WoW: Forever's action-bar style: bronze edge, dark inside" },
  { key = "minimal", label = "Minimal", hint = "no background; the header shows under the mouse" },
}
local QUICK = { "density", "msgSize", "textColor", "time", "classIcons", "linkIcons" }

-- Every font string starts with the game's small font: the client refuses text on one without a font.
local function fs(parent, layer)
  local s = parent:CreateFontString(nil, layer or "OVERLAY", "GameFontHighlightSmall")
  s:SetWordWrap(false)
  return s
end
C.FontString = fs

local function button(parent, onClick)
  local b = CreateFrame("Button", nil, parent)
  b:RegisterForClicks("AnyUp")
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  b.text = fs(b)
  b.text:SetPoint("CENTER")
  if onClick then b:SetScript("OnClick", onClick) end
  return b
end

-- Building ------------------------------------------------------------------------------------------------------
function P:Build(f)
  local root = CreateFrame("Frame", nil, f)
  root:SetAllPoints()
  self.frame, self.root = f, root
  local W = self.ctx:UI()
  root:SetScript("OnSizeChanged", function() P:Layout() end)
  root.shade = root:CreateTexture(nil, "BACKGROUND", nil, -6)
  root.shade:SetAllPoints()
  root.shade:Hide()
  root.bronze = W.BronzeBox(root, { parent = root })
  root.bronze:SetShown(false)

  local header = CreateFrame("Frame", nil, root)
  header:SetHeight(HEADER_H)
  header.bg = header:CreateTexture(nil, "BACKGROUND") -- only outside the box (Tabs place: Above, Below)
  header.bg:SetAllPoints()
  root.header = header
  header.views = {} -- a pool: DrawHeader gives each the view it shows (b.view)
  -- + adds a tab of the player's own; » lists the tabs the header has no room for.
  header.add = button(header, function() P:OpenTabEditor() end)
  header.add.text:SetText("+")
  header.add:SetScript("OnEnter", function(btn)
    local tip = P.ctx:Tooltip(btn)
    tip:Title("New tab")
    tip:Line("a tab with the chats and channels you pick", "hint", true)
    tip:Hint("LeftButton", nil, "Make one")
    tip:Show()
  end)
  header.add:SetScript("OnLeave", function(btn) P.ctx:HideTooltip(btn) end)
  header.more = button(header, function(btn) P:MoreMenu(btn) end)
  header.more:SetScript("OnEnter", function(btn)
    local tip = P.ctx:Tooltip(btn)
    tip:Title("More tabs")
    tip:Line("the tabs there's no room for in the header", "hint", true)
    tip:Show()
  end)
  header.more:SetScript("OnLeave", function(btn) P.ctx:HideTooltip(btn) end)
  header.lock = CreateFrame("Frame", nil, header)
  header.lock.bg = header.lock:CreateTexture(nil, "BACKGROUND")
  header.lock.bg:SetAllPoints()
  header.lock.text = fs(header.lock)
  header.lock.text:SetPoint("CENTER")
  header.lock.text:SetText("Restricted")
  header.lock:EnableMouse(true)
  header.lock:SetScript("OnEnter", function(l) P:LockTooltip(l) end)
  header.lock:SetScript("OnLeave", function(l) P.ctx:HideTooltip(l) end)
  header.find = button(header, function() P:ToggleFilter() end)
  header.find.text:SetText("|TInterface\\Common\\UI-Searchbox-Icon:12:12|t")
  header.find:SetScript("OnEnter", function(btn)
    local tip = P.ctx:Tooltip(btn)
    tip:Title("Filter")
    tip:Line("narrows this view to lines with a name or words", "hint", true)
    tip:Show()
  end)
  header.find:SetScript("OnLeave", function(btn) P.ctx:HideTooltip(btn) end)

  -- The filter box (our own edit box; the game's input box is never written to).
  local filter = CreateFrame("EditBox", nil, root)
  filter:SetFontObject(GameFontHighlightSmall)
  filter:SetAutoFocus(false)
  filter:SetTextInsets(6, 6, 0, 0)
  filter.bg = filter:CreateTexture(nil, "BACKGROUND")
  filter.bg:SetAllPoints()
  filter.note = fs(filter)
  filter.note:SetPoint("RIGHT", filter, "RIGHT", -6, 0)
  filter:SetScript("OnTextChanged", function(box)
    local text = box:GetText() or ""
    P.filter = text ~= "" and text:lower() or nil
    P.offset = 0
    P:Redraw()
  end)
  filter:SetScript("OnEscapePressed", function() P:ToggleFilter(false) end)
  filter:SetScript("OnEnterPressed", function(box) box:ClearFocus() end)
  filter:Hide()
  root.filter = filter

  root.subs = CreateFrame("Frame", nil, root)
  root.subs:SetHeight(ROW_H - 2)
  root.subs.buttons = {}

  local body = CreateFrame("Frame", nil, root)
  root.body = body
  body:EnableMouse(true)
  body:EnableMouseWheel(true)
  body:SetScript("OnMouseWheel", function(_, delta) P:Scroll(delta) end)
  body:SetScript("OnMouseUp", function(_, mouse) if mouse == "RightButton" then P.ctx:OpenSettings() end end)
  local list = CreateFrame("Frame", nil, body)
  list:SetClipsChildren(true)
  root.list = list
  self.rows = {}

  local convs = CreateFrame("Frame", nil, body)
  convs.bg = convs:CreateTexture(nil, "BACKGROUND")
  convs.bg:SetAllPoints()
  convs.buttons = {}
  convs.note = fs(convs)
  convs.note:SetWordWrap(true)
  convs.note:SetJustifyH("LEFT")
  convs.reply = button(convs, function() P:Reply(P.conv) end)
  convs:Hide()
  root.convs = convs

  local fold = button(root, function() P:SetView("channels") end)
  fold.text:ClearAllPoints()
  fold.text:SetPoint("LEFT", fold, "LEFT", 10, 0)
  fold.text:SetPoint("RIGHT", fold, "RIGHT", -6, 0)
  fold.text:SetJustifyH("LEFT")
  fold.stripe = fold:CreateTexture(nil, "ARTWORK")
  fold.stripe:SetWidth(3)
  fold.stripe:SetPoint("TOPLEFT", fold, "TOPLEFT", 1, -3)
  fold.stripe:SetPoint("BOTTOMLEFT", fold, "BOTTOMLEFT", 1, 3)
  fold:SetScript("OnEnter", function(btn)
    local tip = P.ctx:Tooltip(btn)
    tip:Title("Channels, quiet")
    tip:Line("while you're in a group, public channels are counted here so they don't push your group's lines away", "hint", true)
    tip:Hint("LeftButton", nil, "Open Channels")
    tip:Show()
  end)
  fold:SetScript("OnLeave", function(btn) P.ctx:HideTooltip(btn) end)
  fold:Hide()
  root.fold = fold

  local pill = button(body, function() P:Resume() end)
  pill:SetHeight(16)
  pill:SetFrameLevel(body:GetFrameLevel() + 8)
  pill:Hide()
  root.pill = pill

  local driver = CreateFrame("Frame", nil, root)
  driver:Hide()
  driver:SetScript("OnUpdate", function(d)
    d:Hide()
    P:Draw()
  end)
  self.driver = driver
end

function P:BuildPanel(ctx)
  self.offset, self.newCount = 0, 0
  self.items = {}
  ctx:Panel(C.PANEL, {
    title = "Chat", chrome = "bare", resizable = true, minSize = { 240, 90 }, maxSize = { 1400, 1000 },
    default = { point = "BOTTOMLEFT", x = 20, y = 44, w = 460, h = 220 },
    visibility = ctx:Get("visibility"), fade = { idleAlpha = ctx:Get("idleAlpha"), delay = 4 },
    build = function(f) if not P.root then P:Build(f) end end,
    onResize = function() P:Layout() end,
    looks = LOOKS, quick = QUICK, advanced = { "font", "background", "border" }, advancedArt = true,
    applyLook = function(_, look, advanced) P:SetLook(look, advanced) end,
  })
  ctx:ApplyPanelVisibility(C.PANEL)
  ctx:Ticker(1, function() P:Tick() end)
  ctx:Listen("KS_MOVER_MODE", function(_, on) if on and #P.state.lines == 0 then P:SampleStart() end end)
  self:Layout()
end

-- Looks ---------------------------------------------------------------------------------------------------------
function P:SetLook(look, advanced)
  self.look, self.advanced = look, advanced or {}
  local root = self.root
  if not root then return end
  self.ctx:UI().SetShell(self.frame, { frameless = look ~= nil, background = self.advanced.background,
    border = self.advanced.border })
  root.shade:SetShown(look == "blizzard")
  if look == "blizzard" then root.shade:SetColorTexture(0, 0, 0, 0.4) end
  root.bronze:SetShown(look == "bronze")
  self:Layout()
end

-- Layout --------------------------------------------------------------------------------------------------------
function P:Layout()
  local root = self.root
  if not root then return end
  local o = self.opts
  local Theme = self.ctx:Theme()
  local size = self.ctx:Get("msgSize") or 13
  self.textH = size
  self.lineH = math.max(LINE_H[o.density] or 17, size + 5)
  self.gap = GAP[o.density] or 0
  self.fontVersion = (self.fontVersion or 0) + 1
  self.inset = self.look == "bronze" and PAD + 3 or PAD
  local over = self.look ~= nil
  local header = root.header
  self.headerFont = { role = "small", size = 11, over = over }
  for _, b in ipairs(header.views) do Theme:ApplyText(self.headerFont, b.text) end
  Theme:ApplyText(self.headerFont, header.add.text, header.more.text)
  Theme:ApplyText({ role = "small", size = 10, over = over }, header.lock.text, header.find.text, root.fold.text,
    root.pill.text, root.convs.note, root.convs.reply.text)
  root.filter:SetFontObject(GameFontHighlightSmall)
  Theme:ApplyText({ role = "small", size = 10, over = over }, root.filter.note)
  if self.inputs and next(self.inputs) then self:PlaceInput() end -- the inset may have changed with the look
  self:Restyle()
end

function P:Restyle()
  if not self.ctx then return end
  self:ReadColors()
  self.styleVersion = (self.styleVersion or 0) + 1
  self:Redraw()
end

function P:Redraw()
  if self.driver then self.driver:Show() end
end

-- Views ---------------------------------------------------------------------------------------------------------
function P:View()
  local db = self.ctx.db or {}
  local view = db.view or "all"
  if not self:ViewOn(view) then view = "all" end
  return view
end

-- Whether a view can be open: All always; a built-in one when its toggle is on (Guild while you're in a guild);
-- a tab of yours while it exists.
function P:ViewOn(view)
  if view == "all" then return true end
  if M.tabs[view] then return true end
  if not self.opts.views[view] then return false end
  if view == "guild" then return self:InGuild() end
  return true
end

function P:InGuild()
  return K.SafeCall(IsInGuild) == true
end

function P:SetView(view)
  local db = self.ctx.db
  self.newAt[view] = self.lastRead[view] or 0
  if db then db.view = view end
  self.sub = "all"
  self.offset, self.newCount = 0, 0
  self:Redraw()
end

function P:InGroup()
  if K.SafeCall(IsInGroup) or K.SafeCall(IsInRaid) then return true end
  local inside = K.SafeCall(IsInInstance)
  return inside == true
end

local function hasMention(state)
  for i = #state.lines, 1, -1 do if state.lines[i].mention then return true end end
  return false
end

-- The views the header shows, in order: the built-in ones, your tabs, then Mentions while there are any.
function P:HeaderViews(mentions)
  local out = {}
  for _, v in ipairs(M.VIEWS) do
    if v ~= "mentions" and self:ViewOn(v) then out[#out + 1] = v end
  end
  for _, tab in ipairs(self.tabStore and self.tabStore.list or {}) do out[#out + 1] = "tab:" .. tab.id end
  if mentions and self:ViewOn("mentions") then out[#out + 1] = "mentions" end
  return out
end

function P:ViewButton(i)
  local header = self.root.header
  local b = header.views[i]
  if not b then
    b = button(header, function(btn, mouse) P:ViewClick(btn, mouse) end)
    b:SetScript("OnEnter", function(btn) P:ViewTooltip(btn) end)
    b:SetScript("OnLeave", function(btn) P.ctx:HideTooltip(btn) end)
    header.views[i] = b
    if self.headerFont then self.ctx:Theme():ApplyText(self.headerFont, b.text) end
  end
  return b
end

function P:ViewClick(b, mouse)
  if mouse == "RightButton" then self:TabMenu(b) else self:SetView(b.view) end
end

-- A tab's right-click menu: mute its alerts; for a tab of yours, change or remove it; for a built-in one, settings.
function P:TabMenu(b)
  local v = b.view
  local tab = M.tabs[v]
  local items = {}
  if tab then items[#items + 1] = { value = "edit", text = "Change the tab" } end
  items[#items + 1] = { value = "mute", text = self:Muted(v) and "Show its alerts again" or "Mute its alerts" }
  if tab then
    items[#items + 1] = { value = "remove", text = "Remove the tab" }
  else
    items[#items + 1] = { value = "settings", text = "Settings" }
  end
  self.ctx:UI().OpenMenu(b, items, nil, function(item)
    if item.value == "edit" then P:OpenTabEditor(tab)
    elseif item.value == "mute" then P:SetMuted(v, not P:Muted(v))
    elseif item.value == "remove" then P:RemoveTab(tab.id)
    else P.ctx:OpenSettings() end
  end)
end

-- A muted tab shows no count or badge (ctx.db.muted, by view id).
function P:Muted(view)
  local db = self.ctx.db
  return db ~= nil and type(db.muted) == "table" and db.muted[view] == true
end

function P:SetMuted(view, on)
  local db = self.ctx.db
  if not db then return end
  if type(db.muted) ~= "table" then db.muted = {} end
  db.muted[view] = on and true or nil
  self:Redraw()
end

-- A view's label with what's new in it (Tab alerts: a count and the yellow dot for a whisper or a mention, or a
-- dot alone, or nothing); none on the open view or a muted one. Returns the label and whether it has the yellow dot.
function P:ViewText(v, view)
  local label = M.ViewLabel(v)
  local style = self.opts.tabAlerts or "count"
  if v == view or style == "off" or self:Muted(v) then return label, false end
  local n, dot = M.Unread(self.state, v, self.lastRead[v])
  if style == "count" then
    if n > 0 then label = label .. " " .. F.Color(self.colors.muted, n > 99 and "99+" or tostring(n)) end
    if dot then label = label .. " " .. DOT_ICON end
  elseif n > 0 then
    label = label .. " " .. (dot and DOT_ICON or NEW_ICON)
  end
  return label, dot
end

-- Tabs place: Top or Bottom inside the box, or Above or Below it.
function P:TabsPlace()
  local place = self.opts.tabsPlace
  if place == "bottom" or place == "above" or place == "below" then return place end
  return "top"
end

-- Puts the tab row where Tabs place says. Inside at the foot, an input box inside stays under it (room); outside,
-- the row gets a background of its own, since nothing of the chat's is behind it.
function P:PlaceHeader(place, inset, room)
  local root = self.root
  local header = root.header
  header:ClearAllPoints()
  if place == "above" then
    header:SetPoint("BOTTOMLEFT", root, "TOPLEFT", 0, 2)
    header:SetPoint("BOTTOMRIGHT", root, "TOPRIGHT", 0, 2)
  elseif place == "below" then
    header:SetPoint("TOPLEFT", root, "BOTTOMLEFT", 0, -2)
    header:SetPoint("TOPRIGHT", root, "BOTTOMRIGHT", 0, -2)
  elseif place == "bottom" then
    header:SetPoint("BOTTOMLEFT", root, "BOTTOMLEFT", inset, inset + room)
    header:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", -inset, inset + room)
  else
    header:SetPoint("TOPLEFT", root, "TOPLEFT", inset, -inset + 2)
    header:SetPoint("TOPRIGHT", root, "TOPRIGHT", -inset, -inset + 2)
  end
  local outside = place == "above" or place == "below"
  if outside and self.look ~= "minimal" then
    if self.look == nil then
      local r, g, b = self.ctx:Theme():C("surface1")
      header.bg:SetColorTexture(r, g, b, 0.9)
    else
      header.bg:SetColorTexture(0, 0, 0, 0.45)
    end
    header.bg:Show()
  else
    header.bg:Hide()
  end
end

function P:DrawHeader(view)
  local root = self.root
  local header = root.header
  local Theme = self.ctx:Theme()
  local list = self:HeaderViews(hasMention(self.state))
  local h = HEADER_H - 3

  -- The right side first: the filter button, the restriction mark; the tabs get what's left.
  header.find:SetSize(20, h)
  header.find:ClearAllPoints()
  header.find:SetPoint("RIGHT", header, "RIGHT", 0, 0)
  header.find.bg:SetColorTexture(1, 1, 1, self.filterOpen and 0.1 or 0)
  local lock = header.lock
  lock:SetShown(self.restricted == true)
  local right = 20 + 4
  if self.restricted then
    lock.text:SetTextColor(Theme:C("warning"))
    local r, g, b = Theme:C("warning")
    lock.bg:SetColorTexture(r, g, b, 0.14)
    lock:SetSize(math.ceil(lock.text:GetStringWidth()) + 12, HEADER_H - 6)
    lock:ClearAllPoints()
    lock:SetPoint("RIGHT", header.find, "LEFT", -4, 0)
    right = right + lock:GetWidth() + 4
  end
  local room = (header:GetWidth() or 300) - right
  if K.IsSecret(room) or type(room) ~= "number" then room = 300 end

  -- Every view's label and width.
  local widths, dots = {}, {}
  for i, v in ipairs(list) do
    local b = self:ViewButton(i)
    b.view = v
    local label, dot = self:ViewText(v, view)
    b.text:SetText(label)
    widths[i], dots[i] = math.ceil(b.text:GetStringWidth()) + 14, dot
  end
  for i = #list + 1, #header.views do header.views[i]:Hide() end
  local addW = 18

  -- As many as fit in order; the rest go under » (which shows the open view's name when it is one of them).
  local function place(moreW)
    local x, shown = 0, 0
    local limit = room - addW - 1 - (moreW and (moreW + 1) or 0)
    for i in ipairs(list) do
      if x + widths[i] > limit then break end
      x = x + widths[i] + 1
      shown = i
    end
    return shown
  end
  local total = 0
  for i in ipairs(list) do total = total + widths[i] + 1 end
  local shown, moreLabel, openHidden = #list, nil, nil
  if total + addW > room then
    local moreDot = false
    shown = place(22)
    for i = shown + 1, #list do
      if list[i] == view then openHidden = i end
      if dots[i] then moreDot = true end
    end
    moreLabel = openHidden and (MORE .. " " .. M.ViewLabel(view)) or MORE
    if moreDot then moreLabel = moreLabel .. " " .. DOT_ICON end
    if openHidden then
      header.more.text:SetText(moreLabel)
      shown = place(math.ceil(header.more.text:GetStringWidth()) + 14)
    end
    self.overflow = {}
    for i = shown + 1, #list do self.overflow[#self.overflow + 1] = list[i] end
  else
    self.overflow = nil
  end

  local x = 0
  for i, v in ipairs(list) do
    local b = header.views[i]
    local on = i <= shown
    b:SetShown(on)
    if on then
      if v == view then b.text:SetTextColor(Theme:C("text")) else b.text:SetTextColor(Theme:C("text2")) end
      b.bg:SetColorTexture(1, 1, 1, v == view and 0.1 or 0)
      b:SetSize(widths[i], h)
      b:ClearAllPoints()
      b:SetPoint("LEFT", header, "LEFT", x, 0)
      x = x + widths[i] + 1
    end
  end
  local more = header.more
  more:SetShown(moreLabel ~= nil)
  if moreLabel then
    more.text:SetText(moreLabel)
    local open = openHidden ~= nil
    more.text:SetTextColor(Theme:C(open and "text" or "text2"))
    more.bg:SetColorTexture(1, 1, 1, open and 0.1 or 0)
    more:SetSize(math.ceil(more.text:GetStringWidth()) + 14, h)
    more:ClearAllPoints()
    more:SetPoint("LEFT", header, "LEFT", x, 0)
    x = x + more:GetWidth() + 1
  end
  local add = header.add
  add.text:SetTextColor(Theme:C("text2"))
  add.bg:SetColorTexture(1, 1, 1, 0)
  add:SetSize(addW, h)
  add:ClearAllPoints()
  add:SetPoint("LEFT", header, "LEFT", x, 0)
  add:Show()
end

-- The tabs the header has no room for, in a menu.
function P:MoreMenu(owner)
  local items = {}
  for _, v in ipairs(self.overflow or {}) do
    items[#items + 1] = { value = v, text = (self:ViewText(v, self:View())) }
  end
  if #items == 0 then return end
  self.ctx:UI().OpenMenu(owner, items, self:View(), function(item) P:SetView(item.value) end)
end

function P:ViewTooltip(b)
  local tip = self.ctx:Tooltip(b)
  local own = M.tabs[b.view] ~= nil
  tip:Title(M.ViewLabel(b.view))
  tip:Line(M.ViewHint(b.view), "hint", true)
  if b.view ~= self:View() then
    local n = M.Unread(self.state, b.view, self.lastRead[b.view])
    if n > 0 then tip:Row("New since you looked", tostring(n)) end
  end
  if self:Muted(b.view) then tip:Row("Alerts", "muted") end
  tip:Hint("LeftButton", nil, "Open the view")
  tip:Hint("RightButton", nil, own and "Change, mute or remove the tab" or "Mute its alerts, settings")
  tip:Show()
end

function P:LockTooltip(l)
  local tip = self.ctx:Tooltip(l, { suppressed = false })
  tip:Title("Chat restricted here")
  tip:State("fair", "The game hides who says what from addons here")
  tip:Line("lines show as the game gives them; grouping, mentions, folding, tags and search pause until you leave", "hint", true)
  tip:Row("Loot, money, XP", "still full")
  tip:Show()
end

-- The Channels view's filters: each channel seen, then the trade tags.
function P:DrawSubs(view)
  local subs = self.root.subs
  if view ~= "channels" then subs:Hide() return 0 end
  -- Every channel you're in (by number), then others with lines; short names when the long ones don't fit.
  local chans = self:ChannelList()
  local long = 0
  for _, ch in ipairs(chans) do long = long + #ch.label * 6 + 15 end
  local short = long > (subs:GetWidth() or 300) - 60
  local list = { { "all", "All" } }
  self.subLabels = {}
  for _, ch in ipairs(chans) do
    self.subLabels[ch.short] = ch.label
    list[#list + 1] = { ch.short, short and (ch.num and (ch.num .. " " .. ch.short) or ch.short) or ch.label }
  end
  if self.opts.tags and not self.restricted then
    for _, k in ipairs({ "grp", "sell", "buy" }) do list[#list + 1] = { "tag:" .. k, k == "grp" and "Groups" or M.TAG_LABEL[k] } end
  end
  local Theme = self.ctx:Theme()
  local x = 0
  for i, item in ipairs(list) do
    local b = subs.buttons[i]
    if not b then
      b = button(subs, function(btn) P.sub = btn.key P.offset = 0 P:Redraw() end)
      subs.buttons[i] = b
    end
    b.key = item[1]
    Theme:ApplyText({ role = "small", size = 10, over = self.look ~= nil }, b.text)
    b.text:SetText(item[2])
    local on = (self.sub or "all") == item[1]
    if on then b.text:SetTextColor(Theme:C("text")) else b.text:SetTextColor(Theme:C("text2")) end
    b.bg:SetColorTexture(1, 1, 1, on and 0.12 or 0.05)
    local w = math.ceil(b.text:GetStringWidth()) + 12
    b:SetSize(w, ROW_H - 4)
    b:ClearAllPoints()
    b:SetPoint("LEFT", subs, "LEFT", x, 0)
    b:Show()
    x = x + w + (item[1] == "all" and 6 or 3)
  end
  for i = #list + 1, #subs.buttons do subs.buttons[i]:Hide() end
  subs:Show()
  return ROW_H
end

-- Drawing -------------------------------------------------------------------------------------------------------
function P:Draw()
  local root = self.root
  if not root then return end
  local o = self.opts
  local view = self:View()
  local inset = self.inset or PAD
  local room = self:InputRoom()
  local place = self:TabsPlace()
  self:PlaceHeader(place, inset, room)
  self:DrawHeader(view)
  local top = place == "top" and (-inset - HEADER_H) or -inset
  local foot = place == "bottom" and HEADER_H or 0 -- the tabs at the foot, above an input box inside
  root.filter:ClearAllPoints()
  if self.filterOpen then
    root.filter:SetPoint("TOPLEFT", root, "TOPLEFT", inset, top)
    root.filter:SetPoint("TOPRIGHT", root, "TOPRIGHT", -inset, top)
    root.filter:SetHeight(ROW_H)
    root.filter.bg:SetColorTexture(0, 0, 0, 0.35)
    root.filter:Show()
    top = top - ROW_H - 2
  else
    root.filter:Hide()
  end
  root.subs:ClearAllPoints()
  root.subs:SetPoint("TOPLEFT", root, "TOPLEFT", inset + 2, top)
  root.subs:SetPoint("TOPRIGHT", root, "TOPRIGHT", -inset, top)
  top = top - self:DrawSubs(view)

  local convs = view == "whispers" and M.Conversations(self.state, self.convRead) or nil
  if convs and (not self.conv or not self:HasConv(convs, self.conv)) then self.conv = convs[1] and convs[1].who or nil end

  local items, fold = M.Build(self.state, view, {
    quiet = o.quiet and self:InGroup(), channelsRead = self.lastRead.channels, filter = self.filter, sub = self.sub,
    conv = self.conv, newAt = self.newAt[view], gaps = o.time == "gaps", repeats = o.repeats, grouping = o.grouping,
  }, self.items)

  local foldH = 0
  room = room + foot
  if fold and view == "all" then
    foldH = ROW_H
    local parts = {}
    for _, ch in ipairs(fold.order) do
      parts[#parts + 1] = F.Color(self.colors.text, ch) .. " " .. F.Color(self.colors.text2, fold.per[ch] .. " new")
    end
    root.fold.text:SetText(table.concat(parts, "   ") .. "   " .. F.Color(self.colors.muted, "quiet while you're in a group"))
    root.fold.bg:SetColorTexture(1, 1, 1, 0.05)
    root.fold.stripe:SetColorTexture(1, 0.75, 0.75, 0.8)
    root.fold:ClearAllPoints()
    root.fold:SetPoint("BOTTOMLEFT", root, "BOTTOMLEFT", inset, inset + room)
    root.fold:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", -inset, inset + room)
    root.fold:SetHeight(ROW_H)
    root.fold:Show()
  else
    root.fold:Hide()
  end

  local body = root.body
  body:ClearAllPoints()
  body:SetPoint("TOPLEFT", root, "TOPLEFT", inset, top - 1)
  body:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", -inset, inset + foldH + room)
  local list = root.list
  list:ClearAllPoints()
  if convs then
    self:DrawConvs(convs)
    list:SetPoint("TOPLEFT", body, "TOPLEFT", CONV_W + 4, 0)
  else
    root.convs:Hide()
    list:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
  end
  list:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)
  self:DrawRows(items, list, view, convs)

  -- Read: the view at its newest line, on the screen.
  if self.offset == 0 and self.frame and self.frame:IsVisible() then
    self.lastRead[view] = self.state.serial
    if view == "channels" then self.lastRead.channels = self.state.serial end
    if convs and self.conv then
      for _, c in ipairs(convs) do if c.who == self.conv then self.convRead[c.who] = c.last.id end end
    end
  end
  self:DrawPill()
  if self.filterOpen then
    local hidden = 0
    if self.filter then
      for _, line in ipairs(self.state.lines) do if line.secret and M.InView(line, view) then hidden = hidden + 1 end end
    end
    root.filter.note:SetText(hidden > 0 and F.Color(self.colors.muted, hidden .. " hidden by the game aren't searched") or "")
  end
end

function P:HasConv(convs, who)
  for _, c in ipairs(convs) do if c.who == who then return true end end
  return false
end

-- Rows from the newest item up, as tall as their text, until the list is full.
function P:DrawRows(items, list, view, convs)
  local w = list:GetWidth() or 300
  local h = list:GetHeight() or 200
  local n = #items
  if self.offset > math.max(0, n - 1) then self.offset = math.max(0, n - 1) end
  local y, used = 0, 0
  local now = time()
  for i = n - self.offset, 1, -1 do
    if y >= h then break end
    used = used + 1
    local row = self.rows[used]
    if not row then
      row = self:NewRow(list)
      self.rows[used] = row
    end
    local item = items[i]
    local rh = self:FillRow(row, item, w)
    row:ClearAllPoints()
    row:SetPoint("BOTTOMLEFT", list, "BOTTOMLEFT", 0, y)
    row:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", 0, y)
    row:SetHeight(rh)
    row:SetAlpha(item.line and self:LineAlpha(item.line, now) or 1)
    row:Show()
    y = y + rh + (item.cont and 0 or self.gap)
  end
  for i = used + 1, #self.rows do
    local row = self.rows[i]
    row.item, row.line = nil, nil
    row:Hide()
  end
  local empty = self.root.empty
  if used == 0 then
    if not empty then
      empty = fs(list)
      empty:SetWordWrap(true)
      empty:SetJustifyH("CENTER")
      self.root.empty = empty
    end
    self.ctx:Theme():ApplyText({ role = "small", size = 11 }, empty)
    empty:ClearAllPoints()
    empty:SetPoint("CENTER", list, "CENTER", 0, 0)
    empty:SetWidth(math.max(60, w - 20))
    local text = "Nothing here yet."
    if self.filter then text = "No line matches."
    elseif view == "mentions" then text = "Lines with your name or a keyword come here."
    elseif view == "channels" and self.sub and self.sub ~= "all" and not self.sub:match("^tag:") then
      text = "Nothing said in " .. ((self.subLabels or {})[self.sub] or self.sub) .. " yet."
    elseif view == "guild" then text = "Guild and officer chat comes here."
    elseif M.tabs[view] then text = "Nothing here yet: this tab shows " .. M.TabSummary(M.tabs[view]) .. ". Right-click the tab to change it."
    elseif view == "whispers" then
      local hidden = M.HiddenWhispers(self.state)
      text = hidden > 0 and "Here the game hides who whispered: those whispers are in All." or "Whispers become conversations here, one per person."
    end
    empty:SetText(text)
    empty:SetTextColor(K.HexToRGB(self.colors.muted))
    empty:Show()
  elseif empty then
    empty:Hide()
  end
end

-- The conversations: one button per person, newest first, and Reply under them.
function P:DrawConvs(convs)
  local frame = self.root.convs
  local Theme = self.ctx:Theme()
  frame:ClearAllPoints()
  frame:SetPoint("TOPLEFT", self.root.body, "TOPLEFT", 0, 0)
  frame:SetPoint("BOTTOMLEFT", self.root.body, "BOTTOMLEFT", 0, 0)
  frame:SetWidth(CONV_W)
  frame.bg:SetColorTexture(1, 1, 1, 0.03)
  local y = -2
  local maxRows = math.max(1, math.floor(((frame:GetHeight() or 100) - 40) / ROW_H))
  for i, c in ipairs(convs) do
    if i > maxRows then break end
    local b = frame.buttons[i]
    if not b then
      b = button(frame, function(btn) P.conv = btn.who P.offset = 0 P:Redraw() end)
      b.text:ClearAllPoints()
      b.text:SetPoint("LEFT", b, "LEFT", 6, 0)
      b.text:SetPoint("RIGHT", b, "RIGHT", -6, 0)
      b.text:SetJustifyH("LEFT")
      frame.buttons[i] = b
    end
    b.who = c.who
    Theme:ApplyText({ role = "small", size = 11, over = self.look ~= nil }, b.text)
    local class = c.class
    local cr, cg, cb = K.ClassColor(class)
    local name = F.Color(cr and C.Hex(cr, cg, cb) or self.colors.text, c.who)
    local unread = (c.who ~= self.conv and c.unread > 0) and (" " .. F.Color(self.colors.warning, tostring(c.unread))) or ""
    b.text:SetText(((self.opts.classIcons and class) and (C.ClassIcon(class, 12) .. " ") or "") .. name .. unread)
    b.bg:SetColorTexture(1, 1, 1, c.who == self.conv and 0.12 or 0)
    b:SetHeight(ROW_H)
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", frame, "TOPLEFT", 2, y)
    b:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -2, y)
    b:Show()
    y = y - ROW_H - 1
  end
  for i = math.min(#convs, maxRows) + 1, #frame.buttons do frame.buttons[i]:Hide() end
  local hidden = M.HiddenWhispers(self.state)
  frame.note:ClearAllPoints()
  frame.note:SetPoint("TOPLEFT", frame, "TOPLEFT", 6, y - 4)
  frame.note:SetWidth(CONV_W - 10)
  frame.note:SetText(hidden > 0 and ("%d hidden by the game: in All"):format(hidden) or "")
  frame.note:SetTextColor(K.HexToRGB(self.colors.muted))
  local reply = frame.reply
  reply:SetShown(self.conv ~= nil)
  if self.conv then
    reply.text:SetText("Reply to " .. self.conv)
    reply.text:SetTextColor(Theme:C("text"))
    reply.bg:SetColorTexture(Theme:C("accent", 0.35))
    reply:SetHeight(ROW_H)
    reply:ClearAllPoints()
    reply:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 2, 2)
    reply:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -2, 2)
  end
  frame:Show()
end

function P:DrawPill()
  local pill = self.root.pill
  if self.newCount > 0 then
    pill.text:SetText(("%d new below"):format(self.newCount))
    pill.bg:SetColorTexture(self.ctx:Theme():C("accent", 0.9))
    pill:SetWidth(math.ceil(pill.text:GetStringWidth()) + 16)
    pill:ClearAllPoints()
    pill:SetPoint("BOTTOMRIGHT", self.root.list, "BOTTOMRIGHT", -8, 4)
    pill:Show()
  else
    pill:Hide()
  end
end

-- Older lines fade away (Fade old lines) until the mouse is over the chat.
function P:LineAlpha(line, now)
  local after = self.opts.fadeAfter
  if after <= 0 or self.offset > 0 or (self.root and (self.root:IsMouseOver() or self.root.header:IsMouseOver())) then return 1 end
  local age = now - (line.last or line.t)
  if age <= after then return 1 end
  return math.max(0, 1 - (age - after) / 3)
end

-- Once a second: Minimal's header under the mouse, the fade, and the restriction mark.
function P:Tick()
  if not self.root then return end
  local over = self.root:IsMouseOver() or self.root.header:IsMouseOver()
  self.root.header:SetAlpha((self.look ~= "minimal" or over or self.filterOpen) and 1 or 0)
  if self.opts.fadeAfter > 0 then
    local now = time()
    for _, row in ipairs(self.rows) do
      if row.line and row:IsShown() then row:SetAlpha(self:LineAlpha(row.line, now)) end
    end
  end
end

function P:Wake()
  if self.ctx and self.ctx.WakePanel then self.ctx:WakePanel(C.PANEL) end
end

-- New lines, scrolling ----------------------------------------------------------------------------------------------
-- A new line keeps a view read back where it is and counts as new.
function P:LineAdded(line, merged)
  if not merged and self.offset and self.offset > 0 and M.InView(line, self:View()) then
    self.offset = self.offset + 1
    self.newCount = self.newCount + 1
  end
  self:Redraw()
end

function P:Scroll(delta)
  self.offset = math.max(0, (self.offset or 0) + delta * WHEEL_STEP)
  if self.offset == 0 then self.newCount = 0 end
  self:Redraw()
end

function P:Resume()
  self.offset, self.newCount = 0, 0
  self:Redraw()
end

function P:ToggleFilter(on)
  if on == nil then on = not self.filterOpen end
  self.filterOpen = on
  local box = self.root.filter
  if on then
    box:Show()
    box:SetFocus()
  else
    box:SetText("")
    box:ClearFocus()
    self.filter = nil
  end
  self:Redraw()
end

-- Alerts ----------------------------------------------------------------------------------------------------------
function P:ChatHidden()
  local f = self.frame
  if not f or not f:IsVisible() then return true end
  local a = f:GetEffectiveAlpha()
  return type(a) == "number" and a < 0.6
end

-- A mention plays its sound; a whisper to you or a mention makes a toast while the chat is hidden or faded.
function P:Alert(line)
  if line.secret or line.mine or line.sample then return end
  local whisper = M.WHISPER[line.type] == "in"
  if not (whisper or line.mention) then return end
  if line.mention and not whisper and self.opts.mentionSound and PlaySound and SOUNDKIT then
    K.SafeCall(PlaySound, SOUNDKIT.TELL_MESSAGE or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
  end
  if not (self.opts.toasts and self:ChatHidden()) then return end
  local who = line.full or line.name
  local text = (line.name or "Someone") .. (whisper and " whispered" or " mentioned you")
  local sub = line.plain or ""
  if #sub > 90 then sub = sub:sub(1, 88) .. "..." end
  self.ctx:Feedback("toast", { text = text, sub = sub, kind = "info", priority = "high",
    action = (who and not line.type:match("^BN_")) and { label = "Reply", fn = function() P:Reply(who) end } or nil })
end

-- Opens the game's input box to whisper someone (the game's own function writes the "/w name").
function P:Reply(who)
  if not who then return end
  if ChatFrameUtil and ChatFrameUtil.SendTell then
    K.SafeCall(ChatFrameUtil.SendTell, who)
  elseif ChatFrame_SendTell then
    K.SafeCall(ChatFrame_SendTell, who)
  end
end

-- Copying ---------------------------------------------------------------------------------------------------------
-- A box with the text selected: the game doesn't let addons copy, so Ctrl+C is the player's.
function P:Copy(text, hint)
  if type(text) ~= "string" or text == "" then return end
  local box = self.copyBox
  if not box then
    box = CreateFrame("Frame", nil, UIParent)
    box:SetFrameStrata("DIALOG")
    box:SetSize(460, 54)
    box:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
    box:EnableMouse(true)
    box.bg = box:CreateTexture(nil, "BACKGROUND")
    box.bg:SetAllPoints()
    box.bg:SetColorTexture(0.04, 0.045, 0.06, 0.97)
    box.edit = CreateFrame("EditBox", nil, box)
    box.edit:SetFontObject(GameFontHighlightSmall)
    box.edit:SetAutoFocus(false)
    box.edit:SetPoint("TOPLEFT", box, "TOPLEFT", 10, -8)
    box.edit:SetPoint("TOPRIGHT", box, "TOPRIGHT", -10, -8)
    box.edit:SetHeight(20)
    box.edit.bg = box.edit:CreateTexture(nil, "BACKGROUND")
    box.edit.bg:SetAllPoints()
    box.edit.bg:SetColorTexture(0, 0, 0, 0.6)
    box.edit:SetTextInsets(6, 6, 0, 0)
    box.edit:SetScript("OnEscapePressed", function() box:Hide() end)
    box.edit:SetScript("OnEnterPressed", function() box:Hide() end)
    box.edit:SetScript("OnEditFocusLost", function() box:Hide() end)
    box.edit:SetScript("OnTextChanged", function(e, user) if user then e:SetText(box.value or "") e:HighlightText() end end)
    box.hint = fs(box)
    box.hint:SetPoint("BOTTOMLEFT", box, "BOTTOMLEFT", 10, 7)
    self.copyBox = box
  end
  self.ctx:Theme():ApplyText({ role = "small", size = 10 }, box.hint)
  box.hint:SetText((hint or "Ctrl+C to copy") .. "; Esc closes")
  box.hint:SetTextColor(K.HexToRGB(self.colors.muted))
  box.value = text
  box:Show()
  box.edit:SetText(text)
  box.edit:SetFocus()
  box.edit:HighlightText()
end

-- Empties the chat; the toast's Undo puts the lines back in front of whatever came since.
function P:Clear()
  local old = self.state
  local fresh = M.New(old.max)
  fresh.serial = old.serial
  self.state = fresh
  self:Resume()
  self.ctx:Feedback("toast", { text = "Chat: cleared", kind = "info", priority = "low",
    action = { label = "Undo", fn = function()
      local now = P.state
      for _, line in ipairs(now.lines) do old.lines[#old.lines + 1] = line end
      old.serial = now.serial
      P.state = old
      M.Trim(old)
      P:Redraw()
    end } })
end

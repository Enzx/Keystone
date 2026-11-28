-- Keystone Chat: the player's own tabs (docs/CHAT.md §17). A tab shows the kinds of line and the channels ticked in
-- its editor; + by the tabs (or "New tab" in the settings) makes one, its right-click menu changes, mutes or
-- removes it. Tabs are kept with the profile (ctx.db.tabs, Model.TabStore). The Guild view comes and goes
-- with the guild: the header is drawn again when the game says the player's guild changed.
local _, C = ...
local K = LibStub("Keystone-1.0")
local P, M = C.Plugin, C.Model

local WIDTH, ROW, COL_W = 380, 22, 172

function P:LoadTabs()
  local ctx = self.ctx
  local db = ctx.db
  if db then
    db.tabs = M.TabStore(db.tabs)
    self.tabStore = db.tabs
  else
    self.tabStore = M.TabStore({})
  end
  M.SetTabs(self.tabStore)
  for _, event in ipairs({ "PLAYER_GUILD_UPDATE", "GUILD_ROSTER_UPDATE" }) do
    if K.EventValid(event) ~= false then ctx:RegisterEvent(event, function() P:GuildChanged() end) end
  end
end

-- Joining or leaving a guild shows or hides the Guild view (and leaves it for All when it goes).
function P:GuildChanged()
  local now = self:InGuild()
  if now == self.wasInGuild then return end
  self.wasInGuild = now
  if now and self.lastRead.guild == nil then self.lastRead.guild = self.state.serial end
  self:Redraw()
end

-- The channels to list (the Channels view's filters, a tab's editor): the ones you're in, in number order (they
-- show even before anyone has said a thing in them), then others the chat has lines from, then the ones a tab has.
-- { short, label, num }; short is the key (Model.ChannelShort), label the name in words with the number.
function P:ChannelList(tab)
  local list, seen = {}, {}
  local function add(short, label, num)
    if short and not seen[short] then
      seen[short] = true
      list[#list + 1] = { short = short, label = num and (label .. " (" .. num .. ")") or label, num = num }
    end
  end
  for _, ch in ipairs(M.JoinedChannels(K.SafeCall(GetChannelList))) do
    if not K.IsSecret(ch.name) then add(ch.short, ch.label, ch.num) end
  end
  local rest = {}
  for _, line in ipairs(self.state.lines) do
    if line.cat == "channels" and not line.secret and type(line.chan) == "string" and not M.NOTICE[line.type] then
      local short = M.ChannelShort(line.chan)
      if short and not seen[short] and not rest[short] then
        rest[short] = { short = short, label = M.ChannelLabel(line.chan), num = line.chanNum ~= 0 and line.chanNum or nil }
      end
    end
  end
  if tab then
    for short in pairs(tab.channels) do if not seen[short] and not rest[short] then rest[short] = { short = short, label = short } end end
  end
  local more = {}
  for _, ch in pairs(rest) do more[#more + 1] = ch end
  table.sort(more, function(x, y) return x.label < y.label end)
  for _, ch in ipairs(more) do add(ch.short, ch.label, ch.num) end
  return list
end

-- One tick box with its label, from a pool.
local function tick(self, ed, i)
  local W = self.ctx:UI()
  local t = ed.ticks[i]
  if not t then
    t = CreateFrame("Frame", nil, ed.body)
    t:SetSize(COL_W, ROW)
    t.box = W.Toggle(t, function() P:TabEditorChanged() end)
    t.box:SetSize(20, 20)
    t.box:SetPoint("LEFT", t, "LEFT", 0, 0)
    t.label = W.Text(t, "body", "text")
    t.label:SetPoint("LEFT", t.box, "RIGHT", 4, 0)
    t.label:SetPoint("RIGHT", t, "RIGHT", 0, 0)
    t.label:SetJustifyH("LEFT")
    t.label:SetWordWrap(false)
    ed.ticks[i] = t
  end
  return t
end

function P:BuildTabEditor()
  local W = self.ctx:UI()
  local ed = W.Panel(UIParent, { name = "KeystoneChatTabEditor", title = "New tab", width = WIDTH, height = 400,
    strata = "DIALOG", closable = true, movable = true })
  ed:Hide()
  ed:EnableMouse(true)
  tinsert(UISpecialFrames, "KeystoneChatTabEditor")
  ed:HookScript("OnHide", function() P.editing = nil end)
  local body = ed.body
  ed.ticks = {}

  ed.nameLabel = W.Text(body, "body", "text2")
  ed.nameLabel:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -4)
  ed.nameLabel:SetText("Name")
  ed.name = W.EditBox(body, { onChange = function() P:TabEditorChanged() end })
  ed.name:SetPoint("TOPLEFT", body, "TOPLEFT", 64, 0)
  ed.name:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, 0)
  ed.name:SetMaxLetters(M.TAB_NAME_MAX)
  ed.name:SetScript("OnEnterPressed", function(box) box:ClearFocus() P:SaveTabEditor() end)
  ed.name:SetScript("OnEscapePressed", function() ed:Hide() end)

  ed.showsLabel = W.Text(body, "body", "text2")
  ed.showsLabel:SetText("Shows")
  ed.chansLabel = W.Text(body, "body", "text2")
  ed.chansLabel:SetText("Channels")
  ed.chanNote = W.Text(body, "small", "textMuted")
  ed.chanNote:SetJustifyH("LEFT")
  ed.chanNote:SetText("none yet: a channel you join shows here")
  ed.note = W.Text(body, "small", "warning")
  ed.note:SetJustifyH("LEFT")

  ed.save = W.Button(body, "Save", "primary", function() P:SaveTabEditor() end)
  ed.save:SetSize(90, 22)
  ed.cancel = W.Button(body, "Cancel", "default", function() ed:Hide() end)
  ed.cancel:SetSize(80, 22)
  ed.remove = W.Button(body, "Remove tab", "default", function() P:RemoveTabFromEditor() end)
  ed.remove:SetSize(100, 22)
  self.tabEditor = ed
  return ed
end

-- Opens the editor: for tab, to change it; without one, for a new tab.
function P:OpenTabEditor(tab)
  if not self.state then return end
  local ed = self.tabEditor or self:BuildTabEditor()
  self.editing = tab and tab.id or false
  ed:SetTitle(tab and ("Tab: " .. tab.name) or "New tab")
  ed.name:SetText(tab and tab.name or "")

  local kinds, chans = tab and tab.kinds or {}, tab and tab.channels or {}
  local body = ed.body
  local i, y = 0, -32
  ed.showsLabel:ClearAllPoints()
  ed.showsLabel:SetPoint("TOPLEFT", body, "TOPLEFT", 0, y)
  y = y - 18
  ed.kindTicks = {}
  for n, k in ipairs(M.TAB_KINDS) do
    i = i + 1
    local t = tick(self, ed, i)
    t.kind, t.channel = k.key, nil
    t.label:SetText(k.label)
    t.box:SetValue(kinds[k.key] == true)
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", body, "TOPLEFT", ((n - 1) % 2) * (COL_W + 8), y - math.floor((n - 1) / 2) * ROW)
    t:Show()
  end
  y = y - math.ceil(#M.TAB_KINDS / 2) * ROW - 8

  local list = self:ChannelList(tab)
  ed.chansLabel:ClearAllPoints()
  ed.chansLabel:SetPoint("TOPLEFT", body, "TOPLEFT", 0, y)
  y = y - 18
  for n, ch in ipairs(list) do
    i = i + 1
    local t = tick(self, ed, i)
    t.kind, t.channel = nil, ch.short
    t.label:SetText(ch.label)
    t.box:SetValue(chans[ch.short] == true)
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", body, "TOPLEFT", ((n - 1) % 2) * (COL_W + 8), y - math.floor((n - 1) / 2) * ROW)
    t:Show()
  end
  for n = i + 1, #ed.ticks do ed.ticks[n]:Hide() end
  ed.chanNote:SetShown(#list == 0)
  if #list == 0 then
    ed.chanNote:ClearAllPoints()
    ed.chanNote:SetPoint("TOPLEFT", body, "TOPLEFT", 0, y)
    y = y - 16
  else
    y = y - math.ceil(#list / 2) * ROW
  end
  ed.note:ClearAllPoints()
  ed.note:SetPoint("TOPLEFT", body, "TOPLEFT", 0, y - 6)
  ed.note:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, y - 6)
  y = y - 26

  ed.save:ClearAllPoints()
  ed.save:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, y)
  ed.cancel:ClearAllPoints()
  ed.cancel:SetPoint("RIGHT", ed.save, "LEFT", -6, 0)
  ed.remove:ClearAllPoints()
  ed.remove:SetPoint("TOPLEFT", body, "TOPLEFT", 0, y)
  ed.remove:SetShown(tab ~= nil)
  ed:SetHeight(-y + 22 + 70)
  if not ed:IsShown() then
    ed:ClearAllPoints()
    local panel = self.frame
    if panel and panel:IsVisible() then
      ed:SetPoint("BOTTOMLEFT", panel, "TOPLEFT", 0, 8)
    else
      ed:SetPoint("CENTER", UIParent, "CENTER", 0, 80)
    end
  end
  ed:Show()
  self:TabEditorChanged()
  if not tab then ed.name:SetFocus() end
end

function P:CloseTabEditor()
  if self.tabEditor then self.tabEditor:Hide() end
  self.editing = nil
end

-- What the editor holds now: name (or nil and why), kinds, channels.
function P:TabEditorValues()
  local ed = self.tabEditor
  local name, why = M.TabName(ed.name:GetText())
  local kinds, chans, any = {}, {}, false
  for _, t in ipairs(ed.ticks) do
    if t:IsShown() and t.box:GetValue() then
      if t.kind then kinds[t.kind] = true end
      if t.channel then chans[t.channel] = true end
      any = true
    end
  end
  if name and not any then name, why = nil, "tick what the tab shows" end
  return name, why, kinds, chans
end

-- Save stays off until the tab has a name and shows something; the note says what's missing.
function P:TabEditorChanged()
  local ed = self.tabEditor
  if not ed then return end
  local name, why = self:TabEditorValues()
  ed.save:SetEnabled(name ~= nil)
  ed.note:SetText(name == nil and why or "")
end

function P:SaveTabEditor()
  local ed = self.tabEditor
  if not ed or self.editing == nil then return end
  local name, _, kinds, chans = self:TabEditorValues()
  if not name then return end
  local isNew = self.editing == false
  local tab = M.SaveTab(self.tabStore, self.editing or nil, name, kinds, chans)
  M.SetTabs(self.tabStore)
  local view = "tab:" .. tab.id
  if isNew then
    self.lastRead[view] = 0 -- what's already in the chat counts as new in a new tab
  end
  ed:Hide()
  self:SetView(view)
end

-- Removes the tab being edited.
function P:RemoveTabFromEditor()
  local id = self.editing
  if not id then return end
  self.tabEditor:Hide()
  self:RemoveTab(id)
end

-- Removes a tab of yours (its right-click menu, the editor); the toast's Undo puts it back where it was.
function P:RemoveTab(id)
  if self.tabEditor and self.editing == id then self.tabEditor:Hide() end
  local tab, at = M.RemoveTab(self.tabStore, id)
  if not tab then return end
  M.SetTabs(self.tabStore)
  local view = "tab:" .. tab.id
  local wasOpen = (self.ctx.db or {}).view == view
  if wasOpen then self:SetView("all") else self:Redraw() end
  self.ctx:Feedback("toast", { text = "Chat: tab " .. tab.name .. " removed", kind = "info", priority = "low",
    action = { label = "Undo", fn = function()
      M.PutTab(P.tabStore, tab, at)
      M.SetTabs(P.tabStore)
      if wasOpen then P:SetView(view) else P:Redraw() end
    end } })
end

-- Keystone Combat Log: the panel (docs/COMBATLOG.md §4 to §6). A header with the title, the fight's time and the
-- filter tabs; one or two columns of lines, newest at the bottom; a "new" count while you scroll back or pause; the
-- death recap card over the lines. Lines are drawn at most once a frame, from the model's history, into a few pooled
-- rows: nothing is made per event.
local _, C = ...
local K = LibStub("Keystone-1.0")
local P, M = C.Plugin, C.Model
local F = K.Format

local HEADER_H, PAD, GAP = 18, 4, 8
local LINE_H = { compact = 16, comfortable = 19, roomy = 23 }
local WHEEL_STEP = 3

-- The element's looks after Match theme (ARCHITECTURE §9.1).
local LOOKS = {
  { key = "blizzard", label = "Blizzard", hint = "the chat window's dark shade and the game's font, outlined" },
  { key = "bronze", label = "Bronze", hint = "WoW: Forever's action-bar style: bronze edge, dark inside" },
  { key = "minimal", label = "Minimal", hint = "no background; the header shows under the mouse" },
}
local QUICK = { "layout", "lineHeight", "nameSize", "amountSize", "time", "tabs", "amountColor" }

-- Building ------------------------------------------------------------------------------------------------------
-- Every font string starts with the game's small font: the client refuses text on one without a font, and some get
-- their text before the layout applies the settings' fonts.
local function fs(parent, layer)
  local s = parent:CreateFontString(nil, layer or "OVERLAY", "GameFontHighlightSmall")
  s:SetWordWrap(false)
  return s
end
C.FontString = fs

local function newColumn(parent)
  local frame = CreateFrame("Frame", nil, parent)
  frame:SetClipsChildren(true)
  return { frame = frame, rows = {}, offset = 0, newCount = 0, list = {}, total = 0 }
end

function P:Build(f)
  local ctx = self.ctx
  local W = ctx:UI()
  local root = CreateFrame("Frame", nil, f)
  root:SetAllPoints()
  self.frame, self.root = f, root
  -- The panel gets its size once it is placed, and again from the mover's grip: lay the rows out for it.
  root:SetScript("OnSizeChanged", function() P:Layout() end)

  -- The looks' own art: Blizzard's shade, Bronze's box.
  root.shade = root:CreateTexture(nil, "BACKGROUND", nil, -6)
  root.shade:SetAllPoints()
  root.shade:Hide()
  root.bronze = W.BronzeBox(root, { parent = root })
  root.bronze:SetShown(false)

  local header = CreateFrame("Frame", nil, root)
  header:SetHeight(HEADER_H)
  root.header = header
  header.title = fs(header)
  header.title:SetPoint("LEFT", header, "LEFT", 4, 0)
  header.title:SetText("Combat")
  header.dot = header:CreateTexture(nil, "OVERLAY")
  header.dot:SetSize(6, 6)
  header.dot:SetPoint("LEFT", header.title, "RIGHT", 8, 0)
  header.time = fs(header)
  header.time:SetPoint("LEFT", header.dot, "RIGHT", 4, 0)
  header.tabs = {}
  for i, key in ipairs(M.FILTERS) do
    local b = CreateFrame("Button", nil, header)
    b.key = key
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.text = fs(b)
    b.text:SetPoint("CENTER")
    b.text:SetText(M.FILTER_LABEL[key])
    b:SetScript("OnClick", function() P:SetFilter(key) end)
    header.tabs[i] = b
  end

  local body = CreateFrame("Frame", nil, root)
  root.body = body
  body:EnableMouse(true)
  body:EnableMouseWheel(true)
  body:SetScript("OnMouseWheel", function(_, delta) P:Scroll(delta) end)
  body:SetScript("OnMouseUp", function(_, button) P:Click(nil, button) end)
  self.cols = { newColumn(body), newColumn(body) }

  local pill = CreateFrame("Button", nil, body)
  pill:SetHeight(16)
  pill:SetFrameLevel(body:GetFrameLevel() + 8)
  pill.bg = pill:CreateTexture(nil, "BACKGROUND")
  pill.bg:SetAllPoints()
  pill.text = fs(pill)
  pill.text:SetPoint("CENTER")
  pill:SetScript("OnClick", function() P:Resume() end)
  pill:Hide()
  root.pill = pill

  -- Draws at most once a frame, when something changed.
  local driver = CreateFrame("Frame", nil, root)
  driver:Hide()
  driver:SetScript("OnUpdate", function(d)
    d:Hide()
    P:Draw()
  end)
  self.driver = driver
end

function P:BuildPanel(ctx)
  ctx:Panel(C.PANEL, {
    title = "Combat Log", chrome = "bare", resizable = true, minSize = { 200, 70 }, maxSize = { 1400, 1000 },
    default = { point = "BOTTOMLEFT", x = 20, y = 250, w = 440, h = 300 },
    visibility = ctx:Get("visibility"), fade = { idleAlpha = ctx:Get("idleAlpha"), delay = 4 },
    build = function(f) if not P.root then P:Build(f) end end,
    onResize = function() P:Layout() end,
    looks = LOOKS, quick = QUICK, advanced = { "font", "background", "border" }, advancedArt = true,
    applyLook = function(_, look, advanced) P:SetLook(look, advanced) end,
  })
  ctx:ApplyPanelVisibility(C.PANEL)
  ctx:Ticker(0.5, function() P:Tick() end)
  ctx:Listen("KS_MOVER_MODE", function(_, on) if on and #P.state.lines == 0 then P:SampleStart() end end)
  self:Layout()
end

-- Looks ---------------------------------------------------------------------------------------------------------
function P:SetLook(look, advanced)
  self.look, self.advanced = look, advanced or {}
  local root = self.root
  if not root then return end
  local adv = self.advanced
  self.ctx:UI().SetShell(self.frame, { frameless = look ~= nil, background = adv.background, border = adv.border })
  root.shade:SetShown(look == "blizzard")
  if look == "blizzard" then
    root.shade:SetColorTexture(0, 0, 0, 0.42)
  end
  root.bronze:SetShown(look == "bronze")
  self:Layout()
end

-- Text: a block's values on font strings. Blizzard draws in the game's own font unless a font was picked.
local function applyText(self, prefix, role, ...)
  local ctx = self.ctx
  local t = ctx:TextValues(prefix, { role = role, over = self.look ~= nil })
  if (t.font == nil or t.font == "") and self.advanced and self.advanced.font then t.font = self.advanced.font end
  ctx:Theme():ApplyText(t, ...)
  if self.look == "blizzard" and (t.font == nil or t.font == "") and STANDARD_TEXT_FONT and role ~= "number" then
    local size = t.size or 12
    for i = 1, select("#", ...) do
      local s = select(i, ...)
      if s then s:SetFont(STANDARD_TEXT_FONT, size, "OUTLINE") end
    end
  end
  return t
end

function P:ApplyRowFonts(row)
  applyText(self, "name", "body", row.text, row.hidden)
  local t = applyText(self, "name", "small", row.tag, row.time)
  local file, size, flags = row.tag:GetFont()
  if file then
    local small = math.max(7, (t.size or 12) - 2)
    row.tag:SetFont(file, small, flags)
    row.time:SetFont(file, small, flags)
  end
  applyText(self, "amount", "number", row.amount)
  if not self.amountFont then
    local afile, asize, aflags = row.amount:GetFont()
    self.amountFont = afile and { afile, asize, aflags } or nil
  end
end

-- Layout --------------------------------------------------------------------------------------------------------
function P:LineHeight()
  local size = self.ctx:Get("nameSize") or 12
  return math.max(LINE_H[self.ctx:Get("lineHeight")] or 19, size + 6)
end

function P:Layout()
  local root = self.root
  if not root then return end
  local ctx, o = self.ctx, self.opts
  local Theme = ctx:Theme()
  self:ReadColors()
  local inset = self.look == "bronze" and PAD + 3 or PAD
  local header, body = root.header, root.body

  header:ClearAllPoints()
  header:SetPoint("TOPLEFT", root, "TOPLEFT", inset, -inset + 2)
  header:SetPoint("TOPRIGHT", root, "TOPRIGHT", -inset, -inset + 2)
  Theme:ApplyText({ role = "title", size = 12, over = self.look ~= nil }, header.title)
  Theme:ApplyText({ role = "number", size = 10, over = self.look ~= nil }, header.time)
  if self.look == "blizzard" then header.title:SetTextColor(1, 0.82, 0) else header.title:SetTextColor(Theme:C("text")) end
  header.time:SetTextColor(Theme:C("text2"))
  local x = 0
  for i = #header.tabs, 1, -1 do
    local b = header.tabs[i]
    Theme:ApplyText({ role = "small", size = 10, over = self.look ~= nil }, b.text)
    local w = math.ceil(b.text:GetStringWidth()) + 10
    b:SetSize(w, HEADER_H - 4)
    b:ClearAllPoints()
    b:SetPoint("RIGHT", header, "RIGHT", -x, 0)
    x = x + w + 1
    b:SetShown(o.tabs)
  end

  body:ClearAllPoints()
  body:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -2)
  body:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", -inset, inset)
  local w, h = body:GetWidth() or 0, body:GetHeight() or 0
  local lh = self:LineHeight()
  self.lineH = lh
  local two = o.two
  local colW = two and math.floor((w - GAP) / 2) or w
  local count = math.max(1, math.floor(h / lh))
  self.amountFont = nil
  for i, col in ipairs(self.cols) do
    local on = i == 1 or two
    col.frame:SetShown(on)
    col.frame:ClearAllPoints()
    col.frame:SetPoint("TOPLEFT", body, "TOPLEFT", (i - 1) * (colW + GAP), 0)
    col.frame:SetSize(math.max(1, colW), math.max(1, h))
    col.width = colW
    for r = #col.rows + 1, on and count or 0 do col.rows[r] = self:NewRow(col.frame) end
    for r, row in ipairs(col.rows) do
      row:SetHeight(lh)
      row:ClearAllPoints()
      row:SetPoint("BOTTOMLEFT", col.frame, "BOTTOMLEFT", 0, (r - 1) * lh)
      row:SetPoint("BOTTOMRIGHT", col.frame, "BOTTOMRIGHT", 0, (r - 1) * lh)
      row.used = on and r <= count
      if not row.used then row:Hide() end
      self:ApplyRowFonts(row)
      row.drawn = nil
    end
    col.count = on and count or 0
  end
  root.pill:ClearAllPoints()
  root.pill:SetPoint("BOTTOM", body, "BOTTOM", 0, 2)
  Theme:ApplyText({ role = "small", size = 10 }, root.pill.text)
  root.pill.bg:SetColorTexture(Theme:C("accent", 0.9))
  self:Restyle()
end

-- Drawing -------------------------------------------------------------------------------------------------------
-- Redraw: the lines changed (drawn on the next frame). Restyle: how lines look changed (a setting, the theme, the
-- look), so every row draws its line again.
function P:Redraw()
  if self.driver then self.driver:Show() end
end

function P:Restyle()
  if self.ctx then self:ReadColors() end
  self.styleVersion = (self.styleVersion or 0) + 1
  self:Redraw()
end

function P:Filter()
  if not self.opts.tabs then return "all" end
  return (self.ctx.db and self.ctx.db.filter) or "all"
end

-- The column's lines, newest first, as many as the rows and the scroll need.
local function collect(self, col, index, need)
  local list, lines, two = col.list, self.state.lines, self.opts.two
  local filter, show = self:Filter(), self.opts.show
  local n = 0
  for i = #lines, 1, -1 do
    local line = lines[i]
    if M.Column(line, two) == index and M.Visible(line, filter, show) then
      n = n + 1
      list[n] = line
      if need and n >= need then break end
    end
  end
  for i = n + 1, #list do list[i] = nil end
  return n
end

function P:Draw()
  if not self.root then return end
  local t = GetTime()
  for index, col in ipairs(self.cols) do
    if col.count > 0 then
      local n = collect(self, col, index, col.count + col.offset)
      if col.offset > 0 and n < col.count + col.offset then col.offset = math.max(0, n - col.count) end
      for r = 1, col.count do
        local row = col.rows[r]
        local line = col.list[col.offset + r]
        if line then
          self:FillRow(row, line, col.width)
          row:SetAlpha(self:LineAlpha(line, t))
          row:Show()
        else
          row.line = nil
          row:Hide()
        end
      end
    end
  end
  self:DrawPill()
  self:DrawHeader()
end

-- Out of combat, lines older than the setting fade out; the mouse over the log brings them back.
function P:LineAlpha(line, t)
  local after = self.opts.fadeAfter
  if after <= 0 or self.state.fight or self.root:IsMouseOver() or self.paused then return 1 end
  local age = t - math.max(line.last or 0, self.lastFightEnd or 0)
  if age <= after then return 1 end
  return math.max(0, 1 - (age - after) / 2)
end

function P:DrawPill()
  local pill = self.root.pill
  local n = 0
  for _, col in ipairs(self.cols) do n = n + col.newCount end
  if n > 0 or self.paused then
    pill.text:SetText((self.paused and "Paused" or "") .. (self.paused and n > 0 and " · " or "") .. (n > 0 and (n .. " new") or ""))
    pill:SetWidth(math.ceil(pill.text:GetStringWidth()) + 16)
    pill:Show()
  else
    pill:Hide()
  end
end

function P:DrawHeader()
  local header = self.root.header
  local Theme = self.ctx:Theme()
  local fight = self.state.fight
  if fight then
    header.dot:SetColorTexture(Theme:C("danger"))
    header.dot:Show()
    header.time:SetText(F.Countdown(GetTime() - fight.start))
  elseif self.state.lastFight then
    header.dot:SetColorTexture(Theme:C("textMuted"))
    header.dot:Show()
    header.time:SetText(F.Countdown(self.state.lastFight.length or 0))
  else
    header.dot:Hide()
    header.time:SetText("")
  end
  local filter = self:Filter()
  for _, b in ipairs(header.tabs) do
    local on = b.key == filter
    b.bg:SetColorTexture(1, 1, 1, on and 0.1 or 0)
    if on then b.text:SetTextColor(Theme:C("text")) else b.text:SetTextColor(Theme:C("textMuted")) end
  end
end

-- Twice a second: the fight's clock, the fade, and Minimal's header under the mouse.
function P:Tick()
  if not self.root then return end
  local t = GetTime()
  local over = self.root:IsMouseOver()
  if self.look == "minimal" then self.root.header:SetAlpha(over and 1 or 0) else self.root.header:SetAlpha(1) end
  self:DrawHeader()
  for _, col in ipairs(self.cols) do
    for r = 1, col.count do
      local row = col.rows[r]
      if row.line and row:IsShown() then row:SetAlpha(self:LineAlpha(row.line, t)) end
    end
  end
end

-- New lines -------------------------------------------------------------------------------------------------------
-- A new line keeps a scrolled-back or paused view where it is and counts as new.
function P:LineAdded(line, merged)
  if not merged and self.cols and M.Visible(line, self:Filter(), self.opts.show) then
    local col = self.cols[M.Column(line, self.opts.two)]
    if col and (col.offset > 0 or self.paused) then
      col.offset = col.offset + 1
      col.newCount = col.newCount + 1
    end
  end
  self:Redraw()
end

function P:FightChanged(started)
  if not started then self.lastFightEnd = GetTime() end
  if started and self.recap then self.recap:Hide() end
  self:Redraw()
end

-- Scrolling, pausing, filters -------------------------------------------------------------------------------------
function P:Scroll(delta)
  local cols = self.cols
  local index = (self.opts.two and cols[2].frame:IsMouseOver()) and 2 or 1
  local col = cols[index]
  local n = collect(self, col, index, nil)
  local maxOffset = math.max(0, n - col.count)
  col.offset = math.max(0, math.min(maxOffset, col.offset + delta * WHEEL_STEP))
  if col.offset == 0 and not self.paused then col.newCount = 0 end
  self:Redraw()
end

function P:Resume()
  self.paused = false
  for _, col in ipairs(self.cols) do col.offset, col.newCount = 0, 0 end
  self:Redraw()
end

function P:TogglePause()
  if self.paused then self:Resume() else
    self.paused = true
    self:Redraw()
  end
end

function P:SetFilter(key)
  self.ctx.db.filter = key
  for _, col in ipairs(self.cols) do col.offset, col.newCount = 0, 0 end
  self:Redraw()
end

-- Clicks (DESIGN-LANGUAGE §7): left pauses (on your death line: the recap), Shift links the line to chat, Ctrl
-- clears with Undo, right opens the settings. line is nil for a click beside the lines.
function P:Click(line, button)
  local o = self.opts
  if button == "RightButton" then
    self.ctx:OpenSettings()
  elseif button == "LeftButton" then
    if IsShiftKeyDown() then
      if o.clickLink and line then self:LinkLine(line) end
    elseif IsControlKeyDown() then
      if o.clickClear then self:Clear() end
    elseif line and line.ev and line.ev.kind == "death" and line.ev.recap then
      self:ShowRecap(line.ev.recap)
    elseif o.clickPause then
      self:TogglePause()
    end
  end
end

-- The line's plain text into the chat box (opened if it isn't).
function P:LinkLine(line)
  local text = M.PlainText(line, F)
  if text == "" then return end
  if ChatEdit_InsertLink and K.SafeCall(ChatEdit_InsertLink, text) then return end
  if ChatFrame_OpenChat then K.SafeCall(ChatFrame_OpenChat, text) return end
  if ChatFrameUtil and ChatFrameUtil.OpenChat then K.SafeCall(ChatFrameUtil.OpenChat, text) end
end

-- Empties the log; the toast's Undo puts the old lines back in front of whatever came since.
function P:Clear()
  local old = self.state
  local fresh = M.New(old.max)
  fresh.fight, fresh.lastFight, fresh.recent, fresh.serial = old.fight, old.lastFight, old.recent, old.serial
  self.state = fresh
  self:Resume()
  self.ctx:Feedback("toast", { text = "Combat Log: cleared", kind = "info", priority = "low",
    action = { label = "Undo", fn = function()
      local now = P.state
      for _, line in ipairs(now.lines) do old.lines[#old.lines + 1] = line end
      old.fight, old.lastFight, old.recent, old.serial = now.fight, now.lastFight, now.recent, now.serial
      P.state = old
      M.Trim(old)
      P:Redraw()
    end } })
end

-- The death recap -------------------------------------------------------------------------------------------------
local RECAP_ROWS = 8

function P:BuildRecap()
  local Theme = self.ctx:Theme()
  local card = CreateFrame("Frame", nil, self.root.body)
  card:SetFrameLevel(self.root.body:GetFrameLevel() + 10)
  card:EnableMouse(true)
  card.bg = card:CreateTexture(nil, "BACKGROUND")
  card.bg:SetAllPoints()
  card.bg:SetColorTexture(0.04, 0.03, 0.035, 0.96)
  card.edges = {}
  for i, spec in ipairs({ { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
    { "TOPLEFT", "BOTTOMLEFT", false }, { "TOPRIGHT", "BOTTOMRIGHT", false } }) do
    local e = card:CreateTexture(nil, "BORDER")
    e:SetPoint(spec[1])
    e:SetPoint(spec[2])
    if spec[3] then e:SetHeight(1) else e:SetWidth(1) end
    card.edges[i] = e
  end
  card.title = fs(card)
  card.title:SetPoint("TOPLEFT", 10, -8)
  card.sub = fs(card)
  card.sub:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -3)
  card.rows = {}
  for i = 1, RECAP_ROWS do
    -- The same parts as a line's, so a line's fonts apply (the tag and hidden strings stay empty).
    local r = { time = fs(card), text = fs(card), amount = fs(card), tag = fs(card), hidden = fs(card) }
    r.text:SetJustifyH("LEFT")
    r.amount:SetJustifyH("RIGHT")
    card.rows[i] = r
  end
  card.total = fs(card)
  card.hint = fs(card)
  local close = CreateFrame("Button", nil, card)
  close:SetSize(16, 16)
  close:SetPoint("TOPRIGHT", -4, -4)
  close.text = fs(close)
  close.text:SetPoint("CENTER")
  close.text:SetText("x")
  close:SetScript("OnClick", function() card:Hide() end)
  card.close = close
  card:SetScript("OnMouseUp", function(_, button) if button == "RightButton" then card:Hide() end end)
  Theme:ApplyText({ role = "title", size = 13 }, card.title)
  Theme:ApplyText({ role = "small", size = 10 }, card.sub, card.hint, close.text)
  self.recap = card
  return card
end

-- A recap is taken when you die (P:TakeRecap) and kept on the death line, so it opens again later as it was.
function P:TakeRecap(at)
  local hits, total, span, hidden = M.Recap(self.state, at)
  local copy = {}
  for i = math.max(1, #hits - RECAP_ROWS + 1), #hits do copy[#copy + 1] = hits[i] end
  return { hits = copy, total = hidden == 0 and total or nil, span = span, at = at, mode = self.mode }
end

function P:ShowRecap(recap)
  if not self.root then return end
  recap = recap or self.lastRecap
  if not recap then return end
  local card = self.recap or self:BuildRecap()
  local Theme = self.ctx:Theme()
  local body = self.root.body
  card:ClearAllPoints()
  card:SetPoint("TOPLEFT", body, "TOPLEFT", 4, -2)
  card:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -4, 2)
  for _, e in ipairs(card.edges) do e:SetColorTexture(Theme:C("danger", 0.7)) end
  card.title:SetText(C.Icon(C.SKULL) .. " You died")
  card.title:SetTextColor(Theme:C("text"))
  local n = #recap.hits
  card.sub:SetText(("The last %d %s, oldest first%s"):format(n, n == 1 and "hit" or "hits",
    recap.mode == "player" and "; the game names no attacker here" or ""))
  card.sub:SetTextColor(Theme:C("text2"))
  local lh = math.max(16, self.lineH or 18)
  local w = (body:GetWidth() or 300) - 28
  for i, r in ipairs(card.rows) do
    local ev = recap.hits[i]
    for _, s in ipairs({ r.time, r.text, r.amount }) do s:SetShown(ev ~= nil) end
    if ev then
      local y = -46 - (i - 1) * lh
      self:ApplyRowFonts(r)
      r.time:ClearAllPoints()
      r.time:SetPoint("TOPLEFT", card, "TOPLEFT", 10, y)
      r.time:SetWidth(42)
      r.time:SetJustifyH("LEFT")
      r.time:SetText(F.MINUS .. ("%.1fs"):format(math.max(0, recap.at - ev.t)))
      r.time:SetTextColor(Theme:C("textMuted"))
      r.text:ClearAllPoints()
      r.text:SetPoint("TOPLEFT", card, "TOPLEFT", 56, y)
      r.text:SetWidth(math.max(40, w - 140))
      r.text:SetText(self:RecapText(ev))
      r.amount:ClearAllPoints()
      r.amount:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, y)
      r.amount:SetWidth(90)
      self:SetAmount(r.amount, ev, ev.amount, ev.crit)
    end
  end
  card.total:ClearAllPoints()
  card.total:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 10, 24)
  Theme:ApplyText({ role = "number", size = 11 }, card.total)
  -- With an amount the game hid among them, the total can't be known: only the time is shown.
  card.total:SetText(recap.total and ("Taken in %.1f s: %s"):format(recap.span, F.Number(recap.total))
    or ("Taken in %.1f s"):format(recap.span))
  card.total:SetTextColor(Theme:C("text"))
  card.hint:ClearAllPoints()
  card.hint:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 10, 8)
  card.hint:SetText("click the death line to see this again; right-click to close")
  card.hint:SetTextColor(Theme:C("textMuted"))
  card:Show()
end

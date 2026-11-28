-- Keystone Chat: one line's look, links and tooltips (docs/CHAT.md §4, §8).
--
--   [stripe] [chip] [class icon] Name: message, wrapped under itself            ×n
--   [stripe]                           next message of the same group (one unbroken stripe)
--
-- The stripe and the chip say where a line was said, in the player's own chat colors (as the game passed them);
-- the text is in the chosen text color (Soft by default). Names are links of the game's own kind, so clicking one
-- does what clicking a name in chat does (left: whisper, Shift: who, right: the player menu). Item, spell and quest
-- links work as the game's (SetItemRef) and show their tooltip under the mouse. A line the game hid is its own
-- text, as given, on one line.
local _, C = ...
local K = LibStub("Keystone-1.0")
local P, M = C.Plugin, C.Model
local F = K.Format

local CLASS_TEXTURE = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES"
local SPEECH_ICON = "Interface\\GossipFrame\\GossipGossipIcon"
local COIN_ICON = "Interface\\Icons\\INV_Misc_Coin_01"
local XP_ICON = "Interface\\Icons\\XP_Icon"
local REP_ICON = "Interface\\Icons\\INV_Misc_Note_01"
local SKILL_ICON = "Interface\\Icons\\INV_Misc_Book_09"
local BAG_ICON = "Interface\\Icons\\INV_Misc_Bag_08"
local QUEST_ICON = "Interface\\GossipFrame\\AvailableQuestIcon"
local DOT = " \194\183 "    -- ·
local TIMES = "\195\151"    -- ×

-- Icons in text ---------------------------------------------------------------------------------------------------
local function icon(tex, size, plain)
  if tex == nil then return "" end
  if plain then return ("|T%s:%d:%d|t"):format(tostring(tex), size, size) end
  return ("|T%s:%d:%d:0:0:64:64:5:59:5:59|t"):format(tostring(tex), size, size)
end
C.Icon = icon

local classIcons = {}
local function classIcon(class, size)
  if type(class) ~= "string" then return "" end
  local key = class .. size
  if classIcons[key] then return classIcons[key] end
  local atlas = "classicon-" .. class:lower()
  local text = ""
  if K.HasAtlas(atlas) then
    text = ("|A:%s:%d:%d|a"):format(atlas, size, size)
  elseif CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class] then
    local c = CLASS_ICON_TCOORDS[class]
    text = ("|T%s:%d:%d:0:0:256:256:%d:%d:%d:%d|t"):format(CLASS_TEXTURE, size, size,
      math.floor(c[1] * 256 + 0.5), math.floor(c[2] * 256 + 0.5), math.floor(c[3] * 256 + 0.5), math.floor(c[4] * 256 + 0.5))
  end
  classIcons[key] = text
  return text
end
C.ClassIcon = classIcon

local itemIcons, spellIcons = {}, {}
local function itemIcon(id)
  id = tonumber(id)
  if not id then return nil end
  if itemIcons[id] ~= nil then return itemIcons[id] or nil end
  local tex
  if C_Item and C_Item.GetItemIconByID then tex = K.SafeCall(C_Item.GetItemIconByID, id) end
  if tex == nil and GetItemIcon then tex = K.SafeCall(GetItemIcon, id) end
  if K.IsSecret(tex) then tex = nil end
  if tex ~= nil then itemIcons[id] = tex end -- an item not cached yet is asked again next time
  return tex
end
local function spellIcon(id)
  id = tonumber(id)
  if not id then return nil end
  if spellIcons[id] ~= nil then return spellIcons[id] or nil end
  local tex
  if C_Spell and C_Spell.GetSpellTexture then tex = K.SafeCall(C_Spell.GetSpellTexture, id) end
  if tex == nil and GetSpellTexture then tex = K.SafeCall(GetSpellTexture, id) end
  if K.IsSecret(tex) then tex = nil end
  spellIcons[id] = tex or false
  return tex
end

-- Colors ----------------------------------------------------------------------------------------------------------
local function hex(r, g, b)
  return ("%02X%02X%02X"):format(math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end
C.Hex = hex

function P:ReadColors()
  local Theme = self.ctx:Theme()
  local c = {}
  c.text, c.text2, c.muted = Theme:Hex("text"), Theme:Hex("text2"), Theme:Hex("textMuted")
  c.success, c.danger, c.info, c.warning, c.accent = Theme:Hex("success"), Theme:Hex("danger"), Theme:Hex("info"),
    Theme:Hex("warning"), Theme:Hex("accent")
  self.colors = c
  return c
end

local function muted(self, text) return F.Color(self.colors.muted, text) end

-- The line's text color: the chat color toward a light grey (Soft), the game's, or the theme's.
function P:TextRGB(line)
  local mode = self.opts.textColor
  if mode == "theme" then return K.HexToRGB(self.colors.text) end
  local r, g, b = line.r or 1, line.g or 1, line.b or 1
  if mode == "soft" then return M.SoftRGB(r, g, b, (self.opts.softWhite or 70) / 100) end
  return r, g, b
end

local classHex = {}
local function nameHex(self, line)
  if line.class then
    local h = classHex[line.class]
    if h == nil then
      local r, g, b = K.ClassColor(line.class)
      h = r and hex(r, g, b) or false
      classHex[line.class] = h
    end
    if h then return h end
  end
  return hex(line.r or 1, line.g or 1, line.b or 1)
end

-- The name as a link of the game's own kind (with the line id, so the player menu can report the line).
local function nameLink(self, line, name, full, size)
  local shown = F.Color(nameHex(self, line), name)
  local pre = (self.opts.classIcons and line.class) and (classIcon(line.class, size) .. " ") or ""
  if line.type:match("^BN_") or not full then return pre .. shown end
  local link
  if GetPlayerLink then link = K.SafeCall(GetPlayerLink, full, shown, line.lineID, line.chatGroup, line.chatTarget) end
  if type(link) ~= "string" or K.IsSecret(link) then
    link = ("|Hplayer:%s:%s:%s:%s|h%s|h"):format(full, tostring(line.lineID or 0), tostring(line.chatGroup or ""),
      tostring(line.chatTarget or ""), shown)
  end
  return pre .. link
end

-- A message with its link icons and web addresses (line.urls keeps the addresses for their clicks).
local function decorate(self, line, msg, size)
  if self.opts.linkIcons then
    msg = msg:gsub("|Hitem:(%d+)", function(id) return icon(itemIcon(id), size) .. "|Hitem:" .. id end)
    msg = msg:gsub("|Hspell:(%d+)", function(id) return icon(spellIcon(id), size) .. "|Hspell:" .. id end)
    msg = msg:gsub("|Hquest:", function() return icon(QUEST_ICON, size, true) .. "|Hquest:" end)
  end
  if self.opts.urls and not line.secret then
    line.urls = {}
    msg = M.LinkURLs(msg, line.urls, "7FC8FF")
  end
  return msg
end

local TAG_HEX = { sell = "FFC94D", buy = "7FB2FF", grp = "5EE0A0" }

-- The text of a line (after its chip); cont: a line under the one before it, without the name. Cached on the line
-- for its version and the current style.
function P:LineText(line, size, cont)
  local key = cont and "textCont" or "text"
  if line[key .. "For"] == self.styleVersion and line[key .. "Version"] == line.version then return line[key] end
  local out
  local g = line.game
  if g then
    if g.kind == "loot" then
      local id = type(g.link) == "string" and g.link:match("item:(%d+)")
      out = icon(id and itemIcon(id) or BAG_ICON, size) .. " " .. muted(self, "Looted") .. " " .. decorate(self, line, g.link or "", size)
        .. ((g.n or 1) > 1 and (" " .. F.Color(self.colors.text2, TIMES .. g.n)) or "")
    elseif g.kind == "money" then
      out = icon(COIN_ICON, size) .. " " .. muted(self, "Money") .. " +" .. F.Money(g.copper or 0)
        .. ((g.loots or 1) > 1 and muted(self, DOT .. "from " .. g.loots .. " loots") or "")
    elseif g.kind == "xp" then
      out = icon(XP_ICON, size) .. " " .. F.Color(self.colors.info, "+" .. F.Number(g.amount or 0) .. " XP")
        .. (g.text and muted(self, DOT .. g.text) or "")
    elseif g.kind == "rep" then
      out = icon(REP_ICON, size) .. " " .. (g.text or "") .. " " .. F.Color(self.colors.success, "+" .. F.Number(g.amount or 0))
    elseif g.kind == "skill" then
      out = icon(SKILL_ICON, size) .. " " .. (g.text or "") .. " " .. F.Color(self.colors.success, tostring(g.amount or ""))
    elseif g.kind == "online" or g.kind == "offline" then
      local on = g.kind == "online"
      out = F.Color(on and self.colors.success or self.colors.muted, on and "Online:" or "Offline:") .. " "
        .. table.concat(g.names, ", ")
    end
  elseif line.npc then
    out = icon(SPEECH_ICON, size, true) .. " " .. (line.raw or "")
  elseif line.cat == "game" or M.NOTICE[line.type] or not line.name then
    out = decorate(self, line, line.raw or line.msg or "", size)
  else
    local parts = {}
    local name = line.name
    if line.mention then parts[#parts + 1] = F.Color(self.colors.warning, "@") end
    if line.type == "TEXT_EMOTE" then
      local msg = decorate(self, line, line.msg or "", size)
      local link = nameLink(self, line, line.name, line.full, size)
      local s, e = msg:find(line.name, 1, true)
      if s then msg = msg:sub(1, s - 1) .. link .. msg:sub(e + 1) end
      parts[#parts + 1] = msg
    else
      if not cont then
        if line.type == "WHISPER_INFORM" or line.type == "BN_WHISPER_INFORM" then
          parts[#parts + 1] = nameLink(self, { type = line.type, r = line.r, g = line.g, b = line.b, lineID = line.lineID,
            chatGroup = line.chatGroup, chatTarget = line.chatTarget }, line.to or "", line.full, size)
        else
          local shown = nameLink(self, line, name or "", line.full, size)
          if line.mine then shown = "|cff" .. self.colors.text2 .. M.Strip(shown) .. "|r" end
          parts[#parts + 1] = shown
        end
        -- A colon after the name: a white name (a priest's) still ends where the message starts.
        parts[#parts + 1] = muted(self, ":") .. " "
      end
      if line.tag and self.opts.tags then
        parts[#parts + 1] = F.Color(TAG_HEX[line.tag], (M.TAG_LABEL[line.tag] .. (line.tagName and (" " .. line.tagName) or "")):upper()) .. "  "
      end
      parts[#parts + 1] = decorate(self, line, line.msg or "", size)
    end
    if (line.count or 1) > 1 and self.opts.repeats then
      parts[#parts + 1] = "  " .. F.Color(self.colors.text2, TIMES .. line.count)
        .. muted(self, " since " .. date("%H:%M", line.first or line.t))
    end
    out = table.concat(parts)
  end
  line[key], line[key .. "For"], line[key .. "Version"] = out or "", self.styleVersion, line.version
  return line[key]
end

-- Rows ------------------------------------------------------------------------------------------------------------
local fs = function(parent, layer) return C.FontString(parent, layer) end

function P:NewRow(parent)
  local row = CreateFrame("Button", nil, parent)
  row:RegisterForClicks("AnyUp")
  row:SetHyperlinksEnabled(true)
  row.bg = row:CreateTexture(nil, "BACKGROUND")
  row.bg:SetAllPoints()
  row.stripe = row:CreateTexture(nil, "ARTWORK")
  row.stripe:SetWidth(3)
  row.chipBg = row:CreateTexture(nil, "ARTWORK")
  row.chip = fs(row)
  row.time = fs(row)
  row.time:SetJustifyH("LEFT")
  row.text = fs(row)
  row.text:SetJustifyH("LEFT")
  row.text:SetJustifyV("TOP")
  row.ruleL = row:CreateTexture(nil, "ARTWORK")
  row.ruleR = row:CreateTexture(nil, "ARTWORK")
  row:SetScript("OnEnter", function(r) P:RowEnter(r) end)
  row:SetScript("OnLeave", function(r) P:RowLeave(r) end)
  row:SetScript("OnClick", function(r, button) P:RowClick(r, button) end)
  row:SetScript("OnHyperlinkClick", function(r, link, text, button) P:LinkClick(r, link, text, button) end)
  row:SetScript("OnHyperlinkEnter", function(r, link, text) P:LinkEnter(r, link, text) end)
  row:SetScript("OnHyperlinkLeave", function(r) P:LinkLeave(r) end)
  row:EnableMouseWheel(true)
  row:SetScript("OnMouseWheel", function(_, delta) P:Scroll(delta) end)
  return row
end

function P:ApplyRowFonts(row)
  local ctx = self.ctx
  local t = ctx:TextValues("msg", { role = "body", over = self.look ~= nil })
  if (t.font == nil or t.font == "") and self.advanced and self.advanced.font then t.font = self.advanced.font end
  ctx:Theme():ApplyText(t, row.text)
  if self.look == "blizzard" and (t.font == nil or t.font == "") and STANDARD_TEXT_FONT then
    row.text:SetFont(STANDARD_TEXT_FONT, t.size or 13, "OUTLINE")
  end
  local file, size, flags = row.text:GetFont()
  if file then
    local small = math.max(7, (t.size or 13) - 3)
    row.chip:SetFont(file, small, "")
    row.time:SetFont(file, small, flags)
  end
  row.fontVersion = self.fontVersion
end

-- Fills a row with an item and returns its height, for a row width w.
function P:FillRow(row, item, w)
  if row.fontVersion ~= self.fontVersion then self:ApplyRowFonts(row) end
  row.item, row.line = item, item.line
  local c = self.colors
  local lh = self.lineH
  local size = math.max(10, (self.ctx:Get("msgSize") or 13) + 1)
  row.text:ClearAllPoints()
  row.ruleL:Hide()
  row.ruleR:Hide()
  row.chip:Hide()
  row.chipBg:Hide()
  row.time:Hide()
  row:SetAlpha(1)

  if item.kind == "divider" then
    row.stripe:Hide()
    row.bg:SetColorTexture(0, 0, 0, 0)
    local text, hexc
    if item.style == "new" then text, hexc = "New", c.danger
    elseif item.style == "reload" then text, hexc = "reloaded " .. date("%H:%M", item.t), c.muted
    else text, hexc = date("%H:%M", item.t), c.muted end
    row.text:SetWordWrap(false)
    row.text:SetJustifyH("CENTER")
    row.text:SetPoint("CENTER", row, "CENTER", 0, 0)
    row.text:SetText(text)
    row.text:SetTextColor(K.HexToRGB(hexc))
    local tw = math.ceil(row.text:GetStringWidth()) + 12
    local r, g, b = K.HexToRGB(hexc)
    for i, rule in ipairs({ row.ruleL, row.ruleR }) do
      rule:SetHeight(1)
      rule:ClearAllPoints()
      if i == 1 then
        rule:SetPoint("LEFT", row, "LEFT", 6, 0)
        rule:SetPoint("RIGHT", row, "CENTER", -tw / 2, 0)
      else
        rule:SetPoint("LEFT", row, "CENTER", tw / 2, 0)
        rule:SetPoint("RIGHT", row, "RIGHT", -6, 0)
      end
      rule:SetColorTexture(r, g, b, item.style == "new" and 0.6 or 0.25)
      rule:Show()
    end
    return math.max(14, lh - 2)
  end

  local line = item.line
  row.text:SetJustifyH("LEFT")
  row.stripe:Show()
  row.stripe:SetColorTexture(line.r or 1, line.g or 1, line.b or 1, line.cat == "game" and 0.55 or 0.9)
  row.stripe:ClearAllPoints()
  row.stripe:SetPoint("TOPLEFT", row, "TOPLEFT", 1, item.cont and 0 or -2)
  row.stripe:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 1, item.joined and 0 or 2)

  local x = 7
  if self.opts.time == "every" then
    row.time:SetText(date("%H:%M", line.t))
    row.time:SetTextColor(K.HexToRGB(c.muted))
    row.time:ClearAllPoints()
    row.time:SetPoint("TOPLEFT", row, "TOPLEFT", x, -3)
    row.time:Show()
    x = x + math.ceil(row.time:GetStringWidth()) + 5
  end
  local chip = not item.cont and M.Chip(line, self.opts.chips, self.opts.labels)
  if chip then
    row.chip:SetText(chip)
    row.chip:SetTextColor(0.05, 0.05, 0.07)
    local cw = math.max(14, math.ceil(row.chip:GetStringWidth()) + 7)
    row.chipBg:ClearAllPoints()
    row.chipBg:SetPoint("TOPLEFT", row, "TOPLEFT", x, -(lh - 13) / 2)
    row.chipBg:SetSize(cw, 13)
    row.chipBg:SetColorTexture(line.r or 1, line.g or 1, line.b or 1, 0.92)
    row.chipBg:Show()
    row.chip:ClearAllPoints()
    row.chip:SetPoint("CENTER", row.chipBg, "CENTER", 0, 0)
    row.chip:Show()
    x = x + cw + 5
  elseif item.cont then
    x = x + (self.contIndent or 0)
  end

  row.text:SetPoint("TOPLEFT", row, "TOPLEFT", x, -(lh - (self.textH or 13)) / 2)
  local textW = math.max(20, w - x - 4)
  row.text:SetWidth(textW)
  local h
  if line.secret then
    -- The game's own text, as it is: never measured, read or wrapped.
    row.text:SetWordWrap(false)
    row.text:SetText(line.raw)
    h = lh
  else
    row.text:SetWordWrap(true)
    row.text:SetText(self:LineText(line, size, item.cont))
    local sh = row.text:GetStringHeight()
    if K.IsSecret(sh) or type(sh) ~= "number" then sh = self.textH or 13 end
    h = math.max(lh, math.ceil(sh) + (lh - (self.textH or 13)))
  end
  row.text:SetTextColor(self:TextRGB(line))
  self:RowBackground(row)
  return h
end

function P:RowBackground(row)
  local line = row.line
  local c = self.colors
  if line and line.mention then
    local r, g, b = K.HexToRGB(c.warning)
    row.bg:SetColorTexture(r, g, b, 0.13)
  elseif line and line.type == "RAID_WARNING" then
    local r, g, b = K.HexToRGB(c.warning)
    row.bg:SetColorTexture(r, g, b, 0.08)
  else
    row.bg:SetColorTexture(0, 0, 0, 0)
  end
end

-- Mouse -----------------------------------------------------------------------------------------------------------
function P:RowEnter(row)
  if row.line then row.bg:SetColorTexture(1, 1, 1, 0.06) end
  self:Wake()
  if not row.line then return end
  if not (self.opts.lineTips or IsShiftKeyDown()) then return end
  local line = row.line
  local tip = self.ctx:Tooltip(row, { suppressed = false })
  tip:Title(date("%H:%M:%S", line.t))
  if line.secret then
    tip:State("info", "The game hides this line's text and sender from addons here")
  elseif (line.count or 1) > 1 then
    tip:Row("Repeated", ("%d times since %s"):format(line.count, date("%H:%M", line.first or line.t)))
  end
  if line.sample then tip:State("info", "A sample line (/ks chat test)") end
  if line.name and not line.secret and line.cat ~= "game" and not line.mine then tip:Hint("LeftButton", nil, "Click the name to whisper") end
  if self.opts.clickCopy and not line.secret then tip:Hint("LeftButton", "Ctrl", "Copy this line") end
  tip:Hint("Wheel", nil, "Scroll back")
  tip:Hint("RightButton", nil, "Settings")
  tip:Show()
end

function P:RowLeave(row)
  self:RowBackground(row)
  self.ctx:HideTooltip(row)
end

-- A click on a link reaches the row too: the row waits a moment and leaves a click that was a link's.
function P:RowClick(row, button)
  local at = GetTime()
  local ctrl = IsControlKeyDown()
  self.ctx:After(0, function()
    if row.linkAt == at then return end
    if button == "RightButton" then
      self.ctx:OpenSettings()
    elseif button == "LeftButton" and ctrl and self.opts.clickCopy and row.line and not row.line.secret then
      self:Copy(M.CopyText(row.line, date("%H:%M", row.line.t)), "Ctrl+C to copy this line")
    end
  end)
end

function P:LinkClick(row, link, text, button)
  row.linkAt = GetTime()
  if type(link) ~= "string" or K.IsSecret(link) then return end
  local n = link:match("^kschaturl:(%d+)")
  if n then
    local url = row.line and row.line.urls and row.line.urls[tonumber(n)]
    if url then self:Copy(url, "Ctrl+C to copy: the game doesn't let addons copy") end
    return
  end
  if SetItemRef then K.SafeCall(SetItemRef, link, text, button, DEFAULT_CHAT_FRAME) end
end

local GAME_TIP = { item = true, spell = true, quest = true, achievement = true, enchant = true, currency = true,
  talent = true, unit = true, instancelock = true }

function P:LinkEnter(row, link)
  if type(link) ~= "string" or K.IsSecret(link) then return end
  local kind = link:match("^(%a+):")
  if GAME_TIP[kind] and GameTooltip and not self.ctx:TooltipSuppressed() then
    GameTooltip:SetOwner(row, "ANCHOR_CURSOR")
    K.SafeCall(GameTooltip.SetHyperlink, GameTooltip, link)
    GameTooltip:Show()
    self.gameTip = true
    return
  end
  local tip = self.ctx:Tooltip(row)
  if kind == "kschaturl" then
    local url = row.line and row.line.urls and row.line.urls[tonumber(link:match("(%d+)$"))]
    tip:Title(url or "A web address")
    tip:Hint("LeftButton", nil, "Show it to copy")
  elseif kind == "player" then
    local line = row.line
    local name = line and (line.type == "WHISPER_INFORM" and line.to or line.name) or link:match("^player:([^:]+)")
    local class = line and line.type ~= "WHISPER_INFORM" and line.class
    tip:Title((class and (classIcon(class, 16) .. " ") or "") .. F.Color(line and nameHex(self, { class = class, r = line.r,
      g = line.g, b = line.b }) or self.colors.text, name or ""))
    if class then
      local _, localized = K.SafeCall(GetPlayerInfoByGUID, line.guid or "")
      tip:Row("Class", (type(localized) == "string" and not K.IsSecret(localized)) and localized
        or (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class]) or class)
    end
    local chip = line and M.Chip(line, "words")
    if line and line.chan then tip:Row("Channel", line.chan) elseif chip then tip:Row("In", M.CHIP_NAME[line.type] or chip) end
    tip:Hint("LeftButton", nil, "Whisper")
    tip:Hint("LeftButton", "Shift", "Who is this")
    tip:Hint("RightButton", nil, "The game's player menu")
  else
    return
  end
  tip:Show()
end

function P:LinkLeave(row)
  if self.gameTip and GameTooltip then GameTooltip:Hide() end
  self.gameTip = nil
  self.ctx:HideTooltip(row)
end

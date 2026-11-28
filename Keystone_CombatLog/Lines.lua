-- Keystone Combat Log: one line's look and tooltip (docs/COMBATLOG.md §3). Every line reads left to right in the
-- same order: a stripe for whose line it is, the time, the spell's icon and name, the people (who, then whom), the
-- tags, the amount on the right in the number face. "You" is never written: the stripe says it.
--
-- Icons are the game's art only: spell and item icons, the class icons, raid target marks, and a spell icon for each
-- school where a line has no spell. A name or amount the game keeps secret goes to its own font string as it is
-- (never into a concatenated text, never compared).
local _, C = ...
local K = LibStub("Keystone-1.0")
local P, M = C.Plugin, C.Model
local F = K.Format

C.SKULL = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8"
C.STAR = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1"
local CLASS_TEXTURE = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES"
-- A game spell icon per school, for lines that name a school but no spell (Player events mode, melee).
local SCHOOL_ICON = {
  physical = "Interface\\Icons\\INV_Sword_04", holy = "Interface\\Icons\\Spell_Holy_HolyBolt",
  fire = "Interface\\Icons\\Spell_Fire_FlameBolt", nature = "Interface\\Icons\\Spell_Nature_Lightning",
  frost = "Interface\\Icons\\Spell_Frost_FrostBolt02", shadow = "Interface\\Icons\\Spell_Shadow_ShadowBolt",
  arcane = "Interface\\Icons\\Spell_Nature_StarFall",
}
local AVOID_ICON = "Interface\\Icons\\Ability_Defend"
local COIN_ICON = "Interface\\Icons\\INV_Misc_Coin_01"
local NOTE_ICON = "Interface\\Icons\\INV_Misc_Note_01"
local ARROW = " \194\187 " -- », between who and whom
local TIMES = "\195\151"    -- ×
local DOT = " \194\183 "    -- ·

-- Icons ---------------------------------------------------------------------------------------------------------
-- An icon in a text: game icons cropped square (0.08 to 0.92, as every Keystone icon); plain: the whole texture
-- (raid target marks).
function C.Icon(tex, size, plain)
  if tex == nil then return "" end
  size = size or 14
  if plain then return ("|T%s:%d:%d|t"):format(tostring(tex), size, size) end
  return ("|T%s:%d:%d:0:0:64:64:5:59:5:59|t"):format(tostring(tex), size, size)
end

local spellIcons = {}
local function spellIcon(ev)
  local key = (type(ev.spellId) == "number" and ev.spellId > 0) and ev.spellId or ev.spellName
  if key == nil then return nil end
  local cached = spellIcons[key]
  if cached ~= nil then return cached or nil end
  local tex
  if C_Spell and C_Spell.GetSpellTexture then tex = K.SafeCall(C_Spell.GetSpellTexture, key) end
  if tex == nil and GetSpellTexture then tex = K.SafeCall(GetSpellTexture, key) end
  if K.IsSecret(tex) or not (type(tex) == "number" or type(tex) == "string") then tex = nil end
  spellIcons[key] = tex or false
  return tex
end

local function itemIcon(link)
  local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
  if not id then return nil end
  local tex
  if C_Item and C_Item.GetItemIconByID then tex = K.SafeCall(C_Item.GetItemIconByID, id) end
  if tex == nil and GetItemIcon then tex = K.SafeCall(GetItemIcon, id) end
  if K.IsSecret(tex) then return nil end
  return tex
end

local classIcons = {}
local function classIcon(class, size)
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

-- Colors --------------------------------------------------------------------------------------------------------
local function hex(r, g, b)
  return ("%02X%02X%02X"):format(math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end

-- The game's school color for a mask (its combat log's table when loaded, else the same values).
local schoolHex = {}
function C.SchoolHex(mask)
  local bit = M.SchoolBit(mask)
  if not bit then return nil end
  if schoolHex[bit] then return schoolHex[bit] end
  local game = COMBATLOG_DEFAULT_COLORS and COMBATLOG_DEFAULT_COLORS.schoolColoring
  local c = game and game[bit]
  local h = (c and type(c.r) == "number") and hex(c.r, c.g, c.b) or M.SCHOOL_HEX[M.SCHOOL_KEY[bit]]
  schoolHex[bit] = h
  return h
end

-- The game's reaction colors (FACTION_BAR_COLORS) for creatures.
local REACTION_INDEX = { hostile = 2, neutral = 4, friendly = 5 }
local REACTION_HEX = { hostile = "CC4C38", neutral = "E6B300", friendly = "00991A" }
local function reactionHex(reaction)
  local i = REACTION_INDEX[reaction or "hostile"]
  local c = FACTION_BAR_COLORS and FACTION_BAR_COLORS[i]
  if c and type(c.r) == "number" then return hex(c.r, c.g, c.b) end
  return REACTION_HEX[reaction or "hostile"]
end

local classHex = {}
local function nameHex(self, u)
  if u.player and u.class and self.opts.classNames then
    local h = classHex[u.class]
    if h == nil then
      local r, g, b = K.ClassColor(u.class)
      h = r and hex(r, g, b) or false
      classHex[u.class] = h
    end
    if h then return h end
  end
  if u.player or u.pet then return self.colors.text end
  return reactionHex(u.reaction)
end

-- The theme's colors for this draw (the stripes are Keystone's semantic roles), read once per restyle.
local DIR_TOKEN = { out = "accent", ["in"] = "danger", heal = "success", key = "warning", info = "info",
  target = "textMuted", other = "textMuted" }
function P:ReadColors()
  local Theme = self.ctx:Theme()
  local c = {}
  for dir, token in pairs(DIR_TOKEN) do c[dir] = Theme:Hex(token) end
  c.text, c.text2, c.muted = Theme:Hex("text"), Theme:Hex("text2"), Theme:Hex("textMuted")
  c.success, c.danger, c.info, c.warning = Theme:Hex("success"), Theme:Hex("danger"), Theme:Hex("info"), Theme:Hex("warning")
  self.colors = c
  return c
end

local function muted(self, text) return F.Color(self.colors.muted, text) end

-- A unit in a line: its icon and its name, colored; "" for a unit whose name is secret (drawn on its own).
local function unitText(self, u, size)
  if not u or u.secret or type(u.name) ~= "string" then return "" end
  local icon = ""
  if u.player and u.class then icon = classIcon(u.class, size) .. " "
  elseif not u.player and not u.pet then icon = C.Icon(C.SKULL, size - 2, true) .. " " end
  return icon .. F.Color(nameHex(self, u), u.name)
end

-- The amount's color for a line.
function P:AmountHex(ev, dir)
  local mode = self.opts.amountColor
  if mode == "white" then return "FFFFFF" end
  if mode == "direction" then return self.colors[dir or M.Direction(ev)] or self.colors.text end
  if ev.kind == "heal" then return self.colors.success end
  return C.SchoolHex(ev.school) or self.colors.text
end

-- Rows ----------------------------------------------------------------------------------------------------------
function P:NewRow(parent)
  local row = CreateFrame("Button", nil, parent)
  row:RegisterForClicks("AnyUp")
  row.bg = row:CreateTexture(nil, "BACKGROUND")
  row.bg:SetAllPoints()
  row.meter = row:CreateTexture(nil, "BORDER")
  row.meter:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, -2)
  row.meter:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 2)
  row.stripe = row:CreateTexture(nil, "ARTWORK")
  row.stripe:SetWidth(3)
  row.stripe:SetPoint("TOPLEFT", row, "TOPLEFT", 1, -3)
  row.stripe:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 1, 3)
  local fs = C.FontString
  row.time = fs(row)
  row.time:SetJustifyH("LEFT")
  row.text = fs(row)
  row.text:SetJustifyH("LEFT")
  row.hidden = fs(row)
  row.hidden:SetJustifyH("LEFT")
  row.tag = fs(row)
  row.tag:SetJustifyH("RIGHT")
  row.amount = fs(row)
  row.amount:SetJustifyH("RIGHT")
  row.amount:SetPoint("RIGHT", row, "RIGHT", -4, 0)
  row.tag:SetPoint("RIGHT", row.amount, "LEFT", -4, 0)
  row:SetScript("OnEnter", function(r)
    r.bg:SetColorTexture(1, 1, 1, 0.07)
    P:LineTooltip(r)
  end)
  row:SetScript("OnLeave", function(r)
    P:RowBackground(r)
    P.ctx:HideTooltip(r)
  end)
  row:SetScript("OnClick", function(r, button) P:Click(r.line, button) end)
  row:EnableMouseWheel(true)
  row:SetScript("OnMouseWheel", function(_, delta) P:Scroll(delta) end)
  return row
end

function P:RowBackground(row)
  local line = row.line
  if line and not line.fight and line.dir == "key" then
    local r, g, b = K.HexToRGB(self.colors.warning)
    row.bg:SetColorTexture(r, g, b, 0.08)
  elseif line and line.fight then
    row.bg:SetColorTexture(1, 1, 1, 0.04)
  else
    row.bg:SetColorTexture(0, 0, 0, 0)
  end
end

-- The amount on a font string: plain ones formatted, secret ones handed to the widget as they are.
function P:SetAmount(s, ev, total, crit, big)
  local file = self.amountFont
  if ev.kind == "miss" then
    s:SetText(ev.miss or "")
    s:SetTextColor(K.HexToRGB(self.colors.text2))
    if file then s:SetFont(file[1], file[2], file[3]) end
    return
  end
  local sign = ev.kind == "heal" and "+" or ((ev.dst and ev.dst.me) and F.MINUS or "")
  if ev.secret then
    if not pcall(s.SetFormattedText, s, sign .. "%s", ev.amount) then s:SetText(F.MISSING) end
  else
    s:SetText(sign .. F.Number(total or ev.amount or 0))
  end
  s:SetTextColor(K.HexToRGB(self:AmountHex(ev)))
  if file then
    local grow = (big and self.opts.bigHits) and 3 or ((crit and self.opts.crits ~= "off") and 2 or 0)
    s:SetFont(file[1], file[2] + grow, file[3])
  end
end

local function timeText(self, line)
  local mode = self.opts.time
  if mode == "off" then return nil end
  if mode == "fight" and line.fightStart then return F.Countdown(line.first - line.fightStart) end
  local wall = line.ev and line.ev.wall
  if wall and date then return date("%H:%M", wall) end
  return ""
end

-- The line's text and, for a secret name, the name on its own.
local parts = {}
local function add(text) parts[#parts + 1] = text end

function P:LineText(line, size)
  for i = #parts, 1, -1 do parts[i] = nil end
  local ev = line.ev
  local kind = ev.kind
  local hidden
  if kind == "dmg" or kind == "heal" or kind == "miss" then
    local icon = spellIcon(ev)
    local label = ev.spellName or (ev.swing and "Melee")
    if icon then add(C.Icon(icon, size)) end
    if not label then
      local key = M.SchoolKey(ev.school)
      if not icon then add(C.Icon(key and SCHOOL_ICON[key] or AVOID_ICON, size)) end
      label = muted(self, kind == "heal" and "Healed" or (key and M.SCHOOL_NAME[key]) or "Hit")
    end
    add(" " .. label)
    if ev.periodic and line.count > 1 then add(muted(self, DOT .. line.count .. " ticks"))
    elseif line.count > 1 then add(" " .. muted(self, TIMES .. line.count)) end
    if ev.src and not ev.src.me then add("  " .. unitText(self, ev.src, size)) end
    if ev.dst and not ev.dst.me then
      add(muted(self, ARROW))
      if ev.dst.secret then hidden = ev.dst else add(unitText(self, ev.dst, size)) end
    end
  elseif kind == "cast" then
    add(C.Icon(spellIcon(ev), size) .. " " .. (ev.spellName or "") .. " " .. muted(self, "cast"))
  elseif kind == "interrupt" then
    local stopped = { spellId = ev.extraId, spellName = ev.extraName }
    add(C.Icon(spellIcon(stopped) or AVOID_ICON, size) .. " " .. (ev.extraName or "A cast") .. " " .. muted(self, "stopped"))
    if ev.src then add(" " .. muted(self, "by") .. " " .. unitText(self, ev.src, size)) end
    if ev.dst then
      add(muted(self, DOT))
      if ev.dst.secret then hidden = ev.dst else add(unitText(self, ev.dst, size)) end
    end
  elseif kind == "death" then
    add(C.Icon(C.SKULL, size, true) .. " ")
    if ev.dst and ev.dst.me then
      add(F.Color(self.colors.danger, "You died"))
      if ev.recap then add(muted(self, DOT .. "click for the recap")) end
    else
      add(unitText(self, ev.dst, size) .. " " .. muted(self, "died"))
    end
  elseif kind == "kill" then
    add(C.Icon(C.SKULL, size, true) .. " " .. muted(self, "Killed") .. " " .. unitText(self, ev.dst, size))
    if ev.src and ev.src.me then add(muted(self, DOT .. "your killing blow"))
    elseif ev.src then add(muted(self, DOT .. "killing blow by") .. " " .. unitText(self, ev.src, size)) end
  elseif kind == "xp" then
    add(C.Icon(C.STAR, size, true) .. " Experience")
    if ev.text then add(muted(self, DOT .. ev.text)) end
  elseif kind == "loot" then
    add(C.Icon(itemIcon(ev.text), size) .. " " .. (ev.text or ""))
    if (ev.n or 1) > 1 then add(" " .. muted(self, TIMES .. ev.n)) end
  elseif kind == "money" then
    add(C.Icon(COIN_ICON, size) .. " Money")
  elseif kind == "rep" or kind == "skill" then
    add(C.Icon(NOTE_ICON, size) .. " " .. (ev.text or ""))
  end
  return table.concat(parts), hidden
end

-- The amount column's text for lines that aren't hits (XP, money, reputation, skill).
local function infoAmount(self, ev)
  if ev.kind == "xp" then return F.Color(self.colors.info, "+" .. F.Number(ev.amount or 0) .. " XP") end
  if ev.kind == "money" then return F.Money(ev.copper or 0) end
  if ev.kind == "rep" then return F.Color(self.colors.success, "+" .. F.Number(ev.amount or 0) .. " rep") end
  if ev.kind == "skill" then return F.Color(self.colors.success, tostring(ev.amount or "")) end
  return ""
end

local function fightText(self, f)
  local c = self.colors
  local function chip(label, value, h) return muted(self, label .. " ") .. F.Color(h or c.text, value) end
  -- Totals the game hid are left out (Model.EndFight), not shown as a dash in every fight.
  local out = { chip("Fight", F.Countdown(f.length)) }
  if f.done then
    out[#out + 1] = chip("Done", F.Short(f.done), c.out) .. (f.length >= 1 and muted(self, " " .. F.Short(f.done / f.length) .. "/s") or "")
  end
  if f.taken then out[#out + 1] = chip("Taken", F.Short(f.taken), c["in"]) end
  if f.healedOn then out[#out + 1] = chip("Healed", F.Short(f.healedOn), c.heal) end
  return table.concat(out, muted(self, DOT))
end

function P:FillRow(row, line, width)
  row.line = line
  if row.drawnLine == line and row.drawnVersion == line.version and row.drawn == self.styleVersion then return end
  row.drawnLine, row.drawnVersion, row.drawn = line, line.version, self.styleVersion
  local c = self.colors
  local size = math.max(10, (self.ctx:Get("nameSize") or 12) + 2)
  self:RowBackground(row)
  row.hidden:Hide()
  row.text:ClearAllPoints()

  if line.fight then
    row.stripe:Hide()
    row.meter:Hide()
    row.time:Hide()
    row.tag:SetText("")
    row.amount:SetText("")
    row.text:SetPoint("LEFT", row, "LEFT", 4, 0)
    row.text:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    row.text:SetJustifyH("CENTER")
    row.text:SetText(fightText(self, line.fight))
    return
  end

  local ev = line.ev
  row.stripe:Show()
  row.stripe:SetColorTexture(K.HexToRGB(c[line.dir] or c.muted))
  row.stripe:SetAlpha((line.dir == "other" or line.dir == "target") and 0.6 or 1)

  local t = timeText(self, line)
  row.time:ClearAllPoints()
  if t then
    row.time:SetPoint("LEFT", row, "LEFT", 7, 0)
    row.time:SetWidth(32)
    row.time:SetText(t)
    row.time:SetTextColor(K.HexToRGB(c.muted))
    row.time:Show()
    row.text:SetPoint("LEFT", row.time, "RIGHT", 2, 0)
  else
    row.time:Hide()
    row.text:SetPoint("LEFT", row, "LEFT", 8, 0)
  end
  row.text:SetPoint("RIGHT", row.tag, "LEFT", -6, 0)
  row.text:SetJustifyH("LEFT")

  -- Tags before the amount: what stopped part of it, overkill, the crit star.
  local tags = ""
  if ev.kind == "dmg" then
    if line.absorbed then tags = F.Short(line.absorbed) .. " absorbed" end
    if ev.stoppedBy then tags = ev.stoppedBy end
    if line.overkill then tags = (tags ~= "" and tags .. ", " or "") .. F.Short(line.overkill) .. " over" end
  end
  if tags ~= "" then tags = muted(self, tags) end
  local crit = line.crits > 0
  if crit and self.opts.crits == "star" then tags = tags .. " " .. C.Icon(C.STAR, size - 4, true) end
  row.tag:SetText(tags)

  if ev.kind == "dmg" or ev.kind == "heal" or ev.kind == "miss" then
    self:SetAmount(row.amount, ev, line.total, crit, line.big)
  else
    local file = self.amountFont
    if file then row.amount:SetFont(file[1], file[2], file[3]) end
    row.amount:SetTextColor(1, 1, 1)
    row.amount:SetText(infoAmount(self, ev))
  end

  local text, hidden = self:LineText(line, size)
  row.text:SetText(text)
  if line.dir == "other" then row.text:SetAlpha(0.8) else row.text:SetAlpha(1) end
  if hidden then
    -- A secret name goes after the text, on its own string.
    row.hidden:ClearAllPoints()
    row.hidden:SetPoint("LEFT", row.text, "LEFT", math.ceil(row.text:GetStringWidth()) + 2, 0)
    row.hidden:SetPoint("RIGHT", row.tag, "LEFT", -6, 0)
    row.hidden:SetText(hidden.name)
    row.hidden:SetTextColor(K.HexToRGB(nameHex(self, hidden)))
    row.hidden:Show()
  end

  local share = self.opts.bars and M.Share(line, self.state.fight or self.state.lastFight) or nil
  if share and share > 0 and width then
    row.meter:SetWidth(math.max(1, width * share))
    local r, g, b = K.HexToRGB(self:AmountHex(ev, line.dir))
    row.meter:SetColorTexture(r, g, b, 0.14)
    row.meter:Show()
  else
    row.meter:Hide()
  end
end

-- The death recap's text for one hit.
function P:RecapText(ev)
  local size = math.max(10, (self.ctx:Get("nameSize") or 12) + 2)
  local icon = spellIcon(ev)
  local key = M.SchoolKey(ev.school)
  local label = ev.spellName or (ev.swing and "Melee")
  local text = C.Icon(icon or (key and SCHOOL_ICON[key]) or AVOID_ICON, size) .. " "
    .. (label or muted(self, key and M.SCHOOL_NAME[key] or "Hit"))
  if ev.src and not ev.src.me then text = text .. "  " .. muted(self, "from") .. " " .. unitText(self, ev.src, size) end
  return text
end

-- The tooltip (DESIGN-LANGUAGE §6) ------------------------------------------------------------------------------
function P:LineTooltip(row)
  local line = row.line
  if not line then return end
  local tip = self.ctx:Tooltip(row)
  local o = self.opts
  if line.fight then
    local f = line.fight
    tip:Title("Fight")
    tip:Row("Length", F.Countdown(f.length))
    tip:Row("Done", f.done and F.Number(f.done) or F.MISSING)
    if f.done and f.length >= 1 then tip:Row("Per second", F.Number(f.done / f.length)) end
    tip:Row("Taken", f.taken and F.Number(f.taken) or F.MISSING)
    tip:Row("Healed on you", f.healedOn and F.Number(f.healedOn) or F.MISSING)
    if f.healedBy and f.healedBy > 0 then tip:Row("Your healing", F.Number(f.healedBy)) end
    if f.hidden then
      tip:State("info", "The game hides the amounts here: they show on each line but can't be added up")
    elseif not f.done then
      tip:State("info", "Done: the game doesn't say who hit your target here")
    end
  else
    local ev = line.ev
    local kind = ev.kind
    local size = 16
    if kind == "dmg" or kind == "heal" or kind == "miss" then
      local key = M.SchoolKey(ev.school)
      local name = ev.spellName or (ev.swing and "Melee")
        or (kind == "heal" and "Healing on you") or (key and (M.SCHOOL_NAME[key] .. " damage")) or "Hit"
      tip:Title(C.Icon(spellIcon(ev) or (key and SCHOOL_ICON[key]) or AVOID_ICON, size) .. " " .. name)
      if ev.src == nil and ev.spellName == nil and not ev.swing then
        tip:State("info", "The game gives no attacker or spell for this here")
      end
      if line.count > 1 then tip:State("label", ("%d %s merged"):format(line.count, ev.periodic and "ticks" or "hits")) end
      if ev.src and not ev.src.me then tip:Row("From", F.Color(nameHex(self, ev.src), ev.src.name or "")) end
      if ev.dst and not ev.dst.me and not ev.dst.secret then tip:Row("On", F.Color(nameHex(self, ev.dst), ev.dst.name or "")) end
      if ev.dst and ev.dst.secret then tip:Row("On", "your target") end
      if kind == "miss" then
        tip:Row("Result", ev.miss or "")
      elseif ev.secret then
        tip:State("info", "Hidden by the game: shown on the line, never added to totals")
      else
        tip:Row(line.count > 1 and "Total" or "Amount", F.Number(line.total))
        if line.count > 1 and #line.parts > 1 then
          local each = {}
          for i, n in ipairs(line.parts) do each[i] = F.Short(n) end
          tip:Row("Each", table.concat(each, DOT))
          tip:Row("Crits", ("%d of %d"):format(line.crits, line.count))
        elseif line.crits > 0 then
          tip:Row("Crit", "yes")
        end
        if line.absorbed then tip:Row("Absorbed", F.Number(line.absorbed)) end
        if ev.blocked then tip:Row("Blocked", F.Number(ev.blocked)) end
        if ev.resisted then tip:Row("Resisted", F.Number(ev.resisted)) end
        if line.overkill then tip:Row("Overkill", F.Number(line.overkill)) end
        if ev.overheal then tip:Row("Overhealing", F.Number(ev.overheal)) end
      end
      if key then tip:Row("School", F.Color(C.SchoolHex(ev.school) or self.colors.text, M.SCHOOL_NAME[key])) end
    elseif kind == "interrupt" then
      tip:Title("Interrupt")
      if ev.src then tip:Row("By", F.Color(nameHex(self, ev.src), ev.src.name or "")) end
      if ev.extraName then tip:Row("Stopped", ev.extraName) end
      if ev.dst and not ev.dst.secret then tip:Row("Caster", ev.dst.name or "") end
      if not ev.src then tip:State("info", "The game doesn't say who stopped it here") end
    elseif kind == "death" then
      tip:Title(ev.dst and ev.dst.me and "You died" or ((ev.dst and ev.dst.name or "") .. " died"))
      if ev.recap and ev.recap.total then tip:Row("Taken in the last seconds", F.Number(ev.recap.total)) end
    elseif kind == "kill" then
      tip:Title("Killed " .. (ev.dst and ev.dst.name or ""))
      if ev.src then tip:Row("Killing blow", ev.src.me and "yours" or (ev.src.name or "")) end
    elseif kind == "xp" then
      tip:Title("Experience")
      tip:Row("Gained", F.Number(ev.amount or 0))
      if ev.text then tip:Row("From", ev.text) end
    elseif kind == "loot" then
      tip:Title(ev.text or "Loot")
      if (ev.n or 1) > 1 then tip:Row("Count", tostring(ev.n)) end
    elseif kind == "money" then
      tip:Title("Money looted")
      tip:Row("Amount", F.Money(ev.copper or 0))
    elseif kind == "rep" then
      tip:Title(ev.text or "Reputation")
      tip:Row("Gained", "+" .. tostring(ev.amount or 0))
    elseif kind == "skill" then
      tip:Title(ev.text or "Skill")
      tip:Row("Now", tostring(ev.amount or ""))
    elseif kind == "cast" then
      tip:Title(ev.spellName or "Cast")
      tip:State("label", "a cast of yours went off")
    end
    if ev.sample then tip:State("info", "A sample line (/ks combat test)") end
  end
  if line.ev and line.ev.kind == "death" and line.ev.recap then
    tip:Hint("LeftButton", nil, "Open the death recap")
  elseif o.clickPause then
    tip:Hint("LeftButton", nil, self.paused and "Resume the log" or "Pause the log")
  end
  if o.clickLink then tip:Hint("LeftButton", "Shift", "Link this line to chat") end
  if o.clickClear then tip:Hint("LeftButton", "Ctrl", "Clear the log") end
  tip:Hint("Wheel", nil, "Scroll back")
  tip:Hint("RightButton", nil, "Settings")
  tip:Show()
end

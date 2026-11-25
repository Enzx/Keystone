-- Keystone raid frames: building a cell, its look, the layout of its parts, and the drawing calls a real cell (a
-- group header's secure button, kept up to date by Updates.lua) and a test raid cell (Preview.lua) share. The
-- drawing calls take plain values, or the game's values as they come (those go to widgets only), so both kinds of
-- cell are drawn by the same code.
local _, R = ...
local Model, P = R.Model, R.Plugin
local K = LibStub("Keystone-1.0")
local isSecret = K.IsSecret

local WHITE = "Interface\\Buttons\\WHITE8X8"
-- The game's status bar texture (X-Perl's raid bars use it on this client): the Blizzard look's bars.
local BLIZZARD_BAR = "Interface\\TargetingFrame\\UI-StatusBar"
local LEADER_ICON = "Interface\\GroupFrame\\UI-Group-LeaderIcon"
local ASSIST_ICON = "Interface\\GroupFrame\\UI-Group-AssistantIcon"
local MARKER_ICONS = "Interface\\TargetingFrame\\UI-RaidTargetingIcons"
local READY_ICONS = {
  ready = READY_CHECK_READY_TEXTURE or "Interface\\RaidFrame\\ReadyCheck-Ready",
  notready = READY_CHECK_NOT_READY_TEXTURE or "Interface\\RaidFrame\\ReadyCheck-NotReady",
  waiting = READY_CHECK_WAITING_TEXTURE or "Interface\\RaidFrame\\ReadyCheck-Waiting",
}
local GRAY = { 0.45, 0.45, 0.45 }
local DISPEL_EDGE, DISPEL_TINT = 2, 0.3

-- Edges ---------------------------------------------------------------------------------------------------------
-- An edge is four textures: top, bottom, left, right. The sides run between the top and bottom pieces, so no
-- corner is drawn twice (a half-transparent edge stays even).
local function ring(parent, layer, sublevel)
  local r = {}
  for i = 1, 4 do
    local t = parent:CreateTexture(nil, layer, nil, sublevel)
    t:SetTexture(WHITE)
    t:Hide()
    r[i] = t
  end
  return r
end

-- Places an edge thick pixels wide, inset pixels in from frame's sides.
local function placeRing(r, frame, inset, thick)
  local top, bottom, left, right = r[1], r[2], r[3], r[4]
  top:ClearAllPoints()
  top:SetPoint("TOPLEFT", frame, "TOPLEFT", inset, -inset)
  top:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -inset, -inset)
  top:SetHeight(thick)
  bottom:ClearAllPoints()
  bottom:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", inset, inset)
  bottom:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -inset, inset)
  bottom:SetHeight(thick)
  left:ClearAllPoints()
  left:SetPoint("TOPLEFT", frame, "TOPLEFT", inset, -(inset + thick))
  left:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", inset, inset + thick)
  left:SetWidth(thick)
  right:ClearAllPoints()
  right:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -inset, -(inset + thick))
  right:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -inset, inset + thick)
  right:SetWidth(thick)
end

local function colorRing(r, cr, cg, cb, ca)
  for i = 1, 4 do r[i]:SetVertexColor(cr, cg, cb, ca or 1) end
end

local function showRing(r, on)
  on = on and true or false
  for i = 1, 4 do r[i]:SetShown(on) end
end

local function bar(parent, level)
  local b = CreateFrame("StatusBar", nil, parent)
  b:SetFrameLevel(parent:GetFrameLevel() + level)
  b:SetMinMaxValues(0, 1)
  b:SetValue(0)
  return b
end

-- Building ------------------------------------------------------------------------------------------------------
-- The parts of a cell, on f: a header's secure button or a plain frame of the test raid. Nothing here is
-- protected, but a secure button is only built out of combat (Headers.lua).
function P:BuildCell(f)
  f.bg = f:CreateTexture(nil, "BACKGROUND")
  f.bg:SetAllPoints()
  f.bg:SetTexture(WHITE)
  f.outer = ring(f, "BORDER", 1)
  f.inner = ring(f, "BORDER", 2)

  -- The health bar draws its own track; heals and shields hang off the end of its fill, clipped to the bar.
  f.health = bar(f, 1)
  f.health:SetClipsChildren(true)
  f.track = f.health:CreateTexture(nil, "BACKGROUND")
  f.track:SetAllPoints()
  f.track:SetTexture(WHITE)
  f.mine, f.others, f.absorb = bar(f.health, 1), bar(f.health, 1), bar(f.health, 1)
  f.power = bar(f, 1)
  f.powerTrack = f.power:CreateTexture(nil, "BACKGROUND")
  f.powerTrack:SetAllPoints()
  f.powerTrack:SetTexture(WHITE)
  f.power:Hide()

  -- Above the bars the debuff highlight (Updates.lua points it at the unit), then texts, icons and edges.
  f.dispelHolder = CreateFrame("Frame", nil, f)
  f.dispelHolder:SetAllPoints()
  f.dispelHolder:SetFrameLevel(f:GetFrameLevel() + 3)
  local over = CreateFrame("Frame", nil, f)
  over:SetAllPoints()
  over:SetFrameLevel(f:GetFrameLevel() + 5)
  f.over = over
  -- The light under the mouse: added to what is under it, from its strength at the cell's top to nothing at its
  -- bottom (P:SetHover colors it).
  f.hover = over:CreateTexture(nil, "BACKGROUND")
  f.hover:SetAllPoints()
  f.hover:SetTexture(WHITE)
  f.hover:SetBlendMode("ADD")
  f.hover:Hide()
  f.name = over:CreateFontString(nil, "OVERLAY")
  f.name:SetWordWrap(false)
  f.name:SetJustifyH("CENTER")
  f.status = over:CreateFontString(nil, "OVERLAY")
  f.status:SetWordWrap(false)
  f.status:Hide()
  f.hp = over:CreateFontString(nil, "OVERLAY")
  f.hp:SetWordWrap(false)
  f.hp:Hide()
  f.role = over:CreateTexture(nil, "OVERLAY")
  f.lead = over:CreateTexture(nil, "OVERLAY")
  f.marker = over:CreateTexture(nil, "OVERLAY")
  f.marker:SetTexture(MARKER_ICONS)
  f.ready = over:CreateTexture(nil, "OVERLAY", nil, 2)
  for _, t in ipairs({ f.role, f.lead, f.marker, f.ready }) do t:Hide() end
  f.aggro = ring(over, "OVERLAY", 3)
  f.target = ring(over, "OVERLAY", 4)

  local first = Model.SIZES[1]
  f.cw, f.ch, f.font = first.w, first.h, first.font
  f.powerOn = false
end

-- The levels of a cell's parts above the cell, again: after a header button moved to another panel (its level
-- may change with its parent). Out of combat for a real cell (its aura containers are protected).
function P:LevelCell(f)
  local base = f:GetFrameLevel()
  f.health:SetFrameLevel(base + 1)
  for _, seg in ipairs({ f.mine, f.others, f.absorb }) do seg:SetFrameLevel(base + 2) end
  f.power:SetFrameLevel(base + 1)
  f.dispelHolder:SetFrameLevel(base + 3)
  f.over:SetFrameLevel(base + 5)
  for _, c in ipairs({ f.centreAuras or false, f.buffAuras or false }) do
    if c then c:SetFrameLevel(base + 4) end
  end
end

-- The debuff highlight's art on parent (which covers the cell): an edge inside the aggro edge and a light tint
-- over the health bar, all white. On a real cell the game colors them by the debuff's type; on a test cell
-- Preview.lua does.
local function dispelArt(parent, f)
  local r = ring(parent, "OVERLAY", 1)
  placeRing(r, parent, DISPEL_EDGE, DISPEL_EDGE)
  local tint = parent:CreateTexture(nil, "ARTWORK")
  tint:SetTexture(WHITE)
  tint:SetBlendMode("ADD")
  tint:SetAllPoints(f.health)
  tint:SetAlpha(DISPEL_TINT)
  local list = { r[1], r[2], r[3], r[4], tint }
  for _, t in ipairs(list) do t:Show() end
  return list
end
R.Shared.dispelArt = dispelArt

-- The debuff highlight of a real cell is one of the client's aura containers with a single slot (as X-Perl's
-- debuff glow on this client): the game puts the member's first debuff that matches the slot's filter in it, and
-- colors the slot's textures by its type, or hides the slot when there is none. It keeps working while combat
-- hides auras from addons. Its filter and unit are set by P:PointDispel (Updates.lua).
local SLOT = "debuff"
R.Shared.DISPEL_SLOT = SLOT
local TYPED = { includeDispelTypes = { Magic = true, Curse = true, Disease = true, Poison = true } }

-- Runs once, as the container makes its slot's button: before the game locks the button away from addon code.
local function initDispelButton(button, f)
  if button.SetUsingParentLevel then button:SetUsingParentLevel(true) end
  button:EnableMouse(false) -- clicks and the tooltip stay the cell's
  button:SetAllPoints(f.dispelHolder)
  local opts = { showWhenHarmful = true, style = Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset }
  for _, t in ipairs(dispelArt(button, f)) do button:AddDispelTypeTexture(t, opts) end
end

function P:DispelUnavailable(err)
  self.dispelUnsupported = true
  self.ctx:Log("WARN", "the debuff highlight isn't available on this client: " .. tostring(err))
end

function P:BuildDispel(f)
  if self.dispelUnsupported then return end
  local ok, c = pcall(CreateFrame, "AuraContainer", nil, f.dispelHolder, "CustomAuraContainerTemplate")
  if not ok or not c then return self:DispelUnavailable(c) end
  if c.SetUsingParentLevel then c:SetUsingParentLevel(true) end
  c:SetAllPoints(f.dispelHolder)
  local added, err = pcall(c.AddAuraSlot, c, SLOT, "HARMFUL", {
    candidateFilters = TYPED,
    initializeFrame = function(button)
      local done, why = pcall(initDispelButton, button, f)
      if not done and not P.dispelInitFailed then
        P.dispelInitFailed = true
        P.ctx:Log("WARN", "debuff highlight setup failed: " .. tostring(why))
      end
    end,
  })
  if not added then return self:DispelUnavailable(err) end
  c:SetEnabled(false)
  f.dispel = c
end

-- Look and layout ---------------------------------------------------------------------------------------------
local function trackColor(Theme, kind)
  if kind == "bronze" then
    local c = Model.BRONZE.track
    return c[1], c[2], c[3], 0.95
  end
  if kind == "dark" then return 0, 0, 0, 0.6 end
  local r, g, b = Theme:C("surface0")
  return r, g, b, kind == "faint" and 0.45 or 0.8
end

-- The cell's size (w x h) and font size, then its look and layout. A secure button's own size is set by the
-- caller, out of combat (Headers.lua); this sizes only its parts.
function P:SizeCell(f, w, h, font)
  f.cw, f.ch, f.font = w, h, font
  self:StyleCell(f)
end

-- Textures, colors and fonts from the look (Model.LOOK_LIST) and the theme, then the layout.
function P:StyleCell(f)
  local ctx = self.ctx
  local Theme = ctx:Theme()
  local look = Model.Look(ctx:Get("look"))
  f.look = look
  local texture = look.bar == "blizzard" and BLIZZARD_BAR or Theme:Texture("statusbar")
  for _, sb in ipairs({ f.health, f.mine, f.others, f.absorb, f.power }) do sb:SetStatusBarTexture(texture) end
  local tr, tg, tb, ta = trackColor(Theme, look.track)
  f.track:SetVertexColor(tr, tg, tb, ta)
  f.powerTrack:SetVertexColor(tr, tg, tb, ta)
  local sr, sg, sb = Theme:C("surface1")
  f.bg:SetVertexColor(sr, sg, sb, look.outer and ctx:Get("bgAlpha") or 0)

  if look.outer == "border" then
    local r, g, b = Theme:C("borderSubtle")
    colorRing(f.outer, r, g, b, 1)
  else
    colorRing(f.outer, 0, 0, 0, 1)
  end
  placeRing(f.outer, f, 0, 1)
  showRing(f.outer, look.outer)
  local e = Model.BRONZE.edge
  colorRing(f.inner, e[1], e[2], e[3], 1)
  placeRing(f.inner, f, 1, 1)
  showRing(f.inner, look.inner)

  local dr, dg, db = Theme:C("danger")
  colorRing(f.aggro, dr, dg, db, 1)
  placeRing(f.aggro, f, 0, 2)
  local vr, vg, vb = Theme:Hud("value")
  colorRing(f.target, vr, vg, vb, 0.9)
  placeRing(f.target, f, 0, 1)

  -- Heals after the health: yours brighter, others' softer; shields pale.
  local hr, hg, hb = Theme:C("success")
  f.mine:SetStatusBarColor(hr + (1 - hr) * 0.35, hg + (1 - hg) * 0.35, hb + (1 - hb) * 0.35, 0.75)
  f.others:SetStatusBarColor(hr, hg, hb, 0.45)
  f.absorb:SetStatusBarColor(0.85, 0.92, 1, 0.55)

  -- Text drawn on a bar fill: the overlay role (outlined) in the tooltip's light text, readable on every theme.
  local path, _, flags = Theme:Font("overlay")
  Theme:SetFont(f.name, path, f.font, flags)
  Theme:SetFont(f.status, path, math.max(Model.MIN_FONT, f.font - 1), flags)
  Theme:SetFont(f.hp, path, math.max(Model.MIN_FONT, f.font - 1), flags)
  if look.name == "white" then f.name:SetTextColor(1, 1, 1) else f.name:SetTextColor(vr, vg, vb) end
  f.status:SetTextColor(vr, vg, vb, 0.85)
  f.hp:SetTextColor(vr, vg, vb, 0.85)
  f.hoverStrength, f.hoverColor = nil, nil -- the light is colored again as the mouse next arrives
  self:LayoutCell(f)
end

-- Bars, icons and texts in their places for the cell's size (Model.CellParts) and whether it shows a power bar.
function P:LayoutCell(f)
  local look = f.look or Model.Look(self.ctx:Get("look"))
  local p = Model.CellParts(f.cw, f.ch, f.powerOn, Model.EdgeWidth(look))
  local h = p.health
  f.health:ClearAllPoints()
  f.health:SetPoint("TOPLEFT", f, "TOPLEFT", h.x, -h.y)
  f.health:SetSize(h.w, h.h)
  local prev = f.health:GetStatusBarTexture()
  for _, seg in ipairs({ f.mine, f.others, f.absorb }) do
    seg:ClearAllPoints()
    seg:SetPoint("TOPLEFT", prev, "TOPRIGHT")
    seg:SetPoint("BOTTOMLEFT", prev, "BOTTOMRIGHT")
    seg:SetWidth(h.w)
    prev = seg:GetStatusBarTexture()
  end
  if p.power then
    f.power:ClearAllPoints()
    f.power:SetPoint("TOPLEFT", f, "TOPLEFT", p.power.x, -p.power.y)
    f.power:SetSize(p.power.w, p.power.h)
    f.power:Show()
  else
    f.power:Hide()
  end
  f.role:SetSize(p.icon, p.icon)
  f.lead:SetSize(p.icon, p.icon)
  f.marker:SetSize(p.icon, p.icon)
  f.ready:SetSize(p.ready, p.ready)
  local places = self:IconPlaces(f)
  for id, t in pairs({ role = f.role, lead = f.lead, marker = f.marker, ready = f.ready }) do
    local at = places[id]
    t:ClearAllPoints()
    if at then t:SetPoint(at.point, f, at.point, at.x, at.y) else t:SetPoint("CENTER", f, "CENTER") end
  end
  if f.preview then self:PlaceAuraSamples(f, places) end
  f.nameChars = Model.NameChars(h.w, f.font)
  f.name:SetWidth(math.max(1, h.w - 4))
  f.status:SetWidth(math.max(1, h.w - 4))
  f.hp:SetWidth(math.max(1, h.w - 4))
  self:PlaceTexts(f)
end

-- The name in the middle of the health bar; with a status word or the health text, the name above the middle and
-- the word (or, without one, the health text) below.
function P:PlaceTexts(f)
  f.name:ClearAllPoints()
  f.status:ClearAllPoints()
  f.hp:ClearAllPoints()
  local second = f.word and f.status or (f.hpOn and f.hp)
  f.hp:SetShown((f.hpOn and not f.word) and true or false)
  if second then
    f.name:SetPoint("BOTTOM", f.health, "CENTER", 0, 0)
    second:SetPoint("TOP", f.health, "CENTER", 0, -1)
  else
    f.name:SetPoint("CENTER", f.health, "CENTER", 0, 0)
  end
end

-- Where the icons go on a cell (Model.PlaceIcons): role, leader, marker, ready check and, on member cells, your
-- buffs' line, by their places and toggles; clear of the look's edge, and of the power bar's room at the bottom
-- while a power bar can show. The aura icons (Auras.lua) and the textures take the same places, all from the
-- cell's own edges (never from its bars: the aura icons can't follow a bar in combat).
function P:IconPlaces(f)
  local ctx = self.ctx
  local look = f.look or Model.Look(ctx:Get("look"))
  local edge = Model.EdgeWidth(look)
  local p = Model.CellParts(f.cw, f.ch, true, edge)
  local bottom = edge + 1
  if not f.pet and ctx:Get("power") ~= "off" then bottom = bottom + p.power.h + 1 end
  local icon, items = p.icon, {}
  local function add(id, key, place, w, h)
    if ctx:Get(key) then items[#items + 1] = { id = id, place = ctx:Get(place), w = w, h = h } end
  end
  add("role", "iconRole", "placeRole", icon, icon)
  add("lead", "iconLeader", "placeLeader", icon, icon)
  add("marker", "iconMarker", "placeMarker", icon, icon)
  add("ready", "iconReady", "placeReady", p.ready, p.ready)
  if not f.pet then
    local bw, bh = Model.BuffBox(ctx:Get("buffCount"), ctx:Get("buffSize"))
    add("buffs", "buffs", "buffPlace", bw, bh)
  end
  return Model.PlaceIcons(items, { top = edge + 1, bottom = bottom, side = edge + 1 }, 1)
end

-- Drawing calls ---------------------------------------------------------------------------------------------------
function P:PaintHealth(f, r, g, b) f.health:SetStatusBarColor(r, g, b) end
function P:PaintGray(f) f.health:SetStatusBarColor(GRAY[1], GRAY[2], GRAY[3]) end

-- A readable name is cut to what fits the cell; a hidden one goes to the text as it is (the text's width cuts it).
function P:SetCellName(f, name)
  if isSecret(name) then
    f.name:SetText(name)
  else
    f.name:SetText(Model.ShortName(name, f.nameChars or 6))
  end
end

-- The word in place of health (Model.Status), or nil.
function P:SetStatus(f, word)
  if word == f.word then return end
  f.word = word
  f.status:SetText(word or "")
  f.status:SetShown(word ~= nil)
  self:PlaceTexts(f)
end

-- The game's role icons: the group finder's small ones when the client has them, else the older role texture.
local ROLE_ATLAS = {
  TANK = { "roleicon-tiny-tank", "groupfinder-icon-role-large-tank" },
  HEALER = { "roleicon-tiny-healer", "groupfinder-icon-role-large-heal" },
  DAMAGER = { "roleicon-tiny-dps", "groupfinder-icon-role-large-dps" },
}
local ROLE_TEXTURE = "Interface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES"
local roleArt = {}

local function roleArtFor(role)
  local art = roleArt[role]
  if art == nil and ROLE_ATLAS[role] then
    art = false
    for _, name in ipairs(ROLE_ATLAS[role]) do
      if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) then art = { atlas = name } break end
    end
    if not art and GetTexCoordsForRoleSmallCircle then
      local ok, l, r, t, b = pcall(GetTexCoordsForRoleSmallCircle, role)
      if ok and l then art = { file = ROLE_TEXTURE, coords = { l, r, t, b } } end
    end
    roleArt[role] = art
  end
  return art or nil
end

-- role: TANK, HEALER or DAMAGER shows its icon; anything else hides it.
function P:SetRole(f, role)
  local art = roleArtFor(role)
  if not art then
    f.role:Hide()
    return
  end
  if art.atlas then
    f.role:SetAtlas(art.atlas)
  else
    f.role:SetTexture(art.file)
    f.role:SetTexCoord(unpack(art.coords))
  end
  f.role:Show()
end

-- kind: "leader", "assist" or nil.
function P:SetLeader(f, kind)
  if kind == "leader" then
    f.lead:SetTexture(LEADER_ICON)
    f.lead:Show()
  elseif kind == "assist" then
    f.lead:SetTexture(ASSIST_ICON)
    f.lead:Show()
  else
    f.lead:Hide()
  end
end

-- index: a raid marker 1-8 (a plain number), or nil.
function P:SetMarker(f, index)
  local l, r, t, b = Model.MarkerCoords(index)
  if l then
    f.marker:SetTexCoord(l, r, t, b)
    f.marker:Show()
  else
    f.marker:Hide()
  end
end

-- status: "ready", "notready", "waiting" or nil.
function P:SetReady(f, status)
  local tex = status and READY_ICONS[status]
  f.readyStatus = tex and status or nil
  if tex then
    f.ready:SetTexture(tex)
    f.ready:Show()
  else
    f.ready:Hide()
  end
end

function P:SetAggro(f, on) showRing(f.aggro, on) end
function P:SetTargeted(f, on) showRing(f.target, on) end
-- The light under the mouse, in the strength and color set. The strength is the gradient's own top alpha: a
-- gradient sets the texture's corner colors, alpha included, so the texture's SetAlpha wouldn't dim it. Gradients
-- run bottom to top. Colored again only when the strength or the color changed.
function P:SetHover(f, on)
  local ctx = self.ctx
  on = on and ctx:Get("hlMouse") and true or false
  if on then
    local strength, color = Model.HoverAlpha(ctx:Get("hoverStrength")), ctx:Get("hoverColor")
    if f.hoverStrength ~= strength or f.hoverColor ~= color then
      f.hoverStrength, f.hoverColor = strength, color
      local r, g, b = K.HexToRGB(color)
      if CreateColor and f.hover.SetGradient then
        f.hover:SetGradient("VERTICAL", CreateColor(r, g, b, 0), CreateColor(r, g, b, strength))
      else
        f.hover:SetVertexColor(r, g, b, strength / 2) -- no gradients: an even light of the same total
      end
    end
  end
  f.hover:SetShown(on)
end

-- Health text (Model.HEALTH_TEXTS): readable values are written here; hidden ones go through the game's own calls,
-- so nothing is computed on them: the percent from UnitHealthPercent scaled to 100, the missing amount from
-- UnitHealthMissing (empty while full, a minus before it), the current amount as the game abbreviates it.
local function hiddenHealthText(fs, mode, cur, unit)
  if mode == "percent" and UnitHealthPercent then
    local scale = CurveConstants and CurveConstants.ScaleTo100
    fs:SetFormattedText("%.0f%%", UnitHealthPercent(unit, false, scale))
  elseif mode == "missing" and UnitHealthMissing and C_StringUtil and C_StringUtil.TruncateWhenZero
    and C_StringUtil.WrapString then
    fs:SetText(C_StringUtil.WrapString(C_StringUtil.TruncateWhenZero(UnitHealthMissing(unit)), K.Format.MINUS))
  elseif mode == "current" then
    fs:SetText(AbbreviateNumbers and AbbreviateNumbers(cur) or cur)
  else
    fs:SetText(K.Format.MISSING)
  end
end

-- cur, maxV: the game's values as they come, or plain ones on a test cell; unit: the cell's token (nil on a test
-- cell).
function P:SetHealthText(f, cur, maxV, unit)
  local mode = self.ctx:Get("healthText")
  local on = mode ~= "off"
  if on ~= (f.hpOn or false) then
    f.hpOn = on
    self:PlaceTexts(f)
  end
  if not on then return end
  if K.Readable(cur, maxV) then
    f.hp:SetText(Model.HealthText(mode, cur, maxV, K.Format.Short, K.Format.MINUS))
  elseif not (unit and pcall(hiddenHealthText, f.hp, mode, cur, unit)) then
    f.hp:SetText(K.Format.MISSING)
  end
end

-- The power bar's color for a power token (MANA, RAGE, ENERGY...): the game's colors, mana blue without them.
function P:PaintPower(f, token)
  local c = PowerBarColor and token and PowerBarColor[token]
  if c then f.power:SetStatusBarColor(c.r, c.g, c.b) else f.power:SetStatusBarColor(0, 0.44, 0.87) end
end

-- A class's color (CUSTOM_CLASS_COLORS when a class color addon sets them), or nil.
function P:ClassRGB(class)
  local colors = CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS
  local c = colors and class and colors[class]
  if c then return c.r, c.g, c.b end
end

-- The health color the Health color setting gives a class (nil: the class is unknown).
function P:HealthRGB(class)
  local ctx = self.ctx
  local mode = ctx:Get("healthColor")
  if mode == "custom" then return K.HexToRGB(ctx:Get("healthCustom")) end
  if mode == "class" then
    local r, g, b = self:ClassRGB(class)
    if r then return r, g, b end
  end
  return ctx:Theme():C("success")
end

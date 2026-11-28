-- Keystone minimap: the element looks around the map (ARCHITECTURE §9.1).
--   Match theme  round: a ring in the theme's border color with a soft dark ring outside it; square: the theme's
--                panel frame (or the Advanced border) around the map
--   Blizzard     the game's own round minimap frame art, read off the client's minimap (P:BlizzardArt), over the
--                map's edge; round only
--   Bronze       WoW: Forever's action-bar style: a black line, two pixels of bronze, a light top-left and a dark
--                bottom-right bevel (the host's bronze box, W.BronzeBox, round or square, drawn out past the map)
--   Minimal      the map alone
-- and the border of the player's own, drawn instead of the look while a Border row is set ("Custom (from <look>)",
-- Minimap.lua: P:DrawnLook): outward from the map's edge an inner line, a fill of any texture, an outer line, on a
-- square map a frame edge, and a soft shadow.
-- Round pieces are solid colors cut by a circle mask; square ones are plain color textures.
local _, M = ...
local Model, P = M.Model, M.Plugin
local K = LibStub("Keystone-1.0")

local CIRCLE = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"
-- How far the bronze box reaches past the map's edge (its outer ring; W.BRONZE_RINGS go inward from there, the map
-- covering what is inside the bevel).
local BRONZE_REACH = 5

local function piece(parent, sub, round)
  local t = parent:CreateTexture(nil, "BACKGROUND", nil, sub)
  if round then
    local mask = parent:CreateMaskTexture()
    mask:SetTexture(CIRCLE, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(t)
    t:AddMaskTexture(mask)
  end
  t:Hide()
  return t
end

function P:BuildArt(W)
  local back = self.back
  self.art = {}
  -- Match theme, round: a dark halo, then the border ring.
  self.art.halo = piece(back, 0, true)
  self.art.ring = piece(back, 1, true)
  -- Match theme, square: the theme's panel frame.
  self.box = CreateFrame("Frame", nil, back, "BackdropTemplate")
  self.box:SetFrameLevel(back:GetFrameLevel())
  W.Backdrop(self.box, "surface1", "borderStrong", nil, "panel")
  self.box:Hide()
  -- Bronze, both shapes: the host's bronze box without its track (the map fills the middle).
  self.art.bronze = {
    round = W.BronzeBox(self.frame, { round = true, track = false, parent = back, sublevel = 2 }),
    square = W.BronzeBox(self.frame, { track = false, parent = back, sublevel = 2 }),
  }
  self.art.bronze.round:SetShown(false)
  self.art.bronze.square:SetShown(false)
  -- Blizzard: over the map's edge.
  self.art.blizzard = self.front:CreateTexture(nil, "ARTWORK")
  self.art.blizzard:Hide()
  self:BuildCustom()
end

-- Custom: a frame of its own behind the map, with the fill's area (the fill is fitted to it) and the square's frame
-- edge in it, all at the back's level so nothing of it comes over the map. Round: discs from the back, the shadow's,
-- the outer line, the fill, the inner line, each showing as a ring past the one in front of it. Square: the fill, and
-- the lines and the shadow's bands as outlines of four strips.
local function strips(parent, sub)
  local list = {}
  for i = 1, 4 do list[i] = piece(parent, sub, false) end
  return list
end

function P:BuildCustom()
  local back = self.back
  local level = back:GetFrameLevel()
  local c = CreateFrame("Frame", nil, back)
  c:SetAllPoints()
  c:SetFrameLevel(level)
  c.area = CreateFrame("Frame", nil, c)
  c.area:SetFrameLevel(level)
  c.edge = CreateFrame("Frame", nil, c)
  c.edge:SetFrameLevel(level)
  c.round = { shadow = {}, outer = piece(c, 0, true), fill = piece(c, 1, true), inner = piece(c, 2, true) }
  c.square = { shadow = {}, fill = piece(c, 1, false), outer = strips(c, 0), inner = strips(c, 2) }
  for j = 1, Model.SHADOW_STEPS do
    c.round.shadow[j] = piece(c, j - 9, true)
    c.square.shadow[j] = strips(c, -8)
  end
  c:Hide()
  self.custom = c
end

local function place(t, side, reach, dx, dy, anchor)
  t:ClearAllPoints()
  t:SetPoint("CENTER", anchor, "CENTER", dx or 0, dy or 0)
  t:SetSize(side + 2 * reach, side + 2 * reach)
end

-- Draws the look drawn now (P:DrawnLook) for the shape in use, at the map's size. Called on every look, shape, size and
-- theme change, for each look the popover previews, and when a Border setting changes.
function P:ApplyLook()
  if not (self.frame and self.art) then return end
  local ctx = self.ctx
  local W, Theme = ctx:UI(), ctx:Theme()
  local look, shape = self:DrawnLook(), self.shape or "round"
  local side = self:MapSide()
  local f = self.frame
  local art = self.art
  local matchRound = look == nil and shape == "round"
  local matchSquare = look == nil and shape == "square"

  art.halo:SetShown(matchRound)
  art.ring:SetShown(matchRound)
  if matchRound then
    art.halo:SetColorTexture(Theme:C("surface0", 0.55))
    art.ring:SetColorTexture(Theme:C("borderStrong"))
    place(art.halo, side, 4, 0, 0, f)
    place(art.ring, side, 2, 0, 0, f)
  end

  self.box:SetShown(matchSquare)
  if matchSquare then
    W.SetShell(self.box, { border = self.advanced and self.advanced.border })
    local st = self.box._ksStyle
    local out = math.max(1, (st and (st.inset or st.edgeSize)) or 1)
    self.box:ClearAllPoints()
    self.box:SetPoint("TOPLEFT", f, "TOPLEFT", -out, out)
    self.box:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", out, -out)
  end

  for kind, box in pairs(art.bronze) do
    local on = look == "bronze" and shape == kind
    box:SetShown(on)
    if on then W.PlaceBronze(box, -BRONZE_REACH) end
  end

  self:ApplyCustom(look == "custom", side, shape)

  local blizzard = self:BlizzardArt()
  local showArt = look == "blizzard" and blizzard ~= nil
  art.blizzard:SetShown(showArt)
  if showArt then
    if blizzard.atlas then
      art.blizzard:SetAtlas(blizzard.atlas, false)
    else
      art.blizzard:SetTexture(blizzard.file)
      if #blizzard.coords == 8 then art.blizzard:SetTexCoord(unpack(blizzard.coords)) end
    end
    local s = side * blizzard.ratio
    art.blizzard:ClearAllPoints()
    art.blizzard:SetPoint("CENTER", f, "CENTER", 0, 0)
    art.blizzard:SetSize(s, s)
  end
end

-- Custom -------------------------------------------------------------------------------------------------------------
local function outline(list, side, reach, size, anchor, r, g, b, a)
  local on = size > 0
  for i, rect in ipairs(Model.Outline(side, reach, size)) do
    local t = list[i]
    t:SetShown(on)
    if on then
      t:SetColorTexture(r, g, b, a)
      t:ClearAllPoints()
      t:SetPoint("TOPLEFT", anchor, "TOPLEFT", rect.x, -rect.y)
      t:SetSize(math.max(0.01, rect.w), math.max(0.01, rect.h))
    end
  end
end

-- Hides textures, and the textures in lists of them.
local function hideAll(list)
  for _, t in ipairs(list) do
    if t.Hide then t:Hide() else hideAll(t) end
  end
end

-- The fill: its texture (Cover, so a picture keeps its shape) tinted and at its opacity; Off, or a picture this client
-- lacks, is the tint alone as a plain color (the theme's surface color without a tint).
function P:DrawFill(t, area)
  local ctx = self.ctx
  local Media = ctx:Media()
  local tint, alpha = ctx:Get("fillColor"), ctx:Get("fillAlpha") or 1
  local drawn = Media:ApplyArt(t, ctx:Get("fillTexture"),
    { kind = "background", color = tint, alpha = alpha, fit = "cover", within = area })
  if drawn then return end
  Media:ApplyArt(t, ":none") -- no longer fitted to the area
  local r, g, b
  if tint then r, g, b = K.HexToRGB(tint) else r, g, b = ctx:Theme():C("surface1") end
  t:SetColorTexture(r, g, b, 1)
  t:SetVertexColor(1, 1, 1)
  t:SetTexCoord(0, 1, 0, 1)
  t:ClearAllPoints()
  t:SetAllPoints(area)
  t:SetAlpha(alpha)
end

-- A line's width in whole screen pixels (0: off), its color and opacity.
local function line(ctx, W, frame, key)
  local n = ctx:Get(key .. "Size") or 0
  local r, g, b = K.HexToRGB(ctx:Get(key .. "Color"))
  return n > 0 and W.Px(frame, n) or 0, r, g, b, ctx:Get(key .. "Alpha") or 1
end

-- Draws the Custom look, or puts it away (on = false). Leaves the border's width past the map's edge (the shadow
-- aside) in self.borderWidth, for the things on the map's edge (P:Restack) and the drawer.
function P:ApplyCustom(on, side, shape)
  local c = self.custom
  self.borderWidth = 0
  if not c then return end
  c:SetShown(on)
  if not on then return end
  local ctx = self.ctx
  local W = ctx:UI()
  local f = self.frame
  local round = shape ~= "square"
  local inner, ir, ig, ib, ia = line(ctx, W, f, "innerLine")
  local outer, lr, lg, lb, la = line(ctx, W, f, "outerLine")
  local thick = W.Px(f, ctx:Get("borderThickness") or Model.BORDER.thickness.default)
  local bands = Model.BorderBands({ inner = inner, thickness = thick, outer = outer }, shape)

  c.area:ClearAllPoints()
  c.area:SetPoint("CENTER", f, "CENTER", 0, 0)
  c.area:SetSize(side + 2 * bands.fill, side + 2 * bands.fill)

  -- The square's frame edge, around the outer line: placed there first, then moved out by the room it takes.
  c.edge:SetShown(not round)
  if not round then
    local o = bands.outer
    c.edge:ClearAllPoints()
    c.edge:SetPoint("CENTER", f, "CENTER", 0, 0)
    c.edge:SetSize(side + 2 * o, side + 2 * o)
    local l, t, r, b = ctx:ApplyBorder("frame", c.edge, { level = 0 })
    l, t, r, b = l or 0, t or 0, r or 0, b or 0
    c.edge:ClearAllPoints()
    c.edge:SetPoint("CENTER", f, "CENTER", (r - l) / 2, (t - b) / 2)
    c.edge:SetSize(side + 2 * o + l + r, side + 2 * o + t + b)
    bands = Model.BorderBands({ inner = inner, thickness = thick, outer = outer, edge = math.max(l, t, r, b) }, shape)
  end
  self.borderWidth = bands.width

  local shadow = Model.ShadowBands(bands.edge, W.Px(f, ctx:Get("shadowSize") or 0), ctx:Get("shadowAlpha"))
  local R, S = c.round, c.square
  local mine, other = round and R or S, round and S or R
  hideAll({ other.fill, other.inner, other.outer, other.shadow })
  self:DrawFill(mine.fill, c.area)
  mine.fill:Show()
  if round then
    R.inner:SetShown(inner > 0)
    R.inner:SetColorTexture(ir, ig, ib, ia)
    place(R.inner, side, bands.inner, 0, 0, f)
    R.outer:SetShown(outer > 0)
    R.outer:SetColorTexture(lr, lg, lb, la)
    place(R.outer, side, bands.outer, 0, 0, f)
    local alphas = {}
    for j, band in ipairs(shadow) do alphas[j] = band.alpha end
    alphas = Model.StackAlphas(alphas)
    for j, t in ipairs(R.shadow) do
      local band = shadow[j]
      t:SetShown(band ~= nil)
      if band then
        t:SetColorTexture(0, 0, 0, alphas[j])
        place(t, side, band.outer, 0, 0, f)
      end
    end
  else
    outline(S.inner, side, bands.inner, inner, f, ir, ig, ib, ia)
    outline(S.outer, side, bands.outer, outer, f, lr, lg, lb, la)
    for j, list in ipairs(S.shadow) do
      local band = shadow[j]
      if band then outline(list, side, band.outer, band.outer - band.inner, f, 0, 0, 0, band.alpha)
      else hideAll(list) end
    end
  end
end

-- The texts' fonts and colors from their text blocks (Minimap.lua: coords, text), outlined as text over the game. The
-- cursor's coordinates are in the info color, resting too; a ping's name gets its color as it shows (P:Pinged).
function P:ApplyTextFonts(Theme)
  local t = self.texts
  if not t then return end
  local ctx = self.ctx
  ctx:ApplyText("coords", { role = "number", over = true }, t.coords)
  if self.cursorShown then t.coords:SetTextColor(Theme:C("info")) end
  local other = ctx:ApplyText("text", { role = "body", over = true }, t.instance, t.drawerCount, t.farm)
  local color = other.color
  other.color = nil
  Theme:ApplyText(other, t.ping, t.resting)
  t.resting:SetTextColor(Theme:C("info"))
  other.role, other.size, other.color = "title", other.size + 1, color
  Theme:ApplyText(other, t.north)
  self:SizeTexts(true)
end


-- Keystone minimap: taking the game's minimap into the panel, and giving it back.
--
-- The Minimap frame moves into the panel's holder. The cluster around it (the zone bar and its border, the built-in
-- coordinates, the buttons nobody kept) and the backdrop (the round frame art, the compass) are parked on a hidden
-- frame. The zone name, the clock and the game's buttons the player keeps are laid on the panel's overlay. Everything
-- touched is remembered first, once (parent, points, size, scale, alpha, frame level, fonts, scripts, the shape), and
-- GiveBack puts it all back, so the game's minimap returns as the game drew it: the leak test turns the plugin off and
-- on. The game's rotation setting (Map rotation, a cvar option) is the host's to put back.
--
-- MinimapCluster is an Edit Mode system: it is parked and given back as the action bars park the game's bars, through
-- Edit Mode's own base methods (HideBase, ShowBase, ClearAllPointsBase, SetPointBase, SetScaleBase: the overrides
-- would write Edit Mode's state from addon code and taint it) with its shown flag taken away through the game's own
-- mixin, which clears a key without tainting it.
--
-- The frame names are this client's (WoW: Forever, docs/MINIMAP.md §1.2): MinimapCluster.ZoneTextButton,
-- .Tracking, .IndicatorFrame.MailFrame and .DielFrame, GameTimeFrame, AddonCompartmentFrame, TimeManagerClockButton,
-- Minimap.ZoomIn/ZoomOut/ZoomHitArea, MinimapBackdrop and MinimapCompassTexture. Each is looked up and skipped when
-- missing.
local _, M = ...
local Model, P = M.Model, M.Plugin
local K = LibStub("Keystone-1.0")

local SQUARE_MASK = "Interface\\Buttons\\WHITE8X8"
local ROUND_MASK = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask" -- only when the client can't put its own back

local function g(name) return rawget(_G, name) end
local function cluster() return g("MinimapCluster") end
local num = K.Num

-- Remembering ----------------------------------------------------------------------------------------------------
-- saved[obj]: how a frame, texture or font string was before Keystone touched it, and what Keystone changed (moved:
-- points, level and scale; sized; faded: alpha; font). Only what was changed goes back, so a frame only reparented
-- (the cluster, which Edit Mode places) keeps the place the game gives it meanwhile. Cleared once given back.
local saved = {}

-- An Edit Mode system's own method under its base name (Edit Mode replaces SetPoint, ClearAllPoints, SetScale, Show and
-- Hide on its systems), else the plain one.
local function base(obj, method)
  local b = obj.system ~= nil and obj[method .. "Base"]
  if type(b) == "function" then return b end
  return obj[method]
end

-- Edit Mode keeps a shown flag on its systems and puts the frame back when it is set; the flag is taken away through
-- the game's own mixin, which clears a key without tainting it, where the client has it (as Keystone_ActionBars does).
local function forgetShown(f)
  if not f.system then return end
  local mixin = rawget(_G, "TextureLoadingGroupMixin")
  if mixin and mixin.RemoveTexture then pcall(mixin.RemoveTexture, { textures = f }, "isShownExternal") end
end

local function remember(obj, what)
  if not obj then return nil end
  local s = saved[obj]
  if not s then
    s = { parent = obj:GetParent(), points = {}, alpha = obj:GetAlpha() }
    for i = 1, obj:GetNumPoints() do s.points[i] = { obj:GetPoint(i) } end
    if obj.GetScale then s.scale = obj:GetScale() end
    if obj.GetFrameLevel then s.level = obj:GetFrameLevel() end
    s.w, s.h = num(obj:GetWidth()), num(obj:GetHeight())
    if obj.GetFont then
      s.font = { obj:GetFont() }
      s.shadow = { obj:GetShadowOffset() }
      s.shadowColor = { obj:GetShadowColor() }
      s.justify = obj:GetJustifyH()
    end
    saved[obj] = s
  end
  if what then s[what] = true end
  return s
end

local function putBack(obj)
  local s = obj and saved[obj]
  if not s then return end
  saved[obj] = nil
  if s.parent and obj:GetParent() ~= s.parent then obj:SetParent(s.parent) end
  if s.moved then
    base(obj, "ClearAllPoints")(obj)
    local setPoint = base(obj, "SetPoint")
    for _, pt in ipairs(s.points) do setPoint(obj, unpack(pt)) end
    if s.scale and obj.SetScale then base(obj, "SetScale")(obj, s.scale) end
    if s.level and obj.SetFrameLevel then obj:SetFrameLevel(s.level) end
  end
  if s.parked then
    if s.shown and obj.Show then base(obj, "Show")(obj) end
  end
  if s.sized and s.w and s.h then obj:SetSize(s.w, s.h) end
  if s.faded then obj:SetAlpha(s.alpha or 1) end
  if s.fonted and s.font and s.font[1] then
    obj:SetFont(s.font[1], s.font[2], s.font[3] or "")
    obj:SetShadowOffset(s.shadow[1] or 0, s.shadow[2] or 0)
    obj:SetShadowColor(unpack(s.shadowColor))
    if s.justify then obj:SetJustifyH(s.justify) end
  end
end

-- Parks a frame on the hidden frame: an Edit Mode system through its base Hide with its shown flag taken away, so Edit
-- Mode doesn't show it again; given back shown if it was.
local function park(obj, parking)
  if not obj then return end
  local s = remember(obj)
  if not s.parked then
    s.parked, s.shown = true, obj:IsShown() and true or false
    forgetShown(obj)
    base(obj, "Hide")(obj)
  end
  if obj:GetParent() ~= parking then obj:SetParent(parking) end
end

-- An alpha-only change (a decoration hidden), put back with the rest.
local function dim(obj, alpha)
  if not obj then return end
  remember(obj, "faded")
  obj:SetAlpha(alpha)
end

P.Remember, P.PutBack = remember, putBack

local function getCVar(name) return K.SafeCall((C_CVar and C_CVar.GetCVar) or GetCVar, name) end

-- The art the client draws around its own minimap, read once before anything moves: the Blizzard look draws it
-- around the panel's map (the frame itself stays parked).
function P:BlizzardArt()
  if M.art == nil then
    local t, mm = g("MinimapCompassTexture"), g("Minimap")
    local art = false
    if t and mm and t.GetTexture then
      local atlas = t.GetAtlas and t:GetAtlas() or nil
      local file = t:GetTexture()
      local w, mw = num(t:GetWidth()), num(mm:GetWidth())
      if (atlas or file) and w and mw and w > 0 and mw > 0 then
        art = { atlas = atlas, file = file, ratio = w / mw, coords = { t:GetTexCoord() } }
      end
    end
    M.art = art
  end
  return M.art or nil
end

-- Taking over -----------------------------------------------------------------------------------------------------
function P:TakeOver()
  if self.taken then return end
  local mm = g("Minimap")
  if not mm or not self.frame then return end
  self:BlizzardArt()
  self.parking = self.parking or CreateFrame("Frame", nil, UIParent)
  self.parking:Hide()
  self.parking.Layout = function() end

  remember(mm, "moved")
  remember(mm, "sized")
  self.mapMouse, self.mapWheel = mm:IsMouseEnabled(), mm:IsMouseWheelEnabled()
  -- The game's click handler stays the one that pings; this one takes the right and shift clicks before it.
  self.mapMouseUp = mm:GetScript("OnMouseUp")
  mm:SetScript("OnMouseUp", function(frame, button, ...) P:MapClick(frame, button, ...) end)
  -- The wheel zooms on this client by itself; where it doesn't, Keystone's handler does it.
  self.ownWheel = mm:GetScript("OnMouseWheel") == nil
  if self.ownWheel then mm:SetScript("OnMouseWheel", function(_, delta) P:Wheel(delta) end) end
  mm:SetParent(self.holder)
  mm:SetFrameLevel(self.holder:GetFrameLevel() + 1)
  self.front:SetFrameLevel(mm:GetFrameLevel() + 6)
  self.overlay:SetFrameLevel(mm:GetFrameLevel() + 10)
  self.drawer:SetFrameLevel(self.overlay:GetFrameLevel() + 5)
  self.farmTab:SetFrameLevel(self.overlay:GetFrameLevel() + 2)

  -- The backdrop (frame art, compass) and the cluster (zone bar, border, built-in coordinates) are parked; the
  -- cluster, an Edit Mode system, through Edit Mode's base methods (park).
  local backdrop = g("MinimapBackdrop")
  if backdrop then
    remember(backdrop)
    backdrop:SetParent(self.parking)
  end
  park(cluster(), self.parking)
  self.shapeBefore = rawget(_G, "GetMinimapShape") or false
  self.zoomArea = mm.ZoomHitArea
  self.zoomAreaShown = self.zoomArea and self.zoomArea:IsShown()
  self:WatchHover(mm)
  self.taken = true
  self:AdoptLate()
end

-- Giving back -----------------------------------------------------------------------------------------------------
function P:GiveBack()
  if not self.taken then return end
  local mm = g("Minimap")
  self.taken = false
  self:SetFarmShown(false)
  self:ReleaseButtons()
  -- Children before their parents: the pieces go back into the cluster, then the map, then the cluster itself.
  local last = { [mm] = true, [g("MinimapBackdrop") or mm] = true, [cluster() or mm] = true }
  for obj in pairs(saved) do
    if not last[obj] then putBack(obj) end
  end
  mm:SetScript("OnMouseUp", self.mapMouseUp)
  if self.ownWheel then mm:SetScript("OnMouseWheel", nil) end
  mm:EnableMouse(self.mapMouse ~= false)
  mm:EnableMouseWheel(self.mapWheel and true or false)
  putBack(mm)
  putBack(g("MinimapBackdrop"))
  putBack(cluster())
  if self.zoomArea then self.zoomArea:SetShown(self.zoomAreaShown and true or false) end
  self:RoundMask()
  _G.GetMinimapShape = self.shapeBefore or nil
  self:RefreshMap(true)
  self.mapMouseUp, self.adopted = nil, nil
  self.zoneW, self.clockW, self.lastSize, self.lastScale, self.appliedShape = nil, nil, nil, nil, nil
end

-- The map in the panel ------------------------------------------------------------------------------------------
function P:PlaceMap()
  local mm = g("Minimap")
  if not (self.taken and mm) or self.farming then return end
  local ctx = self.ctx
  local size, scale = ctx:Get("size"), ctx:Get("scale")
  if mm:GetParent() ~= self.holder then mm:SetParent(self.holder) end
  mm:SetScale(scale)
  mm:SetSize(size, size)
  mm:ClearAllPoints()
  mm:SetPoint("CENTER", self.holder, "CENTER", 0, 0)
  if self.lastSize ~= size or self.lastScale ~= scale then
    self.lastSize, self.lastScale = size, scale
    self:RefreshMap()
  end
end

-- After a size change the client draws the map anew only on a zoom change: one step there and back (MINIMAP_UPDATE_ZOOM
-- from it is ignored). Buttons that orbit the map (LibDBIcon's, when not collected) are placed again.
function P:RefreshMap(final)
  local mm = g("Minimap")
  if not mm then return end
  local zoom, levels = mm:GetZoom(), mm:GetZoomLevels()
  if num(zoom) and num(levels) and levels > 1 then
    self:Quietly("nudging", function()
      mm:SetZoom(zoom > 0 and zoom - 1 or zoom + 1)
      mm:SetZoom(zoom)
    end)
  end
  local ldb = LibStub and LibStub("LibDBIcon-1.0", true)
  if ldb and ldb.SetButtonRadius and ldb.radius then pcall(ldb.SetButtonRadius, ldb, ldb.radius) end
  if not final then self:LayoutButtons() end
end

-- Shape: the mask, and what GetMinimapShape answers. A round map keeps the client's own mask; square is Keystone's,
-- put back to the client's round one when the map turns round again or is given back.
function P:ApplyShape()
  self.shape = Model.Shape(self:DrawnLook(), self.ctx and self.ctx:Get("shape"))
  if not self.taken then return end
  self.shapeFn = self.shapeFn or function() return Model.ShapeName(P.shape) end
  _G.GetMinimapShape = self.shapeFn
  if self.appliedShape ~= self.shape then
    self.appliedShape = self.shape
    self:ApplyMask()
    self:RefreshMap()
  end
end

function P:ApplyMask()
  local mm = g("Minimap")
  if not (self.taken and mm) then return end
  if self.shape == "square" then
    mm:SetMaskTexture(SQUARE_MASK)
    self.squareMask = true
  else
    self:RoundMask()
  end
end

-- The client's own round mask: its minimap code puts it back (with the compass art, which stays parked) where it has
-- that code; Keystone's round mask elsewhere.
function P:RoundMask()
  if not self.squareMask then return end
  self.squareMask = false
  local c, mm = cluster(), g("Minimap")
  if c and c.UpdateMinimapConfig and pcall(c.UpdateMinimapConfig, c) then return end
  if mm then mm:SetMaskTexture(ROUND_MASK) end
end

-- Rotation: the client's rotateMinimap setting, which Map rotation stands for (the host writes it and puts the game's
-- value back when the plugin turns off). When it changes, the square mask goes back on (the client's rotation code
-- puts its round one back) and the north marker follows.
function P:ApplyRotation()
  if not self.taken then return end
  self:ApplyMask()
  self:NorthTicker()
end

function P:Rotating() return tostring(getCVar("rotateMinimap")) == "1" end

-- Zoom ------------------------------------------------------------------------------------------------------------
function P:Wheel(delta)
  local mm = g("Minimap")
  if not mm then return end
  mm:SetZoom(Model.NextZoom(mm:GetZoom(), delta, mm:GetZoomLevels()))
end

-- Any zoom in (the wheel, the buttons, a key) starts the wait to zoom back out.
function P:ZoomChanged()
  if self.nudging or not self.taken then return end
  local ctx = self.ctx
  if self.zoomTimer then ctx:CancelTimer(self.zoomTimer) self.zoomTimer = nil end
  local delay = ctx:Get("zoomOut")
  local mm = g("Minimap")
  if not mm or delay <= 0 or (num(mm:GetZoom()) or 0) == 0 then return end
  self.zoomTimer = ctx:After(delay, function()
    P.zoomTimer = nil
    if P.taken then mm:SetZoom(0) end
  end)
end

-- The game's zoom buttons show on mouseover by themselves; off, their hover area goes and they stay hidden.
function P:ApplyZoomButtons()
  local mm = g("Minimap")
  if not (self.taken and mm) then return end
  local on = self.ctx:Get("zoomButtons")
  if self.zoomArea then self.zoomArea:SetShown(on) end
  if not on then
    if mm.ZoomIn then mm.ZoomIn:Hide() end
    if mm.ZoomOut then mm.ZoomOut:Hide() end
  end
end

-- Clicks through the map: no mouse on the map (nor in farm mode, which always lets clicks through).
function P:ApplyClicks()
  local mm = g("Minimap")
  if not (self.taken and mm) then return end
  local through = self.farming or self.ctx:Get("clickThrough")
  mm:EnableMouse(not through)
  mm:EnableMouseWheel(not through)
end

-- The game's pieces ---------------------------------------------------------------------------------------------
local PIECE_FRAME = {
  tracking = function() local c = cluster() return c and c.Tracking end,
  mail = function() local c = cluster() local i = c and c.IndicatorFrame return i and i.MailFrame end,
  calendar = function() return g("GameTimeFrame") end,
  compartment = function() return g("AddonCompartmentFrame") end,
  diel = function() local c = cluster() return c and c.DielFrame end,
}

function P:PieceFrame(id)
  local find = PIECE_FRAME[id]
  return find and find() or nil
end

function P:ZoneButton() local c = cluster() return c and c.ZoneTextButton end
function P:ClockButton() return g("TimeManagerClockButton") end

-- The zone bar's own decorations (its border, its hover glow): hidden on the panel, whatever the look.
local function zoneDecorations()
  local c, z = cluster(), P:ZoneButton()
  return { c and c.BorderTop, z and z.BorderTop, z and z.StateTexture, z and z.AddTexture }
end

-- Puts one of the game's frames on the overlay (shown) or parks it (off). scale: its size on the map, or nil to keep it.
-- While on the overlay, a place or scale the game gives it again (its own layout code runs now and then) is put back
-- at once: id names the piece whose scale it keeps.
function P:Adopt(frame, on, scale, id)
  if not frame then return end
  local s = remember(frame, "moved")
  local parent = on and self.overlay or self.parking
  if frame:GetParent() ~= parent then frame:SetParent(parent) end
  if on then
    frame:SetFrameLevel(self.overlay:GetFrameLevel() + 1)
    if scale then self:Quietly("stacking", frame.SetScale, frame, scale) end
    if not self.adopted then self.adopted = {} end
    if not self.adopted[frame] then
      self.adopted[frame] = true
      self.ctx:HookScript(frame, "OnShow", function() P:Restack() end)
      self.ctx:HookScript(frame, "OnHide", function() P:Restack() end)
      self.ctx:Hook(frame, "SetPoint", function(f) P:Replaced(f) end)
      if id then
        self.ctx:Hook(frame, "SetScale", function(f)
          if P.stacking or not P.taken or f:GetParent() ~= P.overlay then return end
          P:Quietly("stacking", f.SetScale, f, P:PieceScale(f, id))
          P:Restack()
        end)
      end
      self:WatchHover(frame)
    end
  end
  return s
end

-- The game placed an adopted frame again: back to its place on the edge.
function P:Replaced(frame)
  if self.stacking or not self.taken or frame:GetParent() ~= self.overlay then return end
  self:Restack()
end

-- A game button's scale for its size setting (its own, or Game button size), from the size it had.
function P:PieceScale(frame, id)
  local s = remember(frame)
  local w, h = s and s.w, s and s.h
  local side = math.max(w or 0, h or 0)
  if side <= 0 then return 1 end
  local piece = id and Model.PIECE[id]
  local size = piece and piece.own and self.ctx:Get(id .. "Size") or self.ctx:Get("buttonSize")
  return math.max(0.2, math.min(4, size / side))
end

-- Whether a game button sits with the collected addon buttons (the addon menu, while they are collected).
function P:PieceCollected(id)
  local piece = Model.PIECE[id]
  if not (piece and piece.collectable) then return false end
  local ctx = self.ctx
  return ctx ~= nil and ctx:Get("collect") ~= "off" and ctx:Get(id) ~= "off"
end

function P:ApplyPieces()
  if not self.taken then return end
  local ctx = self.ctx
  for _, piece in ipairs(Model.PIECES) do
    local frame = self:PieceFrame(piece.id)
    -- One collected with the addon buttons is the collector's (Buttons.lua).
    if frame and not self:PieceCollected(piece.id) then
      local on = ctx:Get(piece.id) ~= "off"
      self:Adopt(frame, on, on and self:PieceScale(frame, piece.id) or nil, piece.id)
    end
  end
  local zone = self:ZoneButton()
  if zone then
    self:Adopt(zone, ctx:Get("zone"))
    for _, deco in ipairs(zoneDecorations()) do dim(deco, 0) end
    local text = g("MinimapZoneText")
    if text then
      remember(text, "moved")
      text:ClearAllPoints()
      text:SetPoint("LEFT", zone, "LEFT", 3, 0)
      text:SetPoint("RIGHT", zone, "RIGHT", -3, 0)
    end
  end
  self:AdoptClock()
  self:ApplyPieceAlpha()
end

-- The clock is made by the client's time manager, which loads after login: adopted whenever it appears.
function P:AdoptClock()
  local clock = self:ClockButton()
  if not (self.taken and clock) then return end
  self:Adopt(clock, self.ctx:Get("clock"))
  -- Its background art is hidden; the alarm's flash (drawn above it) stays.
  for _, region in ipairs({ clock:GetRegions() }) do
    if region:IsObjectType("Texture") then
      local layer = region:GetDrawLayer()
      if layer == "BACKGROUND" or layer == "BORDER" then dim(region, 0) end
    end
  end
  local ticker = g("TimeManagerClockTicker")
  if ticker then
    remember(ticker, "moved")
    ticker:ClearAllPoints()
    ticker:SetPoint("CENTER", clock, "CENTER", 0, 0)
  end
end

-- Late arrivals: the clock, and pieces the client made after the takeover.
function P:AdoptLate()
  if not self.taken then return end
  self:ApplyPieces()
  self:ApplyFonts()
  self:Restack()
end

-- On mouseover: up while the map is hovered. A piece set to Never is parked (hidden) already.
function P:ApplyPieceAlpha()
  if not self.taken then return end
  for _, piece in ipairs(Model.PIECES) do
    local frame = self:PieceFrame(piece.id)
    local mode = self.ctx:Get(piece.id)
    if frame and mode ~= "off" and not self:PieceCollected(piece.id) then
      remember(frame, "faded")
      frame:SetAlpha(Model.PieceAlpha(mode, self.hovered))
    end
  end
end

-- The texts' fonts, the zone text's and the clock's from their text blocks (Minimap.lua: zone, clock; put back as
-- they were with the rest). The zone text keeps the game's territory colors, the clock its own.
function P:ApplyFonts()
  if not self.ctx then return end
  local ctx = self.ctx
  self:ApplyTextFonts(ctx:Theme())
  if not self.taken then return end
  local zoneText = g("MinimapZoneText")
  if zoneText and saved[zoneText] then
    remember(zoneText, "fonted")
    ctx:ApplyText("zone", { role = "body", over = true }, zoneText)
    zoneText:SetJustifyH("CENTER")
  end
  local ticker = g("TimeManagerClockTicker")
  if ticker and saved[ticker] then
    remember(ticker, "fonted")
    ctx:ApplyText("clock", { role = "number", over = true }, ticker)
  end
  self:CheckWidths(true)
end

-- The zone button and the clock are as big as their texts (the zone at most the map's width): measured once a second
-- and on changes, lined up again when a width moved by a step.
function P:CheckWidths(force)
  if not self.taken then return end
  local side = self:MapSide()
  local changed = force
  local zone, zoneText = self:ZoneButton(), g("MinimapZoneText")
  if zone and zoneText and saved[zone] then
    local w = math.min(self:TextWidth(zoneText) + 8, side - 2 * 3)
    local stepped = Model.StepWidth(self.zoneW, w, 4)
    if stepped ~= self.zoneW or force then
      self.zoneW, changed = stepped, true
      remember(zone, "sized")
      zone:SetSize(stepped, self.ctx:Get("zoneSize") + 6)
    end
  end
  local clock, ticker = self:ClockButton(), g("TimeManagerClockTicker")
  if clock and ticker and saved[clock] then
    local stepped = Model.StepWidth(self.clockW, self:TextWidth(ticker) + 6, 4)
    if stepped ~= self.clockW or force then
      self.clockW, changed = stepped, true
      remember(clock, "sized")
      clock:SetSize(stepped, self.ctx:Get("clockSize") + 6)
    end
  end
  if changed then self:Restack() end
end

function P:TextWidth(fs)
  local w = fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth()
  return num(w) or 0
end

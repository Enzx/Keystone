-- Keystone minimap: the texts on the map (coordinates, who pinged, the instance and resting lines, the north marker),
-- and the list of everything that lines up on the map's edge (P.items, used by P:Restack).
--
-- Coordinates are the player's, or the cursor's while the mouse is over the map: the cursor's offset from the map's
-- centre, in yards at the map's zoom (C_Minimap.GetViewRadius, or the client's zoom steps), turned with the player
-- while the map rotates, added to the player's place on the zone map (Model.CursorPosition). Where the game gives no
-- place (most instances) the coordinates read "—".
local _, M = ...
local Model, P = M.Model, M.Plugin
local K = LibStub("Keystone-1.0")
local F = K.Format

local PING_TIME = 3

local function g(name) return rawget(_G, name) end
local num, call = K.Num, K.SafeCall

-- Building ----------------------------------------------------------------------------------------------------------
-- Every text gets a font as it is made (the client refuses text on a font string without one); ApplyTextFonts sets the
-- element's own with the look.
local function fontString(parent, W)
  local fs = parent:CreateFontString(nil, "OVERLAY")
  W.ApplyFont(fs, "body")
  return fs
end
P.FontString = fontString

local function textFrame(parent, W, kind)
  local f = CreateFrame(kind or "Frame", nil, parent)
  f.text = fontString(f, W)
  f.text:SetPoint("CENTER")
  f.text:SetWordWrap(false)
  f:SetSize(20, 14)
  f:Hide()
  return f
end

function P:BuildTexts(W)
  local o = self.overlay
  local coords = textFrame(o, W, "Button")
  coords:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  coords:EnableMouseWheel(true)
  coords:SetScript("OnClick", function(_, button)
    local ctx = P.ctx
    if button == "RightButton" and ctx:Get("clickSettings") then ctx:OpenSettings()
    elseif button == "LeftButton" and IsShiftKeyDown() and ctx:Get("clickFarm") then ctx:Set("farm", true) end
  end)
  coords:SetScript("OnMouseWheel", function(_, delta) P:Wheel(delta) end)
  coords:SetScript("OnEnter", function(b) P:Hover(true) P:ShowCoordsTip(b) end)
  coords:SetScript("OnLeave", function(b) P.ctx:HideTooltip(b) P:Hover(false) end)
  local ping, instance, resting = textFrame(o, W), textFrame(o, W), textFrame(o, W)
  local north = fontString(self.front, W)
  north:SetText("N")
  north:Hide()
  self.textFrames = { coords = coords, ping = ping, instance = instance, resting = resting }
  self.texts = { coords = coords.text, ping = ping.text, instance = instance.text, resting = resting.text, north = north }
  self:BuildDrawer(W)

  -- What lines up on the map's edge: the frame, whether it is on, its place setting and its size (unscaled).
  local function frameSize(f) return num(f:GetWidth()) or 0, num(f:GetHeight()) or 0 end
  local function own(f) return function() return f end end
  local function setting(key) return function() return P.ctx:Get(key) end end
  self.items = {
    zone = { frame = function() return P:ZoneButton() end, on = setting("zone"), place = "zonePlace", size = frameSize },
    coords = { frame = own(coords), on = setting("coords"), place = "coordsPlace", size = frameSize },
    ping = { frame = own(ping), on = function() return P.pingsReported and P.ctx:Get("pinger") end,
      place = "pingerPlace", size = frameSize },
    instance = { frame = own(instance), on = setting("instance"), place = "instancePlace", size = frameSize },
    resting = { frame = own(resting), on = setting("resting"), place = "restingPlace", size = frameSize },
    clock = { frame = function() return P:ClockButton() end, on = setting("clock"), place = "clockPlace", size = frameSize },
    drawer = { frame = function() return P.drawerButton end, on = function() return P.ctx:Get("collect") == "drawer" end,
      place = "drawerPlace", size = frameSize },
  }
  for _, piece in ipairs(Model.PIECES) do
    local id = piece.id
    self.items[id] = { frame = function() return P:PieceFrame(id) end,
      on = function() return P.ctx:Get(id) ~= "off" and not P:PieceCollected(id) end, place = id .. "Place",
      size = frameSize,
      nudge = piece.own and function() return P.ctx:Get(id .. "X"), P.ctx:Get(id .. "Y") end or nil }
  end
end

-- Each text frame is as big as its text (widths in steps, Model.StepWidth); lined up again when one changed.
function P:SizeTexts(force)
  local frames = self.textFrames
  if not frames then return end
  local changed = force
  for id, f in pairs(frames) do
    local w = Model.StepWidth(f.w, (num(f.text:GetStringWidth()) or 60) + 6, 4)
    if w ~= f.w or force then
      f.w, changed = w, true
      f:SetSize(w, self.ctx:Get(id == "coords" and "coordsSize" or "textSize") + 4)
    end
  end
  if changed then self:Restack() end
end

-- Texts that follow the game's state --------------------------------------------------------------------------
function P:UpdateTexts()
  if not (self.taken and self.textFrames) then return end
  local ctx = self.ctx
  local frames = self.textFrames
  local kind, difficulty, size
  if ctx:Get("instance") then
    local _, k, _, d, m = call(GetInstanceInfo)
    if K.Readable(k, d, m) then kind, difficulty, size = k, d, m end
  end
  local inst = Model.InstanceText(kind, difficulty, num(size))
  frames.instance.text:SetText(inst or "")
  frames.instance:SetShown(inst ~= nil)
  local resting = ctx:Get("resting") and call(IsResting)
  frames.resting.text:SetText("Resting")
  frames.resting:SetShown(K.Readable(resting) and resting == true)
  frames.coords:SetShown(ctx:Get("coords") and not self.farming)
  if not (P.pingsReported and ctx:Get("pinger")) then frames.ping:Hide() end
  self:UpdateCoords(true)
  self:NorthTicker()
  self:SizeTexts()
end

-- The player's place on the zone map, x and y (0..1), and the map id; nil where the game gives none.
local playerPlace = K.PlayerMapPosition

-- A zone map's size in yards (cached per map): C_Map.GetMapWorldSize where the client has it, else two world points.
local worldSizes = {}
local function worldSize(map)
  local cached = worldSizes[map]
  if cached ~= nil then return cached and cached[1], cached and cached[2] end
  local w, h
  if C_Map.GetMapWorldSize then
    w, h = call(C_Map.GetMapWorldSize, map)
  elseif C_Map.GetWorldPosFromMapPos and CreateVector2D then
    local _, centre = call(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(0.5, 0.5))
    local _, corner = call(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(0, 0))
    if centre and corner then
      local top, left = call(corner.GetXY, corner)
      local bottom, right = call(centre.GetXY, centre)
      if num(top) and num(left) and num(bottom) and num(right) then w, h = (left - right) * 2, (top - bottom) * 2 end
    end
  end
  w, h = num(w), num(h)
  worldSizes[map] = (w and h and w > 0 and h > 0) and { w, h } or false
  return worldSizes[map] and w, worldSizes[map] and h
end

-- The cursor's place on the zone map while it is over the map, or nil.
function P:CursorPlace()
  local mm = g("Minimap")
  if not mm or not mm:IsMouseOver() then return nil end
  local cx, cy = mm:GetCenter()
  local scale = mm:GetEffectiveScale()
  local x, y = GetCursorPosition()
  cx, cy, scale, x, y = num(cx), num(cy), num(scale), num(x), num(y)
  if not (cx and cy and scale and x and y) then return nil end
  local dx, dy = x / scale - cx, y / scale - cy
  local half = (num(mm:GetWidth()) or 0) / 2
  if not Model.Inside(dx, dy, half, self.shape) then return nil end
  local px, py, map = playerPlace()
  if not px then return nil end
  local radius = num(call(C_Minimap and C_Minimap.GetViewRadius))
    or Model.ViewRadius(num(mm:GetZoom()) or 0, call(IsIndoors) == true)
  local facing
  if self:Rotating() then
    facing = num(call(GetPlayerFacing))
    if not facing then return nil end
  end
  local w, h = worldSize(map)
  return Model.CursorPosition(dx, dy, half, radius, facing, px, py, w, h)
end

-- The coordinates text: the cursor's (info color) while the mouse is over the map and the setting is on, else the
-- player's. force: write it even while the cursor's are shown.
function P:UpdateCoords(force)
  local f = self.textFrames and self.textFrames.coords
  if not (self.taken and f and f:IsVisible()) then return end
  local ctx = self.ctx
  local decimals = ctx:Get("coordsDecimals")
  local text, cursor
  if self.hovered and ctx:Get("cursorCoords") then
    local x, y = self:CursorPlace()
    if x then text, cursor = F.Coords(x, y, decimals), true end
  end
  if not text then
    local x, y = playerPlace()
    text = F.Coords(x, y, decimals) or F.MISSING
  end
  if cursor ~= self.cursorShown or force then
    self.cursorShown = cursor
    if cursor then f.text:SetTextColor(ctx:Theme():C("info")) else f.text:SetTextColor(K.HexToRGB(ctx:Get("coordsColor"))) end
  end
  f.text:SetText(text)
  local w = Model.StepWidth(f.w, (num(f.text:GetStringWidth()) or 60) + 6, 4)
  if w ~= f.w then
    f.w = w
    f:SetWidth(w)
    self:Restack()
  end
end

-- While the mouse is over the map, the cursor's coordinates follow it ten times a second.
function P:CursorTicker()
  local ctx = self.ctx
  local want = self.taken and self.hovered and not self.farming and ctx:Get("coords") and ctx:Get("cursorCoords")
  if want and not self.cursorTimer then
    self.cursorTimer = ctx:Ticker(0.1, function() P:UpdateCoords() end)
  elseif not want and self.cursorTimer then
    ctx:CancelTimer(self.cursorTimer)
    self.cursorTimer = nil
    self:UpdateCoords(true)
  end
end

function P:ShowCoordsTip(owner)
  local ctx = self.ctx
  local tip = self:Tip(owner)
  tip:Title("Minimap")
  local x, y = playerPlace()
  local here = F.Coords(x, y, ctx:Get("coordsDecimals"))
  tip:Row("You are at", here or F.MISSING)
  if not here then tip:State("info", "Hidden by the game here") end
  local mm = g("Minimap")
  local zoom, levels = num(mm and mm:GetZoom()), num(mm and mm:GetZoomLevels())
  if zoom and levels then tip:Row("Zoom", ("%d of %d"):format(zoom, math.max(0, levels - 1))) end
  if ctx:Get("cursorCoords") then tip:Line("Over the map: the cursor's coordinates", "hint") end
  self:MapHints(tip)
  tip:Show()
end

-- North marker: an N on the map's edge where north is, while the map turns with the player (twenty times a second).
function P:NorthTicker()
  local ctx = self.ctx
  local north = self.texts and self.texts.north
  if not north then return end
  local want = self.taken and not self.farming and ctx:Get("north") and self:Rotating()
  if want and not self.northTimer then
    self.northTimer = ctx:Ticker(0.05, function() P:PlaceNorth() end)
    self:PlaceNorth()
  elseif not want then
    if self.northTimer then ctx:CancelTimer(self.northTimer) self.northTimer = nil end
    north:Hide()
  end
end

function P:PlaceNorth()
  local north = self.texts.north
  local facing = num(call(GetPlayerFacing))
  if not facing then north:Hide() return end
  local dx, dy = Model.NorthDirection(facing)
  local x, y = Model.EdgePoint(dx, dy, self:MapSide() / 2, self.shape, self.ctx:Get("textSize") * 0.6 + 2)
  north:ClearAllPoints()
  north:SetPoint("CENTER", self.front, "CENTER", x, y)
  north:Show()
end

-- Who pinged: the name in its class color for a few seconds. The name and class may be secret on this client: they go
-- to the text as they are, and a class is colored only when it can be read.
function P:Pinged(unit)
  local f = self.textFrames and self.textFrames.ping
  if not (f and self.taken and self.ctx:Get("pinger")) or type(unit) ~= "string" then return end
  local me = call(UnitIsUnit, unit, "player")
  if K.Readable(me) and me then return end
  local name = call(UnitName, unit)
  if name == nil then return end
  f.text:SetText(name)
  local r, g, b = K.ClassColor(unit)
  if r then f.text:SetTextColor(r, g, b) else f.text:SetTextColor(K.HexToRGB(self.ctx:Get("textColor"))) end
  f:Show()
  self:SizeTexts()
  self:Restack()
  if self.pingTimer then self.ctx:CancelTimer(self.pingTimer) end
  self.pingTimer = self.ctx:After(PING_TIME, function()
    P.pingTimer = nil
    f:Hide()
    P:Restack()
  end)
end

-- Keystone unit frames: the frame editor's layer over the frames (Editor.lua). Each frame shown gets click areas
-- over its parts (Model.EDITOR_PARTS: the bars, name, level, portrait, icons, cast bar, aura rows); a click selects
-- the part in the editor. Dragging places what has a place: an icon on the 3x3 grid around the frame
-- (Model.SpotAt), an aura row on the aura places (Model.AuraSpotAt), the cast bar above, below, on the name or in
-- its own panel (Model.CastDropAt). Three handles size: the line between the health and power bars moves their
-- heights against each other (Model.SplitBars), the frame's right edge its bars width and the cast bar's bottom
-- edge its height (Model.DragSize). A drag is one change, written when the mouse is let go, through the same store
-- as the editor's rows, so its Undo takes it back.
--
-- The layer is made of plain frames on UIParent anchored to the frames' parts: nothing secure is touched, and it
-- exists only while the editor is open, out of combat.
local _, U = ...
local Model, P = U.Model, U.Plugin
local readable = LibStub("Keystone-1.0").Readable

local STRATA = "HIGH"
local MOVE_PX = 4
local HANDLE = 6

local SPOT_NAMES = {}
for _, s in ipairs(U.Shared.ICON_SPOTS) do SPOT_NAMES[s.value] = s.text end
local CAST_NAMES = { name = "On the name", above = "Above the frame", below = "Below the frame", panel = "Own panel" }
local AURA_NAMES = {}
for _, a in ipairs(Model.AURA_PLACES) do AURA_NAMES[a.value] = a.text end

-- A region's rect on the screen, in UIParent units, y up: { l, r, t, b }.
local function rectOf(region)
  local l, b, w, h = region:GetRect()
  if not l then return nil end
  local es = (region.GetEffectiveScale and region:GetEffectiveScale()) or region:GetParent():GetEffectiveScale()
  local s = es / UIParent:GetEffectiveScale()
  return { l = l * s, r = (l + w) * s, b = b * s, t = (b + h) * s }
end

local function cursor()
  local x, y = GetCursorPosition()
  local s = UIParent:GetEffectiveScale()
  return x / s, y / s
end

-- A thin outline of four textures.
local function outline(f, layer)
  f.edges = {}
  for i = 1, 4 do
    local t = f:CreateTexture(nil, layer or "OVERLAY")
    t:SetColorTexture(1, 1, 1, 1)
    f.edges[i] = t
  end
  local e = f.edges
  e[1]:SetPoint("TOPLEFT") e[1]:SetPoint("TOPRIGHT") e[1]:SetHeight(1)
  e[2]:SetPoint("BOTTOMLEFT") e[2]:SetPoint("BOTTOMRIGHT") e[2]:SetHeight(1)
  e[3]:SetPoint("TOPLEFT") e[3]:SetPoint("BOTTOMLEFT") e[3]:SetWidth(1)
  e[4]:SetPoint("TOPRIGHT") e[4]:SetPoint("BOTTOMRIGHT") e[4]:SetWidth(1)
end

local function paint(f, token, alpha)
  local r, g, b = P.ctx:Theme():C(token)
  for _, t in ipairs(f.edges) do
    t:SetColorTexture(r, g, b, alpha)
    t:SetShown(alpha > 0)
  end
end

-- Drop hints: a 3x3 grid (or the cast bar's zones) over the frame while something is dragged, the cell under the
-- mouse lit, and a label saying where it would go.
local hints
local function hintLayer()
  if hints then return hints end
  hints = CreateFrame("Frame", nil, UIParent)
  hints:SetFrameStrata("FULLSCREEN")
  hints:Hide()
  hints.cells = {}
  for i = 1, 9 do
    local t = hints:CreateTexture(nil, "ARTWORK")
    t:SetColorTexture(1, 1, 1, 0.1)
    hints.cells[i] = t
  end
  hints.label = hints:CreateFontString(nil, "OVERLAY")
  P.ctx:Theme():ApplyFont("overlay", 12, nil, true, nil, hints.label)
  return hints
end

local GRID = { "tl", "t", "tr", "l", false, "r", "bl", "b", "br" }

local function placeCell(t, l, b, w, h)
  t:ClearAllPoints()
  t:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", l, b)
  t:SetSize(math.max(1, w), math.max(1, h))
  t:Show()
end

-- The grid over rect r; lit: the key of the cell to light (false for the middle), faint: keys that aren't places.
local function showGrid(r, lit, faint)
  local H = hintLayer()
  local w, h = (r.r - r.l) / 3, (r.t - r.b) / 3
  local ar, ag, ab = P.ctx:Theme():C("accent")
  for i, key in ipairs(GRID) do
    local t = H.cells[i]
    local col, row = (i - 1) % 3, math.floor((i - 1) / 3)
    placeCell(t, r.l + col * w + 1, r.t - (row + 1) * h + 1, w - 2, h - 2)
    if key == lit then t:SetColorTexture(ar, ag, ab, 0.45)
    elseif faint and faint[key or "middle"] then t:SetColorTexture(1, 1, 1, 0.03)
    else t:SetColorTexture(1, 1, 1, 0.1) end
  end
  H:Show()
end

local function showZones(frame, name, lit)
  local H = hintLayer()
  local ar, ag, ab = P.ctx:Theme():C("accent")
  local zones = {
    { key = "above", l = frame.l, b = frame.t + 2, w = frame.r - frame.l, h = 16 },
    { key = "below", l = frame.l, b = frame.b - 18, w = frame.r - frame.l, h = 16 },
  }
  if name then zones[3] = { key = "name", l = name.l, b = name.b, w = name.r - name.l, h = name.t - name.b } end
  for i, t in ipairs(H.cells) do
    local z = zones[i]
    if z then
      placeCell(t, z.l, z.b, z.w, z.h)
      if z.key == lit then t:SetColorTexture(ar, ag, ab, 0.45) else t:SetColorTexture(1, 1, 1, 0.12) end
    else
      t:Hide()
    end
  end
  H:Show()
end

local function hideHints()
  if hints then hints:Hide() end
end

local function hintText(text, x, y)
  local H = hintLayer()
  H.label:ClearAllPoints()
  H.label:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x + 14, y + 10)
  H.label:SetText(text)
end

-- The layer for one frame ----------------------------------------------------------------------------------------
local LEVEL = { frame = 0, health = 2, power = 2, name = 3, level = 3, portrait = 3, cast = 6, buffs = 6, debuffs = 6 }

local function scopeOf(b) return P.EditorScopeOf(b.def.id) end
local function key(b, k) return P:ScopedKey(scopeOf(b), P.editor.mode, k) end
local function value(b, k) return P:EditorStore().Get(key(b, k)) end

-- What a handle covers now: the part's region, the cast bar, an aura row's samples. nil: not shown.
local function regionOf(b, part)
  if part == "frame" then return b end
  if part == "cast" then
    local cb = P.casts[b.def.id]
    return cb and cb:IsVisible() and cb or nil
  end
  if part == "buffs" or part == "debuffs" then
    local a = P.auras[b.def.id]
    if a and a.samples and a.samples[part] then return a.samples[part] end
    local pa = part == "debuffs" and P.partyAuras[b.def.id]
    return pa and pa.samples or nil
  end
  local p = Model.EDITOR_PART[part]
  return p and p.region and b[p.region] or nil
end

local drag -- the drag under way: { h, kind, x0, y0, moved }
local driver

local function onDragUpdate()
  if not drag then return end
  local x, y = cursor()
  if not drag.moved and math.abs(x - drag.x0) + math.abs(y - drag.y0) < MOVE_PX then return end
  drag.moved = true
  local h, b = drag.h, drag.h.b
  local fr = rectOf(b)
  if not fr then return end
  if drag.kind == "spot" then
    local spot = Model.SpotAt(x, y, fr)
    showGrid(fr, spot or false)
    hintText(SPOT_NAMES[spot or "default"] or "", x, y)
  elseif drag.kind == "aura" then
    local place = Model.AuraSpotAt(x, y, fr)
    showGrid(fr, place == "panel" and false or place, { t = true, b = true })
    hintText(AURA_NAMES[place] or place, x, y)
  elseif drag.kind == "cast" then
    local g = b.geometry
    local name = g and g.name and P:LookOf(b.def).castOnName and {
      l = fr.l + g.name.x * (fr.r - fr.l) / math.max(1, b:GetWidth()),
      r = fr.l + (g.name.x + g.name.w) * (fr.r - fr.l) / math.max(1, b:GetWidth()),
      t = fr.t - g.name.y * (fr.t - fr.b) / math.max(1, b:GetHeight()),
      b = fr.t - (g.name.y + g.name.h) * (fr.t - fr.b) / math.max(1, b:GetHeight()),
    } or nil
    drag.name = name
    local pos = Model.CastDropAt(x, y, fr, name)
    showZones(fr, name, pos)
    hintText(CAST_NAMES[pos] or pos, x, y)
  elseif drag.kind == "split" then
    local hp, pp = Model.SplitBars(drag.hp, drag.pp, drag.y0 - y, { 6, 40 }, { 0, 20 })
    hideHints()
    hintLayer():Show()
    for _, t in ipairs(hints.cells) do t:Hide() end
    hintText(("Health %d  ·  Power %d"):format(hp, pp), x, y)
  elseif drag.kind == "width" then
    local w = Model.DragSize(drag.w, x - drag.x0, 70, 320)
    hintLayer():Show()
    for _, t in ipairs(hints.cells) do t:Hide() end
    hintText(("Bars width %d"):format(w), x, y)
  elseif drag.kind == "castH" then
    local ch = Model.DragSize(drag.ch, drag.y0 - y, 8, 26)
    hintLayer():Show()
    for _, t in ipairs(hints.cells) do t:Hide() end
    hintText(("Cast bar height %d"):format(ch), x, y)
  end
end

local function startDrag(h)
  local x, y = cursor()
  local b = h.b
  drag = { h = h, kind = h.drag or "select", x0 = x, y0 = y }
  if drag.kind == "split" then drag.hp, drag.pp = value(b, "hpH"), value(b, "ppH") end
  if drag.kind == "width" then drag.w = value(b, "width") end
  if drag.kind == "castH" then drag.ch = value(b, "castH") end
  if not driver then driver = CreateFrame("Frame") end
  driver:SetScript("OnUpdate", onDragUpdate)
end

local function endDrag()
  local d = drag
  drag = nil
  if driver then driver:SetScript("OnUpdate", nil) end
  hideHints()
  if not d then return end
  local h, b = d.h, d.h.b
  local scope = scopeOf(b)
  local part = h.part
  local x, y = cursor()
  if d.moved or math.abs(x - d.x0) + math.abs(y - d.y0) >= MOVE_PX then
    local fr = rectOf(b)
    if fr then
      if d.kind == "spot" then
        local spotKey = Model.EDITOR_PART[part].spot
        P:EditorSet(key(b, spotKey), Model.SpotAt(x, y, fr) or "default")
      elseif d.kind == "aura" then
        P:EditorSet(key(b, part == "buffs" and "auraBuffPlace" or "auraDebuffPlace"), Model.AuraSpotAt(x, y, fr))
      elseif d.kind == "cast" then
        P:EditorSet(key(b, "castPlace"), Model.CastDropAt(x, y, fr, d.name))
      elseif d.kind == "split" then
        local hp, pp = Model.SplitBars(d.hp, d.pp, d.y0 - y, { 6, 40 }, { 0, 20 })
        if hp ~= d.hp then P:EditorSet(key(b, "hpH"), hp) end
        if pp ~= d.pp then P:EditorSet(key(b, "ppH"), pp) end
      elseif d.kind == "width" then
        P:EditorSet(key(b, "width"), Model.DragSize(d.w, x - d.x0, 70, 320))
      elseif d.kind == "castH" then
        P:EditorSet(key(b, "castH"), Model.DragSize(d.ch, d.y0 - y, 8, 26))
      end
    end
  end
  local sel = part
  if d.kind == "split" then sel = "health" elseif d.kind == "width" then sel = "frame" elseif d.kind == "castH" then sel = "cast" end
  P:EditorSelect(scope, sel)
end

local function handle(ov, b, part, dragKind, level)
  local h = CreateFrame("Button", nil, ov)
  h:SetFrameStrata(STRATA)
  h:SetFrameLevel(ov:GetFrameLevel() + level)
  h:RegisterForClicks("LeftButtonUp")
  h.b, h.part, h.drag = b, part, dragKind
  outline(h)
  paint(h, "accent", 0)
  h:SetScript("OnEnter", function(self)
    self.hover = true
    P:EditorOverlaysRefresh()
    local p = Model.EDITOR_PART[self.part]
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(b.def.title .. ": " .. (p and p.label or self.part))
    local tips = {
      spot = "drag it to a place around the frame", aura = "drag the row to a corner, a side, or away for its own panel",
      cast = "drag it above, below, onto the name, or away for its own panel",
      split = "drag up or down: the health and power bars' heights", width = "drag sideways: the bars width",
      castH = "drag up or down: the cast bar's height",
    }
    GameTooltip:AddLine("click to change it" .. (tips[self.drag] and ("; " .. tips[self.drag]) or ""), 1, 1, 1, true)
    GameTooltip:Show()
  end)
  h:SetScript("OnLeave", function(self)
    self.hover = nil
    GameTooltip:Hide()
    P:EditorOverlaysRefresh()
  end)
  h:SetScript("OnMouseDown", function(self, button) if button == "LeftButton" then startDrag(self) end end)
  h:SetScript("OnMouseUp", function(_, button) if button == "LeftButton" then endDrag() end end)
  h:Hide()
  return h
end

local function buildOverlay(b)
  local ov = CreateFrame("Frame", nil, UIParent)
  ov:SetFrameStrata(STRATA)
  ov:SetFrameLevel(20)
  ov:SetAllPoints(b)
  ov.handles = {}
  for _, p in ipairs(Model.EDITOR_PARTS) do
    local kind = (p.spot and "spot") or (p.key == "cast" and "cast") or ((p.key == "buffs" or p.key == "debuffs") and not b.def.party and "aura") or "select"
    ov.handles[p.key] = handle(ov, b, p.key, kind, LEVEL[p.key] or 5)
  end
  ov.handles.frame:SetAllPoints(ov)
  -- The sizing handles.
  ov.split = handle(ov, b, "health", "split", 8)
  ov.width = handle(ov, b, "frame", "width", 8)
  ov.castH = handle(ov, b, "cast", "castH", 8)
  b.editorOverlay = ov
  return ov
end

-- Whether a part is big enough to take a handle. A text holding a hidden value (the health number in combat) has a
-- hidden size too: it holds something, so it counts as big enough, never compared (K.Readable).
local function sized(region, min)
  local w, h = region:GetWidth(), region:GetHeight()
  if not readable(w, h) then return true end
  return (w or 0) > min and (h or 0) > min
end

local function place(h, region)
  h:ClearAllPoints()
  h:SetAllPoints(region)
end

-- Shows or hides the layer over every frame.
function P:EditorOverlays(on)
  for _, b in pairs(self.buttons) do
    if on then
      local ov = b.editorOverlay or buildOverlay(b)
      ov:Show()
    elseif b.editorOverlay then
      b.editorOverlay:Hide()
    end
  end
  if not on then
    drag = nil
    if driver then driver:SetScript("OnUpdate", nil) end
    hideHints()
  else
    self:EditorOverlaysRefresh()
  end
end

-- Which handles show (the parts the frame shows now) and the outlines: the selected part in the accent color, the
-- one under the mouse fainter.
function P:EditorOverlaysRefresh()
  local ed = self.editor
  if not ed or not ed.open then return end
  for _, b in pairs(self.buttons) do
    local ov = b.editorOverlay
    if ov then
      local shown = b:IsVisible() and b.enabled ~= false
      ov:SetShown(shown)
      if shown then
        local scope = scopeOf(b)
        local selectedFrame = scope == ed.scope
        for part, h in pairs(ov.handles) do
          local region = regionOf(b, part)
          local ok = region and region.IsVisible and region:IsVisible() and sized(region, 2)
          if ok and part ~= "frame" then place(h, region) end
          h:SetShown(ok and true or false)
          local sel = selectedFrame and ed.part == part
          if sel then paint(h, "accent", 1)
          elseif h.hover then paint(h, "accent", 0.5)
          elseif part == "frame" and selectedFrame then paint(h, "accent", 0.3)
          else paint(h, "accent", 0) end
        end
        -- The line between the bars, while the power bar shows.
        local power, health = b.power, b.health
        if power and power:IsVisible() and sized(power, 0) then
          ov.split:ClearAllPoints()
          ov.split:SetPoint("LEFT", health, "BOTTOMLEFT", 0, -1)
          ov.split:SetPoint("RIGHT", health, "BOTTOMRIGHT", 0, -1)
          ov.split:SetHeight(HANDLE)
          ov.split:Show()
        else
          ov.split:Hide()
        end
        -- The bars width: in the looks that size the frame (Tiles).
        if self:LookOf(b.def).frameSize then
          ov.width:ClearAllPoints()
          ov.width:SetPoint("TOPRIGHT", b, "TOPRIGHT", HANDLE / 2, 0)
          ov.width:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", HANDLE / 2, 0)
          ov.width:SetWidth(HANDLE)
          ov.width:Show()
        else
          ov.width:Hide()
        end
        local cb = self.casts[b.def.id]
        if cb and cb:IsVisible() and cb.attached ~= "name" then
          ov.castH:ClearAllPoints()
          ov.castH:SetPoint("LEFT", cb, "BOTTOMLEFT", 0, 0)
          ov.castH:SetPoint("RIGHT", cb, "BOTTOMRIGHT", 0, 0)
          ov.castH:SetHeight(HANDLE)
          ov.castH:Show()
        else
          ov.castH:Hide()
        end
        for _, s in ipairs({ ov.split, ov.width, ov.castH }) do
          paint(s, "warning", s.hover and 1 or 0.45)
        end
      end
    end
  end
end

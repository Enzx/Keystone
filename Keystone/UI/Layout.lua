-- Keystone: panels, saved layout, visibility conditions, idle fade and mover mode.
local _, ns = ...
local Util, Theme, Storage, W, Anim, Bus = ns.Util, ns.Theme, ns.Storage, ns.Widgets, ns.Anim, ns.Bus
local Layout = { panels = {}, order = {}, moving = false, SNAP = 8, GUIDE = 6 }
ns.Layout = Layout

-- Visibility conditions ---------------------------------------------------------------------------------
-- "[combat] show; [mod:alt] show; fade"  ->  { { conds = {"combat"}, action = "show" }, ..., { conds = {}, action = "fade" } }
function Layout.ParseVisibility(s)
  local rules = {}
  if type(s) ~= "string" or Util.Trim(s) == "" then return { { conds = {}, action = "show" } } end
  for _, clause in ipairs(Util.Split(s, ";")) do
    local condStr, action = clause:match("^%[(.-)%]%s*(%a+)$")
    if not condStr then condStr, action = "", clause:match("^(%a+)$") end
    if not action then return nil, "cannot read '" .. clause .. "'" end
    action = action:lower()
    if action ~= "show" and action ~= "hide" and action ~= "fade" then return nil, "unknown action '" .. action .. "'" end
    local conds = {}
    for _, c in ipairs(Util.Split(condStr, ",")) do conds[#conds + 1] = c:lower() end
    rules[#rules + 1] = { conds = conds, action = action }
  end
  return rules
end

local KNOWN = {
  combat = function() return InCombatLockdown() or UnitAffectingCombat("player") end,
  group = function() return IsInGroup() end,
  raid = function() return IsInRaid() end,
  instance = function() local inInstance = IsInInstance() return inInstance end,
  mounted = function() return IsMounted() end,
  resting = function() return IsResting() end,
  target = function() return UnitExists("target") end,
  mod = function() return IsModifierKeyDown() end,
  ["mod:alt"] = function() return IsAltKeyDown() end,
  ["mod:shift"] = function() return IsShiftKeyDown() end,
  ["mod:ctrl"] = function() return IsControlKeyDown() end,
}

function Layout.ValidateVisibility(s)
  local rules, err = Layout.ParseVisibility(s)
  if not rules then return false, err end
  for _, r in ipairs(rules) do
    for _, c in ipairs(r.conds) do
      local base = c:gsub("^no", "")
      if not KNOWN[c] and not KNOWN[base] and c ~= "mouseover" and base ~= "mouseover" then
        return false, "unknown condition '" .. c .. "'"
      end
    end
  end
  return true
end

local function condTrue(c, p)
  local negate = false
  if c:sub(1, 2) == "no" and (KNOWN[c:sub(3)] or c:sub(3) == "mouseover") then negate, c = true, c:sub(3) end
  local v
  if c == "mouseover" then v = p.frame:IsMouseOver() else v = KNOWN[c] and KNOWN[c]() or false end
  if negate then return not v end
  return v and true or false
end

function Layout:Evaluate(p)
  if not p.frame or p.hidden or not p.rules then return end
  if self.moving then
    p.frame:Show()
    p.frame:SetAlpha(1)
    return
  end
  local action = "show"
  for _, r in ipairs(p.rules) do
    local ok = true
    for _, c in ipairs(r.conds) do
      if not condTrue(c, p) then ok = false break end
    end
    if ok then action = r.action break end
  end
  if action == "hide" then
    if not p.secure then p.frame:Hide() end
    return
  end
  if not p.secure then p.frame:Show() end
  local target = 1
  if action == "fade" and GetTime() - (p.lastWake or 0) > (p.fade.delay or 4) and not p.frame:IsMouseOver() then
    target = p.fade.idleAlpha or 0.3
  end
  if p.alphaTarget ~= target then
    p.alphaTarget = target
    local from = p.frame:GetAlpha()
    Anim:Tween(p.frame, from, target, Theme:Motion("normal"), function(v) p.frame:SetAlpha(v) end)
  end
end

function Layout:EvaluateAll()
  for _, p in pairs(self.panels) do self:Evaluate(p) end
end

function Layout:Wake(id)
  local p = self.panels[id]
  if not p then return end
  p.lastWake = GetTime()
  self:Evaluate(p)
end

-- Wake whichever panel contains `frame`.
function Layout:WakeFrame(frame)
  local f = frame
  for _ = 1, 10 do
    if not f then return end
    if f._ksPanelId then self:Wake(f._ksPanelId) return end
    f = f:GetParent()
  end
end

-- Positions ---------------------------------------------------------------------------------------------------
local function resolveRel(id, rel, depth)
  if not rel or rel == "UIParent" then return UIParent end
  depth = depth or 0
  local p = Layout.panels[rel]
  if not p or depth > 8 or rel == id then return UIParent end
  local saved = Storage.profile.layout[rel] or p.spec.default or {}
  if saved.rel and saved.rel ~= "UIParent" then
    -- cycle check along the chain
    local cur, seen = saved.rel, { [rel] = true }
    for _ = 1, 8 do
      if cur == id or seen[cur] then return UIParent end
      seen[cur] = true
      local nxt = Layout.panels[cur] and (Storage.profile.layout[cur] or Layout.panels[cur].spec.default or {}).rel
      if not nxt or nxt == "UIParent" then break end
      cur = nxt
    end
  end
  return p.frame
end

function Layout:ApplyPosition(p)
  local f, spec = p.frame, p.spec
  local pos = Storage.profile.layout[p.id] or {}
  local def = spec.default or {}
  local point = pos.point or def.point or "CENTER"
  f:ClearAllPoints()
  f:SetPoint(point, resolveRel(p.id, pos.rel or def.rel), pos.relPoint or def.relPoint or point, pos.x or def.x or 0, pos.y or def.y or 0)
  local w, h = pos.w or def.w, pos.h or def.h
  if w and h then f:SetSize(w, h) end
  f:SetScale(pos.scale or 1)
  if spec.onResize then ns.Guard:Try(p.ctx, "onResize", spec.onResize, f, f:GetWidth(), f:GetHeight()) end
end

-- Save frame position relative to UIParent using the nearest of 9 anchor points.
function Layout:SavePosition(p)
  local f = p.frame
  local scale = f:GetEffectiveScale() / UIParent:GetEffectiveScale()
  local cx, cy = f:GetCenter()
  if not cx then return end
  cx, cy = cx * scale, cy * scale
  local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
  local w, h = f:GetWidth() * scale, f:GetHeight() * scale
  local hpos = cx < sw / 3 and "LEFT" or (cx > sw * 2 / 3 and "RIGHT" or "")
  local vpos = cy < sh / 3 and "BOTTOM" or (cy > sh * 2 / 3 and "TOP" or "")
  local point = (vpos .. hpos) ~= "" and (vpos .. hpos) or "CENTER"
  local x, y
  if hpos == "LEFT" then x = cx - w / 2 elseif hpos == "RIGHT" then x = cx + w / 2 - sw else x = cx - sw / 2 end
  if vpos == "BOTTOM" then y = cy - h / 2 elseif vpos == "TOP" then y = cy + h / 2 - sh else y = cy - sh / 2 end
  x, y = x / scale, y / scale
  local snap = IsShiftKeyDown() and 1 or self.SNAP
  x, y = Util.Round(x, snap), Util.Round(y, snap)
  local old = Storage.profile.layout[p.id] or {}
  Storage.profile.layout[p.id] = {
    point = point, rel = "UIParent", relPoint = point, x = x, y = y,
    w = p.spec.resizable and f:GetWidth() or old.w, h = p.spec.resizable and f:GetHeight() or old.h,
    scale = old.scale,
  }
  self:ApplyPosition(p)
end

-- Panels ------------------------------------------------------------------------------------------------------------
-- spec: title, chrome (true = themed panel with title bar, "bare" = themed body without title, false = invisible),
--       default = { point, rel, relPoint, x, y, w, h }, movable (default true), resizable, minSize, maxSize,
--       secure, visibility, fade = { idleAlpha, delay }, strata, build(frame, ctx), onResize(frame, w, h)
function Layout:CreatePanel(ctx, id, spec)
  local p = self.panels[id]
  if p then
    p.ctx = ctx
    p.hidden = false
    p.frame:Show()
    self:ApplyPosition(p)
    self:Evaluate(p)
    return p.frame
  end
  spec = spec or {}
  local f
  if spec.chrome == false then
    f = CreateFrame("Frame", nil, UIParent)
  else
    f = W.Panel(UIParent, { title = spec.chrome ~= "bare" and (spec.title or id) or false, strata = spec.strata, bare = spec.chrome == "bare" })
  end
  f:SetFrameStrata(spec.strata or "MEDIUM")
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f._ksPanelId = id
  local def = spec.default or {}
  f:SetSize(def.w or 200, def.h or 100)
  if spec.resizable then
    f:SetResizable(true)
    local minS, maxS = spec.minSize or { 40, 6 }, spec.maxSize or { 2000, 1200 }
    ns.Compat.SetResizeBounds(f, minS[1], minS[2], maxS[1], maxS[2])
  end
  p = { id = id, frame = f, spec = spec, ctx = ctx, secure = spec.secure, fade = spec.fade or {}, lastWake = GetTime() }
  p.rules = Layout.ParseVisibility(spec.visibility) or { { conds = {}, action = "show" } }
  self.panels[id] = p
  self.order[#self.order + 1] = id
  self:CreateMover(p)
  if spec.build then ns.Guard:Try(ctx, "build", spec.build, f, ctx) end
  self:ApplyPosition(p)
  -- Panels docked to this one that were created first fell back to the screen: anchor them now.
  for otherId, o in pairs(self.panels) do
    local pos = Storage.profile.layout[otherId]
    if otherId ~= id and pos and pos.rel == id then self:ApplyPosition(o) end
  end
  self:Evaluate(p)
  f:HookScript("OnEnter", function() Layout:Wake(id) end)
  return f
end

function Layout:SetVisibility(id, visibility, fade)
  local p = self.panels[id]
  if not p then return false end
  local rules, err = Layout.ParseVisibility(visibility)
  if not rules then return false, err end
  p.rules = rules
  if fade then p.fade = fade end
  p.alphaTarget = nil
  self:Evaluate(p)
  return true
end

function Layout:HideOwned(ctx)
  for _, p in pairs(self.panels) do
    if p.ctx == ctx then
      p.hidden = true
      if not p.secure or not InCombatLockdown() then p.frame:Hide() end
    end
  end
end

function Layout:ResetPosition(id)
  Storage.profile.layout[id] = nil
  local p = self.panels[id]
  if p then self:ApplyPosition(p) end
end

function Layout:ApplyAll()
  for _, p in pairs(self.panels) do self:ApplyPosition(p) end
  self:EvaluateAll()
end

function Layout:RestoreLayout(layout)
  Storage.profile.layout = layout
  self:ApplyAll()
end

-- Layout presets (per profile) ---------------------------------------------------------------------------------
-- Returns the trimmed name, or nil and a message.
function Layout.ValidPresetName(name)
  name = Util.Trim(tostring(name or ""))
  if name == "" then return nil, "the name is empty" end
  if #name > 32 then return nil, "the name is longer than 32 characters" end
  if name:find("[%c|]") then return nil, "the name contains control characters or '|'" end
  return name
end

function Layout:ListPresets() return Util.SortedKeys(Storage.profile.layoutPresets) end

function Layout:SavePreset(name)
  local n, err = Layout.ValidPresetName(name)
  if not n then return false, err end
  local presets = Storage.profile.layoutPresets
  local existed = presets[n]
  presets[n] = { layout = Util.DeepCopy(Storage.profile.layout), saved = time() }
  ns.Feedback:Toast({ text = (existed and "Updated layout preset " or "Saved layout preset ") .. n, kind = "success",
    action = { label = "Undo", fn = function() presets[n] = existed end } })
  return true
end

function Layout:LoadPreset(name)
  local preset = Storage.profile.layoutPresets[name or ""]
  if not preset then return false, "no layout preset named " .. tostring(name) end
  if InCombatLockdown() then return false, "can't change the layout in combat" end
  local before = Util.DeepCopy(Storage.profile.layout)
  self:RestoreLayout(Util.DeepCopy(preset.layout or {}))
  ns.Feedback:Toast({ text = "Loaded layout preset " .. name, kind = "success",
    action = { label = "Undo", fn = function()
      if InCombatLockdown() then return end
      Layout:RestoreLayout(before)
    end } })
  return true
end

function Layout:DeletePreset(name)
  local presets = Storage.profile.layoutPresets
  local old = presets[name or ""]
  if not old then return false, "no layout preset named " .. tostring(name) end
  presets[name] = nil
  ns.Feedback:Toast({ text = "Deleted layout preset " .. name, kind = "info",
    action = { label = "Undo", fn = function() presets[name] = old end } })
  return true
end

-- Docking (pure part) ----------------------------------------------------------------------------------------------
-- Dropping a panel next to another panel's edge attaches it there: its position is saved relative to that
-- panel, so moving the parent moves the docked panel too. Rects are { l, r, t, b } in UIParent units (y up).
Layout.DOCK_DIST = 12

-- True when `target` is `id` or is (directly or through others) anchored to `id`.
function Layout.AnchoredTo(layout, target, id)
  local cur = target
  for _ = 1, 16 do
    if cur == id then return true end
    local pos = layout[cur]
    cur = pos and pos.rel
    if not cur or cur == "UIParent" then return false end
  end
  return true -- too long a chain: treat as a cycle
end

-- c: rect of the dragged panel; others: { id = rect }; scale: dragged panel's scale relative to UIParent.
-- Returns a position record { point, rel, relPoint, x, y } plus `side` for the hint, or nil.
function Layout.DockCandidate(c, others, scale, dist)
  dist = dist or Layout.DOCK_DIST
  scale = scale or 1
  local best
  local function near(v) return math.abs(v) <= dist end
  local function consider(cand)
    if cand.gap <= dist and (not best or cand.gap < best.gap) then best = cand end
  end
  for _, id in ipairs(Util.SortedKeys(others)) do
    local o = others[id]
    if math.min(c.r, o.r) - math.max(c.l, o.l) > 0 then -- overlapping horizontally: dock above or below
      local alignRight = not near(c.l - o.l) and near(c.r - o.r)
      for _, s in ipairs({ { side = "below", gap = math.abs(c.t - o.b), v = "TOP", rv = "BOTTOM" },
                           { side = "above", gap = math.abs(c.b - o.t), v = "BOTTOM", rv = "TOP" } }) do
        if alignRight then
          consider({ gap = s.gap, rel = id, side = s.side, point = s.v .. "RIGHT", relPoint = s.rv .. "RIGHT", x = 0, y = 0 })
        else
          consider({ gap = s.gap, rel = id, side = s.side, point = s.v .. "LEFT", relPoint = s.rv .. "LEFT",
            x = near(c.l - o.l) and 0 or (c.l - o.l), y = 0 })
        end
      end
    end
    if math.min(c.t, o.t) - math.max(c.b, o.b) > 0 then -- overlapping vertically: dock left or right
      local y = near(c.t - o.t) and 0 or (c.t - o.t)
      consider({ gap = math.abs(c.l - o.r), rel = id, side = "right", point = "TOPLEFT", relPoint = "TOPRIGHT", x = 0, y = y })
      consider({ gap = math.abs(c.r - o.l), rel = id, side = "left", point = "TOPRIGHT", relPoint = "TOPLEFT", x = 0, y = y })
    end
  end
  if not best then return nil end
  return {
    point = best.point, rel = best.rel, relPoint = best.relPoint, side = best.side,
    x = Util.Round(best.x / scale, 1), y = Util.Round(best.y / scale, 1),
  }
end

-- Docking (in game) -------------------------------------------------------------------------------------------------
function Layout:Rect(frame)
  local l, r, t, b = frame:GetLeft(), frame:GetRight(), frame:GetTop(), frame:GetBottom()
  if not l then return nil end
  local s = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
  return { l = l * s, r = r * s, t = t * s, b = b * s }, s
end

-- Where `p` would dock if dropped now (nil: nowhere, or Shift held).
function Layout:FindDock(p)
  if IsShiftKeyDown() then return nil end
  local rect, scale = self:Rect(p.frame)
  if not rect then return nil end
  local layout, others = Storage.profile.layout, {}
  for id, o in pairs(self.panels) do
    if id ~= p.id and not o.hidden and o.frame:IsShown() and not Layout.AnchoredTo(layout, id, p.id) then
      others[id] = self:Rect(o.frame)
    end
  end
  return Layout.DockCandidate(rect, others, scale)
end

-- Returns true when the panel was docked.
function Layout:Dock(p)
  local cand = self:FindDock(p)
  if not cand then return false end
  local old = Storage.profile.layout[p.id] or {}
  Storage.profile.layout[p.id] = {
    point = cand.point, rel = cand.rel, relPoint = cand.relPoint, x = cand.x, y = cand.y,
    w = p.spec.resizable and p.frame:GetWidth() or old.w, h = p.spec.resizable and p.frame:GetHeight() or old.h,
    scale = old.scale,
  }
  self:ApplyPosition(p)
  self:UpdateMoverLabel(p)
  return true
end

function Layout:UpdateMoverLabel(p)
  if not p.mover then return end
  local pos = Storage.profile.layout[p.id]
  local rel = pos and pos.rel ~= "UIParent" and pos.rel
  local parent = rel and self.panels[rel]
  p.mover.idText:SetText(p.id .. (parent and ("  ·  docked to " .. (parent.spec.title or rel)) or ""))
end

function Layout:ShowDockHint(cand)
  local hint = self.dockHint
  if not cand or not self.panels[cand.rel] then hint:Hide() return end
  local o = self.panels[cand.rel].frame
  hint:ClearAllPoints()
  if cand.side == "below" then
    hint:SetPoint("TOPLEFT", o, "BOTTOMLEFT", 0, 1)
    hint:SetPoint("BOTTOMRIGHT", o, "BOTTOMRIGHT", 0, -2)
  elseif cand.side == "above" then
    hint:SetPoint("BOTTOMLEFT", o, "TOPLEFT", 0, -1)
    hint:SetPoint("TOPRIGHT", o, "TOPRIGHT", 0, 2)
  elseif cand.side == "right" then
    hint:SetPoint("TOPLEFT", o, "TOPRIGHT", -1, 0)
    hint:SetPoint("BOTTOMRIGHT", o, "BOTTOMRIGHT", 2, 0)
  else
    hint:SetPoint("TOPRIGHT", o, "TOPLEFT", 1, 0)
    hint:SetPoint("BOTTOMLEFT", o, "BOTTOMLEFT", -2, 0)
  end
  hint:Show()
end

-- Mover mode -----------------------------------------------------------------------------------------------------------
function Layout:CreateMover(p)
  local f = p.frame
  local m = CreateFrame("Button", nil, f, "BackdropTemplate")
  m:SetAllPoints()
  m:SetFrameLevel(f:GetFrameLevel() + 20)
  m:Hide()
  m:RegisterForDrag("LeftButton")
  m:RegisterForClicks("RightButtonUp")
  W.Backdrop(m, "accentMuted", "accent", nil, "flat")
  local name = W.Text(m, "body", "text")
  name:SetPoint("CENTER", 0, 5)
  name:SetText(p.spec.title or p.id)
  local idText = W.Text(m, "small", "text2")
  idText:SetPoint("TOP", name, "BOTTOM", 0, -2)
  idText:SetText(p.id)
  m.idText = idText
  m:SetScript("OnEnter", function() Layout.hovered = p end)
  m:SetScript("OnDragStart", function()
    Layout.hovered = p
    f:StartMoving()
    Layout.dragging = p
    Layout.guideDriver:Show()
  end)
  m:SetScript("OnDragStop", function()
    f:StopMovingOrSizing()
    Layout.dragging = nil
    Layout.guideDriver:Hide()
    Layout.guideV:Hide()
    Layout.guideH:Hide()
    Layout.dockHint:Hide()
    if not Layout:Dock(p) then
      Layout:SnapToCenter(p)
      Layout:SavePosition(p) -- also undocks: the position is saved relative to the screen again
      Layout:UpdateMoverLabel(p)
    end
  end)
  m:SetScript("OnClick", function() -- right click: reset this panel
    Layout:ResetPosition(p.id)
    Layout:UpdateMoverLabel(p)
  end)
  W.Tip(m, p.spec.title or p.id, "Drag to move; drop next to another panel's edge to dock it there. Arrow keys nudge 1 px (Shift: 10). Shift+drop: no snapping or docking. Right-click resets.")
  if p.spec.resizable then
    local grip = CreateFrame("Button", nil, m)
    grip:SetSize(12, 12)
    grip:SetPoint("BOTTOMRIGHT", -1, 1)
    local gt = W.Fill(grip, "accent", "OVERLAY")
    gt:SetAllPoints()
    grip:SetScript("OnMouseDown", function() f:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function()
      f:StopMovingOrSizing()
      local pos = Storage.profile.layout[p.id]
      if pos and pos.rel and pos.rel ~= "UIParent" and Layout.panels[pos.rel] then
        pos.w, pos.h = f:GetWidth(), f:GetHeight() -- docked: keep the dock, just store the new size
        Layout:ApplyPosition(p)
      else
        Layout:SavePosition(p)
      end
    end)
  end
  p.mover = m
end

function Layout:SnapToCenter(p)
  local cx = p.frame:GetCenter()
  if not cx then return end
  local scale = p.frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
  local sw = UIParent:GetWidth()
  if math.abs(cx * scale - sw / 2) < self.GUIDE then
    local _, cy = p.frame:GetCenter()
    p.frame:ClearAllPoints()
    p.frame:SetPoint("CENTER", UIParent, "BOTTOMLEFT", sw / 2 / scale, cy)
  end
end

function Layout:InitMover()
  local gv = UIParent:CreateTexture(nil, "OVERLAY")
  gv:SetWidth(1)
  gv:SetPoint("TOP", UIParent, "TOP")
  gv:SetPoint("BOTTOM", UIParent, "BOTTOM")
  gv:Hide()
  local gh = UIParent:CreateTexture(nil, "OVERLAY")
  gh:SetHeight(1)
  gh:SetPoint("LEFT", UIParent, "LEFT")
  gh:SetPoint("RIGHT", UIParent, "RIGHT")
  gh:Hide()
  Theme:Style(gv, function(o) o:SetColorTexture(Theme:C("accent")) end)
  Theme:Style(gh, function(o) o:SetColorTexture(Theme:C("accent")) end)
  self.guideV, self.guideH = gv, gh

  local driver = CreateFrame("Frame")
  driver:Hide()
  driver:SetScript("OnUpdate", function()
    local p = Layout.dragging
    if not p then return end
    local cx, cy = p.frame:GetCenter()
    if not cx then return end
    local scale = p.frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
    gv:SetShown(math.abs(cx * scale - UIParent:GetWidth() / 2) < Layout.GUIDE)
    gh:SetShown(math.abs(cy * scale - UIParent:GetHeight() / 2) < Layout.GUIDE)
    Layout:ShowDockHint(Layout:FindDock(p))
  end)
  self.guideDriver = driver

  -- Dock hint: an accent bar on the edge the dragged panel would attach to.
  local hintHolder = CreateFrame("Frame", nil, UIParent)
  hintHolder:SetFrameStrata("FULLSCREEN_DIALOG")
  hintHolder:SetAllPoints()
  local dockHint = hintHolder:CreateTexture(nil, "OVERLAY")
  dockHint:Hide()
  Theme:Style(dockHint, function(o) o:SetColorTexture(Theme:C("accent")) end)
  self.dockHint = dockHint

  -- Grid
  local grid = CreateFrame("Frame", nil, UIParent)
  grid:SetAllPoints()
  grid:SetFrameStrata("BACKGROUND")
  grid:Hide()
  self.grid = grid
  local step = 32
  local lines = {}
  for x = step, 4096, step do
    local t = grid:CreateTexture(nil, "BACKGROUND")
    t:SetColorTexture(1, 1, 1, x % (step * 4) == 0 and 0.08 or 0.04)
    t:SetWidth(1)
    t:SetPoint("TOP", grid, "TOPLEFT", x, 0)
    t:SetPoint("BOTTOM", grid, "BOTTOMLEFT", x, 0)
    lines[#lines + 1] = t
  end
  for y = step, 2400, step do
    local t = grid:CreateTexture(nil, "BACKGROUND")
    t:SetColorTexture(1, 1, 1, y % (step * 4) == 0 and 0.08 or 0.04)
    t:SetHeight(1)
    t:SetPoint("LEFT", grid, "BOTTOMLEFT", 0, y)
    t:SetPoint("RIGHT", grid, "BOTTOMRIGHT", 0, y)
  end

  -- Hint bar
  local bar = W.Panel(UIParent, { title = false, width = 720, height = 36, strata = "FULLSCREEN_DIALOG" })
  bar:SetPoint("TOP", 0, -40)
  bar:Hide()
  bar.body:Hide()
  local hint = W.Text(bar, "body", "text2")
  hint:SetPoint("LEFT", 12, 0)
  hint:SetText("Mover: drag panels  ·  drop on an edge to dock  ·  arrows nudge (Shift 10)  ·  Shift+drop = free  ·  Esc cancels")
  local done = W.Button(bar, "Done", "primary", function() Layout:SetMoverMode(false, false) end)
  done:SetPoint("RIGHT", -8, 0)
  local cancel = W.Button(bar, "Cancel", "ghost", function() Layout:SetMoverMode(false, true) end)
  cancel:SetPoint("RIGHT", done, "LEFT", -6, 0)
  self.hintBar = bar

  -- Keyboard: arrows nudge the hovered panel, Esc cancels; everything else passes through.
  local keys = CreateFrame("Frame", nil, UIParent)
  keys:Hide()
  keys:EnableKeyboard(true)
  keys:SetScript("OnKeyDown", function(self, key)
    local handled = false
    if key == "ESCAPE" then
      Layout:SetMoverMode(false, true)
      handled = true
    else
      local d = IsShiftKeyDown() and 10 or 1
      local dir = ({ LEFT = { -d, 0 }, RIGHT = { d, 0 }, UP = { 0, d }, DOWN = { 0, -d } })[key]
      local p = Layout.hovered
      if dir and p then
        local pos = Storage.profile.layout[p.id]
        if not pos then Layout:SavePosition(p) pos = Storage.profile.layout[p.id] end
        pos.x, pos.y = (pos.x or 0) + dir[1], (pos.y or 0) + dir[2]
        Layout:ApplyPosition(p)
        handled = true
      end
    end
    if not InCombatLockdown() then self:SetPropagateKeyboardInput(not handled) end
  end)
  self.keys = keys
end

function Layout:SetMoverMode(on, cancel)
  if on == self.moving then return end
  if on and InCombatLockdown() then
    ns.Feedback:Toast({ text = "Can't move panels in combat", sub = "Try again when combat ends", kind = "warning", priority = "high" })
    return
  end
  if on then
    self.snapshot = Util.DeepCopy(Storage.profile.layout)
    self.moving = true
    for _, p in pairs(self.panels) do
      if not p.hidden then
        p.frame:Show()
        p.frame:SetAlpha(1)
        p.alphaTarget = nil
        self:UpdateMoverLabel(p)
        p.mover:Show()
      end
    end
    self.grid:Show()
    self.hintBar:Show()
    self.keys:Show()
  else
    self.moving = false
    for _, p in pairs(self.panels) do p.mover:Hide() end
    self.grid:Hide()
    self.hintBar:Hide()
    self.keys:Hide()
    local snapshot = self.snapshot
    self.snapshot = nil
    if cancel and snapshot then
      self:RestoreLayout(snapshot)
      ns.Feedback:Toast({ text = "Layout changes cancelled", kind = "info", priority = "low" })
    else
      self:EvaluateAll()
      ns.Feedback:Toast({ text = "Layout saved to profile " .. Storage.profileName, kind = "success",
        action = snapshot and { label = "Undo", fn = function()
          if InCombatLockdown() then return end
          Layout:RestoreLayout(snapshot)
        end } or nil })
    end
  end
  Bus:Send("KS_MOVER_MODE", on)
end

function Layout:Init()
  self:InitMover()
  local events = {
    "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "GROUP_ROSTER_UPDATE", "PLAYER_ENTERING_WORLD",
    "ZONE_CHANGED_NEW_AREA", "PLAYER_UPDATE_RESTING", "PLAYER_TARGET_CHANGED", "MODIFIER_STATE_CHANGED",
    "PLAYER_MOUNT_DISPLAY_CHANGED",
  }
  for _, ev in ipairs(events) do
    Bus:RegisterEvent(nil, ev, function() Layout:EvaluateAll() end, { coalesce = 0.05 })
  end
  -- Idle fade, mouseover and mounted need a light poll (4x per second, only panels whose rules use them).
  C_Timer.NewTicker(0.25, function()
    if Layout.moving then return end
    for _, p in pairs(Layout.panels) do
      if not p.hidden and Layout.IsDynamic(p.rules) then Layout:Evaluate(p) end
    end
  end)
end

function Layout.IsDynamic(rules)
  for _, r in ipairs(rules or {}) do
    if r.action == "fade" then return true end
    for _, c in ipairs(r.conds) do
      if c:find("mouseover") or c:find("mounted") then return true end
    end
  end
  return false
end

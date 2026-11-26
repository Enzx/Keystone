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

-- The visibility picker (the "Show" row of a plugin page, OptionsGen), so nobody has to type rules. Pure: rule
-- strings in and out, for the specs. A picker state is { mode, conds = { [condition] = true }, fade }:
--   always   "show", or "fade" when Fade when idle is on; then its conditions keep the element at full opacity:
--            "[combat] show; [mod:alt] show; fade"
--   only     shown while any condition holds, hidden otherwise: "[combat] show; hide" ("[combat] fade; hide" with
--            fade); no condition at all is "hide"
--   except   hidden while any condition holds: "[combat] hide; show" ("[combat] hide; fade" with fade)
--   custom   anything else; the rule is kept as it was typed
-- Each condition gets a clause of its own (several clauses: any of them), in the order of the list below.
Layout.VISIBILITY_CONDITIONS = {
  { key = "combat", label = "In combat" },
  { key = "group", label = "In a group" },
  { key = "raid", label = "In a raid" },
  { key = "instance", label = "In an instance" },
  { key = "resting", label = "Resting" },
  { key = "mounted", label = "Mounted" },
  { key = "target", label = "With a target" },
  { key = "mouseover", label = "Mouse over it" },
  { key = "mod:alt", label = "Alt held" },
  { key = "mod:shift", label = "Shift held" },
  { key = "mod:ctrl", label = "Ctrl held" },
  { key = "mod", label = "Any modifier held" },
}
Layout.VISIBILITY_MODES = {
  { value = "always", text = "Always" },
  { value = "only", text = "Only when" },
  { value = "except", text = "Except when" },
  { value = "custom", text = "Custom rules" },
}
local PICKABLE = {}
for _, c in ipairs(Layout.VISIBILITY_CONDITIONS) do PICKABLE[c.key] = true end

-- The rule a picker state stands for; nil for custom (the typed rule stands).
function Layout.VisibilityRule(state)
  local mode, fade = state and state.mode, state and state.fade and true or false
  local base, action
  if mode == "always" then
    if not fade then return "show" end
    base, action = "fade", "show"
  elseif mode == "only" then
    base, action = "hide", fade and "fade" or "show"
  elseif mode == "except" then
    base, action = fade and "fade" or "show", "hide"
  else
    return nil
  end
  local parts = {}
  for _, c in ipairs(Layout.VISIBILITY_CONDITIONS) do
    if state.conds and state.conds[c.key] then parts[#parts + 1] = "[" .. c.key .. "] " .. action end
  end
  parts[#parts + 1] = base
  return table.concat(parts, "; ")
end

-- (clause action, last action) -> mode, fade
local PICKED = {
  ["show|fade"] = { "always", true }, ["show|hide"] = { "only", false }, ["fade|hide"] = { "only", true },
  ["hide|show"] = { "except", false }, ["hide|fade"] = { "except", true },
}

-- The picker state for a rule: what the picker shows. A rule it can't express (several conditions in one clause,
-- a negated or unknown condition, mixed actions, an unconditional clause before the last) is { mode = "custom" }.
function Layout.VisibilityPick(rule)
  local custom = { mode = "custom", conds = {}, fade = false }
  local rules = Layout.ValidateVisibility(rule) and Layout.ParseVisibility(rule)
  if not rules then return custom end
  local last = rules[#rules]
  if #last.conds > 0 then return custom end
  if #rules == 1 then
    if last.action == "hide" then return { mode = "only", conds = {}, fade = false } end
    return { mode = "always", conds = {}, fade = last.action == "fade" }
  end
  local conds, action = {}, rules[1].action
  for i = 1, #rules - 1 do
    local r = rules[i]
    local c = r.conds[1]
    if #r.conds ~= 1 or r.action ~= action or not PICKABLE[c] or conds[c] then return custom end
    conds[c] = true
  end
  local picked = PICKED[action .. "|" .. last.action]
  if not picked then return custom end
  return { mode = picked[1], conds = conds, fade = picked[2] }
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
  if p.host then
    -- Embedded: the host panel fades and hides; only "hide" rules (nothing to show) still apply.
    local hide = false
    for _, r in ipairs(p.rules) do
      if #r.conds == 0 then hide = r.action == "hide" break end
    end
    p.frame:SetShown(not hide)
    p.frame:SetAlpha(1)
    p.alphaTarget = nil
    return
  end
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
  -- Secure panels (unit frames) can't be shown or hidden in combat: there "hide" fades them out instead,
  -- and the next evaluation after combat (PLAYER_REGEN_ENABLED) hides them for real.
  local locked = p.secure and InCombatLockdown()
  if action == "hide" then
    if not locked then
      p.frame:Hide()
    elseif p.alphaTarget ~= 0 then
      p.alphaTarget = 0
      Anim:Tween(p.frame, p.frame:GetAlpha(), 0, Theme:Motion("normal"), function(v) p.frame:SetAlpha(v) end)
    end
    return
  end
  if not locked then p.frame:Show() end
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

-- A secure panel (unit frames) can't be moved or resized in combat: the change waits for PLAYER_REGEN_ENABLED
-- (Layout:FlushLocked). asked: the player made the change (Layout:ResetPosition), and is told once per fight that it
-- will happen then; placements a plugin causes wait silently.
function Layout:DeferLocked(p, asked)
  p.pendingApply = true
  if asked and not self.toldLocked then
    self.toldLocked = true
    ns.Feedback:Toast({ text = "Panel changes wait for combat to end", sub = "Unit frames can't move in combat", kind = "info", priority = "high" })
  end
end

function Layout:FlushLocked()
  self.toldLocked = nil
  for id, p in pairs(self.panels) do
    -- Embedded or released while locked: the last of those wins (Embed and Release place the panel themselves).
    local host = p.pendingHost
    p.pendingHost = nil
    if host then self:Embed(id, host) elseif host == false then self:Release(id) end
    -- Hidden while locked (plugin disabled, frame turned off): the frame stayed up until now.
    if p.hidden then p.frame:Hide() end
    if p.pendingReset then Storage.profile.layout[id] = nil end
    local apply = p.pendingApply or p.pendingReset
    p.pendingApply, p.pendingReset = nil, nil
    -- A hidden panel is placed again when it comes back (CreatePanel, SetHidden).
    if apply and not p.hidden then self:ApplyPosition(p) end
  end
end

-- asked: the player made the change (Reset everything): a secure panel in combat says it moves after combat.
function Layout:ApplyPosition(p, asked)
  if p.secure and InCombatLockdown() then self:DeferLocked(p, asked) return end
  local f, spec = p.frame, p.spec
  local pos = Storage.profile.layout[p.id] or {}
  local def = spec.default or {}
  -- A saved dock that loops (saved before docking knew about default docks) would leave the panel nowhere:
  -- drop it and go back to the default place.
  if pos.rel and Layout.Loops(self:Effective(), p.id, pos.rel) then
    Storage.profile.layout[p.id] = nil
    pos = {}
  end
  f:ClearAllPoints()
  if p.host then
    f:SetScale(1)
    f:SetAllPoints(p.host)
  elseif p.span then
    -- Full width along the top or bottom edge; only the height is the panel's own.
    f:SetScale(pos.scale or 1)
    f:SetPoint(p.span .. "LEFT", UIParent, p.span .. "LEFT", 0, 0)
    f:SetPoint(p.span .. "RIGHT", UIParent, p.span .. "RIGHT", 0, 0)
    f:SetHeight(pos.h or def.h or 24)
  else
    local point = pos.point or def.point or "CENTER"
    f:SetPoint(point, resolveRel(p.id, pos.rel or def.rel), pos.relPoint or def.relPoint or point, pos.x or def.x or 0, pos.y or def.y or 0)
    local w, h = pos.w or def.w, pos.h or def.h
    if spec.size then
      local ok, sw, sh = pcall(spec.size)
      if ok and sw and sh then w, h = sw, sh end
    end
    if w and h then f:SetSize(w, h) end
    f:SetScale(pos.scale or 1)
  end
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
--       secure, visibility, fade = { idleAlpha, delay }, strata, build(frame, ctx), onResize(frame, w, h),
--       size() -> w, h (the owner decides the size, e.g. from its settings; nil: the saved or default size),
--       onSized(w, h) (the mover's grip was let go: the owner turns the new size into its settings),
--       onMoverClick() (left-click on the panel in mover mode: the owner opens its settings there),
--       looks, quick, advanced, applyLook(frame, look, advanced) (the element's looks and style popover,
--       UI/Elements.lua; without onMoverClick, a click in the mover opens the host's style popover)
local STYLE_FIELDS = { "looks", "quick", "advanced", "applyLook" }

function Layout:CreatePanel(ctx, id, spec)
  local p = self.panels[id]
  if p then
    p.ctx = ctx
    p.hidden = false
    -- The style fields come with every enable (their functions close over this enable's state).
    if spec then
      for _, k in ipairs(STYLE_FIELDS) do p.spec[k] = spec[k] end
    end
    -- In combat a secure panel is shown by the evaluation after combat (PLAYER_REGEN_ENABLED).
    if not p.secure or not InCombatLockdown() then p.frame:Show() end
    self:ApplyPosition(p)
    self:Evaluate(p)
    if ns.Elements then ns.Elements:Apply(id) end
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
  self:UpdatePoll()
  self.order[#self.order + 1] = id
  self:CreateMover(p)
  if spec.build then ns.Guard:Try(ctx, "build", spec.build, f, ctx) end
  self:ApplyPosition(p)
  -- The element's look, once it is built (UI/Elements.lua).
  if ns.Elements then ns.Elements:Apply(id) end
  -- Panels docked to this one that were created first fell back to the screen: anchor them now.
  for otherId, o in pairs(self.panels) do
    local pos = Storage.profile.layout[otherId]
    if otherId ~= id and pos and pos.rel == id then self:ApplyPosition(o) end
  end
  self:Evaluate(p)
  -- Hooking OnEnter turns the mouse on for the frame on this client. An invisible panel (the notifications'
  -- holder, a unit frame's slot) would then swallow clicks where nothing is drawn: targeting in the world through
  -- an empty toast area failed. Keep the mouse as the panel had it; its children take the mouse themselves, and
  -- the idle fade polls IsMouseOver instead.
  local clicks = f.IsMouseClickEnabled and f:IsMouseClickEnabled()
  local motion = f.IsMouseMotionEnabled and f:IsMouseMotionEnabled()
  local mouse = f:IsMouseEnabled()
  f:HookScript("OnEnter", function() Layout:Wake(id) end)
  if f.SetMouseClickEnabled and f.SetMouseMotionEnabled and clicks ~= nil then
    f:SetMouseClickEnabled(clicks and true or false)
    f:SetMouseMotionEnabled(motion and true or false)
  elseif not mouse then
    f:EnableMouse(false)
  end
  return f
end

function Layout:SetVisibility(id, visibility, fade)
  local p = self.panels[id]
  if not p then return false end
  local rules, err = Layout.ParseVisibility(visibility)
  if not rules then return false, err end
  p.rules = rules
  self:UpdatePoll()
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

-- Takes one panel off the screen and out of the mover (a unit frame the user turned off), or brings it back.
-- Secure panels change only out of combat; callers queue through ctx:Secure.
function Layout:SetHidden(id, hidden)
  local p = self.panels[id]
  if not p then return end
  p.hidden = hidden and true or false
  if hidden then
    if p.mover then p.mover:Hide() end
    if not p.secure or not InCombatLockdown() then p.frame:Hide() end
    return
  end
  p.alphaTarget = nil
  if not p.secure or not InCombatLockdown() then p.frame:Show() end
  self:ApplyPosition(p)
  self:Evaluate(p)
  if self.moving and not p.host and p.mover then
    self:UpdateMoverLabel(p)
    p.mover:Show()
  end
end

-- Returns false when the reset waits for combat to end (a secure panel keeps its place until then).
function Layout:ResetPosition(id)
  local p = self.panels[id]
  if p and p.secure and InCombatLockdown() then
    p.pendingReset = true
    self:DeferLocked(p, true)
    return false
  end
  Storage.profile.layout[id] = nil
  if p then self:ApplyPosition(p) end
  return true
end

-- The owner's size changed (spec.size): apply it.
function Layout:Refit(id)
  local p = self.panels[id]
  if p then self:ApplyPosition(p) end
end

function Layout:ApplyAll(asked)
  for _, p in pairs(self.panels) do self:ApplyPosition(p, asked) end
  self:EvaluateAll()
end

-- Changes where a panel sits while the user hasn't placed it (no saved position).
function Layout:SetDefault(id, default)
  local p = self.panels[id]
  if not p then return end
  p.spec.default = default
  if not Storage.profile.layout[id] then self:ApplyPosition(p) end
end

-- Full-width panels -------------------------------------------------------------------------------------------
-- A spanning panel runs along the top or bottom edge of the screen. In the mover it moves between the two
-- edges: dropped in the upper half it goes to the top. Pure, for the specs.
function Layout.SpanEdge(centerY, screenHeight)
  return centerY >= screenHeight / 2 and "TOP" or "BOTTOM"
end

-- edge: "TOP", "BOTTOM", or nil to go back to the saved position.
function Layout:SetSpan(id, edge)
  local p = self.panels[id]
  if not p then return end
  p.span = (edge == "TOP" or edge == "BOTTOM") and edge or nil
  self:ApplyPosition(p)
  self:UpdateMoverLabel(p)
end

-- Embedding ---------------------------------------------------------------------------------------------------------
-- A panel can be shown inside a slot of another panel (the XP bar on the status bar). While embedded it
-- fills the slot, follows the host's visibility and fade, draws no frame of its own and has no mover; its
-- saved position is kept for when it is released.
-- A secure panel can't be re-parented in combat: the change waits for combat to end (pendingHost: the host to
-- embed in, or false to release; FlushLocked carries it out) and Embed still answers true, as it will happen.
function Layout:Embed(id, host)
  local p = self.panels[id]
  if not p or not host then return false end
  if p.secure and InCombatLockdown() then
    p.pendingHost = host
    self:DeferLocked(p)
    return true
  end
  p.pendingHost = nil
  p.host = host
  local f = p.frame
  f:SetParent(host)
  f:SetFrameStrata(host:GetFrameStrata())
  f:SetFrameLevel(host:GetFrameLevel() + 2)
  if p.mover then p.mover:Hide() end
  Anim:Stop(f) -- an idle fade in progress would keep changing its alpha
  W.SetEmbedded(f, true)
  self:ApplyPosition(p)
  self:Evaluate(p)
  return true
end

function Layout:Release(id)
  local p = self.panels[id]
  if not p then return end
  if p.secure and InCombatLockdown() then
    -- Embedded now: released after combat. Only waiting to be embedded: that wait is called off.
    if p.host then
      p.pendingHost = false
      self:DeferLocked(p)
    else
      p.pendingHost = nil
    end
    return
  end
  p.pendingHost = nil
  if not p.host then return end
  p.host = nil
  local f = p.frame
  f:SetParent(UIParent)
  f:SetFrameStrata(p.spec.strata or "MEDIUM")
  W.SetEmbedded(f, false)
  p.alphaTarget = nil
  self:ApplyPosition(p)
  self:Evaluate(p)
  if self.moving and not p.hidden and p.mover then
    self:UpdateMoverLabel(p)
    p.mover:Show()
  end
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

-- Where each panel is anchored now: its saved position, or its default while the user hasn't placed it.
function Layout.WithDefaults(saved, defaults)
  local out = {}
  for id, pos in pairs(defaults) do out[id] = pos end
  for id, pos in pairs(saved) do out[id] = pos end
  return out
end

-- True when docking `id` to `rel` would make a loop (rel already hangs from id, directly or through others).
function Layout.Loops(layout, id, rel)
  return rel ~= nil and rel ~= "UIParent" and Layout.AnchoredTo(layout, rel, id)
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
function Layout:Effective()
  local defaults = {}
  for id, p in pairs(self.panels) do defaults[id] = p.spec.default end
  return Layout.WithDefaults(Storage.profile.layout, defaults)
end

function Layout:Rect(frame)
  local l, r, t, b = frame:GetLeft(), frame:GetRight(), frame:GetTop(), frame:GetBottom()
  if not l then return nil end
  local s = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
  return { l = l * s, r = r * s, t = t * s, b = b * s }, s
end

-- Where `p` would dock if dropped now (nil: nowhere, or Shift held).
function Layout:FindDock(p)
  if IsShiftKeyDown() or p.span then return nil end
  local rect, scale = self:Rect(p.frame)
  if not rect then return nil end
  -- Panels docked by default (a unit frame's cast bar, the pet frame) count as docked too: a panel must never
  -- dock to one that already hangs from it.
  local layout, others = self:Effective(), {}
  for id, o in pairs(self.panels) do
    if id ~= p.id and not o.hidden and not o.host and o.frame:IsShown() and not Layout.AnchoredTo(layout, id, p.id) then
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
  local where = p.span and ("  ·  full width, " .. p.span:lower() .. " edge")
    or (parent and ("  ·  docked to " .. (parent.spec.title or rel))) or ""
  p.mover.idText:SetText(p.id .. where)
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
  m:RegisterForClicks("LeftButtonUp", "RightButtonUp")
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
    Layout.dragEnd = GetTime()
    Layout.dragging = nil
    Layout.guideDriver:Hide()
    Layout.guideV:Hide()
    Layout.guideH:Hide()
    Layout.dockHint:Hide()
    if p.span then
      -- Full width: snap to the nearer edge and tell the owner (it keeps the edge as a setting).
      local _, cy = f:GetCenter()
      local scale = f:GetEffectiveScale() / UIParent:GetEffectiveScale()
      local edge = Layout.SpanEdge((cy or 0) * scale, UIParent:GetHeight())
      p.span = edge
      if p.spec.onSpanEdge then ns.Guard:Try(p.ctx, "onSpanEdge", p.spec.onSpanEdge, edge) end
      Layout:ApplyPosition(p)
      Layout:UpdateMoverLabel(p)
    elseif not Layout:Dock(p) then
      Layout:SnapToCenter(p)
      Layout:SavePosition(p) -- also undocks: the position is saved relative to the screen again
      Layout:UpdateMoverLabel(p)
    end
  end)
  m:SetScript("OnClick", function(_, button)
    if button == "LeftButton" then
      -- A click (not the end of a drag) opens the owner's settings for this panel, or the host's style popover
      -- when the panel declares looks or quick options.
      if GetTime() - (Layout.dragEnd or 0) <= 0.2 then return end
      if p.spec.onMoverClick then
        ns.Guard:Try(p.ctx, "onMoverClick", p.spec.onMoverClick)
      elseif ns.Elements.HasStyle(p.spec) and ns.StylePopover then
        ns.StylePopover:Open(p.id)
      end
      return
    end
    Layout:ResetPosition(p.id) -- right click: reset this panel
    Layout:UpdateMoverLabel(p)
  end)
  -- Read when the tip shows: the style fields can arrive after the mover is made (a panel enabled again).
  m:HookScript("OnEnter", function()
    local click = (p.spec.onMoverClick and "Click for its settings. ")
      or (ns.Elements.HasStyle(p.spec) and "Click for its look and settings. ") or ""
    GameTooltip:SetOwner(m, "ANCHOR_RIGHT")
    GameTooltip:AddLine(p.spec.title or p.id, 1, 1, 1)
    GameTooltip:AddLine(click .. "Drag to move; drop next to another panel's edge to dock it there. Arrow keys nudge 1 px (Shift: 10). Shift+drop: no snapping or docking. Right-click resets.", 0.64, 0.66, 0.71, true)
    GameTooltip:Show()
  end)
  m:HookScript("OnLeave", function() GameTooltip:Hide() end)
  if p.spec.resizable then
    local grip = CreateFrame("Button", nil, m)
    grip:SetSize(12, 12)
    grip:SetPoint("BOTTOMRIGHT", -1, 1)
    local gt = W.Fill(grip, "accent", "OVERLAY")
    gt:SetAllPoints()
    -- Layout.sizing: the panel whose grip is held, so leaving mover mode can let go of it (SetMoverMode).
    grip:SetScript("OnMouseDown", function()
      Layout.sizing = p
      f:StartSizing("BOTTOMRIGHT")
    end)
    grip:SetScript("OnMouseUp", function()
      if Layout.sizing ~= p then return end -- let go already (mover mode ended mid-resize)
      Layout.sizing = nil
      f:StopMovingOrSizing()
      Layout.dragEnd = GetTime()
      if p.spec.onSized then ns.Guard:Try(p.ctx, "onSized", p.spec.onSized, f:GetWidth(), f:GetHeight()) end
      local pos = Storage.profile.layout[p.id]
      if p.span then -- full width: only the height is kept
        pos = pos or {}
        pos.h = f:GetHeight()
        Storage.profile.layout[p.id] = pos
        Layout:ApplyPosition(p)
      elseif pos and pos.rel and pos.rel ~= "UIParent" and Layout.panels[pos.rel] then
        pos.w, pos.h = f:GetWidth(), f:GetHeight() -- docked: keep the dock, just store the new size
        Layout:ApplyPosition(p)
      else
        Layout:SavePosition(p)
      end
    end)
    m.grip = grip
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
  for x = step, 4096, step do
    local t = grid:CreateTexture(nil, "BACKGROUND")
    t:SetColorTexture(1, 1, 1, x % (step * 4) == 0 and 0.08 or 0.04)
    t:SetWidth(1)
    t:SetPoint("TOP", grid, "TOPLEFT", x, 0)
    t:SetPoint("BOTTOM", grid, "BOTTOMLEFT", x, 0)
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
      -- The style popover closes first; the next Escape cancels the mover.
      local pop = ns.StylePopover
      if pop and pop:IsShown() then pop:Close() else Layout:SetMoverMode(false, true) end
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
      if not p.hidden and not p.host then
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
    -- Left in the middle of a drag (Esc, or combat starting): drop the panel where it is, as letting go
    -- would. Hiding the mover doesn't end the drag, so the frame would keep following the cursor.
    local dragged = self.dragging
    if dragged then dragged.mover:GetScript("OnDragStop")(dragged.mover) end
    -- The same for a resize by the grip: keep the size it has now, as letting go of the grip would.
    local sized = self.sizing
    if sized and sized.mover.grip then sized.mover.grip:GetScript("OnMouseUp")(sized.mover.grip) end
    self.sizing = nil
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
  -- Bus messages about the settings UI, for plugins (ctx:Listen):
  --   KS_MOVER_MODE(on)          mover mode turned on (true) or off (false), sent here
  --   KS_SETTINGS_WINDOW(shown)  the Keystone window (/ks) opened (true) or closed (false), sent by UI/Manager.lua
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
  Bus:RegisterEvent(nil, "PLAYER_REGEN_ENABLED", function() Layout:FlushLocked() end)
  self.ready = true
  self:UpdatePoll()
end

-- Idle fade, mouseover and mounted need a light poll (4x per second, only panels whose rules use them). The
-- ticker runs only while some panel has such a rule.
local function poll()
  if Layout.moving then return end
  for _, p in pairs(Layout.panels) do
    if not p.hidden and Layout.IsDynamic(p.rules) then Layout:Evaluate(p) end
  end
end

function Layout:UpdatePoll()
  if not self.ready then return end
  local need = false
  for _, p in pairs(self.panels) do
    if Layout.IsDynamic(p.rules) then need = true break end
  end
  if need and not self.poller then
    self.poller = C_Timer.NewTicker(0.25, poll)
  elseif not need and self.poller then
    self.poller:Cancel()
    self.poller = nil
  end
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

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

-- The kind of instance you are in: "party" (a dungeon), "raid", "pvp" (a battleground), or "none". This client has
-- no arenas (their units carry battleground flag carriers), so "arena" is not one of the conditions.
local function instanceType()
  local inInstance, kind = IsInInstance()
  if not inInstance or not Util.Readable(kind) then return "none" end
  return kind
end

-- The role you play (Layout.PlayerRole): the group's assigned role for you, else the one picked for this
-- character (/ks role, or a plugin's editor: ctx:SetPlayerRole). Classic has no specs, so nothing is guessed
-- from talents.
local GROUP_ROLE = { TANK = "tank", HEALER = "healer", DAMAGER = "damage" }
Layout.ROLES = { "tank", "healer", "damage" }
function Layout.PickedRole()
  local char = Storage.char
  local r = char and char.role
  if r == "tank" or r == "healer" or r == "damage" then return r end
  return nil
end
function Layout.PlayerRole()
  local assigned = UnitGroupRolesAssigned and UnitGroupRolesAssigned("player")
  if assigned ~= nil and Util.Readable(assigned) and GROUP_ROLE[assigned] then return GROUP_ROLE[assigned], "group" end
  local picked = Layout.PickedRole()
  if picked then return picked, "picked" end
  return nil
end

local KNOWN = {
  combat = function() return InCombatLockdown() or UnitAffectingCombat("player") end,
  group = function() return IsInGroup() end,
  party = function() return IsInGroup() and not IsInRaid() end,
  raid = function() return IsInRaid() end,
  instance = function() local inInstance = IsInInstance() return inInstance end,
  ["instance:dungeon"] = function() return instanceType() == "party" end,
  ["instance:raid"] = function() return instanceType() == "raid" end,
  ["instance:battleground"] = function() return instanceType() == "pvp" end,
  ["role:tank"] = function() return Layout.PlayerRole() == "tank" end,
  ["role:healer"] = function() return Layout.PlayerRole() == "healer" end,
  ["role:damage"] = function() return Layout.PlayerRole() == "damage" end,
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
  { key = "party", label = "In a party" },
  { key = "instance:dungeon", label = "In a dungeon" },
  { key = "instance:raid", label = "In a raid instance" },
  { key = "instance:battleground", label = "In a battleground" },
  { key = "role:tank", label = "Tank role" },
  { key = "role:healer", label = "Healer role" },
  { key = "role:damage", label = "Damage role" },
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

-- Whether a visibility rule may take an action ("hide", "fade" or "show") while a condition holds (one of the rule
-- language's, such as "combat" or "nocombat"; nil: nothing known about the moment). The clauses are read in order:
-- one that can apply then with that action answers yes; one sure to apply then (no conditions, or only that one)
-- ends the reading; past the last clause the element shows. Pure: a rule string, or ParseVisibility's clauses. An
-- unreadable rule may do nothing. ctx:RulesMayHide(rule, cond) is MayApply(rule, "hide", cond): the status bar puts
-- its click areas away before combat when its rule may hide it there.
function Layout.MayApply(rule, action, cond)
  local rules = type(rule) == "table" and rule or Layout.ParseVisibility(rule)
  if type(rules) ~= "table" then return false end
  action = type(action) == "string" and action:lower() or action
  cond = type(cond) == "string" and cond:lower() or nil
  local negated = cond and (cond:sub(1, 2) == "no" and cond:sub(3) or ("no" .. cond))
  for _, r in ipairs(rules) do
    local possible, sure = true, true
    for _, c in ipairs(r.conds or {}) do
      if c == negated then possible = false end
      if c ~= cond then sure = false end
    end
    if possible and r.action == action then return true end
    if possible and sure then return false end
  end
  return action == "show"
end

-- One condition of the rule language, for a plugin's own rules (ctx:Condition): "combat", "nogroup",
-- "instance:dungeon", "role:healer". Unknown names, and "mouseover" (a panel's), are false.
function Layout.Condition(c)
  if type(c) ~= "string" then return false end
  local negate = false
  if c:sub(1, 2) == "no" and KNOWN[c:sub(3)] then negate, c = true, c:sub(3) end
  local fn = KNOWN[c]
  if not fn then return false end
  local v = fn() and true or false
  if negate then return not v end
  return v
end

-- Picks this character's role (nil: none) and tells the panels and plugins (KS_ROLE_CHANGED).
function Layout:SetPickedRole(role)
  if role ~= "tank" and role ~= "healer" and role ~= "damage" then role = nil end
  if Storage.char then Storage.char.role = role end
  self:EvaluateAll()
  Bus:Send("KS_ROLE_CHANGED", role)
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
  -- In the mover, and while the panel's plugin shows its panels for an editor of its own (ctx:ShowPanels).
  if self.moving or (p.ctx and p.ctx.panelsShown) then
    p.frame:Show()
    p.frame:SetAlpha(1)
    p.alphaTarget = nil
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
  -- Secure panels (unit frames), and panels a secure one hangs from, can't be shown or hidden in combat: there
  -- "hide" fades them out instead, and the next evaluation after combat (PLAYER_REGEN_ENABLED) hides them for real.
  local locked = InCombatLockdown() and self:IsSecure(p)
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

-- Panels that secure panels hang from (pure, for the specs). layout: id -> position (saved or default), secure: a set
-- of the secure panels' ids. Returns the set of every panel a secure panel is anchored to, directly or through
-- others: the game treats such a frame as protected too, so it can't be moved, sized, shown or hidden in combat (a
-- pane holding unit frames, or the XP bar with a unit frame docked to it).
function Layout.SecureHolders(layout, secure)
  local out = {}
  for id in pairs(secure) do
    local pos = layout[id]
    local cur, steps = pos and pos.rel, 0
    while cur and cur ~= "UIParent" and cur ~= id and not out[cur] and steps < 16 do
      out[cur] = true
      steps = steps + 1
      local nxt = layout[cur]
      cur = nxt and nxt.rel
    end
  end
  return out
end

-- Whether the host treats a panel as secure now: its own spec, or a secure panel hangs from it. Worked out at most
-- once a frame (a fight evaluates every panel on each event).
function Layout:IsSecure(p)
  if p.secure then return true end
  local now = GetTime()
  if self.secureAt ~= now or not self.secureSet then
    local secure = {}
    for id, o in pairs(self.panels) do
      if o.secure then secure[id] = true end
    end
    self.secureSet = next(secure) and Layout.SecureHolders(self:Effective(), secure) or {}
    self.secureAt = now
  end
  return self.secureSet[p.id] == true
end

-- Forgets the worked-out set (a dock or attach changed in this frame).
function Layout:SecureChanged() self.secureSet = nil end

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
  self:SecureChanged()
  if InCombatLockdown() and self:IsSecure(p) then self:DeferLocked(p, asked) return end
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
    -- Full width along the top or bottom edge, or full height along the left or right one; only the thickness is
    -- the panel's own (the saved size, or what the owner's size() says).
    f:SetScale(pos.scale or 1)
    local sw, sh
    if spec.size then
      local ok, w, h = pcall(spec.size)
      if ok then sw, sh = w, h end
    end
    if p.span == "LEFT" or p.span == "RIGHT" then
      f:SetPoint("TOP" .. p.span, UIParent, "TOP" .. p.span, 0, 0)
      f:SetPoint("BOTTOM" .. p.span, UIParent, "BOTTOM" .. p.span, 0, 0)
      f:SetWidth(sw or pos.w or def.w or 24)
    else
      f:SetPoint(p.span .. "LEFT", UIParent, p.span .. "LEFT", 0, 0)
      f:SetPoint(p.span .. "RIGHT", UIParent, p.span .. "RIGHT", 0, 0)
      f:SetHeight(sh or pos.h or def.h or 24)
    end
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

-- Save frame position relative to UIParent using the nearest of 9 anchor points. exact: keep the place to the pixel
-- (a panel let go of by the one it was attached to), not snapped to the grid.
function Layout:SavePosition(p, exact)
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
  local snap = (exact or IsShiftKeyDown()) and 1 or self.SNAP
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
--       UI/Elements.lua; without onMoverClick, a click in the mover opens the host's style popover),
--       actions = { { label, hint, run(id), enabled(id) }, ... } (buttons at the top of that popover),
--       holds (other panels dropped inside it in the mover are attached to it and move with it: a pane),
--       spanEdges = "all" (a full-width panel may also run down the left or right edge, ctx:SetPanelSpan),
--       moverOutline (the mover marks it with an outline only, so its own look stays in view while it is placed)
-- The fields a panel's spec brings again with every enable (re-registered: a plugin turned off and on, a pane made
-- again): they close over that enable's state, and a field the new spec leaves out is dropped rather than kept from
-- the last one.
local STYLE_FIELDS = { "looks", "quick", "advanced", "advancedArt", "applyLook", "actions", "editor", "edited", "onLook",
  "onSized", "onResize", "onMoverClick" }
Layout.STYLE_FIELDS = STYLE_FIELDS

function Layout:CreatePanel(ctx, id, spec)
  local p = self.panels[id]
  if p then
    p.ctx = ctx
    p.hidden = false
    -- The style fields come with every enable (their functions close over this enable's state).
    if spec then
      for _, k in ipairs(STYLE_FIELDS) do p.spec[k] = spec[k] end
      for _, k in ipairs({ "size", "onSpanEdge", "title" }) do
        if spec[k] ~= nil then p.spec[k] = spec[k] end
      end
    end
    -- In combat a secure panel is shown by the evaluation after combat (PLAYER_REGEN_ENABLED).
    if not InCombatLockdown() or not self:IsSecure(p) then p.frame:Show() end
    self:ApplyPosition(p)
    self:Evaluate(p)
    if ns.Elements then ns.Elements:Apply(id) end
    self:ShowMoverIfMoving(p)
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
  self:ShowMoverIfMoving(p)
  return f
end

-- A panel made or brought back while the mover is on gets its mover at once (a pane drawn in the mover).
function Layout:ShowMoverIfMoving(p)
  if self.moving and not p.hidden and not p.host and p.mover then
    p.frame:Show()
    p.frame:SetAlpha(1)
    p.alphaTarget = nil
    self:UpdateMoverLabel(p)
    p.mover:Show()
  end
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
      if p.mover then p.mover:Hide() end
      if not InCombatLockdown() or not self:IsSecure(p) then p.frame:Hide() end
      self:ClosePopoverOn(p.id)
    end
  end
  self:SetMoverTools(ctx, nil)
  if self.drawing and self.drawing.ctx == ctx then self:CancelDraw() end
end

-- The style popover goes with the panel it edits.
function Layout:ClosePopoverOn(id)
  local pop = ns.StylePopover
  if pop and pop:IsShown() and pop.id == id then pop:Close() end
end

-- Takes one panel off the screen and out of the mover (a unit frame the user turned off, a pane deleted), or brings
-- it back. Secure panels change only out of combat; callers queue through ctx:Secure.
function Layout:SetHidden(id, hidden)
  local p = self.panels[id]
  if not p then return end
  p.hidden = hidden and true or false
  if hidden then
    if p.mover then p.mover:Hide() end
    if not InCombatLockdown() or not self:IsSecure(p) then p.frame:Hide() end
    self:ClosePopoverOn(id)
    return
  end
  p.alphaTarget = nil
  if not InCombatLockdown() or not self:IsSecure(p) then p.frame:Show() end
  self:ApplyPosition(p)
  self:Evaluate(p)
  self:ShowMoverIfMoving(p)
end

-- Returns false when the reset waits for combat to end (a secure panel keeps its place until then).
function Layout:ResetPosition(id)
  local p = self.panels[id]
  if p and InCombatLockdown() and self:IsSecure(p) then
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
  self:SecureChanged()
  if not Storage.profile.layout[id] then self:ApplyPosition(p) end
end

-- Full-width panels -------------------------------------------------------------------------------------------
-- A spanning panel runs along the top or bottom edge of the screen. In the mover it moves between the two
-- edges: dropped in the upper half it goes to the top. Pure, for the specs.
function Layout.SpanEdge(centerY, screenHeight)
  return centerY >= screenHeight / 2 and "TOP" or "BOTTOM"
end

-- A panel that may span any edge (spec.spanEdges = "all", a pane) goes to the edge nearest its centre; a tie goes to
-- the top or bottom. Pure, for the specs.
function Layout.NearestEdge(cx, cy, sw, sh)
  local d = { TOP = sh - cy, BOTTOM = cy, LEFT = cx, RIGHT = sw - cx }
  local best = cy >= sh / 2 and "TOP" or "BOTTOM"
  for _, e in ipairs({ "LEFT", "RIGHT" }) do
    if d[e] < d[best] then best = e end
  end
  return best
end

local SPAN_EDGES = { TOP = true, BOTTOM = true, LEFT = true, RIGHT = true }

-- edge: "TOP", "BOTTOM" ("LEFT", "RIGHT" for a panel with spanEdges = "all"), or nil to go back to the saved position.
function Layout:SetSpan(id, edge)
  local p = self.panels[id]
  if not p then return end
  local sides = p.spec.spanEdges == "all"
  p.span = SPAN_EDGES[edge] and (sides or edge == "TOP" or edge == "BOTTOM") and edge or nil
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
  if InCombatLockdown() and self:IsSecure(p) then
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
  if InCombatLockdown() and self:IsSecure(p) then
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
  local cx, cy = (rect.l + rect.r) / 2, (rect.t + rect.b) / 2
  for id, o in pairs(self.panels) do
    if id ~= p.id and not o.hidden and not o.host and o.frame:IsShown() and not Layout.AnchoredTo(layout, id, p.id) then
      local r = self:Rect(o.frame)
      -- A pane the panel is dropped inside takes it as an attachment, not by its edges.
      if r and not (o.spec.holds and Layout.Inside(cx, cy, r)) then others[id] = r end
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

-- Attaching (pure part) -----------------------------------------------------------------------------------------------
-- A panel that holds others (spec.holds: a pane) takes a panel dropped inside it: the panel's place is saved relative
-- to the holder's top left corner, so it moves with the holder as a group. Rects as for docking.
function Layout.Inside(x, y, r)
  return x >= r.l and x <= r.r and y >= r.b and y <= r.t
end

-- c: rect of the dropped panel; holders: { { id, rect }, ... } front to back (the one drawn on top first); scale: the
-- dropped panel's scale relative to UIParent. Returns the position record for the first holder its centre is inside,
-- or nil. An attached place is TOPLEFT to TOPLEFT, which docking never saves, so it can be told apart.
function Layout.AttachCandidate(c, holders, scale)
  scale = scale or 1
  local cx, cy = (c.l + c.r) / 2, (c.t + c.b) / 2
  for _, h in ipairs(holders or {}) do
    if Layout.Inside(cx, cy, h.rect) then
      return { point = "TOPLEFT", rel = h.id, relPoint = "TOPLEFT",
        x = Util.Round((c.l - h.rect.l) / scale, 1), y = Util.Round((c.t - h.rect.t) / scale, 1) }
    end
  end
  return nil
end

-- Whether a position record is an attachment to a holder (TOPLEFT to TOPLEFT on a panel that holds others).
function Layout.IsAttachment(pos, holds)
  return type(pos) == "table" and type(pos.rel) == "string" and pos.rel ~= "UIParent" and holds(pos.rel) == true
    and pos.point == "TOPLEFT" and (pos.relPoint or "TOPLEFT") == "TOPLEFT"
end

-- The ids whose place hangs directly from `id` (docked or attached), sorted. Pure.
function Layout.ChildrenOf(layout, id)
  local out = {}
  for other, pos in pairs(layout) do
    if other ~= id and type(pos) == "table" and pos.rel == id then out[#out + 1] = other end
  end
  table.sort(out)
  return out
end

-- Attaching (in game) -------------------------------------------------------------------------------------------------
local STRATA_RANK = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }

-- The holders on screen, front to back, leaving out `p` itself and any that hang from it (that would be a loop).
function Layout:Holders(p)
  local layout, list = self:Effective(), {}
  for id, o in pairs(self.panels) do
    if o.spec.holds and (not p or (id ~= p.id and not Layout.AnchoredTo(layout, id, p.id)))
      and not o.hidden and not o.host and o.frame:IsShown() then
      local r = self:Rect(o.frame)
      if r then
        list[#list + 1] = { id = id, rect = r, rank = STRATA_RANK[o.frame:GetFrameStrata()] or 3, level = o.frame:GetFrameLevel() }
      end
    end
  end
  table.sort(list, function(a, b)
    if a.rank ~= b.rank then return a.rank > b.rank end
    if a.level ~= b.level then return a.level > b.level end
    return a.id < b.id
  end)
  return list
end

-- Where `p` would be attached if dropped now (nil: inside no holder, Shift held, or it spans an edge).
function Layout:FindHolder(p)
  if IsShiftKeyDown() or p.span then return nil end
  local rect, scale = self:Rect(p.frame)
  if not rect then return nil end
  return Layout.AttachCandidate(rect, self:Holders(p), scale)
end

-- The topmost holder a screen rect's centre is inside (a pane drawn inside another), or nil.
function Layout:HolderAt(rect)
  local cand = rect and Layout.AttachCandidate(rect, self:Holders(nil), 1)
  return cand and cand.rel or nil
end

local function savedOrDefault(p)
  return Storage.profile.layout[p.id] or p.spec.default
end

-- The holder `id` is attached to, or nil.
function Layout:HolderOf(id)
  local p = self.panels[id]
  local pos = p and savedOrDefault(p)
  local function holds(rel) return self.panels[rel] ~= nil and self.panels[rel].spec.holds == true end
  return Layout.IsAttachment(pos, holds) and pos.rel or nil
end

local function savePlace(p, pos)
  local old = Storage.profile.layout[p.id] or {}
  Storage.profile.layout[p.id] = {
    point = pos.point, rel = pos.rel, relPoint = pos.relPoint, x = pos.x, y = pos.y,
    w = p.spec.resizable and p.frame:GetWidth() or old.w, h = p.spec.resizable and p.frame:GetHeight() or old.h,
    scale = old.scale,
  }
end

-- Attaches a panel to a holder where it is now (it keeps its place on the screen). Returns true when attached.
function Layout:Attach(id, toId)
  local p, h = self.panels[id], self.panels[toId]
  if not p or not h or not h.spec.holds or id == toId or p.span or p.host then return false end
  if Layout.Loops(self:Effective(), id, toId) then return false end
  local rect, scale = self:Rect(p.frame)
  local hr = self:Rect(h.frame)
  if not rect or not hr then return false end
  savePlace(p, { point = "TOPLEFT", rel = toId, relPoint = "TOPLEFT",
    x = Util.Round((rect.l - hr.l) / scale, 1), y = Util.Round((rect.t - hr.t) / scale, 1) })
  self:ApplyPosition(p)
  self:UpdateMoverLabel(p)
  return true
end

-- Dropped in the mover: attached to the holder under its centre, if any. Returns true when attached.
function Layout:AttachDrop(p)
  local cand = self:FindHolder(p)
  if not cand then return false end
  savePlace(p, cand)
  self:ApplyPosition(p)
  self:UpdateMoverLabel(p)
  return true
end

-- The panels that hang directly from `id` (docked to it or attached to it), from their saved or default places.
function Layout:Children(id)
  return Layout.ChildrenOf(self:Effective(), id)
end

-- Lets go of every panel hanging from `id`: each keeps its place on the screen, saved relative to the screen. Secure
-- ones in combat move nowhere and keep their new anchor for after combat (ApplyPosition waits). Returns the ids.
function Layout:Detach(id)
  local ids = self:Children(id)
  for _, child in ipairs(ids) do
    local c = self.panels[child]
    if c then
      self:SavePosition(c, true)
      self:UpdateMoverLabel(c)
    end
  end
  return ids
end

-- Forgetting a panel a plugin removes at runtime (a deleted pane): its saved place and its element style go, and the
-- panels hanging from it are let go where they are. Returns a record for Remember (Undo), or nil and a reason when it
-- can't now (it holds a secure panel in combat).
function Layout:Forget(id)
  local p = self.panels[id]
  if p and InCombatLockdown() and self:IsSecure(p) then return nil, "it holds unit frames, and they can't move in combat" end
  local elements = Storage.profile.elements
  local record = {
    id = id, pos = Util.DeepCopy(Storage.profile.layout[id]),
    element = elements and Util.DeepCopy(elements[id]), children = {},
  }
  for _, child in ipairs(self:Children(id)) do
    record.children[child] = Storage.profile.layout[child] and Util.DeepCopy(Storage.profile.layout[child]) or false
    local c = self.panels[child]
    if c then
      self:SavePosition(c, true)
      self:UpdateMoverLabel(c)
    end
  end
  Storage.profile.layout[id] = nil
  if elements then elements[id] = nil end
  self:SecureChanged()
  -- The style popover's pages and sections for it go too.
  if ns.StylePopover and ns.StylePopover.Drop then ns.StylePopover:Drop(id) end
  return record
end

-- Puts back what Forget took (after the panel was made again): its place, its style, and the panels that hung from it.
function Layout:Remember(record)
  if type(record) ~= "table" or not record.id then return end
  local id = record.id
  Storage.profile.layout[id] = Util.DeepCopy(record.pos)
  if Storage.profile.elements then Storage.profile.elements[id] = Util.DeepCopy(record.element) end
  local p = self.panels[id]
  if p then self:ApplyPosition(p) end
  for child, pos in pairs(record.children or {}) do
    Storage.profile.layout[child] = pos and Util.DeepCopy(pos) or nil
    local c = self.panels[child]
    if c then
      self:ApplyPosition(c)
      self:UpdateMoverLabel(c)
    end
  end
  if p and ns.Elements then ns.Elements:Apply(id) end
  if p then self:UpdateMoverLabel(p) end
end

-- A panel's frame level, with its mover kept above it (panes keep their stacking order this way).
function Layout:SetLevel(id, level)
  local p = self.panels[id]
  if not p or type(level) ~= "number" then return end
  p.frame:SetFrameLevel(level)
  if p.mover then p.mover:SetFrameLevel(level + 20) end
end

function Layout:UpdateMoverLabel(p)
  if not p.mover then return end
  local pos = Storage.profile.layout[p.id]
  local rel = pos and pos.rel ~= "UIParent" and pos.rel
  local parent = rel and self.panels[rel]
  local holder = self:HolderOf(p.id)
  local where
  if p.span then
    local side = p.span == "LEFT" or p.span == "RIGHT"
    where = "  ·  " .. (side and "full height, " or "full width, ") .. p.span:lower() .. " edge"
  elseif holder then
    local h = self.panels[holder]
    where = "  ·  attached to " .. ((h and h.spec.title) or holder)
  else
    where = parent and ("  ·  docked to " .. (parent.spec.title or rel)) or ""
  end
  p.mover.idText:SetText((where:gsub("^  ·  ", "")))
  p.mover:SetFrameLevel(p.frame:GetFrameLevel() + 20)
  -- A panel along an edge takes its thickness from its owner's settings: no grip there.
  if p.mover.grip then p.mover.grip:SetShown(not p.span) end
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

function Layout:ShowAttachHint(id)
  local hint = self.attachHint
  if not hint then return end
  local o = id and self.panels[id]
  if not o then hint:Hide() return end
  hint:ClearAllPoints()
  hint:SetPoint("TOPLEFT", o.frame, "TOPLEFT", -2, 2)
  hint:SetPoint("BOTTOMRIGHT", o.frame, "BOTTOMRIGHT", 2, -2)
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
  W.Backdrop(m, p.spec.moverOutline and "transparent" or "accentMuted", "accent", nil, "flat")
  local name = W.Text(m, "body", "text")
  name:SetPoint("CENTER", 0, 5)
  name:SetText(p.spec.title or p.id)
  -- Where it is held (docked to, attached to, along an edge); the panel's id only in the tooltip, with Shift.
  local idText = W.Text(m, "small", "text2")
  idText:SetPoint("TOP", name, "BOTTOM", 0, -2)
  idText:SetText("")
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
    Layout:ShowAttachHint(nil)
    if p.span then
      -- Full width: snap to the nearer edge and tell the owner (it keeps the edge as a setting). A panel that may
      -- span any edge goes to the nearest of the four.
      local cx, cy = f:GetCenter()
      local scale = f:GetEffectiveScale() / UIParent:GetEffectiveScale()
      local edge
      if p.spec.spanEdges == "all" then
        edge = Layout.NearestEdge((cx or 0) * scale, (cy or 0) * scale, UIParent:GetWidth(), UIParent:GetHeight())
      else
        edge = Layout.SpanEdge((cy or 0) * scale, UIParent:GetHeight())
      end
      p.span = edge
      if p.spec.onSpanEdge then ns.Guard:Try(p.ctx, "onSpanEdge", p.spec.onSpanEdge, edge) end
      Layout:ApplyPosition(p)
      Layout:UpdateMoverLabel(p)
    elseif not Layout:Dock(p) and not Layout:AttachDrop(p) then
      Layout:SnapToCenter(p)
      Layout:SavePosition(p) -- also undocks and detaches: the position is saved relative to the screen again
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
    local tip = ns.Tooltip:New(m, { anchor = "right" })
    tip:Title(p.spec.title or p.id)
    tip:Line("Drop it next to another panel's edge to dock it there, or inside a pane to attach it; arrow keys nudge it 1 px (Shift: 10)", "label", true)
    tip:Line("Shift+drop: no snapping, docking or attaching", "hint", true)
    if IsShiftKeyDown() then tip:Line("Panel id: " .. p.id, "hint") end
    if p.spec.onMoverClick then tip:Hint("LeftButton", nil, "Its settings")
    elseif ns.Elements.HasStyle(p.spec) then tip:Hint("LeftButton", nil, "Its look and settings") end
    tip:Hint("RightButton", nil, "Reset its position")
    tip:Show()
  end)
  m:HookScript("OnLeave", function() ns.Tooltip.Hide(m) end)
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

-- Drawing a rectangle (pure part) -------------------------------------------------------------------------------------
-- The two corners of a drag (UIParent units, y up) as a rect { l, r, t, b }: edges snapped to a grid step (1: none)
-- and kept on a screen sw x sh; nil when it is smaller than min (default 16) either way, so a click draws nothing.
function Layout.DrawnRect(x1, y1, x2, y2, sw, sh, snap, min)
  snap, min = snap or 1, min or 16
  local function clamp(v, hi) return math.max(0, math.min(hi, v)) end
  local function grid(v) return math.floor(v / snap + 0.5) * snap end
  local l, r = clamp(grid(math.min(x1, x2)), sw), clamp(grid(math.max(x1, x2)), sw)
  local b, t = clamp(grid(math.min(y1, y2)), sh), clamp(grid(math.max(y1, y2)), sh)
  if r - l < min or t - b < min then return nil end
  return { l = l, r = r, t = t, b = b }
end

-- Drawing a rectangle (in game) ---------------------------------------------------------------------------------------
-- In the mover a plugin can ask the player to drag out a rectangle on the screen (ctx:DrawRect: the panes plugin's
-- "Draw a pane"). The screen takes the mouse until the drag ends; a right click or Escape stops it.
local function cursor()
  local x, y = GetCursorPosition()
  local s = UIParent:GetEffectiveScale()
  return x / s, y / s
end

function Layout:BuildDraw()
  local d = CreateFrame("Frame", nil, UIParent)
  d:SetAllPoints(UIParent)
  d:SetFrameStrata("FULLSCREEN")
  d:EnableMouse(true)
  d:Hide()
  local box = CreateFrame("Frame", nil, d, "BackdropTemplate")
  W.Backdrop(box, "accentMuted", "accent", nil, "flat")
  box:Hide()
  local tip = W.Text(d, "body", "text")
  tip:SetPoint("TOP", UIParent, "TOP", 0, -140)
  tip:SetText("Drag out a rectangle  ·  Shift: no grid  ·  right-click or Esc stops")
  local function rectNow()
    if not d.startX then return nil end
    local x, y = cursor()
    return Layout.DrawnRect(d.startX, d.startY, x, y, UIParent:GetWidth(), UIParent:GetHeight(),
      IsShiftKeyDown() and 1 or Layout.SNAP)
  end
  d:SetScript("OnMouseDown", function(_, button)
    if button ~= "LeftButton" then Layout:CancelDraw() return end
    d.startX, d.startY = cursor()
  end)
  d:SetScript("OnUpdate", function()
    local r = rectNow()
    if not r then box:Hide() return end
    box:ClearAllPoints()
    box:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", r.l, r.b)
    box:SetSize(r.r - r.l, r.t - r.b)
    box:Show()
  end)
  d:SetScript("OnMouseUp", function(_, button)
    if button ~= "LeftButton" or not d.startX then return end
    local r = rectNow()
    local job = Layout.drawing
    Layout:CancelDraw()
    if r and job then ns.Guard:Try(job.ctx, "draw", job.onDone, r) end
  end)
  self.drawFrame, self.drawBox = d, box
  return d
end

-- Returns false when it can't start (the mover is off, or combat).
function Layout:DrawRect(ctx, onDone)
  if not self.moving or InCombatLockdown() or type(onDone) ~= "function" then return false end
  self:CancelDraw()
  local d = self.drawFrame or self:BuildDraw()
  d.startX, d.startY = nil, nil
  self.drawBox:Hide()
  self.drawing = { ctx = ctx, onDone = onDone }
  d:Show()
  return true
end

function Layout:CancelDraw()
  self.drawing = nil
  if self.drawFrame then
    self.drawFrame.startX, self.drawFrame.startY = nil, nil
    self.drawFrame:Hide()
  end
end

-- Mover tools -------------------------------------------------------------------------------------------------------
-- Buttons a plugin adds to the mover's hint bar, in a row of their own under the hints: the panes plugin's "Draw a
-- pane" and edge panes. group = { label = "Panes", tools = { { label, hint, run = fn }, ... } }; nil takes the
-- plugin's away (teardown does too). One group per plugin, in the order they were added.
local TOOL_ROW = 30
-- The hint bar: its first row's height, the room left of the hints and right of the buttons, and its least width.
local HINT_ROW, HINT_PAD, HINT_MIN_W = 36, 12, 360

function Layout:SetMoverTools(ctx, group)
  self.tools = self.tools or {}
  self.toolOrder = self.toolOrder or {}
  local key = ctx or "core"
  if self.tools[key] == nil and group == nil then return end
  if group and self.tools[key] == nil then self.toolOrder[#self.toolOrder + 1] = key end
  if not group then
    for i, k in ipairs(self.toolOrder) do
      if k == key then table.remove(self.toolOrder, i) break end
    end
  end
  self.tools[key] = group
  self:LayoutTools()
end

function Layout:LayoutTools()
  local bar = self.hintBar
  if not bar then return end
  bar.toolButtons = bar.toolButtons or {}
  bar.toolLabels = bar.toolLabels or {}
  for _, b in ipairs(bar.toolButtons) do b:Hide() end
  for _, l in ipairs(bar.toolLabels) do l:Hide() end
  local nb, nl, x = 0, 0, 12
  for _, key in ipairs(self.toolOrder or {}) do
    local group = self.tools[key]
    if group then
      nl = nl + 1
      local label = bar.toolLabels[nl] or W.Text(bar.toolRow, "body", "text2")
      bar.toolLabels[nl] = label
      label:ClearAllPoints()
      label:SetPoint("LEFT", bar.toolRow, "LEFT", x, 0)
      label:SetText((group.label or "Tools") .. ":")
      label:Show()
      x = x + label:GetStringWidth() + 8
      for _, t in ipairs(group.tools or {}) do
        nb = nb + 1
        local b = bar.toolButtons[nb]
        if not b then
          b = W.Button(bar.toolRow, "", "ghost", function(btn)
            if btn.run then ns.Guard:Try(btn.owner ~= "core" and btn.owner or nil, "mover tool", btn.run) end
          end)
          bar.toolButtons[nb] = b
        end
        b.run, b.owner = t.run, key
        b:SetLabel(t.label or "?")
        W.Tip(b, t.label, t.hint)
        b:ClearAllPoints()
        b:SetPoint("LEFT", bar.toolRow, "LEFT", x, 0)
        b:Show()
        x = x + b:GetWidth() + 6
      end
      x = x + 14
    end
  end
  bar.toolRow:SetShown(nb > 0)
  -- As wide as its widest row (the hints with Done and Cancel, or the tools), as tall as its rows.
  local first = bar.hint:GetStringWidth() + HINT_PAD + bar.done:GetWidth() + bar.cancel:GetWidth() + 6 + 8 + HINT_PAD
  bar:SetWidth(math.ceil(math.max(first, nb > 0 and (x + HINT_PAD) or 0, HINT_MIN_W)))
  bar:SetHeight(HINT_ROW + (nb > 0 and TOOL_ROW or 0))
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
    local dock = Layout:FindDock(p)
    Layout:ShowDockHint(dock)
    local attach = not dock and Layout:FindHolder(p)
    Layout:ShowAttachHint(attach and attach.rel or nil)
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
  -- Attach hint: an accent outline round the pane the dragged panel would be attached to.
  local attachHint = CreateFrame("Frame", nil, hintHolder, "BackdropTemplate")
  attachHint:Hide()
  W.Backdrop(attachHint, "transparent", "accent", nil, "flat")
  self.attachHint = attachHint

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

  -- Hint bar: the hints and Done / Cancel on the first row, plugins' mover tools on a second one (SetMoverTools).
  local bar = W.Panel(UIParent, { title = false, width = 720, height = HINT_ROW, strata = "FULLSCREEN_DIALOG" })
  bar:SetPoint("TOP", 0, -40)
  bar:Hide()
  bar.body:Hide()
  local row = CreateFrame("Frame", nil, bar)
  row:SetPoint("TOPLEFT")
  row:SetPoint("TOPRIGHT")
  row:SetHeight(HINT_ROW)
  local hint = W.Text(row, "body", "text2")
  hint:SetPoint("LEFT", HINT_PAD, 0)
  hint:SetText("Mover: drag panels  ·  drop on an edge to dock  ·  arrows nudge (Shift 10)  ·  Shift+drop = free  ·  Esc cancels")
  local done = W.Button(row, "Done", "primary", function() Layout:SetMoverMode(false, false) end)
  done:SetPoint("RIGHT", -8, 0)
  local cancel = W.Button(row, "Cancel", "ghost", function() Layout:SetMoverMode(false, true) end)
  cancel:SetPoint("RIGHT", done, "LEFT", -6, 0)
  bar.hint, bar.done, bar.cancel = hint, done, cancel
  local tools = CreateFrame("Frame", nil, bar)
  tools:SetPoint("TOPLEFT", row, "BOTTOMLEFT", 0, 4)
  tools:SetPoint("TOPRIGHT", row, "BOTTOMRIGHT", 0, 4)
  tools:SetHeight(TOOL_ROW)
  tools:Hide()
  bar.toolRow = tools
  self.hintBar = bar
  -- Sized again when a new font or font scale changes how wide its texts are.
  Theme:Style(bar, function() Layout:LayoutTools() end)

  -- Keyboard: arrows nudge the hovered panel, Esc cancels; everything else passes through.
  local keys = CreateFrame("Frame", nil, UIParent)
  keys:Hide()
  keys:EnableKeyboard(true)
  keys:SetScript("OnKeyDown", function(self, key)
    local handled = false
    if key == "ESCAPE" then
      -- A rectangle being drawn stops first, then the style popover closes; the next Escape cancels the mover.
      local pop = ns.StylePopover
      if Layout.drawing then Layout:CancelDraw()
      elseif pop and pop:IsShown() then pop:Close() else Layout:SetMoverMode(false, true) end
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
    self:CancelDraw()
    self:ShowAttachHint(nil)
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
  -- The group's roles (the "role:" conditions), where the client has the event.
  if C_EventUtils and C_EventUtils.IsEventValid and C_EventUtils.IsEventValid("PLAYER_ROLES_ASSIGNED") then
    events[#events + 1] = "PLAYER_ROLES_ASSIGNED"
  end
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

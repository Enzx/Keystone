-- Keystone: smart feedback. Everything goes through here, so it can be prioritized, coalesced,
-- held during combat, decayed on repeats and rate-limited.
local _, ns = ...
local Util, Theme, Media, Anim, W = ns.Util, ns.Theme, ns.Media, ns.Anim, ns.Widgets
local Feedback = {
  ready = false,
  toasts = {},        -- visible toasts, newest first
  pool = {},
  held = {},          -- texts of plain toasts held during combat
  heldActions = {},   -- toasts with an action held during combat, shown as themselves after it
  attention = {},     -- key -> { count, last }
  flashes = {},       -- timestamps for the 3-per-second limit
  coalesce = {},      -- key -> { total, timer }
  deltaPool = {},
}
ns.Feedback = Feedback

local PRI = { low = 0, normal = 1, high = 2, critical = 3 }
Feedback.PRI = PRI
local MAX_VISIBLE, TOAST_W = 3, 300

local function intensity() return Theme:Intensity() end
local function inCombat() return InCombatLockdown() or UnitAffectingCombat("player") end

function Feedback:CanFlash()
  if intensity() == "off" then return false end
  local now = GetTime()
  local kept = {}
  for _, t in ipairs(self.flashes) do if now - t < 1 then kept[#kept + 1] = t end end
  self.flashes = kept
  if #kept >= 3 then return false end
  kept[#kept + 1] = now
  return true
end

function Feedback:Sound(kind, priority)
  local ui = Theme:UI()
  if not ui.sound or inCombat() then return end
  local lvl = intensity()
  if lvl == "off" or lvl == "subtle" then return end
  if lvl == "normal" and (PRI[priority] or 1) < PRI.high and kind ~= "confirm" then return end
  Media:Play(kind)
end

-- Glow overlay ------------------------------------------------------------------------------------
local function glowFor(frame)
  if frame._ksGlow then return frame._ksGlow end
  local g = CreateFrame("Frame", nil, frame, "BackdropTemplate")
  g:SetPoint("TOPLEFT", -2, 2)
  g:SetPoint("BOTTOMRIGHT", 2, -2)
  g:SetFrameLevel(frame:GetFrameLevel() + 5)
  g:SetBackdrop({ edgeFile = Media.WHITE, edgeSize = 2 })
  g:SetAlpha(0)
  local function makeAnim(from, duration)
    local ag = g:CreateAnimationGroup()
    local a = ag:CreateAnimation("Alpha")
    a:SetFromAlpha(from)
    a:SetToAlpha(0)
    a:SetDuration(duration)
    a:SetSmoothing("OUT")
    return ag
  end
  g.strong, g.weak = makeAnim(1, 0.9), makeAnim(0.5, 0.7)
  frame._ksGlow = g
  return g
end

local function glow(frame, token, which)
  if not frame or not Feedback:CanFlash() then return end
  local g = glowFor(frame)
  g:SetBackdropBorderColor(Theme:C(token))
  if Theme:ReducedMotion() or intensity() == "subtle" then
    g:SetAlpha(0.8)
    C_Timer.After(0.6, function() if not g.static then g:SetAlpha(0) end end)
    return
  end
  g.strong:Stop()
  g.weak:Stop()
  g[which or "strong"]:Play()
end

function Feedback:Success(frame) glow(frame, "success", "weak") self:Sound("confirm", "normal") end

function Feedback:Error(frame)
  if not frame then return end
  self:Sound("alert", "high")
  if Theme:ReducedMotion() or intensity() == "subtle" or not self:CanFlash() then
    glow(frame, "danger", "weak")
    return
  end
  if not frame._ksShake then
    local ag = frame:CreateAnimationGroup()
    local offsets = { -4, 8, -7, 5, -2 }
    for i, x in ipairs(offsets) do
      local t = ag:CreateAnimation("Translation")
      t:SetOffset(x, 0)
      t:SetDuration(0.05)
      t:SetOrder(i)
    end
    frame._ksShake = ag
  end
  frame._ksShake:Stop()
  frame._ksShake:Play()
end

-- Attention decays on repeats within 30 s: strong pulse -> weak pulse -> static accent edge.
function Feedback:Attention(frame, key)
  if not frame then return 0 end
  key = key or frame
  local now = GetTime()
  local r = self.attention[key]
  if not r or now - r.last > 30 then r = { count = 0 } self.attention[key] = r end
  r.count = r.count + 1
  r.last = now
  if r.count == 1 then glow(frame, "accent", "strong")
  elseif r.count == 2 then glow(frame, "accent", "weak")
  else
    local g = glowFor(frame)
    g:SetBackdropBorderColor(Theme:C("accent"))
    g.static = true
    g:SetAlpha(0.8)
    C_Timer.After(4, function() g.static = false g:SetAlpha(0) end)
  end
  if ns.Layout then ns.Layout:WakeFrame(frame) end
  return r.count
end

-- Delta badges ("+350 XP") ------------------------------------------------------------------------
local function deltaFrame()
  local f = table.remove(Feedback.deltaPool)
  if f then return f end
  f = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
  f:SetFrameStrata("TOOLTIP")
  f.text = W.Text(f, "number", "success")
  f.text:SetPoint("CENTER")
  local ag = f:CreateAnimationGroup()
  local move = ag:CreateAnimation("Translation")
  move:SetOffset(0, 10)
  move:SetDuration(1.6)
  move:SetSmoothing("OUT")
  local fadeIn = ag:CreateAnimation("Alpha")
  fadeIn:SetFromAlpha(0)
  fadeIn:SetToAlpha(1)
  fadeIn:SetDuration(0.2)
  local fadeOut = ag:CreateAnimation("Alpha")
  fadeOut:SetFromAlpha(1)
  fadeOut:SetToAlpha(0)
  fadeOut:SetStartDelay(1.1)
  fadeOut:SetDuration(0.5)
  ag:SetToFinalAlpha(true)
  ag:SetScript("OnFinished", function()
    f:Hide()
    Feedback.deltaPool[#Feedback.deltaPool + 1] = f
  end)
  f.anim, f.move = ag, move
  return f
end

-- The badge sits above the anchor's right end and drifts up. place, when given, puts it somewhere else on the
-- anchor: place(width, height, scale) -> point, relativePoint, x, y, below, with the badge's size and effective
-- scale (offsets are in the badge's own units). below makes it drift down, away from the anchor. place is the
-- caller's code run from a timer: an error in it, or no point, keeps the usual place.
function Feedback:Delta(anchor, amount, suffix, place)
  if not anchor or intensity() == "off" or amount == 0 then return end
  local f = deltaFrame()
  local up = amount > 0
  local token = up and "success" or "danger"
  f.text:SetText((up and "+" or ns.Format.MINUS) .. ns.Format.Number(math.abs(amount)) .. (suffix or ""))
  W.SetTextColor(f.text, token)
  local r, g, b = Theme:C(token)
  f:SetBackdrop({ bgFile = Media.WHITE, edgeFile = Media.WHITE, edgeSize = 1, insets = { left = 1, right = 1, top = 1, bottom = 1 } })
  f:SetBackdropColor(r * 0.15, g * 0.15, b * 0.15, 0.9)
  f:SetBackdropBorderColor(r, g, b, 0.5)
  f:SetSize(f.text:GetStringWidth() + 12, 18)
  f:SetScale(intensity() == "expressive" and 1.15 or 1)
  f:ClearAllPoints()
  local ok, point, relPoint, x, y, below
  if place then ok, point, relPoint, x, y, below = pcall(place, f:GetWidth(), f:GetHeight(), f:GetEffectiveScale()) end
  if ok and point then
    f:SetPoint(point, anchor, relPoint, x or 0, y or 0)
  else
    below = false
    f:SetPoint("BOTTOMRIGHT", anchor, "TOPRIGHT", 0, 4)
  end
  local rise = (Theme:ReducedMotion() or intensity() == "subtle") and 0 or 10
  f.move:SetOffset(0, below and -rise or rise)
  f:SetAlpha(0)
  f:Show()
  f.anim:Stop()
  f.anim:Play()
end

-- Coalesce numeric changes per key within `window` seconds, then call flush(total).
function Feedback:Coalesce(key, amount, window, flush)
  local c = self.coalesce[key]
  if not c then
    c = { total = 0 }
    self.coalesce[key] = c
    C_Timer.After(window or 0.5, function()
      self.coalesce[key] = nil
      flush(c.total)
    end)
  end
  c.total = c.total + amount
end

-- Number tween on a FontString (mono/tabular font recommended).
function Feedback:CountTo(fs, from, to, format)
  format = format or Util.FormatNumber
  Anim:Tween(fs, from, to, Theme:Motion("slow"), function(v) fs:SetText(format(v)) end)
end

-- Thresholds: color blends success -> warning -> danger; pulse once when crossing downward.
-- spec = { warn = 0.35, crit = 0.15 }
function Feedback:NewThreshold(spec)
  spec = spec or {}
  local warn, crit = spec.warn or 0.35, spec.crit or 0.15
  local t = { zone = 0 }
  local function lerp(a, b, k)
    local ar, ag, ab = Theme:C(a)
    local br, bg, bb = Theme:C(b)
    return ar + (br - ar) * k, ag + (bg - ag) * k, ab + (bb - ab) * k
  end
  function t:Color(v)
    local band = warn + 0.15
    if v >= band then return Theme:C("success") end
    if v >= warn then return lerp("warning", "success", (v - warn) / (band - warn)) end
    if v >= crit then return lerp("danger", "warning", (v - crit) / (warn - crit)) end
    return Theme:C("danger")
  end
  function t:Update(v, frame)
    local zone = v <= crit and 2 or (v <= warn and 1 or 0)
    if zone > self.zone then
      glow(frame, zone == 2 and "danger" or "warning", "strong")
      if zone == 2 then Feedback:Sound("alert", "critical") end
    elseif zone == 0 and self.zone > 0 then
      glow(frame, "success", "weak")
    end
    local changed = zone ~= self.zone
    self.zone = zone
    return changed, zone
  end
  return t
end

-- Toasts -----------------------------------------------------------------------------------------------
local ICONS = {
  success = { tex = Media.ICON_OK }, error = { tex = Media.ICON_NO },
  warning = { glyph = "!", token = "warning" }, info = { glyph = "i", token = "info" },
}

local function newToast()
  local t = W.Panel(Feedback.anchor, { title = false, width = TOAST_W, height = 40, strata = "DIALOG", kind = "toast" })
  W.Backdrop(t, "surface2", "borderSubtle", nil, "toast")
  t.body:Hide()
  t.iconBg = W.Circle(t, 18, "info", "ARTWORK")
  t.iconBg:SetPoint("LEFT", 10, 0)
  t.icon = t:CreateTexture(nil, "OVERLAY")
  Theme:Style(t.icon, function(o) o:SetSize(Theme:M("icon"), Theme:M("icon")) end)
  t.icon:SetPoint("CENTER", t.iconBg)
  t.glyph = W.Text(t, "title", "textInverse")
  t.glyph:SetPoint("CENTER", t.iconBg, "CENTER", 0, 0)
  t.text = W.Text(t, "body", "text")
  t.text:SetJustifyH("LEFT")
  t.sub = W.Text(t, "small", "text2")
  t.sub:SetJustifyH("LEFT")
  t.action = W.Button(t, "", "ghost")
  t.action:SetPoint("RIGHT", -6, 0)
  t.progress = W.Fill(t, "accent", "OVERLAY", 0.7)
  t.progress:SetHeight(2)
  t.progress:SetPoint("BOTTOMLEFT", 1, 1)
  local ag = t:CreateAnimationGroup()
  local a = ag:CreateAnimation("Alpha")
  a:SetFromAlpha(0)
  a:SetToAlpha(1)
  a:SetDuration(0.25)
  local m = ag:CreateAnimation("Translation")
  m:SetOffset(0, 8)
  m:SetDuration(0.25)
  m:SetSmoothing("OUT")
  t.inAnim, t.inMove = ag, m
  t:EnableMouse(true)
  t:SetScript("OnMouseUp", function(self, button) if button == "RightButton" then Feedback:Dismiss(self) end end)
  -- The countdown holds while the mouse is over the toast. Moving onto its button counts as leaving the toast,
  -- so both say when the mouse has really gone.
  t:SetScript("OnEnter", function(self) Feedback:HoldCountdown(self) end)
  t:SetScript("OnLeave", function(self) Feedback:ResumeCountdown(self) end)
  t.action:HookScript("OnLeave", function() Feedback:ResumeCountdown(t) end)
  return t
end

-- A toast goes when `left` seconds have run out; the progress line runs down from where it is.
function Feedback:StartCountdown(t, left)
  t.leftSecs, t.since, t.paused = left, GetTime(), nil
  if t.timer then t.timer:Cancel() end
  t.timer = C_Timer.NewTimer(left, function() t.timer = nil Feedback:Dismiss(t) end)
  if t.progress:IsShown() then
    Anim:Tween(t.progress, t.progress:GetWidth(), 0, left, function(w) t.progress:SetWidth(math.max(0.01, w)) end)
  end
end

function Feedback:HoldCountdown(t)
  if not t.timer then return end
  t.timer:Cancel()
  t.timer = nil
  t.leftSecs = t.leftSecs - (GetTime() - t.since)
  t.paused = true
  Anim:Stop(t.progress)
end

-- At least a second after the mouse leaves, so a toast read to the last moment doesn't vanish under the cursor.
-- A toast pushed out of sight runs on, as the hidden ones always have.
function Feedback:ResumeCountdown(t)
  if not t.paused or (t:IsShown() and t:IsMouseOver()) then return end
  self:StartCountdown(t, math.max(1, t.leftSecs))
end

function Feedback:Layout()
  local y = 0
  for i, t in ipairs(self.toasts) do
    t:ClearAllPoints()
    if i <= MAX_VISIBLE then
      t:SetPoint("BOTTOMRIGHT", self.anchor, "BOTTOMRIGHT", 0, y)
      y = y + t:GetHeight() + 8
      t:Show()
    else
      t:Hide()
      self:ResumeCountdown(t)
    end
  end
  local extra = #self.toasts - MAX_VISIBLE
  if extra > 0 then
    self.more.label:SetText("+" .. extra .. " more")
    self.more:SetWidth(self.more.label:GetStringWidth() + 16)
    self.more:ClearAllPoints()
    self.more:SetPoint("BOTTOMRIGHT", self.anchor, "BOTTOMRIGHT", 0, y)
    self.more:Show()
  else
    self.more:Hide()
  end
end

function Feedback:Dismiss(t)
  local idx = Util.IndexOf(self.toasts, t)
  if not idx then return end
  table.remove(self.toasts, idx)
  if t.timer then t.timer:Cancel() t.timer = nil end
  t.paused = nil
  Anim:Stop(t.progress)
  t:Hide()
  self.pool[#self.pool + 1] = t
  self:Layout()
end

-- opts: text, sub, kind (success|error|warning|info), priority (low|normal|high|critical),
--       action = { label, fn }, ttl (seconds; 10 with an action, else 3, 6 when critical)
-- In combat, toasts below high priority wait for it to end: plain ones as a count with their first lines, ones
-- with an action (Undo) each as itself, button and all, with its full time from then.
function Feedback:Toast(opts)
  if not self.ready then return end
  local priority = opts.priority or "normal"
  if inCombat() and (PRI[priority] or 1) < PRI.high then
    if opts.action then
      self.heldActions[#self.heldActions + 1] = opts
    else
      self.held[#self.held + 1] = opts.text
    end
    return
  end
  local kind = opts.kind or "info"
  local t = table.remove(self.pool) or newToast()
  local icon = ICONS[kind] or ICONS.info
  if icon.tex then
    t.icon:SetTexture(icon.tex)
    t.icon:Show()
    t.glyph:Hide()
    W.SetFill(t.iconBg, "transparent")
  else
    t.icon:Hide()
    t.glyph:SetText(icon.glyph)
    t.glyph:Show()
    W.SetFill(t.iconBg, icon.token)
  end
  t.text:SetText(opts.text or "")
  t.sub:SetText(opts.sub or "")
  t.text:ClearAllPoints()
  t.sub:ClearAllPoints()
  local rightInset = 12
  if opts.action then
    t.action:SetLabel(opts.action.label)
    t.action:SetScript("OnClick", function()
      Feedback:Dismiss(t)
      opts.action.fn()
    end)
    t.action:Show()
    rightInset = t.action:GetWidth() + 14
  else
    t.action:Hide()
  end
  local hasSub = opts.sub and opts.sub ~= ""
  t:SetHeight(hasSub and 46 or 34)
  t.text:SetPoint("TOPLEFT", t.iconBg, "TOPRIGHT", 10, hasSub and 3 or -2)
  t.text:SetPoint("RIGHT", t, "RIGHT", -rightInset, 0)
  if hasSub then
    t.sub:SetPoint("TOPLEFT", t.text, "BOTTOMLEFT", 0, -3)
    t.sub:SetPoint("RIGHT", t, "RIGHT", -rightInset, 0)
    t.sub:Show()
  else
    t.sub:Hide()
  end
  local ttl = opts.ttl or (opts.action and 10 or (priority == "critical" and 6 or 3))
  table.insert(self.toasts, 1, t)
  self:Layout()
  if not Theme:ReducedMotion() and intensity() ~= "off" then
    t.inMove:SetOffset(0, intensity() == "subtle" and 0 or 8)
    t.inAnim:Stop()
    t.inAnim:Play()
    t.progress:Show()
    t.progress:SetWidth(TOAST_W - 2)
  else
    t.progress:Hide()
  end
  self:StartCountdown(t, ttl)
  self:Sound(kind == "error" and "alert" or (kind == "success" and "confirm" or "click"), priority)
  return t
end

function Feedback:CombatEnded()
  if #self.held > 0 then
    local n = #self.held
    local first = table.concat({ self.held[1], self.held[2] }, " · ")
    self.held = {}
    self:Toast({ text = ("%d update%s while in combat"):format(n, n > 1 and "s" or ""), sub = first .. (n > 2 and " ..." or ""), kind = "info", ttl = 5 })
  end
  -- In the order they came, so the latest ends on top. One that is held again (still in combat) waits for the next end.
  local actions = self.heldActions
  self.heldActions = {}
  for _, opts in ipairs(actions) do self:Toast(opts) end
end

-- Dispatcher for ctx:Feedback(kind, opts) ----------------------------------------------------------------
function Feedback:Fire(kind, opts, ctx)
  if kind == "toast" then return self:Toast(opts)
  elseif kind == "success" then
    self:Success(opts.target)
    if opts.text then self:Toast({ text = opts.text, sub = opts.sub, kind = "success", priority = opts.priority or "low" }) end
  elseif kind == "error" then
    self:Error(opts.target)
    if opts.text then self:Toast({ text = opts.text, sub = opts.sub, kind = "error", priority = opts.priority or "high" }) end
  elseif kind == "attention" then
    return self:Attention(opts.target, opts.key)
  elseif kind == "changed" then
    local key = (ctx and ctx.id or "core") .. ":" .. tostring(opts.key or opts.target)
    self:Coalesce(key, opts.delta or 0, opts.window or 0.5, function(total)
      if opts.badge ~= false then self:Delta(opts.target, total, opts.suffix, opts.place) end
      if opts.onFlush then opts.onFlush(total) end
    end)
  elseif kind == "threshold" then
    return self:NewThreshold(opts)
  elseif kind == "count" then
    return self:CountTo(opts.target, opts.from or 0, opts.to or 0, opts.format)
  end
end

function Feedback:Init()
  self.anchor = ns.Layout:CreatePanel(nil, "keystone.toasts", {
    title = "Notifications", chrome = false,
    default = { point = "BOTTOMRIGHT", x = -24, y = 220, w = TOAST_W, h = 150 },
  })
  self.anchor:SetFrameStrata("DIALOG")
  self.more = W.Button(self.anchor, "", "default")
  self.more:Hide()
  self.ready = true
end

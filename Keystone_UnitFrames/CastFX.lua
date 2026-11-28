-- Keystone unit frames: cast bar effects (docs/UNITFRAMES.md, "Cast effects").
--
--   Subtle   a spark on the fill's edge and a glow behind it, while casting (none on a cast you can't interrupt)
--   Full     also a burst when a cast lands (a flash, a sweep and flakes rising) or a channel runs out (a flash and
--            sparkles drifting off its end), and a red flash when a cast is cut
--   Full on yours (the default): Full on your own cast bar, Subtle on target and focus
--
-- The Blizzard look on a client with the cast bar art uses the game's own pieces (its spark, glows, flakes and
-- sparkles, checked one by one with C_Texture.GetAtlasInfo); every other look draws the same timing plainly, in the
-- cast bar's color. Everything moves by animation groups (no OnUpdate), built once per bar. The spark rides the
-- fill's own edge, so it runs on hidden times too (the bar on the game's duration object). With Animations off
-- (Appearance), a bar never gets more than Subtle: the spark and glow stand still with the fill.
local _, U = ...
local Model, P = U.Model, U.Plugin
local K = LibStub("Keystone-1.0")

local isSecret = U.Shared.isSecret
local readable = U.Shared.readable
local WHITE = "Interface\\Buttons\\WHITE8X8"

-- What the Cast effects setting (castFX, Options.lua: auto, full, subtle, off) gives a bar (pure). setting: castFX; id: the frame's ("player", "target", "focus"); still: no motion (Animations off).
function Model.CastFXLevel(setting, id, still)
  if setting == "off" then return "off" end
  local level = setting
  if level ~= "full" and level ~= "subtle" then level = id == "player" and "full" or "subtle" end
  if still and level == "full" then level = "subtle" end
  return level
end

-- Where the flakes of a burst start and how far they go, for a bar w x h: n of them, fractions of the bar's width
-- (x), rises (dy, up) and drifts (dx); r: a number source in [0, 1) (math.random in the game).
function Model.FlakePlan(n, w, h, r)
  local out = {}
  for i = 1, n do
    local x = (i - 0.5) / n + (r() - 0.5) / n
    out[i] = { x = math.min(0.98, math.max(0.02, x)), dy = h * (0.9 + r() * 1.3), dx = (r() - 0.5) * h * 0.8,
      delay = r() * 0.12, size = math.max(2, math.floor(h / 6 + 0.5) + (r() < 0.3 and 1 or 0)) }
  end
  return out
end

-- The game's pieces (CastingBarFrame's), by what they are here.
local ART = {
  spark = "ui-castingbar-pip",
  castGlow = "cast_standard_pipglow",
  channelGlow = "cast_channel_pipshadow",
  castFlash = "ui-castingbar-full-glow-standard",
  channelFlash = "ui-castingbar-full-glow-channel",
  line = "Cast_Standard_GlowLine",
  flakes = { "Cast_Standard_Flakes01", "Cast_Standard_Flakes02", "Cast_Standard_Flakes03" },
  wisp = "Channel_WispGlow2",
  sparkles = { "Cast_Channel_Sparkles_01", "Cast_Channel_Sparkles_02" },
  interrupt = "cast_interrupt_outerglow",
}
-- The game's cast bar is 11 high and draws these at half their size: a bar h high draws them at h / 22.
local ART_BAR_H = 22

-- Every piece or none: a half-drawn burst would look broken. Asked once a session; what's missing goes to the log
-- (so /ks report says why the Blizzard look draws the plain effects).
local artChecked
local function hasArt()
  if artChecked == nil then
    artChecked = true
    local missing = {}
    for _, name in pairs(ART) do
      for _, n in ipairs(type(name) == "table" and name or { name }) do
        if not K.HasAtlas(n) then missing[#missing + 1] = n end
      end
    end
    if #missing > 0 then
      artChecked = false
      table.sort(missing)
      if P.ctx and P.ctx.Log then
        P.ctx:Log("INFO", "cast effects: the plain ones; the client lacks " .. table.concat(missing, ", "))
      end
    end
  end
  return artChecked
end
Model.CAST_FX_ART = ART -- for /ks report and the specs

local function atlasSize(name, scale)
  local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name)
  if not info then return 8, 8 end
  return math.max(1, (info.width or 8) * scale), math.max(1, (info.height or 8) * scale)
end

-- An animation group on a region: fade in and out (ins, holds, outs in seconds), optionally moving and scaling.
local function anim(region)
  local g = region:CreateAnimationGroup()
  g:SetToFinalAlpha(true)
  return g
end
local function alpha(g, from, to, dur, delay, order)
  local a = g:CreateAnimation("Alpha")
  a:SetFromAlpha(from)
  a:SetToAlpha(to)
  a:SetDuration(dur)
  if delay then a:SetStartDelay(delay) end
  a:SetOrder(order or 1)
  return a
end
local function move(g, dur, delay)
  local a = g:CreateAnimation("Translation")
  a:SetDuration(dur)
  if delay then a:SetStartDelay(delay) end
  a:SetSmoothing("OUT")
  a:SetOrder(1)
  return a
end

local function newTex(parent, layer, sub)
  local t = parent:CreateTexture(nil, layer or "OVERLAY", nil, sub or 0)
  t:SetBlendMode("ADD")
  t:SetAlpha(0)
  return t
end

-- Building ------------------------------------------------------------------------------------------------------
-- cb.spark (on the bar, hidden with it) and cb.fx (beside the bar: a burst outlives the bar, which hides as the cast
-- ends). Called at the end of BuildCast.
function P:BuildCastFX(cb)
  local spark = CreateFrame("Frame", nil, cb)
  spark:SetAllPoints(cb.holder)
  spark:SetFrameLevel(cb.holder:GetFrameLevel() + 4) -- over the fill, under the text (holder + 6)
  spark.line = spark:CreateTexture(nil, "OVERLAY", nil, 2)
  spark.line:SetBlendMode("ADD")
  spark.glow = spark:CreateTexture(nil, "OVERLAY", nil, 1)
  spark.glow:SetBlendMode("ADD")
  spark:Hide()
  cb.spark = spark

  local fx = CreateFrame("Frame", nil, cb:GetParent() or cb)
  fx:SetAllPoints(cb.bar)
  fx.clip = CreateFrame("Frame", nil, fx) -- what stays inside the bar (the sweep, the art's flakes)
  fx.clip:SetAllPoints(fx)
  fx.clip:SetClipsChildren(true)
  fx.sets = {}
  cb.fx = fx
end

-- One set of burst pieces: "art" (the game's) or "plain", made the first time it plays.
local FLAKES = 7

local function buildPlain(fx)
  local s = { flash = newTex(fx.clip, "OVERLAY", 1), sweep = newTex(fx.clip, "OVERLAY", 2), flakes = {}, sparkles = {} }
  s.flash:SetTexture(WHITE)
  s.flash:SetAllPoints(fx.clip)
  s.flashAnim = anim(s.flash)
  alpha(s.flashAnim, 0, 0.55, 0.06, nil, 1)
  alpha(s.flashAnim, 0.55, 0, 0.34, nil, 2)
  s.sweep:SetTexture(WHITE)
  s.sweepAnim = anim(s.sweep)
  alpha(s.sweepAnim, 0, 0.8, 0.05, nil, 1)
  s.sweepMove = move(s.sweepAnim, 0.4)
  alpha(s.sweepAnim, 0.8, 0, 0.15, 0.25, 1)
  for i = 1, FLAKES do
    local t = newTex(fx, "OVERLAY", 3)
    t:SetTexture(WHITE)
    t:SetRotation(math.rad(45))
    local g = anim(t)
    local fin = alpha(g, 0, 1, 0.08, 0, 1)
    local mv = move(g, 0.55, 0)
    local fout = alpha(g, 1, 0, 0.3, 0.25, 1)
    s.flakes[i] = { tex = t, anim = g, fin = fin, mv = mv, fout = fout }
  end
  -- The interrupt: a red flash over the bar and an edge around it.
  s.cut = newTex(fx.clip, "OVERLAY", 4)
  s.cut:SetTexture(WHITE)
  s.cut:SetAllPoints(fx.clip)
  s.cutAnim = anim(s.cut)
  alpha(s.cutAnim, 0, 0.7, 0.05, nil, 1)
  alpha(s.cutAnim, 0.7, 0, 0.6, nil, 2)
  s.edge = {}
  for i = 1, 4 do
    local e = newTex(fx, "OVERLAY", 4)
    e:SetTexture(WHITE)
    s.edge[i] = e
  end
  s.edge[1]:SetPoint("BOTTOMLEFT", fx, "TOPLEFT", -1, 0)
  s.edge[1]:SetPoint("BOTTOMRIGHT", fx, "TOPRIGHT", 1, 0)
  s.edge[1]:SetHeight(1)
  s.edge[2]:SetPoint("TOPLEFT", fx, "BOTTOMLEFT", -1, 0)
  s.edge[2]:SetPoint("TOPRIGHT", fx, "BOTTOMRIGHT", 1, 0)
  s.edge[2]:SetHeight(1)
  s.edge[3]:SetPoint("TOPRIGHT", fx, "TOPLEFT", 0, 0)
  s.edge[3]:SetPoint("BOTTOMRIGHT", fx, "BOTTOMLEFT", 0, 0)
  s.edge[3]:SetWidth(1)
  s.edge[4]:SetPoint("TOPLEFT", fx, "TOPRIGHT", 0, 0)
  s.edge[4]:SetPoint("BOTTOMLEFT", fx, "BOTTOMRIGHT", 0, 0)
  s.edge[4]:SetWidth(1)
  s.edgeAnims = {}
  for i, e in ipairs(s.edge) do
    local g = anim(e)
    alpha(g, 0, 1, 0.05, nil, 1)
    alpha(g, 1, 0, 0.8, nil, 2)
    s.edgeAnims[i] = g
  end
  return s
end

local function buildArt(fx)
  local s = { flash = newTex(fx, "OVERLAY", 1), line = newTex(fx.clip, "OVERLAY", 2), flakes = {}, sparkles = {} }
  s.flashAnim = anim(s.flash)
  alpha(s.flashAnim, 0, 1, 0.08, nil, 1)
  alpha(s.flashAnim, 1, 0, 0.4, nil, 2)
  s.line:SetAtlas(ART.line)
  s.lineAnim = anim(s.line)
  alpha(s.lineAnim, 0, 1, 0.01, nil, 1)
  s.lineMove = move(s.lineAnim, 0.5)
  s.lineMove:SetSmoothing("NONE")
  alpha(s.lineAnim, 1, 0, 0.2, 0.3, 1)
  local rise = { 100, 90, 25 }
  for i, name in ipairs(ART.flakes) do
    local t = newTex(fx.clip, "OVERLAY", 3)
    t:SetAtlas(name)
    local g = anim(t)
    alpha(g, 0, 1, 0.05, i == 3 and 0.25 or 0, 1)
    local mv = move(g, 0.5, i == 3 and 0.25 or 0)
    mv:SetSmoothing(i == 2 and "OUT" or "IN")
    alpha(g, 1, 0, 0.25, i == 3 and 0.5 or 0.25, 1)
    s.flakes[i] = { tex = t, anim = g, mv = mv, rise = rise[i] }
  end
  s.wisp = newTex(fx, "OVERLAY", 2)
  s.wisp:SetAtlas(ART.wisp)
  s.wispAnim = anim(s.wisp)
  alpha(s.wispAnim, 0, 0.5, 0.3, nil, 1)
  alpha(s.wispAnim, 0.5, 0, 0.2, nil, 2)
  local sc = s.wispAnim:CreateAnimation("Scale")
  sc:SetScaleFrom(1, 1)
  sc:SetScaleTo(4, 1)
  sc:SetOrigin("LEFT", 0, 0)
  sc:SetDuration(0.5)
  sc:SetOrder(1)
  for i, name in ipairs(ART.sparkles) do
    local t = newTex(fx, "OVERLAY", 3)
    t:SetAtlas(name)
    t:SetBlendMode("BLEND")
    local g = anim(t)
    alpha(g, 0, 1, 0.05, i == 2 and 0.1 or 0, 1)
    local mv = move(g, 0.5, i == 2 and 0.1 or 0)
    local rot = g:CreateAnimation("Rotation")
    rot:SetDegrees(i == 1 and 45 or -45)
    rot:SetDuration(0.5)
    rot:SetOrder(1)
    alpha(g, 1, 0, 0.5, i == 2 and 0.1 or 0, 2)
    s.sparkles[i] = { tex = t, anim = g, mv = mv, drift = i == 1 and 40 or 20 }
  end
  s.cut = newTex(fx, "OVERLAY", 4)
  s.cut:SetAtlas(ART.interrupt)
  s.cutAnim = anim(s.cut)
  alpha(s.cutAnim, 0, 1, 0.01, nil, 1)
  alpha(s.cutAnim, 1, 0, 1.0, nil, 2)
  return s
end

local function set(fx, art)
  local key = art and "art" or "plain"
  local s = fx.sets[key]
  if not s then
    s = art and buildArt(fx) or buildPlain(fx)
    fx.sets[key] = s
  end
  return s
end

local function stopAll(fx)
  for _, s in pairs(fx.sets) do
    for _, g in ipairs({ s.flashAnim, s.sweepAnim, s.lineAnim, s.wispAnim, s.cutAnim }) do if g then g:Stop() end end
    for _, f in ipairs(s.flakes) do f.anim:Stop() end
    for _, f in ipairs(s.sparkles) do f.anim:Stop() end
    for _, g in ipairs(s.edgeAnims or {}) do g:Stop() end
  end
end

-- Layout ----------------------------------------------------------------------------------------------------------
-- At the end of LayoutCast: the burst frame follows the bar to wherever PlaceCast put it (the frame or the panel).
function P:LayoutCastFX(cb)
  local fx = cb and cb.fx
  if not fx then return end
  local parent = cb:GetParent()
  if parent and fx:GetParent() ~= parent then fx:SetParent(parent) end
  fx:SetFrameStrata(cb:GetFrameStrata())
  fx:SetFrameLevel(cb.holder:GetFrameLevel() + 5)
  fx:ClearAllPoints()
  fx:SetAllPoints(cb.bar)
  cb.fxArt = nil -- read again at the next cast (the look may have changed)
end

-- The bar's color for the plain pieces (from CastColor).
function P:CastFXColor(cb, r, g, b)
  cb.fxR, cb.fxG, cb.fxB = r, g, b
end

local function lighter(cb, k)
  local r, g, b = cb.fxR or 1, cb.fxG or 0.8, cb.fxB or 0.3
  return r + (1 - r) * k, g + (1 - g) * k, b + (1 - b) * k
end

-- Whether this bar draws the game's pieces: the Blizzard look, wearing the bar art, on a client with every piece.
function P:CastFXArt(cb)
  if cb.fxArt == nil then
    cb.fxArt = cb.look == "blizzard" and hasArt() or false
  end
  return cb.fxArt
end

-- Casting -----------------------------------------------------------------------------------------------------------
-- A cast started or changed (CastCheck, after the bar shows): channel, and whether it can't be interrupted (as
-- given: a hidden value counts as interruptible, since nothing may be read from it).
function P:CastFXStart(cb, channel, notInterruptible)
  local spark = cb and cb.spark
  if not spark then return end
  local still = self.ctx:Theme():ReducedMotion()
  local level = Model.CastFXLevel(self:Opt(cb.def, "castFX"), cb.def.id, still)
  cb.fxLevel, cb.fxChannel = level, channel and true or false
  cb.fxLocked = readable(notInterruptible) and notInterruptible and true or false
  if level == "off" then spark:Hide() return end
  local h = cb.bar:GetHeight() or 0
  if isSecret(h) or h <= 0 then h = 12 end
  local fill = cb.bar:GetStatusBarTexture()
  local art = self:CastFXArt(cb)
  local line, glow = spark.line, spark.glow
  line:ClearAllPoints()
  glow:ClearAllPoints()
  if art then
    local scale = h / (ART_BAR_H / 2) * 0.5
    line:SetAtlas(ART.spark)
    line:SetVertexColor(1, 1, 1, 1)
    line:SetSize(atlasSize(ART.spark, scale))
    line:SetPoint("CENTER", fill, "RIGHT", 0, 0)
    local g = channel and ART.channelGlow or ART.castGlow
    glow:SetAtlas(g)
    glow:SetVertexColor(1, 1, 1, 1)
    glow:SetSize(atlasSize(g, scale))
    -- The cast's glow trails inside the fill; the channel's shadow falls on what it has used up.
    if channel then glow:SetPoint("LEFT", line, "CENTER", 0, 0) else glow:SetPoint("RIGHT", line, "CENTER", 0, 0) end
  else
    line:SetTexture(WHITE)
    line:SetVertexColor(1, 1, 1, 0.9)
    line:SetSize(math.max(1, math.floor(h / 10 + 0.5)), h + 2)
    line:SetPoint("CENTER", fill, "RIGHT", 0, 0)
    glow:SetTexture(WHITE)
    local r, g, b = lighter(cb, 0.5)
    glow:SetGradient("HORIZONTAL", CreateColor(r, g, b, 0), CreateColor(r, g, b, 0.65))
    glow:SetSize(math.max(8, h * 1.6), h)
    glow:SetPoint("RIGHT", line, "CENTER", 0, 0)
  end
  glow:SetShown(not cb.fxLocked)
  spark:Show()
end

-- Bursts ------------------------------------------------------------------------------------------------------------
local function plainBurst(cb, s, channel)
  local fx = cb.fx
  local w, h = fx:GetWidth() or 0, fx:GetHeight() or 0
  if isSecret(w) or isSecret(h) or w <= 0 or h <= 0 then return end
  local r, g, b = lighter(cb, 0.35)
  s.flash:SetVertexColor(r, g, b)
  s.flashAnim:Play()
  -- A cast sweeps along the bar to its end; a channel's light goes the way it ran out (to its start).
  local band = math.max(6, h * 1.4)
  s.sweep:ClearAllPoints()
  s.sweep:SetSize(band, h)
  local lr, lg, lb = lighter(cb, 0.7)
  if channel then
    s.sweep:SetPoint("LEFT", fx, "RIGHT", 0, 0)
    s.sweep:SetGradient("HORIZONTAL", CreateColor(lr, lg, lb, 0.9), CreateColor(lr, lg, lb, 0))
    s.sweepMove:SetOffset(-(w + band), 0)
  else
    s.sweep:SetPoint("RIGHT", fx, "LEFT", 0, 0)
    s.sweep:SetGradient("HORIZONTAL", CreateColor(lr, lg, lb, 0), CreateColor(lr, lg, lb, 0.9))
    s.sweepMove:SetOffset(w + band, 0)
  end
  s.sweepAnim:Play()
  -- Flakes: rising off the bar (a cast), or drifting off its start (a channel, which ends there).
  local plan = Model.FlakePlan(FLAKES, w, h, math.random)
  for i, f in ipairs(s.flakes) do
    local p = plan[i]
    f.tex:ClearAllPoints()
    f.tex:SetSize(p.size, p.size)
    f.tex:SetVertexColor(lr, lg, lb)
    if channel then
      f.tex:SetPoint("CENTER", fx, "LEFT", p.x * h, (p.x - 0.5) * h * 0.6)
      f.mv:SetOffset(-(p.dy * 0.8), p.dx)
    else
      f.tex:SetPoint("CENTER", fx, "BOTTOMLEFT", p.x * w, h * 0.5)
      f.mv:SetOffset(p.dx, p.dy)
    end
    f.fin:SetStartDelay(p.delay)
    f.mv:SetStartDelay(p.delay)
    f.fout:SetStartDelay(p.delay + 0.25)
    f.anim:Play()
  end
end

local function artBurst(cb, s, channel)
  local fx = cb.fx
  local w, h = fx:GetWidth() or 0, fx:GetHeight() or 0
  if isSecret(w) or isSecret(h) or w <= 0 or h <= 0 then return end
  local scale = h / (ART_BAR_H / 2) * 0.5
  local k = h / (ART_BAR_H / 2)
  s.flash:SetAtlas(channel and ART.channelFlash or ART.castFlash)
  s.flash:ClearAllPoints()
  s.flash:SetPoint("TOPLEFT", fx, "TOPLEFT", -2 * k, 2 * k)
  s.flash:SetPoint("BOTTOMRIGHT", fx, "BOTTOMRIGHT", 2 * k, -2 * k)
  s.flashAnim:Play()
  if channel then
    s.wisp:ClearAllPoints()
    s.wisp:SetSize(atlasSize(ART.wisp, scale))
    s.wisp:SetPoint("LEFT", fx, "LEFT", 0, 0)
    s.wispAnim:Play()
    for _, sp in ipairs(s.sparkles) do
      sp.tex:ClearAllPoints()
      sp.tex:SetSize(atlasSize(sp.tex:GetAtlas() or ART.sparkles[1], scale))
      sp.tex:SetPoint("CENTER", fx, "LEFT", 0, 0)
      sp.mv:SetOffset(sp.drift * k * 0.5, 0)
      sp.anim:Play()
    end
  else
    s.line:ClearAllPoints()
    s.line:SetSize(w, (select(2, atlasSize(ART.line, scale))))
    s.line:SetPoint("TOP", fx, "BOTTOM", 0, 0)
    s.lineMove:SetOffset(0, 220 * scale)
    s.lineAnim:Play()
    for _, f in ipairs(s.flakes) do
      f.tex:ClearAllPoints()
      local fw, fh = atlasSize(f.tex:GetAtlas() or ART.flakes[1], scale)
      f.tex:SetSize(math.max(fw, w), fh)
      f.tex:SetPoint("TOP", fx, "BOTTOM", 0, 0)
      f.mv:SetOffset(0, f.rise * scale)
      f.anim:Play()
    end
  end
end

-- A cast landed or a channel ran out: the burst (Full only; none for a cast you can't interrupt).
function P:CastFXFinish(cb, channel)
  if not cb or not cb.fx or cb.preview or cb.fxLevel ~= "full" or cb.fxLocked then return end
  local fx = cb.fx
  if not fx:GetParent() or not fx:GetParent():IsVisible() then return end
  stopAll(fx)
  local art = self:CastFXArt(cb)
  local s = set(fx, art)
  if art then artBurst(cb, s, channel) else plainBurst(cb, s, channel) end
end

-- A cast was cut (CastStop, interrupted): the red flash (Full only).
function P:CastFXInterrupt(cb)
  if not cb or not cb.fx or cb.fxLevel ~= "full" then return end
  local fx = cb.fx
  stopAll(fx)
  if cb.spark then cb.spark:Hide() end
  local art = self:CastFXArt(cb)
  local s = set(fx, art)
  if art then
    s.cut:ClearAllPoints()
    local k = (fx:GetHeight() or 12) / (ART_BAR_H / 2)
    if isSecret(k) then k = 1 end
    s.cut:SetPoint("TOPLEFT", fx, "TOPLEFT", -6 * k, 6 * k)
    s.cut:SetPoint("BOTTOMRIGHT", fx, "BOTTOMRIGHT", 6 * k, -6 * k)
    s.cutAnim:Play()
  else
    local r, g, b = self.ctx:Theme():C("danger")
    s.cut:SetVertexColor(r, g, b)
    s.cutAnim:Play()
    for i, e in ipairs(s.edge) do
      e:SetVertexColor(r, g, b)
      s.edgeAnims[i]:Play()
    end
  end
end

-- The events a burst needs that the cast bars don't take themselves: a cast landing (before its stop hides the
-- bar), and a channel's stop (taken here too, so the burst doesn't depend on which handler runs first).
function P:RegisterCastFX(ctx)
  for _, unit in ipairs({ "player", "target", "focus" }) do
    ctx:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", unit, function(_, _, guid)
      local cb = P.casts[unit]
      if not cb or not cb.casting or cb.fxChannel then return end
      if not isSecret(guid) and guid and cb.guid and guid ~= cb.guid then return end
      P:CastFXFinish(cb, false)
    end)
    ctx:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_STOP", unit, function()
      local cb = P.casts[unit]
      if not cb or not cb.fxChannel or cb.flashing then return end
      cb.fxChannel = false
      P:CastFXFinish(cb, true)
    end)
  end
end

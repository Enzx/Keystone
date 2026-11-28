-- Keystone unit frames: the cast bars (built, styled by the look, placed on the frame or in their own panel,
-- run from the cast events) and the cost of your cast on your power bar.
local _, U = ...
local Model, P = U.Model, U.Plugin
local K = LibStub("Keystone-1.0")

local isSecret = U.Shared.isSecret
local readable = U.Shared.readable
local truthy = U.Shared.truthy
local hexRGB = U.Shared.hexRGB
local SHOW_KEY = U.Shared.SHOW_KEY
local CAST_KEY = U.Shared.CAST_KEY
local hasBarArt = U.Shared.hasBarArt
local bronzeBox = U.Shared.bronzeBox
local placeBox = U.Shared.placeBox
local hideBox = U.Shared.hideBox
local styleTile = U.Shared.styleTile
local barFile = U.Shared.barFile

-- Cast bars -----------------------------------------------------------------------------------------------------
function P:BuildCast(def, f, ctx)
  local W = ctx:UI()
  local cb = CreateFrame("Frame", nil, f)
  cb:SetAllPoints()
  cb:Hide()
  cb.unit, cb.def = def.unit, def
  -- The end of an interrupt's flash (CastStop), made once.
  cb.flashEnd = function()
    if not cb.casting and not cb.preview then
      cb.flashing = nil
      cb:Hide()
    end
  end
  cb.icon = cb:CreateTexture(nil, "ARTWORK")
  cb.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  cb.holder = W.StatusBar(cb)
  cb.bar = cb.holder.bar
  -- The bar kit wears the game's bar art when the theme asks for it; here the look decides (cb.look, set by
  -- CastLook; its castBarArt): Blizzard always (only chosen when the art exists), Match theme as the theme says,
  -- others never. Before the first CastLook, the theme decides.
  local themeLook = cb.holder.BlizzardLook
  cb.holder.BlizzardLook = function(o)
    if not cb.look then return themeLook(o) end
    local art = Model.Look(cb.look).castBarArt
    if art == "theme" then return themeLook(o) end
    return art
  end
  cb.box = bronzeBox(cb.holder, cb, "BACKGROUND")
  cb.iconBox = bronzeBox(cb.icon, cb, "BACKGROUND")
  local over = CreateFrame("Frame", nil, cb.holder)
  over:SetAllPoints()
  over:SetFrameLevel(cb.holder:GetFrameLevel() + 6)
  cb.text = over:CreateFontString(nil, "OVERLAY")
  cb.text:SetJustifyH("LEFT")
  cb.text:SetWordWrap(false)
  cb.time = over:CreateFontString(nil, "OVERLAY")
  cb.time:SetJustifyH("RIGHT")
  cb.shield = over:CreateTexture(nil, "OVERLAY")
  cb.shield:SetColorTexture(1, 1, 1, 0.35)
  cb.shield:SetHeight(1)
  cb.shield:SetPoint("BOTTOMLEFT", cb.holder, "BOTTOMLEFT", 1, 1)
  cb.shield:SetPoint("BOTTOMRIGHT", cb.holder, "BOTTOMRIGHT", -1, 1)
  self.casts[def.id] = cb
  self:BuildCastFX(cb) -- the spark and the bursts (CastFX.lua)
  self:LayoutCast(cb)
end

-- The cast bar's look: its frame, then the bar kit's own restyle (art or theme), then the fill's inset.
function P:CastLook(cb)
  local ctx = self.ctx
  local Theme, W = ctx:Theme(), ctx:UI()
  local look = Model.CastLook(self:Opt(cb.def, "look"), hasBarArt(W))
  cb.look = look
  local L = Model.Look(look)
  local holder = cb.holder
  local frame = L.castFrame
  W.Backdrop(holder, frame[1], frame[2], frame[3], "bar")
  -- The fill: Cast bar texture, a LibSharedMedia name the bar kit draws itself (and keeps on its own restyles);
  -- unset or not on this client, the look's (Model.BarTexture): the game's bar texture where the cast bar wears
  -- Blizzard's art, else the theme's. The kit's own fill inside that art is a flat white: replaced here, after the
  -- kit's restyle (on a theme change the plugin's restyle follows the kit's, UnitFrames.lua).
  local picked = self:Opt(cb.def, "castTexture")
  if picked and not barFile(picked) then picked = nil end
  holder:SetLook(nil, picked)
  Theme:Restyle(holder)
  if not picked then
    local blizzard = Model.LookPieces(look).blizzardBars
    cb.bar:SetStatusBarTexture(Model.BarTexture(nil, blizzard, nil, Theme:Texture("statusbar")))
  end
  local inset = L.castInset
  if inset then
    cb.bar:ClearAllPoints()
    cb.bar:SetPoint("TOPLEFT", holder, "TOPLEFT", inset, -inset)
    cb.bar:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -inset, inset)
  end
  return look
end

function P:LayoutCast(cb)
  if not cb then return end
  -- Fonts first: texts are set while casting even before the bar has a size.
  local h = cb:GetHeight() or 0
  -- The cast bar text (Options.lua): its size a share of the frame's value text, never taller than the bar.
  local Theme = self.ctx:Theme()
  local t = self:FrameText(cb.def, "castText", "overlay")
  local size = Theme.TextSize(t.size, t.percent, self:Opt(cb.def, "valueSize"))
  if h > 0 then size = math.min(size, h - 3) end
  t.size, t.percent = math.max(8, size), nil
  Theme:ApplyText(t, cb.text)
  t.role = "number"
  Theme:ApplyText(t, cb.time)
  local look = self:CastLook(cb)
  if h <= 0 then return end
  -- The icon as far inside as the fill (Bronze: each in a bronze edge).
  local inset = Model.Look(look).castInset or 0
  local showIcon = self:Opt(cb.def, "castIcon")
  cb.icon:ClearAllPoints()
  cb.icon:SetPoint("LEFT", cb, "LEFT", inset, 0)
  cb.icon:SetSize(math.max(1, h - inset * 2), math.max(1, h - inset * 2))
  cb.icon:SetShown(showIcon and true or false)
  cb.time:SetShown(self:Opt(cb.def, "castTime") and true or false)
  cb.holder:ClearAllPoints()
  cb.holder:SetPoint("TOPLEFT", cb, "TOPLEFT", showIcon and (h + 2) or 0, 0)
  cb.holder:SetPoint("BOTTOMRIGHT", cb, "BOTTOMRIGHT", 0, 0)
  -- Every look's own pieces come off, then this look draws its own (Bronze its edges, Tiles its tile).
  hideBox(cb.box)
  hideBox(cb.iconBox)
  self:HideCastTiles(cb)
  local draw = Model.Look(look).drawCast
  if draw then draw(self, cb, h, showIcon, inset) end
  cb.text:ClearAllPoints()
  cb.text:SetPoint("LEFT", cb.holder, "LEFT", 5, 0)
  cb.text:SetPoint("RIGHT", cb.time, "LEFT", -4, 0)
  cb.time:ClearAllPoints()
  cb.time:SetPoint("RIGHT", cb.holder, "RIGHT", -5, 0)
  self:CastBorder(cb)
  self:LayoutCastFX(cb)
end

-- Cast bar border (castBorder, castBorderColor, castBorderAlpha, castBorderSize; own per frame). Unset: the look's
-- own frame, as before. Set: that border around the bar in place of the look's (its edge, Bronze's rings, the
-- Tiles tile), the fill inside it; Off: no border at all.
function P:CastBorder(cb)
  local holder = cb.holder
  local value = self:Opt(cb.def, "castBorder")
  if value == nil or value == "" then
    if holder._ksBorder then
      holder._ksBorder:Hide()
      holder._ksBorderArgs = nil
    end
    return
  end
  local L = Model.Look(cb.look)
  local frame = L.castFrame
  self.ctx:UI().Backdrop(holder, frame[1], nil, frame[3], "bar")
  hideBox(cb.box)
  if cb.tile then cb.tile:Hide() end
  local l, t, r, b = self.ctx:ApplyBorder("cast", holder, {
    get = function(key) return P:Opt(cb.def, key) end, themeKind = "bar", level = 1,
  })
  local inset = L.castInset or 0
  cb.bar:ClearAllPoints()
  cb.bar:SetPoint("TOPLEFT", holder, "TOPLEFT", math.max(inset, l or 0), -math.max(inset, t or 0))
  cb.bar:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -math.max(inset, r or 0), math.max(inset, b or 0))
end

-- Bronze: the bar and the icon each in a bronze edge.
Model.LOOK.bronze.drawCast = function(self, cb, h, showIcon, inset)
  placeBox(cb.box, 0, 0.95)
  if showIcon then placeBox(cb.iconBox, inset, 1) end
end

-- The running cast bar, as its OnUpdate: the fill from the cast's start and end (cb.castFrom, cb.castTo, in seconds),
-- and the time left, formatted only when the text would change (Model.CastTimeKey), not on every frame.
local function castStep(cb)
  local now = GetTime()
  local from, to = cb.castFrom, cb.castTo
  local t = math.min(1, math.max(0, (now - from) / (to - from)))
  cb.bar:SetValue(cb.castChannel and (1 - t) or t)
  local key = Model.CastTimeKey(to - now)
  if key ~= cb.castTimeKey then
    cb.castTimeKey = key
    cb.time:SetText(Model.CastTime(to - now))
  end
end

-- Hidden times: the bar runs on the game's own duration object (pcall: the client may lack it or refuse).
local function runOnDuration(bar, durationFn, unit) bar:SetTimerDuration(durationFn(unit)) end

local function castOn(self, id)
  return CAST_KEY[id] and self:Get(CAST_KEY[id]) and self:Get(SHOW_KEY[id])
end

function P:CastStop(cb, interrupted)
  if not cb or cb.preview then return end
  cb:SetScript("OnUpdate", nil)
  cb.casting = nil
  if interrupted and cb:IsShown() then
    cb.flashing = true
    self:CastFXInterrupt(cb)
    cb.holder:SetColorToken("danger")
    cb.bar:SetValue(1)
    cb.text:SetText("Interrupted")
    cb.time:SetText("")
    self.ctx:After(0.6, cb.flashEnd)
    return
  end
  cb.flashing = nil
  cb:Hide()
end

-- A cast ended (stopped, failed or interrupted), guid: the cast the event is about. An event for another cast (a
-- spell pressed mid-cast fails on its own GUID) leaves the bar alone. The stop and the interrupt of one cast may
-- come in either order: a stop doesn't cut the interrupt's flash short, and an interrupt after the stop shows the
-- bar again for its flash.
function P:CastEnded(cb, guid, interrupted)
  if not cb or cb.preview then return end
  local known = not isSecret(guid) and type(guid) ~= "nil"
  if known and cb.guid and guid ~= cb.guid then return end
  if interrupted then
    if known and guid == cb.guid and not cb:IsShown() and castOn(self, cb.def.id) then cb:Show() end
    self:CastStop(cb, true)
    return
  end
  if cb.flashing then return end
  self:CastStop(cb)
end

-- Starts or refreshes the cast bar from what the unit is casting now (nothing: hides it). keep: the same cast as
-- before (a delay, a channel update), so its GUID stays; otherwise guid is the new cast's (from its start event),
-- or unknown.
function P:CastCheck(cb, keep, guid)
  if not cb or cb.preview then return end
  if not keep then
    cb.guid = nil
    if not isSecret(guid) then cb.guid = guid end
  end
  local unit = cb.unit
  if not castOn(self, cb.def.id) or not truthy(UnitExists(unit)) then self:CastStop(cb) return end
  local channel = false
  local name, _, texture, startMS, endMS, _, _, notInterruptible = UnitCastingInfo(unit)
  if type(name) == "nil" then
    channel = true
    name, _, texture, startMS, endMS, _, notInterruptible = UnitChannelInfo(unit)
  end
  if type(name) == "nil" then self:CastStop(cb) return end
  cb.casting = true
  cb.flashing = nil
  cb.icon:SetTexture(texture)
  cb.text:SetText(name)

  -- Uninterruptible: the theme's muted color and a line along the bottom.
  if readable(notInterruptible) then
    self:CastColor(cb, notInterruptible and "lockedColor" or (channel and "channelColor" or "castColor"))
    cb.shield:SetShown(notInterruptible and true or false)
  else
    self:CastColor(cb, channel and "channelColor" or "castColor")
    cb.shield:Show()
    if not pcall(cb.shield.SetAlphaFromBoolean, cb.shield, notInterruptible, 1, 0) then cb.shield:Hide() end
  end

  if readable(startMS, endMS) and startMS and endMS and endMS > startMS then
    cb.castFrom, cb.castTo, cb.castChannel, cb.castTimeKey = startMS / 1000, endMS / 1000, channel, nil
    cb.bar:SetMinMaxValues(0, 1)
    cb:SetScript("OnUpdate", castStep)
  else
    -- Hidden times: the bar runs on the game's own duration object.
    cb:SetScript("OnUpdate", nil)
    cb.time:SetText("")
    local durationFn = channel and UnitChannelDuration or UnitCastingDuration
    local ok = durationFn and cb.bar.SetTimerDuration and pcall(runOnDuration, cb.bar, durationFn, unit)
    if not ok then cb.bar:SetValue(0.5) end
  end
  cb:Show()
  self:CastFXStart(cb, channel, notInterruptible)
end

-- Cost of your cast ------------------------------------------------------------------------------------------------
-- A second bar on your power bar, filling from the right end of the power fill leftward: as long as the cost
-- (same maximum as the power bar, so the game's hidden numbers still line up). On success it goes (the power drops
-- by itself); cancelled, interrupted or failed, it flashes and fades: the power is coming back.
function P:BuildCostShadow(b)
  local power = b.power
  local c = CreateFrame("StatusBar", nil, power)
  c:SetFrameLevel(power:GetFrameLevel() + 1)
  c:SetReverseFill(true)
  c:SetMinMaxValues(0, 1)
  c:SetValue(0)
  c:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
  -- Where the power will end: a thin bright line on the shadow's left edge.
  c.edge = c:CreateTexture(nil, "OVERLAY", nil, 1)
  c.edge:SetColorTexture(1, 1, 1, 0.9)
  c.edge:SetWidth(1)
  c.edge:SetPoint("TOPRIGHT", c:GetStatusBarTexture(), "TOPLEFT", 1, 0)
  c.edge:SetPoint("BOTTOMRIGHT", c:GetStatusBarTexture(), "BOTTOMLEFT", 1, 0)
  -- The flash on a cancel: the cost lights up, then everything fades out.
  c.flash = c:CreateTexture(nil, "OVERLAY")
  c.flash:SetAllPoints(c:GetStatusBarTexture())
  c.flash:SetColorTexture(1, 1, 1, 0.7)
  c.flash:SetBlendMode("ADD")
  c.flash:Hide()
  local fade = c:CreateAnimationGroup()
  local a = fade:CreateAnimation("Alpha")
  a:SetFromAlpha(1)
  a:SetToAlpha(0)
  a:SetDuration(0.35)
  a:SetSmoothing("OUT")
  fade:SetScript("OnFinished", function() c:Hide() c:SetAlpha(1) c.flash:Hide() end)
  c.fade = fade
  power:SetClipsChildren(true)
  c:Hide()
  b.costShadow = c
end

-- A few lines for /ks report about what the game hands over (readable or hidden), so a test shows why nothing
-- appears; at most a handful a session. A line that has to be built is built only while lines are still taken.
local COST_TRACE_MAX = 6
function P:CostTracing() return (self.costTraced or 0) < COST_TRACE_MAX end

function P:CostTrace(line)
  self.costTraced = (self.costTraced or 0) + 1
  if self.costTraced <= COST_TRACE_MAX then self.ctx:Log("INFO", "cost " .. line) end
end

local function shown(v)
  if isSecret(v) then return "hidden" end
  return tostring(v)
end

-- The readable costs of the cast starting now ({ type, cost } each, for Model.PowerCost), reused from cast to cast.
local plainCosts = {}

function P:CostStart(guid, spellId)
  local b = self.buttons.player
  local c = b and b.costShadow
  if not c or not self:Get("costPreview") then return end
  if not b.power:IsShown() then self:CostTrace("skipped: the power bar is hidden") return end
  if isSecret(spellId) or not spellId then
    if self:CostTracing() then self:CostTrace("skipped: spell id " .. shown(spellId)) end
    return
  end
  local lookup = (C_Spell and C_Spell.GetSpellPowerCost) or GetSpellPowerCost
  if not lookup then self:CostTrace("skipped: the client has no spell cost lookup") return end
  local ok, costs = pcall(lookup, spellId)
  if not ok or isSecret(costs) or type(costs) ~= "table" then
    if self:CostTracing() then self:CostTrace(("spell %d: cost list %s"):format(spellId, ok and shown(costs) or "error")) end
    return
  end
  -- Only what the game lets addons read, in the reused list.
  local n, hidden = 0, 0
  for _, entry in ipairs(costs) do
    if type(entry) == "table" and not isSecret(entry.type) and not isSecret(entry.cost) then
      n = n + 1
      local e = plainCosts[n] or {}
      plainCosts[n] = e
      e.type, e.cost = entry.type, entry.cost
    else
      hidden = hidden + 1
    end
  end
  for i = #plainCosts, n + 1, -1 do plainCosts[i] = nil end
  local ptype = UnitPowerType("player")
  if isSecret(ptype) then ptype = nil end
  local cost, ctype = Model.PowerCost(plainCosts, ptype)
  if self:CostTracing() then
    self:CostTrace(("spell %d: %d costs (%d hidden), bar power %s -> %s"):format(spellId, #costs, hidden, shown(ptype),
      cost and (cost .. " of type " .. tostring(ctype)) or "nothing to show"))
  end
  if not cost then return end
  c.fade:Stop()
  c:SetAlpha(1)
  c.flash:Hide()
  local r, g, bl = K.HexToRGB(self:Get("costColor"))
  c:SetStatusBarColor(r, g, bl, self:Get("costAlpha"))
  -- Anchored to the fill as it is now (the bar's texture is set, and may change, after the frame is built).
  local fill = b.power:GetStatusBarTexture()
  c:ClearAllPoints()
  c:SetPoint("TOPRIGHT", fill, "TOPRIGHT")
  c:SetPoint("BOTTOMRIGHT", fill, "BOTTOMRIGHT")
  local width = b.power:GetWidth()
  c:SetWidth(width > 0 and width or 1)
  c:SetMinMaxValues(0, UnitPowerMax("player", ctype)) -- hidden or not: the bar takes it as it is
  c:SetValue(cost)
  c.guid = guid
  c:Show()
end

-- The cast ended: succeeded (the power drops by itself), or not (flash and fade: the power is coming back).
-- A channel that ran its course stops without success: its cost was paid at the start.
function P:CostEnd(guid, succeeded, channelStop)
  local b = self.buttons.player
  local c = b and b.costShadow
  if not c or not c:IsShown() or c.fade:IsPlaying() then return end
  if not isSecret(guid) and not isSecret(c.guid) and c.guid and guid and guid ~= c.guid and not channelStop then return end
  c.guid = nil
  if succeeded or channelStop then
    c:Hide()
    return
  end
  c.flash:Show()
  c.fade:Play()
end

-- Cast bar placement ----------------------------------------------------------------------------------------------
-- On the name tile (while casting the name hides), below or above the frame, or in its own panel (as before).
function P:PlaceCast(id)
  local cb, b = self.casts[id], self.buttons[id]
  if not cb or not b then return end
  local def = b.def
  local pos = self:Opt(def, "castPlace")
  local g = b.geometry
  local look = self:LookOf(def)
  if pos == "name" and not look.castOnName then pos = "below" end -- the other looks keep the name on the health bar
  local panelId = Model.CastPanelId(id)
  local panel = self.ctx and self.ctx:PanelFrame(panelId)
  cb.attached = pos ~= "panel" and pos or nil
  if pos == "panel" then
    if panel then
      cb:SetParent(panel)
      cb:ClearAllPoints()
      cb:SetAllPoints(panel)
    end
  else
    cb:SetParent(b.over)
    cb:SetFrameLevel(b.over:GetFrameLevel() + 2)
    cb:ClearAllPoints()
    local core = (g and g.core) or { x = 0, y = 0, w = b:GetWidth(), h = b:GetHeight() }
    local total = (g and g.total) or core
    local h = self:Opt(def, "castH")
    if pos == "name" and g and g.name then
      local nr = g.name
      cb:SetPoint("TOPLEFT", b, "TOPLEFT", nr.x + 4, -(nr.y + 4))
      cb:SetSize(nr.w - 8, math.max(6, nr.h - 8))
    else
      -- Room for the look's border around the bar (Tiles: the tile's).
      h = h + look.castPad
      if pos == "above" then
        cb:SetPoint("TOPLEFT", b, "TOPLEFT", core.x, h + 4)
      else
        cb:SetPoint("TOPLEFT", b, "TOPLEFT", core.x, -(total.h + 3))
      end
      cb:SetSize(core.w, h)
    end
  end
  if not cb.coverHooked then
    cb.coverHooked = true
    cb:HookScript("OnShow", function() P:CoverName(cb) end)
    cb:HookScript("OnHide", function() P:CoverName(cb) end)
  end
  self:LayoutCast(cb)
  self:CoverName(cb)
end

-- The cast bar's colors (casting, channelling, can't be interrupted): the frame's own or for all frames.
function P:CastColor(cb, key)
  local r, g, bl = hexRGB(self:Opt(cb.def, key))
  cb.holder:SetColor(r, g, bl)
  self:CastFXColor(cb, r, g, bl)
end

-- The Tiles pieces of a cast bar come off (LayoutCast, before the look draws its own).
function P:HideCastTiles(cb)
  if cb.tile then cb.tile:Hide() end
  if cb.track then cb.track:Hide() end
end

-- Tiles: on the name tile the cast bar has no frame of its own (the tile is its border): the icon and a fill on a
-- dark track inside it. Below, above or in its own panel it is a tile like the others, with the icon and the fill
-- inside its border. Never the bar art some themes give bars (it can't fit a bar this small).
function P:CastTiles(cb, h, showIcon)
  if not cb.track then
    cb.track = cb.holder:CreateTexture(nil, "BACKGROUND", nil, -2)
    cb.track:SetAllPoints(cb.holder)
  end
  cb.track:SetColorTexture(unpack(Model.TRACKS.tiles)) -- the Tiles look's track, as behind its bars
  cb.track:Show()
  local inset = 0
  if cb.attached ~= "name" then
    if not cb.tile then
      cb.tile = CreateFrame("Frame", nil, cb, "BackdropTemplate")
      cb.tile:SetFrameLevel(math.max(0, cb:GetFrameLevel() - 1))
      cb.tile.band = cb.tile:CreateTexture(nil, "BACKGROUND", nil, 7)
      cb.tile.band:SetTexture("Interface\\Buttons\\WHITE8X8")
    end
    local w = cb:GetWidth() or 0
    styleTile(cb.tile, { x = 0, y = 0, w = w, h = h }, cb.def)
    inset = math.max(3, math.floor(math.min(12, h / 2) / 4 + 0.5) + 2)
  end
  local inner = math.max(1, h - inset * 2)
  cb.icon:ClearAllPoints()
  cb.icon:SetPoint("LEFT", cb, "LEFT", inset, 0)
  cb.icon:SetSize(inner, inner)
  cb.holder:ClearAllPoints()
  cb.holder:SetPoint("TOPLEFT", cb, "TOPLEFT", inset + (showIcon and (inner + 2) or 0), -inset)
  cb.holder:SetPoint("BOTTOMRIGHT", cb, "BOTTOMRIGHT", -inset, inset)
end
Model.LOOK.tiles.drawCast = function(self, cb, h, showIcon) self:CastTiles(cb, h, showIcon) end

-- While a cast covers the name tile, the name (and a level on it, and the tapped tag) step aside. Uncovered, the
-- name and the tag take the tapped state again (a tapped mob's name stays dimmed).
function P:CoverName(cb)
  local b = cb and self.buttons[cb.def.id]
  if not b then return end
  local covered = cb.attached == "name" and cb:IsShown()
  local a = covered and 0 or 1
  if covered or b.preview then
    b.name:SetAlpha(a)
    b.tag:SetAlpha(a)
  else
    self:TappedAlpha(b)
  end
  if b.level and self:TilesLevel(b.def) == "name" then b.level:SetAlpha(a) end
end

U.Shared.castOn = castOn

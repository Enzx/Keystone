-- Keystone unit frames: buffs and debuffs of player, target and focus, and a short debuff row on each party
-- member (docs/UNITFRAMES.md §3.3).
--
-- The game draws them: each row is one of the client's aura containers. While aura restrictions are on (combat,
-- among others) addon code can't read auras at all, but a container still shows them, with their icons, stacks,
-- timers, dispel colors and tooltips. Keystone picks the filters, sizes and placement, and builds the parts of
-- each icon when the container makes it.
--
-- Each frame's auras sit in a panel of their own (placed in the mover; its size says how many icons fit): a buff
-- row and a debuff row, each with your own auras first (optionally bigger) and then everybody else's. Debuffs
-- lead on enemies. Once a container lays out auras its size is secret: the only thing anchored to one is the
-- other row. Icons already made can't be restyled while auras are secret, so a restyle then waits until they
-- aren't.
local _, U = ...
local Model = U.Model
local P = U.Plugin

local isSecret = issecretvalue or function() return false end
local AURA, GAP = Model.AURA_ICON, Model.AURA_GAP
local CROP = 0.08
local EDGE = 2           -- the dark edge (and the dispel color on debuffs) around an icon, in icon units
local COUNTDOWN_FROM = 60 -- time left shows in the last minute
local KINDS = { "buffs", "debuffs" }
local GROUPS = { "mine", "other" }
local FILTER_OF = { buffs = "HELPFUL", debuffs = "HARMFUL" }
local AURA_KEY = { player = "auraPlayer", target = "auraTarget", focus = "auraFocus" }
P.AURA_KEY = AURA_KEY

-- Sample icons for the mover.
local SAMPLES = {
  buffs = { "Interface\\Icons\\Spell_Holy_WordFortitude", "Interface\\Icons\\Spell_Nature_Regeneration",
            "Interface\\Icons\\Spell_Holy_MagicalSentry", "Interface\\Icons\\Spell_Nature_Rejuvenation" },
  debuffs = { "Interface\\Icons\\Spell_Shadow_ShadowWordPain", "Interface\\Icons\\Ability_Warrior_Sunder",
              "Interface\\Icons\\Spell_Shadow_CurseOfTounges" },
}

local function truthy(v)
  if isSecret(v) then return false end
  return v and true or false
end

local function aurasSecret()
  if C_Secrets and C_Secrets.ShouldAurasBeSecret then return truthy(C_Secrets.ShouldAurasBeSecret()) end
  return false
end

local function eventValid(ev)
  if C_EventUtils and C_EventUtils.IsEventValid then return C_EventUtils.IsEventValid(ev) end
  return false
end

-- Time left: whole seconds, tenths in the last one; shown only for the last minute (a step curve on its color).
local formatter, countdownCurve
local function countdownOptions()
  if formatter == nil then
    formatter = false
    if C_StringUtil and C_StringUtil.CreateNumericRuleFormatter and Enum.NumericRuleFormatRounding then
      local ok, f = pcall(C_StringUtil.CreateNumericRuleFormatter)
      if ok and f then
        local down = Enum.NumericRuleFormatRounding.Down
        f:SetBreakpoints({
          { threshold = 0, format = "%.1f", step = 0.1, rounding = down },
          { threshold = 1, format = "%d", step = 1, rounding = down },
        })
        formatter = f
      end
    end
  end
  if countdownCurve == nil then
    countdownCurve = false
    if C_CurveUtil and C_CurveUtil.CreateColorCurve and Enum.LuaCurveType then
      local r, g, b = P.ctx:Theme():Hud("value")
      local c = C_CurveUtil.CreateColorCurve()
      c:SetType(Enum.LuaCurveType.Step)
      c:AddPoint(0, CreateColor(r, g, b, 1))
      c:AddPoint(COUNTDOWN_FROM, CreateColor(r, g, b, 0))
      countdownCurve = c
    end
  end
  local opts = {}
  if formatter then opts.textFormatter = formatter end
  if countdownCurve and Enum.DurationTextBindingProperty then
    opts.textColor = { curve = countdownCurve, property = Enum.DurationTextBindingProperty.RemainingDuration }
  end
  return opts
end

-- Icons ------------------------------------------------------------------------------------------------------
-- Sizes, swipe and time left of one icon. Only while auras aren't secret (see RestyleAuras).
function P:StyleAuraButton(button, style)
  button:SetSize(style.size, style.size)
  -- The edge in the look's color (debuffs draw their dispel color over it).
  if button.Edge and style.edge then button.Edge:SetColorTexture(unpack(style.edge)) end
  local cd = button.Cooldown
  button.CooldownHolder:SetAlpha(style.swipe and 1 or 0)
  cd:SetDrawSwipe(style.swipe and true or false)
  local Theme = self.ctx:Theme()
  local npath, _, flags = Theme:Font("number")
  flags = (flags and flags ~= "") and flags or "OUTLINE"
  local scale = style.size / AURA
  Theme:SetFont(button.Count, npath, math.floor(13 * scale + 0.5), flags)
  Theme:SetFont(button.Countdown, npath, math.floor(12 * scale + 0.5), flags)
  if style.countdown then
    button:SetDurationText(button.Countdown, countdownOptions())
    button.CountdownHolder:SetAlpha(1)
  else
    button:ClearDurationText()
    button.CountdownHolder:SetAlpha(0)
  end
end

-- Runs once per icon as the container makes it, before the game locks the icon away from addon code.
local function initButton(button, kind, style, a)
  button.Edge = button:CreateTexture(nil, "BACKGROUND")
  button.Edge:SetAllPoints()
  button.Edge:SetColorTexture(0, 0, 0, 0.9)
  button.Icon = button:CreateTexture(nil, "ARTWORK")
  button.Icon:SetPoint("TOPLEFT", EDGE, -EDGE)
  button.Icon:SetPoint("BOTTOMRIGHT", -EDGE, EDGE)
  button.Icon:SetTexCoord(CROP, 1 - CROP, CROP, 1 - CROP)
  if kind == "debuffs" then
    -- The game colors this edge by the debuff's type (magic, curse, disease, poison, or none).
    button.Dispel = button:CreateTexture(nil, "BORDER")
    button.Dispel:SetAllPoints()
    button.Dispel:SetTexture("Interface\\Buttons\\WHITE8X8")
    button.Dispel:Hide()
    button:AddDispelTypeTexture(button.Dispel, {
      showWhenHarmful = true,
      showWithoutDispelType = true,
      style = Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset,
    })
  end

  button.CooldownHolder = CreateFrame("Frame", nil, button)
  button.CooldownHolder:SetAllPoints(button.Icon)
  local cd = CreateFrame("Cooldown", nil, button.CooldownHolder, "CooldownFrameTemplate")
  cd:SetAllPoints()
  cd:SetReverse(true)
  cd:SetDrawEdge(false)
  cd:SetDrawBling(false)
  cd:SetHideCountdownNumbers(true)
  cd.noCooldownCount, cd.noOCC = true, true -- cooldown text addons: Keystone shows its own time left
  button.Cooldown = cd

  local level = cd:GetFrameLevel() + 1
  button.TextHolder = CreateFrame("Frame", nil, button)
  button.TextHolder:SetAllPoints()
  button.TextHolder:SetFrameLevel(level)
  button.Count = button.TextHolder:CreateFontString(nil, "OVERLAY")
  button.Count:SetPoint("BOTTOMRIGHT", -1, 2)
  button.Count:SetJustifyH("RIGHT")
  button.CountdownHolder = CreateFrame("Frame", nil, button)
  button.CountdownHolder:SetAllPoints()
  button.CountdownHolder:SetFrameLevel(level)
  button.Countdown = button.CountdownHolder:CreateFontString(nil, "OVERLAY")
  button.Countdown:SetPoint("TOP", 0, -2)
  -- Fonts before the container sees the texts: it sets the stack count as soon as it has the font string.
  local npath, _, flags = P.ctx:Theme():Font("number")
  flags = (flags and flags ~= "") and flags or "OUTLINE"
  button.Count:SetFont(npath, 13, flags)
  button.Countdown:SetFont(npath, 12, flags)

  button:SetIcon(button.Icon)
  button:SetApplicationCount(button.Count)
  button:SetDurationCooldown(cd)
  if kind == "buffs" and a.def.id == "player" then button:SetCancelAuraButtons("RightButtonUp") end
  button:SetTooltipAnchorPoint(a.def.id == "target" and "ANCHOR_TOPRIGHT" or "ANCHOR_TOPLEFT")
  P:StyleAuraButton(button, style)
end

-- Rows -------------------------------------------------------------------------------------------------------
function P:BuildAuras(def, f)
  if self.aurasUnsupported then return end
  local a = { def = def, unit = def.unit, panel = f, style = { buffs = {}, debuffs = {} }, hostile = false,
              outOfSight = false, count = { buffs = 0, debuffs = 0 } }
  for _, kind in ipairs(KINDS) do
    local ok, c = pcall(CreateFrame, "AuraContainer", nil, f, "CustomAuraContainerTemplate, DisableUntrustedLayoutScriptsTemplate")
    if not ok or not c then
      self.ctx:Log("WARN", "aura rows aren't available on this client: " .. tostring(c))
      self.ctx:Feedback("toast", { text = "Unit Frames: auras unavailable", sub = "See /ks diag", kind = "warning", priority = "low" })
      self.aurasUnsupported = true
      return
    end
    for i, group in ipairs(GROUPS) do
      local style = { size = AURA }
      a.style[kind][group] = style
      local added, err = pcall(c.AddAuraGroup, c, group, FILTER_OF[kind], {
        templateNames = { "KeystoneUnitAuraTemplate" },
        initializeFrame = function(button)
          local ok, err = pcall(initButton, button, kind, style, a)
          if not ok and not a.initError then
            a.initError = tostring(err)
            P.ctx:Log("WARN", "aura icon setup failed (" .. def.id .. " " .. kind .. "): " .. a.initError)
          end
        end,
        layout = { elementSpacing = GAP, lineSpacing = GAP, layoutIndex = i },
      })
      if not added then
        self.ctx:Log("WARN", "aura rows couldn't be set up: " .. tostring(err))
        self.ctx:Feedback("toast", { text = "Unit Frames: auras unavailable", sub = "See /ks diag", kind = "warning", priority = "low" })
        self.aurasUnsupported = true
        return
      end
    end
    c:SetEnabled(false)
    a[kind] = c
  end

  -- Samples for the mover, so the rows can be placed with nothing targeted.
  a.samples = CreateFrame("Frame", nil, f)
  a.samples:SetAllPoints()
  a.samples:Hide()
  a.samples.list = {}
  for _, kind in ipairs(KINDS) do
    for _, path in ipairs(SAMPLES[kind]) do
      local s = a.samples:CreateTexture(nil, "ARTWORK")
      s:SetTexture(path)
      s:SetTexCoord(CROP, 1 - CROP, CROP, 1 - CROP)
      s.kind = kind
      s.edge = a.samples:CreateTexture(nil, "BACKGROUND")
      s.edge:SetPoint("TOPLEFT", s, "TOPLEFT", -1, 1)
      s.edge:SetPoint("BOTTOMRIGHT", s, "BOTTOMRIGHT", 1, -1)
      a.samples.list[#a.samples.list + 1] = s
    end
  end

  self.auras[def.id] = a
  self:ConfigureAuras(a)
  self:AuraUnit(def.id)
end

-- A one-line state of a frame's aura rows for the Diagnostics tab (logged once a session, at the first unit).
local function show(v)
  if isSecret(v) then return "secret" end
  if type(v) == "number" then return ("%.1f"):format(v) end
  return tostring(v)
end
local function ask(obj, method, ...)
  if not obj or not obj[method] then return "n/a" end
  local ok, v = pcall(obj[method], obj, ...)
  if not ok then return "err" end
  return show(v)
end

function P:AuraReport(id)
  local a = self.auras[id]
  if not a then
    return ("auras %s: not built (unsupported=%s, on=%s)"):format(id, tostring(self.aurasUnsupported), tostring(self:AurasOn(id)))
  end
  local f = a.panel
  local parts = {
    ("auras %s: on=%s unit=%s exists=%s hostile=%s oos=%s budget=%s/%s"):format(id, tostring(self:AurasOn(id)), a.unit,
      show(UnitExists(a.unit)), tostring(a.hostile), tostring(a.outOfSight), tostring(a.count.buffs), tostring(a.count.debuffs)),
    ("panel shown=%s visible=%s alpha=%s size=%sx%s left=%s bottom=%s"):format(ask(f, "IsShown"), ask(f, "IsVisible"),
      ask(f, "GetAlpha"), ask(f, "GetWidth"), ask(f, "GetHeight"), ask(f, "GetLeft"), ask(f, "GetBottom")),
  }
  for _, kind in ipairs(KINDS) do
    local c = a[kind]
    parts[#parts + 1] = ("%s shown=%s visible=%s scale=%s mine=%s other=%s"):format(kind, ask(c, "IsShown"), ask(c, "IsVisible"),
      ask(c, "GetScale"), ask(c, "GetAuraGroupFrameCount", "mine"), ask(c, "GetAuraGroupFrameCount", "other"))
  end
  if a.initError then parts[#parts + 1] = "icon setup error: " .. a.initError end
  return table.concat(parts, " | ")
end

function P:AuraDiagnose(id)
  self.reported = self.reported or {}
  if self.reported[id] then return end
  if not truthy(UnitExists(id)) then return end
  self.reported[id] = true
  self.ctx:After(1, function() P.ctx:Log("INFO", P:AuraReport(id)) end)
end

function P:AurasOn(id)
  local ctx = self.ctx
  local key = AURA_KEY[id]
  return key ~= nil and ctx:Get(P.SHOW_KEY[id]) and ctx:Get(key) and ctx:Get("auraFilter") ~= "off" or false
end

-- Size, flow, filters and placement of a frame's rows. Out of combat (it rescales the containers).
function P:ConfigureAuras(a)
  if not a then return end
  local ctx = self.ctx
  local on = self:AurasOn(a.def.id) and not a.preview
  local w, h = a.panel:GetWidth(), a.panel:GetHeight()
  local size = ctx:Get("auraSize")
  local scale = size / AURA
  if not (w and w > 0 and h and h > 0) then -- not placed yet: the default size until the panel reports its own
    local d = Model.AuraDefault(a.def.id)
    w, h = d.w, d.h
  end
  a.count = Model.AuraGrid(w, h, size, GAP * scale)
  local up = ctx:Get("auraGrow") ~= "down"
  local Flow = AnchorUtil and AnchorUtil.FlowDirection
  for _, kind in ipairs(KINDS) do
    local c = a[kind]
    c:SetEnabled(on)
    if on then
      c:SetScale(scale)
      if AnchorUtil and AnchorUtil.FlowLayoutAxis then c:SetFlowLayoutAxis(AnchorUtil.FlowLayoutAxis.Horizontal) end
      c:SetFlowLayoutAnchorPoint(up and "BOTTOMLEFT" or "TOPLEFT")
      if Flow then c:SetFlowLayoutGrowthDirection(Flow.Right, up and Flow.Up or Flow.Down) end
      c:SetFlowLayoutMaximumLineSize(w / scale)
    end
    for group, style in pairs(a.style[kind]) do
      local big = group == "mine" and ctx:Get("auraBigMine")
      style.size = big and math.floor(AURA * Model.AURA_BIG + 0.5) or AURA
      style.swipe = ctx:Get("auraSwipe")
      style.countdown = ctx:Get("auraCountdown")
      style.edge = { Model.AuraEdge(self:Opt(a.def, "look")) }
    end
  end
  self:AuraFilters(a)
  self:ArrangeAuras(a)
  self:RestyleAuras(a)
  if a.preview then self:FillAuraSamples(a) end
end

function P:AuraFilters(a)
  local mode = self.ctx:Get("auraFilter")
  for _, kind in ipairs(KINDS) do
    local c = a[kind]
    for group, g in pairs(Model.AuraFilters(kind, mode, a.hostile, a.outOfSight, a.count[kind] or 0)) do
      c:SetAuraGroupFilterString(group, g.filter)
      c:SetAuraGroupMaxFrameCount(group, g.count)
    end
  end
end

-- The first row sits on the panel's edge the rows grow away from; the second follows it. An empty row has no
-- size, so the other simply takes its place.
function P:ArrangeAuras(a)
  local up = self.ctx:Get("auraGrow") ~= "down"
  local first, second = a.buffs, a.debuffs
  if a.hostile then first, second = second, first end
  local point = up and "BOTTOMLEFT" or "TOPLEFT"
  first:ClearAllPoints()
  first:SetPoint(point, a.panel, point, 0, 0)
  second:ClearAllPoints()
  second:SetPoint(point, first, up and "TOPLEFT" or "BOTTOMLEFT", 0, up and GAP or -GAP)
end

-- Icons are off limits while auras are secret: a restyle waits for the restriction to end.
function P:RestyleAuras(a)
  if aurasSecret() then
    self.restyleQueue[a] = true
    return
  end
  self.restyleQueue[a] = nil
  for _, kind in ipairs(KINDS) do
    local c = a[kind] -- party rows have debuffs only
    for group, style in pairs(c and a.style[kind] or {}) do
      for i = 1, c:GetAuraGroupFrameCount(group) do
        local button = c:GetAuraGroupFrame(group, i)
        if button and button.Cooldown then self:StyleAuraButton(button, style) end
      end
    end
  end
end

function P:RestyleWaiting()
  if aurasSecret() then return end
  for a in pairs(self.restyleQueue) do self:RestyleAuras(a) end
end

-- Points the rows at the frame's unit and refreshes them. Call it whenever the unit behind the token may have
-- changed (the containers follow UNIT_AURA by themselves, not target changes). Hostility and sight regroup them.
function P:AuraUnit(id)
  local pa = self.partyAuras[id]
  if pa then return self:PartyAuraUnit(pa) end
  local a = self.auras[id]
  if not a then
    if self:AurasOn(id) then self:AuraDiagnose(id) end
    return
  end
  if not self:AurasOn(id) or a.preview then return end
  local unit = a.unit
  local exists = truthy(UnitExists(unit))
  local hostile = exists and truthy(UnitCanAttack("player", unit)) or false
  local visible = exists and UnitIsVisible(unit)
  local outOfSight = exists and not isSecret(visible) and not visible or false
  if hostile ~= a.hostile or outOfSight ~= a.outOfSight then
    local flipped = hostile ~= a.hostile
    a.hostile, a.outOfSight = hostile, outOfSight
    self:AuraFilters(a)
    -- The game's aura containers are moved out of combat only, like their size (ConfigureAuras): in combat the
    -- new order waits for combat to end.
    if flipped then self.ctx:Secure(function() P:ArrangeAuras(a) end) end
  end
  for _, kind in ipairs(KINDS) do
    a[kind]:SetUnit(unit)
    a[kind]:UpdateAllAuras()
  end
  self:AuraDiagnose(id)
end

-- A unit going in or out of sight has no event: checked on the frames' ticker.
function P:AuraSight(id)
  local a = self.auras[id]
  if not a or a.preview or not self:AurasOn(id) then return end
  local unit = a.unit
  local visible = UnitIsVisible(unit)
  local outOfSight = truthy(UnitExists(unit)) and not isSecret(visible) and not visible or false
  if outOfSight ~= a.outOfSight then
    a.outOfSight = outOfSight
    self:AuraFilters(a)
  end
end

-- Mover samples ---------------------------------------------------------------------------------------------
function P:FillAuraSamples(a)
  local ctx, Theme = self.ctx, self.ctx:Theme()
  local size = ctx:Get("auraSize")
  local w = a.panel:GetWidth() or 0
  local perLine = math.max(1, math.floor((w + GAP) / (size + GAP)))
  local up = ctx:Get("auraGrow") ~= "down"
  local dr, dg, db = Theme:C("danger")
  local i = 0
  local lastKind
  for _, s in ipairs(a.samples.list) do
    if lastKind and s.kind ~= lastKind then i = math.ceil(i / perLine) * perLine end -- debuffs start a new line
    lastKind = s.kind
    local col, line = i % perLine, math.floor(i / perLine)
    local x, y = col * (size + GAP), line * (size + GAP)
    s:ClearAllPoints()
    s:SetSize(size - 2, size - 2)
    if up then s:SetPoint("BOTTOMLEFT", a.panel, "BOTTOMLEFT", x + 1, y + 1)
    else s:SetPoint("TOPLEFT", a.panel, "TOPLEFT", x + 1, -(y + 1)) end
    if s.kind == "debuffs" then s.edge:SetColorTexture(dr, dg, db, 1) else s.edge:SetColorTexture(Model.AuraEdge(self:Opt(a.def, "look"))) end
    local fits = line < (a.count and a.count.lines or 2)
    s:SetShown(fits)
    s.edge:SetShown(fits)
    i = i + 1
  end
end

function P:AuraPreview(on)
  for id, a in pairs(self.auras) do
    if on and self:AurasOn(id) then
      a.preview = true
      for _, kind in ipairs(KINDS) do a[kind]:SetEnabled(false) end
      self:FillAuraSamples(a)
      a.samples:Show()
    elseif a.preview then
      a.preview = nil
      a.samples:Hide()
      self:ConfigureAuras(a)
      self:AuraUnit(id)
    end
  end
end

function P:AurasOff()
  for _, a in pairs(self.auras) do
    a.preview = nil
    a.samples:Hide()
    for _, kind in ipairs(KINDS) do a[kind]:SetEnabled(false) end
  end
  for _, a in pairs(self.partyAuras) do
    a.preview = nil
    a.samples:Hide()
    a.debuffs:SetEnabled(false)
  end
end

-- Party debuffs ------------------------------------------------------------------------------------------------
-- A short row beside each party member (to its right when the members are stacked, under it side by side): the
-- debuffs you can remove first, then the rest (or only the first kind). Built on the same containers and icons
-- as the rows above. The row sits in a frame that clips it to one line, since a container's size turns secret
-- once it lays out auras and nothing else can be anchored to its end.
local PARTY_GROUPS = { "dispel", "other" }

function P:PartyDebuffsOn()
  local ctx = self.ctx
  return ctx:Get("showParty") and ctx:Get("auraParty") and ctx:Get("auraFilter") ~= "off" or false
end

local function partyAurasFail(err)
  P.ctx:Log("WARN", "party debuff rows couldn't be set up: " .. tostring(err))
  P.ctx:Feedback("toast", { text = "Unit Frames: auras unavailable", sub = "See /ks diag", kind = "warning", priority = "low" })
  P.aurasUnsupported = true
end

-- Out of combat (it creates frames on a secure button).
function P:BuildPartyDebuffs(b)
  if self.aurasUnsupported or self.partyAuras[b.def.id] then return end
  local clip = CreateFrame("Frame", nil, b)
  clip:SetClipsChildren(true)
  clip:SetFrameLevel(b:GetFrameLevel() + 6)
  local a = { party = true, def = b.def, unit = b.unit, button = b, panel = clip, style = { debuffs = {} },
              outOfSight = false, count = { debuffs = Model.PARTY_DEBUFFS } }
  local ok, c = pcall(CreateFrame, "AuraContainer", nil, clip, "CustomAuraContainerTemplate, DisableUntrustedLayoutScriptsTemplate")
  if not ok or not c then partyAurasFail(c) return end
  for i, group in ipairs(PARTY_GROUPS) do
    local style = { size = AURA }
    a.style.debuffs[group] = style
    local added, err = pcall(c.AddAuraGroup, c, group, "HARMFUL", {
      templateNames = { "KeystoneUnitAuraTemplate" },
      initializeFrame = function(button)
        local done, why = pcall(initButton, button, "debuffs", style, a)
        if not done and not a.initError then
          a.initError = tostring(why)
          P.ctx:Log("WARN", "aura icon setup failed (" .. b.def.id .. " debuffs): " .. a.initError)
        end
      end,
      layout = { elementSpacing = GAP, lineSpacing = GAP, layoutIndex = i },
    })
    if not added then partyAurasFail(err) return end
  end
  c:SetEnabled(false)
  c:SetPoint("TOPLEFT", clip, "TOPLEFT", 0, 0)
  a.debuffs = c

  -- Samples for the test party.
  a.samples = CreateFrame("Frame", nil, clip)
  a.samples:SetAllPoints()
  a.samples:Hide()
  a.samples.list = {}
  for i = 1, Model.PARTY_DEBUFFS do
    local s = a.samples:CreateTexture(nil, "ARTWORK")
    s:SetTexCoord(CROP, 1 - CROP, CROP, 1 - CROP)
    s.edge = a.samples:CreateTexture(nil, "BACKGROUND")
    s.edge:SetPoint("TOPLEFT", s, "TOPLEFT", -1, 1)
    s.edge:SetPoint("BOTTOMRIGHT", s, "BOTTOMRIGHT", 1, -1)
    a.samples.list[i] = s
  end
  self.partyAuras[b.def.id] = a
end

-- Builds the rows when they're on and refreshes them all. Out of combat.
function P:ApplyPartyDebuffs()
  if self:PartyDebuffsOn() then
    for _, b in ipairs(self.partyList or {}) do self:BuildPartyDebuffs(b) end
  end
  for _, a in pairs(self.partyAuras) do
    self:ConfigurePartyDebuffs(a)
    self:PartyAuraUnit(a)
  end
end

-- Size, place, flow and filters of one member's row. Out of combat (it rescales the container).
function P:ConfigurePartyDebuffs(a)
  if not a then return end
  local ctx, b, clip, c = self.ctx, a.button, a.panel, a.debuffs
  local on = self:PartyDebuffsOn() and b.enabled and not a.preview
  local size = ctx:Get("auraSize")
  local scale = size / AURA
  local width = Model.PartyDebuffWidth(Model.PARTY_DEBUFFS, size, GAP * scale)
  clip:ClearAllPoints()
  clip:SetSize(width, size)
  -- Next to the member's whole slot, so its target and pet frames stay clear.
  local cell = b.cell or b
  if ctx:Get("partyLayout") == "horizontal" then clip:SetPoint("TOPLEFT", cell, "BOTTOMLEFT", 0, -3)
  else clip:SetPoint("LEFT", cell, "RIGHT", 4, 0) end
  c:SetEnabled(on)
  if on then
    c:SetScale(scale)
    if AnchorUtil and AnchorUtil.FlowLayoutAxis then c:SetFlowLayoutAxis(AnchorUtil.FlowLayoutAxis.Horizontal) end
    c:SetFlowLayoutAnchorPoint("TOPLEFT")
    local Flow = AnchorUtil and AnchorUtil.FlowDirection
    if Flow then c:SetFlowLayoutGrowthDirection(Flow.Right, Flow.Down) end
    c:SetFlowLayoutMaximumLineSize(width / scale)
  end
  for _, style in pairs(a.style.debuffs) do
    style.size = AURA
    style.swipe = ctx:Get("auraSwipe")
    style.countdown = ctx:Get("auraCountdown")
    style.edge = { Model.AuraEdge(self:Opt(a.def, "look")) }
  end
  self:PartyDebuffFilters(a)
  self:RestyleAuras(a)
  if a.preview then self:FillPartyDebuffSamples(a) end
end

function P:PartyDebuffFilters(a)
  local groups = Model.PartyDebuffFilters(self.ctx:Get("auraPartyDispel"), a.outOfSight, a.count.debuffs)
  for group, g in pairs(groups) do
    a.debuffs:SetAuraGroupFilterString(group, g.filter)
    a.debuffs:SetAuraGroupMaxFrameCount(group, g.count)
  end
end

-- Points the row at the member's unit and refreshes it (the unit behind party1..4 changes with the roster).
function P:PartyAuraUnit(a)
  if not a or a.preview or not a.button.enabled or not self:PartyDebuffsOn() then return end
  local unit = a.unit
  local visible = UnitIsVisible(unit)
  local outOfSight = truthy(UnitExists(unit)) and not isSecret(visible) and not visible or false
  if outOfSight ~= a.outOfSight then
    a.outOfSight = outOfSight
    self:PartyDebuffFilters(a)
  end
  a.debuffs:SetUnit(unit)
  a.debuffs:UpdateAllAuras()
end

-- Going in or out of sight has no event: checked on the frames' ticker.
function P:PartyAuraSight(a)
  if a.preview or not a.button.enabled or not self:PartyDebuffsOn() then return end
  local unit = a.unit
  local visible = UnitIsVisible(unit)
  local outOfSight = truthy(UnitExists(unit)) and not isSecret(visible) and not visible or false
  if outOfSight ~= a.outOfSight then
    a.outOfSight = outOfSight
    self:PartyDebuffFilters(a)
  end
end

-- The test party's debuffs, with their dispel type's color on the edge ("Only dispellable" drops the untyped).
function P:FillPartyDebuffSamples(a)
  local ctx = self.ctx
  local m = self:TestMember(a.button)
  local only = ctx:Get("auraPartyDispel")
  local size = ctx:Get("auraSize")
  for _, s in ipairs(a.samples.list) do
    s:Hide()
    s.edge:Hide()
  end
  local i = 0
  for _, d in ipairs(m and m.debuffs or {}) do
    local s = a.samples.list[i + 1]
    if not s then break end
    if not only or d.type ~= "none" then
      i = i + 1
      s:SetTexture(d.icon)
      s:ClearAllPoints()
      s:SetSize(size - 2, size - 2)
      s:SetPoint("TOPLEFT", a.panel, "TOPLEFT", (i - 1) * (size + GAP) + 1, -1)
      local c = DebuffTypeColor and DebuffTypeColor[d.type]
      if c then s.edge:SetColorTexture(c.r, c.g, c.b, 1)
      else
        local f = Model.DISPEL_COLORS[d.type] or Model.DISPEL_COLORS.none
        s.edge:SetColorTexture(f[1], f[2], f[3], 1)
      end
      s:Show()
      s.edge:Show()
    end
  end
end

function P:PartyDebuffPreview(on)
  for _, a in pairs(self.partyAuras) do
    if on and a.button.preview and self:PartyDebuffsOn() then
      a.preview = true
      a.debuffs:SetEnabled(false)
      self:FillPartyDebuffSamples(a)
      a.samples:Show()
    elseif a.preview then
      a.preview = nil
      a.samples:Hide()
      self:ConfigurePartyDebuffs(a)
      self:PartyAuraUnit(a)
    end
  end
end

function P:RegisterAuraEvents(ctx)
  ctx:RegisterEvent("PLAYER_REGEN_ENABLED", function() P:RestyleWaiting() end)
  if eventValid("ADDON_RESTRICTION_STATE_CHANGED") then
    ctx:RegisterEvent("ADDON_RESTRICTION_STATE_CHANGED", function() P:RestyleWaiting() end)
  end
end

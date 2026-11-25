-- Keystone plugin: unit frames for single units (player, target, target of target, focus, focus target, pet),
-- built on the design language (docs/DESIGN-LANGUAGE.md) and the proposal in docs/UNITFRAMES.md.
--
-- Each frame is a secure unit button inside a Keystone panel, so it is placed, resized and docked in the
-- mover (/ks move), where it shows sample values. The game may hand back health, power and other unit data
-- as "secret" values: those go straight to the widgets (bars, font strings, colors) and are never compared or
-- used in arithmetic here; texts that would need arithmetic fall back to the game's own percent or a dash.
--
-- This file: turning the frames on and off, the events, enable and disable, and setting changes; the other
-- parts are in the files listed in Keystone_UnitFrames.toc.
local _, U = ...
local Model, P = U.Model, U.Plugin
local SHOW_KEY = U.Shared.SHOW_KEY
local CAST_KEY = U.Shared.CAST_KEY
local spellNames = U.Shared.spellNames

-- Frames on and off -----------------------------------------------------------------------------------------
function P:Visibility()
  local ctx = self.ctx
  return ctx:Get("visibility"), { idleAlpha = ctx:Get("idleAlpha"), delay = 4 }
end

-- Creates the panels of the frames that are on, and hides or shows the rest. Out of combat (secure frames).
function P:ApplyFrames()
  local ctx = self.ctx
  local rules, fade = self:Visibility()
  for _, def in ipairs(Model.FRAMES) do
    local on = ctx:Get(SHOW_KEY[def.id])
    local pid = Model.PanelId(def.id)
    -- Asked again on every pass: a panel made in an earlier session joins this one (Layout re-binds it).
    if on then
      self.made[pid] = true
      ctx:Panel(pid, {
        title = def.title, chrome = false, secure = true, resizable = true,
        minSize = { 60, 14 }, maxSize = { 600, 160 }, default = def.default,
        visibility = rules, fade = fade,
        build = function(f) if not P.buttons[def.id] then P:BuildFrame(def, f, ctx) end end,
        onResize = function() P:LayoutFrame(P.buttons[def.id]) P:UpdateFrame(P.buttons[def.id]) end,
        size = function() return P:FrameSize(def) end,
        onSized = function(w) P:FrameSized(def, w) end,
        onMoverClick = function() P:OpenFrameSettings(def.id) end,
      })
    end
    local b = self.buttons[def.id]
    if self.made[pid] then
      ctx:SetPanelHidden(pid, not on)
      if b then
        b.enabled = on and true or false
        if on then
          if not b.preview then RegisterUnitWatch(b) end
          self:ApplyLook(b)
        else
          -- No preview left behind: the mover's end skips frames that are off, so it would keep the unit watch off.
          UnregisterUnitWatch(b)
          b.preview = nil
          b:Hide()
        end
      end
    end
    if def.cast then
      local cid = Model.CastPanelId(def.id)
      local castWanted = on and ctx:Get(CAST_KEY[def.id])
      if castWanted then
        self.made[cid] = true
        ctx:Panel(cid, {
          title = def.title .. " cast bar", chrome = false, resizable = true,
          minSize = { 60, 8 }, maxSize = { 600, 40 }, default = Model.CastDefault(def.id),
          build = function(f) if not P.casts[def.id] then P:BuildCast(def, f, ctx) end end,
          onResize = function() if P.casts[def.id] and not P.casts[def.id].attached then P:LayoutCast(P.casts[def.id]) end end,
          onMoverClick = function() P:OpenFrameSettings(def.id, "cast") end,
        })
      end
      if self.made[cid] then
        -- The panel shows only when the cast bar is in a panel of its own; otherwise it rides on the frame.
        ctx:SetPanelHidden(cid, not castWanted or self:Opt(def, "castPos") ~= "panel")
        self:PlaceCast(def.id)
        self:CastCheck(self.casts[def.id])
      end
    end
    if def.big then
      local aid = Model.AuraPanelId(def.id)
      local aurasWanted = self:AurasOn(def.id)
      if aurasWanted then
        self.made[aid] = true
        ctx:Panel(aid, {
          title = def.title .. " auras", chrome = false, secure = true, resizable = true,
          minSize = { 40, 14 }, maxSize = { 600, 200 }, default = Model.AuraDefault(def.id),
          visibility = rules, fade = fade,
          build = function(f) if not P.auras[def.id] then P:BuildAuras(def, f) end end,
          onResize = function() ctx:Secure(function() P:ConfigureAuras(P.auras[def.id]) end) end,
          onMoverClick = function() P:OpenFrameSettings(def.id) end,
        })
      end
      if self.made[aid] then
        ctx:SetPanelHidden(aid, not aurasWanted)
        self:ConfigureAuras(self.auras[def.id])
        self:AuraUnit(def.id)
      end
    end
  end
  self:ApplyParty()
  self:ApplyVisibility()
  self:ApplyBlizzard()
  self:RefitAll()
end

function P:ApplyVisibility()
  local ctx = self.ctx
  local rules, fade = self:Visibility()
  for _, def in ipairs(Model.FRAMES) do
    if self.made[Model.PanelId(def.id)] and ctx:Get(SHOW_KEY[def.id]) then
      ctx:SetPanelVisibility(Model.PanelId(def.id), rules, fade)
    end
    if self.made[Model.AuraPanelId(def.id)] and self:AurasOn(def.id) then
      ctx:SetPanelVisibility(Model.AuraPanelId(def.id), rules, fade)
    end
  end
  if self.made[Model.PARTY_PANEL] and ctx:Get("showParty") then
    ctx:SetPanelVisibility(Model.PARTY_PANEL, rules, fade)
  end
end

-- Events --------------------------------------------------------------------------------------------------------
local BASE_UNITS = { "player", "target", "focus", "pet", "party1", "party2", "party3", "party4",
  "partypet1", "partypet2", "partypet3", "partypet4" }

function P:RegisterEvents(ctx)
  -- Your own frame events (the base list) also reach your slot in the party frames.
  local function each(event, fn, units)
    local base = units == nil
    for _, unit in ipairs(units or BASE_UNITS) do
      ctx:RegisterUnitEvent(event, unit, function(_, u)
        fn(P.buttons[u] or P.buttons[unit], u)
        if base and unit == "player" and P.buttons.partyplayer then fn(P.buttons.partyplayer, u) end
      end)
    end
  end
  each("UNIT_HEALTH", function(b) P:UpdateHealth(b) end)
  each("UNIT_MAXHEALTH", function(b) P:UpdateHealth(b) end)
  each("UNIT_POWER_UPDATE", function(b) P:UpdatePower(b) end)
  each("UNIT_POWER_FREQUENT", function(b) P:UpdatePower(b) end, { "player" })
  each("UNIT_MAXPOWER", function(b) P:UpdatePower(b) end)
  each("UNIT_DISPLAYPOWER", function(b) P:UpdatePower(b) end)
  each("UNIT_NAME_UPDATE", function(b) P:UpdateInfo(b) end)
  each("UNIT_LEVEL", function(b) P:UpdateInfo(b) end)
  each("UNIT_CLASSIFICATION_CHANGED", function(b) P:UpdateInfo(b) end)
  for _, ev in ipairs({ "UNIT_FACTION", "UNIT_FLAGS", "UNIT_CONNECTION" }) do
    each(ev, function(b)
      P:UpdateColors(b) P:UpdateHealth(b) P:UpdateFaction(b) P:UpdateCombat(b)
      if b then P:AuraUnit(b.def.id) end
    end)
  end
  each("UNIT_HEAL_PREDICTION", function(b) P:UpdateHeals(b) end)
  for _, ev in ipairs({ "UNIT_ABSORB_AMOUNT_CHANGED", "UNIT_HEAL_ABSORB_AMOUNT_CHANGED" }) do
    if C_EventUtils and C_EventUtils.IsEventValid and C_EventUtils.IsEventValid(ev) then
      each(ev, function(b) P:UpdateAbsorbs(b) end)
    end
  end
  each("UNIT_PORTRAIT_UPDATE", function(b) P:UpdatePortrait(b) end)
  each("UNIT_MODEL_CHANGED", function(b) P:UpdatePortrait(b) end)
  each("UNIT_TARGET", function(_, u)
    P:UpdateUnit(u == "target" and "targettarget" or "focustarget")
  end, { "target", "focus" })
  each("UNIT_HAPPINESS", function(b) P:UpdateHappiness(b) end, { "pet" })
  each("UNIT_POWER_UPDATE", function() P:UpdateCombo(P.buttons.target) end, { "player" })

  -- Cast bars.
  -- The cost of your own casts on your power bar (channels pay theirs as they start, so they have none pending).
  ctx:RegisterUnitEvent("UNIT_SPELLCAST_START", "player", function(_, _, guid, spellId) P:CostStart(guid, spellId) end)
  ctx:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player", function(_, _, guid) P:CostEnd(guid, true) end)
  for _, ev in ipairs({ "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_FAILED",
                        "UNIT_SPELLCAST_FAILED_QUIET", "UNIT_SPELLCAST_CHANNEL_STOP" }) do
    if ev ~= "UNIT_SPELLCAST_FAILED_QUIET" or (C_EventUtils and C_EventUtils.IsEventValid and C_EventUtils.IsEventValid(ev)) then
      ctx:RegisterUnitEvent(ev, "player", function(_, _, guid) P:CostEnd(guid, false, ev == "UNIT_SPELLCAST_CHANNEL_STOP") end)
    end
  end
  for _, unit in ipairs({ "player", "target", "focus" }) do
    local function check() P:CastCheck(P.casts[unit], true) end
    -- A channel's GUID isn't kept: its stop is taken as it comes.
    ctx:RegisterUnitEvent("UNIT_SPELLCAST_START", unit, function(_, _, guid) P:CastCheck(P.casts[unit], false, guid) end)
    ctx:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", unit, function() P:CastCheck(P.casts[unit]) end)
    for _, ev in ipairs({ "UNIT_SPELLCAST_DELAYED", "UNIT_SPELLCAST_CHANNEL_UPDATE", "UNIT_SPELLCAST_INTERRUPTIBLE",
                          "UNIT_SPELLCAST_NOT_INTERRUPTIBLE" }) do
      ctx:RegisterUnitEvent(ev, unit, check)
    end
    for _, ev in ipairs({ "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_CHANNEL_STOP", "UNIT_SPELLCAST_FAILED" }) do
      ctx:RegisterUnitEvent(ev, unit, function(_, _, guid) P:CastEnded(P.casts[unit], guid) end)
    end
    ctx:RegisterUnitEvent("UNIT_SPELLCAST_INTERRUPTED", unit, function(_, _, guid) P:CastEnded(P.casts[unit], guid, true) end)
  end

  ctx:RegisterEvent("PLAYER_TARGET_CHANGED", function()
    P:UpdateUnit("target")
    P:UpdateUnit("targettarget")
    P:CastCheck(P.casts.target)
    P:AuraUnit("target")
  end)
  ctx:RegisterEvent("PLAYER_FOCUS_CHANGED", function()
    P:UpdateUnit("focus")
    P:UpdateUnit("focustarget")
    P:CastCheck(P.casts.focus)
    P:AuraUnit("focus")
  end)
  ctx:RegisterUnitEvent("UNIT_PET", "player", function() ctx:After(0.1, function() P:UpdateUnit("pet") end) end)
  -- Party members' pets and targets (the unit watch shows and hides those frames by itself).
  for i = 1, 4 do
    ctx:RegisterUnitEvent("UNIT_PET", "party" .. i, function()
      ctx:After(0.1, function() P:UpdateUnit("partypet" .. i) end)
    end)
    ctx:RegisterUnitEvent("UNIT_TARGET", "party" .. i, function() P:UpdateUnit("party" .. i .. "target") end)
  end
  ctx:RegisterEvent("PET_UI_UPDATE", function() P:UpdateHappiness(P.buttons.pet) end)
  -- Not on every client (this one reports combo points as player power, heard above).
  if C_EventUtils and C_EventUtils.IsEventValid and C_EventUtils.IsEventValid("PLAYER_COMBO_POINTS") then
    ctx:RegisterEvent("PLAYER_COMBO_POINTS", function() P:UpdateCombo(P.buttons.target) end)
  end
  ctx:RegisterEvent("RAID_TARGET_UPDATE", function() for _, b in pairs(P.buttons) do P:UpdateIcons(b) end end)
  if C_EventUtils and C_EventUtils.IsEventValid and C_EventUtils.IsEventValid("PLAYER_ROLES_ASSIGNED") then
    ctx:RegisterEvent("PLAYER_ROLES_ASSIGNED", function() for _, b in pairs(P.buttons) do P:UpdateRole(b) end end, { coalesce = 0.2 })
  end
  for _, ev in ipairs({ "GROUP_ROSTER_UPDATE", "PARTY_LEADER_CHANGED" }) do
    ctx:RegisterEvent(ev, function() for _, b in pairs(P.buttons) do P:UpdateIcons(b) end end, { coalesce = 0.2 })
  end
  -- Party members joining, leaving, moving up a slot, or going out of reach of the client and back.
  for _, ev in ipairs({ "GROUP_ROSTER_UPDATE", "PARTY_MEMBER_ENABLE", "PARTY_MEMBER_DISABLE" }) do
    if ev == "GROUP_ROSTER_UPDATE" or (C_EventUtils and C_EventUtils.IsEventValid and C_EventUtils.IsEventValid(ev)) then
      ctx:RegisterEvent(ev, function() P:UpdateParty() end, { coalesce = 0.1 })
    end
  end
  for _, ev in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_UPDATE_RESTING" }) do
    ctx:RegisterEvent(ev, function() P:UpdateIcons(P.buttons.player) end)
  end
  -- The test party is for setting up, not for a fight: it ends as combat starts (this event comes just before
  -- the lockdown; if it is too late, it ends when combat does).
  ctx:RegisterEvent("PLAYER_REGEN_DISABLED", function()
    if P.partyTest then
      P.partyTest = false
      ctx:Secure(function() P:SyncPartyPreview() end)
    end
  end)
  ctx:RegisterEvent("SPELLS_CHANGED", function() wipe(spellNames) end, { coalesce = 0.5 })
  ctx:RegisterEvent("PLAYER_ENTERING_WORLD", function()
    P:UpdateAll()
    for id in pairs(P.auras) do P:AuraUnit(id) end
  end)
  -- Your own death, release and resurrection.
  for _, ev in ipairs({ "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST" }) do
    ctx:RegisterEvent(ev, function() P:UpdateAll() end)
  end
  ctx:Listen("KS_MOVER_MODE", function(_, on)
    ctx:Secure(function()
      P.moverOn = on and true or false
      P:Preview(on)
      P:AuraPreview(on)
      P:SyncPartyPreview()
    end)
  end)

  -- Target of target and focus target get no events of their own: polled while shown.
  ctx:Ticker(0.2, function()
    P:UpdateUnit("targettarget", true)
    P:UpdateUnit("focustarget", true)
    for _, b in ipairs(P.partyMinis or {}) do
      if b.def.polled then P:UpdateFrame(b, true) end
    end
    P:AuraSight("target")
    P:AuraSight("focus")
    for _, a in pairs(P.partyAuras) do P:PartyAuraSight(a) end
    for _, b in pairs(P.buttons) do P:UpdateRange(b) end
  end)
  self:RegisterAuraEvents(ctx)
end

-- Lifecycle -------------------------------------------------------------------------------------------------------
function P:OnEnable(ctx)
  self:MigrateSettings(ctx)
  self.ctx = ctx
  self.buttons = self.buttons or {}
  self.casts = self.casts or {}
  self.made = self.made or {}
  self.auras = self.auras or {}
  self.partyAuras = self.partyAuras or {}
  self.restyleQueue = {}
  self:RegisterEvents(ctx)
  if self.fs then self:ListenFrameSettings() end
  ctx:Themed(nil, function()
    for _, b in pairs(P.buttons) do P:ApplyLook(b) end
    for _, cb in pairs(P.casts) do P:LayoutCast(cb) end
    for _, a in pairs(P.auras) do P:RestyleAuras(a) end
    for _, a in pairs(P.partyAuras) do P:RestyleAuras(a) end
  end)
  -- What other plugins can hang on these frames.
  ctx:Provide("unit.frames", {
    PowerBar = function(id)
      local b = P.buttons[id or "player"]
      return b and b.enabled and b.power or nil
    end,
  })
  -- Secure frames are made and changed only out of combat; a reload in combat shows them when it ends.
  ctx:Secure(function() P:ApplyFrames() P:UpdateAll() end)
end

function P:OnDisable(ctx)
  local function off()
    for _, b in pairs(P.buttons) do
      P:Unwatch(b)
      b.preview = nil
      b:Hide()
    end
    if P.partyHolder then UnregisterAttributeDriver(P.partyHolder, "state-visibility") end
    P.partyTest, P.partyPreviewOn, P.moverOn = false, false, false
    for _, cb in pairs(P.casts) do
      cb:SetScript("OnUpdate", nil)
      cb:Hide()
    end
    P:AurasOff()
    P:RestoreBlizzard()
  end
  -- Queued from OnDisable, so in combat it is kept through teardown and runs when combat ends.
  ctx:Secure(off)
end

-- Settings whose change re-applies the look to every frame: the options marked restyle (and the own ones) and
-- every size.
local LOOK_KEYS = Model.OptionFacts({ P.options, Model.SIZE_OPTS }).restyle

function P:OnSettingChanged(ctx, key)
  key = P.BaseKey(key) -- "player.look", "all-big.width": as the setting they stand for
  if key == "castPos" then
    ctx:Secure(function() P:ApplyFrames() end)
  end
  if LOOK_KEYS[key] then
    for _, b in pairs(self.buttons) do
      self:ApplyLook(b)
      if b.preview then self:FillPreview(b) end
    end
    for id, cb in pairs(self.casts) do
      if cb.attached then self:PlaceCast(id) else self:LayoutCast(cb) end
    end
    self:RefitAll()
    -- The aura icons' edge follows the look (restyled now, or once auras aren't secret).
    if key == "look" then
      ctx:Secure(function()
        for _, a in pairs(P.auras) do P:ConfigureAuras(a) end
        for _, a in pairs(P.partyAuras) do P:ConfigurePartyDebuffs(a) end
      end)
    end
  elseif key == "visibility" or key == "idleAlpha" then
    self:ApplyVisibility()
  elseif key == "rangeFade" or key == "rangeAlpha" then
    for _, b in pairs(self.buttons) do
      if b.preview then self:FillPreview(b) else self:UpdateRange(b) end
    end
  elseif key == "hideBlizzard" or key:find("^cast") or (key:find("^show") and key ~= "showTooltip")
      or key == "auraFilter" or key == "auraPlayer" or key == "auraTarget" or key == "auraFocus" or key == "auraParty"
      or key:find("^party") then
    ctx:Secure(function() P:ApplyFrames() P:UpdateAll() end)
  elseif key:find("^aura") then
    ctx:Secure(function()
      for _, a in pairs(P.auras) do P:ConfigureAuras(a) end
      for _, a in pairs(P.partyAuras) do P:ConfigurePartyDebuffs(a) P:PartyAuraUnit(a) end
    end)
  end
end

-- Mover and sizes ------------------------------------------------------------------------------------------------
-- Every frame panel takes its size from the frame's style again (after a size or look change). Out of combat.
function P:RefitAll()
  local ctx = self.ctx
  ctx:Secure(function()
    for _, def in ipairs(Model.FRAMES) do
      if P.made[Model.PanelId(def.id)] then ctx:RefitPanel(Model.PanelId(def.id)) end
    end
    if P.made[Model.PARTY_PANEL] then
      ctx:RefitPanel(Model.PARTY_PANEL)
      P:LayoutParty()
    end
    for _, def in ipairs(Model.FRAMES) do
      if def.cast then P:PlaceCast(def.id) end
    end
  end)
end

-- Keystone's mover, from the settings page's button.
function P:OpenMover()
  self.ctx:OpenMover()
  self.ctx:Feedback("toast", { text = "Click a frame for its settings", sub = "Sizes, layout, icons and cast bar", kind = "info", priority = "low" })
end

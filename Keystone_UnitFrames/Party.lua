-- Keystone unit frames: the party frames (members, their pets and targets), the test party, and the party in
-- the Tiles look.
local _, U = ...
local Model, P = U.Model, U.Plugin
local readable = U.Shared.readable
local GRAY = U.Shared.GRAY
local hexRGB = U.Shared.hexRGB
local classColor = U.Shared.classColor
local sampleClassColor = U.Shared.sampleClassColor
local TRAIL_DARK = U.Shared.TRAIL_DARK
local tintTrack = U.Shared.tintTrack
local healthPoints = U.Shared.healthPoints
local powerPoints = U.Shared.powerPoints
local levelColor = U.Shared.levelColor
local setRaidIcon = U.Shared.setRaidIcon

-- Party ---------------------------------------------------------------------------------------------------------
-- Party members are fixed secure unit buttons (party1..party4, optionally you first) in one panel: the game keeps
-- party units packed, so no group header is needed, and each button shows itself through its unit watch. A holder
-- between the panel and the buttons carries the "Hide in raid" driver: the panel belongs to the layout
-- (visibility rules, the mover), and a secure driver on it would fight them. Every change to the buttons, the
-- holder or their drivers runs out of combat (ctx:Secure); the drivers themselves keep working in combat.
function P:BuildParty(f, ctx)
  if self.partyHolder then return end
  local holder = CreateFrame("Frame", nil, f)
  holder:SetAllPoints(f)
  self.partyHolder = holder
  -- Live while the panel is resized in the mover (out of combat only: the members are secure).
  holder:SetScript("OnSizeChanged", function()
    if not InCombatLockdown() then P:LayoutParty() end
  end)
  self.partyList = {}
  for _, def in ipairs(Model.PARTY) do
    local b = self:BuildFrame(def, holder, ctx)
    -- The member's whole slot (with its target and pet): the debuff row sits next to it.
    b.cell = CreateFrame("Frame", nil, holder)
    self.partyList[#self.partyList + 1] = b
  end
  self.partyMinis = {}
  for _, def in ipairs(Model.PARTY_MINIS) do
    local b = self:BuildFrame(def, holder, ctx)
    b.enabled = false
    self:Unwatch(b)
    b:Hide()
    self.partyMinis[#self.partyMinis + 1] = b
  end
end

-- Whether a party pet or target frame is wanted (the party is on and that kind is turned on).
function P:MiniWanted(def)
  local ctx = self.ctx
  if not P:Get("showParty") then return false end
  if def.mini == "pet" then return P:Get("partyPets") and true or false end
  return P:Get("partyTargets") and true or false
end

-- The holder's driver: hidden in a raid when asked; always shown while the test party is up.
function P:PartyDriver()
  local holder = self.partyHolder
  if not holder then return end
  local driver = Model.PartyDriver(self:Get("partyHideRaid"))
  if driver and not self.previews.party then
    RegisterAttributeDriver(holder, "state-visibility", driver)
  else
    UnregisterAttributeDriver(holder, "state-visibility")
    holder:Show()
  end
end

-- The members share the panel: each slot gets an equal part of its size (Model.PartySlots). Out of combat.
function P:LayoutParty()
  local holder = self.partyHolder
  if not holder then return end
  local ctx = self.ctx
  -- The panel's own size: it is set outright, while the holder's comes from its anchors.
  local panel = holder:GetParent()
  local w, h = panel:GetWidth(), panel:GetHeight()
  if not w or w <= 0 or not h or h <= 0 then return end
  local ids = Model.PartyIds(P:Get("partySelf"))
  -- A look that sizes its frames places them at their sizes (false: it can't here, the panel is split instead).
  local partyLayout = self:LookOf(Model.PARTY_BY_ID.party1).partyLayout
  if partyLayout and partyLayout(self, ids) ~= false then return end
  local slots = Model.PartySlots(w, h, #ids, P:Get("partyLayout"), P:Get("partySpacing"))
  local pets, targets = P:Get("partyPets"), P:Get("partyTargets")
  local function place(f, s, part)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", holder, "TOPLEFT", s.x + part.x, -(s.y + part.y))
    f:SetSize(part.w, part.h)
  end
  for i, id in ipairs(ids) do
    local b, s = self.buttons[id], slots[i]
    if b then
      local cell = Model.PartyCell(s.w, s.h, pets, targets)
      place(b, s, cell.member)
      place(b.cell, s, { x = 0, y = 0, w = s.w, h = s.h })
      if not b.def.self then
        local pet, target = self.buttons["partypet" .. b.def.index], self.buttons[id .. "target"]
        if pet and cell.pet then place(pet, s, cell.pet) end
        if target and cell.target then place(target, s, cell.target) end
      end
    end
  end
  for _, a in pairs(self.partyAuras) do self:ConfigurePartyDebuffs(a) end
end

-- Creates the party panel when it's on, and turns the members on and off. Out of combat (secure frames).
function P:ApplyParty()
  local ctx = self.ctx
  local on = P:Get("showParty")
  local pid = Model.PARTY_PANEL
  local rules, fade = self:Visibility()
  -- Sized for every slot; it follows the layout and "Show yourself" until the user places or resizes it.
  local default = Model.PartyDefault(P:Get("partyLayout"), P:Get("partySelf"), P:Get("partySpacing"),
    P:Get("partyPets"), P:Get("partyTargets"))
  if on then
    self.made[pid] = true
    ctx:Panel(pid, {
      title = "Party", chrome = false, secure = true, resizable = true,
      minSize = { 40, 14 }, maxSize = { 1200, 900 }, default = default,
      visibility = rules, fade = fade,
      build = function(f) P:BuildParty(f, ctx) end,
      onResize = function() ctx:Secure(function() P:LayoutParty() end) end,
      size = function() return P:PartySize() end,
      onSized = function(w) P:PartySized(w) end,
      onMoverClick = function() P:OpenEditor("party", "frame", Model.LAYOUT_DEFAULT) end,
    })
    ctx:SetPanelDefault(pid, default)
  end
  if not self.made[pid] then return end
  ctx:SetPanelHidden(pid, not on)
  local showSelf = P:Get("partySelf")
  for _, b in ipairs(self.partyList or {}) do
    local wanted = on and (showSelf or not b.def.self) and true or false
    b.enabled = wanted
    if wanted then
      if not b.preview then self:Watch(b) end
      self:ApplyLook(b)
    else
      self:Unwatch(b)
      b.preview = nil
      b:Hide()
    end
  end
  for _, b in ipairs(self.partyMinis or {}) do
    local wanted = self:MiniWanted(b.def)
    if wanted ~= b.enabled then
      b.enabled = wanted
      if wanted then
        if not b.preview then self:Watch(b) end
      else
        self:Unwatch(b)
        b.preview = nil
        b:Hide()
      end
    end
    if wanted then self:ApplyLook(b) end
  end
  self:PartyDriver()
  self:LayoutParty()
  self:ApplyPartyDebuffs()
  if next(self.partyAuras) then self:WatchPanelAlpha("party") end
  self:SyncPartyPreview()
end

-- A refresh after the roster changed: the unit behind each token may be someone else now.
function P:UpdateParty()
  for _, b in ipairs(self.partyList or {}) do
    self:UpdateFrame(b)
    self:AuraUnit(b.def.id)
  end
  for _, b in ipairs(self.partyMinis or {}) do self:UpdateFrame(b) end
  self:CatchBlizzardParty()
end

-- Test party ----------------------------------------------------------------------------------------------------
-- In the mover, and on "Test party", the members show a made-up party (Model.TEST_PARTY): class colors, health
-- from full to dead, an offline member, incoming heals and a shield, rage, mana and energy, debuffs in their
-- dispel colors. The unit watches are off meanwhile (as in the mover preview of the other frames).
-- Sample colors (the mover and the test party) by the frame's settings: a player of the class (your own when
-- nil), with share of its health or power left. The player and the target show alike for the same settings.
function P:SampleHealthColor(def, share, class)
  local mode = self:Opt(def, "healthColor")
  local r, g, bl
  if mode == "custom" then r, g, bl = hexRGB(self:Opt(def, "healthCustom"))
  elseif mode == "class" then
    if class then r, g, bl = sampleClassColor(class) else r, g, bl = classColor("player") end
  end
  if not r and (mode == "class" or mode == "reaction") then
    local c = Model.REACTION[5]
    r, g, bl = c[1], c[2], c[3]
  end
  if not r and mode ~= "gradient" then r, g, bl = self.ctx:Theme():C("success") end
  local points = healthPoints(def, r, g, bl)
  if points then return Model.EvalPoints(points, share) end
  return r, g, bl
end

function P:SamplePowerColor(def, token, share)
  if not token then
    local _, t = UnitPowerType("player")
    token = readable(t) and t or "MANA"
  end
  local r, g, bl = self:PowerBase(def, nil, token)
  if not r then
    local c = PowerBarColor and PowerBarColor[token]
    if c then r, g, bl = c.r, c.g, c.b
    else
      c = Model.POWER_COLORS[token] or Model.POWER_COLORS.MANA
      r, g, bl = c[1], c[2], c[3]
    end
  end
  local points = powerPoints(def, r, g, bl)
  if points then return Model.EvalPoints(points, share or 1) end
  return r, g, bl
end

-- Your own slot in the test party: your name, class, level and power type.
local function selfSample()
  local _, class = UnitClass("player")
  local level = UnitLevel("player")
  local _, token = UnitPowerType("player")
  local role = UnitGroupRolesAssigned and UnitGroupRolesAssigned("player")
  if not readable(role) or role == "NONE" then role = "HEALER" end
  local name, surname = UnitName("player")
  return { name = name, surname = readable(surname) and surname or nil, class = readable(class) and class or "WARRIOR", self = true, role = role,
           level = readable(level) and level or 60, health = 0.9, maxHealth = 3600,
           power = readable(token) and token or "MANA", powerShare = 0.7, maxPower = 3000, debuffs = {} }
end

function P:TestMember(b)
  if b.def.self then return selfSample() end
  return Model.TEST_PARTY[b.def.index]
end

function P:FillPartyMember(b)
  local ctx = self.ctx
  local m = self:TestMember(b)
  if not m then return end
  local gone = m.dead or m.offline
  local share = m.health or 0
  local r, g, bl
  if gone then r, g, bl = GRAY[1], GRAY[2], GRAY[3] else r, g, bl = self:SampleHealthColor(b.def, share, m.class) end
  b.health:SetMinMaxValues(0, 1)
  b.health:SetValue(share)
  b.health:SetStatusBarColor(r, g, bl)
  local d = TRAIL_DARK
  self:ResetTrail(b)
  b.trail:SetMinMaxValues(0, 1)
  b.trail:SetValue((P:Get("trail") and m.trail) or 0)
  b.trail:SetStatusBarColor(r * d, g * d, bl * d)
  tintTrack(b.trail, r, g, bl)
  local heals = not gone and P:Get("incomingHeals") and m.heals or nil
  b.heals.mine:SetMinMaxValues(0, 1)
  b.heals.others:SetMinMaxValues(0, 1)
  b.heals.mine:SetValue(heals and heals[1] or 0)
  b.heals.others:SetValue(heals and heals[2] or 0)
  b.heals.mine:SetShown(heals ~= nil)
  b.heals.others:SetShown(heals ~= nil)
  local shield = not gone and P:Get("absorbs") and m.shield or nil
  b.absorb:SetMinMaxValues(0, 1)
  b.absorb:SetValue(shield or 0)
  b.absorb:SetShown(shield ~= nil)
  b.overAbsorb:Hide()
  b:SetAlpha((m.far and P:Get("rangeFade")) and P:Get("rangeAlpha") or 1)
  b.power:SetMinMaxValues(0, 1)
  b.power:SetValue(m.offline and 0 or (m.powerShare or 0))
  local pr, pg, pb = self:SamplePowerColor(b.def, m.power, m.powerShare or 0)
  b.power:SetStatusBarColor(pr, pg, pb)
  tintTrack(b.power, pr, pg, pb)
  self:SetName(b, m.name, m.surname)
  b.name:SetAlpha(1)
  b.tag:SetText("")
  if m.offline then b.hp:SetText("Offline")
  elseif m.dead then b.hp:SetText("Dead")
  else
    self:SetHealthText(b, math.floor(share * m.maxHealth), m.maxHealth)
  end
  if b.pp:IsShown() then
    b.pp:SetText(Model.ValueText(self:Opt(b.def, "powerText"), math.floor((m.powerShare or 0) * m.maxPower), m.maxPower))
  end
  b.ppct:SetText(Model.ValueText(self:ColumnText(b) or "percent", math.floor((m.powerShare or 0) * m.maxPower), m.maxPower))
  if b.cls then
    if b.role then self:SetRoleIcon(b, m.role) end
    local coords = self:ClassCoords(b, m.class)
    b.clsClass = coords and m.class or nil
    if coords and self:Opt(b.def, "classIcon") then b.cls:SetTexCoord(unpack(coords)) b.cls:Show() else b.cls:Hide() end
    self:SyncSlotTiles(b)
  end
  if b.level then
    b.level:SetText(tostring(m.level))
    if m.self then b.level:SetTextColor(ctx:Theme():Hud("value")) else b.level:SetTextColor(levelColor(m.level)) end
  end
  if b.leader then
    b.leader:SetTexture("Interface\\GroupFrame\\UI-Group-LeaderIcon")
    b.leader:SetShown((self:Opt(b.def, "leaderIcon") and m.leader) and true or false)
  end
  setRaidIcon(b.raid, self:Opt(b.def, "raidMarker") and m.marker or nil)
end

function P:PartyPreview(on)
  if not self.partyHolder then return end
  on = on and true or false
  self.previews.party = on
  self:PartyDriver()
  for _, b in ipairs(self.partyList) do
    if on and b.enabled then
      self:Unwatch(b)
      b.preview = true
      b:Show()
      self:FillPartyMember(b)
    elseif b.preview then
      b.preview = nil
      b:SetAlpha(1)
      if b.enabled then
        self:Watch(b)
        self:UpdateFrame(b)
      else
        b:Hide()
      end
    end
  end
  -- Pets and targets show sample values (as the other small frames do in the mover).
  for _, b in ipairs(self.partyMinis or {}) do
    if on and b.enabled then
      self:Unwatch(b)
      b.preview = true
      b:Show()
      self:FillPreview(b)
    elseif b.preview then
      b.preview = nil
      b:SetAlpha(1)
      if b.enabled then
        self:Watch(b)
        self:UpdateFrame(b)
      else
        b:Hide()
      end
    end
  end
  self:PartyDebuffPreview(on)
end

-- The test party is up while the frames show samples (the mover, the editor) or "Test party" is on, and the party
-- frames are. Out of combat.
function P:SyncPartyPreview()
  local want = (self:PreviewOn() or self.previews.testParty) and self:Get("showParty") and true or false
  if not want and not self.previews.party then return end
  self:PartyPreview(want)
end

function P:ToggleTestParty()
  local ctx = self.ctx
  if not P:Get("showParty") then
    ctx:Feedback("toast", { text = "Party frames are off", sub = "Turn on Party frames to test them", kind = "warning" })
    return
  end
  if InCombatLockdown() then
    ctx:Feedback("toast", { text = "Can't show the test party in combat", kind = "warning" })
    return
  end
  local on = not self.previews.testParty
  -- The button is on the settings page, so the window is open (it may have opened before the plugin was on, and
  -- so before its KS_SETTINGS_WINDOW): the test party lasts until it and the mover are closed.
  if on then self.previews.settings = true end
  self:SetPreviewOwner("testParty", on)
  ctx:Feedback("toast", { text = on and "Test party on" or "Test party off",
    sub = on and "Until you close the settings window and the mover" or nil, kind = "info", priority = "low" })
end

-- Party in the looks that size their frames ---------------------------------------------------------------------
-- Tiles, Match theme, Bronze and Minimal: members at their sizes, their targets to the right and their pets under
-- them (Model.PartyTiles); the panel takes the size of them all. Blizzard's bar art keeps the panel's own size,
-- split among the members.
local function totalOf(self, b)
  if not b then return nil end
  local size = self:LookOf(b.def).frameSize
  local w, h
  if size then w, h = size(self, b) end
  if not w then return nil end
  return { w, h }
end

function P:PartyParts()
  local ctx = self.ctx
  local member = totalOf(self, self.buttons.party1)
  if not member then return nil end
  local target = P:Get("partyTargets") and totalOf(self, self.buttons.party1target) or nil
  local pet = P:Get("partyPets") and totalOf(self, self.buttons.partypet1) or nil
  local n = #Model.PartyIds(P:Get("partySelf"))
  local slots, W, H = Model.PartyTiles(n, P:Get("partyLayout"), P:Get("partySpacing"), member, target, pet)
  return slots, W, H, member, target
end

-- The party panel's size when the party's look sizes it (Tiles); nil: the panel's own size.
function P:PartySize()
  if not self.buttons then return nil end
  local size = self:LookOf(Model.PARTY_BY_ID.party1).partySize
  if size then return size(self) end
end

Model.LOOK_BASE.partySize = function(self)
  local slots, W, H = self:PartyParts()
  if slots then return W, H end
end

function P:LayoutPartyTiles(ids)
  local slots = self:PartyParts()
  if not slots then return false end
  local holder = self.partyHolder
  local function place(f, r)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", holder, "TOPLEFT", r.x, -r.y)
    f:SetSize(r.w, r.h)
  end
  for i, id in ipairs(ids) do
    local b, s = self.buttons[id], slots[i]
    if b and s then
      place(b, s.member)
      place(b.cell, s)
      if not b.def.self then
        local pet, target = self.buttons["partypet" .. b.def.index], self.buttons[id .. "target"]
        if pet and s.pet then place(pet, s.pet) end
        if target and s.target then place(target, s.target) end
      end
    end
  end
  for _, a in pairs(self.partyAuras) do self:ConfigurePartyDebuffs(a) end
end
Model.LOOK_BASE.partyLayout = P.LayoutPartyTiles

-- The party panel's grip was let go: the party's look takes the new width (in the looks that size the panel).
function P:PartySized(w)
  local sized = self:LookOf(Model.PARTY_BY_ID.party1).partySized
  if sized then sized(self, w) end
end

-- The new width becomes the members' bars width: the width less what the member's frame adds to its bars.
Model.LOOK_BASE.partySized = function(self, w)
  local slots, _, _, member, target = self:PartyParts()
  local b = self.buttons.party1
  if not slots or not b then return end
  local n = #slots
  local slotW = w
  if P:Get("partyLayout") == "horizontal" then slotW = (w - (n - 1) * P:Get("partySpacing")) / n end
  local memberW = slotW - (target and (4 + target[1]) or 0)
  local width = math.max(70, math.min(320, math.floor(self:Sizes(b.def).width + (memberW - member[1]) + 0.5)))
  self.ctx:Set(Model.KindKey("party", "width"), width)
end

-- Tiles: the new width becomes the members' bars width.
Model.LOOK.tiles.partySized = function(self, w)
  local slots, _, _, member, target = self:PartyParts()
  local b = self.buttons.party1
  if not slots or not b then return end
  local ctx = self.ctx
  local n = #slots
  local slotW = w
  if P:Get("partyLayout") == "horizontal" then slotW = (w - (n - 1) * P:Get("partySpacing")) / n end
  local memberW = slotW - (target and (4 + target[1]) or 0)
  local g = self:TilesGeometry(b)
  local width = math.max(70, math.min(320, math.floor(memberW - (g.total.w - g.name.w) + 0.5)))
  ctx:Set(Model.KindKey("party", "width"), width)
end

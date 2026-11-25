-- Keystone unit frames: the sample values every frame and cast bar shows in the mover.
local _, U = ...
local Model, P = U.Model, U.Plugin
local readable = U.Shared.readable
local TRAIL_DARK = U.Shared.TRAIL_DARK
local levelColor = U.Shared.levelColor
local SHOW_KEY = U.Shared.SHOW_KEY
local cropPortrait = U.Shared.cropPortrait
local castOn = U.Shared.castOn

-- Mover preview ---------------------------------------------------------------------------------------------
-- In the mover every frame and cast bar shows sample values, so a layout can be set up with nothing targeted.
local SAMPLE = { player = 0.86, target = 0.64, targettarget = 0.42, focus = 0.75, focustarget = 0.3, pet = 0.92 }

function P:FillPreview(b)
  if b.def.party and not b.def.mini then return self:FillPartyMember(b) end
  local ctx = self.ctx
  local share = SAMPLE[b.def.id] or 0.7
  b.health:SetMinMaxValues(0, 1)
  b.health:SetValue(share)
  local r, g, bl = self:SampleHealthColor(b.def, share, nil)
  b.health:SetStatusBarColor(r, g, bl)
  local d = TRAIL_DARK
  self:ResetTrail(b)
  b.trail:SetMinMaxValues(0, 1)
  b.trail:SetValue(ctx:Get("trail") and math.min(1, share + 0.12) or 0)
  b.trail:SetStatusBarColor(r * d, g * d, bl * d)
  local showHeals = ctx:Get("incomingHeals")
  b.heals.mine:SetMinMaxValues(0, 1)
  b.heals.mine:SetValue(0.06)
  b.heals.others:SetMinMaxValues(0, 1)
  b.heals.others:SetValue(0.05)
  b.heals.mine:SetShown(showHeals)
  b.heals.others:SetShown(showHeals)
  if not showHeals then b.heals.mine:SetValue(0) b.heals.others:SetValue(0) end
  b.absorb:SetMinMaxValues(0, 1)
  b.absorb:SetValue(0.07)
  b.absorb:SetShown(ctx:Get("absorbs"))
  b.overAbsorb:Hide()
  b:SetAlpha(1)
  if b.faction then
    local faction = UnitFactionGroup("player")
    if self:Opt(b.def, "factionIcon") ~= "off" and readable(faction) and (faction == "Horde" or faction == "Alliance") then
      b.faction:SetTexture(Model.FACTION_TEXTURE .. faction)
      b.faction:SetAlpha(1)
      b.faction:Show()
    else
      b.faction:Hide()
    end
  end
  if b.glowHolder then b.glowHolder:Hide() end
  b.power:SetMinMaxValues(0, 1)
  b.power:SetValue(0.55)
  b.power:SetStatusBarColor(self:SamplePowerColor(b.def, nil, 0.55))
  b.name:SetText(b.def.title)
  b.name:SetAlpha(1)
  b.tag:SetText("")
  self:SetHealthText(b, math.floor(share * 4200), 4200)
  b.pp:SetText(Model.ValueText(self:Opt(b.def, "powerText"), 1650, 3000))
  b.ppct:SetText(Model.ValueText(self:ColumnText(b) or "percent", 1650, 3000))
  self:UpdateClassIcon(b)
  if b.role then self:SetRoleIcon(b, "HEALER") end
  if b.level then
    b.level:SetText(b.def.id == "target" and "61+" or "60")
    b.level:SetTextColor(levelColor(UnitLevel("player")))
  end
  if b.portrait and b.portrait:IsShown() then
    SetPortraitTexture(b.portrait, "player")
    cropPortrait(b)
  end
  -- The Blizzard look's pieces: an elite target (its dragon) and the name plates in sample reactions.
  if b.lookArt and b.lookArt.boss then
    b.classification = b.def.id == "target" and "elite" or nil
    self:UpdateBoss(b, b.classification)
    local c = Model.REACTION[b.def.id == "target" and 2 or 5]
    self:UpdatePlate(b, c[1], c[2], c[3])
  end
  if b.pips then
    for i, t in ipairs(b.pips.list) do t:SetColorTexture(unpack(i <= 3 and b.pips.full or b.pips.empty)) end
    b.pips:SetShown(self:Opt(b.def, "comboPoints"))
  end
  if b.happy then
    b.happy:SetTexCoord(unpack(Model.HAPPINESS[3].coords))
    b.happy:SetShown(ctx:Get("petHappiness"))
  end
end

function P:Preview(on)
  local ctx = self.ctx
  for id, b in pairs(self.buttons) do
    -- Party members have their own preview (the test party, also outside the mover).
    if not b.def.party and ctx:Get(SHOW_KEY[id]) then
      if on then
        UnregisterUnitWatch(b)
        b.preview = true
        b:Show()
        self:FillPreview(b)
      else
        b.preview = nil
        RegisterUnitWatch(b)
        self:UpdateFrame(b)
      end
    end
  end
  for id, cb in pairs(self.casts) do
    if on and castOn(self, id) then
      cb.preview = true
      cb:SetScript("OnUpdate", nil)
      cb.icon:SetTexture(136243) -- a generic spell icon
      cb.text:SetText(Model.BY_ID[id].title .. " cast bar")
      cb.time:SetText("1.4")
      self:CastColor(cb, "castColor")
      cb.shield:Hide()
      cb.bar:SetMinMaxValues(0, 1)
      cb.bar:SetValue(0.6)
      cb:Show()
    elseif cb.preview then
      cb.preview = nil
      cb:Hide()
      self:CastCheck(cb)
    end
  end
end

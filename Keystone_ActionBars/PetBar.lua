-- Keystone_ActionBars: the pet bar, bar.pet (§4.8.1), on the other bars' framework (AB.Other, OtherBars.lua): the
-- game's pet action button template in a secure header whose "vis" driver hides it while there is no pet.
local _, AB = ...
local Model, K, O = AB.Model, AB.K, AB.Other
local OPT, G = O.OPT, O.G

-- The pet bar -------------------------------------------------------------------------------------------------------
local PET_N = 10
local Pet = { id = "pet", secure = true, looks = true, keys = true, grip = true, visPrefix = "[nopet] hide",
  advanced = { "font", "background", "border" } }
local petGrid = false      -- the game shows empty pet slots while a pet action is dragged
local enterOf = {}         -- the template's OnEnter of each button
local manager              -- the autocast shine's manager of this bar (false: the client has none)

O.Declare("pet", {
  OPT.Header("hLayout", "Layout"),
  OPT.PerRow(PET_N, PET_N),
  OPT.Size(30),
  OPT.Spacing(),
  OPT.Alpha(),
  OPT.Header("hContent", "Content"),
  OPT.Hotkeys(false),
  OPT.Grid(),
  OPT.Header("hClicks", "Clicks"),
  OPT.ClickThrough(),
  OPT.Header("hShow", "Visibility"),
  OPT.Visibility("pet", "hidden while you have no pet, whatever this says"),
  OPT.Header("hAdvanced", "Advanced"),
  OPT.VisMacro("macro conditions such as [combat] show; hide; used instead of Show when set; still hidden without a pet"),
})

function Pet.available()
  if not O.Template("PetActionButtonTemplate") then return false, "this client has no pet buttons" end
  return true
end

-- The game's shine runs from a manager frame; the game's own belongs to its pet bar, which is parked, so the bar has
-- one of its own where the client has the mixin, else the buttons' older shine is used.
local function autocastManager()
  if manager == nil then
    local mixin, mix = G("AutoCastOverlayManagerMixin"), G("Mixin")
    if mixin and mix then
      manager = CreateFrame("Frame")
      mix(manager, mixin)
      if manager.OnLoad then manager:OnLoad() end
    else
      manager = false
    end
  end
  return manager or nil
end

local function showAutoCast(overlay, on)
  local m = autocastManager()
  if m then
    if on then m:AddActiveShine(overlay) else m:RemoveActiveShine(overlay) end
  end
  for _, s in ipairs(overlay.sparkles or {}) do s:SetShown(on and true or false) end
end

local function petShowGrid() return petGrid or AB:Value("pet", "grid") or AB:Revealed() end

local function petUpdate(b)
  local i = b:GetID()
  local name, texture, isToken, isActive, autoAllowed, autoOn = GetPetActionInfo(i)
  if isToken then
    texture = G(texture) or texture
    name = G(name) or name
  end
  b.tooltipName = name
  local isAttack = isActive and IsPetAttackAction(i)
  if isAttack and b.StartFlash then b:StartFlash() elseif b.StopFlash then b:StopFlash() end
  b:SetChecked(isActive and true or false)
  if b.AutoCastOverlay then
    b.AutoCastOverlay:SetShown(autoAllowed and true or false)
    b.AutoCastOverlay:ShowAutoCastEnabled(autoOn and true or false)
  elseif b.AutoCastable then
    b.AutoCastable:SetShown(autoAllowed and true or false)
    local start, stop = G("AutoCastShine_AutoCastStart"), G("AutoCastShine_AutoCastStop")
    if b.AutoCastShine and start and stop then
      if autoAllowed and autoOn then start(b.AutoCastShine) else stop(b.AutoCastShine) end
    end
  end
  local icon = O.Icon(b)
  if texture then
    icon:SetTexture(texture)
    icon:SetDesaturated(not GetPetActionsUsable())
    icon:Show()
    b:SetAlpha(1)
  else
    icon:Hide()
    b:SetAlpha(petShowGrid() and 1 or 0)
  end
  O.Cooldown(b.cooldown, GetPetActionCooldown(i))
  O.Hotkey(b, AB:Value("pet", "hotkeys"))
  O.Redraw(b)
end

local function petAll()
  local bar = AB.Bars.pet
  if not (bar and bar.on) then return end
  for _, b in ipairs(bar.buttons) do petUpdate(b) end
end

local function petCooldowns()
  local bar = AB.Bars.pet
  if not (bar and bar.on) then return end
  for _, b in ipairs(bar.buttons) do O.Cooldown(b.cooldown, GetPetActionCooldown(b:GetID())) end
end

local function petEnter(self, ...)
  if O.TooltipOK() and enterOf[self] then enterOf[self](self, ...) end
end

-- Dragging an action off follows Lock buttons (the game's pick-up key takes it anyway); out of combat only.
local function petDrag(self)
  if InCombatLockdown() then return end
  if not (AB.ctx and AB.ctx:Get("lock")) or IsModifiedClick("PICKUPACTION") then
    self:SetChecked(false)
    PickupPetAction(self:GetID())
    petUpdate(self)
  end
end

local function petReceive(self)
  if InCombatLockdown() then return end
  if GetCursorInfo() == "petaction" then
    self:SetChecked(false)
    PickupPetAction(self:GetID())
    petUpdate(self)
  end
end

function Pet.build(bar)
  local m = autocastManager()
  for i = 1, PET_N do
    local name = "KeystonePetButton" .. i
    local b = CreateFrame("CheckButton", name, bar.header, "PetActionButtonTemplate")
    b:SetID(i)
    -- The bar updates its buttons itself, from the pet events.
    b:UnregisterAllEvents()
    b:SetScript("OnEvent", nil)
    enterOf[b] = b:GetScript("OnEnter")
    b:SetScript("OnEnter", petEnter)
    b:RegisterForDrag("LeftButton", "RightButton")
    b:SetScript("OnDragStart", petDrag)
    b:SetScript("OnReceiveDrag", petReceive)
    if m and b.AutoCastOverlay then b.AutoCastOverlay.ShowAutoCastEnabled = showAutoCast end
    bar.buttons[i] = b
    if not bar.native then bar.native = (K.Num(b:GetWidth()) or 30) end
    AB:RegisterButton(b, { bar = "pet", index = i, label = "Pet bar, button " .. i, kind = "pet",
      click = "LeftButton", target = function() return "BONUSACTIONBUTTON" .. i end })
  end
end

local function petGeometry()
  local ctx = AB.ctx
  return ctx:Get("pet_perRow"), AB:Value("pet", "size"), AB:Value("pet", "spacing")
end

function Pet.size()
  local per, size, spacing = petGeometry()
  return Model.BarSize(PET_N, per, size, spacing)
end

function Pet.fit(_, w, h)
  local _, size, spacing = petGeometry()
  return math.min(PET_N, (Model.FitGrid(w, h, size, spacing)))
end

function Pet.layout(bar)
  local per, size, spacing = petGeometry()
  O.Grid(bar, PET_N, per, size, spacing)
end

function Pet.configure() petAll() end

function Pet.clicks(bar)
  local through = AB.ctx:Get("pet_clickThrough")
  for _, b in ipairs(bar.buttons) do b:EnableMouse(not through) end
end

function Pet.enable(ctx)
  local m = autocastManager()
  if m and m.OnUpdate then m:SetScript("OnUpdate", m.OnUpdate) end
  for _, ev in ipairs({ "PET_BAR_UPDATE", "PET_UI_UPDATE", "PLAYER_CONTROL_LOST", "PLAYER_CONTROL_GAINED",
    "PLAYER_FARSIGHT_FOCUS_CHANGED", "PET_BAR_UPDATE_USABLE", "PLAYER_TARGET_CHANGED", "PLAYER_MOUNT_DISPLAY_CHANGED",
    "PLAYER_ENTERING_WORLD" }) do
    ctx:RegisterEvent(ev, petAll)
  end
  ctx:RegisterEvent("UPDATE_BINDINGS", petAll, { coalesce = 0.1 })
  ctx:RegisterUnitEvent("UNIT_PET", "player", petAll)
  ctx:RegisterUnitEvent("UNIT_FLAGS", "pet", petAll)
  ctx:RegisterUnitEvent("UNIT_AURA", "pet", petAll)
  ctx:RegisterEvent("PET_BAR_UPDATE_COOLDOWN", petCooldowns)
  ctx:RegisterEvent("PET_BAR_SHOWGRID", function() petGrid = true petAll() end)
  ctx:RegisterEvent("PET_BAR_HIDEGRID", function() petGrid = false petAll() end)
end

function Pet.disable()
  if manager then manager:SetScript("OnUpdate", nil) end
  petGrid = false
end

O.Register(Pet)

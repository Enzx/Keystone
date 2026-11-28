-- Keystone_ActionBars: the stance bar, bar.stance (§4.8.2). One button on the game's stance button template per form
-- or stance the character has, made as they are learned (out of combat; in combat the buttons already made are updated),
-- checked for the form that is up, dimmed while it can't be cast, with its cooldown. The bar is off (its panel
-- hidden) while the character has none. Keys: the game's SHAPESHIFTBUTTON bindings (Keys.lua sets the overrides).
local _, AB = ...
local Model, O, K = AB.Model, AB.Other, AB.K
local OPT, G = O.OPT, O.G

local Stance = { id = "stance", secure = true, looks = true, keys = true, grip = true,
  advanced = { "font", "background", "border" } }
local MAX = 10
local enterOf = {}

O.Declare("stance", {
  OPT.Header("hLayout", "Layout"),
  OPT.PerRow(MAX, MAX),
  OPT.Size(30),
  OPT.Spacing(),
  OPT.Alpha(),
  OPT.Header("hContent", "Content"),
  OPT.Hotkeys(false),
  OPT.Header("hClicks", "Clicks"),
  OPT.ClickThrough(),
  OPT.Header("hShow", "Visibility"),
  OPT.Visibility("stance"),
  OPT.Header("hAdvanced", "Advanced"),
  OPT.VisMacro(),
})

local function count()
  local n = G("GetNumShapeshiftForms")
  return math.min(MAX, n and n() or 0)
end

function Stance.available()
  if not (O.Template("StanceButtonTemplate") and G("GetShapeshiftFormInfo")) then
    return false, "this client has no stance buttons"
  end
  return true
end

-- The toggle is muted for a character with no form or stance yet.
function Stance.unavailable()
  if count() == 0 then return true, "your character has no forms or stances" end
  return false
end

function Stance.active() return count() > 0 end

local function formName(i)
  local _, _, _, spellID = GetShapeshiftFormInfo(i)
  if not spellID or K.IsSecret(spellID) then return nil end
  local C = G("C_Spell")
  if C and C.GetSpellName then return C.GetSpellName(spellID) end
  local info = G("GetSpellInfo")
  return info and (info(spellID))
end

local function update(b)
  local i = b:GetID()
  local texture, isActive, isCastable = GetShapeshiftFormInfo(i)
  local icon = O.Icon(b)
  icon:SetTexture(texture)
  if b.cooldown then
    b.cooldown:SetShown(type(texture) ~= "nil")
    O.Cooldown(b.cooldown, GetShapeshiftFormCooldown(i))
  end
  if not K.IsSecret(isActive) then b:SetChecked(isActive and true or false) end
  if not K.IsSecret(isCastable) then
    local v = isCastable and 1 or 0.4
    icon:SetVertexColor(v, v, v)
  end
  O.Hotkey(b, AB:Value("stance", "hotkeys"))
  O.Redraw(b)
end

local function updateAll()
  local bar = AB.Bars.stance
  if not (bar and bar.on) then return end
  local n = count()
  for i, b in ipairs(bar.buttons) do
    if i <= n then update(b) end
  end
end

local function enter(self, ...)
  if O.TooltipOK() and enterOf[self] then enterOf[self](self, ...) end
end

-- The buttons for n forms (out of combat), and their names for the binding mode.
local function ensure(bar, n)
  for i = #bar.buttons + 1, n do
    local name = "KeystoneStanceButton" .. i
    local b = CreateFrame("CheckButton", name, bar.header, "StanceButtonTemplate")
    b:SetID(i)
    b:UnregisterAllEvents()
    enterOf[b] = b:GetScript("OnEnter")
    b:SetScript("OnEnter", enter)
    bar.buttons[i] = b
    if not bar.native then bar.native = (K.Num(b:GetWidth()) or 30) end
  end
  for i = 1, n do
    local b = bar.buttons[i]
    local form = formName(i)
    AB:RegisterButton(b, { bar = "stance", index = i, kind = "stance", click = "LeftButton",
      label = form and ("Stance bar: " .. form) or ("Stance bar, button " .. i),
      target = function() return "SHAPESHIFTBUTTON" .. i end })
  end
end

local function geometry()
  return AB.ctx:Get("stance_perRow"), AB:Value("stance", "size"), AB:Value("stance", "spacing")
end

function Stance.size()
  local per, size, spacing = geometry()
  return Model.BarSize(math.max(1, count()), per, size, spacing)
end

function Stance.fit(_, w, h)
  local _, size, spacing = geometry()
  return math.min(MAX, (Model.FitGrid(w, h, size, spacing)))
end

function Stance.layout(bar)
  local n = count()
  ensure(bar, n)
  local per, size, spacing = geometry()
  O.Grid(bar, n, per, size, spacing)
end

function Stance.configure() updateAll() end

function Stance.clicks(bar)
  local through = AB.ctx:Get("stance_clickThrough")
  for _, b in ipairs(bar.buttons) do b:EnableMouse(not through) end
end

function Stance.enable(ctx)
  -- Forms learned or lost: buttons made and the bar laid out again, out of combat.
  local function forms() O.Apply(Stance, true) end
  ctx:RegisterEvent("UPDATE_SHAPESHIFT_FORMS", forms, { coalesce = 0.1 })
  ctx:RegisterEvent("PLAYER_ENTERING_WORLD", forms)
  ctx:RegisterEvent("LEARNED_SPELL_IN_SKILL_LINE", forms, { coalesce = 0.2 })
  for _, ev in ipairs({ "UPDATE_SHAPESHIFT_FORM", "UPDATE_SHAPESHIFT_USABLE", "UPDATE_SHAPESHIFT_COOLDOWN",
    "UPDATE_BONUS_ACTIONBAR", "ACTIONBAR_PAGE_CHANGED" }) do
    ctx:RegisterEvent(ev, updateAll)
  end
  ctx:RegisterEvent("UPDATE_BINDINGS", updateAll, { coalesce = 0.1 })
end

O.Register(Stance)

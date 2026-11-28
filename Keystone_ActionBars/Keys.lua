-- Keystone_ActionBars: keys (docs/ACTIONBARS.md §4.7). Every key bound to a game binding name a Keystone button
-- answers (Bars 1-8, the pet and the stance bar) gets an override binding to that button, so the player's keys work at
-- once and the game's key bindings window still lists them under the game's bars; the other buttons (Bar 1 page 2, the
-- class bars, the totem bar) are bound with CLICK bindings in the binding mode. The binding mode is Keystone's own
-- (LibKeyBound is not used): hover a button, press a key, a mouse button or the wheel; Escape over it clears its keys,
-- Escape anywhere else ends it. Also /ks bars keys, /ks bars lock, the mover's tool, Cast on key press (the game's
-- setting, a cvar option the host writes and restores), and the short key names on the buttons (each LibActionButton
-- button gets a GetHotkey of its own; the library stays unmodified).
-- Bindings are protected: every change happens out of combat, through AB:Secure.
local _, AB = ...
local Model, BM = AB.Model, AB.ButtonModel

local Keys = {}
AB.Keys = Keys

-- Options -----------------------------------------------------------------------------------------------------------------
AB:Add("buttons", {
  { key = "keyDown", type = "toggle", label = "Cast on key press", default = true, cvar = "ActionButtonUseKeyDown",
    inheritLabel = "the game's Cast on key down",
    hint = "when the key goes down, not when it comes up; needs Lock buttons; the game's own setting" },
}, "lock")

-- Key bindings right after Cast on key press: the keys' settings together, under Buttons.
AB:Add("buttons", {
  { key = "bindKeys", type = "execute", label = "Key bindings", buttonText = "Start binding",
    hint = "hover a button and press a key; Escape clears it; also /ks bars keys", func = function() Keys.Start() end },
}, "keyDown")

-- Buttons and their bindings --------------------------------------------------------------------------------------------
local enabled = false

-- The binding a registered button answers (its own target, else BindingTarget), and the mouse button its CLICK goes
-- to: "Keybind" for LibActionButton's buttons (it keeps Cast on key press), the left button for the game's templates.
local function targetOf(e)
  local t = e.target and e.target()
  if t then return t end
  return BM.BindingTarget(e.bar, e.index, e.button.GetName and e.button:GetName())
end
local function isLab(e) return e.kind == "lab" or e.kind == "totem" end
local function clickOf(e) return e.click or (isLab(e) and "Keybind" or nil) end

local function keysOf(target)
  if not target then return {} end
  return { GetBindingKey(target) }
end

-- The keys a button has: its target's, and for a LibActionButton button with a game name a CLICK binding of its own
-- too (one made elsewhere).
local function buttonKeys(e)
  local target = targetOf(e)
  local list = keysOf(target)
  if isLab(e) and target and not BM.IsClick(target) and e.button.GetName then
    for _, k in ipairs(keysOf(Model.ClickBinding(e.button:GetName()))) do list[#list + 1] = k end
  end
  return list, target
end

local function shortKeys(e)
  local out = {}
  for i, k in ipairs((buttonKeys(e))) do out[i] = BM.ShortKey(k) end
  return out
end

-- The first key's short name, for the button's hotkey text (§4.7.4).
function Keys.Hotkey(b)
  local e = AB.ButtonInfo[b]
  if not e then return nil end
  local list = buttonKeys(e)
  return list[1] and BM.ShortKey(list[1]) or nil
end

local function labHotkey(self) return Keys.Hotkey(self) end
local function rangeIndicator() return rawget(_G, "RANGE_INDICATOR") or "\226\151\143" end

-- The hotkey text now, as the library writes it (its own update runs on UPDATE_BINDINGS and every config change);
-- for the game's templates (pet, stance) from the bar's Hotkeys setting.
local function showHotkey(e)
  local b = e.button
  local hk = b.HotKey
  if not hk then return end
  local hidden
  if b.config and b.config.hideElements then hidden = b.config.hideElements.hotkey
  else hidden = AB:Value(e.bar, "hotkeys") == false end
  local key = Keys.Hotkey(b)
  if not key or hidden then
    hk:SetText(rangeIndicator())
    hk:Hide()
  else
    hk:SetText(key)
    hk:Show()
  end
end

-- Override bindings (§4.7.1) -----------------------------------------------------------------------------------------------
local owner           -- the frame the override bindings belong to
local applied = ""    -- the plan in effect (BM.OverridePlan's signature)

local function usable(e)
  local bar = AB.Bars[e.bar]
  return bar ~= nil and bar.on ~= false and e.button:GetAttribute("statehidden") ~= true
end

local function reassignNow()
  if not enabled then return end
  local list = {}
  for _, e in ipairs(AB.Buttons) do
    if isLab(e) and e.button.GetHotkey ~= labHotkey then e.button.GetHotkey = labHotkey end
    showHotkey(e)
    if usable(e) and e.button.GetName then
      local target = targetOf(e)
      if target and not BM.IsClick(target) then
        list[#list + 1] = { name = e.button:GetName(), click = clickOf(e), keys = keysOf(target) }
      end
    end
  end
  local plan, sig = BM.OverridePlan(list)
  if sig == applied then return end
  owner = owner or CreateFrame("Frame")
  ClearOverrideBindings(owner)
  for _, p in ipairs(plan) do SetOverrideBindingClick(owner, false, p.key, p.name, p.click) end
  applied = sig
end

-- After buttons change, bars turn on or off, or the player's bindings change (out of combat; in combat after it).
function Keys.Reassign()
  if not (enabled and AB.ctx) then return end
  AB:Secure("keys", reassignNow, true)
end

local function clearOverrides()
  if owner then ClearOverrideBindings(owner) end
  applied = ""
end

-- Binding ---------------------------------------------------------------------------------------------------------------
local function save()
  local set = rawget(_G, "GetCurrentBindingSet")
  SaveBindings(set and set() or 1)
end

local function bindTo(key, action)
  if not action or action == "" then
    SetBinding(key, nil)
    return
  end
  local name, click = BM.ClickParts(action)
  if name then SetBindingClick(key, name, click) else SetBinding(key, action) end
end

local function keyText(chord)
  local f = rawget(_G, "GetBindingText")
  local text = f and f(chord)
  if type(text) == "string" and text ~= "" then return text end
  return BM.KeyText(chord)
end

-- What an action is called: a Keystone button's label, else the game's binding name.
local function actionLabel(action)
  if type(action) ~= "string" or action == "" then return nil end
  for _, e in ipairs(AB.Buttons) do
    if targetOf(e) == action then return e.label end
  end
  local name = rawget(_G, "BINDING_NAME_" .. action)
  if type(name) == "string" and name ~= "" then return name end
  return BM.ClickParts(action) or action
end

local mode = { on = false, changes = 0 }
local refreshTip, updateHint

-- Puts keys back to the actions they had: list of { key, action } (action "" or nil: unbound).
local function putBack(list)
  if InCombatLockdown() then
    AB:Toast("Key bindings wait for combat to end", { kind = "warning" })
    return
  end
  AB:Secure("keys:bind", function()
    for _, kv in ipairs(list) do bindTo(kv[1], kv[2]) end
    save()
    reassignNow()
    if refreshTip then refreshTip() end
  end)
end

-- Binds a key to a button (out of combat): the key's previous action is remembered for Undo.
function Keys.Bind(e, raw)
  if InCombatLockdown() then return end
  local chord = BM.KeyChord(raw, IsAltKeyDown(), IsControlKeyDown(), IsShiftKeyDown())
  local target = targetOf(e)
  if not (chord and target) then return end
  local was = GetBindingAction(chord) or ""
  if was == target then return end
  AB:Secure("keys:bind", function()
    bindTo(chord, target)
    save()
    reassignNow()
  end)
  mode.changes = mode.changes + 1
  if updateHint then updateHint() end
  if refreshTip then refreshTip() end
  AB:Toast(BM.BindToast(keyText(chord), e.label or "Button", actionLabel(was)), { kind = "success",
    action = { label = "Undo", fn = function() putBack({ { chord, was } }) end } })
end

-- Clears a button's keys (Escape over it), with Undo.
function Keys.Clear(e)
  if InCombatLockdown() then return end
  local list = buttonKeys(e)
  if #list == 0 then
    AB:Toast((e.label or "Button") .. " has no keys", { kind = "info", priority = "low" })
    return
  end
  local before = {}
  for i, k in ipairs(list) do before[i] = { k, GetBindingAction(k) or "" } end
  AB:Secure("keys:bind", function()
    for _, k in ipairs(list) do SetBinding(k, nil) end
    save()
    reassignNow()
  end)
  mode.changes = mode.changes + 1
  if updateHint then updateHint() end
  if refreshTip then refreshTip() end
  local names = {}
  for i, k in ipairs(list) do names[i] = keyText(k) end
  AB:Toast((e.label or "Button") .. ": keys cleared", { kind = "info", sub = table.concat(names, ", "),
    action = { label = "Undo", fn = function() putBack(before) end } })
end

-- The binding mode (§4.7.2) ---------------------------------------------------------------------------------------------------
local hint, catcher, escaper
local marks = setmetatable({}, { __mode = "k" })
local POLL = 0.05

local function bindable(e)
  local b = e.button
  return usable(e) and b:IsVisible() and targetOf(e) ~= nil
end

local function hideCatcher()
  if not catcher then return end
  if AB.ctx then AB.ctx:HideTooltip(catcher) end
  catcher.entry = nil
  catcher:Hide()
end

refreshTip = function()
  local e = catcher and catcher.entry
  if not (e and AB.ctx and catcher:IsShown()) then return end
  local short = shortKeys(e)
  AB.ctx:Tooltip(catcher, { suppressed = false })
    :Title(e.label or "Button")
    :Row("Keys", #short > 0 and table.concat(short, ", ") or AB.K.Format.MISSING)
    :Gap()
    :Line("press a key to bind it", "hint")
    :Line("Escape clears its keys", "hint")
    :Show()
end

local function attach(e)
  catcher.entry = e
  catcher:ClearAllPoints()
  catcher:SetAllPoints(e.button)
  catcher:Show()
  refreshTip()
end

local function changesText(n)
  if n == 0 then return "no changes yet" end
  return n == 1 and "1 change" or (n .. " changes")
end

updateHint = function()
  if not hint then return end
  local def = mode.bar and Model.Def(mode.bar)
  local lead = def and ("Key bindings (" .. def.label .. " marked)") or "Key bindings"
  hint.text:SetText(lead .. ": hover a button and press a key  \194\183  Escape clears the button's keys  \194\183"
    .. "  Escape elsewhere ends")
  hint.count:SetText(changesText(mode.changes))
  hint:SetWidth(math.max(520, hint.text:GetStringWidth() + hint.count:GetStringWidth() + 140))
end

local function build(ctx)
  if hint then return end
  local W = ctx:UI()
  hint = W.Panel(UIParent, { title = false, width = 720, height = 36, strata = "FULLSCREEN_DIALOG" })
  hint:SetPoint("TOP", 0, -40)
  hint:Hide()
  if hint.body then hint.body:Hide() end
  hint.text = W.Text(hint, "body", "text2")
  hint.text:SetPoint("LEFT", 12, 0)
  hint.done = W.Button(hint, "Done", "primary", function() Keys.Stop() end)
  hint.done:SetPoint("RIGHT", -8, 0)
  hint.count = W.Text(hint, "small", "textMuted")
  hint.count:SetPoint("RIGHT", hint.done, "LEFT", -10, 0)
  -- Over a button: which one the mouse is on, laid over it (the buttons' own clicks wait while it is there).
  local elapsed = 0
  hint:SetScript("OnUpdate", function(_, dt)
    elapsed = elapsed + dt
    if elapsed < POLL then return end
    elapsed = 0
    if catcher:IsShown() and catcher:IsMouseOver() then return end
    for _, e in ipairs(AB.Buttons) do
      if e.button:IsMouseOver() and bindable(e) then
        attach(e)
        return
      end
    end
    if catcher:IsShown() then hideCatcher() end
  end)

  -- The catcher takes the keyboard, the mouse buttons but left and right, and the wheel.
  catcher = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
  catcher:SetFrameStrata("DIALOG")
  catcher:SetFrameLevel(100)
  W.Backdrop(catcher, "accentMuted", "accent", nil, "flat")
  catcher:Hide()
  catcher:EnableMouse(true)
  catcher:EnableMouseWheel(true)
  catcher:EnableKeyboard(true)
  catcher:SetScript("OnKeyDown", function(self, key)
    if not InCombatLockdown() then self:SetPropagateKeyboardInput(false) end
    local e = self.entry
    if not e then return end
    if key == "ESCAPE" and not (IsShiftKeyDown() or IsControlKeyDown() or IsAltKeyDown()) then
      Keys.Clear(e)
    else
      Keys.Bind(e, key)
    end
  end)
  catcher:SetScript("OnMouseDown", function(self, button)
    if self.entry and button ~= "LeftButton" and button ~= "RightButton" then Keys.Bind(self.entry, button) end
  end)
  catcher:SetScript("OnMouseWheel", function(self, delta)
    if self.entry then Keys.Bind(self.entry, delta > 0 and "MOUSEWHEELUP" or "MOUSEWHEELDOWN") end
  end)
  catcher:SetScript("OnLeave", function(self)
    if not self:IsMouseOver() then hideCatcher() end
  end)

  -- Escape anywhere else ends the mode; every other key does what it always does.
  escaper = CreateFrame("Frame", nil, UIParent)
  escaper:SetFrameStrata("LOW")
  escaper:Hide()
  escaper:EnableKeyboard(true)
  escaper:SetScript("OnKeyDown", function(self, key)
    local handled = key == "ESCAPE"
    if not InCombatLockdown() then self:SetPropagateKeyboardInput(not handled) end
    if handled then Keys.Stop() end
  end)
end

-- A faint accent over every button that can be bound; stronger on the bar the mode was started for.
local function markButtons(on)
  local ctx = AB.ctx
  local r, g, b = ctx:Theme():C("accent")
  for _, e in ipairs(AB.Buttons) do
    local t = marks[e.button]
    if on and usable(e) and e.button:IsShown() then
      if not t then
        t = e.button:CreateTexture(nil, "OVERLAY", nil, 6)
        t:SetAllPoints(e.button)
        marks[e.button] = t
      end
      t:SetColorTexture(r, g, b, e.bar == mode.bar and 0.24 or 0.1)
      t:Show()
    elseif t then
      t:Hide()
    end
  end
end

-- Starts the binding mode (out of combat): barId, from a bar's popover, marks that bar's buttons.
function Keys.Start(barId)
  local ctx = AB.ctx
  if not (ctx and enabled) then return end
  if InCombatLockdown() then
    AB:Toast("Key bindings wait for combat to end", { kind = "warning" })
    return
  end
  if mode.on then
    if barId and barId ~= mode.bar then
      mode.bar = barId
      updateHint()
      markButtons(true)
    end
    return
  end
  build(ctx)
  mode.on, mode.bar, mode.changes = true, barId, 0
  ctx:CloseMover()
  AB:Reveal("keys", true)
  ctx:ShowPanels(true)
  updateHint()
  hint:Show()
  escaper:Show()
  markButtons(true)
end

-- Ends it (Done, Escape elsewhere, /ks bars keys, combat, the mover, the plugin turning off). why: a word for the player.
function Keys.Stop(why)
  if not mode.on then return end
  mode.on = false
  local ctx = AB.ctx
  hideCatcher()
  if hint then hint:Hide() end
  if escaper then escaper:Hide() end
  markButtons(false)
  if ctx then ctx:ShowPanels(false) end
  AB:Reveal("keys", false)
  if why then AB:Toast("Key bindings ended", { kind = "info", sub = why }) end
end

function Keys.Toggle(barId)
  if mode.on then Keys.Stop() else Keys.Start(barId) end
end
function Keys.Active() return mode.on end

-- /ks bars keys, /ks bars lock (§4.7.3, §4.14) -------------------------------------------------------------------------------
AB.Commands.keys = function() Keys.Toggle() end

AB.Commands.lock = function(ctx)
  if InCombatLockdown() then
    AB:Toast("Lock buttons waits for combat to end", { kind = "warning" })
    return
  end
  local before = ctx:GetStored("lock")
  local now = not ctx:Get("lock")
  ctx:Set("lock", now)
  AB:Toast(now and "Action buttons locked" or "Action buttons unlocked", {
    sub = now and "hold Shift to drag an action off anyway" or "actions drag off freely",
    action = { label = "Undo", fn = function() ctx:Set("lock", before) end } })
end

-- The area ------------------------------------------------------------------------------------------------------------------
AB:Area("keys", {
  Enable = function(ctx)
    enabled = true
    applied = ""
    ctx:RegisterEvent("UPDATE_BINDINGS", function()
      Keys.Reassign()
      if mode.on then refreshTip() end
    end, { coalesce = 0.1 })
    ctx:RegisterEvent("PLAYER_REGEN_DISABLED", function()
      if mode.on then Keys.Stop("combat started") end
    end)
    ctx:Listen("KS_MOVER_MODE", function(_, on)
      if on and mode.on then Keys.Stop() end
    end)
    ctx:SetMoverTools({ label = "Action bars", tools = {
      { label = "Key bindings", hint = "hover a button and press a key; Escape clears it", run = function() Keys.Start() end },
    } })
    Keys.Reassign()
  end,
  Disable = function(ctx)
    Keys.Stop()
    enabled = false
    ctx:Secure(clearOverrides)
  end,
})

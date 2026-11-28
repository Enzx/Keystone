-- Keystone_ActionBars: the thirteen action bars (§4.2-§4.4.1, §4.6, §4.10). Each is a secure panel holding a secure
-- header (SecureHandlerStateTemplate) scaled to the button size, with LibActionButton buttons laid out in the
-- button's own units, so art and texts scale with it. The header's "vis" state driver shows and hides the bar in
-- combat (Model.SecureVisibility); the host's panel rule only fades. Buttons are made once a session and kept (frames
-- can't be destroyed and the library keeps its buttons): a bar turned off hides, one turned on again reuses them.
-- Every change to protected state goes through AB:Secure; looks and opacity apply at once, texts after combat
-- without a toast (LibActionButton's UpdateConfig sets an attribute).
local _, AB = ...
local Model = AB.Model
local K = AB.K

-- Settings -----------------------------------------------------------------------------------------------------------
local function gameToggle(n)
  local get = rawget(_G, "GetActionBarToggles")
  if not get then return nil end
  local values = { get() }
  if select("#", get()) < n then return nil end
  return values[n] and true or false
end

local ORDERS = { { value = "ltr", text = "Left to right" }, { value = "rtl", text = "Right to left" },
  { value = "mid", text = "From the middle" } }
local FIRST_ROWS = { { value = "top", text = "At the top" }, { value = "bottom", text = "At the bottom" } }
local FLYOUTS = { { value = "UP", text = "Up" }, { value = "DOWN", text = "Down" }, { value = "LEFT", text = "Left" },
  { value = "RIGHT", text = "Right" } }
AB.FLYOUTS = FLYOUTS

-- Look: each bar's look (a row per bar, opening its popover), then what every action bar shares (the Count text, always
-- shown, follows from Looks.lua). The Element rows of the other bars with looks are added by their files
-- (AB.Other.Register).
for _, def in ipairs(Model.BARS) do AB:AddLookRow(def.id) end
AB:Add("look", {
  AB.LookRows,
  { key = "size", type = "range", label = "Button size", min = 20, max = 64, step = 1, default = 36,
    hint = "the action bars', unless a bar has its own; the pet, stance and totem bars keep their own", refresh = "layout" },
  { key = "spacing", type = "range", label = "Spacing", min = 0, max = 20, step = 1, default = 2,
    hint = "every bar's, unless a bar has its own", refresh = "layout" },
  { key = "alpha", type = "range", label = "Opacity", min = 0.1, max = 1, step = 0.05, default = 1,
    hint = "every bar's, unless a bar has its own", refresh = "alpha" },
})

-- The Bars group: every bar's toggle, the action bars' then the others'.
local toggles = {}
for _, def in ipairs(Model.BARS) do
  local n = def.toggle
  toggles[#toggles + 1] = { key = Model.Key(def.id, "on"), type = "toggle", label = def.label, default = def.on,
    inherit = n and function() return gameToggle(n) end or nil,
    inheritLabel = n and "the game's Action Bars settings" or nil, refresh = "bars" }
end
for _, def in ipairs(Model.EXTRA) do
  toggles[#toggles + 1] = { key = Model.Key(def.id, "on"), type = "toggle", label = def.label, default = true,
    hint = def.hint, refresh = "bars",
    -- The other bars' files say why a bar can't be had here (AB.Muted[id], set at load).
    disabled = function(ctx, get)
      local why = AB.Muted[def.id]
      if why then return why(ctx, get) end
      return false
    end }
end

-- Content: which bars, where the ones not moved sit, then what the buttons show (each text's block right after its
-- toggle, from Looks.lua), in the order each bar's popover lists its own.
AB:Add("content", {
  { type = "group", label = "Bars", children = toggles },
  { key = "arrangement", type = "select", label = "Arrangement", default = "game", values = Model.ARRANGEMENTS,
    hint = "where bars you haven't moved sit; Position (under Visibility) puts every bar there", refresh = "arrangement" },
  { key = "hotkeys", type = "toggle", label = "Hotkeys", default = true,
    hint = "the action bars'; the pet, stance and totem bars have their own, in their popovers", refresh = "config" },
  { key = "macros", type = "toggle", label = "Macro names", default = true, refresh = "config" },
  { key = "equipped", type = "toggle", label = "Equipped border", default = true, hint = "a green edge on items you wear",
    refresh = "config" },
  { key = "grid", type = "toggle", label = "Empty buttons", default = false, cvar = "alwaysShowActionBars",
    inheritLabel = "the game's Always show action bars", hint = "empty slots stay drawn; the game's own setting",
    refresh = "config" },
  { key = "cooldownNumbers", type = "select", label = "Cooldown numbers", default = "game",
    values = { { value = "game", text = "As the game sets it" }, { value = "on", text = "On" }, { value = "off", text = "Off" } },
    refresh = "config" },
})

AB:Add("buttons", {
  { key = "range", type = "select", label = "Out of range", default = "hotkey",
    values = { { value = "button", text = "Whole button" }, { value = "hotkey", text = "Hotkey" }, { value = "off", text = "Off" } },
    hint = "how a button shows its target is out of reach", refresh = "config" },
  { key = "rangeColor", type = "color", label = "Out of range color", default = Model.RANGE_COLOR,
    requires = { key = "range", isNot = "off", reason = "turn on Out of range first" }, refresh = "config" },
  { key = "powerColor", type = "color", label = "Out of power color", default = Model.POWER_COLOR,
    hint = "the icon's tint while you lack the mana, rage or energy", refresh = "config" },
  { key = "lock", type = "toggle", label = "Lock buttons", default = true, cvar = "lockActionBars",
    inheritLabel = "the game's Lock action bars",
    hint = "hold the game's pick-up key (Shift) to drag an action off anyway; the game's own setting", refresh = "clicks" },
})

-- Every bar's panel, for Reset positions.
local PANEL_IDS = {}
for _, def in ipairs(Model.BARS) do PANEL_IDS[#PANEL_IDS + 1] = Model.PanelId(def.id) end
for _, def in ipairs(Model.EXTRA) do PANEL_IDS[#PANEL_IDS + 1] = Model.PanelId(def.id) end
local resetIds = {}
for i, id in ipairs(PANEL_IDS) do resetIds[i] = id end
resetIds[#resetIds + 1] = { buttonText = "Reset positions" }

AB:Add("clicks", {
  { key = "selfCast", type = "toggle", label = "Self-cast with a key", default = true,
    hint = "hold the self-cast key to cast a helpful spell on yourself", refresh = "clicks" },
  { key = "focusCast", type = "toggle", label = "Focus-cast with a key", default = false, refresh = "clicks" },
  { key = "rightSelf", type = "toggle", label = "Right-click: cast on yourself", default = false, refresh = "clicks" },
  { key = "clickThrough", type = "toggle", label = "Clicks pass through", default = false,
    hint = "the buttons take no clicks; their keys still work; every bar's, unless a bar has its own", refresh = "clicks" },
})

AB:Add("visibility", {
  K.Options.Visibility("show", { hint = "every bar's, unless a bar has its own or a Visibility macro (in its popover)",
    refresh = "visibility" }),
  K.Options.IdleOpacity({ refresh = "visibility" }),
  K.Options.Tooltip({ refresh = "config" }),
  K.Options.TooltipCombat({ refresh = "config" }),
  K.Options.ResetPosition(unpack(resetIds)),
})

AB:Add("advanced", {
  { key = "castAnim", type = "toggle", label = "Cast animation on buttons", default = true,
    hint = "the game's small cast bar on the button", refresh = "config" },
  { key = "flyout", type = "select", label = "Flyout direction", default = "UP", values = FLYOUTS,
    hint = "where a spell flyout opens, where this client has them", refresh = "config" },
})

-- Each action bar's own settings (§4.13), all hidden: its style popover shows them (QUICK), from the builders every
-- bar shares (AB.OPT). Paging (<id>_paging) is the paging file's.
local OPT = AB.OPT
local QUICK = {}
local function barOptions(def)
  local id = def.id
  local list = {
    OPT.Header("hLayout", "Layout"),
    OPT.Buttons(),
    OPT.PerRow(12, def.perRow),
    OPT.Size(),
    OPT.Spacing(),
    OPT.Order(ORDERS),
    OPT.FirstRow(FIRST_ROWS),
    OPT.Alpha(),
    OPT.Header("hContent", "Content"),
    OPT.Hotkeys(),
    OPT.Macros(),
    OPT.Equipped(),
    OPT.Grid(),
    OPT.Header("hClicks", "Clicks"),
    OPT.Mouseover(),
    OPT.Assist(),
    OPT.ClickThrough(),
    OPT.Header("hShow", "Visibility"),
    OPT.Visibility(id),
    OPT.VisMacro("macro conditions such as [nopet] hide; show; used instead of Show when set"),
    OPT.Header("hAdvanced", "Advanced"),
    OPT.Offset(),
    OPT.Flyout(FLYOUTS),
  }
  QUICK[id] = AB.BarKeys(id, list)
  return list
end
for _, def in ipairs(Model.BARS) do AB:Add("hidden", barOptions(def)) end
AB.QUICK = QUICK

-- Building ---------------------------------------------------------------------------------------------------------------
local VIS_SNIPPET = [[ if newstate == "hide" then self:Hide() else self:Show() end ]]
local NATIVE = 45 -- ActionButtonTemplate on 12.x, until the first button says otherwise

-- The bar's frames, made once a session by the panel's build: the secure header and, under it, the texture the
-- Advanced background is drawn on (the Advanced border draws its own frame).
function AB:BuildBar(def, f)
  local bar = self.Bars[def.id] or { def = def, id = def.id, panelId = Model.PanelId(def.id), buttons = {} }
  local header = CreateFrame("Frame", Model.HeaderName(def.id), f, "SecureHandlerStateTemplate")
  header:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  header:SetSize(1, 1)
  header:SetFrameLevel(f:GetFrameLevel() + 4)
  header:SetAttribute("_onstate-vis", VIS_SNIPPET)
  local bg = f:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(f)
  bg:Hide()
  bar.panel, bar.header, bar.bg = f, header, bg
  self.Bars[def.id] = bar
end

-- Each button's actions: state 0 the bar's own page, states 1-18 the pages (Model.Action, with First button).
local function setStates(bar)
  local def = bar.def
  local offset = AB.ctx:Get(Model.Key(bar.id, "offset"))
  for i, b in ipairs(bar.buttons) do
    for page = 1, Model.STATES do b:SetState(page, "action", Model.Action(page, offset, i)) end
    b:SetState(0, "action", Model.Action(def.page, offset, i))
  end
end

local function ensureButtons(bar, n)
  local LAB = AB.LAB
  if not LAB then return end
  local def = bar.def
  local made = false
  for i = #bar.buttons + 1, n do
    local name = Model.ButtonName(def, i)
    local b = LAB:CreateButton(Model.Slot(def.page, i), name, bar.header)
    bar.buttons[i] = b
    if not bar.native then
      local w = b:GetWidth()
      bar.native = (w and w > 0) and w or NATIVE
    end
    AB:RegisterButton(b, { bar = def.id, index = i, label = def.label .. ", button " .. i, kind = "lab",
      target = function() return Model.Binding(def, i) or Model.ClickBinding(name) end })
    made = true
  end
  if made then setStates(bar) end
end

-- The bar's size now (its panel's size()).
function AB:BarSize(id)
  local ctx = self.ctx
  return Model.BarSize(ctx:Get(Model.Key(id, "buttons")), ctx:Get(Model.Key(id, "perRow")), self:Value(id, "size"),
    self:Value(id, "spacing"))
end

-- Lays the buttons out (protected: out of combat).
local function layoutNow(bar)
  local ctx, id = AB.ctx, bar.id
  local n = ctx:Get(Model.Key(id, "buttons"))
  local perRow = ctx:Get(Model.Key(id, "perRow"))
  local size, spacing = AB:Value(id, "size"), AB:Value(id, "spacing")
  ensureButtons(bar, n)
  local header = bar.header
  local scale = size / (bar.native or NATIVE)
  header:SetScale(scale)
  local w, h = Model.BarSize(n, perRow, size, spacing)
  header:SetSize(w / scale, h / scale)
  local grid = Model.Grid(n, perRow, size, spacing, ctx:Get(Model.Key(id, "order")), ctx:Get(Model.Key(id, "firstRow")))
  for i, b in ipairs(bar.buttons) do
    if i <= n then
      if b:GetParent() ~= header then b:SetParent(header) end
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", header, "TOPLEFT", grid[i].x / scale, -grid[i].y / scale)
      b:SetAttribute("statehidden", nil)
      b:Show()
    else
      b:Hide()
      b:SetAttribute("statehidden", true)
      b:SetParent(UIParent)
    end
  end
  ctx:RefitPanel(bar.panelId)
end

-- The visibility driver: set aside while the bars are revealed or the bar is off (protected).
local function applyDriver(bar)
  local h = bar.header
  if not h then return end
  local revealed = AB:Revealed()
  if bar.on == false or revealed then
    if bar.driverOn then
      UnregisterStateDriver(h, "vis")
      bar.driverOn = nil
    end
    -- Forget the last state, so the driver's first state counts as a change when it comes back.
    h:SetAttribute("state-vis", nil)
    h:SetShown(bar.on ~= false)
    return
  end
  local driver = bar.driver or "show"
  if bar.driverOn ~= driver then
    RegisterStateDriver(h, "vis", driver)
    bar.driverOn = driver
  end
end
AB.ApplyDriver = function(_, bar) applyDriver(bar) end

local function applyClicks(bar)
  local ctx = AB.ctx
  local lock, selfCast, focusCast, rightSelf = ctx:Get("lock"), ctx:Get("selfCast"), ctx:Get("focusCast"), ctx:Get("rightSelf")
  local through = ctx:Get(Model.Key(bar.id, "clickThrough"))
  for _, b in ipairs(bar.buttons) do
    b:SetAttribute("buttonlock", lock and true or false)
    b:SetAttribute("unlockedpreventdrag", true)
    b:SetAttribute("checkselfcast", selfCast and true or nil)
    b:SetAttribute("checkfocuscast", focusCast and true or nil)
    b:SetAttribute("*unit2", rightSelf and "player" or nil)
    b:EnableMouse(not through)
  end
end

-- The Advanced background and border behind the whole bar (no frame of its own otherwise).
local function drawShell(bar)
  local ctx, f = AB.ctx, bar.panel
  if not (ctx and f) then return end
  local adv = bar.advanced or {}
  local media = ctx:Media()
  local drew = adv.background ~= nil and media:ApplyArt(bar.bg, adv.background, { kind = "background", within = f })
  bar.bg:SetShown(drew and true or false)
  if adv.border ~= nil or f._ksBorder then media:ApplyBorder(f, adv.border or ":none", { level = 1 }) end
end

function AB:DrawLook(bar)
  if bar.buttons[1] then
    self.Look.Apply(bar.buttons, bar.look, bar.def.action and "action" or bar.id, bar.advanced or {}, bar)
  end
end

-- The host's applyLook for a bar's panel (on enable, on every change, after a theme change, for a preview).
function AB:ApplyLook(id, look, advanced)
  local bar = self.Bars[id]
  if not bar then return end
  bar.look, bar.advanced = look, advanced or {}
  drawShell(bar)
  self:DrawLook(bar)
  -- The look's regions are drawn now; the texts' configuration may wait for combat to end, without a toast.
  self:Configure(id, true)
end

-- Configuration (LibActionButton's: not protected) ----------------------------------------------------------------------
function AB:LabConfig(id)
  local ctx = self.ctx
  local config = Model.LabConfig({
    range = ctx:Get("range"), rangeColor = ctx:Get("rangeColor"), powerColor = ctx:Get("powerColor"),
    showTooltip = ctx:Get("showTooltip"), tooltipCombat = ctx:Get("tooltipCombat"),
    hotkeys = self:Value(id, "hotkeys"), macros = self:Value(id, "macros"), equipped = self:Value(id, "equipped"),
    grid = self:Value(id, "grid") or self:Revealed(), flyout = self:Value(id, "flyout"),
    cooldownNumbers = ctx:Get("cooldownNumbers"), castAnim = ctx:Get("castAnim"),
  })
  self.Text(id, config)
  return config
end

-- quiet: no combat toast (a text or look change: the look is drawn at once, this part follows after combat).
function AB:Configure(id, quiet)
  local bar = self.Bars[id]
  if not (bar and self.ctx) then return end
  if not bar.def.action then
    if bar.refresh then bar.refresh("config", quiet) end
    return
  end
  if not bar.buttons[1] then return end
  -- The library's UpdateConfig sets an attribute on the secure buttons (flyoutDirection): out of combat only.
  self:Secure("config:" .. id, function()
    local config = AB:LabConfig(id)
    for i, b in ipairs(bar.buttons) do
      config.keyBoundTarget = Model.Binding(bar.def, i) or false
      b:UpdateConfig(config)
      -- The library's merge skips a setting whose default is nil, as cooldownCount's is: it goes on the button's own
      -- config, and the numbers are shown or hidden now (the library reads it on its next cooldown update too).
      if b.config then b.config.cooldownCount = config.cooldownCount end
      if config.cooldownCount ~= nil and b.cooldown and b.cooldown.SetHideCountdownNumbers then
        b.cooldown:SetHideCountdownNumbers(not config.cooldownCount)
      end
    end
  end, quiet)
end

function AB:ConfigureAll(quiet)
  for id in pairs(self.Bars) do self:Configure(id, quiet) end
end

function AB:ApplyAlpha(id)
  local bar = self.Bars[id]
  if not bar then return end
  local f = bar.alphaFrame or bar.header
  if not f then return end
  f:SetAlpha(self:Revealed() and 1 or (self:Value(id, "alpha") or 1))
end

-- Protected changes -------------------------------------------------------------------------------------------------------
local function rebind() AB.Keys.Reassign() end
local function repage(id) AB.Paging.Apply(id) end

function AB:ApplyClicks(id)
  local bar = self.Bars[id]
  if not bar then return end
  if not bar.def.action then
    if bar.refresh then bar.refresh("clicks") end
    return
  end
  self:Secure("clicks:" .. id, function() applyClicks(bar) end)
end

-- The bar's visibility: the driver for its header (when it has one) and the host's rule for its panel. quiet: no
-- combat toast (a change the game made: zone, rest, group, role).
local function bake(name) return AB.ctx:Condition(name) end
function AB:ApplyVisibility(id, quiet)
  local bar, ctx = self.Bars[id], self.ctx
  if not (bar and ctx) then return end
  local rule = self:Value(id, "visibility")
  local idle = ctx:Get("idleAlpha")
  if not bar.header then
    ctx:SetPanelVisibility(bar.panelId, rule, { idleAlpha = idle, delay = 4 })
    return
  end
  local prefix = bar.visPrefix
  if self.VisibilityPrefix then
    local more = self.VisibilityPrefix(id)
    if type(more) == "string" and more ~= "" then
      prefix = (type(prefix) == "string" and prefix ~= "") and (prefix .. "; " .. more) or more
    end
  end
  local driver, host, fade = Model.SecureVisibility(rule, bake, prefix, ctx:Get(Model.Key(id, "visMacro")), idle)
  bar.driver = driver
  ctx:SetPanelVisibility(bar.panelId, host, fade)
  self:Secure("vis:" .. id, function() applyDriver(bar) end, quiet)
end

function AB:RefreshVisibility(quiet)
  for id in pairs(self.Bars) do self:ApplyVisibility(id, quiet) end
end

-- An action bar on or off, as its setting says (protected). On: its panel made or brought back, its buttons laid out,
-- configured and drawn.
function AB:ApplyBarNow(id)
  local ctx, def = self.ctx, Model.Def(id)
  if self:IsOn(id) then
    ctx:Panel(Model.PanelId(id), self:BarSpec(def))
    local bar = self.Bars[id]
    if not bar then return end
    bar.on = true
    layoutNow(bar)
    applyClicks(bar)
    self:Configure(id)
    self:DrawLook(bar)
    self:ApplyAlpha(id)
    self:ApplyVisibility(id, true)
  else
    local bar = self.Bars[id]
    if not bar then return end
    bar.on = false
    applyDriver(bar)
    ctx:SetPanelHidden(bar.panelId, true)
  end
  repage(id)
end

function AB:Layout(id)
  local bar = self.Bars[id]
  if not (bar and bar.def.action) then
    if bar and bar.refresh then bar.refresh("layout") end
    return
  end
  self:Secure("layout:" .. id, function()
    if not bar.on then return end
    layoutNow(bar)
    applyClicks(bar)
    AB:Configure(id)
    AB:DrawLook(bar)
    repage(id)
    rebind()
    AB:UpdateDefaults()
  end)
end

-- First button changed: the buttons' actions again.
function AB:ApplyStates(id)
  local bar = self.Bars[id]
  if not (bar and bar.def.action) then return end
  self:Secure("states:" .. id, function()
    setStates(bar)
    repage(id)
  end)
end

-- The default places of the bars nobody moved (the Arrangement), from their sizes now and which are on.
function AB:PanelSize(id)
  local bar = self.Bars[id]
  if Model.IsActionBar(id) then
    local w, h = self:BarSize(id)
    return w, h, self:IsOn(id)
  end
  local on = self:IsOn(id) and (bar == nil or bar.on ~= false)
  if bar and bar.size then
    local ok, w, h = pcall(bar.size)
    if ok and w and h then return w, h, on end
  end
  local w, h = Model.DefaultDims(id)
  return w, h, on
end

function AB:DefaultPlaces()
  return Model.DefaultPlaces(self.ctx:Get("arrangement"), function(id) return AB:PanelSize(id) end)
end

function AB:UpdateDefaults()
  local ctx = self.ctx
  if not ctx then return end
  local places = self:DefaultPlaces()
  for id, bar in pairs(self.Bars) do
    if places[id] then ctx:SetPanelDefault(bar.panelId, places[id]) end
  end
end

-- Revealed (the mover, the binding mode): drivers set aside, full opacity, empty buttons (protected; Plugin.lua).
function AB:RevealBars()
  for id, bar in pairs(self.Bars) do
    applyDriver(bar)
    self:ApplyAlpha(id)
  end
  self:ConfigureAll()
end

-- The panel ---------------------------------------------------------------------------------------------------------------
function AB:TurnOff(id)
  local ctx = self.ctx
  local key = Model.Key(id, "on")
  local before = ctx:GetStored(key)
  ctx:Set(key, false)
  self:Toast(Model.Def(id).label .. " turned off", { kind = "info", sub = "turn it on again under Content, Bars",
    action = { label = "Undo", fn = function() ctx:Set(key, before) end } })
end

-- The popover's actions of a bar: the binding mode on its buttons (keys: a bar whose buttons take keys), Turn off.
function AB:Actions(id, keys)
  local list = {}
  if keys ~= false then
    list[#list + 1] = { label = "Key bindings", hint = "hover a button and press a key; Escape clears it",
      run = function() AB.Keys.Start(id) end }
  end
  list[#list + 1] = { label = "Turn off", hint = "with Undo; it comes back under Content, Bars",
    run = function() AB:TurnOff(id) end }
  return list
end

function AB:Editor(id)
  local ed = self.PagingEditor
  return { label = ed.label or "Paging",
    build = function(parent) return ed.Build(parent, id) end,
    refresh = function(frame) ed.Refresh(frame, id) end }
end

-- The grip drew a new grid (decision 3): per row and buttons from it, and the panel takes their exact size.
function AB:Sized(id, w, h)
  local ctx = self.ctx
  local perRow, _, buttons = Model.FitGrid(w, h, self:Value(id, "size"), self:Value(id, "spacing"))
  ctx:Set(Model.Key(id, "perRow"), perRow)
  ctx:Set(Model.Key(id, "buttons"), buttons)
  self:Layout(id)
end

-- The panel spec, made again on every enable (the host takes every style field from the spec it is given).
function AB:BarSpec(def)
  local id = def.id
  local places = self:DefaultPlaces()
  return {
    title = def.label, chrome = false, secure = true, strata = "MEDIUM", resizable = true, moverOutline = true,
    minSize = { 16, 16 }, maxSize = { 1600, 1600 },
    default = places[id],
    size = function() return AB:BarSize(id) end,
    onSized = function(w, h) AB:Sized(id, w, h) end,
    build = function(f) AB:BuildBar(def, f) end,
    looks = self.Look.LOOKS,
    quick = QUICK[id],
    advanced = { "font", "background", "border" }, advancedArt = true,
    applyLook = function(_, look, advanced) AB:ApplyLook(id, look, advanced) end,
    editor = self:Editor(id),
    actions = self:Actions(id),
  }
end

-- Routes (Main.lua hands them to the host as P.routes) ----------------------------------------------------------------------
local function actionBars(fn)
  for _, def in ipairs(Model.BARS) do
    if AB.Bars[def.id] then fn(def.id) end
  end
end
local function allBars(fn)
  for id in pairs(AB.Bars) do fn(id) end
end

AB.Routes.layout = function(_, key)
  local id = Model.SplitKey(key)
  -- A setting for all bars (Spacing): the other bars that inherit it hear "layout" too (bar.refresh).
  if id then AB:Layout(id) else allBars(function(b) AB:Layout(b) end) end
end
AB.Routes.buttons = function(_, key)
  local id = Model.SplitKey(key)
  if id then AB:ApplyStates(id) end
end
AB.Routes.config = function(_, key)
  local id = Model.SplitKey(key)
  if id then AB:Configure(id) else AB:ConfigureAll() end
end
AB.Routes.alpha = function(_, key)
  local id = Model.SplitKey(key)
  if id then AB:ApplyAlpha(id) else allBars(function(b) AB:ApplyAlpha(b) end) end
end
AB.Routes.clicks = function(_, key)
  local id = Model.SplitKey(key)
  if id then AB:ApplyClicks(id) else allBars(function(b) AB:ApplyClicks(b) end) end
end
AB.Routes.visibility = function(_, key)
  local id = Model.SplitKey(key)
  if id then AB:ApplyVisibility(id) else AB:RefreshVisibility() end
end
AB.Routes.arrangement = function() AB:UpdateDefaults() end
AB.Routes.bars = function(ctx, key)
  local id = Model.SplitKey(key)
  if id and Model.IsActionBar(id) then
    AB:Secure("bar:" .. id, function()
      AB:ApplyBarNow(id)
      rebind()
      AB:UpdateDefaults()
    end)
  elseif id and AB.Routes[id] then
    AB.Routes[id](ctx, key)
    AB:UpdateDefaults()
  end
  AB:ApplyBlizzard()
end

-- The area ----------------------------------------------------------------------------------------------------------------
AB:Area("bars", {
  Enable = function(ctx)
    -- Conditions macros don't have are read into the drivers again when they change (in combat: after it).
    local function rebake() AB:RefreshVisibility(true) end
    ctx:RegisterEvent("PLAYER_ENTERING_WORLD", rebake)
    ctx:RegisterEvent("ZONE_CHANGED_NEW_AREA", rebake, { coalesce = 0.2 })
    ctx:RegisterEvent("PLAYER_UPDATE_RESTING", rebake)
    ctx:RegisterEvent("GROUP_ROSTER_UPDATE", rebake, { coalesce = 0.2 })
    ctx:Listen("KS_ROLE_CHANGED", rebake)
    -- The game's settings the bars show while unset (cvar options: the host writes and restores them).
    ctx:RegisterEvent("CVAR_UPDATE", function(_, name)
      local n = type(name) == "string" and name:lower() or ""
      if n == "alwaysshowactionbars" then AB:ConfigureAll()
      elseif n == "lockactionbars" then allBars(function(b) AB:ApplyClicks(b) end) end
    end)
    AB:Secure("bars", function()
      for _, def in ipairs(Model.BARS) do AB:ApplyBarNow(def.id) end
      rebind()
      AB:UpdateDefaults()
    end, true)
  end,
  Disable = function(ctx)
    ctx:Secure(function()
      for _, def in ipairs(Model.BARS) do
        local bar = AB.Bars[def.id]
        if bar and bar.header then
          if bar.driverOn then UnregisterStateDriver(bar.header, "vis") end
          bar.driverOn = nil
          bar.header:SetAttribute("state-vis", nil)
          bar.header:Hide()
        end
      end
    end)
  end,
})

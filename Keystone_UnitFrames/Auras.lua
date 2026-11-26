-- Keystone unit frames: buffs and debuffs of player, target and focus, and a short debuff row on each party
-- member (docs/UNITFRAMES.md §3.3).
--
-- The game draws them: each row is one of the client's aura containers. While aura restrictions are on (combat,
-- among others) addon code can't read auras at all, but a container still shows them, with their icons, stacks,
-- timers, dispel colors and tooltips. Keystone picks the filters, sizes and placement, and builds the parts of
-- each icon when the container makes it.
--
-- Each frame has a buff row and a debuff row, each with your own auras first (optionally bigger) and then
-- everybody else's; debuffs lead on enemies. A row is attached to its frame (above, below, left or right of it)
-- or sits in the frame's aura panel, placed and sized in the mover. Attached rows are children of the frame's
-- secure unit button: the containers are protected, and as the button's children they follow it wherever the
-- frame goes and hide with it, with nothing to move in combat; they don't fade with it (FadeRows). Once a container
-- lays out auras its size is secret: the only thing anchored to one is the other row on the same side. Icons
-- already made can't be restyled while auras are secret, so a restyle then waits until they aren't.
local _, U = ...
local Model = U.Model
local P = U.Plugin
local K = LibStub("Keystone-1.0")

local isSecret = U.Shared.isSecret
local truthy = U.Shared.truthy
local eventValid = U.Shared.eventValid
local CAST_KEY = U.Shared.CAST_KEY
local AURA, GAP = Model.AURA_ICON, Model.AURA_GAP
local CROP = 0.08
local EDGE = 2           -- the dark edge (and the dispel color on debuffs) around an icon, in icon units
-- A row's maximum line size is a little over its icons' length, so a full row isn't wrapped by a rounding error.
local LINE_SLACK = 0.5
local KINDS = { "buffs", "debuffs" }
local GROUPS = { "mine", "other" }
local FILTER_OF = { buffs = "HELPFUL", debuffs = "HARMFUL" }
local AURA_KEY = { player = "auraPlayer", target = "auraTarget", focus = "auraFocus" }
P.AURA_KEY = AURA_KEY
-- Each kind's settings (Options.lua).
local KIND_KEYS = {
  buffs = { shown = "auraBuffs", size = "auraBuffSize", place = "auraBuffPlace", perRow = "auraBuffPerRow",
            rows = "auraBuffRows" },
  debuffs = { shown = "auraDebuffs", size = "auraDebuffSize", place = "auraDebuffPlace", perRow = "auraDebuffPerRow",
              rows = "auraDebuffRows" },
}

-- Sample icons for the mover; debuffs take the dispel colors in turn ("Only those you can remove" skips none).
local SAMPLES = {
  buffs = { "Interface\\Icons\\Spell_Holy_WordFortitude", "Interface\\Icons\\Spell_Nature_Regeneration",
            "Interface\\Icons\\Spell_Holy_MagicalSentry", "Interface\\Icons\\Spell_Nature_Rejuvenation" },
  debuffs = { "Interface\\Icons\\Spell_Shadow_ShadowWordPain", "Interface\\Icons\\Ability_Warrior_Sunder",
              "Interface\\Icons\\Spell_Shadow_CurseOfTounges" },
}
local SAMPLE_TYPES = { "Magic", "Curse", "Disease", "Poison", "none" }
local SAMPLE_REMOVABLE = { "Magic", "Curse", "Disease", "Poison" }

local function aurasSecret()
  if C_Secrets and C_Secrets.ShouldAurasBeSecret then return truthy(C_Secrets.ShouldAurasBeSecret()) end
  return false
end

-- Whether a unit is out of sight: it can't say whose an aura is then. A hidden answer counts as in sight.
local function outOfSight(unit)
  local visible = UnitIsVisible(unit)
  return truthy(UnitExists(unit)) and not isSecret(visible) and not visible or false
end

local function dispelColor(t)
  local c = DebuffTypeColor and DebuffTypeColor[t]
  if c then return c.r, c.g, c.b end
  local f = Model.DISPEL_COLORS[t] or Model.DISPEL_COLORS.none
  return f[1], f[2], f[3]
end

-- The time left's color by the seconds left (a step curve): the chosen color, the theme's warning red in the last
-- seconds when that is on, and invisible until the time shows (Model.AuraTimeSteps). One curve per combination.
local curves = {}
local function timeCurve(color, from, warn)
  local Theme = P.ctx:Theme()
  local red = warn and Theme:HudHex("poor") or ""
  local key = color .. "|" .. from .. "|" .. red
  local curve = curves[key]
  if curve == nil then
    curve = false
    if C_CurveUtil and C_CurveUtil.CreateColorCurve and Enum.LuaCurveType then
      local r, g, b = K.HexToRGB(color)
      local wr, wg, wb = K.HexToRGB(red)
      curve = C_CurveUtil.CreateColorCurve()
      curve:SetType(Enum.LuaCurveType.Step)
      for _, step in ipairs(Model.AuraTimeSteps(from, warn)) do
        if step.color == "warn" then curve:AddPoint(step.at, CreateColor(wr, wg, wb, 1))
        else curve:AddPoint(step.at, CreateColor(r, g, b, step.color == "hidden" and 0 or 1)) end
      end
    end
    curves[key] = curve
  end
  return curve
end

-- The number formats for the time left (Model.AuraTimeRules), each made once: "long" with minutes and hours, and
-- "short" in seconds only. The long one's rules divide the seconds through a rule's components; a client that
-- doesn't keep the components would write the seconds with an "m" after them, so the rules are read back, and
-- when the components are gone the long format counts as unavailable (false).
local formatters = {}
local function timeFormatter(long)
  local key = long and "long" or "short"
  local f = formatters[key]
  if f ~= nil then return f end
  f = false
  if C_StringUtil and C_StringUtil.CreateNumericRuleFormatter and Enum.NumericRuleFormatRounding then
    local ok, made = pcall(C_StringUtil.CreateNumericRuleFormatter)
    if ok and made then
      local set = pcall(made.SetBreakpoints, made, Model.AuraTimeRules(long, Enum.NumericRuleFormatRounding.Down))
      if set and long then
        set = false
        local read, got = pcall(made.GetBreakpoints, made)
        for _, rule in ipairs(read and type(got) == "table" and got or {}) do
          if type(rule.components) == "table" and rule.components[1] then set = true end
        end
      end
      if set then f = made end
    end
  end
  formatters[key] = f
  return f
end

-- Whether the time can be written in minutes and hours on this client.
function P:AuraTimeLong()
  return timeFormatter(true) and true or false
end

-- From how many seconds the time shows on this client: without the long format nothing shows above five minutes
-- (Always would write half an hour as 1800).
local SHORT_MAX = 300
local function timeFrom(from)
  if from and from > SHORT_MAX and not timeFormatter(true) then return SHORT_MAX end
  return from
end

-- The time left on an icon: the number format, and its color by the seconds left when the color changes (hidden
-- until the time shows, red in the last seconds). A time that always shows in one color needs no curve: the font
-- string's own color does it.
local function countdownOptions(style)
  local from = timeFrom(style.timeFrom) or math.huge
  local opts = {}
  local f = from > 60 and timeFormatter(true) or timeFormatter(false)
  if f then opts.textFormatter = f end
  if from < math.huge or style.timeWarn then
    local curve = timeCurve(style.timeColor or P.ctx:Theme():HudHex("value"), from, style.timeWarn)
    if curve and Enum.DurationTextBindingProperty then
      opts.textColor = { curve = curve, property = Enum.DurationTextBindingProperty.RemainingDuration }
    end
  end
  return opts
end

-- Icons ------------------------------------------------------------------------------------------------------
-- The style of a group's icons from a frame's settings (read: the frame's own, or those for all frames for the
-- party's rows): size in icon units (bigger for your own when big), swipe, time left, stack count, and the font
-- and text style of both texts (font: the file, nil for the theme's number font; textStyle: nil for Keystone's).
local function iconStyle(style, read, big, look)
  style.size = big and math.floor(AURA * (1 + read("auraBigBy") / 100) + 0.5) or AURA
  style.swipe = read("auraSwipe")
  style.timeFrom = Model.AuraTimeFrom(read("auraTimeShown"))
  style.timeSize = read("auraTimeSize")
  style.timePlace = read("auraTimePlace")
  style.timeColor = read("auraTimeColor")
  style.timeWarn = read("auraTimeWarn")
  style.font = K:FontPath(read("auraTextFont"))
  local textStyle = read("auraTextStyle")
  style.textStyle = textStyle ~= "keystone" and textStyle or nil
  style.stacks = read("auraStacks")
  style.stackSize = read("auraStackSize")
  style.stackPlace = read("auraStackPlace")
  style.edge = { Model.AuraEdge(look) }
end

-- Sizes, swipe, time left and stack count of one icon. Only while auras aren't secret (see RestyleAuras).
function P:StyleAuraButton(button, style)
  button:SetSize(style.size, style.size)
  -- The edge in the look's color (debuffs draw their dispel color over it).
  if button.Edge and style.edge then button.Edge:SetColorTexture(unpack(style.edge)) end
  local cd = button.Cooldown
  button.CooldownHolder:SetAlpha(style.swipe and 1 or 0)
  cd:SetDrawSwipe(style.swipe and true or false)
  local Theme = self.ctx:Theme()
  local scale = style.size / AURA
  -- The aura text font in place of the number font, outlined over the icon.
  Theme:ApplyFont("number", Model.AuraTextSize(Model.AURA_STACK_TEXT, style.stackSize, scale), style.font, true,
    style.textStyle, button.Count)
  local corner = Model.AuraTextPoint(style.stackPlace, "br")
  button.Count:ClearAllPoints()
  button.Count:SetPoint(corner.point, corner.x, corner.y)
  button.Count:SetJustifyH(corner.justify)
  -- The container keeps setting the count; hiding its holder hides it whatever the count.
  button.TextHolder:SetAlpha(style.stacks == false and 0 or 1)
  Theme:ApplyFont("number", Model.AuraTextSize(Model.AURA_TIME_TEXT, style.timeSize, scale), style.font, true,
    style.textStyle, button.Countdown)
  local at = Model.AuraTextPoint(style.timePlace, "t")
  button.Countdown:ClearAllPoints()
  button.Countdown:SetPoint(at.point, at.x, at.y)
  button.Countdown:SetJustifyH(at.justify)
  button.Countdown:SetTextColor(K.HexToRGB(style.timeColor or Theme:HudHex("value")))
  if style.timeFrom then
    button:SetDurationText(button.Countdown, countdownOptions(style))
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
  local npath, flags = P.ctx:Theme():ElementFont("number", nil, true)
  button.Count:SetFont(npath, Model.AURA_STACK_TEXT, flags)
  button.Countdown:SetFont(npath, Model.AURA_TIME_TEXT, flags)

  button:SetIcon(button.Icon)
  button:SetApplicationCount(button.Count)
  button:SetDurationCooldown(cd)
  if kind == "buffs" and a.def.id == "player" then button:SetCancelAuraButtons("RightButtonUp") end
  button:SetTooltipAnchorPoint(a.def.id == "target" and "ANCHOR_TOPRIGHT" or "ANCHOR_TOPLEFT")
  P:StyleAuraButton(button, style)
end

-- Rows -------------------------------------------------------------------------------------------------------
-- The client couldn't make a row (no aura containers, or a group refused): logged, told once, and no rows are made
-- again this session.
local function aurasUnavailable(message)
  P.ctx:Log("WARN", message)
  P.ctx:Feedback("toast", { text = "Unit Frames: auras unavailable", sub = "See /ks diag", kind = "warning", priority = "low" })
  P.aurasUnsupported = true
end

-- A frame's rows, made once its unit button exists (b). Out of combat: the containers are protected.
function P:BuildAuras(def, b)
  if self.aurasUnsupported or self.auras[def.id] then return end
  local a = { def = def, unit = def.unit, button = b, style = { buffs = {}, debuffs = {} }, hostile = false,
              outOfSight = false, samples = {}, attached = {} }
  -- Made once: the new order after a change of hostility waits for combat to end (regroup).
  a.arrange = function() P:ArrangeAuras(a) end
  for _, kind in ipairs(KINDS) do
    local ok, c = pcall(CreateFrame, "AuraContainer", nil, b, "CustomAuraContainerTemplate, DisableUntrustedLayoutScriptsTemplate")
    if not ok or not c then return aurasUnavailable("aura rows aren't available on this client: " .. tostring(c)) end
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
      if not added then return aurasUnavailable("aura rows couldn't be set up: " .. tostring(err)) end
    end
    c:SetEnabled(false)
    a[kind] = c
  end

  -- Samples for the mover, one holder per row, so the rows can be set up with nothing targeted. An attached row's
  -- holder sits outside the frame's mover box, so it takes the click that opens the frame's Auras tab itself.
  local W = self.ctx:UI()
  for _, kind in ipairs(KINDS) do
    local h = CreateFrame("Button", nil, b)
    h:Hide()
    h:RegisterForClicks("LeftButtonUp")
    h:SetScript("OnClick", function() if P.moverOn then P:OpenFrameSettings(def.id, "auras") end end)
    W.Tip(h, def.title .. (kind == "buffs" and " buffs" or " debuffs"), "Click for this frame's aura settings.")
    h.icons = {}
    a.samples[kind] = h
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
  local L = a.layout or {}
  local f = self.ctx:PanelFrame(Model.AuraPanelId(id))
  local parts = {
    ("auras %s: on=%s unit=%s exists=%s hostile=%s oos=%s"):format(id, tostring(self:AurasOn(id)), a.unit,
      show(UnitExists(a.unit)), tostring(a.hostile), tostring(a.outOfSight)),
    ("panel shown=%s visible=%s alpha=%s size=%sx%s left=%s bottom=%s"):format(ask(f, "IsShown"), ask(f, "IsVisible"),
      ask(f, "GetAlpha"), ask(f, "GetWidth"), ask(f, "GetHeight"), ask(f, "GetLeft"), ask(f, "GetBottom")),
  }
  for _, kind in ipairs(KINDS) do
    local c, K = a[kind], L[kind] or {}
    parts[#parts + 1] = ("%s %s/%s budget=%s shown=%s visible=%s scale=%s mine=%s other=%s"):format(kind, tostring(K.shown),
      tostring(K.place), tostring(K.count), ask(c, "IsShown"), ask(c, "IsVisible"), ask(c, "GetScale"),
      ask(c, "GetAuraGroupFrameCount", "mine"), ask(c, "GetAuraGroupFrameCount", "other"))
  end
  -- The time left: what is asked for, and which number format the client took (long: minutes and hours).
  parts[#parts + 1] = ("time shown=%s format=%s curve=%s"):format(tostring(self:Opt(a.def, "auraTimeShown")),
    timeFormatter(true) and "long" or (timeFormatter(false) and "seconds" or "none"),
    tostring(C_CurveUtil ~= nil and C_CurveUtil.CreateColorCurve ~= nil))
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

-- Whether a frame shows auras: the frame and its aura toggle on, and buffs or debuffs shown.
function P:AurasOn(id)
  local key, def = AURA_KEY[id], Model.BY_ID[id]
  if not key or not def then return false end
  local ctx = self.ctx
  if not (ctx:Get(P.SHOW_KEY[id]) and ctx:Get(key)) then return false end
  return self:Opt(def, "auraBuffs") ~= "off" or self:Opt(def, "auraDebuffs") ~= "off"
end

-- Whether a frame's aura panel is needed: a row shown in it.
function P:AuraPanelWanted(def)
  if not self:AurasOn(def.id) then return false end
  for _, kind in ipairs(KINDS) do
    local keys = KIND_KEYS[kind]
    if self:Opt(def, keys.shown) ~= "off" and self:Opt(def, keys.place) == "panel" then return true end
  end
  return false
end

-- Room to leave between the frame and an attached row: the target's combo pips over its top edge, and a cast
-- bar riding above or below the frame (Cast.lua: PlaceCast sets where).
function P:AuraClearance(def)
  local top, bottom, side = (def.combo and self:Opt(def, "comboPoints")) and 14 or 6, 4, 4
  local cb, key = self.casts[def.id], CAST_KEY[def.id]
  if cb and key and self.ctx:Get(key) and (cb.attached == "above" or cb.attached == "below") then
    local h = self:Opt(def, "castH") + self:LookOf(def).castPad
    if cb.attached == "above" then top = top + h + 4 else bottom = bottom + h + 3 end
  end
  return top, bottom, side
end

-- Where and how big each row is, from the frame's settings: { buffs = row, debuffs = row, frameW, frameH, top,
-- bottom, side }. A row: shown (an AURA_SHOWN value), size, scale, gap (between icons, on screen), place, up,
-- fromLeft, corner, host (the frame's unit button, or the aura panel; nil when it isn't there), perRow, rows,
-- count (each group's budget) and width (its full length, on screen).
function P:AuraLayout(a)
  local def, b = a.def, a.button
  local panel = self.ctx:PanelFrame(Model.AuraPanelId(def.id))
  local fw, fh = b:GetWidth(), b:GetHeight()
  if not (fw and fw > 0 and fh and fh > 0) then fw, fh = def.default.w, def.default.h end
  local grow, fill = self:Opt(def, "auraGrow"), self:Opt(def, "auraFill")
  local layout = { frameW = fw, frameH = fh }
  layout.top, layout.bottom, layout.side = self:AuraClearance(def)
  for _, kind in ipairs(KINDS) do
    local keys = KIND_KEYS[kind]
    local L = { shown = self:Opt(def, keys.shown), size = self:Opt(def, keys.size), place = self:Opt(def, keys.place) }
    L.scale = L.size / AURA
    L.gap = GAP * L.scale
    -- place: the cell picked on the grid; side: the frame's side it stands for, and for a corner where it starts.
    local from
    L.side, from = Model.AuraSpot(L.place)
    L.up, L.fromLeft = Model.AuraGrowth(L.side, grow, fill, from)
    L.corner = Model.AuraCorner(L.up, L.fromLeft)
    -- In its own panel the row is laid out the same way; the panel takes its size from the rows (P:AuraPanelSize).
    if L.place == "panel" then L.host = panel else L.host = b end
    layout[kind] = L
  end
  -- The two kinds at the two corners of one edge share that line: each takes half of it when its icons per row
  -- are left to fit.
  local B, D = layout.buffs, layout.debuffs
  local shared = B.shown ~= "off" and D.shown ~= "off" and B.side == D.side and B.place ~= D.place
    and (B.side == "above" or B.side == "below")
  for _, kind in ipairs(KINDS) do
    local L, keys = layout[kind], KIND_KEYS[kind]
    L.perRow = Model.AuraPerRow(self:Opt(def, keys.perRow), L.side, fw, L.size, L.gap, shared)
    L.rows = self:Opt(def, keys.rows)
    L.width = Model.AuraLineSize(L.perRow, L.size, L.gap)
    L.count = L.perRow * L.rows
  end
  return layout
end

-- A frame's own aura panel -------------------------------------------------------------------------------------
-- The rows shown in the panel, as Model.AuraPanelSize and Model.AuraPanelFit take them.
local function panelRows(layout)
  local out = {}
  for _, kind in ipairs(KINDS) do
    local L = layout[kind]
    if L.place == "panel" and L.shown ~= "off" then
      out[kind] = { perRow = L.perRow, rows = L.rows, size = L.size, gap = L.gap }
    end
  end
  return out
end

-- The panel's size: its rows' (the panel's size function). nil before the rows are built.
function P:AuraPanelSize(def)
  local a = self.auras[def.id]
  if not a then return end
  local rows = panelRows(self:AuraLayout(a))
  if not (rows.buffs or rows.debuffs) then return end
  return Model.AuraPanelSize(rows.buffs, rows.debuffs)
end

-- The panel's corner was dragged in the mover and let go: the icons per row and rows that fit the new size become
-- this frame's own settings (another frame's rows stay as they are), and the panel then takes their exact size.
function P:AuraPanelSized(def, w, h)
  local a = self.auras[def.id]
  if not a then return end
  local rows = panelRows(self:AuraLayout(a))
  local fit = Model.AuraPanelFit(w, h, rows.buffs, rows.debuffs)
  local scope = Model.ScopeOf(def)
  for _, kind in ipairs(KINDS) do
    local now, new, keys = rows[kind], fit[kind], KIND_KEYS[kind]
    if now and new then
      if new.perRow ~= now.perRow then self.ctx:Set(Model.OwnKey(scope, keys.perRow), new.perRow) end
      if new.rows ~= now.rows then self.ctx:Set(Model.OwnKey(scope, keys.rows), new.rows) end
    end
  end
end

-- The rows again after a change of their settings or of the frame's size. With a panel of their own the panel
-- takes its new size first, and its resize handler sets the rows up (UnitFrames.lua); else they are set up here.
-- Out of combat.
function P:ReconfigureAuras(a)
  if not a then return end
  local def = a.def
  local aid = Model.AuraPanelId(def.id)
  if self.made[aid] and self:AuraPanelWanted(def) then
    self.ctx:RefitPanel(aid)
  else
    self:ConfigureAuras(a)
  end
end

-- Places each kind's row by the frame's layout: rows (the containers, or the mover's sample holders) by kind;
-- scaled: the rows are scaled to their icon size (the containers), so their offsets are in their own units.
-- First the row next to the frame or in the panel's corner (debuffs first on enemies), and a second row on the
-- same side follows it. A kind that is off is left where it is.
local function placeRows(a, rows, scaled, hostile)
  local layout = a.layout
  local first, second = "buffs", "debuffs"
  if hostile then first, second = second, first end
  local last = {}
  for _, kind in ipairs({ first, second }) do
    local L, row = layout[kind], rows[kind]
    if L.host and L.shown ~= "off" then
      local s = scaled and L.scale or 1
      row:ClearAllPoints()
      local prev = last[L.place]
      if prev then
        local point, rel = Model.AuraStack(L.up, L.fromLeft)
        local gap = scaled and GAP or L.gap
        row:SetPoint(point, prev, rel, 0, L.up and gap or -gap)
      elseif L.place == "panel" then
        row:SetPoint(L.corner, L.host, L.corner, 0, 0)
      else
        local point, x, y = Model.AuraAttach(L.side, layout.frameW, layout.frameH, { up = L.up, fromLeft = L.fromLeft,
          width = L.width, top = layout.top, bottom = layout.bottom, side = layout.side })
        row:SetPoint(point, L.host, "TOPLEFT", x / s, y / s)
      end
      last[L.place] = row
    end
  end
end

-- Size, flow, filters and placement of a frame's rows. Out of combat (it rescales and moves the containers). In the
-- mover the containers rest and the samples show what the settings give.
function P:ConfigureAuras(a)
  if not a then return end
  local def = a.def
  local on = self:AurasOn(def.id)
  a.preview = (self.moverOn and on) or nil
  a.layout = self:AuraLayout(a)
  local look = self:Opt(def, "look")
  local function read(key) return P:Opt(def, key) end
  local Flow = AnchorUtil and AnchorUtil.FlowDirection
  for _, kind in ipairs(KINDS) do
    local c, L = a[kind], a.layout[kind]
    local shown = on and not a.preview and L.shown ~= "off" and L.host ~= nil
    c:SetEnabled(shown)
    if L.host then c:SetParent(L.host) end
    -- Attached: opaque through the frame's fades (FadeRows); in its own panel it fades with the panel.
    a.attached[kind] = L.host == b
    c:SetIgnoreParentAlpha(a.attached[kind])
    if not a.attached[kind] then c:SetAlpha(1) end
    c:SetShown(shown)
    if shown then
      c:SetScale(L.scale)
      if AnchorUtil and AnchorUtil.FlowLayoutAxis then c:SetFlowLayoutAxis(AnchorUtil.FlowLayoutAxis.Horizontal) end
      c:SetFlowLayoutAnchorPoint(L.corner)
      if Flow then c:SetFlowLayoutGrowthDirection(L.fromLeft and Flow.Right or Flow.Left, L.up and Flow.Up or Flow.Down) end
      c:SetFlowLayoutMaximumLineSize(L.width / L.scale + LINE_SLACK)
    end
    for group, style in pairs(a.style[kind]) do
      iconStyle(style, read, group == "mine" and read("auraBigMine"), look)
    end
  end
  self:FadeRows(def.id)
  self:AuraFilters(a)
  self:ArrangeAuras(a)
  self:RestyleAuras(a)
  if a.preview then
    self:FillAuraSamples(a)
  else
    for _, kind in ipairs(KINDS) do a.samples[kind]:Hide() end
  end
end

function P:AuraFilters(a)
  for _, kind in ipairs(KINDS) do
    local c, L = a[kind], a.layout[kind]
    local mode = L.host and L.shown or "off"
    for group, g in pairs(Model.AuraFilters(kind, mode, a.hostile, a.outOfSight, L.count)) do
      c:SetAuraGroupFilterString(group, g.filter)
      c:SetAuraGroupMaxFrameCount(group, g.count)
    end
  end
end

-- An empty row has no size, so the row after it on the same side simply takes its place. Out of combat.
function P:ArrangeAuras(a)
  a.arrangeQueued = nil
  placeRows(a, a, true, a.hostile)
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

-- Hostility and sight of the rows' unit regroup them: the filters at once, and which row sits next to the frame
-- (debuffs first on enemies) once out of combat, since the containers are moved out of combat only, like their size
-- (ConfigureAuras). Returns whether either changed.
local function regroup(a)
  local unit = a.unit
  local hostile = truthy(UnitExists(unit)) and truthy(UnitCanAttack("player", unit)) or false
  local away = outOfSight(unit)
  if hostile == a.hostile and away == a.outOfSight then return false end
  local flipped = hostile ~= a.hostile
  a.hostile, a.outOfSight = hostile, away
  P:AuraFilters(a)
  if flipped and not a.arrangeQueued then
    a.arrangeQueued = true
    P.ctx:Secure(a.arrange)
  end
  return true
end

-- Points the rows at the frame's unit and refreshes them. Call it whenever the unit behind the token may have
-- changed (the containers follow UNIT_AURA by themselves, not target changes).
function P:AuraUnit(id)
  local pa = self.partyAuras[id]
  if pa then return self:PartyAuraUnit(pa) end
  local a = self.auras[id]
  if not a then
    if self:AurasOn(id) then self:AuraDiagnose(id) end
    return
  end
  if not self:AurasOn(id) or a.preview then return end
  regroup(a)
  for _, kind in ipairs(KINDS) do
    a[kind]:SetUnit(a.unit)
    a[kind]:UpdateAllAuras()
  end
  self:AuraDiagnose(id)
end

-- The same unit's flags or faction changed (UNIT_FLAGS, UNIT_FACTION): of the rows, only a change of hostility or
-- sight matters, and only then are they refreshed. The party's rows don't depend on hostility.
function P:AuraRegroup(id)
  local pa = self.partyAuras[id]
  if pa then return self:PartyAuraSight(pa) end
  local a = self.auras[id]
  if not a or a.preview or not self:AurasOn(id) then return end
  if regroup(a) then
    for _, kind in ipairs(KINDS) do a[kind]:UpdateAllAuras() end
  end
end

-- A unit going in or out of sight has no event: checked on the frames' ticker.
function P:AuraSight(id)
  local a = self.auras[id]
  if not a or a.preview or not self:AurasOn(id) then return end
  local away = outOfSight(a.unit)
  if away ~= a.outOfSight then
    a.outOfSight = away
    self:AuraFilters(a)
  end
end

-- Rows and the frame's fades -----------------------------------------------------------------------------------
-- A row attached to a frame stays opaque through the frame's range fade (its unit button's alpha) and its idle fade
-- (its panel's): the container ignores its parents' alpha and takes its own from the panel's (Model.AuraRowAlpha),
-- so it still goes with a frame its visibility rules make invisible in combat; a hidden frame hides it as before.
-- Alpha may change on the protected containers in combat, as the range fade's does on the unit buttons; whose alpha
-- they ignore is set with their parent, out of combat (ConfigureAuras). The party's rows do the same through their
-- clip frame. A row in its frame's own aura panel fades with that panel, as any panel's content does.

-- The attached rows of a frame (id: player, target, focus, or "party" for the party's rows) at the opacity its
-- panel's alpha gives them; alpha nil: the panel's alpha now.
function P:FadeRows(id, alpha)
  local pid = id == "party" and Model.PARTY_PANEL or Model.PanelId(id)
  if alpha == nil then
    local f = self.ctx:PanelFrame(pid)
    alpha = f and f:GetAlpha() or 1
  end
  local row = Model.AuraRowAlpha(alpha, self.ctx:Get("idleAlpha"))
  if id == "party" then
    for _, pa in pairs(self.partyAuras) do pa.panel:SetAlpha(row) end
    return
  end
  local a = self.auras[id]
  if not a then return end
  for _, kind in ipairs(KINDS) do
    if a.attached[kind] then a[kind]:SetAlpha(row) end
  end
end

-- Follows a panel's alpha (the host's visibility and idle fade set it) with the rows attached to its frames. Once
-- per enable for each panel: teardown empties the hook's list (P.alphaWatched is new on every enable).
function P:WatchPanelAlpha(id)
  local pid = id == "party" and Model.PARTY_PANEL or Model.PanelId(id)
  local f = self.alphaWatched[pid] == nil and self.ctx:PanelFrame(pid)
  if not f then return end
  self.alphaWatched[pid] = true
  self.ctx:Hook(f, "SetAlpha", function(_, alpha) P:FadeRows(id, alpha) end)
end

-- Mover samples ---------------------------------------------------------------------------------------------
-- One sample icon of a row's holder: an edge, the icon, a stack count and time left.
local function sampleIcon(holder, i)
  local s = holder.icons[i]
  if s then return s end
  s = CreateFrame("Frame", nil, holder)
  s.edge = s:CreateTexture(nil, "BACKGROUND")
  s.edge:SetAllPoints()
  s.tex = s:CreateTexture(nil, "ARTWORK")
  s.tex:SetPoint("TOPLEFT", 1, -1)
  s.tex:SetPoint("BOTTOMRIGHT", -1, 1)
  s.tex:SetTexCoord(CROP, 1 - CROP, CROP, 1 - CROP)
  s.count = s:CreateFontString(nil, "OVERLAY")
  s.countdown = s:CreateFontString(nil, "OVERLAY")
  s.countdown:SetPoint("TOP", 0, -2)
  holder.icons[i] = s
  return s
end

-- What the rows will look like with the settings: as many icons as each row holds (your own first, bigger when
-- set), in its size, place, direction and rows, with stack counts and time left on some of them.
function P:FillAuraSamples(a)
  local def, layout = a.def, a.layout
  local Theme = self.ctx:Theme()
  local function read(key) return P:Opt(def, key) end
  local bigBy = read("auraBigMine") and read("auraBigBy") or 0
  local stacks, from = read("auraStacks"), timeFrom(Model.AuraTimeFrom(read("auraTimeShown")))
  local long = from and from > 60 and P:AuraTimeLong()
  local font = K:FontPath(read("auraTextFont"))
  local textStyle = read("auraTextStyle")
  if textStyle == "keystone" then textStyle = nil end
  local at = Model.AuraTextPoint(read("auraTimePlace"), "t")
  local corner = Model.AuraTextPoint(read("auraStackPlace"), "br")
  local er, eg, eb, ea = Model.AuraEdge(read("look"))
  local vr, vg, vb = K.HexToRGB(read("auraTimeColor"))
  local wr, wg, wb = Theme:Hud("poor")
  local warn = read("auraTimeWarn")
  for _, kind in ipairs(KINDS) do
    local L, holder = layout[kind], a.samples[kind]
    if L.host and L.shown ~= "off" then
      holder:SetParent(L.host)
      -- In its own panel the panel's mover box takes the clicks (and the drags).
      holder:EnableMouse(L.place ~= "panel")
      local sizes = {}
      for i = 1, math.min(L.count, Model.AURA_SAMPLES_MAX) do sizes[i] = L.size end
      sizes[1] = math.floor(L.size * (1 + bigBy / 100) + 0.5)
      local list, w, h = Model.AuraFlow(sizes, L.width, L.gap, L.rows)
      holder:SetSize(math.max(1, w), math.max(1, h))
      local sx, sy = L.fromLeft and 1 or -1, L.up and 1 or -1
      local types = L.shown == "dispel" and SAMPLE_REMOVABLE or SAMPLE_TYPES
      local icons = SAMPLES[kind]
      for i, p in ipairs(list) do
        local s = sampleIcon(holder, i)
        s:ClearAllPoints()
        s:SetPoint(L.corner, holder, L.corner, sx * p.x, sy * p.y)
        s:SetSize(p.size, p.size)
        s.tex:SetTexture(icons[(i - 1) % #icons + 1])
        if kind == "debuffs" then s.edge:SetColorTexture(dispelColor(types[(i - 1) % #types + 1]))
        else s.edge:SetColorTexture(er, eg, eb, ea) end
        local scale = p.size / AURA
        Theme:ApplyFont("number", Model.AuraTextSize(Model.AURA_STACK_TEXT, read("auraStackSize"), scale), font, true,
          textStyle, s.count)
        s.count:ClearAllPoints()
        s.count:SetPoint(corner.point, corner.x, corner.y)
        s.count:SetJustifyH(corner.justify)
        s.count:SetText(stacks and i % 3 == 2 and tostring(i % 4 + 2) or "")
        Theme:ApplyFont("number", Model.AuraTextSize(Model.AURA_TIME_TEXT, read("auraTimeSize"), scale), font, true,
          textStyle, s.countdown)
        s.countdown:ClearAllPoints()
        s.countdown:SetPoint(at.point, at.x, at.y)
        s.countdown:SetJustifyH(at.justify)
        local left = Model.AuraTimeSample(i, from)
        if warn and left and left < Model.AURA_TIME_WARN then s.countdown:SetTextColor(wr, wg, wb)
        else s.countdown:SetTextColor(vr, vg, vb) end
        s.countdown:SetText(left and Model.AuraTimeText(left, long) or "")
        s:Show()
      end
      for i = #list + 1, #holder.icons do holder.icons[i]:Hide() end
      holder:Show()
    else
      holder:Hide()
    end
  end
  placeRows(a, a.samples, false, false)
end

-- The mover turned on or off (P.moverOn): the rows show their samples or go back to the units.
function P:AuraPreview()
  for id, a in pairs(self.auras) do
    local was = a.preview
    self:ConfigureAuras(a)
    if was and not a.preview then self:AuraUnit(id) end
  end
end

function P:AurasOff()
  for _, a in pairs(self.auras) do
    a.preview = nil
    for _, kind in ipairs(KINDS) do
      a.samples[kind]:Hide()
      a[kind]:SetEnabled(false)
    end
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

-- The party follows the debuff settings for all frames: what they show, their size, stack count and time left.
function P:PartyDebuffsOn()
  local ctx = self.ctx
  return ctx:Get("showParty") and ctx:Get("auraParty") and ctx:Get("auraDebuffs") ~= "off" or false
end

-- Only the debuffs you can remove: the party's own setting, or Debuffs shown for all frames.
function P:PartyOnlyDispel()
  local ctx = self.ctx
  return ctx:Get("auraPartyDispel") or ctx:Get("auraDebuffs") == "dispel"
end

-- Out of combat (it creates frames on a secure button).
function P:BuildPartyDebuffs(b)
  if self.aurasUnsupported or self.partyAuras[b.def.id] then return end
  local clip = CreateFrame("Frame", nil, b)
  clip:SetClipsChildren(true)
  clip:SetFrameLevel(b:GetFrameLevel() + 6)
  -- Opaque through the member's range fade and the party's idle fade (FadeRows).
  clip:SetIgnoreParentAlpha(true)
  local a = { party = true, def = b.def, unit = b.unit, button = b, panel = clip, style = { debuffs = {} },
              outOfSight = false, count = { debuffs = Model.PARTY_DEBUFFS } }
  local ok, c = pcall(CreateFrame, "AuraContainer", nil, clip, "CustomAuraContainerTemplate, DisableUntrustedLayoutScriptsTemplate")
  if not ok or not c then return aurasUnavailable("party debuff rows couldn't be set up: " .. tostring(c)) end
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
    if not added then return aurasUnavailable("party debuff rows couldn't be set up: " .. tostring(err)) end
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
  local size = ctx:Get("auraDebuffSize")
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
  local function read(key) return ctx:Get(key) end
  for _, style in pairs(a.style.debuffs) do iconStyle(style, read, false, self:Opt(a.def, "look")) end
  self:FadeRows("party")
  self:PartyDebuffFilters(a)
  self:RestyleAuras(a)
  if a.preview then self:FillPartyDebuffSamples(a) end
end

function P:PartyDebuffFilters(a)
  local groups = Model.PartyDebuffFilters(self:PartyOnlyDispel(), a.outOfSight, a.count.debuffs)
  for group, g in pairs(groups) do
    a.debuffs:SetAuraGroupFilterString(group, g.filter)
    a.debuffs:SetAuraGroupMaxFrameCount(group, g.count)
  end
end

-- Points the row at the member's unit and refreshes it (the unit behind party1..4 changes with the roster).
function P:PartyAuraUnit(a)
  if not a or a.preview or not a.button.enabled or not self:PartyDebuffsOn() then return end
  self:PartyAuraSight(a)
  a.debuffs:SetUnit(a.unit)
  a.debuffs:UpdateAllAuras()
end

-- Going in or out of sight has no event: checked on the frames' ticker.
function P:PartyAuraSight(a)
  if a.preview or not a.button.enabled or not self:PartyDebuffsOn() then return end
  local away = outOfSight(a.unit)
  if away ~= a.outOfSight then
    a.outOfSight = away
    self:PartyDebuffFilters(a)
  end
end

-- The test party's debuffs, with their dispel type's color on the edge ("Only dispellable" drops the untyped).
function P:FillPartyDebuffSamples(a)
  local ctx = self.ctx
  local m = self:TestMember(a.button)
  local only = self:PartyOnlyDispel()
  local size = ctx:Get("auraDebuffSize")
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
      local r, g, bl = dispelColor(d.type)
      s.edge:SetColorTexture(r, g, bl, 1)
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

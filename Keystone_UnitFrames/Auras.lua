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
local CAST_KEY = U.Shared.CAST_KEY
local aurasSecret, outOfSight, dispelColor = U.Shared.aurasSecret, U.Shared.outOfSight, U.Shared.dispelColor
local timeFrom, timeFormatter, auraTexts = U.Shared.timeFrom, U.Shared.timeFormatter, U.Shared.auraTexts
local atScale, iconStyle, initButton = U.Shared.atScale, U.Shared.iconStyle, U.Shared.initAuraButton
local aurasUnavailable = U.Shared.aurasUnavailable
local AURA, GAP = Model.AURA_ICON, Model.AURA_GAP
local CROP = 0.08 -- the mover's sample icons, cropped as the icons are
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
  -- holder sits outside the frame's mover box, so it takes the click that opens the row in the frame editor itself.
  local W = self.ctx:UI()
  for _, kind in ipairs(KINDS) do
    local h = CreateFrame("Button", nil, b)
    h:Hide()
    h:RegisterForClicks("LeftButtonUp")
    h:SetScript("OnClick", function()
      if P.previews.mover then P:OpenEditor(def.id, kind, Model.LAYOUT_DEFAULT) end
    end)
    W.Tip(h, def.title .. (kind == "buffs" and " buffs" or " debuffs"), "click: this row in the frame editor")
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
  if not (P:Get(P.SHOW_KEY[id]) and P:Get(key)) then return false end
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
  if cb and key and self:Get(key) and (cb.attached == "above" or cb.attached == "below") then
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
  a.preview = (self:PreviewOn() and on) or nil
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
    a.attached[kind] = L.host == a.button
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
  local row = Model.AuraRowAlpha(alpha, self:Get("idleAlpha"))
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
  local timeText, stackText = auraTexts(read)
  local at = Model.AuraTextPoint(timeText.place, "t")
  local corner = Model.AuraTextPoint(stackText.place, "br")
  local er, eg, eb, ea = Model.AuraEdge(read("look"))
  local vr, vg, vb = K.HexToRGB(timeText.color or Theme:HudHex("value"))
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
        Theme:ApplyText(atScale(stackText, Model.AURA_STACK_TEXT, scale), s.count)
        s.count:ClearAllPoints()
        s.count:SetPoint(corner.point, corner.x, corner.y)
        s.count:SetJustifyH(corner.justify)
        s.count:SetText(stacks and i % 3 == 2 and tostring(i % 4 + 2) or "")
        Theme:ApplyText(atScale(timeText, Model.AURA_TIME_TEXT, scale), s.countdown)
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

-- The frames' samples turned on or off (P:PreviewOn): the rows show their samples or go back to the units.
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

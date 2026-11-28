-- Keystone plugin: the minimap. The game's own Minimap frame shown in a Keystone panel: placed, sized and scaled in the
-- mover, round or square, with the element looks (Match theme, Blizzard, Bronze, Minimal; ARCHITECTURE §9.1) in the
-- style popover, and a border of the player's own: editing a Border row makes the look "Custom (from <look>)", and
-- picking a look again puts that look back (the Panes model: spec.edited, spec.onLook). The clutter around it goes:
-- the zone bar, the border and the buttons the player doesn't want; the zone name, the clock and the game's buttons
-- the player keeps sit on the map's edge at places picked on the 3×3 grid, and other addons' minimap buttons are
-- gathered into a drawer or a bar. Keystone's own: coordinates (the cursor's while the mouse is over the map), who
-- pinged, the instance and resting lines, a north marker while the map turns, zoom that goes back out by itself, and
-- farm mode (a big see-through map in the middle of the screen).
--
-- Feature ideas from Mappy Continued, studied and rebuilt, not copied (docs/MINIMAP.md §1). Files: Model (pure),
-- this one (options, panel, lifecycle, routes), Blizzard (taking the game's minimap in and giving it back), Look,
-- Texts, Buttons (the addon button collector) and Farm.
local _, M = ...
local Model = M.Model
local K = LibStub("Keystone-1.0")
-- The 3x3 place picker's outer cells: the middle would cover the player's arrow.
local SPOTS = K.Spots()
local P = K:NewPlugin("minimap")
P.title = "Minimap"
M.Plugin = P

local GAP, INSET = 2, 3

-- Whether the client reports pings (MINIMAP_PING); WoW: Forever 1.60 doesn't, and "Who pinged" is muted there. nil
-- (the client can't say): registering it decides.
P.pingsReported = K.EventValid("MINIMAP_PING") ~= false
local function noPings() return not P.pingsReported, "this client doesn't report pings" end

-- Reads a setting the way a page shows it: through the page's getter, else the plugin's settings.
local function read(ctx, get, key)
  if get then return get(key) end
  return ctx and ctx:Get(key)
end

-- Options -----------------------------------------------------------------------------------------------------------
local function blizzardRound() return P:DrawnLook() == "blizzard", "Blizzard is round" end

local function collecting(mode)
  if mode then
    return { key = "collect", is = mode, reason = "set Addon buttons to In a drawer first" }
  end
  return { key = "collect", isNot = "off", reason = "set Addon buttons to In a drawer or In a bar first" }
end

local function pieceOptions()
  local list = {}
  for _, piece in ipairs(Model.PIECES) do
    local missing = function() return P:PieceFrame(piece.id) == nil, "this client has no such button" end
    local unplaced = missing
    if piece.collectable then
      unplaced = function(ctx, get)
        if P:PieceFrame(piece.id) == nil then return true, "this client has no such button" end
        return read(ctx, get, "collect") ~= "off" and read(ctx, get, piece.id) ~= "off", "set Addon buttons to Off first"
      end
    end
    local shown = { key = piece.id, isNot = "off", reason = "set " .. piece.label .. " to Always or On mouseover first" }
    list[#list + 1] = { key = piece.id, type = "select", label = piece.label, default = piece.mode,
      values = Model.PIECE_MODES, hint = piece.hint, disabled = missing,
      refresh = piece.collectable and "buttons" or "pieces" }
    list[#list + 1] = { key = piece.id .. "Place", type = "select", widget = "spots", label = piece.label .. " place",
      default = piece.spot, values = SPOTS, disabled = unplaced, refresh = "places", requires = shown }
    if piece.own then
      local o = Model.OWN_SIZE
      list[#list + 1] = { key = piece.id .. "Size", type = "range", label = piece.label .. " size", min = o.min,
        max = o.max, step = 1, default = o.default, disabled = missing, requires = shown, refresh = "pieces" }
      list[#list + 1] = { key = piece.id .. "X", type = "range", label = piece.label .. " nudge across",
        min = -Model.NUDGE, max = Model.NUDGE, step = 1, default = 0, hint = "from its place, to the right", disabled = missing,
        requires = shown, refresh = "places" }
      list[#list + 1] = { key = piece.id .. "Y", type = "range", label = piece.label .. " nudge up",
        min = -Model.NUDGE, max = Model.NUDGE, step = 1, default = 0, hint = "from its place, upward", disabled = missing,
        requires = shown, refresh = "places" }
    end
  end
  return list
end

-- The border of the player's own (Look.lua, P:ApplyCustom). Every row works under every look: changing one makes the
-- look "Custom (from <look>)" (P:BorderEdited). A row that needs another is muted while that one is off; the frame
-- edge only frames a square map.
local function lineOn(key, label)
  return function(ctx, get)
    return (read(ctx, get, key) or 0) <= 0, "set " .. label .. " above 0 first"
  end
end
local function squareOnly(ctx, get)
  return read(ctx, get, "shape") ~= "square", "set Shape to Square first"
end

local B = Model.BORDER
local function lineOptions(key, label, color, alpha, hint)
  local on = lineOn(key .. "Size", label)
  return {
    { key = key .. "Size", type = "range", label = label, min = B.line.min, max = B.line.max, step = 1, default = 1,
      hint = hint, refresh = "border" },
    { key = key .. "Color", type = "color", label = label .. " color", theme = color.token,
      inheritLabel = color.label, disabled = on, refresh = "border" },
    { key = key .. "Alpha", type = "range", label = label .. " opacity", min = 0, max = 1, step = 0.05, default = alpha,
      disabled = on, refresh = "border" },
  }
end

local function borderOptions()
  local list = {}
  local function add(o) list[#list + 1] = o end
  local function addAll(l) for _, o in ipairs(l) do add(o) end end
  addAll(K.Options.Texture("fill", { label = "Border fill", flat = true, kind = "background",
    hints = { texture = "the ring or frame around the map; Off: the tint alone, as a plain color" }, refresh = "border" }))
  add({ key = "borderThickness", type = "range", label = "Border thickness", min = B.thickness.min,
    max = B.thickness.max, step = 1, default = B.thickness.default, hint = "the fill's width around the map, in px",
    refresh = "border" })
  addAll(lineOptions("innerLine", "Inner line", { token = "color.shadow", label = "the theme's shadow color" }, 0.6,
    "between the map and the fill, in px; 0: off"))
  addAll(lineOptions("outerLine", "Outer line", { token = "color.borderStrong", label = "the theme's border color" }, 1,
    "around the fill, in px; 0: off"))
  addAll(K.Options.Border("frame", { label = "Frame edge", flat = true, fields = { "texture", "color", "alpha", "size" },
    hints = { texture = "around the outer line of a square map: Media's borders, the game's frames, a thin line" },
    over = { size = { label = "Frame edge size" } }, disabled = squareOnly, refresh = "border" }))
  add({ key = "shadowSize", type = "range", label = "Shadow", min = B.shadow.min, max = B.shadow.max, step = 1,
    default = B.shadow.default, hint = "a soft dark edge outside the border, in px; 0: off", refresh = "border" })
  add({ key = "shadowAlpha", type = "range", label = "Shadow opacity", min = 0, max = 1, step = 0.05, default = 0.5,
    disabled = lineOn("shadowSize", "Shadow"), refresh = "border" })
  return list
end
local BORDER_OPTIONS = borderOptions()
-- The Border section's keys: any of them stored makes the look Custom.
local BORDER_KEYS = {}
for _, o in ipairs(BORDER_OPTIONS) do BORDER_KEYS[#BORDER_KEYS + 1] = o.key end
P.BORDER_KEYS = BORDER_KEYS

local function textPlace(key, label, default)
  return { key = key .. "Place", type = "select", widget = "spots", label = label .. " place", default = default,
    values = SPOTS, requires = key, refresh = "places" }
end

-- A text on the map's edge (K.Options.Text, the block's size range): font, size, style, and the fields given; with
-- "place", its place on the 3x3 grid (key .. "Place", labelled "<label> place"). on: the toggle that shows it.
local function mapText(prefix, label, fields, on, place)
  local over = {}
  if place then over.place = { label = label .. " place", refresh = "places" } end
  return K.Options.Text(prefix, { label = label .. " text", fields = fields, places = SPOTS,
    defaults = { size = 11, place = place }, requires = on, refresh = "fonts", over = over })
end

local function clicksPass(ctx, get) return read(ctx, get, "clickThrough") == true, "turn off Clicks pass through first" end

-- Sections follow the design language: Look, Content, the map's own (Border, the game's buttons, addon buttons, zoom
-- and rotation, farm mode), Clicks, Visibility, Advanced. refresh: the route a change runs (P.routes, at the end).
P.options = {
  K.Options.Header("Look"),
  K.Options.Element("minimap"),
  { key = "shape", type = "select", label = "Shape", default = "round", values = Model.SHAPES,
    hint = "addon buttons and map pins follow it", disabled = blizzardRound, refresh = "look" },
  { key = "size", type = "range", label = "Size", min = Model.SIZE_MIN, max = Model.SIZE_MAX, step = 2, default = 180,
    hint = "how much of the world it shows; or drag its corner in /ks move", refresh = "size" },
  { key = "scale", type = "range", label = "Map scale", min = 0.5, max = 2, step = 0.05, default = 1, percent = "fraction",
    hint = "the map with its icons and arrows, bigger or smaller", refresh = "size" },

  K.Options.Header("Content"),
  { key = "zone", type = "toggle", label = "Zone name", default = true,
    hint = "the game's zone text, in its territory colors; click it for the world map", refresh = "pieces" },
  mapText("zone", "Zone name", { "font", "size", "style", "place" }, "zone", "t"),
  { key = "coords", type = "toggle", label = "Coordinates", default = true, refresh = "texts" },
  mapText("coords", "Coordinates", { "font", "size", "style", "color", "place" }, "coords", "b"),
  { key = "coordsDecimals", type = "select", label = "Coordinate decimals", default = 1, values = Model.DECIMALS,
    requires = "coords", refresh = "texts" },
  { key = "cursorCoords", type = "toggle", label = "Cursor coordinates", default = true,
    hint = "while the mouse is over the map, the cursor's, in the info color", requires = "coords", refresh = "texts" },
  { key = "clock", type = "toggle", label = "Clock", default = true,
    hint = "the game's clock: click it for the stopwatch and alarm; its own settings pick local or realm time",
    refresh = "pieces" },
  mapText("clock", "Clock", { "font", "size", "style", "place" }, "clock", "br"),
  { key = "pinger", type = "toggle", label = "Who pinged", default = true,
    hint = "the name of whoever pings the map, for a few seconds", disabled = noPings, refresh = "texts" },
  textPlace("pinger", "Who pinged", "bl"),
  { key = "instance", type = "toggle", label = "Instance", default = true,
    hint = "dungeon, raid, battleground or arena, with its size", refresh = "texts" },
  textPlace("instance", "Instance", "tr"),
  { key = "resting", type = "toggle", label = "Resting", default = false, hint = "while you rest in an inn or a city",
    refresh = "texts" },
  textPlace("resting", "Resting", "tr"),
  -- Drawn only while the map turns: muted until Map rotation (under Zoom and rotation) is on.
  { key = "north", type = "toggle", label = "North marker", default = true, hint = "an N on the map's edge where north is",
    requires = "rotateMap", refresh = "texts" },
  -- Who pinged, the instance and resting lines, the north marker (one size bigger), the drawer's count and farm mode's
  -- line. Resting keeps the info color; a ping, its class color.
  K.Options.Text("text", { label = "Other texts", defaults = { size = 11 }, refresh = "fonts",
    hints = { size = "who pinged, instance, resting, the north marker, the drawer's count and farm mode" } }),

  K.Options.Header("Border"),
}
-- After the Border section (the border of the player's own): the game's buttons (their size, then each button from
-- pieceOptions), then the rest.
local GAME_BUTTONS = {
  K.Options.Header("Game buttons"),
  { key = "buttonSize", type = "range", label = "Game button size", min = 14, max = 36, step = 1, default = 22,
    hint = "the tracking, mail, calendar and other game buttons on the map's edge", refresh = "pieces" },
}
local LATER = {
  { key = "zoomButtons", type = "toggle", label = "Zoom buttons", default = false,
    hint = "the game's + and − while the mouse is over the map; the mouse wheel zooms either way", refresh = "zoom" },

  K.Options.Header("Addon buttons"),
  { key = "collect", type = "select", label = "Addon buttons", default = "drawer",
    values = { { value = "drawer", text = "In a drawer" }, { value = "bar", text = "In a bar" }, { value = "off", text = "Off" } },
    hint = "other addons' minimap buttons and the game's addon menu; Off: where their addons put them",
    refresh = "buttons" },
  { key = "drawerPlace", type = "select", widget = "spots", label = "Drawer button place", default = "bl", values = SPOTS,
    requires = collecting("drawer"), refresh = "places" },
  { key = "addonButtonSize", type = "range", label = "Addon button size", min = 18, max = 40, step = 1, default = 26,
    requires = collecting(), refresh = "buttons" },
  { key = "perRow", type = "range", label = "Buttons per row", min = 1, max = 12, step = 1, default = 6,
    requires = collecting(), refresh = "buttons" },
  { key = "drawerCloses", type = "toggle", label = "Drawer closes after a click", default = true,
    requires = collecting("drawer") },

  K.Options.Header("Zoom and rotation"),
  { key = "zoomOut", type = "range", label = "Zoom out after (s)", min = 0, max = 60, step = 5, default = 15,
    hint = "seconds after the last zoom in, back to the widest view; 0: never", refresh = "zoom" },
  -- The game's own setting (cvar): unset it shows the game's value; the host puts the game's value back when the
  -- plugin turns off.
  { key = "rotateMap", type = "toggle", label = "Map rotation", default = false, cvar = "rotateMinimap",
    inheritLabel = "the game's Rotate minimap",
    hint = "the map turns with you; off: north up; the game's own setting, put back when this plugin is off",
    refresh = "rotate" },

  K.Options.Header("Farm mode"),
  { key = "farm", type = "toggle", label = "Farm mode", default = false,
    hint = "a big see-through map in the middle of the screen that clicks pass through", refresh = "farm" },
  { key = "farmSize", type = "range", label = "Farm mode size", min = 300, max = 900, step = 10, default = 560, refresh = "farm" },
  { key = "farmAlpha", type = "range", label = "Farm mode opacity", min = 0.1, max = 1, step = 0.05, default = 0.6, refresh = "farm" },
  { key = "farmCombat", type = "toggle", label = "Farm mode ends in combat", default = false },

  K.Options.Header("Clicks"),
  { key = "clickSettings", type = "toggle", label = "Right-click: settings", default = true,
    hint = "off: the game's own right-click", disabled = clicksPass },
  { key = "clickFarm", type = "toggle", label = "Shift-click: start farm mode", default = true, disabled = clicksPass },
  { key = "clickThrough", type = "toggle", label = "Clicks pass through", default = false,
    hint = "no pings, zoom or clicks on the map: they reach the world behind it", refresh = "clicks" },

  K.Options.Header("Visibility"),
  K.Options.Visibility("show", { refresh = "visibility" }),
  K.Options.IdleOpacity({ refresh = "visibility" }),
  K.Options.Tooltip(),
  K.Options.TooltipCombat(),
  K.Options.ResetPosition("minimap", "minimap.buttons"),

  K.Options.Header("Advanced"),
  { key = "leaveOut", type = "text", label = "Addon buttons left out", default = "", width = 420, validate = Model.ValidNames,
    hint = "frame names of addon buttons the drawer and the bar leave alone, commas between", requires = collecting(),
    refresh = "buttons" },
}
-- The style popover's own headers (hidden from the page, which has its sections): its rows read Layout, Border and
-- Content, as the page's sections do.
local POPOVER_HEADERS = {
  { key = "hLayout", type = "header", label = "Layout", hidden = true },
  { key = "hBorder", type = "header", label = "Border", hidden = true },
  { key = "hContent", type = "header", label = "Content", hidden = true },
}
for _, list in ipairs({ BORDER_OPTIONS, GAME_BUTTONS, pieceOptions(), LATER, POPOVER_HEADERS }) do
  for _, o in ipairs(list) do P.options[#P.options + 1] = o end
end

-- Looks -------------------------------------------------------------------------------------------------------------
-- After Match theme (the host's): the game's frame art (round), Bronze and Minimal. Blizzard needs the art this client
-- draws around its own minimap; without it the look isn't offered. The border of the player's own isn't a card: it
-- is the look the player started from, edited ("Custom (from Bronze)").
local LOOKS = {
  { key = "blizzard", label = "Blizzard", hint = "the game's own round minimap frame",
    available = function() return P:BlizzardArt() ~= nil end },
  { key = "bronze", label = "Bronze", hint = "WoW: Forever's action-bar style: a bronze edge" },
  { key = "minimal", label = "Minimal", hint = "the map alone, no frame" },
}
-- The popover's rows: the map's shape and size, the border a look sets (editing one makes it Custom), then what the
-- map shows, each part under its header.
local QUICK = { "hLayout", "shape", "size", "scale",
  "hBorder", "fillTexture", "fillColor", "borderThickness", "innerLineSize", "innerLineColor", "outerLineSize",
  "outerLineColor", "frameBorder", "shadowSize",
  "hContent", "zone", "coords", "clock", "collect" }

-- Whether the border was edited away from the look: any Border row set.
function P:BorderEdited()
  local ctx = self.ctx
  if not ctx then return false end
  for _, key in ipairs(BORDER_KEYS) do
    if ctx:GetStored(key) ~= nil then return true end
  end
  return false
end

-- The look drawn now: the border of the player's own while it is edited ("custom"), else the look in use (nil: Match
-- theme). A look hovered in the popover is drawn as it is (what picking it gives: the edits go).
function P:DrawnLook()
  if not self.previewing and self:BorderEdited() then return "custom" end
  return self.look
end

-- A look picked (or Reset to theme): the border's edits go, so the look is drawn as it is.
function P:ClearBorder()
  local ctx = self.ctx
  if not ctx then return end
  for _, key in ipairs(BORDER_KEYS) do
    if ctx:GetStored(key) ~= nil then ctx:Set(key, nil) end
  end
end

-- Called by the host with the look in use (nil: Match theme), the element's Advanced choices (its border; fonts are
-- the text blocks', P.options) and whether it is a hovered look's preview.
function P:SetElementLook(look, advanced, preview)
  self.look, self.advanced, self.previewing = look, advanced or {}, preview and true or false
  self:ApplyShape()
  self:ApplyLook()
  self:ApplyFonts()
  self:Restack()
end

-- The panel ---------------------------------------------------------------------------------------------------------
-- Frames from the back: the look's art behind the map, the map's holder (the Minimap frame is put in it), the front
-- (the Blizzard look's ring over the map's edge), the overlay (texts and buttons), and the farm mode placeholder.
-- Each has a Layout that does nothing: the game's buttons call their parent's Layout when they show.
local function noLayout() end

function P:Build(f, ctx)
  local W = ctx:UI()
  self.frame = f
  f.Layout = noLayout
  f:SetClipsChildren(false)
  local function layer(level)
    local l = CreateFrame("Frame", nil, f)
    l:SetAllPoints()
    l:SetFrameLevel(f:GetFrameLevel() + level)
    l.Layout = noLayout
    return l
  end
  self.back = layer(1)
  self.holder = layer(2)
  self.front = layer(8)
  self.overlay = layer(10)
  self:BuildArt(W)
  self:BuildTexts(W)
  self:BuildFarm(W)
end

-- Sizes: the panel is the map times its scale, square. The map, the art and the places on its edge follow.
function P:MapSide()
  local ctx = self.ctx
  return ctx:Get("size") * ctx:Get("scale")
end

function P:Layout()
  if not self.frame then return end
  self:PlaceMap()
  self:ApplyLook()
  self:Restack()
end

-- Runs fn(...) with self[flag] set (the hooks that would answer the frames' own changes stay quiet), and clears the
-- flag whatever happens: an error still reaches the caller, the flag never sticks.
function P:Quietly(flag, fn, ...)
  self[flag] = true
  local ok, err = pcall(fn, ...)
  self[flag] = false
  if not ok then error(err, 0) end
end

-- Lines up everything shown on the map's edge, by place, in Model.ITEMS order; on a round map the corners sit past
-- the border of the player's own (Model.EdgeInsets).
function P:Restack()
  if not (self.frame and self.items) then return end
  local list = {}
  for _, key in ipairs(Model.ITEMS) do
    local item = self.items[key]
    local frame = item and item.frame and item.frame()
    if frame and item.on() and frame:IsShown() and frame:GetParent() == self.overlay then
      local s = frame:GetScale()
      local w, h = item.size(frame)
      list[#list + 1] = { key = key, spot = self.ctx:Get(item.place), w = w * s, h = h * s, frame = frame, scale = s,
        nudge = item.nudge }
    end
  end
  local places = Model.Places(list, GAP, Model.EdgeInsets(self.shape, INSET, self.borderWidth))
  self:Quietly("stacking", function()
    for _, it in ipairs(list) do
      local place = places[it.key]
      local nx, ny = 0, 0
      if it.nudge then nx, ny = it.nudge() end
      it.frame:ClearAllPoints()
      it.frame:SetPoint(place.point, self.overlay, place.point, (place.x + nx) / it.scale, (place.y + ny) / it.scale)
    end
  end)
end

-- Hover: buttons shown on mouseover come up while the mouse is over the map or anything on it, and go 0.4 s after it
-- left.
function P:Hover(on)
  if on then
    if self.leaveTimer then self.ctx:CancelTimer(self.leaveTimer) self.leaveTimer = nil end
    if not self.hovered then
      self.hovered = true
      self:ApplyHover()
    end
    return
  end
  if self.leaveTimer or not self.hovered then return end
  self.leaveTimer = self.ctx:After(0.4, function()
    P.leaveTimer = nil
    local f = P.frame
    if f and f:IsVisible() and f:IsMouseOver(4, -4, -4, 4) then return P:Hover(false) end
    P.hovered = false
    P:ApplyHover()
  end)
end

function P:ApplyHover()
  self:ApplyPieceAlpha()
  self:ApplyZoomButtons()
  self:CursorTicker()
end

-- Watches the mouse on one of the map's frames (the map, a text, a button): over it, the map counts as hovered.
function P:WatchHover(frame)
  if not frame or (self.watched and self.watched[frame]) then return end
  self.watched = self.watched or setmetatable({}, { __mode = "k" })
  self.watched[frame] = true
  self.ctx:HookScript(frame, "OnEnter", function() P:Hover(true) end)
  self.ctx:HookScript(frame, "OnLeave", function() P:Hover(false) end)
end

-- A tooltip for one of the map's own frames (the host's builder applies Tooltip and Tooltips in combat).
function P:Tip(owner) return self.ctx:Tooltip(owner) end

-- Clicks on the map -------------------------------------------------------------------------------------------------
-- The game's own handler gets every click this one doesn't take: the left click pings.
function P:MapClick(frame, button, ...)
  local ctx = self.ctx
  if ctx and ctx.active then
    if button == "RightButton" and ctx:Get("clickSettings") then return ctx:OpenSettings() end
    if button == "LeftButton" and IsShiftKeyDown() and ctx:Get("clickFarm") then return ctx:Set("farm", true) end
  end
  local orig = self.mapMouseUp
  if orig then return orig(frame, button, ...) end
end

-- The tooltip's hints for the map's own clicks, shared by the texts and buttons that answer the same clicks; the
-- words are the Clicks rows' ("Shift-click: start farm mode").
function P:MapHints(tip)
  local ctx = self.ctx
  if ctx:Get("clickThrough") then return end
  tip:Hint("Wheel", nil, "Zoom the map")
  if ctx:Get("clickFarm") then tip:Hint("LeftButton", "Shift", "Start farm mode") end
  if ctx:Get("clickSettings") then tip:Hint("RightButton", nil, "Settings") end
end

-- Lifecycle ---------------------------------------------------------------------------------------------------------
function P:OnEnable(ctx)
  self.ctx = ctx
  self.hovered, self.leaveTimer, self.watched = false, nil, nil
  self.cursorTimer, self.northTimer, self.zoomTimer = nil, nil, nil
  self.drawerOpen = false
  -- Hooks made through ctx went with the last disable: the frames they were on are hooked again.
  self.hookedButtons, self.barMade = nil, false
  -- Timers and queued work went with the last disable too.
  self.scanPending, self.pingTimer, self.afterCombat = false, nil, {}

  -- Every style field each time: the host replaces them all when the panel is registered again.
  ctx:Panel("minimap", {
    title = "Minimap", chrome = false, strata = "LOW", resizable = true,
    minSize = { 50, 50 }, maxSize = { 800, 800 },
    default = { point = "TOPRIGHT", x = -18, y = -18, w = 180, h = 180 },
    size = function() local s = P:MapSide() return s, s end,
    onSized = function(w, h) ctx:Set("size", Model.SizeFromGrip(w, h, ctx:Get("scale"))) end,
    onResize = function() P:Layout() end,
    visibility = ctx:Get("visibility"), fade = { idleAlpha = ctx:Get("idleAlpha"), delay = 4 },
    build = function(f) P:Build(f, ctx) end,
    -- The host draws the look on enable, on every change and theme change; its style popover (click the map in
    -- /ks move) offers the looks and quick options. Border: Match theme's frame on a square map (a round map draws the
    -- theme's border color); any border value (the game's frames, a thin line, Off), which W.SetShell draws
    -- (advancedArt). The border of the player's own has its own frame edge (the Border section).
    looks = LOOKS, quick = QUICK, advanced = { "border" }, advancedArt = true,
    applyLook = function(_, look, advanced, preview) P:SetElementLook(look, advanced, preview) end,
    -- A Border row changed: "Custom (from <look>)"; picking a look again (or Reset to theme) clears those rows.
    edited = function() return P:BorderEdited() end,
    onLook = function() P:ClearBorder() end,
  })
  ctx:ApplyPanelVisibility("minimap")

  -- The game's minimap comes into the panel now, or once combat ends if the client protects it in combat.
  ctx:Secure(function()
    P:TakeOver()
    P:ApplyAll()
  end)

  self:RegisterEvents(ctx)
end

-- Runs fn once after combat (by name: asked again in the same fight, it still runs once), or now out of combat.
function P:AfterCombat(name, fn)
  if not InCombatLockdown() then return fn() end
  if self.afterCombat[name] then return end
  self.afterCombat[name] = true
  self.ctx:Secure(function()
    P.afterCombat[name] = nil
    fn()
  end)
end

-- Everything that follows the settings, once the map is in the panel.
function P:ApplyAll()
  self:ApplyShape()
  self:ApplyPieces()
  self:ApplyClicks()
  self:ApplyZoomButtons()
  self:ApplyRotation()
  self:ApplyButtons()
  self:ApplyFarm()
  self:Layout()
  self:ApplyFonts()
  self:UpdateTexts()
end

function P:RegisterEvents(ctx)
  local function zone() ctx:After(0, function() P:UpdateTexts() P:Restack() end) end
  for _, ev in ipairs({ "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA" }) do
    ctx:RegisterEvent(ev, zone, { coalesce = 0.1 })
  end
  ctx:RegisterEvent("PLAYER_ENTERING_WORLD", function()
    P:AdoptLate()
    P:UpdateTexts()
    P:ScanSoon()
  end)
  ctx:RegisterEvent("PLAYER_UPDATE_RESTING", function() P:UpdateTexts() P:Restack() end)
  if P.pingsReported then
    local function pinged(_, unit) P:Pinged(unit) end
    P.pingsReported = ctx:RegisterEvent("MINIMAP_PING", pinged, { probe = true }) and true or false
  end
  ctx:RegisterEvent("MINIMAP_UPDATE_ZOOM", function() P:ZoomChanged() end)
  -- The game's rotation changed (by Map rotation, or the game's own options): the mask and the north marker follow.
  ctx:RegisterEvent("CVAR_UPDATE", function(_, name)
    if name == "rotateMinimap" or name == "ROTATE_MINIMAP" then
      P:ApplyRotation()
    end
  end)
  -- The clock belongs to code the client loads by itself after login, and addons make their buttons as they load.
  ctx:RegisterEvent("ADDON_LOADED", function() P:AdoptLate() P:ScanSoon() end, { coalesce = 0.5 })
  ctx:RegisterEvent("PLAYER_REGEN_DISABLED", function()
    if ctx:Get("farm") and ctx:Get("farmCombat") then ctx:Set("farm", false) end
  end)
  ctx:Listen("KS_MOVER_MODE", function() P:CloseDrawer() end)
  -- Player coordinates (the cursor's have their own ticker while the mouse is over the map); the widths of the texts
  -- that change on their own (zone, clock) once a second.
  ctx:Ticker(0.25, function() P:UpdateCoords() end)
  ctx:Ticker(1, function() P:CheckWidths() end)
  -- Edit Mode and the client's own minimap code place the zone bar and the buttons again: put them back.
  local cluster = rawget(_G, "MinimapCluster")
  if cluster and cluster.SetHeaderUnderneath then ctx:Hook(cluster, "SetHeaderUnderneath", function() P:Restack() end) end
  if cluster and cluster.UpdateMinimapConfig then
    ctx:Hook(cluster, "UpdateMinimapConfig", function() P:ApplyMask() end)
  end
  local editMode = rawget(_G, "EditModeManagerFrame")
  if editMode and editMode.ExitEditMode then
    ctx:Hook(editMode, "ExitEditMode", function() P:ApplyPieces() P:Layout() end)
  end
end

function P:OnDisable(ctx)
  self:CloseDrawer()
  -- Back as the game had it: now, or when combat ends where the client protects the frames (ctx.disabling keeps it).
  -- The game's rotation (Map rotation) is the host's to put back.
  ctx:Secure(function() P:GiveBack() end)
end

-- Routes ------------------------------------------------------------------------------------------------------------
-- What a change redoes, by its option's refresh (the host calls them, ARCHITECTURE §3.8). Before the map is in the
-- panel (in combat on a client that protects it) nothing is drawn yet: the takeover applies everything.
local function taken(fn)
  return function(self, ctx, key)
    if not self.taken then return end
    return fn(self, ctx, key)
  end
end
P.routes = {
  look = taken(function(self) self:ApplyShape() self:ApplyLook() self:ApplyFonts() self:Restack() end),
  border = taken(function(self)
    -- The first change makes the look Custom (a Blizzard map may turn square now), the last Reset puts it back.
    self:ApplyShape()
    self:ApplyLook()
    self:Restack()
    if self.drawerOpen then self:PlaceDrawer() end
  end),
  size = taken(function(_, ctx) ctx:RefitPanel("minimap") end),
  places = taken(function(self) self:Restack() end),
  pieces = taken(function(self) self:ApplyPieces() self:ApplyFonts() self:Restack() end),
  fonts = taken(function(self) self:ApplyFonts() end),
  texts = taken(function(self) self:UpdateTexts() self:CursorTicker() self:NorthTicker() self:Restack() end),
  zoom = taken(function(self) self:ApplyZoomButtons() self:ZoomChanged() end),
  -- The host writes the game's setting; CVAR_UPDATE answers it, and this covers a client that doesn't send it.
  rotate = taken(function(self) self:ApplyRotation() end),
  buttons = taken(function(self) self:ApplyButtons() self:ApplyPieces() self:ApplyFonts() self:Restack() end),
  farm = taken(function(self) self:ApplyFarm() end),
  clicks = taken(function(self) self:ApplyClicks() end),
  visibility = function(self, ctx) ctx:ApplyPanelVisibility("minimap") self:ApplyBarVisibility() end,
}

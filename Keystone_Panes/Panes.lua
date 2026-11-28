-- Keystone plugin: panes. Decorative panes the player draws in the mover (/ks move) as backgrounds for other
-- elements: dragged out freely as a rectangle, or as a strip along a screen edge. A pane is a stack of up to eight
-- layers, bottom to top: backgrounds (a texture and a border at a margin, nesting), pictures (a world map or any
-- picture, kept in shape) and corner pieces (the action bar's gryphons or wyverns). A look (Match theme, Blizzard,
-- Minimal, then Parchment, Quest log, Professions, Dark glass, Map, Gryphons) is a preset that fills the layers; editing
-- a layer afterwards makes the pane "Custom", and Undo or picking a look again puts the look's layers back. All of
-- it is edited in the host's style popover when the pane is clicked in the mover (Editor.lua: the layers).
-- Panes sit below every other element and stack in an order the player changes (Bring forward, Send back); elements
-- dropped inside a pane in the mover are attached to it and move with it (the host's Layout does that, for any panel
-- with `holds`). A pane holding unit frames moves only out of combat, as they do.
--
-- Each pane is a slot n (1 to Model.MAX) with hidden settings "p<n>_<field>", made when the file loads, so they are
-- checked, exported, imported and reset like every other setting; its layers are one of them ("p<n>_layers", a data
-- setting: unset, the look's). The hidden setting "list" says which slots are panes and their stacking order. A
-- pane's panel is "panes.<n>"; deleting a pane forgets its place and style. The settings page lists every pane's look
-- (K.Options.Element: the look in use and Change..., which opens the pane's popover in the mover): a row per slot,
-- hidden while the slot holds no pane.
local _, N = ...
local Model, Draw = N.Model, N.Draw
local K = LibStub("Keystone-1.0")
local P = K:NewPlugin("ui.panes")
P.title = "Panes"
N.Plugin = P

local MAX, Key, Id = Model.MAX, Model.Key, Model.Id
local D = Model.DEFAULTS

P.looks = {}      -- n -> the look a pane draws now (nil: Match theme), a hovered one while it is previewed
P.previewing = {} -- n -> true while that look is a preview (the look's own layers show, not the pane's)
P.made = {}       -- n -> true once its panel exists this session

-- What a picture layer can show: a picture, or a map: the zone you're in, Azeroth or a continent (2026-11-27: the
-- owner found the list of every zone not useful).
function P:ShowsValues()
  if self.shows then return self.shows end
  local out = { { value = Model.ART, text = "A picture" } }
  for _, m in ipairs(Model.MAPS) do out[#out + 1] = m end
  self.shows = out
  return out
end

-- Options -------------------------------------------------------------------------------------------------------
-- The layers' values: hidden options that check them (in a layer list's clean, and in the popover's rows, which
-- show them over the selected layer: Editor.lua). Nothing reads them as settings. A row that doesn't apply to the
-- layer now is muted with its reason (its get reads the selected layer: P:LayerStore), never hidden.
local function children(block)
  return block.children
end

-- A texture value's source ("none" for Off), through the media registry while the plugin runs.
local function source(ctx, value)
  local media = ctx and ctx.Media and ctx:Media()
  local p = media and media.ParseTexture(value)
  return p and p.source
end
local function noTexture(ctx, get) return source(ctx, get("bgTexture")) == "none", "pick a texture first" end
local function noBorder(ctx, get) return source(ctx, get("bgBorder")) == "none", "pick a border first" end
local function isMap(_, get) return get("picShows") ~= Model.ART, "set Shows to A picture first" end
local function fills(_, get) return get("picPlace") == Model.FILL, "set Picture place to a corner or an edge first" end

local LAYER_OPTIONS = {}
local function add(list)
  for _, o in ipairs(list) do
    o.hidden = true
    LAYER_OPTIONS[#LAYER_OPTIONS + 1] = o
  end
end
-- A background: its texture, tint and opacity, its border, its margin.
add(children(K.Options.Texture("bg", { kind = "background", label = "Texture", fields = { "texture", "color", "alpha" },
  hints = { texture = "the theme's, Media, game art or a picture picked from a window" },
  over = { color = { disabled = noTexture }, alpha = { disabled = noTexture } } })))
add(K.Options.Border("bg", { flat = true, fields = { "texture", "color", "alpha", "size" },
  over = { color = { disabled = noBorder }, alpha = { disabled = noBorder }, size = { default = D.bgBorderSize } } }))
add({ { key = "bgMargin", type = "range", label = "Margin", min = 0, max = 80, step = 1, default = D.bgMargin,
  hint = "from the pane's edge: 0 fills it, about 12 sits inside a frame" } })
-- A picture: what it shows, the picture, its opacity, fit, place, size and margin (the rows: Model.FIELDS.pic).
add({ { key = "picShows", type = "select", label = "Shows", default = D.picShows, values = function() return P:ShowsValues() end } })
add(children(K.Options.Texture("pic", { kind = "background", label = "Picture", sources = { "media", "game", "window" },
  none = false, fields = { "texture", "alpha", "fit" }, fit = true,
  hints = { texture = "game art, Media, or a picture picked from a window", fit = "Fit: all of it; Cover: fills the area, cut to its shape; Stretch: out of shape" },
  over = { texture = { disabled = isMap }, fit = { disabled = false }, alpha = { min = 0.05 } } })))
add({
  { key = "picPlace", type = "select", widget = "spots", label = "Picture place", values = K.Spots({ value = Model.FILL, text = "The whole area" }), default = D.picPlace,
    hint = "the middle is the whole area" },
  { key = "picSize", type = "range", label = "Picture scale", min = 5, max = 100, step = 5, default = D.picSize,
    percent = true, hint = "of the area", disabled = fills },
  { key = "picMargin", type = "range", label = "Margin", min = 0, max = 80, step = 1, default = D.picMargin,
    hint = "from the pane's edge" },
})
-- Corners: which pair, where, how big, how see-through.
add({
  { key = "cnPair", type = "select", label = "Corners", values = Model.PAIRS, default = D.cnPair },
  { key = "cnPlace", type = "select", label = "Corners place", values = Model.CORNER_PLACES, default = D.cnPlace,
    hint = "over the corners: as the action bar's gryphons" },
  { key = "cnSize", type = "range", label = "Size", min = 24, max = 320, step = 4, default = D.cnSize, hint = "their height" },
  { key = "cnAlpha", type = "range", label = "Opacity", min = 0.05, max = 1, step = 0.05, default = D.cnAlpha },
})
P.LAYER_OPTIONS = LAYER_OPTIONS

-- The settings of pane n, all hidden: the pane's style popover shows them (quick, below; the layers: Editor.lua).
local function paneOptions(n)
  local function k(field) return Key(n, field) end
  local list = {
    { key = k("rect"), type = "text", default = "", validate = Model.ValidRect, refresh = "place" },
    { key = k("layers"), type = "data", refresh = "draw", clean = function(v, check) return Model.CleanLayers(v, check) end },

    { key = k("hPlace"), type = "header", label = "Place" },
    { key = k("edge"), type = "select", label = "Screen edge", default = "free", values = Model.EDGES,
      hint = "a strip the full width or height of the screen; Off: where you drew it", refresh = "place" },
    { key = k("thickness"), type = "range", label = "Thickness", min = 8, max = 800, step = 1, default = 120,
      requires = { key = k("edge"), isNot = "free", reason = "set Screen edge to Top, Bottom, Left or Right first" },
      refresh = "place" },

    { key = k("hShow"), type = "header", label = "Visibility" },
    K.Options.Visibility("show", { key = k("visibility"), inherit = function() return P.ctx and P.ctx:Get("visibility") end,
      inheritLabel = "from all panes", refresh = "visibility" }),
  }
  for _, o in ipairs(list) do o.hidden = true end
  return list
end

-- The page: each pane's look, drawing and arranging, and the visibility every pane shares. A look row per slot,
-- hidden while the slot is empty (the list names the panes there are).
local looks = {}
for n = 1, MAX do
  looks[n] = K.Options.Element(Id(n), { label = "Pane " .. n,
    hidden = function(_, get) return Model.IndexOf(Model.ParseList(get("list")), n) == nil end })
end

P.options = {
  K.Options.Header("Look"),
  { type = "group", label = "Each pane's look", children = looks },

  K.Options.Header("Panes"),
  { key = "mover", type = "execute", label = "Draw and arrange", buttonText = "Open the mover",
    hint = "draw a pane or a strip along a screen edge; click a pane for its look and layers",
    func = function(ctx) ctx:OpenMover() end },
  { key = "list", type = "text", default = "", hidden = true, validate = function(v) return Model.ValidList(v) end,
    refresh = "list" },
  K.Options.Header("Visibility"),
  K.Options.Visibility("show", { hint = "every pane's, unless a pane has its own (in its style popover)", refresh = "visibility" }),
  K.Options.IdleOpacity({ refresh = "visibility" }),
}
for _, o in ipairs(LAYER_OPTIONS) do P.options[#P.options + 1] = o end
for n = 1, MAX do
  for _, o in ipairs(paneOptions(n)) do P.options[#P.options + 1] = o end
end

-- The popover's rows for pane n under its layers, in order.
local QUICK_FIELDS = { "hPlace", "edge", "thickness", "hShow", "visibility" }
local function quick(n)
  local out = {}
  for i, f in ipairs(QUICK_FIELDS) do out[i] = Key(n, f) end
  return out
end

-- The client's art --------------------------------------------------------------------------------------------------
-- Whether the client has a layer value a look asks for (its candidates, Model.LookAvailable): a texture it can
-- draw, a world map's art, a corner pair's two pieces.
function P:Has(key, value)
  local media = self.ctx:Media()
  if key == "picShows" then
    if value == "zone" or value == Model.ART then return true end
    return media:MapArt(tonumber(value)) ~= nil
  end
  if key == "cnPair" then
    for _, c in ipairs(media.COSMETIC_ART or {}) do
      if c.key == value then return media:ArtAvailable(c.pair[1]) and media:ArtAvailable(c.pair[2]) end
    end
    return false
  end
  return media:TextureUsable(value, key == "bgBorder" and "border" or "background")
end

local function has(key, value) return P:Has(key, value) end

-- Looks for the host's gallery (Match theme is the host's, first): each needs its art on this client.
local LOOKS = {}
for _, l in ipairs(Model.LOOKS) do
  local look = l
  LOOKS[#LOOKS + 1] = { key = l.key, label = l.label, hint = l.hint,
    available = function() return Model.LookAvailable(look, has) end }
end

-- Layers -----------------------------------------------------------------------------------------------------------
function P:List() return Model.ParseList(self.ctx:Get("list")) end

function P:Listed(n) return Model.IndexOf(self:List(), n) ~= nil end

-- Whether pane n's layers are its own ("Custom") rather than its look's.
function P:Edited(n) return self.ctx:GetStored(Key(n, "layers")) ~= nil end

-- Pane n's layers, bottom to top: its own, else its look's (a look being previewed shows its own layers).
function P:Layers(n)
  local stored = self.ctx:GetStored(Key(n, "layers"))
  if type(stored) == "table" and not self.previewing[n] then return stored end
  return Model.LookLayers(self.looks[n], has)
end

-- Stores a new list of layers for pane n (an edit in the popover; the first one makes the look's layers its own).
function P:SetLayers(n, list)
  return self.ctx:Set(Key(n, "layers"), list)
end

-- Drawing ------------------------------------------------------------------------------------------------------------
function P:ZoneMap()
  return K.Num(K.SafeCall(C_Map and C_Map.GetBestMapForUnit, "player"))
end

function P:Env()
  local ctx = self.ctx
  return { theme = ctx:Theme(), media = ctx:Media(), zoneMap = function() return P:ZoneMap() end }
end

-- Draws pane n. In combat a pane may hold unit frames, which makes it protected: drawing waits for combat to end.
function P:Draw(n)
  local ctx = self.ctx
  if not ctx or not self:Listed(n) then return end
  if InCombatLockdown() then
    self.waiting = self.waiting or {}
    self.waiting[n] = true
    if not self.queued then
      self.queued = true
      ctx:Secure(function() P:Flush() end)
    end
    return
  end
  local f = ctx:PanelFrame(Id(n))
  local o = f and f._pane
  if not o then return end
  Draw.Pane(o, self:Layers(n), self:Env())
end

function P:Flush()
  self.queued = false
  local waiting = self.waiting or {}
  self.waiting = {}
  for n in pairs(waiting) do self:Draw(n) end
end

function P:DrawAll()
  for _, n in ipairs(self:List()) do self:Draw(n) end
end

-- The host's look for pane n (applyLook): kept, then drawn. preview: a hovered look, drawn with its own layers.
function P:SetLook(n, look, preview)
  self.looks[n], self.previewing[n] = look, preview and true or nil
  self:Draw(n)
  if self.EditorRefresh then self:EditorRefresh() end
end

-- Places and panels -------------------------------------------------------------------------------------------------
local DEFAULT_SIZE = { w = 320, h = 200 }

function P:Default(n)
  local r = Model.DecodeRect(self.ctx:Get(Key(n, "rect")))
  if r then return Model.Default(r) end
  return { point = "CENTER", rel = "UIParent", relPoint = "CENTER", x = 0, y = 0, w = DEFAULT_SIZE.w, h = DEFAULT_SIZE.h }
end

function P:Edge(n)
  local e = self.ctx:Get(Key(n, "edge"))
  return e ~= "free" and e or nil
end

-- A strip's thickness both ways (the host takes the one across its edge); a free pane keeps its own size (nil).
function P:SpanSize(n)
  if not self:Edge(n) then return nil end
  local t = self.ctx:Get(Key(n, "thickness"))
  return t, t
end

function P:Actions(n)
  local ctx = self.ctx
  return {
    { label = "Bring forward", hint = "over the pane above it", enabled = function() return Model.CanMove(P:List(), n, 1) end,
      run = function() P:Restack(Model.Move(P:List(), n, 1)) end },
    { label = "Send back", hint = "under the pane below it", enabled = function() return Model.CanMove(P:List(), n, -1) end,
      run = function() P:Restack(Model.Move(P:List(), n, -1)) end },
    { label = "Duplicate", hint = "a copy beside it, with the same look and layers", run = function() P:Duplicate(n) end },
    { label = "Let go", hint = "the elements attached to it stay where they are, no longer moving with it",
      enabled = function() return #ctx:PanelChildren(Id(n)) > 0 end, run = function() P:LetGo(n) end },
    { label = "Delete", hint = "with Undo; what is attached to it stays where it is", run = function() P:Delete(n) end },
  }
end

function P:Spec(n)
  local ctx = self.ctx
  return {
    title = "Pane " .. n, chrome = false, strata = "BACKGROUND",
    resizable = true, minSize = { 16, 16 }, maxSize = { 4096, 4096 },
    default = self:Default(n),
    holds = true, spanEdges = "all", moverOutline = true,
    size = function() return P:SpanSize(n) end,
    onSpanEdge = function(edge) ctx:Set(Key(n, "edge"), edge) end,
    onResize = function() P:Draw(n) end,
    build = function(f)
      Draw.Make(f)
      -- Live while the mover's grip is dragged.
      f:HookScript("OnSizeChanged", function() P:Draw(n) end)
    end,
    looks = LOOKS, quick = quick(n),
    applyLook = function(_, look, _, preview) P:SetLook(n, look, preview) end,
    -- A look fills the layers: edited layers are "Custom", and picking a look puts its own layers back.
    edited = function() return P:Edited(n) end,
    onLook = function() ctx:Set(Key(n, "layers"), nil) end,
    editor = { label = "Layers", build = function(parent) return P:Editor(parent) end,
      refresh = function() P:EditorShow(n) end },
    actions = self:Actions(n),
  }
end

function P:ApplyPlace(n)
  local ctx = self.ctx
  ctx:SetPanelDefault(Id(n), self:Default(n))
  ctx:SetPanelSpan(Id(n), self:Edge(n))
end

function P:ApplyVisibility(n)
  self.ctx:ApplyPanelVisibility(Id(n), { visibility = Key(n, "visibility") })
end

-- Makes or brings back pane n's panel.
function P:ShowPane(n)
  local ctx = self.ctx
  ctx:Panel(Id(n), self:Spec(n))
  self.made[n] = true
  self:ApplyPlace(n)
  self:ApplyVisibility(n)
  self:Draw(n)
end

-- The panes on screen follow the list: listed ones shown, the others hidden (a delete, Reset all settings, an import),
-- stacked in its order. Out of combat only (a pane may be protected by what it holds).
function P:Sync()
  local ctx = self.ctx
  ctx:Secure(function()
    local list = P:List()
    local listed = {}
    for _, n in ipairs(list) do
      listed[n] = true
      P:ShowPane(n)
    end
    for n in pairs(P.made) do
      if not listed[n] then ctx:SetPanelHidden(Id(n), true) end
    end
    P:Levels(list)
  end)
end

function P:Levels(list)
  local ctx = self.ctx
  local levels = Model.Levels(list)
  for n, level in pairs(levels) do
    ctx:SetPanelLevel(Id(n), level)
    local f = ctx:PanelFrame(Id(n))
    if f and f._pane then Draw.SetLevel(f._pane, level) end
  end
end

-- A new stacking order (Bring forward, Send back).
function P:Restack(list)
  self.ctx:Set("list", Model.FormatList(list))
end

-- Adding, duplicating, deleting -----------------------------------------------------------------------------------------
local function toast(ctx, text, kind, action, sub)
  ctx:Feedback("toast", { text = text, sub = sub, kind = kind or "success", action = action })
end
P.Toast = toast

-- A slot used before keeps nothing: its settings, place and style go.
function P:Wipe(n)
  local ctx = self.ctx
  for k in pairs(ctx:CopyStored(Model.Prefix(n))) do ctx:Set(k, nil) end
  ctx:ForgetPanel(Id(n))
  self.looks[n], self.previewing[n] = nil, nil
end

-- opts: rect (drawn, screen units) or edge (a strip), settings (field -> value, a duplicate's), style (an element
-- entry), holder (the pane to attach it to; nil: the one it was drawn inside; false: none). Returns n or nil.
function P:Add(opts)
  local ctx = self.ctx
  if InCombatLockdown() then return nil end
  local list = self:List()
  local n = Model.FreeSlot(list)
  if not n then
    toast(ctx, "All " .. MAX .. " panes are in use", "warning", nil, "delete one to add another")
    return nil
  end
  local holder = opts.holder
  if holder == nil and opts.rect then holder = ctx:HolderAt(opts.rect) end
  self:Wipe(n)
  for field, v in pairs(opts.settings or {}) do ctx:Set(Key(n, field), v) end
  local rect = opts.rect or Model.Centered(UIParent:GetWidth(), UIParent:GetHeight(), DEFAULT_SIZE.w, DEFAULT_SIZE.h)
  ctx:Set(Key(n, "rect"), Model.EncodeRect(rect))
  if opts.edge then
    ctx:Set(Key(n, "edge"), opts.edge)
    ctx:Set(Key(n, "thickness"), Model.STRIP[opts.edge])
  end
  ctx:Set("list", Model.FormatList(Model.With(list, n)))
  if opts.style then ctx:SetPanelStyle(Id(n), opts.style) end
  if holder then ctx:AttachPanel(Id(n), holder) end
  toast(ctx, "Pane " .. n .. " added", "success", { label = "Undo", fn = function() P:Delete(n, true) end })
  return n
end

-- Mover tools: draw a pane, or a strip along an edge; the new pane's popover opens.
function P:DrawPane()
  local ctx = self.ctx
  ctx:DrawRect(function(rect)
    local n = P:Add({ rect = rect })
    if n then ctx:OpenPanelStyle(Id(n)) end
  end)
end

function P:AddStrip(edge)
  local n = self:Add({ edge = edge, holder = false })
  if n then self.ctx:OpenPanelStyle(Id(n)) end
end

function P:Duplicate(n)
  local ctx = self.ctx
  local rect = ctx:PanelRect(Id(n))
  if not rect then return end
  local settings = {}
  local prefix = Model.Prefix(n)
  for k, v in pairs(ctx:CopyStored(prefix)) do settings[k:sub(#prefix + 1)] = v end
  settings.rect = nil
  local m = self:Add({ rect = Model.DuplicateRect(rect, UIParent:GetWidth(), UIParent:GetHeight(), 24),
    settings = settings, style = ctx:PanelStyle(Id(n)), holder = ctx:PanelHolder(Id(n)) or false })
  if m then
    -- Right above its source in the stacking order.
    local list = Model.Without(self:List(), m)
    self:Restack(Model.With(list, m, (Model.IndexOf(list, n) or #list) + 1))
    ctx:OpenPanelStyle(Id(m))
  end
end

function P:LetGo(n)
  local ids, why = self.ctx:DetachPanels(Id(n))
  if not ids then
    toast(self.ctx, "Pane " .. n .. " can't let go now", "warning", nil, why)
    return
  end
  if #ids > 0 then
    toast(self.ctx, "Pane " .. n .. ": let go of " .. #ids .. (#ids == 1 and " element" or " elements"), "info", nil,
      "the mover's Cancel puts them back")
  end
end

-- quiet: no toast (the Undo of an add).
function P:Delete(n, quiet)
  local ctx = self.ctx
  if InCombatLockdown() then return end
  local list = self:List()
  local at = Model.IndexOf(list, n)
  if not at then return end
  local record, why = ctx:ForgetPanel(Id(n))
  if not record then
    toast(ctx, "Can't delete Pane " .. n .. " now", "warning", nil, why)
    return
  end
  local saved = ctx:CopyStored(Model.Prefix(n))
  for k in pairs(saved) do ctx:Set(k, nil) end
  ctx:Set("list", Model.FormatList(Model.Without(list, n)))
  self.looks[n], self.previewing[n] = nil, nil
  if quiet then return end
  toast(ctx, "Pane " .. n .. " deleted", "info", { label = "Undo", fn = function() P:Restore(n, saved, record, at) end })
end

function P:Restore(n, saved, record, at)
  local ctx = self.ctx
  if InCombatLockdown() then return end
  if self:Listed(n) then
    toast(ctx, "Pane " .. n .. " is in use again", "warning", nil, "it was drawn again after the delete")
    return
  end
  for k, v in pairs(saved) do ctx:Set(k, v) end
  ctx:Set("list", Model.FormatList(Model.With(self:List(), n, at)))
  ctx:RememberPanel(record)
end

-- Lifecycle -------------------------------------------------------------------------------------------------------------
-- Whether pane n has a picture of the zone the player is in (redrawn when the zone changes).
function P:FollowsZone(n)
  for _, layer in ipairs(self:Layers(n)) do
    if layer.kind == "pic" and not layer.hide and Model.Value(layer, "picShows") == "zone" then return true end
  end
  return false
end

function P:OnEnable(ctx)
  self.ctx = ctx
  self.queued, self.waiting = false, {}
  ctx:SetMoverTools({ label = "Panes", tools = {
    { label = "Draw a pane", hint = "drag out a rectangle; drawn inside another pane, it is attached to it",
      run = function() P:DrawPane() end },
    { label = "Top", hint = "a strip along the top edge of the screen", run = function() P:AddStrip("TOP") end },
    { label = "Bottom", hint = "a strip along the bottom edge", run = function() P:AddStrip("BOTTOM") end },
    { label = "Left", hint = "a strip down the left edge", run = function() P:AddStrip("LEFT") end },
    { label = "Right", hint = "a strip down the right edge", run = function() P:AddStrip("RIGHT") end },
  } })
  -- The zone's own map follows the player.
  local function zone()
    for _, n in ipairs(P:List()) do
      if P:FollowsZone(n) then P:Draw(n) end
    end
  end
  ctx:RegisterEvent("ZONE_CHANGED_NEW_AREA", zone, { coalesce = 0.5 })
  ctx:RegisterEvent("PLAYER_ENTERING_WORLD", zone, { coalesce = 0.5 })
  self:Sync()
end

function P:OnDisable()
  self.waiting = {}
  -- The layer editor's pages listened through this enable's ctx: dropped, made again when the editor shows next.
  if self.EditorRelease then self:EditorRelease() end
end

-- Routes: what a change redoes, by its option's refresh (the host calls them, ARCHITECTURE §3.8). A pane's own
-- setting ("p<n>_...") redoes that pane, if it is one; the setting for all panes, every pane.
local function pane(fn)
  return function(self, ctx, key)
    local n = Model.SplitKey(key)
    if n and self:Listed(n) then fn(self, ctx, n) end
  end
end
P.routes = {
  list = function(self) self:Sync() end,
  place = pane(function(_, ctx, n) ctx:Secure(function() P:ApplyPlace(n) P:Draw(n) end) end),
  draw = pane(function(self, _, n) self:Draw(n) end),
  visibility = function(self, _, key)
    local n = Model.SplitKey(key)
    if n then
      if self:Listed(n) then self:ApplyVisibility(n) end
      return
    end
    for _, m in ipairs(self:List()) do self:ApplyVisibility(m) end
  end,
}

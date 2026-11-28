-- Keystone_ActionBars: what the other bars share (AB.Other), before their files (PetBar, StanceBar, TotemBar, BagBar,
-- MicroMenu).
--
-- AB.Other runs each other bar from a definition (O.Register): its hidden settings and their route, its panel (made
-- the first time the bar is on, kept for the session like the action bars'), its AB.Bars entry, turning it on and
-- off, its layout (protected: through AB:Secure), and giving back the game's buttons it adopted. The pet, stance and
-- totem bars hold their own buttons in a secure header whose "vis" driver shows and hides them in combat
-- (AB:ApplyVisibility, AB:ApplyDriver); the bag bar, the micro menu and the group finder eye hold the game's own
-- buttons in a plain holder: those are moved into the panel and put back in their cell when the game moves them
-- (O.Adopt: their SetPoint post-hooked through ctx:Hook, nothing else written on them), and given back to their own
-- parent and points when the bar turns off or the plugin does.
local _, AB = ...
local Model, K = AB.Model, AB.K

local O = {}
AB.Other = O
O.QUICK = {}

local function G(name) return rawget(_G, name) end
O.G = G

-- Whether the client has a frame template (the pet and stance buttons'); a client without the lookup says yes.
function O.Template(name)
  local X = G("C_XMLUtil")
  if X and X.GetTemplateInfo then return X.GetTemplateInfo(name) ~= nil end
  return true
end

-- Tooltips as the Tooltip settings say (the host's one rule, ctx:TooltipSuppressed).
function O.TooltipOK()
  local ctx = AB.ctx
  return not (ctx and ctx:TooltipSuppressed())
end

-- Settings ------------------------------------------------------------------------------------------------------------
-- The other bars' hidden settings, as the style popover lists them (§4.13), from the builders every bar shares
-- (AB.OPT, Plugin.lua). An entry's field becomes the key <id>_<field>; every setting's refresh is the bar's own route
-- (AB.Routes[id]).
O.OPT = AB.OPT

function O.Declare(id, list)
  O.QUICK[id] = AB.BarKeys(id, list, id)
  AB:Add("hidden", list)
end

-- What a change of each field redoes (a bar's definition may add its own: a kind, or fn(bar, field)).
local KINDS = { perRow = "layout", size = "layout", spacing = "layout", scale = "layout", hotkeys = "config",
  grid = "config", alpha = "alpha", clickThrough = "clicks", visibility = "visibility", visMacro = "visibility" }

-- The bars ------------------------------------------------------------------------------------------------------------
-- def: { id, secure (a secure header, else a plain holder), looks (the element looks), keys (the binding mode's
--   popover action), advanced, grip (the mover's corner sets per row: def.fit), visPrefix, alpha (false: no
--   Opacity), fields, available() -> ok, reason, build(bar), layout(bar) (out of combat), size(bar) -> w, h,
--   fit(bar, w, h) -> per row, configure(bar), clicks(bar) (out of combat), active(bar) -> shown now (default true),
--   release(bar) (give back what it adopted), enable(ctx), disable(ctx) }
O.Defs = {}
local VIS = [[ if newstate == "hide" then self:Hide() else self:Show() end ]]

-- The panel's build: the bar's frames, once a session.
function O.Build(def, f)
  local id = def.id
  local bar = AB.Bars[id] or { def = Model.Def(id), id = id, panelId = Model.PanelId(id), buttons = {} }
  bar.panel = f
  local bg = f:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(f)
  bg:Hide()
  bar.bg = bg
  local frame
  if def.secure then
    frame = CreateFrame("Frame", Model.HeaderName(id), f, "SecureHandlerStateTemplate")
    frame:SetAttribute("_onstate-vis", VIS)
    bar.header = frame
  else
    frame = CreateFrame("Frame", nil, f)
    bar.holder = frame
  end
  frame:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  frame:SetSize(1, 1)
  frame:SetFrameLevel(f:GetFrameLevel() + 4)
  bar.visPrefix = def.visPrefix
  bar.size = function() return def.size(bar) end
  bar.refresh = function(route, quiet) O.Refresh(def, route, quiet) end
  if def.alpha ~= false and not def.secure then bar.alphaFrame = frame end
  AB.Bars[id] = bar
  if def.build then def.build(bar) end
end

-- The panel spec, made again on every enable (the host takes every style field from the spec it is given).
function O.Spec(def)
  local id = def.id
  local places = AB:DefaultPlaces()
  return {
    title = Model.Def(id).label, chrome = false, secure = def.secure and true or false, strata = "MEDIUM",
    resizable = def.grip and true or false, moverOutline = true, minSize = { 16, 16 }, maxSize = { 1600, 1600 },
    default = places[id],
    size = function()
      local bar = AB.Bars[id]
      if bar then return def.size(bar) end
      local w, h = Model.DefaultDims(id)
      return w, h
    end,
    onSized = def.grip and function(w, h) O.Sized(def, w, h) end or nil,
    build = function(f) O.Build(def, f) end,
    looks = def.looks and AB.Look.LOOKS or nil,
    quick = O.QUICK[id],
    advanced = def.advanced, advancedArt = true,
    applyLook = function(_, look, advanced) AB:ApplyLook(id, look, advanced) end,
    actions = AB:Actions(id, def.keys),
  }
end

-- The bar on or off, as its setting and the client say (out of combat).
function O.ApplyNow(def)
  local ctx, id = AB.ctx, def.id
  if not (ctx and ctx.active) then return end
  local bar = AB.Bars[id]
  if def.available() and AB:IsOn(id) then
    ctx:Panel(Model.PanelId(id), O.Spec(def))
    bar = AB.Bars[id]
    if not bar then return end
    bar.on = def.active == nil or def.active(bar) and true or false
    if bar.on then
      def.layout(bar)
      ctx:RefitPanel(bar.panelId)
      if def.clicks then def.clicks(bar) end
      if def.configure then def.configure(bar) end
      AB:DrawLook(bar)
      AB:ApplyAlpha(id)
    else
      if def.release then def.release(bar) end
      ctx:SetPanelHidden(bar.panelId, true)
    end
    AB:ApplyVisibility(id, true)
  elseif bar then
    bar.on = false
    AB:ApplyDriver(bar)
    if def.release then def.release(bar) end
    ctx:SetPanelHidden(bar.panelId, true)
  end
  AB.Keys.Reassign()
  AB:UpdateDefaults()
  AB:ApplyBlizzard()
end

-- quiet: a change the game made (forms learned, a loading screen): no combat toast.
function O.Apply(def, quiet)
  AB:Secure("other:" .. def.id, function() O.ApplyNow(def) end, quiet)
end

function O.Layout(def, quiet)
  local id = def.id
  AB:Secure("layout:" .. id, function()
    local bar = AB.Bars[id]
    if not (bar and bar.on) then return end
    def.layout(bar)
    AB.ctx:RefitPanel(bar.panelId)
    if def.clicks then def.clicks(bar) end
    if def.configure then def.configure(bar) end
    AB:DrawLook(bar)
    AB.Keys.Reassign()
    AB:UpdateDefaults()
  end, quiet)
end

-- A setting for all bars changed (the foundation's routes call bar.refresh). quiet: no combat toast (a text or look).
function O.Refresh(def, route, quiet)
  local bar = AB.Bars[def.id]
  if not bar then return end
  if route == "config" then
    if bar.on and def.configure then def.configure(bar, quiet) end
  elseif route == "clicks" then
    if def.clicks then
      AB:Secure("clicks:" .. def.id, function() if bar.on then def.clicks(bar) end end)
    end
  elseif route == "layout" then
    O.Layout(def)
  elseif route == "alpha" then
    AB:ApplyAlpha(def.id)
  end
end

-- The mover's grip was let go: per row from the new width (the count is the game's).
function O.Sized(def, w, h)
  local bar = AB.Bars[def.id]
  if not (bar and def.fit) then return end
  local per = def.fit(bar, w, h)
  if per then AB.ctx:Set(Model.Key(def.id, "perRow"), per) end
  O.Layout(def)
end

local function route(def)
  return function(_, key)
    local _, field = Model.SplitKey(key)
    if not field then return end
    if field == "on" then
      O.Apply(def)
      return
    end
    local kind = def.fields[field] or "layout"
    if type(kind) == "function" then
      kind(AB.Bars[def.id], field)
    elseif kind == "visibility" then
      AB:ApplyVisibility(def.id)
    else
      O.Refresh(def, kind)
    end
  end
end

function O.Register(def)
  O.Defs[def.id] = def
  local fields = {}
  for k, v in pairs(KINDS) do fields[k] = v end
  for k, v in pairs(def.fields or {}) do fields[k] = v end
  def.fields = fields
  AB.Routes[def.id] = route(def)
  if def.looks then AB:AddLookRow(def.id) end
  -- The bar's toggle (the foundation's, in Content's Bars group) muted with a reason for a bar the client or the
  -- character doesn't have.
  AB.Muted[def.id] = function()
    local ok, reason = def.available()
    if not ok then return true, reason end
    if def.unavailable then return def.unavailable() end
    return false
  end
  AB:Area(def.id, {
    Enable = function(ctx)
      if def.enable then def.enable(ctx) end
      O.Apply(def, true)
    end,
    Disable = function(ctx)
      if def.disable then def.disable(ctx) end
      local bar = AB.Bars[def.id]
      if not bar then return end
      ctx:Secure(function()
        bar.on = false
        AB:ApplyDriver(bar)
        if def.release then def.release(bar) end
      end)
    end,
  })
end

-- A secure header's buttons in a grid (pet and stance: left to right, from the top), scaled to the button size.
function O.Grid(bar, n, perRow, size, spacing)
  local header = bar.header
  local scale = size / (bar.native or size)
  header:SetScale(scale)
  local count = math.max(1, n)
  local w, h = Model.BarSize(count, perRow, size, spacing)
  header:SetSize(w / scale, h / scale)
  local grid = Model.Grid(count, perRow, size, spacing, "ltr", "top")
  for i, b in ipairs(bar.buttons) do
    if i <= n then
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", header, "TOPLEFT", grid[i].x / scale, -grid[i].y / scale)
      b:SetAttribute("statehidden", nil)
      b:Show()
    else
      b:Hide()
      b:SetAttribute("statehidden", true)
    end
  end
end

-- Button parts --------------------------------------------------------------------------------------------------------
-- Cooldowns go to the widget as the game gives them; only readable ones go through the game's helper (which
-- compares them).
function O.Cooldown(cd, start, duration, enable)
  if not cd then return end
  if K.IsSecret(start) or K.IsSecret(duration) or K.IsSecret(enable) then
    cd:SetCooldown(start, duration)
    return
  end
  local set = G("CooldownFrame_Set")
  if set then
    set(cd, start, duration, enable)
  elseif type(start) == "number" and type(duration) == "number" and duration > 0 then
    cd:SetCooldown(start, duration)
  elseif cd.Clear then
    cd:Clear()
  end
end

-- The hotkey text of a pet or stance button (the binding mode's own reading of its keys).
function O.Hotkey(b, show)
  local hk = b.HotKey or G(b:GetName() .. "HotKey")
  if not hk then return end
  local text = ""
  if show then text = AB.Keys.Hotkey(b) or "" end
  hk:SetText(text)
  hk:SetShown(text ~= "")
end

-- The look drawn again after an update of the button's own (the looks' file, when it has drawn one).
function O.Redraw(b) AB.Look.Refresh(b) end

function O.Icon(b) return b.icon or G(b:GetName() .. "Icon") end

-- Adopting the game's buttons (bags, micro menu, the group finder eye) ----------------------------------------------
-- adopted[button] = { holder, x, y, taken, show }: where it goes; saved[button]: its own parent, points and shown
-- state from before, until it is given back. placing: Keystone is moving it (its own SetPoint hook stays out).
local adopted, saved = {}, {}
local placing = false
O.hooked = {}   -- buttons hooked in this enable (the host empties hooks on disable)

-- Edit Mode systems keep the frame's own point methods under a Base name; those don't run Edit Mode's bookkeeping.
local function clearPoints(b) (b.ClearAllPointsBase or b.ClearAllPoints)(b) end
local function setPoint(b, ...) (b.SetPointBase or b.SetPoint)(b, ...) end
local function blocked(b) return InCombatLockdown() and b:IsProtected() end
O.Blocked = blocked

local function guarded(fn, ...)
  placing = true
  local ok, err = pcall(fn, ...)
  placing = false
  if not ok then error(err, 0) end
end

local function place(b, a)
  if b:GetParent() ~= a.holder then b:SetParent(a.holder) end
  clearPoints(b)
  setPoint(b, "TOPLEFT", a.holder, "TOPLEFT", a.x, -a.y)
end

function O.Place(b)
  local a = adopted[b]
  if not a then return end
  if blocked(b) then
    AB:Secure("other:place", O.PlaceAll, true)
    return
  end
  guarded(place, b, a)
end

function O.PlaceAll()
  for b in pairs(adopted) do O.Place(b) end
end

function O.IsAdopted(b) return adopted[b] ~= nil end

-- fn(button, parent) hears the game give a button it took (see taken) a new parent, while it isn't adopted.
O.watch = {}
function O.Watch(b, fn) O.watch[b] = fn end

local function hookButton(ctx, b)
  if O.hooked[b] then return end
  O.hooked[b] = true
  local function back(self) if not placing and adopted[self] then O.Place(self) end end
  ctx:Hook(b, "SetPoint", back)
  if b.SetPointBase then ctx:Hook(b, "SetPointBase", back) end
  ctx:Hook(b, "SetParent", function(self, parent)
    local a = adopted[self]
    if placing then return end
    if not a then
      if O.watch[self] then O.watch[self](self, parent) end
      return
    end
    if a.taken and a.taken(parent) then
      -- The game took it elsewhere: it goes with the game (see MicroMenu.lua), nothing given back.
      adopted[self], saved[self] = nil, nil
      if a.onTaken then a.onTaken(parent) end
      return
    end
    O.Place(self)
  end)
  if b.SetBarExpanded then
    -- The game's bags bar hides the bag slots when it is collapsed; in the bag bar they stay.
    ctx:Hook(b, "SetBarExpanded", function(self)
      local a = adopted[self]
      if a and a.show and not placing and not blocked(self) then self:Show() end
    end)
  end
end

-- Moves the game's button b into holder at x, y (from the top left). opts: show (shown while adopted, its own
-- shown state back after), taken(parent) -> the game took it (it follows the game), onTaken(parent).
function O.Adopt(ctx, b, holder, x, y, opts)
  if not b then return end
  opts = opts or {}
  if not saved[b] then
    local s = { parent = b:GetParent(), shown = b:IsShown(), points = {} }
    for i = 1, b:GetNumPoints() do s.points[i] = { b:GetPoint(i) } end
    saved[b] = s
  end
  adopted[b] = { holder = holder, x = x, y = y, show = opts.show, taken = opts.taken, onTaken = opts.onTaken }
  hookButton(ctx, b)
  O.Place(b)
  if opts.show and not b:IsShown() and not blocked(b) then b:Show() end
end

local function giveBack(b, s)
  b:SetParent(s.parent or UIParent)
  clearPoints(b)
  for _, p in ipairs(s.points) do setPoint(b, unpack(p)) end
  if s.show then b:SetShown(s.shown) end
end

-- Back to its own parent and points (and shown state, if the bar showed it).
function O.GiveBack(b)
  local a, s = adopted[b], saved[b]
  adopted[b], saved[b] = nil, nil
  if not s then return end
  s.show = a and a.show
  guarded(giveBack, b, s)
end

-- Once per enable, before the bars' own areas: the buttons hooked in the last enable are hooked again.
AB:Area("other", { Enable = function() O.hooked = {} end })

-- Keystone_ActionBars: paging and targeting on the action bars' headers (docs/ACTIONBARS.md §4.5, §4.10; Bartender's
-- features #12-#14, #19, #55-#67, rebuilt). Each bar's header gets a "page" state driver (PagingModel.Driver) whose
-- restricted snippet turns "possess" into the page the game hands out and sends the page to the buttons
-- (ChildUpdate "state", LibActionButton's own); the editor's "Hide this bar" entries go to the bar's visibility
-- driver instead (AB.VisibilityPrefix). Mouse-over casting and auto-assist are three more state drivers per header
-- (ks-help, ks-harm, ks-any: the unit a helpful, harmful or other spell goes to) and a snippet on each button that
-- picks one by the spell the button holds (smart targeting, with the spellbook's override spell IDs). The Clicks rows
-- Self-cast key and Focus-cast key write the game's own modified clicks. Every protected change goes through
-- AB:Secure; in combat the drivers run and nothing is rebuilt.
local _, AB = ...
local Model, PM = AB.Model, AB.PagingModel

local Paging = {}
AB.Paging = Paging

-- The player's class (read once, when first needed: not at load).
local playerClass
function Paging.Class()
  if playerClass == nil then
    local get = rawget(_G, "UnitClass")
    local class
    if get then class = select(2, get("player")) end
    playerClass = class or false
  end
  return playerClass or nil
end

-- Options ---------------------------------------------------------------------------------------------------------------
local KEYS = { { value = "ALT", text = "Alt" }, { value = "CTRL", text = "Ctrl" }, { value = "SHIFT", text = "Shift" },
  { value = "NONE", text = "Off" } }
local MOUSEOVER_KEYS = { { value = "NONE", text = "No key needed" }, { value = "ALT", text = "Alt" },
  { value = "CTRL", text = "Ctrl" }, { value = "SHIFT", text = "Shift" } }
local IS_KEY = { ALT = true, CTRL = true, SHIFT = true, NONE = true }

-- The game's modified click (SELFCAST, FOCUSCAST) as one of the choices, or nil.
local function modifiedClick(action)
  local get = rawget(_G, "GetModifiedClick")
  local v = get and get(action)
  if type(v) == "string" and IS_KEY[v:upper()] then return v:upper() end
  return nil
end

AB:Add("clicks", {
  { key = "selfCastKey", type = "select", label = "Self-cast key", default = "ALT", values = KEYS,
    inherit = function() return modifiedClick("SELFCAST") end, inheritLabel = "the game's self-cast key",
    requires = "selfCast", hint = "the game's own setting: other addons use it too", refresh = "modclick" },
}, "selfCast")
AB:Add("clicks", {
  { key = "focusCastKey", type = "select", label = "Focus-cast key", default = "NONE", values = KEYS,
    inherit = function() return modifiedClick("FOCUSCAST") end, inheritLabel = "the game's focus-cast key",
    requires = "focusCast", hint = "hold it to cast on your focus; the game's own setting", refresh = "modclick" },
}, "focusCast")
AB:Add("clicks", {
  { key = "mouseoverKey", type = "select", label = "Mouseover casting key", default = "NONE", values = MOUSEOVER_KEYS,
    hint = "for bars with Mouseover casting on", refresh = "targets" },
}, "rightSelf")

-- Each action bar's paging (§4.5.1): one data setting, drawn by the popover's Paging editor (PagingEditor.lua).
local DATA = {}
for _, def in ipairs(Model.BARS) do
  DATA[#DATA + 1] = { key = Model.Key(def.id, "paging"), type = "data", label = def.label .. ": paging",
    refresh = "paging", clean = function(v, check) return PM.Clean(v, check) end }
end
AB:Add("hidden", DATA)

-- Data ------------------------------------------------------------------------------------------------------------------
function Paging.Stored(id) return AB.ctx and AB.ctx:Get(Model.Key(id, "paging")) or nil end
-- The bar's paging in effect (its default with the stored table over it).
function Paging.Data(id) return PM.Effective(Paging.Stored(id), id, Paging.Class()) end
-- The bar's page driver and its visibility clauses now.
function Paging.Drivers(id)
  local data = Paging.Data(id)
  if not data then return nil end
  return PM.Driver(data, Paging.Class())
end

-- The "Hide this bar" entries, for the bar's visibility driver (the foundation puts them first).
function AB.VisibilityPrefix(id)
  if not Model.IsActionBar(id) then return nil end
  local _, prefix = Paging.Drivers(id)
  return prefix
end

-- Restricted snippets -----------------------------------------------------------------------------------------------------
-- The header's page state: "possess" is the page the game hands out (a temporary shapeshift's, else the bonus
-- bar's: Mind Control, a quest's possession), anything that isn't a page the bar's Otherwise page.
local PAGE_SNIPPET = [[
  local page = newstate
  if page == "possess" then
    if HasTempShapeshiftActionBar() then
      page = GetTempShapeshiftBarIndex()
    elseif HasBonusActionBar() then
      page = GetBonusBarIndex()
    else
      page = nil
    end
  end
  page = tonumber(page)
  if not page or page < 0 or page > 18 then page = self:GetAttribute("ks-default") or 0 end
  self:SetAttribute("ks-page", page)
  control:ChildUpdate("state", page)
]]

-- The header's target states: the unit each kind of spell goes to ("nil": the button's own target).
local function targetSnippet(name)
  return ([[
  local unit = newstate
  if unit == "nil" then unit = nil end
  control:ChildUpdate("%s", unit)
]]):format(name)
end

-- A button hears a target state: kept, and used when its spell is of that kind.
local function childSnippet(kind)
  return ([[
  self:SetAttribute("ks-unit-%s", message)
  if self:GetAttribute("ks-aim") == "%s" then self:SetAttribute("unit", message) end
]]):format(kind, kind)
end

-- Run by LibActionButton when a button's action changes (its "OnStateChanged"), in the header's environment, where
-- KS_Book (the spellbook's override spell IDs) lives: which kind the spell is, and its unit.
local SMART_SNIPPET = [[
  local state, kind, action = ...
  self:SetAttribute("ks-aim", nil)
  self:SetAttribute("unit", nil)
  if not self:GetAttribute("smarttarget") then return end
  if kind == "action" then kind, action = GetActionInfo(action) end
  if kind == "spell" and action and action > 0 then
    local id = (KS_Book and KS_Book[action]) or action
    local help, harm = IsSpellHelpful(id), IsSpellHarmful(id)
    local aim = "any"
    if help and not harm then aim = "help" elseif harm and not help then aim = "harm" end
    self:SetAttribute("ks-aim", aim)
    self:SetAttribute("unit", self:GetAttribute("ks-unit-" .. aim))
  end
]]
local BUTTON_SNIPPET = [[
  if self:GetAttribute("statehidden") then return end
  local header = self:GetParent()
  if not header then return end
  local smart = header:GetAttribute("ks-smart")
  if smart then header:RunFor(self, smart, ...) end
]]
-- After the spellbook changed: every button works out its kind again, on the page it shows.
local RESTATE_SNIPPET = [[
  local page = self:GetAttribute("ks-page")
  if page then control:ChildUpdate("state", page) end
]]

local TARGETS = { { state = "ks-help", kind = "help" }, { state = "ks-harm", kind = "harm" }, { state = "ks-any", kind = "any" } }

-- For the specs: every snippet must read as Lua.
Paging.SNIPPETS = { page = PAGE_SNIPPET, smart = SMART_SNIPPET, button = BUTTON_SNIPPET, restate = RESTATE_SNIPPET,
  help = targetSnippet("ks-help"), child = childSnippet("help") }

-- The spellbook's override spell IDs (the ID an action shows -> the spellbook's own), read out of combat.
local book = {}
local function readBook()
  local out = {}
  local SB, E = rawget(_G, "C_SpellBook"), rawget(_G, "Enum")
  local bank = E and E.SpellBookSpellBank and E.SpellBookSpellBank.Player
  local types = E and E.SpellBookItemType or {}
  local spell, none = types.Spell, types.None
  if not (SB and SB.GetSpellBookItemType and bank) then return out end
  for i = 1, 2000 do
    local ok, kind, actionId, spellId = pcall(SB.GetSpellBookItemType, i, bank)
    if not ok or kind == nil or (none ~= nil and kind == none) then break end
    if (kind == spell or kind == "SPELL") and type(actionId) == "number" and type(spellId) == "number"
      and spellId ~= actionId and spellId > 0 and actionId > 0 then
      out[spellId] = actionId
    end
  end
  return out
end

local function bookSnippet()
  local lines = { "KS_Book = newtable()" }
  for from, to in pairs(book) do lines[#lines + 1] = ("KS_Book[%d] = %d"):format(from, to) end
  return table.concat(lines, "\n")
end

-- Applying (protected: out of combat) -----------------------------------------------------------------------------------
local state = {} -- id -> { page = driver registered, targets = { [state] = driver }, ready = snippets set, book }

local function stateOf(id)
  local s = state[id]
  if not s then
    s = { targets = {} }
    state[id] = s
  end
  return s
end

local function setUp(bar, s)
  if s.ready == bar.header then return end
  local h = bar.header
  h:SetAttribute("_onstate-page", PAGE_SNIPPET)
  for _, t in ipairs(TARGETS) do h:SetAttribute("_onstate-" .. t.state, targetSnippet(t.state)) end
  h:SetAttribute("ks-smart", SMART_SNIPPET)
  s.ready = h
end

local function targetOptions(id)
  local ctx = AB.ctx
  return { mouseover = ctx:Get(Model.Key(id, "mouseover")), assist = ctx:Get(Model.Key(id, "assist")),
    key = ctx:Get("mouseoverKey"), selfCast = ctx:Get("selfCast"), focusCast = ctx:Get("focusCast") }
end

local function dropTargets(h, s)
  for _, t in ipairs(TARGETS) do
    if s.targets[t.state] then UnregisterStateDriver(h, t.state) end
    s.targets[t.state] = nil
  end
end

-- Mouse-over casting and auto-assist on one bar: the buttons' snippets and the header's target drivers. Returns
-- whether the buttons have to work their kind out again (smart targeting turned on or off, a new spellbook).
local function applyTargets(bar, s, force)
  local h = bar.header
  local drivers = {}
  drivers["ks-help"], drivers["ks-harm"], drivers["ks-any"] = PM.TargetDrivers(targetOptions(bar.id))
  local smart = drivers["ks-help"] ~= nil
  for _, b in ipairs(bar.buttons or {}) do
    if smart then
      for _, t in ipairs(TARGETS) do b:SetAttribute("_childupdate-" .. t.state, childSnippet(t.kind)) end
      b:SetAttribute("OnStateChanged", BUTTON_SNIPPET)
      b:SetAttribute("smarttarget", true)
    elseif b:GetAttribute("smarttarget") then
      b:SetAttribute("smarttarget", nil)
      b:SetAttribute("OnStateChanged", nil)
      b:SetAttribute("ks-aim", nil)
      b:SetAttribute("unit", nil)
      for _, t in ipairs(TARGETS) do b:SetAttribute("ks-unit-" .. t.kind, nil) end
    end
  end
  local changed = s.smart ~= smart
  s.smart = smart
  if smart and s.book ~= book then
    h:Execute(bookSnippet())
    s.book = book
    changed = true
  end
  for _, t in ipairs(TARGETS) do
    local d = drivers[t.state]
    if force or s.targets[t.state] ~= d then
      if s.targets[t.state] then UnregisterStateDriver(h, t.state) end
      -- Forget the last unit, so the driver's first one reaches every button.
      h:SetAttribute("state-" .. t.state, nil)
      if d then RegisterStateDriver(h, t.state, d) end
      s.targets[t.state] = d
    end
  end
  return changed
end

-- One bar's drivers as its settings say (force: register again even if unchanged, for new or changed buttons).
local function applyNow(id, force)
  local bar = AB.Bars[id]
  if not (bar and bar.header and AB.ctx) then return end
  local h, s = bar.header, stateOf(id)
  setUp(bar, s)
  if bar.on == false then
    if s.page then UnregisterStateDriver(h, "page") end
    s.page = nil
    dropTargets(h, s)
    return
  end
  local data = Paging.Data(id)
  if not data then return end
  local page = PM.Driver(data, Paging.Class())
  h:SetAttribute("ks-default", PM.Page(data.default) or bar.def.page)
  local restate = applyTargets(bar, s, force)
  if force or s.page ~= page then
    if s.page then UnregisterStateDriver(h, "page") end
    -- A state no driver gives, so the driver's first page counts as a change and reaches every button.
    h:SetAttribute("state-page", "0")
    RegisterStateDriver(h, "page", page)
    s.page = page
  elseif restate then
    h:Execute(RESTATE_SNIPPET)
  end
end

-- After a bar is made, its buttons change, or it turns on or off (the foundation calls this, out of combat).
function Paging.Apply(id) AB:Secure("paging:" .. id, function() applyNow(id, true) end, true) end

-- A setting changed: the bar's drivers, and its visibility (the hides). quiet: a change the game made.
function Paging.Refresh(id, quiet)
  if not AB.Bars[id] then return end
  local force = InCombatLockdown()
  AB:Secure("paging:" .. id, function() applyNow(id, force) end, quiet)
  AB:ApplyVisibility(id, quiet)
end

local function actionBars(fn)
  for _, def in ipairs(Model.BARS) do
    if AB.Bars[def.id] then fn(def.id) end
  end
end

-- The game changed something (forms learned, a loading screen): the page and target drivers again, registered only
-- where they changed. The hides depend on the settings alone, so the visibility drivers stay.
function Paging.RefreshAll()
  actionBars(function(id)
    local force = InCombatLockdown()
    AB:Secure("paging:" .. id, function() applyNow(id, force) end, true)
  end)
end

-- The spellbook again, and every bar that targets smartly works its buttons out again.
function Paging.ReadBook()
  AB:Secure("paging:book", function()
    local now = readBook()
    local same = true
    for k, v in pairs(now) do if book[k] ~= v then same = false break end end
    for k in pairs(book) do if now[k] == nil then same = false break end end
    if same then return end
    book = now
    actionBars(function(id) applyNow(id, false) end)
  end, true)
end

-- The game's modified clicks (Self-cast key, Focus-cast key): what the setting holds, written out of combat. Unset:
-- the game's value stays as it is.
local MODCLICK = { selfCastKey = "SELFCAST", focusCastKey = "FOCUSCAST" }
local function writeModClick(key, quiet)
  local action = MODCLICK[key]
  local ctx = AB.ctx
  if not (action and ctx) then return end
  local v = ctx:GetStored(key)
  if v == nil then return end
  AB:Secure("modclick:" .. key, function()
    local set, save = rawget(_G, "SetModifiedClick"), rawget(_G, "SaveBindings")
    if not set or modifiedClick(action) == v then return end
    set(action, v)
    if save then
      local which = rawget(_G, "GetCurrentBindingSet")
      save((which and which()) or 1)
    end
  end, quiet)
end

-- Routes ----------------------------------------------------------------------------------------------------------------
AB.Routes.paging = function(_, key)
  local id = Model.SplitKey(key)
  if id and Model.IsActionBar(id) then Paging.Refresh(id) end
end
AB.Routes.targets = function(_, key)
  local id = Model.SplitKey(key)
  local function one(b)
    local force = InCombatLockdown()
    AB:Secure("paging:" .. b, function() applyNow(b, force) end)
  end
  if id and Model.IsActionBar(id) then
    if AB.Bars[id] then one(id) end
  else
    actionBars(one)
  end
end
AB.Routes.modclick = function(_, key) writeModClick(key) end

-- The area ----------------------------------------------------------------------------------------------------------------
AB:Area("paging", {
  Enable = function(ctx)
    -- Forms are learned and the world loads: the drivers again (only those that changed are registered again).
    ctx:RegisterEvent("UPDATE_SHAPESHIFT_FORMS", function() Paging.RefreshAll() end, { coalesce = 0.2 })
    ctx:RegisterEvent("PLAYER_ENTERING_WORLD", function()
      Paging.RefreshAll()
      Paging.ReadBook()
    end)
    ctx:RegisterEvent("LEARNED_SPELL_IN_SKILL_LINE", function()
      Paging.ReadBook()
      Paging.RefreshAll()
    end, { coalesce = 0.5 })
    -- Self- and focus-cast come first in the target drivers.
    ctx:Listen("KS_SETTING_CHANGED", function(_, pluginId, key)
      if pluginId == ctx.id and (key == "selfCast" or key == "focusCast") then
        actionBars(function(id)
          local force = InCombatLockdown()
          AB:Secure("paging:" .. id, function() applyNow(id, force) end)
        end)
      end
    end)
    for key in pairs(MODCLICK) do writeModClick(key, true) end
    Paging.ReadBook()
    AB:Secure("paging", function() actionBars(function(id) applyNow(id, false) end) end, true)
  end,
  Disable = function(ctx)
    ctx:Secure(function()
      for id, s in pairs(state) do
        local bar = AB.Bars[id]
        local h = bar and bar.header
        if h then
          if s.page then UnregisterStateDriver(h, "page") end
          dropTargets(h, s)
        end
        s.page, s.book, s.smart = nil, nil, nil
      end
    end)
  end,
})

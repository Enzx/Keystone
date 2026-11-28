-- Keystone_ActionBars: the Paging section of an action bar's style popover (the host's spec.editor; §4.5.3). The
-- host's own option rows (ctx:OptionList) over a store that reads and writes the bar's paging table (<id>_paging),
-- so every row is a label and a dropdown ("Cat Form: Page 7", "Ctrl held: Page 6", "Bear Form: Hide this bar") with
-- its note and Reset, and the popover's Undo takes every change back. From the top: Taken over, Ctrl held, Alt held,
-- Shift held, Bar 1 page keys, one row per form of the player's class, Otherwise; a muted line saying the first row
-- that holds wins; the paging macro the rows make (copyable: what Custom paging starts from) and the hides it puts in
-- front of the bar's Show; then, under Advanced, Custom paging and its macro text, which mutes the rows above while
-- on. The rows are hidden options of the plugin's: nothing reads them as settings. Out of combat only (the popover
-- never opens in combat). The rows are pages of ctx:OptionPages (their listeners are the plugin's), released when the
-- plugin turns off; the host drops the popover's sections then and builds them again next time.
local _, AB = ...
local Model, PM = AB.Model, AB.PagingModel

-- The rows (hidden options; the editor's store holds their values) --------------------------------------------------------
local FIELDS = {
  pgTaken = "taken", pgCtrl = "ctrl", pgAlt = "alt", pgShift = "shift", pgPageKeys = "pageKeys",
  pgDefault = "default", pgCustomOn = "customOn", pgCustom = "custom",
}
local function formKey(f) return "pgForm_" .. f.id end
for _, f in ipairs(PM.FORM_LIST) do FIELDS[formKey(f)] = "form:" .. f.id end

local ROWS = {
  { key = "pgTaken", type = "select", label = "Taken over", default = "none", values = PM.TAKEN_VALUES,
    hint = "while you control another creature or a quest turns you into something" },
  { key = "pgCtrl", type = "select", label = "Ctrl held", default = PM.KEEP, values = PM.PAGE_VALUES },
  { key = "pgAlt", type = "select", label = "Alt held", default = PM.KEEP, values = PM.PAGE_VALUES },
  { key = "pgShift", type = "select", label = "Shift held", default = PM.KEEP, values = PM.PAGE_VALUES },
  { key = "pgPageKeys", type = "toggle", label = "Bar 1 page keys", default = false,
    hint = "Shift+1 to 6 and Shift+wheel turn this bar's page, as the game's Bar 1" },
}
for _, f in ipairs(PM.FORM_LIST) do
  ROWS[#ROWS + 1] = { key = formKey(f), type = "select", label = f.label, default = PM.KEEP, values = PM.PAGE_VALUES }
end
ROWS[#ROWS + 1] = { key = "pgDefault", type = "select", label = "Otherwise", default = 1, values = PM.PAGE_CHOICES,
  hint = "when none of the rows above holds" }
ROWS[#ROWS + 1] = { key = "pgHAdvanced", type = "header", label = "Advanced" }
ROWS[#ROWS + 1] = { key = "pgCustomOn", type = "toggle", label = "Custom paging", default = false,
  hint = "your own macro conditions instead of the rows above" }
ROWS[#ROWS + 1] = { key = "pgCustom", type = "text", label = "Paging macro", default = "", width = 420,
  validate = Model.ValidMacro,
  hint = "macro conditions to pages such as [mod:alt] 6; 1; used instead of the rows above" }
AB:Add("hidden", ROWS)

-- The keys of the rows, for the player's class.
local function rowKeys(class)
  local keys = { "pgTaken", "pgCtrl", "pgAlt", "pgShift", "pgPageKeys" }
  for _, f in ipairs(PM.Forms(class)) do keys[#keys + 1] = formKey(f) end
  keys[#keys + 1] = "pgDefault"
  return keys
end
local ADVANCED_KEYS = { "pgHAdvanced", "pgCustomOn", "pgCustom" }

-- The store: one bar's paging table ---------------------------------------------------------------------------------------
local function pagingKey(id) return Model.Key(id, "paging") end

local function makeStore(id)
  local function class() return AB.Paging.Class() end
  local function stored() return AB.ctx:Get(pagingKey(id)) end
  local store = {}
  function store.Get(key)
    return PM.Field(AB.Paging.Data(id), FIELDS[key], class())
  end
  function store.Set(key, value)
    local field = FIELDS[key]
    if not field then return false, "not a paging row" end
    local new = PM.Set(stored(), field, value, class())
    -- Custom paging turned on with nothing typed yet starts from what the rows make.
    if field == "customOn" and value == true and not PM.IsSet(new, "custom", class()) then
      local page = PM.Driver(PM.Effective(PM.Set(new, "customOn", false), id, class()), class())
      new = PM.Set(new, "custom", page, class())
    end
    return AB.ctx:Set(pagingKey(id), new)
  end
  function store.IsInherited(key)
    return not PM.IsSet(stored(), FIELDS[key], class())
  end
  function store.InheritLabel(opt)
    local field = FIELDS[opt.key] or ""
    if field == "default" then return "the bar's own page" end
    if field:match("^form:") then
      local d = PM.Default(id, class())
      local p = PM.Field(d, field, class())
      if p and p ~= PM.KEEP then return "the game's page" end
    end
    if field == "taken" and id == "bar1" then return "as the game's Bar 1" end
    if field == "pageKeys" and id == "bar1" then return "on for Bar 1" end
    return "default"
  end
  function store.IsDisabled(opt)
    local data = AB.Paging.Data(id)
    local custom = data and data.customOn
    if opt.key == "pgCustom" then
      if not custom then return true, "turn on Custom paging first" end
      return false
    end
    if opt.key == "pgCustomOn" or opt.key == "pgHAdvanced" then return false end
    if custom then return true, "Custom paging is used instead" end
    return false
  end
  return store
end

-- The section ------------------------------------------------------------------------------------------------------------
local Editor = { label = "Paging" }
AB.PagingEditor = Editor

local GAP = 6
local sets = {} -- every page set the sections made in this enable, released on disable

local function layout(f)
  if not rawget(f, "built") then return end -- still being built
  local y = 0
  local function place(region, h, x)
    region:ClearAllPoints()
    region:SetPoint("TOPLEFT", f, "TOPLEFT", x or 0, -y)
    region:SetPoint("RIGHT", f, "RIGHT")
    y = y + h
  end
  place(f.rows, math.max(1, f.rows:GetHeight()))
  y = y + 2
  place(f.note, 14)
  y = y + GAP
  place(f.macroLabel, 14)
  place(f.macro, math.max(20, f.macro:GetHeight()))
  if f.hides:IsShown() then
    y = y + 4
    f.hides:ClearAllPoints()
    f.hides:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -y)
    f.hides:SetPoint("RIGHT", f, "RIGHT")
    y = y + math.max(14, f.hides:GetStringHeight())
  end
  y = y + GAP + 4
  place(f.advanced, math.max(1, f.advanced:GetHeight()))
  f:SetHeight(math.max(1, y))
end

-- What the rows make: the paging macro and the hides before Show.
local function showMacro(f, id)
  local class = AB.Paging.Class()
  local data = AB.Paging.Data(id)
  if not data then return end
  local rows = PM.Set(AB.ctx:Get(pagingKey(id)), "customOn", false)
  local page, prefix = PM.Driver(PM.Effective(rows, id, class), class)
  f.macroText = page
  f.macro:SetValue(page)
  f.macro:SetCursorPosition(0)
  if data.customOn then
    f.macroLabel:SetText(("Paging macro of the rows (Custom paging is on)"):upper())
  else
    f.macroLabel:SetText(("Paging macro"):upper())
  end
  local _, used = PM.Driver(data, class)
  f.hides:SetShown(used ~= nil)
  if used then f.hides:SetText("Show starts with: " .. used) end
end

function Editor.Build(parent, id)
  local ctx = AB.ctx
  local W = ctx:UI()
  local f = CreateFrame("Frame", nil, parent)
  f:SetHeight(1)
  f.id = id
  local store = makeStore(id)
  local function relayout() layout(f) end
  f.rowSet = ctx:OptionPages(f, relayout)
  f.advSet = ctx:OptionPages(f, relayout)
  sets[#sets + 1] = f.rowSet
  sets[#sets + 1] = f.advSet
  f.rows = f.rowSet:Show(AB.Paging.Class() or "", rowKeys(AB.Paging.Class()), store)
  f.note = W.Text(f, "small", "textMuted")
  f.note:SetJustifyH("LEFT")
  f.note:SetText("the first row that holds wins, top to bottom")
  f.macroLabel = W.SectionLabel(f, "Paging macro")
  f.macroLabel:SetJustifyH("LEFT")
  -- Copyable, not editable: Custom paging below is where a macro is typed.
  f.macro = W.EditBox(f, { mono = true, onChange = function(_, e)
    e:SetText(f.macroText or "")
    e:HighlightText()
  end })
  f.macro:HookScript("OnEditFocusGained", function(e) e:HighlightText() end)
  W.Tip(f.macro, "Paging macro", "what the rows above make; select it and copy it with Ctrl+C")
  f.hides = W.Text(f, "small", "textMuted")
  f.hides:SetJustifyH("LEFT")
  f.hides:SetWordWrap(true)
  f.hides:Hide()
  f.advanced = f.advSet:Show("advanced", ADVANCED_KEYS, store)
  f.built = true
  showMacro(f, id)
  layout(f)
  return f
end

function Editor.Refresh(f, id)
  if not (f and f.rows and f.rows:IsShown()) then return end
  id = id or f.id
  f.rows:Refresh()
  f.advanced:Refresh()
  showMacro(f, id)
  layout(f)
end

AB:Area("pagingEditor", {
  Disable = function()
    for _, set in ipairs(sets) do set:Release() end
    sets = {}
  end,
})

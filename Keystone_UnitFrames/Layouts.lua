-- Keystone unit frames: layouts at run time (UNITFRAMES §9; the pure parts are in LayoutModel.lua). Which layout is
-- in use, the settings as the frames read them through it (P:Get, P:Stored), switching when its conditions change,
-- and what happens in combat: sizes, places and what is shown (the held settings, Model.HeldKeys) stay as they were
-- until combat ends, since they change secure frames and protected aura rows; everything else changes at once.
-- The editor's side (a layout's values, its rows' dependencies, the list's changes) is here too; the window is in
-- Editor.lua.
local _, U = ...
local Model, P = U.Model, U.Plugin
local FOLLOWS = U.Shared.FOLLOWS

local DEFAULT = Model.LAYOUT_DEFAULT
local HELD = Model.HeldKeys({ P.options, Model.SIZE_OPTS })
P.HELD = HELD

-- active: the layout in use; applied: the one whose held settings the frames have (they differ only between a
-- switch in combat and its end); forced: picked with "Use this layout now" (this session only); pinned: shown by
-- the editor or the mover while the player changes it. activeValues / appliedValues: their values (nil: Default).
P.layoutState = { active = DEFAULT, applied = DEFAULT }

local function data()
  local ctx = P.ctx
  return ctx and ctx:Get("layouts") or nil
end
function P:LayoutData() return data() end

-- A layout's own values; nil for Default (and for an id no longer there).
function P:LayoutValues(id)
  if not id or id == DEFAULT then return nil end
  local l = Model.LayoutFind(data(), id)
  return l and l.values or nil
end

function P:LayoutName(id)
  if not id or id == DEFAULT then return "Default" end
  local l = Model.LayoutFind(data(), id)
  return l and l.name or "Default"
end

-- After any setting change (P:ClearCaches): the layouts' values may be a new table.
function P:LayoutValuesChanged()
  local st = self.layoutState
  st.activeValues = self:LayoutValues(st.active)
  st.appliedValues = st.applied == st.active and st.activeValues or self:LayoutValues(st.applied)
end

local function stored(key) return P.ctx:GetStored(key) end
local function base(key) return P.ctx:Get(key) end

-- The values a key is read from now: the layout in use, or for a held key in combat the one the frames have.
local function overFor(key)
  local st = P.layoutState
  local over = st.activeValues
  if st.appliedValues ~= over and HELD[(Model.KeyScope(key))] then over = st.appliedValues end
  return over
end

-- A setting as the frames read it: the layout's own value, else Default's (P.ctx:Get), following what an unset
-- setting takes (Model.LayerGet).
function P:Get(key)
  local ctx = self.ctx
  if not ctx then return nil end
  local over = overFor(key)
  if not over then return ctx:Get(key) end
  return Model.LayerGet(key, over, stored, FOLLOWS, base)
end

-- What is stored for a setting as the frames read it (a frame's own choice, a kind's size; Model.Resolve's get).
function P:Stored(key)
  local ctx = self.ctx
  if not ctx then return nil end
  local over = overFor(key)
  if over then
    local v = over[key]
    if v ~= nil then return v end
  end
  return ctx:GetStored(key)
end

-- A setting as one layout sees it (the editor's rows), out of combat.
function P:LayoutView(id, key)
  local over = self:LayoutValues(id)
  if not over then return self.ctx:Get(key) end
  return Model.LayerGet(key, over, stored, FOLLOWS, base)
end

-- Which layout to use -------------------------------------------------------------------------------------------
-- A chip: the host's condition, with combat known from the event as it starts (the lockdown may not have begun).
local function test(cond)
  if cond == "combat" and P.enteringCombat then return true end
  if cond == "nocombat" and P.enteringCombat then return false end
  return P.ctx:Condition(cond)
end
P.LayoutTest = test

function P:WantedLayout()
  local st = self.layoutState
  return Model.ActiveLayout(data(), test, st.forced, st.pinned)
end

-- Why a layout is in use, for the editor: "editor", "picked" (Use this layout now), "auto" or "default".
function P:LayoutReason()
  local st = self.layoutState
  if st.pinned then return "editor" end
  if st.forced then return "picked" end
  return st.active == DEFAULT and "default" or "auto"
end

local LOG_MAX = 20
-- Looks again at which layout should be in use and switches to it. In combat only what can change does (the held
-- settings wait); when combat ends, the frames take all of it.
function P:CheckLayout()
  local ctx = self.ctx
  if not (ctx and ctx.active) then return end
  local st = self.layoutState
  local want = self:WantedLayout()
  local combat = InCombatLockdown() or self.enteringCombat
  if want == st.active and (combat or st.applied == want) then return end
  local was = st.active
  st.active = want
  if not combat then st.applied = want end
  self.layoutLogged = (self.layoutLogged or 0) + 1
  if self.layoutLogged <= LOG_MAX and was ~= want then
    ctx:Log("INFO", "layout " .. self:LayoutName(want) .. " in use (" .. self:LayoutReason() .. (combat and ", in combat" or "") .. ")")
  end
  if combat then
    self:ClearCaches()
    self:Restyle()
    self:ApplyVisibility()
    self:RefreshRange()
  else
    self:ApplyEverything()
  end
  if self.EditorChanged then self:EditorChanged() end
end

function P:RefreshRange()
  for _, b in pairs(self.buttons) do
    if b.preview then self:FillPreview(b) else self:UpdateRange(b) end
  end
end

-- Everything again, from the settings as the layout in use has them: turned on and off, placed, sized, styled.
-- Out of combat (the secure part waits otherwise).
local function applySecure()
  P:ApplyFrames()
  P:UpdateAll()
  for _, a in pairs(P.auras) do P:ReconfigureAuras(a) end
  for _, a in pairs(P.partyAuras) do
    P:ConfigurePartyDebuffs(a)
    P:PartyAuraUnit(a)
  end
end
function P:ApplyEverything()
  self:ClearCaches()
  self:Restyle()
  self.ctx:Secure(applySecure)
  self:ApplyVisibility()
  self:RefreshRange()
end

-- The layouts setting changed (an edit, Undo, import, reset): a pinned or picked layout may be gone, and the one in
-- use may have new values.
function P:LayoutsChanged()
  local st = self.layoutState
  local d = data()
  if st.forced and not Model.LayoutFind(d, st.forced) then st.forced = nil end
  if st.pinned and st.pinned ~= DEFAULT and not Model.LayoutFind(d, st.pinned) then st.pinned = DEFAULT end
  st.usesMount = Model.LayoutsUse(d, "mount")
  local want = self:WantedLayout()
  if want ~= st.active then
    self:CheckLayout()
  elseif InCombatLockdown() then
    -- The layout in use changed its own values (an Undo or an import in combat): painted now; what turns frames
    -- and aura rows on, off or elsewhere when combat ends (combat's end sees no switch to apply it).
    self:ClearCaches()
    self:Restyle()
    self:ApplyVisibility()
    self.ctx:Secure(applySecure)
  else
    st.applied = st.active
    self:ApplyEverything()
  end
  if self.EditorChanged then self:EditorChanged() end
end

-- The editor (and the mover, which places Default's frames) shows the layout being changed. nil: back to the
-- conditions.
function P:PinLayout(id)
  if self.layoutState.pinned == id then return end
  self.layoutState.pinned = id
  self:CheckLayout()
end

-- "Use this layout now" (nil: Auto). For this session only.
function P:UseLayout(id)
  self.layoutState.forced = id
  self:CheckLayout()
end

function P:RegisterLayoutEvents(ctx)
  local st = self.layoutState
  st.forced, st.pinned = nil, nil
  st.usesMount = Model.LayoutsUse(data(), "mount")
  st.active = self:WantedLayout()
  st.applied = st.active
  self:LayoutValuesChanged()
  local function check() P:CheckLayout() end
  ctx:RegisterEvent("PLAYER_REGEN_DISABLED", function()
    P.enteringCombat = true
    P:CheckLayout()
  end)
  ctx:RegisterEvent("PLAYER_REGEN_ENABLED", function()
    P.enteringCombat = false
    P:CheckLayout()
  end)
  for _, ev in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "PLAYER_UPDATE_RESTING",
                        "PLAYER_MOUNT_DISPLAY_CHANGED", "PLAYER_ROLES_ASSIGNED" }) do
    if (ev ~= "PLAYER_ROLES_ASSIGNED" and ev ~= "PLAYER_MOUNT_DISPLAY_CHANGED") or U.Shared.eventValid(ev) then
      ctx:RegisterEvent(ev, check, { coalesce = 0.2 })
    end
  end
  ctx:Listen("KS_ROLE_CHANGED", check)
  -- The mount event isn't sure on every client: while a layout has a Mount chip, a light check twice a second.
  ctx:Ticker(0.5, function() if st.usesMount then P:CheckLayout() end end)
end

-- The editor's side ---------------------------------------------------------------------------------------------
-- Setting changes on the layouts go through ctx:Set (one stored table), so the host's Undo, import and Reset carry
-- them, and every page listening for the plugin's changes refreshes.
local function setData(d)
  if d then return P.ctx:Set("layouts", d) end
  return false
end

function P:NewLayout(fromId)
  local d = data()
  local from = fromId and fromId ~= DEFAULT and Model.LayoutFind(d, fromId) or nil
  local out, id = Model.LayoutAdd(d, from and from.name or "Layout", from)
  if not out then return nil end
  setData(out)
  return id
end

function P:RenameLayout(id, name) return setData(Model.LayoutRename(data(), id, name)) end
function P:DeleteLayout(id) return setData(Model.LayoutDelete(data(), id)) end
function P:MoveLayout(id, delta) return setData(Model.LayoutMove(data(), id, delta)) end
function P:SetLayoutCond(id, cond, on) return setData(Model.LayoutSetCond(data(), id, cond, on)) end
function P:SetLayoutMatch(id, match) return setData(Model.LayoutSetMatch(data(), id, match)) end

-- One of a layout's values (already checked by the row). A value equal to Default's is not kept: the layout then
-- follows Default. P.layoutEditKey names the row while its change is announced, so the editor's Undo takes a run of
-- changes to one row (a slider dragged) as one step.
function P:SetLayoutValue(id, key, value)
  if value ~= nil then
    local over = self:LayoutValues(id) or {}
    local withOut = {}
    for k, v in pairs(over) do if k ~= key then withOut[k] = v end end
    if Model.LayerGet(key, withOut, stored, FOLLOWS, base) == value then value = nil end
  end
  local d = Model.LayoutSetValue(data(), id, key, value)
  if not d then return false, "no such layout" end
  self.layoutEditKey = id .. "." .. key
  local ok, why = setData(d)
  self.layoutEditKey = nil
  return ok, why
end

-- Drops a layout's values for these keys (its "Reset this part"); returns how many it had.
function P:ClearLayoutValues(id, keys)
  local d, n = data(), 0
  local over = self:LayoutValues(id) or {}
  for _, key in ipairs(keys) do
    if over[key] ~= nil then
      d = Model.LayoutSetValue(d, id, key, nil)
      n = n + 1
    end
  end
  if n > 0 then setData(d) end
  return n
end

-- Whether a layout is used only in combat: a combat chip "In combat" picked alone and every group required. Its
-- held settings then never reach the frames.
function P:LayoutCombatOnly(id)
  local l = Model.LayoutFind(data(), id)
  if not l then return false end
  local c = l.when.conds
  return c.combat and not c.nocombat and l.when.match ~= "any" or false
end

-- A held setting can't change in a layout used only in combat: it would never reach the frames. Every held option
-- (and every frame's copy of one) gets that dependency on top of its own, read through the page's getter: a layout's
-- store answers Model.LAYOUT_ID_KEY with its id (P:LayoutStore), the settings page and Default's store with nil. The
-- rest of a row's dependency is the host's, with the layout's values (Settings.Disabled through the store's Get).
local function heldInCombatOnly(ctx, get)
  local id = get and get(Model.LAYOUT_ID_KEY)
  if id and id ~= DEFAULT and P:LayoutCombatOnly(id) then
    return true, "can't change in combat, and this layout is used only in combat"
  end
  return false
end
local function withHeld(disabled)
  if not disabled then return heldInCombatOnly end
  return function(ctx, get, def)
    local off, why = heldInCombatOnly(ctx, get)
    if off then return off, why end
    return disabled(ctx, get, def)
  end
end
local function guardHeld(list)
  for _, o in ipairs(list) do
    if o.type == "group" then guardHeld(o.children)
    elseif o.key and HELD[(Model.KeyScope(o.key))] then o.disabled = withHeld(o.disabled) end
  end
end
guardHeld(P.options)

-- The note a held setting gets in a layout's rows.
function P:LayoutNote(id, opt)
  if id == DEFAULT or not HELD[(Model.KeyScope(opt.key or ""))] then return nil end
  return "applies after combat"
end

-- The store the editor's rows read and write for a layout (OptionsGen:List). Default's rows use the plugin's
-- settings. A layout's rows read through the layout (their dependencies too: the host reads them through Get) and
-- answer Model.LAYOUT_ID_KEY with the layout's id, for the held settings' dependency and the options' notes.
function P:LayoutStore(id)
  if id == DEFAULT then
    return {
      Get = function(key) return P.ctx:Get(key) end,
      Set = function(key, value) return P.ctx:Set(key, value) end,
      IsInherited = function(key) return P.ctx:GetStored(key) == nil end,
    }
  end
  return {
    Get = function(key)
      if key == Model.LAYOUT_ID_KEY then return id end
      return P:LayoutView(id, key)
    end,
    Set = function(key, value) return P:SetLayoutValue(id, key, value) end,
    IsInherited = function(key)
      local over = P:LayoutValues(id)
      return not (over and over[key] ~= nil)
    end,
    InheritLabel = function() return "same as Default" end,
    Note = function(opt) return P:LayoutNote(id, opt) end,
  }
end

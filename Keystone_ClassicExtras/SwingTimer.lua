-- Keystone Classic extras: the swing timer. A panel of its own in the mover (/ks move) with a thin bar for the
-- main hand, the off hand when you dual wield, and ranged (Auto Shot, wand Shoot and the other shots), each with
-- the time to the next swing. The state machine is pure (Swing.lua); this file feeds it and draws it.
--
-- What marks a swing on this client, as far as known before testing in game:
--   - PLAYER_SWING (duration, swing type) is the client's own melee swing event; the melee bars run on it. If the
--     client doesn't have it, or it never arrives while you attack, the melee bars stay off and say so once.
--   - UNIT_SPELLCAST_SUCCEEDED on the player carries your own spell id: Auto Shot, wand Shoot, the next-swing
--     abilities and Slam. If the id comes back secret, the ranged bar stays off and says so once.
--   - UnitAttackSpeed / UnitRangedDamage give the swing length (UNIT_ATTACK_SPEED rescales a running swing).
--     When they are secret, the length the swing event carried is used, if it can be read.
--   - UNIT_COMBAT on the player with "PARRY" is a parry of yours: parry haste, when the action can be read.
--   - The combat log is not used: on this client it doesn't reach addons (ForeverPlus measured it never firing).
-- What fired, readable or secret, and the swing length worked out are logged as INFO lines (a few dozen a session
-- at most, only when something changes), so /ks report after a test fight shows what this client gives.
local _, C = ...
local Swing = C.Swing
local P = C.Plugin
local K = LibStub("Keystone-1.0")

local isSecret = K.IsSecret
local PANEL = C.SWING_PANEL
local DEFAULT = { point = "BOTTOM", x = 0, y = 214, w = 220, h = 16 } -- just above the player's cast bar
local COLOR_KEY = { main = "mainColor", off = "offColor", ranged = "rangedColor" }
local SAMPLE = { main = { 0.62, 1.1 }, off = { 0.35, 1.4 }, ranged = { 0.8, 0.6 } }
local GAP = 2
local TRACE_MAX, TRACE_PER_KEY = 40, 6
local SILENT_AFTER = 30 -- seconds of auto attack without a single swing event before saying the melee bars are off
local ATTACK_SPELL = 6603
local HAND_NAME = { main = "main hand", off = "off hand", ranged = "ranged" }
-- Bronze's rings take 4 pixels on each side: a lane thinner than this draws Match theme instead.
local BRONZE_MIN = 10

local function plain(v)
  if isSecret(v) then return nil end
  return v
end

local function shown(v)
  if isSecret(v) then return "hidden" end
  if type(v) == "number" then return ("%.2f"):format(v) end
  return tostring(v)
end


local function spellName(id)
  local ok, name
  if C_Spell and C_Spell.GetSpellName then
    ok, name = pcall(C_Spell.GetSpellName, id)
  elseif GetSpellInfo then
    ok, name = pcall(GetSpellInfo, id)
  end
  if ok and not isSecret(name) and type(name) == "string" then return name end
  return nil
end

-- Swing type -> hand. The client's enum when it has one, else 0 main, 1 off, 2 ranged.
local function swingTypes()
  local map = { [0] = "main", [1] = "off", [2] = "ranged" }
  local e = Enum and Enum.PlayerSwingType
  local described = "no enum"
  if type(e) == "table" then
    local names = { MainHand = "main", Mainhand = "main", OffHand = "off", Offhand = "off", Ranged = "ranged" }
    local custom, parts = {}, {}
    for k, v in pairs(e) do
      parts[#parts + 1] = tostring(k) .. "=" .. tostring(v)
      if names[k] and type(v) == "number" then custom[v] = names[k] end
    end
    if next(custom) then map = custom end
    table.sort(parts)
    described = table.concat(parts, ",")
  end
  return map, described
end

-- Trace ------------------------------------------------------------------------------------------------------
-- A capped trace for /ks report: a line per source only when it changes, a few per source, a few dozen in all.
function P:SwingTraceOpen(key)
  local t = self.swingTrace
  return t.count < TRACE_MAX and (t.perKey[key] or 0) < TRACE_PER_KEY
end

function P:SwingTrace(key, line)
  local t = self.swingTrace
  if t.last[key] == line or not self:SwingTraceOpen(key) then return end
  t.last[key] = line
  t.perKey[key] = (t.perKey[key] or 0) + 1
  t.count = t.count + 1
  self.ctx:Log("INFO", "swing " .. line)
end

-- Telling the user ---------------------------------------------------------------------------------------------
-- Each reason is logged once a session as a WARN; the first one also shows a low-priority toast.
function P:SwingWanted(hand)
  local ctx = self.ctx
  if not self.swingOn then return false end
  if not Swing.AutoHands(ctx:Get("swing"), self.class)[hand] then return false end
  if hand == "main" then return ctx:Get("swingMain") end
  if hand == "off" then return ctx:Get("swingOff") and self.gear.dual end
  return ctx:Get("swingRanged") and self.gear.ranged
end

function P:SwingTell(key, text, sub)
  local told = self.swingTold
  if told[key] then return end
  told[key] = true
  self.ctx:Log("WARN", text)
  if not told.toast then
    told.toast = true
    self.ctx:Feedback("toast", { text = "Classic Extras: swing timer partly off", sub = sub, kind = "warning", priority = "low" })
  end
end

-- Marks the melee bars as unavailable on this client (no swing event) and tells once.
function P:SwingMeleeOff(why, text)
  self.swingOff.main, self.swingOff.off = why, why
  if self:SwingWanted("main") or self:SwingWanted("off") then
    self:SwingTell("melee:" .. why, text, "The game gives addons no melee swings")
  end
  self:SwingLanes()
end

-- Reading the game -----------------------------------------------------------------------------------------------
-- Attack speeds and what you have equipped. Returns the old speeds, to rescale swings under way. These events come
-- in bursts in combat, so the tables are reused: the returned one holds until the next read.
function P:SwingReadSpeeds()
  local s, old = self.speeds, self.speedsBefore
  old.main, old.off, old.ranged = s.main, s.off, s.ranged
  local main, off = UnitAttackSpeed("player")
  local ranged
  if UnitRangedDamage then ranged = UnitRangedDamage("player") end
  local hidden = s.hidden
  hidden.main, hidden.off, hidden.ranged = isSecret(main), isSecret(off), isSecret(ranged)
  s.main, s.off, s.ranged = Swing.Seconds(plain(main)), Swing.Seconds(plain(off)), Swing.Seconds(plain(ranged))
  -- The off-hand speed is there only while dual wielding; a hidden one can't say, so the lane stays.
  self.gear.dual = s.off ~= nil or s.hidden.off
  self.gear.ranged = s.ranged ~= nil or s.hidden.ranged
  if self:SwingTraceOpen("speed") then
    self:SwingTrace("speed", ("speeds: main=%s off=%s ranged=%s"):format(
      s.hidden.main and "hidden" or shown(s.main or "none"), s.hidden.off and "hidden" or shown(s.off or "none"),
      s.hidden.ranged and "hidden" or shown(s.ranged or "none")))
  end
  return old
end

function P:SwingSpeedChanged()
  local had = self.gear.ranged
  local old = self:SwingReadSpeeds()
  -- A wand or bow put on or taken off can turn the automatic swing timer on or off.
  if self.gear.ranged ~= had and self.ctx:Get("swing") == "auto" then self:SwingApply() end
  local now = GetTime()
  for _, hand in ipairs(Swing.HANDS) do
    local new = self.speeds[hand]
    if new and new ~= old[hand] then Swing.Rescale(self.swingState, hand, new, now) end
  end
  -- Haste procs fire these in bursts in combat: the bars are laid out again only when the lanes changed.
  self:SwingLanes(true)
  self:SwingWake()
end

function P:SwingNames()
  local names = {}
  for _, id in ipairs(Swing.NEXT_SWING_SPELLS) do
    local n = spellName(id)
    if n then names[n] = "next" end
  end
  for _, id in ipairs(Swing.RESET_SPELLS) do
    local n = spellName(id)
    if n then names[n] = "reset" end
  end
  self.swingNames = names
end

-- Sources ----------------------------------------------------------------------------------------------------------
-- The client's swing event: (duration, swing type).
function P:OnPlayerSwing(duration, kind)
  local now, st = GetTime(), self.swingState
  if not self.swingHeard then
    self.swingHeard = true
    if self.swingOff.main == "silent" then
      self.swingOff.main, self.swingOff.off = nil, nil
      self:SwingLanes()
    end
  end
  local hand = Swing.Hand(plain(kind), self.swingTypes, self.gear.dual, st.autoRepeat)
  local d = hand and Swing.Duration(self.speeds[hand], plain(duration))
  local key = "PLAYER_SWING:" .. tostring(hand)
  if self:SwingTraceOpen(key) then
    self:SwingTrace(key, ("PLAYER_SWING duration=%s type=%s -> %s, length %s (speed %s)"):format(shown(duration),
      shown(kind), hand or "unknown hand", d and shown(d) or "unknown", hand and shown(self.speeds[hand] or "none") or "-"))
  end
  if not hand then return end
  if not d then
    if self:SwingWanted(hand) then
      self:SwingTell("speed:" .. hand, "the game hides your attack speed and the swing's length; the " .. HAND_NAME[hand]
        .. " swing bar can't run", "The game hides your attack speed")
    end
    return
  end
  local waiting = st.pending
  Swing.Start(st, hand, now, d)
  if waiting and not st.pending then self:SwingTrace("next:covered", "next-swing ability: the swing event covered it") end
  self:SwingWake()
end

-- Your own casts: shots, next-swing abilities, Slam.
function P:OnSwingCast(spellId)
  local st, now = self.swingState, GetTime()
  if isSecret(spellId) then
    self:SwingTrace("cast:hidden", "UNIT_SPELLCAST_SUCCEEDED spell=hidden: ranged and next-swing casts can't be seen")
    if self:SwingWanted("ranged") then
      self:SwingTell("casts", "the game hides your own spell casts; the ranged swing bar stays off", "The game hides your own casts")
    end
    return
  end
  local what = Swing.Classify(spellId)
  if not what then what = Swing.Classify(spellId, spellName(spellId), self.swingNames) end
  if not what then return end
  if what == "ranged" then
    local d = Swing.Duration(self.speeds.ranged)
    local key = "cast:ranged:" .. spellId
    if self:SwingTraceOpen(key) then
      self:SwingTrace(key, ("UNIT_SPELLCAST_SUCCEEDED %d (shot) -> ranged, length %s"):format(spellId,
        d and shown(d) or (self.speeds.hidden.ranged and "hidden" or "unknown")))
    end
    if not d then
      -- The swing event also reports shots (swing type 2, with their length), so it runs the bar on its own.
      if self.swingHeard then return end
      if self:SwingWanted("ranged") then
        self:SwingTell("speed:ranged", "the game hides your ranged attack speed; the ranged swing bar can't run",
          "The game hides your ranged speed")
      end
      return
    end
    Swing.Start(st, "ranged", now, d)
  elseif not self.swingOpts.next then
    return
  elseif what == "next" then
    local how = Swing.Next(st, now, Swing.Duration(self.speeds.main))
    self:SwingTrace("cast:next:" .. how, ("UNIT_SPELLCAST_SUCCEEDED %d (next-swing ability) -> %s"):format(spellId,
      how == "covered" and "the swing event already covered it" or "waiting for the swing event"))
  elseif what == "reset" then
    local d = Swing.Duration(self.speeds.main)
    if not d then return end
    Swing.Reset(st, now, d)
    self:SwingTrace("cast:reset", ("UNIT_SPELLCAST_SUCCEEDED %d (Slam) -> main hand starts over, length %s"):format(spellId, shown(d)))
  end
  self:SwingWake()
end

function P:OnSwingCombat(action)
  if not self.swingOpts.parry then return end
  if isSecret(action) then
    self:SwingTrace("parry:hidden", "UNIT_COMBAT action=hidden: parry haste can't be seen")
    return
  end
  if action ~= "PARRY" then return end
  local how = Swing.Parry(self.swingState, GetTime())
  self:SwingTrace("parry:" .. tostring(how), "UNIT_COMBAT PARRY -> parry haste " .. (how == "cut" and "40% cut"
    or how == "floor" and "down to 20% left" or "none (no swing under way or too little left)"))
  if how then self:SwingWake() end
end

function P:OnAutoAttack(on)
  local st, now = self.swingState, GetTime()
  if on == st.melee then return end
  st.melee = on
  if on then
    self.attackSince = now
  elseif self.attackSince then
    self.attackTotal = math.floor((self.attackTotal or 0) + (now - self.attackSince))
    self.attackSince = nil
    -- Long enough attacking with no swing event: the client doesn't send it to addons.
    if not self.swingHeard and self.swingEvent and self.attackTotal >= SILENT_AFTER and not self.swingOff.main then
      self:SwingTrace("silent", ("no PLAYER_SWING in %d seconds of auto attack"):format(self.attackTotal))
      self:SwingMeleeOff("silent", ("auto attack ran %d seconds and no swing event arrived; the melee swing bars stay off")
        :format(self.attackTotal))
    end
  end
  self:SwingTrace("attack:" .. tostring(on), on and "PLAYER_ENTER_COMBAT: auto attack on" or "PLAYER_LEAVE_COMBAT: auto attack off")
  self:SwingWake()
end

function P:OnAutoRepeat(on)
  self.swingState.autoRepeat = on
  self:SwingTrace("repeat:" .. tostring(on), on and "START_AUTOREPEAT_SPELL: shots on" or "STOP_AUTOREPEAT_SPELL: shots off")
  self:SwingWake()
end

-- Panel and bars ------------------------------------------------------------------------------------------------
function P:SwingBuild(f)
  local W = self.ctx:UI()
  local root = CreateFrame("Frame", nil, f)
  root:SetAllPoints()
  root.bars = {}
  for _, hand in ipairs(Swing.HANDS) do
    local b = { hand = hand }
    b.holder = W.StatusBar(root)
    b.bar = b.holder.bar
    b.bar:SetMinMaxValues(0, 1)
    local over = CreateFrame("Frame", nil, b.holder)
    over:SetAllPoints()
    over:SetFrameLevel(b.holder:GetFrameLevel() + 6)
    b.time = over:CreateFontString(nil, "OVERLAY")
    b.time:SetJustifyH("RIGHT")
    b.holder:Hide()
    root.bars[hand] = b
  end
  root.onUpdate = function() P:SwingDraw() end
  self.swingFrame = root
  self:SwingLook()
end

-- The element looks the style popover offers after Match theme (ARCHITECTURE §9.1), drawn by the bar kit. Bronze
-- needs lanes tall enough for its rings: below that it isn't offered, and a stored Bronze draws Match theme.
local LOOKS = {
  { key = "bronze", label = "Bronze", hint = "bronze edge and dark track; needs bars at least 10 pixels tall",
    available = function() return P:SwingLaneHeight() >= BRONZE_MIN end },
  { key = "minimal", label = "Minimal", hint = "thin bars on a faint track, no frame" },
}
local QUICK = { "swingTime", "timeSize", "mainColor", "offColor", "rangedColor" }

-- The height each bar gets in the panel now (the lanes in use, at least one).
function P:SwingLaneHeight()
  local root = self.swingFrame
  if not root then return 0 end
  local n = math.max(1, #(self.swingLanes or {}))
  return math.max(2, ((root:GetHeight() or 0) - GAP * (n - 1)) / n)
end

-- Called by the host with the look in use (nil: Match theme) and the element's Advanced bar texture.
function P:SwingSetLook(look, advanced)
  self.swingLook, self.swingAdvanced = look, advanced or {}
  self:SwingLook()
end

function P:SwingLook()
  local root = self.swingFrame
  if not root then return end
  local ctx = self.ctx
  for hand, b in pairs(root.bars) do
    b.holder:SetColor(K.HexToRGB(ctx:Get(COLOR_KEY[hand])))
  end
  self:SwingLayout()
end

-- The bars split the panel's height between the lanes in use, top to bottom: main, off, ranged.
function P:SwingLayout()
  local root = self.swingFrame
  if not root then return end
  local lanes = self.swingLanes or {}
  local n, h = #lanes, root:GetHeight() or 0
  for _, b in pairs(root.bars) do
    b.lane = nil
    b.holder:Hide()
  end
  if n == 0 or h <= 0 then return end
  local Theme = self.ctx:Theme()
  local laneH = math.max(2, (h - GAP * (n - 1)) / n)
  local look = self.swingLook
  if look == "bronze" and laneH < BRONZE_MIN then look = nil end
  local texture = self.swingAdvanced and self.swingAdvanced.statusbar
  -- The time left's text block, over the bar: outlined.
  local text = self.ctx:TextValues("time", { role = "number", over = true })
  text.size = math.max(7, math.min(text.size, math.floor(laneH + 4)))
  for i, hand in ipairs(lanes) do
    local b = root.bars[hand]
    b.lane = i
    local y = -(i - 1) * (laneH + GAP)
    b.holder:ClearAllPoints()
    b.holder:SetPoint("TOPLEFT", root, "TOPLEFT", 0, y)
    b.holder:SetPoint("TOPRIGHT", root, "TOPRIGHT", 0, y)
    b.holder:SetHeight(laneH)
    if b.look ~= look or b.texture ~= texture or not b.styled then
      b.look, b.texture, b.styled = look, texture, true
      b.holder:SetLook(look, texture)
    end
    Theme:ApplyText(text, b.time)
    b.time:ClearAllPoints()
    b.time:SetPoint("RIGHT", b.holder, "RIGHT", -3, 0)
    b.time:SetShown(self.swingOpts.time)
    b.tenth = nil
  end
  if self.swingPreview then self:SwingFillPreview() else self:SwingWake() end
end

-- onlyIfChanged: skip the layout when the lanes are the ones already laid out.
function P:SwingLanes(onlyIfChanged)
  local ctx = self.ctx
  local auto = Swing.AutoHands(ctx:Get("swing"), self.class)
  local opts = { main = auto.main and ctx:Get("swingMain"), off = auto.off and ctx:Get("swingOff"),
    ranged = auto.ranged and ctx:Get("swingRanged") }
  -- The mover shows every lane your gear allows, even one the game can't feed, so the layout can be set up.
  local before = self.swingLanes
  self.swingLanes = self.swingOn and Swing.Lanes(opts, self.gear, not self.swingPreview and self.swingOff or nil) or {}
  if onlyIfChanged and Swing.SameLanes(before, self.swingLanes) then return end
  self:SwingLayout()
end

function P:SwingDraw()
  local root = self.swingFrame
  if not root or self.swingPreview then return end
  local st, now = self.swingState, GetTime()
  if Swing.Settle(st, now) then
    self:SwingTrace("next:counted", "next-swing ability: no swing event came for it, counted as the swing")
  end
  local ready, showTime = self.swingOpts.ready, self.swingOpts.time
  for _, hand in ipairs(self.swingLanes) do
    local b = root.bars[hand]
    local done, left = Swing.Show(st, hand, now, ready)
    if done then
      b.bar:SetValue(done)
      if showTime then
        local tenth = math.floor(left * 10 + 0.5)
        if tenth ~= b.tenth then
          b.tenth = tenth
          b.time:SetText(left > 0 and Swing.TimeText(left) or "")
        end
      end
      b.holder:Show()
    else
      b.holder:Hide()
    end
  end
  if root.running and not Swing.Busy(st, now) then
    root.running = nil
    root:SetScript("OnUpdate", nil)
  end
end

-- Draws now, and every frame while a swing is under way.
function P:SwingWake()
  local root = self.swingFrame
  if not root or self.swingPreview then return end
  self:SwingDraw()
  if not root.running and Swing.Busy(self.swingState, GetTime()) then
    root.running = true
    root:SetScript("OnUpdate", root.onUpdate)
  end
end

function P:SwingFillPreview()
  local root = self.swingFrame
  if not root then return end
  for _, hand in ipairs(self.swingLanes) do
    local b = root.bars[hand]
    b.bar:SetValue(SAMPLE[hand][1])
    b.time:SetText(Swing.TimeText(SAMPLE[hand][2]))
    b.tenth = nil
    b.holder:Show()
  end
end

-- In the mover the bars show sample swings, so the panel can be placed with nothing to hit.
function P:SwingPreview(on)
  self.swingPreview = on and true or false
  local root = self.swingFrame
  if root then
    root.running = nil
    root:SetScript("OnUpdate", nil)
  end
  self:SwingLanes()
end

-- On and off ---------------------------------------------------------------------------------------------------
function P:SwingOptsRead()
  local ctx = self.ctx
  self.swingOpts = { ready = ctx:Get("swingReady"), time = ctx:Get("swingTime"), parry = ctx:Get("parryHaste"),
    next = ctx:Get("nextSwing") }
end

-- The swing and cast listeners, made once so they can be taken off again (E5 of the 2026-11-27 review: they run
-- only while the timer does).
local function onSwing(_, duration, kind) P:OnPlayerSwing(duration, kind) end
local function onAttackOn() P:OnAutoAttack(true) end
local function onAttackOff() P:OnAutoAttack(false) end
local function onRepeatOn() P:OnAutoRepeat(true) end
local function onRepeatOff() P:OnAutoRepeat(false) end
local function onCast(_, _, _, spellId) P:OnSwingCast(spellId) end
local function onCombat(_, _, action) P:OnSwingCombat(action) end
local function onSpeed() P:SwingSpeedChanged() end
local HOT = {
  { "PLAYER_SWING", onSwing }, { "PLAYER_ENTER_COMBAT", onAttackOn }, { "PLAYER_LEAVE_COMBAT", onAttackOff },
  { "START_AUTOREPEAT_SPELL", onRepeatOn }, { "STOP_AUTOREPEAT_SPELL", onRepeatOff },
  { "UNIT_SPELLCAST_SUCCEEDED", onCast }, { "UNIT_COMBAT", onCombat }, { "UNIT_ATTACK_SPEED", onSpeed },
  { "UNIT_RANGEDDAMAGE", onSpeed },
}

-- Whether auto attack is on now (a reload mid-fight, or the timer turned on in one).
function P:SwingAttackNow()
  if not IsCurrentSpell then return end
  local ok, on = pcall(IsCurrentSpell, ATTACK_SPELL)
  if ok and not isSecret(on) then
    self.swingState.melee = on and true or false
    self.attackSince = on and GetTime() or nil
  end
end

-- Listens to your swings, casts and parries while the timer runs, and to nothing of them while it doesn't. The
-- gear events stay on (SwingEnable): a wand put on can turn the automatic timer on.
function P:SwingListen(on)
  if on == self.swingListening then return end
  self.swingListening = on
  local ctx, valid = self.ctx, self.swingValid
  if not on then
    for _, e in ipairs(HOT) do ctx:UnregisterEvent(e[1], e[2]) end
    return
  end
  -- The melee bars need the swing event; registering also answers when the client couldn't say.
  self.swingEvent = false
  if valid.swing ~= false then self.swingEvent = ctx:RegisterEvent("PLAYER_SWING", onSwing) and true or false end
  if valid.attack ~= false then
    ctx:RegisterEvent("PLAYER_ENTER_COMBAT", onAttackOn)
    ctx:RegisterEvent("PLAYER_LEAVE_COMBAT", onAttackOff)
  end
  if valid.autoRepeat ~= false then
    ctx:RegisterEvent("START_AUTOREPEAT_SPELL", onRepeatOn)
    ctx:RegisterEvent("STOP_AUTOREPEAT_SPELL", onRepeatOff)
  end
  ctx:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player", onCast)
  ctx:RegisterUnitEvent("UNIT_COMBAT", "player", onCombat)
  ctx:RegisterUnitEvent("UNIT_ATTACK_SPEED", "player", onSpeed)
  if valid.ranged ~= false then ctx:RegisterUnitEvent("UNIT_RANGEDDAMAGE", "player", onSpeed) end
  self:SwingAttackNow()
end

function P:SwingApply()
  local ctx = self.ctx
  local on = Swing.Enabled(ctx:Get("swing"), self.class, self.gear.ranged)
  self.swingOn = on
  if on then
    self.swingMade = true
    -- Every style field each time (a panel made again takes them all from this spec).
    ctx:Panel(PANEL, {
      title = "Swing timer", chrome = false, resizable = true,
      minSize = { 60, 3 }, maxSize = { 600, 60 }, default = DEFAULT, visibility = ctx:Get("visibility"),
      fade = { idleAlpha = ctx:Get("idleAlpha"), delay = 4 },
      build = function(f) if not P.swingFrame then P:SwingBuild(f) end end,
      onResize = function() P:SwingLayout() end,
      looks = LOOKS, quick = QUICK, advanced = { "statusbar" },
      applyLook = function(_, look, advanced) P:SwingSetLook(look, advanced) end,
    })
    ctx:ApplyPanelVisibility(PANEL)
  end
  if self.swingMade then ctx:SetPanelHidden(PANEL, not on) end
  self:SwingListen(on)
  if on and self.swingEvent == false then
    self:SwingMeleeOff("event", "this client gives addons no melee swing event (PLAYER_SWING); the melee swing bars stay off")
  end
  self:SwingLanes()
  self:SwingTrace("apply", ("timer %s (%s, %s), bars: %s"):format(on and "on" or "off", ctx:Get("swing"),
    tostring(self.class), #self.swingLanes > 0 and table.concat(self.swingLanes, ",") or "none"))
end

function P:SwingEnable(ctx)
  self.swingState = Swing.New()
  self.speeds, self.speedsBefore = { hidden = {} }, {}
  self.gear = { dual = false, ranged = false }
  self.swingOff = {}
  self.swingPreview = false
  -- Once a session: what was told and traced stays told across a disable and enable.
  self.swingTold = self.swingTold or {}
  self.swingTrace = self.swingTrace or { count = 0, perKey = {}, last = {} }
  self.swingTypes, self.swingEnum = swingTypes()
  self.swingListening, self.swingEvent = false, nil
  local _, class = UnitClass("player")
  self.class = plain(class)
  self:SwingOptsRead()
  self:SwingNames()

  -- The probe: which sources this client has. The combat log is only looked up, never registered.
  local probe = {}
  local function note(ev, extra)
    local v = K.EventValid(ev)
    probe[#probe + 1] = ev .. "=" .. (v == nil and "unknown" or v and "yes" or "no") .. (extra or "")
    return v
  end
  local swingValid = note("PLAYER_SWING")
  note("COMBAT_LOG_EVENT_UNFILTERED", " (not used)")
  local repeatValid = note("START_AUTOREPEAT_SPELL")
  local attackValid = note("PLAYER_ENTER_COMBAT")
  local rangedValid = note("UNIT_RANGEDDAMAGE")
  local equipValid = note("PLAYER_EQUIPMENT_CHANGED")
  self:SwingTrace("probe", "probe: " .. table.concat(probe, " ") .. " types=" .. self.swingEnum)

  self.swingValid = { swing = swingValid, attack = attackValid, autoRepeat = repeatValid, ranged = rangedValid }
  -- Your gear, always: it decides whether the automatic timer runs at all.
  ctx:RegisterUnitEvent("UNIT_INVENTORY_CHANGED", "player", onSpeed)
  if equipValid ~= false then ctx:RegisterEvent("PLAYER_EQUIPMENT_CHANGED", onSpeed, { coalesce = 0.2 }) end
  ctx:RegisterEvent("SPELLS_CHANGED", function() P:SwingNames() end, { coalesce = 0.5 })
  ctx:RegisterEvent("PLAYER_ENTERING_WORLD", function()
    local st = P.swingState
    P.swingState = Swing.New()
    P.swingState.melee, P.swingState.autoRepeat = st.melee, st.autoRepeat
    P:SwingSpeedChanged()
  end)
  ctx:Listen("KS_MOVER_MODE", function(_, on) P:SwingPreview(on) end)

  self:SwingReadSpeeds()
  self:SwingApply()
end

function P:SwingDisable()
  local root = self.swingFrame
  if root then
    root.running = nil
    root:SetScript("OnUpdate", nil)
    for _, b in pairs(root.bars) do b.holder:Hide() end
  end
  self.swingOn = false
  -- Teardown takes every registration off.
  self.swingListening = false
end

-- Setting changes: the host runs the route an option's refresh names (ClassicExtras.lua): the bars' colors, look
-- and font, which bars run, the options read on every swing, the panel's visibility rules.
P.routes = {
  look = function(self) self:SwingLook() end,
  lanes = function(self) self:SwingApply() end,
  options = function(self)
    self:SwingOptsRead()
    self:SwingLayout()
  end,
  visibility = function(self, ctx) if self.swingMade then ctx:ApplyPanelVisibility(PANEL) end end,
}

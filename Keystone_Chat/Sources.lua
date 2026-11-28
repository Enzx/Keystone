-- Keystone Chat: where the lines come from (docs/CHAT.md §2, §3).
--
-- The game's chat windows keep running, hidden (not rewired: their tabs, channels and message groups stay as the
-- player set them, and turning the plugin off shows them again untouched). Every line the game adds to one of them
-- reaches Keystone through a post-hook on that window's AddMessage, with what the game passes along: the chat type
-- (from the event, or from the color entry's id for the game's own lines), the player's color for it and, for chat,
-- the event's arguments. So the game's formatting, its message filters (other addons' too), the ignore list and
-- every addon's print reach the chat as they would the game's windows. One message shown in several windows is kept
-- once (Model.Accept).
--
-- The chat messaging lockdown (a dungeon, a raid, an encounter): the game gives the text, the sender and the GUID as
-- secret values. Such a line keeps the game's own formatted text, shown as it is; nothing in it is read, compared,
-- saved or copied. C_ChatInfo.InChatMessagingLockdown() says whether the lockdown is on.
--
-- The input box stays the game's: text an addon writes into it taints what is sent from it, so Keystone only places
-- the game's own box by the chat while the game's windows are hidden.
local _, C = ...
local K = LibStub("Keystone-1.0")
local P, M = C.Plugin, C.Model
local isSecret = K.IsSecret

-- A player's name without the realm ("Thorgrim-Stonemaul" -> "Thorgrim").
function C.Short(name)
  if type(name) ~= "string" or isSecret(name) then return nil end
  if Ambiguate then
    local short = K.SafeCall(Ambiguate, name, "short")
    if type(short) == "string" and not isSecret(short) and short ~= "" then return short end
  end
  return name:match("^(.-)%-[^%-]+$") or name
end

-- The game's message formats (their English forms are the model's fallback).
local function formats()
  return {
    xp = COMBATLOG_XPGAIN_FIRSTPERSON, xpUnnamed = COMBATLOG_XPGAIN_FIRSTPERSON_UNNAMED,
    lootMultiple = LOOT_ITEM_SELF_MULTIPLE, loot = LOOT_ITEM_SELF, money = YOU_LOOT_MONEY, moneySplit = LOOT_MONEY_SPLIT,
    rep = FACTION_STANDING_INCREASED, skill = SKILL_RANK_UP, online = ERR_FRIEND_ONLINE_SS, offline = ERR_FRIEND_OFFLINE_S,
    gold = GOLD_AMOUNT, silver = SILVER_AMOUNT, copper = COPPER_AMOUNT,
  }
end

-- Chat types by the id of their color entry (ChatTypeInfo[type].id), for lines added without an event.
local idType, idCount = nil, 0
local function typeOfId(id)
  if type(id) ~= "number" or isSecret(id) then return nil end
  if idType and idType[id] then return idType[id] end
  local info = ChatTypeInfo
  if type(info) ~= "table" then return nil end
  local n = 0
  for _ in pairs(info) do n = n + 1 end
  if idType and n == idCount then return nil end
  idType, idCount = {}, n
  for chatType, v in pairs(info) do
    if type(v) == "table" and type(v.id) == "number" and not idType[v.id] then idType[v.id] = chatType end
  end
  return idType[id]
end

-- A class file name from a GUID (cached; nil where the game won't say).
local classOf = {}
local function classOfGuid(guid)
  if type(guid) ~= "string" or isSecret(guid) or guid == "" then return nil end
  local cached = classOf[guid]
  if cached ~= nil then return cached or nil end
  local _, class = K.SafeCall(GetPlayerInfoByGUID, guid)
  class = K.Str(class)
  classOf[guid] = class or false
  return class
end

local function num(v, fallback)
  if type(v) == "number" and not isSecret(v) then return v end
  return fallback
end

-- Lifecycle -------------------------------------------------------------------------------------------------------
function P:SourcesEnable(ctx)
  self.patterns = M.Patterns(formats())
  self.dedupe = M.NewDedupe()
  self.windows = {}
  self.seen = { plain = 0, secret = 0, types = {} }
  self:HookWindows()
  -- A whisper window the game opens (whisper mode "popout") is read and hidden before its first line lands.
  if type(FCF_OpenTemporaryWindow) == "function" then
    ctx:Hook("FCF_OpenTemporaryWindow", function() P:HookWindows() P:ApplyGameChat() end)
  end
  ctx:RegisterEvent("UPDATE_CHAT_WINDOWS", function() P:HookWindows() P:ApplyGameChat() end)
  for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "ENCOUNTER_START", "ENCOUNTER_END",
    "CHALLENGE_MODE_START", "CHALLENGE_MODE_COMPLETED", "ADDON_RESTRICTION_STATE_CHANGED" }) do
    if K.EventValid(event) ~= false then ctx:RegisterEvent(event, function() P:CheckRestricted() end, { probe = true }) end
  end
  ctx:Ticker(2, function() P:CheckRestricted() end)
  self:CheckRestricted()
  self:ApplyGameChat()
end

function P:SourcesDisable()
  self:ShowGameChat()
end

-- The game's windows ----------------------------------------------------------------------------------------------
-- Every chat window but the combat log's, hooked once each (ctx hooks never stack and are off while disabled).
function P:HookWindows()
  for _, name in ipairs(CHAT_FRAMES or {}) do
    local frame = _G[name]
    if frame and frame ~= ChatFrame2 and not self.windows[frame] and type(frame.AddMessage) == "function" then
      self.windows[frame] = name
      self.ctx:Hook(frame, "AddMessage", function(f, ...) P:OnAddMessage(f, ...) end)
    end
  end
end

function P:OnAddMessage(frame, text, r, g, b, id, _, _, event, eventArgs)
  if type(event) ~= "string" or isSecret(event) then event = nil end
  if type(eventArgs) ~= "table" or isSecret(eventArgs) then eventArgs = nil end
  local chatType
  if event and event:sub(1, 9) == "CHAT_MSG_" then chatType = event:sub(10) end
  chatType = chatType or typeOfId(id) or "PRINT"
  local lineID = eventArgs and num(eventArgs[11])
  local key = event or ("id:" .. tostring(num(id, "none")))
  if not M.Accept(self.dedupe, GetTime(), key, self.windows[frame] or tostring(frame), lineID) then return end
  self:Take(chatType, text, r, g, b, eventArgs)
end

-- One line from the game into the model.
function P:Take(chatType, text, r, g, b, a)
  local o = self.opts
  local line = { t = time(), type = chatType, cat = M.Category(chatType), r = num(r, 1), g = num(g, 1), b = num(b, 1) }
  local hiddenText = isSecret(text) or (a ~= nil and (isSecret(a[1]) or isSecret(a[2])))
  if hiddenText then
    line.secret, line.raw = true, text
    if a then line.chan, line.chanNum = K.Str(a[9]), num(a[8]) end
    self:Seen(chatType, true, a)
  elseif type(text) ~= "string" then
    return
  elseif a and (line.cat ~= "game" or chatType:match("^MONSTER") or chatType:match("^RAID_BOSS")) then
    if M.NOTICE[chatType] and not o.notices then return end
    self:Seen(chatType, false)
    self:FillChat(line, text, a)
  else
    self:Seen(chatType, false)
    line.raw = text
    if not (chatType == "SYSTEM" and not o.presence) then line.game = M.ParseGame(chatType, text, self.patterns) end
    if line.game and self:HandedToCombatLog(line.game.kind) then return end
    line.plain = M.Strip(text)
  end
  local shown, merged = M.Add(self.state, line)
  if self.sample then self:SampleStop() end
  self:LineAdded(shown, merged)
  if not merged then self:Alert(shown) end
end

-- A plain chat line's parts, from the event's arguments.
function P:FillChat(line, text, a)
  local chatType = line.type
  local name = K.Str(a[2])
  line.full = name
  line.name = C.Short(name)
  line.guid = K.Str(a[12])
  line.class = classOfGuid(line.guid)
  line.lineID = num(a[11])
  line.chan, line.chanNum = K.Str(a[9]), num(a[8])
  line.flag = K.Str(a[6])
  line.npc = chatType:match("^MONSTER") ~= nil or chatType:match("^RAID_BOSS") ~= nil
  if line.npc or M.NOTICE[chatType] then
    line.raw = text -- the game's own sentence ("Interrogator Vishas says: ...", "Joined Channel: [2. Trade]")
    line.plain = M.Strip(text)
    return
  end
  line.chatGroup = K.SafeCall(ChatFrameUtil and ChatFrameUtil.GetChatCategory, chatType) or chatType
  line.chatTarget = K.SafeCall(FCFManager_GetChatTarget, line.chatGroup, name or "", line.chanNum)
  if M.WHISPER[chatType] == "out" then
    line.to, line.full = line.name, name
    line.name, line.mine = self.me.short, true
  else
    line.mine = self.me.short ~= nil and line.name == self.me.short
  end
  local msg = K.Str(a[1]) or ""
  msg = self:Modify(msg)
  if C_ChatInfo and C_ChatInfo.ReplaceIconAndGroupExpressions then
    local expanded = K.SafeCall(C_ChatInfo.ReplaceIconAndGroupExpressions, msg, a[17] and true or false, false)
    if type(expanded) == "string" and not isSecret(expanded) then msg = expanded end
  end
  line.msg = msg
  line.plain = M.Strip(msg)
  if not line.mine and line.cat ~= "game" then line.mention = M.Mentions(line.plain, self.words) end
  if chatType == "CHANNEL" then line.tag, line.tagName = M.TradeTag(line.plain) end
end

-- Whether a line of the game's goes to the Combat Log instead ("Loot, money and XP shown in").
local HANDED = { loot = true, money = true, xp = true, rep = true, skill = true }
function P:HandedToCombatLog(kind)
  if not HANDED[kind] or not K:IsActive("combat.log") then return false end
  local rule = self.opts.gameIn
  if rule == "log" then return true end
  if rule == "split" then return InCombatLockdown() and true or false end
  return false
end

-- What came, for the probe.
function P:Seen(chatType, secret, a)
  local s = self.seen
  if secret then s.secret = s.secret + 1 else s.plain = s.plain + 1 end
  local t = s.types[chatType] or { plain = 0, secret = 0 }
  if secret then t.secret = t.secret + 1 else t.plain = t.plain + 1 end
  s.types[chatType] = t
  if secret then
    self.restricted = true
    -- Does the game still give a class for a hidden sender? (CHAT.md §11.)
    local guid = a and a[12]
    if guid ~= nil and isSecret(guid) and s.classOfHidden == nil then
      local _, class = K.SafeCall(GetPlayerInfoByGUID, guid)
      s.classOfHidden = (type(class) == "string" and not isSecret(class)) and "given" or "hidden"
    end
  end
end

-- The lockdown ----------------------------------------------------------------------------------------------------
function P:CheckRestricted()
  local now
  local CI = C_ChatInfo
  if CI and CI.InChatMessagingLockdown then
    local ok, v = pcall(CI.InChatMessagingLockdown)
    if ok then now = isSecret(v) or v == true end
  end
  if now == nil then now = false end
  if now ~= self.restricted then
    self.restricted = now
    self:Restyle()
  end
end

-- Hiding the game's chat ------------------------------------------------------------------------------------------
local ALSO = { "GeneralDockManager", "ChatFrameMenuButton", "ChatFrameChannelButton", "ChatFrameToggleVoiceDeafenButton",
  "ChatFrameToggleVoiceMuteButton", "QuickJoinToastButton" }

function P:ApplyGameChat()
  if not self.ctx then return end
  if self.opts.hideGame then
    self.ctx:Secure(function() P:HideGameChat() end)
  else
    self.ctx:Secure(function() P:ShowGameChat() end)
  end
end

function P:HideGameChat()
  if not self.ctx or not self.ctx:IsActive() then return end
  self.hider = self.hider or CreateFrame("Frame")
  self.hider:Hide()
  self.moved = self.moved or {}
  local moved, hider = self.moved, self.hider
  local function stash(f)
    if f and moved[f] == nil and type(f.GetParent) == "function" then
      local parent = f:GetParent()
      if pcall(f.SetParent, f, hider) then moved[f] = parent or false end
    end
  end
  for _, name in ipairs(CHAT_FRAMES or {}) do
    stash(_G[name])
    stash(_G[name .. "Tab"])
  end
  for _, name in ipairs(ALSO) do stash(_G[name]) end
  self:PlaceInput()
end

function P:ShowGameChat()
  for f, parent in pairs(self.moved or {}) do
    if parent then pcall(f.SetParent, f, parent) end
  end
  self.moved = {}
  self:RestoreInput()
end

-- The game's input boxes (one per window), placed and styled by the chat (CHAT.md §7). They hang from the screen, not
-- from the chat, so a chat hidden by its Show rule never hides where you type. Only how a box looks and where it
-- sits is touched: never its text, its chat type or its scripts, so what is sent from it stays the game's. Every
-- change is undone on the way out (P:RestoreInput).
local ART = { "Left", "Mid", "Right", "FocusLeft", "FocusMid", "FocusRight" }
local TEXTS = { "header", "headerSuffix", "languageHeader", "prompt", "NewcomerHint" }

local function boxes()
  local list = {}
  for _, name in ipairs(CHAT_FRAMES or {}) do
    local frame = _G[name]
    local box = frame and frame.editBox
    if box and frame ~= ChatFrame2 then list[#list + 1] = box end
  end
  return list
end

-- What a box was before Keystone touched it.
local function remember(self, box)
  if self.inputs[box] then return self.inputs[box] end
  local saved = { parent = box:GetParent(), points = {}, height = box:GetHeight(), art = {}, fonts = {} }
  for i = 1, box:GetNumPoints() do saved.points[i] = { box:GetPoint(i) } end
  local name = box:GetName()
  for _, part in ipairs(ART) do
    local tex = name and _G[name .. part]
    if tex then saved.art[tex] = tex:GetAlpha() end
  end
  saved.font = { box:GetFont() }
  for _, key in ipairs(TEXTS) do
    local fsx = box[key]
    if type(fsx) == "table" and fsx.GetFont then saved.fonts[fsx] = { fsx:GetFont() } end
  end
  self.inputs[box] = saved
  self.ctx:HookScript(box, "OnShow", function() P:InputShown() end)
  self.ctx:HookScript(box, "OnHide", function() P:InputShown() end)
  if type(box.UpdateHeader) == "function" then
    self.ctx:Hook(box, "UpdateHeader", function(b) P:InputEdge(b) end)
  end
  return saved
end

function P:PlaceInput()
  local anchor = self.frame
  if not anchor then return end
  self.inputs = self.inputs or {}
  local o = self.opts
  local place, h = o.inputPlace, self.ctx:Get("inputHeight") or 26
  local inset = self.inset or 4
  -- Tabs outside the box on the same side sit between the chat and the input box.
  local tabs = self.opts.tabsPlace
  local up = 2 + ((place == "above" and tabs == "above") and (C.HEADER_H + 2) or 0)
  local down = 2 + (((place == "below" or place == nil) and tabs == "below") and (C.HEADER_H + 2) or 0)
  for _, box in ipairs(boxes()) do
    remember(self, box)
    pcall(function()
      box:SetParent(UIParent)
      box:ClearAllPoints()
      if place == "above" then
        box:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", 0, up)
        box:SetPoint("BOTTOMRIGHT", anchor, "TOPRIGHT", 0, up)
      elseif place == "inside" then
        box:SetPoint("BOTTOMLEFT", anchor, "BOTTOMLEFT", inset, inset)
        box:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT", -inset, inset)
      else
        box:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -down)
        box:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -down)
      end
      box:SetHeight(h)
    end)
    self:StyleInput(box)
  end
  self:InputShown()
end

-- The box's look: the game's art, a flat box matching the chat (its edge in the chat type's color while you type),
-- or nothing but the text; and its text block (font, size, style).
function P:StyleInput(box)
  local saved = self.inputs and self.inputs[box]
  if not saved then return end
  local look = self.opts.inputLook
  local Theme = self.ctx:Theme()
  for tex, alpha in pairs(saved.art) do tex:SetAlpha(look == "game" and alpha or 0) end
  if not box.ksBg then
    box.ksBg = box:CreateTexture(nil, "BACKGROUND", nil, -7)
    box.ksBg:SetAllPoints()
    box.ksEdges = {}
    for i, spec in ipairs({ { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
      { "TOPLEFT", "BOTTOMLEFT", false }, { "TOPRIGHT", "BOTTOMRIGHT", false } }) do
      local e = box:CreateTexture(nil, "BACKGROUND", nil, -6)
      e:SetPoint(spec[1])
      e:SetPoint(spec[2])
      if spec[3] then e:SetHeight(1) else e:SetWidth(1) end
      box.ksEdges[i] = e
    end
  end
  local flat, minimal = look == "flat", look == "minimal"
  box.ksBg:SetShown(flat or minimal)
  if flat then
    local r, g, b = Theme:C("surface1")
    box.ksBg:SetColorTexture(r or 0.07, g or 0.075, b or 0.09, 0.88)
  elseif minimal then
    box.ksBg:SetColorTexture(0, 0, 0, 0.35)
  end
  for i, e in ipairs(box.ksEdges) do e:SetShown(flat or (minimal and i == 2)) end
  self:InputEdge(box)
  -- The text: the block's font on the box and its header (the game's own font objects are never changed).
  local t = self.ctx:TextValues("input", { role = "body" })
  local probe = box.header
  if type(probe) == "table" and probe.SetFont then
    Theme:ApplyText(t, probe)
    local file, size, flags = probe:GetFont()
    if file then
      pcall(box.SetFont, box, file, size, flags or "")
      for fsx in pairs(saved.fonts) do pcall(fsx.SetFont, fsx, file, size, flags or "") end
    end
  end
  box:SetTextInsets(look == "game" and 15 or 8, 13, 0, 0)
end

-- The flat box's edge: the color of the chat type you are typing in, else the theme's line.
function P:InputEdge(box)
  if not (box and box.ksEdges and self.inputs and self.inputs[box]) then return end
  local r, g, b, a = 0.35, 0.38, 0.45, 0.8
  local chatType = type(box.GetChatType) == "function" and K.SafeCall(box.GetChatType, box)
  local focus = box:HasFocus()
  if isSecret(focus) then focus = false end -- it can come back secret in a fight
  if type(chatType) == "string" and not isSecret(chatType) and focus == true then
    local info = ChatTypeInfo and ChatTypeInfo[chatType]
    if chatType == "CHANNEL" then
      local target = K.SafeCall(box.GetChannelTarget, box)
      info = (target ~= nil and not isSecret(target) and ChatTypeInfo["CHANNEL" .. tostring(target)]) or info
    end
    if info and type(info.r) == "number" then r, g, b, a = info.r, info.g, info.b, 0.9 end
  end
  if self.opts.inputLook == "game" then return end
  for _, e in ipairs(box.ksEdges) do e:SetColorTexture(r, g, b, a) end
end

-- Whether a box is up: a box inside the chat takes the room at its foot while it is.
function P:InputShown()
  local shown = false
  for box in pairs(self.inputs or {}) do
    if box:IsShown() then shown = true end
    if box.ksEdges then self:InputEdge(box) end
  end
  if shown ~= self.inputUp then
    self.inputUp = shown
    self:Redraw()
  end
end

-- The room the box takes at the chat's foot (Input box place: Inside the chat), while it is up.
function P:InputRoom()
  if not (self.opts.hideGame and self.opts.inputPlace == "inside" and self.inputUp) then return 0 end
  return (self.ctx:Get("inputHeight") or 26) + 2
end

function P:RestoreInput()
  for box, saved in pairs(self.inputs or {}) do
    pcall(function()
      for tex, alpha in pairs(saved.art) do tex:SetAlpha(alpha) end
      if box.ksBg then box.ksBg:Hide() end
      for _, e in ipairs(box.ksEdges or {}) do e:Hide() end
      if saved.font[1] then box:SetFont(saved.font[1], saved.font[2], saved.font[3] or "") end
      for fsx, f in pairs(saved.fonts) do if f[1] then fsx:SetFont(f[1], f[2], f[3] or "") end end
      box:SetTextInsets(15, 13, 0, 0)
      box:SetHeight(saved.height)
      box:SetParent(saved.parent)
      box:ClearAllPoints()
      for _, pt in ipairs(saved.points) do box:SetPoint(unpack(pt)) end
    end)
  end
  self.inputs = {}
  self.inputUp = nil
end

-- The game's own chat settings window (which channels and kinds of line reach the windows, so the chat).
function P:OpenGameSettings()
  if InCombatLockdown() then self:Print("not in combat") return end
  local frame = DEFAULT_CHAT_FRAME
  if ChatConfigFrame and ShowUIPanel then
    if FCF_SetCurrentChatFrame and frame then K.SafeCall(FCF_SetCurrentChatFrame, frame) end
    K.SafeCall(ShowUIPanel, ChatConfigFrame)
  else
    self:Print("this client has no chat settings window")
  end
end

-- The probe -------------------------------------------------------------------------------------------------------
function P:PrintProbe()
  local s = self.seen or { plain = 0, secret = 0, types = {} }
  local forced = K.SafeCall(GetCVar, "addonChatRestrictionsForced")
  local zone = K.Str(K.SafeCall(GetRealZoneText)) or "?"
  self:CheckRestricted()
  self:Print(("%s: chat %s (InChatMessagingLockdown%s)"):format(zone, self.restricted and "restricted" or "open",
    (type(forced) == "string" and forced ~= "0" and forced ~= "") and ", forced by addonChatRestrictionsForced" or ""))
  self:Print(("this session: %d plain lines, %d hidden by the game"):format(s.plain, s.secret))
  local hiddenTypes = {}
  for chatType, n in pairs(s.types) do if n.secret > 0 then hiddenTypes[#hiddenTypes + 1] = chatType .. " " .. n.secret end end
  table.sort(hiddenTypes)
  if #hiddenTypes > 0 then self:Print("hidden: " .. table.concat(hiddenTypes, ", ")) end
  if s.classOfHidden then
    self:Print("a hidden sender's class: " .. (s.classOfHidden == "given" and "the game still gives it" or "hidden too"))
  end
  local windows = 0
  for _ in pairs(self.windows or {}) do windows = windows + 1 end
  local moved = 0
  for _ in pairs(self.moved or {}) do moved = moved + 1 end
  self:Print(("the game's chat: %d windows read, %d frames hidden"):format(windows, moved))
  if self.ctx and self.ctx.char then
    self.ctx.char.probe = { at = time(), zone = zone, restricted = self.restricted, plain = s.plain, secret = s.secret,
      classOfHidden = s.classOfHidden, hiddenTypes = hiddenTypes }
  end
end

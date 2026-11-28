-- Keystone Chat: the pure parts (docs/CHAT.md). No WoW API here, so the offline specs can run every rule.
--
-- A line is a table the sources fill from what the game's chat windows were given (Sources.lua):
--   id         serial, in arrival order
--   t          wall-clock seconds
--   type       the game's chat type: "GUILD", "CHANNEL", "WHISPER", "LOOT", "SYSTEM" ...; "PRINT" for an addon's
--              print (a line with no chat type)
--   cat        "talk", "channels" or "game" (M.Category)
--   r, g, b    the line's color: the player's own color for its chat type, as the game gave it
--   secret     the game hid its text and sender here (chat messaging lockdown): raw is shown as it is and nothing
--              else is read, compared, saved or copied
--   raw        the game's own formatted text: shown for secret lines and for game lines that aren't rewritten
-- plain chat lines also have: name, guid, class, msg (the message, links kept), chan (a channel's base name),
-- chanNum, lineID, chatGroup, chatTarget, mine (you said it), to (the other side of a whisper you sent), mention,
-- tag ("sell", "buy", "grp") and tagName; game lines may have game = { kind = "loot" | "money" | "xp" | "rep" |
-- "skill" | "online" | "offline", ... }.
-- Lines merged later: count (repeats), first (the first one's time), folded (a newer copy stands for it).
local _, C = ...
local M = {}
C.Model = M

-- Categories ------------------------------------------------------------------------------------------------------
local TALK = { "SAY", "YELL", "EMOTE", "TEXT_EMOTE", "PARTY", "PARTY_LEADER", "RAID", "RAID_LEADER", "RAID_WARNING",
  "INSTANCE_CHAT", "INSTANCE_CHAT_LEADER", "GUILD", "OFFICER", "WHISPER", "WHISPER_INFORM", "BN_WHISPER",
  "BN_WHISPER_INFORM", "AFK", "DND", "GUILD_DISCORD" }
local CHANNELS = { "CHANNEL", "COMMUNITIES_CHANNEL", "CHANNEL_JOIN", "CHANNEL_LEAVE", "CHANNEL_NOTICE",
  "CHANNEL_NOTICE_USER", "CHANNEL_LIST" }
M.CAT = {}
for _, t in ipairs(TALK) do M.CAT[t] = "talk" end
for _, t in ipairs(CHANNELS) do M.CAT[t] = "channels" end

-- "CHANNEL5" (a channel's own chat type) is a channel too.
function M.Category(chatType)
  if type(chatType) ~= "string" then return "game" end
  if M.CAT[chatType] then return M.CAT[chatType] end
  if chatType:match("^CHANNEL%d+$") then return "channels" end
  return "game"
end

M.WHISPER = { WHISPER = "in", BN_WHISPER = "in", WHISPER_INFORM = "out", BN_WHISPER_INFORM = "out" }
M.NOTICE = { CHANNEL_JOIN = true, CHANNEL_LEAVE = true, CHANNEL_NOTICE = true, CHANNEL_NOTICE_USER = true,
  CHANNEL_LIST = true }
M.EMOTE = { EMOTE = true, TEXT_EMOTE = true }

-- The label on a line's chip, in the two styles of the Chips setting. A channel's chip is its number in Short
-- (1 General, 2 Trade ...) and its name in Words.
M.CHIP_SHORT = {
  SAY = "S", YELL = "Y", PARTY = "P", PARTY_LEADER = "PL", RAID = "R", RAID_LEADER = "RL", RAID_WARNING = "RW",
  INSTANCE_CHAT = "I", INSTANCE_CHAT_LEADER = "IL", GUILD = "G", OFFICER = "O", WHISPER = "W", WHISPER_INFORM = "To",
  BN_WHISPER = "BN", BN_WHISPER_INFORM = "To", GUILD_DISCORD = "G", AFK = "AFK", DND = "DND",
}
M.CHIP_WORDS = {
  SAY = "Say", YELL = "Yell", PARTY = "Party", PARTY_LEADER = "Party", RAID = "Raid", RAID_LEADER = "Raid",
  RAID_WARNING = "Warning", INSTANCE_CHAT = "Instance", INSTANCE_CHAT_LEADER = "Instance", GUILD = "Guild",
  OFFICER = "Officer", WHISPER = "Whisper", WHISPER_INFORM = "To", BN_WHISPER = "BN", BN_WHISPER_INFORM = "To",
  GUILD_DISCORD = "Guild", AFK = "AFK", DND = "DND",
}
-- The names the player's own labels use for a chat type ("Say=S"), the most specific first.
M.LABEL_KEYS = {
  SAY = { "say" }, YELL = { "yell" }, PARTY = { "party" }, PARTY_LEADER = { "party leader", "party" },
  RAID = { "raid" }, RAID_LEADER = { "raid leader", "raid" }, RAID_WARNING = { "raid warning", "warning" },
  INSTANCE_CHAT = { "instance" }, INSTANCE_CHAT_LEADER = { "instance leader", "instance" }, GUILD = { "guild" },
  GUILD_DISCORD = { "guild" }, OFFICER = { "officer" }, WHISPER = { "whisper" }, WHISPER_INFORM = { "to", "whisper" },
  BN_WHISPER = { "battle.net", "whisper" }, BN_WHISPER_INFORM = { "to", "battle.net", "whisper" },
  AFK = { "afk" }, DND = { "dnd" },
}
M.LABEL_MAX = 8
-- What a chip stands for, in the name card.
M.CHIP_NAME = {
  SAY = "Say", YELL = "Yell", PARTY = "Party", PARTY_LEADER = "Party (leader)", RAID = "Raid", RAID_LEADER = "Raid (leader)",
  RAID_WARNING = "Raid warning", INSTANCE_CHAT = "Instance", INSTANCE_CHAT_LEADER = "Instance (leader)", GUILD = "Guild",
  OFFICER = "Officer", WHISPER = "Whisper", WHISPER_INFORM = "Whisper", BN_WHISPER = "Battle.net whisper",
  BN_WHISPER_INFORM = "Battle.net whisper", EMOTE = "Emote", TEXT_EMOTE = "Emote",
}
M.CHANNEL_SHORT = { Trade = "Trade", General = "General", LookingForGroup = "LFG", LocalDefense = "Defense",
  WorldDefense = "World", GuildRecruitment = "Recruit", Services = "Services", Newcomers = "New" }

-- A channel's name in lists (the Channels filters, a tab's editor): the game's base name in words.
M.CHANNEL_LABEL = { LookingForGroup = "Looking For Group", LocalDefense = "Local Defense", WorldDefense = "World Defense",
  GuildRecruitment = "Guild Recruitment", Newcomers = "Newcomers" }
function M.ChannelLabel(name)
  if type(name) ~= "string" or name == "" then return nil end
  local head = name:match("^(.-)%s+%-%s+") or name
  return M.CHANNEL_LABEL[head] or head
end

-- The channels you're in, from the game's channel list (number, name, and in newer clients disabled: read by
-- type, so either shape works), in number order: { num, name, short, label }.
function M.JoinedChannels(...)
  local out, seen = {}, {}
  local n = select("#", ...)
  local i = 1
  while i <= n do
    local id, name = select(i, ...)
    if type(id) == "number" and type(name) == "string" and name ~= "" then
      local short = M.ChannelShort(name)
      if short and not seen[short] then
        seen[short] = true
        out[#out + 1] = { num = id, name = name, short = short, label = M.ChannelLabel(name) }
      end
      i = i + 2
    else
      i = i + 1
    end
  end
  table.sort(out, function(x, y) return x.num < y.num end)
  return out
end

function M.ChannelShort(base)
  if type(base) ~= "string" or base == "" then return nil end
  local short = M.CHANNEL_SHORT[base]
  if short then return short end
  -- "Trade - City" and the like: the part before the zone.
  local head = base:match("^(.-)%s+%-%s+") or base
  if M.CHANNEL_SHORT[head] then return M.CHANNEL_SHORT[head] end
  if #head > 10 then head = head:sub(1, 9) .. "." end
  return head
end

-- The player's own labels: "Say=S, Trade=T, General=1" -> { say = "S", trade = "T", general = "1" }. A label left
-- empty ("Yell=") takes that chip away. Returns nil and why for text that isn't a list of name=label.
function M.ParseLabels(text)
  local out = {}
  if type(text) ~= "string" then return out end
  for item in text:gmatch("[^,;]+") do
    if item:match("%S") then
      local key, label = item:match("^%s*([^=]-)%s*=%s*(.-)%s*$")
      if not key or key == "" then return nil, ("%q isn't name=label (Say=S)"):format(item:match("^%s*(.-)%s*$")) end
      if #label > M.LABEL_MAX then return nil, ("%s: a label is at most %d letters"):format(key, M.LABEL_MAX) end
      out[key:lower()] = label
    end
  end
  return out
end

local function isChannel(line)
  return line.type == "CHANNEL" or (line.cat == "channels" and line.chan ~= nil and not M.NOTICE[line.type])
end

-- A line's chip: style "short" (the default), "words" or "off"; custom: the player's own labels (M.ParseLabels).
function M.Chip(line, style, custom)
  if style == "off" then return nil end
  local channel = isChannel(line)
  if custom then
    local label
    if channel then
      local short = M.ChannelShort(line.chan)
      label = (line.chan and custom[line.chan:lower()]) or (short and custom[short:lower()])
        or (line.chanNum and custom[tostring(line.chanNum)])
    else
      for _, key in ipairs(M.LABEL_KEYS[line.type] or {}) do
        if custom[key] then label = custom[key] break end
      end
    end
    if label then return label ~= "" and label or nil end
  end
  if channel then
    if style == "words" then return M.ChannelShort(line.chan) or (line.chanNum and tostring(line.chanNum)) or "#" end
    return (line.chanNum and tostring(line.chanNum)) or M.ChannelShort(line.chan) or "#"
  end
  return (style == "words" and M.CHIP_WORDS or M.CHIP_SHORT)[line.type]
end

-- Text ------------------------------------------------------------------------------------------------------------
-- Soft text: the chat color taken toward a grey, so plain white chat (Say, a priest's white name) reads apart from
-- the names and the full-color stripe and chip. white: how bright white chat comes out (0.5 to 1, default
-- SOFT_WHITE); every chat keeps SOFT_KEEP of its own color, so each keeps its hue.
M.SOFT_WHITE, M.SOFT_KEEP = 0.7, 0.45
function M.SoftRGB(r, g, b, white)
  local k = M.SOFT_KEEP
  white = math.min(1, math.max(0.5, tonumber(white) or M.SOFT_WHITE))
  local grey = white - k
  return r * k + grey, g * k + grey, b * k + grey
end

-- The readable text of a message: links become their text, colors and textures go.
function M.Strip(text)
  if type(text) ~= "string" then return "" end
  text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:]*:", ""):gsub("|r", "")
  text = text:gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", ""):gsub("|A.-|a", ""):gsub("|K.-|k", "")
  return text
end

-- Whether plain text names one of words (lower case), as a whole word, case ignored (Slack's rule).
function M.Mentions(plain, words)
  if type(plain) ~= "string" or type(words) ~= "table" or #words == 0 then return false end
  local low = plain:lower()
  for _, w in ipairs(words) do
    if w ~= "" then
      local escaped = w:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")
      -- Word edges only where the keyword starts or ends with a letter or digit.
      local pat = (w:find("^%w") and "%f[%w]" or "") .. escaped .. (w:find("%w$") and "%f[%W]" or "")
      if low:find(pat) then return true end
    end
  end
  return false
end

-- "Thorgrim, summon,  portal" -> { "thorgrim", "summon", "portal" }
function M.Words(list)
  local out = {}
  if type(list) ~= "string" then return out end
  for w in list:gmatch("[^,;]+") do
    w = w:match("^%s*(.-)%s*$"):lower()
    if w ~= "" then out[#out + 1] = w end
  end
  return out
end

-- Trade tags: what a line in a public channel is about, from the words players use (CHAT.md §6.4).
M.DUNGEONS = {
  { "RFC", "Ragefire Chasm" }, { "WC", "Wailing Caverns" }, { "DM", "The Deadmines" }, { "VC", "The Deadmines" },
  { "SFK", "Shadowfang Keep" }, { "BFD", "Blackfathom Deeps" }, { "STOCKS", "The Stockade" }, { "STOCKADE", "The Stockade" },
  { "GNOMER", "Gnomeregan" }, { "GNOMEREGAN", "Gnomeregan" }, { "RFK", "Razorfen Kraul" }, { "SM", "Scarlet Monastery" },
  { "GY", "Scarlet Monastery" }, { "LIB", "Scarlet Monastery" }, { "ARM", "Scarlet Monastery" }, { "CATH", "Scarlet Monastery" },
  { "RFD", "Razorfen Downs" }, { "ULDA", "Uldaman" }, { "ULDAMAN", "Uldaman" }, { "MARA", "Maraudon" },
  { "ZF", "Zul'Farrak" }, { "ST", "Sunken Temple" }, { "BRD", "Blackrock Depths" }, { "LBRS", "Lower Blackrock Spire" },
  { "UBRS", "Upper Blackrock Spire" }, { "STRAT", "Stratholme" }, { "STRATH", "Stratholme" }, { "SCHOLO", "Scholomance" },
  { "SCHOLO", "Scholomance" }, { "DME", "Dire Maul" }, { "DMW", "Dire Maul" }, { "DMN", "Dire Maul" },
  { "MC", "Molten Core" }, { "ONY", "Onyxia's Lair" }, { "ZG", "Zul'Gurub" }, { "BWL", "Blackwing Lair" },
  { "AQ20", "Ruins of Ahn'Qiraj" }, { "AQ40", "Temple of Ahn'Qiraj" }, { "NAXX", "Naxxramas" },
}
local DUNGEON_BY_WORD = {}
for _, d in ipairs(M.DUNGEONS) do DUNGEON_BY_WORD[d[1]] = DUNGEON_BY_WORD[d[1]] or d[2] end

local SELL = { WTS = true, SELLING = true, SELL = true }
local BUY = { WTB = true, BUYING = true, BUY = true }
local GROUP = { LFM = true, LFG = true, LF = true, LF1M = true, LF2M = true, LF3M = true, LF4M = true, LFT = true,
  LFR = true }

-- "sell" | "buy" | "grp", and the dungeon's name for a group, or nil.
function M.TradeTag(plain)
  if type(plain) ~= "string" or plain == "" then return nil end
  local words = {}
  for w in plain:upper():gmatch("[%w']+") do words[#words + 1] = w end
  local kind
  for _, w in ipairs(words) do
    if SELL[w] then kind = "sell" break end
    if BUY[w] then kind = "buy" break end
    if GROUP[w] then kind = "grp" break end
  end
  if not kind then return nil end
  if kind ~= "grp" then return kind end
  for _, w in ipairs(words) do
    if DUNGEON_BY_WORD[w] then return kind, DUNGEON_BY_WORD[w] end
  end
  return kind
end
M.TAG_LABEL = { sell = "Selling", buy = "Buying", grp = "Group" }

-- Web addresses in plain parts of a message (never inside a link) become links of the plugin's own kind: each is
-- kept in urls and its link is "kschaturl:<n>". Returns the new text.
local URL_PATTERNS = { "https?://[%w%-%._~:/%?#%[%]@!%$&'%(%)%*%+,;=%%]+", "www%.[%w%-]+%.[%w%-%._~:/%?#@!%$&'%*%+,;=%%]+",
  "[%w%-]+%.[%w%-]+%.?[%w%-]*%.?%a%a%a?/[%w%-%._~:/%?#@!%$&'%*%+,;=%%]*" }
local function linkPlain(part, urls, color)
  for _, pat in ipairs(URL_PATTERNS) do
    local found = false
    part = part:gsub(pat, function(url)
      found = true
      urls[#urls + 1] = url
      return ("|cff%s|Hkschaturl:%d|h[%s]|h|r"):format(color, #urls, url)
    end)
    if found then return part end
  end
  return part
end
function M.LinkURLs(text, urls, color)
  if type(text) ~= "string" or not text:find("[%./]") then return text end
  color = color or "7FC8FF"
  local out, pos = {}, 1
  while true do
    local s, e = text:find("|H.-|h.-|h", pos)
    if not s then break end
    out[#out + 1] = linkPlain(text:sub(pos, s - 1), urls, color)
    out[#out + 1] = text:sub(s, e)
    pos = e + 1
  end
  out[#out + 1] = linkPlain(text:sub(pos), urls, color)
  return table.concat(out)
end

-- The game's messages -------------------------------------------------------------------------------------------
-- A printf format of the game's ("%s dies, you gain %d experience.") as a Lua pattern with a capture per field.
function M.Pattern(fmt, anchorEnd)
  if type(fmt) ~= "string" or fmt == "" then return nil end
  fmt = fmt:gsub("%%%d%$", "%%")
  local out = fmt:gsub("([%^%$%(%)%.%[%]%*%+%-%?])", "%%%1")
  out = out:gsub("%%s", "(.-)"):gsub("%%d", "(%%d+)")
  if anchorEnd then return "^" .. out .. "$" end
  out = out:gsub("%(%.%-%)$", "(.+)")
  return "^" .. out
end

-- English forms, for a client without the global strings (and the offline specs).
M.FORMATS = {
  xp = "%s dies, you gain %d experience.", xpUnnamed = "You gain %d experience.",
  lootMultiple = "You receive loot: %sx%d.", loot = "You receive loot: %s.",
  money = "You loot %s", moneySplit = "Your share of the loot is %s.",
  rep = "Your %s reputation has increased by %d.", skill = "Your skill in %s has increased to %d.",
  online = "|Hplayer:%s|h[%s]|h has come online.", offline = "%s has gone offline.",
  gold = "%d Gold", silver = "%d Silver", copper = "%d Copper",
}
local ANCHORED = { loot = true, lootMultiple = true, moneySplit = true, online = true, offline = true }
function M.Patterns(formats)
  formats = formats or {}
  local p = {}
  for key, english in pairs(M.FORMATS) do
    local fmt = formats[key]
    if type(fmt) ~= "string" or fmt == "" then fmt = english end
    p[key] = M.Pattern(fmt, ANCHORED[key])
  end
  return p
end

function M.ParseMoney(text, patterns)
  if type(text) ~= "string" then return nil end
  local copper, found = 0, false
  for key, scale in pairs({ gold = 10000, silver = 100, copper = 1 }) do
    local pat = patterns[key] and patterns[key]:gsub("^%^", "")
    local n = pat and text:match(pat)
    if n then copper, found = copper + tonumber(n) * scale, true end
  end
  return found and copper or nil
end

-- A game line's own meaning, for the short form (CHAT.md §6.5): line.game, or nil to show the game's text.
function M.ParseGame(chatType, text, patterns)
  if type(text) ~= "string" then return nil end
  if chatType == "COMBAT_XP_GAIN" then
    local name, xp = text:match(patterns.xp)
    if name and xp then return { kind = "xp", text = name, amount = tonumber(xp) } end
    xp = text:match(patterns.xpUnnamed)
    if xp then return { kind = "xp", amount = tonumber(xp) } end
  elseif chatType == "LOOT" then
    local link, n = text:match(patterns.lootMultiple)
    if link and n then return { kind = "loot", link = link, n = tonumber(n) } end
    link = text:match(patterns.loot)
    if link then return { kind = "loot", link = link, n = 1 } end
  elseif chatType == "MONEY" then
    local part = text:match(patterns.moneySplit) or text:match(patterns.money)
    local copper = part and M.ParseMoney(part, patterns)
    if copper then return { kind = "money", copper = copper } end
  elseif chatType == "COMBAT_FACTION_CHANGE" then
    local faction, n = text:match(patterns.rep)
    if faction and n then return { kind = "rep", text = faction, amount = tonumber(n) } end
  elseif chatType == "SKILL" then
    local skill, n = text:match(patterns.skill)
    if skill and n then return { kind = "skill", text = skill, amount = tonumber(n) } end
  elseif chatType == "SYSTEM" then
    local name = text:match(patterns.online)
    if name then return { kind = "online", names = { name } } end
    name = text:match(patterns.offline)
    if name and not name:find("[%s|]") then return { kind = "offline", names = { name } } end
  end
  return nil
end

-- The history -----------------------------------------------------------------------------------------------------
M.REPEAT_WINDOW = 600  -- the same text from the same person within ten minutes is one line
M.LOOT_WINDOW = 10
M.MONEY_WINDOW = 20
M.PRESENCE_WINDOW = 30
M.GROUP_WINDOW = 120   -- lines from one person within two minutes share one name
M.GAP = 300            -- a clock divider after five quiet minutes
M.CLOCK_EVERY = 600    -- and at least every ten minutes in a busy chat

function M.New(max)
  return { lines = {}, max = max or 1000, serial = 0, repeats = {} }
end

local function repeatKey(line)
  if line.secret or line.cat == "game" or not line.name or type(line.msg) ~= "string" or M.NOTICE[line.type] then return nil end
  return line.name .. "\1" .. line.type .. "\1" .. (line.chan or "") .. "\1" .. line.msg
end

-- Merges a game line into the last one when they are the same kind within its window. True when merged.
local function mergeGame(state, line)
  local last = state.lines[#state.lines]
  local g, lg = line.game, last and last.game
  if not (g and lg) or last.secret or line.secret or g.kind ~= lg.kind then return false end
  local dt = line.t - (last.last or last.t)
  if g.kind == "loot" and lg.link == g.link and dt <= M.LOOT_WINDOW then
    lg.n = (lg.n or 1) + (g.n or 1)
  elseif g.kind == "money" and dt <= M.MONEY_WINDOW then
    lg.copper = (lg.copper or 0) + (g.copper or 0)
    lg.loots = (lg.loots or 1) + 1
  elseif (g.kind == "online" or g.kind == "offline") and dt <= M.PRESENCE_WINDOW then
    for _, n in ipairs(g.names) do lg.names[#lg.names + 1] = n end
  else
    return false
  end
  last.last = line.t
  last.version = (last.version or 1) + 1
  return true, last
end

-- Adds a line. Returns the line shown for it (the new one, or the one it merged into) and whether it merged.
function M.Add(state, line)
  state.serial = state.serial + 1
  line.id = state.serial
  line.version = 1
  if line.game then
    local merged, into = mergeGame(state, line)
    if merged then return into, true end
  end
  local key = repeatKey(line)
  if key then
    local prev = state.repeats[key]
    if prev and not prev.folded and line.t - prev.t <= M.REPEAT_WINDOW then
      prev.folded = true
      line.count = (prev.count or 1) + 1
      line.first = prev.first or prev.t
    end
    state.repeats[key] = line
  end
  state.lines[#state.lines + 1] = line
  M.Trim(state)
  return line, false
end

function M.Trim(state)
  local lines = state.lines
  local over = #lines - state.max
  if over <= 0 then return end
  for _ = 1, over do
    local gone = table.remove(lines, 1)
    local key = repeatKey(gone)
    if key and state.repeats[key] == gone then state.repeats[key] = nil end
  end
end

-- Views -----------------------------------------------------------------------------------------------------------
M.VIEWS = { "all", "talk", "guild", "whispers", "channels", "game", "mentions" }
M.VIEW_LABEL = { all = "All", talk = "Talk", guild = "Guild", whispers = "Whispers", channels = "Channels", game = "Game",
  mentions = "Mentions" }
M.VIEW_HINT = {
  all = "everything; public channels fold into one line while you're in a group",
  talk = "whispers, party, raid, instance, guild, officer, say, yell, emote",
  guild = "guild and officer chat, guild achievements and guild loot; shown while you're in a guild",
  whispers = "conversations, one per person",
  channels = "Trade, General, LFG, Defense and custom channels",
  game = "loot, money, XP, reputation, skills, system, NPC speech, addons",
  mentions = "lines with your name or a keyword",
}
M.GUILD = { GUILD = true, OFFICER = true, GUILD_DISCORD = true, GUILD_ACHIEVEMENT = true, GUILD_ITEM_LOOTED = true }

-- Own tabs ----------------------------------------------------------------------------------------------------------
-- A tab of the player's own shows the kinds of line ticked in its editor and the channels ticked there (by their
-- short name, so "Trade - City" and "Trade - Stormwind" are one Trade). Saved as { next, list = { { id, name,
-- kinds = { say = true ... }, channels = { Trade = true ... } } } }; a tab's view id is "tab:<id>".
M.TAB_KINDS = {
  { key = "say", label = "Say", types = { "SAY" } },
  { key = "yell", label = "Yell", types = { "YELL" } },
  { key = "emote", label = "Emotes", types = { "EMOTE", "TEXT_EMOTE" } },
  { key = "party", label = "Party", types = { "PARTY", "PARTY_LEADER" } },
  { key = "raid", label = "Raid", types = { "RAID", "RAID_LEADER", "RAID_WARNING" } },
  { key = "instance", label = "Instance", types = { "INSTANCE_CHAT", "INSTANCE_CHAT_LEADER" } },
  { key = "guild", label = "Guild", types = { "GUILD", "GUILD_DISCORD", "GUILD_ACHIEVEMENT", "GUILD_ITEM_LOOTED" } },
  { key = "officer", label = "Officer", types = { "OFFICER" } },
  { key = "whisper", label = "Whispers", types = { "WHISPER", "WHISPER_INFORM", "BN_WHISPER", "BN_WHISPER_INFORM" } },
  { key = "loot", label = "Loot and money", types = { "LOOT", "MONEY", "CURRENCY" } },
  { key = "progress", label = "XP, reputation, skills", types = { "COMBAT_XP_GAIN", "COMBAT_FACTION_CHANGE", "SKILL",
    "ACHIEVEMENT", "COMBAT_HONOR_GAIN", "TRADESKILLS" } },
  { key = "npc", label = "NPC speech" },
  { key = "system", label = "System and addons" },
  { key = "mentions", label = "Mentions", hint = "a line with your name or a keyword, whatever it is" },
}
M.TAB_NAME_MAX = 16
local KIND_OF = {}
for _, k in ipairs(M.TAB_KINDS) do for _, t in ipairs(k.types or {}) do KIND_OF[t] = k.key end end

-- The kind of line it is for a tab's ticks (nil for a channel's line: those go by channel).
function M.TabKind(line)
  local k = KIND_OF[line.type]
  if k then return k end
  if line.cat == "channels" then return nil end
  if line.npc or (type(line.type) == "string" and (line.type:match("^MONSTER") or line.type:match("^RAID_BOSS"))) then
    return "npc"
  end
  if line.cat == "game" then return "system" end
  return nil
end

function M.InTab(line, tab)
  if tab.kinds.mentions and line.mention then return true end
  if line.cat == "channels" then
    if M.NOTICE[line.type] then return false end
    local short = M.ChannelShort(line.chan)
    return short ~= nil and tab.channels[short] == true
  end
  local k = M.TabKind(line)
  return k ~= nil and tab.kinds[k] == true
end

-- The tabs in use, by view id (M.SetTabs, from the saved store).
M.tabs = {}
function M.SetTabs(store)
  M.tabs = {}
  for _, tab in ipairs(store and store.list or {}) do M.tabs["tab:" .. tab.id] = tab end
end

-- A saved store made whole (anything that isn't a tab is dropped).
function M.TabStore(store)
  if type(store) ~= "table" then store = {} end
  if type(store.list) ~= "table" then store.list = {} end
  local list = {}
  local top = 0
  for _, tab in ipairs(store.list) do
    if type(tab) == "table" and type(tab.id) == "number" and type(tab.name) == "string" and tab.name ~= "" then
      if type(tab.kinds) ~= "table" then tab.kinds = {} end
      if type(tab.channels) ~= "table" then tab.channels = {} end
      list[#list + 1] = tab
      if tab.id > top then top = tab.id end
    end
  end
  store.list = list
  store.next = math.max(tonumber(store.next) or 1, top + 1)
  return store
end

-- A tab's name, trimmed; nil and why when it can't be one.
function M.TabName(text)
  local name = type(text) == "string" and text:match("^%s*(.-)%s*$") or ""
  if name == "" then return nil, "give the tab a name" end
  if #name > M.TAB_NAME_MAX then return nil, ("a name is at most %d letters"):format(M.TAB_NAME_MAX) end
  return name
end

-- Adds a tab (or, with id, puts new ticks on that one); returns it.
function M.SaveTab(store, id, name, kinds, channels)
  local tab
  for _, t in ipairs(store.list) do if t.id == id then tab = t end end
  if not tab then
    tab = { id = store.next }
    store.next = store.next + 1
    store.list[#store.list + 1] = tab
  end
  tab.name, tab.kinds, tab.channels = name, kinds or {}, channels or {}
  return tab
end

-- Takes a tab out; returns it and where it was, for an undo (M.PutTab).
function M.RemoveTab(store, id)
  for i, t in ipairs(store.list) do
    if t.id == id then
      table.remove(store.list, i)
      return t, i
    end
  end
end

function M.PutTab(store, tab, at)
  table.insert(store.list, math.min(at or #store.list + 1, #store.list + 1), tab)
end

-- What a tab shows, in words ("Say, Party, Trade").
function M.TabSummary(tab)
  local parts = {}
  for _, k in ipairs(M.TAB_KINDS) do if tab.kinds[k.key] then parts[#parts + 1] = k.label end end
  local chans = {}
  for name in pairs(tab.channels) do chans[#chans + 1] = name end
  table.sort(chans)
  for _, name in ipairs(chans) do parts[#parts + 1] = name end
  return #parts > 0 and table.concat(parts, ", ") or "nothing yet"
end

function M.ViewLabel(view)
  local tab = M.tabs[view]
  if tab then return tab.name end
  return M.VIEW_LABEL[view] or tostring(view)
end

function M.ViewHint(view)
  local tab = M.tabs[view]
  if tab then return "your tab: " .. M.TabSummary(tab) end
  return M.VIEW_HINT[view]
end

function M.InView(line, view)
  if view == "all" then return true end
  if view == "talk" then return line.cat == "talk" end
  if view == "guild" then return M.GUILD[line.type] == true end
  if view == "whispers" then return M.WHISPER[line.type] ~= nil end
  if view == "channels" then return line.cat == "channels" end
  if view == "game" then return line.cat == "game" end
  if view == "mentions" then return line.mention == true end
  local tab = M.tabs[view]
  if tab then return M.InTab(line, tab) end
  return false
end

-- The other side of a whisper (plain lines only).
function M.Partner(line)
  local dir = M.WHISPER[line.type]
  if not dir or line.secret then return nil end
  if dir == "out" then return line.to end
  return line.name
end

-- Lines that came since lastId in a view, and whether one of them is a whisper to you or mentions you.
function M.Unread(state, view, lastId)
  local n, dot = 0, false
  local lines = state.lines
  lastId = lastId or 0
  for i = #lines, 1, -1 do
    local line = lines[i]
    if line.id <= lastId then break end
    if not line.folded and not line.mine and M.InView(line, view) then
      n = n + 1
      if line.mention or M.WHISPER[line.type] == "in" then dot = true end
    end
  end
  return n, dot
end

-- Whisper conversations, newest first: { who, last, lines = {...}, unread }. readTo[who] is the last id read.
function M.Conversations(state, readTo)
  local by, list = {}, {}
  for _, line in ipairs(state.lines) do
    local who = M.Partner(line)
    if who then
      local c = by[who]
      if not c then
        c = { who = who, lines = {}, unread = 0 }
        by[who] = c
        list[#list + 1] = c
      end
      c.lines[#c.lines + 1] = line
      c.last = line
      if M.WHISPER[line.type] == "in" and line.id > ((readTo and readTo[who]) or 0) then c.unread = c.unread + 1 end
      if line.class then c.class = line.class end
    end
  end
  table.sort(list, function(a, b) return a.last.id > b.last.id end)
  return list
end

-- How many whispers the game hid the sender of (they can't be put in a conversation).
function M.HiddenWhispers(state)
  local n = 0
  for _, line in ipairs(state.lines) do
    if line.secret and M.WHISPER[line.type] == "in" then n = n + 1 end
  end
  return n
end

-- Whether a line passes the filter box: plain lines whose sender or text contains it (lower case).
function M.Matches(line, filter)
  if not filter or filter == "" then return true end
  if line.secret then return false end
  local text = line.plain or M.Strip(line.msg or line.raw)
  if text:lower():find(filter, 1, true) then return true end
  return line.name ~= nil and line.name:lower():find(filter, 1, true) ~= nil
end

-- The items a view shows, oldest first: { kind = "line", line, cont } and { kind = "divider", style, t }. With gaps
-- a "clock" divider comes before the first line, after five quiet minutes and at least every ten minutes; the
-- "reload" divider carries the time too.
-- opts: quiet (fold public channels in All), channelsRead (the last id read in Channels), filter, sub (a channel's
-- base name, or "tag:sell" ...), conv (a whisper partner), newAt (the "New" divider after this id), gaps (clock
-- dividers), repeats (fold repeats), grouping (share one name).
-- Also returns the fold: { total, per = { [channel] = n }, order = { channel ... } } when channels were folded.
function M.Build(state, view, opts, out)
  opts = opts or {}
  out = out or {}
  for i = #out, 1, -1 do out[i] = nil end
  local fold
  local prev
  local newShown = not opts.newAt or opts.newAt <= 0
  local sawOld = false
  local lastClock
  for _, line in ipairs(state.lines) do
    local show = M.InView(line, view) and not (opts.repeats and line.folded)
    if show and opts.quiet and view == "all" and line.cat == "channels" then
      show = false
      if line.id > (opts.channelsRead or 0) and not line.mine and not M.NOTICE[line.type] then
        fold = fold or { total = 0, per = {}, order = {} }
        local key = M.ChannelShort(line.chan) or "Channels"
        if not fold.per[key] then fold.order[#fold.order + 1] = key end
        fold.per[key] = (fold.per[key] or 0) + 1
        fold.total = fold.total + 1
      end
    end
    if show and view == "channels" and opts.sub and opts.sub ~= "all" then
      local tag = opts.sub:match("^tag:(.+)$")
      if tag then show = line.tag == tag else show = M.ChannelShort(line.chan) == opts.sub end
    end
    if show and view == "whispers" then show = opts.conv ~= nil and M.Partner(line) == opts.conv end
    if show and opts.filter and opts.filter ~= "" then show = M.Matches(line, opts.filter) end
    if show then
      if line.old then sawOld = true
      elseif sawOld then
        out[#out + 1] = { kind = "divider", style = "reload", t = line.t }
        sawOld, prev, lastClock = false, nil, line.t
      end
      if opts.gaps and (lastClock == nil or (prev and (line.t - prev.t >= M.GAP or line.t - lastClock >= M.CLOCK_EVERY))) then
        out[#out + 1] = { kind = "divider", style = "clock", t = line.t }
        prev, lastClock = nil, line.t
      end
      if not newShown and line.id > opts.newAt and #out > 0 then
        out[#out + 1] = { kind = "divider", style = "new", t = line.t }
        newShown, prev = true, nil
      end
      local cont = opts.grouping and prev ~= nil and not line.secret and not prev.secret and line.cat ~= "game"
        and line.name ~= nil and prev.name == line.name and prev.type == line.type and prev.chan == line.chan
        and not M.EMOTE[line.type] and not M.NOTICE[line.type] and (line.count or 1) == 1 and (prev.count or 1) == 1
        and line.t - prev.t <= M.GROUP_WINDOW
      -- joined: the next line goes on under this one, so its stripe runs on without a break.
      if cont then out[#out].joined = true end
      out[#out + 1] = { kind = "line", line = line, cont = cont or false }
      prev = line
    end
  end
  return out, fold
end

-- Duplicates --------------------------------------------------------------------------------------------------------
-- The game hands one message to every chat window set to show it; Keystone keeps the first. A message with a line
-- id is kept once per id. Others are counted per frame of the game: the n-th line of a kind from a window is kept
-- only when no window gave n of that kind already (two windows each giving it once is one message).
function M.NewDedupe() return { t = nil, counts = {}, most = {}, ids = {}, idList = {} } end

function M.Accept(d, t, key, window, lineID)
  if type(lineID) == "number" and lineID > 0 then
    if d.ids[lineID] then return false end
    d.ids[lineID] = true
    d.idList[#d.idList + 1] = lineID
    if #d.idList > 400 then d.ids[table.remove(d.idList, 1)] = nil end
    return true
  end
  if d.t ~= t then d.t, d.counts, d.most = t, {}, {} end
  local byWindow = d.counts[key]
  if not byWindow then byWindow = {} d.counts[key] = byWindow end
  local n = (byWindow[window] or 0) + 1
  byWindow[window] = n
  if n > (d.most[key] or 0) then
    d.most[key] = n
    return true
  end
  return false
end

-- History across reloads ------------------------------------------------------------------------------------------
-- Only plain lines are kept: never a line the game hid, never a sample.
local KEEP = { "t", "type", "cat", "r", "g", "b", "raw", "name", "guid", "class", "msg", "chan", "chanNum", "mine", "to",
  "mention", "tag", "tagName", "count", "first", "lineID", "chatGroup", "chatTarget" }

function M.Pack(state, n)
  local out = {}
  local lines = state.lines
  for i = #lines, 1, -1 do
    local line = lines[i]
    if #out >= n then break end
    if not line.secret and not line.sample and not line.folded then
      local p = {}
      for _, k in ipairs(KEEP) do p[k] = line[k] end
      if line.game then
        p.game = {}
        for k, v in pairs(line.game) do p.game[k] = v end
      end
      table.insert(out, 1, p)
    end
  end
  return out
end

function M.Unpack(state, saved)
  if type(saved) ~= "table" then return 0 end
  local n = 0
  for _, p in ipairs(saved) do
    if type(p) == "table" and type(p.t) == "number" and type(p.type) == "string" then
      p.old = true
      p.lineID = nil -- a new session's ids start again
      M.Add(state, p)
      n = n + 1
    end
  end
  return n
end

-- The plain text of a line, for the copy box.
function M.CopyText(line, clock)
  if line.secret then return nil end
  local body = line.plain or M.Strip(line.msg or line.raw or "")
  local time = clock and ("[" .. clock .. "] ") or ""
  if line.name and line.cat ~= "game" then
    local chip = M.Chip(line, "words")
    return time .. (chip and ("[" .. chip .. "] ") or "") .. line.name .. ": " .. body
  end
  return time .. body
end

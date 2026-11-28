-- Keystone Chat: sample lines, so the look, colors and size can be judged in an empty chat (/ks chat test, and when
-- the mover opens on an empty chat). Every line is marked as a sample and never saved; the first real line takes
-- them away. The people are made up; the items are Classic-era ones, their icons from the game by id.
local _, C = ...
local P, M = C.Plugin, C.Model

-- The game's default chat colors, for a client that hasn't loaded the player's yet.
local DEFAULT = {
  SAY = { 1, 1, 1 }, YELL = { 1, 0.25, 0.25 }, PARTY = { 0.67, 0.67, 1 }, PARTY_LEADER = { 0.46, 0.78, 1 },
  RAID_WARNING = { 1, 0.28, 0 }, GUILD = { 0.25, 1, 0.25 }, WHISPER = { 1, 0.5, 1 }, WHISPER_INFORM = { 1, 0.5, 1 },
  CHANNEL = { 1, 0.75, 0.75 }, EMOTE = { 1, 0.5, 0.25 }, LOOT = { 0, 0.67, 0 }, MONEY = { 1, 1, 0 },
  COMBAT_XP_GAIN = { 0.44, 0.44, 1 }, SYSTEM = { 1, 1, 0 }, MONSTER_SAY = { 1, 1, 0.62 },
}
local function color(chatType)
  local info = ChatTypeInfo and ChatTypeInfo[chatType]
  if type(info) == "table" and type(info.r) == "number" then return info.r, info.g, info.b end
  local d = DEFAULT[chatType] or DEFAULT.SAY
  return d[1], d[2], d[3]
end

local LINEN = "|cffffffff|Hitem:2589::::::::1:::::::|h[Linen Cloth]|h|r"
local SILK = "|cffffffff|Hitem:4306::::::::1:::::::|h[Silk Cloth]|h|r"
local MANTLE = "|cff1eff00|Hitem:2580::::::::1:::::::|h[Feline Mantle]|h|r"

local SCRIPT = {
  { -900, "GUILD", "Thorgrim", "WARRIOR", "anyone up for Scarlet Monastery later?" },
  { -880, "GUILD", "Elyra", "PRIEST", "evening all" },
  { -870, "GUILD", "Elyra", "PRIEST", "still need a healer for SM?" },
  { -860, "CHANNEL", "Grimble", "WARRIOR", "WTS " .. SILK .. " x40, 1g each", "Trade" },
  { -850, "CHANNEL", "Kael", "ROGUE", "LFM ZF need healer and tank", "LookingForGroup" },
  { -840, "CHANNEL", "Moradin", "SHAMAN", "where is the flight master in Tarren Mill?", "General" },
  { -830, "WHISPER", "Vexa", "WARLOCK", "hey, you a mage? can you make me some water, will tip" },
  { -300, "PARTY_LEADER", "Thorgrim", "WARRIOR", "ready? pulling" },
  { -296, "PARTY", "Brannoc", "PALADIN", "watch the patrol on the left" },
  { -290, "EMOTE", "Elyra", "PRIEST", "nods." },
  { -280, "loot", LINEN, 2 }, { -276, "loot", LINEN, 1 },
  { -270, "money", 245 }, { -268, "money", 318 },
  { -265, "xp", 165, "Scarlet Scout" },
  { -250, "CHANNEL", "Grimble", "WARRIOR", "WTS " .. SILK .. " x40, 1g each", "Trade" },
  { -200, "YELL", "Thorgrim", "WARRIOR", "RUN, HE'S RUNNING TO THE ROOM" },
  { -190, "loot", MANTLE, 1 },
  { -150, "PARTY", "Elyra", "PRIEST", "drinking, 20s" },
  { -120, "GUILD", "Rowan", "MAGE", "anyone know a good guide? wowhead.com/classic has the spawns" },
  { -60, "online", "Kael" },
  { -30, "RAID_WARNING", "Thorgrim", "WARRIOR", "BOSS NEXT, NO AOE" },
}

function P:SampleStart()
  if self.sample or not self.state then return end
  self.sample = true
  local now = time()
  local me = self.me and self.me.short or "You"
  local function add(line)
    line.sample = true
    line.cat = M.Category(line.type)
    line.r, line.g, line.b = color(line.type)
    if line.msg then
      line.plain = M.Strip(line.msg)
      line.mention = not line.mine and M.Mentions(line.plain, self.words)
      if line.type == "CHANNEL" then line.tag, line.tagName = M.TradeTag(line.plain) end
    end
    M.Add(self.state, line)
  end
  for _, s in ipairs(SCRIPT) do
    local t = now + s[1]
    if s[2] == "loot" then
      add({ t = t, type = "LOOT", game = { kind = "loot", link = s[3], n = s[4] }, raw = s[3] })
    elseif s[2] == "money" then
      add({ t = t, type = "MONEY", game = { kind = "money", copper = s[3] }, raw = "" })
    elseif s[2] == "xp" then
      add({ t = t, type = "COMBAT_XP_GAIN", game = { kind = "xp", amount = s[3], text = s[4] }, raw = "" })
    elseif s[2] == "online" then
      add({ t = t, type = "SYSTEM", game = { kind = "online", names = { s[3] } }, raw = "" })
    else
      add({ t = t, type = s[2], name = s[3], full = s[3], class = s[4], msg = s[5], chan = s[6] })
    end
  end
  add({ t = now - 20, type = "PARTY", name = "Elyra", full = "Elyra", class = "PRIEST", msg = me .. ", can you sheep the left one?" })
  add({ t = now - 10, type = "WHISPER_INFORM", name = me, to = "Vexa", full = "Vexa", mine = true, msg = "sure, after this dungeon" })
  self:Redraw()
end

-- Takes the sample lines away (a real line came, or the plugin turned off).
function P:SampleStop()
  if not self.sample then return end
  self.sample = nil
  local state = self.state
  if not state then return end
  local keep = {}
  for _, line in ipairs(state.lines) do if not line.sample then keep[#keep + 1] = line end end
  state.lines = keep
  state.repeats = {}
  self:Redraw()
end

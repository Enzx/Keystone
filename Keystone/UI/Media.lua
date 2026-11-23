-- Keystone: media registry on top of LibSharedMedia-3.0 (shared both ways with Prat, Bartender4, ...).
-- Fonts are probed before registration: a missing .ttf falls back instead of rendering nothing.
local _, ns = ...
local LSM = LibStub and LibStub("LibSharedMedia-3.0", true) -- nil offline (specs)
local Media = { local_ = {}, missing = {}, works = {} }
ns.Media = Media

Media.WHITE = "Interface\\Buttons\\WHITE8X8"
Media.CIRCLE_MASK = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"
Media.ICON_OK = "Interface\\RAIDFRAME\\ReadyCheck-Ready"
Media.ICON_NO = "Interface\\RAIDFRAME\\ReadyCheck-NotReady"
Media.ARROW = "Interface\\ChatFrame\\ChatFrameExpandArrow"

local LOCALIZED_FONT_LOCALES = { koKR = true, zhCN = true, zhTW = true, ruRU = true }

function Media:FallbackFont(mono)
  if LOCALIZED_FONT_LOCALES[GetLocale()] then return STANDARD_TEXT_FONT end
  return "Fonts\\ARIALN.TTF"
end

local probe
function Media:FontWorks(path)
  if self.works[path] ~= nil then return self.works[path] end
  if not probe then
    probe = UIParent:CreateFontString(nil, "BACKGROUND")
    probe:Hide()
  end
  probe:SetFont(self:FallbackFont(), 12, "")
  local ok = probe:SetFont(path, 12, "")
  local got = probe:GetFont()
  local norm = function(s) return s and s:lower():gsub("/", "\\") end
  local works = ok == true or (got ~= nil and norm(got) == norm(path))
  self.works[path] = works
  return works
end

-- Register media. Returns false (and records it) when a font file cannot be loaded.
function Media:Register(mediatype, name, path)
  if mediatype == "font" and not self:FontWorks(path) then
    self.missing[name] = path
    return false
  end
  self.local_[mediatype .. ":" .. name] = path
  if LSM then LSM:Register(mediatype, name, path) end
  return true
end

function Media:Fetch(mediatype, name)
  local p = self.local_[mediatype .. ":" .. name]
  if p then return p end
  if LSM then
    p = LSM:Fetch(mediatype, name, true)
    if p then return p end
  end
  return nil
end

function Media:FontPath(name, mono)
  return self:Fetch("font", name) or self:FallbackFont(mono)
end

-- LibSharedMedia lists Blizzard art from every expansion; these folders don't exist on classic clients,
-- so their entries would draw nothing (or a green square).
local RETAIL_ONLY = { "\\garrison\\", "\\collections\\", "\\achievementframe\\" }

function Media.AvailableOn(path, flavor)
  if flavor == "retail" or type(path) ~= "string" then return true end
  local p = path:lower():gsub("/", "\\")
  for _, folder in ipairs(RETAIL_ONLY) do
    if p:find(folder, 1, true) then return false end
  end
  return true
end

function Media:List(mediatype)
  local out = {}
  if LSM then
    for _, name in ipairs(LSM:List(mediatype)) do
      if Media.AvailableOn(LSM:Fetch(mediatype, name, true), ns.Compat.flavor) then out[#out + 1] = name end
    end
    return out
  end
  for key in pairs(self.local_) do
    local t, n = key:match("^(%w+):(.+)$")
    if t == mediatype then out[#out + 1] = n end
  end
  table.sort(out)
  return out
end

-- Panel art --------------------------------------------------------------------------------------------------------
-- A picture stretched over a panel (not tiled): { atlas = name } or { file = path or fileID, coords = { 8 tex coords } }.
-- Whether the client has it is checked at runtime: atlases through C_Texture.GetAtlasInfo, files by
-- SetTexture returning false when the file is missing (both as OpenMap does on this client).
Media.KNOWN_ART = {
  { name = "Quest log (dark paper)", atlas = "QuestLog-main-background", tone = "dark" },
  { name = "Professions overview", atlas = "Professions-Background-Overview", tone = "dark" },
  { name = "Professions summary list", atlas = "Professions-background-summarylist", tone = "dark" },
  { name = "Quest parchment", atlas = "questbg-parchment", tone = "light" },
  { name = "Quest details", atlas = "QuestDetailsBackgrounds", tone = "light" },
  { name = "Quest page (classic)", file = "Interface\\QuestFrame\\QuestBG", tone = "light" },
  { name = "Spellbook page 1", file = "Interface\\Spellbook\\Spellbook-Page-1", tone = "light" },
  { name = "Spellbook page 2", file = "Interface\\Spellbook\\Spellbook-Page-2", tone = "light" },
  { name = "Letter", file = "Interface\\Stationery\\StationeryTest1", tone = "light" },
  { name = "Common dropdown", atlas = "common-dropdown-bg", tone = "dark" },
  { name = "Rock", file = "Interface\\FrameGeneral\\UI-Background-Rock", tone = "dark" },
  { name = "Marble", file = "Interface\\FrameGeneral\\UI-Background-Marble", tone = "dark" },
}

local artWorks = {}
local artProbe
function Media:ArtAvailable(spec)
  if type(spec) ~= "table" then return false end
  local key = spec.atlas and ("a:" .. spec.atlas) or ("f:" .. tostring(spec.file))
  if artWorks[key] ~= nil then return artWorks[key] end
  local ok = false
  if spec.atlas then
    ok = C_Texture ~= nil and C_Texture.GetAtlasInfo ~= nil and C_Texture.GetAtlasInfo(spec.atlas) ~= nil
  elseif spec.file then
    artProbe = artProbe or UIParent:CreateTexture(nil, "BACKGROUND")
    artProbe:Hide()
    ok = artProbe:SetTexture(spec.file) ~= false
  end
  artWorks[key] = ok
  return ok
end

-- Draws art on a texture (stretched). Returns false when it can't.
function Media:ApplyArt(tex, spec)
  if not self:ArtAvailable(spec) then return false end
  if spec.atlas then
    tex:SetAtlas(spec.atlas)
  else
    tex:SetTexture(spec.file)
    if type(spec.coords) == "table" and #spec.coords == 8 then tex:SetTexCoord(unpack(spec.coords)) else tex:SetTexCoord(0, 1, 0, 1) end
  end
  return true
end

-- Collects the large textures of Blizzard windows that are open now (spellbook, professions, ...), to offer
-- their backgrounds as panel art. Returns a list of art specs with a source label.
local HARVEST_FRAMES = {
  "SpellBookFrame", "PlayerSpellsFrame", "ProfessionsFrame", "TradeSkillFrame", "CraftFrame", "ClassTrainerFrame",
  "QuestFrame", "QuestLogFrame", "QuestMapFrame", "CharacterFrame", "TalentFrame", "PlayerTalentFrame",
  "GossipFrame", "MerchantFrame", "MailFrame", "OpenMailFrame", "ItemTextFrame", "FriendsFrame", "WorldMapFrame",
}

function Media.ArtKey(spec)
  if spec.atlas then return "a:" .. spec.atlas end
  local c = spec.coords or {}
  local parts = {}
  for i = 1, #c do parts[i] = string.format("%.3f", c[i]) end
  return "f:" .. tostring(spec.file) .. ":" .. table.concat(parts, ",")
end

function Media:Harvest(minSize)
  minSize = minSize or 96
  local found, seen = {}, {}
  -- Read-only, and careful about it: asking a region for its size makes the client resolve its layout
  -- right then. Windows built from ScrollBox and layout frames (the modern profession window) lay out
  -- lazily, and forcing it early breaks them. So only regions whose rect is already valid are measured.
  local function settled(region)
    return not region.IsRectValid or region:IsRectValid()
  end
  local function addTexture(region, source)
    if not region:IsShown() or not settled(region) then return end
    local w, h = region:GetWidth(), region:GetHeight()
    if not w or w < minSize or h < minSize then return end
    local spec
    local atlas = region.GetAtlas and region:GetAtlas()
    if atlas and atlas ~= "" then
      spec = { atlas = atlas }
    else
      local file = region:GetTexture()
      if type(file) ~= "number" and type(file) ~= "string" then return end
      if type(file) == "string" and file:lower():find("white8x8") then return end
      spec = { file = file, coords = { region:GetTexCoord() } }
    end
    spec.source, spec.w, spec.h = source, math.floor(w), math.floor(h)
    local key = Media.ArtKey(spec)
    if not seen[key] then
      seen[key] = true
      found[#found + 1] = spec
    end
  end
  local function walk(frame, source, depth)
    if depth > 7 or not frame or not frame.GetRegions then return end
    -- Skip scroll lists entirely (pooled rows, lazy layout); backgrounds sit outside them anyway.
    if frame.ScrollTarget or frame.GetDataProvider or (frame.IsRectValid and not frame:IsRectValid()) then return end
    for _, region in ipairs({ frame:GetRegions() }) do
      if region.GetObjectType and region:GetObjectType() == "Texture" then addTexture(region, source) end
    end
    for _, child in ipairs({ frame:GetChildren() }) do
      if child:IsShown() then walk(child, source, depth + 1) end
    end
  end
  local names = {}
  for _, n in ipairs(HARVEST_FRAMES) do names[n] = true end
  for n in pairs(UIPanelWindows or {}) do names[n] = true end
  for n in pairs(names) do
    local f = _G[n]
    if type(f) == "table" and f.IsShown and f:IsShown() and not f:IsForbidden() then walk(f, n, 0) end
  end
  table.sort(found, function(a, b) return a.w * a.h > b.w * b.h end)
  return found
end

-- Sounds come from the client (SOUNDKIT), played on the SFX channel.
local SOUNDS = {
  click = { "U_CHAT_SCROLL_BUTTON", "IG_MAINMENU_OPTION" },
  confirm = { "IG_MAINMENU_OPTION_CHECKBOX_ON", "IG_MAINMENU_OPTION" },
  alert = { "UI_BNET_TOAST", "TELL_MESSAGE", "RAID_WARNING" },
}
function Media:Play(kind)
  if not SOUNDKIT then return end
  for _, key in ipairs(SOUNDS[kind] or {}) do
    if SOUNDKIT[key] then
      PlaySound(SOUNDKIT[key], "SFX")
      return
    end
  end
end

function Media:Init()
  self:Register("statusbar", "Keystone Flat", self.WHITE)
  self:Register("background", "Keystone Solid", self.WHITE)
  self:Register("border", "Keystone 1px", self.WHITE)
  -- Built-in art the themes use, under the names LibSharedMedia gives them. Registered here too so the
  -- themes still work if another addon ships an older LibSharedMedia without these entries.
  self:Register("background", "Solid", self.WHITE)
  self:Register("background", "Blizzard Dialog Background", "Interface\\DialogFrame\\UI-DialogBox-Background")
  self:Register("background", "Blizzard Dialog Background Dark", "Interface\\DialogFrame\\UI-DialogBox-Background-Dark")
  self:Register("background", "Blizzard Tooltip", "Interface\\Tooltips\\UI-Tooltip-Background")
  self:Register("border", "Blizzard Dialog", "Interface\\DialogFrame\\UI-DialogBox-Border")
  self:Register("border", "Blizzard Tooltip", "Interface\\Tooltips\\UI-Tooltip-Border")
  self:Register("statusbar", "Blizzard", "Interface\\TargetingFrame\\UI-StatusBar")
end

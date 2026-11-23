-- Keystone: media registry on top of LibSharedMedia-3.0 (shared both ways with Prat, Bartender4, ...).
-- Fonts are probed before registration: a missing .ttf falls back instead of rendering nothing.
local _, ns = ...
local LSM = LibStub("LibSharedMedia-3.0", true)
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

function Media:List(mediatype)
  if LSM then return LSM:List(mediatype) end
  local out = {}
  for key in pairs(self.local_) do
    local t, n = key:match("^(%w+):(.+)$")
    if t == mediatype then out[#out + 1] = n end
  end
  table.sort(out)
  return out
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
end

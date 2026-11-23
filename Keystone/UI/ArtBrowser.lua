-- Keystone: panel art browser (/ks art). Shows backgrounds Keystone can stretch over its panels:
-- the large textures of Blizzard windows that are open right now (spellbook, professions, quest log, ...)
-- and a list of known backgrounds, each checked against this client. Clicking one makes it the panel art.
local _, ns = ...
local Util, Theme, W, Media, Feedback = ns.Util, ns.Theme, ns.Widgets, ns.Media, ns.Feedback
local Art = { tiles = {} }
ns.ArtBrowser = Art

local TILE_W, TILE_H, LABEL_H, GAP, COLS = 168, 104, 30, 10, 4

local function shortFile(file)
  if type(file) == "number" then return "file " .. file end
  return (tostring(file):match("([^\\/]+)$")) or tostring(file)
end

local function labelFor(spec)
  if spec.name then return spec.name end
  return spec.atlas or shortFile(spec.file)
end

-- What gets saved: only the drawing fields, never sizes or sources.
local function clean(spec)
  if spec.atlas then return { atlas = spec.atlas, name = spec.name } end
  local coords
  if type(spec.coords) == "table" and #spec.coords == 8 then
    coords = {}
    for i = 1, 8 do coords[i] = math.floor(spec.coords[i] * 10000 + 0.5) / 10000 end
  end
  return { file = spec.file, coords = coords, name = spec.name }
end

local function sameArt(a, b)
  if type(a) ~= "table" or type(b) ~= "table" then return false end
  return Media.ArtKey(a) == Media.ArtKey(b)
end

function Art:Create()
  local p = W.Panel(UIParent, { name = "KeystoneArtBrowser", title = "Panel art", width = 4 * (TILE_W + GAP) + 48, height = 560,
    strata = "DIALOG", closable = true, movable = true })
  p:SetPoint("CENTER")
  p:Hide()
  tinsert(UISpecialFrames, "KeystoneArtBrowser")
  local body = p.body

  local mode = W.Segmented(body, { { value = "open", text = "Open windows" }, { value = "known", text = "Known backgrounds" } },
    function(v) Art:SetMode(v) end)
  mode:SetPoint("TOPLEFT")
  self.mode = mode

  local rescan = W.Button(body, "Rescan", "default", function() Art:Refresh() end)
  rescan:SetPoint("LEFT", mode, "RIGHT", 10, 0)
  local none = W.Button(body, "No art", "ghost", function() Art:Pick(false) end)
  none:SetPoint("TOPRIGHT")
  local default = W.Button(body, "Theme default", "ghost", function() Art:Pick(nil) end)
  default:SetPoint("RIGHT", none, "LEFT", -6, 0)

  local hint = W.Text(body, "small", "text2")
  hint:SetPoint("TOPLEFT", mode, "BOTTOMLEFT", 0, -8)
  hint:SetPoint("RIGHT", body, "RIGHT")
  hint:SetJustifyH("LEFT")
  hint:SetWordWrap(true)
  self.hint = hint

  local scroll = W.Scroll(body)
  scroll:SetPoint("TOPLEFT", hint, "BOTTOMLEFT", 0, -8)
  scroll:SetPoint("BOTTOMRIGHT")
  self.scroll = scroll
  self.frame = p
  return p
end

function Art:Tile(i)
  local t = self.tiles[i]
  if t then return t end
  t = CreateFrame("Button", nil, self.scroll.content, "BackdropTemplate")
  t:SetSize(TILE_W, TILE_H + LABEL_H)
  W.Backdrop(t, "surface0", "borderSubtle", 0.6, "flat")
  t.pic = t:CreateTexture(nil, "ARTWORK")
  t.pic:SetPoint("TOPLEFT", 3, -3)
  t.pic:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", -3, LABEL_H)
  t.label = W.Text(t, "small", "text")
  t.label:SetPoint("BOTTOMLEFT", 6, 16)
  t.label:SetPoint("RIGHT", -6, 0)
  t.label:SetJustifyH("LEFT")
  t.sub = W.Text(t, "small", "textMuted")
  t.sub:SetPoint("BOTTOMLEFT", 6, 4)
  t.sub:SetPoint("RIGHT", -6, 0)
  t.sub:SetJustifyH("LEFT")
  t:SetScript("OnClick", function(self) if self.spec and self.available then Art:Pick(self.spec) end end)
  t:SetScript("OnEnter", function(self)
    if not self.spec then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(labelFor(self.spec), 1, 1, 1)
    if self.spec.atlas then GameTooltip:AddLine("Atlas: " .. self.spec.atlas, 0.7, 0.7, 0.7) end
    if self.spec.file then GameTooltip:AddLine("File: " .. tostring(self.spec.file), 0.7, 0.7, 0.7) end
    if self.spec.source then GameTooltip:AddLine("From " .. self.spec.source .. (self.spec.w and (" (" .. self.spec.w .. " x " .. self.spec.h .. ")") or ""), 0.7, 0.7, 0.7) end
    GameTooltip:AddLine(self.available and "Click to use as panel art." or "Not on this client.", 0.64, 0.66, 0.71, true)
    GameTooltip:Show()
  end)
  t:SetScript("OnLeave", function() GameTooltip:Hide() end)
  self.tiles[i] = t
  return t
end

function Art:SetMode(m)
  self.current = m
  self.mode:SetSelected(m)
  self:Refresh()
end

function Art:Refresh()
  local list
  if self.current == "known" then
    list = Media.KNOWN_ART
    self.hint:SetText("Backgrounds Keystone knows about. Dimmed ones are not on this client. Light art reads best with the Parchment theme.")
  else
    list = Media:Harvest()
    if #list == 0 then
      self.hint:SetText("No Blizzard window with large textures is open. Open your spellbook, a profession, the quest log or the character window, then press Rescan.")
    else
      self.hint:SetText(("%d textures from open windows, largest first. Hover for the exact atlas or file."):format(#list))
    end
  end
  local selected = Theme:UI().panelArt
  for i, spec in ipairs(list) do
    local t = self:Tile(i)
    local col, row = (i - 1) % COLS, math.floor((i - 1) / COLS)
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", col * (TILE_W + GAP), -row * (TILE_H + LABEL_H + GAP))
    t.spec = spec
    t.available = Media:ApplyArt(t.pic, spec)
    t.pic:SetShown(t.available)
    t.label:SetText(labelFor(spec))
    t.sub:SetText(not t.available and "not on this client" or (spec.source or (spec.tone == "light" and "light" or "dark")))
    t:SetAlpha(t.available and 1 or 0.45)
    if sameArt(spec, selected) then
      W.Backdrop(t, "accentMuted", "accent", nil, "flat")
    else
      W.Backdrop(t, "surface0", "borderSubtle", 0.6, "flat")
    end
    t:Show()
  end
  for i = #list + 1, #self.tiles do self.tiles[i]:Hide() end
  local rows = math.ceil(#list / COLS)
  self.scroll:SetContentHeight(rows * (TILE_H + LABEL_H + GAP))
end

-- spec: art table, nil (theme default) or false (no art).
function Art:Pick(spec)
  local ui = Theme:UI()
  local before = ui.panelArt
  if spec == nil or spec == false then ui.panelArt = spec else ui.panelArt = clean(spec) end
  Theme:Changed()
  self:Refresh()
  local text = spec == nil and "Panel art: theme default" or (spec == false and "Panel art: none" or ("Panel art: " .. labelFor(spec)))
  local sub
  if type(spec) == "table" and spec.tone == "light" and Theme:Tone() ~= "light" then
    sub = "Light art: the Parchment theme keeps text readable"
  end
  Feedback:Toast({ text = text, sub = sub, kind = "success", action = { label = "Undo", fn = function()
    ui.panelArt = before
    Theme:Changed()
    if Art.frame and Art.frame:IsShown() then Art:Refresh() end
  end } })
  if ns.Manager.frame and ns.Manager.frame:IsShown() then ns.Manager:Refresh() end
end

function Art:Show(mode)
  local p = self.frame or self:Create()
  p:Show()
  p:Raise()
  self:SetMode(mode or "open") -- one scan; with nothing open the hint says what to open
end

-- Pure helpers for the specs.
Art.Clean, Art.SameArt, Art.LabelFor = clean, sameArt, labelFor

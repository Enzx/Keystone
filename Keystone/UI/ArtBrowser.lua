-- Keystone: the art browser, the one place a texture is picked (ARCHITECTURE §7.9). A texture option's row
-- (type = "texture", K.Options.Texture and K.Options.Border) opens it on the option's kind, with a tab for each of the
-- kind's sources:
--   Theme               Theme default, and Off or Thin line where the kind has them
--   Media               LibSharedMedia's textures of the kind's type (bar textures, backgrounds, borders)
--   Game art            pictures Keystone knows (Media.KNOWN_ART), each checked against this client
--   Pick from a window  the large textures of the game windows open now (spellbook, professions, quest log, ...)
--   Game frames         the game's own frames, for borders (Media.BORDER_LAYOUTS)
-- A click picks: the value goes to its option at once and the tile is marked; the browser stays open to try others.
-- A picture keeps its proportions in the value: the atlas's size, or the picked region's size on the screen.
-- Art:Choose(opts) opens it for any caller (ctx:ChooseTexture); /ks art opens it on the panel art (Appearance →
-- Advanced → Panel art), stored as a texture value like every other texture.
local _, ns = ...
local Theme, W, Media, Feedback = ns.Theme, ns.Widgets, ns.Media, ns.Feedback
local Art = { tiles = {}, tabBars = {} }
ns.ArtBrowser = Art

local TILE_W, TILE_H, LABEL_H, GAP, COLS = 168, 104, 30, 10, 4

-- The tabs, in order: a source of the kind (Media.TEXTURE_KINDS) and its label.
Art.TABS = {
  { value = "theme", text = "Theme" },
  { value = "media", text = "Media" },
  { value = "game", text = "Game art" },
  { value = "window", text = "Pick from a window" },
  { value = "frames", text = "Game frames" },
}

local function shortFile(file)
  if type(file) == "number" then return "file " .. file end
  return (tostring(file):match("([^\\/]+)$")) or tostring(file)
end

local function labelFor(spec)
  if spec.name then return spec.name end
  return spec.atlas or shortFile(spec.file)
end

-- An art spec's drawing fields only, never sizes or sources (coordinates rounded).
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

-- Pure -------------------------------------------------------------------------------------------------------------
-- The tabs a picker shows for a kind: the theme's first, then each of the kind's sources the option offers.
function Art.Tabs(kind, sources)
  local k = Media.TEXTURE_KINDS[kind or "background"] or Media.TEXTURE_KINDS.background
  local want = {}
  for _, s in ipairs(sources or k.sources) do want[s] = true end
  local have = {}
  for _, s in ipairs(k.sources) do have[s] = true end
  local out = {}
  for _, tab in ipairs(Art.TABS) do
    if tab.value == "theme" or (want[tab.value] and have[tab.value]) then out[#out + 1] = tab end
  end
  return out
end

-- The tab a value is found on (for the browser to open there).
function Art.TabOf(value)
  local p = Media.ParseTexture(value)
  if not p or p.source == "theme" or p.source == "none" or p.source == "line" then return "theme" end
  if p.source == "media" then return "media" end
  if p.source == "layout" then return "frames" end
  return Media.KnownArt(p) and not p.coords and "game" or "window"
end

-- The value of an art spec picked in the browser, with its proportions: the atlas's (ratio(spec) asks the client),
-- else the size it had on the screen (spec.w, spec.h, from Media:Harvest).
function Art.Value(spec, ratio)
  local r = ratio and ratio(spec)
  if not r and (spec.w or 0) > 0 and (spec.h or 0) > 0 then r = spec.w / spec.h end
  return Media.EncodeTexture({ atlas = spec.atlas, file = spec.file, coords = spec.coords, ratio = r })
end

-- The theme tab's choices for a kind: Theme default, Off (unless none = false) and the thin line (borders).
function Art.ThemeEntries(kind, none)
  local k = Media.TEXTURE_KINDS[kind or "background"] or Media.TEXTURE_KINDS.background
  local out = { { value = nil, label = "Theme default" } }
  if k.none and none ~= false then out[#out + 1] = { value = ":none", label = "Off", sub = "nothing drawn" } end
  if k.line then out[#out + 1] = { value = ":line", label = "Thin line", sub = "1 px in the theme's border color" } end
  return out
end

-- The window --------------------------------------------------------------------------------------------------------
function Art:Create()
  local p = W.Panel(UIParent, { name = "KeystoneArtBrowser", title = "Panel art", width = 4 * (TILE_W + GAP) + 48, height = 560,
    strata = "DIALOG", closable = true, movable = true })
  p:SetPoint("CENTER")
  p:Hide()
  tinsert(UISpecialFrames, "KeystoneArtBrowser")
  local body = p.body

  self.tabHolder = CreateFrame("Frame", nil, body)
  self.tabHolder:SetPoint("TOPLEFT")
  self.tabHolder:SetSize(1, 24)
  self.rescan = W.Button(body, "Rescan", "default", function() Art:Refresh() end)
  W.Tip(self.rescan, "Rescan", "reads the game windows that are open now again")

  local hint = W.Text(body, "small", "text2")
  hint:SetPoint("TOPLEFT", self.tabHolder, "BOTTOMLEFT", 0, -8)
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
  -- The picture's area; a picture is fitted in it, so its shape shows.
  t.area = CreateFrame("Frame", nil, t)
  t.area:SetPoint("TOPLEFT", 3, -3)
  t.area:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", -3, LABEL_H)
  t.pic = t.area:CreateTexture(nil, "ARTWORK")
  t.pic:SetAllPoints()
  -- A border is drawn on a frame of the area's size, inset so the game's frames have room.
  t.edge = CreateFrame("Frame", nil, t)
  t.edge:SetPoint("TOPLEFT", 6, -6)
  t.edge:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", -6, LABEL_H + 2)
  t.label = W.Text(t, "small", "text")
  t.label:SetPoint("BOTTOMLEFT", 6, 16)
  t.label:SetPoint("RIGHT", -6, 0)
  t.label:SetJustifyH("LEFT")
  t.sub = W.Text(t, "small", "textMuted")
  t.sub:SetPoint("BOTTOMLEFT", 6, 4)
  t.sub:SetPoint("RIGHT", -6, 0)
  t.sub:SetJustifyH("LEFT")
  t:SetScript("OnClick", function(self)
    if self.entry and self.available then Art:PickEntry(self.entry) end
  end)
  t:SetScript("OnEnter", function(self)
    local e = self.entry
    if not e then return end
    local tip = ns.Tooltip:New(self, { anchor = "right" })
    tip:Title(e.label)
    local spec = e.spec
    if spec and spec.atlas then tip:Row("Atlas", spec.atlas, "label") end
    if spec and spec.file then tip:Row("File", tostring(spec.file), "label") end
    if spec and spec.source then
      tip:Row("From", spec.source .. (spec.w and (" (" .. spec.w .. " x " .. spec.h .. ")") or ""), "label")
    end
    if self.available then tip:Hint("LeftButton", nil, "Use it") else tip:State("poor", "Not on this client") end
    tip:Show()
  end)
  t:SetScript("OnLeave", function(self) ns.Tooltip.Hide(self) end)
  self.tiles[i] = t
  return t
end

-- The tab bar for a list of tabs, made once per list.
function Art:TabBar(tabs)
  local key = {}
  for i, tab in ipairs(tabs) do key[i] = tab.value end
  key = table.concat(key, ",")
  local bar = self.tabBars[key]
  if not bar then
    bar = W.Segmented(self.tabHolder, tabs, function(v) Art:SetTab(v) end)
    bar:SetPoint("TOPLEFT")
    self.tabBars[key] = bar
  end
  for _, other in pairs(self.tabBars) do other:SetShown(other == bar) end
  return bar
end

-- Opens the browser to pick a texture. opts: title, kind ("statusbar", "background", "art", "border"), sources (fewer
-- of the kind's), none (false: no Off), value (the current one, marked), tab (where it opens; default where the value
-- is), onPick(value) (the value picked, a texture value as Media.ParseTexture reads it), ctx (whose errors onPick's are),
-- ownTheme (Theme default shows the theme's own, without the player's Appearance choices: the Appearance page's rows).
function Art:Choose(opts)
  opts = opts or {}
  local p = self.frame or self:Create()
  local kind = Media.TEXTURE_KINDS[opts.kind or ""] and opts.kind or "background"
  self.choose = { kind = kind, sources = opts.sources, none = opts.none, value = opts.value, onPick = opts.onPick,
    ctx = opts.ctx, ownTheme = opts.ownTheme }
  p:SetTitle(opts.title or "Pick a texture")
  self.tabs = Art.Tabs(kind, opts.sources)
  self.bar = self:TabBar(self.tabs)
  p:Show()
  p:Raise()
  local tab = opts.tab or Art.TabOf(opts.value)
  local ok = false
  for _, t in ipairs(self.tabs) do if t.value == tab then ok = true end end
  self:SetTab(ok and tab or "theme")
end

function Art:SetTab(tab)
  self.current = tab
  if self.bar then self.bar:SetValue(tab) end
  self.rescan:ClearAllPoints()
  self.rescan:SetPoint("LEFT", self.bar or self.tabHolder, "RIGHT", 10, 0)
  self.rescan:SetShown(tab == "window")
  self:Refresh()
end

local function atlasRatio(spec) return Media:TextureRatio({ atlas = spec.atlas }) end

-- The tiles of a tab: { value, label, sub, spec } each.
function Art:Entries(tab)
  local c = self.choose
  local k = Media.TEXTURE_KINDS[c.kind]
  local out = {}
  if tab == "theme" then
    out = Art.ThemeEntries(c.kind, c.none)
  elseif tab == "media" then
    for _, name in ipairs(Media:List(k.mediatype)) do
      local p = Media.ParseTexture(name)
      if p and p.source == "media" then out[#out + 1] = { value = name, label = name, sub = "LibSharedMedia" } end
    end
  elseif tab == "game" then
    for _, spec in ipairs(Media.KNOWN_ART) do
      out[#out + 1] = { value = Art.Value(spec, atlasRatio), label = spec.name, sub = spec.tone == "light" and "light" or "dark", spec = spec }
    end
  elseif tab == "window" then
    for _, spec in ipairs(Media:Harvest()) do
      out[#out + 1] = { value = Art.Value(spec, atlasRatio), label = labelFor(spec), sub = spec.source, spec = spec }
    end
  elseif tab == "frames" then
    for _, l in ipairs(Media.BORDER_LAYOUTS) do
      out[#out + 1] = { value = "layout:" .. l.name, label = l.text, sub = "the game's own frame" }
    end
  end
  return out
end

local HINTS = {
  theme = "The theme's own choice, which changes with the theme.",
  media = "Textures registered with LibSharedMedia: Keystone's, the game's and other addons'.",
  game = "Pictures Keystone knows. Dimmed ones are not on this client. Light art reads best with the Parchment theme.",
  frames = "The frames the game draws its own windows with. A frame too small for their corners gets a thin line.",
}

function Art:Refresh()
  local c = self.choose
  if not c then return end
  local list = self:Entries(self.current)
  if self.current == "window" then
    if #list == 0 then
      self.hint:SetText("No game window with large textures is open. Open your spellbook, a profession, the quest log or the character window, then press Rescan.")
    else
      self.hint:SetText(("%d textures from open windows, largest first. Hover for the exact atlas or file."):format(#list))
    end
  else
    self.hint:SetText(HINTS[self.current] or "")
  end
  local border = c.kind == "border"
  for i, e in ipairs(list) do
    local t = self:Tile(i)
    local col, row = (i - 1) % COLS, math.floor((i - 1) / COLS)
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", col * (TILE_W + GAP), -row * (TILE_H + LABEL_H + GAP))
    t.entry = e
    local available
    if border then
      t.pic:Hide()
      Media:ApplyBorder(t.edge, e.value, { size = 16, ownTheme = c.ownTheme })
      available = Media:TextureUsable(e.value, "border")
    else
      if t.edge._ksBorder then t.edge._ksBorder:Hide() end
      local p = Media.ParseTexture(e.value)
      local picture = p and (p.source == "atlas" or p.source == "file")
      if p and p.source == "none" then
        available = true
        t.pic:Hide()
      else
        local drawn = Media:ApplyArt(t.pic, e.value, { kind = c.kind, fit = picture and "fit" or "stretch", within = t.area,
          color = c.kind == "statusbar" and Theme:Hex("accent") or nil, ownTheme = c.ownTheme })
        t.pic:SetShown(drawn)
        -- A theme without one (no panel art): Theme default is still a choice.
        available = drawn or (p ~= nil and p.source == "theme")
      end
    end
    t.available = available
    t.label:SetText(e.label or "")
    t.sub:SetText(not available and "not on this client" or (e.sub or ""))
    t:SetAlpha(available and 1 or 0.45)
    if Media.SameTexture(e.value, c.value) then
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

-- A tile clicked: its value goes to whoever opened the browser, and it is marked.
function Art:PickEntry(e)
  local c = self.choose
  if not c or type(c.onPick) ~= "function" then return end
  ns.Guard:Try(c.ctx, "texture picked", c.onPick, e.value, e)
  c.value = e.value
  if self.frame:IsShown() then self:Refresh() end
end

-- Panel art (Appearance → Advanced → Panel art, /ks art) -----------------------------------------------------------------
-- Stores a texture value of kind "art" as the panel art (ui.panelArt: nil the theme's, ":none" Off, a picture),
-- redraws, and offers Undo in a toast. Returns false and why for a value the kind can't hold.
function Art:SetPanelArt(value)
  local ok, v = Media.CheckTexture(value, "art")
  if not ok then return false, v end
  local ui = Theme:UI()
  local before = ui.panelArt
  ui.panelArt = v
  Theme:Changed()
  local text = v == nil and "Panel art: theme default" or (v == ":none" and "Panel art: off" or ("Panel art: " .. Media.TextureLabel(v)))
  local parsed = v and Media.ParseTexture(v)
  local known = parsed and not parsed.coords and Media.KnownArt(parsed)
  local sub
  if known and known.tone == "light" and Theme:Tone() ~= "light" then
    sub = "Light art: the Parchment theme keeps text readable"
  end
  Feedback:Toast({ text = text, sub = sub, kind = "success", action = { label = "Undo", fn = function()
    ui.panelArt = before
    Theme:Changed()
    if Art.frame and Art.frame:IsShown() and Art.choose then
      Art.choose.value = type(before) == "string" and before or nil
      Art:Refresh()
    end
    if ns.Manager and ns.Manager.RefreshAppearance then ns.Manager:RefreshAppearance() end
  end } })
  if ns.Manager and ns.Manager.RefreshAppearance then ns.Manager:RefreshAppearance() end
  return true
end

-- /ks art: the browser on the panel art ("known" opens on Game art; else on the open windows).
function Art:Show(mode)
  local current = Theme:UI().panelArt
  self:Choose({ title = "Panel art", kind = "art", value = type(current) == "string" and current or nil, ownTheme = true,
    tab = mode == "known" and "game" or "window", onPick = function(value) Art:SetPanelArt(value) end })
end

-- Pure helpers for the specs.
Art.Clean, Art.SameArt, Art.LabelFor = clean, sameArt, labelFor

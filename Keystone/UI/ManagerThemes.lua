-- Keystone window: the theme gallery (one preview card per theme) shown on the Appearance page.
local _, ns = ...
local Manager = ns.Manager
local Util, Theme, W, Feedback =
  ns.Util, ns.Theme, ns.Widgets, ns.Feedback

-- Theme gallery cards ----------------------------------------------------------------------------------
-- Each card draws its theme as it ships (frame, art, title font and colors, a button and a bar), at full
-- size and scaled down so border art keeps its proportions. Each card is built once: a theme's definition
-- doesn't change at runtime; only the selection ring follows the current theme. Themes registered later get
-- their card when the gallery next refreshes.
local CARD_W, CARD_H, CARD_GAP, CARD_COLS = 196, 132, 12, 3
local PREVIEW_SCALE = 0.62

local function rgb(hex, a)
  local r, g, b = Util.HexToRGB(hex)
  return r, g, b, a or 1
end

local function previewFont(fs, face, size, mono)
  local path = ns.Media:FontPath(face, mono)
  if not fs:SetFont(path, size, "") then fs:SetFont(ns.Media:FallbackFont(), size, "") end
end

function Manager:ThemeCard(parent, name, onPick)
  local d = Theme:Describe(name)
  local c = CreateFrame("Button", nil, parent, "BackdropTemplate")
  c:SetSize(CARD_W, CARD_H)
  c.themeName = name
  local hl = c:CreateTexture(nil, "HIGHLIGHT")
  hl:SetPoint("TOPLEFT", 1, -1)
  hl:SetPoint("BOTTOMRIGHT", -1, 1)
  hl:SetColorTexture(1, 1, 1, 0.05)

  -- Preview, drawn at full size and scaled down.
  local pv = CreateFrame("Frame", nil, c, "BackdropTemplate")
  pv:SetScale(PREVIEW_SCALE)
  local pw, ph = (CARD_W - 10) / PREVIEW_SCALE, (CARD_H - 44) / PREVIEW_SCALE
  pv:SetSize(pw, ph)
  pv:SetPoint("TOPLEFT", c, "TOPLEFT", 5 / PREVIEW_SCALE, -5 / PREVIEW_SCALE)
  pv:EnableMouse(false)

  local f, l, t, r, b = d.frame, 1, 1, 1, 1
  -- The Blizzard window, else the theme's own nine-slice layout (Dialog, tooltip border), else a backdrop.
  local window = d.window or f.layout
  local titleBar = false
  if window then
    local ok, nine = pcall(CreateFrame, "Frame", nil, pv, "NineSlicePanelTemplate")
    if ok and nine and pcall(NineSliceUtil.ApplyLayoutByName, nine, window) then
      nine:SetAllPoints()
      if nine.Center then nine.Center:Hide() end
      -- Scaled down, snapped pieces round differently and drift apart; draw them unsnapped (as Questie does).
      for _, region in ipairs({ nine:GetRegions() }) do
        if region.SetSnapToPixelGrid then
          region:SetSnapToPixelGrid(false)
          region:SetTexelSnappingBias(0)
        end
      end
      local g = Theme.WINDOWS[window]
      l, t, r, b = g.l, g.t, g.r, g.b
      titleBar = g.titleBar == true
    else
      window = nil
    end
  end
  if not window then
    local i = f.pixel and 1 or f.inset
    l, t, r, b = i, i, i, i
    if f.pixel then
      pv:SetBackdrop({ bgFile = ns.Media.WHITE, edgeFile = ns.Media.WHITE, edgeSize = 1, insets = { left = 1, right = 1, top = 1, bottom = 1 } })
    else
      pv:SetBackdrop({ bgFile = f.bgFile, edgeFile = f.edgeFile, edgeSize = f.edgeSize, tile = f.tile, tileSize = f.tileSize,
        insets = { left = i, right = i, top = i, bottom = i } })
    end
    if f.tintBg then pv:SetBackdropColor(rgb(d.hex("surface1"), 0.96)) else pv:SetBackdropColor(1, 1, 1, 1) end
    if f.tintBorder then pv:SetBackdropBorderColor(rgb(d.hex("borderSubtle"))) else pv:SetBackdropBorderColor(1, 1, 1, 1) end
  end
  local inner = { l = l, t = t, r = r, b = b }
  local function inside(tex)
    tex:SetPoint("TOPLEFT", pv, "TOPLEFT", inner.l, -inner.t)
    tex:SetPoint("BOTTOMRIGHT", pv, "BOTTOMRIGHT", -inner.r, inner.b)
  end
  local art = pv:CreateTexture(nil, "BACKGROUND", nil, 7)
  inside(art)
  local hasArt = d.art and ns.Media:ApplyArt(art, d.art) or false
  art:SetShown(hasArt)
  if hasArt and not window then pv:SetBackdropColor(0, 0, 0, 0) end
  if window and not hasArt then
    local fill = pv:CreateTexture(nil, "BACKGROUND", nil, 6)
    inside(fill)
    if f.tintBg or f.bgFile == ns.Media.WHITE then
      fill:SetColorTexture(rgb(d.hex("surface1"), 0.96))
    else
      fill:SetTexture(f.bgFile, "REPEAT", "REPEAT")
      fill:SetHorizTile(true)
      fill:SetVertTile(true)
    end
  end

  -- Title: centered in a Blizzard window's title bar, else in the theme's header strip.
  local title = pv:CreateFontString(nil, "OVERLAY")
  previewFont(title, d.titleFace, d.titleSize + 2)
  title:SetTextColor(rgb(d.hex("title")))
  title:SetText(name)
  local top = inner.t
  if titleBar then
    title:SetPoint("TOP", pv, "TOP", 0, -3)
  else
    local headH = 30
    if d.chrome.header then
      local strip = pv:CreateTexture(nil, "BORDER")
      strip:SetPoint("TOPLEFT", inner.l, -inner.t)
      strip:SetPoint("TOPRIGHT", -inner.r, -inner.t)
      strip:SetHeight(headH)
      strip:SetColorTexture(rgb(d.hex("surface2")))
    end
    local x = inner.l + 12
    if d.chrome.gem then
      local gem = pv:CreateTexture(nil, "ARTWORK")
      gem:SetSize(9, 9)
      gem:SetRotation(math.rad(45))
      gem:SetColorTexture(rgb(d.hex("accent")))
      gem:SetPoint("LEFT", pv, "TOPLEFT", x, -(inner.t + headH / 2))
      x = x + 18
    end
    title:SetPoint("LEFT", pv, "TOPLEFT", x, -(inner.t + headH / 2))
    top = inner.t + headH
  end

  -- Sample content: a line of text, a button and a bar.
  local text = pv:CreateFontString(nil, "OVERLAY")
  previewFont(text, d.bodyFace, 15)
  text:SetTextColor(rgb(d.hex("text")))
  text:SetText("Rested  ·  Level 42")
  text:SetPoint("TOPLEFT", pv, "TOPLEFT", inner.l + 14, -(top + 14))
  local sub = pv:CreateFontString(nil, "OVERLAY")
  previewFont(sub, d.bodyFace, 13)
  sub:SetTextColor(rgb(d.hex("text2")))
  sub:SetText("Sample text in this theme")
  sub:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -5)

  local button = pv:CreateTexture(nil, "ARTWORK")
  button:SetColorTexture(rgb(d.hex("accent")))
  button:SetSize(92, 26)
  button:SetPoint("BOTTOMLEFT", pv, "BOTTOMLEFT", inner.l + 14, inner.b + 14)
  local label = pv:CreateFontString(nil, "OVERLAY")
  previewFont(label, d.bodyFace, 13)
  label:SetTextColor(rgb(d.hex("textInverse")))
  label:SetText("Button")
  label:SetPoint("CENTER", button, "CENTER", 0, 0)

  local track = pv:CreateTexture(nil, "ARTWORK")
  track:SetColorTexture(rgb(d.hex("surface0"), 0.9))
  track:SetHeight(12)
  track:SetPoint("LEFT", button, "RIGHT", 14, 0)
  track:SetPoint("RIGHT", pv, "RIGHT", -(inner.r + 14), 0)
  local bar = pv:CreateTexture(nil, "OVERLAY")
  bar:SetTexture(d.statusbar)
  bar:SetVertexColor(rgb(d.hex("accent")))
  bar:SetPoint("TOPLEFT", track, "TOPLEFT")
  bar:SetPoint("BOTTOMLEFT", track, "BOTTOMLEFT")
  C_Timer.After(0, function() bar:SetWidth(math.max(1, track:GetWidth() * 0.62)) end)

  -- Name and one-line description under the preview (in the current theme's own text style).
  local nameText = W.Text(c, "body", "text")
  nameText:SetPoint("BOTTOMLEFT", 8, 20)
  nameText:SetPoint("RIGHT", -24, 0)
  nameText:SetJustifyH("LEFT")
  nameText:SetText(name)
  local blurb = W.Text(c, "small", "textMuted")
  blurb:SetPoint("BOTTOMLEFT", 8, 6)
  blurb:SetPoint("RIGHT", -8, 0)
  blurb:SetJustifyH("LEFT")
  blurb:SetText(d.blurb)
  local check = c:CreateTexture(nil, "OVERLAY")
  check:SetTexture(ns.Media.ICON_OK)
  check:SetSize(16, 16)
  check:SetPoint("BOTTOMRIGHT", -6, 18)
  c.check = check

  function c:SetSelected(on)
    self.check:SetShown(on)
    if on then
      W.Backdrop(self, "accentMuted", "accent", nil, "flat")
    else
      W.Backdrop(self, "surface0", "borderSubtle", 0.4, "flat")
    end
  end
  c:SetScript("OnClick", function() if onPick then onPick(name) end end)
  W.Tip(c, name, d.blurb)
  c:SetSelected(false)
  return c
end

-- Switches the theme with an Undo toast (the gallery and the first-run prompt). Returns false when it is the one in use.
function Manager:PickTheme(name)
  local before = Theme:Name()
  if name == before then return false end
  Theme:SetUI("theme", name)
  local sub
  if Theme:ControlsWanted() ~= Theme:Controls() then
    sub = "Its " .. (Theme:ControlsWanted() == "blizzard" and "Blizzard" or "Keystone") .. " controls appear after a reload"
  end
  Feedback:Toast({ text = "Theme: " .. name, sub = sub, kind = "success", action = { label = "Undo", fn = function()
    Theme:SetUI("theme", before)
    Manager:Refresh()
  end } })
  Manager:Refresh()
  return true
end

function Manager:ThemeGallery(parent)
  local g = CreateFrame("Frame", nil, parent)
  g.cards = {}
  local function pick(name) Manager:PickTheme(name) end
  -- One card per theme, made the first time the theme is in the list (a plugin may register one after the
  -- gallery was built) and kept; the cards are placed in gallery order again whenever the list changed.
  local byName, shown = {}, {}
  local function sync()
    local names = Theme:Gallery()
    local same = #names == #shown
    for i = 1, #names do if names[i] ~= shown[i] then same = false end end
    if same then return end
    for _, card in pairs(byName) do card:Hide() end
    wipe(g.cards)
    for i, name in ipairs(names) do
      local card = byName[name] or Manager:ThemeCard(g, name, pick)
      byName[name] = card
      local col, row = (i - 1) % CARD_COLS, math.floor((i - 1) / CARD_COLS)
      card:ClearAllPoints()
      card:SetPoint("TOPLEFT", col * (CARD_W + CARD_GAP), -row * (CARD_H + CARD_GAP))
      card:Show()
      g.cards[#g.cards + 1] = card
    end
    shown = names
    local rows = math.ceil(#g.cards / CARD_COLS)
    g:SetSize(CARD_COLS * CARD_W + (CARD_COLS - 1) * CARD_GAP, rows * CARD_H + math.max(0, rows - 1) * CARD_GAP)
  end
  sync()
  function g:Refresh()
    sync()
    local current = Theme:Name()
    for _, card in ipairs(self.cards) do card:SetSelected(card.themeName == current) end
  end
  return g
end

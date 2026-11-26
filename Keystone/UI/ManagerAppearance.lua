-- Keystone window: the Appearance page (theme, feedback, profile and layout, the Advanced section)
-- and profile switching.
local _, ns = ...
local Manager = ns.Manager
local Util, Theme, W, Storage, Feedback =
  ns.Util, ns.Theme, ns.Widgets, ns.Storage, ns.Feedback

-- Appearance page ----------------------------------------------------------------------------------------------
-- Everyday choices on top (theme gallery, accent, size, feedback, profile); the rest under a collapsed
-- Advanced section (controls, window frame, panel art, opacity, textures, font).
local ADVANCED_DEFAULT_ALPHA = 0.94

-- A slider fires for every step while it is dragged, and each theme change restyles every widget and plugin
-- binding. Apply at most once a frame, with the latest value (so the value it stops at is always applied).
local pendingUI
local function setUISoon(key, value)
  local first = pendingUI == nil
  pendingUI = pendingUI or {}
  pendingUI[key] = value
  if not first then return end
  C_Timer.After(0, function()
    local values = pendingUI
    pendingUI = nil
    for k, v in pairs(values) do Theme:UI()[k] = v end
    Theme:Changed()
  end)
end

-- How many advanced settings differ from their defaults (shown on the collapsed header).
function Manager.AdvancedChanges(ui)
  local n = 0
  for _, key in ipairs({ "controls", "window", "panelBackground", "panelBorder", "statusbar", "font", "textStyle" }) do
    if ui[key] ~= nil and ui[key] ~= "" then n = n + 1 end
  end
  if ui.panelArt ~= nil then n = n + 1 end
  if ui.alpha and math.abs(ui.alpha - ADVANCED_DEFAULT_ALPHA) > 0.001 then n = n + 1 end
  return n
end

function Manager:CreateAppearancePage()
  local page = CreateFrame("Frame", nil, self.content)
  page:SetAllPoints()
  local scroll = W.Scroll(page)
  scroll:SetAllPoints()
  local host = scroll.content
  local ui = function() return Theme:UI() end

  -- A column of rows and section headers inside a frame, top to bottom. Items are placed by col.layout(), again
  -- whenever the page refreshes: row heights follow the density, and a block's height may change (the gallery
  -- when a theme is registered later). col.y is the column's height after the last layout.
  local function column(frame)
    local col = { y = 0, items = {} }
    function col.row(labelText, build)
      local r = CreateFrame("Frame", nil, frame)
      r:SetPoint("RIGHT", frame, "RIGHT", -12, 0)
      local label = W.Text(r, "body", "text2")
      label:SetPoint("LEFT", 0, 0)
      label:SetText(labelText)
      r.control = build(r)
      r.control:SetPoint("LEFT", 180, 0)
      col.items[#col.items + 1] = { frame = r, kind = "row" }
      return r
    end
    function col.section(text)
      local h = W.Section(frame, text)
      h:SetPoint("RIGHT", frame, "RIGHT", -12, 0)
      col.items[#col.items + 1] = { frame = h, kind = "section" }
      return h
    end
    -- height: a number, or a function returning it.
    function col.block(f, height)
      col.items[#col.items + 1] = { frame = f, kind = "block", height = height }
    end
    -- Rows are a row tall with a gap above and below; a section header (26 px) has a gap above it and below it.
    function col.layout()
      local y, rowH, gap = 0, Theme:M("row"), Theme:M("gap")
      for _, it in ipairs(col.items) do
        local f = it.frame
        if it.kind == "row" then
          f:SetPoint("TOPLEFT", 0, -y)
          f:SetHeight(rowH + gap)
          y = y + rowH + 2 * gap
        elseif it.kind == "section" then
          local above = y > 0 and gap or 0
          f:SetPoint("TOPLEFT", 0, -(y + above))
          y = y + above + 26 + gap
        else
          f:SetPoint("TOPLEFT", 0, -y)
          y = y + (type(it.height) == "function" and it.height() or it.height)
        end
      end
      col.y = y
      return y
    end
    return col
  end
  local main = column(host)

  -- Theme: the gallery, then accent and size.
  main.section("Theme")
  local gallery = self:ThemeGallery(host)
  main.block(gallery, function() return gallery:GetHeight() + 14 end)

  local accentRow = main.row("Accent", function(r)
    return W.Segmented(r, { { value = "theme", text = "Theme" }, { value = "class", text = "Class color" }, { value = "custom", text = "Custom" } },
      function(v) Theme:SetUI("accentMode", v) end)
  end)
  local swatch = W.ColorSwatch(accentRow, function(hex)
    ui().accent = hex
    ui().accentMode = "custom"
    Theme:Changed()
    accentRow.control:SetValue("custom")
  end)
  swatch:SetPoint("LEFT", accentRow.control, "RIGHT", 10, 0)
  local densityRow = main.row("Density", function(r)
    return W.Segmented(r, { { value = "comfortable", text = "Comfortable" }, { value = "compact", text = "Compact" } },
      function(v) Theme:SetUI("density", v) end)
  end)
  local scaleRow = main.row("Font scale", function(r)
    local s = W.Slider(r, 0.8, 1.4, 0.05, function(v) setUISoon("fontScale", v) end)
    s:SetWidth(200)
    return s
  end)

  main.section("Feedback and accessibility")
  local intensityRow = main.row("Feedback", function(r)
    return W.Segmented(r, { { value = "off", text = "Off" }, { value = "subtle", text = "Subtle" }, { value = "normal", text = "Normal" }, { value = "expressive", text = "Expressive" } },
      function(v)
        Theme:SetUI("intensity", v)
        Feedback:Toast({ text = "Feedback intensity: " .. v, kind = "info", priority = "low" })
      end)
  end)
  local toggles = {}
  for _, def in ipairs({
    { key = "reducedMotion", label = "Reduced motion" },
    { key = "sound", label = "Sounds (SFX channel, muted in combat)" },
    { key = "colorblind", label = "Colorblind-safe status colors" },
  }) do
    toggles[def.key] = main.row(def.label, function(r)
      return W.Toggle(r, function(v) Theme:SetUI(def.key, v) end)
    end)
  end

  main.section("Profile and layout")
  local profileRow = main.row("Profile", function(r)
    return W.Dropdown(r, function()
      local items = {}
      for _, name in ipairs(Storage:ListProfiles()) do items[#items + 1] = { value = name, text = name } end
      return items
    end, function(v) Manager:SwitchProfile(v, false) end)
  end)
  profileRow.control:SetWidth(160)
  -- Enter only: clicking away from a half-typed name must not create a profile and ask to reload.
  local newBox = W.EditBox(profileRow, { commitOnEnter = true, onCommit = function(text)
    text = Util.Trim(text)
    if text ~= "" then Manager:SwitchProfile(text, true) end
  end })
  newBox:SetWidth(140)
  newBox:SetPoint("LEFT", profileRow.control, "RIGHT", 10, 0)
  W.Tip(newBox, "New profile", "Type a name and press Enter to copy the current profile.")
  -- Profiles that can go: not the one in use, not Default (Storage:DeleteProfile refuses both). Picking one asks
  -- first; the dropdown shows no choice again afterwards.
  local deleteRow = main.row("Delete profile", function(r)
    local d
    d = W.Dropdown(r, function()
      local items = {}
      for _, name in ipairs(Storage:ListProfiles()) do
        if name ~= Storage.profileName and name ~= "Default" then items[#items + 1] = { value = name, text = name } end
      end
      if #items == 0 then items[1] = { value = nil, text = "(no other profiles)" } end
      return items
    end, function(v)
      -- Cleared on the next frame: Blizzard's dropdown is still answering the pick in this one.
      C_Timer.After(0, function() d:SetValue(nil) end)
      if v then Manager:ConfirmDeleteProfile(v) end
    end)
    return d
  end)
  deleteRow.control:SetWidth(160)
  W.Tip(deleteRow.control, "Delete profile", "Removes a profile other than the one in use. Characters on it go back to Default.")
  -- The whole profile in use back to its defaults (UI/Reset.lua): asks first, then offers Undo. Muted while there is
  -- nothing to reset.
  local resetRow = main.row("Reset profile", function(r)
    return W.Button(r, "Reset everything", "danger", function() Manager:ConfirmResetEverything() end)
  end)
  W.Tip(resetRow.control, "Reset everything",
    "Every plugin's settings, panel places and sizes, element styles, the theme and every Appearance choice on this profile go back to their defaults. Asks first; Undo after.")

  local presetRow = main.row("Layout preset", function(r)
    return W.Dropdown(r, function()
      local items = {}
      for _, name in ipairs(ns.Layout:ListPresets()) do items[#items + 1] = { value = name, text = name } end
      if #items == 0 then items[1] = { value = nil, text = "(none saved yet)" } end
      return items
    end, function(v)
      if not v then return end
      local ok, err = ns.Layout:LoadPreset(v)
      if not ok then Feedback:Toast({ text = "Preset not loaded", sub = err, kind = "warning" }) end
    end)
  end)
  presetRow.control:SetWidth(160)
  local presetBox = W.EditBox(presetRow, { onCommit = function(text, box)
    if Util.Trim(text) == "" then return end
    local ok, err = ns.Layout:SavePreset(text)
    box:SetInvalid(not ok)
    if ok then
      box:SetText("")
      presetRow.control:SetValue(Util.Trim(text))
    else
      Feedback:Toast({ text = "Preset not saved", sub = err, kind = "warning" })
    end
  end })
  presetBox:SetWidth(140)
  presetBox:SetPoint("LEFT", presetRow.control, "RIGHT", 10, 0)
  W.Tip(presetBox, "Save layout preset", "Type a name and press Enter to save the current panel positions.")
  local presetDelete = W.Button(presetRow, "Delete", "ghost", function()
    local name = presetRow.control:GetValue()
    if name and ns.Layout:DeletePreset(name) then presetRow.control:SetValue(nil) end
  end)
  presetDelete:SetPoint("LEFT", presetBox, "RIGHT", 6, 0)

  local buttons = CreateFrame("Frame", nil, host)
  buttons:SetSize(600, 30)
  main.block(buttons, 44)
  local mover = W.Button(buttons, "Mover mode", "default", function()
    Manager.frame:Hide()
    ns.Layout:SetMoverMode(true)
  end)
  mover:SetPoint("LEFT")
  local test = W.Button(buttons, "Test feedback", "default", function(b)
    Feedback:Toast({ text = "This is a toast", sub = "With an Undo action", kind = "success", action = { label = "Undo", fn = function() end } })
    Feedback:Attention(Manager.frame, "manager-test")
    Feedback:Delta(b, math.random(100, 900), " XP")
  end)
  test:SetPoint("LEFT", mover, "RIGHT", 8, 0)
  local share = W.Button(buttons, "Import / export", "default", function() Manager:ShowShare("export") end)
  share:SetPoint("LEFT", test, "RIGHT", 8, 0)

  -- Advanced (collapsed by default; remembered per account) ---------------------------------------------
  local expander = W.Expander(host, "Advanced", function(open)
    Storage.db.global.appearanceAdvanced = open or nil
    page.Refresh()
  end)
  expander:SetPoint("RIGHT", host, "RIGHT", -12, 0)
  main.block(expander, 34)

  -- Placed below the main column by page.Refresh, once the column has been laid out.
  local adv = CreateFrame("Frame", nil, host)
  adv:SetPoint("RIGHT", host, "RIGHT")
  local a = column(adv)

  local controlsRow = a.row("Controls", function(parent)
    return W.Segmented(parent, { { value = "theme", text = "Theme default" }, { value = "blizzard", text = "Blizzard" }, { value = "keystone", text = "Keystone" } },
      function(v)
        Theme:UI().controls = v ~= "theme" and v or nil
        if Theme:ControlsWanted() ~= Theme:Controls() then
          Feedback:Toast({ text = "Controls change after a reload", sub = "Checkboxes, dropdowns and sliders are built once per session",
            kind = "info", action = { label = "Reload", fn = function() ReloadUI() end } })
        end
        page.Refresh()
      end)
  end)
  local windowRow = a.row("Window frame", function(parent)
    return W.Segmented(parent, { { value = "theme", text = "Theme default" }, { value = "blizzard", text = "Blizzard window" }, { value = "plain", text = "Plain" } },
      function(v) Theme:SetUI("window", v ~= "theme" and v or nil) page.Refresh() end)
  end)
  W.Tip(windowRow.control, "Window frame", "Blizzard window: the game's own frame with title bar and close button, as the options and profession windows have. Plain: the theme's own border.")
  local artRow = a.row("Panel art", function(parent)
    return W.Button(parent, "Choose...", "default", function() ns.ArtBrowser:Show() end)
  end)
  local artName = W.Text(artRow, "body", "text2")
  artName:SetPoint("LEFT", artRow.control, "RIGHT", 10, 0)
  local alphaRow = a.row("Panel opacity", function(r)
    local s = W.Slider(r, 0.6, 1, 0.01, function(v) setUISoon("alpha", v) end)
    s:SetWidth(200)
    return s
  end)
  -- Texture and font overrides: "" = the theme's own choice.
  local mediaRows = {}
  for _, def in ipairs({
    { key = "panelBackground", label = "Panel background", mediatype = "background" },
    { key = "panelBorder", label = "Panel border", mediatype = "border" },
    { key = "statusbar", label = "Bar texture", mediatype = "statusbar" },
    { key = "font", label = "Font", mediatype = "font" },
  }) do
    local r = a.row(def.label, function(parent)
      return W.Dropdown(parent, function()
        local items = { { value = "", text = "Theme default" } }
        for _, name in ipairs(ns.Media:List(def.mediatype)) do items[#items + 1] = { value = name, text = name } end
        return items
      end, function(v) Theme:SetUI(def.key, v ~= "" and v or nil) page.Refresh() end)
    end)
    r.control:SetWidth(240)
    mediaRows[def.key] = r
  end
  -- Text over the game: outline, shadow or both, for every element (unit frames can override it).
  local textStyleRow = a.row("Text style", function(parent)
    return W.Dropdown(parent, function()
      local items = { { value = "", text = "Theme default" } }
      for _, it in ipairs(Theme.TEXT_STYLE_LIST) do items[#items + 1] = it end
      return items
    end, function(v) Theme:SetUI("textStyle", v ~= "" and v or nil) page.Refresh() end)
  end)
  textStyleRow.control:SetWidth(240)
  local resetAdvanced = W.Button(adv, "Reset advanced to theme", "ghost", function()
    local saved = {}
    for _, key in ipairs({ "controls", "window", "panelArt", "panelBackground", "panelBorder", "statusbar", "font", "alpha", "textStyle" }) do
      saved[key] = ui()[key]
      ui()[key] = nil
    end
    ui().alpha = ADVANCED_DEFAULT_ALPHA
    Theme:Changed()
    page.Refresh()
    Feedback:Toast({ text = "Advanced settings reset to the theme", kind = "success", action = { label = "Undo", fn = function()
      for key, v in pairs(saved) do ui()[key] = v end
      Theme:Changed()
      page.Refresh()
    end } })
  end)
  a.block(resetAdvanced, 34)
  -- Every element's look and Advanced choices (made in the mover's style popover) back to Match theme: asks first,
  -- then offers Undo. Muted while no element has a style of its own.
  local resetElements = W.Button(adv, "Reset all element styles", "ghost", function() Manager:ConfirmResetElements() end)
  W.Tip(resetElements, "Reset all element styles", "Every element's look and Advanced choices go back to Match theme. Their settings stay.")
  a.block(resetElements, 34)

  -- A slider the player is dragging keeps its thumb: the refresh a theme change brings would set it back to the
  -- value applied a frame ago.
  local function showValue(slider, v)
    if slider.IsDraggingThumb and slider:IsDraggingThumb() then return end
    slider:SetValue(v)
  end

  function page.Refresh()
    -- The gallery first: a theme registered since the last refresh adds a card and changes its height.
    gallery:Refresh()
    local baseHeight = main.layout()
    adv:SetPoint("TOPLEFT", 0, -baseHeight)
    local advHeight = a.layout()
    adv:SetHeight(advHeight)
    local open = Storage.db.global.appearanceAdvanced == true
    expander:SetExpanded(open)
    adv:SetShown(open)
    local changed = Manager.AdvancedChanges(ui())
    expander:SetHint(changed > 0 and (changed .. " changed") or "")
    scroll:SetContentHeight(baseHeight + (open and advHeight or 0) + 10)

    accentRow.control:SetValue(ui().accentMode)
    swatch:SetValue(ui().accent)
    densityRow.control:SetValue(ui().density)
    showValue(scaleRow.control, ui().fontScale or 1)
    intensityRow.control:SetValue(ui().intensity)
    for key, r in pairs(toggles) do r.control:SetValue(ui()[key]) end
    profileRow.control:SetValue(Storage.profileName)
    deleteRow.control:SetValue(nil)
    resetRow.control:SetEnabled(ns.Reset:Counts().total > 0)
    local current = presetRow.control:GetValue()
    presetRow.control:SetValue(current and Storage.profile.layoutPresets[current] and current or nil)

    controlsRow.control:SetValue(ui().controls or "theme")
    windowRow.control:SetValue(ui().window or "theme")
    local art = ui().panelArt
    if art == false then artName:SetText("none")
    elseif type(art) == "table" then artName:SetText(ns.ArtBrowser.LabelFor(art) .. (ns.Media:ArtAvailable(art) and "" or "  (not on this client: theme default used)"))
    else
      local themeArt = Theme:PanelArt()
      artName:SetText("theme default" .. (themeArt and (": " .. ns.ArtBrowser.LabelFor(themeArt)) or " (none)"))
    end
    showValue(alphaRow.control, ui().alpha or ADVANCED_DEFAULT_ALPHA)
    for key, r in pairs(mediaRows) do r.control:SetValue(ui()[key] or "") end
    textStyleRow.control:SetValue(ui().textStyle or "")
    resetElements:SetEnabled(next(Storage.profile.elements) ~= nil)
  end
  return page
end

-- The Appearance page shows the stored choices again (after a reset, an Undo, a profile change), if it was built.
function Manager:RefreshAppearance()
  local appearance = self.pages and self.pages.appearance
  if appearance and appearance.Refresh then appearance.Refresh() end
end

-- Reset everything (UI/Reset.lua): the whole profile in use back to its defaults, after the player confirms; Undo
-- puts it back. The same confirmation for the Appearance page's button and /ks reset. In combat, secure panels
-- (unit frames) move when combat ends.
function Manager:ConfirmResetEverything()
  local Reset = ns.Reset
  local counts = Reset:Counts()
  local name = Storage.profileName
  if counts.total == 0 then
    Feedback:Toast({ text = "Nothing to reset", sub = "Profile " .. name .. " has its defaults", kind = "info" })
    return
  end
  local what = Reset.Describe(counts)
  self:Confirm(("Reset everything on profile %s?\n\nEvery plugin's settings (this profile's and this character's own), panel places and sizes, element styles, the theme and every Appearance choice go back to their defaults. Changed now: %s.\n\nWhich plugins are on, layout presets and settings marked ALL PROFILES stay."):format(name, what),
    RESET, function()
      local snap = Reset:Everything()
      -- Controls (Blizzard's or Keystone's) are built once a session: a reset that changes them shows after a reload.
      local reload = Theme:ControlsWanted() ~= Theme:Controls()
      Feedback:Toast({
        text = "Profile " .. name .. " reset to defaults",
        sub = what .. " back to default" .. (reload and "; controls change after a reload" or ""),
        kind = "info",
        action = { label = "Undo", fn = function()
          Reset:Undo(snap)
          Manager:RefreshAppearance()
        end },
      })
      Manager:RefreshAppearance()
    end)
end

-- Every element back to Match theme (UI/Elements.lua), after the player confirms; Undo puts the styles back.
function Manager:ConfirmResetElements()
  local n = Util.Count(Storage.profile.elements)
  if n == 0 then return end
  self:Confirm(("Reset the style of %d element%s?\n\nTheir looks and Advanced choices go back to Match theme. Their settings stay.")
    :format(n, n == 1 and "" or "s"),
    RESET, function()
      if InCombatLockdown() then return end
      local saved = ns.Elements:ResetAll()
      Feedback:Toast({ text = "Element styles reset to the theme", kind = "success", action = { label = "Undo", fn = function()
        if InCombatLockdown() then return end
        ns.Elements:RestoreAll(saved)
        Manager:RefreshAppearance()
      end } })
      Manager:RefreshAppearance()
    end)
end

-- Deletes a profile other than the one in use, after the player confirms (Storage:DeleteProfile moves the
-- characters on it to Default).
function Manager:ConfirmDeleteProfile(name)
  self:Confirm(("Delete profile %s?\n\nCharacters using it go back to Default. This can't be undone."):format(name),
    DELETE, function()
      if Storage:DeleteProfile(name) then
        Feedback:Toast({ text = "Deleted profile " .. name, kind = "info" })
      else
        Feedback:Toast({ text = "Profile not deleted", sub = "The profile in use and Default can't be deleted", kind = "warning" })
      end
      Manager:RefreshAppearance()
    end)
end

function Manager:SwitchProfile(name, copy)
  if Storage:SetProfile(name, copy) then
    StaticPopupDialogs.KEYSTONE_RELOAD = StaticPopupDialogs.KEYSTONE_RELOAD or {
      text = "Keystone: switch profile now? The UI will reload.",
      button1 = ACCEPT, button2 = CANCEL, timeout = 0, whileDead = true, hideOnEscape = true,
      OnAccept = function() ReloadUI() end,
      -- Cancel, Escape or timeout: keep the profile in use (SetProfile with it restores the stored choice).
      OnCancel = function()
        Storage:SetProfile(Storage.profileName)
        Manager:RefreshAppearance()
      end,
    }
    StaticPopup_Show("KEYSTONE_RELOAD")
  end
end

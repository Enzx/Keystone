-- Keystone window: the Appearance page (theme, feedback, profile and layout, the Advanced section)
-- and profile switching.
local _, ns = ...
local Manager = ns.Manager
local Util, Theme, W, Storage, Feedback =
  ns.Util, ns.Theme, ns.Widgets, ns.Storage, ns.Feedback

-- Appearance page ----------------------------------------------------------------------------------------------
-- Everyday choices on top (theme gallery, accent, size, feedback, profile); the rest under a collapsed
-- Advanced section (controls, window frame, opacity, panel art, textures, font and text style). Every Appearance
-- choice is an option declared once (Theme.UI_OPTIONS) and drawn by the option page (OptionsGen:List over the
-- profile's ui table, page id "keystone.appearance"), so its rows have a note and a Reset as every other setting's.
local APPEARANCE_PAGE = "keystone.appearance"
local THEME_KEYS = { "accentMode", "accent", "density", "fontScale" }
local FEEDBACK_KEYS = { "intensity", "reducedMotion", "sound", "colorblind" }
local ACCESS_KEYS = { "minimapButton" }
local ADVANCED_KEYS = { "controls", "window", "alpha", "panelArt", "panelBackground", "panelBorder", "statusbar", "font",
  "textStyle" }
-- Choices whose first value, "Theme default", is stored as nothing.
local EMPTY_IS_UNSET = { controls = true, window = true, textStyle = true }

local function options(keys)
  local out = {}
  for _, key in ipairs(keys) do out[#out + 1] = Theme.UIOption(key) end
  return out
end
local function ui() return Theme:UI() end
local function defaults() return Storage.PROFILE_DEFAULTS.ui end

-- Whether an Appearance choice holds its default (the profile's default, or nothing: the theme's).
local function isDefault(key, v)
  if v == nil or v == "" then return true end
  if key == "panelArt" and type(v) ~= "string" then return true end -- anything but a texture value: the theme's
  local d = defaults()[key]
  if type(v) == "number" and type(d) == "number" then return math.abs(v - d) < 0.0001 end
  return d ~= nil and v == d
end

-- How many advanced settings differ from their defaults (shown on the collapsed header).
function Manager.AdvancedChanges(values)
  local n = 0
  for _, key in ipairs(ADVANCED_KEYS) do
    if not isDefault(key, values[key]) then n = n + 1 end
  end
  return n
end

-- Stores one Appearance choice (value nil: its default) and draws everything again. The page's sliders hand over at
-- most one value a frame (OptionsGen), so a drag restyles once a frame with the latest value.
local function setUI(key, value)
  if value == "" then value = nil end
  if key == "panelArt" then return ns.ArtBrowser:SetPanelArt(value) end
  if value == nil then value = defaults()[key] end
  ui()[key] = value
  if key == "controls" and Theme:ControlsWanted() ~= Theme:Controls() then
    Feedback:Toast({ text = "Controls change after a reload", sub = "Checkboxes, dropdowns and sliders are built once per session",
      kind = "info", action = { label = "Reload", fn = function() ReloadUI() end } })
  end
  Theme:Changed()
  if key == "intensity" then
    Feedback:Toast({ text = "Feedback intensity: " .. tostring(value), kind = "info", priority = "low" })
  end
  return true
end

-- The rows' store: the profile's ui table.
local uiStore = {
  Get = function(key)
    local v = ui()[key]
    if key == "panelArt" then return type(v) == "string" and v or nil end
    if v == nil and EMPTY_IS_UNSET[key] then return "" end
    if v == nil then return defaults()[key] end
    return v
  end,
  Set = setUI,
  IsInherited = function(key) return isDefault(key, ui()[key]) end,
  InheritLabel = function(opt)
    if opt.key == "panelArt" then
      local themeArt = Theme:ThemeArt()
      return "theme default" .. (themeArt and (": " .. ns.ArtBrowser.LabelFor(themeArt)) or " (none)")
    end
    if defaults()[opt.key] ~= nil then return "default" end
    return "theme default"
  end,
  -- The choices' dependencies, over these values (the accent color is the Custom accent's).
  IsDisabled = function(opt)
    local req = opt.requires
    if type(req) == "table" and req.key and req.is ~= nil then
      local v = ui()[req.key]
      if v == nil then v = defaults()[req.key] end
      if v ~= req.is then return true, req.reason end
    end
    return false
  end,
  Note = function(opt)
    local spec = opt.key == "panelArt" and Theme.PanelArtSpec(ui().panelArt)
    if type(spec) == "table" and not ns.Media:ArtAvailable(spec) then return "not on this client: the theme's is used" end
    return nil
  end,
}

-- Everything under Advanced back to the theme's, with an Undo toast.
local function resetAdvanced()
  local saved = {}
  for _, key in ipairs(ADVANCED_KEYS) do
    saved[key] = ui()[key]
    ui()[key] = defaults()[key]
  end
  Theme:Changed()
  Manager:RefreshAppearance()
  Feedback:Toast({ text = "Advanced settings reset to the theme", kind = "success", action = { label = "Undo", fn = function()
    for _, key in ipairs(ADVANCED_KEYS) do ui()[key] = saved[key] end
    Theme:Changed()
    Manager:RefreshAppearance()
  end } })
end

function Manager:CreateAppearancePage()
  local page = CreateFrame("Frame", nil, self.content)
  page:SetAllPoints()
  local scroll = W.Scroll(page)
  scroll:SetAllPoints()
  local host = scroll.content
  local CONTROL_X = ns.OptionsGen.CONTROL_X

  -- A column of rows, section headers and blocks inside a frame, top to bottom. Items are placed by col.layout(),
  -- again whenever the page refreshes: row heights follow the density, and a block's height may change (the
  -- gallery when a theme is registered later, an option page whose note wraps). col.y is the column's height after
  -- the last layout. Rows' controls start where the option pages' do (OptionsGen.CONTROL_X).
  local function column(frame)
    local col = { y = 0, items = {} }
    function col.row(labelText, build)
      local r = CreateFrame("Frame", nil, frame)
      r:SetPoint("RIGHT", frame, "RIGHT", -12, 0)
      local label = W.Text(r, "body", "text2")
      label:SetPoint("LEFT", 0, 0)
      label:SetText(labelText)
      r.control = build(r)
      r.control:SetPoint("LEFT", CONTROL_X, 0)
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
    -- An option page of Appearance choices, as a block that follows the page's height.
    function col.options(keys)
      local p = ns.OptionsGen:List(frame, APPEARANCE_PAGE, options(keys), uiStore)
      p:ClearAllPoints()
      p:SetPoint("RIGHT", frame, "RIGHT", -12, 0)
      col.block(p, function() return p:GetHeight() + Theme:M("gap") end)
      -- The page grows when a row's note wraps or an error shows: the column follows.
      p:HookScript("OnSizeChanged", function(_, _, h)
        if p.laidOut ~= h then
          p.laidOut = h
          if page:IsShown() then page.Refresh() end
        end
      end)
      col.pages = col.pages or {}
      col.pages[#col.pages + 1] = p
      return p
    end
    -- Rows are a row tall with a gap above and below; a section header has a gap above it and below it.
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
          y = y + above + W.SECTION_H + gap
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
  main.options(THEME_KEYS)

  main.section("Feedback and accessibility")
  main.options(FEEDBACK_KEYS)
  -- A toast, the attention pulse and a number rising, at the intensity picked just above.
  local testRow = CreateFrame("Frame", nil, host)
  testRow:SetSize(600, 30)
  main.block(testRow, 44)
  local test = W.Button(testRow, "Test feedback", "default", function(b)
    Feedback:Toast({ text = "This is a toast", sub = "With an Undo action", kind = "success", action = { label = "Undo", fn = function() end } })
    Feedback:Attention(Manager.frame, "manager-test")
    Feedback:Delta(b, math.random(100, 900), " XP")
  end)
  test:SetPoint("LEFT")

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
  W.Tip(newBox, "New profile", "type a name and press Enter to copy the current profile")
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
  W.Tip(deleteRow.control, "Delete profile", "removes a profile other than the one in use; characters on it go back to Default")
  -- The whole profile in use back to its defaults (UI/Reset.lua): asks first, then offers Undo. Muted while there is
  -- nothing to reset.
  local resetRow = main.row("Reset profile", function(r)
    return W.Button(r, "Reset everything", "danger", function() Manager:ConfirmResetEverything() end)
  end)
  W.Tip(resetRow.control, "Reset everything",
    "every plugin's settings, panel places and sizes, element styles, the theme and every Appearance choice on this profile go back to their defaults; asks first, Undo after")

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
  W.Tip(presetBox, "Save layout preset", "type a name and press Enter to save the current panel positions")
  local presetDelete = W.Button(presetRow, "Delete", "ghost", function()
    local name = presetRow.control:GetValue()
    if name and ns.Layout:DeletePreset(name) then presetRow.control:SetValue(nil) end
  end)
  presetDelete:SetPoint("LEFT", presetBox, "RIGHT", 6, 0)

  -- The ways into Keystone: its minimap button, then the mover and the import window.
  main.options(ACCESS_KEYS)
  local buttons = CreateFrame("Frame", nil, host)
  buttons:SetSize(600, 30)
  main.block(buttons, 44)
  local mover = W.Button(buttons, "Mover mode", "default", function()
    Manager.frame:Hide()
    ns.Layout:SetMoverMode(true)
  end)
  mover:SetPoint("LEFT")
  local share = W.Button(buttons, "Import / export", "default", function() Manager:ShowShare("export") end)
  share:SetPoint("LEFT", mover, "RIGHT", 8, 0)

  -- Advanced (collapsed by default; remembered per account) ---------------------------------------------
  local expander = W.Expander(host, "Advanced", function(open)
    Storage.db.global.appearanceAdvanced = open or nil
    page.Refresh()
  end)
  expander:SetPoint("RIGHT", host, "RIGHT", -12, 0)
  main.block(expander, W.SECTION_H + 8)

  -- Placed below the main column by page.Refresh, once the column has been laid out.
  local adv = CreateFrame("Frame", nil, host)
  adv:SetPoint("RIGHT", host, "RIGHT")
  local a = column(adv)
  -- Controls, window frame, panel opacity, panel art, textures, font and text style (nil: the theme's own).
  a.options(ADVANCED_KEYS)
  local resetAdvancedBtn = W.Button(adv, "Reset advanced to theme", "ghost", resetAdvanced)
  a.block(resetAdvancedBtn, W.SECTION_H + 8)
  -- Every element's look and Advanced choices (made in the mover's style popover) back to Match theme: asks first,
  -- then offers Undo. Muted while no element has a style of its own.
  local resetElements = W.Button(adv, "Reset all element styles", "ghost", function() Manager:ConfirmResetElements() end)
  W.Tip(resetElements, "Reset all element styles", "every element's look and Advanced choices go back to Match theme; their settings stay")
  a.block(resetElements, W.SECTION_H + 8)

  function page.Refresh()
    -- The gallery first: a theme registered since the last refresh adds a card and changes its height.
    gallery:Refresh()
    -- The option rows first: their height is part of the columns'.
    for _, p in ipairs(main.pages or {}) do p:Refresh() end
    for _, p in ipairs(a.pages or {}) do p:Refresh() end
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

    profileRow.control:SetValue(Storage.profileName)
    deleteRow.control:SetValue(nil)
    resetRow.control:SetEnabled(ns.Reset:Counts().total > 0)
    local current = presetRow.control:GetValue()
    presetRow.control:SetValue(current and Storage.profile.layoutPresets[current] and current or nil)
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

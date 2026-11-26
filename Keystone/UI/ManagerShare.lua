-- Keystone window: the import / export window.
local _, ns = ...
local Manager = ns.Manager
local Util, Theme, W, Storage =
  ns.Util, ns.Theme, ns.Widgets, ns.Storage

-- Import / export window ----------------------------------------------------------------------------------------------
local PREVIEW_LINES = 80

function Manager:CreateShare()
  local Share = ns.Share
  local p = W.Panel(UIParent, { name = "KeystoneShare", title = "Import / export", width = 720, height = 500, strata = "DIALOG", closable = true, movable = true })
  p:SetPoint("CENTER")
  p:Hide()
  tinsert(UISpecialFrames, "KeystoneShare")
  local body = p.body
  p.selected = {}

  local mode = W.Segmented(body, { { value = "export", text = "Export" }, { value = "import", text = "Import" } },
    function(v) p:SetMode(v) end)
  mode:SetPoint("TOPLEFT")

  -- Part toggles (left column)
  local partsLabel = W.SectionLabel(body, "Parts")
  p.toggles = {}
  local prev = partsLabel
  for _, part in ipairs(Share.PARTS) do
    local row = CreateFrame("Frame", nil, body)
    row:SetWidth(220)
    Theme:Style(row, function(o) o:SetHeight(Theme:M("row")) end)
    row:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, prev == partsLabel and -8 or -4)
    local t = W.Toggle(row, function(v)
      p.selected[part.id] = v or nil
      p:Update()
    end)
    t:SetPoint("LEFT")
    local label = W.Text(row, "body", "text2")
    label:SetPoint("LEFT", t, "RIGHT", 8, 0)
    label:SetPoint("RIGHT", row, "RIGHT")
    label:SetJustifyH("LEFT")
    label:SetText(part.label)
    row.toggle, row.label = t, label
    p.toggles[part.id] = row
    prev = row
  end

  -- String box (right, top)
  local boxHolder = CreateFrame("Frame", nil, body, "BackdropTemplate")
  W.Backdrop(boxHolder, "surface3", "borderStrong")
  boxHolder:SetPoint("RIGHT", body, "RIGHT")
  boxHolder:SetHeight(130)
  local sf = CreateFrame("ScrollFrame", nil, boxHolder, "UIPanelScrollFrameTemplate")
  sf:SetPoint("TOPLEFT", 6, -6)
  sf:SetPoint("BOTTOMRIGHT", -26, 6)
  local eb = CreateFrame("EditBox", nil, sf)
  eb:SetMultiLine(true)
  eb:SetAutoFocus(false)
  eb:SetMaxLetters(Share.LIMITS.input)
  eb:SetWidth(420)
  -- Font and color follow the theme, like the box behind it (ink on Parchment's light box).
  Theme:Style(eb, function(o)
    W.ApplyFont(o, "small")
    o:SetTextColor(Theme:C("text"))
  end)
  eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  eb:SetScript("OnTextChanged", function(_, user)
    if not user or p.mode ~= "import" then return end
    -- Paste arrives in one change; debounce anyway so typing doesn't decode on every key.
    p.parseToken = (p.parseToken or 0) + 1
    local token = p.parseToken
    C_Timer.After(0.2, function() if token == p.parseToken then p:Parse() end end)
  end)
  sf:SetScrollChild(eb)
  p.edit = eb

  local status = W.Text(body, "small", "text2")
  status:SetPoint("TOPLEFT", boxHolder, "BOTTOMLEFT", 0, -8)
  status:SetPoint("RIGHT", body, "RIGHT")
  status:SetJustifyH("LEFT")
  p.status = status

  -- Preview (right, bottom)
  local preview = W.Scroll(body)
  preview:SetPoint("TOPLEFT", status, "BOTTOMLEFT", 0, -8)
  -- Below the Export / Import row and above the button row: both a row tall in the density in effect.
  Theme:Style(preview, function(o)
    local rowH = Theme:M("row")
    partsLabel:SetPoint("TOPLEFT", 0, -(rowH + 16))
    boxHolder:SetPoint("TOPLEFT", 240, -(rowH + 16))
    o:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, rowH + 10)
  end)
  local previewText = W.Text(preview.content, "small", "text2")
  previewText:SetPoint("TOPLEFT")
  previewText:SetPoint("RIGHT", preview.content, "RIGHT", -8, 0)
  previewText:SetJustifyH("LEFT")
  previewText:SetJustifyV("TOP")
  previewText:SetWordWrap(true)

  local action = W.Button(body, "Create string", "primary", function() p:Run() end)
  action.minWidth = 130
  action:SetPoint("BOTTOMRIGHT")
  local close = W.Button(body, "Close", "ghost", function() p:Hide() end)
  close:SetPoint("RIGHT", action, "LEFT", -6, 0)
  p.action = action

  local function setStatus(text, token)
    status:SetText(text or "")
    W.SetTextColor(status, token or "text2")
  end

  local function setPreview(lines)
    previewText:SetText(table.concat(lines, "\n"))
    preview:SetContentHeight(previewText:GetStringHeight() + 12)
    preview:SetVerticalScroll(0)
  end

  function p:SetMode(m)
    self.mode = m
    mode:SetValue(m)
    self.result = nil
    wipe(self.selected)
    eb:SetText("")
    if m == "export" then
      action:SetLabel("Create string")
      for _, part in ipairs(Share.PARTS) do self.selected[part.id] = true end
      setStatus("Pick parts, then Create string and copy it with Ctrl+C.")
    else
      action:SetLabel("Import selected")
      setStatus("Paste a Keystone string (Ctrl+V). Nothing is changed until you press Import selected.")
      eb:SetFocus()
    end
    self:Update()
  end

  function p:Parse()
    local text = eb:GetText()
    if Util.Trim(text) == "" then
      self.result = nil
      setStatus("Paste a Keystone string (Ctrl+V).")
      self:Update()
      return
    end
    local result, err = Share:ReadString(text)
    self.result = result
    wipe(self.selected)
    if not result then
      setStatus("Can't read this: " .. tostring(err), "danger")
    else
      for _, id in ipairs(result.present) do self.selected[id] = true end
      local from = result.meta.keystone and (" from Keystone " .. result.meta.keystone) or ""
      local when = result.meta.created and (", made " .. date("%Y-%m-%d", result.meta.created)) or ""
      setStatus("Read " .. #result.present .. " part" .. (#result.present == 1 and "" or "s") .. from .. when .. ". Pick what to import.", "success")
    end
    self:Update()
  end

  function p:Update()
    local present = {}
    if self.mode == "import" and self.result then
      for _, id in ipairs(self.result.present) do present[id] = true end
    end
    local any = false
    for id, row in pairs(self.toggles) do
      local available = self.mode == "export" or present[id] or false
      row.toggle:SetEnabled(available)
      row.toggle:SetValue(available and self.selected[id])
      W.SetTextColor(row.label, available and "text2" or "textMuted")
      if available and self.selected[id] then any = true end
    end
    local lines = {}
    if self.mode == "export" then
      action:SetEnabled(any)
      lines[1] = "Exports contain settings and positions only - never character names or chat."
    else
      action:SetEnabled(self.result ~= nil and any)
      if self.result then
        local changes = Share.Diff(Storage.profile, self.result.parts, self.selected, Storage.PROFILE_DEFAULTS)
        lines[#lines + 1] = (#changes == 0 and "No changes for the selected parts." or (#changes .. " value" .. (#changes == 1 and "" or "s") .. " will change:"))
        for i, c in ipairs(changes) do
          if i > PREVIEW_LINES then
            lines[#lines + 1] = ("... and %d more"):format(#changes - PREVIEW_LINES)
            break
          end
          lines[#lines + 1] = (("  %s:  %s  ->  %s"):format(c.path, Share.FormatValue(c.old), Share.FormatValue(c.new)):gsub("|", "||"))
        end
        if #self.result.warnings > 0 then
          lines[#lines + 1] = ""
          lines[#lines + 1] = ("|cff%sSkipped (%d):|r"):format(Theme:Hex("warning"), #self.result.warnings)
          for i, w in ipairs(self.result.warnings) do
            if i > PREVIEW_LINES then break end
            lines[#lines + 1] = "  " .. (w:gsub("|", "||"))
          end
        end
      end
    end
    setPreview(lines)
  end

  function p:Run()
    if self.mode == "export" then
      local str, err = ns.Share:Export(self.selected)
      if not str then setStatus("Export failed: " .. tostring(err), "danger") return end
      eb:SetText(str)
      eb:HighlightText()
      eb:SetFocus()
      setStatus(("%d characters - press Ctrl+C to copy."):format(#str), "success")
    else
      if not self.result then return end
      local n, err = ns.Share:Import(self.result, self.selected)
      if not n then setStatus("Not imported: " .. tostring(err), "danger") return end
      self:Hide()
    end
  end

  self.share = p
  return p
end

function Manager:ShowShare(mode)
  local p = self.share or self:CreateShare()
  p:Show()
  p:Raise()
  p:SetMode(mode or "export")
end

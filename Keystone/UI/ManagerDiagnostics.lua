-- Keystone window: the Diagnostics page, its report and the copy box.
local _, ns = ...
local Manager = ns.Manager
local Util, Theme, W, Storage, Telemetry, Feedback =
  ns.Util, ns.Theme, ns.Widgets, ns.Storage, ns.Telemetry, ns.Feedback
local L = Manager.L

-- Diagnostics page --------------------------------------------------------------------------------------------------
function Manager:CreateDiagnosticsPage()
  local page = CreateFrame("Frame", nil, self.content)
  page:SetAllPoints()
  local bar = CreateFrame("Frame", nil, page)
  bar:SetPoint("TOPLEFT")
  bar:SetPoint("TOPRIGHT")
  local copy = W.Button(bar, "Copy report", "primary", function() Manager:ShowCopyBox(Telemetry:Report(Manager:ReportExtra())) end)
  copy:SetPoint("LEFT")
  local selftest = W.Button(bar, "Run self-test", "default", function() ns.Slash:Run("selftest") end)
  selftest:SetPoint("LEFT", copy, "RIGHT", 6, 0)
  local clear = W.Button(bar, "Clear", "ghost", function()
    Telemetry:Clear()
    Manager:Refresh()
    Feedback:Toast({ text = "Diagnostics cleared", kind = "info", priority = "low" })
  end)
  clear:SetPoint("LEFT", selftest, "RIGHT", 6, 0)
  local safe = W.Toggle(bar, function(v) Storage.db.safeModeNext = v or nil end)
  safe:SetPoint("RIGHT", -150, 0)
  local safeLabel = W.Text(bar, "small", "text2")
  safeLabel:SetPoint("LEFT", safe, "RIGHT", 6, 0)
  safeLabel:SetText("Safe mode next login")

  local scroll = W.Scroll(page)
  scroll:SetPoint("BOTTOMRIGHT")
  -- The button bar is a row tall, in the density in effect; the report starts under it.
  Theme:Style(bar, function(o)
    o:SetHeight(Theme:M("row"))
    scroll:SetPoint("TOPLEFT", 0, -(Theme:M("row") + 10))
  end)
  local text = W.Text(scroll.content, "small", "text2")
  text:SetPoint("TOPLEFT", 0, 0)
  text:SetPoint("RIGHT", scroll.content, "RIGHT", -10, 0)
  text:SetJustifyH("LEFT")
  text:SetJustifyV("TOP")
  text:SetWordWrap(true)
  function page.Refresh()
    safe:SetChecked(Storage.db.safeModeNext)
    text:SetText(Telemetry:Report(Manager:ReportExtra()))
    scroll:SetContentHeight(text:GetStringHeight() + 20)
  end
  return page
end

function Manager:ReportExtra()
  local lines = { "keystone: " .. ns.VERSION .. " (API " .. ns.API_VERSION .. "), flavor " .. ns.Compat.flavor .. (L().safeMode and ", SAFE MODE" or "") }
  -- What the client has of the game's own frame art (decides how themes draw), checked live.
  local function yes(v) return v and "yes" or "no" end
  local util = NineSliceUtil
  local layouts = {}
  for _, name in ipairs({ "Dialog", "TooltipDefaultLayout", "ButtonFrameTemplateNoPortrait" }) do
    layouts[#layouts + 1] = name .. " " .. yes(util and util.GetLayout and util.GetLayout(name))
  end
  local atlases = {}
  for key, name in pairs(W.BAR_ART) do
    atlases[#atlases + 1] = key .. " " .. yes(C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name))
  end
  table.sort(atlases)
  lines[#lines + 1] = ("theme: %s, controls %s, window %s"):format(Theme:Name(), Theme:Controls(), Theme:WindowLayout("panel") or "plain")
  lines[#lines + 1] = "layouts: " .. table.concat(layouts, ", ")
  lines[#lines + 1] = "bar art: " .. table.concat(atlases, ", ")
  local plan = L().plan
  if plan then
    lines[#lines + 1] = "plan:"
    for _, id in ipairs(Util.SortedKeys(plan.nodes)) do
      local st = plan.nodes[id]
      lines[#lines + 1] = ("  %-28s %-10s %s"):format(id, st.state, st.reason or "")
    end
  end
  return lines
end

function Manager:ShowCopyBox(text)
  if not self.copyBox then
    local p = W.Panel(UIParent, { name = "KeystoneCopyBox", title = "Copy (Ctrl+C)", width = 640, height = 420, strata = "DIALOG", closable = true, movable = true })
    p:SetPoint("CENTER")
    tinsert(UISpecialFrames, "KeystoneCopyBox")
    local sf = CreateFrame("ScrollFrame", nil, p.body, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT")
    sf:SetPoint("BOTTOMRIGHT", -24, 0)
    local eb = CreateFrame("EditBox", nil, sf)
    eb:SetMultiLine(true)
    eb:SetAutoFocus(false)
    eb:SetWidth(580)
    -- Font and color follow the theme (ink on Parchment, light text on the dark themes).
    Theme:Style(eb, function(o)
      W.ApplyFont(o, "small")
      o:SetTextColor(Theme:C("text"))
    end)
    eb:SetScript("OnEscapePressed", function() p:Hide() end)
    sf:SetScrollChild(eb)
    p.edit = eb
    self.copyBox = p
  end
  self.copyBox:Show()
  self.copyBox.edit:SetText(text)
  self.copyBox.edit:HighlightText()
  self.copyBox.edit:SetFocus()
end

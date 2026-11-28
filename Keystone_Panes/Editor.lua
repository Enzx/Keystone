-- Keystone_Panes: the Layers section of a pane's style popover (the host's spec.editor). The pane's layers top first
-- (as the game's and every picture editor's layer lists read), each row its kind, what it holds, and Hide or Show;
-- under them Add layer (Background, Picture, Corners), Up, Down and Delete for the selected layer, then the selected
-- layer's settings: the plugin's hidden layer options as the settings page's own rows (ctx:OptionPages, one page per
-- kind of layer) over the layer (P:LayerStore), so each value is checked, has its note and its Reset. A row that
-- doesn't apply now is muted with its reason, as on every page (a tint while the texture is Off, a picture's scale
-- while it fills the whole area: the options' own disabled, read through the store). Every change stores the
-- pane's whole list (P:SetLayers), so the popover's Undo, Reset all settings and import carry it; the first change
-- makes the look's layers the pane's own ("Custom").
-- One section serves every pane: the popover asks for it per pane and it shows the pane it was last refreshed for.
local _, N = ...
local Model, P = N.Model, N.Plugin

local ROW_H, ROW_GAP, TOOL_H = 24, 2, 22

P.sel = {} -- n -> the selected layer (its index, bottom 1)

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

-- The selected layer of the pane being edited, its pane and index.
function P:EditedLayer()
  local n = self.editPane
  if not n then return nil end
  local list = self:Layers(n)
  local i = self.sel[n]
  return i and list[i], n, i, list
end

-- Names for a layer's line in the list: a texture's label, a map's, a pair's.
local function namer(media)
  return function(key, value)
    if key == "picShows" then
      value = value or Model.DEFAULTS.picShows
      for _, m in ipairs(P:ShowsValues()) do if m.value == value then return (m.text:gsub("^Map: ", "")) end end
      return nil
    end
    if key == "cnPair" then
      for _, p in ipairs(Model.PAIRS) do if p.value == (value or Model.DEFAULTS.cnPair) then return p.text end end
      return nil
    end
    if key == "bgTexture" and value == nil then return "theme background" end
    if key == "bgBorder" and value == nil then return "theme edge" end
    if key == "bgBorder" and media.ParseTexture(value) and media.ParseTexture(value).source == "none" then return "no border" end
    if value == nil then return nil end
    return media.TextureLabel(value)
  end
end

-- The store the layer's rows read and write ------------------------------------------------------------------------
local INHERIT = {
  bgTexture = "the theme's", bgBorder = "the theme's", bgColor = "its own colors",
  bgBorderColor = "the theme's, or the art's own", picTexture = "none yet: pick one",
}

-- The first picture of the game's art this client has, for a picture layer turned from a map to a picture.
function P:FirstArt()
  local media = self.ctx:Media()
  for _, a in ipairs(media.KNOWN_ART or {}) do
    if media:ArtAvailable(a) then return media.EncodeTexture({ atlas = a.atlas, file = a.file }) end
  end
  return nil
end

function P:LayerStore()
  if self.store then return self.store end
  self.store = {
    Get = function(key)
      local l = P:EditedLayer()
      if not l then return nil end
      if key == "picFit" then return Model.PictureFit(l) end
      return Model.Value(l, key)
    end,
    Set = function(key, value)
      local l, n, i, list = P:EditedLayer()
      if not l then return false, "no layer is selected" end
      local out = Model.SetField(list, i, key, value)
      if key == "picShows" and value == Model.ART and not l.picTexture then
        out = Model.SetField(out, i, "picTexture", P:FirstArt())
      end
      return P:SetLayers(n, out)
    end,
    IsInherited = function(key)
      local l = P:EditedLayer()
      return not l or l[key] == nil
    end,
    InheritLabel = function(opt)
      local l = P:EditedLayer()
      if opt.key == "picFit" then return Model.IsMap(l) and "Fit, for a map" or "Cover, for a picture" end
      return INHERIT[opt.key] or "default"
    end,
  }
  return self.store
end

-- The keys of a layer's rows, in order: every value of its kind (a row that doesn't apply now is muted, not left out).
function P:LayerKeys(layer)
  return Model.FIELDS[layer.kind] or {}
end

-- The section ------------------------------------------------------------------------------------------------------
function P:Editor(parent)
  if self.layerEditor then return self.layerEditor end
  local ctx = self.ctx
  local W = ctx:UI()
  local f = CreateFrame("Frame", nil, parent)
  f:SetHeight(1)
  f.rows = {}
  self.layerEditor = f

  for i = 1, Model.MAX_LAYERS do
    local r = CreateFrame("Button", nil, f)
    r:SetHeight(ROW_H)
    r.bg = W.Fill(r, "surface2", "BACKGROUND")
    r.bg:SetAllPoints()
    r.bar = W.Fill(r, "accent", "ARTWORK")
    r.bar:SetPoint("TOPLEFT")
    r.bar:SetPoint("BOTTOMLEFT")
    r.bar:SetWidth(3)
    r.eye = W.Button(r, "Hide", "ghost", function(b) P:EditorToggle(b:GetParent().index) end)
    r.eye:SetHeight(20)
    r.eye:SetPoint("RIGHT", -2, 0)
    r.name = W.Text(r, "body", "text")
    r.name:SetPoint("LEFT", 10, 0)
    r.name:SetJustifyH("LEFT")
    r.detail = W.Text(r, "small", "textMuted")
    r.detail:SetPoint("LEFT", r.name, "RIGHT", 8, 0)
    r.detail:SetPoint("RIGHT", r.eye, "LEFT", -6, 0)
    r.detail:SetJustifyH("LEFT")
    r.detail:SetWordWrap(false)
    r:SetScript("OnClick", function(self) P:EditorSelect(self.index) end)
    r:SetScript("OnEnter", function(self) if not self.selected then W.SetFill(self.bg, "surface3") end end)
    r:SetScript("OnLeave", function(self) if not self.selected then W.SetFill(self.bg, "surface2") end end)
    r:Hide()
    f.rows[i] = r
  end

  f.empty = W.Text(f, "small", "textMuted")
  f.empty:SetJustifyH("LEFT")
  f.empty:SetText("No layers: the pane shows nothing. Add layer puts one on it.")

  f.tools = CreateFrame("Frame", nil, f)
  f.tools:SetHeight(TOOL_H)
  local function tool(text, tip, fn)
    local b = W.Button(f.tools, text, "default", fn)
    b:SetHeight(TOOL_H)
    W.Tip(b, text, tip)
    return b
  end
  f.addBtn = tool("Add layer", "a background, a picture or corner pieces, above the selected layer", function(b) P:EditorAddMenu(b) end)
  f.upBtn = tool("Up", "drawn over the layer above it", function() P:EditorMove(1) end)
  f.downBtn = tool("Down", "drawn under the layer below it", function() P:EditorMove(-1) end)
  f.deleteBtn = tool("Delete", "the selected layer, with Undo", function() P:EditorDelete() end)
  f.addBtn:SetPoint("TOPLEFT")
  f.upBtn:SetPoint("LEFT", f.addBtn, "RIGHT", 4, 0)
  f.downBtn:SetPoint("LEFT", f.upBtn, "RIGHT", 4, 0)
  f.deleteBtn:SetPoint("LEFT", f.downBtn, "RIGHT", 4, 0)

  f.kindLabel = W.SectionLabel(f, "")
  f.pageHolder = CreateFrame("Frame", nil, f)
  f.pageHolder:SetHeight(1)
  return f
end

-- Shows pane n's layers and the selected layer's rows.
function P:EditorShow(n)
  local f = self.layerEditor
  if not f or not n then return end
  self.editPane = n
  local ctx = self.ctx
  local W = ctx:UI()
  local list = self:Layers(n)
  local count = #list
  local sel = count > 0 and clamp(self.sel[n] or count, 1, count) or nil
  self.sel[n] = sel
  local name = namer(ctx:Media())
  for i, r in ipairs(f.rows) do
    local idx = count - i + 1
    local layer = list[idx]
    if layer then
      r.index = idx
      local title, detail = Model.Describe(layer, name)
      r.name:SetText(title)
      r.detail:SetText(layer.hide and "hidden" or detail)
      r.eye:SetLabel(layer.hide and "Show" or "Hide")
      W.Tip(r.eye, layer.hide and "Show" or "Hide", layer.hide and "draw this layer again" or "leave this layer out, keeping its settings")
      W.SetTextColor(r.name, layer.hide and "textMuted" or "text")
      r.selected = idx == sel
      W.SetFill(r.bg, r.selected and "accentMuted" or "surface2")
      r.bar:SetShown(r.selected)
      r:Show()
    else
      r.index = nil
      r:Hide()
    end
  end
  f.addBtn:SetEnabled(count < Model.MAX_LAYERS)
  f.upBtn:SetEnabled(sel ~= nil and Model.CanMoveLayer(list, sel, 1))
  f.downBtn:SetEnabled(sel ~= nil and Model.CanMoveLayer(list, sel, -1))
  f.deleteBtn:SetEnabled(sel ~= nil)

  -- The selected layer's rows: a page per kind of layer (ctx:OptionPages: made once, the others hidden, their height
  -- followed), made again after the plugin was off (P:EditorRelease).
  f.page = nil
  local layer = sel and list[sel]
  if not f.pageSet then f.pageSet = ctx:OptionPages(f.pageHolder, function() P:EditorLayout() end) end
  if layer and f.pageSet then
    f.page = f.pageSet:Show(layer.kind, self:LayerKeys(layer), self:LayerStore())
    local kind = Model.KIND[layer.kind]
    f.kindLabel:SetText(((kind and kind.text or "Layer") .. ": layer " .. sel .. " of " .. count .. " from the bottom"):upper())
  end
  self:EditorLayout()
end

-- Places the list, the tools and the rows, and sizes the section to them (the popover follows its height).
function P:EditorLayout()
  local f = self.layerEditor
  if not f then return end
  local y, shown = 0, 0
  for i, r in ipairs(f.rows) do
    if r:IsShown() then
      shown = shown + 1
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -y)
      r:SetPoint("RIGHT", f, "RIGHT")
      y = y + ROW_H + ROW_GAP
    end
  end
  f.empty:SetShown(shown == 0)
  if shown == 0 then
    f.empty:ClearAllPoints()
    f.empty:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -y)
    f.empty:SetPoint("RIGHT", f, "RIGHT")
    y = y + 18
  end
  y = y + 4
  f.tools:ClearAllPoints()
  f.tools:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -y)
  f.tools:SetPoint("RIGHT", f, "RIGHT")
  y = y + TOOL_H + 10
  local page = f.page
  f.kindLabel:SetShown(page ~= nil)
  f.pageHolder:SetShown(page ~= nil)
  if page then
    f.kindLabel:ClearAllPoints()
    f.kindLabel:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -y)
    y = y + 16
    local h = math.max(1, page:GetHeight())
    f.pageHolder:ClearAllPoints()
    f.pageHolder:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -y)
    f.pageHolder:SetPoint("RIGHT", f, "RIGHT")
    f.pageHolder:SetHeight(h)
    y = y + h
  end
  f:SetHeight(math.max(1, y))
end

-- The plugin turns off: the pages go with this enable's listeners.
function P:EditorRelease()
  local f = self.layerEditor
  if not (f and f.pageSet) then return end
  f.pageSet:Release()
  f.pageSet, f.page = nil, nil
end

-- Shows the pane being edited again (a look previewed or picked, a setting changed elsewhere).
function P:EditorRefresh()
  local f = self.layerEditor
  if f and f:IsVisible() and self.editPane then self:EditorShow(self.editPane) end
end

-- Edits ----------------------------------------------------------------------------------------------------------------
function P:EditorSelect(idx)
  local n = self.editPane
  if not n or not idx then return end
  self.sel[n] = idx
  self:EditorShow(n)
end

function P:EditorAddMenu(owner)
  local W = self.ctx:UI()
  W.OpenMenu(owner, Model.KINDS, nil, function(item) P:EditorAdd(item.value) end)
end

function P:EditorAdd(kind)
  local n = self.editPane
  if not n or InCombatLockdown() then return end
  local list, i = Model.AddLayer(self:Layers(n), kind, self.sel[n])
  if not list then
    P.Toast(self.ctx, "Pane " .. n .. " has " .. Model.MAX_LAYERS .. " layers", "warning", nil, "that is the most; delete one first")
    return
  end
  self.sel[n] = i
  self:SetLayers(n, list)
  self:EditorShow(n)
end

function P:EditorMove(dir)
  local _, n, i, list = self:EditedLayer()
  if not n or not i or InCombatLockdown() or not Model.CanMoveLayer(list, i, dir) then return end
  local out, j = Model.MoveLayer(list, i, dir)
  self.sel[n] = j
  self:SetLayers(n, out)
  self:EditorShow(n)
end

function P:EditorToggle(idx)
  local n = self.editPane
  if not n or not idx or InCombatLockdown() then return end
  local list = self:Layers(n)
  if not list[idx] then return end
  self:SetLayers(n, (Model.SetHidden(list, idx, not list[idx].hide)))
  self:EditorShow(n)
end

-- Deletes the selected layer; the toast's Undo (and the popover's) puts the list back.
function P:EditorDelete()
  local layer, n, i, list = self:EditedLayer()
  if not layer or InCombatLockdown() then return end
  local ctx = self.ctx
  local key = Model.Key(n, "layers")
  local before = ctx:GetStored(key)
  local out, j = Model.RemoveLayer(list, i)
  self.sel[n] = j
  self:SetLayers(n, out)
  self:EditorShow(n)
  local kind = Model.KIND[layer.kind]
  P.Toast(ctx, "Pane " .. n .. ": " .. (kind and kind.text or "layer") .. " layer deleted", "info", { label = "Undo", fn = function()
    if InCombatLockdown() or not P:Listed(n) then return end
    ctx:Set(key, before)
    P.sel[n] = i
    P:EditorRefresh()
  end })
end

-- Panes: the pure part of Keystone_Panes (Model.lua). Offline-only: the plugin loads on demand in-game.

KeystoneSpec("Panes: the list holds which panes there are, bottom to top", function(T, ns)
  local M = ns.PaneModel
  T.eq(M.ParseList("3 1  2"), { 3, 1, 2 })
  T.eq(M.ParseList("1 1 x 0 99 2"), { 1, 2 }, "duplicates, words and numbers out of range are left out")
  T.eq(M.ParseList(nil), {})
  T.eq(M.ValidList("1 2 3"), true)
  T.eq(M.ValidList(""), true)
  T.eq({ M.ValidList("1 1") }, { false, "pane 1 is listed twice" })
  T.eq({ M.ValidList("1 x") }, { false, "'x' is not a pane number" })
  T.eq(M.ValidList("33"), false, "past the last slot")
  T.eq(M.FormatList({ 4, 1 }), "4 1")
  T.eq(M.FreeSlot({ 1, 2, 4 }), 3, "the lowest unused")
  T.eq(M.FreeSlot({ 1, 2 }, 2), nil, "all in use")
end)

KeystoneSpec("Panes: adding, removing and the stacking order", function(T, ns)
  local M = ns.PaneModel
  T.eq(M.With({ 1, 2 }, 3), { 1, 2, 3 }, "a new pane goes on top")
  T.eq(M.With({ 1, 2 }, 3, 1), { 3, 1, 2 }, "or back where it was (Undo)")
  T.eq(M.With({ 1, 2, 3 }, 1, 3), { 2, 3, 1 }, "moving one already listed")
  T.eq(M.With({ 1 }, 2, 9), { 1, 2 }, "a place past the end is the end")
  T.eq(M.Without({ 1, 2, 3 }, 2), { 1, 3 })
  T.eq(M.Move({ 1, 2, 3 }, 1, 1), { 2, 1, 3 }, "bring forward: over the next one up")
  T.eq(M.Move({ 1, 2, 3 }, 3, -1), { 1, 3, 2 }, "send back")
  T.eq(M.Move({ 1, 2, 3 }, 3, 1), { 1, 2, 3 }, "already on top")
  T.ok(M.CanMove({ 1, 2 }, 1, 1))
  T.ok(not M.CanMove({ 1, 2 }, 2, 1))
  T.ok(not M.CanMove({ 1, 2 }, 1, -1))
  T.ok(not M.CanMove({ 1, 2 }, 5, 1), "not listed")
  T.eq(M.Levels({ 4, 1, 2 }, 2, 6), { [4] = 2, [1] = 8, [2] = 14 }, "frame levels, bottom to top")
end)

KeystoneSpec("Panes: a pane's settings keys", function(T, ns)
  local M = ns.PaneModel
  T.eq(M.Key(3, "layers"), "p3_layers")
  T.eq(M.Id(3), "panes.3")
  T.eq({ M.SplitKey("p12_layers") }, { 12, "layers" })
  T.eq(M.SplitKey("visibility"), nil, "not a pane's")
  T.ok(("p32_visibility"):match("^[%a_][%w_]*$") ~= nil, "a key the import format keeps")
end)

KeystoneSpec("Panes: a drawn rect is kept as text and is the pane's default place", function(T, ns)
  local M = ns.PaneModel
  local r = { l = 100.4, r = 500, b = 200, t = 499.6 }
  T.eq(M.EncodeRect(r), "100,200,400,300")
  T.eq(M.DecodeRect("100,200,400,300"), { l = 100, b = 200, r = 500, t = 500 })
  T.eq(M.DecodeRect("-20,5,40,30"), { l = -20, b = 5, r = 20, t = 35 }, "a little off the screen's edge")
  T.eq(M.DecodeRect("1,2,0,3"), nil, "no width")
  T.eq(M.DecodeRect("a,b"), nil)
  T.eq(M.ValidRect(""), true)
  T.eq(M.ValidRect("1,2,3"), false)
  T.eq(M.Default(M.DecodeRect("100,200,400,300")),
    { point = "BOTTOMLEFT", rel = "UIParent", relPoint = "BOTTOMLEFT", x = 100, y = 200, w = 400, h = 300 })
  T.eq(M.Default(nil), nil)
  T.eq(M.Centered(1920, 1080, 320, 200), { l = 800, r = 1120, b = 440, t = 640 })
end)

KeystoneSpec("Panes: a duplicate goes beside its source, on the screen", function(T, ns)
  local M = ns.PaneModel
  T.eq(M.DuplicateRect({ l = 100, r = 300, b = 500, t = 600 }, 1920, 1080, 24), { l = 124, r = 324, b = 476, t = 576 },
    "right and down")
  T.eq(M.DuplicateRect({ l = 1800, r = 1920, b = 500, t = 600 }, 1920, 1080, 24).l, 1776, "left at the right edge")
  T.eq(M.DuplicateRect({ l = 100, r = 300, b = 10, t = 110 }, 1920, 1080, 24).b, 34, "up at the bottom")
  T.eq(M.DuplicateRect({ l = 0, r = 1920, b = 0, t = 1080 }, 1920, 1080, 24), { l = 0, r = 1920, b = 0, t = 1080 },
    "a pane as big as the screen stays on it")
end)


KeystoneSpec("Panes: a pane's layers are edited as new lists", function(T, ns)
  local M = ns.PaneModel
  local list = { { kind = "bg" } }
  local out, i = M.AddLayer(list, "pic")
  T.eq(out, { { kind = "bg" }, { kind = "pic" } }, "a new layer goes on top")
  T.eq(i, 2)
  T.eq(list, { { kind = "bg" } }, "the stored list is left as it was")
  out, i = M.AddLayer(out, "corners", 1)
  T.eq({ out[2].kind, i }, { "corners", 2 }, "or above the selected layer")
  T.eq(M.AddLayer(out, "nonsense"), nil, "an unknown kind")
  local full = {}
  for n = 1, M.MAX_LAYERS do full[n] = { kind = "bg" } end
  T.eq(M.AddLayer(full, "bg"), nil, "8 is the most")

  out, i = M.MoveLayer({ { kind = "bg" }, { kind = "pic" }, { kind = "corners" } }, 1, 1)
  T.eq({ out[1].kind, out[2].kind, i }, { "pic", "bg", 2 }, "up: over the next one")
  out, i = M.MoveLayer(out, 1, -1)
  T.eq({ out[1].kind, i }, { "pic", 1 }, "already at the bottom")
  T.ok(M.CanMoveLayer(out, 2, 1) and M.CanMoveLayer(out, 2, -1))
  T.ok(not M.CanMoveLayer(out, 3, 1), "already on top")
  T.ok(not M.CanMoveLayer(out, nil, 1), "nothing selected")

  out, i = M.RemoveLayer({ { kind = "bg" }, { kind = "pic" } }, 2)
  T.eq({ #out, i }, { 1, 1 }, "the selection moves to the one below")
  out, i = M.RemoveLayer({ { kind = "bg" } }, 1)
  T.eq({ #out, i }, { 0, 1 }, "a pane can have none")

  out = M.SetHidden({ { kind = "bg" } }, 1, true)
  T.eq(out[1].hide, true)
  T.eq(M.SetHidden(out, 1, false)[1].hide, nil, "shown again: no flag stored")
  out = M.SetField({ { kind = "bg", bgMargin = 4 } }, 1, "bgMargin", nil)
  T.eq(out, { { kind = "bg" } }, "a value back to its default")
end)

KeystoneSpec("Panes: a stored or imported list of layers is checked", function(T, ns)
  local M = ns.PaneModel
  local refused = {}
  local function check(key, v)
    if key == "bgMargin" and type(v) ~= "number" then refused[#refused + 1] = key return false, "expected a number" end
    if key == "bgMargin" then return true, math.min(80, v) end
    return true, v
  end
  local out = M.CleanLayers({
    { kind = "bg", bgMargin = 200, bgTexture = "Solid", junk = 1, hide = true },
    { kind = "nope", bgMargin = 1 },
    "not a layer",
    { kind = "pic", bgMargin = 3, picShows = "1429" },
    { kind = "bg", bgMargin = "wide" },
    { kind = "corners", cnPair = { "gryphons" }, hide = "yes" },
  }, check)
  T.eq(out, {
    { kind = "bg", bgMargin = 80, bgTexture = "Solid", hide = true },
    { kind = "pic", picShows = "1429" },
    { kind = "bg" },
    { kind = "corners" },
  }, "unknown kinds and keys go, each value as its option stores it, no tables inside")
  T.eq(refused, { "bgMargin" }, "the option's check decides")
  local many = {}
  for n = 1, 12 do many[n] = { kind = "bg" } end
  T.eq(#M.CleanLayers(many), M.MAX_LAYERS, "at most 8")
  T.eq(M.CleanLayers("text"), {}, "not a list")
  for kind, fields in pairs(M.FIELDS) do
    T.ok(M.KIND[kind] ~= nil, kind .. " is a kind")
    for _, key in ipairs(fields) do T.ok(key:match("^[%a_][%w_]*$") ~= nil, key .. " is a key the import format keeps") end
  end
end)

KeystoneSpec("Panes: a layer's values, and a picture's fit", function(T, ns)
  local M = ns.PaneModel
  T.eq(M.Value({ kind = "bg" }, "bgMargin"), 0, "the default")
  T.eq(M.Value({ kind = "bg", bgMargin = 12 }, "bgMargin"), 12)
  T.eq(M.Value({ kind = "bg" }, "bgTexture"), nil, "a texture's default is the theme's")
  T.eq(M.PictureFit({ kind = "pic" }), "fit", "a map shows all of itself")
  T.eq(M.PictureFit({ kind = "pic", picShows = "art" }), "cover", "a picture fills its area, in its shape")
  T.eq(M.PictureFit({ kind = "pic", picShows = "art", picFit = "stretch" }), "stretch", "the player's own")
  T.ok(M.IsMap({ kind = "pic", picShows = "zone" }))
end)

KeystoneSpec("Panes: looks are presets that fill the layers", function(T, ns)
  local M, Media = ns.PaneModel, ns.Media
  T.eq(M.LookLayers(nil), { { kind = "bg" } }, "Match theme: the theme's background and edge")
  T.eq(M.LookLayers("gone"), { { kind = "bg" } }, "a look no longer known")
  local prof = M.LookLayers("professions", function(key, v) return v ~= "atlas:Professions-Background-Overview" end)
  T.eq(#prof, 2, "a background and an inner background")
  T.eq(prof[1].bgTexture, "atlas:Professions-background-summarylist", "the first candidate the client has")
  T.eq({ prof[2].bgMargin, prof[2].bgBorder }, { 12, "layout:TooltipDefaultLayout" }, "inside, with its own border")
  local map = M.LookLayers("map")
  T.eq({ map[3].kind, map[3].picShows, map[3].picMargin }, { "pic", "947", 13 }, "the map over an inner background")
  local a, b = M.LookLayers("map"), M.LookLayers("map")
  a[1].bgMargin = 5
  T.eq(b[1].bgMargin, nil, "each call is a new list")
  T.ok(M.LookAvailable("map", function() return true end))
  T.ok(not M.LookAvailable("map", function(key) return key ~= "picShows" end), "no map art: not offered")
  T.ok(not M.LookAvailable("parchment", function() return false end), "no parchment on this client")
  T.ok(M.LookAvailable("glass", function() return false end), "a look of plain values needs nothing")
  T.ok(M.LookAvailable(nil), "Match theme")

  -- Every value a look uses is one its layer's options take.
  local function has(list, v)
    for _, it in ipairs(list) do if it.value == v then return true end end
    return false
  end
  for _, l in ipairs(M.LOOKS) do
    T.ok(l.label and l.hint, l.key .. " has a label and a hint")
    T.ok(#l.layers >= 1 and #l.layers <= M.MAX_LAYERS, l.key .. " has layers")
    for _, layer in ipairs(l.layers) do
      local known = {}
      for _, key in ipairs(M.FIELDS[layer.kind] or {}) do known[key] = true end
      for key, v in pairs(layer) do
        if key ~= "kind" then
          T.ok(known[key], l.key .. ": " .. key .. " is a " .. tostring(layer.kind) .. " value")
          for _, c in ipairs(type(v) == "table" and v or { v }) do
            if key == "bgTexture" then T.ok(Media.CheckTexture(c, "background"), l.key .. " texture " .. tostring(c))
            elseif key == "bgBorder" then T.ok(Media.CheckTexture(c, "border"), l.key .. " border " .. tostring(c))
            elseif key == "picShows" then T.ok(has(M.MAPS, c) or c == M.ART, l.key .. " shows " .. tostring(c))
            elseif key == "cnPair" then T.ok(has(M.PAIRS, c), l.key .. " pair " .. tostring(c))
            elseif key == "cnPlace" then T.ok(has(M.CORNER_PLACES, c), l.key .. " corners place " .. tostring(c)) end
          end
        end
      end
    end
  end
end)

KeystoneSpec("Panes: a layer's margin from the pane's edge", function(T, ns)
  local M = ns.PaneModel
  T.eq(M.Inset(400, 300, 0), { x = 0, y = 0, w = 400, h = 300 }, "0 fills the pane")
  T.eq(M.Inset(400, 300, 12), { x = 12, y = 12, w = 376, h = 276 })
  T.eq(M.Inset(400, 300, -5), { x = 0, y = 0, w = 400, h = 300 }, "a negative margin is none")
  T.eq(M.Inset(32, 300, 12), { x = 12, y = 12, w = 8, h = 276 }, "8 wide: just fits")
  T.eq(M.Inset(31, 300, 12), nil, "too narrow: left out")
end)

KeystoneSpec("Panes: a picture keeps its shape in its box", function(T, ns)
  local M, Media = ns.PaneModel, ns.Media
  -- The box: the whole area, or a share of it at a spot (shaped like the picture for Fit, so it sits flush).
  T.eq(M.PictureBox(400, 200, "fill", 40, 2, "fit"), { x = 0, y = 0, w = 400, h = 200 }, "the whole area")
  T.eq(M.PictureBox(400, 200, "tl", 50, nil, "cover"), { x = 0, y = 0, w = 200, h = 100 }, "a share each way")
  T.eq(M.PictureBox(400, 200, "br", 50, 0.5, "cover"), { x = 200, y = 100, w = 200, h = 100 }, "Cover keeps the share's box")
  T.eq(M.PictureBox(400, 200, "br", 50, 0.5, "fit"), { x = 350, y = 100, w = 50, h = 100 }, "Fit: flush in the corner")
  T.eq(M.PictureBox(400, 200, "t", 50, 4, "fit"), { x = 100, y = 0, w = 200, h = 50 }, "top: centred across")
  T.eq(M.PictureBox(400, 200, "l", 500, nil, "stretch"), { x = 0, y = 0, w = 400, h = 200 }, "the share stops at the area")
  T.eq(M.PictureBox(0, 200, "fill"), nil, "no area")

  -- In the box, the host's fit geometry; the whole picture's rect is what a map's tiles are laid on.
  local g = Media.FitGeometry(400, 200, 1, "fit")
  T.eq({ g.x, g.y, g.w, g.h }, { 100, 0, 200, 200 }, "Fit: all of it, centred")
  T.eq(M.FullRect(g), { x = 100, y = 0, w = 200, h = 200 }, "nothing cut")
  g = Media.FitGeometry(400, 200, 1, "cover")
  T.eq({ g.t, g.b }, { 0.25, 0.75 }, "Cover: the top and bottom cut")
  T.eq(M.FullRect(g), { x = 0, y = -100, w = 400, h = 400 }, "the whole map runs past the box, which cuts it")
  g = Media.FitGeometry(200, 400, 1, "cover")
  T.eq(M.FullRect(g), { x = -100, y = 0, w = 400, h = 400 }, "the sides cut on a tall box")
  g = Media.FitGeometry(400, 200, 1, "stretch")
  T.eq(M.FullRect(g), { x = 0, y = 0, w = 400, h = 200 }, "Stretch: the box, out of shape")
  g = Media.FitGeometry(400, 200, nil, "fit")
  T.eq({ g.w, g.h }, { 400, 200 }, "a picture of no known shape fills the box")
  -- A picked picture with its ratio stored keeps it.
  local p = Media.ParseTexture("file:Interface\\Spellbook\\Spellbook-Page-1;c=0,0.5,0,0.8125;r=0.75")
  g = Media.FitGeometry(400, 200, p.ratio, "fit")
  T.eq({ g.x, g.w, g.h }, { 125, 150, 200 }, "the ratio picked with it")
end)

KeystoneSpec("Panes: a world map in tiles", function(T, ns)
  local M = ns.PaneModel
  local map = { width = 1002, height = 668, tileWidth = 256, tileHeight = 256 }
  local tiles = M.MapTiles(map, 10, 20, 501, 334)
  T.eq(#tiles, 12, "4 columns by 3 rows")
  T.eq({ tiles[1].index, tiles[1].x, tiles[1].y, tiles[1].w, tiles[1].u }, { 1, 10, 20, 128, 1 })
  local last = tiles[12]
  T.eq(last.index, 12)
  T.eq({ last.u, last.v }, { 234 / 256, 156 / 256 }, "the last column and row are cut where the art ends")
  T.eq({ last.x, last.y, last.w, last.h }, { 10 + 384, 20 + 256, 117, 78 })
end)

KeystoneSpec("Panes: corner pieces inside the pane or over its corners", function(T, ns)
  local M = ns.PaneModel
  local l, r = M.CornerBoxes(400, 200, 100, 0.5, 0.5, "inside")
  T.eq(l, { x = 0, y = 100, w = 50, h = 100 }, "at the bottom left, its own shape")
  T.eq(r, { x = 350, y = 100, w = 50, h = 100 })
  l, r = M.CornerBoxes(100, 200, 100, 1, 1, "inside")
  T.eq({ l.w, r.w, l.h, l.y, r.x }, { 50, 50, 50, 150, 50 }, "shrunk to fit side by side, keeping their shape")
  l = M.CornerBoxes(400, 60, 100, 0.5, 0.5, "inside")
  T.eq({ l.h, l.w, l.y }, { 60, 30, 0 }, "and in height")
  l, r = M.CornerBoxes(400, 60, 100, 1, 1, "outside")
  T.eq(l, { x = -70, y = -40, w = 100, h = 100 }, "over the corner: 30% of it over the pane, its foot on the pane's")
  T.eq(r, { x = 370, y = -40, w = 100, h = 100 })
end)

KeystoneSpec("Panes: a layer's line in the list", function(T, ns)
  local M = ns.PaneModel
  local function name(key, v) return v and (key .. "=" .. tostring(v)) or nil end
  T.eq({ M.Describe({ kind = "bg", bgTexture = "Solid", bgMargin = 12 }, name) }, { "Background", "bgTexture=Solid, margin 12" })
  T.eq({ M.Describe({ kind = "pic" }, name) }, { "Picture", "" }, "the default map is the namer's to say")
  T.eq({ M.Describe({ kind = "pic", picShows = "art", picTexture = "Solid" }, name) }, { "Picture", "picTexture=Solid" })
  T.eq({ M.Describe({ kind = "corners", cnPair = "wyverns" }, name) }, { "Corners", "cnPair=wyverns" })
  T.eq(M.LayerLevel(1), 1)
  T.eq(M.LayerLevel(8), 15, "the top layer's border at 16, under the next pane's 18")
  T.eq(M.STEP, 18)
end)

KeystoneSpec("Panes: the looks' order, the screen edge and the picture's places", function(T, ns)
  local M = ns.PaneModel
  local keys = {}
  for i, l in ipairs(M.LOOKS) do keys[i] = l.key end
  T.eq({ keys[1], keys[2] }, { "dialog", "minimal" }, "Blizzard and Minimal first (after the host's Match theme), the panes' own after")
  T.eq(M.LOOKS[1].label, "Blizzard")
  T.eq(M.EDGES[#M.EDGES], { value = "free", text = "Off" }, "Screen edge: Off last")
  T.eq(M.FIELDS.corners, { "cnPair", "cnPlace", "cnSize", "cnAlpha" }, "Corners place")
  T.eq(M.CleanLayers({ { kind = "corners", cnWhere = "outside" } }), { { kind = "corners" } }, "the old key resets")
end)

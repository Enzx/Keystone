-- Keystone unit frames: the looks' pure parts (UNITFRAMES §8.2): the inside layout of a frame, the look table and
-- its pieces, Blizzard's art cut to a frame, the cast bar's and the aura edge's look, combo pips, pet happiness,
-- the icon places around a frame and the Tiles geometry. Covered by the offline specs (UnitFrames.lua,
-- UnitFramesTiles.lua).
local _, U = ...
local Model = U.Model
local floor, max, min = math.floor, math.max, math.min

-- Layout -----------------------------------------------------------------------------------------------------
-- The inside of a w x h frame. opts.portrait: "LEFT", "RIGHT" or nil; opts.power: draw a power bar;
-- opts.pad: inset from the frame edge; opts.gap: between portrait and bars (2); opts.powerH: a fixed power bar
-- height instead of a share; opts.healthH: the health bar's height too (the frame's Health height and Power
-- height, 0 for no power bar: the frame is sized to them, Model.BarsFrameSize). Returns offsets and sizes from the
-- frame's top left (y counts down).
function Model.Geometry(w, h, opts)
  opts = opts or {}
  local pad = opts.pad or 2
  local gap = opts.gap or 2
  local inner = max(2, h - pad * 2)
  local g = { pad = pad }
  local x0, x1 = pad, w - pad
  if opts.portrait then
    local size = inner
    if opts.portrait == "LEFT" then
      g.portrait = { x = pad, y = pad, size = size }
      x0 = pad + size + gap
    else
      g.portrait = { x = w - pad - size, y = pad, size = size }
      x1 = w - pad - size - gap
    end
  end
  g.barX, g.barW = x0, max(4, x1 - x0)
  if opts.healthH then
    g.healthH = max(2, opts.healthH)
    g.powerH = opts.power and max(0, opts.powerH or 0) or 0
  elseif opts.power then
    local share = h >= 32 and 0.3 or 0.22
    g.powerH = opts.powerH or max(3, floor(inner * share + 0.5))
    g.healthH = max(4, inner - g.powerH - 1)
  else
    g.powerH = 0
    g.healthH = inner
  end
  g.healthY = pad
  g.powerY = pad + g.healthH + 1
  return g
end

-- The frame size that holds sizes s (width: the bars', hpH, ppH) in a look with this pad and portrait gap: the bars,
-- the power bar under the health with a pixel between (none at power height 0), and a square portrait as tall as both.
function Model.BarsFrameSize(s, pad, gap, portrait)
  local inner = max(2, s.hpH) + ((s.ppH or 0) > 0 and s.ppH + 1 or 0)
  local w = s.width + pad * 2 + (portrait and (inner + gap) or 0)
  return w, inner + pad * 2
end

-- Looks ------------------------------------------------------------------------------------------------------
-- The same named looks as every Keystone element (DESIGN-LANGUAGE §8, UNITFRAMES §3.5), each one entry of
-- Model.LOOK (below, after the data its entries use).

-- An unknown or missing look is Tiles, the default.
function Model.LookKey(look) return Model.LOOK[look] and look or "tiles" end

-- Bronze: the WoW: Forever action-bar style, drawn from color textures (no art to go missing). Edge rings from the
-- outside in: a black line, two pixels of bronze, a one pixel bevel (light top and left, dark bottom and right),
-- then the dark track. pad: how far the contents sit inside the frame.
Model.BRONZE = {
  outer = { 0, 0, 0 }, edge = { 0.66, 0.49, 0.28 }, light = { 0.93, 0.78, 0.5 }, dark = { 0.24, 0.16, 0.08 },
  track = { 0.06, 0.05, 0.04 }, pad = 4,
}

-- Minimal: the power bar as a thin line under the health.
function Model.MinimalPowerH(h) return h >= 32 and 3 or 2 end

-- Blizzard: the game's bar texture, and its unit frame art for the big frames. The art is cut in three: the cap with
-- the portrait ring keeps its shape (scaled with the frame's height), the middle with the bar slots stretches to
-- the frame's width, the far cap keeps its shape. Without a portrait the far cap, mirrored, closes the near end.
-- Numbers are in the art's pixels (w x h); side: where its portrait ring is; bars: the bar slots' x range;
-- capPortrait / capFar: the two caps' widths; boss: where the elite dragon's outer top corner sits, outward and up
-- from the portrait's outer top corner. Each atlas is checked on the client before it is used.
Model.BLIZZARD_BAR_TEXTURE = "Interface\\TargetingFrame\\UI-StatusBar"
Model.ART = {
  player = { atlas = "UI-HUD-UnitFrame-Player-PortraitOn", side = "LEFT", w = 198, h = 71,
    portrait = { x = 4, y = 4, size = 60 }, bars = { 65, 189 }, health = { y = 25, h = 20 }, power = { y = 46, h = 10 },
    name = { y = 8, h = 16 }, capPortrait = 64, capFar = 9 },
  target = { atlas = "UI-HUD-UnitFrame-Target-PortraitOn", side = "RIGHT", w = 192, h = 67,
    portrait = { x = 129, y = 4, size = 58 }, bars = { 4, 128 }, health = { y = 25, h = 20 }, power = { y = 46, h = 10 },
    name = { y = 7, h = 18 }, capPortrait = 64, capFar = 4,
    plate = "UI-HUD-UnitFrame-Target-PortraitOn-Type", boss = { dx = 15, dy = 11 } },
}
-- Which art each big frame wears (focus: the target's, mirrored to put its portrait on the left).
Model.ART_FOR = { player = "player", target = "target", focus = "target" }
-- The elite dragon and rare marks, first one the client has.
Model.BOSS_ART = {
  elite = { "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Gold-Winged", "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Gold" },
  worldboss = { "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Gold-Winged", "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Gold" },
  rareelite = { "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Rare-Silver", "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Gold-Winged" },
  rare = { "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Rare-Star", "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Rare" },
}
-- Small frames in the Blizzard look wear the game's status bar frame (the XP bar's): bars between its rails
-- (a fifth of the height each) and 3 px in from its pointed ends.
Model.BAR_ART = { ends = 3, rail = 0.2 }
local ART_MIN_MIDDLE = 8

-- The game's gold for unit names (the Blizzard look's names and combo pips).
Model.BLIZZARD_GOLD = { 1, 0.82, 0 }

-- Every look is one entry of Model.LOOK, and nothing outside these entries asks for a look by its name: the code
-- reads the frame's entry (Model.Look) for a value, or calls its step. A look leaves out what it does as most
-- looks do (LOOK_BASE). Data, here:
--   value, text         the setting's value and the gallery's name
--   pieces              what it draws on a frame (Model.LookPieces): a table of pieces, or function(p, o) when they
--                       depend on the frame and the client's art
--   geometry(w, h, side, o)  the inside of a frame without the game's art (Model.LookGeometry)
--   gameFont            names and the level in the game's font, not the theme's overlay face
--   nameColor           { r, g, b } for names (nil: the theme's value color)
--   levelAtNameSize     the level as big as the name (else one size smaller)
--   pipsOverFrame       combo pips centered over the frame (else over the bars, clear of a portrait ring)
--   pips                { empty = rgb, full = rgb } for combo pips (nil: the theme's surface and warning)
--   castWithoutArt      the cast bar wears the status bar art; without it on the client, this look's cast bar
--   castBarArt          the bar kit draws the game's bar art: true, false or "theme" (as the theme says)
--   castFrame           { background, border, alpha } of the cast bar's frame (W.Backdrop)
--   castInset           how far the fill and the icon sit inside the cast bar's frame (nil: the fill where the bar
--                       kit puts it, the icon at 0)
--   castOnName          the cast bar may take the name's place (else "on the name" puts it below the frame)
--   castPad             extra cast bar height for the look's border around it
--   auraEdge            { r, g, b, a }: the edge around aura icons
-- Steps, added by the drawing files (UnitFrames.lua, Tiles.lua); self is the plugin:
--   layout(self, b, p)                   places the frame's bars, texts and icons
--   drawCast(self, cb, h, showIcon, inset)  the look's own cast bar pieces (every look's come off first)
--   frameSize(self, b) -> w, h           the panel's size when the look sizes the frame (else the panel's own)
--   frameSized(self, b, w)               the mover's grip was let go
--   partyLayout(self, ids), partySize(self) -> w, h, partySized(self, w)   the same for the party panel
Model.LOOK_BASE = {
  pieces = {},
  geometry = function(w, h, side, o)
    local s = o.sizes
    return Model.Geometry(w, h, { portrait = side, power = true, pad = o.themePad or 2,
      healthH = s and s.hpH, powerH = s and s.ppH })
  end,
  gameFont = false, levelAtNameSize = false, pipsOverFrame = false,
  castBarArt = false, castFrame = { "surface0", "borderSubtle" }, castOnName = false, castPad = 0,
  auraEdge = { 0, 0, 0, 0.9 },
  -- The bars' inset and the portrait's gap when the frame is sized from its sizes (Frames.lua: frameSize):
  -- "theme" is the theme's bar frame inset (o.themePad).
  barPad = "theme", barGap = 2,
}
local BRONZE = Model.BRONZE
local LOOK_LIST = {
  -- Tiles: separate bordered boxes for name, bars, portrait and level (Tiles.lua).
  { value = "tiles", text = "Tiles", pieces = { tiles = true, track = "tiles" },
    gameFont = true, levelAtNameSize = true,
    castFrame = { "transparent" }, castInset = 0, castOnName = true, castPad = 8 },
  -- Match theme: the theme's bar frame around the whole frame.
  { value = "theme", text = "Match theme", pieces = { backdrop = true }, pipsOverFrame = true, castBarArt = "theme" },
  -- Blizzard: the game's bars, and its unit frame art where the client has it (else the theme's frame).
  { value = "blizzard", text = "Blizzard",
    pieces = function(p, o)
      p.blizzardBars, p.track = true, "dark"
      if o.big and o.unitArt then
        p.art, p.nameAbove, p.ring = "unit", true, p.portrait
      elseif not o.big and o.barArt then
        p.art = "bar"
      else
        p.backdrop = true
      end
    end,
    gameFont = true, nameColor = Model.BLIZZARD_GOLD, pips = { empty = { 0, 0, 0 }, full = Model.BLIZZARD_GOLD },
    castWithoutArt = "theme", castBarArt = true },
  -- Bronze: its own edges and bevels (Model.BRONZE).
  { value = "bronze", text = "Bronze", pieces = { bevel = true, track = "bronze" },
    geometry = function(w, h, side, o)
      -- One pixel of track between the portrait's bronze edge and the bars.
      local s = o and o.sizes
      return Model.Geometry(w, h, { portrait = side, power = true, pad = BRONZE.pad, gap = BRONZE.pad + 1,
        healthH = s and s.hpH, powerH = s and s.ppH })
    end,
    barPad = BRONZE.pad, barGap = BRONZE.pad + 1,
    pips = { empty = BRONZE.track, full = BRONZE.light },
    castFrame = { "transparent" }, castInset = BRONZE.pad,
    auraEdge = { BRONZE.edge[1], BRONZE.edge[2], BRONZE.edge[3], 1 } },
  -- Minimal: bars only, a thin power line.
  { value = "minimal", text = "Minimal", pieces = { portrait = false, track = "faint" },
    geometry = function(w, h, _, o)
      local s = o and o.sizes
      if s then return Model.Geometry(w, h, { power = true, pad = 0, healthH = s.hpH, powerH = s.ppH }) end
      return Model.Geometry(w, h, { power = true, pad = 0, powerH = Model.MinimalPowerH(h) })
    end,
    barPad = 0,
    castFrame = { "surface0", nil, 0.5 }, castInset = 0, auraEdge = { 0, 0, 0, 0.6 } },
}
Model.LOOK = {}
Model.LOOKS = {}
for _, look in ipairs(LOOK_LIST) do
  Model.LOOK[look.value] = setmetatable(look, { __index = Model.LOOK_BASE })
  Model.LOOKS[#Model.LOOKS + 1] = { value = look.value, text = look.text } -- the Look setting's choices, in order
end

-- A look's entry (an unknown or missing look: the default's).
function Model.Look(look) return Model.LOOK[Model.LookKey(look)] end

-- The track behind the bars, by the pieces' track: r, g, b, a, or a theme color (role) at an alpha.
Model.TRACKS = {
  bronze = { BRONZE.track[1], BRONZE.track[2], BRONZE.track[3], 0.95 },
  dark = { 0, 0, 0, 0.55 },
  tiles = { 0.08, 0.08, 0.09, 0.9 },
  faint = { role = "surface0", alpha = 0.5 },
  theme = { role = "surface0", alpha = 0.75 },
}

-- A bar's texture (P:Paint, the cast bars): the texture value picked for it (a LibSharedMedia name, ARCHITECTURE
-- §7.9), drawn when the client has it (resolve(value) -> file or nil), else the look's: the game's bar texture where
-- the look draws Blizzard's bars, else the theme's (themeTexture).
function Model.BarTexture(value, blizzardBars, resolve, themeTexture)
  local file = value ~= nil and value ~= "" and resolve and resolve(value) or nil
  if file then return file end
  return blizzardBars and Model.BLIZZARD_BAR_TEXTURE or themeTexture
end

-- The track behind the health and power bars (the Bar background setting): Dark is the look's own track
-- (Model.TRACKS); Bar texture, dimmed draws the bar's own texture in the bar's color at a low opacity, as X-Perl's
-- bar backgrounds do.
Model.BAR_TRACKS = { { value = "dark", text = "Dark" }, { value = "dimmed", text = "Bar texture, dimmed" } }

-- The dimmed track's opacity, or nil for the look's own track.
function Model.TrackDim(mode, alpha)
  if mode ~= "dimmed" then return nil end
  alpha = tonumber(alpha) or 0.25
  if alpha < 0 then alpha = 0 elseif alpha > 1 then alpha = 1 end
  return alpha
end

-- What a look draws on one frame. o: big (a frame with a portrait slot), portrait (the Portrait setting allows
-- one), unitArt (the client has this frame's Blizzard art), barArt (it has the status bar art). A missing piece of
-- art falls back to the Match theme frame.
function Model.LookPieces(look, o)
  o = o or {}
  look = Model.LookKey(look)
  local p = { look = look, backdrop = false, bevel = false, art = nil, portrait = (o.big and o.portrait) and true or false,
              blizzardBars = false, nameAbove = false, ring = false, track = "theme" }
  local pieces = Model.LOOK[look].pieces
  if type(pieces) == "function" then
    pieces(p, o)
  else
    for k, v in pairs(pieces) do p[k] = v end
  end
  return p
end

-- The art cut to a w x h frame (see Model.ART). side: where the frame wants its portrait; portrait: draw the ring.
-- Returns Geometry's fields plus scale, name (the band above the health bar), slices ({ x, w, u0, u1 }: u is the
-- share of the art's width, u0 > u1 draws it mirrored) and mirrored (the art is drawn flipped).
function Model.ArtGeometry(w, h, art, side, portrait)
  local aw, ah = art.w, art.h
  local flipArt = art.side == "RIGHT"
  -- Worked out as if the art's portrait were on the left, then turned around.
  local function nx(x) return flipArt and (aw - x) or x end
  local capNear = portrait and art.capPortrait or art.capFar
  local capFar = art.capFar
  local s = h / ah
  if (capNear + capFar) * s > w - ART_MIN_MIDDLE then s = max(0.05, (w - ART_MIN_MIDDLE) / (capNear + capFar)) end
  local oy = (h - ah * s) / 2
  local near, far = capNear * s, capFar * s
  local b0, b1 = nx(art.bars[1]), nx(art.bars[2])
  if b0 > b1 then b0, b1 = b1, b0 end
  local farGap = (aw - b1) * s
  local x0 = portrait and (near + (b0 - capNear) * s) or farGap
  local x1 = w - farGap
  local g = { pad = 0, scale = s, top = oy, barX = x0, barW = max(4, x1 - x0),
              healthY = oy + art.health.y * s, healthH = max(2, art.health.h * s),
              powerY = oy + art.power.y * s, powerH = max(1, art.power.h * s) }
  if art.name then g.name = { y = oy + art.name.y * s, h = art.name.h * s } end
  if portrait then
    local px = flipArt and (aw - art.portrait.x - art.portrait.size) or art.portrait.x
    g.portrait = { x = px * s, y = oy + art.portrait.y * s, size = art.portrait.size * s }
  end
  local cn, cf = art.capPortrait / aw, (aw - capFar) / aw
  g.slices = {
    { x = 0, w = near, u0 = portrait and 0 or 1, u1 = portrait and cn or cf },
    { x = near, w = max(0, w - near - far), u0 = cn, u1 = cf },
    { x = w - far, w = far, u0 = cf, u1 = 1 },
  }
  for _, sl in ipairs(g.slices) do
    if flipArt then sl.u0, sl.u1 = 1 - sl.u0, 1 - sl.u1 end
  end
  if side == "RIGHT" then
    for _, sl in ipairs(g.slices) do
      sl.x = w - sl.x - sl.w
      sl.u0, sl.u1 = sl.u1, sl.u0
    end
    g.barX = w - g.barX - g.barW
    if g.portrait then g.portrait.x = w - g.portrait.x - g.portrait.size end
  end
  g.mirrored = (side == "RIGHT") ~= flipArt
  return g
end

-- The elite dragon around the portrait: its box (x, y from the frame's top left, y down) for an atlas of bw x bh
-- art pixels, and whether it is drawn flipped (it is the art's, so it turns with it). nil without a portrait.
function Model.BossPlacement(g, art, side, bw, bh)
  local p = g.portrait
  if not p or not art.boss then return nil end
  local s = g.scale or 1
  local w, h = bw * s, bh * s
  local y = p.y - art.boss.dy * s
  local x
  if side == "RIGHT" then x = p.x + p.size + art.boss.dx * s - w else x = p.x - art.boss.dx * s end
  return { x = x, y = y, w = w, h = h, flip = side ~= art.side }
end

-- Small frames in the Blizzard look: the bars inside the status bar frame's rails and ends.
function Model.BarArtGeometry(w, h)
  local ends, rail = Model.BAR_ART.ends, floor(h * Model.BAR_ART.rail + 0.5)
  local inner = max(3, h - rail * 2)
  local g = { pad = rail, barX = ends, barW = max(4, w - ends * 2), healthY = rail }
  g.powerH = max(1, floor(inner * 0.22 + 0.5))
  g.healthH = max(2, inner - g.powerH - 1)
  g.powerY = rail + g.healthH + 1
  return g
end

-- The inside of a frame for its look's pieces (Model.LookPieces). o: side (the frame's portrait side), themePad
-- (Match theme: inside the theme's bar frame), art (the frame's Model.ART entry).
function Model.LookGeometry(p, w, h, o)
  o = o or {}
  local side = p.portrait and o.side or nil
  if p.art == "unit" and o.art then return Model.ArtGeometry(w, h, o.art, o.side or "LEFT", side ~= nil) end
  if p.art == "bar" then return Model.BarArtGeometry(w, h) end
  return Model.Look(p.look).geometry(w, h, side, o)
end

-- Cast bars: the status bar art in the Blizzard look when the client has it, else the theme's bar (the look's
-- castWithoutArt).
function Model.CastLook(look, barArt)
  look = Model.LookKey(look)
  local fallback = Model.LOOK[look].castWithoutArt
  if fallback and not barArt then return fallback end
  return look
end

-- The edge around aura icons (debuffs draw their dispel color over it): r, g, b, a.
function Model.AuraEdge(look)
  local c = Model.Look(look).auraEdge
  return c[1], c[2], c[3], c[4]
end

-- Combo points: n pips across width with gaps; returns the x and width of each.
function Model.Pips(n, width, gap)
  gap = gap or 3
  local w = (width - gap * (n - 1)) / n
  local out = {}
  for i = 1, n do out[i] = { x = floor((i - 1) * (w + gap) + 0.5), w = floor(w + 0.5) } end
  return out
end

-- Pet happiness (1 unhappy, 2 content, 3 happy): texture coordinates in the game's happiness icon, and words.
Model.HAPPINESS = {
  [1] = { coords = { 0.375, 0.5625, 0, 0.359375 }, text = "Unhappy", role = "poor" },
  [2] = { coords = { 0.1875, 0.375, 0, 0.359375 }, text = "Content", role = "fair" },
  [3] = { coords = { 0, 0.1875, 0, 0.359375 }, text = "Happy", role = "good" },
}
-- The tiles of a frame (offsets from its top left, y down). s: width, hpH, ppH, nameSize, valueSize; o: small,
-- portrait (a portrait tile), beside (the level in its own tile), slots (the outer column, top to bottom: any of
-- "faction", "level", "class"; beside alone means { "level" }), side ("LEFT": portrait and the column on the
-- left), column (the percent in its own column), columnWide (the column shows a number, not the percent).
Model.SIDE_SLOTS = { "faction", "level", "class" }
function Model.TilesGeometry(s, o)
  o = o or {}
  local small = o.small
  local nameH = max(small and 16 or 18, s.nameSize + (small and 8 or 12))
  local ip = small and 3 or 4                  -- the bars sit this far inside the bars tile's border
  local statsH = 4 + ip * 2 + s.hpH + (s.ppH > 0 and s.ppH + 2 or 0)
  local g = { nameH = nameH, statsH = statsH, ip = ip }
  local x = 0
  local slots = o.slots or (o.beside and { "level" }) or nil
  if slots and #slots > 0 and not small then
    -- The outer column: faction, level, class, each a tile as wide as the level's. One tile keeps the name's
    -- height at the top; more share the frame's height, overlapping by their border.
    local lw = max(27, floor(s.nameSize * 2.3 + 0.5))
    local H = nameH + statsH - 2
    local n = #slots
    local th = n == 1 and nameH or (H + 2 * (n - 1)) / n
    g.slots = {}
    for i, key in ipairs(slots) do
      g.slots[key] = { x = 0, y = (i - 1) * (th - 2), w = lw, h = th }
    end
    g.level = g.slots.level
    x = lw - 3                                   -- tiles overlap by their border, so the lines meet
  end
  if o.portrait and not small then
    local ph = nameH + statsH - 2
    g.portrait = { x = x, y = 0, w = ph - 2, h = ph }
    x = x + ph - 2 - 3
  end
  g.name = { x = x, y = 0, w = s.width, h = nameH }
  g.stats = { x = x, y = nameH - 2, w = s.width, h = statsH }
  g.total = { x = 0, y = 0, w = x + s.width, h = nameH + statsH - 2 }
  local cx = g.portrait and g.portrait.x or g.name.x
  g.core = { x = cx, y = 0, w = g.total.w - cx, h = g.total.h }
  -- The bars inside the bars tile; the percent column on their far side.
  local colW = o.column and floor(s.valueSize * (o.columnWide and Model.COLUMN_WIDTH.wide or Model.COLUMN_WIDTH.percent) + 0.5) or 0
  local bw = max(4, s.width - ip * 2 - 4 - colW)
  g.health = { x = g.stats.x + 2 + ip, y = g.stats.y + 2 + ip, w = bw, h = s.hpH }
  if s.ppH > 0 then g.power = { x = g.health.x, y = g.health.y + s.hpH + 2, w = bw, h = s.ppH } end
  if colW > 0 then g.column = { x = g.health.x + bw, y = g.health.y, w = colW, h = s.hpH } end
  -- Mirrored: portrait and level on the right, the percent column on the left of the bars.
  if o.side == "RIGHT" then
    local W = g.total.w
    for _, k in ipairs({ "portrait", "name", "stats", "core" }) do
      local r = g[k]
      if r then r.x = W - r.x - r.w end
    end
    for _, r in pairs(g.slots or {}) do r.x = W - r.x - r.w end
    local x0 = g.stats.x + 2 + ip
    if g.column then
      g.column.x = x0
      x0 = x0 + colW
    end
    g.health.x = x0
    if g.power then g.power.x = x0 end
  end
  g.side = o.side or "LEFT"
  return g
end

-- Where icons go: their own place in the layout for "default" (key: class, faction, state, leader, raid, combo),
-- given the frame's geometry (g.slots, g.portrait, g.side). "slot": its tile in the outer column.
function Model.DefaultSpot(key, g)
  local L = g.side ~= "RIGHT"
  if g.slots and g.slots[key] then return "slot" end
  if key == "class" then return "inName" end
  if key == "role" then return "nameRight" end
  if key == "faction" then
    if g.portrait then return L and "tl" or "tr" end
    return L and "tr" or "tl"
  end
  if key == "state" then return L and "tr" or "tl" end
  if key == "leader" then return L and "tl" or "tr" end
  return "t"
end

-- The top left of each icon in one spot around the core rect c (offsets, y down): sizes { { w, h }, ... } sit
-- side by side, straddling the edge they are on. Returns the list and how far they stick out (top, bottom).
function Model.SpotLayout(spot, c, sizes)
  local total, gap = 0, 3
  for i, z in ipairs(sizes) do total = total + z[1] + (i > 1 and gap or 0) end
  local first, last = spot:sub(1, 1), spot:sub(-1)
  local row = first == "t" and "top" or first == "b" and "bottom" or "mid"
  local x
  if spot == "l" then x = c.x - total * 0.6
  elseif spot == "r" then x = c.x + c.w - total * 0.4
  elseif spot == "t" or spot == "b" then x = c.x + c.w / 2 - total / 2
  elseif last == "l" then x = c.x + 4
  else x = c.x + c.w - total - 4 end
  local out, up, down = {}, 0, 0
  for i, z in ipairs(sizes) do
    local w, h = z[1], z[2]
    local y
    if row == "top" then
      y = c.y - h * 0.55
      up = max(up, h * 0.55)
    elseif row == "bottom" then
      y = c.y + c.h - h * 0.45
      down = max(down, h * 0.55)
    else
      y = c.y + c.h / 2 - h / 2
    end
    out[i] = { x = x, y = y }
    x = x + w + gap
  end
  return out, up, down
end

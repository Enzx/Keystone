-- Raid frames: the pure parts (Keystone_RaidFrames/Model.lua). Offline-only: the plugin loads on demand.
KeystoneSpec("Raid frames: sizes for the raid's size", function(T, ns)
  local M = ns.RaidModel
  T.eq(M.Band(0), 1)
  T.eq(M.Band(10), 1)
  T.eq(M.Band(11), 2)
  T.eq(M.Band(25), 2)
  T.eq(M.Band(26), 3)
  T.eq(M.Band(40), 3)
  T.eq(M.Band(nil), 1, "an unknown count is a small raid")
  local w, h, font = M.CellSize(100, 44, 12, 8, true)
  T.eq(w, 100)
  T.eq(h, 44)
  T.eq(font, 12)
  w, h, font = M.CellSize(100, 44, 12, 20, true)
  T.eq(w, 90)
  T.eq(h, 37, "85% of 44, rounded")
  T.eq(font, 12)
  w, h, font = M.CellSize(100, 44, 12, 40, true)
  T.eq(w, 80)
  T.eq(h, 31)
  T.eq(font, 11, "one size smaller above 25")
  w, h, font = M.CellSize(100, 44, 12, 40, false)
  T.eq(w, 100, "not adapting: always the size for 10")
  T.eq(h, 44)
  T.eq(font, 12)
  w, h, font = M.CellSize(32, 16, 8, 40, true)
  T.eq(w, M.MIN_W, "never below the smallest cell")
  T.eq(h, M.MIN_H)
  T.eq(font, M.MIN_FONT)
  T.eq(M.Size("large").w, 100)
  T.eq(M.Size("nonsense").value, "medium", "an unknown size is medium")
end)

KeystoneSpec("Raid frames: the grid", function(T, ns)
  local M = ns.RaidModel
  local g = M.Grid({ w = 80, h = 30, spacing = 2, direction = "columns", groups = 8, perGroup = 5 })
  local gap = M.GroupGap(2)
  T.eq(g.groups[1].x, 0)
  T.eq(g.groups[2].x, 80 + gap, "the next column, a group gap further")
  T.eq(g.cells[1][2].y, 32, "the next member below")
  T.eq(g.cells[3][5].x, 2 * (80 + gap))
  T.eq(g.cells[3][5].y, 4 * 32)
  T.eq(g.width, 8 * 80 + 7 * gap)
  T.eq(g.height, 5 * 30 + 4 * 2)
  T.eq(g.groups[1].h, g.height, "a group's box is as tall as the panel")
  local r = M.Grid({ w = 80, h = 30, spacing = 2, direction = "rows", groups = 8, perGroup = 5 })
  T.eq(r.cells[1][2].x, 82, "stacked: the next member to the right")
  T.eq(r.cells[2][1].y, 30 + gap)
  T.eq(r.width, 5 * 80 + 4 * 2)
  T.eq(r.height, 8 * 30 + 7 * gap)
  -- No cell lies outside the panel, in either direction, at any spacing.
  for _, dir in ipairs({ "columns", "rows" }) do
    for _, sp in ipairs({ 0, 2, 10 }) do
      local grid = M.Grid({ w = 72, h = 30, spacing = sp, direction = dir, groups = 8, perGroup = 5 })
      local inside = true
      for i = 1, 8 do
        for j = 1, 5 do
          local c = grid.cells[i][j]
          if c.x < 0 or c.y < 0 or c.x + c.w > grid.width or c.y + c.h > grid.height then inside = false end
        end
      end
      T.eq(inside, true, dir .. " spacing " .. sp)
    end
  end
  local point, x, y = M.HeaderFlow("columns", 3)
  T.eq(point, "TOP")
  T.eq(x, 0)
  T.eq(y, -3)
  point, x, y = M.HeaderFlow("rows", 3)
  T.eq(point, "LEFT")
  T.eq(x, 3)
  T.eq(y, 0)
end)

KeystoneSpec("Raid frames: what each way of grouping sets on a header", function(T, ns)
  local M = ns.RaidModel
  local function attrs(i, groupBy, party, byName)
    local t, names = {}, {}
    for _, a in ipairs(M.HeaderAttributes(i, groupBy, { party = party, byName = byName, point = "TOP", xOffset = 0, yOffset = -2 })) do
      t[a[1]] = a[2]
      names[a[1]] = true
    end
    return t, names
  end
  local a, names = attrs(3, "group", false)
  T.eq(a.groupFilter, "3", "group 3's header shows group 3")
  T.eq(a.groupBy, nil)
  T.eq(names.groupBy, true, "and clears a grouping left from before")
  T.eq(a.startingIndex, 1)
  T.eq(a.strictFiltering, nil, "a group number alone must not be matched strictly")
  T.eq(a.showRaid, true)
  T.eq(a.showParty, false)
  T.eq(a.showPlayer, false)
  T.eq(a.showSolo, false)
  T.eq(a.unitsPerColumn, 5, "never more than its five buttons")
  T.eq(a.maxColumns, 1)
  T.eq(a.sortMethod, "INDEX")
  T.eq(a.point, "TOP")
  T.eq(a.yOffset, -2)
  a = attrs(1, "group", true, true)
  T.eq(a.showParty, true, "Show in a party")
  T.eq(a.showPlayer, true)
  T.eq(a.sortMethod, "NAME")
  a, names = attrs(2, "role")
  T.eq(a.groupBy, "ASSIGNEDROLE")
  T.eq(a.groupingOrder, "TANK,HEALER,DAMAGER,NONE")
  T.eq(a.startingIndex, 6, "the second slice of five")
  T.eq(a.groupFilter, nil)
  T.eq(names.groupFilter, true, "and clears the group filter")
  a = attrs(8, "class")
  T.eq(a.groupBy, "CLASS")
  T.eq(a.startingIndex, 36)
  T.eq(a.groupingOrder:find("WARRIOR", 1, true) ~= nil, true)
  T.eq(a.groupingOrder:find("DRUID", 1, true) ~= nil, true)
end)

KeystoneSpec("Raid frames: names, statuses, markers, power", function(T, ns)
  local M = ns.RaidModel
  T.eq(M.ShortName("Liraelle", 5), "Lirae")
  T.eq(M.ShortName("Wren", 5), "Wren")
  T.eq(M.ShortName("\195\137owyn", 3), "\195\137ow", "an accented letter stays whole")
  T.eq(M.ShortName(nil, 5), "")
  T.eq(M.NameChars(72, 10), 11)
  T.eq(M.NameChars(30, 12), 3, "at least three")
  T.eq(M.Status(true, true, true, true), "Offline", "offline wins")
  T.eq(M.Status(false, true, true, true), "Dead")
  T.eq(M.Status(false, false, true, true), "Ghost")
  T.eq(M.Status(false, false, false, true), "AFK")
  T.eq(M.Status(false, false, false, false), nil)
  T.eq(M.GRAYED.Dead, true)
  T.eq(M.GRAYED.AFK, nil, "an AFK member keeps its color")
  local l, r, t, b = M.MarkerCoords(1)
  T.eq(l, 0)
  T.eq(r, 0.25)
  T.eq(t, 0)
  T.eq(b, 0.25)
  l, r, t, b = M.MarkerCoords(8)
  T.eq(l, 0.75)
  T.eq(t, 0.25)
  T.eq(M.MarkerCoords(0), nil)
  T.eq(M.MarkerCoords(9), nil)
  T.eq(M.MarkerCoords("1"), nil)
  T.eq(M.PowerShown("off", "HEALER"), false)
  T.eq(M.PowerShown("healers", "HEALER"), true)
  T.eq(M.PowerShown("healers", "DAMAGER"), false)
  T.eq(M.PowerShown("healers", nil), false, "no role: no bar")
  T.eq(M.PowerShown("all", nil), true)
  local p = M.CellParts(80, 30, true, 1)
  T.eq(p.health.x, 1)
  T.eq(p.power.y + p.power.h <= 29, true, "the power bar stays inside the edge")
  T.eq(p.health.h + p.power.h + 1, 28)
  T.eq(M.CellParts(80, 30, false, 0).health.h, 30)
  T.eq(M.CellParts(80, 30, false, 0).power, nil)
end)

KeystoneSpec("Raid frames: the role preset and the looks", function(T, ns)
  local M = ns.RaidModel
  T.eq(M.RoleDefault("healer", "size"), "large")
  T.eq(M.RoleDefault("healer", "power"), "healers")
  T.eq(M.RoleDefault("tank", "size"), "small")
  T.eq(M.RoleDefault("damage", "power"), "off")
  T.eq(M.RoleDefault("nonsense", "size"), "small", "an unknown role is a damage dealer's")
  for _, r in ipairs(M.ROLES) do
    T.eq(r.value == "role" or M.ROLE_DEFAULTS[r.value] ~= nil, true, r.value)
  end
  T.eq(M.ROLES[1].value, "role", "Your role first")
  T.eq(M.ROLES[1].text, "Your role")
  T.eq(M.ROLES[#M.ROLES].text, "Damage", "the unit frames' word")
  T.eq(M.ResolveRole("role", "healer"), "healer", "Your role: the role you play")
  T.eq(M.ResolveRole("role", nil), "damage", "no role: Damage")
  T.eq(M.ResolveRole("tank", "healer"), "tank", "a role picked here wins")
  T.eq(M.ResolveRole("nonsense", nil), "damage")
  T.eq(M.Look("bronze").bronze, true, "the host's bronze box")
  T.eq(M.EdgeWidth(M.Look("bronze")), M.BRONZE_EDGE)
  T.eq(M.EdgeWidth(M.Look("theme")), 1)
  T.eq(#M.HOST_LOOKS, #M.LOOK_LIST - 1, "the popover offers every look but its own Match theme")
  for _, l in ipairs(M.HOST_LOOKS) do
    T.eq(l.key ~= "theme" and type(l.label) == "string" and type(l.hint) == "string", true, tostring(l.key))
  end
  T.eq(M.EdgeWidth(M.Look("minimal")), 0)
  T.eq(M.Look("tiles").value, "theme", "a look raid cells don't have is Match theme")
  T.eq(#M.LOOKS, #M.LOOK_LIST)
  for _, l in ipairs(M.LOOK_LIST) do
    T.eq(type(l.text), "string", l.value)
    T.eq(l.bar == "theme" or l.bar == "blizzard", true, l.value .. " bar")
  end
  T.eq(M.TestKept(true, false), true)
  T.eq(M.TestKept(false, true), true)
  T.eq(M.TestKept(false, false), false)
end)

KeystoneSpec("Raid frames: bar textures", function(T, ns)
  local M = ns.RaidModel
  local function resolve(v) return v == "Keystone Soft" and "soft" or nil end
  T.eq(M.BarTexture(nil, M.Look("theme"), resolve, "theme"), "theme", "unset: the theme's")
  T.eq(M.BarTexture(nil, M.Look("blizzard"), resolve, "theme"), M.BLIZZARD_BAR, "unset in Blizzard: the game's")
  T.eq(M.BarTexture("Keystone Soft", M.Look("blizzard"), resolve, "theme"), "soft", "a pick wins in every look")
  T.eq(M.BarTexture("Keystone Soft", M.Look("bronze"), resolve, "theme"), "soft")
  T.eq(M.BarTexture("Gone", M.Look("theme"), resolve, "theme"), "theme", "a pick the client lacks: the look's")
  T.eq(M.BarTexture("Gone", M.Look("blizzard"), resolve, "theme"), M.BLIZZARD_BAR)
  T.eq(M.BarTexture("", M.Look("minimal"), resolve, "theme"), "theme", "an empty value is unset")
end)

KeystoneSpec("Raid frames: the test raid and its groups", function(T, ns)
  local M = ns.RaidModel
  for _, n in ipairs({ 10, 25, 40 }) do
    local raid = M.TestRaid(n)
    T.eq(#raid, n)
    local by = M.Arrange(raid, "group")
    local count = 0
    for g = 1, M.GROUPS do
      T.eq(#by[g] <= M.PER_GROUP, true, "group " .. g)
      count = count + #by[g]
    end
    T.eq(count, n, n .. " members, all placed")
  end
  local raid = M.TestRaid(10)
  T.eq(raid[1].leader, true)
  T.eq(raid[1].role, "TANK")
  T.eq(raid[4].dead, true)
  T.eq(raid[4].health, 0)
  T.eq(raid[8].offline, true)
  T.eq(raid[2].dispel, "Magic")
  T.eq(raid[3].far, true)
  local seen = {}
  for _, m in ipairs(M.TestRaid(40)) do seen[m.class] = true end
  local classes = 0
  for _ in pairs(seen) do classes = classes + 1 end
  T.eq(classes, 9, "every class of the game")
  T.eq(#M.TestRaid(99), M.MAX, "never more than 40")
  local byRole = M.Arrange(raid, "role")
  T.eq(byRole[1][1].role, "TANK", "tanks first")
  T.eq(byRole[1][2].role, "TANK")
  T.eq(byRole[1][3].role, "HEALER")
  T.eq(#byRole[3], 0, "ten members fill two slices")
  local byClass = M.Arrange(raid, "class")
  T.eq(byClass[1][1].class, "WARRIOR")
  local byName = M.Arrange(raid, "group", true)
  local sorted = true
  for g = 1, 2 do
    for j = 2, #byName[g] do
      if byName[g][j - 1].name > byName[g][j].name then sorted = false end
    end
  end
  T.eq(sorted, true, "by name within each group")
end)

KeystoneSpec("Raid frames: pets in the grid and their header", function(T, ns)
  local M = ns.RaidModel
  local gap = M.GroupGap(2)
  local base = M.Grid({ w = 80, h = 30, spacing = 2, direction = "columns", groups = 8, perGroup = 5 })
  T.eq(base.pets, nil, "no pets: no box")
  local g = M.Grid({ w = 80, h = 30, spacing = 2, direction = "columns", groups = 8, perGroup = 5, pets = 3 })
  T.eq(g.pets.x, base.width + gap, "after the last group, a group gap on")
  T.eq(g.pets.y, 0)
  T.eq(g.pets.w, 3 * 80 + 2 * 2, "three columns")
  T.eq(g.pets.h, base.height)
  T.eq(g.width, base.width + gap + g.pets.w, "the panel holds the pets")
  T.eq(g.height, base.height)
  T.eq(#g.pets.cells, 15)
  T.eq(g.pets.cells[2].y, 32, "down a column first")
  T.eq(g.pets.cells[6].x, g.pets.x + 82, "then the next column")
  T.eq(g.pets.cells[6].y, 0)
  local r = M.Grid({ w = 80, h = 30, spacing = 2, direction = "rows", groups = 8, perGroup = 5, pets = 3 })
  local rbase = M.Grid({ w = 80, h = 30, spacing = 2, direction = "rows", groups = 8, perGroup = 5 })
  T.eq(r.pets.y, rbase.height + gap, "stacked: below the last group")
  T.eq(r.pets.h, 3 * 30 + 2 * 2)
  T.eq(r.height, rbase.height + gap + r.pets.h)
  T.eq(r.pets.cells[2].x, 82, "along a row first")
  T.eq(r.pets.cells[6].y, r.pets.y + 32, "then the next row")
  for _, grid in ipairs({ g, r }) do
    for _, c in ipairs(grid.pets.cells) do
      T.eq(c.x >= grid.pets.x and c.y >= grid.pets.y and c.x + c.w <= grid.pets.x + grid.pets.w
        and c.y + c.h <= grid.pets.y + grid.pets.h, true, "a pet's cell inside the pets' box")
    end
  end
  local function attrs(o)
    local t, names = {}, {}
    for _, a in ipairs(M.PetHeaderAttributes(o)) do
      t[a[1]] = a[2]
      names[a[1]] = true
    end
    return t, names
  end
  local a, names = attrs({ party = false, byName = false, direction = "columns", spacing = 2 })
  T.eq(a.filterOnPet, true)
  T.eq(a.groupFilter, "1,2,3,4,5,6,7,8", "every group's pets")
  T.eq(a.unitsPerColumn * a.maxColumns, M.PET_MAX, "never more than its buttons")
  T.eq(a.point, "TOP")
  T.eq(a.columnAnchorPoint, "LEFT", "columns to the right")
  T.eq(a.sortMethod, "INDEX")
  T.eq(names.groupBy, true, "clears a grouping")
  a = attrs({ party = true, byName = true, direction = "rows", spacing = 3 })
  T.eq(a.point, "LEFT")
  T.eq(a.xOffset, 3)
  T.eq(a.columnAnchorPoint, "TOP", "stacked: rows below each other")
  T.eq(a.showParty, true)
  T.eq(a.sortMethod, "NAME")
  T.eq(M.PetToken("player"), "pet")
  T.eq(M.PetToken("party3"), "partypet3")
  T.eq(M.PetToken("raid27"), "raidpet27")
  T.eq(M.PetToken("target"), nil)
  T.eq(M.PetToken(nil), nil)
end)

KeystoneSpec("Raid frames: one panel per group", function(T, ns)
  local M = ns.RaidModel
  T.eq(M.GroupPanel(3), "raid.group3")
  T.eq(M.GroupPanel(M.PETS), "raid.pets")
  T.eq(#M.HeaderKeys(false), 8)
  local keys = M.HeaderKeys(true)
  T.eq(#keys, 9)
  T.eq(keys[9], M.PETS, "the pets last")
  local d = M.GroupPanelDefault(1, "columns", 2)
  T.eq(d.rel, M.PANEL, "group 1 starts where the one panel is")
  T.eq(d.point, "TOPLEFT")
  T.eq(d.relPoint, "TOPLEFT")
  T.eq(d.x, 0)
  d = M.GroupPanelDefault(4, "columns", 2)
  T.eq(d.rel, "raid.group3", "docked to the group before")
  T.eq(d.relPoint, "TOPRIGHT")
  T.eq(d.x, M.GroupGap(2), "a group gap away, as in the one panel")
  d = M.GroupPanelDefault(2, "rows", 4)
  T.eq(d.relPoint, "BOTTOMLEFT", "stacked: under the one before")
  T.eq(d.y, -M.GroupGap(4))
  d = M.GroupPanelDefault(M.PETS, "columns", 2)
  T.eq(d.rel, "raid.group8", "the pets after the last group")
  -- The chain puts every panel where its group stood in the one panel.
  local g = M.Grid({ w = 72, h = 30, spacing = 2, direction = "columns", groups = 8, perGroup = 5, pets = 3 })
  local x = 0
  for i = 1, 8 do
    T.eq(g.groups[i].x, x, "group " .. i)
    x = x + g.groups[i].w + M.GroupPanelDefault(i + 1 <= 8 and i + 1 or M.PETS, "columns", 2).x
  end
  T.eq(g.pets.x, x, "the pets")
end)

KeystoneSpec("Raid frames: status words and health text", function(T, ns)
  local M = ns.RaidModel
  T.eq(M.Status(false, true, false, false, true), "Feign Death", "a feigning hunter reads as dead to the game")
  T.eq(M.Status(true, false, false, false, true), "Offline", "offline still wins")
  T.eq(M.Status(false, true, false, false, false, true), "Resurrecting")
  T.eq(M.Status(false, false, true, false, false, true), "Resurrecting", "a ghost too")
  T.eq(M.Status(false, false, false, false, false, true), nil, "nothing to resurrect alive")
  T.eq(M.GRAYED.Resurrecting, true)
  T.eq(M.GRAYED["Feign Death"], nil, "a feigning member keeps its color")
  local F = ns.Format
  T.eq(M.HealthText("percent", 50, 200, F.Short, F.MINUS), "25%")
  T.eq(M.HealthText("percent", 1, 0, F.Short, F.MINUS), "", "no maximum: nothing")
  T.eq(M.HealthText("missing", 200, 200, F.Short, F.MINUS), "", "full: empty")
  T.eq(M.HealthText("missing", 150, 200, F.Short, F.MINUS), F.MINUS .. "50")
  T.eq(M.HealthText("missing", 1000, 13500, F.Short, F.MINUS), F.MINUS .. F.Short(12500))
  T.eq(M.HealthText("current", 4321, 5000, F.Short, F.MINUS), F.Short(4321))
  T.eq(M.HealthText("off", 1, 2, F.Short, F.MINUS), "")
  T.eq(M.HealthText("percent", nil, 2, F.Short, F.MINUS), "", "not a number: nothing")
  T.eq(#M.HEALTH_TEXTS, 4)
  T.eq(M.HEALTH_TEXTS[#M.HEALTH_TEXTS].text, "Off", "Off last")
  T.eq(M.CENTRE_MODES[#M.CENTRE_MODES].value, "off", "Off last")
  T.eq(M.POWER_MODES[#M.POWER_MODES].value, "off", "Off last")
end)

KeystoneSpec("Raid frames: icons on a cell", function(T, ns)
  local M = ns.RaidModel
  local insets = { top = 2, bottom = 6, side = 2 }
  local p = M.PlaceIcons({
    { id = "role", place = "tl", w = 10, h = 10 }, { id = "lead", place = "tl", w = 10, h = 10 },
    { id = "marker", place = "tr", w = 10, h = 10 }, { id = "buffs", place = "tr", w = 20, h = 8 },
    { id = "ready", place = "middle", w = 14, h = 14 },
    { id = "a", place = "b", w = 10, h = 10 }, { id = "b", place = "b", w = 6, h = 6 },
  }, insets, 1)
  T.eq(p.role.point, "TOPLEFT")
  T.eq(p.role.x, 2)
  T.eq(p.role.y, -2)
  T.eq(p.lead.x, 2 + 10 + 1, "the second at a spot beside the first")
  T.eq(p.marker.point, "TOPRIGHT")
  T.eq(p.marker.x, -2)
  T.eq(p.buffs.x, -(2 + 10 + 1), "from a right spot to the left")
  T.eq(p.ready.point, "CENTER")
  T.eq(p.ready.x, 0)
  T.eq(p.ready.y, 0)
  T.eq(p.a.point, "BOTTOM")
  T.eq(p.a.y, 6, "clear of the bottom inset")
  T.eq(p.a.x, -17 / 2 + 5, "centred as a line")
  T.eq(p.b.x, -17 / 2 + 11 + 3)
  T.eq(M.PlaceIcons({ { id = "x", place = "nonsense", w = 4, h = 4 } }, insets, 1).x.point, "CENTER",
    "an unknown place is the middle")
  local point, h, v = M.SpotPoint("br")
  T.eq(point, "BOTTOMRIGHT")
  T.eq(h, -1)
  T.eq(v, -1)
  local w, bh = M.BuffBox(3, 10)
  T.eq(w, 30 + 2 * M.BuffGap(10))
  T.eq(bh, 10)
  T.eq(M.BuffBox(1, 12), 12)
  T.eq(M.CentreSize(18, 30), 18)
  T.eq(M.CentreSize(18, 20), 16, "never taller than the cell leaves room for")
  T.eq(M.CentreShown("off", { type = "Magic", mine = true }), false)
  T.eq(M.CentreShown("mine", { type = "Magic", mine = true }), true)
  T.eq(M.CentreShown("mine", { type = "none", mine = false }), false)
  T.eq(M.CentreShown("any", { type = "none", mine = false }), true)
  T.eq(M.CentreShown("any", nil), false)
  T.eq(M.CENTRE_FILTER.mine, "HARMFUL|RAID", "only filters proven on this client")
  T.eq(M.CENTRE_FILTER.any, "HARMFUL")
  T.eq(M.BUFF_FILTER, "HELPFUL|PLAYER")
end)

KeystoneSpec("Raid frames: the role preset's new marks, the test raid's pets, debuffs and buffs", function(T, ns)
  local M = ns.RaidModel
  T.eq(M.RoleDefault("tank", "centre"), "any")
  T.eq(M.RoleDefault("healer", "centre"), "mine")
  T.eq(M.RoleDefault("damage", "centre"), "off")
  T.eq(M.RoleDefault("healer", "buffs"), true)
  T.eq(M.RoleDefault("tank", "buffs"), false)
  T.eq(M.RoleDefault("damage", "buffs"), false)
  local raid = M.TestRaid(40)
  local pets = M.TestPets(raid)
  T.eq(#pets > 0 and #pets <= M.PET_MAX, true, "a few pets, never more than the header shows")
  for _, p in ipairs(pets) do
    local owner = raid[p.owner]
    T.eq(owner.class == "HUNTER" or owner.class == "WARLOCK", true, p.name)
    T.eq(owner.offline or owner.dead or owner.ghost or false, false, p.name .. "'s owner is there")
    T.eq(type(p.maxHealth), "number")
  end
  T.eq(#M.TestPets(M.TestRaid(10)), 2, "the 10 member raid's hunter and warlock")
  local byName = M.ArrangePets(pets, true)
  T.eq(#byName, #pets)
  local sorted = true
  for i = 2, #byName do if byName[i - 1].name > byName[i].name then sorted = false end end
  T.eq(sorted, true, "pets by name")
  local many = {}
  for i = 1, 30 do many[i] = { index = i, name = "P" .. i } end
  T.eq(#M.ArrangePets(many), M.PET_MAX, "at most what the header shows")
  local ten = M.TestRaid(10)
  T.eq(ten[2].debuff.type, "Magic")
  T.eq(ten[2].debuff.mine, true)
  T.eq(ten[3].debuff.type, "none", "an untyped debuff for Any")
  T.eq(ten[3].dispel, nil, "the highlight shows typed debuffs only")
  T.eq(type(ten[2].debuff.icon), "string")
  T.eq(ten[5].buffs, 3)
  local feign, res = false, false
  for _, m in ipairs(raid) do
    if m.feign then feign = true end
    if m.res then res = m.dead or m.ghost end
  end
  T.eq(feign, true, "someone feigns death")
  T.eq(res, true, "a dead member is being resurrected")
end)

-- The plugin's options and routes, read from its files as the game loads them, on the offline host (as
-- tests/specs/Routes.lua loads every plugin): the design language's rules over every option (DESIGN-LANGUAGE §9),
-- the vocabulary it shares with the unit frames, and a burst of setting changes batched into one next-frame pass.
KeystoneSpec("Raid frames: the options follow the settings rules, and changes run once a frame", function(T)
  local root = debug.getinfo(1, "S").source:match("^@(.-)Keystone[/\\]tests[/\\]specs[/\\][^/\\]+%.lua$") or ""
  local Host = assert(loadfile(root .. "Keystone/tests/host.lua"))(root)
  local h = Host.New()
  -- A value that answers everything, for what the files touch of the game at load.
  local sponge
  local mt = {}
  mt.__index = function() return sponge end
  mt.__call = function() return sponge end
  sponge = setmetatable({}, mt)
  local env = setmetatable({}, { __index = function(_, k)
    local v = h.env[k]
    if v ~= nil then return v end
    return sponge
  end })
  env._G = env
  env.CreateFrame = function() return sponge end
  env.LibStub = function() return h.K end
  local ns = {}
  for _, f in ipairs(Host.Toc("Keystone_RaidFrames").files) do
    local chunk = assert(loadfile(root .. f))
    setfenv(chunk, env)
    chunk("Keystone_RaidFrames", ns)
  end
  local P = ns.Plugin
  T.ok(P and type(P.routes) == "table", "the plugin and its routes")

  local byKey, sections, section, inVisibility = {}, {}, nil, {}
  local function walk(list)
    for _, o in ipairs(list) do
      if o.type == "header" then
        section = o.label
        sections[#sections + 1] = o.label
      elseif o.type == "group" then
        walk(o.children)
      else
        if o.key then byKey[o.key] = o end
        if section == "Visibility" and o.key then inVisibility[#inVisibility + 1] = o.key end
        local hint = o.hint
        if type(hint) == "string" then
          local name = tostring(o.key or o.label)
          T.ok(not hint:find("%. "), name .. ": no sentence inside a hint (" .. hint .. ")")
          T.ok(not hint:find("%.$"), name .. ": no period at a hint's end")
          T.ok(#hint <= 120, name .. ": a short hint (" .. #hint .. ")")
        end
        -- (the text block's percent Size row is the host's own label, drawn without its "(%)")
        if not o.percent then T.ok(not tostring(o.label):find("%(%%%)"), tostring(o.key) .. ": no (%) in a label") end
        local values = o.values
        if type(values) == "table" then
          for i, v in ipairs(values) do
            if v.value == "off" then T.eq(i, #values, tostring(o.key) .. ": Off is the last choice") end
          end
        end
      end
    end
  end
  walk(P.options)
  T.eq(table.concat(sections, ","), "Look,Content,Layout,Auras,Highlights,Indicators,Visibility,Advanced", "the sections")
  T.eq(table.concat(inVisibility, ","),
    "visibility,idleAlpha,rangeFade,rangeAlpha,showTooltip,tooltipCombat,hideBlizzard,reset", "the Visibility rows")
  for _, gone in ipairs({ "hlMouse", "heals", "iconRole", "placeRole", "iconLeader", "iconMarker", "iconReady", "buffPlace" }) do
    T.eq(byKey[gone], nil, gone .. " is gone (it resets)")
  end
  -- The vocabulary shared with the unit frames.
  for key, label in pairs({ hoverLight = "Light under the mouse", roleIcon = "Role icon", roleIconPlace = "Role icon place",
      leaderIcon = "Leader and assist", raidMarker = "Raid marker", incomingHeals = "Incoming heals", absorbs = "Shields",
      healthColor = "Health color", healthCustom = "Custom health color", bgAlpha = "Background opacity",
      tooltipCombat = "Tooltips in combat" }) do
    T.eq(byKey[key] and byKey[key].label, label, key)
  end
  T.eq(byKey.bgAlpha.default, 0.85, "the preset's background opacity")
  -- Bar textures: texture values of kind statusbar, unset by default (the look's), restyling every cell.
  for key, label in pairs({ healthTexture = "Health bar texture", powerTexture = "Power bar texture" }) do
    local o = byKey[key]
    T.eq(o and { o.label, o.type, o.kind, o.default == nil, o.refresh },
      { label, "texture", "statusbar", true, "cells" }, key)
  end
  T.eq(byKey.powerTexture.requires, { key = "power", isNot = "off", reason = "turn on Power bar first" },
    "Power bar texture is muted while no power bar shows")
  T.eq(byKey.hoverStrength.max, 1, "the light's strength is a share")
  T.eq(byKey.rangeAlpha.default, 0.4)
  T.eq(byKey.setupFor.default, "role", "Your role by default")
  T.eq(byKey.look.hidden, true, "the look is picked in the style popover")
  T.eq(P.options[2].type, "element", "Look's first row: the element's look")
  local per = function(mode) return function(k) if k == "panels" then return mode end end end
  T.eq(P.options[2].panel(nil, per("one")), "raid.frames", "the one panel")
  T.eq(P.options[2].panel(nil, per("group")), "raid.group1", "One per group: the first group's panel")
  for key, o in pairs(byKey) do
    if type(o.disabled) == "function" then T.ok(true, key) end
    if o.refresh ~= nil then T.ok(type(P.routes[o.refresh]) == "function", key .. ": route " .. tostring(o.refresh)) end
  end

  -- A burst of changes: marked, then done once on the next frame.
  local timers, calls = {}, {}
  P.ctx = { After = function(_, _, fn) timers[#timers + 1] = fn return {} end,
    Secure = function(_, fn) fn() end, Get = function() return nil end }
  P.enabled = true
  for _, name in ipairs({ "RegisterPowerEvents", "RegisterPetEvents", "SyncLooks", "ApplyHeaders", "PlaceAllAuras",
      "ApplyBlizzard", "ApplyVisibility", "RestyleAll", "FillPreview" }) do
    P[name] = function() calls[name] = (calls[name] or 0) + 1 end
  end
  P.pending, P.flushTimer = {}, nil
  for _ = 1, 20 do P.routes.cells(P) end
  P.routes.layout(P)
  P.routes.places(P)
  T.eq(#timers, 1, "one pass on the next frame")
  timers[1]()
  T.eq(calls.RestyleAll, 1, "every cell restyled once")
  T.eq(calls.ApplyHeaders, 1, "the headers once")
  T.eq(calls.PlaceAllAuras, nil, "the headers place the aura icons themselves")
  T.eq(calls.RegisterPowerEvents, nil, "a layout change doesn't register the power events again")
  P.routes.power(P)
  timers[2]()
  T.eq(calls.RegisterPowerEvents, 1, "Power bar does")
  T.eq(calls.PlaceAllAuras, 1, "and moves the icons by the bar's room")
  P.enabled, P.ctx = nil, nil
end)

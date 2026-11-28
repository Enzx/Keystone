-- Keystone_ActionBars: the pure part of the other bars (docs/ACTIONBARS.md §4.8): which of the game's micro buttons
-- the micro menu holds and in what order, which bag buttons the bag bar holds, a row-by-row layout for buttons of
-- different sizes (the bags' and the micro buttons'), and the totem bar's slots, cells and page. No game API here:
-- the specs run it in LuaJIT (Keystone/tests/specs/ActionBarsOther.lua); the bars' files pass in what the client has.
local _, ns = ...
local M = {}
ns.OtherModel = M

-- Micro menu ------------------------------------------------------------------------------------------------------
-- WoW: Forever's micro buttons in the game's order (§2.1). Help and Store share a spot: Store's, with Help shown
-- while Store is hidden.
M.MICRO = { "CharacterMicroButton", "ProfessionMicroButton", "SpellbookMicroButton", "TalentMicroButton",
  "LegacyMicroButton", "QuestLogMicroButton", "GuildMicroButton", "LFDMicroButton", "CollectionsMicroButton",
  "HelpMicroButton", "StoreMicroButton", "MainMenuMicroButton" }
M.HELP, M.STORE = "HelpMicroButton", "StoreMicroButton"

-- The micro menu's cells: the names of the buttons the client has (exists(name) -> true), one per cell, in the
-- game's order, and the buttons that sit on another's cell ({ [HELP] = STORE } while both exist).
function M.MicroButtons(exists)
  exists = exists or function() return true end
  local both = exists(M.HELP) and exists(M.STORE)
  local cells, shared = {}, {}
  for _, name in ipairs(M.MICRO) do
    if exists(name) then
      if both and name == M.HELP then shared[name] = M.STORE else cells[#cells + 1] = name end
    end
  end
  return cells, shared
end

-- Bags ----------------------------------------------------------------------------------------------------------------
M.KEYRING, M.REAGENT, M.BACKPACK = "KeyRingButton", "CharacterReagentBag0Slot", "MainMenuBarBackpackButton"
M.BAGS = { "CharacterBag3Slot", "CharacterBag2Slot", "CharacterBag1Slot", "CharacterBag0Slot" }

-- Every bag button the bar may hold, whatever is shown (for giving them back).
function M.AllBags()
  local out = { M.KEYRING, M.REAGENT }
  for _, n in ipairs(M.BAGS) do out[#out + 1] = n end
  out[#out + 1] = M.BACKPACK
  return out
end

-- The bag bar's buttons in the game's order (keyring, reagent bag, bags 3 to 0, backpack), from the settings
-- (opts: oneBag, keyring, reagent) and what the client has (has(name) -> true). One bag keeps the backpack only of
-- the four bags; the keyring and the reagent bag follow their own settings.
function M.BagOrder(opts, has)
  opts = opts or {}
  has = has or function() return true end
  local out = {}
  if opts.keyring ~= false and has(M.KEYRING) then out[#out + 1] = M.KEYRING end
  if opts.reagent ~= false and has(M.REAGENT) then out[#out + 1] = M.REAGENT end
  if not opts.oneBag then
    for _, n in ipairs(M.BAGS) do if has(n) then out[#out + 1] = n end end
  end
  if has(M.BACKPACK) then out[#out + 1] = M.BACKPACK end
  return out
end

-- Rows of buttons of different sizes ------------------------------------------------------------------------------
-- sizes: one { w, h } per button, in order; perRow per row, spacing between buttons and rows; valign where a smaller
-- button sits in its row ("top", "middle", "bottom"). Returns each button's offset from the top left ({ x, y }, y
-- downward) and the whole width and height.
function M.Flow(sizes, perRow, spacing, valign)
  local n = #sizes
  perRow = math.max(1, math.floor(perRow or n))
  spacing = spacing or 0
  local out, rowW, rowH = {}, {}, {}
  for i = 1, n do
    local r = math.floor((i - 1) / perRow) + 1
    local s = sizes[i]
    rowW[r] = (rowW[r] and (rowW[r] + spacing) or 0) + s[1]
    rowH[r] = math.max(rowH[r] or 0, s[2])
  end
  local tops, y = {}, 0
  for r = 1, #rowH do
    tops[r] = y
    y = y + rowH[r] + spacing
  end
  local x, w = 0, 0
  for i = 1, n do
    local r, c = math.floor((i - 1) / perRow) + 1, (i - 1) % perRow
    if c == 0 then x = 0 end
    local s = sizes[i]
    local dy = 0
    if valign == "middle" then dy = (rowH[r] - s[2]) / 2 elseif valign == "bottom" then dy = rowH[r] - s[2] end
    out[i] = { x = x, y = tops[r] + dy }
    x = x + s[1] + spacing
  end
  for r = 1, #rowW do w = math.max(w, rowW[r]) end
  return out, w, #rowH > 0 and (y - spacing) or 0
end

-- The buttons per row a width holds, for buttons cellW wide (the mover's grip, for bars whose count is the game's).
function M.FitRow(w, cellW, spacing, n)
  spacing = spacing or 0
  local per = math.floor((w + spacing) / (cellW + spacing) + 1e-6)
  return math.max(1, math.min(n or per, per))
end

-- Totems --------------------------------------------------------------------------------------------------------------
M.TOTEM_PAGES = 3   -- the multi-cast page has three sets of four totems
M.TOTEM_SLOTS = 4
M.TOTEM_CELLS = 6   -- summon, four totems, recall: the bar is always six buttons wide
-- The slots in the order the game shows them (earth, fire, water, air), when the client has no order of its own.
M.SLOT_ORDER = { 2, 1, 3, 4 }
M.SLOT_NAMES = { "Fire", "Earth", "Water", "Air" }

-- The action slot of totem slot `slot` on page `page` of the multi-cast bar (the game's page barIndex).
function M.TotemAction(barIndex, page, slot)
  return (barIndex - 1) * 12 + (page - 1) * M.TOTEM_SLOTS + slot
end

-- Every slot's action on a page: { [slot] = action }.
function M.TotemSlots(barIndex, page)
  local out = {}
  for slot = 1, M.TOTEM_SLOTS do out[slot] = M.TotemAction(barIndex, page, slot) end
  return out
end

-- Which cell each button takes. shown: { summon = bool, recall = bool, [slot] = bool }; order: the slots in display
-- order (default SLOT_ORDER). The shown buttons fill the cells from the left (summon, the slots, recall); the
-- hidden ones have none. Returns the keys in display order, key -> cell (or nil), and how many are shown; the bar
-- is TOTEM_CELLS wide whatever is shown.
function M.TotemLayout(shown, order)
  shown = shown or {}
  order = order or M.SLOT_ORDER
  local keys = { "summon" }
  for _, slot in ipairs(order) do keys[#keys + 1] = slot end
  keys[#keys + 1] = "recall"
  local cells, n = {}, 0
  for _, k in ipairs(keys) do
    if shown[k] then
      n = n + 1
      cells[k] = n
    end
  end
  return keys, cells, n
end

-- The bar's size at a button size and spacing: always six cells, one row.
function M.TotemSize(size, spacing)
  return M.TOTEM_CELLS * size + (M.TOTEM_CELLS - 1) * spacing, size
end

-- The page to show: the one picked if its summon spell is known (known(page) -> true), else the first known, else 1.
function M.TotemPage(wanted, known)
  wanted = math.floor(tonumber(wanted) or 1)
  if wanted < 1 or wanted > M.TOTEM_PAGES then wanted = 1 end
  known = known or function() return true end
  if known(wanted) then return wanted end
  for p = 1, M.TOTEM_PAGES do if known(p) then return p end end
  return 1
end

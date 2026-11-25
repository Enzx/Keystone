-- Keystone: the first-run style prompt (ARCHITECTURE §9.1, phase 4). Once per account, on the first login with
-- Keystone: a small window with preview cards for four themes (the theme gallery's own cards). One click uses that
-- theme (with Undo) and closes it; "Decide later" closes it. Either way it doesn't come back (the account flag
-- KeystoneDB.global.welcomed); /ks welcome opens it again.
--
-- It never shows over combat or a loading screen: it waits until the player is in the world, out of combat, a
-- moment after loading. If combat or a loading screen starts while it is open, it steps aside and comes back after.
local _, ns = ...
local Theme, W, Storage, Bus = ns.Theme, ns.Widgets, ns.Storage, ns.Bus
local Welcome = {}
ns.Welcome = Welcome

Welcome.THEMES = { "Modern Dark", "Blizzard", "Quest Log", "Professions" }
local CARD_W, CARD_H, GAP, COLS = 196, 132, 12, 2
local SETTLE = 2 -- seconds after the loading screen before it shows

-- Whether it may show now. Pure, for the specs: wanted (not yet decided, or asked for), and nothing in the way.
function Welcome.CanShow(wanted, inCombat, loading)
  return wanted and not inCombat and not loading or false
end

local function decided() return Storage.db and Storage.db.global.welcomed == true end

function Welcome:Build()
  if self.frame then return self.frame end
  local cols, rows = COLS, math.ceil(#Welcome.THEMES / COLS)
  local gridW = cols * CARD_W + (cols - 1) * GAP
  local f = W.Panel(UIParent, { name = "KeystoneWelcome", title = "Welcome to Keystone", width = gridW + 40,
    height = 26 + 54 + rows * CARD_H + (rows - 1) * GAP + 60, strata = "DIALOG", closable = true, movable = true })
  f:Hide()
  f:EnableMouse(true)
  f:SetToplevel(true)
  f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
  tinsert(UISpecialFrames, "KeystoneWelcome")
  self.frame = f
  local body = f.body

  local intro = W.Text(body, "body", "text")
  intro:SetPoint("TOPLEFT")
  intro:SetPoint("RIGHT", body, "RIGHT")
  intro:SetJustifyH("LEFT")
  intro:SetWordWrap(true)
  intro:SetText("Pick a look for Keystone's windows and bars.")
  local sub = W.Text(body, "small", "textMuted")
  sub:SetPoint("TOPLEFT", intro, "BOTTOMLEFT", 0, -4)
  sub:SetPoint("RIGHT", body, "RIGHT")
  sub:SetJustifyH("LEFT")
  sub:SetWordWrap(true)
  sub:SetText("You can change it any time: /ks, Appearance. In /ks move, click an element to give it a look of its own.")

  local grid = CreateFrame("Frame", nil, body)
  grid:SetPoint("TOP", sub, "BOTTOM", 0, -12) -- centered under the text, which spans the body
  grid:SetSize(gridW, rows * CARD_H + (rows - 1) * GAP)
  self.cards = {}
  local i = 0
  for _, name in ipairs(Welcome.THEMES) do
    if Theme.themes[name] then
      local card = ns.Manager:ThemeCard(grid, name, function(picked) Welcome:Pick(picked) end)
      local col, row = i % cols, math.floor(i / cols)
      card:SetPoint("TOPLEFT", col * (CARD_W + GAP), -row * (CARD_H + GAP))
      self.cards[#self.cards + 1] = card
      i = i + 1
    end
  end

  local later = W.Button(body, "Decide later", "default", function() Welcome:Close() end)
  later:SetPoint("BOTTOMRIGHT")

  -- Closed by the player (a card, Decide later, the close button, Escape): decided, it doesn't come back.
  -- Stepping aside for combat or a loading screen is not a decision.
  f:HookScript("OnHide", function()
    if Welcome.stepping then return end
    Storage.db.global.welcomed = true
    Welcome.wanted = false
  end)
  f:HookScript("OnShow", function()
    for _, card in ipairs(Welcome.cards) do card:SetSelected(card.themeName == Theme:Name()) end
  end)
  return f
end

function Welcome:Pick(name)
  if InCombatLockdown() then return end
  ns.Manager:PickTheme(name)
  self:Close()
end

function Welcome:Close()
  if self.frame and self.frame:IsShown() then self.frame:Hide() end
end

-- Shows it when it may (Welcome.CanShow); otherwise it waits for the next chance.
function Welcome:Try()
  if not Welcome.CanShow(self.wanted, InCombatLockdown(), self.loading) then return end
  if self.frame and self.frame:IsShown() then return end
  self:Build():Show()
end

-- Steps aside (combat, a loading screen) without counting as a decision.
function Welcome:StepAside()
  if not (self.frame and self.frame:IsShown()) then return end
  self.stepping = true
  self.frame:Hide()
  self.stepping = false
end

-- /ks welcome: open it again, now or after combat.
function Welcome:Open()
  self.wanted = true
  if InCombatLockdown() then
    ns.Feedback:Toast({ text = "The style prompt opens after combat", kind = "info", priority = "high" })
    return
  end
  self:Try()
end

-- At login, after the plugins are up: wait for the world, then ask once.
function Welcome:Init()
  self.wanted = not decided()
  self.loading = true
  Bus:RegisterEvent(nil, "PLAYER_ENTERING_WORLD", function()
    self.loading = false
    C_Timer.After(SETTLE, function() Welcome:Try() end)
  end)
  -- The loading screen events, where the client has them (without them entering the world is the signal).
  local valid = not (C_EventUtils and C_EventUtils.IsEventValid) or C_EventUtils.IsEventValid("LOADING_SCREEN_ENABLED")
  if valid then
    Bus:RegisterEvent(nil, "LOADING_SCREEN_ENABLED", function()
      self.loading = true
      self:StepAside()
    end)
    Bus:RegisterEvent(nil, "LOADING_SCREEN_DISABLED", function()
      self.loading = false
      C_Timer.After(SETTLE, function() Welcome:Try() end)
    end)
  end
  Bus:RegisterEvent(nil, "PLAYER_REGEN_DISABLED", function() Welcome:StepAside() end)
  Bus:RegisterEvent(nil, "PLAYER_REGEN_ENABLED", function() C_Timer.After(1, function() Welcome:Try() end) end)
end

-- Keystone unit frames: hiding Blizzard's own unit, cast and party frames, and putting them back.
local _, U = ...
local Model, P = U.Model, U.Plugin
local SHOW_KEY = U.Shared.SHOW_KEY
local castOn = U.Shared.castOn

-- Blizzard's frames ------------------------------------------------------------------------------------------
-- Hidden by parking them on a hidden parent (their own events still run); put back on their own parent, or on
-- UIParent while that parent is parked, when the option or the frame is turned off. Out of combat only.
local BLIZZARD = {
  player = { "PlayerFrame" }, target = { "TargetFrame", "ComboFrame" }, targettarget = { "TargetFrameToT" },
  focus = { "FocusFrame" }, focustarget = { "FocusFrameToT" }, pet = { "PetFrame" },
}
local BLIZZARD_CAST = { "PlayerCastingBarFrame", "CastingBarFrame" }
-- Party: the Edit Mode party frame (its members are its children), the raid-style party frames, and the old
-- standalone member frames on clients that still have them. Names are checked: a client without one skips it.
local BLIZZARD_PARTY = { "PartyFrame", "CompactPartyFrame", "PartyMemberFrame1", "PartyMemberFrame2", "PartyMemberFrame3",
  "PartyMemberFrame4" }

function P:ApplyBlizzard()
  local ctx = self.ctx
  self.parking = self.parking or CreateFrame("Frame", nil, UIParent)
  self.parking:Hide()
  self.parents = self.parents or {}
  local on = ctx:Get("hideBlizzard")
  local function apply(frame, hide)
    if not frame or not frame.SetParent then return end
    if not self.parents[frame] then
      if not hide then return end
      self.parents[frame] = frame:GetParent() or UIParent
    end
    if hide then
      frame:SetParent(self.parking)
    else
      local parent = self.parents[frame]
      if parent ~= UIParent and parent:GetParent() == self.parking then parent = UIParent end
      frame:SetParent(parent)
    end
  end
  for _, def in ipairs(Model.FRAMES) do
    local hide = on and ctx:Get(SHOW_KEY[def.id])
    for _, name in ipairs(BLIZZARD[def.id]) do apply(_G[name], hide) end
  end
  local hideCast = on and castOn(self, "player")
  for _, name in ipairs(BLIZZARD_CAST) do apply(_G[name], hideCast) end
  local hideParty = on and ctx:Get("showParty")
  local partyFrame = _G.PartyFrame
  for _, name in ipairs(BLIZZARD_PARTY) do
    local frame = _G[name]
    -- Members inside PartyFrame go with it; parking them too would only make restoring harder.
    if frame and (name == "PartyFrame" or not partyFrame or frame:GetParent() ~= partyFrame) then apply(frame, hideParty) end
  end
end

-- Blizzard may make its raid-style party frame only once you join a group: hide it then (out of combat; in combat
-- it waits for the next roster change).
function P:CatchBlizzardParty()
  local ctx = self.ctx
  if InCombatLockdown() or not ctx:Get("hideBlizzard") or not ctx:Get("showParty") then return end
  for _, name in ipairs(BLIZZARD_PARTY) do
    local frame = _G[name]
    if frame and self.parents and not self.parents[frame] and (name == "PartyFrame" or frame:GetParent() ~= _G.PartyFrame) then
      self:ApplyBlizzard()
      return
    end
  end
end

function P:RestoreBlizzard()
  if not self.parents then return end
  for frame, parent in pairs(self.parents) do
    if parent ~= UIParent and parent:GetParent() == self.parking then parent = UIParent end
    frame:SetParent(parent)
  end
  -- Parents first parked, children second: a second pass puts children back on their own (now restored) parent.
  for frame, parent in pairs(self.parents) do frame:SetParent(parent) end
end

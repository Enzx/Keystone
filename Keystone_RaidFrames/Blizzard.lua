-- Keystone raid frames: hiding Blizzard's raid frames and giving them back.
--
-- Blizzard's raid frames live in CompactRaidFrameContainer (X-Perl turns the same frame off on this client). It is
-- parked on a hidden frame, so it and its members stay out of sight while their own events still run, and put back
-- on its own parent when the setting is turned off or the plugin is disabled. The raid manager beside it (markers,
-- ready check) is left alone. Its members are secure frames, so this runs out of combat only (callers use
-- ctx:Secure). A client without the frame skips it.
local _, R = ...
local P = R.Plugin

local BLIZZARD_RAID = { "CompactRaidFrameContainer" }

-- Hidden while the plugin is enabled and the setting is on; otherwise back on its own parent.
function P:ApplyBlizzard()
  self.parking = self.parking or CreateFrame("Frame", nil, UIParent)
  self.parking:Hide()
  self.parents = self.parents or {}
  local hide = self.enabled and self.ctx:Get("hideBlizzard")
  for _, name in ipairs(BLIZZARD_RAID) do
    local frame = _G[name]
    if frame and frame.SetParent then
      if hide then
        if not self.parents[frame] then self.parents[frame] = frame:GetParent() or UIParent end
        frame:SetParent(self.parking)
      elseif self.parents[frame] then
        frame:SetParent(self.parents[frame])
        self.parents[frame] = nil
      end
    end
  end
end

-- Blizzard may make its raid frames only when you first join a raid: park them then (out of combat; in combat the
-- next roster change after it does).
function P:CatchBlizzard()
  if InCombatLockdown() or not self.enabled or not self.ctx:Get("hideBlizzard") then return end
  for _, name in ipairs(BLIZZARD_RAID) do
    local frame = _G[name]
    if frame and not (self.parents and self.parents[frame]) then
      self:ApplyBlizzard()
      return
    end
  end
end

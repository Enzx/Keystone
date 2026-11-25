-- Keystone: curated compatibility knowledge that manifests cannot express.
-- kind = "exclusive": both loaded is a real conflict for `capability` (resolver offers to disable the loser).
-- kind = "overlap":   both enabled duplicates a feature; shown as a hint only.
local _, ns = ...

ns.KnownConflicts = {
  {
    kind = "exclusive", capability = "chat.frame", addons = { "Prat-3.0", "Chattynator" },
    note = "Prat-3.0 and Chattynator both replace chat. Running both duplicates features and can break chat.",
  },
  {
    kind = "overlap", addons = { "XPForever", "Keystone_XPBar" },
    note = "XPForever and Keystone XP Bar both show an experience bar.",
  },
  {
    kind = "overlap", addons = { "XPerl", "Keystone_UnitFrames" },
    note = "X-Perl and Keystone Unit Frames both replace the player, target and focus frames; turn one of them off.",
  },
  {
    kind = "overlap", addons = { "Keystone_ChatTimestamps", "Prat-3.0" },
    note = "Prat-3.0 has its own Timestamps module; turn one of them off to avoid double timestamps.",
  },
}

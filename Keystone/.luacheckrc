-- luacheck config for Keystone (run from Interface/AddOns: luacheck Keystone Keystone_*)
std = "lua51"
max_line_length = false
exclude_files = { "Keystone/Libs/**" }
ignore = {
  "212", -- unused argument (event handlers)
  "542", -- empty if branch
}
-- Globals Keystone defines.
globals = {
  "Keystone", "KeystoneDB", "KeystoneTelemetryDB", "KeystoneDev", "KeystoneDevRunner", "KeystoneSpecs", "KeystoneSpec",
  "SLASH_KEYSTONE1", "SLASH_KEYSTONE2", "SlashCmdList", "StaticPopupDialogs", "UISpecialFrames",
}
-- WoW API used by Keystone (read-only).
read_globals = {
  "LibStub", "C_AddOns", "C_Timer", "CreateFrame", "UIParent", "GameTooltip", "DEFAULT_CHAT_FRAME", "ChatFrame2",
  "NUM_CHAT_WINDOWS", "SOUNDKIT", "PlaySound", "PixelUtil", "Settings", "SettingsPanel", "InterfaceOptions_AddCategory",
  "InterfaceOptionsFrame", "InterfaceOptionsFrame_OpenToCategory", "ColorPickerFrame", "StaticPopup_Show",
  "HideUIPanel", "ReloadUI", "InCombatLockdown", "UnitAffectingCombat", "UnitName", "UnitClass", "UnitLevel",
  "UnitXP", "UnitXPMax", "UnitExists", "UnitNameUnmodified", "RegionalUniqueNamesEnabled", "GetNormalizedRealmName", "GetXPExhaustion", "GetRealmName", "GetBuildInfo", "GetLocale", "GetTime",
  "IsInGroup", "IsInRaid", "IsInInstance", "IsMounted", "IsResting", "IsModifierKeyDown", "IsAltKeyDown",
  "IsShiftKeyDown", "IsControlKeyDown", "IsPlayerAtEffectiveMaxLevel", "GetMaxLevelForPlayerExpansion",
  "GetMaxPlayerLevel", "GetNumAddOns", "GetAddOnInfo", "GetAddOnMetadata", "IsAddOnLoaded", "IsAddOnLoadOnDemand",
  "LoadAddOn", "EnableAddOn", "DisableAddOn", "GetAddOnEnableState", "WOW_PROJECT_ID", "WOW_PROJECT_MAINLINE",
  "WOW_PROJECT_CLASSIC", "WOW_PROJECT_BURNING_CRUSADE_CLASSIC", "WOW_PROJECT_WRATH_CLASSIC",
  "WOW_PROJECT_CATACLYSM_CLASSIC", "WOW_PROJECT_MISTS_CLASSIC", "CUSTOM_CLASS_COLORS", "RAID_CLASS_COLORS",
  "STANDARD_TEXT_FONT", "ACCEPT", "CANCEL", "BugGrabber", "Prat", "Chattynator", "Questie", "QuestieLoader",
  "hooksecurefunc", "debugprofilestop", "debugstack", "geterrorhandler", "date", "time", "wipe", "tinsert",
  "unpack", "_G", "LibDeflate", "C_Texture", "UIPanelWindows", "NineSliceUtil",
}

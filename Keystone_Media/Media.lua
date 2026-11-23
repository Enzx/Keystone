-- Keystone default media pack. Fonts are registered only if their files load
-- (drop the .ttf files into Fonts\ and restart the game client, see Fonts\README.txt).
local K = LibStub("Keystone-1.0")
local base = "Interface\\AddOns\\Keystone_Media\\Fonts\\"

K:RegisterMedia("font", "Keystone Sans", base .. "Inter-Medium.ttf")
K:RegisterMedia("font", "Keystone Sans SemiBold", base .. "Inter-SemiBold.ttf")
K:RegisterMedia("font", "Keystone Mono", base .. "JetBrainsMono-Medium.ttf")

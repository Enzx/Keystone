-- Offline-only fixture for the leak spec: a plugin that needs chat.frame and tags every chat line once ("[probe]"),
-- so the chat adapters are toggled with a real consumer.
local K = LibStub("Keystone-1.0")
local P = K:NewPlugin("dev.chatprobe")

P.modifier = function(text) return "[probe] " .. text end

function P:OnEnable(ctx)
  ctx:Use("chat.frame"):AddModifier(self.modifier)
end

function P:OnDisable(ctx)
  ctx:Use("chat.frame"):RemoveModifier(self.modifier)
end

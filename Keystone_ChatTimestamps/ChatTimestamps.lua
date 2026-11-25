-- Keystone plugin: chat timestamps through the chat.frame capability
-- (works the same whether Prat-3.0, Chattynator or the default chat draws chat).
local K = LibStub("Keystone-1.0")
local P = K:NewPlugin("chat.timestamps")
P.title = "Chat Timestamps"

local function hasToken(v)
  if type(v) == "string" and v:find("%%[HMSIp]") then return true end
  return false, "needs at least one of %H %M %S %I %p"
end

-- Sections follow the design language: Look, Content.
P.options = {
  K.Options.Header("Look"),
  { key = "color", type = "color", label = "Color", theme = "color.textMuted", hint = "follows the theme until you pick one" },
  { key = "brackets", type = "toggle", label = "Brackets", default = true, hint = "[14:32]; not used by a custom format" },

  K.Options.Header("Content"),
  { key = "format", type = "select", label = "Format", default = "%H:%M",
    values = { { value = "%H:%M", text = "14:32" }, { value = "%H:%M:%S", text = "14:32:07" },
               { value = "%I:%M %p", text = "02:32 PM" }, { value = "custom", text = "Custom" } } },
  { key = "custom", type = "text", label = "Custom format", default = "[%H:%M]", mono = true, validate = hasToken,
    hint = "used when the format is custom; %H hour, %M minute, %S second, %I 12-hour, %p AM/PM" },
}

function P:Compile(ctx)
  local f = ctx:Get("format")
  if f == "custom" then f = ctx:Get("custom")
  elseif ctx:Get("brackets") then f = "[" .. f .. "]" end
  self.fmt = f
  self.color = ctx:Get("color") or "6E7583"
end

function P:OnEnable(ctx)
  self:Compile(ctx)
  self.modifier = self.modifier or function(text)
    return "|cff" .. P.color .. date(P.fmt) .. "|r " .. text
  end
  local chat = ctx:Use("chat.frame")
  chat:AddModifier(self.modifier)
  ctx:Log("INFO", "stamping chat via", chat:GetName())
  -- Re-read theme-bound color when the theme changes.
  ctx:Themed(nil, function() P:Compile(ctx) end)
end

function P:OnDisable(ctx)
  ctx:Use("chat.frame"):RemoveModifier(self.modifier)
end

function P:OnSettingChanged(ctx)
  self:Compile(ctx)
end

-- Keystone plugin: chat timestamps through the chat.frame capability
-- (works the same whether Prat-3.0, Chattynator or the default chat draws chat).
local K = LibStub("Keystone-1.0")
local P = K:NewPlugin("chat.timestamps")
P.title = "Chat Timestamps"

-- Only these conversions reach date(): another one can misbehave inside the client's C runtime, where pcall
-- can't catch it. "%%" is a plain "%".
local CONVERSIONS = { H = true, M = true, S = true, I = true, p = true, ["%"] = true }

local function hasToken(v)
  if type(v) ~= "string" then return false, "needs at least one of %H %M %S %I %p" end
  local found, i = false, 1
  while true do
    local at = v:find("%", i, true)
    if not at then break end
    local c = v:sub(at + 1, at + 1)
    if c == "" then return false, "a % at the end needs a letter after it (%% for a plain %)" end
    if not CONVERSIONS[c] then return false, "%" .. c .. " isn't supported; use %H %M %S %I %p, or %% for a plain %" end
    if c ~= "%" then found = true end
    i = at + 2
  end
  if found then return true end
  return false, "needs at least one of %H %M %S %I %p"
end

-- Sections follow the design language: Look, Content. Every option changes the stamp: refresh = "stamp" (Compile).
P.options = {
  K.Options.Header("Look"),
  { key = "color", type = "color", label = "Color", theme = "color.textMuted", hint = "follows the theme until you pick one",
    refresh = "stamp" },
  { key = "brackets", type = "toggle", label = "Brackets", default = true, hint = "[14:32]",
    requires = { key = "format", isNot = "custom", reason = "a custom format writes its own brackets" }, refresh = "stamp" },

  K.Options.Header("Content"),
  { key = "format", type = "select", label = "Format", default = "%H:%M",
    values = { { value = "%H:%M", text = "14:32" }, { value = "%H:%M:%S", text = "14:32:07" },
               { value = "%I:%M %p", text = "02:32 PM" }, { value = "custom", text = "Custom" } }, refresh = "stamp" },
  { key = "custom", type = "text", label = "Custom format", default = "[%H:%M]", mono = true, validate = hasToken,
    hint = "%H hour, %M minute, %S second, %I 12-hour, %p AM/PM",
    requires = { key = "format", is = "custom", reason = "pick Custom as the format first" }, refresh = "stamp" },
}

function P:Compile(ctx)
  local f = ctx:Get("format")
  if f == "custom" then
    f = ctx:Get("custom")
    -- A stored value can predate the check (or come from an imported profile): never hand it to date().
    if not hasToken(f) then f = "[%H:%M]" end
  elseif ctx:Get("brackets") then f = "[" .. f .. "]" end
  self.fmt = f
  self.color = ctx:Get("color") or "6E7583"
end

function P:OnEnable(ctx)
  self:Compile(ctx)
  self.modifier = self.modifier or function(text)
    return K.Format.Color(P.color, date(P.fmt)) .. " " .. text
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

-- What each option's change redoes, from its refresh field (P.options above).
local REFRESH = K.Options.Collect(P.options, "refresh")

function P:OnSettingChanged(ctx, key)
  if REFRESH[key] == "stamp" then self:Compile(ctx) end
end

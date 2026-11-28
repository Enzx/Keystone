-- Keystone: /ks and /keystone commands.
local _, ns = ...
local Util, Storage, Settings, Telemetry, Compat, Registry = ns.Util, ns.Storage, ns.Settings, ns.Telemetry, ns.Compat, ns.Registry
local Slash = {}
ns.Slash = Slash

local function out(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff5b8cffKeystone|r " .. tostring(msg)) end
Slash.Print = out
local function L() return ns.Lifecycle end

local HELP = {
  "/ks - open the Keystone window",
  "/ks list - list plugins and adapters with their state",
  "/ks explain <id> - why a plugin is (not) running",
  "/ks enable <id> | disable <id>",
  "/ks pin <capability> <provider-id> | /ks pin <capability> (clear)",
  "/ks plan - pending reload actions and conflicts  ·  /ks apply - apply them and reload",
  "/ks get <plugin.key> | set <plugin.key> <value> | reset <plugin.key>",
  "/ks reset - reset everything on this profile to defaults (asks first, Undo after)",
  "/ks profile [name] - show or switch profile (new names copy the current one)",
  "/ks art [known|none|default] - pick panel art (open the spellbook or a profession first to use its art)",
  "/ks theme <name> | accent <theme|class|RRGGBB> | density <comfortable|compact> | feedback <off|subtle|normal|expressive>",
  "/ks move - mover mode  ·  /ks reset <panel-id> - reset a panel position",
  "/ks layout [save|load|delete <name>] - layout presets (no argument lists them)",
  "/ks export [all|appearance|elements|layout|presets|settings|plugins|addons ...] - copyable string  ·  /ks import - paste one",
  "/ks welcome - the first-run style prompt again",
  "/ks diag - diagnostics tab  ·  /ks report - copyable report  ·  /ks telemetry clear",
  "/ks selftest - run tests (loads Keystone_Dev)  ·  /ks profile-cpu on|off",
  "/ks safe on|off - safe mode on next login (plugins and adapters off)",
  "/ks role [tank|healer|damage|none] - the role you play on this character, when the group gives you none",
  "/ks <plugin> - a plugin's settings (its word below)  ·  /ks <plugin> <command> - one of its commands",
}

local handlers = {}
-- Commands of the running plugins (ctx:SlashCommand): name -> { ctx, help, fn }, in the order they came.
local plugin, pluginOrder = {}, {}

local WORD = "^[%l][%l%d%-]*$"

-- The plugins' own words (## X-Keystone-Slash: <word> in their TOC, read into the manifest): /ks <word> opens that
-- plugin's page, /ks <word> <sub> ... runs P.commands[sub](ctx, rest). Returns word -> node and the words sorted. A
-- word the host has, or a second plugin's, is left out.
local function manifestWord(n)
  local w = n.slash
  if w == nil then
    local a = L().addonByName and n.addon and L().addonByName[n.addon]
    w = a and a.manifest and a.manifest.slash
  end
  if type(w) ~= "string" then return nil end
  w = Util.Trim(w):lower()
  return w:match(WORD) and w or nil
end
function Slash.Words()
  local byWord, order = {}, {}
  local life = L()
  for _, n in ipairs(life and life.nodes or {}) do
    local w = n.kind == "plugin" and manifestWord(n)
    if w and not handlers[w] and not byWord[w] then
      byWord[w] = n
      order[#order + 1] = w
    end
  end
  table.sort(order)
  return byWord, order
end

-- A plugin's subwords: P.commands' names, sorted.
local function subwords(id)
  local P = Registry.plugins[id]
  local out = {}
  if P and type(P.commands) == "table" then
    for name, fn in pairs(P.commands) do
      if type(name) == "string" and type(fn) == "function" then out[#out + 1] = name end
    end
  end
  table.sort(out)
  return out
end

-- The settings window on a plugin's page (as ctx:OpenSettings, for a plugin that may not be running).
function Slash.OpenPage(id)
  local M = ns.Manager
  M.selected = id
  M:Create()
  if not M.frame:IsShown() then M:Toggle("plugins") else M:ShowTab("plugins") end
end

-- /ks <word> [<sub> ...] for a plugin's word.
function Slash:RunWord(word, n, args)
  local sub = args[1] and args[1]:lower()
  if not sub then return Slash.OpenPage(n.id) end
  local P = Registry.plugins[n.id]
  local fn = P and type(P.commands) == "table" and P.commands[sub]
  if type(fn) ~= "function" then
    local subs = subwords(n.id)
    out(("unknown command '%s %s'.%s /ks help"):format(word, sub,
      #subs > 0 and (" /ks " .. word .. " " .. table.concat(subs, "|") .. ".") or ""))
    return
  end
  local ctx = P.ctx
  if not ctx or not ctx.active then
    out((n.title or n.id) .. " is off: turn it on first (/ks " .. word .. " opens its page)")
    return
  end
  ns.Guard:Try(ctx, "slash " .. word .. " " .. sub, fn, ctx, table.concat(args, " ", 2))
end

handlers.help = function()
  for _, line in ipairs(HELP) do out(line) end
  for _, name in ipairs(pluginOrder) do
    local c = plugin[name]
    if c then out("/ks " .. name .. " - " .. tostring(c.help or c.ctx.title)) end
  end
  local byWord, order = Slash.Words()
  for _, w in ipairs(order) do
    -- A word a running plugin's own command holds is that command's (listed above).
    if not plugin[w] then
      local n = byWord[w]
      local subs = subwords(n.id)
      out("/ks " .. w .. " - " .. tostring(n.title or n.id) .. ": its settings"
        .. (#subs > 0 and ("  ·  /ks " .. w .. " " .. table.concat(subs, "|")) or ""))
    end
  end
end

-- A plugin's own command. Refused for a name the host or another plugin has (another plugin's TOC word too).
function Slash:Add(ctx, name, help, fn)
  if type(name) ~= "string" or not name:match(WORD) or type(fn) ~= "function" then return false end
  if handlers[name] or (plugin[name] and plugin[name].ctx ~= ctx) then return false end
  local owner = Slash.Words()[name]
  if owner and owner.id ~= ctx.id then return false end
  if not plugin[name] then pluginOrder[#pluginOrder + 1] = name end
  plugin[name] = { ctx = ctx, help = help, fn = fn }
  return true
end

-- Removes a plugin's commands (its teardown).
function Slash:Drop(ctx)
  for i = #pluginOrder, 1, -1 do
    local name = pluginOrder[i]
    if plugin[name] and plugin[name].ctx == ctx then
      plugin[name] = nil
      table.remove(pluginOrder, i)
    end
  end
end

function Slash:Count(ctx)
  local n = 0
  for _, c in pairs(plugin) do if c.ctx == ctx then n = n + 1 end end
  return n
end

handlers.role = function(v)
  local Layout = ns.Layout
  if v == nil then
    local role, from = Layout.PlayerRole()
    out("role: " .. (role or "none") .. (from == "group" and " (the group's)" or from == "picked" and " (picked for this character)" or "")
      .. "  ·  /ks role tank|healer|damage|none")
    return
  end
  v = v:lower()
  if v ~= "tank" and v ~= "healer" and v ~= "damage" and v ~= "none" then out("usage: /ks role tank|healer|damage|none") return end
  Layout:SetPickedRole(v ~= "none" and v or nil)
  out("role on this character: " .. v)
end

handlers.list = function()
  local plan = L().plan
  if not plan then out("not booted yet") return end
  for _, n in ipairs(L().nodes) do
    local st = plan.nodes[n.id]
    out(("%s |cff%s%s|r %s"):format(n.id, ns.Theme:Hex(ns.Widgets.STATE_TOKENS[st.state] or "textMuted"), st.state, st.reason or ""))
  end
end

handlers.explain = function(id)
  if not id then out("usage: /ks explain <id>") return end
  for _, line in ipairs(L():Explain(id)) do out(line) end
end

handlers.enable = function(id)
  local ok, err = L():SetEnabled(id or "", true)
  if not ok then out(err) return end
  out(id .. ": " .. (ns.K:GetState(id) or "?"))
end

handlers.disable = function(id)
  local ok, err = L():SetEnabled(id or "", false)
  if not ok then out(err) return end
  out(id .. " disabled")
end

handlers.pin = function(cap, id)
  if not cap then out("usage: /ks pin <capability> [provider-id]") return end
  L():Pin(cap, id)
  out(id and (cap .. " pinned to " .. id) or (cap .. " pin cleared"))
end

handlers.plan = function()
  local plan = L().plan
  if not plan then out("not booted yet") return end
  if #plan.reloadActions == 0 and #plan.issues == 0 then out("nothing pending") return end
  for _, a in ipairs(plan.reloadActions) do out(("reload: %s %s (%s)"):format(a.op, a.addon, a.reason or "")) end
  for _, i in ipairs(plan.issues) do out(("%s: %s"):format(i.kind, i.text or table.concat(i.addons, ", "))) end
  out("/ks apply to apply reload actions")
end

handlers.apply = function()
  if not L().plan then out("not booted yet") return end
  if #L().plan.reloadActions == 0 then out("no reload actions") return end
  L():ApplyReload()
end

handlers.get = function(path)
  local id, key = Settings:SplitPath(path or "")
  if not id then out("unknown setting " .. tostring(path)) return end
  out(("%s.%s = %s%s"):format(id, key, tostring(Settings:Get(id, key)), Settings:IsInherited(id, key) and " (inherited)" or ""))
end

handlers.set = function(path, ...)
  local id, key = Settings:SplitPath(path or "")
  if not id then out("unknown setting " .. tostring(path)) return end
  local value = table.concat({ ... }, " ")
  local ok, err = Settings:Set(id, key, value)
  out(ok and (id .. "." .. key .. " = " .. tostring(Settings:Get(id, key))) or ("not saved: " .. tostring(err)))
end

-- No argument: Reset everything, through the same confirmation as Appearance > Reset profile.
handlers.reset = function(path)
  if not path then ns.Manager:ConfirmResetEverything() return end
  local id, key = Settings:SplitPath(path)
  if id then
    Settings:Set(id, key, nil)
    out(id .. "." .. key .. " reset to inherited")
  elseif path and ns.Layout.panels[path] then
    local now = ns.Layout:ResetPosition(path)
    out("panel " .. path .. (now and " position reset" or " position resets when combat ends"))
  else
    out("unknown setting or panel " .. tostring(path))
  end
end

handlers.profile = function(name)
  if not name then
    out("profile: " .. Storage.profileName .. "  (available: " .. table.concat(Storage:ListProfiles(), ", ") .. ")")
    return
  end
  ns.Manager:SwitchProfile(name, true)
end

-- An Appearance choice through its declaration (Theme.UI_OPTIONS): checked as the Appearance page checks it.
local function setUI(key, value)
  local ok, v = Settings:Check(ns.Theme.UIOption(key), value)
  if not ok or v == nil then return false end
  ns.Theme:SetUI(key, v)
  return true
end
local function choices(key)
  local list = {}
  for _, it in ipairs(Settings:Values(ns.Theme.UIOption(key))) do list[#list + 1] = tostring(it.value) end
  return table.concat(list, "|")
end

handlers.theme = function(name)
  if name and setUI("theme", name) then out("theme: " .. name)
  else out("themes: " .. table.concat(ns.Theme:List(), ", ")) end
end
-- Theme names contain spaces: re-join everything after "theme".
Slash.joinRest = { theme = true }

handlers.accent = function(v)
  if v == "theme" or v == "class" then setUI("accentMode", v)
  else
    local ok, hex = Settings:Check(ns.Theme.UIOption("accent"), v)
    if not v or not ok then out("usage: /ks accent theme|class|RRGGBB") return end
    ns.Theme:UI().accent = hex
    setUI("accentMode", "custom")
  end
  out("accent: " .. ns.Theme:Hex("accent"))
end

handlers.density = function(v)
  if not setUI("density", v and v:lower()) then out("usage: /ks density " .. choices("density")) end
end

handlers.feedback = function(v)
  if not setUI("intensity", v and v:lower()) then out("usage: /ks feedback " .. choices("intensity")) end
end

handlers.move = function() ns.Layout:SetMoverMode(not ns.Layout.moving) end

handlers.layout = function(sub, ...)
  local Layout = ns.Layout
  local name = table.concat({ ... }, " ")
  sub = sub and sub:lower()
  if not sub or sub == "list" then
    local names = Layout:ListPresets()
    out(#names == 0 and "no layout presets yet. /ks layout save <name>" or ("layout presets: " .. table.concat(names, ", ")))
    return
  end
  local fn = ({ save = Layout.SavePreset, load = Layout.LoadPreset, delete = Layout.DeletePreset })[sub]
  if not fn then out("usage: /ks layout [save|load|delete <name>]") return end
  local ok, err = fn(Layout, name)
  if not ok then out(err) end
end

handlers.export = function(...)
  local selected, any = {}, false
  local words = { ... }
  if #words == 0 then words = { "all" } end
  for _, w in ipairs(words) do
    w = w:lower()
    if w == "all" then
      for _, p in ipairs(ns.Share.PARTS) do selected[p.id] = true end
      any = true
    elseif ns.Share.PART_BY_ID[w] then
      selected[w], any = true, true
    else
      out("unknown part '" .. w .. "'. Parts: all, appearance, elements, layout, presets, settings, plugins, addons")
      return
    end
  end
  if not any then return end
  local str, err = ns.Share:Export(selected)
  if not str then out("export failed: " .. tostring(err)) return end
  ns.Manager:ShowCopyBox(str)
end

handlers.import = function() ns.Manager:ShowShare("import") end

handlers.welcome = function() ns.Welcome:Open() end

handlers.art = function(sub)
  if sub == "none" then ns.ArtBrowser:SetPanelArt(":none")
  elseif sub == "default" then ns.ArtBrowser:SetPanelArt(nil)
  else ns.ArtBrowser:Show(sub == "known" and "known" or nil) end
end
handlers.diag = function() ns.Manager:Toggle("diagnostics") end
handlers.report = function() ns.Manager:ShowCopyBox(Telemetry:Report(ns.Manager:ReportExtra())) end
handlers.telemetry = function(sub)
  if sub == "clear" then Telemetry:Clear() out("telemetry cleared")
  elseif sub == "trace" then Telemetry.db.trace = not Telemetry.db.trace out("trace logging " .. (Telemetry.db.trace and "on" or "off"))
  else out("usage: /ks telemetry clear|trace") end
end
handlers["profile-cpu"] = function(v)
  ns.Guard.profile = v ~= "off"
  out("sampled profiling " .. (ns.Guard.profile and "on" or "off"))
end

handlers.safe = function(v)
  if v == "off" then
    Storage.db.safeModeNext = nil
    out("safe mode off" .. (L().safeMode and " - /reload to leave safe mode" or ""))
  else
    Storage.db.safeModeNext = true
    out("safe mode on next login. /reload now to enter it.")
  end
end

handlers.selftest = function()
  if not Compat.IsAddOnLoaded("Keystone_Dev") then
    local ok, reason = Compat.LoadAddOn("Keystone_Dev")
    if not ok then out("Keystone_Dev could not load: " .. tostring(reason) .. " (is it enabled in the AddOns list?)") return end
  end
  if KeystoneDev and KeystoneDev.Run then KeystoneDev.Run() else out("Keystone_Dev did not register a runner") end
end

function Slash:Run(msg)
  msg = Util.Trim(msg or "")
  if msg == "" then ns.Manager:Toggle() return end
  local args = {}
  for word in msg:gmatch("%S+") do args[#args + 1] = word end
  local cmd = table.remove(args, 1):lower()
  local h = handlers[cmd]
  -- The host's commands first, then a running plugin's own (ctx:SlashCommand), then the plugins' TOC words.
  if not h and plugin[cmd] then
    local c = plugin[cmd]
    ns.Guard:Try(c.ctx, "slash " .. cmd, c.fn, unpack(args))
    return
  end
  if not h then
    local n = Slash.Words()[cmd]
    if n then return Slash:RunWord(cmd, n, args) end
    out("unknown command '" .. cmd .. "'. /ks help")
    return
  end
  if Slash.joinRest[cmd] and #args > 0 then args = { table.concat(args, " ") } end
  h(unpack(args))
end

SLASH_KEYSTONE1 = "/ks"
SLASH_KEYSTONE2 = "/keystone"
SlashCmdList.KEYSTONE = function(msg) Slash:Run(msg) end

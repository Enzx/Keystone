-- Keystone: boot sequence.
-- ADDON_LOADED(Keystone): storage, telemetry, theme/media, feedback, layout.
-- PLAYER_LOGIN: discover -> adapter bundles -> resolve -> load/enable plugins.
local ADDON, ns = ...
local Bus, Storage, Telemetry, Lifecycle, Guard = ns.Bus, ns.Storage, ns.Telemetry, ns.Lifecycle, ns.Guard

local function notifyPlan()
  local plan = Lifecycle.plan
  if not plan then return end
  local c = Lifecycle:Counts()
  local exclusive = 0
  for _, i in ipairs(plan.issues) do if i.kind == "exclusive" then exclusive = exclusive + 1 end end
  if #plan.reloadActions > 0 or exclusive > 0 then
    ns.Feedback:Toast({
      text = exclusive > 0 and "Addon conflict found" or "Reload plan waiting",
      sub = "Open /ks to review", kind = "warning", priority = "high", ttl = 8,
      action = { label = "Review", fn = function() ns.Manager:Toggle("plugins") end },
    })
  elseif c.problems > 0 then
    ns.Feedback:Toast({
      text = ("%d plugin%s need attention"):format(c.problems, c.problems > 1 and "s" or ""),
      sub = "Open /ks to see why", kind = "warning",
      action = { label = "Open", fn = function() ns.Manager:Toggle("plugins") end },
    })
  end
end

Bus:RegisterEvent(nil, "ADDON_LOADED", function(_, name)
  if name ~= ADDON then return end
  Storage:Init()
  Telemetry:Init()
  ns.Media:Init()
  ns.Layout:Init()
  ns.Elements:Init()
  ns.Feedback:Init()
  Telemetry:Mark("core loaded")
end)

Bus:RegisterEvent(nil, "PLAYER_LOGIN", function()
  Telemetry:Mark("login (loading screen)")
  -- Media packs (Keystone_Media) load after the core: restyle once so their fonts apply.
  ns.Theme:Changed()
  -- The stack is taken in the handler, while the failing frames still exist.
  local stack
  local ok, err = xpcall(function() return Lifecycle:Boot() end, function(e)
    stack = debugstack and debugstack(2) or ""
    return e
  end)
  if not ok then
    Telemetry:Error("core", "boot failed: " .. tostring(err), stack or "")
    Lifecycle.safeMode = true
    pcall(Lifecycle.Rebuild, Lifecycle)
    ns.Feedback:Toast({ text = "Keystone booted in safe mode", sub = "Boot error - see /ks diag", kind = "error", priority = "critical", ttl = 10 })
  else
    if Lifecycle.safeMode then
      ns.Feedback:Toast({ text = "Safe mode", sub = "Plugins and adapters are off. /ks safe off, then /reload", kind = "warning", priority = "high", ttl = 8 })
    end
    C_Timer.After(2, notifyPlan)
  end
  ns.Manager:RegisterSettingsEntry()
  -- The first-run style prompt, once per account, when the player is in the world and out of combat.
  ns.Welcome:Init()
  -- The minimap button (Appearance > Minimap button).
  ns.MinimapButton:Init()
  Telemetry:Mark("ready")
end)

Bus:RegisterEvent(nil, "PLAYER_REGEN_DISABLED", function()
  if ns.Layout.moving then ns.Layout:SetMoverMode(false, false) end
end)

Bus:RegisterEvent(nil, "PLAYER_REGEN_ENABLED", function()
  Guard:FlushQueue()
  ns.Feedback:CombatEnded()
end)

# Keystone — developer guide

**Version:** 0.1.0 (API 1.0.0)
**Client:** 16001

How to write plugins and adapters for Keystone, and how to test them. The design rationale is in [ARCHITECTURE.md](ARCHITECTURE.md).

## Addons in this workspace

| Folder | Role | Loaded |
| --- | --- | --- |
| `Keystone` | core: resolver, lifecycle, theme, widgets, feedback, panels, `/ks` window | always |
| `Keystone_Adapters` | adapters for the default chat, Prat-3.0, Chattynator, Questie | by the core at login |
| `Keystone_Media` | default media pack (fonts are optional, see `Fonts/README.txt`) | always |
| `Keystone_XPBar` | plugin `xp.bar` — XP bar with gain badges, rested overlay, idle fade | by the core (LoD) |
| `Keystone_ChatTimestamps` | plugin `chat.timestamps` — uses the `chat.frame` capability | by the core (LoD) |
| `Keystone_Dev` | spec runner and leak test for `/ks selftest` | on demand |

## Writing a plugin

A plugin is its own addon folder, load-on-demand, with a Keystone manifest in the TOC:

```toc
## Interface: 16001
## Title: Keystone - My Feature
## Dependencies: Keystone
## LoadOnDemand: 1
## X-Keystone-Id: my.feature
## X-Keystone-Version: 0.1.0
## X-Keystone-Api: ^1.0
## X-Keystone-Requires: chat.frame@^1
## X-Keystone-Category: Chat

MyFeature.lua
```

```lua
local K = LibStub("Keystone-1.0")
local P = K:NewPlugin("my.feature")   -- must match X-Keystone-Id
P.title = "My Feature"
P.defaults = { seen = 0 }             -- ctx.db (profile); P.charDefaults -> ctx.char
P.options = {
  { key = "enabled", type = "toggle", label = "Do the thing", default = true },
  { key = "color", type = "color", label = "Color", theme = "color.accent" },
}

function P:OnEnable(ctx)
  local chat = ctx:Use("chat.frame")
  self.mod = self.mod or function(text) return text end
  chat:AddModifier(self.mod)
  ctx:RegisterEvent("PLAYER_LEVEL_UP", function(event, level)
    ctx:Feedback("toast", { text = "Level " .. level, kind = "success" })
  end)
end

function P:OnDisable(ctx)
  ctx:Use("chat.frame"):RemoveModifier(self.mod)
end

function P:OnSettingChanged(ctx, key, value) end
```

Rules:

- Register everything through `ctx` (events, messages, timers, hooks, panels, theme bindings). Disabling the plugin then undoes it; the leak test checks this.
- Never create globals. Keep hot paths free of string building and table creation.
- Anything touching protected frames goes through `ctx:Secure(fn)`; it runs after combat if needed.
- Long work goes into `ctx:Job(function(job) ... job:Check() ... end)`. Do not call `job:Check()` inside `pcall`.
- Settings are read with `ctx:Get(key)`. A nil store value means "inherited"; the UI shows that and offers a reset.

## ctx reference

| Area | Calls |
| --- | --- |
| Events | `RegisterEvent(ev, fn, { coalesce = s })`, `UnregisterEvent`, `RegisterUnitEvent(ev, units, fn)` |
| Messages | `Send(msg, ...)`, `Listen(msg, fn)`, `Unlisten` |
| Capabilities | `Use(cap)` (proxy), `UseRaw(cap)`, `Has(cap)`, `Provide(cap, impl)` |
| Hooks | `Hook("GlobalFn", fn)`, `Hook(obj, "Method", fn)`, `HookScript(frame, script, fn)` |
| Timing | `After(s, fn)`, `Ticker(s, fn, n)`, `CancelTimer(t)`, `Job(fn, opts)`, `Secure(fn)` |
| Data | `ctx.db`, `ctx.char`, `Get(key)`, `Set(key, value)`, `Log(level, ...)` |
| UI | `UI()` (widget kit), `Theme()`, `Panel(id, spec)`, `SetPanelVisibility(id, rules, fade)`, `WakePanel(id)`, `Themed(frame, fn)` |
| Feedback | `Feedback(kind, opts)` with kinds `toast`, `success`, `error`, `attention`, `changed`, `threshold`, `count` |

## Writing an adapter

Adapters live in `Keystone_Adapters` (or any addon with `## X-Keystone-Role: adapters`). They wrap a third-party addon and provide a capability:

```lua
K:NewAdapter("adapter.someaddon", {
  title = "SomeAddon", target = "SomeAddon", versions = ">=2 <3", priority = 60,
  provides = { "chat.frame@1" },
  detect = function() return SomeAddon and SomeAddon.API ~= nil end,
  activate = function(ctx) return { ["chat.frame"] = impl } end,
  deactivate = function(ctx) end,
  features = function() return { key = { label = "Feature", get = fn, set = fn } } end,
  skin = {
    entries = function(theme, ctx)
      return { { key = "font", want = theme:FontFace("body"),
        get = function() return SomeAddon.db.font end, set = function(v) SomeAddon.db.font = v end } }
    end,
    refresh = function(ctx) SomeAddon:Redraw() end,
  },
})
```

`detect` runs for every installed adapter and must be cheap. `activate` runs only for the adapter the resolver selects. If the target's `## Version` is outside `versions`, the adapter is blocked and none of its code runs.

### Skins

Prefer a **settings skin** (the table form above): it changes values through the target addon's own settings, so the target keeps drawing itself. Keystone does the bookkeeping:

- It re-applies on every theme change, and calls `refresh` only when something was actually written.
- It keeps each value's original per character. Turning the skin off, or disabling the adapter, writes the originals back.
- If the user changes a managed value in the target addon, that value becomes theirs, and Keystone stops touching it. A `want` of `nil` means "nothing to apply"; for example, `theme:FontFace(role)` returns `nil` when the font pack isn't installed, and the original is put back.

A plain `skin = function(theme, ctx)` that restyles frames directly still works, but it can't be undone without a reload; use it only on non-secure frames.

## Testing

| What | How |
| --- | --- |
| Lua structure (blocks, brackets, non-Lua operators) | `python Keystone/tools/check_lua.py Keystone Keystone_*` |
| TOC files (files exist, manifest fields valid) | `python Keystone/tools/validate_toc.py .` |
| Pure specs (Semver, Manifest, Resolver, visibility rules) | `luajit Keystone/tests/run.lua` (LuaJIT or Lua 5.1, from `Interface/AddOns`; `winget install DEVCOM.LuaJIT`) |
| Everything incl. the leak test | in game: `/ks selftest` |
| Lint | `luacheck Keystone Keystone_*` (config in `Keystone/.luacheckrc`) |

## Offline analyzer

`luajit Keystone/tools/analyze.lua` (from `Interface/AddOns`) finds every account's `SavedVariables/Keystone.lua` and prints a Markdown report. To analyze one file, pass its path instead; to write to a file, add `--out report.md`. Saved files are loaded in an empty sandbox, and the report never leaves the machine.

## Slash commands

`/ks` opens the window. `/ks help` lists the rest: `status`, `explain <id>`, `enable|disable <id>`, `pin <cap> [id]`, `plan`, `apply`, `get|set|reset <plugin.key>`, `profile [name]`, `theme`, `accent`, `density`, `feedback`, `move`, `layout [save|load|delete <name>]`, `export [parts]`, `import`, `diag`, `report`, `selftest`, `safe on|off`.

# Keystone — WoW Addon Plugin System: Architecture & Design

**Date:** 2026-11-23
**Status:** v0.1.0 implemented (build steps 1–7); not yet run in-game — see §11
**Target client:** `16001` (`_forever_`), with compat shims for other flavors

Keystone ("working name") is a self-contained core addon that loads your features as load-on-demand plugins, resolves dependencies and conflicts before any plugin code runs, and wraps third-party addons in adapters so they can be enabled whole, partly, or not at all. The visual preview of the default theme lives in [`mockup/preview.html`](mockup/preview.html).

---

## 1. Goals

- **Modular** — each feature is its own addon with a declared manifest; it can be toggled at runtime and leaves nothing behind.
- **Easy to extend** — plugins declare options, panels and dependencies; the core generates UI, storage and wiring.
- **Compatibility checking & resolution** — plugins depend on versioned *capabilities*, not addon names; a resolver detects missing dependencies, version mismatches, cycles and exclusive conflicts, and explains every decision.
- **Selective third-party use** — enable third-party addons per profile/character, toggle their features through adapters, and theme them.

## 2. Platform constraints (WoW)

| Constraint | Design consequence |
| --- | --- |
| Lua can only come from addon folders listed in a `.toc` | a plugin is a separate addon (`LoadOnDemand: 1`), loaded with `C_AddOns.LoadAddOn` |
| `GetAddOnMetadata` reads `X-` TOC fields of unloaded addons | the resolver works from TOC manifests before any plugin code runs |
| `EnableAddOn` / `DisableAddOn` apply only after reload | whole-addon changes are a confirmed "reload plan"; feature toggles go through adapters |
| Combat lockdown and taint | protected-frame changes queue until combat ends; hooks are `hooksecurefunc` only |
| No network access | telemetry is local; data leaves only via SavedVariables or export strings |
| New media files need a full client restart | user media folders are documented as "restart after adding files" |

Example from the current install: **Prat-3.0 and Chattynator both replace chat.** On first login the resolver reports them as competing providers of `chat.frame` and asks which one to keep.

---

## 3. Core architecture

The core is one always-loaded addon with no hard dependencies. It turns manifests plus user policy into a **Plan**, then loads, initializes, enables and disables plugins in dependency order.

### 3.1 Concepts

| Concept | What it is |
| --- | --- |
| Plugin | A LoD addon with a manifest and lifecycle hooks |
| Capability | Named, versioned contract: `chat.frame@1`, `map.worldmap@1`, `quest.db@1` |
| Contract | A capability's required methods/events, plus `exclusive` (one provider) or `shared` |
| Adapter | A plugin that wraps a third-party addon and provides capabilities on its behalf |
| Policy | User choices per profile: enabled plugins, provider pins, third-party on/off |
| Plan | Resolver output: load order, reasons, and the actions that need a reload |

### 3.2 Folder layout

```
AddOns/
  Keystone/                core, always loaded, embeds LibStub
    Core/     Compat Semver Manifest Registry Resolver Lifecycle Context Bus Storage Guard
    Compat/   Contracts KnownConflicts
    UI/       Slash Panel Theme Widgets Layout Mover OptionsGen Feedback
    docs/     this document, mockups (excluded from release packages)
  Keystone_Adapters/       LoD: wrappers around third-party addons
  Keystone_Media/          default media pack (fonts, textures, sounds)
  Keystone_Media_User/     empty, for user media
  Keystone_Dev/            LoD: self-tests, profiler, fake third-party addons
  Keystone_<Feature>/      LoD: one addon per plugin
```

### 3.3 Manifest (two layers)

**Layer 1 — TOC.** The resolver reads this before any plugin code runs:

```toc
## Interface: 16001
## Title: Keystone - Chat Timestamps
## Dependencies: Keystone
## LoadOnDemand: 1
## X-Keystone-Id: chat.timestamps
## X-Keystone-Version: 1.2.0
## X-Keystone-Api: ^1.0
## X-Keystone-Provides: chat.timestamps@1
## X-Keystone-Requires: chat.frame@^1
## X-Keystone-Optional: ui.skin@^1
## X-Keystone-Conflicts: addon:SomeTimestampAddon
## X-Keystone-Priority: 50
## X-Keystone-Category: Chat
## X-Keystone-Flavors: classic
```

**Layer 2 — Lua.** Implementation, defaults, options and migrations:

```lua
local K = LibStub("Keystone-1.0")
local P = K:NewPlugin("chat.timestamps")   -- id must match the TOC

P.defaults   = { format = "%H:%M", color = "888888" }
P.schema     = 2
P.migrations = { [2] = function(db) db.format = db.fmt; db.fmt = nil end }

function P:OnInitialize(ctx) end                  -- once, db ready
function P:OnEnable(ctx)                          -- may run many times
  local chat = ctx:Use("chat.frame")
  ctx:Hook(chat, "AddMessageFilter", ...)
  ctx:RegisterEvent("PLAYER_ENTERING_WORLD", ...)
end
function P:OnDisable(ctx) end                     -- optional; ctx cleans up anyway
```

If the TOC and Lua layers disagree on id or version, the plugin is marked `failed`.

### 3.4 Capabilities and contracts

```lua
K:DefineContract("chat.frame",   { major = 1, exclusive = true,
  methods = { "AddMessageFilter", "RemoveMessageFilter", "GetFrames", "Print" },
  events  = { "MessageAdded" } })
K:DefineContract("map.worldmap", { major = 1, exclusive = true,  methods = { ... } })
K:DefineContract("map.pins",     { major = 1, exclusive = false, methods = { ... } })
K:DefineContract("quest.db",     { major = 1, exclusive = true,  methods = { "GetQuest", "GetNPC" } })
```

- A provider missing a contract method is rejected at registration, with the reason recorded.
- `ctx:Use(cap)` returns a proxy that caches the provider's functions; if the provider disappears, calls do nothing (with a warning) instead of throwing errors.
- `ctx:Has(cap)` checks whether an optional capability is available.

### 3.5 Resolver

1. **Discover** — for every installed addon: name, version, enabled state, `X-Keystone-*` fields.
2. **Policy** — drop user-disabled items; apply provider pins.
3. **Graph** — nodes are plugins, adapters and capabilities; edges are requires, provides and conflicts.
4. **Choose** — for each exclusive capability: user pin > priority > known-conflicts default > alphabetical; losing providers are marked `suppressed` with a reason.
5. **Validate** — semver range checks; a missing requirement makes the item `blocked`, and everything depending on it is blocked too.
6. **Cycles** — Tarjan SCC; every node in a cycle is `blocked`.
7. **Order** — topological sort gives the load order.
8. **Diff** — `runtimeActions` (applied now) and `reloadActions` (third-party enable/disable, applied only after the user confirms and reloads).

Every decision carries a reason, so `/ks explain <id>` can answer "why isn't this running?":

```
chat.timestamps  BLOCKED
  requires chat.frame@^1
    adapter.prat         suppressed: Prat-3.0 is disabled in profile "Main"
    adapter.chattynator  provides chat.frame@1 -> would satisfy; /ks pin chat.frame chattynator
```

### 3.6 Lifecycle

```
discovered -> resolved -> loaded -> initialized -> enabled <-> disabled
                 |           |           |            |
              blocked     failed      failed       errored (auto-disabled this session)
              suppressed
```

Boot sequence:

1. `ADDON_LOADED("Keystone")` — load SavedVariables, define contracts, read all TOC manifests.
2. `PLAYER_LOGIN` — run adapter `detect()`, resolve, `LoadAddOn` plugins in order, then initialize and enable them.
3. If the Plan contains `reloadActions`, show them once with an "Apply & Reload" prompt. Nothing changes without the user's confirmation.

Plugins enable in dependency order and disable in reverse. Disabling a provider first disables its dependents, or switches them to another provider.

### 3.7 Third-party addons, selectively

| Level | Scope | Mechanism | Reload |
| --- | --- | --- | --- |
| 1. Whole addon | per profile / character | `C_AddOns.EnableAddOn/DisableAddOn(name, character)` from the Plan | yes |
| 2. Adapter | features, capabilities, theming | `K:NewAdapter` with `detect`, `activate`, `features`, `skin` and a target version range | no |
| 3. Shim | addons without an API | `hooksecurefunc` / `HookScript` only, undone through `ctx` | no |

```lua
K:NewAdapter("adapter.prat", {
  target   = "Prat-3.0",
  versions = ">=3.9",
  provides = { "chat.frame@1" },
  detect   = function() return C_AddOns.IsAddOnLoaded("Prat-3.0") and Prat ~= nil end,
  activate = function(ctx) return PratChatFrameImpl end,
  features = { timestamps = { get = ..., set = function(on) ... end } },
  skin     = function(theme) ... end,
})
```

- `detect()` is cheap and always runs. `activate()` runs only when the resolver selects the adapter.
- A target version outside the declared range makes the adapter `incompatible`, and none of its code runs.
- `Compat/KnownConflicts.lua` adds knowledge that manifests can't express, such as `{ "Prat-3.0", "Chattynator" }` being exclusive for `chat.frame`, or XPerl replacing `blizzard.unitframes`.

### 3.8 Context (`ctx`)

Everything a plugin registers goes through `ctx` and is undone automatically on disable:

```lua
ctx.db / ctx.char                         -- namespaced profile / character storage
ctx:RegisterEvent(ev, fn, opts)           -- shared event frame; opts.coalesce
ctx:RegisterUnitEvent(ev, units, fn)
ctx:Send(msg, ...) / ctx:Listen(msg, fn)
ctx:Use(cap) / ctx:UseRaw(cap) / ctx:Has(cap)
ctx:Hook(obj, method, fn)                 -- secure post-hooks only
ctx:After(sec, fn) / ctx:Ticker(sec, fn) / ctx:Job(fn)
ctx:Secure(fn)                            -- now, or queued until PLAYER_REGEN_ENABLED
ctx:UI() / ctx:Panel(id, spec) / ctx:Themed(frame, applyFn)
ctx:Feedback(kind, opts)
ctx:Log(level, ...)
```

### 3.9 Guard, storage, versioning

- **Guard** — every callback runs in `xpcall`; 5 errors per minute auto-disables the plugin for the session; protected-frame work is queued until combat ends.
- **Storage** — `KeystoneDB` holds profiles, the character-to-profile map and per-plugin namespaces. Migrations run on a copy and are committed only if they succeed (the old data is kept in `_backup`).
- **Versioning** — the core API follows semver (`X-Keystone-Api: ^1.0`) and each contract has its own major version. `Compat.lua` handles flavor differences (`C_AddOns` vs legacy globals, `Settings` vs `InterfaceOptions`, `WOW_PROJECT_ID`).

### 3.10 Slash commands

`/ks status` · `explain <id>` · `enable|disable <id>` · `pin <cap> <provider>` · `plan` · `apply` · `profile <name>` · `set|get <path>` · `move` · `diag` · `report` · `selftest` · `safe` · `dev`

---

## 4. Performance

### 4.1 Budgets (enforced by Guard, reported by `/ks diag`)

| Metric | Budget |
| --- | --- |
| Core idle CPU | ~0 (no `OnUpdate` while nothing is scheduled) |
| Core login overhead (discover + resolve + boot) | < 30 ms |
| Plugin init + enable | < 10 ms each, < 50 ms total |
| Event handler p95 | < 0.3 ms; CLEU / `UNIT_AURA` handlers < 0.05 ms |
| Single-frame spike from one plugin | none > 5 ms |
| Baseline memory per plugin | < 1 MB |
| Idle garbage | ~0 KB/s |
| Theme switch, all visible widgets | < 15 ms |
| Options panel open | < 20 ms |
| Feedback service at peak | < 0.2 ms per frame; 0 when idle |
| Texture memory per media pack | < 4 MB |

### 4.2 How the framework stays fast

- A single event frame; dispatch is a table lookup that passes the original arguments through, with no per-event allocation.
- Capability proxies cache provider functions; `ctx:UseRaw()` skips the proxy for hot paths.
- Profiling uses sampled `debugprofilestop` (1 in 50 calls) and is off by default. It never uses `scriptProfile`.
- Event bursts are coalesced (`{ coalesce = 0.1 }`), and `RegisterUnitEvent` lets the client filter by unit.
- `ctx:Job` runs time-sliced coroutines with a shared 3 ms per-frame budget.
- UI is built lazily; frames and tables are pooled; one shared timer wheel serves all plugins.
- **Plugin code rules:** make globals local, no string building in hot paths, no unthrottled `OnUpdate`, never call `UpdateAddOnMemoryUsage` in normal paths.

---

## 5. Telemetry (local only)

WoW addons cannot make network requests. Telemetry is local diagnostics stored in a separate, size-limited `KeystoneTelemetryDB`.

| Stream | Content | Retention |
| --- | --- | --- |
| Errors | message, stack, versions, combat flag, count, first/last seen | deduplicated by stack hash, newest 50 |
| Performance | per plugin: calls, total ms, p50/p95/max histogram, worst spike | last 10 sessions |
| Lifecycle | Plan, state changes, reasons, adapter detection | last 10 sessions |
| Boot timing | per phase, per plugin init | last 10 sessions |
| Logs | `ctx:Log` ring buffer | `WARN`+ persisted, 200 entries |

- **Privacy** — no player names, chat text or GUIDs are recorded. Errors are on by default, perf is sampled, tracing is opt-in. `/ks telemetry clear` wipes the data.
- **Getting it out**
    - `/ks report` builds an export string for bug reports.
    - Errors are forwarded to BugGrabber/BugSack when installed.
    - An offline analyzer reads `WTF/Account/*/SavedVariables/Keystone*.lua` and produces trend reports.
    - `/ks compare` (opt-in) exchanges version and Plan hashes with group members over an addon-message prefix.

---

## 6. Quality practices

| Area | Practice |
| --- | --- |
| Static checks | luacheck (WoW globals, no new globals allowed), LuaLS annotations, StyLua, TOC validator script |
| Unit tests | busted with a stubbed WoW API: Semver, Resolver, Registry, Manifest, migrations |
| Resolver scenarios | table-driven fixtures (manifests + policy in, expected Plan out): cycles, conflicts, pins, mismatches |
| Contract tests | one shared suite per contract, run against every provider and adapter |
| UI tests | golden tests for OptionsGen; layout tests for anchor chains, cycles and UI scales; fuzzing of the import parser |
| In-game | `/ks selftest` toggles a sandbox plugin 100× and checks for leaked events, hooks, frames and memory; taint log checked in and out of combat |
| Release | CI on push, BigWigs packager, semver and a CHANGELOG for core, each contract and each plugin; deprecations warn in dev mode and are removed at the next major version |
| Resilience | `/ks safe` boot (automatic after a crash during boot), error budget, migrations on a copy with `_backup` |
| Review checklist | no globals; events via `ctx`; allocation-free hot paths; protected work via `ctx:Secure`; migrations for schema changes; contract version bumps |

---

## 7. Customization

### 7.1 Layers

```
defaults -> theme -> profile -> character -> live edits
```

`ctx:Get(path)` walks the layers. The panel shows where each value comes from and offers "reset to inherited". Changes broadcast `SettingChanged:<plugin>:<path>`, and widgets update in place without a reload.

### 7.2 Declarative settings

```lua
P.options = {
  { key = "format", type = "select", values = { "%H:%M", "%H:%M:%S" } },
  { key = "size",   type = "range",  min = 8, max = 24, step = 1, theme = "font.size.body" },
  { key = "font",   type = "media",  mediatype = "font" },
  { key = "advanced", type = "group", collapsed = true, children = { ... } },
  { key = "hideInCombat", type = "toggle", scope = "character" },
}
```

Supported types: `toggle`, `range`, `select`, `multiselect`, `color`, `media`, `keybind`, `text`, `group`, `header`, `execute`. From one declaration the core generates the options panel (via the `Settings` API or `InterfaceOptions`), `/ks set|get`, validation and search.

### 7.3 Themes

- A theme is plain data made of semantic tokens: `color`, `font`, `texture`, `metric`, `sound`, `motion`.
- Themes inherit from each other, and a profile can override single tokens.
- Dynamic tokens: `classColor` (respects `CUSTOM_CLASS_COLORS`), `reactionColor`, `powerColor`.
- Switching sends `ThemeChanged`; everything registered with `ctx:Themed` re-applies its tokens.
- Built-in themes: **Modern Dark** (default, §8), Graphite, High Contrast, and three Blizzard looks built from client art: **Blizzard** (dialog background and metal dialog border, Friz Quadrata, gold titles, classic status bar), **Blizzard Dark** (dark dialog background with the silver tooltip border), and **Tooltip** (navy GameTooltip).
- Besides tokens, a theme has **frame styles** per kind (`panel`, `toast`, `control`, `small`, `bar`; `flat` is always 1 px). Each style names a background and a border by their LibSharedMedia names, plus edge size, inset and tiling, and says whether the art is tinted with the color tokens or shown in its own colors. It also has **chrome** flags (filled title bar, accent gem, shadow).
- **Panel art** is a picture stretched over a panel (not tiled), the way the spellbook and the quest log draw their pages. A theme can list candidates, and the first one the client has wins: **Quest Log** uses the quest log's dark paper, **Parchment** uses quest parchment or a spellbook page, with ink text and light controls (`tone = "light"`). The art browser (`/ks art`) reads the large textures straight off Blizzard windows that are open (spellbook, professions, quest log, character, any `UIPanelWindows` entry). It also checks a list of known backgrounds against the client (atlases through `C_Texture.GetAtlasInfo`; files by `SetTexture` returning `false`). Clicking one saves it as `ui.panelArt`; `false` means no art, and nil means the theme's.
- **Window frame.** Titled panels can wear Blizzard's own window, the frame the options, quest log and profession windows have. That means the nine-slice layout `ButtonFrameTemplateNoPortrait` (metal frame with a title bar; bronze on WoW: Forever) and `UIPanelCloseButton`, which OpenMap uses on this client too. Content goes 6 px in from the left, 21 below the title bar, 2 from the right and 3 from the bottom; the panel's art, or a plain fill, draws the background. Quest Log, Professions and Parchment use it by default; Appearance > Window frame switches between Theme default, Blizzard window and Plain on any theme. Without the layout (other clients), panels keep the theme's own frame.
- **Blizzard controls.** With `controls = "blizzard"` (the Blizzard themes) or Appearance > Controls, widgets are built from the options window's own templates. That's the same set Questie's options use on this client: `UIPanelButtonTemplate` (red buttons), `SettingsCheckboxTemplate`, `WowStyle1DropdownTemplate` (modern menu with radio entries), `OptionsSliderTemplate` redrawn with the `Minimal_SliderBar_*` atlases, and `InputBoxTemplate`. Section headers (`W.Section`) use `GameFontNormalMed1` with the `Options_HorizontalDivider` line, and the Keystone window shows its categories as a left-hand list (`W.NavList`) instead of top tabs. Every native widget keeps the methods pages call, and a missing template falls back to Keystone's widget. Widgets are built once, so the choice is fixed for the session (`Theme:Controls()`), and changing it offers a reload. Parchment keeps Keystone's controls, because Blizzard's are drawn for dark windows. Ghost buttons and segmented choices stay Keystone's.
- The Appearance tab is grouped into sections: Theme, Textures and fonts, Color and size, Feedback and accessibility, Profile and layout. Plugin option groups use the same section headers.
- The user can override the panel background, panel border, bar texture and font on any theme (Appearance tab). The lists come from LibSharedMedia, so media other addons register appears too. Art only later clients ship (Garrison, Collections, Achievement folders) is hidden on classic.
- Accessibility: global font scale, minimum font size, colorblind-safe palette, reduced motion.

### 7.4 Media

- Media lives in addon folders: textures as `.blp`/`.tga` with power-of-two sizes, fonts as `.ttf`, sounds as `.ogg`. A brand-new file needs a client restart.
- All media is registered with **LibSharedMedia-3.0**, so it is shared both ways with Prat, Bartender4 and others.
- Media packs are plugins (`media.pack@1`). `Keystone_Media_User` takes user files listed in a plain data manifest.
- Textures are packed into atlases and selected with texture coordinates. Button skins go through **Masque** when it is installed.

### 7.5 Widget kit

| Widget | Notes |
| --- | --- |
| Panel | themed background and border, title bar; `BackdropTemplate` or NineSlice per client |
| Button, IconButton, Toggle, Slider, Dropdown, ColorSwatch, EditBox | every interaction state (§8.3), keyboard focus |
| StatusBar | smooth fill using AnimationGroups, optional text and spark |
| List | virtualized and pooled; ScrollBox where the client has it |
| Tabs, Tooltip, ContextMenu, Toast, Icon | themed |

Pixel-perfect: sizes and borders snap to whole screen pixels (`PixelUtil` plus effective-scale math).

### 7.6 Panels and layout

```lua
ctx:Panel("xp.bar", {
  title = L.XPBar,
  default = { point = "BOTTOM", rel = "UIParent", relPoint = "BOTTOM", x = 0, y = 4, w = 500, h = 12 },
  min = { w = 100, h = 6 }, max = { w = 2000, h = 60 },
  movable = true, resizable = true, scalable = true, strata = "MEDIUM",
  secure = false,
  visibility = "[combat] show; [mod:alt] show; fade",
  fade = { idleAlpha = 0.3, mouseover = 1, delay = 1.5 },
  build = function(frame, ctx) end,
})
```

- Positions are stored per profile, relative to `UIParent` or another panel. Anchor chains are allowed; cycles are blocked. Positions survive changes in resolution and UI scale.
- **Mover mode** (`/ks move`): drag, resize, arrow-key nudge (Shift = 10 px), snapping to grid, edges, centre lines and other panels, alignment guides, undo/redo, cancel. Secure panels lock in combat.
- **Edit Mode**: integrates through LibEditMode on clients that have it.
- Visibility conditions: `combat`, `group`, `raid`, `instance`, `mounted`, `resting`, `target`, `mod:*`, `mouseover`, `fade`. Secure panels use `RegisterStateDriver`.
- Layout presets are saved per profile. Docking containers come in a later phase.

### 7.7 Third-party theming, sharing, safety

- Adapter `skin(theme)` uses the target's own API or LibSharedMedia names first, and frame hooks on non-secure frames as a fallback. Each third-party skin can be switched off individually.
- Profiles, themes, layouts and full setups use one versioned, compressed string format. Import is partial (pick parts) and shows a diff preview first.
- Imports are **data only**: nothing is ever executed, and every value is checked against the option schema.

---

## 8. Default theme: Modern Dark

**Principles:** quiet by default; depth from layered surfaces rather than heavy borders; one accent, used only for focus and active elements; every interaction gets feedback scaled to its importance and context.

### 8.1 Tokens

**Surfaces**

| Token | Hex | Use |
| --- | --- | --- |
| `surface.0` | `#0B0C10` | backdrop / overlay dim (alpha 0.6) |
| `surface.1` | `#111318` | panel body (alpha 0.94; user can lower to 0.75) |
| `surface.2` | `#171A21` | cards, title bars |
| `surface.3` | `#1F232C` | inputs, row hover |
| `surface.4` | `#282D38` | pressed / selected |
| `border.subtle` | `#2A2F3A` | hairlines, dividers |
| `border.strong` | `#3A4150` | input outlines |

**Text and semantic colors**

| Token | Hex | Notes |
| --- | --- | --- |
| `text.primary` | `#E7E9EE` | ~15:1 on `surface.1` |
| `text.secondary` | `#A3A9B5` | ~7.5:1 |
| `text.muted` | `#6E7583` | hints and labels only |
| `accent` | `#5B8CFF` | user can switch to class color or a custom color |
| `success` | `#3DDC97` | |
| `warning` | `#FFB547` | |
| `danger` | `#FF5C6A` | |
| `info` | `#5CC8FF` | |

Semantic colors always come with an icon or shape (✓ ⚠ ✕ ●), so color is never the only signal. A colorblind preset switches to blue and orange.

**Typography** — Inter (title 14 SemiBold, body 12 Medium, small 10) and JetBrains Mono Medium 12 with tabular figures for numbers. Both fonts are OFL-licensed and bundled with their license files. CJK locales fall back to the client's own fonts.

**Metrics** — Comfortable: radius 4, border 1 px, padding 10, gap 6, row 24, title bar 26, icon 16. Compact: 3 / 1 / 6 / 4 / 20 / 20 / 14.

**Motion** — instant 80 ms, quick 150 ms, normal 250 ms, slow 400 ms; ease-out. Reduced motion removes movement and pulses but keeps opacity and color changes.

### 8.2 Status language

| Meaning | Mark | Color |
| --- | --- | --- |
| Enabled / healthy | ● | success |
| Disabled by user | ○ | muted |
| Suppressed / inactive | ◐ | warning |
| Blocked / failed | ✕ | danger |
| Working | ◌ spinner | info |
| Reload pending | ⟳ | warning |

### 8.3 Interaction states

| State | Visual |
| --- | --- |
| Rest | `surface.3` fill, `border.strong` |
| Hover | one step lighter (`surface.4`), 80 ms |
| Pressed | `surface.4`, content shifts down 1 px |
| Focus | 1 px accent ring plus a soft `accent.muted` glow |
| Selected | accent fill, or an accent left bar on rows |
| Disabled | 40% opacity, tooltip explains why |
| Loading | shimmer, or a spinner on buttons |
| Invalid | danger border plus an inline message; the bad value is not saved |
| Changed, not applied | warning dot plus "Apply / reload required" |

### 8.4 Smart feedback

All feedback goes through `ctx:Feedback(kind, opts)`. Kinds: `success`, `error`, `changed`, `attention`, `threshold`, `progress`, `toast`.

1. **Priority** — `low`, `normal`, `high`, `critical`; higher feedback on a target pre-empts lower.
2. **Coalescing** — repeats on the same target within 0.5 s merge (ten XP ticks become one "+1,240 XP" badge).
3. **Combat-aware** — in combat only `high`+ is shown, without sound; lower-priority toasts become a single summary toast after combat.
4. **Attention decay** — the first pulse is full strength; repeats within 30 s fade to a static accent edge. Nothing pulses in a loop.
5. **Thresholds trigger once** — bars blend accent → warning → danger and pulse once when crossing a threshold; recovering gives a short success tint.
6. **Delta indicators** — numbers count over 400 ms in the mono font; a `+350` / `−20` badge (▲▼) floats up and fades.
7. **Idle fade** — panels drop to their idle alpha out of combat and come back when something relevant changes.
8. **Undo instead of confirm** — reversible actions apply immediately with a 5 s Undo toast; only irreversible actions ask for confirmation.
9. **Explain in place** — non-running states show a reason line on the row itself, linked to `/ks explain`.
10. **Safety limits** — at most 3 flashes per second and 3 toasts on screen (older ones stack as "+N more").

**Intensity setting:** Off · Subtle · **Normal** (default) · Expressive. Sounds (`click`, `confirm`, `alert`) play on the SFX channel and are muted in combat by default.

**Performance:** shared, pooled AnimationGroups; one interpolation driver that has an `OnUpdate` only while something is animating; coalescing happens before any frame is touched.

### 8.5 Media assets (`Keystone_Media`)

| File | Size | Contents |
| --- | --- | --- |
| `Textures/Keystone.tga` | 256×256 | rounded 9-slice (r4), shadow 9-slice, glow, focus ring, spinner, shimmer |
| `Textures/Bar.tga` | 256×32 | flat statusbar with a faint vertical gradient |
| `Textures/Icons.tga` | 256×256 | 16 px line icons drawn at 32 px |
| `Fonts/*.ttf` | — | Inter, JetBrains Mono, OFL license files |
| `Sounds/*.ogg` | < 30 KB each | click, confirm, alert |

Most visuals tint `Interface\Buttons\WHITE8X8`. Source art is SVG in the repo, rendered to TGA by a script.

---

## 9. Build order

1. Core + tooling: Compat, Semver, Manifest, Registry, Resolver; luacheck, StyLua, busted, TOC validator.
2. Lifecycle, Context, Bus, Guard, Storage; telemetry ring buffers; `/ks report`.
3. Slash commands: `status`, `explain`, `plan`, `apply`.
4. Modern Dark tokens, widget kit with every state, OptionsGen, feedback service, `Keystone_Media` assets.
5. `Keystone_Dev`: self-test and leak test.
6. First contracts and adapters: `chat.frame` (Prat, Chattynator), `quest.db` (Questie).
7. ~~Migrate your first own addon to a plugin.~~ Skipped: none of the installed addons are your own, so `Keystone_XPBar` and `Keystone_ChatTimestamps` are the reference plugins.
8. Panels, mover mode, layout presets. **Done.**
9. Import/export, third-party skins (framework, plus a Questie tracker skin), offline SavedVariables analyzer, edge docking. **Done.** Tabbed dock containers are not planned yet.
10. Element looks and easy customization (§9.1). **Planned.**

### 9.1 Element looks and easy customization (planned)

**Direction (decided 2026-11-23).** Keystone grows its own ecosystem of elements. Other addons are studied for ideas, but their code is not copied: each one is rebuilt Keystone's way. Adapters remain for addons a user wants to keep. Customization happens in Keystone's mover, which gives more control than Blizzard's Edit Mode. Advanced settings are hidden by default.

**Principles**

- **Looks, not knobs.** Each element offers two to four named, previewed looks. "Match theme" is the default, so an untouched UI stays consistent. Users never see inheritance levels: an element's value is either "Match theme" or something they picked.
- **Customize where the element is.** In mover mode, clicking an element opens its style popover. The popover has a look gallery (hover previews live, click applies), the element's few real options (size, opacity, text, visibility rule), Reset to theme, and an **Advanced** expander for per-element textures and fonts. Moving, snapping, docking and presets work as today.
- **One question on first run.** A single prompt with preview cards (Modern Dark, Blizzard, Quest Log, Professions); one click and done, changeable later. The idea is borrowed from XPForever's one-time Modern/Classic prompt.
- **Short Appearance tab.** A theme gallery with previews, accent and size at the top. Textures, fonts, controls, window frame and panel art go under a collapsed **Advanced** section.
- **Always reversible.** Live preview on hover, Undo on every change, Reset per element and Reset everything.

**XP bar looks (first element)**

| Look | What it is |
| --- | --- |
| Match theme | today's bar in the theme's frame and bar texture |
| Blizzard | the game's own XP bar art (`UI-HUD-ExperienceBar-*` atlases, checked with `C_Texture.GetAtlasInfo`), optionally sitting where the default bar was |
| Bronze | the WoW: Forever action-bar style: bronze edge with light and dark bevel, dark track, segment dividers |
| Minimal | a thin line with no frame |

Feature ideas taken from XPForever's design and rebuilt: segment dividers, a spark at the fill edge, a flash on XP gain, a slow pulse while rested, and XP from completed quests shown ahead of the fill.

**Data and API**

- Per profile: `elements[id] = { look, scale, alpha, options = {}, advanced = { statusbar, font, background, border } }`. Missing values mean "Match theme". Import/export gets an "Element styles" part.
- Plugins declare looks with their panels: `ctx:Panel(id, { looks = { key = { label, available(), apply(frame, theme) } }, options = { ... } })`. A look whose art is missing falls back to "Match theme".

**Phases**

1. Advanced expander, and the theme gallery on the Appearance tab. **Built.** Each gallery card draws its theme as it ships (`Theme:Describe`): its real frame or Blizzard window, art, title font, colors, a button and a bar, at full size scaled to 62% so border art keeps its proportions. Clicking a card switches the theme, with Undo. Advanced (controls, window frame, panel art, opacity, textures, font, and "Reset advanced to theme") is collapsed by default, remembered per account, and shows "N changed" on its header.
2. Element style data, plus the mover popover (looks, options, advanced, reset, undo).
3. XP bar looks and the new XP bar features.
4. First-run style prompt.

## 10. Implementation notes (v0.1.0)

Where the code differs from the design above, and why:

- **Safe mode is not automatic after a client crash.** SavedVariables are written only on logout or reload, so a "boot in progress" flag can't survive a crash. Instead, a Lua error during boot switches that session to safe mode, and `/ks safe on` arms it for the next login.
- **Hooks are installed once per (object, method)** and call a list of functions that teardown clears. This makes re-enabling safe even when a plugin passes a fresh closure each time; the leak test checks it.
- **No custom textures yet.** Modern Dark is drawn by tinting `WHITE8X8`, with circle masks for dots and knobs, and the Blizzard looks use client art. The texture atlas and soft shadows from §8.5 are deferred.
- **Frames are drawn the way the game draws them.** The first version handed the old border images (`UI-DialogBox-Border`, `UI-Tooltip-Border`) to the backdrop system with sizes picked by hand. On the XP bar this broke visibly. The bar was shorter than two of the border's corners, so the side pieces got a negative length and stuck out above and below the bar (seen in-game, 2026-11-23). Now:
  - Panels and toasts wear the game's nine-slice layouts when the client has them: `Dialog` (Blizzard; content 11 px in, as Chattynator uses it), `TooltipDefaultLayout` (Blizzard Dark, Tooltip, toasts; 4 px, as Mappy uses it), and `ButtonFrameTemplateNoPortrait` (the window with a title bar). Their own center stays hidden, and Keystone draws the background: art, the theme's tiled texture, or its color.
  - Backdrop art is only the fallback (clients without a layout, or a border the user picked). `W.FitStyle` gives any frame smaller than two corners a 1 px border, re-checked on resize.
  - Controls and bars on the classic themes have 1 px borders in the theme's border color.
  - Small elements aren't framed like windows. On the classic themes, status bars wear the game's own bar art (`UI-HUD-ExperienceBar-Frame`, `-Background`, and `-Fill-Prediction` for rested XP), drawn the way Bartender4 does and XPForever's Classic style uses it. The fill is a solid color 3 px in from the pointed ends. A "bare" panel holding such an element (the XP bar) draws no frame on textured themes.
  - `/ks report` lists which layouts and bar atlases the client has, so how a theme draws can be checked against evidence.
  - Gallery previews draw layout pieces unsnapped (`SetSnapToPixelGrid(false)`, as Questie does), so they line up at 62% scale.
- **The Blizzard themes use only client textures that other addons already use on this 16001 client:** dialog background, dark dialog background and border; tooltip background and border; and `TargetingFrame\UI-StatusBar`. `Keystone_Media` registers those under their LibSharedMedia names too, so the themes still work if another addon brings an older LibSharedMedia.
- **Fonts are optional.** `Keystone_Media` registers Inter / JetBrains Mono only if the `.ttf` files load; otherwise Arial Narrow (or the localized client font) is used.
- **Import/export strings** (`Core/Share.lua`) look like `!KS1!<payload>`. The payload is a strict data-only serialization (booleans, finite numbers, strings up to 4 KB, tables with string or number keys; never `loadstring`), with a checksum, DEFLATE compression (embedded LibDeflate) and a printable encoding. The parser caps input size, nesting depth and value count. A schema then keeps only known profile keys with valid values and lists everything it skipped. Plugin settings are checked against the plugin's option schema at import, or when the plugin next loads if it isn't loaded yet (`Settings:SanitizeStored`).
- **Parts** are Appearance, Panel positions, Layout presets, Plugin settings, Plugins/providers/skins, and Third-party addon choices. Importing a part replaces it wholesale (defaults fill any gaps), shows a value-by-value diff first, and offers Undo afterwards. Exports never contain character names, chat or free-form plugin data. Third-party addon choices only set the desired state; the usual reload plan (`/ks apply`) does the rest.
- **Layout presets** are stored per profile (`layoutPresets`). Each one is a named copy of the panel positions. `/ks layout save|load|delete <name>` or the Appearance tab manage them; loading and deleting both offer Undo, and loading is blocked in combat.
- **Flavor detection** falls back to the interface number when `WOW_PROJECT_ID` matches no known project constant (the 16001 client does this), so 16001 counts as `classic`.
- **Boot timings** in `/ks report` show each phase's own time and the cumulative time. The `login (loading screen)` phase is the wait between the core loading and `PLAYER_LOGIN`, not Keystone work.
- **Third-party skins are settings skins** (`UI/Skins.lua`). An adapter lists values to set through the target addon's own settings (fonts by LibSharedMedia name, colors, toggles), plus a `refresh` step. Keystone saves each original per character and re-applies on theme changes. Turning the skin off, or disabling the adapter, writes the originals back; a value the user changes in the target addon is left alone from then on. Frame-restyling skins (`skin = function`) remain possible but can't be undone without a reload.
- **Skins shipped:** the Questie tracker only. It gets the Keystone fonts (only when `Keystone_Media` has its `.ttf` files; Questie's font sizes are kept), a Modern Dark background, and no white border. Chattynator is not skinned: its skin system is private to the addon, and its built-in "dark" skin already matches. Prat-3.0 isn't loaded here.
- **Docking is edge docking.** In mover mode, dropping a panel within 12 px of another panel's edge (above, below, left or right, with overlap) saves its position relative to that panel. An accent bar marks the target edge while dragging. Aligned left or right edges snap to 0, and moving the parent carries docked panels with it. Dragging a panel away, right-click reset, or Shift+drop detaches it. Resizing a docked panel keeps the dock. Cycles are refused (a panel can't dock to anything anchored to it). Tabbed containers that share one frame were left out: they would need panel content to be re-parented, which current plugins don't support.
- **The offline analyzer** (`Keystone/tools/analyze.lua`, LuaJIT) reads `WTF/Account/*/SavedVariables/Keystone.lua` in an empty sandbox and writes a Markdown report. It covers Keystone's own boot time per session (loading screen separated), plan changes between sessions, sampled performance trends, errors, persisted warnings, profiles, and saved data for ids that are no longer installed. Its first run on real data flagged a character key without a realm name (`Nx-`).
- **Character keys** (`Storage.CharKey`): on WoW: Forever (regional unique names) characters have no realm, so the key is name-surname (`Nx-Priest`), the same identity AceDB and XPerl use; `GetRealmName()` there is empty or names a megaserver node. Elsewhere the key is name-normalized realm. A 0.1.0 record (`name-realm`, or `name-` with an empty realm) is moved to the new key on first login, never over an existing record. On WoW: Forever, characters sharing a first name also shared the old `name-` record, so the first of them to log in takes it over. Confirmed in-game: `Nx-` moved to `Nx-Priest` with its profile, data and skin state.
- **The third-party `chat.frame` adapters wrap `ChatFrameN.AddMessage`** (default chat and Prat) or use `Chattynator.API.AddModifier`. Wrappers are never removed, to avoid clobbering other addons' wrappers.

## 11. Verification status

- Structure check of all Lua files and TOC validation: passing (`Keystone/tools`).
- Pure specs (`Keystone_Dev/Specs`) run offline under LuaJIT 2.1 (Lua 5.1 semantics, installed via `winget install DEVCOM.LuaJIT`): `luajit Keystone/tests/run.lua` from `Interface/AddOns` gives 67 passed, 0 failed, 364 assertions (including the analyzer's offline-only specs). Every Lua file compiles under LuaJIT.
- In-game (first report, 2026-11-23): boot resolves every plugin and adapter with no errors, and the self-test ran. Keystone's own boot work (discover through ready) took about 5.5 ms.
- In-game (second report, 2026-11-23): flavor detected as `classic`; boot phases take 0.4–2.6 ms each (about 5 ms in total, after a 5.5 s loading screen). `/ks export` and `/ks import` work.
- Mover mode and layout presets (save and load) work in-game.
- Confirmed in-game (2026-11-23): the Quest Log theme in the Blizzard window (bronze frame, centered title, Blizzard close button), Blizzard controls, the category list, section headers, and the XP bar in Blizzard's bar art. `/ks report` showed `Dialog`, `TooltipDefaultLayout` and `ButtonFrameTemplateNoPortrait` and all bar atlases present on this client.
- The Keystone window opens at 1080 x 620 with the category list (860 x 560 without) and resizes from its bottom-right corner (size saved). Option rows fit their pane: the label column shrinks on narrow panes and notes stay inside it.
- Questie tracker skin: applying it works in-game. The first in-game test found that reverting didn't restore an original of `false` (the background setting), because of an `a and b or c` pattern in `Skins.Plan`. That is fixed and has a spec, and the user confirmed it in-game.
- Edge docking works in-game.
- Blizzard, Blizzard Dark and Tooltip themes and the texture and font overrides work in-game.
- Panel art, the art browser (`/ks art`) and the Quest Log theme work in-game; the user picked the profession window backgrounds. (A broken profession window seen while testing turned out to be the character being dead, not Keystone; the scan still skips regions whose layout is not settled.)
- Not yet run in-game: the Parchment and Professions themes, the Blizzard window frame, Blizzard controls, section headers, the category list, the theme gallery and the Advanced section.

## 12. Open questions

- Accent default: fixed blue `#5B8CFF` or the player's class color? (implemented: blue, class color selectable)

Decided while implementing (change if wrong): self-contained core (LibStub, CallbackHandler and LibSharedMedia embedded, no Ace3); `16001` client first, with the flavor/API shims in place for others.

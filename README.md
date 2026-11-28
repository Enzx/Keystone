# Keystone

Keystone is a plugin-based interface suite for WoW: Forever. The core addon loads plugins on demand, resolves what each plugin needs from the others, wraps supported third-party addons, and gives every plugin the same themes, settings pages, mover and feedback. Each part of the interface is its own plugin, so you turn on only what you use.

**Status:** beta. Built and tested on the WoW: Forever client (interface 16001). Other clients are untested.

## Plugins

| Plugin | What it does | Command |
|---|---|---|
| Keystone | The core: plugin manager, themes, settings, the mover, feedback and the self-report | `/ks` |
| Action Bars | The game's action bars in Keystone panels: thirteen bars with their own look, layout, paging and show rules; key bindings by hovering a button; pet, stance, totem and bag bars, micro menu | `/ks bars` |
| Chat | Chat that sorts itself: views and your own tabs with alert counts, channel colors on a stripe and a short chip, class and link icons, grouped lines, folded repeats and channel noise, mentions and whisper conversations | `/ks chat` |
| Classic Extras | A swing timer for main hand, off hand and ranged | `/ks swing` |
| Combat Log | An on-screen log of the fight with the game's icons and colors, merged repeats, a summary after the fight and a recap when you die | `/ks combat` |
| Minimap | The minimap in a Keystone panel: round or square, its own look and border, zone, clock and coordinates, the game's buttons placed or hidden, addon buttons in a drawer | `/ks minimap` |
| Panes | Decorative backgrounds drawn in the mover, made of layers; elements dropped on them move with them | `/ks panes` |
| Raid Frames | Raid frames by group, role or class, with incoming heals, shields, debuff highlights, aggro, range fade and a test raid | `/ks raid` |
| Status Bar | A row of readings along a screen edge: zone, coordinates, gold, bags, durability, latency, frame rate, time; it can hold the XP bar | `/ks status` |
| Unit Frames | Player, target, target of target, focus, pet and party frames in five looks (Tiles, Match theme, Blizzard, Bronze, Minimal), with cast bars and cast effects, auras, elite marks, a frame editor and layouts that switch by themselves | `/ks frames` |
| XP Bar | The XP bar with quest and rested XP, XP per hour, time and kills to level | `/ks xp` |
| Adapters | Wraps Prat-3.0, Chattynator, Questie and the default chat so plugins can work with them | |
| Media | The default fonts pack (see "Fonts" below) | |

## Install

1. Download the latest release zip from the [Releases](../../releases) page.
2. Extract it into `World of Warcraft/_forever_/Interface/AddOns/`, so the `Keystone` and `Keystone_*` folders sit directly in `AddOns`.
3. Start the game, make sure Keystone is enabled in the addon list, and open its settings with the Keystone button on the minimap (left-click) or `/ks`. Right-clicking the button, or `/ks move`, opens the mover.

Plugins load only when they are turned on in Keystone's plugin page; turning one off undoes what it changed.

## Fonts

Keystone looks best with Inter and JetBrains Mono, both under the SIL Open Font License 1.1. They are not shipped in this repository: put the files named in `Keystone_Media/Fonts/README.txt` in that folder and restart the game. Without them Keystone uses the client's own fonts.

## Credits

- **X-Perl UnitFrames** by Zek (GPL v3). The Unit Frames plugin's Tiles look closely follows X-Perl's tiled unit frames: separate bordered tiles for the name, the bars, the portrait and the level. Keystone draws that look with its own code; no X-Perl code or art is used.
- **Blizzard Entertainment.** The addon list icons are the game's own icons, and some looks and effects (the Blizzard look, cast effects, elite dragons) use the game client's own textures and atlases. All of them are read from the client at run time; none of the game's art is shipped here.
- **Bundled libraries**, each under its own license:
    - LibStub (public domain)
    - CallbackHandler-1.0 (BSD)
    - LibSharedMedia-3.0 (LGPL v2.1)
    - LibDeflate by Haoqian He (zlib)
    - LibActionButton-1.0 and LibButtonGlow-1.0 by Hendrik Leppkes (BSD)
- **Supported addons** (wrapped by the Adapters plugin, not bundled): Prat-3.0, Chattynator, Questie.

## Development

The offline checks (specs, Lua syntax, TOCs, globals, bar textures) run with Python 3 and LuaJIT:

```
python Keystone/tools/check.py
```

`Keystone/tools/bars.py` draws the bar textures. `Keystone_Dev` holds the in-game self-tests (`/ks selftest`) and is left out of release packages.

## License

MIT, see [LICENSE](LICENSE). The bundled libraries keep their own licenses.

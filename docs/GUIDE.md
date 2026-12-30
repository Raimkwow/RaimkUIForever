# RaimkUIForever

A lightweight, configurable interface for **World of Warcraft: Forever** (1.60.1, Interface 16001).
Built for stability, performance and a clean look. Every module is optional and can be turned
back to the default Blizzard interface at any time.

Open the settings with `/ruif` (aliases: `/ruf`, `/raimkuiforever`). Diagnostics: `/ruif status`.
Preview the PvP / Group icons out of combat: `/ruif test`. Place flyouts: `/ruif fly` (`/ruif fly where` lists where each one sits).

## Features

**Unit Frames**
- Retail-style player, target, focus, target-of-target and pet frames, built on top of Blizzard's own frames.
- Cast bars for player, pet, target and focus: shaded fills, the action buttons' metal frame in silver or bronze, the spell name inside the bar and a size option for your own bar.
- Totems & summons bar: totems, temporary summons and effects like Consecration as framed icons with the time left, copies of one spell stacked with a count, a fold arrow to show one icon or all, movable, horizontal or vertical, silver or bronze.
- Target and focus keep Blizzard's native bars, so the frames look the same in and out of combat.
- Optional class colors (also in battlegrounds, where the game hides the class), reversed target bars, levels and names, and hiding of the name background, glows and threat percentage.

**PvP / Group**
- Crowd control on Blizzard's party and raid frames: a big icon in the middle of the frame with its timer and a glow, so you see at once who is stunned, feared or otherwise crowd-controlled.
- Optional big defensives: a smaller icon on the right when someone uses a major defensive (short effects only, so drinking, food and class buffs stay out).
- Glow style, colours, size and intensity, plus a Test button with labelled sample icons. Blizzard's frames and settings are left untouched.

**Dark Mode**
- Gray or bronze tint for frames and interface artwork, with adjustable darkness and per-category switches.

**HUD & Minimap**
- Clean or hidden bag bar and micro menu, foldable bag arrow, minimap opacity.

**Bags**
- A bag window in Forever's own bag frame: automatic sections side by side (hearthstone, potions, food, recipes and more) or each bag apart with its empty slots, your quiver and keyring apart, sections that fold away with a click, item level search (`200-300`, `>250`), junk value and Dark Mode.
- Item level, upgrade arrow, quest glow, stronger quality borders, usable mark, faded junk and a quest bag that uses the game's own bag assignment, in your bags and in Blizzard's bank.
- Item counts on tooltips: how many each of your characters keeps in bags and bank, plus the warband bank.

**Action Bars & Auras**
- Rounded button border styles (Silver, Silver Fine, Bronze, Bronze Fine, Thin), out-of-range in red, hidden keybinds and macro names, readable aura timers.
- Flyouts: one button on a slot opens a column of the same family (food, drink, potions, elixirs, scrolls, bandages, rogue poisons, hunter pet, warlock demons, mage portals and conjuring, shaman imbues), best first, with counts. Place them with `/ruif fly`, Shift-drag them onto any slot, open on click, key or hover, optionally invisible until mouseover. Works in combat.

**Quality of Life** (each one off until you enable it)
- Sell junk, repair with your gold or the guild's, accept and turn in quests, hide red error messages and the zone title.

**Camera & Graphics**
- Zoom distance and comfort settings, three graphics presets (Performance, Balanced, Quality), a frame rate limit (60, 100, 144 or 240) to keep your graphics card cool and quiet, and two image looks. Everything is saved with a backup of your original values.

**Profiles**
- Named setups shared by all your characters: create, copy, switch, delete or reset. Each character remembers its own.

## Notes

- Settings are stored in `RaimkUIForeverDB`.
- Nothing runs every frame; work is done only when the game reports a change.
- In combat the addon never moves or resizes protected Blizzard frames; it only changes artwork.

## Credits

RaimkUIForever by RaimkEU. Game artwork belongs to Blizzard Entertainment.
Copyright (c) 2026 RaimkEU. All rights reserved; see `LICENSE.txt`.
Third-party notices are in the `licenses` folder.

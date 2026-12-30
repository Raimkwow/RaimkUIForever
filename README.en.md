# RaimkUIForever

[Español](README.md) · **English**

Lua addon that improves the **World of Warcraft: Forever** interface. It is modular: each part is switched on separately, and you can go back to the original interface at any time.

![RaimkUIForever cover](docs/img/portada.jpg)

**[Download on CurseForge](https://www.curseforge.com/wow/addons/raimkuiforever)** · More than 200 downloads (December 2026)

## What it does

- **Unit frames and cast bars** in the Retail style, built on Blizzard's own frames.
- **Bag window** with automatic sections, item level search and item counts across characters.
- **Flyout menus** on the action bars that also work in combat.
- **Crowd control icons** on party and raid frames.
- **Profiles** shared between characters: create, copy, switch, reset and delete.
- **Its own settings panel**, with a page per module.

| Bags | Settings panel |
|---|---|
| ![Bag window](docs/img/bolsas.jpg) | ![Settings panel](docs/img/panel.jpg) |

## Technologies

| Technology | What I use it for |
|---|---|
| **Lua** and the World of Warcraft API | The whole addon, about 11,300 lines |
| **LuaJIT** | Running the automated tests outside the game ([tests](tests)) |
| **PowerShell** | Running every test at once |
| **Python** and Pillow | Drawing the textures of the bars and buttons ([tools](tools)) |
| **Claude** (Anthropic's AI) | Assistant for coding, testing and documentation |
| **CurseForge** | Publishing the releases |

## Technical notes

- **Event-driven:** work is done when the game reports a change.
- **Combat restrictions:** the game blocks changes to protected frames during combat, so those changes wait until it ends.
- **Reversible changes:** the original state of each element is kept so it can be restored.
- **Saved data:** settings and profiles persist between sessions.

## Automated tests

The tests load the addon in a simulated World of Warcraft client, without opening the game. There are more than 900 checks, including a stress test that changes options and profiles at random and simulates fights. See [tests](tests) for how to run them.

## How I use AI

I developed this addon with **Claude**, Anthropic's AI, as a programming assistant:

- **I decide** what each feature does and how it looks, and I test the versions in the game.
- **Claude helps me** write and review the code, the tests and the documentation.
- **I check the result** with the automated tests and with the `/ruif status` report in the game, because AI-written code fails too.

## Structure

```
Core.lua, Compat.lua     Startup, defaults and compatibility
Profiles.lua             Profiles
Layout.lua               Applying and restoring changes
Options.lua              Settings panel
RaimkAuraKit.lua         Aura icon engine
Modules/                 One file per feature
Modules/UnitFrames/      Unit frames, split into seven parts
media/                   Textures
tests/                   Automated tests
tools/                   Python scripts for the textures
```

## Installation

Copy the repository to `World of Warcraft/_forever_/Interface/AddOns/RaimkUIForever`, restart the game and open the settings with `/ruif`.

## More information

[Addon guide](docs/GUIDE.md) · [Changelog](CHANGELOG.md)

## License and credits

© 2026 RaimkEU. All rights reserved. The code is published for viewing only: copying it, redistributing it or publishing modified versions is not allowed without written permission. Full terms in [LICENSE.txt](LICENSE.txt).

Parts of the unit frame code are adapted from [Deno Retail Frames](https://github.com/DenoHearth/DenoRetailFrames), by Deniz, under the MIT License ([full notice](licenses/THIRD-PARTY-NOTICES.txt)). That code stays under its own license. World of Warcraft and its game artwork are property of Blizzard Entertainment.

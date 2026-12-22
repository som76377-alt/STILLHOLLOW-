# STILLHOLLOW

**STILLHOLLOW** is an Android-first study RPG: real study work advances the player's quests, progression, collection and in-game economy.

This repository has been reset to a clean project foundation. The previous exploration and arena prototypes are no longer part of the current source tree; their commits remain in Git history.

## Current status

- Godot 4.7.2 project scaffold
- Android ARM64 debug-export configuration
- One main application scene and a boot smoke test
- Single GitHub Actions workflow for import, smoke test and APK export
- Structured asset library for uploads, characters, dungeons, items, UI, audio and materials
- Design and architecture documents ready for implementation

Gameplay systems are **not implemented yet**. Session/focus verification, break rules, coin balancing, shop inventory, random reward wheel, quests and progression remain design work rather than hidden assumptions in code.

## Project structure

```text
.
├── .github/workflows/       # Android validation and APK build
├── addons/                  # Optional Godot plugins
├── assets/
│   ├── inbox/               # Raw files supplied for STILLHOLLOW
│   ├── characters/          # Player, NPCs and enemies
│   ├── environments/        # Dungeons, biomes and props
│   ├── items/               # Rewards and equipment
│   ├── ui/                  # Interface icons and backgrounds
│   ├── audio/               # Music and sound effects
│   ├── materials/           # Textures and material resources
│   ├── fonts/               # Licensed fonts
│   └── references/          # Visual references, not runtime assets
├── data/                    # Data-driven economy, quests and progression
├── docs/                    # Design, architecture and asset workflow
├── localization/            # Translation source files
├── scenes/                  # App, screens, components, worlds and dungeons
├── scripts/                 # App, core, systems, data, UI and Android adapters
└── tests/                   # Automated smoke and system tests
```

## Open in Godot

1. Install Godot **4.7.2 stable** with Android export templates.
2. Clone this repository.
3. Import/open the root `project.godot`.
4. Run the project to see the temporary foundation screen.

## Android APK from CI

1. Open the repository's **Actions** tab.
2. Open the latest successful **STILLHOLLOW Android** run.
3. Download the `STILLHOLLOW-Android-debug` artifact.
4. Extract and install `STILLHOLLOW-debug.apk`.

A green workflow verifies import, the headless smoke test, Android export and APK signature. It does not replace physical-device testing.

## Adding assets

Put new user uploads in `assets/inbox/` first. See [Asset workflow](docs/ASSET_PIPELINE.md) and [Asset catalog](assets/ASSET_CATALOG.md). Once inspected, working copies can be organized into character, dungeon, environment or other folders. Original uploads should remain unchanged.

## Project notes

- [Game design](docs/GAME_DESIGN.md)
- [Architecture](docs/ARCHITECTURE.md)
- [Asset pipeline](docs/ASSET_PIPELINE.md)
- [Roadmap](docs/ROADMAP.md)

# STILLHOLLOW — project instructions

## Project identity
- Product/game name: **STILLHOLLOW**.
- This repository is the source of truth for the STILLHOLLOW study RPG.
- Target: Android phones first.
- Engine: Godot 4.7.2, GDScript, native Godot scenes and resources.
- Keep the initial app portrait-oriented unless an approved design changes that.

## Working rules
1. Read this file and relevant docs before changing architecture.
2. Keep gameplay rules and balancing data-driven. Do not scatter coin prices, reward weights, session lengths or progression thresholds through UI scripts.
3. Do not silently finalize unreviewed game rules. Record unresolved decisions in `docs/GAME_DESIGN.md`.
4. Separate session tracking, focus evidence, economy, inventory, rewards, quests, progression and Android integrations.
5. Keep Android-specific code behind a small adapter boundary so core game logic remains testable.
6. Elapsed time, app activity and demonstrated learning are different signals. Never claim that a timer proves concentration.
7. Preserve original user uploads in `assets/inbox/`; never overwrite an original while creating edited or optimized versions.
8. For third-party assets, record source, creator, license and attribution in `assets/ASSET_CATALOG.md`.
9. Do not commit generated Godot cache, exported APKs, temporary conversions, credentials or private signing keys.
10. Add or update a smoke test when changing the app entry scene or core boot path.

## Asset workflow
- New supplied files go into `assets/inbox/` first.
- Inspect the original, then make working/optimized copies in the correct category.
- Characters belong under `assets/characters/`; dungeons, biomes and props under `assets/environments/`.
- Update `assets/ASSET_CATALOG.md` with path, intended use and source/rights status.
- Keep reference images separate from production assets.

## Build and verification
- CI is the authoritative Android build check.
- Godot headless import: `godot --headless --editor --path . --quit`.
- Smoke test: `godot --headless --path . --script res://tests/smoke_test.gd`.
- Android export: use the **STILLHOLLOW Android** GitHub Actions workflow.
- Distinguish automated CI verification from physical-device testing.

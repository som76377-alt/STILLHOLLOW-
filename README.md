# STILLHOLLOW

A private, phone-first first-person exploration game prototype built with Godot.

## The first milestone

**Field Test 01** establishes the real build-and-play loop before the world becomes larger:

- Landscape-first Android build.
- First-person walking, running, jumping, and swipe-to-look.
- On-screen movement joystick and action buttons.
- A seed-based hilly terrain patch, a winding earth path, simple tree variants, exposed stones, and wind-animated grass.
- A small smoke test that checks that the main scene, terrain, player camera, atmosphere, and touch HUD load.

The procedural vegetation is **prototype geometry**, not the final art standard. In particular, the tree models are not yet image-matched hero assets. They are a temporary way to test scale, movement, lighting, mobile controls, and the APK pipeline. We'll replace or rebuild important assets against real reference images rather than passing off placeholders as finished art.

## Download and try the latest build

1. Open the repository's **Actions** tab.
2. Open the latest successful **STILLHOLLOW Android APK** workflow run.
3. Download its **STILLHOLLOW-Android-debug** artifact ZIP.
4. Extract the ZIP and install **STILLHOLLOW-debug.apk** on the Android phone.
5. Rotate the phone to landscape, walk the path, try looking around, and test RUN and JUMP.

Every push to **main** triggers a fresh validation and debug APK build. You can also start one from **Actions → STILLHOLLOW Android APK → Run workflow**. Build artifacts are temporary and retained for seven days.

A green workflow means the automated import/smoke test/export succeeded; it does **not** prove the game has been visually approved or tested on a physical phone. Device feel, frame rate, heat, touch accuracy, and graphics still need your real-world test.

## Development standards

- Search for proven tools and suitable assets before making a custom system.
- Build one representative area, inspect it from multiple angles, and measure performance before expanding.
- Keep original reference images beside asset work and compare model renders against them.
- A model is not approved just because it exported successfully.
- Preserve a stable, known-good build after each meaningful change.
- State clearly what was actually tested, what failed, and what is still unverified.

## Project layout

- **project.godot** — project and mobile renderer settings.
- **export_presets.cfg** — Android debug export configuration.
- **scenes/main.tscn** — main entry scene.
- **scripts/game_world.gd** — generated test environment and scene setup.
- **scripts/player_controller.gd** — first-person physics and camera control.
- **scripts/touch_hud.gd** — landscape touch controls and compact field-test HUD.
- **tests/smoke_test.gd** — headless scene smoke test.
- **.github/workflows/android-apk.yml** — validation, APK export, and artifact upload.

## Engine and build

The project is pinned to the Godot 4.7.2 stable CI image. The Android export uses an ARM64 debug APK for the initial phone test. It is not a store release build.

Official Android export guidance: https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_android.html

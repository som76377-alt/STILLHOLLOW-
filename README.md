# STILLHOLLOW

A private, phone-first first-person exploration game prototype built with Godot.

## The first milestone

**Field Test 01** establishes the real build-and-play loop before the world becomes larger:

- Landscape-first Android build.
- First-person walking, running, jumping, and swipe-to-look.
- On-screen movement joystick and action buttons.
- A seed-based hilly terrain patch, a clearly defined winding dirt path, CC0 PBR grass-and-soil ground materials, three textured tree species, exposed stones, and instanced natural grass clumps.
- A small smoke test that checks that the main scene, terrain, player camera, atmosphere, and touch HUD load.

The current art direction uses seamless PBR grass/dirt maps, real CC0 tree and vegetation GLBs, varied rock assets, and a blended winding dirt path. The assets are fetched by the tools script before Godot imports the project. The new distance-based vegetation LOD keeps detailed tree meshes near the player and switches to lighter 3D canopy proxies beyond 64 m. Grass variety is clustered and thins with distance; the active terrain window is 5x5 chunks. The shader's normal maps are blended in their encoded form at reduced depth to avoid the dark pinprick response caused by normalizing RGB values.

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
- **scripts/game_world.gd** — generated test environment, terrain PBR material, and instanced vegetation.
- **tools/fetch_cc0_assets.sh** — fetches the pinned CC0 texture/model source assets required before running or importing the project.
- **assets/ASSET_SOURCES.md** — external source URLs and license notes for art assets.
- **scripts/player_controller.gd** — first-person physics and camera control.
- **scripts/touch_hud.gd** — landscape touch controls and compact field-test HUD.
- **tests/smoke_test.gd** — headless scene smoke test.
- **.github/workflows/android-apk.yml** — validation, APK export, and artifact upload.

## Engine and build

The project is pinned to the Godot 4.7.2 stable CI image. The Android export uses an ARM64 debug APK for the initial phone test. It is not a store release build.

Official Android export guidance: https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_android.html


## Field Test 11 — Dense forest and performance diagnostics

The latest branch uses dense broadleaf oak, linden and maple models plus a detailed conifer, matched lightweight 3D canopy LODs, grove-based tree placement, five irregular rock/outcrop assets and clustered groundcover. Only near detailed trees cast shadows; orthogonal directional shadows are capped at 56 m.

The black speckle is being isolated by temporarily disabling terrain normal-map sampling and reducing the terrain shader to two colour reads. This is a diagnostic decision, not a claim that the artifact is already fixed. The world uses a 3x3 active chunk window and a 130 m camera far plane.

The HUD measures actual one-second frame intervals and reports average FPS, average frame duration, worst frame duration, CPU frame time, draw calls and rendered primitives. Phone testing is still required to confirm the visual and performance results.

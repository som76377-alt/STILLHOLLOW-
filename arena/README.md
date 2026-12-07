# STILLHOLLOW Energy Tag (web / Android)

This is an isolated Three.js arena alongside the existing Godot exploration project. It does not replace or modify the Godot entry scene.

## Controls
- Desktop: WASD / arrow keys, mouse-look (click canvas to lock pointer), click to fire an abstract energy tag, Space jump, Shift dodge.
- Android: left virtual joystick to move, drag the right side to look, TAG button to fire, JUMP and DODGE buttons.

## Run locally
Serve the repository root over HTTP (ES modules and GLTF loading need a server), then open `/arena/`. For example: `python -m http.server 8000`.

## Android APK
Push changes to `arena/**` or run the **Energy Tag Android APK** workflow manually from GitHub Actions. Download the `STILLHOLLOW-EnergyTag-debug` artifact ZIP from a successful run and extract the debug APK.

The Soldier sample model is loaded from the Three.js example CDN; a network connection is required for that model and the Three.js CDN modules. This prototype is an abstract energy-tag game, not real weapon simulation.

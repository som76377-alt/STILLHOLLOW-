# STILLHOLLOW — The Meadow

A fresh, Android-first 2.5D endless meadow exploration game built with Babylon.js and Capacitor.

## Play
- Desktop: WASD / arrow keys to walk, Space to jump.
- Touch: left virtual joystick to move, right button to jump.
- The meadow streams terrain chunks around the player as they wander.

## Run locally
```bash
npm install
npm run dev
``

## Build the Android APK
The **STILLHOLLOW Meadow Android** GitHub Actions workflow imports the web build into Capacitor and exports an ARM64 debug APK. Download the `STILLHOLLOW-Meadow-debug` artifact from a successful workflow run.

## Engine and assets
- Babylon.js 7 — real-time 3D rendering and camera.
- Kenney's Starter Kit 3D Platformer character and grass models, used under CC0 asset terms.
- Source: https://github.com/KenneyNL/Starter-Kit-3D-Platformer
- Code repository's included Kenney MIT license covers the starter-kit code; its included 3D assets are CC0 1.0.

The Kenney GLB models are copied into Vite's public asset directory so they are packaged in both browser and Android builds.

The grass instancer selects the imported mesh geometry rather than the glTF scene root.

The visual style is a stylized, softly lit 2.5D meadow with procedural rolling terrain, chunk streaming, wind-swaying grass, drifting clouds, wildflowers, and smooth acceleration/jump movement.

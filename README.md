# STILLHOLLOW: GLYPHBOUND

**Field Test 12 — 2.5D-looking blockworld + ASCII glyph field**

This is a deliberate art-direction reset from the previous realistic-forest experiments. The old branch remains in Git history; this branch is a clean prototype built from a different rendering model.

## What the prototype is
- A procedural 3D open world viewed through a fixed orthographic/oblique camera, giving it a composed 2.5D illustration feel.
- Height-stepped block terrain, with grass, dirt path, stone layers and a testable pool of water.
- Custom terrain meshes built per 16×16-cell chunk. Blocks are data; they are not thousands of independent scene nodes.
- Procedural, dense block-cluster tree crowns with four silhouette types, large canopies and deterministic placement in groves.
- A small set of ASCII symbols on the landscape: grass glyphs sway, water glyphs shimmer, nearby water generates ripples and a floating glyph lantern carries an orbiting symbol aura.
- Touch joystick, jump, run toggle and SIGIL effect button.
- A real one-second frame sampler with average FPS, average frame time, worst frame in the sample window, CPU process time, measured renderer GPU time when available, draw calls and rendered primitives.

## Important technical choices
- Godot's Mobile renderer stays in place. Changing engines would not solve poor asset choice or inefficient world construction.
- The terrain is made of chunk meshes with only visible faces. Per-block nodes are deliberately avoided.
- Dense foliage uses MultiMesh batches of opaque blocks; no full-screen ASCII post-process, alpha-card forest or external 3D asset download is involved.
- Real-time shadow maps are disabled. Face shading and canopy-shadow masks are authored into block colors, avoiding the previous black shadow artifact class while we re-establish the base look.
- Active world radius is 1 chunk (a 3×3 window) until the in-game telemetry shows acceptable performance. Chunks stream as the player moves.
- The ASCII/MMORPG reference contributes glyph-based visuals only. This is not networked multiplayer, and no MMO subsystems are added prematurely.

## Controls
- Touch: joystick to move, RUN to toggle sprint, JUMP to jump and SIGIL to emit an ASCII glyph pulse.
- Desktop: WASD or arrow keys to move, Shift to sprint and Space to jump.

## Validation
CI checks Godot import, gameplay/terrain assertions, the glyph/HUD features, Android export and APK signature. Automated success does not equal physical-phone visual or performance validation; the on-screen telemetry is intended to make that next test measurable.

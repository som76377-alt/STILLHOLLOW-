# STILLHOLLOW — Glyph World (2.5D Block Prototype)

## Decision

Replace the previous photoreal foliage experiment as the active game scene with a stylized 3D block world composed for a 2D-looking camera. Movement and collision remain 3D: the traveller moves across both ground axes and jumps vertically. The camera is orthographic and locked to a cinematic oblique angle, with only soft positional following.

The renderer's identity combines:
- Discrete grass/soil/stone block terraces and one merged terrain mesh per chunk.
- Dense, clustered voxel-canopy trees with broadleaf and conifer silhouettes. These are made from instanced blocks rather than hundreds of separate nodes.
- A full-screen low-resolution glyph/dither pass that gives the world a text-character texture without replacing the 3D world simulation.
- World-space ASCII vegetation marks that sway subtly, an animated glyph-water surface, and water-contact ripple characters.
- A restrained dark palette: charcoal, pine/moss greens, river-mint glyphs and a small warm-stone accent.
- In-game diagnostics: measured average FPS/frame time, worst frame interval, CPU process time, draw calls and primitive count.

## Important technical decisions

### Keep Godot; do not switch engines during the redesign

The current project and Android CI already run on Godot 4.7.2 with the Mobile renderer. A separate voxel module exists and supports chunked block terrain, multiple materials, streaming and instancing, but its latest stable release listing I found is built on a custom Godot 4.4.1 engine. Integrating that version into the current 4.7.2 pipeline would be an avoidable compatibility risk at this stage. The first vertical slice therefore uses a small, project-owned chunk mesher; revisit the extension only after checking a matching Android build.

References:
- Godot 3D optimization: https://docs.godotengine.org/en/stable/tutorials/performance/optimizing_3d_performance.html
- Voxel Tools: https://github.com/Zylann/godot_voxel
- Voxel Tools current release listing: https://github.com/Zylann/godot_voxel/releases

### Rendering budget

The prototype streams a 3x3 window of 16x16-cell chunks. Terrain is combined into one mesh surface per chunk, so it does not create one scene node or physics body per cube. Repeated canopy blocks are submitted through MultiMesh batches. The water surface and glyph filter avoid normal maps, volumetric fog and real-time shadow maps while the new rendering approach is evaluated.

### Scope boundary

This is an offline exploration prototype, not yet an MMORPG. “MMORPG” describes networking and persistent multiplayer systems, not an art style. Server-authoritative movement, persistence and synchronisation are out of scope until the single-player world, controls and performance are sound.

## First acceptance test

1. The world reads as deliberate block-based 2.5D rather than smooth terrain or a photoreal asset scatter.
2. The traveller can move in both ground axes and jump.
3. Water characters react to contact; grass glyphs sway.
4. The scene stays within a 3x3 chunk window while streaming forward.
5. The HUD reports frame timing and rendering workload; actual FPS and the glyph pass still require testing on the physical Android phone.

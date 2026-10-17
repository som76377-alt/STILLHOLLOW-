# Glyphbound art and technology notes

## Rendering approach
All block terrain, block-cluster trees, foliage batches, the character silhouette and effects are generated inside the project. No external texture/model download is required for the prototype.

- Godot 4 GridMap background/reference: https://docs.godotengine.org/en/stable/tutorials/3d/using_gridmaps.html
- Godot 3D performance guidance: https://docs.godotengine.org/en/stable/tutorials/performance/optimizing_3d_performance.html
- Godot RenderingServer timing and render-info API: https://docs.godotengine.org/en/stable/classes/class_renderingserver.html
- Godot orthographic camera reference: https://docs.godotengine.org/en/stable/classes/class_camera3d.html

The implementation uses custom chunk meshes rather than placing a node for every block. Each cell is stored conceptually as terrain data; only visible top and step faces are emitted, and one mesh plus one collision shape represents a terrain chunk.

## Art direction
The camera uses an orthographic, oblique 3D composition. Face colors establish a dark-fantasy palette and fake canopy shade without real-time shadow maps. The ASCII field draws grass and water glyphs through a single screen-space Control, projected from world coordinates, while glyph particles respond to nearby water and the character's floating sigil.

The ASCII/MMORPG reference is treated as a visual language, not an MMO networking requirement. Online multiplayer, inventory, combat and persistence are explicitly out of scope for this first art-direction prototype.

# STILLHOLLOW external art sources (Field Test 11)

All vegetation and rock models listed here are from Innerscene's public-domain/CC0 library. The build fetches these binary assets with `tools/fetch_cc0_assets.sh`; the repository stores source URLs rather than committing external model files.

## Dense trees and canopy LOD
- Oak detailed leaves (9,450 leaves, no alpha cards): https://www.innerscene.com/tools/library/3d-parts/oak-street-tree-detailed-leaves-a273fef9
- Linden detailed leaves (9,450 leaves): https://www.innerscene.com/tools/library/3d-parts/linden-street-tree-detailed-leaves-6300c26e
- Maple detailed leaves (9,450 leaves): https://www.innerscene.com/tools/library/3d-parts/maple-street-tree-detailed-leaves-006cddf4
- Conifer detailed needles (21,840 needle strips): https://www.innerscene.com/tools/library/3d-parts/conifer-detailed-needles-ca8e7cef
- Matching low-cost 3D proxies: oak, linden, maple and conifer light models in the same CC0 library.

Placement uses groves, path clearance, minimum trunk spacing, weighted broadleaf-dominant species selection and mature scale variation. The detailed models are used nearby; matching 3D canopy proxies cover distance.

## Ground materials
- Poly Haven leafy grass colour: https://polyhaven.com/a/leafy_grass
- Poly Haven dirt colour: https://polyhaven.com/a/dirt
- License: https://polyhaven.com/license

This diagnostic build uses only colour maps and fixed matte roughness. Normal-map sampling is intentionally removed to isolate the persistent black/grainy artifact while preserving the close-up texture colour.

## Rocks and outcrops
- Irregular boulder: https://www.innerscene.com/tools/library/3d-parts/boulder-d4b0b3e1
- Three-rock cluster: https://www.innerscene.com/tools/library/3d-parts/rock-cluster-73a584dd
- Weathered sandstone boulder: https://www.innerscene.com/tools/library/3d-parts/weathered-sandstone-boulder-1f066857
- Layered limestone outcrop: https://www.innerscene.com/tools/library/3d-parts/layered-limestone-outcrop-9df51e09
- Basalt column cluster: https://www.innerscene.com/tools/library/3d-parts/basalt-column-cluster-81cff113

## Groundcover
- Photoreal fern clumps: https://www.innerscene.com/tools/library/3d-parts/fern-clumps-82a87bea
- Short grass tuft: https://www.innerscene.com/tools/library/3d-parts/low-poly-nature-grass-tuft-short-814cf845
- Medium grass tuft: https://www.innerscene.com/tools/library/3d-parts/low-poly-nature-grass-tuft-medium-bad03f50
- Rare ornamental grass accent: https://www.innerscene.com/tools/library/3d-parts/ornamental-grass-clump-feb33ef2

## Performance and diagnostics
The active terrain window is 3x3 chunks. Only detailed near trees cast shadows; Godot's fastest orthogonal directional shadow mode is capped at 56 m. The HUD measures real one-second frame intervals and shows average FPS, average frame time, slowest frame, CPU frame time, draw calls and rendered primitives.

Godot's official mobile performance guidance: https://docs.godotengine.org/en/stable/tutorials/performance/optimizing_3d_performance.html

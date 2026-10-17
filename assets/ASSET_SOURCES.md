# STILLHOLLOW external art sources

These assets are downloaded by `tools/fetch_cc0_assets.sh` into the working tree before the Godot import/build.

## Terrain materials — Poly Haven (CC0)
- Leafy Grass: https://polyhaven.com/a/leafy_grass
- Dirt: https://polyhaven.com/a/dirt
- License: https://polyhaven.com/license

Map set: 1K diffuse/base-colour, OpenGL normal, and roughness JPG files for each surface. The shader blends the dirt set into a procedural winding path; outside the path uses Leafy Grass.

## Vegetation models — Innerscene public-domain library (CC0)
- Japanese maple tree: https://www.innerscene.com/tools/library/3d-parts/japanese-maple-tree-565c1604
- Mature Scots pine tree: https://www.innerscene.com/tools/library/3d-parts/mature-scots-pine-tree-280307e1
- Mature silver birch tree: https://www.innerscene.com/tools/library/3d-parts/mature-silver-birch-tree-8e297753
- Ornamental grass clump: https://www.innerscene.com/tools/library/3d-parts/ornamental-grass-clump-feb33ef2

The source listings identify these models as CC0/public domain and permit reuse. The assets are instanced in batches by mesh part to avoid one draw call per tree or grass clump.

## Build reproducibility note
The repository stores the source URLs and fetch script rather than redistributing third-party binaries directly. Builds require outbound access to Poly Haven and Innerscene during the asset-fetch step. The workflow fails early if an asset is missing or does not look like a JPEG/GLB file.

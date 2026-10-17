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


## Performance-minded natural vegetation (Field Test 10)

The terrain shader blends the original 1K Poly Haven grass and dirt PBR maps, including correctly encoded normal maps at a restrained strength. The winding dirt trail uses a wider, legible blended boundary. Dynamic shadow maps remain off while the old black artifact is investigated; the speckling fix is aimed at normal-map decoding and is not a claim that device visuals have been approved.

The world uses four detailed tree species near the player and distance-based lightweight 3D proxies beyond 64 m, separate visibility-range batches, mixed CC0 rock meshes, and fern/short/medium/ornamental grass placed in clusters. Vegetation density drops with chunk distance, and the loaded terrain neighbourhood is reduced from 7x7 to 5x5 chunks. The smoke test verifies the changed shader, model groups, movement and streaming.

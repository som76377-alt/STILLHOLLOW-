#!/usr/bin/env bash
set -euo pipefail

# STILLHOLLOW's external art assets are CC0. Download small, reproducible 1K texture maps
# and optimized, independently-authored GLB models before Godot's import step.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEXTURE_DIR="$ROOT/assets/online"
MODEL_DIR="$ROOT/assets/models"
mkdir -p "$TEXTURE_DIR" "$MODEL_DIR"

fetch() {
  local target="$1"
  local url="$2"
  echo "Fetching $(basename "$target")"
  curl --fail --location --silent --show-error --retry 3 --retry-all-errors --connect-timeout 20 --max-time 180 "$url" -o "$target"
  test -s "$target"
}

fetch "$TEXTURE_DIR/leafy_grass_diff_1k.jpg" "https://dl.polyhaven.org/file/ph-assets/Textures/jpg/1k/leafy_grass/leafy_grass_diff_1k.jpg"
fetch "$TEXTURE_DIR/leafy_grass_nor_gl_1k.jpg" "https://dl.polyhaven.org/file/ph-assets/Textures/jpg/1k/leafy_grass/leafy_grass_nor_gl_1k.jpg"
fetch "$TEXTURE_DIR/leafy_grass_rough_1k.jpg" "https://dl.polyhaven.org/file/ph-assets/Textures/jpg/1k/leafy_grass/leafy_grass_rough_1k.jpg"
fetch "$TEXTURE_DIR/dirt_diff_1k.jpg" "https://dl.polyhaven.org/file/ph-assets/Textures/jpg/1k/dirt/dirt_diff_1k.jpg"
fetch "$TEXTURE_DIR/dirt_nor_gl_1k.jpg" "https://dl.polyhaven.org/file/ph-assets/Textures/jpg/1k/dirt/dirt_nor_gl_1k.jpg"
fetch "$TEXTURE_DIR/dirt_rough_1k.jpg" "https://dl.polyhaven.org/file/ph-assets/Textures/jpg/1k/dirt/dirt_rough_1k.jpg"

fetch "$MODEL_DIR/japanese-maple-tree.glb" "https://www.innerscene.com/api/library/japanese-maple-tree-565c1604/download"
fetch "$MODEL_DIR/mature-scots-pine-tree.glb" "https://www.innerscene.com/api/library/mature-scots-pine-tree-280307e1/download"
fetch "$MODEL_DIR/mature-silver-birch-tree.glb" "https://www.innerscene.com/api/library/mature-silver-birch-tree-8e297753/download"
fetch "$MODEL_DIR/ornamental-grass-clump.glb" "https://www.innerscene.com/api/library/ornamental-grass-clump-feb33ef2/download"
fetch "$MODEL_DIR/mature-olive-tree.glb" "https://www.innerscene.com/api/library/mature-olive-tree-bc261a43/download"
fetch "$MODEL_DIR/conifer-light.glb" "https://www.innerscene.com/api/library/conifer-light-sprays-1014156d/download"
fetch "$MODEL_DIR/oak-light.glb" "https://www.innerscene.com/api/library/oak-street-tree-light-canopy-a469b6df/download"
fetch "$MODEL_DIR/maple-light.glb" "https://www.innerscene.com/api/library/maple-street-tree-light-canopy-867d03d7/download"
fetch "$MODEL_DIR/linden-light.glb" "https://www.innerscene.com/api/library/linden-street-tree-light-canopy-1bdbd90f/download"
fetch "$MODEL_DIR/polyhaven-boulder-01.glb" "https://www.innerscene.com/api/library/boulder-c2eeb692/download"
fetch "$MODEL_DIR/weathered-sandstone-boulder.glb" "https://www.innerscene.com/api/library/weathered-sandstone-boulder-1f066857/download"
fetch "$MODEL_DIR/layered-limestone-outcrop.glb" "https://www.innerscene.com/api/library/layered-limestone-outcrop-9df51e09/download"
fetch "$MODEL_DIR/polyhaven-fern-02.glb" "https://www.innerscene.com/api/library/fern-clumps-82a87bea/download"
fetch "$MODEL_DIR/grass-tuft-short.glb" "https://www.innerscene.com/api/library/low-poly-nature-grass-tuft-short-814cf845/download"
fetch "$MODEL_DIR/grass-tuft-medium.glb" "https://www.innerscene.com/api/library/low-poly-nature-grass-tuft-medium-bad03f50/download"

for image in "$TEXTURE_DIR"/*.jpg; do
  file "$image" | grep -q "JPEG image data"
done
for model in "$MODEL_DIR"/*.glb; do
  test "$(head -c 4 "$model")" = "glTF"
done

echo "All CC0 terrain maps and vegetation models downloaded and validated."

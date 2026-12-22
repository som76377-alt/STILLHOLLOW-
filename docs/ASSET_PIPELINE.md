# Asset pipeline

## Where uploads go

1. Add the original file to `assets/inbox/`.
2. Keep the original name and original bytes unchanged.
3. Inspect dimensions, format, transparency, animation, polygon count (for 3D), and licensing/source information as applicable.
4. Make optimized working copies in the appropriate production folder.
5. Add original and production paths to `assets/ASSET_CATALOG.md`.
6. Reference production assets from Godot scenes/resources; do not point runtime scenes at temporary conversion folders.

## Folder destinations

- `assets/characters/player/`: player avatar and variants
- `assets/characters/npcs/`: non-player characters
- `assets/characters/enemies/`: enemy models and variants
- `assets/environments/dungeons/`: dungeon kits, rooms, doors and props
- `assets/environments/biomes/`: environment sets and terrain
- `assets/environments/props/`: reusable world props
- `assets/items/rewards/`: reward objects and collectibles
- `assets/items/equipment/`: equipment and inventory objects
- `assets/ui/icons/` and `assets/ui/backgrounds/`: interface art
- `assets/audio/music/` and `assets/audio/sfx/`: audio
- `assets/materials/`: reusable textures and material sources
- `assets/fonts/`: fonts whose licenses permit redistribution
- `assets/references/`: visual references that are not shipped in the game

## Uploading through ChatGPT

A file attached in chat is not automatically committed to GitHub. When a file is supplied for the game, it must be added to this repository (normally in `assets/inbox/`) before it becomes part of the shared project source. Once committed, it can be inspected and referenced by repository path in later work.

## Practical rules

- Preserve originals; edit copies.
- Do not upscale a low-resolution file and describe it as a genuine high-resolution source.
- Prefer GLB for portable 3D character/environment assets unless another format is needed.
- Prefer compressed, mobile-appropriate textures and audio.
- Check licenses before redistributing third-party content.
- Record attributions and source URLs in the asset catalog.
- Avoid committing huge source-project files unless needed to revise the asset later.

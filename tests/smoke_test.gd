extends SceneTree

func _initialize() -> void:
	call_deferred("_run_smoke_test")

func _fail(message: String) -> void:
	push_error("FAIL: " + message)
	quit(1)

func _count_chunks(game: Node) -> int:
	var count := 0
	for child in game.get_children():
		if child.name.begins_with("Chunk_"):
			count += 1
	return count

func _run_smoke_test() -> void:
	var packed_scene := load("res://scenes/main.tscn") as PackedScene
	if packed_scene == null:
		_fail("main scene could not be loaded.")
		return

	var game := packed_scene.instantiate()
	root.add_child(game)
	await process_frame

	var chunks := 0
	for frame in range(100):
		await process_frame
		chunks = _count_chunks(game)
		if chunks >= 9:
			break
	if chunks != 9:
		_fail("3x3 block-world chunk window did not finish loading; found %d." % chunks)
		return

	for node_path in ["WorldEnvironment", "Player", "CameraRig/Camera3D", "HUDLayer/TouchHUD", "GlyphRenderLayer/GlyphPass", "Chunk_0_0/Terrain", "Chunk_0_0/TerrainCollision/TerrainShape", "Chunk_0_0/GlyphWater"]:
		if game.get_node_or_null(node_path) == null:
			_fail("required glyph-world node is missing: %s" % node_path)
			return

	var player := game.get_node("Player") as CharacterBody3D
	var camera := game.get_node("CameraRig/Camera3D") as Camera3D
	if camera.projection != Camera3D.PROJECTION_ORTHOGONAL:
		_fail("camera must use the fixed orthographic 2.5D composition.")
		return
	if camera.far > 100.0:
		_fail("camera draw distance exceeds the mobile budget.")
		return

	var terrain := game.get_node("Chunk_0_0/Terrain") as MeshInstance3D
	if terrain.mesh == null or terrain.mesh.get_surface_count() == 0:
		_fail("block terrain mesh is empty.")
		return
	if terrain.mesh.get_surface_count() != 1:
		_fail("terrain should be merged into one mesh surface per chunk.")
		return
	var collider := game.get_node("Chunk_0_0/TerrainCollision/TerrainShape") as CollisionShape3D
	if collider.shape == null:
		_fail("block terrain has no collision.")
		return

	var found_canopy := false
	var found_grass_glyphs := false
	for child in game.get_children():
		if not child.name.begins_with("Chunk_"):
			continue
		if child.get_node_or_null("TreeCanopies") != null:
			found_canopy = true
		for plant in child.get_children():
			if plant.name.begins_with("GrassGlyph_"):
				found_grass_glyphs = true
	if not found_canopy:
		_fail("no dense block-canopy batches were generated.")
		return
	if not found_grass_glyphs:
		_fail("the animated ASCII-style groundcover layer is missing.")
		return

	var overlay := game.get_node("GlyphRenderLayer/GlyphPass") as ColorRect
	var overlay_material := overlay.material as ShaderMaterial
	if overlay_material == null or overlay_material.shader == null or not overlay_material.shader.code.contains("hint_screen_texture"):
		_fail("screen-space glyph render pass is missing.")
		return
	var hud := game.get_node("HUDLayer/TouchHUD")
	hud.call("_process", 1.1)
	if not str(hud.get("_fps_text")).begins_with("FPS ") or str(hud.get("_fps_text")).contains("--"):
		_fail("measured FPS counter did not update.")
		return
	if not str(hud.get("_stats_text")).contains("DRAW") or not str(hud.get("_stats_text")).contains("PRIM"):
		_fail("render workload diagnostics are missing.")
		return

	for frame in range(60):
		await physics_frame
	if not player.is_on_floor():
		_fail("traveller did not settle on the block terrain.")
		return

	var start := player.global_position
	player.set_movement_input(Vector2(1.0, 0.0))
	for frame in range(24):
		await physics_frame
	player.set_movement_input(Vector2.ZERO)
	var distance := Vector2(player.global_position.x - start.x, player.global_position.z - start.z).length()
	if distance < 0.20:
		_fail("traveller did not move across the block world.")
		return

	var grounded_after_walk := false
	for frame in range(30):
		await physics_frame
		if player.is_on_floor():
			grounded_after_walk = true
			break
	if not grounded_after_walk:
		_fail("traveller did not settle after walking; pos=%s velocity=%s floor=%s." % [player.global_position, player.velocity, player.is_on_floor()])
		return
	player.request_jump()
	for frame in range(3):
		await physics_frame
		if player.velocity.y > 0.5:
			break
	if player.velocity.y < 0.5:
		_fail("jump buffer did not produce upward movement.")
		return

	player.global_position = Vector3(48.0, 12.0, 0.0)
	player.velocity = Vector3.ZERO
	var distant_loaded := false
	for frame in range(140):
		await process_frame
		if game.get_node_or_null("Chunk_4_0/Terrain") != null:
			distant_loaded = true
			break
	if not distant_loaded:
		_fail("world did not stream terrain near the distant player.")
		return
	for frame in range(4):
		await process_frame
	if game.get_node_or_null("Chunk_-1_-1") != null:
		_fail("out-of-range chunks were not unloaded.")
		return
	if _count_chunks(game) > 9:
		_fail("active terrain exceeded the 3x3 chunk budget.")
		return

	print("PASS: orthographic 2.5D camera, merged block terrain/collision, dense voxel canopies, animated plant/water glyphs, ASCII screen pass, live FPS/draw diagnostics, movement, jumping and chunk streaming.")
	quit(0)

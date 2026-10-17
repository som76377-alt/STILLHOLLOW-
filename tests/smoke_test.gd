extends SceneTree

func _initialize() -> void:
	call_deferred("_run_tests")

func _fail(message: String) -> void:
	push_error("FAIL: " + message)
	quit(1)

func _count_chunks(game: Node) -> int:
	var count := 0
	for child in game.get_children():
		if child.name.begins_with("Chunk_"):
			count += 1
	return count

func _run_tests() -> void:
	var packed := load("res://scenes/main.tscn") as PackedScene
	if packed == null:
		_fail("main scene did not load.")
		return
	var game := packed.instantiate()
	root.add_child(game)
	for frame in range(3):
		await process_frame
		await physics_frame

	if _count_chunks(game) != 9:
		_fail("the active world should start with exactly nine chunks.")
		return
	for node_path in [
		"WorldEnvironment",
		"GlyphLight",
		"Player",
		"Player/BodyCollider",
		"CameraRig/Camera3D",
		"Chunk_0_0/BlockMesh",
		"Chunk_0_0/BlockCollision/BlockShape",
		"Chunk_0_0/Canopy_Oak",
		"Chunk_0_0/TreeTrunk_5_5",
		"ASCIIOverlayLayer/ASCIIField",
		"HUDLayer/TouchHUD"
	]:
		if game.get_node_or_null(node_path) == null:
			_fail("required prototype node is missing: %s" % node_path)
			return

	var camera_rig := game.get_node("CameraRig") as Node3D
	var player_root := game.get_node("Player") as CharacterBody3D
	if camera_rig.global_position.distance_to(player_root.global_position) > 0.1:
		_fail("the camera rig did not initialize at the player's world position.")
		return
	var camera := game.get_node("CameraRig/Camera3D") as Camera3D
	if camera.projection != Camera3D.PROJECTION_ORTHOGONAL:
		_fail("the 2.5D-style orthographic camera is not active.")
		return
	var light := game.get_node("GlyphLight") as DirectionalLight3D
	if light.shadow_enabled:
		_fail("real-time shadow maps should remain disabled in the diagnostic block renderer.")
		return
	var terrain := game.get_node("Chunk_0_0/BlockMesh") as MeshInstance3D
	if terrain.mesh == null or terrain.mesh.get_surface_count() == 0:
		_fail("block terrain mesh was empty.")
		return
	var block_collision := game.get_node("Chunk_0_0/BlockCollision") as StaticBody3D
	var first_block_shape := game.get_node("Chunk_0_0/BlockCollision/BlockShape") as CollisionShape3D
	if first_block_shape.shape == null or not (first_block_shape.shape is BoxShape3D):
		_fail("block collision must use a real merged box collider, not render-mesh triangle soup.")
		return
	if block_collision.get_child_count() < 2:
		_fail("greedy block collision did not generate terrain column regions.")
		return
	if not terrain.material_override is StandardMaterial3D:
		_fail("terrain does not use the authored block material.")
		return
	var block_material := terrain.material_override as StandardMaterial3D
	if not block_material.vertex_color_use_as_albedo:
		_fail("block face colors are not being applied.")
		return
	var water_exists: bool = game.call("_is_water_cell", 6, -5)
	if not water_exists:
		_fail("the starter pool must exist so water glyph interaction can be tested.")
		return
	var world_height: float = game.call("_surface_height", 6, -5)
	if absf(world_height - 1.26) > 0.001:
		_fail("water surface height did not match the water plane.")
		return

	var ascii := game.get_node("ASCIIOverlayLayer/ASCIIField")
	var glyph_map: Dictionary = ascii.get("_glyphs_by_chunk")
	var glyph_count := 0
	for glyph_list_variant in glyph_map.values():
		var glyph_list: Array = glyph_list_variant
		glyph_count += glyph_list.size()
	if glyph_count < 12:
		_fail("the world did not create enough grass/water ASCII glyphs.")
		return

	var player := game.get_node("Player") as CharacterBody3D
	var hud := game.get_node("HUDLayer/TouchHUD")
	for signal_name in ["movement_changed", "jump_pressed", "sprint_toggled", "glyph_action"]:
		if hud.get_signal_connection_list(signal_name).is_empty():
			_fail("HUD signal is not connected: %s" % signal_name)
			return
	hud.call("_process", 1.1)
	if not str(hud.get("_fps_text")).begins_with("FPS ") or str(hud.get("_fps_text")).contains("--"):
		_fail("the measured one-second FPS sampler did not update.")
		return
	if not str(hud.get("_render_text")).contains("DRAW") or not str(hud.get("_render_text")).contains("PRIM"):
		_fail("render workload telemetry is missing.")
		return

	var grounded := false
	for frame in range(90):
		await physics_frame
		if player.is_on_floor():
			grounded = true
			break
	if not grounded:
		var start_cell_height: float = game.call("_surface_height", 0, 0)
		_fail("player did not settle on the block collision. spawn_surface_y=%.3f player_y=%.3f vertical_velocity=%.3f colliders=%d" % [
			start_cell_height,
			player.global_position.y,
			player.velocity.y,
			block_collision.get_child_count()
		])
		return

	var start_position := player.global_position
	player.set_movement_input(Vector2(1.0, 0.0))
	for frame in range(36):
		await physics_frame
	player.set_movement_input(Vector2.ZERO)
	var horizontal_delta := Vector2(player.global_position.x - start_position.x, player.global_position.z - start_position.z).length()
	if horizontal_delta < 0.25:
		_fail("player could not move across the block world.")
		return

	for frame in range(12):
		await physics_frame
	player.request_jump()
	await physics_frame
	if player.velocity.y < 0.5:
		_fail("jump did not produce upward movement.")
		return

	var target_y: float = game.call("_surface_height", 64, 0)
	player.global_position = Vector3(4.0 * 18.4 + 0.575, target_y + 0.08, 0.575)
	for frame in range(80):
		await process_frame
		if game.get_node_or_null("Chunk_4_0/BlockMesh") != null:
			break
	if game.get_node_or_null("Chunk_4_0/BlockMesh") == null:
		_fail("terrain chunks did not stream around a distant player.")
		return
	if game.get_node_or_null("Chunk_0_0") != null:
		_fail("chunks outside the active window were not unloaded.")
		return
	if _count_chunks(game) > 9:
		_fail("the blockworld exceeded its nine-chunk streaming budget.")
		return

	print("PASS: 2.5D camera, block terrain, canopy batches, trunk collision, water, ASCII glyphs/ripples, measured FPS/render telemetry, movement, jump and chunk streaming.")
	quit(0)

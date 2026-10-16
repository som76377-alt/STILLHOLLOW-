extends SceneTree

func _initialize() -> void:
	call_deferred("_run_smoke_test")

func _fail(message: String) -> void:
	push_error("FAIL: " + message)
	quit(1)

func _run_smoke_test() -> void:
	var packed_scene := load("res://scenes/main.tscn") as PackedScene
	if packed_scene == null:
		_fail("main scene could not be loaded.")
		return

	var game := packed_scene.instantiate()
	root.add_child(game)
	await process_frame

	for node_path in ["WorldEnvironment", "Chunk_0_0/Terrain", "Chunk_0_0/TerrainCollision/TerrainShape", "Player", "HUDLayer/TouchHUD", "Chunk_0_0/WindGrass", "Chunk_1_0/Terrain"]:
		if game.get_node_or_null(node_path) == null:
			_fail("required game node is missing: %s" % node_path)
			return

	var terrain := game.get_node("Chunk_0_0/Terrain") as MeshInstance3D
	if terrain.mesh == null or terrain.mesh.get_surface_count() == 0:
		_fail("terrain mesh is empty.")
		return
	var terrain_collider := game.get_node("Chunk_0_0/TerrainCollision/TerrainShape") as CollisionShape3D
	if terrain_collider.shape == null:
		_fail("terrain collision shape is missing.")
		return
	var player := game.get_node("Player") as CharacterBody3D
	var camera := player.get_node_or_null("CameraPivot/Camera3D") as Camera3D
	if camera == null or not camera.current:
		_fail("active first-person camera is missing.")
		return

	var hud := game.get_node("HUDLayer/TouchHUD")
	for signal_name in ["movement_changed", "look_changed", "jump_pressed", "sprint_toggled"]:
		if hud.get_signal_connection_list(signal_name).is_empty():
			_fail("touch HUD signal is not connected: %s" % signal_name)
			return

	var loaded_chunk_count := 0
	for child in game.get_children():
		if child.name.begins_with("Chunk_"):
			loaded_chunk_count += 1
	if loaded_chunk_count < 49:
		_fail("world did not create the full surrounding chunk grid; found %d chunks." % loaded_chunk_count)
		return

	# Spawn is intentionally above the ground; allow enough physics frames to fall and settle.
	var grounded := false
	for frame in range(90):
		await physics_frame
		if player.is_on_floor():
			grounded = true
			break
	if not grounded:
		_fail("player did not land on the terrain within 90 physics frames; position=%s velocity=%s" % [player.global_position, player.velocity])
		return

	var starting_position := player.global_position
	player.set_movement_input(Vector2(0.0, -1.0))
	for frame in range(30):
		await physics_frame
	player.set_movement_input(Vector2.ZERO)
	var horizontal_travel := Vector2(
		player.global_position.x - starting_position.x,
		player.global_position.z - starting_position.z
	).length()
	if horizontal_travel < 0.35:
		_fail("player did not move when forward input was applied.")
		return
	if not is_finite(player.global_position.y) or absf(player.global_position.y) > 100.0:
		_fail("player position became invalid during movement.")
		return

	# Test the same jump request that the on-screen jump button sends.
	for frame in range(8):
		await physics_frame
	if not player.is_on_floor():
		_fail("player could not return to the ground after walking.")
		return
	player.request_jump()
	await physics_frame
	if player.velocity.y < 0.5:
		_fail("jump request did not produce upward movement.")
		return

	# Move beyond the starting area and ensure the streamed world follows, rather than ending at an edge.
	player.global_position = Vector3(4.0 * 48.0, 12.0, 0.0)
	await process_frame
	await process_frame
	if game.get_node_or_null("Chunk_7_0/Terrain") == null:
		_fail("world did not stream a terrain chunk around the distant player position.")
		return
	if game.get_node_or_null("Chunk_-3_0") != null:
		_fail("distant world chunks were not unloaded when the player moved away.")
		return

	print("PASS: chunked noise terrain, matching heightmap collision, surrounding chunk grid, connected HUD, grounded spawn, forward movement, jump physics, and streaming beyond the starting area.")
	quit(0)

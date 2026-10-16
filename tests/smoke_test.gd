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

	for node_path in ["WorldEnvironment", "Terrain", "TerrainCollision/TerrainShape", "Player", "HUDLayer/TouchHUD", "WindGrass"]:
		if game.get_node_or_null(node_path) == null:
			_fail("required game node is missing: %s" % node_path)
			return

	var terrain := game.get_node("Terrain") as MeshInstance3D
	if terrain.mesh == null or terrain.mesh.get_surface_count() == 0:
		_fail("terrain mesh is empty.")
		return
	var terrain_collider := game.get_node("TerrainCollision/TerrainShape") as CollisionShape3D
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

	print("PASS: scene, terrain mesh/collision, active camera, HUD signal wiring, grounded spawn, forward movement, and jump physics.")
	quit(0)

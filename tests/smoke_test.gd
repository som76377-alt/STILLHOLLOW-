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

	# Chunk loading is deliberately spread across frames to avoid movement hitches.
	# Wait until the initial 5x5 neighbourhood is complete before checking it.
	var initial_chunk_count := 0
	for frame in range(100):
		await process_frame
		initial_chunk_count = _count_chunks(game)
		if initial_chunk_count >= 25:
			break
	if initial_chunk_count < 25:
		_fail("initial chunk grid did not finish loading; only %d chunks were created." % initial_chunk_count)
		return

	for node_path in ["WorldEnvironment", "Chunk_0_0/Terrain", "Chunk_0_0/TerrainCollision/TerrainShape", "Player", "HUDLayer/TouchHUD", "Chunk_1_0/Terrain"]:
		if game.get_node_or_null(node_path) == null:
			_fail("required game node is missing: %s" % node_path)
			return
	var chunk_zero := game.get_node("Chunk_0_0")
	var has_tree_model := false
	var has_rock_model := false
	var has_grass_variant := false
	for child in chunk_zero.get_children():
		if child.name.begins_with("TreeDetail_") or child.name.begins_with("TreeProxy_"):
			has_tree_model = true
		if child.name.begins_with("RockType_"):
			has_rock_model = true
		if child.name.begins_with("GrassFern_") or child.name.begins_with("GrassShort_") or child.name.begins_with("GrassMedium_") or child.name.begins_with("GrassOrnamental_"):
			has_grass_variant = true
	if not has_tree_model or not has_rock_model or not has_grass_variant:
		_fail("one or more CC0 tree, rock, or clustered-grass model groups failed to instantiate.")
		return

	var terrain := game.get_node("Chunk_0_0/Terrain") as MeshInstance3D
	if terrain.mesh == null or terrain.mesh.get_surface_count() == 0:
		_fail("terrain mesh is empty.")
		return
	var terrain_material := terrain.material_override as ShaderMaterial
	if terrain_material == null or terrain_material.shader == null:
		_fail("realistic terrain material is missing.")
		return
	var shader_code: String = terrain_material.shader.code
	if not shader_code.contains("render_mode cull_disabled, world_vertex_coords;") or shader_code.contains("unshaded"):
		_fail("terrain is not using the lit PBR-compatible material.")
		return
	if not shader_code.contains("NORMAL_MAP = mix(grass_normal, dirt_normal, path_mask);") or shader_code.contains("NORMAL_MAP = normalize(mix("):
		_fail("encoded PBR normal maps are being normalized incorrectly.")
		return
	if not shader_code.contains("NORMAL_MAP_DEPTH = 0.42;"):
		_fail("mobile-friendly terrain normal-map depth is missing.")
		return
	if not shader_code.contains("ROUGHNESS = mix(grass_roughness, dirt_roughness, path_mask);"):
		_fail("PBR terrain roughness maps are not being applied.")
		return
	if not shader_code.contains("smoothstep(2.05, 3.10, path_distance)"):
		_fail("a continuous, clearly defined winding dirt path is missing.")
		return
	for texture_name in ["grass_texture", "path_texture", "grass_normal_texture", "path_normal_texture", "grass_roughness_texture", "path_roughness_texture"]:
		if terrain_material.get_shader_parameter(texture_name) == null:
			_fail("terrain PBR texture failed to load: %s" % texture_name)
			return
	var mesh_arrays := terrain.mesh.surface_get_arrays(0)
	var terrain_uvs: PackedVector2Array = mesh_arrays[Mesh.ARRAY_TEX_UV]
	var terrain_tangents: PackedFloat32Array = mesh_arrays[Mesh.ARRAY_TANGENT]
	if terrain_uvs.is_empty() or terrain_tangents.is_empty():
		_fail("terrain texture coordinates or tangent basis is missing.")
		return
	var terrain_collider := game.get_node("Chunk_0_0/TerrainCollision/TerrainShape") as CollisionShape3D
	if terrain_collider.shape == null or not (terrain_collider.shape is HeightMapShape3D):
		_fail("terrain heightmap collision shape is missing.")
		return

	var player := game.get_node("Player") as CharacterBody3D
	var camera := player.get_node_or_null("CameraPivot/Camera3D") as Camera3D
	if camera == null or not camera.current:
		_fail("active first-person camera is missing.")
		return
	if player.get_node_or_null("FootstepAudio") == null:
		_fail("procedural footstep audio player is missing.")
		return
	var wind_player := player.get_node_or_null("AmbientWindAudio") as AudioStreamPlayer
	if wind_player == null or not (wind_player.stream is AudioStreamWAV):
		_fail("looping ambient wind stream is missing.")
		return
	var wind_stream := wind_player.stream as AudioStreamWAV
	if wind_stream.loop_mode != AudioStreamWAV.LOOP_FORWARD:
		_fail("ambient wind stream is not configured to loop.")
		return
	if str(ProjectSettings.get_setting("display/window/stretch/aspect", "")) != "expand":
		_fail("landscape viewport is not configured to expand to the phone screen.")
		return
	if game.get_node("WorldEnvironment").environment.glow_enabled:
		_fail("glow post-processing should be disabled for the stable pixel-shader test.")
		return
	var test_sun := game.get_node_or_null("LateAfternoonSun") as DirectionalLight3D
	if test_sun == null or test_sun.shadow_enabled:
		_fail("dynamic shadow maps were re-enabled.")
		return

	var hud := game.get_node("HUDLayer/TouchHUD")
	for signal_name in ["movement_changed", "look_changed", "jump_pressed", "sprint_toggled"]:
		if hud.get_signal_connection_list(signal_name).is_empty():
			_fail("touch HUD signal is not connected: %s" % signal_name)
			return

	var sample_height: float = game.call("_rendered_ground_height", 3.25, -7.5)
	if not is_finite(sample_height) or absf(sample_height) > 50.0:
		_fail("rendered terrain height sampling returned an invalid value.")
		return

	var grounded := false
	for frame in range(90):
		await physics_frame
		if player.is_on_floor():
			grounded = true
			break
	if not grounded:
		_fail("player did not land on the terrain; position=%s velocity=%s" % [player.global_position, player.velocity])
		return

	var starting_position := player.global_position
	player.set_movement_input(Vector2(0.0, -1.0))
	for frame in range(36):
		await physics_frame
	player.set_movement_input(Vector2.ZERO)
	var horizontal_travel := Vector2(
		player.global_position.x - starting_position.x,
		player.global_position.z - starting_position.z
	).length()
	if horizontal_travel < 0.35:
		_fail("player did not move when forward input was applied.")
		return
	if int(player.get("_footsteps_played")) < 1:
		_fail("footsteps did not trigger during grounded walking.")
		return
	if not is_finite(player.global_position.y) or absf(player.global_position.y) > 100.0:
		_fail("player position became invalid during movement.")
		return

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

	# Teleport the test actor several chunks away and wait for that surrounding area
	# to stream in while confirming the original distant chunks are released.
	player.global_position = Vector3(4.0 * 48.0, 12.0, 0.0)
	for frame in range(90):
		await process_frame
		if game.get_node_or_null("Chunk_6_0/Terrain") != null:
			break
	if game.get_node_or_null("Chunk_6_0/Terrain") == null:
		_fail("world did not stream a terrain chunk around the distant player position.")
		return
	await process_frame
	await process_frame
	if game.get_node_or_null("Chunk_-3_0") != null:
		_fail("distant world chunks were not unloaded when the player moved away.")
		return
	if _count_chunks(game) > 25:
		_fail("loaded chunk count exceeded the streaming budget.")
		return

	print("PASS: CC0 PBR grass/dirt with corrected normal decoding, wider trail, near/far tree LOD, varied rocks, clustered grass variants, smaller mobile chunk budget, collision, fullscreen, audio, movement, jumping and streaming.")
	quit(0)

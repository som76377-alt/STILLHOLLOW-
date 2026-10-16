extends SceneTree

func _initialize() -> void:
	call_deferred("_run_smoke_test")

func _run_smoke_test() -> void:
	var packed_scene := load("res://scenes/main.tscn") as PackedScene
	if packed_scene == null:
		push_error("FAIL: main scene could not be loaded.")
		quit(1)
		return
	var game := packed_scene.instantiate()
	root.add_child(game)
	await process_frame
	var required_nodes := [
		"WorldEnvironment",
		"Terrain",
		"Player",
		"HUDLayer/TouchHUD"
	]
	for node_path in required_nodes:
		if game.get_node_or_null(node_path) == null:
			push_error("FAIL: required game node is missing: %s" % node_path)
			quit(1)
			return
	var player := game.get_node("Player") as CharacterBody3D
	if player.get_node_or_null("CameraPivot/Camera3D") == null:
		push_error("FAIL: first-person camera is missing.")
		quit(1)
		return
	print("PASS: main scene, terrain, player camera, world environment, and touch HUD loaded.")
	quit(0)

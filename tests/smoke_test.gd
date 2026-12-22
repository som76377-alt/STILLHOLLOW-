extends SceneTree

const MAIN_SCENE_PATH := "res://scenes/app/main.tscn"
const REQUIRED_FILES := [
	"res://project.godot",
	"res://scripts/app/main.gd",
	"res://docs/GAME_DESIGN.md",
	"res://assets/README.md",
	"res://assets/inbox/README.md",
	"res://assets/ASSET_CATALOG.md",
]


func _initialize() -> void:
	call_deferred("_run_smoke_test")


func _run_smoke_test() -> void:
	var packed_scene := load(MAIN_SCENE_PATH) as PackedScene
	if packed_scene == null:
		_fail("Could not load the main application scene.")
		return

	var instance := packed_scene.instantiate()
	if not (instance is Control):
		_fail("The main scene root must be a Control node.")
		return

	root.add_child(instance)

	for path in REQUIRED_FILES:
		if not FileAccess.file_exists(path):
			_fail("Required project file is missing: " + path)
			return

	print("STILLHOLLOW smoke test passed: main scene loads and project structure is present.")
	quit(0)


func _fail(message: String) -> void:
	push_error("STILLHOLLOW smoke test failed: " + message)
	quit(1)

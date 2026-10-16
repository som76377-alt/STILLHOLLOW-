extends CharacterBody3D

const WALK_SPEED: float = 3.8
const RUN_SPEED: float = 5.8
const GROUND_ACCELERATION: float = 13.0
const AIR_ACCELERATION: float = 3.0
const JUMP_SPEED: float = 4.1
const LOOK_SENSITIVITY: float = 0.0027

var movement_input: Vector2 = Vector2.ZERO
var look_delta: Vector2 = Vector2.ZERO
var sprint_enabled: bool = false
var jump_requested: bool = false
var _camera_pivot: Node3D
var _camera: Camera3D
var _pitch: float = 0.0
var _jump_key_was_down: bool = false
var _bob_time: float = 0.0
var _gravity: float = 9.8

func _ready() -> void:
	_camera_pivot = get_node("CameraPivot") as Node3D
	_camera = _camera_pivot.get_node("Camera3D") as Camera3D
	_gravity = float(ProjectSettings.get_setting("physics/3d/default_gravity"))
	floor_snap_length = 0.35
	floor_max_angle = deg_to_rad(48.0)
	safe_margin = 0.03

func set_movement_input(value: Vector2) -> void:
	movement_input = value.limit_length(1.0)

func add_look_delta(value: Vector2) -> void:
	look_delta += value

func request_jump() -> void:
	jump_requested = true

func set_sprinting(value: bool) -> void:
	sprint_enabled = value

func _physics_process(delta: float) -> void:
	_apply_look()
	var keyboard := Vector2(
		float(Input.is_key_pressed(KEY_D)) - float(Input.is_key_pressed(KEY_A)),
		float(Input.is_key_pressed(KEY_S)) - float(Input.is_key_pressed(KEY_W))
	)
	if keyboard.length_squared() > 0.0:
		keyboard = keyboard.normalized()

	var intent := movement_input
	if keyboard.length_squared() > 0.0:
		intent = keyboard
	var input_direction := Vector3(intent.x, 0.0, intent.y)
	input_direction = global_transform.basis * input_direction
	input_direction.y = 0.0
	if input_direction.length_squared() > 1.0:
		input_direction = input_direction.normalized()

	var is_running := sprint_enabled or Input.is_key_pressed(KEY_SHIFT)
	var speed := RUN_SPEED if is_running else WALK_SPEED
	var acceleration := GROUND_ACCELERATION if is_on_floor() else AIR_ACCELERATION
	velocity.x = move_toward(velocity.x, input_direction.x * speed, acceleration * delta)
	velocity.z = move_toward(velocity.z, input_direction.z * speed, acceleration * delta)

	var jump_key_down := Input.is_key_pressed(KEY_SPACE)
	if jump_key_down and not _jump_key_was_down:
		jump_requested = true
	_jump_key_was_down = jump_key_down
	if not is_on_floor():
		velocity.y -= _gravity * delta
	elif velocity.y < 0.0:
		velocity.y = 0.0
	if jump_requested and is_on_floor():
		velocity.y = JUMP_SPEED
	jump_requested = false

	move_and_slide()
	_update_camera_motion(delta, is_running)

func _apply_look() -> void:
	if look_delta.length_squared() == 0.0:
		return
	rotate_y(-look_delta.x * LOOK_SENSITIVITY)
	_pitch = clampf(_pitch - look_delta.y * LOOK_SENSITIVITY, deg_to_rad(-78.0), deg_to_rad(78.0))
	_camera_pivot.rotation.x = _pitch
	look_delta = Vector2.ZERO

func _update_camera_motion(delta: float, is_running: bool) -> void:
	var horizontal_speed := Vector2(velocity.x, velocity.z).length()
	if is_on_floor() and horizontal_speed > 0.25:
		_bob_time += delta * (10.0 if is_running else 7.5)
		var bob_strength := 0.035 if is_running else 0.022
		_camera_pivot.position.y = lerpf(_camera_pivot.position.y, 1.61 + sin(_bob_time) * bob_strength, delta * 9.0)
	else:
		_camera_pivot.position.y = lerpf(_camera_pivot.position.y, 1.61, delta * 6.0)
	_camera.fov = lerpf(_camera.fov, 80.0 if is_running else 76.0, delta * 4.0)

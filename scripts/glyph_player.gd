extends CharacterBody3D

const WALK_SPEED: float = 4.0
const RUN_SPEED: float = 5.4
const GROUND_ACCELERATION: float = 20.0
const AIR_ACCELERATION: float = 7.0
const JUMP_SPEED: float = 5.2
const GRAVITY: float = 15.5

var movement_input: Vector2 = Vector2.ZERO
var sprint_enabled: bool = false
var jump_requested: bool = false
var _jump_buffer_remaining: float = 0.0
var _space_was_down: bool = false

func _ready() -> void:
	name = "Player"
	collision_layer = 1
	collision_mask = 1
	floor_snap_length = 0.30
	floor_max_angle = deg_to_rad(52.0)
	safe_margin = 0.025
	_create_collision()
	_create_silhouette()

func _create_collision() -> void:
	var body_shape := CollisionShape3D.new()
	body_shape.name = "BodyCollision"
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.34
	capsule.height = 1.58
	body_shape.shape = capsule
	body_shape.position.y = 0.79
	add_child(body_shape)

func _create_silhouette() -> void:
	var cloak_material := StandardMaterial3D.new()
	cloak_material.albedo_color = Color(0.045, 0.070, 0.063)
	cloak_material.roughness = 1.0

	var robe := MeshInstance3D.new()
	robe.name = "Cloak"
	var robe_mesh := CylinderMesh.new()
	robe_mesh.top_radius = 0.20
	robe_mesh.bottom_radius = 0.47
	robe_mesh.height = 0.98
	robe_mesh.radial_segments = 5
	robe_mesh.rings = 2
	robe.mesh = robe_mesh
	robe.material_override = cloak_material
	robe.position.y = 0.57
	add_child(robe)

	var hood := MeshInstance3D.new()
	hood.name = "Hood"
	var hood_mesh := SphereMesh.new()
	hood_mesh.radius = 0.29
	hood_mesh.height = 0.58
	hood_mesh.radial_segments = 8
	hood_mesh.rings = 4
	hood.mesh = hood_mesh
	hood.material_override = cloak_material
	hood.scale = Vector3(1.0, 1.08, 0.92)
	hood.position = Vector3(0.0, 1.28, 0.02)
	add_child(hood)

	var eye_material := StandardMaterial3D.new()
	eye_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	eye_material.albedo_color = Color(0.42, 1.0, 0.72)
	eye_material.emission_enabled = true
	eye_material.emission = Color(0.12, 0.85, 0.43)
	eye_material.emission_energy_multiplier = 1.6

	for eye_index in range(2):
		var eye := MeshInstance3D.new()
		eye.name = "RuneEye_%d" % eye_index
		var eye_mesh := BoxMesh.new()
		eye_mesh.size = Vector3(0.065, 0.055, 0.035)
		eye.mesh = eye_mesh
		eye.material_override = eye_material
		eye.position = Vector3(-0.095 if eye_index == 0 else 0.095, 1.31, 0.255)
		add_child(eye)

	var belt_material := StandardMaterial3D.new()
	belt_material.albedo_color = Color(0.32, 0.39, 0.27)
	belt_material.roughness = 1.0
	var belt := MeshInstance3D.new()
	belt.name = "BeltRune"
	var belt_mesh := BoxMesh.new()
	belt_mesh.size = Vector3(0.32, 0.075, 0.43)
	belt.mesh = belt_mesh
	belt.material_override = belt_material
	belt.position.y = 0.46
	add_child(belt)

func set_movement_input(value: Vector2) -> void:
	movement_input = value.limit_length(1.0)

func request_jump() -> void:
	# Buffer touch/controller input briefly so a jump isn't lost between physics ticks.
	_jump_buffer_remaining = 0.18

func set_sprinting(value: bool) -> void:
	sprint_enabled = value

func _physics_process(delta: float) -> void:
	_jump_buffer_remaining = maxf(0.0, _jump_buffer_remaining - delta)
	var keyboard := Vector2(
		float(Input.is_key_pressed(KEY_D)) - float(Input.is_key_pressed(KEY_A)),
		float(Input.is_key_pressed(KEY_S)) - float(Input.is_key_pressed(KEY_W))
	)
	if keyboard.length_squared() > 1.0:
		keyboard = keyboard.normalized()
	var intent := keyboard if keyboard.length_squared() > 0.0 else movement_input
	var move_direction := Vector3(intent.x, 0.0, intent.y)
	if move_direction.length_squared() > 1.0:
		move_direction = move_direction.normalized()

	var running := sprint_enabled or Input.is_key_pressed(KEY_SHIFT)
	var speed := RUN_SPEED if running else WALK_SPEED
	var acceleration := GROUND_ACCELERATION if is_on_floor() else AIR_ACCELERATION
	velocity.x = move_toward(velocity.x, move_direction.x * speed, acceleration * delta)
	velocity.z = move_toward(velocity.z, move_direction.z * speed, acceleration * delta)

	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	elif velocity.y < 0.0:
		velocity.y = 0.0

	var space_down := Input.is_key_pressed(KEY_SPACE)
	if space_down and not _space_was_down:
		_jump_buffer_remaining = 0.18
	_space_was_down = space_down
	if jump_requested:
		_jump_buffer_remaining = 0.18
	jump_requested = false

	if _jump_buffer_remaining > 0.0 and is_on_floor():
		velocity.y = JUMP_SPEED
		_jump_buffer_remaining = 0.0
	move_and_slide()

	if move_direction.length_squared() > 0.08:
		rotation.y = lerp_angle(rotation.y, atan2(move_direction.x, move_direction.z), 1.0 - exp(-delta * 9.0))

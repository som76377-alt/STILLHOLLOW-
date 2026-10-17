extends CharacterBody3D

signal landed

const WALK_SPEED: float = 3.7
const RUN_SPEED: float = 5.5
const GROUND_ACCEL: float = 17.0
const AIR_ACCEL: float = 4.0
const JUMP_SPEED: float = 5.4
const STEP_UP_HEIGHT: float = 0.86
const GRAVITY: float = 16.5

var movement_input: Vector2 = Vector2.ZERO
var sprint_enabled: bool = false
var jump_requested: bool = false

var _body_visual: Node3D
var _left_foot: MeshInstance3D
var _right_foot: MeshInstance3D
var _lantern: Node3D
var _glyph_marker: Marker3D
var _elapsed: float = 0.0
var _was_on_floor: bool = false

func _ready() -> void:
	name = "Player"
	floor_snap_length = 0.48
	floor_max_angle = deg_to_rad(48.0)
	safe_margin = 0.025
	motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED

	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.27
	capsule.height = 1.58
	var collision := CollisionShape3D.new()
	collision.name = "BodyCollider"
	collision.shape = capsule
	collision.position.y = 0.79
	add_child(collision)

	_body_visual = Node3D.new()
	_body_visual.name = "VisualRoot"
	add_child(_body_visual)
	_create_character_meshes()

func _flat_material(color: Color, emissive: bool = false) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.93
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	if emissive:
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = 1.5
	return material

func _add_mesh(parent: Node3D, mesh: Mesh, material: Material, node_name: String, at: Vector3) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.material_override = material
	instance.position = at
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance

func _create_character_meshes() -> void:
	var cloak_material := _flat_material(Color(0.055, 0.085, 0.105))
	var cloth_material := _flat_material(Color(0.15, 0.22, 0.22))
	var hood_material := _flat_material(Color(0.035, 0.045, 0.065))
	var boot_material := _flat_material(Color(0.105, 0.085, 0.075))
	var rune_material := _flat_material(Color(0.20, 0.90, 0.83), true)
	var warm_rune_material := _flat_material(Color(0.98, 0.68, 0.30), true)

	var coat := CylinderMesh.new()
	coat.top_radius = 0.20
	coat.bottom_radius = 0.34
	coat.height = 0.88
	coat.radial_segments = 6
	_add_mesh(_body_visual, coat, cloak_material, "CloakBody", Vector3(0.0, 0.76, 0.0))

	var chest := BoxMesh.new()
	chest.size = Vector3(0.38, 0.45, 0.27)
	_add_mesh(_body_visual, chest, cloth_material, "Chest", Vector3(0.0, 0.91, -0.015))

	var head := SphereMesh.new()
	head.radius = 0.22
	head.height = 0.44
	head.radial_segments = 8
	head.rings = 5
	_add_mesh(_body_visual, head, hood_material, "Hood", Vector3(0.0, 1.45, 0.0))

	var hood_peak := BoxMesh.new()
	hood_peak.size = Vector3(0.20, 0.18, 0.34)
	_add_mesh(_body_visual, hood_peak, hood_material, "HoodPeak", Vector3(0.0, 1.39, -0.11))

	var arm_mesh := BoxMesh.new()
	arm_mesh.size = Vector3(0.15, 0.47, 0.18)
	_add_mesh(_body_visual, arm_mesh, cloth_material, "LeftSleeve", Vector3(-0.30, 0.91, -0.01))
	_add_mesh(_body_visual, arm_mesh, cloth_material, "RightSleeve", Vector3(0.30, 0.91, -0.02))

	var foot_mesh := BoxMesh.new()
	foot_mesh.size = Vector3(0.22, 0.27, 0.34)
	_left_foot = _add_mesh(_body_visual, foot_mesh, boot_material, "LeftFoot", Vector3(-0.14, 0.14, -0.015))
	_right_foot = _add_mesh(_body_visual, foot_mesh, boot_material, "RightFoot", Vector3(0.14, 0.14, 0.015))

	# A hovering glyph lantern is the visual focal point for the ASCII effects.
	# It is a passive light prop, not an attack item or combat mechanic.
	_lantern = Node3D.new()
	_lantern.name = "GlyphLantern"
	_lantern.position = Vector3(0.39, 1.18, -0.08)
	_body_visual.add_child(_lantern)

	var crystal_mesh := SphereMesh.new()
	crystal_mesh.radius = 0.115
	crystal_mesh.height = 0.23
	crystal_mesh.radial_segments = 8
	crystal_mesh.rings = 4
	_add_mesh(_lantern, crystal_mesh, rune_material, "GlowCore", Vector3.ZERO)

	var crystal_frame := BoxMesh.new()
	crystal_frame.size = Vector3(0.19, 0.19, 0.19)
	var frame := _add_mesh(_lantern, crystal_frame, warm_rune_material, "SigilFrame", Vector3.ZERO)
	frame.rotation_degrees = Vector3(25.0, 0.0, 45.0)

	_glyph_marker = Marker3D.new()
	_glyph_marker.name = "GlyphFocus"
	_glyph_marker.position = Vector3.ZERO
	_lantern.add_child(_glyph_marker)

func set_movement_input(value: Vector2) -> void:
	movement_input = value.limit_length(1.0)

func request_jump() -> void:
	jump_requested = true

func set_sprinting(value: bool) -> void:
	sprint_enabled = value

func _physics_process(delta: float) -> void:
	_elapsed += delta
	var keyboard := Vector2(
		float(Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT)) - float(Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT)),
		float(Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN)) - float(Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP))
	)
	if keyboard.length_squared() > 0.0:
		keyboard = keyboard.normalized()
	var intent := keyboard if keyboard.length_squared() > 0.0 else movement_input
	var desired := Vector3(intent.x, 0.0, intent.y)
	if desired.length_squared() > 1.0:
		desired = desired.normalized()

	var speed := RUN_SPEED if sprint_enabled or Input.is_key_pressed(KEY_SHIFT) else WALK_SPEED
	var acceleration := GROUND_ACCEL if is_on_floor() else AIR_ACCEL
	velocity.x = move_toward(velocity.x, desired.x * speed, acceleration * delta)
	velocity.z = move_toward(velocity.z, desired.z * speed, acceleration * delta)

	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	elif velocity.y < 0.0:
		velocity.y = 0.0
	if (jump_requested or Input.is_key_pressed(KEY_SPACE)) and is_on_floor():
		velocity.y = JUMP_SPEED
	jump_requested = false

	# A short step assist lets the character traverse block ledges instead of snagging
	# on every vertical voxel face. Tall walls remain solid.
	var flat_motion := Vector3(velocity.x * delta, 0.0, velocity.z * delta)
	if is_on_floor() and flat_motion.length_squared() > 0.0001 and test_move(global_transform, flat_motion):
		var raised_transform := global_transform
		raised_transform.origin.y += STEP_UP_HEIGHT
		if not test_move(raised_transform, flat_motion):
			global_position.y += STEP_UP_HEIGHT

	var was_grounded := is_on_floor()
	move_and_slide()
	if not was_grounded and is_on_floor():
		landed.emit()

	if desired.length_squared() > 0.02:
		var target_yaw := atan2(-desired.x, -desired.z)
		rotation.y = lerp_angle(rotation.y, target_yaw, minf(1.0, delta * 8.0))

	var speed_amount := Vector2(velocity.x, velocity.z).length()
	var stride := sin(_elapsed * (13.5 if sprint_enabled else 9.5))
	var swing := stride * clampf(speed_amount / RUN_SPEED, 0.0, 1.0) * 0.23
	_left_foot.position.y = 0.14 + maxf(0.0, swing) * 0.23
	_right_foot.position.y = 0.14 + maxf(0.0, -swing) * 0.23
	_left_foot.position.z = -0.015 + swing * 0.30
	_right_foot.position.z = 0.015 - swing * 0.30
	_body_visual.position.y = sin(_elapsed * 5.0) * 0.018 if speed_amount > 0.35 and is_on_floor() else 0.0
	if _lantern != null:
		_lantern.position.y = 1.18 + sin(_elapsed * 2.6) * 0.065
		_lantern.rotation.y = _elapsed * 0.72

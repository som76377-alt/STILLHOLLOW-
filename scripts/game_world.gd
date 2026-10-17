extends Node3D

# STILLHOLLOW / GLYPHBOUND: a 2.5D-looking world with real 3D movement.
# The ground is a heightfield of block columns, meshed per chunk. No per-block
# scene nodes, external art downloads, normal maps, or real-time shadow maps.
const CELL_SIZE: float = 1.15
const BLOCK_HEIGHT: float = 0.42
const CHUNK_CELLS: int = 16
const CHUNK_WORLD_SIZE: float = CELL_SIZE * CHUNK_CELLS
const CHUNK_RADIUS: int = 1
const MAX_CHUNKS_PER_FRAME: int = 1
const WATER_LEVEL: float = BLOCK_HEIGHT * 3.0
const WORLD_SEED: int = 732041

const PlayerController = preload("res://scripts/player_controller.gd")
const TouchHud = preload("res://scripts/touch_hud.gd")
const ASCIIField = preload("res://scripts/ascii_field.gd")

var _height_noise: FastNoiseLite
var _detail_noise: FastNoiseLite
var _water_noise: FastNoiseLite
var _chunks: Dictionary = {}
var _queued_chunks: Dictionary = {}
var _chunk_queue: Array[Vector2i] = []
var _active_chunk := Vector2i(999999, 999999)

var _player: CharacterBody3D
var _camera_rig: Node3D
var _camera: Camera3D
var _ascii_field: Control
var _block_material: StandardMaterial3D
var _trunk_material: StandardMaterial3D
var _leaf_materials: Array[StandardMaterial3D] = []
var _trunk_block: BoxMesh
var _leaf_block: BoxMesh

func _ready() -> void:
	_setup_noise()
	_create_materials()
	_create_environment()
	_create_player()
	_create_camera()
	_create_ascii_field()
	_create_hud()
	_refresh_chunks(true)
	_ascii_field.call("set_world_context", _camera, _player)

func _process(delta: float) -> void:
	if _player == null:
		return
	if _camera_rig != null:
		var follow_strength := 1.0 - exp(-delta * 5.8)
		_camera_rig.global_position = _camera_rig.global_position.lerp(_player.global_position, follow_strength)
	var player_chunk := _chunk_coords(_player.global_position)
	if player_chunk != _active_chunk:
		_refresh_chunks(false)
	_process_chunk_queue()

func _setup_noise() -> void:
	_height_noise = FastNoiseLite.new()
	_height_noise.seed = WORLD_SEED
	_height_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_height_noise.frequency = 0.085
	_height_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_height_noise.fractal_octaves = 3
	_height_noise.fractal_gain = 0.48

	_detail_noise = FastNoiseLite.new()
	_detail_noise.seed = WORLD_SEED + 91
	_detail_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_detail_noise.frequency = 0.19
	_detail_noise.fractal_octaves = 2

	_water_noise = FastNoiseLite.new()
	_water_noise.seed = WORLD_SEED + 811
	_water_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_water_noise.frequency = 0.052
	_water_noise.fractal_octaves = 2

func _make_material(color: Color, use_vertex_color: bool = false) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color if not use_vertex_color else Color.WHITE
	material.vertex_color_use_as_albedo = use_vertex_color
	material.roughness = 1.0
	material.metallic = 0.0
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material

func _create_materials() -> void:
	_block_material = _make_material(Color.WHITE, true)
	_trunk_material = _make_material(Color(0.20, 0.135, 0.115))
	_leaf_materials = [
		_make_material(Color(0.15, 0.32, 0.22)), # old oak: deep moss
		_make_material(Color(0.22, 0.39, 0.28)), # linden: softer green
		_make_material(Color(0.18, 0.29, 0.36)), # blue-green maple
		_make_material(Color(0.105, 0.245, 0.23)) # conifer: darkest crown
	]
	_trunk_block = BoxMesh.new()
	_trunk_block.size = Vector3(0.64, BLOCK_HEIGHT * 1.08, 0.64)
	_leaf_block = BoxMesh.new()
	_leaf_block.size = Vector3(0.94, 0.82, 0.94)

func _create_environment() -> void:
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.035, 0.055, 0.105)
	sky_material.sky_horizon_color = Color(0.18, 0.245, 0.255)
	sky_material.ground_bottom_color = Color(0.028, 0.04, 0.055)
	sky_material.ground_horizon_color = Color(0.12, 0.18, 0.17)
	sky_material.use_debanding = true
	var sky := Sky.new()
	sky.sky_material = sky_material

	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.32, 0.40, 0.43)
	environment.ambient_light_energy = 0.72
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_exposure = 1.0
	environment.glow_enabled = false
	environment.fog_enabled = true
	environment.fog_light_color = Color(0.16, 0.24, 0.23)
	environment.fog_density = 0.009
	environment.fog_sky_affect = 0.45
	var world_environment := WorldEnvironment.new()
	world_environment.name = "WorldEnvironment"
	world_environment.environment = environment
	add_child(world_environment)

	var sun := DirectionalLight3D.new()
	sun.name = "GlyphLight"
	sun.rotation_degrees = Vector3(-48.0, -32.0, 0.0)
	sun.light_color = Color(0.82, 0.91, 0.80)
	sun.light_energy = 1.15
	# Intentional: the stylized face colors and canopy shade masks replace shadow maps.
	sun.shadow_enabled = false
	add_child(sun)

func _create_player() -> void:
	_player = PlayerController.new()
	_player.name = "Player"
	_player.position = Vector3(CELL_SIZE * 0.5, _surface_height(0, 0) + 0.04, CELL_SIZE * 0.5)
	add_child(_player)

func _create_camera() -> void:
	_camera_rig = Node3D.new()
	_camera_rig.name = "CameraRig"
	# global_position is only valid after the rig enters the scene tree.
	add_child(_camera_rig)
	_camera_rig.global_position = _player.global_position

	_camera = Camera3D.new()
	_camera.name = "Camera3D"
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.size = 16.5
	_camera.near = 0.1
	_camera.far = 115.0
	_camera_rig.add_child(_camera)
	_camera.position = Vector3(0.0, 9.5, 13.8)
	_camera.look_at(_player.global_position + Vector3(0.0, 0.95, 0.0), Vector3.UP)
	_camera.current = true

func _create_ascii_field() -> void:
	var canvas := CanvasLayer.new()
	canvas.name = "ASCIIOverlayLayer"
	canvas.layer = 1
	add_child(canvas)
	_ascii_field = ASCIIField.new()
	_ascii_field.name = "ASCIIField"
	canvas.add_child(_ascii_field)

func _create_hud() -> void:
	var canvas := CanvasLayer.new()
	canvas.name = "HUDLayer"
	canvas.layer = 2
	add_child(canvas)
	var hud: Control = TouchHud.new()
	hud.name = "TouchHUD"
	canvas.add_child(hud)
	hud.movement_changed.connect(Callable(_player, "set_movement_input"))
	hud.jump_pressed.connect(Callable(_player, "request_jump"))
	hud.sprint_toggled.connect(Callable(_player, "set_sprinting"))
	hud.glyph_action.connect(Callable(_ascii_field, "pulse_glyphs"))

func _height_layers(gx: int, gz: int) -> int:
	var broad := _height_noise.get_noise_2d(float(gx), float(gz))
	var detail := _detail_noise.get_noise_2d(float(gx), float(gz))
	return clampi(3 + roundi(broad * 1.65 + detail * 0.42), 1, 6)

func _is_water_cell(gx: int, gz: int) -> bool:
	# A guaranteed pool near the spawn makes water ripples testable immediately.
	var pond_x := (float(gx) - 6.0) / 3.5
	var pond_z := (float(gz) + 5.0) / 2.8
	if pond_x * pond_x + pond_z * pond_z <= 1.0:
		return true
	# Distant low basins can become small connected pools as the world streams.
	return _height_layers(gx, gz) <= 2 and _water_noise.get_noise_2d(float(gx), float(gz)) > 0.64

func _is_path_cell(gx: int, gz: int) -> bool:
	var path_center := 2.4 * sin(float(gz) * 0.075) + 0.6 * sin(float(gz) * 0.19)
	return absf(float(gx) - path_center) <= 1.15

func _surface_height(gx: int, gz: int) -> float:
	if _is_water_cell(gx, gz):
		return WATER_LEVEL
	return float(_height_layers(gx, gz)) * BLOCK_HEIGHT

func _chunk_coords(world_position: Vector3) -> Vector2i:
	return Vector2i(
		floori(world_position.x / CHUNK_WORLD_SIZE),
		floori(world_position.z / CHUNK_WORLD_SIZE)
	)

func _chunk_seed(chunk_x: int, chunk_z: int, salt: int) -> int:
	return abs(chunk_x * 73856093 + chunk_z * 19349663 + WORLD_SEED + salt)

func _new_tree_root(gx: int, gz: int, variant: int, scale_factor: float, yaw: float, root_seed: int) -> Dictionary:
	var trunk_layers := int(roundi((11.0 if variant != 3 else 13.0) * scale_factor))
	return {
		"gx": gx,
		"gz": gz,
		"type": variant,
		"scale": scale_factor,
		"yaw": yaw,
		"trunk_layers": clampi(trunk_layers, 8, 19),
		"seed": root_seed
	}

func _tree_roots_for_chunk(chunk_x: int, chunk_z: int) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = _chunk_seed(chunk_x, chunk_z, 415)
	var roots: Array[Dictionary] = []
	var accepted: Array[Vector2] = []
	var desired := 2 if rng.randf() < 0.72 else 3

	if chunk_x == 0 and chunk_z == 0:
		# A deliberate hero tree beside the opening path establishes the intended scale.
		roots.append(_new_tree_root(5, 5, 0, 1.42, 0.28, _chunk_seed(chunk_x, chunk_z, 9001)))
		accepted.append(Vector2(5.0, 5.0))

	var attempts := 0
	while roots.size() < desired and attempts < 90:
		attempts += 1
		var local_x := rng.randi_range(2, CHUNK_CELLS - 3)
		var local_z := rng.randi_range(2, CHUNK_CELLS - 3)
		var gx := chunk_x * CHUNK_CELLS + local_x
		var gz := chunk_z * CHUNK_CELLS + local_z
		var candidate := Vector2(float(gx), float(gz))
		if _is_path_cell(gx, gz) or _is_water_cell(gx, gz):
			continue
		if Vector2(gx, gz).length() < 3.5:
			continue
		if _too_close(candidate, accepted, 6.3):
			continue
		var roll := rng.randf()
		var variant := 0
		if roll >= 0.38 and roll < 0.66:
			variant = 1
		elif roll >= 0.66 and roll < 0.85:
			variant = 2
		elif roll >= 0.85:
			variant = 3
		var scale_factor := rng.randf_range(0.91, 1.22)
		if rng.randf() < 0.15:
			scale_factor = rng.randf_range(1.27, 1.48)
		roots.append(_new_tree_root(gx, gz, variant, scale_factor, rng.randf_range(0.0, TAU), int(rng.randi())))
		accepted.append(candidate)
	return roots

func _too_close(candidate: Vector2, points: Array[Vector2], minimum_distance: float) -> bool:
	for point in points:
		if candidate.distance_to(point) < minimum_distance:
			return true
	return false

func _nearby_tree_roots(chunk_x: int, chunk_z: int, local_roots: Array[Dictionary]) -> Array[Dictionary]:
	var roots: Array[Dictionary] = []
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			if dx == 0 and dz == 0:
				for root in local_roots:
					roots.append(root)
			else:
				var neighbour_roots := _tree_roots_for_chunk(chunk_x + dx, chunk_z + dz)
				for root in neighbour_roots:
					roots.append(root)
	return roots

func _create_chunk(chunk_x: int, chunk_z: int) -> void:
	var key := Vector2i(chunk_x, chunk_z)
	if _chunks.has(key):
		return
	var chunk := Node3D.new()
	chunk.name = "Chunk_%d_%d" % [chunk_x, chunk_z]
	chunk.position = Vector3(float(chunk_x) * CHUNK_WORLD_SIZE, 0.0, float(chunk_z) * CHUNK_WORLD_SIZE)
	add_child(chunk)

	var roots := _tree_roots_for_chunk(chunk_x, chunk_z)
	var shadow_roots := _nearby_tree_roots(chunk_x, chunk_z, roots)
	var mesh := _build_block_mesh(chunk_x, chunk_z, shadow_roots)
	var block_instance := MeshInstance3D.new()
	block_instance.name = "BlockMesh"
	block_instance.mesh = mesh
	block_instance.material_override = _block_material
	block_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	chunk.add_child(block_instance)

	var collision_body := StaticBody3D.new()
	collision_body.name = "BlockCollision"
	chunk.add_child(collision_body)
	# Use merged box columns for dependable step collisions. This avoids relying on
	# a triangle soup derived from the colored render mesh for the player's floor.
	_build_block_collision(chunk_x, chunk_z, collision_body)

	_create_tree_batches(chunk, chunk_x, chunk_z, roots)
	_chunks[key] = chunk
	if _ascii_field != null:
		_ascii_field.call("set_chunk_glyphs", key, _make_chunk_glyphs(chunk_x, chunk_z))

func _build_block_collision(chunk_x: int, chunk_z: int, collision_body: StaticBody3D) -> void:
	# Greedily merge neighbouring cells with equal top heights into rectangular
	# column colliders. Every region spans from the blockworld base to its top,
	# so adjacent stepped columns have no gaps and ledges remain physically solid.
	var claimed := PackedByteArray()
	claimed.resize(CHUNK_CELLS * CHUNK_CELLS)
	var shape_number := 0

	for local_z in range(CHUNK_CELLS):
		for local_x in range(CHUNK_CELLS):
			var index := local_z * CHUNK_CELLS + local_x
			if claimed[index] != 0:
				continue

			var global_x := chunk_x * CHUNK_CELLS + local_x
			var global_z := chunk_z * CHUNK_CELLS + local_z
			var top_y := _surface_height(global_x, global_z)

			var run_width := 1
			while local_x + run_width < CHUNK_CELLS:
				var next_index := local_z * CHUNK_CELLS + local_x + run_width
				if claimed[next_index] != 0:
					break
				var next_x := chunk_x * CHUNK_CELLS + local_x + run_width
				if not is_equal_approx(_surface_height(next_x, global_z), top_y):
					break
				run_width += 1

			var run_depth := 1
			while local_z + run_depth < CHUNK_CELLS:
				var depth_ok := true
				var next_z := chunk_z * CHUNK_CELLS + local_z + run_depth
				for offset_x in range(run_width):
					var next_index := (local_z + run_depth) * CHUNK_CELLS + local_x + offset_x
					var next_x := chunk_x * CHUNK_CELLS + local_x + offset_x
					if claimed[next_index] != 0 or not is_equal_approx(_surface_height(next_x, next_z), top_y):
						depth_ok = false
						break
				if not depth_ok:
					break
				run_depth += 1

			for offset_z in range(run_depth):
				for offset_x in range(run_width):
					claimed[(local_z + offset_z) * CHUNK_CELLS + local_x + offset_x] = 1

			var box := BoxShape3D.new()
			box.size = Vector3(float(run_width) * CELL_SIZE, top_y, float(run_depth) * CELL_SIZE)
			var collider := CollisionShape3D.new()
			collider.name = "BlockShape" if shape_number == 0 else "BlockShape_%03d" % shape_number
			collider.shape = box
			collider.position = Vector3(
				(float(local_x) + float(run_width) * 0.5) * CELL_SIZE,
				top_y * 0.5,
				(float(local_z) + float(run_depth) * 0.5) * CELL_SIZE
			)
			collision_body.add_child(collider)
			shape_number += 1

func _build_block_mesh(chunk_x: int, chunk_z: int, shadow_roots: Array[Dictionary]) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(_block_material)

	for local_z in range(CHUNK_CELLS):
		for local_x in range(CHUNK_CELLS):
			var gx := chunk_x * CHUNK_CELLS + local_x
			var gz := chunk_z * CHUNK_CELLS + local_z
			var top_y := _surface_height(gx, gz)
			var x0 := float(local_x) * CELL_SIZE
			var x1 := x0 + CELL_SIZE
			var z0 := float(local_z) * CELL_SIZE
			var z1 := z0 + CELL_SIZE
			var top_color := _top_color(gx, gz, shadow_roots)
			_emit_quad(
				surface,
				Vector3(x0, top_y, z0),
				Vector3(x0, top_y, z1),
				Vector3(x1, top_y, z1),
				Vector3(x1, top_y, z0),
				top_color
			)

			var east_height := _surface_height(gx + 1, gz)
			if top_y > east_height + 0.001:
				_emit_side(surface, x0, x1, z0, z1, east_height, top_y, gx, gz, 0, local_x, local_z)
			var west_height := _surface_height(gx - 1, gz)
			if top_y > west_height + 0.001:
				_emit_side(surface, x0, x1, z0, z1, west_height, top_y, gx, gz, 1, local_x, local_z)
			var south_height := _surface_height(gx, gz + 1)
			if top_y > south_height + 0.001:
				_emit_side(surface, x0, x1, z0, z1, south_height, top_y, gx, gz, 2, local_x, local_z)
			var north_height := _surface_height(gx, gz - 1)
			if top_y > north_height + 0.001:
				_emit_side(surface, x0, x1, z0, z1, north_height, top_y, gx, gz, 3, local_x, local_z)

	var mesh := surface.commit()
	return mesh

func _emit_side(surface: SurfaceTool, x0: float, x1: float, z0: float, z1: float, lower_y: float, upper_y: float, gx: int, gz: int, side: int, local_x: int, local_z: int) -> void:
	var current_y := lower_y
	var water := _is_water_cell(gx, gz)
	var path := _is_path_cell(gx, gz)
	while current_y < upper_y - 0.001:
		var next_y := minf(upper_y, current_y + BLOCK_HEIGHT)
		var layer_index := floori(current_y / BLOCK_HEIGHT)
		var shade: float = [0.82, 0.63, 0.71, 0.90][side]
		var color := _side_color(gx, gz, layer_index, water, path, shade)
		match side:
			0: # +X
				_emit_quad(surface, Vector3(x1, current_y, z0), Vector3(x1, next_y, z0), Vector3(x1, next_y, z1), Vector3(x1, current_y, z1), color)
			1: # -X
				_emit_quad(surface, Vector3(x0, current_y, z1), Vector3(x0, next_y, z1), Vector3(x0, next_y, z0), Vector3(x0, current_y, z0), color)
			2: # +Z
				_emit_quad(surface, Vector3(x0, current_y, z1), Vector3(x1, current_y, z1), Vector3(x1, next_y, z1), Vector3(x0, next_y, z1), color)
			3: # -Z
				_emit_quad(surface, Vector3(x1, current_y, z0), Vector3(x0, current_y, z0), Vector3(x0, next_y, z0), Vector3(x1, next_y, z0), color)
		current_y = next_y

func _emit_quad(surface: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, color: Color) -> void:
	var normal := (p1 - p0).cross(p2 - p0).normalized()
	surface.set_normal(normal)
	surface.set_color(color)
	surface.add_vertex(p0)
	surface.add_vertex(p1)
	surface.add_vertex(p2)
	surface.add_vertex(p0)
	surface.add_vertex(p2)
	surface.add_vertex(p3)

func _top_color(gx: int, gz: int, shadow_roots: Array[Dictionary]) -> Color:
	var water := _is_water_cell(gx, gz)
	var path := _is_path_cell(gx, gz)
	var base := Color(0.205, 0.355, 0.245)
	if path:
		base = Color(0.285, 0.205, 0.16)
	if water:
		base = Color(0.055, 0.255, 0.285)
	var variation := 1.0 + float(abs(gx * 17 + gz * 31 + WORLD_SEED) % 7) * 0.014
	base = Color(base.r * variation, base.g * variation, base.b * variation, 1.0)
	if not water:
		var shade_factor := 1.0
		for root in shadow_roots:
			var scale_factor := float(root["scale"])
			var dx := (float(gx) - float(root["gx"]) - 0.85) / (3.5 * scale_factor)
			var dz := (float(gz) - float(root["gz"]) + 0.9) / (3.0 * scale_factor)
			var distance := dx * dx + dz * dz
			if distance < 1.0:
				shade_factor = minf(shade_factor, 0.76 + distance * 0.13)
		base = Color(base.r * shade_factor, base.g * shade_factor, base.b * shade_factor, base.a)
	return base

func _side_color(gx: int, gz: int, layer_index: int, water: bool, path: bool, shade: float) -> Color:
	var color := Color(0.145, 0.18, 0.165)
	if water:
		color = Color(0.035, 0.15, 0.19)
	elif path:
		color = Color(0.17, 0.125, 0.105) if layer_index > 1 else Color(0.125, 0.115, 0.11)
	elif layer_index >= _height_layers(gx, gz) - 1:
		color = Color(0.235, 0.16, 0.12)
	var variation := 1.0 + float(abs(gx * 11 + gz * 19 + layer_index * 5) % 6) * 0.012
	return Color(color.r * shade * variation, color.g * shade * variation, color.b * shade * variation, 1.0)

func _create_tree_batches(chunk: Node3D, chunk_x: int, chunk_z: int, roots: Array[Dictionary]) -> void:
	var trunk_transforms: Array[Transform3D] = []
	var leaf_transforms: Array = [[], [], [], []]
	var center_distance := _chunk_center_distance(chunk_x, chunk_z)
	var detailed := center_distance < 25.0

	for root in roots:
		var gx := int(root["gx"])
		var gz := int(root["gz"])
		var variant := int(root["type"])
		var scale_factor := float(root["scale"])
		var trunk_layers := int(root["trunk_layers"])
		var local_x := (float(gx - chunk_x * CHUNK_CELLS) + 0.5) * CELL_SIZE
		var local_z := (float(gz - chunk_z * CHUNK_CELLS) + 0.5) * CELL_SIZE
		var ground_y := _surface_height(gx, gz)
		var yaw := float(root["yaw"])
		var trunk_basis := Basis(Vector3.UP, yaw)
		for level in range(trunk_layers):
			var trunk_y := ground_y + (float(level) + 0.5) * BLOCK_HEIGHT
			trunk_transforms.append(Transform3D(trunk_basis, Vector3(local_x, trunk_y, local_z)))

		var trunk_collision_body := StaticBody3D.new()
		trunk_collision_body.name = "TreeTrunk_%d_%d" % [gx, gz]
		trunk_collision_body.position = Vector3(local_x, ground_y, local_z)
		var trunk_shape := CapsuleShape3D.new()
		trunk_shape.radius = 0.30 * scale_factor
		trunk_shape.height = maxf(float(trunk_layers) * BLOCK_HEIGHT, 1.25)
		var trunk_collider := CollisionShape3D.new()
		trunk_collider.shape = trunk_shape
		trunk_collider.position.y = trunk_shape.height * 0.5
		trunk_collision_body.add_child(trunk_collider)
		chunk.add_child(trunk_collision_body)

		var rng := RandomNumberGenerator.new()
		rng.seed = int(root["seed"])
		if variant == 3:
			# Layered conifer crown: small at the top, wide at the lower branches.
			var conifer_radii: Array[float] = [0.75, 1.1, 1.55, 2.0, 2.4, 2.0]
			var layers := 6 if detailed else 3
			for layer in range(layers):
				var source_layer := layer if detailed else layer + 2
				var radius := conifer_radii[source_layer] * scale_factor
				for dx in range(-3, 4):
					for dz in range(-3, 4):
						var normalized_distance := (float(dx * dx + dz * dz)) / maxf(radius * radius, 0.1)
						if normalized_distance > 1.15 or rng.randf() < 0.08:
							continue
						var y := ground_y + float(trunk_layers) * BLOCK_HEIGHT - 0.35 * scale_factor + float(source_layer) * 0.55 * scale_factor
						var leaf_position := Vector3(
							local_x + float(dx) * 0.79 * scale_factor,
							y,
							local_z + float(dz) * 0.79 * scale_factor
						)
						leaf_transforms[variant].append(Transform3D(Basis.IDENTITY, leaf_position))
		else:
			var broad_radii: Array[float] = [2.15, 2.95, 3.15, 2.65, 1.65]
			var layer_count := 5 if detailed else 3
			for layer in range(layer_count):
				var source_layer := layer if detailed else layer + 1
				var radius := broad_radii[source_layer] * scale_factor
				for dx in range(-4, 5):
					for dz in range(-4, 5):
						var normalized_distance := (float(dx * dx + dz * dz)) / maxf(radius * radius, 0.1)
						if normalized_distance > 1.16 or rng.randf() < 0.075:
							continue
						var vertical_offset := (float(source_layer) - 1.4) * 0.58 * scale_factor
						var leaf_position := Vector3(
							local_x + float(dx) * 0.79 * scale_factor,
							ground_y + float(trunk_layers) * BLOCK_HEIGHT - 0.35 * scale_factor + vertical_offset,
							local_z + float(dz) * 0.79 * scale_factor
						)
						leaf_transforms[variant].append(Transform3D(Basis.IDENTITY, leaf_position))

	if not trunk_transforms.is_empty():
		_add_multimesh(chunk, _trunk_block, trunk_transforms, _trunk_material, "TreeTrunks")
	for variant in range(leaf_transforms.size()):
		if not leaf_transforms[variant].is_empty():
			_add_multimesh(chunk, _leaf_block, leaf_transforms[variant], _leaf_materials[variant], ["Canopy_Oak", "Canopy_Linden", "Canopy_Maple", "Canopy_Conifer"][variant])

func _add_multimesh(chunk: Node3D, mesh: Mesh, transforms: Array, material: Material, group_name: String) -> void:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh
	multimesh.instance_count = transforms.size()
	for index in range(transforms.size()):
		multimesh.set_instance_transform(index, transforms[index])
	var instance := MultiMeshInstance3D.new()
	instance.name = group_name
	instance.multimesh = multimesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	chunk.add_child(instance)

func _make_chunk_glyphs(chunk_x: int, chunk_z: int) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = _chunk_seed(chunk_x, chunk_z, 119)
	var glyphs: Array[Dictionary] = []
	var grass_chars: Array[String] = [".", ",", "'", "`", ";", "^", ":"]
	var water_chars: Array[String] = ["~", "=", ".", "o", ":", "`"]
	for local_z in range(CHUNK_CELLS):
		for local_x in range(CHUNK_CELLS):
			var gx := chunk_x * CHUNK_CELLS + local_x
			var gz := chunk_z * CHUNK_CELLS + local_z
			var is_water := _is_water_cell(gx, gz)
			var is_path := _is_path_cell(gx, gz)
			if is_water:
				if rng.randf() < 0.56:
					glyphs.append({
						"position": Vector3((float(gx) + 0.5) * CELL_SIZE, _surface_height(gx, gz) + 0.035, (float(gz) + 0.5) * CELL_SIZE),
						"character": water_chars[rng.randi_range(0, water_chars.size() - 1)],
						"kind": "water",
						"phase": rng.randf_range(0.0, TAU)
					})
			elif not is_path and rng.randf() < 0.085:
				glyphs.append({
					"position": Vector3((float(gx) + 0.5) * CELL_SIZE, _surface_height(gx, gz) + 0.035, (float(gz) + 0.5) * CELL_SIZE),
					"character": grass_chars[rng.randi_range(0, grass_chars.size() - 1)],
					"kind": "grass",
					"phase": rng.randf_range(0.0, TAU)
				})
	return glyphs

func _refresh_chunks(initial: bool = false) -> void:
	if _player == null:
		return
	var center := _chunk_coords(_player.global_position)
	_active_chunk = center
	for key_variant in _chunks.keys():
		var key: Vector2i = key_variant
		if absi(key.x - center.x) > CHUNK_RADIUS or absi(key.y - center.y) > CHUNK_RADIUS:
			var old_chunk: Node = _chunks[key]
			old_chunk.queue_free()
			_chunks.erase(key)
			_queued_chunks.erase(key)
			if _ascii_field != null:
				_ascii_field.call("remove_chunk_glyphs", key)
	_chunk_queue.clear()
	_queued_chunks.clear()
	for ring in range(CHUNK_RADIUS + 1):
		for dz in range(-ring, ring + 1):
			for dx in range(-ring, ring + 1):
				if maxi(absi(dx), absi(dz)) != ring:
					continue
				var key := center + Vector2i(dx, dz)
				if _chunks.has(key):
					continue
				if initial:
					_create_chunk(key.x, key.y)
				else:
					_chunk_queue.append(key)
					_queued_chunks[key] = true

func _process_chunk_queue() -> void:
	var created := 0
	while created < MAX_CHUNKS_PER_FRAME and not _chunk_queue.is_empty():
		var key: Vector2i = _chunk_queue.pop_front()
		if not _queued_chunks.has(key):
			continue
		_queued_chunks.erase(key)
		if _chunks.has(key):
			continue
		if absi(key.x - _active_chunk.x) > CHUNK_RADIUS or absi(key.y - _active_chunk.y) > CHUNK_RADIUS:
			continue
		_create_chunk(key.x, key.y)
		created += 1

func _chunk_center_distance(chunk_x: int, chunk_z: int) -> float:
	var center := Vector2(
		(float(chunk_x) + 0.5) * CHUNK_WORLD_SIZE,
		(float(chunk_z) + 0.5) * CHUNK_WORLD_SIZE
	)
	if _player == null:
		return center.length()
	return center.distance_to(Vector2(_player.global_position.x, _player.global_position.z))

extends Node3D

# A small, streaming block world viewed through a fixed oblique 3D camera.
# The visual language is deliberately glyph-driven instead of photorealistic.
const CHUNK_SIZE: int = 16
const CHUNK_RADIUS: int = 1
const BLOCK_SIZE: float = 1.0
const MAX_NEW_CHUNKS_PER_FRAME: int = 1
const WATER_LEVEL: float = 1.22

const TouchHud = preload("res://scripts/touch_hud.gd")

var _player: CharacterBody3D
var _camera: Camera3D
var _chunks: Dictionary = {}
var _active_chunk: Vector2i = Vector2i(999999, 999999)
var _chunk_queue: Array[Vector2i] = []
var _queued: Dictionary = {}
var _grass_glyphs: Array[Dictionary] = []
var _water_glyphs: Array[Dictionary] = []
var _time: float = 0.0
var _terrain_material: StandardMaterial3D
var _leaf_material: StandardMaterial3D
var _bark_material: StandardMaterial3D
var _stone_material: StandardMaterial3D
var _water_material: ShaderMaterial
var _grass_block_mesh: BoxMesh
var _tree_block_mesh: BoxMesh
var _world_seed: int = 716203

const GLYPH_GRASS: Array[String] = ["' / '", ". ' /", " / . '", "'  : /", ". / ' ."]
const LEAF_PALETTE: Array[Color] = [
	Color(0.13, 0.29, 0.21),
	Color(0.16, 0.34, 0.24),
	Color(0.20, 0.36, 0.25),
	Color(0.25, 0.37, 0.25),
	Color(0.12, 0.25, 0.21)
]

func _ready() -> void:
	_setup_materials()
	_setup_environment()
	_create_player()
	_create_camera()
	_create_chunk(0, 0)
	_refresh_chunks(true)
	_create_ascii_overlay()
	_create_hud()

func _process(delta: float) -> void:
	_time += delta
	if _player != null:
		var desired_chunk := _chunk_coords(_player.global_position)
		if desired_chunk != _active_chunk:
			_refresh_chunks()
		_process_chunk_queue()
		_update_camera(delta)
	_update_plant_glyphs()

func _setup_materials() -> void:
	_terrain_material = StandardMaterial3D.new()
	_terrain_material.vertex_color_use_as_albedo = true
	_terrain_material.roughness = 1.0
	_terrain_material.cull_mode = BaseMaterial3D.CULL_DISABLED

	_leaf_material = StandardMaterial3D.new()
	_leaf_material.vertex_color_use_as_albedo = true
	_leaf_material.roughness = 1.0

	_bark_material = StandardMaterial3D.new()
	_bark_material.vertex_color_use_as_albedo = true
	_bark_material.roughness = 1.0

	_stone_material = StandardMaterial3D.new()
	_stone_material.vertex_color_use_as_albedo = true
	_stone_material.roughness = 1.0

	_grass_block_mesh = BoxMesh.new()
	_grass_block_mesh.size = Vector3(0.96, 0.96, 0.96)
	_tree_block_mesh = BoxMesh.new()
	_tree_block_mesh.size = Vector3(0.82, 0.82, 0.82)

	var water_shader := Shader.new()
	water_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled;
varying vec2 water_uv;
void vertex() {
	water_uv = UV;
}
void fragment() {
	float flow_a = sin(water_uv.x * 4.4 - TIME * 2.2 + sin(water_uv.y * 1.1 + TIME * 0.45));
	float flow_b = sin(water_uv.y * 3.0 + TIME * 1.3 + water_uv.x * 0.75);
	float ribbons = smoothstep(0.28, 0.82, flow_a * 0.55 + flow_b * 0.45);
	vec3 deep = vec3(0.035, 0.14, 0.15);
	vec3 mint = vec3(0.18, 0.57, 0.47);
	ALBEDO = mix(deep, mint, ribbons * 0.56);
	EMISSION = mint * (0.06 + ribbons * 0.12);
	ROUGHNESS = 0.32;
}
"""
	_water_material = ShaderMaterial.new()
	_water_material.shader = water_shader

func _setup_environment() -> void:
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.035, 0.075, 0.10)
	sky_material.sky_horizon_color = Color(0.16, 0.24, 0.22)
	sky_material.ground_bottom_color = Color(0.018, 0.025, 0.025)
	sky_material.ground_horizon_color = Color(0.08, 0.12, 0.10)
	sky_material.use_debanding = true

	var sky := Sky.new()
	sky.sky_material = sky_material
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.30, 0.39, 0.32)
	environment.ambient_light_energy = 1.25
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.glow_enabled = true
	environment.glow_intensity = 0.28
	environment.glow_bloom = 0.035
	environment.fog_enabled = true
	environment.fog_light_color = Color(0.14, 0.23, 0.20)
	environment.fog_density = 0.009
	environment.fog_sky_affect = 0.55

	var world_environment := WorldEnvironment.new()
	world_environment.name = "WorldEnvironment"
	world_environment.environment = environment
	add_child(world_environment)

	var sun := DirectionalLight3D.new()
	sun.name = "MossLight"
	sun.rotation_degrees = Vector3(-48.0, -28.0, 0.0)
	sun.light_color = Color(0.70, 0.87, 0.68)
	sun.light_energy = 1.05
	# No realtime shadow maps in the first block-world pass. Terrain faces carry
	# authored values, and canopy shadows are baked into nearby block colours.
	sun.shadow_enabled = false
	add_child(sun)

func _create_player() -> void:
	_player = CharacterBody3D.new()
	_player.name = "Player"
	_player.position = Vector3(0.0, float(_height_at(0, 0)), 0.0)
	_player.set_script(load("res://scripts/glyph_player.gd"))
	add_child(_player)

func _create_camera() -> void:
	var camera_rig := Node3D.new()
	camera_rig.name = "CameraRig"
	add_child(camera_rig)
	_camera = Camera3D.new()
	_camera.name = "Camera3D"
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.size = 29.0
	_camera.near = 0.1
	_camera.far = 82.0
	_camera.current = true
	camera_rig.add_child(_camera)
	_update_camera(1.0)

func _update_camera(delta: float) -> void:
	if _camera == null or _player == null:
		return
	var rig := _camera.get_parent() as Node3D
	var target := _player.global_position + Vector3(0.0, 0.4, 0.0)
	var desired := target + Vector3(0.0, 14.5, 19.0)
	rig.global_position = rig.global_position.lerp(desired, 1.0 - exp(-delta * 4.2))
	_camera.global_position = rig.global_position
	_camera.look_at(target, Vector3.UP)

func _create_ascii_overlay() -> void:
	var layer := CanvasLayer.new()
	layer.name = "GlyphRenderLayer"
	layer.layer = 1
	add_child(layer)

	var wash := ColorRect.new()
	wash.name = "GlyphPass"
	wash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	wash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shader := Shader.new()
	shader.code = """
shader_type canvas_item;
uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_nearest;
uniform float cell_width_px = 7.0;
uniform float cell_height_px = 9.0;
uniform float ascii_strength : hint_range(0.0, 1.0) = 0.76;

float soft_dot(vec2 p, vec2 at, float radius) {
	return 1.0 - smoothstep(radius * 0.55, radius, distance(p, at));
}
float line_x(float x, float y, float thickness) {
	return (1.0 - smoothstep(thickness * 0.55, thickness, abs(y))) *
		(1.0 - smoothstep(0.38, 0.46, abs(x)));
}
float line_y(float x, float y, float thickness) {
	return (1.0 - smoothstep(thickness * 0.55, thickness, abs(x))) *
		(1.0 - smoothstep(0.38, 0.46, abs(y)));
}
void fragment() {
	vec2 pixel_size = 1.0 / SCREEN_PIXEL_SIZE;
	vec2 cell_count = max(floor(pixel_size / vec2(cell_width_px, cell_height_px)), vec2(1.0));
	vec2 cell_id = floor(SCREEN_UV * cell_count);
	vec2 cell_uv = fract(SCREEN_UV * cell_count);
	vec2 sample_uv = (cell_id + vec2(0.5)) / cell_count;
	vec3 source = textureLod(screen_texture, sample_uv, 0.0).rgb;
	float lum = dot(source, vec3(0.299, 0.587, 0.114));
	vec2 p = cell_uv - vec2(0.5);

	float dot_mark = soft_dot(cell_uv, vec2(0.5, 0.5), 0.105);
	float colon_mark = max(soft_dot(cell_uv, vec2(0.5, 0.30), 0.075), soft_dot(cell_uv, vec2(0.5, 0.70), 0.075));
	float dash_mark = line_x(p.x, p.y, 0.12);
	float plus_mark = max(line_x(p.x, p.y, 0.10), line_y(p.x, p.y, 0.10));
	float hash_mark = max(max(line_x(p.x, p.y - 0.20, 0.075), line_x(p.x, p.y + 0.20, 0.075)),
		max(line_y(p.x - 0.20, p.y, 0.075), line_y(p.x + 0.20, p.y, 0.075)));
	float ring_distance = abs(length(p) - 0.28);
	float ring_mark = 1.0 - smoothstep(0.035, 0.075, ring_distance);
	float glyph = dot_mark;
	if (lum >= 0.16 && lum < 0.30) {
		glyph = colon_mark;
	} else if (lum >= 0.30 && lum < 0.46) {
		glyph = dash_mark;
	} else if (lum >= 0.46 && lum < 0.62) {
		glyph = plus_mark;
	} else if (lum >= 0.62 && lum < 0.79) {
		glyph = hash_mark;
	} else if (lum >= 0.79) {
		glyph = max(hash_mark, ring_mark);
	}
	vec3 paper_ink = mix(source * 0.50, vec3(0.52, 0.83, 0.66), clamp(lum * 0.74, 0.0, 0.72));
	vec3 dark_cell = source * 0.20 + vec3(0.008, 0.018, 0.014);
	vec3 glyph_cell = mix(dark_cell, paper_ink, glyph);
	COLOR = vec4(mix(source, glyph_cell, ascii_strength), 1.0);
}
"""
	var material := ShaderMaterial.new()
	material.shader = shader
	wash.material = material
	layer.add_child(wash)

func _create_hud() -> void:
	var hud_layer := CanvasLayer.new()
	hud_layer.name = "HUDLayer"
	hud_layer.layer = 2
	add_child(hud_layer)
	var hud := TouchHud.new()
	hud.name = "TouchHUD"
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud_layer.add_child(hud)
	hud.movement_changed.connect(_player.set_movement_input)
	hud.jump_pressed.connect(_player.request_jump)
	hud.sprint_toggled.connect(_player.set_sprinting)

func _chunk_coords(position: Vector3) -> Vector2i:
	return Vector2i(floori(position.x / float(CHUNK_SIZE)), floori(position.z / float(CHUNK_SIZE)))

func _refresh_chunks(force: bool = false) -> void:
	if _player == null:
		return
	var centre := _chunk_coords(_player.global_position)
	if not force and centre == _active_chunk:
		return
	_active_chunk = centre
	_chunk_queue.clear()
	_queued.clear()

	for key_variant in _chunks.keys():
		var key: Vector2i = key_variant
		if abs(key.x - centre.x) > CHUNK_RADIUS or abs(key.y - centre.y) > CHUNK_RADIUS:
			var old_chunk: Node = _chunks[key]
			_remove_glyphs_for_chunk(old_chunk)
			old_chunk.queue_free()
			_chunks.erase(key)

	var wanted: Array[Vector2i] = []
	for dx in range(-CHUNK_RADIUS, CHUNK_RADIUS + 1):
		for dz in range(-CHUNK_RADIUS, CHUNK_RADIUS + 1):
			var key := centre + Vector2i(dx, dz)
			if not _chunks.has(key):
				wanted.append(key)
	wanted.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.distance_squared_to(centre) < b.distance_squared_to(centre)
	)
	for key in wanted:
		_chunk_queue.append(key)
		_queued[key] = true

func _process_chunk_queue() -> void:
	var made := 0
	while made < MAX_NEW_CHUNKS_PER_FRAME and not _chunk_queue.is_empty():
		var key := _chunk_queue.pop_front()
		_queued.erase(key)
		if _chunks.has(key):
			continue
		if abs(key.x - _active_chunk.x) > CHUNK_RADIUS or abs(key.y - _active_chunk.y) > CHUNK_RADIUS:
			continue
		_create_chunk(key.x, key.y)
		made += 1

func _create_chunk(chunk_x: int, chunk_z: int) -> void:
	var key := Vector2i(chunk_x, chunk_z)
	if _chunks.has(key):
		return
	var chunk := Node3D.new()
	chunk.name = "Chunk_%d_%d" % [chunk_x, chunk_z]
	chunk.position = Vector3(chunk_x * CHUNK_SIZE, 0.0, chunk_z * CHUNK_SIZE)
	add_child(chunk)
	_chunks[key] = chunk

	var tree_plan := _make_tree_plan(chunk_x, chunk_z)
	var terrain_mesh := _build_terrain_mesh(chunk_x, chunk_z, tree_plan)
	var terrain := MeshInstance3D.new()
	terrain.name = "Terrain"
	terrain.mesh = terrain_mesh
	terrain.material_override = _terrain_material
	terrain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	chunk.add_child(terrain)

	var terrain_body := StaticBody3D.new()
	terrain_body.name = "TerrainCollision"
	terrain_body.collision_layer = 1
	terrain_body.collision_mask = 1
	var terrain_shape := CollisionShape3D.new()
	terrain_shape.name = "TerrainShape"
	terrain_shape.shape = terrain_mesh.create_trimesh_shape()
	terrain_body.add_child(terrain_shape)
	chunk.add_child(terrain_body)

	_add_tree_batches(chunk, tree_plan)
	_add_ground_glyphs(chunk, chunk_x, chunk_z, tree_plan)
	_add_water(chunk, chunk_x, chunk_z)

func _build_terrain_mesh(chunk_x: int, chunk_z: int, tree_plan: Array[Dictionary]) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var emitted := false

	for x in range(CHUNK_SIZE):
		for z in range(CHUNK_SIZE):
			var gx := chunk_x * CHUNK_SIZE + x
			var gz := chunk_z * CHUNK_SIZE + z
			var height := _height_at(gx, gz)
			if not _is_water_cell(gx, gz):
				var top_color := _top_color(gx, gz, height, tree_plan)
				_add_quad(
					surface,
					Vector3(x, height, z + 1),
					Vector3(x + 1, height, z + 1),
					Vector3(x + 1, height, z),
					Vector3(x, height, z),
					top_color,
					Vector3.UP,
					Vector2(gx, gz)
				)
				emitted = true
			else:
				# Keep a solid dark riverbed under the animated water surface.
				_add_quad(
					surface,
					Vector3(x, height, z + 1),
					Vector3(x + 1, height, z + 1),
					Vector3(x + 1, height, z),
					Vector3(x, height, z),
					Color(0.075, 0.13, 0.12),
					Vector3.UP,
					Vector2(gx, gz)
				)
				emitted = true

			var neighbour_height := _height_at(gx + 1, gz)
			if height > neighbour_height:
				for layer_y in range(neighbour_height, height):
					_add_quad(surface,
						Vector3(x + 1, layer_y, z),
						Vector3(x + 1, layer_y, z + 1),
						Vector3(x + 1, layer_y + 1, z + 1),
						Vector3(x + 1, layer_y + 1, z),
						_side_color(gx, gz, layer_y, 0), Vector3.RIGHT, Vector2(gx, gz))
					emitted = true

			neighbour_height = _height_at(gx - 1, gz)
			if height > neighbour_height:
				for layer_y in range(neighbour_height, height):
					_add_quad(surface,
						Vector3(x, layer_y, z + 1),
						Vector3(x, layer_y, z),
						Vector3(x, layer_y + 1, z),
						Vector3(x, layer_y + 1, z + 1),
						_side_color(gx, gz, layer_y, 1), Vector3.LEFT, Vector2(gx, gz))
					emitted = true

			neighbour_height = _height_at(gx, gz + 1)
			if height > neighbour_height:
				for layer_y in range(neighbour_height, height):
					_add_quad(surface,
						Vector3(x + 1, layer_y, z + 1),
						Vector3(x, layer_y, z + 1),
						Vector3(x, layer_y + 1, z + 1),
						Vector3(x + 1, layer_y + 1, z + 1),
						_side_color(gx, gz, layer_y, 2), Vector3.BACK, Vector2(gx, gz))
					emitted = true

			neighbour_height = _height_at(gx, gz - 1)
			if height > neighbour_height:
				for layer_y in range(neighbour_height, height):
					_add_quad(surface,
						Vector3(x, layer_y, z),
						Vector3(x + 1, layer_y, z),
						Vector3(x + 1, layer_y + 1, z),
						Vector3(x, layer_y + 1, z),
						_side_color(gx, gz, layer_y, 3), Vector3.FORWARD, Vector2(gx, gz))
					emitted = true

	if not emitted:
		return ArrayMesh.new()
	surface.index()
	return surface.commit()

func _add_quad(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color, normal: Vector3, uv_origin: Vector2 = Vector2.ZERO) -> void:
	# Emit exactly two triangles. Repeated/degenerate vertices here make shimmer and
	# waste fill-rate, so keep this helper deliberately literal.
	surface.set_color(color)
	surface.set_normal(normal)
	surface.set_uv(uv_origin + Vector2(0.0, 1.0))
	surface.add_vertex(a)
	surface.set_color(color)
	surface.set_normal(normal)
	surface.set_uv(uv_origin + Vector2(1.0, 1.0))
	surface.add_vertex(b)
	surface.set_color(color)
	surface.set_normal(normal)
	surface.set_uv(uv_origin + Vector2(1.0, 0.0))
	surface.add_vertex(c)
	surface.set_color(color)
	surface.set_normal(normal)
	surface.set_uv(uv_origin + Vector2(0.0, 1.0))
	surface.add_vertex(a)
	surface.set_color(color)
	surface.set_normal(normal)
	surface.set_uv(uv_origin + Vector2(1.0, 0.0))
	surface.add_vertex(c)
	surface.set_color(color)
	surface.set_normal(normal)
	surface.set_uv(uv_origin + Vector2(0.0, 0.0))
	surface.add_vertex(d)

func _height_at(gx: int, gz: int) -> int:
	if _is_water_cell(gx, gz):
		return 1
	var wave := sin(float(gx) * 0.15) * 0.75 + cos(float(gz) * 0.13) * 0.70 + sin(float(gx + gz) * 0.075) * 0.55
	var terrace := 3.0 + wave
	if _is_path_cell(gx, gz):
		terrace = 3.0 + sin(float(gz) * 0.08) * 0.2
	return clampi(roundi(terrace), 2, 5)

func _is_water_cell(gx: int, gz: int) -> bool:
	var stream_x := 4.0 + 3.2 * sin(float(gz) * 0.105)
	return absf(float(gx) - stream_x) < 1.35

func _is_path_cell(gx: int, gz: int) -> bool:
	if _is_water_cell(gx, gz):
		return false
	var path_x := -3.5 + 2.0 * sin(float(gz) * 0.075 + 0.4)
	return absf(float(gx) - path_x) < 1.05

func _top_color(gx: int, gz: int, height: int, tree_plan: Array[Dictionary]) -> Color:
	var hash_value := _hash_cell(gx, gz)
	var color := Color(0.16, 0.30, 0.22)
	if hash_value < 0.14:
		color = Color(0.22, 0.36, 0.24)
	elif hash_value > 0.88:
		color = Color(0.11, 0.25, 0.22)
	if height >= 4 and hash_value > 0.54:
		color = Color(0.25, 0.29, 0.25)
	if _is_path_cell(gx, gz):
		color = Color(0.22, 0.19, 0.145) if hash_value < 0.72 else Color(0.27, 0.22, 0.16)
	for tree in tree_plan:
		var p: Vector3 = tree["world_position"]
		var dist := Vector2(float(gx) + 0.5 - p.x, float(gz) + 0.5 - p.z).length()
		if dist < float(tree["shade_radius"]):
			var shade := lerpf(0.60, 0.90, clampf(dist / float(tree["shade_radius"]), 0.0, 1.0))
			color *= shade
	return color

func _side_color(gx: int, gz: int, layer_y: int, face: int) -> Color:
	var variation := 0.88 + _hash_cell(gx + face * 17, gz + layer_y * 23) * 0.20
	var shade := [0.60, 0.48, 0.55, 0.40][face]
	var base := Color(0.30, 0.23, 0.16) if layer_y >= 2 else Color(0.12, 0.15, 0.13)
	if _is_path_cell(gx, gz) and layer_y >= 2:
		base = Color(0.22, 0.18, 0.13)
	return base * variation * shade

func _hash_cell(gx: int, gz: int) -> float:
	var raw := sin(float(gx) * 127.1 + float(gz) * 311.7 + float(_world_seed) * 0.001) * 43758.5453
	return raw - floor(raw)

func _make_tree_plan(chunk_x: int, chunk_z: int) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = abs(chunk_x * 73856093 + chunk_z * 19349663 + _world_seed)
	var distance := Vector2(float(chunk_x) * CHUNK_SIZE + CHUNK_SIZE * 0.5, float(chunk_z) * CHUNK_SIZE + CHUNK_SIZE * 0.5).length()
	var tree_count := 5 if distance < 23.0 else (3 if distance < 42.0 else 1)
	var grove_centres: Array[Vector2] = []
	for grove_index in range(3):
		grove_centres.append(Vector2(rng.randf_range(2.5, CHUNK_SIZE - 2.5), rng.randf_range(2.5, CHUNK_SIZE - 2.5)))

	var plan: Array[Dictionary] = []
	var attempts := 0
	while plan.size() < tree_count and attempts < tree_count * 40:
		attempts += 1
		var centre: Vector2 = grove_centres[rng.randi_range(0, grove_centres.size() - 1)]
		var local_x := centre.x + rng.randfn(0.0, 2.2)
		var local_z := centre.y + rng.randfn(0.0, 2.4)
		local_x = clampf(local_x, 2.0, CHUNK_SIZE - 2.0)
		local_z = clampf(local_z, 2.0, CHUNK_SIZE - 2.0)
		var gx := chunk_x * CHUNK_SIZE + int(roundi(local_x))
		var gz := chunk_z * CHUNK_SIZE + int(roundi(local_z))
		if Vector2(float(gx), float(gz)).length() < 7.0:
			continue
		if _is_water_cell(gx, gz) or absf(float(gx) - (-3.5 + 2.0 * sin(float(gz) * 0.075 + 0.4))) < 3.0:
			continue
		var local_position := Vector2(roundf(local_x), roundf(local_z))
		var too_close := false
		for existing in plan:
			var existing_position: Vector3 = existing["position"]
			if Vector2(existing_position.x, existing_position.z).distance_to(local_position) < 5.2:
				too_close = true
				break
		if too_close:
			continue
		var roll := rng.randf()
		var kind := 0
		if roll >= 0.32 and roll < 0.58:
			kind = 1
		elif roll >= 0.58 and roll < 0.82:
			kind = 2
		elif roll >= 0.82:
			kind = 3
		var size_factor := rng.randf_range(0.9, 1.35)
		if kind == 3:
			size_factor *= 1.05
		var local_root := Vector3(local_position.x, float(_height_at(gx, gz)), local_position.y)
		plan.append({
			"position": local_root,
			"world_position": Vector3(float(gx), local_root.y, float(gz)),
			"kind": kind,
			"scale": size_factor,
			"shade_radius": 3.5 * size_factor,
			"seed": rng.randi()
		})
	return plan

func _append_box(transforms: Array, colors: Array, position: Vector3, scale: Vector3, color: Color) -> void:
	transforms.append(Transform3D(Basis().scaled(scale), position))
	colors.append(color)

func _add_tree_batches(chunk: Node3D, tree_plan: Array[Dictionary]) -> void:
	var trunk_transforms: Array = []
	var trunk_colors: Array = []
	var leaf_transforms: Array = []
	var leaf_colors: Array = []

	for tree in tree_plan:
		var root: Vector3 = tree["position"]
		var kind: int = tree["kind"]
		var factor: float = tree["scale"]
		var rng := RandomNumberGenerator.new()
		rng.seed = int(tree["seed"])
		var trunk_height := rng.randi_range(5, 7) if kind != 3 else rng.randi_range(7, 10)
		var trunk_color := Color(0.27, 0.21, 0.15)
		for step in range(trunk_height):
			var width := 0.86 if step < trunk_height - 1 else 0.74
			_append_box(trunk_transforms, trunk_colors,
				Vector3(root.x, root.y + 0.5 + float(step), root.z),
				Vector3(width, 1.0, width), trunk_color * rng.randf_range(0.85, 1.12))
			if step == trunk_height - 2 and kind != 3:
				_append_box(trunk_transforms, trunk_colors,
					Vector3(root.x - 0.65, root.y + float(step) + 0.25, root.z + 0.2),
					Vector3(0.82, 0.34, 0.35), trunk_color)
				_append_box(trunk_transforms, trunk_colors,
					Vector3(root.x + 0.60, root.y + float(step) + 0.18, root.z - 0.18),
					Vector3(0.80, 0.32, 0.34), trunk_color * 1.08)

		if kind == 3:
			# Conifer: dense tiered cubic needle masses taper toward a tall point.
			for layer in range(1, trunk_height + 1):
				var radius := maxi(0, int(roundi(3.1 * (1.0 - float(layer) / float(trunk_height + 1)) * factor)))
				for dx in range(-radius, radius + 1):
					for dz in range(-radius, radius + 1):
						if absf(float(dx)) + absf(float(dz)) > float(radius) * 2.0:
							continue
						if rng.randf() < 0.08:
							continue
						var leaf_color: Color = LEAF_PALETTE[rng.randi_range(0, LEAF_PALETTE.size() - 1)] * Color(0.70, 0.86, 0.82)
						_append_box(leaf_transforms, leaf_colors,
							Vector3(root.x + float(dx), root.y + float(layer) + 0.3, root.z + float(dz)),
							Vector3(0.80, 0.78, 0.80), leaf_color)
		else:
			# Broadleaf crown: overlapping ellipsoids create one dense, irregular canopy.
			var radius_x := 2.35 * factor
			var radius_y := 1.85 * factor
			var radius_z := (2.10 if kind == 1 else 2.35) * factor
			var crown_y := root.y + float(trunk_height) + 0.25
			var lobes: Array[Vector3] = [
				Vector3(0.0, 0.0, 0.0),
				Vector3(-1.55 * factor, -0.15, 0.30),
				Vector3(1.45 * factor, 0.18, -0.25),
				Vector3(0.15, -0.20, 1.45 * factor),
				Vector3(-0.25, 0.12, -1.42 * factor)
			]
			for lobe in lobes:
				var rx := maxf(1.2, radius_x * rng.randf_range(0.78, 1.06))
				var ry := maxf(1.0, radius_y * rng.randf_range(0.75, 1.07))
				var rz := maxf(1.2, radius_z * rng.randf_range(0.78, 1.08))
				for dx in range(-int(ceil(rx)), int(ceil(rx)) + 1):
					for dy in range(-int(ceil(ry)), int(ceil(ry)) + 1):
						for dz in range(-int(ceil(rz)), int(ceil(rz)) + 1):
							var norm_value := pow((float(dx) / rx), 2.0) + pow((float(dy) / ry), 2.0) + pow((float(dz) / rz), 2.0)
							if norm_value > 1.20:
								continue
							if rng.randf() < 0.035:
								continue
							var tint: Color = LEAF_PALETTE[rng.randi_range(0, LEAF_PALETTE.size() - 1)]
							if kind == 2:
								tint = tint.lerp(Color(0.42, 0.29, 0.19), 0.18)
							var block_position := Vector3(root.x + lobe.x + float(dx), crown_y + lobe.y + float(dy), root.z + lobe.z + float(dz))
							_append_box(leaf_transforms, leaf_colors, block_position, Vector3(0.86, 0.84, 0.86), tint)

	_add_multimesh(chunk, "TreeTrunks", trunk_transforms, trunk_colors, _tree_block_mesh, _bark_material)
	_add_multimesh(chunk, "TreeCanopies", leaf_transforms, leaf_colors, _tree_block_mesh, _leaf_material)

func _add_multimesh(chunk: Node3D, node_name: String, transforms: Array, colors: Array, mesh: Mesh, material: Material) -> void:
	if transforms.is_empty():
		return
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.color_format = MultiMesh.COLOR_8BIT
	multi.use_colors = true
	multi.mesh = mesh
	multi.instance_count = transforms.size()
	for index in range(transforms.size()):
		multi.set_instance_transform(index, transforms[index])
		multi.set_instance_color(index, colors[index])
	var instance := MultiMeshInstance3D.new()
	instance.name = node_name
	instance.multimesh = multi
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	chunk.add_child(instance)

func _add_ground_glyphs(chunk: Node3D, chunk_x: int, chunk_z: int, tree_plan: Array[Dictionary]) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = abs(chunk_x * 83492791 + chunk_z * 29765797 + 41033)
	var target := 4
	var attempts := 0
	var made := 0
	while made < target and attempts < target * 24:
		attempts += 1
		var x := rng.randf_range(1.0, CHUNK_SIZE - 1.0)
		var z := rng.randf_range(1.0, CHUNK_SIZE - 1.0)
		var gx := chunk_x * CHUNK_SIZE + int(roundi(x))
		var gz := chunk_z * CHUNK_SIZE + int(roundi(z))
		if _is_water_cell(gx, gz) or _is_path_cell(gx, gz):
			continue
		var covered := false
		for tree in tree_plan:
			var p: Vector3 = tree["position"]
			if Vector2(x - p.x, z - p.z).length() < 2.7:
				covered = true
				break
		if covered:
			continue
		var glyph := Label3D.new()
		glyph.name = "GrassGlyph_%02d" % made
		glyph.text = GLYPH_GRASS[rng.randi_range(0, GLYPH_GRASS.size() - 1)]
		glyph.font_size = 42
		glyph.pixel_size = 0.014
		glyph.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		glyph.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		glyph.modulate = Color(0.35, 0.70, 0.42, 0.92) * rng.randf_range(0.78, 1.10)
		glyph.outline_size = 6
		glyph.outline_modulate = Color(0.025, 0.065, 0.035, 0.95)
		glyph.position = Vector3(x, float(_height_at(gx, gz)) + 0.12, z)
		chunk.add_child(glyph)
		_grass_glyphs.append({
			"node": glyph,
			"chunk": chunk,
			"base_y": glyph.position.y,
			"phase": rng.randf_range(0.0, TAU),
			"lean": rng.randf_range(-0.05, 0.05)
		})
		made += 1

func _add_water(chunk: Node3D, chunk_x: int, chunk_z: int) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var has_water := false
	for x in range(CHUNK_SIZE):
		for z in range(CHUNK_SIZE):
			var gx := chunk_x * CHUNK_SIZE + x
			var gz := chunk_z * CHUNK_SIZE + z
			if not _is_water_cell(gx, gz):
				continue
			var y := WATER_LEVEL
			_add_quad(surface,
				Vector3(x, y, z + 1),
				Vector3(x + 1, y, z + 1),
				Vector3(x + 1, y, z),
				Vector3(x, y, z),
				Color.WHITE, Vector3.UP, Vector2(gx, gz))
			has_water = true
	if has_water:
		surface.index()
		var water_mesh := surface.commit()
		var water_instance := MeshInstance3D.new()
		water_instance.name = "GlyphWater"
		water_instance.mesh = water_mesh
		water_instance.material_override = _water_material
		water_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		chunk.add_child(water_instance)
		_add_water_glyph(chunk, chunk_x, chunk_z)
		_add_water_areas(chunk, chunk_x, chunk_z)

func _add_water_glyph(chunk: Node3D, chunk_x: int, chunk_z: int) -> void:
	var mid_z := float(CHUNK_SIZE) * 0.52
	var gz := chunk_z * CHUNK_SIZE + int(mid_z)
	var gx := 4.0 + 3.2 * sin(float(gz) * 0.105)
	var local_x := gx - float(chunk_x * CHUNK_SIZE)
	if local_x < -2.5 or local_x > float(CHUNK_SIZE) + 2.5:
		return
	var glyph := Label3D.new()
	glyph.name = "WaterGlyph"
	glyph.text = "~ . ~ : ~ . ~"
	glyph.font_size = 38
	glyph.pixel_size = 0.014
	glyph.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	glyph.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glyph.modulate = Color(0.31, 0.92, 0.78, 0.96)
	glyph.outline_size = 7
	glyph.outline_modulate = Color(0.015, 0.075, 0.07, 0.98)
	glyph.position = Vector3(local_x, WATER_LEVEL + 0.07, mid_z)
	chunk.add_child(glyph)
	_water_glyphs.append({
		"node": glyph,
		"chunk": chunk,
		"base_x": glyph.position.x,
		"base_y": glyph.position.y,
		"phase": float((chunk_x * 17 + chunk_z * 23) % 13)
	})

func _add_water_areas(chunk: Node3D, chunk_x: int, chunk_z: int) -> void:
	for segment in range(2):
		var local_mid_z := float(segment) * 8.0 + 4.0
		var global_mid_z := float(chunk_z * CHUNK_SIZE) + local_mid_z
		var water_center_global_x := 4.0 + 3.2 * sin(global_mid_z * 0.105)
		var local_mid_x := water_center_global_x - float(chunk_x * CHUNK_SIZE)
		var area := Area3D.new()
		area.name = "WaterTouch_%d" % segment
		area.collision_layer = 0
		area.collision_mask = 1
		area.monitoring = true
		var collision := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(3.4, 2.4, 8.0)
		collision.shape = shape
		area.add_child(collision)
		area.position = Vector3(local_mid_x, 1.35, local_mid_z)
		area.body_entered.connect(_on_water_body_entered)
		chunk.add_child(area)

func _on_water_body_entered(body: Node3D) -> void:
	if body != _player:
		return
	_spawn_ripple(body.global_position + Vector3(0.0, 0.2, 0.0))

func _spawn_ripple(at_position: Vector3) -> void:
	var ripple := Label3D.new()
	ripple.name = "WaterContactGlyph"
	ripple.text = "~ : * : ~"
	ripple.font_size = 52
	ripple.pixel_size = 0.018
	ripple.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	ripple.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ripple.modulate = Color(0.48, 1.0, 0.82, 1.0)
	ripple.outline_size = 8
	ripple.outline_modulate = Color(0.01, 0.09, 0.055, 1.0)
	add_child(ripple)
	ripple.global_position = at_position
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(ripple, "global_position", at_position + Vector3(0.0, 1.05, 0.0), 0.85)
	tween.tween_property(ripple, "modulate:a", 0.0, 0.85)
	tween.chain().tween_callback(ripple.queue_free)

func _update_plant_glyphs() -> void:
	for entry in _grass_glyphs:
		var glyph := entry["node"] as Label3D
		if not is_instance_valid(glyph):
			continue
		var phase: float = entry["phase"]
		glyph.position.y = float(entry["base_y"]) + sin(_time * 2.0 + phase) * 0.045
		glyph.scale.x = 1.0 + sin(_time * 1.4 + phase) * 0.035
		glyph.rotation.z = float(entry["lean"]) + sin(_time * 1.2 + phase) * 0.035
	for entry in _water_glyphs:
		var glyph := entry["node"] as Label3D
		if not is_instance_valid(glyph):
			continue
		var phase: float = entry["phase"]
		glyph.position.x = float(entry["base_x"]) + sin(_time * 0.62 + phase) * 0.28
		glyph.position.y = float(entry["base_y"]) + sin(_time * 1.7 + phase) * 0.045

func _remove_glyphs_for_chunk(chunk: Node) -> void:
	for index in range(_grass_glyphs.size() - 1, -1, -1):
		if _grass_glyphs[index]["chunk"] == chunk:
			_grass_glyphs.remove_at(index)
	for index in range(_water_glyphs.size() - 1, -1, -1):
		if _water_glyphs[index]["chunk"] == chunk:
			_water_glyphs.remove_at(index)


extends Node3D

const CHUNK_SIZE: float = 48.0
const CHUNK_CELLS: int = 32
const CHUNK_RADIUS: int = 3
const TREES_PER_CHUNK: int = 5
const ROCKS_PER_CHUNK: int = 5
const GRASS_PER_CHUNK: int = 180
const TEXTURE_WORLD_SIZE: float = 6.0
const MAX_CHUNKS_PER_FRAME: int = 1

const PlayerController = preload("res://scripts/player_controller.gd")
const TouchHud = preload("res://scripts/touch_hud.gd")

var _noise: FastNoiseLite
var _world_seed: int = 631704
var _player: CharacterBody3D
var _chunks: Dictionary = {}
var _active_chunk := Vector2i(999999, 999999)
var _chunk_queue: Array[Vector2i] = []
var _queued_chunks: Dictionary = {}

var _tree_trunk_meshes: Array[ArrayMesh] = []
var _tree_leaf_meshes: Array[ArrayMesh] = []
var _bark_materials: Array[StandardMaterial3D] = []
var _leaf_materials: Array[ShaderMaterial] = []
var _rock_mesh: SphereMesh
var _rock_materials: Array[StandardMaterial3D] = []
var _grass_mesh: ArrayMesh
var _grass_material: ShaderMaterial
var _terrain_material: ShaderMaterial
var _grass_texture: Texture2D
var _path_texture: Texture2D
var _grass_normal_height: Texture2D
var _path_normal_height: Texture2D

func _ready() -> void:
	# A new seed gives each session a different landscape. Noise is sampled in global
	# coordinates, so chunk edges meet and reloaded chunks regenerate exactly.
	_world_seed = int(Time.get_ticks_usec() % 2000000000)
	_setup_noise()
	_create_atmosphere()
	_setup_vegetation_assets()
	# Hand-authored seamless pixel-art ground textures use fine, world-anchored texels. The tile
	# scale stays consistent across chunk borders while the sun can light the surface.
	_grass_texture = load("res://assets/materials/grass_pixel_tile.svg") as Texture2D
	_path_texture = load("res://assets/materials/path_pixel_tile.svg") as Texture2D
	_grass_normal_height = load("res://assets/materials/grass_normal_height.svg") as Texture2D
	_path_normal_height = load("res://assets/materials/path_normal_height.svg") as Texture2D
	# Pixel shader with hand-built stepped light response. Using unshaded mode here
	# deliberately avoids the unstable dynamic-light path associated with camera-following
	# black smears; light is computed deterministically from each terrain normal below.
	var terrain_shader := Shader.new()
	terrain_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, world_vertex_coords;
uniform sampler2D grass_texture : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D path_texture : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D grass_normal_height : filter_nearest_mipmap, repeat_enable;
uniform sampler2D path_normal_height : filter_nearest_mipmap, repeat_enable;
uniform float tile_world_size = 9.0;

varying vec3 terrain_world_position;
varying vec3 terrain_world_normal;
varying vec3 terrain_world_tangent;
varying vec3 terrain_world_binormal;

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}
float value_noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(cell);
	float b = hash21(cell + vec2(1.0, 0.0));
	float c = hash21(cell + vec2(0.0, 1.0));
	float d = hash21(cell + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void vertex() {
	// world_vertex_coords makes these inputs world-space. Pass the world normal
	// through explicitly: fragment NORMAL is view-space and must not be dotted
	// against a world-space sun direction (that mismatch can make shading follow the camera).
	terrain_world_position = VERTEX;
	terrain_world_normal = normalize(NORMAL);
	terrain_world_tangent = normalize(TANGENT);
	terrain_world_binormal = normalize(BINORMAL);
}

void fragment() {
	vec2 world_uv = terrain_world_position.xz / tile_world_size;
	vec3 grass_tint = vec3(0.92, 1.04, 0.78);
	vec3 dirt_tint = vec3(1.0, 0.91, 0.73);

	float path_center = 4.0 * sin(terrain_world_position.z * 0.022)
		+ 2.15 * sin(terrain_world_position.z * 0.056 + 1.2);
	float path_mask = 1.0 - smoothstep(1.7, 3.8, abs(terrain_world_position.x - path_center));

	vec4 grass_relief = texture(grass_normal_height, world_uv);
	vec4 path_relief = texture(path_normal_height, world_uv);
	float height_at_view = mix(grass_relief.a, path_relief.a, path_mask);

	// Very small, clamped parallax offset adds grazing-angle depth without letting
	// the texture swim around the screen. UVs remain anchored to world coordinates.
	vec3 view_world = normalize(CAMERA_POSITION_WORLD - terrain_world_position);
	float view_facing = max(abs(dot(terrain_world_normal, view_world)), 0.30);
	vec2 view_tangent = vec2(
		dot(view_world, terrain_world_tangent),
		dot(view_world, terrain_world_binormal)
	);
	vec2 parallax_offset = view_tangent * (height_at_view - 0.5) * (0.014 / view_facing);
	parallax_offset = clamp(parallax_offset, vec2(-0.008), vec2(0.008));
	vec2 surface_uv = world_uv + parallax_offset;

	vec3 grass = texture(grass_texture, surface_uv).rgb;
	vec3 dirt = texture(path_texture, surface_uv).rgb;
	vec4 grass_detail = texture(grass_normal_height, surface_uv);
	vec4 path_detail = texture(path_normal_height, surface_uv);
	vec3 tangent_normal = normalize(mix(grass_detail.rgb, path_detail.rgb, path_mask) * 2.0 - 1.0);

	// This is our own pixel-stepped lighting, not engine shadow maps; it reacts to
	// normal-map detail without reintroducing the view-dependent black smear.
	vec3 relief_normal = normalize(
		terrain_world_tangent * tangent_normal.x
		+ terrain_world_binormal * tangent_normal.y
		+ terrain_world_normal * tangent_normal.z
	);
	float ndotl = max(dot(relief_normal, normalize(vec3(-0.40, 0.86, 0.31))), 0.0);
	float light_band = 0.48
		+ 0.16 * step(0.08, ndotl)
		+ 0.17 * step(0.34, ndotl)
		+ 0.19 * step(0.68, ndotl);
	vec3 warm_grade = mix(vec3(0.78, 0.84, 0.95), vec3(1.0, 0.82, 0.60), clamp(ndotl * 0.72, 0.0, 0.65));

	float surface_variation = mix(0.88, 1.12, COLOR.g);
	float broad_patches = value_noise(terrain_world_position.xz * 0.13);
	float block_noise = hash21(floor(terrain_world_position.xz * 3.0)) - 0.5;
	float cavity = mix(0.78, 1.0, smoothstep(0.12, 0.84, height_at_view));
	vec3 base_color = mix(grass * grass_tint, dirt * dirt_tint, path_mask);
	base_color *= surface_variation * mix(0.87, 1.10, broad_patches);
	base_color += block_noise * 0.025;

	vec3 lit_color = base_color * light_band * warm_grade * cavity;
	// Chunky palette steps preserve the Minecraft-like pixel style. The floor avoids
	// near-black texture samples being mistaken for shadow artifacts.
	ALBEDO = floor(clamp(lit_color, vec3(0.10), vec3(1.0)) * 7.0 + 0.5) / 7.0;
	ROUGHNESS = 1.0;
}
"""

	_terrain_material = ShaderMaterial.new()
	_terrain_material.shader = terrain_shader
	_terrain_material.set_shader_parameter("grass_texture", _grass_texture)
	_terrain_material.set_shader_parameter("path_texture", _path_texture)
	_terrain_material.set_shader_parameter("grass_normal_height", _grass_normal_height)
	_terrain_material.set_shader_parameter("path_normal_height", _path_normal_height)
	_terrain_material.set_shader_parameter("tile_world_size", TEXTURE_WORLD_SIZE)
	_create_player()
	# Keep the ground directly under the spawn synchronous; nearby terrain streams in.
	_create_chunk(0, 0)
	_refresh_chunks(true)
	_create_hud()

func _process(_delta: float) -> void:
	if _player == null:
		return
	var player_chunk := _chunk_coords(_player.global_position)
	if player_chunk != _active_chunk:
		_refresh_chunks()
	_process_chunk_queue()

func _setup_noise() -> void:
	_noise = FastNoiseLite.new()
	_noise.seed = _world_seed
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_noise.frequency = 0.018
	_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_noise.fractal_octaves = 5
	_noise.fractal_lacunarity = 2.05
	_noise.fractal_gain = 0.48

func _create_atmosphere() -> void:
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.26, 0.29, 0.48)
	sky_material.sky_horizon_color = Color(1.0, 0.49, 0.36)
	sky_material.ground_bottom_color = Color(0.07, 0.085, 0.105)
	sky_material.ground_horizon_color = Color(0.50, 0.37, 0.34)
	sky_material.sun_angle_max = 16.0
	sky_material.use_debanding = true
	var sky := Sky.new()
	sky.sky_material = sky_material

	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_energy = 0.82
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_exposure = 1.0
	environment.glow_enabled = false
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_BG
	environment.fog_enabled = true
	environment.fog_light_color = Color(0.72, 0.48, 0.45)
	environment.fog_density = 0.0038
	environment.fog_sky_affect = 0.72
	var world_environment := WorldEnvironment.new()
	world_environment.name = "WorldEnvironment"
	world_environment.environment = environment
	add_child(world_environment)

	var sun := DirectionalLight3D.new()
	sun.name = "LateAfternoonSun"
	sun.rotation_degrees = Vector3(-43.0, -28.0, 0.0)
	sun.light_color = Color(1.0, 0.70, 0.43)
	sun.light_energy = 1.25
	# Disable shadow-map casting while the terrain renderer is stabilized. The
	# previous prototype produced enormous black streaks across the visible ground.
	sun.shadow_enabled = false
	add_child(sun)

func _setup_vegetation_assets() -> void:
	var bark_colors := [
		Color(0.20, 0.145, 0.095),
		Color(0.16, 0.14, 0.105),
		Color(0.32, 0.30, 0.245)
	]
	var leaf_colors := [
		Color(0.19, 0.285, 0.135),
		Color(0.105, 0.205, 0.135),
		Color(0.285, 0.325, 0.165)
	]
	var leaf_shader := Shader.new()
	leaf_shader.code = """
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
uniform vec4 leaf_tint : source_color = vec4(0.22, 0.30, 0.16, 1.0);
uniform float wind_strength = 0.12;
uniform float wind_speed = 0.72;
uniform float height_scale = 8.0;
void vertex() {
	float height_factor = clamp(VERTEX.y / height_scale, 0.0, 1.0);
	float phase = TIME * wind_speed + INSTANCE_CUSTOM.r * 6.28318 + VERTEX.y * 0.77 + VERTEX.x * 0.35;
	VERTEX.x += sin(phase) * wind_strength * height_factor;
	VERTEX.z += cos(phase * 0.81) * wind_strength * height_factor * 0.45;
}
void fragment() {
	ALBEDO = leaf_tint.rgb;
	ROUGHNESS = 0.96;
}
"""
	for variant in range(3):
		var bark := StandardMaterial3D.new()
		bark.albedo_color = bark_colors[variant]
		bark.roughness = 0.98
		_bark_materials.append(bark)
		var leaves := ShaderMaterial.new()
		leaves.shader = leaf_shader
		leaves.set_shader_parameter("wind_strength", 0.12)
		leaves.set_shader_parameter("wind_speed", 0.72)
		leaves.set_shader_parameter("height_scale", 8.3)
		leaves.set_shader_parameter("leaf_tint", leaf_colors[variant])
		_leaf_materials.append(leaves)
		_tree_trunk_meshes.append(_build_tree_mesh(variant, false))
		_tree_leaf_meshes.append(_build_tree_mesh(variant, true))

	_rock_mesh = SphereMesh.new()
	_rock_mesh.radius = 1.0
	_rock_mesh.height = 2.0
	_rock_mesh.radial_segments = 18
	_rock_mesh.rings = 10
	var rock_colors := [
		Color(0.31, 0.33, 0.30),
		Color(0.25, 0.275, 0.26),
		Color(0.36, 0.345, 0.30)
	]
	for color in rock_colors:
		var rock_material := StandardMaterial3D.new()
		rock_material.albedo_color = color
		rock_material.roughness = 0.98
		_rock_materials.append(rock_material)

	var grass_surface := SurfaceTool.new()
	grass_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var blade_rng := RandomNumberGenerator.new()
	blade_rng.seed = 5508
	var greens := [
		Color(0.16, 0.24, 0.12),
		Color(0.20, 0.28, 0.145),
		Color(0.25, 0.30, 0.16),
		Color(0.13, 0.21, 0.115)
	]
	for blade in range(11):
		var angle := TAU * float(blade) / 11.0 + blade_rng.randf_range(-0.28, 0.28)
		var direction := Vector3(cos(angle), 0.0, sin(angle))
		var side := Vector3(-direction.z, 0.0, direction.x) * blade_rng.randf_range(0.045, 0.075)
		var height := blade_rng.randf_range(0.28, 0.67)
		var bend := direction * blade_rng.randf_range(0.04, 0.17)
		var tint: Color = greens[blade_rng.randi_range(0, greens.size() - 1)]
		grass_surface.set_color(tint)
		grass_surface.add_vertex(-side)
		grass_surface.set_color(tint)
		grass_surface.add_vertex(Vector3(0.0, height, 0.0) + bend)
		grass_surface.set_color(tint)
		grass_surface.add_vertex(side)
	grass_surface.index()
	grass_surface.generate_normals()
	_grass_mesh = grass_surface.commit()

	var grass_shader := Shader.new()
	grass_shader.code = """
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
uniform float wind_strength = 0.14;
uniform float wind_speed = 0.95;
void vertex() {
	float height_factor = clamp(VERTEX.y / 0.72, 0.0, 1.0);
	float phase = TIME * wind_speed + INSTANCE_CUSTOM.r * 6.28318 + VERTEX.y * 1.7 + VERTEX.x * 0.8;
	VERTEX.x += sin(phase) * wind_strength * height_factor;
	VERTEX.z += cos(phase * 0.87) * wind_strength * height_factor * 0.35;
}
void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 1.0;
}
"""
	_grass_material = ShaderMaterial.new()
	_grass_material.shader = grass_shader
	_grass_material.set_shader_parameter("wind_strength", 0.14)
	_grass_material.set_shader_parameter("wind_speed", 0.95)

func _chunk_coords(world_position: Vector3) -> Vector2i:
	return Vector2i(
		floori((world_position.x + CHUNK_SIZE * 0.5) / CHUNK_SIZE),
		floori((world_position.z + CHUNK_SIZE * 0.5) / CHUNK_SIZE)
	)

func _refresh_chunks(force: bool = false) -> void:
	var center := _chunk_coords(_player.global_position)
	if not force and center == _active_chunk:
		return
	_active_chunk = center
	var wanted: Dictionary = {}
	var candidates: Array[Vector2i] = []
	for z_index in range(center.y - CHUNK_RADIUS, center.y + CHUNK_RADIUS + 1):
		for x_index in range(center.x - CHUNK_RADIUS, center.x + CHUNK_RADIUS + 1):
			var key := Vector2i(x_index, z_index)
			wanted[key] = true
			if not _chunks.has(key):
				candidates.append(key)

	# Release chunks outside the active radius immediately. Chunk construction is
	# queued, nearest first, rather than generating seven full meshes in one frame.
	for key in _chunks.keys():
		if not wanted.has(key):
			var stale_chunk: Node3D = _chunks[key]
			_chunks.erase(key)
			stale_chunk.queue_free()

	candidates.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return (a - center).length_squared() < (b - center).length_squared()
	)
	_chunk_queue.clear()
	_queued_chunks.clear()
	for key in candidates:
		_chunk_queue.append(key)
		_queued_chunks[key] = true

func _process_chunk_queue() -> void:
	var created := 0
	while created < MAX_CHUNKS_PER_FRAME and not _chunk_queue.is_empty():
		var key: Vector2i = _chunk_queue.pop_front()
		_chunk_queue.erase(key)
		if not _queued_chunks.has(key):
			continue
		_queued_chunks.erase(key)
		if _chunks.has(key):
			continue
		# A player might have moved while this chunk waited in the queue.
		if absi(key.x - _active_chunk.x) > CHUNK_RADIUS or absi(key.y - _active_chunk.y) > CHUNK_RADIUS:
			continue
		_create_chunk(key.x, key.y)
		created += 1

func _create_chunk(chunk_x: int, chunk_z: int) -> void:
	var chunk := Node3D.new()
	chunk.name = "Chunk_%d_%d" % [chunk_x, chunk_z]
	chunk.position = Vector3(float(chunk_x) * CHUNK_SIZE, 0.0, float(chunk_z) * CHUNK_SIZE)
	add_child(chunk)
	_chunks[Vector2i(chunk_x, chunk_z)] = chunk
	_create_terrain_chunk(chunk, chunk_x, chunk_z)
	var tree_positions := _create_trees_for_chunk(chunk, chunk_x, chunk_z)
	var rock_positions := _create_rocks_for_chunk(chunk, chunk_x, chunk_z, tree_positions)
	_create_grass_for_chunk(chunk, chunk_x, chunk_z, tree_positions, rock_positions)

func _create_terrain_chunk(chunk: Node3D, chunk_x: int, chunk_z: int) -> void:
	var step := CHUNK_SIZE / float(CHUNK_CELLS)
	var sample_count := CHUNK_CELLS + 1
	var half := CHUNK_SIZE * 0.5
	var heights := PackedFloat32Array()
	heights.resize(sample_count * sample_count)
	var colors := PackedColorArray()
	colors.resize(sample_count * sample_count)
	var normals := PackedVector3Array()
	normals.resize(sample_count * sample_count)

	for z_sample in range(sample_count):
		for x_sample in range(sample_count):
			var local_x := -half + float(x_sample) * step
			var local_z := -half + float(z_sample) * step
			var world_x := float(chunk_x) * CHUNK_SIZE + local_x
			var world_z := float(chunk_z) * CHUNK_SIZE + local_z
			var sample_index := z_sample * sample_count + x_sample
			heights[sample_index] = _terrain_height(world_x, world_z)
			colors[sample_index] = _terrain_color(world_x, world_z)

	# Sample a one-vertex border once so all normals reuse cached heights. This
	# makes one chunk much cheaper to create than calling the noise stack per vertex.
	var border_count := sample_count + 2
	var border_heights := PackedFloat32Array()
	border_heights.resize(border_count * border_count)
	for z_sample in range(border_count):
		for x_sample in range(border_count):
			var local_x := -half + float(x_sample - 1) * step
			var local_z := -half + float(z_sample - 1) * step
			var world_x := float(chunk_x) * CHUNK_SIZE + local_x
			var world_z := float(chunk_z) * CHUNK_SIZE + local_z
			border_heights[z_sample * border_count + x_sample] = _terrain_height(world_x, world_z)
	for z_sample in range(sample_count):
		for x_sample in range(sample_count):
			var center := (z_sample + 1) * border_count + x_sample + 1
			var left_height := border_heights[center - 1]
			var right_height := border_heights[center + 1]
			var back_height := border_heights[center - border_count]
			var front_height := border_heights[center + border_count]
			normals[z_sample * sample_count + x_sample] = Vector3(
				left_height - right_height,
				2.0 * step,
				back_height - front_height
			).normalized()

	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for z_index in range(CHUNK_CELLS):
		for x_index in range(CHUNK_CELLS):
			var x0 := -half + float(x_index) * step
			var x1 := x0 + step
			var z0 := -half + float(z_index) * step
			var z1 := z0 + step
			var wx0 := float(chunk_x) * CHUNK_SIZE + x0
			var wx1 := float(chunk_x) * CHUNK_SIZE + x1
			var wz0 := float(chunk_z) * CHUNK_SIZE + z0
			var wz1 := float(chunk_z) * CHUNK_SIZE + z1
			var a := Vector3(x0, heights[z_index * sample_count + x_index], z0)
			var b := Vector3(x1, heights[z_index * sample_count + x_index + 1], z0)
			var c := Vector3(x0, heights[(z_index + 1) * sample_count + x_index], z1)
			var d := Vector3(x1, heights[(z_index + 1) * sample_count + x_index + 1], z1)
			_add_terrain_vertex(surface, a, colors[z_index * sample_count + x_index], normals[z_index * sample_count + x_index], Vector2(wx0, wz0) / TEXTURE_WORLD_SIZE)
			_add_terrain_vertex(surface, c, colors[(z_index + 1) * sample_count + x_index], normals[(z_index + 1) * sample_count + x_index], Vector2(wx0, wz1) / TEXTURE_WORLD_SIZE)
			_add_terrain_vertex(surface, b, colors[z_index * sample_count + x_index + 1], normals[z_index * sample_count + x_index + 1], Vector2(wx1, wz0) / TEXTURE_WORLD_SIZE)
			_add_terrain_vertex(surface, b, colors[z_index * sample_count + x_index + 1], normals[z_index * sample_count + x_index + 1], Vector2(wx1, wz0) / TEXTURE_WORLD_SIZE)
			_add_terrain_vertex(surface, c, colors[(z_index + 1) * sample_count + x_index], normals[(z_index + 1) * sample_count + x_index], Vector2(wx0, wz1) / TEXTURE_WORLD_SIZE)
			_add_terrain_vertex(surface, d, colors[(z_index + 1) * sample_count + x_index + 1], normals[(z_index + 1) * sample_count + x_index + 1], Vector2(wx1, wz1) / TEXTURE_WORLD_SIZE)
	surface.index()
	surface.generate_tangents()
	var terrain_mesh := surface.commit()

	var terrain_instance := MeshInstance3D.new()
	terrain_instance.name = "Terrain"
	terrain_instance.mesh = terrain_mesh
	terrain_instance.material_override = _terrain_material
	terrain_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	terrain_instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	chunk.add_child(terrain_instance)

	var body := StaticBody3D.new()
	body.name = "TerrainCollision"
	body.collision_layer = 1
	body.collision_mask = 1
	var collider := CollisionShape3D.new()
	collider.name = "TerrainShape"
	var heightmap := HeightMapShape3D.new()
	heightmap.map_width = sample_count
	heightmap.map_depth = sample_count
	heightmap.map_data = heights
	collider.shape = heightmap
	collider.scale = Vector3(step, 1.0, step)
	body.add_child(collider)
	chunk.add_child(body)

func _add_terrain_vertex(surface: SurfaceTool, point: Vector3, color: Color, normal: Vector3, uv: Vector2) -> void:
	surface.set_color(color)
	surface.set_normal(normal)
	surface.set_uv(uv)
	surface.add_vertex(point)

func _terrain_normal(x: float, z: float, epsilon: float) -> Vector3:
	var left_height := _terrain_height(x - epsilon, z)
	var right_height := _terrain_height(x + epsilon, z)
	var back_height := _terrain_height(x, z - epsilon)
	var front_height := _terrain_height(x, z + epsilon)
	return Vector3(left_height - right_height, 2.0 * epsilon, back_height - front_height).normalized()

func _terrain_height(x: float, z: float) -> float:
	var broad := _noise.get_noise_2d(x, z)
	var detail := _noise.get_noise_2d(x * 2.9 + 21.0, z * 2.9 - 17.0)
	var low_ridge := _noise.get_noise_2d(x * 0.42 - 40.0, z * 0.42 + 13.0)
	return broad * 4.15 + detail * 0.48 + low_ridge * 0.95


func _rendered_ground_height(world_x: float, world_z: float) -> float:
	# Match the visible mesh's exact diagonal split, not just the analytic noise
	# height. This keeps small props planted on the actual interpolated surface.
	var chunk_x := floori((world_x + CHUNK_SIZE * 0.5) / CHUNK_SIZE)
	var chunk_z := floori((world_z + CHUNK_SIZE * 0.5) / CHUNK_SIZE)
	var local_x := world_x - float(chunk_x) * CHUNK_SIZE
	var local_z := world_z - float(chunk_z) * CHUNK_SIZE
	var step := CHUNK_SIZE / float(CHUNK_CELLS)
	var grid_x := clampf((local_x + CHUNK_SIZE * 0.5) / step, 0.0, float(CHUNK_CELLS))
	var grid_z := clampf((local_z + CHUNK_SIZE * 0.5) / step, 0.0, float(CHUNK_CELLS))
	var cell_x := mini(floori(grid_x), CHUNK_CELLS - 1)
	var cell_z := mini(floori(grid_z), CHUNK_CELLS - 1)
	var tx := clampf(grid_x - float(cell_x), 0.0, 1.0)
	var tz := clampf(grid_z - float(cell_z), 0.0, 1.0)
	var x0 := float(chunk_x) * CHUNK_SIZE - CHUNK_SIZE * 0.5 + float(cell_x) * step
	var x1 := x0 + step
	var z0 := float(chunk_z) * CHUNK_SIZE - CHUNK_SIZE * 0.5 + float(cell_z) * step
	var z1 := z0 + step
	var ha := _terrain_height(x0, z0)
	var hb := _terrain_height(x1, z0)
	var hc := _terrain_height(x0, z1)
	var hd := _terrain_height(x1, z1)
	if tx + tz <= 1.0:
		return ha * (1.0 - tx - tz) + hb * tx + hc * tz
	return hb * (1.0 - tz) + hc * (1.0 - tx) + hd * (tx + tz - 1.0)

func _path_x(z: float) -> float:
	return 4.0 * sin(z * 0.022) + 2.15 * sin(z * 0.056 + 1.2)

func _terrain_color(x: float, z: float) -> Color:
	var variation := (_noise.get_noise_2d(x * 1.65 + 42.0, z * 1.65 - 18.0) + 1.0) * 0.5
	var path_amount := 1.0 - smoothstep(1.7, 3.8, abs(x - _path_x(z)))
	# Red is the smooth path mask; green adds subtle deterministic surface variation.
	return Color(path_amount, variation, 0.0, 1.0)

func _seed_for_chunk(chunk_x: int, chunk_z: int, stream_id: int) -> int:
	var mixed := _world_seed + chunk_x * 73856093 + chunk_z * 19349663 + stream_id * 83492791
	return int(abs(mixed % 2147483647)) + 1

func _create_trees_for_chunk(chunk: Node3D, chunk_x: int, chunk_z: int) -> Array[Vector2]:
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed_for_chunk(chunk_x, chunk_z, 11)
	var by_variant: Array = [[], [], []]
	var positions: Array[Vector2] = []
	var attempts := 0
	while positions.size() < TREES_PER_CHUNK and attempts < TREES_PER_CHUNK * 50:
		attempts += 1
		var local_x := rng.randf_range(-CHUNK_SIZE * 0.5 + 3.0, CHUNK_SIZE * 0.5 - 3.0)
		var local_z := rng.randf_range(-CHUNK_SIZE * 0.5 + 3.0, CHUNK_SIZE * 0.5 - 3.0)
		var world_x := float(chunk_x) * CHUNK_SIZE + local_x
		var world_z := float(chunk_z) * CHUNK_SIZE + local_z
		var local_position := Vector2(local_x, local_z)
		if Vector2(world_x, world_z).length() < 13.0:
			continue
		if abs(world_x - _path_x(world_z)) < 5.0:
			continue
		if _too_close_to_points(local_position, positions, 4.2):
			continue
		var variant := rng.randi_range(0, 2)
		by_variant[variant].append({
			"position": Vector3(local_x, _rendered_ground_height(world_x, world_z), local_z),
			"scale": rng.randf_range(0.78, 1.22),
			"angle": rng.randf_range(0.0, TAU),
			"phase": rng.randf()
		})
		positions.append(local_position)

	for variant in range(3):
		var placements: Array = by_variant[variant]
		if placements.is_empty():
			continue
		var trunk_instances := MultiMesh.new()
		trunk_instances.transform_format = MultiMesh.TRANSFORM_3D
		trunk_instances.mesh = _tree_trunk_meshes[variant]
		trunk_instances.instance_count = placements.size()
		var leaf_instances := MultiMesh.new()
		leaf_instances.transform_format = MultiMesh.TRANSFORM_3D
		leaf_instances.use_custom_data = true
		leaf_instances.mesh = _tree_leaf_meshes[variant]
		leaf_instances.instance_count = placements.size()
		for i in range(placements.size()):
			var entry: Dictionary = placements[i]
			var basis := Basis(Vector3.UP, float(entry["angle"])).scaled(Vector3.ONE * float(entry["scale"]))
			var transform := Transform3D(basis, entry["position"])
			trunk_instances.set_instance_transform(i, transform)
			leaf_instances.set_instance_transform(i, transform)
			leaf_instances.set_instance_custom_data(i, Color(float(entry["phase"]), 0.0, 0.0, 1.0))
		var trunks := MultiMeshInstance3D.new()
		trunks.name = "TreeTrunks_%d" % variant
		trunks.multimesh = trunk_instances
		trunks.material_override = _bark_materials[variant]
		trunks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		chunk.add_child(trunks)
		var canopy := MultiMeshInstance3D.new()
		canopy.name = "TreeCanopies_%d" % variant
		canopy.multimesh = leaf_instances
		canopy.material_override = _leaf_materials[variant]
		canopy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		chunk.add_child(canopy)
	return positions

func _create_rocks_for_chunk(chunk: Node3D, chunk_x: int, chunk_z: int, tree_positions: Array[Vector2]) -> Array[Vector2]:
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed_for_chunk(chunk_x, chunk_z, 23)
	var by_variant: Array = [[], [], []]
	var positions: Array[Vector2] = []
	var attempts := 0
	while positions.size() < ROCKS_PER_CHUNK and attempts < ROCKS_PER_CHUNK * 60:
		attempts += 1
		var local_x := rng.randf_range(-CHUNK_SIZE * 0.5 + 2.0, CHUNK_SIZE * 0.5 - 2.0)
		var local_z := rng.randf_range(-CHUNK_SIZE * 0.5 + 2.0, CHUNK_SIZE * 0.5 - 2.0)
		var world_x := float(chunk_x) * CHUNK_SIZE + local_x
		var world_z := float(chunk_z) * CHUNK_SIZE + local_z
		var local_position := Vector2(local_x, local_z)
		if Vector2(world_x, world_z).length() < 9.0:
			continue
		var path_distance := absf(world_x - _path_x(world_z))
		if path_distance < 1.8:
			continue
		if _too_close_to_points(local_position, tree_positions, 2.0):
			continue
		if _too_close_to_points(local_position, positions, 1.6):
			continue
		var variant := rng.randi_range(0, 2)
		var sx := rng.randf_range(0.35, 1.05)
		var sy := rng.randf_range(0.22, 0.66)
		var sz := rng.randf_range(0.32, 0.95)
		by_variant[variant].append({
			"position": Vector3(local_x, _rendered_ground_height(world_x, world_z) + sy * 0.88, local_z),
			"scale": Vector3(sx, sy, sz),
			"angle": rng.randf_range(0.0, TAU)
		})
		positions.append(local_position)
	for variant in range(3):
		var placements: Array = by_variant[variant]
		if placements.is_empty():
			continue
		var instances := MultiMesh.new()
		instances.transform_format = MultiMesh.TRANSFORM_3D
		instances.mesh = _rock_mesh
		instances.instance_count = placements.size()
		for i in range(placements.size()):
			var entry: Dictionary = placements[i]
			var basis := Basis(Vector3.UP, float(entry["angle"])).scaled(entry["scale"])
			instances.set_instance_transform(i, Transform3D(basis, entry["position"]))
		var rock_group := MultiMeshInstance3D.new()
		rock_group.name = "ExposedStone_%d" % variant
		rock_group.multimesh = instances
		rock_group.material_override = _rock_materials[variant]
		rock_group.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		chunk.add_child(rock_group)
	return positions

func _create_grass_for_chunk(chunk: Node3D, chunk_x: int, chunk_z: int, tree_positions: Array[Vector2], rock_positions: Array[Vector2]) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed_for_chunk(chunk_x, chunk_z, 37)
	var placements: Array[Dictionary] = []
	var attempts := 0
	while placements.size() < GRASS_PER_CHUNK and attempts < GRASS_PER_CHUNK * 12:
		attempts += 1
		var local_x := rng.randf_range(-CHUNK_SIZE * 0.5 + 1.0, CHUNK_SIZE * 0.5 - 1.0)
		var local_z := rng.randf_range(-CHUNK_SIZE * 0.5 + 1.0, CHUNK_SIZE * 0.5 - 1.0)
		var world_x := float(chunk_x) * CHUNK_SIZE + local_x
		var world_z := float(chunk_z) * CHUNK_SIZE + local_z
		var local_position := Vector2(local_x, local_z)
		if Vector2(world_x, world_z).length() < 10.0:
			continue
		if absf(world_x - _path_x(world_z)) < 3.1:
			continue
		if _too_close_to_points(local_position, tree_positions, 2.3):
			continue
		if _too_close_to_points(local_position, rock_positions, 1.0):
			continue
		placements.append({
			"position": Vector3(local_x, _rendered_ground_height(world_x, world_z), local_z),
			"scale": rng.randf_range(0.78, 1.22),
			"angle": rng.randf_range(0.0, TAU),
			"phase": rng.randf()
		})
	if placements.is_empty():
		return
	var instances := MultiMesh.new()
	instances.transform_format = MultiMesh.TRANSFORM_3D
	instances.use_custom_data = true
	instances.mesh = _grass_mesh
	instances.instance_count = placements.size()
	for i in range(placements.size()):
		var entry: Dictionary = placements[i]
		var basis := Basis(Vector3.UP, float(entry["angle"])).scaled(Vector3.ONE * float(entry["scale"]))
		instances.set_instance_transform(i, Transform3D(basis, entry["position"]))
		instances.set_instance_custom_data(i, Color(float(entry["phase"]), 0.0, 0.0, 1.0))
	var grass_group := MultiMeshInstance3D.new()
	grass_group.name = "WindGrass"
	grass_group.multimesh = instances
	grass_group.material_override = _grass_material
	grass_group.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	chunk.add_child(grass_group)

func _create_player() -> void:
	_player = CharacterBody3D.new()
	_player.name = "Player"
	_player.set_script(PlayerController)
	var collision := CollisionShape3D.new()
	collision.name = "BodyCollision"
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.34
	capsule.height = 1.8
	collision.shape = capsule
	collision.position = Vector3(0.0, 0.9, 0.0)
	_player.add_child(collision)
	var camera_pivot := Node3D.new()
	camera_pivot.name = "CameraPivot"
	camera_pivot.position = Vector3(0.0, 1.61, 0.0)
	_player.add_child(camera_pivot)
	var camera := Camera3D.new()
	camera.name = "Camera3D"
	camera.current = true
	camera.fov = 76.0
	camera.near = 0.08
	camera.far = 220.0
	camera_pivot.add_child(camera)
	var spawn_z := 0.0
	var spawn_x := _path_x(spawn_z)
	_player.position = Vector3(spawn_x, _terrain_height(spawn_x, spawn_z) + 2.0, spawn_z)
	add_child(_player)

func _create_hud() -> void:
	var layer := CanvasLayer.new()
	layer.name = "HUDLayer"
	add_child(layer)
	var hud := TouchHud.new()
	hud.name = "TouchHUD"
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(hud)
	hud.movement_changed.connect(_player.set_movement_input)
	hud.look_changed.connect(_player.add_look_delta)
	hud.jump_pressed.connect(_player.request_jump)
	hud.sprint_toggled.connect(_player.set_sprinting)

func _too_close_to_points(position_2d: Vector2, points: Array[Vector2], minimum_distance: float) -> bool:
	for point in points:
		if position_2d.distance_to(point) < minimum_distance:
			return true
	return false


func _build_tree_mesh(variant: int, foliage: bool) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	if not foliage:
		if variant == 0:
			_append_tapered_segment(surface, Vector3.ZERO, Vector3(0.10, 2.4, 0.0), 0.34, 0.25, 10)
			_append_tapered_segment(surface, Vector3(0.10, 2.4, 0.0), Vector3(-0.12, 4.55, 0.08), 0.25, 0.15, 9)
			_append_tapered_segment(surface, Vector3(-0.12, 4.55, 0.08), Vector3(-0.35, 6.35, 0.05), 0.15, 0.045, 8)
			_append_tapered_segment(surface, Vector3(0.02, 3.25, 0.0), Vector3(-1.35, 4.7, 0.12), 0.15, 0.055, 7)
			_append_tapered_segment(surface, Vector3(0.02, 3.25, 0.0), Vector3(1.25, 4.6, -0.14), 0.14, 0.05, 7)
			_append_tapered_segment(surface, Vector3(-0.08, 4.55, 0.05), Vector3(-0.78, 5.85, 0.7), 0.10, 0.035, 7)
			_append_tapered_segment(surface, Vector3(-0.08, 4.55, 0.05), Vector3(0.65, 5.7, -0.72), 0.095, 0.03, 7)
			_append_tapered_segment(surface, Vector3(0.0, 1.1, 0.0), Vector3(-0.72, 0.08, 0.35), 0.17, 0.025, 7)
			_append_tapered_segment(surface, Vector3(0.0, 0.85, 0.0), Vector3(0.65, 0.07, -0.48), 0.15, 0.025, 7)
		elif variant == 1:
			_append_tapered_segment(surface, Vector3.ZERO, Vector3(0.0, 8.2, 0.0), 0.24, 0.035, 10)
			var directions := [Vector3(1, 0, 0), Vector3(-0.5, 0, 0.86), Vector3(-0.55, 0, -0.82), Vector3(0.25, 0, -0.96)]
			for tier in range(6):
				var y := 1.15 + float(tier) * 1.05
				var reach := 1.25 - float(tier) * 0.15
				for direction in directions:
					_append_tapered_segment(surface, Vector3(0.0, y, 0.0), Vector3(direction.x * reach, y + 0.6, direction.z * reach), 0.075 - float(tier) * 0.007, 0.018, 6)
		else:
			_append_tapered_segment(surface, Vector3.ZERO, Vector3(0.20, 3.0, 0.0), 0.26, 0.20, 9)
			_append_tapered_segment(surface, Vector3(0.20, 3.0, 0.0), Vector3(0.46, 5.9, -0.12), 0.20, 0.075, 8)
			_append_tapered_segment(surface, Vector3(0.22, 2.8, 0.0), Vector3(-0.85, 4.0, 0.12), 0.12, 0.035, 7)
			_append_tapered_segment(surface, Vector3(0.35, 4.0, -0.05), Vector3(1.2, 5.05, 0.2), 0.09, 0.025, 7)
			_append_tapered_segment(surface, Vector3(0.40, 4.8, -0.1), Vector3(-0.45, 6.1, -0.5), 0.075, 0.02, 7)
	else:
		if variant == 0:
			_append_ellipsoid(surface, Vector3(-0.15, 6.1, 0.0), Vector3(1.65, 1.45, 1.48))
			_append_ellipsoid(surface, Vector3(-1.0, 5.7, 0.05), Vector3(1.05, 1.05, 1.12))
			_append_ellipsoid(surface, Vector3(0.95, 5.85, 0.05), Vector3(1.12, 1.12, 1.0))
			_append_ellipsoid(surface, Vector3(0.10, 5.8, 0.95), Vector3(1.05, 1.03, 0.95))
			_append_ellipsoid(surface, Vector3(-0.1, 5.8, -0.9), Vector3(1.08, 1.04, 0.9))
			_append_ellipsoid(surface, Vector3(-0.15, 6.85, 0.05), Vector3(0.98, 0.95, 0.95))
		elif variant == 1:
			for tier in range(6):
				var base_y := 1.25 + float(tier) * 1.05
				var height := 2.0 if tier < 4 else 1.65
				var radius := 1.35 - float(tier) * 0.17
				_append_tapered_segment(surface, Vector3(0.0, base_y, 0.0), Vector3(0.0, base_y + height, 0.0), radius, 0.015, 14)
		else:
			_append_ellipsoid(surface, Vector3(0.05, 5.75, 0.0), Vector3(1.05, 1.55, 1.0))
			_append_ellipsoid(surface, Vector3(-0.68, 5.25, 0.1), Vector3(0.78, 0.95, 0.82))
			_append_ellipsoid(surface, Vector3(0.72, 5.2, -0.1), Vector3(0.82, 1.0, 0.8))
			_append_ellipsoid(surface, Vector3(0.08, 6.8, 0.1), Vector3(0.68, 0.95, 0.7))
	surface.index()
	surface.generate_normals()
	return surface.commit()

func _append_tapered_segment(surface: SurfaceTool, start: Vector3, finish: Vector3, start_radius: float, end_radius: float, sides: int) -> void:
	var axis := (finish - start).normalized()
	var reference := Vector3.UP
	if absf(axis.dot(reference)) > 0.94:
		reference = Vector3.FORWARD
	var side_a := axis.cross(reference).normalized()
	var side_b := axis.cross(side_a).normalized()
	for side in range(sides):
		var angle0 := TAU * float(side) / float(sides)
		var angle1 := TAU * float(side + 1) / float(sides)
		var radial0 := side_a * cos(angle0) + side_b * sin(angle0)
		var radial1 := side_a * cos(angle1) + side_b * sin(angle1)
		var a0 := start + radial0 * start_radius
		var a1 := start + radial1 * start_radius
		var b0 := finish + radial0 * end_radius
		var b1 := finish + radial1 * end_radius
		surface.add_vertex(a0)
		surface.add_vertex(a1)
		surface.add_vertex(b1)
		surface.add_vertex(a0)
		surface.add_vertex(b1)
		surface.add_vertex(b0)

func _append_ellipsoid(surface: SurfaceTool, center: Vector3, radii: Vector3) -> void:
	var rings := 9
	var segments := 14
	for ring in range(rings):
		var theta0 := PI * float(ring) / float(rings)
		var theta1 := PI * float(ring + 1) / float(rings)
		for segment in range(segments):
			var phi0 := TAU * float(segment) / float(segments)
			var phi1 := TAU * float(segment + 1) / float(segments)
			var p00 := _ellipsoid_point(center, radii, theta0, phi0)
			var p01 := _ellipsoid_point(center, radii, theta0, phi1)
			var p10 := _ellipsoid_point(center, radii, theta1, phi0)
			var p11 := _ellipsoid_point(center, radii, theta1, phi1)
			surface.add_vertex(p00)
			surface.add_vertex(p10)
			surface.add_vertex(p01)
			surface.add_vertex(p01)
			surface.add_vertex(p10)
			surface.add_vertex(p11)

func _ellipsoid_point(center: Vector3, radii: Vector3, theta: float, phi: float) -> Vector3:
	return center + Vector3(
		cos(phi) * sin(theta) * radii.x,
		cos(theta) * radii.y,
		sin(phi) * sin(theta) * radii.z
	)

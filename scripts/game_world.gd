extends Node3D

const CHUNK_SIZE: float = 48.0
const CHUNK_CELLS: int = 32
const CHUNK_RADIUS: int = 1
const TREES_PER_CHUNK: int = 20
const ROCKS_PER_CHUNK: int = 7
const GRASS_PER_CHUNK: int = 72
const TEXTURE_WORLD_SIZE: float = 3.6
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

var _tree_model_parts: Array = []
var _far_tree_model_parts: Array = []
var _grass_model_variants: Array = []
var _rock_model_variants: Array = []
var _terrain_material: ShaderMaterial
var _grass_texture: Texture2D
var _path_texture: Texture2D
var _last_lod_position: Vector3 = Vector3(1.0e20, 1.0e20, 1.0e20)

const TREE_DETAIL_DISTANCE: float = 42.0
const TREE_PROXY_DISTANCE: float = 42.0
const TREE_PROXY_MAX_DISTANCE: float = 122.0

func _ready() -> void:
	# A new seed gives each session a different landscape. Noise is sampled in global
	# coordinates, so chunk edges meet and reloaded chunks regenerate exactly.
	_world_seed = int(Time.get_ticks_usec() % 2000000000)
	_setup_noise()
	_create_atmosphere()
	_setup_surface_material()
	_setup_vegetation_assets()
	_create_player()
	# Keep the ground directly under the spawn synchronous; nearby terrain streams in.
	_create_chunk(0, 0)
	_refresh_chunks(true)
	_update_tree_lod(true)
	_create_hud()

func _process(_delta: float) -> void:
	if _player == null:
		return
	var player_chunk := _chunk_coords(_player.global_position)
	if player_chunk != _active_chunk:
		_refresh_chunks()
	_process_chunk_queue()
	_update_tree_lod()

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
	sky_material.sky_top_color = Color(0.34, 0.48, 0.62)
	sky_material.sky_horizon_color = Color(0.78, 0.82, 0.76)
	sky_material.ground_bottom_color = Color(0.095, 0.125, 0.10)
	sky_material.ground_horizon_color = Color(0.34, 0.40, 0.32)
	sky_material.sun_angle_max = 16.0
	sky_material.use_debanding = true
	var sky := Sky.new()
	sky.sky_material = sky_material

	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_energy = 1.08
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_exposure = 1.0
	environment.glow_enabled = false
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_BG
	environment.fog_enabled = true
	environment.fog_light_color = Color(0.45, 0.53, 0.43)
	environment.fog_density = 0.0032
	environment.fog_sky_affect = 0.72
	var world_environment := WorldEnvironment.new()
	world_environment.name = "WorldEnvironment"
	world_environment.environment = environment
	add_child(world_environment)

	var sun := DirectionalLight3D.new()
	sun.name = "LateAfternoonSun"
	sun.rotation_degrees = Vector3(-43.0, -28.0, 0.0)
	sun.light_color = Color(1.0, 0.91, 0.77)
	sun.light_energy = 1.28
	# Short-distance orthogonal shadows add shade beneath canopies. Keep blur near default.
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 56.0
	sun.directional_shadow_fade_start = 0.72
	sun.directional_shadow_pancake_size = 5.0
	sun.shadow_bias = 0.12
	sun.shadow_normal_bias = 2.0
	sun.shadow_opacity = 0.72
	add_child(sun)

func _setup_surface_material() -> void:
	_grass_texture = load("res://assets/online/leafy_grass_diff_1k.jpg") as Texture2D
	_path_texture = load("res://assets/online/dirt_diff_1k.jpg") as Texture2D
	if _grass_texture == null or _path_texture == null:
		push_error("Ground colour maps are missing. Run tools/fetch_cc0_assets.sh before importing the project.")
		return

	# Diagnostic material: only two colour texture reads. Normal maps are removed because
	# the persistent black speckle survived earlier lighting fixes.
	var terrain_shader := Shader.new()
	terrain_shader.code = """
shader_type spatial;
render_mode cull_disabled, world_vertex_coords;
uniform sampler2D grass_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D path_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform float tile_world_size = 3.6;
varying vec3 terrain_world_position;
void vertex() { terrain_world_position = VERTEX; }
void fragment() {
	vec2 world_uv = terrain_world_position.xz / tile_world_size;
	float path_center = 4.0 * sin(terrain_world_position.z * 0.022)
		+ 2.15 * sin(terrain_world_position.z * 0.056 + 1.2);
	float path_distance = abs(terrain_world_position.x - path_center);
	float path_mask = 1.0 - smoothstep(2.05, 3.10, path_distance);
	vec3 grass_color = texture(grass_texture, world_uv).rgb;
	vec3 dirt_color = texture(path_texture, world_uv).rgb;
	ALBEDO = mix(grass_color * vec3(1.04, 1.06, 1.00), dirt_color * vec3(1.18, 1.12, 1.04), path_mask);
	ROUGHNESS = 0.94;
}
"""
	_terrain_material = ShaderMaterial.new()
	_terrain_material.shader = terrain_shader
	_terrain_material.set_shader_parameter("grass_texture", _grass_texture)
	_terrain_material.set_shader_parameter("path_texture", _path_texture)
	_terrain_material.set_shader_parameter("tile_world_size", TEXTURE_WORLD_SIZE)

func _load_model_parts(path: String) -> Array[Dictionary]:
	var packed_scene := load(path) as PackedScene
	if packed_scene == null:
		push_error("Unable to load external CC0 model: " + path)
		return []
	var model_root: Node = packed_scene.instantiate()
	var parts: Array[Dictionary] = []
	_collect_model_parts(model_root, Transform3D.IDENTITY, parts)
	model_root.free()
	if parts.is_empty():
		push_error("External CC0 model contains no mesh instances: " + path)
	return parts

func _collect_model_parts(node: Node, parent_transform: Transform3D, parts: Array[Dictionary]) -> void:
	var accumulated_transform := parent_transform
	if node is Node3D:
		accumulated_transform = parent_transform * (node as Node3D).transform
	if node is MeshInstance3D:
		var mesh_node := node as MeshInstance3D
		if mesh_node.mesh != null:
			parts.append({
				"mesh": mesh_node.mesh,
				"transform": accumulated_transform,
				"material_override": mesh_node.material_override
			})
	for child in node.get_children():
		_collect_model_parts(child, accumulated_transform, parts)

func _setup_vegetation_assets() -> void:
	_tree_model_parts.clear()
	_tree_model_parts.append(_load_model_parts("res://assets/models/oak-detailed.glb"))
	_tree_model_parts.append(_load_model_parts("res://assets/models/linden-detailed.glb"))
	_tree_model_parts.append(_load_model_parts("res://assets/models/maple-detailed.glb"))
	_tree_model_parts.append(_load_model_parts("res://assets/models/conifer-detailed.glb"))

	_far_tree_model_parts.clear()
	_far_tree_model_parts.append(_load_model_parts("res://assets/models/oak-light.glb"))
	_far_tree_model_parts.append(_load_model_parts("res://assets/models/linden-light.glb"))
	_far_tree_model_parts.append(_load_model_parts("res://assets/models/maple-light.glb"))
	_far_tree_model_parts.append(_load_model_parts("res://assets/models/conifer-light.glb"))

	_grass_model_variants.clear()
	_grass_model_variants.append(_load_model_parts("res://assets/models/polyhaven-fern-02.glb"))
	_grass_model_variants.append(_load_model_parts("res://assets/models/grass-tuft-short.glb"))
	_grass_model_variants.append(_load_model_parts("res://assets/models/grass-tuft-medium.glb"))
	_grass_model_variants.append(_load_model_parts("res://assets/models/ornamental-grass-clump.glb"))

	_rock_model_variants.clear()
	_rock_model_variants.append(_load_model_parts("res://assets/models/irregular-boulder.glb"))
	_rock_model_variants.append(_load_model_parts("res://assets/models/rock-cluster.glb"))
	_rock_model_variants.append(_load_model_parts("res://assets/models/weathered-sandstone-boulder.glb"))
	_rock_model_variants.append(_load_model_parts("res://assets/models/layered-limestone-outcrop.glb"))
	_rock_model_variants.append(_load_model_parts("res://assets/models/basalt-column-cluster.glb"))

func _create_asset_multimeshes(
	chunk: Node3D,
	parts: Array[Dictionary],
	placements: Array,
	group_name: String,
	visibility_begin: float = 0.0,
	visibility_end: float = 0.0
) -> void:
	if parts.is_empty() or placements.is_empty():
		return
	var part_index := 0
	for part in parts:
		var source_mesh := part.get("mesh") as Mesh
		if source_mesh == null:
			part_index += 1
			continue
		var instances := MultiMesh.new()
		instances.transform_format = MultiMesh.TRANSFORM_3D
		instances.mesh = source_mesh
		instances.instance_count = placements.size()
		for i in range(placements.size()):
			var entry: Dictionary = placements[i]
			var raw_scale: Variant = entry.get("scale", 1.0)
			var scale_vector: Vector3 = raw_scale if raw_scale is Vector3 else Vector3.ONE * float(raw_scale)
			var base_basis := Basis(Vector3.UP, float(entry.get("angle", 0.0))).scaled(scale_vector)
			var placement_transform := Transform3D(base_basis, entry["position"])
			var part_transform: Transform3D = part["transform"]
			instances.set_instance_transform(i, placement_transform * part_transform)
		var group := MultiMeshInstance3D.new()
		group.name = "%s_%02d" % [group_name, part_index]
		group.multimesh = instances
		var override_material: Material = part.get("material_override") as Material
		if override_material != null:
			group.material_override = override_material
		group.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if group_name.begins_with("TreeDetail_") else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		group.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		group.visibility_range_begin = visibility_begin
		group.visibility_range_end = visibility_end
		group.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		chunk.add_child(group)

func _update_tree_lod(force: bool = false) -> void:
	if _player == null:
		return
	var movement := Vector2(
		_player.global_position.x - _last_lod_position.x,
		_player.global_position.z - _last_lod_position.z
	).length()
	if not force and movement < 5.0:
		return
	_last_lod_position = _player.global_position
	for key in _chunks.keys():
		var chunk: Node3D = _chunks[key]
		var distance := Vector2(
			chunk.global_position.x - _player.global_position.x,
			chunk.global_position.z - _player.global_position.z
		).length()
		for child in chunk.get_children():
			if child.name.begins_with("TreeDetail_"):
				child.visible = distance < TREE_DETAIL_DISTANCE
			elif child.name.begins_with("TreeProxy_"):
				child.visible = distance >= TREE_PROXY_DISTANCE and distance <= TREE_PROXY_MAX_DISTANCE
			elif child.name.begins_with("Grass"):
				child.visible = distance <= 96.0
			elif child.name.begins_with("RockType_"):
				child.visible = distance <= 102.0

func _chunk_center_distance(chunk_x: int, chunk_z: int) -> float:
	if _player == null:
		return 0.0
	return Vector2(
		float(chunk_x) * CHUNK_SIZE - _player.global_position.x,
		float(chunk_z) * CHUNK_SIZE - _player.global_position.z
	).length()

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
			# Vertex tint is unused by this material; skip redundant noise work.
			colors[sample_index] = Color.WHITE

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
	# Tangents are unnecessary while terrain normal mapping is disabled.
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
	var distance := _chunk_center_distance(chunk_x, chunk_z)
	var target_count := TREES_PER_CHUNK if distance < 42.0 else (7 if distance < 82.0 else (3 if distance < 118.0 else 1))
	var grove_centers: Array[Vector2] = []
	var requested_groves := clampi(int(ceil(float(target_count) / 4.0)), 3, 6)
	var grove_attempts := 0
	while grove_centers.size() < requested_groves and grove_attempts < requested_groves * 40:
		grove_attempts += 1
		var cx := rng.randf_range(-CHUNK_SIZE * 0.5 + 5.0, CHUNK_SIZE * 0.5 - 5.0)
		var cz := rng.randf_range(-CHUNK_SIZE * 0.5 + 5.0, CHUNK_SIZE * 0.5 - 5.0)
		var gx := float(chunk_x) * CHUNK_SIZE + cx
		var gz := float(chunk_z) * CHUNK_SIZE + cz
		var candidate := Vector2(cx, cz)
		if Vector2(gx, gz).length() < 14.0 or absf(gx - _path_x(gz)) < 6.2:
			continue
		if _too_close_to_points(candidate, grove_centers, 8.0):
			continue
		grove_centers.append(candidate)
	if grove_centers.is_empty():
		grove_centers.append(Vector2(-10.0, 10.0))

	var detail_by_variant: Array = [[], [], [], []]
	var proxy_by_variant: Array = [[], [], [], []]
	var positions: Array[Vector2] = []
	var attempts := 0
	while positions.size() < target_count and attempts < target_count * 150:
		attempts += 1
		var grove: Vector2 = grove_centers[rng.randi_range(0, grove_centers.size() - 1)]
		var spread := rng.randf_range(2.7, 6.0)
		var local_x := grove.x + rng.randfn(0.0, spread)
		var local_z := grove.y + rng.randfn(0.0, spread)
		if absf(local_x) > CHUNK_SIZE * 0.5 - 2.5 or absf(local_z) > CHUNK_SIZE * 0.5 - 2.5:
			continue
		var world_x := float(chunk_x) * CHUNK_SIZE + local_x
		var world_z := float(chunk_z) * CHUNK_SIZE + local_z
		var local_position := Vector2(local_x, local_z)
		if Vector2(world_x, world_z).length() < 13.0 or absf(world_x - _path_x(world_z)) < 4.8:
			continue
		if _too_close_to_points(local_position, positions, rng.randf_range(3.6, 5.0)):
			continue
		var roll := rng.randf()
		var variant := 0
		if roll >= 0.30 and roll < 0.55:
			variant = 1
		elif roll >= 0.55 and roll < 0.80:
			variant = 2
		elif roll >= 0.80:
			variant = 3
		var scale_factor := rng.randf_range(1.04, 1.54)
		if rng.randf() < 0.16:
			scale_factor = rng.randf_range(0.78, 0.98)
		if variant == 3:
			scale_factor *= rng.randf_range(1.00, 1.10)
		var tree_position := Vector3(local_x, _rendered_ground_height(world_x, world_z), local_z)
		var entry := {"position": tree_position, "scale": scale_factor, "angle": rng.randf_range(0.0, TAU)}
		detail_by_variant[variant].append(entry)
		proxy_by_variant[variant].append(entry.duplicate(true))
		positions.append(local_position)
	for variant in range(detail_by_variant.size()):
		var detail_parts: Array[Dictionary] = _tree_model_parts[variant]
		_create_asset_multimeshes(chunk, detail_parts, detail_by_variant[variant], "TreeDetail_%d" % variant)
	for variant in range(proxy_by_variant.size()):
		var proxy_parts: Array[Dictionary] = _far_tree_model_parts[variant]
		_create_asset_multimeshes(chunk, proxy_parts, proxy_by_variant[variant], "TreeProxy_%d" % variant)
	return positions

func _create_rocks_for_chunk(chunk: Node3D, chunk_x: int, chunk_z: int, tree_positions: Array[Vector2]) -> Array[Vector2]:
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed_for_chunk(chunk_x, chunk_z, 23)
	var distance := _chunk_center_distance(chunk_x, chunk_z)
	var target_count := ROCKS_PER_CHUNK if distance < 42.0 else (4 if distance < 82.0 else 1)
	var by_variant: Array = [[], [], [], [], []]
	var positions: Array[Vector2] = []
	var attempts := 0
	while positions.size() < target_count and attempts < target_count * 80:
		attempts += 1
		var local_x := rng.randf_range(-CHUNK_SIZE * 0.5 + 2.5, CHUNK_SIZE * 0.5 - 2.5)
		var local_z := rng.randf_range(-CHUNK_SIZE * 0.5 + 2.5, CHUNK_SIZE * 0.5 - 2.5)
		var world_x := float(chunk_x) * CHUNK_SIZE + local_x
		var world_z := float(chunk_z) * CHUNK_SIZE + local_z
		var local_position := Vector2(local_x, local_z)
		if Vector2(world_x, world_z).length() < 9.0 or absf(world_x - _path_x(world_z)) < 3.8:
			continue
		if _too_close_to_points(local_position, tree_positions, 2.2):
			continue
		if _too_close_to_points(local_position, positions, rng.randf_range(1.8, 3.0)):
			continue
		var roll := rng.randf()
		var variant := 0
		if roll >= 0.22 and roll < 0.44:
			variant = 1
		elif roll >= 0.44 and roll < 0.66:
			variant = 2
		elif roll >= 0.66 and roll < 0.85:
			variant = 3
		elif roll >= 0.85:
			variant = 4
		var scale_vector := Vector3(rng.randf_range(0.76, 1.30), rng.randf_range(0.70, 1.24), rng.randf_range(0.76, 1.32))
		if variant == 3:
			scale_vector.x *= rng.randf_range(1.05, 1.45)
		elif variant == 4:
			scale_vector.y *= rng.randf_range(1.15, 1.55)
		var ground_y := _rendered_ground_height(world_x, world_z)
		by_variant[variant].append({
			"position": Vector3(local_x, ground_y + scale_vector.y * 0.24, local_z),
			"scale": scale_vector,
			"angle": rng.randf_range(0.0, TAU)
		})
		positions.append(local_position)
	for variant in range(by_variant.size()):
		var rock_parts: Array[Dictionary] = _rock_model_variants[variant]
		_create_asset_multimeshes(chunk, rock_parts, by_variant[variant], "RockType_%d" % variant)
	return positions

func _create_grass_for_chunk(chunk: Node3D, chunk_x: int, chunk_z: int, tree_positions: Array[Vector2], rock_positions: Array[Vector2]) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed_for_chunk(chunk_x, chunk_z, 37)
	var distance := _chunk_center_distance(chunk_x, chunk_z)
	var target_count := GRASS_PER_CHUNK if distance < 42.0 else (24 if distance < 82.0 else 6)
	if target_count <= 0:
		return
	var cluster_count := maxi(3, int(ceil(float(target_count) / 6.0)))
	var clusters: Array[Vector2] = []
	var cluster_attempts := 0
	while clusters.size() < cluster_count and cluster_attempts < cluster_count * 28:
		cluster_attempts += 1
		var cx := rng.randf_range(-CHUNK_SIZE * 0.5 + 3.0, CHUNK_SIZE * 0.5 - 3.0)
		var cz := rng.randf_range(-CHUNK_SIZE * 0.5 + 3.0, CHUNK_SIZE * 0.5 - 3.0)
		var wx := float(chunk_x) * CHUNK_SIZE + cx
		var wz := float(chunk_z) * CHUNK_SIZE + cz
		var candidate := Vector2(cx, cz)
		if Vector2(wx, wz).length() < 10.0 or absf(wx - _path_x(wz)) < 4.0:
			continue
		if _too_close_to_points(candidate, tree_positions, 2.5) or _too_close_to_points(candidate, rock_positions, 1.8):
			continue
		if _too_close_to_points(candidate, clusters, 4.5):
			continue
		clusters.append(candidate)
	if clusters.is_empty():
		return
	var grouped: Array = [[], [], [], []]
	var placed_count := 0
	var attempts := 0
	while placed_count < target_count and attempts < target_count * 24:
		attempts += 1
		var cluster: Vector2 = clusters[rng.randi_range(0, clusters.size() - 1)]
		var spread := rng.randf_range(0.45, 1.8)
		var local_x := cluster.x + rng.randfn(0.0, spread)
		var local_z := cluster.y + rng.randfn(0.0, spread)
		if absf(local_x) > CHUNK_SIZE * 0.5 - 1.0 or absf(local_z) > CHUNK_SIZE * 0.5 - 1.0:
			continue
		var world_x := float(chunk_x) * CHUNK_SIZE + local_x
		var world_z := float(chunk_z) * CHUNK_SIZE + local_z
		var local_position := Vector2(local_x, local_z)
		if absf(world_x - _path_x(world_z)) < 3.5:
			continue
		if _too_close_to_points(local_position, tree_positions, 1.7) or _too_close_to_points(local_position, rock_positions, 1.1):
			continue
		var roll := rng.randf()
		var variant := 0
		if roll >= 0.44 and roll < 0.75:
			variant = 1
		elif roll >= 0.75 and roll < 0.97:
			variant = 2
		elif roll >= 0.97:
			variant = 3
		var scale_factor := 1.0
		match variant:
			0:
				scale_factor = rng.randf_range(0.48, 0.90)
			1:
				scale_factor = rng.randf_range(0.82, 1.35)
			2:
				scale_factor = rng.randf_range(0.80, 1.28)
			3:
				scale_factor = rng.randf_range(0.24, 0.42)
		grouped[variant].append({
			"position": Vector3(local_x, _rendered_ground_height(world_x, world_z), local_z),
			"scale": scale_factor,
			"angle": rng.randf_range(0.0, TAU)
		})
		placed_count += 1
	var group_names := ["GrassFern", "GrassShort", "GrassMedium", "GrassOrnamental"]
	for variant in range(grouped.size()):
		var grass_parts: Array[Dictionary] = _grass_model_variants[variant]
		_create_asset_multimeshes(chunk, grass_parts, grouped[variant], group_names[variant])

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
	camera.far = 130.0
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

extends Node3D

const PlayerController = preload("res://scripts/player_controller.gd")
const TouchHud = preload("res://scripts/touch_hud.gd")

const WORLD_HALF_EXTENT: float = 108.0
const TERRAIN_CELLS: int = 108
const TREE_TOTAL: int = 66
const ROCK_TOTAL: int = 112
const GRASS_TOTAL: int = 2200

var _noise: FastNoiseLite
var _tree_positions: Array[Vector2] = []
var _rock_positions: Array[Vector2] = []
var _player: CharacterBody3D
var _terrain_heights := PackedFloat32Array()

func _ready() -> void:
	_setup_noise()
	_create_atmosphere()
	_create_terrain()
	_create_trees()
	_create_rocks()
	_create_grass()
	_create_player()
	_create_hud()

func _setup_noise() -> void:
	_noise = FastNoiseLite.new()
	_noise.seed = 631704
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_noise.frequency = 0.018
	_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_noise.fractal_octaves = 5
	_noise.fractal_lacunarity = 2.05
	_noise.fractal_gain = 0.48

func _create_atmosphere() -> void:
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.10, 0.16, 0.15)
	sky_material.sky_horizon_color = Color(0.53, 0.61, 0.54)
	sky_material.ground_bottom_color = Color(0.075, 0.095, 0.075)
	sky_material.ground_horizon_color = Color(0.39, 0.47, 0.39)
	sky_material.sun_angle_max = 16.0
	sky_material.use_debanding = true
	var sky := Sky.new()
	sky.sky_material = sky_material

	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_energy = 0.72
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_BG
	environment.fog_enabled = true
	environment.fog_light_color = Color(0.49, 0.58, 0.49)
	environment.fog_density = 0.0045
	environment.fog_sky_affect = 0.72
	var world_environment := WorldEnvironment.new()
	world_environment.name = "WorldEnvironment"
	world_environment.environment = environment
	add_child(world_environment)

	var sun := DirectionalLight3D.new()
	sun.name = "LateAfternoonSun"
	sun.rotation_degrees = Vector3(-43.0, -28.0, 0.0)
	sun.light_color = Color(1.0, 0.86, 0.69)
	sun.light_energy = 1.08
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 58.0
	add_child(sun)

func _create_terrain() -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var step := (WORLD_HALF_EXTENT * 2.0) / float(TERRAIN_CELLS)
	var sample_count := TERRAIN_CELLS + 1
	_terrain_heights.resize(sample_count * sample_count)
	for z_sample in range(sample_count):
		for x_sample in range(sample_count):
			var sample_x := -WORLD_HALF_EXTENT + float(x_sample) * step
			var sample_z := -WORLD_HALF_EXTENT + float(z_sample) * step
			_terrain_heights[z_sample * sample_count + x_sample] = _terrain_height(sample_x, sample_z)
	for z_index in range(TERRAIN_CELLS):
		for x_index in range(TERRAIN_CELLS):
			var x0 := -WORLD_HALF_EXTENT + float(x_index) * step
			var x1 := x0 + step
			var z0 := -WORLD_HALF_EXTENT + float(z_index) * step
			var z1 := z0 + step
			var a := Vector3(x0, _height_sample(x_index, z_index), z0)
			var b := Vector3(x1, _height_sample(x_index + 1, z_index), z0)
			var c := Vector3(x0, _height_sample(x_index, z_index + 1), z1)
			var d := Vector3(x1, _height_sample(x_index + 1, z_index + 1), z1)
			_add_colored_vertex(surface, a, _terrain_color(x0, z0))
			_add_colored_vertex(surface, c, _terrain_color(x0, z1))
			_add_colored_vertex(surface, b, _terrain_color(x1, z0))
			_add_colored_vertex(surface, b, _terrain_color(x1, z0))
			_add_colored_vertex(surface, c, _terrain_color(x0, z1))
			_add_colored_vertex(surface, d, _terrain_color(x1, z1))
	surface.index()
	surface.generate_normals()
	var terrain_mesh := surface.commit()

	var terrain_material := StandardMaterial3D.new()
	terrain_material.vertex_color_use_as_albedo = true
	terrain_material.roughness = 0.97
	terrain_material.metallic = 0.0
	var terrain_instance := MeshInstance3D.new()
	terrain_instance.name = "Terrain"
	terrain_instance.mesh = terrain_mesh
	terrain_instance.material_override = terrain_material
	add_child(terrain_instance)

	var body := StaticBody3D.new()
	body.name = "TerrainCollision"
	body.collision_layer = 1
	body.collision_mask = 1
	var collider := CollisionShape3D.new()
	collider.name = "TerrainShape"
	# Match collision to the sampled terrain grid; this avoids fragile runtime trimesh seams.
	var heightmap := HeightMapShape3D.new()
	heightmap.map_width = TERRAIN_CELLS + 1
	heightmap.map_depth = TERRAIN_CELLS + 1
	heightmap.map_data = _terrain_heights
	collider.shape = heightmap
	collider.scale = Vector3(step, 1.0, step)
	body.add_child(collider)
	add_child(body)

func _height_sample(x_index: int, z_index: int) -> float:
	var sample_count := TERRAIN_CELLS + 1
	return _terrain_heights[z_index * sample_count + x_index]

func _add_colored_vertex(surface: SurfaceTool, point: Vector3, color: Color) -> void:
	surface.set_color(color)
	surface.add_vertex(point)

func _terrain_height(x: float, z: float) -> float:
	var broad := _noise.get_noise_2d(x, z)
	var detail := _noise.get_noise_2d(x * 2.9 + 21.0, z * 2.9 - 17.0)
	var low_ridge := _noise.get_noise_2d(x * 0.42 - 40.0, z * 0.42 + 13.0)
	return broad * 4.15 + detail * 0.48 + low_ridge * 0.95

func _path_x(z: float) -> float:
	return 4.0 * sin(z * 0.022) + 2.15 * sin(z * 0.056 + 1.2)

func _terrain_color(x: float, z: float) -> Color:
	var variation := (_noise.get_noise_2d(x * 1.65 + 42.0, z * 1.65 - 18.0) + 1.0) * 0.5
	var grass := Color(0.12, 0.18, 0.115).lerp(Color(0.205, 0.255, 0.155), variation)
	var path_variation := Color(0.285, 0.255, 0.19).lerp(Color(0.355, 0.315, 0.235), variation)
	var path_amount := 1.0 - smoothstep(1.7, 3.8, abs(x - _path_x(z)))
	return grass.lerp(path_variation, path_amount)

func _create_trees() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 557031
	var by_variant: Array = [[], [], []]
	var placed := 0
	var attempts := 0
	while placed < TREE_TOTAL and attempts < TREE_TOTAL * 30:
		attempts += 1
		var angle := rng.randf_range(0.0, TAU)
		var radius := sqrt(rng.randf()) * (WORLD_HALF_EXTENT - 9.0)
		var x := cos(angle) * radius
		var z := sin(angle) * radius
		var position_2d := Vector2(x, z)
		if position_2d.length() < 13.0:
			continue
		if abs(x - _path_x(z)) < 5.0:
			continue
		if _too_close_to_points(position_2d, _tree_positions, 4.0):
			continue
		var variant := rng.randi_range(0, 2)
		var entry := {
			"position": Vector3(x, _terrain_height(x, z), z),
			"scale": rng.randf_range(0.78, 1.22),
			"angle": rng.randf_range(0.0, TAU),
			"phase": rng.randf()
		}
		by_variant[variant].append(entry)
		_tree_positions.append(position_2d)
		placed += 1
	for variant in range(3):
		_add_tree_group(variant, by_variant[variant])

func _add_tree_group(variant: int, placements: Array) -> void:
	if placements.is_empty():
		return
	var bark_material := StandardMaterial3D.new()
	bark_material.roughness = 0.98
	match variant:
		0:
			bark_material.albedo_color = Color(0.20, 0.145, 0.095)
		1:
			bark_material.albedo_color = Color(0.16, 0.14, 0.105)
		_:
			bark_material.albedo_color = Color(0.32, 0.30, 0.245)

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
	var leaves_material := ShaderMaterial.new()
	leaves_material.shader = leaf_shader
	leaves_material.set_shader_parameter("wind_strength", 0.12)
	leaves_material.set_shader_parameter("wind_speed", 0.72)
	leaves_material.set_shader_parameter("height_scale", 8.3)
	match variant:
		0:
			leaves_material.set_shader_parameter("leaf_tint", Color(0.19, 0.285, 0.135))
		1:
			leaves_material.set_shader_parameter("leaf_tint", Color(0.105, 0.205, 0.135))
		_:
			leaves_material.set_shader_parameter("leaf_tint", Color(0.285, 0.325, 0.165))

	var trunk_mesh := _build_tree_mesh(variant, false)
	var leaves_mesh := _build_tree_mesh(variant, true)
	var trunk_instances := MultiMesh.new()
	trunk_instances.transform_format = MultiMesh.TRANSFORM_3D
	trunk_instances.mesh = trunk_mesh
	trunk_instances.instance_count = placements.size()
	var leaf_instances := MultiMesh.new()
	leaf_instances.transform_format = MultiMesh.TRANSFORM_3D
	leaf_instances.use_custom_data = true
	leaf_instances.mesh = leaves_mesh
	leaf_instances.instance_count = placements.size()
	for i in range(placements.size()):
		var entry: Dictionary = placements[i]
		var scale_value: float = entry["scale"]
		var basis := Basis(Vector3.UP, float(entry["angle"])).scaled(Vector3.ONE * scale_value)
		var transform := Transform3D(basis, entry["position"])
		trunk_instances.set_instance_transform(i, transform)
		leaf_instances.set_instance_transform(i, transform)
		leaf_instances.set_instance_custom_data(i, Color(float(entry["phase"]), 0.0, 0.0, 1.0))
	var trunks := MultiMeshInstance3D.new()
	trunks.name = "TreeTrunks_%d" % variant
	trunks.multimesh = trunk_instances
	trunks.material_override = bark_material
	add_child(trunks)
	var canopy := MultiMeshInstance3D.new()
	canopy.name = "TreeCanopies_%d" % variant
	canopy.multimesh = leaf_instances
	canopy.material_override = leaves_material
	add_child(canopy)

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

func _create_rocks() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 190442
	var by_variant: Array = [[], [], []]
	var placed := 0
	var attempts := 0
	while placed < ROCK_TOTAL and attempts < ROCK_TOTAL * 20:
		attempts += 1
		var x := rng.randf_range(-WORLD_HALF_EXTENT + 4.0, WORLD_HALF_EXTENT - 4.0)
		var z := rng.randf_range(-WORLD_HALF_EXTENT + 4.0, WORLD_HALF_EXTENT - 4.0)
		var position_2d := Vector2(x, z)
		if position_2d.length() < 9.0:
			continue
		var path_distance := absf(x - _path_x(z))
		if path_distance < 1.65 or path_distance > 10.0:
			if rng.randf() < 0.82:
				continue
		if _too_close_to_points(position_2d, _tree_positions, 2.1):
			continue
		if _too_close_to_points(position_2d, _rock_positions, 1.35):
			continue
		var variant := rng.randi_range(0, 2)
		var sx := rng.randf_range(0.35, 1.05)
		var sy := rng.randf_range(0.22, 0.66)
		var sz := rng.randf_range(0.32, 0.95)
		var entry := {
			"position": Vector3(x, _terrain_height(x, z) + sy * 0.58, z),
			"scale": Vector3(sx, sy, sz),
			"angle": rng.randf_range(0.0, TAU)
		}
		by_variant[variant].append(entry)
		_rock_positions.append(position_2d)
		placed += 1

	var rock_mesh := SphereMesh.new()
	rock_mesh.radius = 1.0
	rock_mesh.height = 2.0
	rock_mesh.radial_segments = 18
	rock_mesh.rings = 10
	var rock_colors := [
		Color(0.31, 0.33, 0.30),
		Color(0.25, 0.275, 0.26),
		Color(0.36, 0.345, 0.30)
	]
	for variant in range(3):
		if by_variant[variant].is_empty():
			continue
		var material := StandardMaterial3D.new()
		material.albedo_color = rock_colors[variant]
		material.roughness = 0.98
		var instances := MultiMesh.new()
		instances.transform_format = MultiMesh.TRANSFORM_3D
		instances.mesh = rock_mesh
		instances.instance_count = by_variant[variant].size()
		for i in range(by_variant[variant].size()):
			var entry: Dictionary = by_variant[variant][i]
			var basis := Basis(Vector3.UP, float(entry["angle"])).scaled(entry["scale"])
			instances.set_instance_transform(i, Transform3D(basis, entry["position"]))
		var rock_group := MultiMeshInstance3D.new()
		rock_group.name = "ExposedStone_%d" % variant
		rock_group.multimesh = instances
		rock_group.material_override = material
		add_child(rock_group)

func _create_grass() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 849322
	var grass_positions: Array[Dictionary] = []
	var attempts := 0
	while grass_positions.size() < GRASS_TOTAL and attempts < GRASS_TOTAL * 8:
		attempts += 1
		var x := rng.randf_range(-82.0, 82.0)
		var z := rng.randf_range(-82.0, 82.0)
		var position_2d := Vector2(x, z)
		if position_2d.length() > 82.0 or position_2d.length() < 10.0:
			continue
		if absf(x - _path_x(z)) < 3.1:
			continue
		if _too_close_to_points(position_2d, _tree_positions, 2.5):
			continue
		if _too_close_to_points(position_2d, _rock_positions, 1.0):
			continue
		grass_positions.append({
			"position": Vector3(x, _terrain_height(x, z), z),
			"scale": rng.randf_range(0.78, 1.22),
			"angle": rng.randf_range(0.0, TAU),
			"phase": rng.randf()
		})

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
		var side := Vector3(-direction.z, 0.0, direction.x) * blade_rng.randf_range(0.025, 0.055)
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
	var grass_mesh := grass_surface.commit()
	var grass_shader := Shader.new()
	grass_shader.code = """
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
uniform float wind_strength = 0.16;
uniform float wind_speed = 1.15;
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
	var grass_material := ShaderMaterial.new()
	grass_material.shader = grass_shader
	grass_material.set_shader_parameter("wind_strength", 0.14)
	grass_material.set_shader_parameter("wind_speed", 0.95)
	var grass_instances := MultiMesh.new()
	grass_instances.transform_format = MultiMesh.TRANSFORM_3D
	grass_instances.use_custom_data = true
	grass_instances.mesh = grass_mesh
	grass_instances.instance_count = grass_positions.size()
	for i in range(grass_positions.size()):
		var entry: Dictionary = grass_positions[i]
		var basis := Basis(Vector3.UP, float(entry["angle"])).scaled(Vector3.ONE * float(entry["scale"]))
		grass_instances.set_instance_transform(i, Transform3D(basis, entry["position"]))
		grass_instances.set_instance_custom_data(i, Color(float(entry["phase"]), 0.0, 0.0, 1.0))
	var grass_group := MultiMeshInstance3D.new()
	grass_group.name = "WindGrass"
	grass_group.multimesh = grass_instances
	grass_group.material_override = grass_material
	add_child(grass_group)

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
	camera.far = 180.0
	camera_pivot.add_child(camera)
	var spawn_z := 42.0
	var spawn_x := _path_x(spawn_z)
	# Spawn clearly above the generated triangle mesh so physics can settle the capsule
	# onto the ground instead of starting inside a slope/triangle seam.
	_player.position = Vector3(spawn_x, _terrain_height(spawn_x, spawn_z) + 1.25, spawn_z)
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

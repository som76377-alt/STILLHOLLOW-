extends Control

# One CanvasItem draws every glyph. Water, grass and magic therefore share a small
# number of canvas submissions instead of creating hundreds of Label3D nodes.
var _camera: Camera3D
var _player: Node3D
var _glyphs_by_chunk: Dictionary = {}
var _particles: Array[Dictionary] = []
var _clock: float = 0.0
var _water_tick: float = 0.0
var _pulse_strength: float = 0.0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(true)

func set_world_context(camera: Camera3D, player: Node3D) -> void:
	_camera = camera
	_player = player

func set_chunk_glyphs(chunk_key: Vector2i, glyphs: Array) -> void:
	_glyphs_by_chunk[chunk_key] = glyphs

func remove_chunk_glyphs(chunk_key: Vector2i) -> void:
	_glyphs_by_chunk.erase(chunk_key)

func pulse_glyphs() -> void:
	if _player == null:
		return
	_pulse_strength = 1.0
	var center := _player.global_position + Vector3(0.0, 1.0, 0.0)
	var pulse_chars: Array[String] = ["+", "*", ".", ":", "x", "~", "/"]
	for i in range(18):
		var angle := TAU * float(i) / 18.0
		var direction := Vector3(cos(angle), sin(angle * 2.0) * 0.22, sin(angle))
		_particles.append({
			"position": center + direction * 0.18,
			"velocity": direction * (0.9 + float(i % 4) * 0.16),
			"life": 0.72 + float(i % 5) * 0.07,
			"duration": 1.0,
			"character": pulse_chars[i % pulse_chars.size()],
			"kind": "magic",
			"phase": float(i) * 0.53
		})
	queue_redraw()

func _process(delta: float) -> void:
	_clock += delta
	_water_tick -= delta
	_pulse_strength = move_toward(_pulse_strength, 0.0, delta * 1.7)

	for index in range(_particles.size() - 1, -1, -1):
		var particle: Dictionary = _particles[index]
		var life := float(particle["life"]) - delta
		if life <= 0.0:
			_particles.remove_at(index)
			continue
		var position: Vector3 = particle["position"]
		var velocity: Vector3 = particle["velocity"]
		particle["position"] = position + velocity * delta
		particle["velocity"] = velocity * (1.0 - delta * 0.45) + Vector3(0.0, delta * 0.08, 0.0)
		particle["life"] = life
		_particles[index] = particle

	if _water_tick <= 0.0:
		_spawn_water_touch_ripple()
		_water_tick = 0.22
	queue_redraw()

func _spawn_water_touch_ripple() -> void:
	if _player == null:
		return
	var closest := Vector3.ZERO
	var closest_distance := 2.05
	var found := false
	for glyph_list_variant in _glyphs_by_chunk.values():
		var glyph_list: Array = glyph_list_variant
		for glyph_variant in glyph_list:
			var glyph: Dictionary = glyph_variant
			if str(glyph.get("kind", "")) != "water":
				continue
			var point: Vector3 = glyph["position"]
			var distance := _player.global_position.distance_to(point)
			if distance < closest_distance:
				closest_distance = distance
				closest = point
				found = true
	if not found:
		return
	# Stepping onto or brushing past a water cell produces a short travelling ring.
	var symbols: Array[String] = ["~", "o", ".", "=", ":", "+"]
	for index in range(8):
		var angle := TAU * float(index) / 8.0 + _clock * 0.45
		var direction := Vector3(cos(angle), 0.0, sin(angle))
		_particles.append({
			"position": closest + direction * 0.18 + Vector3(0.0, 0.045, 0.0),
			"velocity": direction * (0.36 + float(index % 3) * 0.11),
			"life": 0.72 + float(index % 4) * 0.08,
			"duration": 1.0,
			"character": symbols[index % symbols.size()],
			"kind": "waterpulse",
			"phase": float(index) * 0.7
		})

func _screen_position(world_position: Vector3) -> Vector2:
	return _camera.unproject_position(world_position)

func _draw_glyph(world_position: Vector3, character: String, kind: String, phase: float, life_ratio: float = 1.0) -> void:
	if _camera == null or _camera.is_position_behind(world_position):
		return
	if _player != null and _player.global_position.distance_to(world_position) > 31.0 and kind != "magic":
		return
	var screen := _screen_position(world_position)
	var viewport_size := get_viewport_rect().size
	if screen.x < -24.0 or screen.x > viewport_size.x + 24.0 or screen.y < -28.0 or screen.y > viewport_size.y + 28.0:
		return

	var color := Color(0.45, 0.78, 0.47, 0.38)
	var font_size := 12
	match kind:
		"grass":
			screen += Vector2(sin(_clock * 1.9 + phase) * 2.1, cos(_clock * 1.3 + phase) * 1.0)
			color = Color(0.48, 0.79, 0.47, 0.24 + 0.20 * (0.5 + 0.5 * sin(_clock * 2.0 + phase)))
			font_size = 12
		"water":
			screen += Vector2(sin(_clock * 0.9 + phase) * 1.5, cos(_clock * 1.2 + phase) * 1.4)
			color = Color(0.34, 0.86, 0.85, 0.34 + 0.25 * (0.5 + 0.5 * sin(_clock * 1.8 + phase)))
			font_size = 15
		"waterpulse":
			color = Color(0.38, 0.98, 0.91, clampf(life_ratio, 0.0, 1.0))
			font_size = 16
		"magic":
			color = Color(0.45, 0.98, 0.87, clampf(life_ratio, 0.0, 1.0))
			font_size = 16
		"lantern":
			color = Color(0.99, 0.73, 0.39, 0.68 + 0.22 * sin(_clock * 3.0 + phase))
			font_size = 15

	# A tiny dark underprint makes glyphs legible against both light and dark blocks.
	draw_string(ThemeDB.fallback_font, screen + Vector2(1.0, 1.0), character, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, Color(0.015, 0.035, 0.045, color.a * 0.80))
	draw_string(ThemeDB.fallback_font, screen, character, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, color)

func _draw() -> void:
	if _camera == null:
		return
	for glyph_list_variant in _glyphs_by_chunk.values():
		var glyph_list: Array = glyph_list_variant
		for glyph_variant in glyph_list:
			var glyph: Dictionary = glyph_variant
			_draw_glyph(glyph["position"], str(glyph["character"]), str(glyph["kind"]), float(glyph["phase"]))

	if _player != null:
		var focus := _player.get_node_or_null("VisualRoot/GlyphLantern/GlyphFocus") as Node3D
		if focus != null:
			# Rotating punctuation forms a small animated aura around the character's sigil.
			var symbols: Array[String] = ["+", ".", "*", ":", "x", "'", "+", "."]
			for index in range(symbols.size()):
				var angle := _clock * 1.6 + TAU * float(index) / float(symbols.size())
				var orbit := Vector3(cos(angle) * 0.27, sin(angle * 1.5) * 0.24, sin(angle) * 0.16)
				_draw_glyph(focus.global_position + orbit, symbols[index], "lantern", angle)

	for particle in _particles:
		var duration := maxf(float(particle.get("duration", 1.0)), 0.001)
		var ratio := clampf(float(particle["life"]) / duration, 0.0, 1.0)
		_draw_glyph(particle["position"], str(particle["character"]), str(particle["kind"]), float(particle["phase"]), ratio)

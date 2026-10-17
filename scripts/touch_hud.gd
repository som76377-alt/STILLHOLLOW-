extends Control

signal movement_changed(value: Vector2)
signal jump_pressed
signal sprint_toggled(enabled: bool)
signal glyph_action

const JOYSTICK_RADIUS: float = 66.0
const BUTTON_RADIUS: float = 43.0

var _joystick_touch: int = -1
var _joystick_origin: Vector2 = Vector2.ZERO
var _joystick_position: Vector2 = Vector2.ZERO
var _sprinting: bool = false

var _sample_elapsed: float = 0.0
var _sample_frames: int = 0
var _frame_delta_sum: float = 0.0
var _worst_frame_delta: float = 0.0
var _fps_text: String = "FPS --  FRAME -- ms"
var _render_text: String = "CPU -- ms  GPU -- ms  DRAW --  PRIM --"
var _sample_viewport: Viewport

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(true)
	_sample_viewport = get_viewport()
	RenderingServer.viewport_set_measure_render_time(_sample_viewport.get_viewport_rid(), true)
	queue_redraw()

func _process(delta: float) -> void:
	_sample_elapsed += delta
	_sample_frames += 1
	_frame_delta_sum += delta
	_worst_frame_delta = maxf(_worst_frame_delta, delta)
	if _sample_elapsed >= 1.0:
		var measured_fps := float(_sample_frames) / maxf(_sample_elapsed, 0.001)
		var average_ms := 1000.0 * _frame_delta_sum / maxf(float(_sample_frames), 1.0)
		var worst_ms := _worst_frame_delta * 1000.0
		var script_cpu_ms := float(Performance.get_monitor(Performance.TIME_PROCESS)) * 1000.0
		var draw_calls := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		var primitives := int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		var gpu_ms := RenderingServer.viewport_get_measured_render_time_gpu(_sample_viewport.get_viewport_rid())
		var gpu_text := "%.1f" % gpu_ms if gpu_ms > 0.0 else "--"
		_fps_text = "FPS %.1f   FRAME %.1f ms   WORST %.0f ms" % [measured_fps, average_ms, worst_ms]
		_render_text = "CPU %.1f ms   GPU %s ms   DRAW %d   PRIM %.2fM" % [
			script_cpu_ms, gpu_text, draw_calls, float(primitives) / 1000000.0
		]
		_sample_elapsed = 0.0
		_sample_frames = 0
		_frame_delta_sum = 0.0
		_worst_frame_delta = 0.0
		queue_redraw()

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			_begin_touch(touch.index, touch.position)
		else:
			_end_touch(touch.index)
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if drag.index == _joystick_touch:
			_update_joystick(drag.position)
	elif event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.button_index == MOUSE_BUTTON_LEFT and mouse.pressed:
			_handle_button_tap(mouse.position)

func _begin_touch(index: int, position: Vector2) -> void:
	if _inside_joystick_zone(position) and _joystick_touch == -1:
		_joystick_touch = index
		_joystick_origin = _joystick_idle_center()
		_joystick_position = _joystick_origin + (position - _joystick_origin).limit_length(JOYSTICK_RADIUS)
		_emit_movement()
		queue_redraw()
		return
	_handle_button_tap(position)

func _end_touch(index: int) -> void:
	if index == _joystick_touch:
		_joystick_touch = -1
		_joystick_position = Vector2.ZERO
		movement_changed.emit(Vector2.ZERO)
		queue_redraw()

func _inside_joystick_zone(position: Vector2) -> bool:
	return position.x < size.x * 0.42 and position.y > size.y * 0.44

func _handle_button_tap(position: Vector2) -> void:
	if position.distance_to(_jump_center()) <= BUTTON_RADIUS * 1.15:
		jump_pressed.emit()
		return
	if position.distance_to(_glyph_center()) <= BUTTON_RADIUS * 1.10:
		glyph_action.emit()
		return
	if position.distance_to(_run_center()) <= BUTTON_RADIUS * 1.15:
		_sprinting = not _sprinting
		sprint_toggled.emit(_sprinting)
		queue_redraw()

func _joystick_idle_center() -> Vector2:
	return Vector2(size.x * 0.135, size.y * 0.785)

func _update_joystick(position: Vector2) -> void:
	_joystick_position = _joystick_origin + (position - _joystick_origin).limit_length(JOYSTICK_RADIUS)
	_emit_movement()
	queue_redraw()

func _emit_movement() -> void:
	var offset := (_joystick_position - _joystick_origin) / JOYSTICK_RADIUS
	movement_changed.emit(Vector2(offset.x, offset.y).limit_length(1.0))

func _run_center() -> Vector2:
	return Vector2(size.x - 292.0, size.y - 82.0)

func _glyph_center() -> Vector2:
	return Vector2(size.x - 186.0, size.y - 82.0)

func _jump_center() -> Vector2:
	return Vector2(size.x - 78.0, size.y - 82.0)

func _draw_button(center: Vector2, radius: float, label_text: String, active: bool = false) -> void:
	var fill := Color(0.025, 0.05, 0.065, 0.80)
	var rim := Color(0.27, 0.76, 0.70, 0.88) if active else Color(0.69, 0.82, 0.74, 0.58)
	draw_circle(center, radius, fill)
	draw_arc(center, radius, 0.0, TAU, 44, rim, 1.8, true)
	draw_string(ThemeDB.fallback_font, center + Vector2(1.0, 4.0), label_text, HORIZONTAL_ALIGNMENT_CENTER, 0.0, 11, Color(0.86, 0.94, 0.87, 0.95))

func _draw() -> void:
	var w := size.x
	var h := size.y
	var panel := Color(0.015, 0.035, 0.055, 0.82)
	var primary := Color(0.82, 0.94, 0.85, 0.97)
	var secondary := Color(0.44, 0.74, 0.67, 0.94)

	draw_rect(Rect2(Vector2(20.0, 18.0), Vector2(272.0, 58.0)), panel, true)
	draw_rect(Rect2(Vector2(20.0, 18.0), Vector2(3.0, 58.0)), secondary, true)
	draw_string(ThemeDB.fallback_font, Vector2(37.0, 41.0), "STILLHOLLOW", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 17, primary)
	draw_string(ThemeDB.fallback_font, Vector2(37.0, 61.0), "GLYPHBOUND / BLOCKWORLD", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 10, secondary)

	var telemetry_width := minf(490.0, w * 0.47)
	var telemetry_rect := Rect2(Vector2(w - telemetry_width - 20.0, 18.0), Vector2(telemetry_width, 58.0))
	draw_rect(telemetry_rect, panel, true)
	draw_string(ThemeDB.fallback_font, Vector2(telemetry_rect.position.x + 12.0, 40.0), _fps_text, HORIZONTAL_ALIGNMENT_LEFT, telemetry_width - 20.0, 12, primary)
	draw_string(ThemeDB.fallback_font, Vector2(telemetry_rect.position.x + 12.0, 61.0), _render_text, HORIZONTAL_ALIGNMENT_LEFT, telemetry_width - 20.0, 10, secondary)

	var idle_center := _joystick_idle_center()
	var base_center := _joystick_origin if _joystick_touch != -1 else idle_center
	var knob_center := _joystick_position if _joystick_touch != -1 else idle_center
	draw_circle(base_center, JOYSTICK_RADIUS, Color(0.015, 0.035, 0.045, 0.40))
	draw_arc(base_center, JOYSTICK_RADIUS, 0.0, TAU, 48, Color(0.68, 0.83, 0.74, 0.50), 1.8, true)
	draw_circle(knob_center, 25.0, Color(0.57, 0.76, 0.67, 0.20))
	draw_arc(knob_center, 25.0, 0.0, TAU, 32, Color(0.84, 0.95, 0.85, 0.73), 1.5, true)
	draw_string(ThemeDB.fallback_font, Vector2(21.0, h - 19.0), "MOVE", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 10, secondary)

	_draw_button(_run_center(), 34.0, "RUN", _sprinting)
	_draw_button(_glyph_center(), BUTTON_RADIUS, "SIGIL")
	_draw_button(_jump_center(), BUTTON_RADIUS, "JUMP")

extends Control

signal movement_changed(value: Vector2)
signal look_changed(value: Vector2)
signal jump_pressed
signal sprint_toggled(enabled: bool)

const JOYSTICK_RADIUS: float = 80.0

var _joystick_touch: int = -1
var _look_touch: int = -1
var _joystick_origin: Vector2 = Vector2.ZERO
var _joystick_position: Vector2 = Vector2.ZERO
var _mouse_looking: bool = false
var _sprinting: bool = false
var _sample_elapsed: float = 0.0
var _sample_frames: int = 0
var _sample_frame_time_total: float = 0.0
var _worst_frame_delta: float = 0.0
var _fps_text: String = "FPS -- | FRAME -- ms"
var _stats_text: String = "SLOW -- ms | CPU -- ms | DRAW -- | PRIM --"

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(true)
	queue_redraw()

func _process(delta: float) -> void:
	# Measure real frame intervals; Engine.get_frames_per_second() is a once-per-second integer.
	_sample_elapsed += delta
	_sample_frames += 1
	_sample_frame_time_total += delta
	_worst_frame_delta = maxf(_worst_frame_delta, delta)
	if _sample_elapsed >= 1.0:
		var measured_fps := float(_sample_frames) / maxf(_sample_elapsed, 0.001)
		var average_frame_ms := (_sample_frame_time_total / maxf(float(_sample_frames), 1.0)) * 1000.0
		var slowest_frame_ms := _worst_frame_delta * 1000.0
		var cpu_frame_ms := float(Performance.get_monitor(Performance.TIME_PROCESS)) * 1000.0
		var draw_calls := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		var primitives := int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		_fps_text = "FPS %.1f | FRAME %.1f ms" % [measured_fps, average_frame_ms]
		_stats_text = "SLOW %.0f ms | CPU %.1f ms | DRAW %d | PRIM %.2fM" % [
			slowest_frame_ms, cpu_frame_ms, draw_calls, float(primitives) / 1000000.0
		]
		_sample_elapsed = 0.0
		_sample_frames = 0
		_sample_frame_time_total = 0.0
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
		elif drag.index == _look_touch:
			look_changed.emit(drag.relative)
	elif event is InputEventMouseButton:
		var mouse_button := event as InputEventMouseButton
		if mouse_button.button_index == MOUSE_BUTTON_RIGHT:
			_mouse_looking = mouse_button.pressed
	elif event is InputEventMouseMotion and _mouse_looking:
		var mouse_motion := event as InputEventMouseMotion
		look_changed.emit(mouse_motion.relative)

func _begin_touch(index: int, position: Vector2) -> void:
	if position.x < size.x * 0.43 and position.y > size.y * 0.44 and _joystick_touch == -1:
		_joystick_touch = index
		_joystick_origin = _joystick_idle_center()
		_joystick_position = _joystick_origin + (position - _joystick_origin).limit_length(JOYSTICK_RADIUS)
		_emit_movement()
		queue_redraw()
		return
	if position.distance_to(_jump_center()) <= _jump_radius() * 1.12:
		jump_pressed.emit()
		return
	if position.distance_to(_run_center()) <= _run_radius() * 1.15:
		_sprinting = not _sprinting
		sprint_toggled.emit(_sprinting)
		queue_redraw()
		return
	if _look_touch == -1:
		_look_touch = index

func _end_touch(index: int) -> void:
	if index == _joystick_touch:
		_joystick_touch = -1
		_joystick_position = Vector2.ZERO
		movement_changed.emit(Vector2.ZERO)
		queue_redraw()
	if index == _look_touch:
		_look_touch = -1


func _joystick_idle_center() -> Vector2:
	return Vector2(size.x * 0.135, size.y * 0.785)

func _update_joystick(position: Vector2) -> void:
	_joystick_position = _joystick_origin + (position - _joystick_origin).limit_length(JOYSTICK_RADIUS)
	_emit_movement()
	queue_redraw()

func _emit_movement() -> void:
	var offset := (_joystick_position - _joystick_origin) / JOYSTICK_RADIUS
	movement_changed.emit(Vector2(offset.x, offset.y).limit_length(1.0))

func _jump_radius() -> float:
	return clampf(size.y * 0.076, 50.0, 64.0)

func _run_radius() -> float:
	return _jump_radius() * 0.82

func _jump_center() -> Vector2:
	var radius := _jump_radius()
	return Vector2(size.x - radius * 1.48, size.y - radius * 1.62)

func _run_center() -> Vector2:
	var radius := _jump_radius()
	return Vector2(size.x - radius * 3.35, size.y - radius * 1.43)

func _draw() -> void:
	var w := size.x
	var h := size.y
	var panel_color := Color(0.035, 0.055, 0.048, 0.72)
	var primary := Color(0.88, 0.89, 0.80, 0.96)
	var secondary := Color(0.65, 0.71, 0.62, 0.84)
	var accent := Color(0.72, 0.70, 0.48, 0.95)

	draw_rect(Rect2(Vector2(22.0, 20.0), Vector2(252.0, 57.0)), panel_color, true)
	draw_rect(Rect2(Vector2(22.0, 20.0), Vector2(3.0, 57.0)), accent, true)
	draw_string(ThemeDB.fallback_font, Vector2(39.0, 43.0), "STILLHOLLOW", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 17, primary)
	draw_string(ThemeDB.fallback_font, Vector2(39.0, 62.0), "FIELD TEST 11   /   FOREST DIAGNOSTICS", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 10, secondary)
	draw_string(ThemeDB.fallback_font, Vector2(w - 24.0, 35.0), _fps_text, HORIZONTAL_ALIGNMENT_RIGHT, -1.0, 13, secondary)
	draw_string(ThemeDB.fallback_font, Vector2(w - 24.0, 52.0), _stats_text, HORIZONTAL_ALIGNMENT_RIGHT, -1.0, 10, secondary)

	var center := Vector2(w * 0.5, h * 0.5)
	draw_arc(center, 5.0, 0.0, TAU, 24, Color(0.91, 0.91, 0.81, 0.72), 1.4, true)
	draw_circle(center, 1.25, Color(0.93, 0.92, 0.82, 0.78))

	var idle_center := _joystick_idle_center()
	var stick_center := _joystick_origin if _joystick_touch != -1 else idle_center
	var knob_center := _joystick_position if _joystick_touch != -1 else idle_center
	draw_circle(stick_center, JOYSTICK_RADIUS, Color(0.03, 0.05, 0.045, 0.30))
	draw_arc(stick_center, JOYSTICK_RADIUS, 0.0, TAU, 48, Color(0.83, 0.85, 0.75, 0.42), 2.0, true)
	draw_circle(knob_center, 29.0, Color(0.79, 0.81, 0.72, 0.18))
	draw_arc(knob_center, 29.0, 0.0, TAU, 32, Color(0.90, 0.91, 0.82, 0.65), 1.7, true)

	var run_center := _run_center()
	var run_radius := _run_radius()
	draw_circle(run_center, run_radius, Color(0.05, 0.07, 0.06, 0.68))
	draw_arc(run_center, run_radius, 0.0, TAU, 48, accent if _sprinting else Color(0.83, 0.85, 0.76, 0.58), 2.0, true)
	draw_string(ThemeDB.fallback_font, run_center + Vector2(0.0, 4.5), "RUN", HORIZONTAL_ALIGNMENT_CENTER, 0.0, 12, primary)
	if _sprinting:
		draw_circle(run_center, 4.0, accent)

	var jump_center := _jump_center()
	var jump_radius := _jump_radius()
	draw_circle(jump_center, jump_radius, Color(0.04, 0.065, 0.055, 0.76))
	draw_arc(jump_center, jump_radius, 0.0, TAU, 48, Color(0.89, 0.88, 0.75, 0.83), 2.1, true)
	draw_string(ThemeDB.fallback_font, jump_center + Vector2(0.0, 4.5), "JUMP", HORIZONTAL_ALIGNMENT_CENTER, 0.0, 12, primary)

	if _joystick_touch == -1:
		draw_string(ThemeDB.fallback_font, Vector2(22.0, h - 24.0), "MOVE", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 11, Color(0.86, 0.88, 0.79, 0.72))

extends CharacterBody3D

const WALK_SPEED: float = 3.0
const RUN_SPEED: float = 4.8
const GROUND_ACCELERATION: float = 9.0
const AIR_ACCELERATION: float = 2.5
const JUMP_SPEED: float = 4.1
const LOOK_SENSITIVITY: float = 0.0027
const CAMERA_EYE_HEIGHT: float = 1.61

var movement_input: Vector2 = Vector2.ZERO
var look_delta: Vector2 = Vector2.ZERO
var sprint_enabled: bool = false
var jump_requested: bool = false

var _camera_pivot: Node3D
var _camera: Camera3D
var _footstep_player: AudioStreamPlayer
var _wind_player: AudioStreamPlayer
var _footstep_streams: Array[AudioStreamWAV] = []
var _audio_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _pitch: float = 0.0
var _jump_key_was_down: bool = false
var _bob_phase: float = 0.0
var _step_timer: float = 0.0
var _step_impulse: float = 0.0
var _landing_impulse: float = 0.0
var _was_walking: bool = false
var _footsteps_played: int = 0
var _gravity: float = 9.8

func _ready() -> void:
	_camera_pivot = get_node("CameraPivot") as Node3D
	_camera = _camera_pivot.get_node("Camera3D") as Camera3D
	_gravity = float(ProjectSettings.get_setting("physics/3d/default_gravity"))
	_audio_rng.randomize()
	_setup_footsteps()
	floor_snap_length = 0.35
	floor_max_angle = deg_to_rad(48.0)
	safe_margin = 0.03

func _setup_footsteps() -> void:
	_footstep_player = AudioStreamPlayer.new()
	_footstep_player.name = "FootstepAudio"
	_footstep_player.volume_db = -13.0
	_footstep_player.max_polyphony = 1
	add_child(_footstep_player)
	# Small procedural PCM sounds avoid a large asset dependency and are generated once.
	_footstep_streams.append(_make_footstep_stream(0))
	_footstep_streams.append(_make_footstep_stream(1))

	_wind_player = AudioStreamPlayer.new()
	_wind_player.name = "AmbientWindAudio"
	_wind_player.volume_db = -25.0
	_wind_player.stream = _make_wind_stream()
	add_child(_wind_player)
	_wind_player.play()

func _make_footstep_stream(variant: int) -> AudioStreamWAV:
	const SAMPLE_RATE: int = 22050
	const DURATION: float = 0.115
	var sample_count := int(SAMPLE_RATE * DURATION)
	var pcm := PackedByteArray()
	pcm.resize(sample_count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9029 + variant * 881
	var low_pass: float = 0.0
	for i in range(sample_count):
		var t := float(i) / float(SAMPLE_RATE)
		var progress := float(i) / float(sample_count)
		var noise := rng.randf_range(-1.0, 1.0)
		low_pass = lerpf(low_pass, noise, 0.16 if variant == 0 else 0.23)
		var envelope := pow(1.0 - progress, 1.7) * exp(-t * 3.5)
		var body_frequency := 64.0 if variant == 0 else 79.0
		var body := sin(TAU * body_frequency * t) * exp(-t * 27.0)
		var grit := low_pass * 0.42 + noise * (0.075 if variant == 0 else 0.11)
		var sample := clampf((grit + body * 0.30) * envelope, -1.0, 1.0)
		pcm.encode_s16(i * 2, int(sample * 22000.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = SAMPLE_RATE
	stream.stereo = false
	stream.data = pcm
	return stream

func _make_wind_stream() -> AudioStreamWAV:
	const SAMPLE_RATE: int = 22050
	const DURATION: float = 6.0
	var sample_count := int(SAMPLE_RATE * DURATION)
	var floats := PackedFloat32Array()
	floats.resize(sample_count)
	var rng := RandomNumberGenerator.new()
	rng.seed = 771923
	var low_noise: float = 0.0
	for i in range(sample_count):
		var t := float(i) / float(SAMPLE_RATE)
		var white_noise := rng.randf_range(-1.0, 1.0)
		low_noise = lerpf(low_noise, white_noise, 0.035)
		var slow_gust := 0.70 + 0.30 * sin(TAU * 0.19 * t + 0.8) * sin(TAU * 0.07 * t + 0.3)
		var soft_rumble := sin(TAU * 82.0 * t) * 0.045
		var sample := (low_noise * 0.78 + white_noise * 0.045 + soft_rumble) * slow_gust
		# A short edge fade prevents a click at the loop boundary.
		var edge_fade := minf(1.0, minf(float(i) / (SAMPLE_RATE * 0.18), float(sample_count - 1 - i) / (SAMPLE_RATE * 0.18)))
		floats[i] = sample * clampf(edge_fade, 0.0, 1.0)
	var pcm := PackedByteArray()
	pcm.resize(sample_count * 2)
	for i in range(sample_count):
		pcm.encode_s16(i * 2, int(clampf(floats[i], -1.0, 1.0) * 14500.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = SAMPLE_RATE
	stream.stereo = false
	stream.data = pcm
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = sample_count
	return stream

func set_movement_input(value: Vector2) -> void:
	movement_input = value.limit_length(1.0)

func add_look_delta(value: Vector2) -> void:
	look_delta += value

func request_jump() -> void:
	jump_requested = true

func set_sprinting(value: bool) -> void:
	sprint_enabled = value

func _physics_process(delta: float) -> void:
	_apply_look()
	var keyboard := Vector2(
		float(Input.is_key_pressed(KEY_D)) - float(Input.is_key_pressed(KEY_A)),
		float(Input.is_key_pressed(KEY_S)) - float(Input.is_key_pressed(KEY_W))
	)
	if keyboard.length_squared() > 0.0:
		keyboard = keyboard.normalized()

	var intent := movement_input
	if keyboard.length_squared() > 0.0:
		intent = keyboard
	var input_direction := Vector3(intent.x, 0.0, intent.y)
	input_direction = global_transform.basis * input_direction
	input_direction.y = 0.0
	if input_direction.length_squared() > 1.0:
		input_direction = input_direction.normalized()

	var is_running := sprint_enabled or Input.is_key_pressed(KEY_SHIFT)
	var speed := RUN_SPEED if is_running else WALK_SPEED
	var acceleration := GROUND_ACCELERATION if is_on_floor() else AIR_ACCELERATION
	velocity.x = move_toward(velocity.x, input_direction.x * speed, acceleration * delta)
	velocity.z = move_toward(velocity.z, input_direction.z * speed, acceleration * delta)

	var jump_key_down := Input.is_key_pressed(KEY_SPACE)
	if jump_key_down and not _jump_key_was_down:
		jump_requested = true
	_jump_key_was_down = jump_key_down
	if not is_on_floor():
		velocity.y -= _gravity * delta
	elif velocity.y < 0.0:
		velocity.y = 0.0
	if jump_requested and is_on_floor():
		velocity.y = JUMP_SPEED
	jump_requested = false

	var was_on_floor := is_on_floor()
	var impact_velocity_y := velocity.y
	move_and_slide()
	if not was_on_floor and is_on_floor():
		_landing_impulse = clampf(absf(impact_velocity_y) * 0.0015, 0.0, 0.026)
	_update_camera_motion(delta, is_running)

func _apply_look() -> void:
	if look_delta.length_squared() == 0.0:
		return
	rotate_y(-look_delta.x * LOOK_SENSITIVITY)
	_pitch = clampf(_pitch - look_delta.y * LOOK_SENSITIVITY, deg_to_rad(-78.0), deg_to_rad(78.0))
	_camera_pivot.rotation.x = _pitch
	look_delta = Vector2.ZERO

func _play_footstep(is_running: bool) -> void:
	if _footstep_streams.is_empty():
		return
	_footstep_player.stream = _footstep_streams[_footsteps_played % _footstep_streams.size()]
	_footstep_player.pitch_scale = _audio_rng.randf_range(0.94, 1.05) * (1.04 if is_running else 0.97)
	_footstep_player.play()
	_footsteps_played += 1
	_step_impulse = 0.017 if not is_running else 0.024

func _update_camera_motion(delta: float, is_running: bool) -> void:
	var horizontal_speed := Vector2(velocity.x, velocity.z).length()
	var grounded_moving := is_on_floor() and horizontal_speed > 0.45
	var step_interval := 0.32 if is_running else 0.44
	var bob_offset: float = 0.0
	var sway_x: float = 0.0
	var roll_target: float = 0.0

	if grounded_moving:
		if not _was_walking:
			_step_timer = step_interval * 0.45
		else:
			_step_timer -= delta
		if _step_timer <= 0.0:
			_play_footstep(is_running)
			_step_timer = step_interval
		_bob_phase += delta * TAU / step_interval
		var bob_strength := 0.021 if not is_running else 0.029
		bob_offset = sin(_bob_phase) * bob_strength
		sway_x = sin(_bob_phase * 0.5) * (0.006 if not is_running else 0.009)
		roll_target = sin(_bob_phase * 0.5) * (0.0022 if not is_running else 0.0032)
	else:
		_step_timer = 0.0

	_was_walking = grounded_moving
	_step_impulse = move_toward(_step_impulse, 0.0, delta * 0.11)
	_landing_impulse = move_toward(_landing_impulse, 0.0, delta * 0.18)
	var target_y := CAMERA_EYE_HEIGHT + bob_offset - _step_impulse - _landing_impulse
	_camera_pivot.position.y = lerpf(_camera_pivot.position.y, target_y, minf(1.0, delta * 12.0))
	_camera_pivot.position.x = lerpf(_camera_pivot.position.x, sway_x, minf(1.0, delta * 8.0))
	_camera_pivot.rotation.z = lerpf(_camera_pivot.rotation.z, roll_target, minf(1.0, delta * 8.0))
	# Preserve the smooth sprint FOV effect already validated on the phone.
	_camera.fov = lerpf(_camera.fov, 80.0 if is_running else 76.0, minf(1.0, delta * 4.0))

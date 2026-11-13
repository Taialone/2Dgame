extends Node
## Original, pre-rendered atmosphere. This node never alters global audio buses.
## The owner calls update_footsteps with actual movement and pauses it with the game.

const AUDIO_ROOT := "res://assets/audio/"
var muted := false
var audio_paused := false
var _started := false
var _age := 0.0
var _step_time := 0.0
var _distant_time := 19.0
var _step_index := 0
var _rng := RandomNumberGenerator.new()
var _rain: AudioStreamPlayer
var _wind: AudioStreamPlayer
var _distant: AudioStreamPlayer
var _steps: Array[AudioStreamPlayer] = []
var _players: Array[AudioStreamPlayer] = []
var _footsteps: Array[AudioStreamWAV] = []

func start() -> void:
	if _started or Engine.is_editor_hint() or DisplayServer.get_name() == "headless":
		return
	if not is_inside_tree():
		return
	_rng.seed = 4107
	_rain = _create_player("RainOnAsphalt", "rain.wav", -80.0, true)
	_wind = _create_player("WindThroughTrees", "wind.wav", -80.0, true)
	_distant = _create_player("DistantLooseMetal", "distant_creak.wav", -21.0)
	for index in 3:
		var step := load(AUDIO_ROOT + "wet_step_%d.wav" % index) as AudioStreamWAV
		if step != null:
			_footsteps.append(step)
	for index in 2:
		var voice := AudioStreamPlayer.new()
		voice.name = "Footstep%d" % index
		voice.volume_db = -17.0
		add_child(voice)
		_steps.append(voice)
		_players.append(voice)
	_started = true
	_rain.play()
	_wind.play()
	_apply_pause()

func _create_player(node_name: String, filename: String, gain: float, looping := false) -> AudioStreamPlayer:
	var voice := AudioStreamPlayer.new()
	voice.name = node_name
	# Duplicate the resource so loop settings never mutate a shared imported asset.
	var imported := load(AUDIO_ROOT + filename) as AudioStreamWAV
	if imported != null:
		var stream := imported.duplicate() as AudioStreamWAV
		if looping:
			stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
			stream.loop_begin = 0
			stream.loop_end = int(round(stream.get_length() * stream.mix_rate))
		voice.stream = stream
	voice.volume_db = gain
	add_child(voice)
	_players.append(voice)
	return voice

func _process(delta: float) -> void:
	if not _started or muted or audio_paused:
		return
	_age += delta
	# Fade in gently, with a very slow wind swell beneath a constant rain bed.
	var fade := clampf(_age / 2.8, 0.001, 1.0)
	_rain.volume_db = -11.0 + linear_to_db(fade)
	_wind.volume_db = -14.0 + sin(_age * 0.11) * 1.8 + linear_to_db(fade)
	_distant_time -= delta
	if _distant_time <= 0.0:
		_distant.pitch_scale = _rng.randf_range(0.86, 1.05)
		_distant.volume_db = _rng.randf_range(-24.0, -20.0)
		_distant.play()
		_distant_time = _rng.randf_range(26.0, 43.0)

func set_muted(value: bool) -> void:
	muted = value
	_apply_pause()

func set_paused(value: bool) -> void:
	audio_paused = value
	if value:
		_step_time = 0.0
	_apply_pause()

func _apply_pause() -> void:
	for voice in _players:
		voice.stream_paused = muted or audio_paused

func update_footsteps(delta: float, walking: bool, sprinting: bool) -> void:
	if not _started or muted or audio_paused or not walking:
		_step_time = 0.0
		return
	if _footsteps.is_empty():
		return
	_step_time -= delta
	if _step_time > 0.0:
		return
	var voice := _steps[_step_index % _steps.size()]
	voice.stream = _footsteps[_rng.randi_range(0, _footsteps.size() - 1)]
	voice.pitch_scale = _rng.randf_range(0.91, 1.1)
	voice.volume_db = (-13.5 if sprinting else -17.0) + _rng.randf_range(-1.3, 0.6)
	voice.play()
	_step_index += 1
	_step_time = 0.31 if sprinting else 0.49

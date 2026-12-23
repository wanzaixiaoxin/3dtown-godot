# ref: GF7, GF10 | 程序化环境音与音效：昼夜底噪/雨声/鸟鸣/虫鸣 + 脚步 + 互动提示音（纯代码合成，零外部音频依赖）
extends Node

const RATE: int = 22050

var _amb_a: AudioStreamPlayer
var _amb_b: AudioStreamPlayer
var _amb_front: int = 0
var _fade_t: float = 1.0
var _amb_target: String = ""

var _sfx: Array[AudioStreamPlayer] = []
var _sfx_cursor: int = 0
var _step_player: AudioStreamPlayer
var _step_timer: float = 0.0

var _day_loop: AudioStreamWAV
var _rain_loop: AudioStreamWAV
var _night_loop: AudioStreamWAV
var _step_wav: AudioStreamWAV
var _chime_wav: AudioStreamWAV
var _drop_wav: AudioStreamWAV
var _pet_wav: AudioStreamWAV
var _bird_wav: AudioStreamWAV
var _cricket_wav: AudioStreamWAV

var _player: CharacterBody3D
var _chirp_timer: float = 3.0
var _last_pos: Vector3 = Vector3.ZERO
var _has_last_pos: bool = false
var footsteps_played: int = 0


func setup(player: CharacterBody3D) -> void:
	_player = player
	_day_loop = _make_noise_loop(6.0, 0.055, 0.42, 0)
	_rain_loop = _make_noise_loop(5.5, 0.22, 0.30, 1)
	_night_loop = _make_noise_loop(6.0, 0.04, 0.28, 0)
	_step_wav = _make_footstep()
	_chime_wav = _make_chime(660.0, 990.0, 0.36)
	_drop_wav = _make_drop()
	_pet_wav = _make_chime(880.0, 1320.0, 0.22)
	_bird_wav = _make_chime(2400.0, 3100.0, 0.16)
	_cricket_wav = _make_cricket()

	_amb_a = _new_player()
	_amb_b = _new_player()
	_step_player = _new_player()
	for i in range(6):
		_sfx.append(_new_player())
	GameState.settings_changed.connect(_apply_volume)
	GameState.inspector_toggled.connect(_on_inspector_audio)
	_start_initial_ambient()
	_apply_volume()


func _new_player() -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	add_child(p)
	return p


func _on_inspector_audio(_open: bool) -> void:
	_apply_volume()


func _current_mood() -> String:
	if GameState.weather == "rain":
		return "rain"
	if GameState.current_time == "night":
		return "night"
	return "day"


func _loop_for(mood: String) -> AudioStreamWAV:
	match mood:
		"rain":
			return _rain_loop
		"night":
			return _night_loop
	return _day_loop


func _start_initial_ambient() -> void:
	_amb_target = _current_mood()
	_active_idx = 0
	_amb_a.stream = _loop_for(_amb_target)
	_amb_a.volume_db = _amb_gain_db()
	if GameState.sound_enabled and _amb_target != "":
		_safe_play(_amb_a)


func _amb_gain_db() -> float:
	return linear_to_db(maxf(GameState.volume, 0.0001) * 0.55)


func _process(delta: float) -> void:
	if _amb_a == null:
		return
	var mood: String = _current_mood()
	if mood != _amb_target:
		_amb_target = mood
		if GameState.sound_enabled:
			_switch_ambient(mood)
		elif not GameState.sound_enabled:
			_amb_a.stop()
			_amb_b.stop()

	if not GameState.sound_enabled or GameState.inspector_open:
		if _amb_a.playing:
			_amb_a.stop()
		if _amb_b.playing:
			_amb_b.stop()
	elif not _amb_a.playing and not _amb_b.playing:
		_amb_a.stream = _loop_for(_amb_target)
		_amb_a.volume_db = _amb_gain_db()
		_safe_play(_amb_a)

	_chirp_timer -= delta
	if _chirp_timer <= 0.0:
		_chirp_timer = randf_range(3.5, 8.0)
		if GameState.sound_enabled and GameState.weather == "clear" and not GameState.inspector_open:
			if GameState.current_time in ["morning", "noon", "afternoon"]:
				play_bird()
			elif GameState.current_time == "night":
				play_cricket()


var _active_idx: int = 0

func _switch_ambient(mood: String) -> void:
	var old_p: AudioStreamPlayer = _amb_a if _active_idx == 0 else _amb_b
	var new_p: AudioStreamPlayer = _amb_b if _active_idx == 0 else _amb_a
	new_p.stream = _loop_for(mood)
	new_p.volume_db = -60.0
	_safe_play(new_p)
	_active_idx = 1 - _active_idx
	var tw: Tween = create_tween()
	tw.set_parallel(true)
	tw.tween_property(old_p, "volume_db", -60.0, 1.3)
	tw.tween_property(new_p, "volume_db", _amb_gain_db(), 1.3)
	tw.chain().tween_callback(old_p.stop)


func _apply_volume() -> void:
	if not GameState.sound_enabled or GameState.inspector_open:
		if _amb_a != null:
			_amb_a.stop()
		if _amb_b != null:
			_amb_b.stop()
		return
	if _amb_a == null:
		return
	var cur_p: AudioStreamPlayer = _amb_a if _active_idx == 0 else _amb_b
	if not cur_p.playing:
		cur_p.stream = _loop_for(_current_mood())
		_safe_play(cur_p)
	cur_p.volume_db = _amb_gain_db()
	if _step_player != null:
		_step_player.volume_db = linear_to_db(maxf(GameState.volume, 0.0001) * 0.32)


func _play_sfx(wav: AudioStreamWAV, gain: float = 0.45, pitch: float = 1.0) -> void:
	if not GameState.sound_enabled or wav == null or _sfx.is_empty():
		return
	var p: AudioStreamPlayer = _sfx[_sfx_cursor]
	_sfx_cursor = (_sfx_cursor + 1) % _sfx.size()
	p.stream = wav
	p.pitch_scale = pitch
	p.volume_db = linear_to_db(maxf(GameState.volume, 0.0001) * gain)
	_safe_play(p)


func play_interact_chime() -> void:
	_play_sfx(_chime_wav, 0.45)


func play_feed_splash() -> void:
	_play_sfx(_drop_wav, 0.5)


func play_pet_sound() -> void:
	_play_sfx(_pet_wav, 0.38, randf_range(0.95, 1.1))


func play_bird() -> void:
	_play_sfx(_bird_wav, 0.12, randf_range(0.9, 1.15))


func play_cricket() -> void:
	_play_sfx(_cricket_wav, 0.14)


func _physics_process(delta: float) -> void:
	if _player == null or _step_player == null:
		return
	if GameState.view_mode != GameState.ViewMode.FP or GameState.sitting or GameState.inspector_open:
		_has_last_pos = false
		return
	var pos: Vector3 = _player.global_position
	if not _has_last_pos:
		_last_pos = pos
		_has_last_pos = true
		return
	var moved: Vector3 = pos - _last_pos
	_last_pos = pos
	if not _player.is_on_floor():
		return
	var horiz: Vector2 = Vector2(moved.x, moved.z)
	if horiz.length() < 0.002:
		return
	_step_timer -= delta
	if _step_timer <= 0.0:
		var speed: float = horiz.length() / maxf(delta, 0.001)
		_step_timer = clampf(0.85 / maxf(speed, 0.5), 0.25, 0.6)
		footsteps_played += 1
		if GameState.sound_enabled:
			_step_player.stream = _step_wav
			_step_player.pitch_scale = randf_range(0.88, 1.12)
			_step_player.volume_db = linear_to_db(maxf(GameState.volume, 0.0001) * 0.32)
			_safe_play(_step_player)


# ---------- WAV 合成 ----------

func _to_wav(samples: PackedFloat32Array, loop: bool) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in range(samples.size()):
		var v: float = clampf(samples[i], -1.0, 1.0)
		data.encode_s16(i * 2, int(round(v * 32767.0)))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = data
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = samples.size()
	return wav


# 循环噪声底：生成 N+F 连续样本，对前 F 样本做重叠交叉淡化后截断循环
func _make_noise_loop(seconds: float, lp_alpha: float, gain: float, brighten: int) -> AudioStreamWAV:
	var n: int = int(seconds * float(RATE))
	var fade: int = int(0.35 * float(RATE))
	var total: int = n + fade
	var raw := PackedFloat32Array()
	raw.resize(total)
	var lp: float = 0.0
	var lp2: float = 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = int(seconds * 1000.0) + brighten * 77
	for i in range(total):
		var w: float = rng.randf_range(-1.0, 1.0)
		lp += lp_alpha * (w - lp)
		lp2 += (lp_alpha * 2.2) * (lp - lp2)
		var sample: float = lp2 * gain
		if brighten == 1:
			# 雨声：叠加高频细颗粒滴水感
			sample += w * 0.035 * maxf(0.0, lp * 8.0)
		raw[i] = sample
	var out := PackedFloat32Array()
	out.resize(n)
	for i in range(fade):
		var t: float = float(i) / float(fade)
		out[i] = raw[i] * t + raw[n + i] * (1.0 - t)
	for i in range(fade, n):
		out[i] = raw[i]
	return _to_wav(out, true)


func _make_footstep() -> AudioStreamWAV:
	var n: int = int(0.085 * float(RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var lp: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(n)
		var env: float = exp(-t * 7.0) * (1.0 - t)
		lp += 0.18 * (rng.randf_range(-1.0, 1.0) - lp)
		out[i] = (lp * 0.85 + sin(TAU * 95.0 * float(i) / float(RATE)) * 0.25) * env * 0.7
	return _to_wav(out, false)


func _make_chime(f1: float, f2: float, seconds: float) -> AudioStreamWAV:
	var n: int = int(seconds * float(RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	for i in range(n):
		var t: float = float(i) / float(RATE)
		var f: float = lerpf(f1, f2, clampf(t * 3.0, 0.0, 1.0))
		var env: float = minf(t * 40.0, 1.0) * exp(-t * 9.0)
		out[i] = sin(TAU * f * t) * env * 0.5 + sin(TAU * f * 2.0 * t) * env * 0.12
	return _to_wav(out, false)


func _make_drop() -> AudioStreamWAV:
	var n: int = int(0.32 * float(RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	var phase: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(RATE)
		var f: float = 520.0 - 320.0 * (t / 0.32)
		phase += TAU * f / float(RATE)
		var env: float = sin(PI * t / 0.32) * exp(-t * 6.0)
		out[i] = sin(phase) * env * 0.55
	return _to_wav(out, false)


func _make_cricket() -> AudioStreamWAV:
	var n: int = int(0.45 * float(RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	for i in range(n):
		var t: float = float(i) / float(RATE)
		var pulse: float = 1.0 if fposmod(t, 0.075) < 0.042 else 0.0
		var env: float = pulse * sin(PI * t / 0.45)
		out[i] = sin(TAU * 4200.0 * t) * env * 0.35
	return _to_wav(out, false)


func _exit_tree() -> void:
	for child in get_children():
		if child is AudioStreamPlayer:
			var p := child as AudioStreamPlayer
			p.stop()
			p.stream = null


func _safe_play(player: AudioStreamPlayer) -> void:
	if DisplayServer.get_name() == "headless":
		return
	player.play()

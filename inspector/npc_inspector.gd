# ref: GF6 | NPC 观察室：独立/内嵌两用工作室，单独观察人物/动物建模、步态、材质与动作
# 内嵌入口：游戏内顶部「观察(O)」按钮；独立入口：inspect_npc.bat 或直接运行本场景。
extends Node3D

const _STYLE = preload("res://npc/human_style.gd")
const _ANIMAL = preload("res://npc/animal_style.gd")

const UI_BG := Color(0.10, 0.11, 0.13, 0.90)
const UI_BORDER := Color(0.82, 0.72, 0.52, 0.35)
const UI_TEXT := Color(0.95, 0.93, 0.88, 1.0)
const UI_GOLD := Color(1.0, 0.82, 0.46, 1.0)
const UI_IDLE := Color(0.86, 0.86, 0.86, 1.0)

const CITY_PAUSE_NODES: Array[String] = [
	"City", "Ground", "PedestrianStreet", "Scenery", "Traffic",
	"NPCs", "Lights", "Player", "CameraRig", "Interaction",
]

const MODEL_CHOICES: Array = [
	{"label": "人物 · 男休闲", "file": "char_male_casual.glb", "human": true, "h": 1.72},
	{"label": "人物 · 女休闲", "file": "char_female_casual.glb", "human": true, "h": 1.70},
	{"label": "人物 · 男长袖", "file": "char_male_longsleeve.glb", "human": true, "h": 1.75},
	{"label": "动物 · 牛", "file": "Cow.glb", "human": false, "h": 1.45},
	{"label": "动物 · 羊", "file": "Sheep.glb", "human": false, "h": 0.82},
	{"label": "动物 · 猪", "file": "Pig.glb", "human": false, "h": 0.68},
	{"label": "动物 · 马", "file": "Horse.glb", "human": false, "h": 1.78},
	{"label": "动物 · 狗", "file": "Pug.glb", "human": false, "h": 0.33},
	{"label": "动物 · 狐", "file": "animal_fox.glb", "human": false, "h": 0.38},
	{"label": "动物 · 鸟", "file": "animal_bird.glb", "human": false, "h": 0.26},
]

var _standalone: bool = false
var _active: bool = false
var _studio_root: Node3D
var _stage_holder: Node3D
var _camera: Camera3D
var _sun: DirectionalLight3D
var _ui_layer: CanvasLayer

var _actors: Array[Dictionary] = []
var _model_index: int = 0
var _compare_mode: bool = false
var _style_epoch: int = 0
var _cur_clip: String = ""
var _speed_scale: float = 1.0
var _paused: bool = false
var _move_mode: bool = false
var _patrol_dir: float = -1.0
var _stage_height: float = 1.72
var _stage_span: float = 1.72

var _orbit_yaw: float = 0.38
var _orbit_pitch: float = -0.10
var _orbit_dist: float = 4.0
var _look_height: float = 0.9
var _sun_angle: float = 35.0
var _dragging: bool = false
var _ui_accum: float = 0.0
var _saved_city_nodes: Array[Dictionary] = []

var _model_dropdown: OptionButton
var _clip_dropdown: OptionButton
var _compare_btn: Button
var _outfit_btn: Button
var _swatch_box: HBoxContainer
var _swatches: Array[ColorRect] = []
var _pause_btn: Button
var _speed_label: Label
var _speed_slider: HSlider
var _move_btn: Button
var _info_label: Label


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_standalone = (get_parent() == get_tree().root) or (get_tree().current_scene == self)
	_build_studio()
	_build_ui()
	GameState.inspector_toggled.connect(_on_inspector_toggled)
	if _standalone:
		_activate()
	else:
		_studio_root.visible = false
		_ui_layer.visible = false
		set_process(false)
		set_process_unhandled_input(false)


func is_active() -> bool:
	return _active


func actor_count() -> int:
	return _actors.size()


func current_actors() -> Array[Dictionary]:
	return _actors


func select_model_index(index: int) -> void:
	if index < 0 or index >= MODEL_CHOICES.size():
		return
	_model_index = index
	if _model_dropdown != null and _model_dropdown.selected != index:
		_model_dropdown.select(index)
	_respawn_actors()


func toggle_compare() -> void:
	_compare_mode = not _compare_mode
	_respawn_actors()


func randomize_outfits() -> void:
	if not bool(MODEL_CHOICES[_model_index]["human"]):
		apply_camera_preset("full")
		return
	for i in range(_actors.size()):
		var a: Dictionary = _actors[i]
		var file: String = a["file"]
		var palette: Dictionary = _STYLE.random_palette(file.contains("female"))
		a["palette"] = palette
		_STYLE.apply_palette_to_node(a["root"] as Node3D, file, palette, Assets)
	_refresh_swatches()


func set_playback_speed(v: float) -> void:
	_speed_scale = clampf(v, 0.05, 3.0)
	if _speed_slider != null and absf(_speed_slider.value - _speed_scale) > 0.001:
		_speed_slider.set_value_no_signal(_speed_scale)
	_apply_play_state()


func toggle_pause() -> void:
	_paused = not _paused
	_apply_play_state()


func step_frame(seconds: float = 0.1) -> void:
	_paused = true
	for a in _actors:
		var ap: AnimationPlayer = a["ap"] as AnimationPlayer
		if ap != null and ap.current_animation != "":
			ap.speed_scale = 1.0
			ap.advance(seconds)
	_apply_play_state()


func play_preset_clip(preset: String) -> bool:
	if _actors.is_empty():
		return false
	var chosen: String = ""
	for a in _actors:
		var ap: AnimationPlayer = a["ap"] as AnimationPlayer
		if ap == null:
			continue
		var clip: String = _clip_for_preset(a, preset)
		if clip != "":
			chosen = clip
			ap.play(clip, 0.15)
			ap.speed_scale = _speed_scale
			ap.speed_scale = (0.0 if _paused else _speed_scale)
	_cur_clip = chosen
	_refresh_clip_dropdown_selection()
	return chosen != ""


func apply_camera_preset(kind: String) -> void:
	var mult: float = 1.45 if _compare_mode else 1.0
	match kind:
		"portrait":
			_look_height = _stage_height * 0.80
			_orbit_dist = maxf(1.05, _stage_height * 1.05) * mult
			_orbit_pitch = -0.06
			_orbit_yaw = 0.25
		"feet":
			_look_height = _stage_height * 0.16
			_orbit_dist = maxf(1.1, _stage_height * 1.05) * mult
			_orbit_pitch = -0.22
			_orbit_yaw = 0.30
		_:
			_look_height = _stage_height * 0.52
			_orbit_dist = maxf(1.15, _stage_span * 2.35) * mult
			_orbit_pitch = -0.10
			_orbit_yaw = 0.38
	_update_camera()


func _on_inspector_toggled(open: bool) -> void:
	if open:
		_activate()
	else:
		_deactivate()


func _activate() -> void:
	if _active:
		return
	_active = true
	set_process(true)
	set_process_unhandled_input(true)
	_studio_root.visible = true
	_ui_layer.visible = true
	_camera.current = true
	_saved_city_nodes.clear()
	if not _standalone:
		var main: Node = get_parent()
		GameState.set_interact_prompt("")
		GameState.close_dialog()
		GameState.set_help_open(false)
		for nm in CITY_PAUSE_NODES:
			var n: Node = main.get_node_or_null(nm)
			if n != null:
				_saved_city_nodes.append({
					"node": n,
					"vis": (n as Node3D).visible if n is Node3D else true,
					"proc": n.is_processing(),
					"phys": n.is_physics_processing(),
				})
				if n is Node3D:
					(n as Node3D).visible = false
				n.set_process(false)
				n.set_physics_process(false)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	if _actors.is_empty():
		_respawn_actors()
	apply_camera_preset("full")


func _deactivate() -> void:
	if not _active:
		return
	_active = false
	_dragging = false
	_studio_root.visible = false
	_ui_layer.visible = false
	_camera.current = false
	if not _standalone:
		for rec in _saved_city_nodes:
			var n: Node = rec["node"]
			if is_instance_valid(n):
				if n is Node3D:
					(n as Node3D).visible = bool(rec["vis"])
				n.set_process(bool(rec["proc"]))
				n.set_physics_process(bool(rec["phys"]))
		_saved_city_nodes.clear()
		GameState.view_changed.emit(GameState.view_mode)
		GameState.settings_changed.emit()
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE if GameState.view_mode != GameState.ViewMode.FP else Input.MOUSE_MODE_CAPTURED)
	else:
		GameState.inspector_open = false
	set_process(false)
	set_process_unhandled_input(false)


func _unhandled_input(event: InputEvent) -> void:
	if not _active:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var k: InputEventKey = event as InputEventKey
		if k.keycode == KEY_ESCAPE or k.keycode == KEY_O:
			if _standalone:
				get_tree().quit(0)
			else:
				GameState.set_inspector_open(false)
			get_viewport().set_input_as_handled()
			return
		if k.keycode == KEY_SPACE:
			toggle_pause()
			get_viewport().set_input_as_handled()
			return
		if k.keycode == KEY_TAB:
			select_model_index((_model_index + 1) % MODEL_CHOICES.size())
			get_viewport().set_input_as_handled()
			return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT:
			_dragging = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_orbit_dist = clampf(_orbit_dist * 0.9, 0.5, 14.0)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_orbit_dist = clampf(_orbit_dist * 1.1, 0.5, 14.0)
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		_orbit_yaw -= mm.relative.x * 0.0075
		_orbit_pitch = clampf(_orbit_pitch + mm.relative.y * 0.006, -1.25, 1.15)


# ---------- 舞台与灯光 ----------

func _build_studio() -> void:
	_studio_root = Node3D.new()
	_studio_root.name = "StudioRoot"
	add_child(_studio_root)

	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.135, 0.145, 0.165, 1.0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.78, 0.80, 0.86, 1.0)
	env.ambient_light_energy = 0.58
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.glow_enabled = false
	env.fog_enabled = false
	we.environment = env
	_studio_root.add_child(we)

	_sun = DirectionalLight3D.new()
	_sun.name = "StudioKeyLight"
	_sun.light_color = Color(1.0, 0.97, 0.92, 1.0)
	_sun.light_energy = 1.35
	_sun.shadow_enabled = true
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	_sun.directional_shadow_max_distance = 24.0
	_sun.rotation_degrees = Vector3(-42.0, _sun_angle, 0.0)
	_studio_root.add_child(_sun)

	var rim := DirectionalLight3D.new()
	rim.name = "StudioRimLight"
	rim.light_color = Color(0.82, 0.90, 1.0, 1.0)
	rim.light_energy = 0.42
	rim.shadow_enabled = false
	rim.rotation_degrees = Vector3(-28.0, -135.0, 0.0)
	_studio_root.add_child(rim)

	var floor_box := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(8.0, 0.18, 8.0)
	floor_box.mesh = bm
	floor_box.position = Vector3(0.0, -0.09, 0.0)
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.30, 0.32, 0.36, 1.0)
	fm.roughness = 0.88
	floor_box.material_override = fm
	_studio_root.add_child(floor_box)

	# 0.5m 标尺网格：台面 8×8m，16 格 × 16 格（纹理每格 64px 含 4 格）
	var grid_plane := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(8.0, 8.0)
	grid_plane.mesh = pm
	grid_plane.position = Vector3(0.0, 0.004, 0.0)
	grid_plane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var gm := StandardMaterial3D.new()
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm.albedo_texture = _make_grid_texture()
	gm.uv1_scale = Vector3(4.0, 4.0, 1.0)
	gm.cull_mode = BaseMaterial3D.CULL_DISABLED
	grid_plane.material_override = gm
	_studio_root.add_child(grid_plane)

	_stage_holder = Node3D.new()
	_stage_holder.name = "StageHolder"
	_studio_root.add_child(_stage_holder)

	_camera = Camera3D.new()
	_camera.name = "InspectorCamera"
	_camera.fov = 42.0
	_camera.near = 0.03
	_camera.far = 120.0
	_studio_root.add_child(_camera)


func _make_grid_texture() -> ImageTexture:
	var img := Image.create(256, 256, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var line_col := Color(0.85, 0.90, 0.95, 0.24)
	for k in range(4):
		var p: int = k * 64
		img.fill_rect(Rect2(p, 0, 2, 256), line_col)
		img.fill_rect(Rect2(0, p, 256, 2), line_col)
	return ImageTexture.create_from_image(img)


func _respawn_actors() -> void:
	for c in _stage_holder.get_children():
		_stage_holder.remove_child(c)
		c.free()
	_actors.clear()
	_cur_clip = ""

	var spec: Dictionary = MODEL_CHOICES[_model_index]
	var file: String = str(spec["file"])
	var is_human: bool = bool(spec["human"])
	var h: float = float(spec["h"])
	_stage_height = h
	_stage_span = h if is_human else maxf(h, _ANIMAL.size_for(file).z)
	_move_mode = false
	_patrol_dir = -1.0

	var count: int = 3 if _compare_mode else 1
	var spacing: float = 1.35 if is_human else maxf(1.35, _ANIMAL.size_for(file).x * 2.0)
	var xs: Array = [-spacing, 0.0, spacing] if count == 3 else [0.0]
	var sv: Vector3 = Vector3.ONE
	var yoff: float = 0.0
	if not is_human:
		sv = _ANIMAL.scale_vec_for(Assets.measure(file).size, file)
		yoff = float(_ANIMAL.SPECS[file].get("yaw_off", 0.0))
	for i in range(count):
		var px: float = float(xs[i])
		var node: Node3D = Assets.instance_model(file, _stage_holder, Vector3(px, 0.0, 0.0), 0.0, h, "", sv if not is_human else Vector3.ZERO)
		if node == null:
			continue
		var palette: Dictionary = {}
		if is_human:
			if _style_epoch == 0:
				palette = _STYLE.make_palette(i + 3, file.contains("female"))
			else:
				palette = _STYLE.random_palette(file.contains("female"))
			_STYLE.apply_palette_to_node(node, file, palette, Assets)
		else:
			node.transform = Transform3D(Basis(Vector3.UP, yoff) * Basis.from_scale(sv), Vector3(px, node.position.y, 0.0))
			_ANIMAL.apply_coat(node, file, Assets)
			Assets.fix_animal_node_scale_tracks(node, file)
		var ap: AnimationPlayer = node.find_child("AnimationPlayer", true, false) as AnimationPlayer
		_actors.append({
			"root": node,
			"ap": ap,
			"file": file,
			"human": is_human,
			"base_x": px,
			"base_y": node.position.y,
			"scale_vec": sv,
			"yaw_off": yoff,
			"palette": palette,
			"height": h,
		})

	_populate_clip_dropdown()
	_refresh_model_buttons()
	_refresh_swatches()
	play_preset_clip("walk" if is_human else "auto")
	apply_camera_preset("full")
	_update_info()


# ---------- 动作与播放 ----------

func _human_clips_map(file: String, ap: AnimationPlayer) -> Dictionary:
	var m: Dictionary = {}
	var prefix: String = "HumanArmature|HumanArmature|" + ("Female_" if file.contains("female") else "Man_")
	for a in ap.get_animation_list():
		if not a.begins_with(prefix):
			continue
		var low: String = a.to_lower()
		if low.ends_with("idle"):
			m["idle"] = a
		elif low.ends_with("walk"):
			m["walk"] = a
		elif low.ends_with("run"):
			m["run"] = a
		elif low.ends_with("standing"):
			m["standing"] = a
			m["stand_up"] = a
		elif low.ends_with("clapping"):
			m["clapping"] = a
		elif low.ends_with("sitting"):
			m["sitting"] = a
	return m


func _clip_for_preset(a: Dictionary, preset: String) -> String:
	var ap: AnimationPlayer = a["ap"] as AnimationPlayer
	if ap == null:
		return ""
	var file: String = str(a["file"])
	var is_human: bool = bool(a["human"])
	if preset == "auto":
		for pref in ["walk", "idle"]:
			var c: String = _clip_for_preset(a, pref)
			if c != "":
				return c
		for list_clip in _usable_clips(ap):
			return list_clip
		return ""
	if is_human:
		var hm: Dictionary = _human_clips_map(file, ap)
		if hm.has(preset):
			return str(hm[preset])
		if preset == "run" and hm.has("walk"):
			return str(hm["walk"])
		if hm.has("idle"):
			return str(hm["idle"])
		return ""
	# 动物模型：后缀取自共享 SPECS（如狐狸真步态是 ArmatureAction_001 而不是静态 Walk）
	var sp: Dictionary = _ANIMAL.SPECS.get(file, {}) as Dictionary
	var idles: Array = sp.get("idles", ["Idle"]) as Array
	var idle_suf: String = str(idles[0]) if idles.size() > 0 else "Idle"
	var suffix_map: Dictionary = {"walk": str(sp.get("walk", "Walk")), "run": str(sp.get("run", "Run")), "idle": idle_suf}
	var suffix: String = str(suffix_map.get(preset, idle_suf))
	for a_name in ap.get_animation_list():
		if a_name.to_lower().ends_with("|" + suffix.to_lower()):
			var an: Animation = ap.get_animation(a_name)
			if an != null and an.length > 0.2:
				return a_name
	if preset == "walk":
		for a_name in ap.get_animation_list():
			if a_name.to_lower().contains("action") and ap.get_animation(a_name).length > 0.2:
				return a_name
	return _clip_for_preset(a, "idle") if preset != "idle" else _first_usable(ap)


func _first_usable(ap: AnimationPlayer) -> String:
	for a_name in _usable_clips(ap):
		return a_name
	return ""


func _usable_clips(ap: AnimationPlayer) -> Array[String]:
	var out: Array[String] = []
	for a_name in ap.get_animation_list():
		var low: String = a_name.to_lower()
		if low.contains("death"):
			continue
		# 只保留 HumanArmature 或 Armature 主体片段，避免大量 0 关键帧空片段
		if not (a_name.begins_with("HumanArmature") or a_name.begins_with("Armature|")):
			continue
		var an: Animation = ap.get_animation(a_name)
		if an != null and an.length > 0.05:
			out.append(a_name)
	out.sort()
	return out


func _apply_play_state() -> void:
	for a in _actors:
		var ap: AnimationPlayer = a["ap"] as AnimationPlayer
		if ap == null:
			continue
		ap.speed_scale = (0.0 if _paused else _speed_scale)
	if _pause_btn != null:
		_pause_btn.text = "继续播放 (Space)" if _paused else "暂停定格 (Space)"
	if _speed_label != null:
		_speed_label.text = "%.2fx" % _speed_scale


func _populate_clip_dropdown() -> void:
	if _clip_dropdown == null or _actors.is_empty():
		return
	_clip_dropdown.clear()
	var ap: AnimationPlayer = _actors[0]["ap"] as AnimationPlayer
	var usable: Array[String] = _usable_clips(ap)
	for i in range(usable.size()):
		var short_name: String = usable[i].get_slice("|", usable[i].get_slice_count("|") - 1)
		_clip_dropdown.add_item("%s (%.1fs)" % [short_name, ap.get_animation(usable[i]).length], i)
		_clip_dropdown.set_item_metadata(i, usable[i])


func _refresh_clip_dropdown_selection() -> void:
	if _clip_dropdown == null:
		return
	for i in range(_clip_dropdown.item_count):
		if str(_clip_dropdown.get_item_metadata(i)) == _cur_clip:
			_clip_dropdown.select(i)
			return


func _on_clip_selected(idx: int) -> void:
	if idx < 0 or idx >= _clip_dropdown.item_count or _actors.is_empty():
		return
	var clip: String = str(_clip_dropdown.get_item_metadata(idx))
	_cur_clip = clip
	for a in _actors:
		var ap: AnimationPlayer = a["ap"] as AnimationPlayer
		if ap != null:
			ap.play(clip, 0.15)
			ap.speed_scale = _speed_scale
			ap.speed_scale = (0.0 if _paused else _speed_scale)


func _process(delta: float) -> void:
	if not _active:
		return
	# 舞台走动对照：按自然步速 × 倍速前后往返，检验脚与地面的接触关系
	if _move_mode and not _paused:
		for a in _actors:
			var root: Node3D = a["root"] as Node3D
			var file: String = str(a["file"])
			var sp: Dictionary = _ANIMAL.SPECS.get(file, {}) as Dictionary
			var nat_v: float = (1.55 * (float(a["height"]) / 1.72)) if bool(a["human"]) else float(sp.get("nat_walk", 0.8))
			root.position.z += _patrol_dir * nat_v * _speed_scale * delta
			root.position.x = lerpf(root.position.x, float(a["base_x"]), minf(1.0, delta * 4.0))
			root.position.y = float(a["base_y"])
			var target_yaw: float = 0.0 if _patrol_dir > 0.0 else PI
			root.rotation.y = lerp_angle(root.rotation.y, target_yaw, minf(1.0, delta * 6.0))
			if not bool(a["human"]):
				root.transform.basis = Basis(Vector3.UP, root.rotation.y + float(a["yaw_off"])) * Basis.from_scale(a["scale_vec"] as Vector3)
		_patrol_boundary_check()
	elif not _move_mode:
		# 从走动切回原地时慢慢回到各自站位
		for a in _actors:
			var root: Node3D = a["root"] as Node3D
			root.position.x = lerpf(root.position.x, float(a["base_x"]), minf(1.0, delta * 6.0))
			root.position.z = move_toward(root.position.z, 0.0, delta * 3.0)
			root.position.y = float(a["base_y"])
			root.rotation.y = lerp_angle(root.rotation.y, 0.0, minf(1.0, delta * 5.0))
			if not bool(a["human"]):
				root.transform.basis = Basis(Vector3.UP, root.rotation.y + float(a["yaw_off"])) * Basis.from_scale(a["scale_vec"] as Vector3)

	_update_camera()
	_ui_accum += delta
	if _ui_accum >= 0.15:
		_ui_accum = 0.0
		_update_info()


func _patrol_boundary_check() -> void:
	if _actors.is_empty():
		return
	var z: float = (_actors[0]["root"] as Node3D).position.z
	if (_patrol_dir < 0.0 and z < -2.8) or (_patrol_dir > 0.0 and z > 2.8):
		_patrol_dir = -_patrol_dir


func _update_camera() -> void:
	if _camera == null:
		return
	var cx: float = 0.0
	var cz: float = 0.0
	if not _actors.is_empty():
		for a in _actors:
			var p: Vector3 = (a["root"] as Node3D).position
			cx += p.x
			cz += p.z
		cx /= float(_actors.size())
		cz /= float(_actors.size())
	var target := Vector3(cx, _look_height, cz)
	var dir := Vector3(sin(_orbit_yaw) * cos(_orbit_pitch), -sin(_orbit_pitch), cos(_orbit_yaw) * cos(_orbit_pitch))
	_camera.global_position = target + dir * _orbit_dist
	_camera.look_at(target, Vector3.UP)


# ---------- UI 构建 ----------

func _ui_font() -> Font:
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Microsoft YaHei", "PingFang SC", "Noto Sans CJK SC"])
	return sf


func _font(c: Control, size: int) -> void:
	c.add_theme_font_override("font", _ui_font())
	c.add_theme_font_size_override("font_size", size)


func _panel_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = UI_BG
	sb.border_color = UI_BORDER
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 14.0
	sb.content_margin_right = 14.0
	sb.content_margin_top = 12.0
	sb.content_margin_bottom = 12.0
	return sb


func _btn(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0.0, 38.0)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_font(b, 17)
	b.add_theme_color_override("font_color", UI_TEXT)
	b.add_theme_color_override("font_hover_color", UI_GOLD)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.24, 0.26, 0.30, 0.95)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 8.0
	sb.content_margin_right = 8.0
	b.add_theme_stylebox_override("normal", sb)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	return b


func _label(text: String, size: int = 16, gold: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	_font(l, size)
	l.add_theme_color_override("font_color", UI_GOLD if gold else UI_TEXT)
	return l


func _dropdown(items: Array, cb: Callable) -> OptionButton:
	var ob := OptionButton.new()
	for it in items:
		ob.add_item(str(it))
	_font(ob, 17)
	ob.custom_minimum_size = Vector2(0.0, 38.0)
	ob.focus_mode = Control.FOCUS_NONE
	ob.item_selected.connect(cb)
	return ob


func _build_ui() -> void:
	_ui_layer = CanvasLayer.new()
	_ui_layer.name = "InspectorUI"
	_ui_layer.layer = 20
	add_child(_ui_layer)

	# 左侧整高控制栏 + 滚动区（窗口矮时内容自动滚动，不会截断）
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _panel_style())
	_ui_layer.add_child(panel)
	panel.anchor_left = 0.0
	panel.anchor_right = 0.0
	panel.anchor_top = 0.0
	panel.anchor_bottom = 1.0
	panel.offset_left = 16.0
	panel.offset_right = 422.0
	panel.offset_top = 16.0
	panel.offset_bottom = -16.0

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 10)
	panel.add_child(outer)

	var head := HBoxContainer.new()
	outer.add_child(head)
	var title := _label("NPC 观察室", 24, true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var close_b := _btn("退出 (Esc)", func() -> void:
		if _standalone:
			get_tree().quit(0)
		else:
			GameState.set_inspector_open(false))
	close_b.custom_minimum_size = Vector2(104.0, 36.0)
	close_b.size_flags_horizontal = Control.SIZE_SHRINK_END
	head.add_child(close_b)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scroll)

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 9)
	scroll.add_child(vbox)

	vbox.add_child(_label("模型选择（Tab 快速切换）", 16, true))
	_model_dropdown = _dropdown([], func(idx: int) -> void: select_model_index(idx))
	for m in MODEL_CHOICES:
		_model_dropdown.add_item(str(m["label"]))
	vbox.add_child(_model_dropdown)

	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 8)
	vbox.add_child(row1)
	_compare_btn = _btn("单人观察", func() -> void: toggle_compare())
	row1.add_child(_compare_btn)
	_outfit_btn = _btn("换一套穿搭", func() -> void: randomize_outfits())
	row1.add_child(_outfit_btn)

	_swatch_box = HBoxContainer.new()
	_swatch_box.add_theme_constant_override("separation", 8)
	for pair in [["肤色", "c_skin"], ["发色", "c_hair"], ["上装", "c_top"], ["下装", "c_bottom"]]:
		var item_box := VBoxContainer.new()
		item_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		item_box.add_theme_constant_override("separation", 2)
		var cr := ColorRect.new()
		cr.custom_minimum_size = Vector2(0.0, 22.0)
		item_box.add_child(cr)
		_swatches.append(cr)
		var lbl := _label(str(pair[0]), 13)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		item_box.add_child(lbl)
		_swatch_box.add_child(item_box)
	vbox.add_child(_swatch_box)

	vbox.add_child(HSeparator.new())
	vbox.add_child(_label("动作片段", 17, true))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	vbox.add_child(grid)
	for pair in [
		["走路", "walk"], ["跑步", "run"], ["待机", "idle"],
		["坐下", "sitting"], ["鼓掌", "clapping"], ["起身", "stand_up"],
	]:
		var b := _btn(str(pair[0]), _on_preset_button.bind(str(pair[1])))
		b.custom_minimum_size = Vector2(0.0, 36.0)
		grid.add_child(b)

	vbox.add_child(_label("全部可用片段", 14))
	_clip_dropdown = _dropdown([], _on_clip_selected)
	vbox.add_child(_clip_dropdown)

	vbox.add_child(HSeparator.new())
	vbox.add_child(_label("播放与步态", 17, true))
	var prow := HBoxContainer.new()
	prow.add_theme_constant_override("separation", 8)
	_pause_btn = _btn("暂停定格 (Space)", func() -> void: toggle_pause())
	prow.add_child(_pause_btn)
	var step_b := _btn("单步+0.1s", func() -> void: step_frame(0.1))
	step_b.custom_minimum_size = Vector2(92.0, 38.0)
	step_b.size_flags_horizontal = Control.SIZE_SHRINK_END
	prow.add_child(step_b)
	vbox.add_child(prow)

	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", 10)
	vbox.add_child(srow)
	_speed_label = _label("1.00x", 16)
	_speed_label.custom_minimum_size = Vector2(52.0, 0.0)
	srow.add_child(_speed_label)
	_speed_slider = HSlider.new()
	_speed_slider.min_value = 0.1
	_speed_slider.max_value = 2.0
	_speed_slider.step = 0.05
	_speed_slider.value = 1.0
	_speed_slider.custom_minimum_size = Vector2(0.0, 28.0)
	_speed_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_speed_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_speed_slider.value_changed.connect(func(v: float) -> void: set_playback_speed(v))
	srow.add_child(_speed_slider)

	_move_btn = _btn("位移对照：原地播放", func() -> void:
		_move_mode = not _move_mode
		_move_btn.text = "位移对照：舞台走动中" if _move_mode else "位移对照：原地播放")
	vbox.add_child(_move_btn)

	vbox.add_child(HSeparator.new())
	vbox.add_child(_label("镜头预设", 17, true))
	var crow := HBoxContainer.new()
	crow.add_theme_constant_override("separation", 6)
	vbox.add_child(crow)
	crow.add_child(_btn("全身", func() -> void: apply_camera_preset("full")))
	crow.add_child(_btn("半身材质", func() -> void: apply_camera_preset("portrait")))
	crow.add_child(_btn("足部步态", func() -> void: apply_camera_preset("feet")))
	vbox.add_child(_label("操作：按住鼠标左/右键拖动环绕，滚轮缩放；台面网格每格 0.5m，可直接量步幅与离地高度。", 14))

	vbox.add_child(HSeparator.new())
	vbox.add_child(_label("灯光与阴影", 17, true))
	var lrow := HBoxContainer.new()
	lrow.add_theme_constant_override("separation", 10)
	lrow.add_child(_label("光源方向", 15))
	var lslider := HSlider.new()
	lslider.min_value = -180.0
	lslider.max_value = 180.0
	lslider.step = 1.0
	lslider.value = _sun_angle
	lslider.custom_minimum_size = Vector2(0.0, 28.0)
	lslider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lslider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lslider.value_changed.connect(func(v: float) -> void:
		_sun_angle = v
		if _sun != null:
			_sun.rotation_degrees = Vector3(-42.0, _sun_angle, 0.0))
	lrow.add_child(lslider)
	vbox.add_child(lrow)

	var scheck := CheckBox.new()
	scheck.text = "开启太阳阴影"
	scheck.button_pressed = true
	_font(scheck, 16)
	scheck.toggled.connect(func(on: bool) -> void:
		if _sun != null:
			_sun.shadow_enabled = on)
	vbox.add_child(scheck)

	# 右上实时信息卡
	var info_panel := PanelContainer.new()
	info_panel.add_theme_stylebox_override("panel", _panel_style())
	_ui_layer.add_child(info_panel)
	info_panel.anchor_left = 1.0
	info_panel.anchor_right = 1.0
	info_panel.offset_left = -390.0
	info_panel.offset_right = -16.0
	info_panel.offset_top = 16.0
	_info_label = _label("", 16)
	info_panel.add_child(_info_label)

	# 底部居中小提示
	var hint_panel := PanelContainer.new()
	hint_panel.add_theme_stylebox_override("panel", _panel_style())
	_ui_layer.add_child(hint_panel)
	hint_panel.anchor_left = 0.5
	hint_panel.anchor_right = 0.5
	hint_panel.anchor_top = 1.0
	hint_panel.anchor_bottom = 1.0
	hint_panel.offset_left = -360.0
	hint_panel.offset_right = 360.0
	hint_panel.offset_top = -56.0
	hint_panel.offset_bottom = -12.0
	var hl := _label("Esc / O 退出观察室 · Space 暂停 · Tab 切换模型 · 网格每格 0.5m", 15)
	hl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_panel.add_child(hl)


func _on_preset_button(preset: String) -> void:
	play_preset_clip(preset)


func _refresh_model_buttons() -> void:
	if _compare_btn != null:
		_compare_btn.text = "对比：三人并排" if _compare_mode else "模式：单人观察"
	if _outfit_btn != null:
		_outfit_btn.disabled = not bool(MODEL_CHOICES[_model_index]["human"])
	if _swatch_box != null:
		_swatch_box.visible = bool(MODEL_CHOICES[_model_index]["human"])


func _refresh_swatches() -> void:
	if _swatches.size() < 4 or _actors.is_empty():
		return
	var p: Dictionary = _actors[0].get("palette", {})
	if p.is_empty():
		return
	_swatches[0].color = p["c_skin"]
	_swatches[1].color = p["c_hair"]
	_swatches[2].color = p["c_top"]
	_swatches[3].color = p["c_bottom"]


func _update_info() -> void:
	if _info_label == null:
		return
	var spec: Dictionary = MODEL_CHOICES[_model_index]
	var tris: int = 0
	var surfaces: int = 0
	var cur_len: float = 0.0
	var cur_pos: float = 0.0
	if not _actors.is_empty():
		var a0: Dictionary = _actors[0]
		var root: Node3D = a0["root"] as Node3D
		var mi_list: Array = root.find_children("*", "MeshInstance3D", true, false)
		for mn in mi_list:
			var mesh: Mesh = (mn as MeshInstance3D).mesh
			if mesh == null:
				continue
			surfaces += mesh.get_surface_count()
			for s in range(mesh.get_surface_count()):
				var arr: Array = mesh.surface_get_arrays(s)
				var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
				if idx.size() > 0:
					tris += int(idx.size() / 3)
				else:
					tris += int((arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3)
		tris = int(tris / maxi(mi_list.size(), 1))
		var ap: AnimationPlayer = a0["ap"] as AnimationPlayer
		if ap != null and _cur_clip != "":
			cur_pos = ap.current_animation_position
			var an: Animation = ap.get_animation(_cur_clip)
			if an != null:
				cur_len = an.length
	var short_clip: String = _cur_clip.get_slice("|", _cur_clip.get_slice_count("|") - 1) if _cur_clip != "" else "—"
	_info_label.text = "模型：%s\n文件：%s\n舞台人数：%d  |  每人三角面：%d\n合并面数：%d\n当前动作：%s\n进度：%.2f s / %.2f s\n播放速率：%.2fx%s\n网格：0.5m × 0.5m\n实时 FPS：%.0f   DC：%d" % [
		str(spec["label"]), str(spec["file"]), _actors.size(), tris, surfaces,
		short_clip, cur_pos, cur_len, _speed_scale, ("（已暂停）" if _paused else ""), (1000.0 / maxf(Perf.average_ms(), 0.1)), Perf.draw_calls(),
	]

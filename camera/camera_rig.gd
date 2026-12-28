# ref: GF3, GF4 | 三视角（俯视/第一人称/航拍）+ 三固定机位（街/水/城）
# 俯视 WASD 随镜头 yaw 对齐屏幕方向，Home 回城中心；固定机位可 Esc 退出。
extends Node3D

@onready var camera: Camera3D = $Camera3D

const TOP_MIN_DIST: float = 20.0
const TOP_MAX_DIST: float = 1200.0
const AIR_CITY_R: float = 180.0
const AIR_HEIGHT: float = 95.0
const AIR_SPEED: float = 36.0
const AUTO_RETURN_DELAY: float = 2.0

const DEFAULT_TARGET := Vector3(0.0, 6.0, 10.0)
const DEFAULT_YAW: float = -0.55
const DEFAULT_PITCH: float = -0.78
const DEFAULT_DIST: float = 150.0

var _target: Vector3 = DEFAULT_TARGET
var _yaw: float = DEFAULT_YAW
var _pitch: float = DEFAULT_PITCH
var _distance: float = DEFAULT_DIST
var _air_angle: float = 0.0
var _air_manual: bool = false
var _idle_time: float = 0.0
var _locked: bool = false


func _ready() -> void:
	camera.far = 2000.0
	camera.fov = 55.0
	GameState.view_changed.connect(_on_view_changed)
	GameState.viewpoint_applied.connect(_on_viewpoint_applied)
	GameState.viewpoint_cleared.connect(_on_viewpoint_cleared)
	_target = DEFAULT_TARGET
	_yaw = DEFAULT_YAW
	_pitch = DEFAULT_PITCH
	_distance = DEFAULT_DIST
	_update_top_camera()


func is_locked() -> bool:
	return _locked


func _on_view_changed(mode: int) -> void:
	_locked = false
	camera.current = (mode != GameState.ViewMode.FP)
	match mode:
		GameState.ViewMode.TOP:
			_update_top_camera()
		GameState.ViewMode.AIR:
			_air_angle = 0.0
			_air_manual = false
			_update_air_camera()


func _on_viewpoint_applied(name: String) -> void:
	if not Config.VIEWPOINTS.has(name):
		return
	var vp: Dictionary = Config.VIEWPOINTS[name]
	camera.current = true
	camera.global_position = vp["position"]
	camera.look_at(vp["target"])
	_locked = true
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func _on_viewpoint_cleared() -> void:
	_locked = false
	_update_top_camera()


# 供小地图点击：把俯视镜头聚焦到世界坐标
func focus_on(world_pos: Vector3) -> void:
	GameState.clear_viewpoint()
	_locked = false
	if GameState.view_mode != GameState.ViewMode.TOP:
		GameState.set_view(GameState.ViewMode.TOP)
	_target = Vector3(world_pos.x, 4.0, world_pos.z)
	_distance = clampf(_distance, 55.0, 150.0)
	_update_top_camera()


func reset_overview() -> void:
	GameState.clear_viewpoint()
	_locked = false
	_target = DEFAULT_TARGET
	_yaw = DEFAULT_YAW
	_pitch = DEFAULT_PITCH
	_distance = DEFAULT_DIST
	if GameState.view_mode != GameState.ViewMode.TOP:
		GameState.set_view(GameState.ViewMode.TOP)
	else:
		_update_top_camera()


func _unhandled_input(event: InputEvent) -> void:
	if GameState.inspector_open or GameState.society_modal_open:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var key: InputEventKey = event as InputEventKey
		if key.keycode == KEY_ESCAPE and (_locked or GameState.active_viewpoint != ""):
			GameState.clear_viewpoint()
			get_viewport().set_input_as_handled()
			return
		if key.keycode == KEY_HOME:
			reset_overview()
			get_viewport().set_input_as_handled()
			return

	if _locked or GameState.view_mode == GameState.ViewMode.FP:
		return
	if GameState.view_mode == GameState.ViewMode.TOP:
		if event is InputEventMouseButton:
			var mb: InputEventMouseButton = event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
				_distance = clampf(_distance - 12.0, TOP_MIN_DIST, TOP_MAX_DIST)
				_update_top_camera()
			elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
				_distance = clampf(_distance + 12.0, TOP_MIN_DIST, TOP_MAX_DIST)
				_update_top_camera()
		elif event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
			var mm: InputEventMouseMotion = event as InputEventMouseMotion
			_yaw -= mm.relative.x * 0.004
			_pitch = clampf(_pitch + mm.relative.y * 0.004, -1.45, -0.12)
			_update_top_camera()
	elif GameState.view_mode == GameState.ViewMode.AIR:
		if event is InputEventKey and event.pressed and _is_air_move_key(event.keycode):
			_air_manual = true
			_idle_time = 0.0


func _is_air_move_key(code: Key) -> bool:
	return code in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_SPACE, KEY_C, KEY_SHIFT]


func _process(delta: float) -> void:
	if GameState.inspector_open:
		return
	if _locked or GameState.view_mode == GameState.ViewMode.FP:
		return
	if GameState.view_mode == GameState.ViewMode.TOP:
		_top_pan(delta)
	elif GameState.view_mode == GameState.ViewMode.AIR:
		_air_update(delta)


func _top_pan(delta: float) -> void:
	var move: Vector3 = Vector3.ZERO
	var fwd := Vector3(sin(_yaw), 0.0, cos(_yaw)).normalized()
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		move += fwd
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		move -= fwd
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		move += right
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		move -= right
	if move == Vector3.ZERO:
		return
	var speed: float = 40.0 * (_distance / 150.0)
	_target += move.normalized() * speed * delta
	_update_top_camera()


func _update_top_camera() -> void:
	var direction: Vector3 = Vector3(
		cos(_pitch) * sin(_yaw),
		sin(_pitch),
		cos(_pitch) * cos(_yaw),
	)
	camera.global_position = _target - direction * _distance
	camera.look_at(_target)


func _air_update(delta: float) -> void:
	if _air_manual:
		_idle_time += delta
		if _idle_time >= AUTO_RETURN_DELAY:
			_air_manual = false
			_idle_time = 0.0
	_manual_air(delta) if _air_manual else _auto_air(delta)


func _auto_air(delta: float) -> void:
	_air_angle += delta * 0.08
	var x: float = sin(_air_angle) * AIR_CITY_R
	var z: float = cos(_air_angle) * AIR_CITY_R
	camera.global_position = Vector3(x, AIR_HEIGHT, z)
	camera.look_at(Vector3(0.0, 16.0, 0.0))


func _manual_air(delta: float) -> void:
	# 移动方向对齐相机当前水平视线，避免“按键方向与看的方向不一致”
	var cf: Vector3 = -camera.global_transform.basis.z
	cf.y = 0.0
	if cf.length_squared() < 0.0001:
		cf = Vector3.FORWARD
	cf = cf.normalized()
	var cr: Vector3 = camera.global_transform.basis.x
	cr.y = 0.0
	cr = cr.normalized()
	var move: Vector3 = Vector3.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		move += cf
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		move -= cf
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		move += cr
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		move -= cr
	if Input.is_key_pressed(KEY_SPACE):
		move.y += 1.0
	if Input.is_key_pressed(KEY_C):
		move.y -= 1.0
	var speed: float = AIR_SPEED * (2.2 if Input.is_key_pressed(KEY_SHIFT) else 1.0)
	camera.global_position += move.normalized() * speed * delta if move.length_squared() > 0.0 else Vector3.ZERO
	camera.global_position.y = maxf(camera.global_position.y, 5.0)
	_air_angle = atan2(-cf.x, -cf.z)
	camera.look_at(camera.global_position + cf * 20.0 + Vector3(0.0, -2.0, 0.0))


func _update_air_camera() -> void:
	_auto_air(0.0)

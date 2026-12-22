# ref: GF3, GF4 | P2 全量移植冻结 GODOT_MAC_GDD.md 13
# 三视角（俯视/第一人称/航拍）+ 三固定机位（街/水/城）
# 俯视：滚轮缩放、右键旋转、WASD 平移；航拍：自动环绕 + 手动接管
# 引擎: Godot 4.7.2-stable
extends Node3D

@onready var camera: Camera3D = $Camera3D

const TOP_MIN_DIST: float = 20.0
const TOP_MAX_DIST: float = 1200.0
const AIR_CITY_R: float = 180.0
const AIR_HEIGHT: float = 95.0
const AIR_SPEED: float = 36.0
const AUTO_RETURN_DELAY: float = 2.0

var _target: Vector3 = Vector3(0.0, 6.0, 0.0)
var _yaw: float = -0.7
var _pitch: float = -0.85
var _distance: float = 160.0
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
	_update_top_camera()

func _on_view_changed(mode: int) -> void:
	_locked = false
	# 俯视/航拍接管 current 相机；第一人称让给 Player 的相机
	camera.current = (mode != GameState.ViewMode.FP)
	match mode:
		GameState.ViewMode.TOP:
			_update_top_camera()
		GameState.ViewMode.AIR:
			_air_angle = 0.0
			_update_air_camera()

func _on_viewpoint_applied(name: String) -> void:
	if not Config.VIEWPOINTS.has(name):
		return
	var vp: Dictionary = Config.VIEWPOINTS[name]
	camera.current = true
	camera.global_position = vp["position"]
	camera.look_at(vp["target"])
	_locked = true

func _on_viewpoint_cleared() -> void:
	_locked = false
	_update_top_camera()

func _unhandled_input(event: InputEvent) -> void:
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
		if event is InputEventKey and event.pressed:
			_air_manual = true
			_idle_time = 0.0

func _process(delta: float) -> void:
	if _locked or GameState.view_mode == GameState.ViewMode.FP:
		return
	if GameState.view_mode == GameState.ViewMode.TOP:
		_top_pan(delta)
	elif GameState.view_mode == GameState.ViewMode.AIR:
		_air_update(delta)

func _top_pan(delta: float) -> void:
	var move: Vector3 = Vector3.ZERO
	if Input.is_key_pressed(KEY_W):
		move.z -= 1.0
	if Input.is_key_pressed(KEY_S):
		move.z += 1.0
	if Input.is_key_pressed(KEY_A):
		move.x -= 1.0
	if Input.is_key_pressed(KEY_D):
		move.x += 1.0
	if move == Vector3.ZERO:
		return
	var speed: float = 40.0 * (_distance / 160.0)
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
	var move: Vector3 = Vector3.ZERO
	if Input.is_key_pressed(KEY_W):
		move.z -= 1.0
	if Input.is_key_pressed(KEY_S):
		move.z += 1.0
	if Input.is_key_pressed(KEY_A):
		move.x -= 1.0
	if Input.is_key_pressed(KEY_D):
		move.x += 1.0
	if Input.is_key_pressed(KEY_SPACE):
		move.y += 1.0
	if Input.is_key_pressed(KEY_C):
		move.y -= 1.0
	var speed: float = AIR_SPEED * (2.2 if Input.is_key_pressed(KEY_SHIFT) else 1.0)
	camera.global_position += move.normalized() * speed * delta
	camera.look_at(camera.global_position + Vector3(sin(_air_angle), -0.2, cos(_air_angle)) * -10.0)

func _update_air_camera() -> void:
	_auto_air(0.0)

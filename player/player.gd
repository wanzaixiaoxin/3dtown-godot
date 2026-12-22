# ref: GF3 | P2 全量移植冻结 GODOT_MAC_GDD.md 13
# 第一人称玩家：WASD + Shift 跑 + Space 跳 + 简单 AABB 碰撞；网页版物理参数
# 引擎: Godot 4.7.2-stable
extends CharacterBody3D

const RADIUS: float = 0.38
const EYE_HEIGHT: float = 1.66
# 第一人称视野：Godot Camera3D.fov 是「垂直」视角（keep_aspect = KEEP_HEIGHT）。
# 默认 75° 垂直视角在 16:9 下水平视角达 107°，是超广角：画面两侧被拉伸，
# 地面看起来像在往上爬。真实人眼舒适区是垂直 55~60°，这里取 58°。
const FP_FOV: float = 58.0
const WALK_SPEED: float = 2.4
const RUN_SPEED: float = 5.2
const JUMP_SPEED: float = 6.4
const GRAVITY: float = 20.0
const MOUSE_SENS: float = 0.0022

@onready var camera: Camera3D = $Camera3D
@onready var shape: CollisionShape3D = $CollisionShape3D

var _yaw: float = 0.0
var _pitch: float = 0.0
var _enabled: bool = false

func _ready() -> void:
	var capsule: CapsuleShape3D = CapsuleShape3D.new()
	capsule.radius = RADIUS
	capsule.height = EYE_HEIGHT
	shape.shape = capsule
	# 胶囊高 EYE_HEIGHT、中心在胶囊中点，脚底 = position.y - EYE_HEIGHT/2。
	# 眼睛离脚底 EYE_HEIGHT，所以相机相对胶囊中心 = EYE_HEIGHT/2。
	camera.position.y = EYE_HEIGHT * 0.5
	# 相机必须水平朝前：pitch=0 时视线平行于地面，地平线才在画面正中。
	# 旧实现没设 fov，用了引擎默认 75°，导致超广角 + 地面像上坡。
	camera.fov = FP_FOV
	camera.near = 0.08
	camera.far = 2000.0
	camera.rotation = Vector3(_pitch, _yaw, 0.0)
	position = Vector3(0.0, 1.0, 210.0)
	floor_snap_length = 0.3
	GameState.view_changed.connect(_on_view_changed)
	GameState.builder_toggled.connect(_on_builder_toggled)
	_on_view_changed(GameState.view_mode)

func _on_view_changed(mode: int) -> void:
	_enabled = (mode == GameState.ViewMode.FP)
	# 第一人称启用本相机；俯视/航拍把 current 交回 CameraRig，避免双相机抢渲染
	camera.current = _enabled
	# 第一人称用鼠标捕获；俯视/航拍释放光标供 UI 点击
	if _enabled and not GameState.builder_enabled:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	else:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

func _on_builder_toggled(enabled: bool) -> void:
	if enabled:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func teleport_to(target_pos: Vector3, look_target: Vector3) -> void:
	global_position = target_pos
	velocity = Vector3.ZERO
	var eye: Vector3 = global_position + Vector3(0.0, EYE_HEIGHT * 0.5, 0.0)
	var direction: Vector3 = (look_target - eye).normalized()
	_yaw = atan2(-direction.x, -direction.z)
	_pitch = clampf(asin(direction.y), -1.45, 1.45)
	camera.rotation = Vector3(_pitch, _yaw, 0.0)
	camera.current = true


func _unhandled_input(event: InputEvent) -> void:
	if not _enabled:
		return
	if event is InputEventKey:
		var key: InputEventKey = event as InputEventKey
		if key.keycode == KEY_TAB and key.pressed and not key.echo:
			var mode: int = Input.MOUSE_MODE_VISIBLE if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED
			Input.set_mouse_mode(mode)
			get_viewport().set_input_as_handled()
			return
	if event is InputEventMouseMotion and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		_yaw -= mm.relative.x * MOUSE_SENS
		_pitch = clampf(_pitch - mm.relative.y * MOUSE_SENS, -1.45, 1.45)
		camera.rotation = Vector3(_pitch, _yaw, 0.0)
	elif event is InputEventMouseButton and event.pressed:
		# 未捕获时点击画面重新捕获，避免按钮夺焦后无法转视角
		if Input.get_mouse_mode() != Input.MOUSE_MODE_CAPTURED:
			Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	elif event is InputEventKey:
		var key: InputEventKey = event as InputEventKey
		if key.keycode == KEY_ESCAPE and key.pressed:
			Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

func _physics_process(delta: float) -> void:
	if not _enabled:
		return
	# 重力
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	else:
		velocity.y = maxf(velocity.y, 0.0)
	# 输入方向（相机 yaw 对齐）
	var input: Vector3 = Vector3.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		input.z -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		input.z += 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		input.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		input.x += 1.0
	var speed: float = RUN_SPEED if Input.is_key_pressed(KEY_SHIFT) else WALK_SPEED
	# Godot 相机在 rotation.y=yaw 时朝向 -Z，前方 = (-sin(yaw), 0, -cos(yaw))
	var forward: Vector3 = Vector3(-sin(_yaw), 0.0, -cos(_yaw))
	var right: Vector3 = Vector3(cos(_yaw), 0.0, -sin(_yaw))
	var move: Vector3 = (forward * -input.z + right * input.x).normalized() * speed
	velocity.x = move.x
	velocity.z = move.z
	if Input.is_key_pressed(KEY_SPACE) and is_on_floor():
		velocity.y = JUMP_SPEED
	move_and_slide()
	# 坠落重置
	if position.y < -20.0:
		position = Vector3(0.0, 2.0, 210.0)
		velocity = Vector3.ZERO

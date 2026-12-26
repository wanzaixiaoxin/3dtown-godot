# ref: GF3 | 第一人称玩家：WASD + Shift 跑 + Space 跳 + AABB 碰撞 + 长椅坐下
extends CharacterBody3D

const RADIUS: float = 0.38
const EYE_HEIGHT: float = 1.66
const FP_FOV: float = 58.0
const WALK_SPEED: float = 2.8
const RUN_SPEED: float = 5.6
const JUMP_SPEED: float = 6.4
const GRAVITY: float = 20.0
const MOUSE_SENS: float = 0.0022

@onready var camera: Camera3D = $Camera3D
@onready var shape: CollisionShape3D = $CollisionShape3D

var _yaw: float = 0.0
var _pitch: float = 0.0
var _enabled: bool = false
var _sitting: bool = false
var input_locked: bool = false
var court_free_mode: bool = false


func _ready() -> void:
	var capsule: CapsuleShape3D = CapsuleShape3D.new()
	capsule.radius = RADIUS
	capsule.height = EYE_HEIGHT
	shape.shape = capsule
	camera.position.y = EYE_HEIGHT * 0.5
	camera.fov = FP_FOV
	camera.near = 0.08
	camera.far = 2000.0
	camera.rotation = Vector3(_pitch, _yaw, 0.0)
	global_position = Config.PLAYER_SPAWN
	var look_dir: Vector3 = (Config.PLAYER_LOOK - (global_position + Vector3(0.0, EYE_HEIGHT * 0.5, 0.0))).normalized()
	_yaw = atan2(-look_dir.x, -look_dir.z)
	_pitch = clampf(asin(look_dir.y), -1.45, 1.45)
	camera.rotation = Vector3(_pitch, _yaw, 0.0)
	floor_snap_length = 0.3
	GameState.view_changed.connect(_on_view_changed)
	GameState.sitting_changed.connect(_on_sitting_changed)
	_on_view_changed(GameState.view_mode)


func _on_view_changed(mode: int) -> void:
	_enabled = (mode == GameState.ViewMode.FP)
	camera.current = _enabled
	if not _enabled:
		_set_sitting_internal(false)
	if _enabled:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	else:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func _on_sitting_changed(value: bool) -> void:
	_set_sitting_internal(value)


func _set_sitting_internal(value: bool) -> void:
	if _sitting == value:
		return
	_sitting = value
	velocity = Vector3.ZERO
	camera.position.y = Config.SIT_EYE_CAM_Y if _sitting else EYE_HEIGHT * 0.5


# 在指定位置坐下，面朝 yaw 方向；身体仍留在安全地面高度，只调整视线高度。
func sit_at(world_pos: Vector3, yaw: float) -> void:
	global_position = Vector3(world_pos.x, maxf(world_pos.y, 0.9), world_pos.z)
	_yaw = yaw
	_pitch = -0.06
	camera.rotation = Vector3(_pitch, _yaw, 0.0)
	velocity = Vector3.ZERO
	GameState.set_sitting(true)


func set_minigame_lock(locked: bool) -> void:
	input_locked = locked
	if not locked:
		court_free_mode = false
	velocity = Vector3.ZERO


func set_look_angles(yaw: float, pitch: float) -> void:
	_yaw = yaw
	_pitch = clampf(pitch, -1.45, 1.45)
	camera.rotation = Vector3(_pitch, _yaw, 0.0)


func stand_up(step_out: Vector3 = Vector3.ZERO) -> void:
	global_position += step_out
	velocity = Vector3.ZERO
	GameState.set_sitting(false)


func is_sitting() -> bool:
	return _sitting


func teleport_to(target_pos: Vector3, look_target: Vector3) -> void:
	_set_sitting_internal(false)
	GameState.set_sitting(false)
	global_position = target_pos
	velocity = Vector3.ZERO
	var eye: Vector3 = global_position + Vector3(0.0, EYE_HEIGHT * 0.5, 0.0)
	var direction: Vector3 = (look_target - eye).normalized()
	_yaw = atan2(-direction.x, -direction.z)
	_pitch = clampf(asin(direction.y), -1.45, 1.45)
	camera.rotation = Vector3(_pitch, _yaw, 0.0)
	camera.current = true


func _unhandled_input(event: InputEvent) -> void:
	if input_locked:
		return
	if not _enabled or GameState.inspector_open or GameState.society_modal_open:
		return
	if event is InputEventKey:
		var key: InputEventKey = event as InputEventKey
		if not key.pressed or key.echo:
			return
		if key.keycode == KEY_TAB:
			var mode: int = Input.MOUSE_MODE_VISIBLE if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED
			Input.set_mouse_mode(mode)
			get_viewport().set_input_as_handled()
			return
		if key.keycode == KEY_ESCAPE:
			if GameState.help_open:
				GameState.set_help_open(false)
			elif GameState.sitting:
				stand_up()
			else:
				Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
			get_viewport().set_input_as_handled()
			return
	if event is InputEventMouseMotion and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		_yaw -= mm.relative.x * MOUSE_SENS
		_pitch = clampf(_pitch - mm.relative.y * MOUSE_SENS, -1.45, 1.45)
		camera.rotation = Vector3(_pitch, _yaw, 0.0)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT and Input.get_mouse_mode() != Input.MOUSE_MODE_CAPTURED and not GameState.help_open and not GameState.dialog_active:
			# 对话框打开时不因点画面抢回鼠标
			Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func _physics_process(delta: float) -> void:
	if not _enabled or GameState.inspector_open or GameState.society_modal_open:
		return
	if input_locked and not court_free_mode:
		velocity.x = 0.0
		velocity.z = 0.0
		if not is_on_floor():
			velocity.y -= GRAVITY * delta
		else:
			velocity.y = maxf(velocity.y, 0.0)
		move_and_slide()
		return
	if _sitting:
		velocity = Vector3.ZERO
		var move_pressed: bool = Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_A) \
			or Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_SPACE)
		if move_pressed:
			stand_up()
		return
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	else:
		velocity.y = maxf(velocity.y, 0.0)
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
	var forward: Vector3 = Vector3(-sin(_yaw), 0.0, -cos(_yaw))
	var right: Vector3 = Vector3(cos(_yaw), 0.0, -sin(_yaw))
	var move: Vector3 = (forward * -input.z + right * input.x).normalized() * speed
	velocity.x = move.x
	velocity.z = move.z
	if Input.is_key_pressed(KEY_SPACE) and is_on_floor() and not court_free_mode:
		velocity.y = JUMP_SPEED
	move_and_slide()
	if position.y < -20.0:
		teleport_to(Config.PLAYER_SPAWN, Config.PLAYER_LOOK)

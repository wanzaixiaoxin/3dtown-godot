# ref: GF1-GF10 | 主场景：组合各功能域，管理自适应分辨率
extends Node3D

@onready var city: Node3D = $City
@onready var ground: Node3D = $Ground
@onready var traffic: Node3D = $Traffic
@onready var lights: Node3D = $Lights
@onready var camera_rig: Node3D = $CameraRig
@onready var hud: CanvasLayer = $HUD
@onready var player: CharacterBody3D = $Player

var _adaptive_accum: float = 0.0


func _ready() -> void:
	# 街角篮球场与投篮小游戏（自带 Placement 占位与碰撞，挂于 NPC/Collision 首帧构建之后生效）
	if get_node_or_null("BasketballCourt") == null:
		var bb_scr: Script = load("res://basketball/basketball_court.gd") as Script
		if bb_scr != null:
			var bb: Node3D = bb_scr.new() as Node3D
			bb.name = "BasketballCourt"
			add_child(bb)

	# 挂载住所注册与六号楼 3D 楼栋（必须在 SocietyBridge 之前，桥接直接读取真实六号楼门/电梯锚点）
	if get_node_or_null("ResidenceWorld") == null and ResourceLoader.exists("res://residence/residence_world.gd"):
		var rw_scr: Script = load("res://residence/residence_world.gd") as Script
		var rw: Node3D = rw_scr.new() as Node3D
		rw.name = "ResidenceWorld"
		add_child(rw)

	# 挂载四层人物/治理与社会沉浸主干 3D 桥接（观察室打开时桥接自动隐藏不干扰舞台）
	if get_node_or_null("SocietyBridge") == null and ResourceLoader.exists("res://society/bridge/society_bridge.gd"):
		var sb_scr: Script = load("res://society/bridge/society_bridge.gd") as Script
		var sb: Node3D = sb_scr.new() as Node3D
		sb.name = "SocietyBridge"
		add_child(sb)

	# 打包版直达观察室：Town.exe -- --inspector（release 模板禁场景路径覆盖，但允许 -- 后的用户参数）
	if OS.get_cmdline_user_args().has("--inspector"):
		GameState.set_inspector_open.call_deferred(true)


func _process(delta: float) -> void:
	Perf.sample(delta)
	if GameState.adaptive and not GameState.inspector_open:
		_adaptive(delta)


func _adaptive(delta: float) -> void:
	_adaptive_accum += delta
	if _adaptive_accum < 2.0:
		return
	_adaptive_accum = 0.0
	var avg: float = Perf.average_ms()
	var scale: float = Config.pixel_scale
	if avg > 20.0 and scale > Config.PIXEL_SCALE_MIN:
		Config.apply_pixel_scale(scale - 0.1)
	elif avg < 10.5 and scale < Config.PIXEL_SCALE_MAX:
		Config.apply_pixel_scale(scale + 0.05)

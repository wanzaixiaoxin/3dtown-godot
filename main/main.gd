# ref: GF1-GF10 | P2 全量移植冻结 GODOT_MAC_GDD.md 13
# 主场景：组合各功能域，分发输入，管理自适应分辨率与分区规划图
# 引擎: Godot 4.7.2-stable
extends Node3D

@onready var city: Node3D = $City
@onready var ground: Node3D = $Ground
@onready var traffic: Node3D = $Traffic
@onready var lights: Node3D = $Lights
@onready var camera_rig: Node3D = $CameraRig
@onready var hud: CanvasLayer = $HUD
@onready var player: CharacterBody3D = $Player
@onready var builder: Node3D = $Builder
@onready var pedestrian: Node3D = $PedestrianStreet
@onready var scenery: Node3D = $Scenery
@onready var npcs: Node3D = $NPCs

var _plan_boxes: Array = []
var _adaptive_accum: float = 0.0

func _ready() -> void:
	GameState.plan_toggled.connect(_on_plan_toggled)
	GameState.builder_toggled.connect(_on_builder_toggled)
	GameState.view_changed.connect(_on_view_changed)
	# 分区规划盒缓存（模块可能尚未实现该方法）
	if city.has_method("get_plan_boxes"):
		_plan_boxes = city.get_plan_boxes()

func _on_plan_toggled(enabled: bool) -> void:
	for box in _plan_boxes:
		var mesh: MeshInstance3D = box.get("mesh")
		if mesh != null:
			mesh.visible = enabled

func _on_builder_toggled(enabled: bool) -> void:
	if enabled:
		GameState.set_view(GameState.ViewMode.TOP)

func _on_view_changed(mode: int) -> void:
	if GameState.builder_enabled and mode != GameState.ViewMode.TOP:
		GameState.set_builder(false)

func _process(delta: float) -> void:
	Perf.sample(delta)
	if GameState.adaptive:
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
	elif avg < 14.0 and scale < Config.PIXEL_SCALE_MAX:
		Config.apply_pixel_scale(scale + 0.05)

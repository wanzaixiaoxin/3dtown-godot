# ref: GF10 | 冻结编号合法性 + 性能验收基准
# 运行: Godot --path <project> res://tools/benchmark.tscn
# 跑满 360 帧后写出 benchmark_result.json 并自动退出
# 引擎: Godot 4.7.2-stable
extends Node

const TOTAL_FRAMES: int = 360
const OUTPUT_PATH: String = "res://benchmark_result.json"

var _frames: int = 0
var _warmup: int = 60
var snapshot_label: String = "full"
var _main_instance: Node = null

func _ready() -> void:
	GameState.persist_enabled = false
	Society.persist_enabled = false
	GameState.adaptive = false
	Engine.max_fps = 0
	var preset: String = "night"
	var custom_scale: bool = false
	var args: PackedStringArray = OS.get_cmdline_user_args()
	for arg in args:
		if arg == "--no-vsync":
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
			Engine.max_fps = 0
		elif arg.begins_with("--scale="):
			custom_scale = true
			Config.apply_pixel_scale(float(arg.substr(8)))
		elif arg.begins_with("--time="):
			preset = arg.substr(7)
	GameState.set_time(preset)
	if not custom_scale:
		Config.apply_pixel_scale(Config.PIXEL_SCALE_DEFAULT)
	var main_scene: PackedScene = load("res://main/main.tscn") as PackedScene
	if main_scene == null:
		push_error("benchmark: main.tscn failed to load")
		get_tree().quit(1)
		return
	_main_instance = main_scene.instantiate()
	add_child(_main_instance)
	if args.has("--stress"):
		_add_stress_buildings()
		snapshot_label = "stress_600"
	print("BENCHMARK viewport=", get_viewport().size,
		" window=", DisplayServer.window_get_size(),
		" render_target=", get_viewport().get_texture().get_size(),
		" scaling_3d_scale=", get_viewport().scaling_3d_scale,
		" scaling_3d_mode=", get_viewport().scaling_3d_mode,
		" refresh_hz=", DisplayServer.screen_get_refresh_rate())

func _add_stress_buildings() -> void:
	var box: BoxMesh = BoxMesh.new()
	box.size = Vector3.ONE
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = box
	mm.instance_count = 600
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261130
	for i in range(600):
		var x: float = rng.randf_range(-48.0, 48.0)
		var z: float = rng.randf_range(-48.0, 48.0)
		var height: float = rng.randf_range(8.0, 48.0)
		mm.set_instance_transform(i, Transform3D(
			Basis().scaled(Vector3(4.0, height, 4.0)),
			Vector3(x, height * 0.5, z),
		))
	var node: MultiMeshInstance3D = MultiMeshInstance3D.new()
	node.multimesh = mm
	if _main_instance != null:
		_main_instance.add_child(node)

func _process(_delta: float) -> void:
	_frames += 1
	if _frames < _warmup + TOTAL_FRAMES:
		return

	var snapshot: Dictionary = Perf.snapshot()
	snapshot["label"] = snapshot_label
	snapshot["placement"] = Placement.count()
	snapshot["assets"] = Assets.stats()
	snapshot["viewport"] = str(get_viewport().size)
	snapshot["render_target"] = str(get_viewport().get_texture().get_size())
	snapshot["frames_measured"] = TOTAL_FRAMES
	var json: String = JSON.stringify(snapshot, "  ")
	var file: FileAccess = FileAccess.open(OUTPUT_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(json)
		file.close()
	print("BENCHMARK_RESULT=", JSON.stringify(snapshot))
	get_tree().quit(0)

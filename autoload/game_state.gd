# ref: GF3, GF4, GF7, GF9, GF10 | P2 全量移植冻结 GODOT_MAC_GDD.md 13
# 运行期状态与跨模块信号总线。所有模块通过信号解耦，不直接引用兄弟节点。
# 引擎: Godot 4.7.2-stable
extends Node

signal time_changed(preset: String)
signal weather_changed(mode: String)
signal view_changed(mode: String)
signal viewpoint_applied(name: String)
signal viewpoint_cleared()
signal builder_toggled(enabled: bool)
signal tool_changed(tool: String)
signal plan_toggled(enabled: bool)
signal settings_changed()

enum ViewMode { TOP, FP, AIR }

var current_time: String = "night"
var weather: String = "clear"
var view_mode: ViewMode = ViewMode.TOP
var active_viewpoint: String = ""
var builder_enabled: bool = false
var active_tool: String = "place"
var show_plan: bool = false
var show_fps: bool = true
var adaptive: bool = true
var fog_enabled: bool = true

const SETTINGS_PATH: String = "user://godot_town_settings.json"

func _ready() -> void:
	load_settings()

func set_time(preset: String) -> void:
	if not Config.TIME_PRESETS.has(preset):
		push_warning("GameState.set_time: unknown preset %s" % preset)
		return
	current_time = preset
	time_changed.emit(preset)
	save_settings()

func set_weather(mode: String) -> void:
	if mode != "clear" and mode != "rain":
		push_warning("GameState.set_weather: unknown mode %s" % mode)
		return
	weather = mode
	weather_changed.emit(mode)
	save_settings()

func set_view(mode: ViewMode) -> void:
	view_mode = mode
	if active_viewpoint != "":
		active_viewpoint = ""
		viewpoint_cleared.emit()
	view_changed.emit(mode)

func apply_viewpoint(name: String) -> void:
	if not Config.VIEWPOINTS.has(name):
		push_warning("GameState.apply_viewpoint: unknown %s" % name)
		return
	var vp: Dictionary = Config.VIEWPOINTS[name]
	# 机位是俯视固定视角：先退出第一人称，避免两个相机争 current
	if view_mode == ViewMode.FP:
		view_mode = ViewMode.TOP
		view_changed.emit(view_mode)
	active_viewpoint = name
	# 机位锁定夜/晴/高画质，与网页版一致
	current_time = "night"
	weather = "clear"
	time_changed.emit(current_time)
	weather_changed.emit(weather)
	viewpoint_applied.emit(name)

func clear_viewpoint() -> void:
	if active_viewpoint != "":
		active_viewpoint = ""
		viewpoint_cleared.emit()

func toggle_builder() -> void:
	builder_enabled = not builder_enabled
	builder_toggled.emit(builder_enabled)

func set_builder(enabled: bool) -> void:
	if builder_enabled == enabled:
		return
	builder_enabled = enabled
	builder_toggled.emit(enabled)

func set_tool(tool: String) -> void:
	active_tool = tool
	tool_changed.emit(tool)

func toggle_plan() -> void:
	show_plan = not show_plan
	plan_toggled.emit(show_plan)

func save_settings() -> void:
	var file: FileAccess = FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify({
		"time": current_time,
		"weather": weather,
		"show_fps": show_fps,
		"adaptive": adaptive,
		"fog_enabled": fog_enabled,
	}))

func load_settings() -> void:
	if not FileAccess.file_exists(SETTINGS_PATH):
		return
	var file: FileAccess = FileAccess.open(SETTINGS_PATH, FileAccess.READ)
	if file == null:
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var data: Dictionary = parsed as Dictionary
	if data.has("time") and Config.TIME_PRESETS.has(data["time"]):
		current_time = data["time"]
	if data.has("weather"):
		weather = data["weather"] if data["weather"] == "rain" else "clear"
	if data.has("show_fps"):
		show_fps = bool(data["show_fps"])
	if data.has("adaptive"):
		adaptive = bool(data["adaptive"])
	if data.has("fog_enabled"):
		fog_enabled = bool(data["fog_enabled"])

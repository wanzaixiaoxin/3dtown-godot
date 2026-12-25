# ref: GF3, GF4, GF7, GF10 | 运行期状态与信号总线（视角/时辰/天气/设置/互动 UI 事件）
# 所有模块通过信号解耦，不直接引用兄弟节点；persist_enabled=false 时只改内存不落盘（供自检工具隔离使用）。
extends Node

signal time_changed(preset: String)
signal weather_changed(mode: String)
signal view_changed(mode: int)
signal viewpoint_applied(name: String)
signal viewpoint_cleared()
signal settings_changed()
signal minimap_toggled(visible: bool)
signal help_toggled(open: bool)
signal toast_requested(text: String)
signal interact_prompt_changed(text: String)
signal dialog_opened(title: String, body: String, options: Array)
signal dialog_closed()
signal dialog_chosen(id: String)
signal sitting_changed(sitting: bool)
signal inspector_toggled(open: bool)
signal shooting_toggled(active: bool)

enum ViewMode { TOP, FP, AIR }

const DEFAULT_SETTINGS_PATH: String = "user://godot_town_settings.json"
const SETTINGS_PATH: String = DEFAULT_SETTINGS_PATH

var current_time: String = "noon"
var weather: String = "clear"
var view_mode: ViewMode = ViewMode.TOP
var active_viewpoint: String = ""
var show_fps: bool = true
var adaptive: bool = true
var fog_enabled: bool = true
var minimap_visible: bool = true
var show_hints: bool = true
var sound_enabled: bool = true
var volume: float = 0.75
var help_open: bool = false
var dialog_active: bool = false
var inspector_open: bool = false
var society_modal_open: bool = false
var sitting: bool = false
var shooting_active: bool = false
var visited: Array[String] = []
# 自检/截图/基准工具置 false，避免测试切时辰覆盖玩家真实存档
var persist_enabled: bool = true
# 默认写用户设置文件；自检可改指到独立临时文件做读写往返测试而不碰玩家存档
var settings_path: String = DEFAULT_SETTINGS_PATH

var _last_prompt: String = ""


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
	set_sitting(false)
	view_mode = mode
	if active_viewpoint != "":
		active_viewpoint = ""
		viewpoint_cleared.emit()
	view_changed.emit(mode)


func apply_viewpoint(name: String) -> void:
	if not Config.VIEWPOINTS.has(name):
		push_warning("GameState.apply_viewpoint: unknown %s" % name)
		return
	set_sitting(false)
	if view_mode == ViewMode.FP:
		view_mode = ViewMode.TOP
		view_changed.emit(view_mode)
	active_viewpoint = name
	current_time = "night"
	weather = "clear"
	time_changed.emit(current_time)
	weather_changed.emit(weather)
	viewpoint_applied.emit(name)


func clear_viewpoint() -> void:
	if active_viewpoint != "":
		active_viewpoint = ""
		viewpoint_cleared.emit()


func set_minimap_visible(value: bool) -> void:
	if minimap_visible == value:
		return
	minimap_visible = value
	minimap_toggled.emit(minimap_visible)


func toggle_minimap() -> void:
	set_minimap_visible(not minimap_visible)


func set_inspector_open(open: bool) -> void:
	if inspector_open == open:
		return
	inspector_open = open
	inspector_toggled.emit(inspector_open)


func toggle_inspector() -> void:
	set_inspector_open(not inspector_open)


func set_help_open(open: bool) -> void:
	if help_open == open:
		return
	help_open = open
	help_toggled.emit(open)


func toggle_help() -> void:
	set_help_open(not help_open)


func set_sitting(value: bool) -> void:
	if sitting == value:
		return
	sitting = value
	sitting_changed.emit(sitting)


func set_shooting_active(value: bool) -> void:
	if shooting_active == value:
		return
	shooting_active = value
	shooting_toggled.emit(shooting_active)


func mark_visited(id: String) -> bool:
	if visited.has(id):
		return false
	visited.append(id)
	save_settings()
	return true


func request_toast(text: String) -> void:
	toast_requested.emit(text)


func set_interact_prompt(text: String) -> void:
	if text == _last_prompt:
		return
	_last_prompt = text
	interact_prompt_changed.emit(text)


func open_dialog(title: String, body: String, options: Array) -> void:
	dialog_active = true
	set_help_open(false)
	dialog_opened.emit(title, body, options)


func close_dialog() -> void:
	dialog_active = false
	dialog_closed.emit()


func choose_dialog(id: String) -> void:
	dialog_chosen.emit(id)


func save_settings() -> void:
	if not persist_enabled:
		return
	var file: FileAccess = FileAccess.open(settings_path, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify({
		"time": current_time,
		"weather": weather,
		"show_fps": show_fps,
		"adaptive": adaptive,
		"fog_enabled": fog_enabled,
		"minimap_visible": minimap_visible,
		"show_hints": show_hints,
		"sound_enabled": sound_enabled,
		"volume": snappedf(volume, 0.01),
		"visited": visited,
	}))


func load_settings() -> void:
	if not FileAccess.file_exists(settings_path):
		return
	var file: FileAccess = FileAccess.open(settings_path, FileAccess.READ)
	if file == null:
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var data: Dictionary = parsed as Dictionary
	if data.has("time") and Config.TIME_PRESETS.has(data["time"]):
		current_time = str(data["time"])
	if data.has("weather"):
		weather = "rain" if data["weather"] == "rain" else "clear"
	if data.has("show_fps"):
		show_fps = bool(data["show_fps"])
	if data.has("adaptive"):
		adaptive = bool(data["adaptive"])
	if data.has("fog_enabled"):
		fog_enabled = bool(data["fog_enabled"])
	if data.has("minimap_visible"):
		minimap_visible = bool(data["minimap_visible"])
	if data.has("show_hints"):
		show_hints = bool(data["show_hints"])
	if data.has("sound_enabled"):
		sound_enabled = bool(data["sound_enabled"])
	if data.has("volume"):
		volume = clampf(float(data["volume"]), 0.0, 1.0)
	if data.has("visited") and data["visited"] is Array:
		visited.clear()
		for raw in data["visited"] as Array:
			visited.append(str(raw))

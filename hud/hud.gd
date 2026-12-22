# ref: GF10 | 完整 HUD：工具栏 / 性能面板 / 设置抽屉 / 状态提示
# 引擎: Godot 4.7.2-stable
extends CanvasLayer

@onready var label: Label = $Label  # 旧场景兼容节点，运行时隐藏

const FONT_SIZE: int = 19
const PANEL_BG: Color = Color(0.10, 0.08, 0.06, 0.74)
const PANEL_BORDER: Color = Color(0.94, 0.82, 0.60, 0.30)
const TEXT_COLOR: Color = Color(0.96, 0.91, 0.82, 1.0)
const ACTIVE_COLOR: Color = Color(1.0, 0.80, 0.44, 1.0)
const IDLE_COLOR: Color = Color(0.66, 0.64, 0.60, 1.0)

var _accum: float = 0.0

var _toolbar: PanelContainer
var _perf_panel: PanelContainer
var _perf_label: Label
var _drawer: PanelContainer
var _status: Label
var _minimap_panel: PanelContainer
var _minimap
var _minimap_title: Label
var _view_buttons: Dictionary = {}
var _time_buttons: Dictionary = {}
var _viewpoint_buttons: Dictionary = {}
var _weather_buttons: Dictionary = {}
var _build_button: Button
var _plan_button: Button
var _check_fps: CheckBox
var _check_adaptive: CheckBox
var _check_fog: CheckBox

func _ready() -> void:
	label.visible = false
	_build_toolbar()
	_build_perf()
	_build_drawer()
	_build_status()
	_build_minimap()
	GameState.time_changed.connect(_on_time_changed)
	GameState.weather_changed.connect(_on_weather_changed)
	GameState.view_changed.connect(_on_view_changed)
	GameState.viewpoint_applied.connect(_on_viewpoint_applied)
	GameState.viewpoint_cleared.connect(_on_viewpoint_cleared)
	GameState.builder_toggled.connect(_on_builder_toggled)
	GameState.plan_toggled.connect(_on_plan_toggled)
	GameState.settings_changed.connect(_on_settings_changed)
	_refresh_buttons()
	_refresh_status()

# ---------- 控件工厂 ----------

func _panel_style() -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = PANEL_BG
	sb.border_color = PANEL_BORDER
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 14.0
	sb.content_margin_right = 14.0
	sb.content_margin_top = 10.0
	sb.content_margin_bottom = 10.0
	return sb

func _button_style(bg: Color) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(7)
	sb.content_margin_left = 12.0
	sb.content_margin_right = 12.0
	sb.content_margin_top = 6.0
	sb.content_margin_bottom = 6.0
	return sb

func _make_button(text: String, cb: Callable) -> Button:
	var b: Button = Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0.0, 40.0)
	b.add_theme_font_size_override("font_size", FONT_SIZE)
	b.add_theme_color_override("font_color", TEXT_COLOR)
	b.add_theme_stylebox_override("normal", _button_style(Color(0.22, 0.19, 0.16, 0.65)))
	b.add_theme_stylebox_override("hover", _button_style(Color(0.34, 0.29, 0.22, 0.85)))
	b.add_theme_stylebox_override("pressed", _button_style(Color(0.55, 0.36, 0.18, 0.95)))
	b.pressed.connect(cb)
	return b

func _make_group_label(text: String) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 15)
	l.add_theme_color_override("font_color", Color(0.82, 0.76, 0.66, 0.9))
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l

func _make_separator() -> VSeparator:
	var sep: VSeparator = VSeparator.new()
	sep.custom_minimum_size = Vector2(12.0, 0.0)
	return sep

func _make_check(text: String, checked: bool, cb: Callable) -> CheckBox:
	var c: CheckBox = CheckBox.new()
	c.text = text
	c.button_pressed = checked
	c.add_theme_font_size_override("font_size", FONT_SIZE)
	c.add_theme_color_override("font_color", TEXT_COLOR)
	c.toggled.connect(cb)
	return c

# ---------- 布局 ----------

func _build_toolbar() -> void:
	_toolbar = PanelContainer.new()
	_toolbar.add_theme_stylebox_override("panel", _panel_style())
	add_child(_toolbar)
	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 8)
	_toolbar.add_child(hbox)

	hbox.add_child(_make_group_label("视角"))
	_view_buttons["TOP"] = _make_button("俯视", Callable(self, "_on_view_button").bind(0))
	_view_buttons["FP"] = _make_button("第一人称", Callable(self, "_on_view_button").bind(1))
	_view_buttons["AIR"] = _make_button("航拍", Callable(self, "_on_view_button").bind(2))
	for key in ["TOP", "FP", "AIR"]:
		hbox.add_child(_view_buttons[key])

	hbox.add_child(_make_separator())
	hbox.add_child(_make_group_label("时辰"))
	var times: Array = [
		{"key": "morning", "label": "晨"},
		{"key": "noon", "label": "午"},
		{"key": "afternoon", "label": "夕"},
		{"key": "night", "label": "夜"},
	]
	for item in times:
		var key: String = str(item["key"])
		_time_buttons[key] = _make_button(str(item["label"]), Callable(self, "_on_time_button").bind(key))
		hbox.add_child(_time_buttons[key])

	hbox.add_child(_make_separator())
	hbox.add_child(_make_group_label("机位"))
	var viewpoints: Array = [
		{"key": "street", "label": "街"},
		{"key": "water", "label": "水"},
		{"key": "skyline", "label": "城"},
	]
	for item in viewpoints:
		var key: String = str(item["key"])
		_viewpoint_buttons[key] = _make_button(str(item["label"]), Callable(self, "_on_viewpoint_button").bind(key))
		hbox.add_child(_viewpoint_buttons[key])

	hbox.add_child(_make_separator())
	hbox.add_child(_make_group_label("天气"))
	_weather_buttons["clear"] = _make_button("晴", Callable(self, "_on_weather_button").bind("clear"))
	_weather_buttons["rain"] = _make_button("雨", Callable(self, "_on_weather_button").bind("rain"))
	hbox.add_child(_weather_buttons["clear"])
	hbox.add_child(_weather_buttons["rain"])

	hbox.add_child(_make_separator())
	_build_button = _make_button("建造(B)", Callable(self, "_on_build_button"))
	_plan_button = _make_button("规划(M)", Callable(self, "_on_plan_button"))
	hbox.add_child(_build_button)
	hbox.add_child(_plan_button)
	hbox.add_child(_make_button("设置", Callable(self, "_on_settings_button")))

	var size: Vector2 = _toolbar.get_combined_minimum_size()
	_toolbar.offset_left = 24.0
	_toolbar.offset_top = 24.0
	_toolbar.offset_right = 24.0 + size.x
	_toolbar.offset_bottom = 24.0 + size.y

func _build_perf() -> void:
	_perf_panel = PanelContainer.new()
	_perf_panel.add_theme_stylebox_override("panel", _panel_style())
	add_child(_perf_panel)
	_perf_label = Label.new()
	_perf_label.add_theme_font_size_override("font_size", FONT_SIZE)
	_perf_label.add_theme_color_override("font_color", Color(0.86, 0.93, 1.0, 1.0))
	_perf_panel.add_child(_perf_label)
	_perf_panel.offset_right = Config.VIEWPORT_W - 24.0
	_perf_panel.offset_top = 24.0
	_perf_panel.offset_left = _perf_panel.offset_right - 430.0
	_perf_panel.offset_bottom = _perf_panel.offset_top + 148.0
	_perf_panel.visible = GameState.show_fps

func _build_drawer() -> void:
	_drawer = PanelContainer.new()
	_drawer.add_theme_stylebox_override("panel", _panel_style())
	add_child(_drawer)
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	_drawer.add_child(vbox)
	var title: Label = Label.new()
	title.text = "设置"
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", TEXT_COLOR)
	vbox.add_child(title)
	_check_fps = _make_check("显示帧率", GameState.show_fps, Callable(self, "_on_check_fps"))
	_check_adaptive = _make_check("自适应分辨率", GameState.adaptive, Callable(self, "_on_check_adaptive"))
	_check_fog = _make_check("环境雾", GameState.fog_enabled, Callable(self, "_on_check_fog"))
	vbox.add_child(_check_fps)
	vbox.add_child(_check_adaptive)
	vbox.add_child(_check_fog)
	vbox.add_child(_make_button("返回", Callable(self, "_on_settings_back")))
	var size: Vector2 = _drawer.get_combined_minimum_size()
	_drawer.offset_right = Config.VIEWPORT_W - 24.0
	_drawer.offset_left = _drawer.offset_right - size.x
	_drawer.offset_top = 200.0
	_drawer.offset_bottom = _drawer.offset_top + size.y
	_drawer.visible = false

func _build_status() -> void:
	var panel: PanelContainer = PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _panel_style())
	add_child(panel)
	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 18)
	_status.add_theme_color_override("font_color", TEXT_COLOR)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	panel.add_child(_status)
	var w: float = 900.0
	var h: float = 62.0
	panel.offset_left = (Config.VIEWPORT_W - w) * 0.5
	panel.offset_right = panel.offset_left + w
	panel.offset_bottom = Config.VIEWPORT_H - 24.0
	panel.offset_top = panel.offset_bottom - h

func _build_minimap() -> void:
	_minimap_panel = PanelContainer.new()
	_minimap_panel.add_theme_stylebox_override("panel", _panel_style())
	add_child(_minimap_panel)
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	_minimap_panel.add_child(vbox)
	_minimap_title = Label.new()
	_minimap_title.text = "小镇地图 · Tab 解锁点击"
	_minimap_title.add_theme_font_size_override("font_size", 16)
	_minimap_title.add_theme_color_override("font_color", TEXT_COLOR)
	vbox.add_child(_minimap_title)
	_minimap = load("res://hud/minimap.gd").new() as Control
	_minimap.custom_minimum_size = Vector2(250.0, 224.0)
	_minimap.landmark_selected.connect(_on_map_landmark)
	vbox.add_child(_minimap)
	_minimap.set_player(get_parent().get_node("Player") as CharacterBody3D)
	_minimap_panel.offset_right = Config.VIEWPORT_W - 24.0
	_minimap_panel.offset_left = _minimap_panel.offset_right - 282.0
	_minimap_panel.offset_bottom = Config.VIEWPORT_H - 24.0
	_minimap_panel.offset_top = _minimap_panel.offset_bottom - 290.0
	_minimap_panel.visible = GameState.view_mode == GameState.ViewMode.FP


func _on_map_landmark(id: String) -> void:
	for item in Config.MAP_LANDMARKS:
		if str(item["id"]) != id:
			continue
		var player: CharacterBody3D = get_parent().get_node("Player") as CharacterBody3D
		player.teleport_to(item["spawn"], item["look"])
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		_minimap_title.text = "已到达 · " + str(item["name"])
		_refresh_status()
		return

# ---------- 按钮回调 ----------

func _on_view_button(mode: int) -> void:
	if mode == 0:
		GameState.set_view(GameState.ViewMode.TOP)
	elif mode == 1:
		GameState.set_view(GameState.ViewMode.FP)
	else:
		GameState.set_view(GameState.ViewMode.AIR)

func _on_time_button(preset: String) -> void:
	GameState.set_time(preset)

func _on_viewpoint_button(name: String) -> void:
	GameState.apply_viewpoint(name)

func _on_weather_button(mode: String) -> void:
	GameState.set_weather(mode)

func _on_build_button() -> void:
	GameState.toggle_builder()

func _on_plan_button() -> void:
	GameState.toggle_plan()

func _on_settings_button() -> void:
	_drawer.visible = not _drawer.visible

func _on_settings_back() -> void:
	_drawer.visible = false

func _on_check_fps(pressed: bool) -> void:
	GameState.show_fps = pressed
	GameState.save_settings()
	GameState.settings_changed.emit()

func _on_check_adaptive(pressed: bool) -> void:
	GameState.adaptive = pressed
	GameState.save_settings()
	GameState.settings_changed.emit()

func _on_check_fog(pressed: bool) -> void:
	GameState.fog_enabled = pressed
	GameState.save_settings()
	GameState.settings_changed.emit()

# ---------- 信号响应 ----------

func _on_time_changed(_preset: String) -> void:
	_refresh_buttons()
	_refresh_status()

func _on_weather_changed(_mode: String) -> void:
	_refresh_buttons()
	_refresh_status()

func _on_view_changed(_mode: Variant) -> void:
	if _minimap_panel != null:
		_minimap_panel.visible = GameState.view_mode == GameState.ViewMode.FP
	_refresh_buttons()
	_refresh_status()

func _on_viewpoint_applied(_name: String) -> void:
	_refresh_buttons()
	_refresh_status()

func _on_viewpoint_cleared() -> void:
	_refresh_buttons()
	_refresh_status()

func _on_builder_toggled(_enabled: bool) -> void:
	_refresh_buttons()

func _on_plan_toggled(_enabled: bool) -> void:
	_refresh_buttons()

func _on_settings_changed() -> void:
	if _perf_panel != null:
		_perf_panel.visible = GameState.show_fps
	if _check_fps != null:
		_check_fps.set_pressed_no_signal(GameState.show_fps)
	if _check_adaptive != null:
		_check_adaptive.set_pressed_no_signal(GameState.adaptive)
	if _check_fog != null:
		_check_fog.set_pressed_no_signal(GameState.fog_enabled)

func _set_active(b: Button, active: bool) -> void:
	b.modulate = ACTIVE_COLOR if active else IDLE_COLOR

func _refresh_buttons() -> void:
	_set_active(_view_buttons["TOP"], GameState.view_mode == GameState.ViewMode.TOP)
	_set_active(_view_buttons["FP"], GameState.view_mode == GameState.ViewMode.FP)
	_set_active(_view_buttons["AIR"], GameState.view_mode == GameState.ViewMode.AIR)
	for key in _time_buttons:
		_set_active(_time_buttons[key], key == GameState.current_time)
	for key in _viewpoint_buttons:
		_set_active(_viewpoint_buttons[key], key == GameState.active_viewpoint)
	for key in _weather_buttons:
		_set_active(_weather_buttons[key], key == GameState.weather)
	_set_active(_build_button, GameState.builder_enabled)
	_set_active(_plan_button, GameState.show_plan)

func _refresh_status() -> void:
	if _status == null:
		return
	var time_names: Dictionary = {"morning": "晨", "noon": "午", "afternoon": "夕", "night": "夜"}
	var view_name: String = "俯视"
	if GameState.view_mode == GameState.ViewMode.FP:
		view_name = "第一人称"
	elif GameState.view_mode == GameState.ViewMode.AIR:
		view_name = "航拍"
	var vp_names: Dictionary = {"street": "街", "water": "水", "skyline": "城", "": "自由"}
	var weather_name: String = "雨" if GameState.weather == "rain" else "晴"
	_status.text = "时辰 %s   ·   天气 %s   ·   机位 %s   ·   视角 %s" % [
		str(time_names.get(GameState.current_time, GameState.current_time)),
		weather_name,
		str(vp_names.get(GameState.active_viewpoint, GameState.active_viewpoint)),
		view_name,
	]

# ---------- 每帧与输入 ----------

func _process(delta: float) -> void:
	_accum += delta
	if _accum < 0.4:
		return
	_accum = 0.0
	if not GameState.show_fps or _perf_label == null:
		return
	var s: Dictionary = Perf.snapshot()
	var scale: float = float(s["pixel_scale"])
	_perf_label.text = (
		"Godot 4.7.2 · 动漫小镇\n"
		+ "FPS %s   帧 %s ms\n"
		+ "DC %s   面 %s\n"
		+ "像素比 %.2f → %dx%d\n"
		+ "[P] 切换像素比"
	) % [
		str(s["fps"]).substr(0, 5),
		"%.2f" % float(s["frame_ms"]),
		str(s["draw_calls"]),
		str(s["primitives"]),
		scale,
		int(Config.VIEWPORT_W * scale),
		int(Config.VIEWPORT_H * scale),
	]

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key: InputEventKey = event as InputEventKey
	if not key.pressed or key.echo:
		return
	if key.keycode == KEY_P:
		var steps: Array[float] = Config.pixel_scale_steps()
		var index: int = steps.find(Config.pixel_scale)
		var next: float = steps[(index + 1) % steps.size()]
		Config.apply_pixel_scale(next)
	elif key.keycode == KEY_B:
		GameState.toggle_builder()
	elif key.keycode == KEY_M:
		GameState.toggle_plan()

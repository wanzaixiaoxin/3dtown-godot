# ref: GF10 | 完整 HUD：工具栏 / 性能面板 / 设置抽屉 / 小地图 / 准星 / 互动提示 / 对话与帮助弹窗
extends CanvasLayer

const FONT_SIZE: int = 18
const PANEL_BG: Color = Color(0.10, 0.08, 0.06, 0.78)
const PANEL_BORDER: Color = Color(0.94, 0.82, 0.60, 0.32)
const TEXT_COLOR: Color = Color(0.96, 0.91, 0.82, 1.0)
const ACTIVE_COLOR: Color = Color(1.0, 0.82, 0.46, 1.0)
const IDLE_COLOR: Color = Color(0.78, 0.74, 0.68, 1.0)

var _accum: float = 0.0
var _ui_font: Font = null
var _toast_left: float = 0.0
var _minimap_title_reset: float = 0.0

var _toolbar: PanelContainer
var _perf_panel: PanelContainer
var _perf_label: Label
var _drawer: PanelContainer
var _status: Label
var _hint_panel: PanelContainer
var _hint_label: Label
var _prompt_panel: PanelContainer
var _prompt_label: Label
var _toast_panel: PanelContainer
var _toast_label: Label
var _minimap_panel: PanelContainer
var _minimap: Control
var _minimap_title: Label
var _crosshair: Control

var _help_panel: PanelContainer
var _help_vbox: VBoxContainer
var _help_body: Label
var _dialog_panel: PanelContainer
var _dialog_title: Label
var _dialog_body: Label
var _dialog_buttons: HBoxContainer
var _dialog_vbox: VBoxContainer
var _dialog_font: Font = null

var _view_buttons: Dictionary = {}
var _time_buttons: Dictionary = {}
var _viewpoint_buttons: Dictionary = {}
var _weather_buttons: Dictionary = {}
var _map_button: Button
var _help_button: Button
var _inspect_button: Button
var _check_fps: CheckBox
var _check_adaptive: CheckBox
var _check_fog: CheckBox
var _check_hints: CheckBox
var _check_sound: CheckBox
var _vol_label: Label


func _ready() -> void:
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Microsoft YaHei", "PingFang SC", "Noto Sans CJK SC", "SimHei"])
	sf.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	_ui_font = sf
	var legacy: Node = get_node_or_null("Label")
	if legacy is CanvasItem:
		(legacy as CanvasItem).visible = false
	_build_toolbar()
	_build_perf()
	_build_drawer()
	_build_status()
	_build_hints()
	_build_prompt()
	_build_toast()
	_build_minimap()
	_build_help()
	_build_dialog()
	_crosshair = load("res://hud/crosshair.gd").new() as Control
	_crosshair.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_crosshair)

	GameState.time_changed.connect(_on_time_ui)
	GameState.weather_changed.connect(_on_weather_ui)
	GameState.view_changed.connect(func(_m: int) -> void: _on_view_or_mode())
	GameState.viewpoint_applied.connect(_on_viewpoint_ui)
	GameState.viewpoint_cleared.connect(_on_viewpoint_cleared_ui)
	GameState.settings_changed.connect(_on_settings_changed)
	GameState.minimap_toggled.connect(_on_minimap_toggled_ui)
	GameState.help_toggled.connect(_on_help_toggled)
	GameState.toast_requested.connect(show_toast)
	GameState.interact_prompt_changed.connect(_on_prompt_changed)
	GameState.dialog_opened.connect(_on_dialog_opened)
	GameState.dialog_closed.connect(_on_dialog_closed)
	GameState.sitting_changed.connect(_on_sitting_ui)
	GameState.inspector_toggled.connect(_on_inspector_ui_toggled)

	_minimap.set_player(get_parent().get_node("Player") as CharacterBody3D)
	_refresh_buttons()
	_refresh_status()
	_refresh_minimap_visible()
	_refresh_hints()
	_on_settings_changed()


func _fonted(c: Control, size: int) -> void:
	if _ui_font != null:
		c.add_theme_font_override("font", _ui_font)
	c.add_theme_font_size_override("font_size", size)


# ---------- 样式工厂 ----------

func _panel_style(alpha: float = -1.0) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = PANEL_BG if alpha < 0.0 else Color(PANEL_BG.r, PANEL_BG.g, PANEL_BG.b, alpha)
	sb.border_color = PANEL_BORDER
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 14.0
	sb.content_margin_right = 14.0
	sb.content_margin_top = 9.0
	sb.content_margin_bottom = 9.0
	return sb


func _button_style(bg: Color) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(7)
	sb.content_margin_left = 10.0
	sb.content_margin_right = 10.0
	sb.content_margin_top = 5.0
	sb.content_margin_bottom = 5.0
	return sb


var _flat_toolbar_mode: bool = false

func _make_button(text: String, cb: Callable, flat_style: bool = false) -> Button:
	var b: Button = Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0.0, 38.0 if not flat_style else 34.0)
	_fonted(b, FONT_SIZE)
	b.add_theme_color_override("font_color", TEXT_COLOR)
	b.add_theme_color_override("font_hover_color", ACTIVE_COLOR)
	b.add_theme_color_override("font_pressed_color", ACTIVE_COLOR)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if flat_style:
		b.flat = true
		b.add_theme_stylebox_override("hover", _button_style(Color(0.34, 0.29, 0.22, 0.85)))
		b.add_theme_stylebox_override("pressed", _button_style(Color(0.55, 0.36, 0.18, 0.95)))
	else:
		b.add_theme_stylebox_override("normal", _button_style(Color(0.22, 0.19, 0.16, 0.68)))
		b.add_theme_stylebox_override("hover", _button_style(Color(0.34, 0.29, 0.22, 0.88)))
		b.add_theme_stylebox_override("pressed", _button_style(Color(0.55, 0.36, 0.18, 0.95)))
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	return b


func _make_group_label(text: String) -> Label:
	var l: Label = Label.new()
	l.text = text
	_fonted(l, 15)
	l.add_theme_color_override("font_color", Color(0.82, 0.76, 0.66, 0.9))
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l


func _make_separator() -> VSeparator:
	var sep: VSeparator = VSeparator.new()
	sep.custom_minimum_size = Vector2(8.0, 0.0)
	return sep


func _make_check(text: String, checked: bool, cb: Callable) -> CheckBox:
	var c: CheckBox = CheckBox.new()
	c.text = text
	c.button_pressed = checked
	_fonted(c, FONT_SIZE)
	c.add_theme_color_override("font_color", TEXT_COLOR)
	c.focus_mode = Control.FOCUS_NONE
	c.toggled.connect(cb)
	return c


# ---------- 各面板构建 ----------

func _build_toolbar() -> void:
	_toolbar = PanelContainer.new()
	_toolbar.add_theme_stylebox_override("panel", _panel_style())
	add_child(_toolbar)
	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 6)
	_toolbar.add_child(hbox)

	hbox.add_child(_make_group_label("视角"))
	_view_buttons["TOP"] = _make_button("俯视", func() -> void: GameState.set_view(GameState.ViewMode.TOP), true)
	_view_buttons["FP"] = _make_button("第一人称", func() -> void: GameState.set_view(GameState.ViewMode.FP), true)
	_view_buttons["AIR"] = _make_button("航拍", func() -> void: GameState.set_view(GameState.ViewMode.AIR), true)
	for key in ["TOP", "FP", "AIR"]:
		hbox.add_child(_view_buttons[key])

	hbox.add_child(_make_separator())
	hbox.add_child(_make_group_label("时辰"))
	for item in [{"key": "morning", "label": "晨"}, {"key": "noon", "label": "午"}, {"key": "afternoon", "label": "夕"}, {"key": "night", "label": "夜"}]:
		var tkey: String = str(item["key"])
		_time_buttons[tkey] = _make_button(str(item["label"]), _on_time_button.bind(tkey), true)
		hbox.add_child(_time_buttons[tkey])

	hbox.add_child(_make_separator())
	hbox.add_child(_make_group_label("机位"))
	for item in [{"key": "street", "label": "街"}, {"key": "water", "label": "水"}, {"key": "skyline", "label": "城"}]:
		var vkey: String = str(item["key"])
		_viewpoint_buttons[vkey] = _make_button(str(item["label"]), _on_vp_button.bind(vkey), true)
		hbox.add_child(_viewpoint_buttons[vkey])

	hbox.add_child(_make_separator())
	hbox.add_child(_make_group_label("天气"))
	_weather_buttons["clear"] = _make_button("晴", func() -> void: GameState.set_weather("clear"), true)
	_weather_buttons["rain"] = _make_button("雨", func() -> void: GameState.set_weather("rain"), true)
	hbox.add_child(_weather_buttons["clear"])
	hbox.add_child(_weather_buttons["rain"])

	hbox.add_child(_make_separator())
	_map_button = _make_button("地图(M)", func() -> void: GameState.toggle_minimap(), true)
	_map_button.tooltip_text = "显示 / 隐藏小镇地图，点击地图地标可传送或定位"
	hbox.add_child(_map_button)
	_inspect_button = _make_button("观察(O)", func() -> void: GameState.toggle_inspector(), true)
	_inspect_button.tooltip_text = "进入 NPC 观察室：单独观察人物/动物的建模、步态、动作与材质"
	hbox.add_child(_inspect_button)
	var chat_btn: Button = _make_button("聊天", _open_chat_hub, true)
	chat_btn.tooltip_text = "打开人物聊天列表：查看所有人、历史聊天记录与上次聊天时间"
	hbox.add_child(chat_btn)
	hbox.add_child(_make_button("足迹", _show_journal, true))
	_help_button = _make_button("帮助(H)", func() -> void: GameState.toggle_help(), true)
	hbox.add_child(_help_button)
	hbox.add_child(_make_button("设置", func() -> void: _toggle_drawer(), true))

	_toolbar.anchor_left = 0.0
	_toolbar.anchor_top = 0.0
	_toolbar.offset_left = 16.0
	_toolbar.offset_top = 16.0
	var size: Vector2 = _toolbar.get_combined_minimum_size()
	_toolbar.offset_right = 16.0 + size.x
	_toolbar.offset_bottom = 16.0 + size.y


func _build_perf() -> void:
	_perf_panel = PanelContainer.new()
	_perf_panel.add_theme_stylebox_override("panel", _panel_style())
	add_child(_perf_panel)
	_perf_label = Label.new()
	_fonted(_perf_label, 17)
	_perf_label.add_theme_color_override("font_color", Color(0.86, 0.93, 1.0, 1.0))
	_perf_panel.add_child(_perf_label)
	_perf_panel.anchor_left = 1.0
	_perf_panel.anchor_right = 1.0
	_perf_panel.offset_left = -396.0
	_perf_panel.offset_right = -16.0
	_perf_panel.offset_top = 16.0
	_perf_panel.offset_bottom = 146.0
	_perf_panel.visible = GameState.show_fps


func _build_drawer() -> void:
	_drawer = PanelContainer.new()
	_drawer.add_theme_stylebox_override("panel", _panel_style(0.92))
	add_child(_drawer)
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 9)
	_drawer.add_child(vbox)
	var title: Label = Label.new()
	title.text = "设置"
	_fonted(title, 22)
	title.add_theme_color_override("font_color", TEXT_COLOR)
	vbox.add_child(title)

	_check_fps = _make_check("显示帧率与性能", GameState.show_fps, _on_check_fps_toggled)
	_check_adaptive = _make_check("自适应分辨率", GameState.adaptive, _on_check_adaptive_toggled)
	_check_fog = _make_check("环境雾", GameState.fog_enabled, _on_check_fog_toggled)
	_check_hints = _make_check("显示操作提示", GameState.show_hints, _on_check_hints_toggled)
	_check_sound = _make_check("环境音与音效", GameState.sound_enabled, _on_check_sound_toggled)
	for c in [_check_fps, _check_adaptive, _check_fog, _check_hints, _check_sound]:
		vbox.add_child(c)

	var vol_row: HBoxContainer = HBoxContainer.new()
	vol_row.add_theme_constant_override("separation", 10)
	_vol_label = Label.new()
	_vol_label.text = "音量 %d%%" % int(round(GameState.volume * 100.0))
	_fonted(_vol_label, 17)
	_vol_label.add_theme_color_override("font_color", TEXT_COLOR)
	_vol_label.custom_minimum_size = Vector2(96.0, 0.0)
	vol_row.add_child(_vol_label)
	var slider: HSlider = HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.05
	slider.value = GameState.volume
	slider.custom_minimum_size = Vector2(150.0, 0.0)
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.value_changed.connect(_on_volume_changed)
	vol_row.add_child(slider)
	vbox.add_child(vol_row)

	var scale_row: HBoxContainer = HBoxContainer.new()
	scale_row.add_theme_constant_override("separation", 6)
	var plabel: Label = Label.new()
	plabel.text = "像素比"
	_fonted(plabel, 16)
	plabel.add_theme_color_override("font_color", TEXT_COLOR)
	scale_row.add_child(plabel)
	for s in [0.5, 0.6, 0.7, 0.85, 1.0]:
		var val: float = float(s)
		var b: Button = _make_button(str(val), func() -> void: _apply_manual_scale(val))
		b.custom_minimum_size = Vector2(42.0, 32.0)
		scale_row.add_child(b)
	vbox.add_child(scale_row)

	vbox.add_child(_make_button("返回", func() -> void: _toggle_drawer(false)))
	_drawer.anchor_left = 1.0
	_drawer.anchor_right = 1.0
	_drawer.offset_left = -312.0
	_drawer.offset_right = -16.0
	_drawer.offset_top = 160.0
	_drawer.offset_bottom = 620.0
	_drawer.visible = false


func _build_status() -> void:
	var panel: PanelContainer = PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _panel_style())
	add_child(panel)
	_status = Label.new()
	_fonted(_status, 17)
	_status.add_theme_color_override("font_color", TEXT_COLOR)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	panel.add_child(_status)
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -360.0
	panel.offset_right = 360.0
	panel.offset_bottom = -16.0
	panel.offset_top = -64.0


func _build_hints() -> void:
	_hint_panel = PanelContainer.new()
	_hint_panel.add_theme_stylebox_override("panel", _panel_style(0.64))
	add_child(_hint_panel)
	_hint_label = Label.new()
	_fonted(_hint_label, 15)
	_hint_label.add_theme_color_override("font_color", Color(0.92, 0.88, 0.80, 0.95))
	_hint_panel.add_child(_hint_label)
	_hint_panel.offset_left = 16.0
	_hint_panel.offset_top = _toolbar.offset_bottom + 10.0
	_hint_panel.offset_right = 980.0
	_hint_panel.offset_bottom = _hint_panel.offset_top + 36.0


func _build_prompt() -> void:
	_prompt_panel = PanelContainer.new()
	_prompt_panel.add_theme_stylebox_override("panel", _panel_style(0.86))
	add_child(_prompt_panel)
	_prompt_label = Label.new()
	_fonted(_prompt_label, 20)
	_prompt_label.add_theme_color_override("font_color", ACTIVE_COLOR)
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_panel.add_child(_prompt_label)
	_prompt_panel.anchor_left = 0.5
	_prompt_panel.anchor_right = 0.5
	_prompt_panel.anchor_top = 1.0
	_prompt_panel.anchor_bottom = 1.0
	_prompt_panel.offset_left = -290.0
	_prompt_panel.offset_right = 290.0
	_prompt_panel.offset_top = -124.0
	_prompt_panel.offset_bottom = -76.0
	_prompt_panel.visible = false


func _build_toast() -> void:
	_toast_panel = PanelContainer.new()
	_toast_panel.add_theme_stylebox_override("panel", _panel_style(0.88))
	add_child(_toast_panel)
	_toast_label = Label.new()
	_fonted(_toast_label, 19)
	_toast_label.add_theme_color_override("font_color", ACTIVE_COLOR)
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_panel.add_child(_toast_label)
	_toast_panel.anchor_left = 0.5
	_toast_panel.anchor_right = 0.5
	_toast_panel.offset_left = -320.0
	_toast_panel.offset_right = 320.0
	_toast_panel.offset_top = 102.0
	_toast_panel.offset_bottom = 154.0
	_toast_panel.visible = false


func _build_minimap() -> void:
	_minimap_panel = PanelContainer.new()
	_minimap_panel.add_theme_stylebox_override("panel", _panel_style(0.86))
	add_child(_minimap_panel)
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 5)
	_minimap_panel.add_child(vbox)
	_minimap_title = Label.new()
	_minimap_title.text = "小镇地图 · M 开关"
	_fonted(_minimap_title, 15)
	_minimap_title.add_theme_color_override("font_color", TEXT_COLOR)
	vbox.add_child(_minimap_title)
	_minimap = load("res://hud/minimap.gd").new() as Control
	_minimap.custom_minimum_size = Vector2(250.0, 224.0)
	_minimap.landmark_selected.connect(_on_map_landmark)
	vbox.add_child(_minimap)
	_minimap_panel.anchor_left = 1.0
	_minimap_panel.anchor_right = 1.0
	_minimap_panel.anchor_top = 1.0
	_minimap_panel.anchor_bottom = 1.0
	_minimap_panel.offset_left = -304.0
	_minimap_panel.offset_right = -16.0
	_minimap_panel.offset_top = -316.0
	_minimap_panel.offset_bottom = -16.0


func _build_help() -> void:
	_help_panel = PanelContainer.new()
	_help_panel.add_theme_stylebox_override("panel", _panel_style(0.95))
	add_child(_help_panel)
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	_help_panel.add_child(vbox)
	_help_vbox = vbox
	var title: Label = Label.new()
	title.text = "漫游与互动指南"
	_fonted(title, 24)
	title.add_theme_color_override("font_color", ACTIVE_COLOR)
	vbox.add_child(title)
	var body: Label = Label.new()
	body.text = (
		"【俯视】WASD / 方向键：按镜头朝向平移　右键拖动：旋转　滚轮：缩放　Home：回城中心\n" +
		"【第一人称】WASD：移动　Shift：奔跑　Space：跳跃　鼠标：环顾　Tab / Esc：释放鼠标点 UI\n" +
		"【航拍】自动环绕城市；按 WASD / Space / C 接管飞行，松手 2 秒后自动恢复环绕\n" +
		"【互动 E】靠近店铺柜台与店主聊天喝茶；靠近长椅坐下歇脚（再按 E 或方向键起身）；\n" +
		"　　　　 靠近池塘边撒食喂锦鲤；靠近小动物轻摸互动；靠近地标查看导览。\n" +
		"【地图 M】开关右下角小镇地图；点击彩色地标：第一人称下传送过去，俯视下镜头定位过去。\n" +
		"【其他】P：切换像素比（自动暂停自适应）　固定机位：按 Esc 或点上方视角恢复自由视角"
	)
	_fonted(body, 20)
	body.add_theme_constant_override("line_spacing", 5)
	body.add_theme_color_override("font_color", TEXT_COLOR)
	vbox.add_child(body)
	_help_body = body
	vbox.add_child(_make_button("开始漫游（H / Esc）", func() -> void: GameState.set_help_open(false)))
	_help_panel.anchor_left = 0.5
	_help_panel.anchor_right = 0.5
	_help_panel.anchor_top = 0.5
	_help_panel.anchor_bottom = 0.5
	_help_panel.offset_left = -520.0
	_help_panel.offset_right = 520.0
	_help_panel.offset_top = -285.0
	_help_panel.offset_bottom = 285.0
	_help_panel.visible = false


func _build_dialog() -> void:
	_dialog_panel = PanelContainer.new()
	var ds := StyleBoxFlat.new()
	ds.bg_color = Color(0.05, 0.07, 0.11, 0.97)
	ds.border_color = Color(0.98, 0.78, 0.36, 0.9)
	ds.set_border_width_all(2)
	ds.set_corner_radius_all(14)
	ds.content_margin_left = 34.0
	ds.content_margin_right = 34.0
	ds.content_margin_top = 26.0
	ds.content_margin_bottom = 26.0
	_dialog_panel.add_theme_stylebox_override("panel", ds)
	_dialog_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_dialog_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(_dialog_panel)
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Microsoft YaHei", "PingFang SC", "Noto Sans CJK SC"])
	sf.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	sf.multichannel_signed_distance_field = true
	sf.msdf_size = 64
	sf.msdf_pixel_range = 8
	_dialog_font = sf
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 22)
	_dialog_panel.add_child(vbox)
	_dialog_vbox = vbox
	_dialog_title = Label.new()
	_dialog_title.add_theme_font_override("font", _dialog_font)
	_dialog_title.add_theme_font_size_override("font_size", 40)
	_dialog_title.add_theme_color_override("font_color", ACTIVE_COLOR)
	vbox.add_child(_dialog_title)
	_dialog_body = Label.new()
	_dialog_body.add_theme_font_override("font", _dialog_font)
	_dialog_body.add_theme_font_size_override("font_size", 34)
	_dialog_body.add_theme_color_override("font_color", Color(0.98, 0.98, 0.97))
	_dialog_body.add_theme_constant_override("line_spacing", 12)
	_dialog_body.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_dialog_body.custom_minimum_size = Vector2(1180.0, 120.0)
	_dialog_body.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	vbox.add_child(_dialog_body)
	_dialog_buttons = HBoxContainer.new()
	_dialog_buttons.add_theme_constant_override("separation", 20)
	_dialog_buttons.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	vbox.add_child(_dialog_buttons)
	_dialog_panel.anchor_left = 0.5
	_dialog_panel.anchor_right = 0.5
	_dialog_panel.anchor_top = 0.5
	_dialog_panel.anchor_bottom = 0.5
	_dialog_panel.offset_left = -660.0
	_dialog_panel.offset_right = 660.0
	_dialog_panel.offset_top = -220.0
	_dialog_panel.offset_bottom = 220.0
	_dialog_panel.visible = false



func _on_time_ui(_p: String) -> void:
	_refresh_buttons()
	_refresh_status()


func _on_weather_ui(_m: String) -> void:
	_refresh_buttons()
	_refresh_status()


func _on_viewpoint_ui(_n: String) -> void:
	_refresh_buttons()
	_refresh_status()
	_refresh_hints()


func _on_viewpoint_cleared_ui() -> void:
	_refresh_buttons()
	_refresh_status()
	_refresh_hints()


func _on_minimap_toggled_ui(_v: bool) -> void:
	_refresh_buttons()
	_refresh_minimap_visible()


func _on_inspector_ui_toggled(open: bool) -> void:
	visible = not open
	if open:
		GameState.set_interact_prompt("")
		GameState.close_dialog()
		GameState.set_help_open(false)
	else:
		_refresh_buttons()
		_refresh_status()
		_refresh_hints()
		_on_settings_changed()


func _on_sitting_ui(_s: bool) -> void:
	_refresh_hints()


func _on_time_button(key: String) -> void:
	GameState.set_time(key)


func _on_vp_button(key: String) -> void:
	GameState.apply_viewpoint(key)


func _on_check_fps_toggled(p: bool) -> void:
	GameState.show_fps = p
	_save_settings_signals()


func _on_check_adaptive_toggled(p: bool) -> void:
	GameState.adaptive = p
	_save_settings_signals()


func _on_check_fog_toggled(p: bool) -> void:
	GameState.fog_enabled = p
	_save_settings_signals()


func _on_check_hints_toggled(p: bool) -> void:
	GameState.show_hints = p
	_save_settings_signals()


func _on_check_sound_toggled(p: bool) -> void:
	GameState.sound_enabled = p
	_save_settings_signals()


func _on_volume_changed(v: float) -> void:
	GameState.volume = v
	_vol_label.text = "音量 %d%%" % int(round(v * 100.0))
	_save_settings_signals()


# ---------- 行为与状态刷新 ----------

func _save_settings_signals() -> void:
	GameState.save_settings()
	GameState.settings_changed.emit()


func _toggle_drawer(force: Variant = null) -> void:
	if force != null:
		_drawer.visible = bool(force)
	else:
		_drawer.visible = not _drawer.visible
	if _drawer.visible:
		_drawer.offset_top = (_perf_panel.offset_bottom + 10.0) if _perf_panel.visible else 16.0
		_drawer.offset_bottom = _drawer.offset_top + 540.0
	if _drawer.visible and GameState.view_mode == GameState.ViewMode.FP:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func _apply_manual_scale(value: float) -> void:
	Config.apply_pixel_scale(value)
	if GameState.adaptive:
		GameState.adaptive = false
	GameState.save_settings()
	GameState.settings_changed.emit()
	show_toast("像素比 %.2f（已暂停自适应）" % Config.pixel_scale)


func _on_map_landmark(id: String) -> void:
	for item in Config.MAP_LANDMARKS:
		if str(item["id"]) != id:
			continue
		if GameState.view_mode == GameState.ViewMode.FP:
			var player: CharacterBody3D = get_parent().get_node("Player") as CharacterBody3D
			if player.has_method("teleport_to"):
				player.teleport_to(item["spawn"], item["look"])
			_minimap_title.text = "已到达 · " + str(item["name"])
			_minimap_title_reset = 3.0
			_refresh_status()
		else:
			GameState.clear_viewpoint()
			var rig: Node = get_parent().get_node("CameraRig")
			if rig.has_method("focus_on"):
				rig.focus_on(Vector3((item["pos"] as Vector2).x, 0.0, (item["pos"] as Vector2).y))
			_minimap_title.text = "定位 · " + str(item["name"])
			_minimap_title_reset = 3.0
		return


func _open_chat_hub() -> void:
	if GameState.inspector_open:
		GameState.set_inspector_open(false)
	if GameState.dialog_active:
		GameState.close_dialog()
	Society.chat_hub_requested.emit()


func _show_journal() -> void:
	var names: Array[String] = []
	for item in Config.MAP_LANDMARKS:
		var id: String = str(item["id"])
		var mark: String = "✓ " if GameState.visited.has(id) else "· "
		names.append(mark + str(item["name"]))
	GameState.open_dialog(
		"漫游足迹（已打卡 %d / %d 处）" % [GameState.visited.size(), Config.MAP_LANDMARKS.size()],
		"已到访地标会打勾。去过的街角，都是这座小镇的故事。\n\n" + "\n".join(names) + "\n\n（第一人称靠近地标或点击小地图可前往）",
		[{"id": "close", "label": "继续漫游"}]
	)


func _on_dialog_option(id: String) -> void:
	GameState.close_dialog()
	GameState.choose_dialog(id)
	if id == "close":
		_sync_mouse_after_popup.call_deferred()


func _sync_mouse_after_popup() -> void:
	if GameState.view_mode == GameState.ViewMode.FP and not GameState.dialog_active and not GameState.help_open:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func _on_dialog_opened(title: String, body: String, options: Array) -> void:
	GameState.set_help_open(false)
	_dialog_title.text = title
	_dialog_body.text = body
	for child in _dialog_buttons.get_children():
		child.queue_free()
	for opt in options:
		var oid: String = str(opt.get("id", "close"))
		var b: Button = _make_button(str(opt.get("label", "继续")), func() -> void: _on_dialog_option(oid))
		b.add_theme_font_override("font", _dialog_font)
		b.add_theme_font_size_override("font_size", 30)
		b.add_theme_color_override("font_color", Color(0.99, 0.98, 0.95))
		b.add_theme_stylebox_override("normal", _button_style(Color(0.36, 0.26, 0.16, 0.98)))
		b.add_theme_stylebox_override("hover", _button_style(Color(0.48, 0.35, 0.20, 1.0)))
		b.custom_minimum_size = Vector2(240.0, 70.0)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_dialog_buttons.add_child(b)
	# 宽度 1180 逻辑像素、字号 34：每行约 31~33 个汉字
	var est_lines: int = maxi(2, int(ceil(float(body.length()) / 31.0))) + body.count("\n")
	_dialog_body.custom_minimum_size = Vector2(1180.0, float(est_lines) * 52.0 + 18.0)
	var panel_h: float = clampf(_dialog_vbox.get_combined_minimum_size().y + 64.0, 380.0, 1180.0)
	_dialog_panel.offset_top = -panel_h * 0.5
	_dialog_panel.offset_bottom = panel_h * 0.5
	_dialog_panel.visible = true
	_prompt_panel.visible = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func _on_dialog_closed() -> void:
	_dialog_panel.visible = false


func _on_help_toggled(open: bool) -> void:
	if open and _help_body != null:
		_help_body.custom_minimum_size = Vector2(960.0, 0.0)
		var hh: float = clampf(_help_vbox.get_combined_minimum_size().y + 40.0, 420.0, 640.0)
		_help_panel.offset_top = -hh * 0.5
		_help_panel.offset_bottom = hh * 0.5
	_help_panel.visible = open
	if open:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	else:
		_sync_mouse_after_popup.call_deferred()
	_refresh_buttons()
	_refresh_hints()


func _on_view_or_mode() -> void:
	_refresh_buttons()
	_refresh_status()
	_refresh_hints()
	_refresh_minimap_visible()


func _refresh_minimap_visible() -> void:
	if _minimap_panel != null:
		_minimap_panel.visible = GameState.minimap_visible


func _refresh_buttons() -> void:
	_set_active(_view_buttons["TOP"], GameState.view_mode == GameState.ViewMode.TOP and GameState.active_viewpoint == "")
	_set_active(_view_buttons["FP"], GameState.view_mode == GameState.ViewMode.FP)
	_set_active(_view_buttons["AIR"], GameState.view_mode == GameState.ViewMode.AIR)
	for key in _time_buttons:
		_set_active(_time_buttons[key], key == GameState.current_time)
	for key in _viewpoint_buttons:
		_set_active(_viewpoint_buttons[key], key == GameState.active_viewpoint)
	for key in _weather_buttons:
		_set_active(_weather_buttons[key], key == GameState.weather)
	_set_active(_map_button, GameState.minimap_visible)
	_set_active(_help_button, GameState.help_open)
	_set_active(_inspect_button, GameState.inspector_open)


func _set_active(b: Button, active: bool) -> void:
	if b != null:
		b.modulate = Color.WHITE
		if b.flat:
			b.add_theme_color_override("font_color", ACTIVE_COLOR if active else IDLE_COLOR)
		else:
			b.modulate = ACTIVE_COLOR if active else IDLE_COLOR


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
	_status.text = "时辰 %s  ·  天气 %s  ·  机位 %s  ·  视角 %s  ·  足迹 %d/%d" % [
		str(time_names.get(GameState.current_time, GameState.current_time)),
		weather_name,
		str(vp_names.get(GameState.active_viewpoint, GameState.active_viewpoint)),
		view_name,
		GameState.visited.size(),
		Config.MAP_LANDMARKS.size(),
	]


func _refresh_hints() -> void:
	if _hint_panel == null:
		return
	_hint_panel.visible = GameState.show_hints and not GameState.help_open and not GameState.dialog_active
	if GameState.active_viewpoint != "":
		_hint_label.text = "已锁定固定机位（夜景晴天）· 按 Esc 或点击上方「俯视 / 第一人称 / 航拍」恢复自由漫游"
	elif GameState.sitting:
		_hint_label.text = "正在歇脚 · 移动鼠标可看看街景 · 按 E 或方向键起身"
	elif GameState.view_mode == GameState.ViewMode.FP:
		_hint_label.text = "WASD 移动 · Shift 奔跑 · Space 跳跃 · E 互动 · Tab 释放/锁定鼠标 · M 地图 · P 像素比 · H 帮助"
	elif GameState.view_mode == GameState.ViewMode.AIR:
		_hint_label.text = "自动环绕中 · WASD / Space / C 手动飞行 · Home 回俯视中心 · M 地图 · H 帮助"
	else:
		_hint_label.text = "WASD 平移（随镜头朝向）· 右键旋转 · 滚轮缩放 · Home 回城中心 · 点地图地标定位 · H 帮助"


func _on_prompt_changed(text: String) -> void:
	_prompt_panel.visible = text != "" and not GameState.dialog_active and not GameState.help_open
	_prompt_label.text = text


func show_toast(text: String) -> void:
	_toast_label.text = text
	_toast_panel.visible = true
	_toast_left = 3.2


func _on_settings_changed() -> void:
	if _perf_panel != null:
		_perf_panel.visible = GameState.show_fps
	for pair in [
		[_check_fps, GameState.show_fps],
		[_check_adaptive, GameState.adaptive],
		[_check_fog, GameState.fog_enabled],
		[_check_hints, GameState.show_hints],
		[_check_sound, GameState.sound_enabled],
	]:
		var cb: CheckBox = pair[0]
		if cb != null:
			cb.set_pressed_no_signal(bool(pair[1]))
	if _vol_label != null:
		_vol_label.text = "音量 %d%%" % int(round(GameState.volume * 100.0))
	_refresh_hints()


# ---------- 每帧与全局快捷键 ----------

func _process(delta: float) -> void:
	_accum += delta
	if GameState.shooting_active and _toast_panel != null and _toast_panel.visible:
		_toast_left = 0.0
		_toast_panel.visible = false
	if _toast_left > 0.0:
		_toast_left -= delta
		if _toast_left <= 0.0:
			_toast_panel.visible = false
	if _minimap_title_reset > 0.0:
		_minimap_title_reset -= delta
		if _minimap_title_reset <= 0.0:
			_minimap_title.text = "小镇地图 · M 开关 · 点击地标前往"
	if _crosshair != null:
		_crosshair.visible = GameState.view_mode == GameState.ViewMode.FP \
			and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED \
			and not GameState.dialog_active and not GameState.help_open \
			and not GameState.shooting_active \
			and not GameState.shooting_active
	if _accum >= 0.4:
		_accum = 0.0
		_update_perf_label()


func _update_perf_label() -> void:
	if _perf_label == null or not GameState.show_fps:
		return
	var avg_ms: float = maxf(Perf.average_ms(), 0.1)
	var fps_est: float = 1000.0 / avg_ms
	var scale: float = float(Config.pixel_scale)
	var rt: Vector2 = get_viewport().get_texture().get_size()
	var ver: String = str(Engine.get_version_info().get("string", Engine.get_version_info()["major"]))
	_perf_label.text = "Godot %s · 动漫小镇\nFPS %.0f   帧 %.2f ms\nDC %d   面 %.1f万\n像素比 %.2f → %dx%d\n[M] 地图  [P] 像素比" % [
		ver.substr(0, 5), fps_est, avg_ms,
		Perf.draw_calls(), float(Perf.primitives()) / 10000.0,
		scale, int(rt.x), int(rt.y),
	]


func _unhandled_input(event: InputEvent) -> void:
	if GameState.inspector_open or GameState.society_modal_open:
		return
	if not (event is InputEventKey):
		return
	var key: InputEventKey = event as InputEventKey
	if not key.pressed or key.echo:
		return
	if key.keycode == KEY_ESCAPE:
		if GameState.dialog_active:
			GameState.close_dialog()
			_sync_mouse_after_popup.call_deferred()
			get_viewport().set_input_as_handled()
		elif GameState.help_open:
			GameState.set_help_open(false)
			get_viewport().set_input_as_handled()
		return
	if key.keycode == KEY_P:
		var steps: Array[float] = Config.pixel_scale_steps()
		var next: float = steps[0]
		for s in steps:
			if s > Config.pixel_scale + 0.001:
				next = s
				break
		_apply_manual_scale(next)
		get_viewport().set_input_as_handled()
	elif key.keycode == KEY_M:
		GameState.toggle_minimap()
		get_viewport().set_input_as_handled()
	elif key.keycode == KEY_H:
		GameState.toggle_help()
		get_viewport().set_input_as_handled()

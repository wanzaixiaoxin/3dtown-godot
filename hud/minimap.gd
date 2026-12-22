# ref: GF3, GF10 | 第一人称小地图：路网、地标按钮与玩家方向
extends Control

signal landmark_selected(id: String)

var _player: CharacterBody3D
var _buttons: Array[Button] = []

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_create_buttons()
	resized.connect(_layout_buttons)
	_layout_buttons()

func set_player(player: CharacterBody3D) -> void:
	_player = player

func _map_point(world: Vector2) -> Vector2:
	var margin: float = 16.0
	var usable: Vector2 = size - Vector2(margin * 2.0, margin * 2.0)
	return Vector2(margin, margin) + (world + Vector2(260.0, 260.0)) / 520.0 * usable

func _create_buttons() -> void:
	for item in Config.MAP_LANDMARKS:
		var button: Button = Button.new()
		button.text = str(item["short"])
		button.tooltip_text = "前往" + str(item["name"])
		button.focus_mode = Control.FOCUS_NONE
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		button.custom_minimum_size = Vector2(30.0, 24.0)
		button.add_theme_font_size_override("font_size", 14)
		button.add_theme_color_override("font_color", Color(0.08, 0.12, 0.15, 1.0))
		button.add_theme_stylebox_override("normal", _button_style(item["color"], 0.92))
		button.add_theme_stylebox_override("hover", _button_style(Color.WHITE, 1.0))
		button.add_theme_stylebox_override("pressed", _button_style(item["color"], 1.0))
		button.set_meta("landmark_id", str(item["id"]))
		button.pressed.connect(_on_landmark_pressed.bind(str(item["id"])))
		add_child(button)
		_buttons.append(button)

func _button_style(color: Color, alpha: float) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(color.r, color.g, color.b, alpha)
	style.set_corner_radius_all(7)
	style.content_margin_left = 3.0
	style.content_margin_right = 3.0
	style.content_margin_top = 1.0
	style.content_margin_bottom = 1.0
	return style

func _layout_buttons() -> void:
	for i in range(_buttons.size()):
		var item: Dictionary = Config.MAP_LANDMARKS[i]
		var button: Button = _buttons[i]
		button.position = _map_point(item["pos"]) - button.size * 0.5

func _on_landmark_pressed(id: String) -> void:
	landmark_selected.emit(id)

func _process(_delta: float) -> void:
	if visible and _player != null:
		queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.035, 0.065, 0.075, 0.94))
	var road_color: Color = Color(0.32, 0.37, 0.39, 1.0)
	var road_width: float = size.x / 520.0
	for line in Config.ROAD_LINES:
		var width: float = maxf(1.5, Config.road_width(line) * road_width)
		draw_line(_map_point(Vector2(line, -260.0)), _map_point(Vector2(line, 260.0)), road_color, width, true)
		draw_line(_map_point(Vector2(-260.0, line)), _map_point(Vector2(260.0, line)), road_color, width, true)
	var street_color: Color = Color(0.72, 0.62, 0.44, 1.0)
	draw_line(_map_point(Vector2(0.0, -175.0)), _map_point(Vector2(0.0, 175.0)), street_color, 3.0, true)
	draw_circle(_map_point(Vector2(Config.POND_X, Config.POND_Z)), Config.POND_R * road_width, Color(0.12, 0.42, 0.54, 1.0))
	draw_arc(_map_point(Vector2.ZERO), Config.PLAZA_RADIUS * road_width, 0.0, TAU, 32, Color(0.68, 0.65, 0.56, 1.0), 1.5, true)
	var top_left: Vector2 = _map_point(Vector2(-260.0, -260.0))
	var bottom_right: Vector2 = _map_point(Vector2(260.0, 260.0))
	draw_rect(Rect2(top_left, bottom_right - top_left), Color(0.60, 0.58, 0.48, 0.8), false, 1.5)
	if _player == null:
		return
	var pos: Vector2 = _map_point(Vector2(_player.global_position.x, _player.global_position.z))
	var yaw: float = (_player.get_node("Camera3D") as Camera3D).global_rotation.y
	var forward: Vector2 = Vector2(-sin(yaw), -cos(yaw))
	var right: Vector2 = Vector2(-forward.y, forward.x)
	var points: PackedVector2Array = PackedVector2Array([
		pos + forward * 8.0, pos - forward * 5.0 + right * 4.5, pos - forward * 5.0 - right * 4.5,
	])
	draw_colored_polygon(points, Color(1.0, 0.88, 0.28, 1.0))
	draw_circle(pos, 2.0, Color.WHITE)

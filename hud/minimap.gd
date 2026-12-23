# ref: GF3, GF10 | 小镇地图：底图贴图缓存 + 合批地标徽章绘制与点击命中
extends Control

signal landmark_selected(id: String)

var _player: CharacterBody3D
var _bg_tex: Texture2D = null
var _btn_font: Font = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Microsoft YaHei", "PingFang SC", "Noto Sans CJK SC"])
	_btn_font = sf
	resized.connect(queue_redraw)
	_bake_background.call_deferred()


func set_player(player: CharacterBody3D) -> void:
	_player = player


func _badge_rect(item: Dictionary) -> Rect2:
	var center: Vector2 = _map_point_for(size, item["pos"])
	return Rect2(center - Vector2(14.0, 11.5), Vector2(28.0, 23.0))


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			for item in Config.MAP_LANDMARKS:
				if _badge_rect(item).has_point(mb.position):
					_on_landmark_pressed(str(item["id"]))
					break
		accept_event()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		var hover_name: String = ""
		for item in Config.MAP_LANDMARKS:
			if _badge_rect(item).has_point(mm.position):
				hover_name = str(item["name"])
				break
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if hover_name != "" else Control.CURSOR_ARROW
		tooltip_text = ("前往" + hover_name) if hover_name != "" else "点击彩色地标前往或定位"


func _on_landmark_pressed(id: String) -> void:
	landmark_selected.emit(id)


func _process(_delta: float) -> void:
	if visible and _player != null:
		queue_redraw()


func _map_point_for(s: Vector2, world: Vector2) -> Vector2:
	var margin: float = 12.0
	var usable: Vector2 = s - Vector2(margin * 2.0, margin * 2.0)
	return Vector2(margin, margin) + (world + Vector2(260.0, 260.0)) / 520.0 * usable


func _bake_background() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var vp := SubViewport.new()
	vp.size = Vector2i(maxi(int(size.x), 64), maxi(int(size.y), 64))
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	var drawer: Control = _BgDrawer.new()
	drawer.size = Vector2(vp.size)
	vp.add_child(drawer)
	add_child(vp)
	for i in range(4):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	if is_instance_valid(vp):
		var img: Image = vp.get_texture().get_image()
		if img != null and not img.is_empty():
			_bg_tex = ImageTexture.create_from_image(img)
		remove_child(vp)
		vp.queue_free()
	queue_redraw()


func _draw_static(target: CanvasItem, s: Vector2) -> void:
	var scale_px: float = s.x / 520.0
	target.draw_rect(Rect2(Vector2.ZERO, s), Color(0.045, 0.075, 0.085, 1.0))
	for d in Config.DISTRICTS:
		var w: float = float(d["w"]) * scale_px
		var h: float = float(d["d"]) * scale_px
		var p: Vector2 = _map_point_for(s, Vector2(float(d["x"]) - float(d["w"]) * 0.5, float(d["z"]) - float(d["d"]) * 0.5))
		target.draw_rect(Rect2(p, Vector2(w, h)), Color(0.28, 0.32, 0.33, 0.35))
	var road_color: Color = Color(0.36, 0.41, 0.43, 1.0)
	for line in Config.ROAD_LINES:
		var width: float = maxf(1.5, Config.road_width(line) * scale_px)
		target.draw_line(_map_point_for(s, Vector2(line, -260.0)), _map_point_for(s, Vector2(line, 260.0)), road_color, width, true)
		target.draw_line(_map_point_for(s, Vector2(-260.0, line)), _map_point_for(s, Vector2(260.0, line)), road_color, width, true)
	target.draw_line(_map_point_for(s, Vector2(0.0, -175.0)), _map_point_for(s, Vector2(0.0, 175.0)), Color(0.78, 0.66, 0.45, 1.0), 3.0, true)
	target.draw_circle(_map_point_for(s, Vector2(Config.POND_X, Config.POND_Z)), Config.POND_R * scale_px, Color(0.16, 0.48, 0.60, 1.0))
	var top_left: Vector2 = _map_point_for(s, Vector2(-260.0, -260.0))
	var bottom_right: Vector2 = _map_point_for(s, Vector2(260.0, 260.0))
	target.draw_rect(Rect2(top_left, bottom_right - top_left), Color(0.60, 0.58, 0.48, 0.8), false, 1.5)


func _draw() -> void:
	if _bg_tex != null:
		draw_texture_rect(_bg_tex, Rect2(Vector2.ZERO, size), false)
	else:
		_draw_static(self, size)
	if _player != null:
		var pos: Vector2 = _map_point_for(size, Vector2(_player.global_position.x, _player.global_position.z))
		var yaw: float = (_player.get_node("Camera3D") as Camera3D).global_rotation.y
		var forward: Vector2 = Vector2(-sin(yaw), -cos(yaw))
		var right: Vector2 = Vector2(-forward.y, forward.x)
		var points: PackedVector2Array = PackedVector2Array([
			pos + forward * 8.0, pos - forward * 5.0 + right * 4.5, pos - forward * 5.0 - right * 4.5,
		])
		draw_colored_polygon(points, Color(1.0, 0.88, 0.28, 1.0))
		draw_circle(pos, 2.0, Color.WHITE)
	# 先画全部色块再画全部文字，同色纹理连续合批，避免按钮逐个打断
	for item in Config.MAP_LANDMARKS:
		var r: Rect2 = _badge_rect(item)
		draw_rect(r, item["color"])
		draw_rect(r, Color(0.08, 0.12, 0.15, 0.5), false, 1.0)
	for item in Config.MAP_LANDMARKS:
		var r2: Rect2 = _badge_rect(item)
		draw_string(_btn_font, Vector2(r2.position.x, r2.position.y + 16.5), str(item["short"]), HORIZONTAL_ALIGNMENT_CENTER, r2.size.x, 14, Color(0.08, 0.12, 0.15, 1.0))


class _BgDrawer:
	extends Control
	func _draw() -> void:
		var owner_minimap: Control = get_parent().get_parent() as Control
		if owner_minimap != null and owner_minimap.has_method("_draw_static"):
			owner_minimap.call("_draw_static", self, size)

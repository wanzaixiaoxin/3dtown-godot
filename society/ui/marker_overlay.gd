# ref: GF6, GF10 | 3D 屏幕标记投影层：第一人称下给附近具名街坊绘制温和的名字与距离标记，方便街区寻人
extends Control

var _bridge: Node3D = null
var _font: Font = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Microsoft YaHei", "PingFang SC", "Noto Sans CJK SC"])
	_font = sf


func bind_bridge(b: Node3D) -> void:
	_bridge = b


func _process(_delta: float) -> void:
	if is_visible_in_tree():
		queue_redraw()


func _draw() -> void:
	if _bridge == null or _font == null or GameState.inspector_open:
		return
	var in_meet: bool = bool(Society.meeting.get("active", false))
	if GameState.view_mode != GameState.ViewMode.FP and not in_meet:
		return
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		return
	var player: Node3D = _bridge.get_parent().get_node_or_null("Player") as Node3D
	if player == null:
		return
	var avatars_root: Node3D = _bridge.get_node_or_null("AvatarsRoot") as Node3D
	if avatars_root == null:
		avatars_root = _bridge.get_node_or_null("NamedAvatars") as Node3D
	if avatars_root == null or not avatars_root.visible:
		return
	if in_meet:
		for c_m in avatars_root.get_children():
			var n_m := c_m as Node3D
			if not n_m.visible or n_m.global_position.distance_to(_bridge.get("meeting_props").position) >= 5.0:
				continue
			var wp_m: Vector3 = n_m.global_position + Vector3(0, 1.95, 0)
			if cam.is_position_behind(wp_m):
				continue
			var sp_m: Vector2 = cam.unproject_position(wp_m)
			var aid_m: String = str(n_m.get("actor_id"))
			var nm_s: String = str((Society.actors.get(aid_m, {}) as Dictionary).get("name", aid_m))
			var twm: float = _font.get_string_size(nm_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 12.0
			draw_rect(Rect2(sp_m - Vector2(twm * 0.5, 12.0), Vector2(twm, 20.0)), Color(0.06, 0.08, 0.11, 0.78), true)
			draw_string(_font, sp_m - Vector2(twm * 0.5 - 6.0, 2.0), nm_s, HORIZONTAL_ALIGNMENT_LEFT, twm, 13, Color(1.0, 0.91, 0.68))
		return
	var drawn: int = 0
	for child in avatars_root.get_children():
		if drawn >= 8:
			break
		var n3 := child as Node3D
		if not n3.visible:
			continue
		var wp: Vector3 = n3.global_position + Vector3(0, 2.15, 0)
		var d_to_p: float = n3.global_position.distance_to(player.global_position)
		if d_to_p > 34.0 or cam.is_position_behind(wp):
			continue
		var sp: Vector2 = cam.unproject_position(wp)
		# 不画在屏幕太边缘遮挡 UI
		if sp.x < 60.0 or sp.x > size.x - 60.0 or sp.y < 70.0 or sp.y > size.y - 90.0:
			continue
		var short_name: String = str(n3.get("actor_id"))
		if Society.actors.has(short_name):
			short_name = str((Society.actors[short_name] as Dictionary)["name"])
		var txt: String = "%s  %.0fm" % [short_name, d_to_p]
		var tw: float = _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 16.0
		draw_rect(Rect2(sp - Vector2(tw * 0.5, 14.0), Vector2(tw, 22.0)), Color(0.07, 0.09, 0.12, 0.68), true)
		draw_string(_font, sp - Vector2(tw * 0.5 - 8.0, 2.0), txt, HORIZONTAL_ALIGNMENT_LEFT, tw, 13, Color(1.0, 0.91, 0.68))
		drawn += 1

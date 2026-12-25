# ref: GF6 | 街面互动对话小气泡（单个 CanvasItem 自绘，最多 4 个；仅 FP 第一人称显示，俯视/航拍/弹窗/观察室 0 开销）
extends Control

var _npc: Node = null
var _font: Font = null
var _box_style: StyleBoxFlat = null


func setup(npc_ref: Node) -> void:
	_npc = npc_ref


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Microsoft YaHei", "PingFang SC", "Noto Sans CJK SC"])
	_font = sf
	_box_style = StyleBoxFlat.new()
	_box_style.bg_color = Color(0.09, 0.11, 0.13, 0.82)
	_box_style.border_color = Color(0.92, 0.78, 0.48, 0.55)
	_box_style.set_border_width_all(1)
	_box_style.set_corner_radius_all(6)
	_box_style.content_margin_left = 8
	_box_style.content_margin_right = 8


func _process(_dt: float) -> void:
	if _npc == null:
		return
	var should_show: bool = GameState.view_mode == GameState.ViewMode.FP and not GameState.inspector_open and not GameState.society_modal_open
	if visible != should_show:
		visible = should_show
	if should_show:
		queue_redraw()


func _draw() -> void:
	if _npc == null or _font == null or not visible:
		return
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		return
	var items: Array = _npc.call("get_active_bubbles", 15.0, 4) as Array
	for it in items:
		var d: Dictionary = it as Dictionary
		var wp: Vector3 = d.get("pos", Vector3.ZERO) as Vector3
		if cam.is_position_behind(wp):
			continue
		var sp: Vector2 = cam.unproject_position(wp)
		if sp.x < 60.0 or sp.x > size.x - 60.0 or sp.y < 80.0 or sp.y > size.y - 90.0:
			continue
		var txt: String = str(d.get("text", ""))
		if txt == "":
			continue
		var ts: Vector2 = _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13)
		var r := Rect2(Vector2(sp.x - ts.x * 0.5 - 10.0, sp.y - 30.0), Vector2(ts.x + 20.0, 28.0))
		draw_style_box(_box_style, r)
		draw_string(_font, Vector2(r.position.x + 10.0, r.position.y + 19.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1.0, 0.94, 0.8, 0.98))

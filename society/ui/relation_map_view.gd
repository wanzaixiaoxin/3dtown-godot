# ref: GF10 | 关系星图控件：纯 Canvas _draw 实时绘制玩家与具名街坊的信任连线、NPC 间亲疏网络（0 3D Draw Call）
extends Control

var _hub = null


func _ready() -> void:
	custom_minimum_size = Vector2(860, 500)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func bind_hub(hub_ref) -> void:
	_hub = hub_ref
	queue_redraw()


func _draw() -> void:
	if _hub == null:
		return
	var w: float = size.x
	var h: float = size.y
	draw_rect(Rect2(Vector2.ZERO, Vector2(w, h)), Color(0.07, 0.09, 0.12, 0.95), true)
	var font: Font = get_theme_default_font()
	var center := Vector2(w * 0.5, h * 0.5)

	# 按社交圈分簇排布：六号楼业主内环、其他圈分簇外环
	var circles: Dictionary = {}
	for id_k in _hub.actors.keys():
		var c_s: String = str((_hub.actors[id_k] as Dictionary)["circle"])
		if not circles.has(c_s):
			circles[c_s] = []
		(circles[c_s] as Array).append(id_k)
	var positions: Dictionary = {}
	var c_keys: Array = circles.keys()
	c_keys.sort()
	# 六号楼业主放在内侧一圈
	if circles.has("六号楼业主"):
		var arr_eg: Array = circles["六号楼业主"]
		arr_eg.sort()
		for i in range(arr_eg.size()):
			var ang: float = TAU * float(i) / float(maxi(arr_eg.size(), 1)) - PI * 0.5
			positions[str(arr_eg[i])] = center + Vector2(cos(ang) * w * 0.20, sin(ang) * h * 0.25)
	# 其他圈放在外圈对应扇区
	var outer_keys: Array = []
	for ck in c_keys:
		if ck != "六号楼业主":
			outer_keys.append(ck)
	var outer_all: Array = []
	for ok in outer_keys:
		var arr_o: Array = circles[ok]
		arr_o.sort()
		outer_all.append_array(arr_o)
	var used_ang_base: float = 0.0
	for i2 in range(outer_all.size()):
		var ang2: float = TAU * (float(i2) + 0.5) / float(maxi(outer_all.size(), 1))
		positions[str(outer_all[i2])] = center + Vector2(cos(ang2) * w * 0.43, sin(ang2) * h * 0.37)

	# 1) NPC-NPC 关系线（关系强才画线，避免蜘蛛网乱）
	for id_a in positions.keys():
		if not _hub.actors.has(id_a):
			continue
		var a: Dictionary = _hub.actors[id_a]
		var rel: Dictionary = a.get("relations", {}) as Dictionary
		for id_b in positions.keys():
			if str(id_b) <= str(id_a):
				continue
			var link: Dictionary = rel.get(str(id_b), {}) as Dictionary
			var aff: float = float(link.get("affinity", 0.0))
			if absf(aff) >= 22.0:
				var col_l: Color = Color(0.35, 0.75, 0.45, 0.35) if aff > 0.0 else Color(0.9, 0.3, 0.3, 0.35)
				draw_line(positions[id_a] as Vector2, positions[id_b] as Vector2, col_l, 1.2, true)

	# 2) 街坊与玩家的关系线（越信任越绿越粗，负好感红虚线感）
	for id_p in positions.keys():
		if not _hub.actors.has(id_p):
			continue
		var ap: Dictionary = _hub.actors[id_p]
		var aff_p: float = float(ap["affinity"])
		var tr_p: float = float(ap["trust"])
		var c_line: Color = Color(0.4, 0.85, 0.5, 0.65) if tr_p >= 55.0 else (Color(0.9, 0.38, 0.34, 0.6) if aff_p < 0.0 else Color(0.55, 0.62, 0.7, 0.3))
		draw_line(center, positions[id_p] as Vector2, c_line, 2.2 if tr_p >= 55.0 or aff_p < 0.0 else 1.2, true)

	# 3) 节点圆与名字
	draw_circle(center, 22.0, Color(0.95, 0.78, 0.32, 1.0))
	draw_string(font, center + Vector2(-14.0, 5.0), "你", HORIZONTAL_ALIGNMENT_CENTER, 28.0, 14, Color(0.12, 0.1, 0.05))
	draw_string(font, center + Vector2(-34.0, 39.0), "主理人", HORIZONTAL_ALIGNMENT_CENTER, 68.0, 13, Color(1.0, 0.88, 0.6))
	for id_n in positions.keys():
		if not _hub.actors.has(str(id_n)):
			continue
		var an: Dictionary = _hub.actors[str(id_n)]
		if not bool(an.get("present", true)):
			continue
		var p_pos: Vector2 = positions[id_n] as Vector2
		var node_col: Color = Color(0.42, 0.78, 0.52) if float(an["stance"]) >= 20.0 else (Color(0.85, 0.4, 0.36) if float(an["stance"]) <= -20.0 else Color(0.5, 0.62, 0.78))
		draw_circle(p_pos, 16.0, node_col)
		draw_circle(p_pos, 16.0, Color(0.9, 0.95, 1.0, 0.7), false, 1.5)
		var label_s: String = str(an["name"])
		draw_string(font, p_pos + Vector2(-36.0, 32.0), label_s, HORIZONTAL_ALIGNMENT_CENTER, 72.0, 14, Color(0.94, 0.94, 0.92))
	# 图例
	draw_string(font, Vector2(14.0, h - 16.0), "节点色＝当前立场（绿支持 / 红反对 / 蓝观望）；连线＝与你的信任关系（绿亲密 / 红芥蒂）", HORIZONTAL_ALIGNMENT_LEFT, w - 28.0, 13, Color(0.75, 0.8, 0.85))

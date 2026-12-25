# ref: GF10 | 深度对话窗口（近况卡+隐情+承诺选择）与 3D 板凳议事会桌面窗口（3 轮策略出牌与实时法定票数）
extends Control

const BioLibrary = preload("res://society/biography/bio_library.gd")
const MicroReflection = preload("res://society/biography/micro_reflection.gd")

signal talk_action_chosen(actor_id: String, option_id: String)
signal promise_offer_chosen(actor_id: String, offer_id: String)
signal meeting_card_chosen(card_id: String)
signal meeting_vote_requested()
signal meeting_leave_requested()

const FONT_SIZE_BASE: int = 15

var talk_panel: PanelContainer = null
var meeting_panel: PanelContainer = null

var _talk_actor_id: String = ""
var _promise_mode: bool = false
var _talk_feedback: String = ""
var _talk_trace: Array = []
var _bio_view: bool = false
var _bio_chapter_idx: int = 0
var _bio_http: HTTPRequest = null
var _bio_writing: bool = false
var _bio_write_msg: String = ""
var _bio_write_key: String = ""
var _last_menu: Dictionary = {}
var external_mode: bool = false
var external_index: int = 0
var external_menu_cb: Callable
var external_action_cb: Callable

var _font: Font = null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Microsoft YaHei", "PingFang SC", "Noto Sans CJK SC"])
	_font = sf


func is_modal_open() -> bool:
	return (talk_panel != null and talk_panel.visible) or (meeting_panel != null and meeting_panel.visible)


func close_dialogs() -> void:
	if _bio_writing and _bio_http != null:
		_bio_http.cancel_request()
	_bio_writing = false
	if talk_panel != null:
		talk_panel.visible = false
	if meeting_panel != null:
		meeting_panel.visible = false
	external_mode = false
	_bio_view = false
	_bio_chapter_idx = 0
	_promise_mode = false


func _style_box(bg: Color, border: Color = Color(0.86, 0.73, 0.45, 0.45), radius: int = 10, pad: int = 14) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = pad
	sb.content_margin_bottom = pad
	return sb


func _mk_lbl(text_s: String, font_sz: int = FONT_SIZE_BASE, col: Color = Color(0.93, 0.93, 0.90), wrap: bool = true) -> Label:
	var l := Label.new()
	l.text = text_s
	l.add_theme_font_override("font", _font)
	l.add_theme_font_size_override("font_size", font_sz)
	l.add_theme_color_override("font_color", col)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


func _mk_btn(text_s: String, cb: Callable, disabled: bool = false, tip: String = "") -> Button:
	var b := Button.new()
	b.text = text_s
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.custom_minimum_size = Vector2(0, 46)
	b.add_theme_font_override("font", _font)
	b.add_theme_font_size_override("font_size", FONT_SIZE_BASE)
	b.add_theme_color_override("font_color", Color(0.94, 0.95, 0.96))
	b.add_theme_color_override("font_hover_color", Color(1.0, 0.92, 0.68))
	b.add_theme_color_override("font_disabled_color", Color(0.56, 0.6, 0.66))
	b.add_theme_stylebox_override("normal", _style_box(Color(0.18, 0.22, 0.28, 0.98), Color(0.42, 0.5, 0.6, 0.65), 6, 10))
	b.add_theme_stylebox_override("hover", _style_box(Color(0.25, 0.31, 0.38, 1.0), Color(0.85, 0.72, 0.45, 0.8), 6, 10))
	b.add_theme_stylebox_override("disabled", _style_box(Color(0.11, 0.12, 0.15, 0.9), Color(0.3, 0.32, 0.36, 0.4), 6, 10))
	b.disabled = disabled
	b.tooltip_text = tip
	b.pressed.connect(cb)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return b


func _bar_row(label_s: String, val_01: float, val_text: String, col: Color) -> HBoxContainer:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	var l := _mk_lbl(label_s, 13, Color(0.78, 0.82, 0.86), false)
	l.custom_minimum_size = Vector2(72, 0)
	l.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	hb.add_child(l)
	var pb := ProgressBar.new()
	pb.max_value = 1.0
	pb.value = clampf(val_01, 0.0, 1.0)
	pb.show_percentage = false
	pb.custom_minimum_size = Vector2(0, 12)
	pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pb.add_theme_stylebox_override("fill", _style_box(col, col, 4, 0))
	pb.add_theme_stylebox_override("background", _style_box(Color(0.16, 0.18, 0.22), Color(0.16, 0.18, 0.22), 4, 0))
	hb.add_child(pb)
	var vt := _mk_lbl(val_text, 12, Color(0.85, 0.88, 0.92), false)
	vt.custom_minimum_size = Vector2(48, 0)
	vt.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	vt.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	hb.add_child(vt)
	return hb


# ---------------------------------------------------------------------------
# NPC 深度对话窗口
# ---------------------------------------------------------------------------
func open_talk(actor_id: String) -> void:
	_talk_actor_id = actor_id
	_promise_mode = false
	_bio_view = false
	_bio_chapter_idx = 0
	external_mode = false
	_talk_feedback = ""
	_talk_trace = []
	if talk_panel == null:
		_build_talk_shell()
	talk_panel.visible = true
	if meeting_panel != null:
		meeting_panel.visible = false
	refresh_talk(Society.talk_menu(actor_id))


# 街头普通市民外部回调模式：不依赖 Society 的 AP/承诺系统，由 npc.gd 提供菜单与动作回调
func open_external(index: int, menu_cb: Callable, action_cb: Callable) -> void:
	external_mode = true
	external_index = index
	external_menu_cb = menu_cb
	external_action_cb = action_cb
	_promise_mode = false
	_bio_view = false
	_bio_chapter_idx = 0
	_talk_feedback = ""
	_talk_trace = []
	if talk_panel == null:
		_build_talk_shell()
	talk_panel.visible = true
	if meeting_panel != null:
		meeting_panel.visible = false
	refresh_talk(external_menu_cb.call(external_index) as Dictionary)


func _build_talk_shell() -> void:
	if talk_panel != null and is_instance_valid(talk_panel):
		talk_panel.queue_free()
	talk_panel = PanelContainer.new()
	talk_panel.name = "TalkPanel"
	talk_panel.add_theme_stylebox_override("panel", _style_box(Color(0.09, 0.11, 0.14, 0.96)))
	talk_panel.custom_minimum_size = Vector2(1040, 650)
	talk_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	place_panels()
	add_child(talk_panel)


func place_panels() -> void:
	var vp_s: Vector2 = get_viewport_rect().size
	if talk_panel != null:
		var tp := Vector2(maxf(20.0, (vp_s.x - 1040.0) * 0.5), maxf(24.0, (vp_s.y - 650.0) * 0.5))
		if talk_panel.position.distance_to(tp) > 0.5:
			talk_panel.position = tp
	if meeting_panel != null:
		var mp := Vector2(maxf(8.0, vp_s.x - 690.0), maxf(8.0, (vp_s.y - 660.0) * 0.5))
		if meeting_panel.position.distance_to(mp) > 0.5:
			meeting_panel.position = mp


func refresh_talk(menu: Dictionary) -> void:
	if talk_panel == null:
		return
	_last_menu = menu
	place_panels()
	for c in talk_panel.get_children():
		c.queue_free()
	if menu.is_empty():
		return
	var prof: Dictionary = menu["profile"]
	var root_v := VBoxContainer.new()
	root_v.add_theme_constant_override("separation", 10)
	talk_panel.add_child(root_v)

	# 标题栏
	var hb_top := HBoxContainer.new()
	root_v.add_child(hb_top)
	hb_top.add_child(_mk_lbl("%s  ·  %s" % [str(prof["name"]), str(prof["role_title"])], 20, Color(0.98, 0.85, 0.56), false))
	var spacer_top := Control.new()
	spacer_top.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb_top.add_child(spacer_top)
	var bio_btn := Button.new()
	bio_btn.text = "返回对话" if _bio_view else "长篇人物传记"
	bio_btn.custom_minimum_size = Vector2(170, 34)
	bio_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	bio_btn.add_theme_font_override("font", _font)
	bio_btn.add_theme_font_size_override("font_size", 14)
	bio_btn.pressed.connect(func() -> void: _bio_view = not _bio_view; refresh_talk(_last_menu))
	hb_top.add_child(bio_btn)
	var close_b := Button.new()
	close_b.text = "关闭 (Esc)"
	close_b.add_theme_font_override("font", _font)
	close_b.pressed.connect(close_dialogs)
	hb_top.add_child(close_b)

	var body_h := HBoxContainer.new()
	body_h.add_theme_constant_override("separation", 16)
	body_h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_v.add_child(body_h)
	if _bio_view:
		_build_bio_book_layout(body_h, prof)
		return

	# 左栏：近况与心理档案
	var left_p := PanelContainer.new()
	left_p.custom_minimum_size = Vector2(350, 0)
	left_p.add_theme_stylebox_override("panel", _style_box(Color(0.13, 0.15, 0.19), Color(0.4, 0.45, 0.52, 0.5), 8, 12))
	left_p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	left_p.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_h.add_child(left_p)
	var lscroll := ScrollContainer.new()
	lscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lscroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_p.add_child(lscroll)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 7)
	lv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lscroll.add_child(lv)
	lv.add_child(_mk_lbl("当前状态：%s   ｜   %d 岁" % [str(prof["mood"]), int(prof["age"])], 14, Color(1.0, 0.86, 0.6)))
	lv.add_child(_mk_lbl("① 最操心的事：%s" % str(prof["care"]), 14))
	lv.add_child(_mk_lbl("② 对你的印象：%s" % str(prof["impression"]), 14, Color(0.80, 0.92, 0.82)))
	lv.add_child(_mk_lbl("③ 人际近况：%s" % str(prof["social"]), 13, Color(0.75, 0.82, 0.9)))
	lv.add_child(_mk_lbl("性格底色：%s\n底线：%s" % [str(prof["trait_hint"]), str(prof["bottom_line"])], 13, Color(0.76, 0.78, 0.82)))
	lv.add_child(_bar_row("压力", float(prof["stress"]) / 100.0, "%d" % int(prof["stress"]), Color(0.85, 0.38, 0.32)))
	lv.add_child(_bar_row("信任", float(prof["trust"]) / 100.0, "%d" % int(prof["trust"]), Color(0.36, 0.8, 0.5)))
	lv.add_child(_bar_row("对你的好感", (float(prof["affinity"]) + 100.0) / 200.0, "%d" % int(prof["affinity"]), Color(0.4, 0.62, 0.88)))
	if not external_mode:
		lv.add_child(_mk_lbl("立场倾向（议题）：%d" % int(prof["stance"]), 13))
	lv.add_child(_mk_lbl("公开顾虑：%s" % str(prof["concern"]), 13, Color(0.9, 0.82, 0.65)))
	# 隐情区
	var sec_box_v := VBoxContainer.new()
	sec_box_v.add_theme_constant_override("separation", 4)
	lv.add_child(_mk_lbl("【隐情底牌】", 13, Color(0.95, 0.72, 0.55), false))
	if (prof["secrets"] as Array).is_empty():
		sec_box_v.add_child(_mk_lbl(str(prof["secret_hint"]), 13, Color(0.65, 0.7, 0.76)))
	else:
		for st in (prof["secrets"] as Array):
			sec_box_v.add_child(_mk_lbl("已掌握：%s" % str(st), 13, Color(1.0, 0.78, 0.55)))
	lv.add_child(sec_box_v)

	# 右栏：对话气泡 + 反馈 + 动作按钮滚动
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 8)
	rv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_h.add_child(rv)

	var bubble_p := PanelContainer.new()
	bubble_p.add_theme_stylebox_override("panel", _style_box(Color(0.17, 0.22, 0.25), Color(0.45, 0.65, 0.6, 0.45), 8, 12))
	var speech_s: String = str(menu["greeting"]) if _talk_feedback == "" else _talk_feedback
	bubble_p.add_child(_mk_lbl(speech_s, 15, Color(0.95, 0.97, 0.95)))
	bubble_p.custom_minimum_size = Vector2(0, 92)
	rv.add_child(bubble_p)

	if _talk_trace.size() > 0:
		rv.add_child(_mk_lbl("影响明细：" + "；".join(_talk_trace.slice(0, 4)), 12, Color(0.62, 0.88, 0.72)))
	var m_notes: Array = (prof.get("micro_notes", []) as Array) if prof.get("micro_notes", []) is Array else []
	if m_notes.size() > 0:
		var last_n: Dictionary = m_notes[m_notes.size() - 1] as Dictionary
		rv.add_child(_mk_lbl("心境微记（%s）：「第%d天，%s」" % [str(prof.get("micro_posture", "")), int(last_n.get("day", Society.day)), str(last_n.get("text", ""))], 12, Color(0.74, 0.88, 0.82)))

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rv.add_child(scroll)
	var opts_v := VBoxContainer.new()
	opts_v.add_theme_constant_override("separation", 6)
	opts_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(opts_v)

	if _promise_mode:
		opts_v.add_child(_mk_lbl("选择你要郑重许下的承诺（说出口就会记入承诺账本，有法律与人心双重分量）：", 14, Color(1.0, 0.86, 0.62)))
		for po in Society.promise_offers(_talk_actor_id):
			var pd: Dictionary = po as Dictionary
			var pid_s: String = str(pd["id"])
			opts_v.add_child(_mk_btn(str(pd.get("label", pd["text"])), func() -> void: _on_promise_clicked(pid_s), false, str(pd["text"])))
		opts_v.add_child(_mk_btn("← 返回日常交流", func() -> void: _promise_mode = false; refresh_talk(Society.talk_menu(_talk_actor_id)), false))
	else:
		for o_it in (menu["options"] as Array):
			var od: Dictionary = o_it as Dictionary
			var oid_s: String = str(od["id"])
			var b := _mk_btn(str(od["label"]), func() -> void: _on_talk_opt_clicked(oid_s), bool(od.get("disabled", false)), str(od.get("desc", "")))
			if bool(od.get("disabled", false)):
				b.text += "  （" + str(od.get("disabled_reason", "暂不可用")) + "）"
			opts_v.add_child(b)

	if menu.has("footer_text"):
		rv.add_child(_mk_lbl(str(menu["footer_text"]), 12, Color(0.7, 0.76, 0.82)))
	else:
		rv.add_child(_mk_lbl("今日剩余精力 %d 点 · %s" % [Society.action_points, str(menu.get("politics", ""))], 12, Color(0.7, 0.76, 0.82)))


func _on_promise_clicked(pid_s: String) -> void:
	var r: Dictionary = Society.make_promise_offer(_talk_actor_id, pid_s)
	_promise_mode = false
	_talk_feedback = str(r.get("text", ""))
	_talk_trace = []
	refresh_talk(Society.talk_menu(_talk_actor_id))


func _on_talk_opt_clicked(oid_s: String) -> void:
	if external_mode:
		if oid_s == "close_citizen":
			close_dialogs()
			return
		var re: Dictionary = external_action_cb.call(external_index, oid_s) as Dictionary
		_talk_feedback = str(re.get("text", ""))
		_talk_trace = (re.get("trace", []) as Array).duplicate() if re.get("trace", []) is Array else []
		if bool(re.get("close_after", false)):
			close_dialogs()
			return
		var m_next: Dictionary = re["menu"] as Dictionary if re.get("menu", null) is Dictionary else (external_menu_cb.call(external_index) as Dictionary)
		refresh_talk(m_next)
		return
	if oid_s == "promise_menu":
		_promise_mode = true
		_talk_feedback = ""
		_talk_trace = []
		refresh_talk(Society.talk_menu(_talk_actor_id))
		return
	var r: Dictionary = Society.talk_action(_talk_actor_id, oid_s)
	_talk_feedback = str(r.get("text", ""))
	_talk_trace = (r.get("trace", []) as Array).duplicate() if r.get("trace", []) is Array else []
	refresh_talk(Society.talk_menu(_talk_actor_id))
	emit_signal("talk_action_chosen", _talk_actor_id, oid_s)


# ---------------------------------------------------------------------------
# 板凳议事会桌面
# ---------------------------------------------------------------------------
func open_meeting() -> void:
	if meeting_panel == null:
		_build_meeting_shell()
	if talk_panel != null:
		talk_panel.visible = false
	meeting_panel.visible = true
	refresh_meeting()


func _build_meeting_shell() -> void:
	meeting_panel = PanelContainer.new()
	meeting_panel.name = "MeetingPanel"
	meeting_panel.add_theme_stylebox_override("panel", _style_box(Color(0.08, 0.1, 0.13, 0.94)))
	meeting_panel.custom_minimum_size = Vector2(680, 660)
	meeting_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	place_panels()
	meeting_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(meeting_panel)


func refresh_meeting() -> void:
	if meeting_panel == null:
		return
	place_panels()
	for c in meeting_panel.get_children():
		c.queue_free()
	if not bool(Society.meeting["active"]):
		return
	var sid: String = str(Society.meeting["scenario_id"])
	var sp: Dictionary = Society.scenario_specs[sid]
	var vote: Dictionary = Society.preview_vote(sid)
	var is_civil: bool = str((sp.get("vote_rule", {}) as Dictionary).get("mode", "simple_majority")) == "civil_code"

	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 10)
	meeting_panel.add_child(rv)

	var hb_top := HBoxContainer.new()
	rv.add_child(hb_top)
	hb_top.add_child(_mk_lbl(str(sp["meeting_title"]), 20, Color(0.98, 0.85, 0.56), false))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb_top.add_child(spacer)
	var close_btn := Button.new()
	close_btn.text = "结束会议"
	close_btn.add_theme_font_override("font", _font)
	close_btn.pressed.connect(func() -> void: emit_signal("meeting_leave_requested"))
	hb_top.add_child(close_btn)

	var hb_body := HBoxContainer.new()
	hb_body.add_theme_constant_override("separation", 14)
	hb_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rv.add_child(hb_body)

	# 左栏：实时法定票数预览
	var lp := PanelContainer.new()
	lp.custom_minimum_size = Vector2(248, 0)
	lp.add_theme_stylebox_override("panel", _style_box(Color(0.13, 0.15, 0.19), Color(0.45, 0.48, 0.52, 0.5), 8, 12))
	lp.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	hb_body.add_child(lp)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 7)
	lp.add_child(lv)
	if is_civil:
		lv.add_child(_mk_lbl("民法典表决线：双 2/3 参与（人数与面积）+ 参与者中双 3/4 同意", 13, Color(0.96, 0.84, 0.62)))
	else:
		lv.add_child(_mk_lbl("协调表决线：全体参与成员简单多数赞成", 13, Color(0.96, 0.84, 0.62)))
	lv.add_child(_bar_row("参与人数", float(vote.get("part_people_ratio", 0.0)), "%.0f%%" % (float(vote.get("part_people_ratio", 0.0)) * 100.0), Color(0.42, 0.66, 0.9)))
	lv.add_child(_bar_row("参与面积", float(vote.get("part_area_ratio", 0.0)), "%.0f%%" % (float(vote.get("part_area_ratio", 0.0)) * 100.0), Color(0.42, 0.66, 0.9)))
	lv.add_child(_bar_row("赞成人数", float(vote.get("yes_people_ratio", 0.0)), "%.0f%%" % (float(vote.get("yes_people_ratio", 0.0)) * 100.0), Color(0.38, 0.82, 0.5)))
	lv.add_child(_bar_row("赞成面积", float(vote.get("yes_area_ratio", 0.0)), "%.0f%%" % (float(vote.get("yes_area_ratio", 0.0)) * 100.0), Color(0.38, 0.82, 0.5)))
	lv.add_child(_mk_lbl("当前预览：%s" % str(vote.get("reason", "")), 13, Color(0.78, 0.95, 0.8) if bool(vote.get("pass", false)) else Color(1.0, 0.72, 0.62)))

	lv.add_child(_mk_lbl("与会街坊立场（≥20 计为赞成）：", 13, Color(0.8, 0.84, 0.88)))
	var sc_l := ScrollContainer.new()
	sc_l.custom_minimum_size = Vector2(0, 210)
	sc_l.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lv.add_child(sc_l)
	var vv := VBoxContainer.new()
	vv.add_theme_constant_override("separation", 4)
	vv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc_l.add_child(vv)
	for aid_v in (sp["actor_ids"] as Array):
		var aid_s: String = str(aid_v)
		if not Society.actors.has(aid_s):
			continue
		var a: Dictionary = Society.actors[aid_s]
		var tag_st: String = "赞成" if float(a["stance"]) >= 20.0 else ("反对" if float(a["stance"]) <= -20.0 else "摇摆")
		var col_st: Color = Color(0.48, 0.88, 0.58) if tag_st == "赞成" else (Color(1.0, 0.52, 0.46) if tag_st == "反对" else Color(0.9, 0.8, 0.5))
		vv.add_child(_mk_lbl("%s [%s %d] 权重%.2f" % [str(a["name"]), tag_st, int(a["stance"]), float(a.get("area_share", 1.0))], 12, col_st, false))

	# 右栏：出牌 + 会议记录 + 表决按钮
	var right_v := VBoxContainer.new()
	right_v.add_theme_constant_override("separation", 8)
	right_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb_body.add_child(right_v)
	right_v.add_child(_mk_lbl("剩余发言轮次：%d / %d   ｜   每打出一张策略牌消耗 1 轮" % [int(Society.meeting["rounds_left"]), int(Society.meeting["max_rounds"])], 16, Color(1.0, 0.84, 0.56)))

	var sc_r := ScrollContainer.new()
	sc_r.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_v.add_child(sc_r)
	var cards_v := VBoxContainer.new()
	cards_v.add_theme_constant_override("separation", 6)
	cards_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc_r.add_child(cards_v)
	for mc in Society.meeting_cards():
		var mcd: Dictionary = mc as Dictionary
		var mid_s: String = str(mcd["id"])
		var b_txt: String = "%s\n%s" % [str(mcd["label"]), str(mcd["desc"]).substr(0, 30)]
		if bool(mcd.get("locked", false)):
			b_txt += " [未解锁]"
		var b := _mk_btn(b_txt, func() -> void: _on_meeting_card(mid_s), bool(mcd.get("locked", false)) or int(Society.meeting["rounds_left"]) <= 0)
		b.custom_minimum_size = Vector2(0, 62)
		cards_v.add_child(b)

	# 会议记录小窗
	var log_txt: String = ""
	for ln in Society.meeting["logs"]:
		log_txt += "· " + str(ln) + "\n"
	right_v.add_child(_mk_lbl("会议发言记录：\n" + log_txt, 12, Color(0.78, 0.85, 0.9)))

	var hb_btn := HBoxContainer.new()
	hb_btn.add_theme_constant_override("separation", 12)
	var vote_btn := _mk_btn("【正式表决】（按当前票数与面积计票）", func() -> void: emit_signal("meeting_vote_requested"), false)
	vote_btn.custom_minimum_size = Vector2(0, 52)
	hb_btn.add_child(vote_btn)
	var leave_b := _mk_btn("休会（不表决，离开圆圈）", func() -> void: emit_signal("meeting_leave_requested"), false)
	leave_b.custom_minimum_size = Vector2(230, 52)
	leave_b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	hb_btn.add_child(leave_b)
	right_v.add_child(hb_btn)


func _on_meeting_card(mid_s: String) -> void:
	var r: Dictionary = Society.meeting_play_card(mid_s)
	if not bool(r.get("ok", false)):
		GameState.request_toast(str(r.get("text", "")))
	refresh_meeting()
	emit_signal("meeting_card_chosen", mid_s)
func _mk_bio_lbl(text_s: String, fs: int, col: Color) -> Label:
	var l := _mk_lbl(text_s, fs, col)
	l.add_theme_constant_override("line_spacing", 10)
	return l


func _build_bio_book_layout(body_h: HBoxContainer, prof: Dictionary) -> void:
	var chapters: Array = prof.get("bio_chapters", []) as Array
	var total_ch: int = chapters.size()
	if _bio_chapter_idx != -2 and (total_ch == 0 or _bio_chapter_idx < 0 or _bio_chapter_idx >= total_ch):
		_bio_chapter_idx = 0 if total_ch > 0 else -2

	# 左侧：章节目录（适合数十章到上百章的长篇传记，绝不把几十万字塞进一个 Label）
	var left_p := PanelContainer.new()
	left_p.custom_minimum_size = Vector2(330, 0)
	left_p.add_theme_stylebox_override("panel", _style_box(Color(0.12, 0.14, 0.18), Color(0.4, 0.45, 0.52, 0.5), 8, 10))
	left_p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	left_p.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_h.add_child(left_p)
	var l_outer := VBoxContainer.new()
	l_outer.add_theme_constant_override("separation", 6)
	left_p.add_child(l_outer)
	l_outer.add_child(_mk_lbl("传记目录（共 %d 章）" % total_ch, 15, Color(0.98, 0.85, 0.58), false))
	var lsc := ScrollContainer.new()
	lsc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lsc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l_outer.add_child(lsc)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 3)
	lv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lsc.add_child(lv)
	var sel_btn: Button = null
	var basis_b := Button.new()
	basis_b.text = "行为逻辑溯源（小传如何决定行为）"
	basis_b.autowrap_mode = TextServer.AUTOWRAP_OFF
	basis_b.custom_minimum_size = Vector2(0, 32)
	basis_b.add_theme_font_override("font", _font)
	basis_b.add_theme_font_size_override("font_size", 12)
	basis_b.add_theme_color_override("font_color", Color(1.0, 0.85, 0.55) if _bio_chapter_idx == -2 else Color(0.85, 0.92, 0.95))
	basis_b.pressed.connect(func() -> void: _bio_chapter_idx = -2; refresh_talk(_last_menu))
	lv.add_child(basis_b)
	for i in range(total_ch):
		var ch_d: Dictionary = chapters[i] as Dictionary
		var idx_i: int = i
		var b := Button.new()
		var is_ex: bool = bool(ch_d.get("is_epilogue", false))
		if is_ex:
			var ex_title: String = str(ch_d.get("title", "")).replace("心路微记 · ", "").substr(0, 10)
			b.text = "附篇%d. %s（%d字）" % [i + 1, ex_title, int(ch_d.get("chars", 0))]
		else:
			b.text = "%d. %s（%d字）" % [i + 1, str(ch_d.get("title", "")).substr(0, 12), int(ch_d.get("chars", 0))]
		b.autowrap_mode = TextServer.AUTOWRAP_OFF
		b.tooltip_text = str(ch_d.get("title", "")) + ("\n导读：" + str(ch_d.get("summary", "")) if str(ch_d.get("summary", "")) != "" else "")
		b.custom_minimum_size = Vector2(0, 32)
		b.add_theme_font_override("font", _font)
		b.add_theme_font_size_override("font_size", 12)
		if bool(ch_d.get("is_epilogue", false)) and i != _bio_chapter_idx:
			b.add_theme_color_override("font_color", Color(0.68, 0.94, 0.8))
		if i == _bio_chapter_idx:
			b.add_theme_color_override("font_color", Color(1.0, 0.85, 0.52))
			b.add_theme_color_override("font_hover_color", Color(1.0, 0.9, 0.7))
			sel_btn = b
		b.pressed.connect(func() -> void: _bio_chapter_idx = idx_i; refresh_talk(_last_menu))
		lv.add_child(b)
	if sel_btn != null:
		lsc.ensure_control_visible.call_deferred(sel_btn)

	# 右侧：当前章正文
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 8)
	rv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rv.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_h.add_child(rv)

	var src_s: String = str(prof.get("bio_source", "pending"))
	var done_b: bool = bool(prof.get("bio_complete", false))
	var cur_chars: int = int(prof.get("bio_total_chars", 0))
	var min_chars: int = int(prof.get("bio_min_chars", 200000))
	var badge: String = ""
	var badge_col := Color(0.95, 0.78, 0.5)
	if done_b:
		badge = "【已完稿 · 达到全本字数标准】"
		badge_col = Color(0.55, 0.92, 0.65)
	elif src_s == "llm":
		badge = "【大模型离线写作进行中 · 已写出的章节可实时阅读】"
		badge_col = Color(1.0, 0.84, 0.55)
	else:
		badge = "【传记排队创作中 · 大模型尚未写出章节，点「刷新文件」查看进度】"
		badge_col = Color(0.95, 0.8, 0.62)
	rv.add_child(_mk_lbl("%s  ｜  已载入正文 %d 字（目标 ≥ %d 字）" % [badge, cur_chars, min_chars], 13, badge_col))

	if _bio_chapter_idx == -2:
		var bscroll2 := ScrollContainer.new()
		bscroll2.size_flags_vertical = Control.SIZE_EXPAND_FILL
		bscroll2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rv.add_child(bscroll2)
		var bv := VBoxContainer.new()
		bv.add_theme_constant_override("separation", 8)
		bv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bscroll2.add_child(bv)
		bv.add_child(_mk_bio_lbl("行为倾向总结：" + str(prof.get("behavior_summary", "")), 15, Color(0.98, 0.86, 0.6)))
		bv.add_child(_mk_bio_lbl("【行为逻辑溯源】传记经历如何决定他的性格与行为", 16, Color(0.98, 0.84, 0.55)))
		for b_it in (prof.get("bio_basis", []) as Array):
			bv.add_child(_mk_bio_lbl("· " + str(b_it), 14, Color(0.78, 0.88, 0.96)))
	else:
		var nav := HBoxContainer.new()
		nav.add_theme_constant_override("separation", 8)
		rv.add_child(nav)
		var prev_b := _mk_btn("← 上一章", func() -> void: _bio_chapter_idx = maxi(0, _bio_chapter_idx - 1); refresh_talk(_last_menu), _bio_chapter_idx <= 0)
		prev_b.custom_minimum_size = Vector2(110, 34)
		prev_b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		nav.add_child(prev_b)
		nav.add_child(_mk_lbl("第 %d / %d 章" % [_bio_chapter_idx + 1, maxi(total_ch, 1)], 14, Color(0.92, 0.9, 0.85), false))
		var next_b := _mk_btn("下一章 →", func() -> void: _bio_chapter_idx = mini(total_ch - 1, _bio_chapter_idx + 1); refresh_talk(_last_menu), _bio_chapter_idx >= total_ch - 1)
		next_b.custom_minimum_size = Vector2(110, 34)
		next_b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		nav.add_child(next_b)
		var sp := Control.new()
		sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nav.add_child(sp)
		var rl_b := _mk_btn("刷新文件", _on_reload_bio_files, false)
		rl_b.custom_minimum_size = Vector2(88, 34)
		rl_b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		nav.add_child(rl_b)
		var wr_b := _mk_btn(("书写中…" if _bio_writing else "写下他的心路"), _on_write_micro_reflection, _bio_writing)
		wr_b.custom_minimum_size = Vector2(126, 34)
		wr_b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		wr_b.tooltip_text = "让大模型读取你们近期的真实互动与他的传记底线，写一篇渐进细微变化的「心路微记」附篇追加到本书目录"
		nav.add_child(wr_b)
		if _bio_write_msg != "" or _bio_writing:
			rv.add_child(_mk_lbl(("正在书写他的心路微记（大模型创作中，约 20～60 秒，期间可正常翻阅其他章）…" if _bio_writing else _bio_write_msg), 12, Color(0.98, 0.86, 0.6) if _bio_writing else Color(0.76, 0.92, 0.8)))

		if _bio_chapter_idx >= 0 and _bio_chapter_idx < total_ch:
			var ch_now: Dictionary = chapters[_bio_chapter_idx] as Dictionary
			var sc := ScrollContainer.new()
			sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
			sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			rv.add_child(sc)
			var vv := VBoxContainer.new()
			vv.add_theme_constant_override("separation", 12)
			vv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			sc.add_child(vv)
			vv.add_child(_mk_bio_lbl(str(ch_now.get("title", "")), 21, Color(1.0, 0.86, 0.56)))
			if str(ch_now.get("summary", "")) != "":
				vv.add_child(_mk_lbl("本章导读：" + str(ch_now.get("summary", "")).substr(0, 58), 13, Color(0.72, 0.8, 0.88), false))
			vv.add_child(_mk_bio_lbl(str(ch_now.get("text", "")), 17, Color(0.94, 0.95, 0.93)))

	rv.add_child(_mk_lbl("传记正文来自独立 Markdown 文件（biographies/books/），不占用剧情存档；离线大模型每写完一章落盘后即可点「刷新文件」实时阅读。", 12, Color(0.7, 0.78, 0.85)))


func _on_reload_bio_files() -> void:
	BioLibrary.reload_cache()
	var m: Dictionary = {}
	if external_mode and external_menu_cb.is_valid():
		m = external_menu_cb.call(external_index) as Dictionary
	else:
		m = Society.talk_menu(_talk_actor_id)
	_talk_feedback = ""
	refresh_talk(m)


func _current_bio_key() -> String:
	if external_mode:
		return "ambient:%d" % external_index
	return "named:" + _talk_actor_id


func _on_write_micro_reflection() -> void:
	if _bio_writing:
		return
	var key_s: String = _current_bio_key()
	var api_key: String = OS.get_environment("BIO_LLM_API_KEY")
	if api_key == "":
		api_key = OS.get_environment("KIMI_API_KEY")
	if api_key == "":
		_bio_write_msg = "未检测到 KIMI_API_KEY / BIO_LLM_API_KEY 环境变量，无法直接调用大模型。请在设置环境变量后重启游戏再试。"
		refresh_talk(_last_menu)
		return

	var pack: Dictionary = {}
	if external_mode:
		var npc_node: Node = external_menu_cb.get_object() as Node
		if npc_node == null:
			return
		var ii: int = int(npc_node.call("_ambient_index", external_index))
		if ii < 0:
			return
		var h: Dictionary = (npc_node.get("_humans") as Array)[ii] as Dictionary
		pack = MicroReflection.gather_ambient(h)
	else:
		if not Society.actors.has(_talk_actor_id):
			return
		pack = MicroReflection.gather_named(Society.actors[_talk_actor_id] as Dictionary)

	var bp: Dictionary = MicroReflection.build_prompt(key_s, Society.day, pack)
	if not bool(bp.get("ok", false)):
		_bio_write_msg = str(bp.get("text", "提示词生成失败"))
		refresh_talk(_last_menu)
		return

	if _bio_http == null:
		_bio_http = HTTPRequest.new()
		_bio_http.timeout = 180.0
		add_child(_bio_http)
		_bio_http.request_completed.connect(_on_bio_http_done)
	_bio_write_key = key_s
	var body: Dictionary = {
		"model": str(bp.get("model", "k3.2-flash")),
		"messages": [{"role": "user", "content": str(bp["prompt"])}],
		"max_tokens": 8192,
		"temperature": 1,
	}
	var err_code: int = _bio_http.request(
		"https://api.kimi.com/coding/v1/chat/completions",
		PackedStringArray(["Content-Type: application/json", "Authorization: Bearer " + api_key]),
		HTTPClient.METHOD_POST, JSON.stringify(body))
	if err_code != OK:
		_bio_write_msg = "网络请求发起失败（错误码 %d）。" % err_code
		refresh_talk(_last_menu)
		return
	_bio_writing = true
	_bio_write_msg = "正在书写他的心路微记（大模型创作中，约 20～60 秒）…"
	refresh_talk(_last_menu)


func _on_bio_http_done(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_bio_writing = false
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		_bio_write_msg = "大模型调用未成功（结果码 %d / HTTP %d）。若刚遇到限额可稍后重试，已有章节不受影响。" % [result, response_code]
		if talk_panel != null and talk_panel.visible:
			refresh_talk(_last_menu)
		return
	var d: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not (d is Dictionary):
		_bio_write_msg = "返回内容解析失败（非 JSON）。"
		refresh_talk(_last_menu)
		return
	var choices_raw: Variant = (d as Dictionary).get("choices", [])
	var choices: Array = (choices_raw as Array) if choices_raw is Array else []
	var content_s: String = ""
	if not choices.is_empty() and choices[0] is Dictionary:
		var msg_d: Variant = (choices[0] as Dictionary).get("message", {})
		if msg_d is Dictionary:
			content_s = str((msg_d as Dictionary).get("content", ""))
	if content_s.strip_edges() == "":
		_bio_write_msg = "大模型返回了空正文，未写入文件。可再点一次重试。"
		refresh_talk(_last_menu)
		return
	var wr: Dictionary = BioLibrary.write_epilogue(_bio_write_key, content_s, Society.day)
	if bool(wr.get("ok", false)):
		_bio_write_msg = "已写好附篇《" + str(wr.get("title", "心路微记")) + "》，并加入左侧目录（正传字数与完稿状态不受影响）。"
		_bio_chapter_idx = int(wr.get("chapter_index", 0))
		var m_next: Dictionary = {}
		if external_mode and external_menu_cb.is_valid():
			m_next = external_menu_cb.call(external_index) as Dictionary
		else:
			m_next = Society.talk_menu(_talk_actor_id)
		_bio_view = true
		refresh_talk(m_next)
	else:
		_bio_write_msg = str(wr.get("text", "写入附篇失败"))
		refresh_talk(_last_menu)



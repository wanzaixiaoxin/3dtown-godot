# ref: GF10 | 街坊与治理手账主界面：6 大页签（街坊名录 / 政策议事 / 承诺账本 / 关系星图 / 故事信箱与离任回响 / 市民小传）+ 深聊/议事弹窗
extends CanvasLayer

const DialogUI = preload("res://society/ui/society_dialog_ui.gd")
const RelationMap = preload("res://society/ui/relation_map_view.gd")
const MarkerOverlay = preload("res://society/ui/marker_overlay.gd")

var _bridge: Node3D = null
var _font: Font = null
var _root: Control = null
var _strip_btn: Button = null
var _strip_info: Label = null
var _notebook: PanelContainer = null
var _tab_row: HBoxContainer = null
var _content: VBoxContainer = null
var _title_lbl: Label = null
var _pause_btn: Button = null
var _markers: Control = null
var _dialog: Control = null

var _tab_idx: int = 0
var _selected_actor: String = "eg_zhang"
var _selected_citizen: int = 0
var _farewell_preview: Dictionary = {}
var _strip_accum: float = 0.0
var _tab_titles: Array[String] = ["街坊名录", "政策与议事", "承诺账本", "关系星图", "故事信箱与回响", "市民小传"]


func setup(bridge_ref: Node3D) -> void:
	_bridge = bridge_ref


func _ready() -> void:
	name = "SocietyUI"
	layer = 28
	visible = true
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Microsoft YaHei", "PingFang SC", "Noto Sans CJK SC"])
	_font = sf

	_root = Control.new()
	_root.name = "Root"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_markers = MarkerOverlay.new()
	_markers.bind_bridge(_bridge)
	_root.add_child(_markers)

	_build_strip()
	_build_notebook_shell()

	_dialog = DialogUI.new()
	_root.add_child(_dialog)
	_dialog.connect("meeting_vote_requested", Callable(self, "_on_meeting_vote"))
	_dialog.connect("meeting_leave_requested", Callable(self, "_on_meeting_leave"))
	_dialog.connect("meeting_card_chosen", Callable(self, "_on_meeting_card_done"))
	_dialog.connect("talk_action_chosen", Callable(self, "_on_talk_done"))
	_dialog.connect("dialogs_closed", Callable(self, "_on_dialogs_closed"))

	Society.connect("state_changed", Callable(self, "_on_state_changed"))
	Society.connect("meeting_changed", Callable(self, "_on_society_meeting_changed"))
	Society.connect("toast_requested", Callable(self, "_on_toast"))
	_refresh_strip()


func _on_toast(text_s: String) -> void:
	if text_s != "" and GameState.persist_enabled:
		GameState.request_toast(text_s)


func _sbox(bg: Color, border: Color = Color(0.85, 0.72, 0.45, 0.4), radius: int = 10, pad: int = 12) -> StyleBoxFlat:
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


func _lbl(text_s: String, fs: int = 14, col: Color = Color(0.92, 0.93, 0.9), wrap: bool = true) -> Label:
	var l := Label.new()
	l.text = text_s
	l.add_theme_font_override("font", _font)
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", col)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


func _btn(text_s: String, cb: Callable, disabled: bool = false, h_px: float = 40.0) -> Button:
	var b := Button.new()
	b.text = text_s
	b.custom_minimum_size = Vector2(0, h_px)
	b.add_theme_font_override("font", _font)
	b.add_theme_font_size_override("font_size", 14)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.disabled = disabled
	b.pressed.connect(cb)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return b


func _card_panel(parent: Node, bg: Color = Color(0.13, 0.15, 0.2, 0.95)) -> VBoxContainer:
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", _sbox(bg, Color(0.45, 0.5, 0.58, 0.35), 8, 10))
	pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(pc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 5)
	pc.add_child(v)
	return v


# ---------------------------------------------------------------------------
# 常驻左下小状态条（只读摘要，点击展开手账）
# ---------------------------------------------------------------------------
func _build_strip() -> void:
	_strip_btn = Button.new()
	_strip_btn.custom_minimum_size = Vector2(430, 46)
	_strip_btn.anchor_top = 1.0
	_strip_btn.anchor_bottom = 1.0
	_strip_btn.offset_top = -60.0
	_strip_btn.offset_bottom = -14.0
	_strip_btn.offset_left = 16.0
	_strip_btn.offset_right = 446.0
	_strip_btn.add_theme_font_override("font", _font)
	_strip_btn.add_theme_font_size_override("font_size", 13)
	_strip_btn.pressed.connect(func() -> void: toggle_notebook(0))
	_root.add_child(_strip_btn)


func _refresh_strip() -> void:
	if _strip_btn == null:
		return
	var ap_dots: String = ""
	for i in range(Society.max_action_points):
		ap_dots += ("●" if i < Society.action_points else "○")
	_strip_btn.text = "街坊手账 [J] · 议事 [T]  ｜  第 %d 天 · 精力 %s  ｜  预算 %.1f万 · 效能 %.0f · 清廉 %.0f" % [
		Society.day, ap_dots, float(Society.gov.budget) / 10000.0, float(Society.gov.efficiency), float(Society.gov.integrity)]


# ---------------------------------------------------------------------------
# 手账窗口骨架
# ---------------------------------------------------------------------------
func _build_notebook_shell() -> void:
	_notebook = PanelContainer.new()
	_notebook.name = "NotebookPanel"
	_notebook.add_theme_stylebox_override("panel", _sbox(Color(0.08, 0.10, 0.13, 0.97)))
	_notebook.custom_minimum_size = Vector2(1120, 690)
	_notebook.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_notebook.mouse_filter = Control.MOUSE_FILTER_STOP
	_notebook.visible = false
	_root.add_child(_notebook)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_notebook.add_child(v)

	# 标题与工具栏
	var top_h := HBoxContainer.new()
	top_h.add_theme_constant_override("separation", 8)
	v.add_child(top_h)
	_title_lbl = _lbl("街坊与治理手账", 20, Color(0.98, 0.85, 0.56), false)
	top_h.add_child(_title_lbl)
	_pause_btn = _btn("暂停自动时间", func() -> void: Society.sim_paused = not Society.sim_paused; _pause_btn.text = "恢复自动时间" if Society.sim_paused else "暂停自动时间", false, 36.0)
	_pause_btn.custom_minimum_size = Vector2(120, 36)
	_pause_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	top_h.add_child(_pause_btn)
	top_h.add_child(_btn("推进 1 天", func() -> void: Society.advance_days(1); _schedule_rebuild(), false, 36.0))
	var b7 := _btn("推进 7 天", func() -> void: Society.advance_days(7); _schedule_rebuild(), false, 36.0)
	b7.custom_minimum_size = Vector2(90, 36)
	b7.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	top_h.add_child(b7)
	var breset := _btn("重置沙盘", func() -> void: _confirm_reset(), false, 36.0)
	breset.custom_minimum_size = Vector2(90, 36)
	breset.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	top_h.add_child(breset)
	var bc := _btn("关闭 (J/Esc)", func() -> void: close_all(), false, 36.0)
	bc.custom_minimum_size = Vector2(110, 36)
	bc.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	top_h.add_child(bc)

	_tab_row = HBoxContainer.new()
	_tab_row.add_theme_constant_override("separation", 6)
	v.add_child(_tab_row)

	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(sc)
	_content = VBoxContainer.new()
	_content.add_theme_constant_override("separation", 8)
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_content)


func is_open() -> bool:
	return (_notebook != null and _notebook.visible) or (_dialog != null and _dialog.is_modal_open())


func _place_panels() -> void:
	if _root == null or _notebook == null:
		return
	var vp_s: Vector2 = get_viewport().get_visible_rect().size
	if _root.size.length_squared() < 10.0:
		_root.size = vp_s
	var nb_p := Vector2((vp_s.x - 1120.0) * 0.5, (vp_s.y - 690.0) * 0.5)
	if _notebook.position.distance_to(nb_p) > 0.5 or _notebook.size.distance_to(Vector2(1120, 690)) > 2.0:
		_notebook.position = nb_p
		_notebook.size = Vector2(1120, 690)
	if _dialog != null and _dialog.has_method("place_panels"):
		_dialog.call("place_panels")


func toggle_notebook(tab_i: int = 0) -> void:
	if _notebook.visible:
		close_all()
		return
	open_notebook(tab_i)


func open_notebook(tab_i: int = 0) -> void:
	_tab_idx = clampi(tab_i, 0, _tab_titles.size() - 1)
	_dialog.close_dialogs()
	_notebook.visible = true
	_refresh_tab_buttons()
	_rebuild_tab()
	_sync_modal()


func close_all() -> void:
	_notebook.visible = false
	if _dialog != null:
		_dialog.close_dialogs()
	if bool(Society.meeting["active"]):
		Society.end_meeting_without_vote()
	_sync_modal()


func open_citizen(index: int, direct_bio: bool = false) -> void:
	var npc_node: Node = _npc_node()
	if npc_node == null:
		return
	_notebook.visible = false
	_dialog.open_external(index, Callable(npc_node, "get_citizen_talk_menu"), Callable(npc_node, "citizen_talk_action"), direct_bio)
	_sync_modal()


func _npc_node() -> Node:
	if _bridge != null and _bridge.get_parent() != null:
		var n: Node = _bridge.get_parent().get_node_or_null("NPCs")
		if n != null:
			return n
	var main: Node = get_tree().current_scene
	if main != null:
		return main.get_node_or_null("NPCs")
	return null


func open_named_bio(actor_id: String) -> void:
	if actor_id == "":
		return
	_notebook.visible = false
	_dialog.open_talk(actor_id, true)
	_sync_modal()


func open_citizen_bio(index: int) -> void:
	open_citizen(index, true)


func open_residence_visit(building_id: String) -> void:
	_notebook.visible = false
	if _dialog != null and _dialog.has_method("open_residence_visit"):
		_dialog.call("open_residence_visit", building_id)
	_sync_modal()


func open_group_chat(group_id: String, opener_name: String = "", auto_discuss_text: String = "") -> void:
	_notebook.visible = false
	if _dialog != null and _dialog.has_method("open_group_chat"):
		_dialog.call("open_group_chat", group_id, opener_name, auto_discuss_text)
	_sync_modal()


func open_chat_directory() -> void:
	_notebook.visible = false
	if _dialog != null:
		_dialog.set("_chat_sidebar_open", true)
	var target_key: String = ""
	if Society.chat_archive != null:
		target_key = str(Society.chat_archive.latest_key())
	if target_key.begins_with("act:"):
		open_talk(target_key.substr(4))
	elif target_key.begins_with("cit:"):
		open_citizen(int(target_key.substr(4)))
	else:
		var keys: Array = (Society.actors as Dictionary).keys()
		if not keys.is_empty():
			open_talk(str(keys[0]))
		else:
			open_citizen(0)


func open_talk(actor_id: String) -> void:
	if actor_id == "":
		return
	_notebook.visible = false
	_dialog.open_talk(actor_id)
	_sync_modal()


func open_meeting() -> void:
	_notebook.visible = false
	_dialog.open_meeting()
	_sync_modal()


func is_any_modal() -> bool:
	return is_open()


func _sync_modal() -> void:
	var m_open: bool = is_open()
	GameState.society_modal_open = m_open
	if m_open:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	elif GameState.view_mode == GameState.ViewMode.FP and not GameState.inspector_open and not GameState.dialog_active and not GameState.help_open:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func _refresh_tab_buttons() -> void:
	if _tab_row == null:
		return
	for c in _tab_row.get_children():
		c.queue_free()
	for i in range(_tab_titles.size()):
		var idx_c: int = i
		var b := Button.new()
		b.text = _tab_titles[i]
		b.custom_minimum_size = Vector2(0, 36)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_override("font", _font)
		b.add_theme_font_size_override("font_size", 14)
		if i == _tab_idx:
			b.add_theme_color_override("font_color", Color(1.0, 0.85, 0.5))
		b.pressed.connect(func() -> void: _tab_idx = idx_c; _refresh_tab_buttons(); _rebuild_tab())
		_tab_row.add_child(b)


func _schedule_rebuild() -> void:
	if _notebook != null and _notebook.visible:
		_rebuild_tab.call_deferred()


func _clear_content() -> void:
	for c in _content.get_children():
		c.queue_free()


func _rebuild_tab() -> void:
	if _content == null:
		return
	_clear_content()
	match _tab_idx:
		0: _build_actors_tab()
		1: _build_policies_tab()
		2: _build_promises_tab()
		3: _build_graph_tab()
		4: _build_story_tab()
		5: _build_citizens_tab()


# 页签 1：街坊名录
func _build_actors_tab() -> void:
	var top_info := _card_panel(_content)
	top_info.add_child(_lbl("街区具名人物 %d 位。选择人物可查看他的近况三句话、心理与隐情状态；可直接传送过去或在街面上亲自找到他们按 E 深聊。" % Society.actors.size(), 13, Color(0.8, 0.85, 0.9)))
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	hb.custom_minimum_size = Vector2(0, 420)
	_content.add_child(hb)
	var left_p := PanelContainer.new()
	left_p.custom_minimum_size = Vector2(330, 0)
	left_p.add_theme_stylebox_override("panel", _sbox(Color(0.11, 0.13, 0.17)))
	left_p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	left_p.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hb.add_child(left_p)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 4)
	left_p.add_child(lv)
	# 按圈分组排序
	var ids: Array = Society.actors.keys()
	ids.sort_custom(func(a: String, b: String) -> bool:
		var ca: String = str(Society.actors[a]["circle"])
		var cb: String = str(Society.actors[b]["circle"])
		if ca == cb:
			return a < b
		return ca < cb)
	for id_v in ids:
		var aid_s: String = str(id_v)
		var a: Dictionary = Society.actors[aid_s]
		var tag_s: String = "在场" if bool(a.get("present", true)) else "已离开"
		var b := _btn("%s · %s（%s）" % [str(a["name"]), str(a["role_title"]), tag_s], func() -> void: _selected_actor = aid_s; _schedule_rebuild(), false, 36.0)
		lv.add_child(b)

	var right_p := PanelContainer.new()
	right_p.add_theme_stylebox_override("panel", _sbox(Color(0.12, 0.14, 0.19)))
	right_p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_p.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hb.add_child(right_p)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 7)
	right_p.add_child(rv)
	if not Society.actors.has(_selected_actor):
		_selected_actor = str(ids[0]) if not ids.is_empty() else ""
	if _selected_actor != "" and Society.actors.has(_selected_actor):
		var c: Dictionary = Society.profile_card(_selected_actor)
		rv.add_child(_lbl("%s  ·  %s  ·  %s" % [str(c["name"]), str(c["role_title"]), str(c["mood"])], 18, Color(1.0, 0.86, 0.58)))
		rv.add_child(_lbl("最操心的事：%s" % str(c["care"]), 14))
		rv.add_child(_lbl("对你的印象：%s" % str(c["impression"]), 14, Color(0.75, 0.94, 0.8)))
		rv.add_child(_lbl("人际近况：%s" % str(c["social"]), 14, Color(0.8, 0.88, 0.95)))
		rv.add_child(_lbl("性格：%s  ｜  底线：%s" % [str(c["trait_hint"]), str(c["bottom_line"])], 13, Color(0.78, 0.8, 0.85)))
		rv.add_child(_lbl("压力 %d  ·  信任 %d  ·  好感 %d  ·  人情亏欠你 %.1f  ·  议题立场 %d" % [int(c["stress"]), int(c["trust"]), int(c["affinity"]), float(c["debt"]), int(c["stance"])], 13))
		if (c["secrets"] as Array).size() > 0:
			rv.add_child(_lbl("已洞悉隐情：\n" + "；".join(c["secrets"]), 13, Color(1.0, 0.78, 0.56)))
		else:
			rv.add_child(_lbl("隐情线索：" + str(c["secret_hint"]), 13, Color(0.68, 0.74, 0.8)))
		if int(c.get("bio_total_chars", 0)) > 0:
			var ch_n: int = (c.get("bio_chapters", []) as Array).size()
			var st_s: String = "已完稿达标" if bool(c.get("bio_complete", false)) else ("LLM 传记写作中" if str(c.get("bio_source", "pending")) == "llm" else "离线传记排队创作中")
			rv.add_child(_lbl("传记文件状态：%s ｜ 当前正文 %d 字 / 目标 %d 字（%d 章）" % [st_s, int(c.get("bio_total_chars", 0)), int(c.get("bio_min_chars", 200000)), ch_n], 12, Color(0.76, 0.85, 0.92)))
			rv.add_child(_btn("打开长篇传记阅读器（章节目录 · 正文 %d 字）" % int(c.get("bio_total_chars", 0)), func() -> void: open_named_bio(_selected_actor), false, 42.0))
		rv.add_child(_btn("传送到他身边见面（切第一人称）", func() -> void: _goto_actor(_selected_actor), false, 44.0))
		rv.add_child(_btn("立即与他深聊（进入私聊界面）", func() -> void: open_talk(_selected_actor), false, 44.0))


func _goto_actor(aid: String) -> void:
	if GameState.view_mode != GameState.ViewMode.FP:
		GameState.set_view(GameState.ViewMode.FP)
	close_all()
	_bridge.call("teleport_player_near_actor", aid, _bridge.get_parent().get_node_or_null("Player"))


# 页签 6：市民小传（48 位街头市民小传档案与日常行为观察入口）
func _build_citizens_tab() -> void:
	var npc_node: Node = _npc_node()
	if npc_node == null or not npc_node.has_method("get_citizen_count"):
		_content.add_child(_lbl("当前场景未加载街头市民节点。", 14))
		return
	var total: int = int(npc_node.call("get_citizen_count"))
	var top_c := _card_panel(_content)
	top_c.add_child(_lbl("街头市民小传库（%d 位）" % total, 18, Color(1.0, 0.86, 0.56)))
	top_c.add_child(_lbl("这 %d 位在街上走动的居民、店主与行旅，每个人都有独立小传。小传推导出的行为权重决定了他在街上是更爱逛铺子、攀谈、坐下歇脚还是快步赶路。点左侧选人，可传送过去观察他的日常。" % total, 13, Color(0.8, 0.85, 0.9)))
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	hb.custom_minimum_size = Vector2(0, 460)
	_content.add_child(hb)

	var left_p := PanelContainer.new()
	left_p.custom_minimum_size = Vector2(330, 0)
	left_p.add_theme_stylebox_override("panel", _sbox(Color(0.11, 0.13, 0.17)))
	left_p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	left_p.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hb.add_child(left_p)
	var lv_outer := VBoxContainer.new()
	lv_outer.add_theme_constant_override("separation", 6)
	left_p.add_child(lv_outer)
	lv_outer.add_child(_lbl("选择一位市民：", 13, Color(0.8, 0.86, 0.92), false))
	var sc_l := ScrollContainer.new()
	sc_l.custom_minimum_size = Vector2(0, 400)
	sc_l.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lv_outer.add_child(sc_l)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 3)
	lv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc_l.add_child(lv)
	var ids: Array = npc_node.call("get_citizen_ids") as Array
	for idx_it in ids:
		var ci: int = int(idx_it)
		var brief: Dictionary = npc_node.call("get_citizen_brief", ci) as Dictionary
		if brief.is_empty():
			continue
		var lbl_b: String = "%s · %s" % [str(brief["name"]), str(brief["doing"])]
		var b := _btn(lbl_b, func() -> void: _selected_citizen = ci; _schedule_rebuild(), false, 32.0)
		b.autowrap_mode = TextServer.AUTOWRAP_OFF
		if ci == _selected_citizen:
			b.add_theme_color_override("font_color", Color(1.0, 0.86, 0.55))
		lv.add_child(b)

	var right_p := PanelContainer.new()
	right_p.add_theme_stylebox_override("panel", _sbox(Color(0.12, 0.14, 0.19)))
	right_p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_p.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hb.add_child(right_p)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 7)
	right_p.add_child(rv)
	if _selected_citizen < 0 or _selected_citizen >= total:
		_selected_citizen = int(ids[0]) if not ids.is_empty() else 0
	var sel: Dictionary = npc_node.call("get_citizen_brief", _selected_citizen) as Dictionary
	if not sel.is_empty():
		rv.add_child(_lbl("%s  ·  此刻%s" % [str(sel["name"]), str(sel["doing"])], 17, Color(1.0, 0.86, 0.58)))
		rv.add_child(_lbl("行为倾向：" + str(sel["behavior_summary"]), 13, Color(0.75, 0.93, 0.82)))
		rv.add_child(_btn("传送到他附近看看他的日常行为（切第一人称）", func() -> void: _goto_citizen(_selected_citizen), false, 40.0))
		rv.add_child(_btn("立即与他聊聊（小传口吻 / 听人生故事）", func() -> void: open_citizen(_selected_citizen), false, 40.0))
		rv.add_child(_btn("阅读长篇传记（正文 %d / %d 字 · 章节目录阅读器）" % [int(sel.get("bio_total_chars", 0)), int(sel.get("bio_min_chars", 50000))], func() -> void: open_citizen_bio(_selected_citizen), false, 42.0))
		var rscroll := ScrollContainer.new()
		rscroll.custom_minimum_size = Vector2(0, 180)
		rscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		rscroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rv.add_child(rscroll)
		var rtext_v := VBoxContainer.new()
		rtext_v.add_theme_constant_override("separation", 6)
		rtext_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rscroll.add_child(rtext_v)
		rtext_v.add_child(_lbl("【传记节选 · 已写正文 %d 字；点击上方按钮进入章节目录阅读器】" % int(sel.get("bio_total_chars", 0)), 12, Color(0.96, 0.8, 0.56)))
		rtext_v.add_child(_lbl(str(sel.get("bio_preview", "")) + "……", 13, Color(0.9, 0.92, 0.94)))
		rtext_v.add_child(_lbl("【小传如何驱动他的行为】", 13, Color(0.96, 0.8, 0.56)))
		for basis_s in (sel.get("bio_basis", []) as Array):
			rtext_v.add_child(_lbl("· " + str(basis_s), 12, Color(0.76, 0.86, 0.95)))


func _goto_citizen(ci: int) -> void:
	var npc_node: Node = _npc_node()
	var player: CharacterBody3D = (_bridge.get_parent().get_node_or_null("Player") if _bridge != null and _bridge.get_parent() != null else null) as CharacterBody3D
	if npc_node == null or player == null:
		return
	var brief: Dictionary = npc_node.call("get_citizen_brief", ci) as Dictionary
	if brief.is_empty():
		return
	var pos: Vector3 = brief["pos"] as Vector3
	var stand: Vector3 = pos + Vector3(1.8, 0.0, 0.0)
	for off in [Vector3(1.8, 0, 0), Vector3(-1.8, 0, 0), Vector3(0, 0, 1.8), Vector3(0, 0, -1.8), Vector3(2.4, 0, 1.2)]:
		var c: Vector3 = pos + (off as Vector3)
		if Placement.is_free_actor(Placement.box_at(Vector3(c.x, Config.GROUND_Y + 0.9, c.z), Vector3(0.6, 1.8, 0.6))):
			stand = c
			break
	if GameState.view_mode != GameState.ViewMode.FP:
		GameState.set_view(GameState.ViewMode.FP)
	close_all()
	player.teleport_to(Vector3(stand.x, Config.GROUND_Y + 0.12, stand.z), Vector3(pos.x, Config.GROUND_Y + 1.25, pos.z))


# 页签 2：政策与议事
func _build_policies_tab() -> void:
	var gov_c := _card_panel(_content)
	gov_c.add_child(_lbl("财政与治理执行状态", 17, Color(1.0, 0.86, 0.6)))
	gov_c.add_child(_lbl("公共预算 %.0f 元  ｜  行政效能 %.1f  ｜  清廉指数 %.1f  ｜  审计压力 %.1f  ｜  公众信任 %.1f  ｜  政治资本 %.1f  ｜  今日精力 %d" % [
		float(Society.gov.budget), float(Society.gov.efficiency), float(Society.gov.integrity), float(Society.gov.audit_pressure),
		float(Society.gov.civic_trust), float(Society.persona.political_capital), Society.action_points], 14))
	gov_c.add_child(_lbl("政策执行折损：%s —— 清廉但过度审计高压无容错保护会导致官僚躺平、效能下跌。" % Society.gov.exec_note(), 13, Color(0.85, 0.8, 0.65)))
	for ga in Society.global_governance_actions():
		var gd: Dictionary = ga
		gov_c.add_child(_btn(str(gd["label"]) + " —— " + str(gd["desc"]), func() -> void: _run_policy(gd), false, 42.0))

	for sid in Society.scenarios_order:
		var sp: Dictionary = Society.scenario_specs[sid]
		var st: Dictionary = Society.scenario_states.get(sid, {})
		var card := _card_panel(_content, Color(0.12, 0.14, 0.19, 0.96))
		var stage_s: String = str(st.get("stage", ""))
		card.add_child(_lbl("%s  ｜  阶段：%s%s" % [str(sp["title"]), stage_s, (" · 进度 %d%%" % int(roundf(float(st.get("progress", 0.0)) * 100.0)) if stage_s == "construction" else "")], 17, Color(0.96, 0.85, 0.6)))
		card.add_child(_lbl(str(sp["summary"]), 13, Color(0.8, 0.85, 0.9)))
		# 该情景的表决/阶段补充信息
		if sid == "elevator_6":
			card.add_child(_lbl("铁棚隐患：%s ｜  加梯状态：%s ｜  上次民法典规则：≥66.7%% 参与 + 参与者中 ≥75%% 同意" % [
				("已妥善处理" if bool(Society.flags.get("eg_shed_cleared", false)) else ("未知/待查（可帮小周协调处理或待你观察）")),
				("已竣工" if stage_s == "installed" else ("施工中" if stage_s == "construction" else ("待依法表决/申报" if stage_s in ["proposal", "approved"] else stage_s)))], 13, Color(1.0, 0.8, 0.6)))
		var meet_b := _btn("【召集板凳议事会】（消耗 1 精力，把街坊请到 3D 现场围坐谈判 3 轮再表决）", func() -> void: _convene(sid), false, 44.0)
		card.add_child(meet_b)
		for a in Society.scenario_policies(sid):
			var ad: Dictionary = a
			var meta: String = str(ad["label"]) + " ｜ 精力 %d · 预算 %d" % [int(ad.get("ap_cost", 0)), int(ad.get("cost", 0.0))]
			card.add_child(_btn(meta + "\n   " + str(ad["desc"]), func() -> void: _run_policy(ad), false, 50.0))


func _run_policy(def: Dictionary) -> void:
	var r: Dictionary = Society.execute_policy(def)
	GameState.request_toast(str(r.get("text", "")).substr(0, 120))
	_schedule_rebuild()


func _convene(sid: String) -> void:
	var r: Dictionary = Society.start_meeting(sid)
	if bool(r.get("ok", false)):
		open_meeting()
	else:
		GameState.request_toast(str(r.get("text", "")))
		_schedule_rebuild()


# 页签 3：承诺账本
func _build_promises_tab() -> void:
	var cnt: Dictionary = Society.promises.counts()
	var hc := _card_panel(_content)
	hc.add_child(_lbl("承诺账本：待兑现 %d  ·  已兑现 %d  ·  已食言 %d" % [int(cnt["open"]), int(cnt["kept"]), int(cnt["broken"])], 18, Color(1.0, 0.86, 0.56)))
	hc.add_child(_lbl("兑现承诺大幅加深信任与「一诺千金」声誉；逾期或违背条件即记为食言——食言记忆权重是普通帮助的 4～5 倍，且直接降低你以后的说话分量（公信力系数 %.2f）。" % float(Society.persona.credibility()), 13, Color(0.85, 0.82, 0.75)))
	var list: Array = Society.promises.list_all()
	for i in range(list.size() - 1, -1, -1):
		var p: Dictionary = list[i] as Dictionary
		var st_s: String = str(p["status"])
		var col: Color = Color(1.0, 0.82, 0.45) if st_s == "open" else (Color(0.55, 0.95, 0.65) if st_s == "kept" else Color(1.0, 0.5, 0.45))
		var due_d: int = int(p.get("due_day", Society.day))
		var days_left_s: String = ("剩余 %d 天" % maxi(0, due_d - Society.day)) if st_s == "open" else str(p.get("status_text", ""))
		var card := _card_panel(_content)
		card.add_child(_lbl("[%s] %s" % [str(p.get("status_text", st_s)), days_left_s], 13, col))
		card.add_child(_lbl(str(p["text"]), 14))
		var who_s: String = str((Society.actors.get(str(p.get("actor_id", "")), {}) as Dictionary).get("name", "街坊"))
		card.add_child(_lbl("对象：%s ｜ 承诺日：第 %d 天 ｜ 截止日：第 %d 天%s" % [who_s, int(p.get("made_day", 1)), due_d, (" ｜ 向「%s」公开承诺" % str(p["public_circle"]) if p.has("public_circle") else "")], 12, Color(0.72, 0.78, 0.85)))


# 页签 4：关系星图
func _build_graph_tab() -> void:
	_content.add_child(_lbl("关系星图：中心是你，周围节点按社交圈排布。你对谁做一件好事或坏事，会通过关系网连带动到亲友或仇家（请看公示后的反应）。", 13, Color(0.8, 0.85, 0.9)))
	var rm := RelationMap.new()
	rm.bind_hub(Society)
	rm.custom_minimum_size = Vector2(980, 440)
	_content.add_child(rm)


# 页签 5：故事信箱与离任回响
func _build_story_tab() -> void:
	# A. 离任预演报告
	var hr := HBoxContainer.new()
	hr.add_theme_constant_override("separation", 10)
	_content.add_child(hr)
	hr.add_child(_btn("生成「任期评议与离任回响」预演报告", func() -> void: _farewell_preview = Society.build_farewell_report(); _schedule_rebuild(), false, 42.0))
	var last_rep: Dictionary = _farewell_preview
	if not last_rep.is_empty():
		var rc := _card_panel(_content, Color(0.15, 0.13, 0.12, 0.98))
		rc.add_child(_lbl("%s（第 %d 天预演）" % [str(last_rep["title"]), int(last_rep["day"])], 18, Color(1.0, 0.86, 0.56)))
		rc.add_child(_lbl("送别场面：" + str(last_rep["crowd"]), 14))
		rc.add_child(_lbl("评语：" + str(last_rep["epitaph"]), 14, Color(1.0, 0.82, 0.55)))
		for s_sum in (last_rep.get("scenario_summaries", []) as Array):
			rc.add_child(_lbl("· " + str(s_sum), 13, Color(0.82, 0.9, 0.86)))
		for c_it in (last_rep.get("cards", []) as Array).slice(0, 10):
			var cd: Dictionary = c_it as Dictionary
			var tc: Color = Color(0.78, 0.95, 0.82) if str(cd["tone"]) == "warm" else (Color(1.0, 0.7, 0.64) if str(cd["tone"]) == "cold" else Color(0.85, 0.87, 0.9))
			rc.add_child(_lbl("【%s】%s" % [str(cd["name"]), str(cd["text"])], 13, tc))

	# B. 待处理人物弧选择卡
	var arc_cards: Array = Society.arcs.list_cards()
	if arc_cards.size() > 0:
		var ac := _card_panel(_content, Color(0.16, 0.18, 0.14, 0.98))
		ac.add_child(_lbl("人物际遇（精写人生弧待你抉择）", 17, Color(1.0, 0.86, 0.58)))
		for acd in arc_cards:
			var card_d: Dictionary = acd as Dictionary
			var arc_id_s: String = str(card_d["arc_id"])
			ac.add_child(_lbl("■ " + str(card_d["title"]), 15, Color(1.0, 0.9, 0.7)))
			ac.add_child(_lbl(str(card_d["body"]), 14))
			for o_it in (card_d["options"] as Array):
				var od: Dictionary = o_it as Dictionary
				var oid_s: String = str(od["id"])
				var b := _btn(str(od["label"]), func() -> void: _choose_arc(arc_id_s, oid_s), false, 40.0)
				if od.has("req_fail"):
					b.tooltip_text = str(od["req_fail"])
				ac.add_child(b)

	# C. 待调解关系纠纷
	var d_cards: Array = Society.dramas.list_cards()
	if d_cards.size() > 0:
		var dc := _card_panel(_content, Color(0.16, 0.13, 0.16, 0.98))
		dc.add_child(_lbl("街坊日常纠纷（涌现关系冲突待调解）", 17, Color(0.96, 0.78, 0.86)))
		for dc_it in d_cards:
			var dcd: Dictionary = dc_it as Dictionary
			var uid_s: String = str(dcd["uid"])
			dc.add_child(_lbl("■ " + str(dcd["title"]), 14, Color(1.0, 0.88, 0.8)))
			dc.add_child(_lbl(str(dcd["body"]), 13))
			for do in (dcd["options"] as Array):
				var dod: Dictionary = do as Dictionary
				var doid: String = str(dod["id"])
				dc.add_child(_btn(str(dod["label"]), func() -> void: _choose_drama(uid_s, doid), false, 38.0))

	# D. 最近故事日志
	var lc := _card_panel(_content)
	lc.add_child(_lbl("街区记事与回响（最近 16 条）", 16, Color(0.86, 0.9, 0.96)))
	for it in Society.inbox.recent(16):
		var itd: Dictionary = it as Dictionary
		lc.add_child(_lbl("[第 %d 天 · %s] %s：%s" % [int(itd["day"]), str(itd["category"]), str(itd["title"]), str(itd["body"])], 12, Color(0.78, 0.82, 0.88)))


func _choose_arc(arc_id_s: String, oid_s: String) -> void:
	var r: Dictionary = Society.arcs.choose_option(arc_id_s, oid_s, Society)
	GameState.request_toast(str(r.get("text", "")).substr(0, 100))
	_schedule_rebuild()


func _choose_drama(uid_s: String, oid_s: String) -> void:
	var r: Dictionary = Society.dramas.choose_option(uid_s, oid_s, Society)
	GameState.request_toast(str(r.get("text", "")).substr(0, 100))
	_schedule_rebuild()


func _confirm_reset() -> void:
	Society.reset_sandbox(Society.day * 17 + 3)
	close_all()
	GameState.request_toast("街坊治理沙盘已重置为全新开局（人物弧、承诺与建筑状态已复位）")


# ---------------------------------------------------------------------------
# 事件与键盘输入
# ---------------------------------------------------------------------------
func _on_dialogs_closed() -> void:
	_sync_modal()


func _process(delta: float) -> void:
	_place_panels()
	# 兜底自愈：任何路径漏调同步导致模态锁残留但无可见弹窗时立即释放
	if GameState.society_modal_open and not is_open():
		_sync_modal()
	_strip_accum += delta
	if _strip_accum >= 0.25:
		_strip_accum = 0.0
		_refresh_strip()
	# 打开观察室时手账不抢画面
	var show_strip: bool = not GameState.inspector_open and not is_open()
	_strip_btn.visible = show_strip
	_markers.visible = not GameState.inspector_open


func _unhandled_input(event: InputEvent) -> void:
	if GameState.inspector_open:
		return
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	var chat_open: bool = _dialog != null and _dialog.talk_panel != null and _dialog.talk_panel.visible
	if chat_open:
		# 聊天窗口开着：吞掉 J/T 手账快捷键，防止打拼音 j/t 或按键误触把聊天关掉；Esc 在输入框聚焦时也只退输入
		if k.keycode in [KEY_J, KEY_T]:
			get_viewport().set_input_as_handled()
			return
		if k.keycode == KEY_ESCAPE:
			var fo: Control = get_viewport().gui_get_focus_owner()
			if fo is LineEdit:
				(fo as LineEdit).release_focus()
				get_viewport().set_input_as_handled()
				return
			close_all()
			get_viewport().set_input_as_handled()
		return
	if k.keycode == KEY_J:
		if bool(Society.meeting["active"]) and not _notebook.visible:
			close_all()
		else:
			toggle_notebook(0)
		get_viewport().set_input_as_handled()
	elif k.keycode == KEY_T:
		open_notebook(1)
		get_viewport().set_input_as_handled()
	elif k.keycode == KEY_ESCAPE:
		if is_open():
			close_all()
			get_viewport().set_input_as_handled()
		elif GameState.society_modal_open:
			_sync_modal()
			get_viewport().set_input_as_handled()


func _on_state_changed() -> void:
	_schedule_rebuild()
	if _dialog != null and _dialog.has_method("is_modal_open") and _dialog.talk_panel != null and _dialog.talk_panel.visible and _dialog._talk_feedback == "":
		pass


func _on_meeting_vote() -> void:
	var r: Dictionary = Society.meeting_vote()
	var vote_d: Dictionary = r.get("vote", {}) as Dictionary
	GameState.request_toast(str(r.get("text", "")).substr(0, 150))
	if vote_d.has("yes_n"):
		Society.log_story("表决结果", "现场正式计票完成", "赞成 %d/%d 户，参与 %d/%d 户：%s" % [int(vote_d["yes_n"]), int(vote_d["total_n"]), int(vote_d["part_n"]), int(vote_d["total_n"]), str(vote_d.get("reason", ""))])
	# 会议已结束，返回手账政策页展示最新阶段
	open_notebook(1)


func _on_meeting_leave() -> void:
	Society.end_meeting_without_vote()
	close_all()


func _on_meeting_card_done(_cid: String) -> void:
	pass


func _on_talk_done(_aid: String, _oid: String) -> void:
	_refresh_strip()

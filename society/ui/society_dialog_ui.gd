# ref: GF10 | 深度对话窗口（近况卡+隐情+承诺选择）与 3D 板凳议事会桌面窗口（3 轮策略出牌与实时法定票数）
extends Control

const BioLibrary = preload("res://society/biography/bio_library.gd")
const MicroReflection = preload("res://society/biography/micro_reflection.gd")

signal talk_action_chosen(actor_id: String, option_id: String)
signal promise_offer_chosen(actor_id: String, offer_id: String)
signal meeting_card_chosen(card_id: String)
signal meeting_vote_requested()
signal meeting_leave_requested()
signal dialogs_closed()

const FONT_SIZE_BASE: int = 25
const TALK_W: float = 1700.0
const TALK_H: float = 1080.0

var talk_panel: Panel = null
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
var _reader_font: Font = null
var _measure_font: Font = null
var _cur_chapter_spec: Dictionary = {}
var _spec_store: Dictionary = {}
var _line_unit_cache: Dictionary = {}
var _live_body_checks: Array = []

# 书页阅读器状态（微信读书式纸色/字号/进度 + 实体书摊开双页）
var _paper_idx: int = 0
var _reader_font_size: int = 28
var _spread_mode: bool = true
var _toc_visible: bool = true
var _bio_page: int = 0
var _pending_last_page: bool = false
var _pages_cache: Array = []
var _page_cache_key: String = ""
var _pages_row: HBoxContainer = null
var _page_indicator_lbl: Label = null
var _book_progress: ProgressBar = null
var _spread_area: Panel = null
var _spread_box: Control = null
var _book_page_w: float = 878.0
var _book_page_h: float = 1050.0
var _pages_store: Dictionary = {}      # 多章分页缓存 key -> pages（上限 24 章，重翻已读章零耗时）
var _cw_by_fs: Dictionary = {}         # fs -> {codepoint: advance_width} 字符宽度缓存
var _kinshu_init: bool = false
var _kinshu_close: Dictionary = {}     # 避头点：不得出现在行首的标点
var _kinshu_open: Dictionary = {}      # 避尾点：不得出现在行尾的标点
# 原地更新持有的节点引用（切主题/切章/改字号不重建整棵 UI）
var _r_top_bar: PanelContainer = null
var _r_bot_bar: PanelContainer = null
var _r_side_p: Panel = null
var _r_toc_btn: Button = null
var _r_spread_btn: Button = null
var _r_ch_pos_lbl: Label = null
var _r_paper_btns: Array = []
var _r_static_btns: Array = []
var _r_themed_labels: Array = []       # [[Label, role]] role: text/sub/accent
var _r_toc_btns: Dictionary = {}       # int key(-2 或章节号) -> Button
var _r_toc_scroll: ScrollContainer = null
var _tp_proto: TextParagraph = null
# 共享按钮/面板样式盒：切主题只改这几个对象的属性，由引擎一次性通知所有引用按钮
var _sb_n: StyleBoxFlat = null
var _sb_a: StyleBoxFlat = null
var _sb_h: StyleBoxFlat = null
var _sb_pr: StyleBoxFlat = null
var _sb_d: StyleBoxFlat = null
var _sb_p_top: StyleBoxFlat = null
var _sb_p_bot: StyleBoxFlat = null
var _sb_p_side: StyleBoxFlat = null
const READ_W: float = 2340.0
const READ_H: float = 1290.0
const READER_PREFS_PATH: String = "user://reader_prefs.json"
const PAPER_THEMES: Array = [
	{"name": "宣纸", "bg": Color(0.965, 0.952, 0.918), "edge": Color(0.90, 0.885, 0.84), "text": Color(0.21, 0.19, 0.17), "sub": Color(0.48, 0.44, 0.39), "line": Color(0.81, 0.78, 0.71), "side": Color(0.935, 0.92, 0.88), "hl": Color(0.875, 0.83, 0.72)},
	{"name": "羊皮", "bg": Color(0.946, 0.906, 0.826), "edge": Color(0.875, 0.825, 0.72), "text": Color(0.27, 0.21, 0.14), "sub": Color(0.53, 0.44, 0.33), "line": Color(0.82, 0.73, 0.58), "side": Color(0.915, 0.87, 0.78), "hl": Color(0.85, 0.77, 0.61)},
	{"name": "竹青", "bg": Color(0.878, 0.93, 0.86), "edge": Color(0.80, 0.865, 0.78), "text": Color(0.19, 0.27, 0.21), "sub": Color(0.39, 0.49, 0.41), "line": Color(0.70, 0.81, 0.70), "side": Color(0.84, 0.895, 0.82), "hl": Color(0.74, 0.85, 0.72)},
	{"name": "墨夜", "bg": Color(0.12, 0.14, 0.18), "edge": Color(0.07, 0.085, 0.11), "text": Color(0.84, 0.87, 0.91), "sub": Color(0.61, 0.67, 0.75), "line": Color(0.27, 0.32, 0.39), "side": Color(0.10, 0.12, 0.15), "hl": Color(0.20, 0.26, 0.33)},
]


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Microsoft YaHei", "PingFang SC", "Noto Sans CJK SC"])
	sf.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	# MSDF 距离场字形：画布拉伸缩放下边缘依旧锐利，不再把小字号点阵图缩小发虚
	sf.multichannel_signed_distance_field = true
	sf.msdf_size = 64
	sf.msdf_pixel_range = 8
	_font = sf
	# 书页正文与分页测量共用同一份非 MSDF 宋体：非 MSDF 汉字轮廓位图生成比 MSDF 距离场快约百倍，
	# 避免每翻到新字时在主线程同步生成数百个 MSDF 字形造成卡顿；共用同一字体对象保证测量与渲染字宽零偏差。
	_init_book_fonts()
	_load_reader_prefs()
	_warm_book_font.call_deferred()


# 启动后空闲时提前完成 FreeType 字库初始化与常用字号测量缓存，避免玩家第一次点开传记时承担首次加载开销
func _warm_book_font() -> void:
	if _reader_font == null:
		return
	_reader_font.get_string_size("人物传记阅读预热文字，一九九六年九月。", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 28)
	_reader_font.get_height(28)
	_tp_lines_for("　　预热段落字体缓存，确保第一次翻开传记即开即读。", 28, 17, 774.0)


func _init_book_fonts() -> void:
	var ff := FontFile.new()
	var ok_load: bool = false
	for path_s in ["C:/Windows/Fonts/simsun.ttc", "C:/Windows/Fonts/SimSun.ttc"]:
		if FileAccess.file_exists(path_s) and ff.load_dynamic_font(path_s) == OK:
			ok_load = true
			break
	if ok_load:
		ff.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
		ff.hinting = TextServer.HINTING_NORMAL
		var fv := FontVariation.new()
		fv.base_font = ff
		fv.variation_embolden = 0.25
		_reader_font = fv
		_measure_font = fv
		return
	var rf := SystemFont.new()
	rf.font_names = PackedStringArray(["SimSun", "NSimSun", "Songti SC", "Noto Serif CJK SC", "Microsoft YaHei"])
	rf.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	rf.multichannel_signed_distance_field = false
	var fv2 := FontVariation.new()
	fv2.base_font = rf
	fv2.variation_embolden = 0.2
	_reader_font = fv2
	_measure_font = fv2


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
	_bio_page = 0
	_page_cache_key = ""
	_pages_cache = []
	_live_body_checks.clear()
	# 通知宿主同步清理 society_modal_open 并恢复鼠标捕获（修复按钮/道别选项绕过 _sync_modal 卡死）
	emit_signal("dialogs_closed")


# 把旧版紧凑字号映射为 2K 大屏可读字号（与 MSDF 搭配保持清晰）
func _ui_fs(old_fs: int) -> int:
	match old_fs:
		12: return 20
		13: return 21
		14: return 22
		15: return 25
		16: return 25
		17: return 28
		18: return 28
		20: return 33
		21: return 34
		_: return maxi(22, int(round(float(old_fs) * 1.55)))


func _style_box(bg: Color, border: Color = Color(0.86, 0.73, 0.45, 0.55), radius: int = 10, pad: int = 18) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = pad
	sb.content_margin_bottom = pad
	return sb


func _mk_lbl(text_s: String, font_sz: int = FONT_SIZE_BASE, col: Color = Color(0.96, 0.97, 0.95), wrap: bool = true) -> Label:
	var l := Label.new()
	l.text = text_s
	l.add_theme_font_override("font", _font)
	l.add_theme_font_size_override("font_size", _ui_fs(font_sz))
	l.add_theme_color_override("font_color", col)
	l.add_theme_constant_override("line_spacing", 6)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


func _mk_btn(text_s: String, cb: Callable, disabled: bool = false, tip: String = "") -> Button:
	var b := Button.new()
	b.text = text_s
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.custom_minimum_size = Vector2(0, 64)
	b.add_theme_font_override("font", _font)
	b.add_theme_font_size_override("font_size", _ui_fs(FONT_SIZE_BASE))
	b.add_theme_color_override("font_color", Color(0.98, 0.98, 1.0))
	b.add_theme_color_override("font_hover_color", Color(1.0, 0.94, 0.72))
	b.add_theme_color_override("font_disabled_color", Color(0.60, 0.65, 0.72))
	b.add_theme_stylebox_override("normal", _style_box(Color(0.20, 0.26, 0.35, 1.0), Color(0.50, 0.62, 0.76, 0.85), 8, 14))
	b.add_theme_stylebox_override("hover", _style_box(Color(0.28, 0.36, 0.46, 1.0), Color(0.95, 0.80, 0.48, 0.95), 8, 14))
	b.add_theme_stylebox_override("disabled", _style_box(Color(0.11, 0.12, 0.15, 0.9), Color(0.3, 0.32, 0.36, 0.4), 6, 10))
	b.disabled = disabled
	b.tooltip_text = tip
	b.pressed.connect(cb)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return b


# 用普通 Control 包裹 ScrollContainer 阻断子内容最小尺寸向上传递，保证面板尺寸精确受控
func _scroll_holder(sc: ScrollContainer) -> Control:
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(0, 0)
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	holder.add_child(sc)
	sc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return holder


func _bar_row(label_s: String, val_01: float, val_text: String, col: Color) -> HBoxContainer:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	var l := _mk_lbl(label_s, 13, Color(0.78, 0.82, 0.86), false)
	l.custom_minimum_size = Vector2(116, 0)
	l.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	hb.add_child(l)
	var pb := ProgressBar.new()
	pb.max_value = 1.0
	pb.value = clampf(val_01, 0.0, 1.0)
	pb.show_percentage = false
	pb.custom_minimum_size = Vector2(0, 20)
	pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pb.add_theme_stylebox_override("fill", _style_box(col, col, 4, 0))
	pb.add_theme_stylebox_override("background", _style_box(Color(0.16, 0.18, 0.22), Color(0.16, 0.18, 0.22), 4, 0))
	hb.add_child(pb)
	var vt := _mk_lbl(val_text, 12, Color(0.85, 0.88, 0.92), false)
	vt.custom_minimum_size = Vector2(76, 0)
	vt.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	vt.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	hb.add_child(vt)
	return hb


# ---------------------------------------------------------------------------
# NPC 深度对话窗口
# ---------------------------------------------------------------------------
func open_talk(actor_id: String, direct_bio: bool = false) -> void:
	_talk_actor_id = actor_id
	_promise_mode = false
	_bio_view = direct_bio
	_bio_chapter_idx = 0
	_bio_page = 0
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
func open_external(index: int, menu_cb: Callable, action_cb: Callable, direct_bio: bool = false) -> void:
	external_mode = true
	external_index = index
	external_menu_cb = menu_cb
	external_action_cb = action_cb
	_promise_mode = false
	_bio_view = direct_bio
	_bio_chapter_idx = 0
	_bio_page = 0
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
	talk_panel = Panel.new()
	talk_panel.name = "TalkPanel"
	talk_panel.clip_contents = true
	talk_panel.add_theme_stylebox_override("panel", _style_box(Color(0.06, 0.08, 0.12, 0.97), Color(0.95, 0.78, 0.38, 0.85), 14, 0))
	talk_panel.custom_minimum_size = Vector2(0, 0)
	talk_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	talk_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	talk_panel.anchor_left = 0.5
	talk_panel.anchor_right = 0.5
	talk_panel.anchor_top = 0.5
	talk_panel.anchor_bottom = 0.5
	talk_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	place_panels()
	add_child(talk_panel)


func place_panels() -> void:
	var vp_s: Vector2 = get_viewport_rect().size
	if talk_panel != null and is_instance_valid(talk_panel):
		var target_w: float = READ_W if _bio_view else TALK_W
		var target_h: float = READ_H if _bio_view else TALK_H
		var w: float = minf(target_w, vp_s.x - 36.0)
		var h: float = minf(target_h, vp_s.y - 40.0)
		talk_panel.offset_left = -w * 0.5
		talk_panel.offset_right = w * 0.5
		talk_panel.offset_top = -h * 0.5
		talk_panel.offset_bottom = h * 0.5
	if meeting_panel != null and is_instance_valid(meeting_panel):
		var mw: float = minf(1100.0, vp_s.x - 40.0)
		var mh: float = minf(1080.0, vp_s.y - 60.0)
		meeting_panel.offset_left = -mw * 0.5
		meeting_panel.offset_right = mw * 0.5
		meeting_panel.offset_top = -mh * 0.5
		meeting_panel.offset_bottom = mh * 0.5


func refresh_talk(menu: Dictionary) -> void:
	if talk_panel == null:
		return
	_last_menu = menu
	place_panels()
	for c in talk_panel.get_children():
		talk_panel.remove_child(c)
		c.queue_free()
	talk_panel.add_theme_stylebox_override("panel", _style_box(Color(0.06, 0.08, 0.12, 0.97), Color(0.95, 0.78, 0.38, 0.85), 14, 0))
	if menu.is_empty():
		return
	var prof: Dictionary = menu["profile"]
	if _bio_view:
		_build_reader_layout(prof)
		return
	var mc := MarginContainer.new()
	mc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mc.add_theme_constant_override("margin_left", 28)
	mc.add_theme_constant_override("margin_right", 28)
	mc.add_theme_constant_override("margin_top", 24)
	mc.add_theme_constant_override("margin_bottom", 24)
	talk_panel.add_child(mc)
	var root_v := VBoxContainer.new()
	root_v.add_theme_constant_override("separation", 14)
	mc.add_child(root_v)

	# 标题栏
	var hb_top := HBoxContainer.new()
	root_v.add_child(hb_top)
	hb_top.add_child(_mk_lbl("%s  ·  %s" % [str(prof["name"]), str(prof["role_title"])], 20, Color(0.98, 0.85, 0.56), false))
	var spacer_top := Control.new()
	spacer_top.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb_top.add_child(spacer_top)
	var bio_btn := Button.new()
	bio_btn.text = "返回对话" if _bio_view else "长篇人物传记"
	bio_btn.autowrap_mode = TextServer.AUTOWRAP_OFF
	bio_btn.custom_minimum_size = Vector2(290, 58)
	bio_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	bio_btn.add_theme_font_override("font", _font)
	bio_btn.add_theme_font_size_override("font_size", _ui_fs(15))
	bio_btn.add_theme_color_override("font_color", Color(0.96, 0.97, 0.98))
	bio_btn.add_theme_stylebox_override("normal", _style_box(Color(0.20, 0.26, 0.35, 1.0), Color(0.50, 0.62, 0.76, 0.85), 8, 12))
	bio_btn.pressed.connect(func() -> void: _bio_view = not _bio_view; refresh_talk(_last_menu))
	hb_top.add_child(bio_btn)
	var close_b := Button.new()
	close_b.text = "关闭 (Esc)"
	close_b.autowrap_mode = TextServer.AUTOWRAP_OFF
	close_b.custom_minimum_size = Vector2(230, 58)
	close_b.add_theme_font_override("font", _font)
	close_b.add_theme_font_size_override("font_size", _ui_fs(15))
	close_b.add_theme_color_override("font_color", Color(0.98, 0.98, 0.98))
	close_b.add_theme_stylebox_override("normal", _style_box(Color(0.26, 0.22, 0.22, 1.0), Color(0.65, 0.52, 0.42, 0.8), 8, 12))
	close_b.pressed.connect(close_dialogs)
	hb_top.add_child(close_b)

	var body_h := HBoxContainer.new()
	body_h.add_theme_constant_override("separation", 16)
	body_h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_v.add_child(body_h)
	# 左栏：近况与心理档案
	var left_p := Panel.new()
	left_p.custom_minimum_size = Vector2(540, 0)
	left_p.add_theme_stylebox_override("panel", _style_box(Color(0.11, 0.14, 0.19, 0.95), Color(0.45, 0.52, 0.62, 0.6), 10, 0))
	left_p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	left_p.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_h.add_child(left_p)
	var lmc := MarginContainer.new()
	lmc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	lmc.add_theme_constant_override("margin_left", 18)
	lmc.add_theme_constant_override("margin_right", 18)
	lmc.add_theme_constant_override("margin_top", 16)
	lmc.add_theme_constant_override("margin_bottom", 16)
	left_p.add_child(lmc)
	var lscroll := ScrollContainer.new()
	lscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lscroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lmc.add_child(lscroll)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 10)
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

	var bubble_p := Panel.new()
	bubble_p.add_theme_stylebox_override("panel", _style_box(Color(0.14, 0.23, 0.25, 0.98), Color(0.45, 0.78, 0.68, 0.65), 10, 0))
	bubble_p.custom_minimum_size = Vector2(0, 200)
	bubble_p.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var bmc := MarginContainer.new()
	bmc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bmc.add_theme_constant_override("margin_left", 20)
	bmc.add_theme_constant_override("margin_right", 20)
	bmc.add_theme_constant_override("margin_top", 14)
	bmc.add_theme_constant_override("margin_bottom", 14)
	bubble_p.add_child(bmc)
	var bsc := ScrollContainer.new()
	bsc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	bmc.add_child(bsc)
	var speech_s: String = str(menu["greeting"]) if _talk_feedback == "" else _talk_feedback
	var sp_lbl: Label = _mk_lbl(speech_s, 16, Color(0.98, 1.0, 0.98))
	bsc.add_child(sp_lbl)
	rv.add_child(bubble_p)

	if _talk_trace.size() > 0:
		rv.add_child(_mk_lbl("影响明细：" + "；".join(_talk_trace.slice(0, 4)), 12, Color(0.62, 0.88, 0.72)))
	var m_notes: Array = (prof.get("micro_notes", []) as Array) if prof.get("micro_notes", []) is Array else []
	if m_notes.size() > 0:
		var last_n: Dictionary = m_notes[m_notes.size() - 1] as Dictionary
		rv.add_child(_mk_lbl("心境微记（%s）：「第%d天，%s」" % [str(prof.get("micro_posture", "")), int(last_n.get("day", Society.day)), BioLibrary.pronoun_text(str(last_n.get("text", "")), str(prof.get("pronoun", "他")))], 12, Color(0.80, 0.92, 0.86)))

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rv.add_child(_scroll_holder(scroll))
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
	meeting_panel.add_theme_stylebox_override("panel", _style_box(Color(0.06, 0.08, 0.12, 0.97), Color(0.95, 0.78, 0.38, 0.8), 14, 24))
	meeting_panel.custom_minimum_size = Vector2(0, 0)
	meeting_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	meeting_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	meeting_panel.anchor_left = 0.5
	meeting_panel.anchor_right = 0.5
	meeting_panel.anchor_top = 0.5
	meeting_panel.anchor_bottom = 0.5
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
	close_btn.custom_minimum_size = Vector2(200, 56)
	close_btn.add_theme_font_override("font", _font)
	close_btn.add_theme_font_size_override("font_size", _ui_fs(14))
	close_btn.add_theme_color_override("font_color", Color(0.98, 0.98, 0.98))
	close_btn.add_theme_stylebox_override("normal", _style_box(Color(0.26, 0.22, 0.22, 1.0), Color(0.65, 0.52, 0.42, 0.8), 8, 12))
	close_btn.pressed.connect(func() -> void: emit_signal("meeting_leave_requested"))
	hb_top.add_child(close_btn)

	var hb_body := HBoxContainer.new()
	hb_body.add_theme_constant_override("separation", 14)
	hb_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rv.add_child(hb_body)

	# 左栏：实时法定票数预览
	var lp := PanelContainer.new()
	lp.custom_minimum_size = Vector2(410, 0)
	lp.add_theme_stylebox_override("panel", _style_box(Color(0.13, 0.15, 0.19), Color(0.45, 0.48, 0.52, 0.5), 8, 12))
	lp.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	hb_body.add_child(lp)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 10)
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
	sc_l.custom_minimum_size = Vector2(0, 240)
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
		b.custom_minimum_size = Vector2(0, 96)
		cards_v.add_child(b)

	# 会议记录小窗
	var log_txt: String = ""
	for ln in Society.meeting["logs"]:
		log_txt += "· " + str(ln) + "\n"
	right_v.add_child(_mk_lbl("会议发言记录：\n" + log_txt, 12, Color(0.78, 0.85, 0.9)))

	var hb_btn := HBoxContainer.new()
	hb_btn.add_theme_constant_override("separation", 12)
	var vote_btn := _mk_btn("【正式表决】（按当前票数与面积计票）", func() -> void: emit_signal("meeting_vote_requested"), false)
	vote_btn.custom_minimum_size = Vector2(0, 70)
	hb_btn.add_child(vote_btn)
	var leave_b := _mk_btn("休会（不表决，离开圆圈）", func() -> void: emit_signal("meeting_leave_requested"), false)
	leave_b.custom_minimum_size = Vector2(340, 70)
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
	l.add_theme_constant_override("line_spacing", 14)
	return l


# ===========================================================================
# 人物传记阅读器：实体书摊开质感（双页书脊/叠页书口/宋体书宋/朱印章序/导读引文/外口页码）
#                + 微信读书体验（四档纸色、A-/A+ 字号、极速精准分页、跨章连读、目录抽屉、全书进度）
# 性能设计：分页纯算术 O(N) 换行 + 字符宽度缓存 + 多章缓存；切主题/切章原地更新不重建 UI 树
# ===========================================================================

func _th() -> Dictionary:
	return PAPER_THEMES[posmod(_paper_idx, PAPER_THEMES.size())] as Dictionary


func _serif() -> Font:
	return _reader_font if _reader_font != null else _font


func _load_reader_prefs() -> void:
	if not GameState.persist_enabled or not FileAccess.file_exists(READER_PREFS_PATH):
		return
	var f: FileAccess = FileAccess.open(READER_PREFS_PATH, FileAccess.READ)
	if f == null:
		return
	var v: Variant = JSON.parse_string(f.get_as_text())
	if v is Dictionary:
		var d: Dictionary = v as Dictionary
		_paper_idx = clampi(int(d.get("paper", 0)), 0, PAPER_THEMES.size() - 1)
		_reader_font_size = clampi(int(d.get("font_size", 28)), 22, 32)
		_spread_mode = bool(d.get("spread", true))
		_toc_visible = bool(d.get("toc", true))


func _save_reader_prefs() -> void:
	if not GameState.persist_enabled:
		return
	var f: FileAccess = FileAccess.open(READER_PREFS_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"paper": _paper_idx, "font_size": _reader_font_size, "spread": _spread_mode, "toc": _toc_visible}))


func _serif_lbl(text_s: String, fs: int, col: Color, wrap: bool = true, ls: int = -1) -> Label:
	var l := Label.new()
	l.text = text_s
	l.add_theme_font_override("font", _serif())
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", col)
	l.add_theme_constant_override("line_spacing", ls if ls >= 0 else maxi(6, int(round(float(fs) * 0.62))))
	l.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY if wrap else TextServer.AUTOWRAP_OFF
	if not wrap:
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _ensure_shared_styles(th: Dictionary) -> void:
	if _sb_n == null:
		_sb_n = _style_box(Color.WHITE, Color.WHITE, 7, 10)
		_sb_a = _style_box(Color.WHITE, Color.WHITE, 7, 10)
		_sb_h = _style_box(Color.WHITE, Color.WHITE, 7, 10)
		_sb_pr = _style_box(Color.WHITE, Color.WHITE, 7, 10)
		_sb_d = _style_box(Color.WHITE, Color.WHITE, 7, 10)
		_sb_p_top = _style_box(Color.WHITE, Color.WHITE, 8, 8)
		_sb_p_bot = _style_box(Color.WHITE, Color.WHITE, 8, 6)
		_sb_p_side = _style_box(Color.WHITE, Color.WHITE, 10, 0)
	_update_shared_styles(th)


func _update_shared_styles(th: Dictionary) -> void:
	_ensure_shared_styles_recolor(th)


func _ensure_shared_styles_recolor(th: Dictionary) -> void:
	_sb_n.bg_color = th["side"] as Color
	_sb_n.border_color = th["line"] as Color
	_sb_a.bg_color = th["hl"] as Color
	_sb_a.border_color = Color(0.76, 0.32, 0.22, 0.95) if _paper_idx != 3 else Color(0.92, 0.62, 0.40, 0.95)
	_sb_h.bg_color = (th["hl"] as Color).lightened(0.04) if _paper_idx != 3 else (th["hl"] as Color).lightened(0.08)
	_sb_h.border_color = (th["line"] as Color).darkened(0.12)
	_sb_pr.bg_color = (th["hl"] as Color).darkened(0.05)
	_sb_pr.border_color = th["line"] as Color
	_sb_d.bg_color = th["side"] as Color
	_sb_d.border_color = th["line"] as Color
	_sb_p_top.bg_color = th["side"] as Color
	_sb_p_top.border_color = th["line"] as Color
	_sb_p_bot.bg_color = th["side"] as Color
	_sb_p_bot.border_color = th["line"] as Color
	_sb_p_side.bg_color = th["side"] as Color
	_sb_p_side.border_color = th["line"] as Color


func _chrome_lbl(text_s: String, fs: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text_s
	l.add_theme_font_override("font", _font if _font != null else _serif())
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", col)
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _style_reader_btn(b: Button, _th_arg: Dictionary, active: bool) -> void:
	if b == null or not is_instance_valid(b):
		return
	_ensure_shared_styles(_th())
	b.add_theme_stylebox_override("normal", _sb_a if active else _sb_n)
	b.add_theme_stylebox_override("hover", _sb_h)
	b.add_theme_stylebox_override("pressed", _sb_pr)
	b.add_theme_stylebox_override("disabled", _sb_d)
	var th: Dictionary = _th()
	var base_txt: Color = th["text"] as Color
	b.add_theme_color_override("font_color", Color(0.36, 0.16, 0.12) if active and _paper_idx != 3 else base_txt)
	b.add_theme_color_override("font_hover_color", Color(0.62, 0.22, 0.15) if _paper_idx != 3 else Color(1.0, 0.85, 0.62))
	b.add_theme_color_override("font_pressed_color", base_txt)
	b.add_theme_color_override("font_disabled_color", th["sub"] as Color)


func _reader_btn(text_s: String, cb: Callable, th: Dictionary, active: bool = false, min_w: float = 0.0, fs: int = 20, h_min: float = 48.0) -> Button:
	var b := Button.new()
	b.text = text_s
	b.autowrap_mode = TextServer.AUTOWRAP_OFF
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.custom_minimum_size = Vector2(min_w, h_min)
	b.add_theme_font_override("font", _font if _font != null else _serif())
	b.add_theme_font_size_override("font_size", fs)
	_style_reader_btn(b, th, active)
	b.pressed.connect(cb)
	return b


func _r_track_lbl(l: Label, role: String) -> Label:
	_r_themed_labels.append([l, role])
	return l


func _r_track_static_btn(b: Button) -> Button:
	_r_static_btns.append(b)
	return b


# 统一衬线字号档位集合（正文 fs、标题 title_fs、以及 16/20 两档小字），减少首开 MSDF 各尺寸图集生成开销
func _reader_title_fs(body_fs: int) -> int:
	return maxi(28, int(round(float(body_fs) * 1.4 / 2.0)) * 2)


func _build_reader_layout(prof: Dictionary) -> void:
	_r_top_bar = null
	_r_bot_bar = null
	_r_side_p = null
	_r_toc_btn = null
	_r_spread_btn = null
	_r_ch_pos_lbl = null
	_r_paper_btns.clear()
	_r_static_btns.clear()
	_r_themed_labels.clear()
	_r_toc_btns.clear()
	_r_toc_scroll = null

	_sb_n = null
	_ensure_shared_styles(_th())
	var th: Dictionary = _th()
	talk_panel.add_theme_stylebox_override("panel", _style_box(Color(0.17, 0.135, 0.105, 0.99), Color(0.56, 0.45, 0.30, 0.7), 10, 0))
	place_panels()

	var chapters: Array = prof.get("bio_chapters", []) as Array
	var total_ch: int = chapters.size()
	if _bio_chapter_idx != -2:
		_bio_chapter_idx = (clampi(_bio_chapter_idx, 0, total_ch - 1) if total_ch > 0 else -2)

	var root_m := MarginContainer.new()
	root_m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_m.add_theme_constant_override("margin_left", 20)
	root_m.add_theme_constant_override("margin_right", 20)
	root_m.add_theme_constant_override("margin_top", 12)
	root_m.add_theme_constant_override("margin_bottom", 12)
	talk_panel.add_child(root_m)
	var root_v := VBoxContainer.new()
	root_v.add_theme_constant_override("separation", 10)
	root_m.add_child(root_v)

	# ---------- 顶部工具栏 ----------
	var top_bar := PanelContainer.new()
	top_bar.custom_minimum_size = Vector2(0, 66)
	top_bar.add_theme_stylebox_override("panel", _sb_p_top)
	root_v.add_child(top_bar)
	_r_top_bar = top_bar
	var top_h := HBoxContainer.new()
	top_h.add_theme_constant_override("separation", 9)
	top_bar.add_child(top_h)

	_r_toc_btn = _reader_btn("目录", _toggle_reader_toc, th, _toc_visible, 88, 20, 46)
	top_h.add_child(_r_toc_btn)
	top_h.add_child(_r_track_static_btn(_reader_btn("返回对话", func() -> void: _bio_view = false; _page_cache_key = ""; refresh_talk(_last_menu), th, false, 124, 20, 46)))

	var book_title: String = book_pending_title(prof)
	var title_lbl := _chrome_lbl("《" + book_title + "》", 22, th["text"] as Color)
	title_lbl.custom_minimum_size = Vector2(200, 0)
	title_lbl.size_flags_stretch_ratio = 1.4
	title_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title_lbl.tooltip_text = "%s\n正传正文 %d 字（目标 ≥ %d 字）" % [book_title, int(prof.get("bio_total_chars", 0)), int(prof.get("bio_min_chars", 200000))]
	_r_track_lbl(title_lbl, "text")
	top_h.add_child(title_lbl)

	top_h.add_child(_r_track_static_btn(_reader_btn("上一章", func() -> void: _goto_chapter_relative(-1), th, false, 100, 20, 46)))
	top_h.add_child(_r_track_static_btn(_reader_btn("下一章", func() -> void: _goto_chapter_relative(1), th, false, 100, 20, 46)))
	_r_ch_pos_lbl = _chrome_lbl(_chapter_pos_text(chapters), 19, th["sub"] as Color)
	_r_ch_pos_lbl.custom_minimum_size = Vector2(118, 0)
	_r_ch_pos_lbl.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_r_ch_pos_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_r_ch_pos_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_r_track_lbl(_r_ch_pos_lbl, "sub")
	top_h.add_child(_r_ch_pos_lbl)

	var sp_top := Control.new()
	sp_top.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp_top.size_flags_stretch_ratio = 1.0
	top_h.add_child(sp_top)

	for pi in range(PAPER_THEMES.size()):
		var pd: Dictionary = PAPER_THEMES[pi] as Dictionary
		var idx_p: int = pi
		var pb := _reader_btn(str(pd["name"]), func() -> void: _set_reader_paper(idx_p), th, pi == _paper_idx, 74, 20, 46)
		top_h.add_child(pb)
		_r_paper_btns.append(pb)

	top_h.add_child(_r_track_static_btn(_reader_btn("A-", func() -> void: _change_reader_font(-2), th, false, 68, 20, 46)))
	top_h.add_child(_r_track_static_btn(_reader_btn("A+", func() -> void: _change_reader_font(2), th, false, 68, 20, 46)))
	_r_spread_btn = _reader_btn("双页对开" if _spread_mode else "单页阅读", _toggle_reader_spread, th, _spread_mode, 118, 20, 46)
	top_h.add_child(_r_spread_btn)
	top_h.add_child(_r_track_static_btn(_reader_btn("关闭 (Esc)", func() -> void: close_dialogs(), th, false, 168, 20, 46)))

	# ---------- 中部：目录侧栏 + 摊开书页区 ----------
	var mid_h := HBoxContainer.new()
	mid_h.add_theme_constant_override("separation", 16)
	mid_h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid_h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_v.add_child(mid_h)
	_build_reader_toc(mid_h, chapters, th, prof)
	if _r_side_p != null:
		_r_side_p.visible = _toc_visible

	_spread_area = Panel.new()
	_spread_area.clip_contents = true
	_spread_area.add_theme_stylebox_override("panel", _style_box(Color(0.13, 0.10, 0.08, 1.0), Color(0.24, 0.19, 0.14, 0.9), 10, 0))
	_spread_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_spread_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid_h.add_child(_spread_area)

	_spread_box = Control.new()
	_spread_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_spread_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_spread_area.add_child(_spread_box)
	_spread_area.resized.connect(_on_spread_area_resized)

	_spread_area.add_child(_make_edge_turn_zone(true, th))
	_spread_area.add_child(_make_edge_turn_zone(false, th))

	# ---------- 底部进度与翻页栏 ----------
	var bot_bar := PanelContainer.new()
	bot_bar.custom_minimum_size = Vector2(0, 56)
	bot_bar.add_theme_stylebox_override("panel", _sb_p_bot)
	root_v.add_child(bot_bar)
	_r_bot_bar = bot_bar
	var bot_h := HBoxContainer.new()
	bot_h.add_theme_constant_override("separation", 16)
	bot_bar.add_child(bot_h)
	bot_h.add_child(_r_track_static_btn(_reader_btn("← 上一页", func() -> void: _turn_page(-1), th, false, 148, 20, 42)))

	var prog_wrap := VBoxContainer.new()
	prog_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	prog_wrap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	prog_wrap.add_theme_constant_override("separation", 3)
	bot_h.add_child(prog_wrap)
	_page_indicator_lbl = _chrome_lbl("", 18, th["sub"] as Color)
	_page_indicator_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_r_track_lbl(_page_indicator_lbl, "sub")
	prog_wrap.add_child(_page_indicator_lbl)
	_book_progress = ProgressBar.new()
	_book_progress.max_value = 1.0
	_book_progress.show_percentage = false
	_book_progress.custom_minimum_size = Vector2(0, 5)
	_book_progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prog_wrap.add_child(_book_progress)
	bot_h.add_child(_r_track_static_btn(_reader_btn("下一页 →", func() -> void: _turn_page(1), th, false, 148, 20, 42)))
	_style_reader_progress(th)

	_ensure_pages_cache(chapters, prof)
	_render_pages_only(false)


func _chapter_pos_text(chapters: Array) -> String:
	return "第 %d/%d 章" % [maxi(1, _bio_chapter_idx + 1), maxi(1, chapters.size())] if _bio_chapter_idx >= 0 else "附录"


func _style_reader_progress(th: Dictionary) -> void:
	if _book_progress != null and is_instance_valid(_book_progress):
		_book_progress.add_theme_stylebox_override("background", _style_box((th["line"] as Color), (th["line"] as Color), 3, 0))
		_book_progress.add_theme_stylebox_override("fill", _style_box(Color(0.72, 0.24, 0.18, 0.92), Color(0.72, 0.24, 0.18, 0.92), 3, 0))


func _make_edge_turn_zone(is_prev: bool, th: Dictionary) -> Button:
	var b := Button.new()
	b.flat = true
	b.text = ""
	b.anchor_top = 0.0
	b.anchor_bottom = 1.0
	if is_prev:
		b.anchor_left = 0.0
		b.anchor_right = 0.0
		b.offset_left = 0.0
		b.offset_right = 52.0
	else:
		b.anchor_left = 1.0
		b.anchor_right = 1.0
		b.offset_left = -52.0
		b.offset_right = 0.0
	b.offset_top = 12.0
	b.offset_bottom = -12.0
	b.tooltip_text = "上一页（← 或鼠标滚轮向上）" if is_prev else "下一页（→ 或鼠标滚轮向下）"
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	b.pressed.connect(func() -> void: _turn_page(-1 if is_prev else 1))
	return b


func _build_reader_toc(mid_h: HBoxContainer, chapters: Array, th: Dictionary, prof: Dictionary) -> void:
	var side_p := Panel.new()
	side_p.custom_minimum_size = Vector2(356.0, 0)
	side_p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	side_p.size_flags_vertical = Control.SIZE_EXPAND_FILL
	side_p.add_theme_stylebox_override("panel", _sb_p_side)
	mid_h.add_child(side_p)
	_r_side_p = side_p
	var sm := MarginContainer.new()
	sm.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sm.add_theme_constant_override("margin_left", 12)
	sm.add_theme_constant_override("margin_right", 12)
	sm.add_theme_constant_override("margin_top", 10)
	sm.add_theme_constant_override("margin_bottom", 10)
	side_p.add_child(sm)
	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 7)
	sm.add_child(sv)
	sv.add_child(_r_track_lbl(_chrome_lbl("目 录  ·  共 %d 篇" % chapters.size(), 21, th["text"] as Color), "text"))
	var done_b: bool = bool(prof.get("bio_complete", false))
	var src_s: String = str(prof.get("bio_source", "pending"))
	var st_s: String = "已完稿达标" if done_b else ("离线写作中" if src_s == "llm" else "离线排队创作中")
	sv.add_child(_r_track_lbl(_chrome_lbl("正传 %d / %d 字 · %s" % [int(prof.get("bio_total_chars", 0)), int(prof.get("bio_min_chars", 200000)), st_s], 16, th["sub"] as Color), "sub"))

	var holder := Control.new()
	holder.custom_minimum_size = Vector2(0, 0)
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sv.add_child(holder)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	holder.add_child(sc)
	sc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_r_toc_scroll = sc
	var lv := VBoxContainer.new()
	lv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lv.add_theme_constant_override("separation", 4)
	sc.add_child(lv)

	var basis_b := _reader_btn("✦ 行为逻辑溯源", func() -> void: _select_bio_chapter(-2), th, _bio_chapter_idx == -2, 0, 20, 42)
	lv.add_child(basis_b)
	_r_toc_btns[-2] = basis_b
	var sel_btn: Button = null
	for i in range(chapters.size()):
		var cd: Dictionary = chapters[i] as Dictionary
		var is_ex: bool = bool(cd.get("is_epilogue", false))
		var prefix_s: String = "附篇 · " if is_ex else ("第%d章 · " % (i + 1))
		var title_clean: String = str(cd.get("title", "")).replace("心路微记 · ", "")
		if title_clean.begins_with("第") and "章" in title_clean.substr(0, 8):
			var cut_p: int = title_clean.find("章")
			if cut_p >= 0:
				title_clean = title_clean.substr(cut_p + 1).strip_edges()
		var idx_i: int = i
		var b := _reader_btn(prefix_s + title_clean, func() -> void: _select_bio_chapter(idx_i), th, i == _bio_chapter_idx, 0, 20, 42)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.tooltip_text = str(cd.get("title", ""))
		lv.add_child(b)
		_r_toc_btns[i] = b
		if i == _bio_chapter_idx:
			sel_btn = b
	if sel_btn != null:
		_scroll_to_ctrl.call_deferred(sc, sel_btn)

	if _bio_writing or _bio_write_msg != "":
		var msg_l := _serif_lbl("正在书写他的心路微记（约 20～60 秒）…" if _bio_writing else _bio_write_msg, 16, th["sub"] as Color, true)
		msg_l.max_lines_visible = 3
		_r_track_lbl(msg_l, "sub")
		sv.add_child(msg_l)
	var tool_row := HBoxContainer.new()
	tool_row.add_theme_constant_override("separation", 8)
	sv.add_child(tool_row)
	var rb := _reader_btn("刷新文件", _on_reload_bio_files, th, false, 0, 20, 42)
	rb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tool_row.add_child(rb)
	_r_static_btns.append(rb)
	var wb := _reader_btn("书写中…" if _bio_writing else "写下他的心路", _on_write_micro_reflection, th, false, 0, 20, 42)
	wb.disabled = _bio_writing
	wb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wb.tooltip_text = "让大模型读取你们近期互动与他的传记底线，写一篇渐进细微变化的「心路微记」附篇追加到本书目录"
	tool_row.add_child(wb)
	_r_static_btns.append(wb)


func _scroll_to_ctrl(sc: ScrollContainer, ctrl: Control) -> void:
	if is_instance_valid(sc) and is_instance_valid(ctrl):
		sc.ensure_control_visible(ctrl)


func _on_spread_area_resized() -> void:
	if not _bio_is_reading_visible():
		return
	_render_pages_only(false)


func _bio_is_reading_visible() -> bool:
	return talk_panel != null and is_instance_valid(talk_panel) and talk_panel.visible and _bio_view and _spread_box != null and is_instance_valid(_spread_box)


# ---------- 原地交互更新（不销毁重建工具栏/目录，不重排未变数据） ----------

func _apply_btn_font_color(b: Button, active: bool) -> void:
	if b == null or not is_instance_valid(b):
		return
	b.add_theme_stylebox_override("normal", _sb_a if active else _sb_n)
	b.add_theme_color_override("font_color", (Color(0.36, 0.16, 0.12) if _paper_idx != 3 else (_th()["text"] as Color)) if active else (_th()["text"] as Color))


func _apply_reader_theme_in_place() -> void:
	_ensure_shared_styles(_th())
	_update_shared_styles(_th())
	var th: Dictionary = _th()
	talk_panel.add_theme_stylebox_override("panel", _style_box(Color(0.17, 0.135, 0.105, 0.99), Color(0.56, 0.45, 0.30, 0.7), 10, 0))
	# 共享样式盒已通过 changed 信号自动刷新底色/边框，这里只需补各按钮的文字色（避免重复 8 项 override 引发大量主题通知）
	_apply_btn_font_color(_r_toc_btn, _toc_visible)
	_apply_btn_font_color(_r_spread_btn, _spread_mode)
	for i in range(_r_paper_btns.size()):
		_apply_btn_font_color(_r_paper_btns[i] as Button, i == _paper_idx)
	for b in _r_static_btns:
		_apply_btn_font_color(b as Button, false)
	for key_v in _r_toc_btns.keys():
		_apply_btn_font_color(_r_toc_btns[key_v] as Button, int(key_v) == _bio_chapter_idx)
	for pair in _r_themed_labels:
		var l: Label = (pair as Array)[0] as Label
		var role: String = str((pair as Array)[1])
		if is_instance_valid(l):
			l.add_theme_color_override("font_color", (th["text"] as Color) if role == "text" else (th["sub"] as Color))
	_style_reader_progress(th)
	if _spread_area != null and is_instance_valid(_spread_area):
		_spread_area.add_theme_stylebox_override("panel", _style_box(Color(0.13, 0.10, 0.08, 1.0), Color(0.24, 0.19, 0.14, 0.9), 10, 0))


func _set_reader_paper(p_idx: int) -> void:
	_paper_idx = posmod(p_idx, PAPER_THEMES.size())
	_save_reader_prefs()
	_apply_reader_theme_in_place()
	_render_pages_only(false)


func _change_reader_font(delta: int) -> void:
	_reader_font_size = clampi(_reader_font_size + delta, 22, 32)
	_save_reader_prefs()
	var prof: Dictionary = (_last_menu.get("profile", {}) as Dictionary)
	_ensure_pages_cache(prof.get("bio_chapters", []) as Array, prof)
	_render_pages_only(false)


func _toggle_reader_spread() -> void:
	var prof: Dictionary = (_last_menu.get("profile", {}) as Dictionary)
	# 切回双页时对齐到偶数左页，避免当前读的那页跳走
	if not _spread_mode:
		_bio_page = (_bio_page / 2) * 2
	_spread_mode = not _spread_mode
	if _spread_mode and _bio_page % 2 == 1:
		_bio_page -= 1
	_save_reader_prefs()
	if _r_spread_btn != null and is_instance_valid(_r_spread_btn):
		_r_spread_btn.text = "双页对开" if _spread_mode else "单页阅读"
		_style_reader_btn(_r_spread_btn, _th(), _spread_mode)
	_ensure_pages_cache(prof.get("bio_chapters", []) as Array, prof)
	_render_pages_only(false)


func _toggle_reader_toc() -> void:
	_toc_visible = not _toc_visible
	_save_reader_prefs()
	if _r_side_p != null and is_instance_valid(_r_side_p):
		_r_side_p.visible = _toc_visible
	_style_reader_btn(_r_toc_btn, _th(), _toc_visible)
	# 等 HBox 完成侧栏显隐后的宽度重排，resized 信号也会触发一次重绘（幂等）
	_render_pages_only_deferred()


func _render_pages_only_deferred() -> void:
	call_deferred("_render_pages_only", false)


func _select_bio_chapter(idx_c: int, to_last: bool = false) -> void:
	var prof: Dictionary = (_last_menu.get("profile", {}) as Dictionary)
	var chapters: Array = prof.get("bio_chapters", []) as Array
	var old_idx: int = _bio_chapter_idx
	if idx_c == -2 or chapters.is_empty():
		_bio_chapter_idx = -2
	elif idx_c >= 0 and idx_c < chapters.size():
		_bio_chapter_idx = idx_c
	else:
		return
	_bio_page = 0
	_pending_last_page = to_last
	_ensure_pages_cache(chapters, prof)
	_pending_last_page = false
	var th: Dictionary = _th()
	if _r_toc_btns.has(old_idx):
		_style_reader_btn(_r_toc_btns[old_idx] as Button, th, false)
	if _r_toc_btns.has(_bio_chapter_idx):
		_style_reader_btn(_r_toc_btns[_bio_chapter_idx] as Button, th, true)
		if _r_toc_scroll != null and is_instance_valid(_r_toc_scroll):
			_scroll_to_ctrl.call_deferred(_r_toc_scroll, _r_toc_btns[_bio_chapter_idx] as Button)
	if _r_ch_pos_lbl != null and is_instance_valid(_r_ch_pos_lbl):
		_r_ch_pos_lbl.text = _chapter_pos_text(chapters)
	_render_pages_only(false)


func _goto_chapter_relative(step_c: int) -> void:
	var chapters: Array = (_last_menu.get("profile", {}) as Dictionary).get("bio_chapters", []) as Array
	if chapters.is_empty():
		_select_bio_chapter(-2)
		return
	var cur_c: int = _bio_chapter_idx if _bio_chapter_idx >= 0 else (0 if step_c > 0 else chapters.size() - 1)
	var target: int = cur_c + step_c
	# 顶部上一章/下一章循环切换
	if target < 0:
		target = chapters.size() - 1
	elif target >= chapters.size():
		target = 0
	_select_bio_chapter(target)


# ---------- 极速精确换行与分页：字符宽度缓存 + 中文避头点 O(N) 扫描，整行切片零重复形状化 ----------

# 原生 TextParagraph 换行：与 Label 同引擎同规则（break_flags=3 = MANDATORY | WORD_BOUND，含中文避头点）
# 每段只做一次 C++ 断行，得到严丝合缝的逐行字符区间；分页只做整数行数分配，单页正文合并成一个 Label
const BRK_FLAGS_CJK: int = 3

func _tp_lines_for(text_with_indent: String, fs: int, ls: int, inner_w: float) -> Array:
	# 每次新建干净的 TextParagraph：复用实例在 clear 后内部形状缓存残留会导致测量变慢 5～10 倍
	var tp := TextParagraph.new()
	tp.alignment = HORIZONTAL_ALIGNMENT_LEFT
	tp.break_flags = BRK_FLAGS_CJK
	tp.width = maxf(20.0, inner_w)
	tp.line_spacing = float(ls)
	tp.add_string(text_with_indent, _measure_font if _measure_font != null else _serif(), fs)
	var n: int = maxi(1, tp.get_line_count())
	var ranges: Array = []
	for i in range(n):
		if i < tp.get_line_count():
			ranges.append(tp.get_line_range(i))
		else:
			ranges.append(Vector2i(text_with_indent.length(), text_with_indent.length()))
	return ranges


func _para_h(char_text: String, fs: int, ls: int, inner_w: float) -> float:
	# 精确行高公式（已由引擎实测核对分毫不差）
	var tmp_r: Array = _tp_lines_for(char_text, fs, ls, inner_w)
	var n: int = maxi(1, tmp_r.size())
	var fh: float = _serif().get_height(fs)
	return float(n) * fh + float(maxi(0, n - 1)) * float(ls)


func _chapter_header_spec(ch: Dictionary, inner_w: float, font_sz: int) -> Dictionary:
	var title_fs: int = _reader_title_fs(font_sz)
	var title_ls: int = int(round(float(title_fs) * 0.38))
	var sum_fs: int = 20 if font_sz < 28 else 24
	var sum_ls: int = 6
	var eyebrow_s: String = "附 篇 · 心 路 微 记" if bool(ch.get("is_epilogue", false)) else ("传 记 溯 源" if _bio_chapter_idx == -2 else "第 %d 章" % maxi(1, _bio_chapter_idx + 1))
	var title_s: String = str(ch.get("title", "行为逻辑溯源"))
	var sum_s: String = str(ch.get("summary", ""))
	if _bio_chapter_idx == -2 and sum_s == "":
		sum_s = "从传记经历推导性格特质，再从性格特质解释日常行为——以下条目即这位人物行为逻辑的溯源说明。"
	if sum_s.length() > 110:
		sum_s = sum_s.substr(0, 110) + "…"
	var h_eb: float = _serif().get_height(20)
	var h_title: float = _para_h(title_s, title_fs, title_ls, inner_w)
	var h_orn: float = 22.0
	var h_sum: float = maxf(18.0, _para_h(sum_s, sum_fs, sum_ls, inner_w - 20.0)) if sum_s != "" else 0.0
	return {
		"eyebrow": "【  %s  】" % eyebrow_s,
		"title": title_s,
		"summary": sum_s,
		"title_fs": title_fs, "title_ls": title_ls,
		"sum_fs": sum_fs, "sum_ls": sum_ls,
		"total_h": h_eb + h_title + h_orn + h_sum,
		"count": (4 if sum_s != "" else 3),
	}


# 纯算术分页：把每段预先算好的行按行号整行分配进各页预算，杜绝字符级二分形状化
func _paginate_chapter(_summary: String, text_s: String, inner_w: float, body_h: float, font_sz: int, first_extra_h: float) -> Array:
	var ls: int = int(round(float(font_sz) * 0.62))
	var fh: float = _serif().get_height(font_sz)
	var pitch: float = fh + float(ls)
	# 下页边留白：既符合实体书版心下留白略大的审美，又留少量余量
	var bottom_pad: float = 12.0

	var paras: Array = []
	for p_raw in text_s.split("\n"):
		var ps: String = str(p_raw).strip_edges()
		if ps != "":
			var full_s: String = "　　" + ps
			var rngs: Array = _tp_lines_for(full_s, font_sz, ls, inner_w)
			# 若引擎行区间因空白修剪非连续，退化为整段用区间切（首尾相接处用当前 range.x 切保证无丢字）
			paras.append({"full": full_s, "ranges": rngs, "nl": rngs.size(), "cl": 0})
	if paras.is_empty():
		var pf: String = "　　（本章正文暂未落盘，可点左下角「刷新文件」查看最新写作进度。）"
		paras.append({"full": pf, "ranges": _tp_lines_for(pf, font_sz, ls, inner_w), "nl": 1, "cl": 0})

	var pages: Array = []
	var cur: Array = []
	var used_lines: int = 0   # 页内 body Label 已占行数（块间以换行符相接，行高连续无额外间距）
	var pi_idx: int = 0
	var page_idx: int = 0
	var guard: int = 0
	while pi_idx < paras.size() and guard < 100000:
		guard += 1
		var extra_now: float = first_extra_h if page_idx == 0 else 0.0
		var avail_lines_h: float = body_h - extra_now - bottom_pad
		var cap_lines: int = maxi(3, int(floor((avail_lines_h + float(ls)) / maxf(1.0, pitch))))
		var pm: Dictionary = paras[pi_idx]
		var total_l: int = int(pm["nl"])
		var cl: int = int(pm["cl"])
		var left_l: int = total_l - cl
		var k_fit: int = mini(left_l, cap_lines - used_lines)
		if k_fit < 1:
			pages.append(cur)
			cur = []
			used_lines = 0
			page_idx += 1
			continue
		# 孤行控制：避免跨页只给下一页留下 1 行孤行
		if cl + k_fit < total_l and (total_l - (cl + k_fit)) == 1 and k_fit >= 3 and used_lines + k_fit - 1 <= cap_lines:
			k_fit -= 1
		var full_s: String = str(pm["full"])
		var rngs: Array = pm["ranges"]
		var c_start: int = (rngs[cl] as Vector2i).x
		var end_li: int = cl + k_fit
		var c_end: int = (rngs[end_li] as Vector2i).x if end_li < total_l else full_s.length()
		var is_first_chunk: bool = (cl == 0)
		# 首块去掉预加的「　　」两字符前缀（由渲染端按 ind 统一加回），保证块拼接严格无损
		var slice_s: String = full_s.substr(c_start, maxi(0, c_end - c_start))
		if is_first_chunk and slice_s.begins_with("　　"):
			slice_s = slice_s.substr(2)
		cur.append({"t": slice_s, "ind": is_first_chunk})
		used_lines += k_fit
		pm["cl"] = cl + k_fit
		if int(pm["cl"]) >= total_l:
			pi_idx += 1
	if not cur.is_empty() or pages.is_empty():
		pages.append(cur)
	return pages


func _ensure_pages_cache(chapters: Array, prof: Dictionary) -> void:
	var spread_w: float = _spread_area.size.x if (_spread_area != null and is_instance_valid(_spread_area) and _spread_area.size.x > 300.0) else _default_spread_w()
	var spread_h: float = _spread_area.size.y if (_spread_area != null and is_instance_valid(_spread_area) and _spread_area.size.y > 300.0) else _default_spread_h()
	var dims: Vector2 = _calc_page_dims(spread_w, spread_h)
	_book_page_w = dims.x
	_book_page_h = dims.y

	var margin_x: float = 52.0
	var inner_w: float = _book_page_w - margin_x * 2.0
	var body_h: float = _book_page_h - 68.0 - 62.0
	var font_sz: int = _reader_font_size
	var text_s: String = ""
	var summary: String = ""
	var ch_for_spec: Dictionary = {}
	if _bio_chapter_idx == -2:
		var basis_parts: Array = []
		basis_parts.append("行为倾向总结：" + str(prof.get("behavior_summary", "")))
		for b_it in (prof.get("bio_basis", []) as Array):
			basis_parts.append("· " + str(b_it))
		text_s = "\n".join(basis_parts)
		ch_for_spec = {"title": "行为逻辑溯源", "summary": ""}
	elif _bio_chapter_idx >= 0 and _bio_chapter_idx < chapters.size():
		ch_for_spec = chapters[_bio_chapter_idx] as Dictionary
		text_s = str(ch_for_spec.get("text", ""))
		summary = str(ch_for_spec.get("summary", ""))
	else:
		text_s = "这一位人物的长篇传记正在离线创作排队中，暂时没有可阅读的正文。\n你可以先点上方「返回对话」听他当面讲讲自己的经历，或点左下角「写下他的心路」记录当下的相处。"
		ch_for_spec = {"title": book_pending_title(prof), "summary": "大模型离线写作文件落盘后，点「刷新文件」即可在这里翻阅。"}

	var key_base: String = "%d|%d|%.1f|%d" % [_bio_chapter_idx, font_sz, inner_w, text_s.hash()]
	if _pages_store.has(key_base):
		_pages_cache = _pages_store[key_base] as Array
		_cur_chapter_spec = _spec_store.get(key_base, {}) as Dictionary
		if _cur_chapter_spec.is_empty():
			_cur_chapter_spec = _chapter_header_spec(ch_for_spec, inner_w, font_sz)
		_page_cache_key = key_base
	else:
		var spec: Dictionary = _chapter_header_spec(ch_for_spec, inner_w, font_sz)
		var para_space: int = int(round(float(font_sz) * 0.46))
		var first_extra_h: float = float(spec["total_h"]) + float(para_space) * float(int(spec["count"])) + 28.0
		_pages_cache = _paginate_chapter(summary, text_s, inner_w, body_h, font_sz, first_extra_h)
		_cur_chapter_spec = spec
		_page_cache_key = key_base
		if _pages_store.size() >= 24:
			_pages_store.clear()
			_spec_store.clear()
		_pages_store[key_base] = _pages_cache
		_spec_store[key_base] = spec
	if _pending_last_page:
		var last_idx: int = maxi(0, _pages_cache.size() - 1)
		_bio_page = last_idx if not _spread_mode else maxi(0, (last_idx / 2) * 2)
		_pending_last_page = false
	_bio_page = clampi(_bio_page, 0, maxi(0, _pages_cache.size() - 1))


func book_pending_title(prof: Dictionary) -> String:
	var bt: String = str(prof.get("bio_title", "")).strip_edges()
	return bt if bt != "" else ("%s小传" % str(prof.get("name", "人物")))


func _default_spread_w() -> float:
	var vp_s: Vector2 = get_viewport_rect().size
	var win_w: float = minf(READ_W, vp_s.x - 36.0)
	return win_w - 40.0 - (356.0 + 16.0 if _toc_visible else 0.0)


func _default_spread_h() -> float:
	var vp_s: Vector2 = get_viewport_rect().size
	var win_h: float = minf(READ_H, vp_s.y - 40.0)
	return win_h - 24.0 - 66.0 - 56.0 - 20.0


func _calc_page_dims(sp_w: float, sp_h: float) -> Vector2:
	var side_margin: float = 56.0
	var gutter: float = 26.0 if _spread_mode else 0.0
	var cnt_f: float = 2.0 if _spread_mode else 1.0
	var pw: float = clampf(floor((sp_w - side_margin * 2.0 - gutter) / cnt_f), 320.0, 1100.0)
	var ph: float = minf(sp_h - 34.0, floor(pw * 1.20))
	ph = maxf(480.0, ph)
	if ph < pw * 1.12:
		pw = minf(pw, floor(ph / 1.12))
	return Vector2(pw, ph)


func _turn_page(dir_page: int) -> void:
	if not _bio_view:
		return
	var prof: Dictionary = (_last_menu.get("profile", {}) as Dictionary)
	var chapters: Array = prof.get("bio_chapters", []) as Array
	_ensure_pages_cache(chapters, prof)
	var step: int = 2 if _spread_mode else 1
	var next_p: int = _bio_page + dir_page * step
	if next_p < 0:
		var prev_ch: int = -1
		if _bio_chapter_idx == -2:
			prev_ch = chapters.size() - 1
		elif _bio_chapter_idx > 0:
			prev_ch = _bio_chapter_idx - 1
		if prev_ch >= 0:
			_select_bio_chapter(prev_ch, true)
		return
	if next_p >= _pages_cache.size():
		if _bio_chapter_idx == -2:
			if chapters.size() > 0:
				_select_bio_chapter(0, false)
		elif _bio_chapter_idx + 1 < chapters.size():
			_select_bio_chapter(_bio_chapter_idx + 1, false)
		return
	_bio_page = next_p
	_render_pages_only(true)


func _unhandled_input(event: InputEvent) -> void:
	if talk_panel == null or not talk_panel.visible or not _bio_view or GameState.inspector_open:
		return
	if event is InputEventKey:
		var k: InputEventKey = event as InputEventKey
		if not k.pressed or k.echo:
			return
		if k.keycode in [KEY_LEFT, KEY_PAGEUP]:
			_turn_page(-1)
			get_viewport().set_input_as_handled()
		elif k.keycode in [KEY_RIGHT, KEY_PAGEDOWN]:
			_turn_page(1)
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if not mb.pressed:
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_turn_page(1)
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_turn_page(-1)
			get_viewport().set_input_as_handled()


# ---------- 纸页渲染 ----------
func _clear_spread_box() -> void:
	_live_body_checks.clear()
	if _spread_box == null or not is_instance_valid(_spread_box):
		return
	for c in _spread_box.get_children():
		_spread_box.remove_child(c)
		c.queue_free()


func _render_pages_only(animate: bool = false) -> void:
	if not _bio_is_reading_visible():
		return
	var th: Dictionary = _th()
	_clear_spread_box()

	var sp_w: float = _spread_area.size.x
	var sp_h: float = _spread_area.size.y
	if sp_w < 100.0 or sp_h < 100.0:
		return
	var dims: Vector2 = _calc_page_dims(sp_w, sp_h)
	_book_page_w = dims.x
	_book_page_h = dims.y

	var prof: Dictionary = (_last_menu.get("profile", {}) as Dictionary)
	var chapters: Array = prof.get("bio_chapters", []) as Array
	_ensure_pages_cache(chapters, prof)

	var total_p: int = maxi(1, _pages_cache.size())
	_bio_page = clampi(_bio_page, 0, maxi(0, _pages_cache.size() - 1))

	var ch_obj: Dictionary = {}
	if _bio_chapter_idx == -2:
		ch_obj = {"title": "行为逻辑溯源", "summary": ""}
	elif _bio_chapter_idx >= 0 and _bio_chapter_idx < chapters.size():
		ch_obj = chapters[_bio_chapter_idx] as Dictionary

	var gutter: float = 26.0 if _spread_mode else 0.0
	var pair_w: float = _book_page_w * (2.0 if _spread_mode else 1.0) + gutter
	var x0: float = floor((_spread_box.size.x - pair_w) * 0.5)
	var y0: float = floor((_spread_box.size.y - _book_page_h) * 0.5) - 4.0
	if x0 < 6.0:
		x0 = 6.0
	if y0 < 4.0:
		y0 = 4.0

	var left_page: Panel = _make_paper_page(_book_page_w, _book_page_h, (_pages_cache[_bio_page] as Array) if _bio_page < _pages_cache.size() else [], ch_obj, _bio_page, total_p, _bio_page == 0, true, th)
	_place_with_book_edges(left_page, Vector2(x0, y0), true, th)

	if _spread_mode:
		var spine_x: float = x0 + _book_page_w
		for i in range(6):
			var strip := ColorRect.new()
			strip.color = Color(0, 0, 0, [0.03, 0.07, 0.13, 0.13, 0.07, 0.03][i])
			strip.position = Vector2(spine_x + float(i) * (gutter / 6.0), y0)
			strip.size = Vector2(gutter / 6.0 + 0.5, _book_page_h)
			strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_spread_box.add_child(strip)
		var crease := ColorRect.new()
		crease.color = Color(0.12, 0.09, 0.06, 0.22) if _paper_idx != 3 else Color(0, 0, 0, 0.45)
		crease.position = Vector2(spine_x + gutter * 0.5 - 0.5, y0)
		crease.size = Vector2(1.0, _book_page_h)
		crease.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_spread_box.add_child(crease)

		var right_idx: int = _bio_page + 1
		var right_sheet: Panel = null
		if right_idx < total_p:
			right_sheet = _make_paper_page(_book_page_w, _book_page_h, _pages_cache[right_idx] as Array, ch_obj, right_idx, total_p, false, false, th)
		else:
			var is_book_end: bool = (_bio_chapter_idx == -2 and true) or (_bio_chapter_idx + 1 >= chapters.size())
			right_sheet = _make_end_paper(_book_page_w, _book_page_h, is_book_end, th)
		_place_with_book_edges(right_sheet, Vector2(spine_x + gutter, y0), false, th)

	_update_reader_progress(total_p, chapters)

	if animate and _spread_box != null and is_instance_valid(_spread_box):
		_spread_box.modulate.a = 0.55
		var tw: Tween = create_tween()
		tw.tween_property(_spread_box, "modulate:a", 1.0, 0.14).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _place_with_book_edges(sheet: Panel, pos: Vector2, is_left: bool, th: Dictionary) -> void:
	for i in range(3, 0, -1):
		var edge_p := Panel.new()
		edge_p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		edge_p.position = pos + Vector2(float(-i * 2) if is_left else float(i * 2), float(i * 3))
		edge_p.size = sheet.custom_minimum_size
		var sb := _style_box((th["edge"] as Color).darkened(float(4 - i) * 0.012), (th["line"] as Color).darkened(0.08), 3, 0)
		sb.shadow_color = Color(0, 0, 0, 0.0)
		edge_p.add_theme_stylebox_override("panel", sb)
		_spread_box.add_child(edge_p)
	sheet.position = pos
	sheet.size = sheet.custom_minimum_size
	_spread_box.add_child(sheet)


func _book_progress_ratio(shown_end: int, total_p: int, chapters: Array) -> float:
	if _bio_chapter_idx < 0 or _bio_chapter_idx >= chapters.size():
		return float(shown_end) / float(maxi(1, total_p))
	var all_chars: float = 0.0
	var before_chars: float = 0.0
	for i in range(chapters.size()):
		var cc: float = maxf(1.0, float(int((chapters[i] as Dictionary).get("chars", 0))))
		all_chars += cc
		if i < _bio_chapter_idx:
			before_chars += cc
	var ch_cc: float = maxf(1.0, float(int((chapters[_bio_chapter_idx] as Dictionary).get("chars", 0))))
	return clampf((before_chars + ch_cc * (float(shown_end) / float(maxi(1, total_p)))) / maxf(1.0, all_chars), 0.0, 1.0)


func _update_reader_progress(total_p: int, chapters: Array) -> void:
	var shown_end: int = mini(total_p, _bio_page + (2 if _spread_mode else 1))
	if _page_indicator_lbl != null and is_instance_valid(_page_indicator_lbl):
		if _bio_chapter_idx == -2:
			_page_indicator_lbl.text = "行为逻辑溯源  ·  第 %d / %d 页  ·  按 ←/→ 或滚轮翻页" % [shown_end, total_p]
		else:
			var p_txt: String = ("本章 %d–%d / %d 页" % [mini(total_p, _bio_page + 1), shown_end, total_p]) if _spread_mode else ("本章 %d / %d 页" % [shown_end, total_p])
			var b_pct: int = int(round(_book_progress_ratio(shown_end, total_p, chapters) * 100.0))
			_page_indicator_lbl.text = "%s   ·   第 %d/%d 章   ·   全书已读 %d%%" % [p_txt, maxi(1, _bio_chapter_idx + 1), maxi(1, chapters.size()), b_pct]
	if _book_progress != null and is_instance_valid(_book_progress):
		_book_progress.value = _book_progress_ratio(shown_end, total_p, chapters) if _bio_chapter_idx >= 0 else (float(shown_end) / float(maxi(1, total_p)))


func _paper_frame(page_w: float, page_h: float, th: Dictionary) -> Panel:
	var wrap := Panel.new()
	wrap.custom_minimum_size = Vector2(page_w, page_h)
	wrap.clip_contents = true
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := _style_box((th["bg"] as Color), (th["line"] as Color), 3, 0)
	sb.shadow_color = Color(0, 0, 0, 0.22)
	sb.shadow_size = 10
	sb.shadow_offset = Vector2(0, 4)
	wrap.add_theme_stylebox_override("panel", sb)
	return wrap


func _header_book_name() -> String:
	var prof: Dictionary = (_last_menu.get("profile", {}) as Dictionary)
	var bt: String = str(prof.get("bio_title", "")).strip_edges()
	return bt if bt != "" else ("%s小传" % str(prof.get("name", "人物")))


func _make_paper_page(page_w: float, page_h: float, blocks: Array, ch: Dictionary, page_no: int, total_p: int, is_first: bool, is_left: bool, th: Dictionary) -> Panel:
	var wrap := _paper_frame(page_w, page_h, th)
	var margin_x: float = 52.0
	var font_sz: int = _reader_font_size
	var ls: int = int(round(float(font_sz) * 0.62))
	var para_space: int = int(round(float(font_sz) * 0.46))

	var head_row := HBoxContainer.new()
	head_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head_row.anchor_left = 0.0
	head_row.anchor_right = 1.0
	head_row.anchor_top = 0.0
	head_row.anchor_bottom = 0.0
	head_row.offset_left = margin_x
	head_row.offset_right = -margin_x
	head_row.offset_top = 20.0
	head_row.offset_bottom = 48.0
	head_row.add_theme_constant_override("separation", 20)
	wrap.add_child(head_row)
	var head_left := _chrome_lbl(_header_book_name() if is_left else str(ch.get("title", "")).substr(0, 16), 17, th["sub"] as Color)
	head_row.add_child(head_left)
	var head_right := _chrome_lbl("第 %d 章" % (_bio_chapter_idx + 1) if (_bio_chapter_idx >= 0 and not is_left) else ("人物传记" if is_left else "行为逻辑溯源"), 17, th["sub"] as Color)
	head_right.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	head_row.add_child(head_right)

	var hrule := ColorRect.new()
	hrule.color = th["line"] as Color
	hrule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hrule.anchor_left = 0.0
	hrule.anchor_right = 1.0
	hrule.anchor_top = 0.0
	hrule.anchor_bottom = 0.0
	hrule.offset_left = margin_x
	hrule.offset_right = -margin_x
	hrule.offset_top = 52.0
	hrule.offset_bottom = 53.0
	wrap.add_child(hrule)

	var frule := ColorRect.new()
	frule.color = th["line"] as Color
	frule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frule.anchor_left = 0.0
	frule.anchor_right = 1.0
	frule.anchor_top = 1.0
	frule.anchor_bottom = 1.0
	frule.offset_left = margin_x
	frule.offset_right = -margin_x
	frule.offset_top = -54.0
	frule.offset_bottom = -53.0
	wrap.add_child(frule)

	var foot_row := HBoxContainer.new()
	foot_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	foot_row.anchor_left = 0.0
	foot_row.anchor_right = 1.0
	foot_row.anchor_top = 1.0
	foot_row.anchor_bottom = 1.0
	foot_row.offset_left = margin_x
	foot_row.offset_right = -margin_x
	foot_row.offset_top = -47.0
	foot_row.offset_bottom = -12.0
	wrap.add_child(foot_row)
	var p_lbl := _chrome_lbl("—  %d  —" % (page_no + 1), 17, th["sub"] as Color)
	var pct_lbl := _chrome_lbl("本章 %.0f%%" % (float(page_no + 1) / float(maxi(1, total_p)) * 100.0), 16, th["sub"] as Color)
	if is_left:
		p_lbl.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		foot_row.add_child(p_lbl)
		var fsp := Control.new()
		fsp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fsp.mouse_filter = Control.MOUSE_FILTER_IGNORE
		foot_row.add_child(fsp)
		pct_lbl.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		foot_row.add_child(pct_lbl)
	else:
		pct_lbl.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		foot_row.add_child(pct_lbl)
		var fsp2 := Control.new()
		fsp2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fsp2.mouse_filter = Control.MOUSE_FILTER_IGNORE
		foot_row.add_child(fsp2)
		p_lbl.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		foot_row.add_child(p_lbl)

	var holder := Control.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.clip_contents = true
	holder.anchor_left = 0.0
	holder.anchor_right = 1.0
	holder.anchor_top = 0.0
	holder.anchor_bottom = 1.0
	holder.offset_left = margin_x
	holder.offset_right = -margin_x
	holder.offset_top = 68.0
	holder.offset_bottom = -62.0
	wrap.add_child(holder)

	var bv := VBoxContainer.new()
	bv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bv.anchor_left = 0.0
	bv.anchor_right = 1.0
	bv.anchor_top = 0.0
	bv.anchor_bottom = 0.0
	bv.offset_left = 0.0
	bv.offset_right = 0.0
	bv.offset_top = 0.0
	bv.offset_bottom = 0.0
	bv.add_theme_constant_override("separation", para_space)
	holder.add_child(bv)

	if is_first:
		var spec: Dictionary = _cur_chapter_spec if not _cur_chapter_spec.is_empty() else _chapter_header_spec(ch, page_w - margin_x * 2.0, font_sz)
		var red_col: Color = Color(0.73, 0.22, 0.17) if _paper_idx != 3 else Color(0.92, 0.45, 0.36)
		var eb := _serif_lbl(str(spec["eyebrow"]), 20, red_col, false, 8)
		eb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		bv.add_child(eb)
		var ct := _serif_lbl(str(spec["title"]), int(spec["title_fs"]), th["text"] as Color, true, int(spec["title_ls"]))
		ct.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		bv.add_child(ct)
		var orn_box := HBoxContainer.new()
		orn_box.alignment = BoxContainer.ALIGNMENT_CENTER
		orn_box.custom_minimum_size = Vector2(0, 22)
		orn_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bv.add_child(orn_box)
		var orn_line := ColorRect.new()
		orn_line.color = (th["line"] as Color).darkened(0.12) if _paper_idx != 3 else Color(0.42, 0.48, 0.56)
		orn_line.custom_minimum_size = Vector2(96, 2)
		orn_line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		orn_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		orn_box.add_child(orn_line)
		if str(spec["summary"]) != "":
			var sum_row := HBoxContainer.new()
			sum_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
			sum_row.add_theme_constant_override("separation", 12)
			bv.add_child(sum_row)
			var bar := ColorRect.new()
			bar.color = Color(0.73, 0.30, 0.22, 0.78) if _paper_idx != 3 else Color(0.86, 0.50, 0.38, 0.85)
			bar.custom_minimum_size = Vector2(3, 18)
			bar.size_flags_vertical = Control.SIZE_EXPAND_FILL
			bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
			sum_row.add_child(bar)
			var sl := _serif_lbl(str(spec["summary"]), int(spec["sum_fs"]), th["sub"] as Color, true, int(spec["sum_ls"]))
			sl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			sum_row.add_child(sl)

	if not blocks.is_empty():
		var parts := PackedStringArray()
		for b_it in blocks:
			var bd: Dictionary = b_it as Dictionary
			parts.append(("　　" if bool(bd["ind"]) else "") + str(bd["t"]))
		var body_l := _serif_lbl("\n".join(parts), font_sz, th["text"] as Color, true, ls)
		body_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		bv.add_child(body_l)

	_live_body_checks.append([bv, holder])
	return wrap


func _make_end_paper(page_w: float, page_h: float, is_book_end: bool, th: Dictionary) -> Panel:
	var wrap := _paper_frame(page_w, page_h, th)
	var m := MarginContainer.new()
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	m.add_theme_constant_override("margin_left", 60)
	m.add_theme_constant_override("margin_right", 60)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(m)
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 28)
	m.add_child(v)

	var seal := PanelContainer.new()
	seal.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	seal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	seal.add_theme_stylebox_override("panel", _style_box(Color(0.74, 0.20, 0.16, 0.94), Color(0.60, 0.14, 0.10, 1.0), 5, 18))
	seal.add_child(_serif_lbl("全书完" if is_book_end else "本章完", 20, Color(0.98, 0.95, 0.89), false, 6))
	v.add_child(seal)

	var tip_s: String = "读到这里，你已经翻过了他走过的大半生。\n去和他当面聊聊吧——书里的人，正在街上过着自己的日子。" if is_book_end else "这一章就到这里。\n点下方按钮或按 → 接着读下一章。"
	var tl := _serif_lbl(tip_s, 20, th["sub"] as Color, true, 12)
	tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(tl)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 14)
	v.add_child(btn_row)
	if not is_book_end:
		btn_row.add_child(_reader_btn("继续下一章 →", func() -> void: _turn_page(1), th, false, 210, 20, 52))
	var talk_b := _reader_btn("合上书本，回去和他说话", func() -> void: _bio_view = false; _page_cache_key = ""; refresh_talk(_last_menu), th, is_book_end, 280, 20, 52)
	btn_row.add_child(talk_b)
	return wrap


func _reader_pages_fit() -> Dictionary:
	var worst: float = -1000.0
	for pair in _live_body_checks:
		var bv: VBoxContainer = (pair as Array)[0] as VBoxContainer
		var holder: Control = (pair as Array)[1] as Control
		if not is_instance_valid(bv) or not is_instance_valid(holder):
			continue
		var hs: float = 0.0
		var cnt: int = 0
		for c in bv.get_children():
			if c is Control and (c as Control).is_visible_in_tree():
				hs += (c as Control).get_combined_minimum_size().y
				cnt += 1
		if cnt > 1:
			hs += float(bv.get_theme_constant("separation")) * float(cnt - 1)
		worst = maxf(worst, hs - holder.size.y)
	return {"ok": worst <= 1.0, "over": worst}


func _on_reload_bio_files() -> void:
	BioLibrary.reload_cache()
	var m: Dictionary = {}
	if external_mode and external_menu_cb.is_valid():
		m = external_menu_cb.call(external_index) as Dictionary
	else:
		m = Society.talk_menu(_talk_actor_id)
	_talk_feedback = ""
	_page_cache_key = ""
	_pages_store.clear()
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
		_page_cache_key = ""
		_pages_store.clear()
		_bio_page = 0
		refresh_talk(m_next)
	else:
		_bio_write_msg = str(wr.get("text", "写入附篇失败"))
		refresh_talk(_last_menu)



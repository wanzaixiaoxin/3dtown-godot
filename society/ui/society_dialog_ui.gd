# ref: GF10 | 深度对话窗口（近况卡+隐情+承诺选择）与 3D 板凳议事会桌面窗口（3 轮策略出牌与实时法定票数）
extends Control

const BioLibrary = preload("res://society/biography/bio_library.gd")
const MicroReflection = preload("res://society/biography/micro_reflection.gd")
const GroupLogic = preload("res://society/characters/group_chat_logic.gd")

signal talk_action_chosen(actor_id: String, option_id: String)
signal promise_offer_chosen(actor_id: String, offer_id: String)
signal meeting_card_chosen(card_id: String)
signal meeting_vote_requested()
signal meeting_leave_requested()
signal dialogs_closed()

const FONT_SIZE_BASE: int = 25
const TALK_W: float = 1840.0
const TALK_H: float = 1160.0
const ANIME_ACCENT: Color = Color(0.56, 0.81, 0.98, 1.0)
const WX_BG: Color = Color(0.925, 0.957, 0.985, 1.0)
const WX_BAR_BG: Color = Color(0.975, 0.988, 1.0, 1.0)
const WX_TEXT: Color = Color(0.11, 0.19, 0.28, 1.0)
const WX_SUB: Color = Color(0.47, 0.56, 0.65, 1.0)
const WX_LINK: Color = Color(0.20, 0.45, 0.70, 1.0)

var talk_panel: Panel = null
var meeting_panel: PanelContainer = null
var visit_panel: PanelContainer = null
var _visit_msg_lbl: Label = null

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
var _chat_font: Font = null

# 微信式会话界面状态与按角色保存的本次会话记录（仅存内存，不进存档）
var _chat_sessions: Dictionary = {}
var _chat_key: String = ""
var _last_greet_day_by_key: Dictionary = {}
var group_mode: bool = false
var _group_id: String = ""
var _group_busy: Dictionary = {}
var _group_queued: Dictionary = {}
var _group_popup: PopupMenu = null
var _chat_list_v: VBoxContainer = null
var _chat_scroll: ScrollContainer = null
var _chat_opts_flow: HFlowContainer = null
var _chips_wrap: Control = null
var _chat_status_lbl: Label = null
var _chat_input: LineEdit = null
var _drawer_panel: PanelContainer = null
var _drawer_open: bool = false
var _plus_panel_open: bool = true
var _free_chat_turn: int = 0
var _llm_chat_enabled: bool = true
var _held_npc_obj: Object = null
var _chat_thinking_nodes: Array = []
# 全部人物会话列表（左栏）与持久化状态缓存
var _chat_sidebar_open: bool = true
var _chat_sidebar_p: PanelContainer = null
var _chat_side_list_v: VBoxContainer = null
var _chat_search_edit: LineEdit = null
var _chat_filter_mode: String = "all"
var _sidebar_dirty: bool = false
var _sidebar_timer: float = 0.0
var _chat_info_cache: Dictionary = {}
var _side_f_all: Button = null
var _side_f_chat: Button = null
# 聊天复制与右键菜单状态
var _copy_menu: PopupMenu = null
var _copy_menu_bubble_text: String = ""
var _bub_press_pos: Vector2 = Vector2.ZERO
var _bub_press_target: Panel = null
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
	_init_chat_font()
	_load_reader_prefs()
	_warm_book_font.call_deferred()


# 启动后空闲时提前完成 FreeType 字库初始化与常用字号测量缓存，避免玩家第一次点开传记时承担首次加载开销
func _init_chat_font() -> void:
	var ff := FontFile.new()
	for path_s in ["C:/Windows/Fonts/msyh.ttc", "C:/Windows/Fonts/msyh.ttf"]:
		if FileAccess.file_exists(path_s) and ff.load_dynamic_font(path_s) == OK:
			ff.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
			_chat_font = ff
			return
	var cf := SystemFont.new()
	cf.font_names = PackedStringArray(["Microsoft YaHei", "PingFang SC", "Noto Sans CJK SC", "SimSun"])
	cf.multichannel_signed_distance_field = false
	cf.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	_chat_font = cf


func _cf() -> Font:
	return _chat_font if _chat_font != null else _font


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
	return (talk_panel != null and talk_panel.visible) or (meeting_panel != null and meeting_panel.visible) or (visit_panel != null and is_instance_valid(visit_panel) and visit_panel.visible)


func close_dialogs() -> void:
	if _bio_writing and _bio_http != null:
		_bio_http.cancel_request()
	_bio_writing = false
	if talk_panel != null:
		talk_panel.visible = false
	if meeting_panel != null:
		meeting_panel.visible = false
	if visit_panel != null and is_instance_valid(visit_panel):
		visit_panel.visible = false
	var rw_close: Node = _find_residence_world()
	if rw_close != null and rw_close.has_method("end_home_visits"):
		rw_close.call("end_home_visits")
	external_mode = false
	group_mode = false
	_group_id = ""
	if _group_popup != null and is_instance_valid(_group_popup):
		_group_popup.hide()
	_bio_view = false
	_bio_chapter_idx = 0
	_promise_mode = false
	if get_viewport() != null:
		get_viewport().gui_release_focus()
	_release_talk_hold()
	_chat_thinking_nodes.clear()
	if Society != null and Society.has_method("save_to_disk"):
		Society.save_to_disk()
	_chat_list_v = null
	_chat_scroll = null
	_chat_opts_flow = null
	_chips_wrap = null
	_chat_status_lbl = null
	_chat_input = null
	_drawer_panel = null
	_chat_sidebar_p = null
	_chat_side_list_v = null
	_chat_search_edit = null
	_side_f_all = null
	_side_f_chat = null
	if _copy_menu != null and is_instance_valid(_copy_menu):
		_copy_menu.hide()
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
	group_mode = false
	_group_id = ""
	_talk_feedback = ""
	_talk_trace = []
	_chat_key = "act:" + actor_id
	_release_talk_hold()
	_drawer_open = false
	_promise_mode = false
	if talk_panel == null:
		_build_talk_shell()
	talk_panel.visible = true
	if meeting_panel != null:
		meeting_panel.visible = false
	var m_open: Dictionary = Society.talk_menu(actor_id)
	_ensure_session_for_open(_chat_key, m_open)
	refresh_talk(m_open)
	var br_t: Node = get_tree().current_scene.get_node_or_null("SocietyBridge") if get_tree().current_scene != null else null
	if br_t != null and br_t.has_method("named_is_indoors") and bool(br_t.call("named_is_indoors", actor_id)):
		var home_a: String = _res_address_for_key(_chat_key)
		append_context_notice("对方此刻在自己家中（%s），你们通过电话/门铃聊了起来。" % (home_a if home_a != "" else "家中"))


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
	group_mode = false
	_group_id = ""
	_chat_key = "cit:" + str(index)
	_drawer_open = false
	_promise_mode = false
	if talk_panel == null:
		_build_talk_shell()
	talk_panel.visible = true
	if meeting_panel != null:
		meeting_panel.visible = false
	var m_ext: Dictionary = external_menu_cb.call(external_index) as Dictionary
	_ensure_session_for_open(_chat_key, m_ext)
	_acquire_talk_hold_for_citizen(index)
	refresh_talk(m_ext)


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
	if visit_panel != null and is_instance_valid(visit_panel):
		var vw2: float = minf(1080.0, vp_s.x - 80.0)
		var vh2: float = minf(900.0, vp_s.y - 80.0)
		visit_panel.offset_left = -vw2 * 0.5
		visit_panel.offset_right = vw2 * 0.5
		visit_panel.offset_top = -vh2 * 0.5
		visit_panel.offset_bottom = vh2 * 0.5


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
	_build_wechat_talk_layout(menu)


# ===========================================================================
# 微信式人物会话界面：头像+白/绿气泡+小尾巴、居中系统条、滚动历史、底部话题标签与输入栏、右侧档案抽屉
# ===========================================================================

func _wx_box(bg: Color, radius: int = 8, pad: int = 12, border_col: Color = Color(0, 0, 0, 0), bw: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border_col
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = pad
	sb.content_margin_bottom = pad
	return sb


func _wx_bar_box(bg: Color, line_col: Color, border_side: String) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = line_col
	sb.border_width_left = 1 if border_side == "left" else 0
	sb.border_width_right = 1 if border_side == "right" else 0
	sb.border_width_top = 1 if border_side == "top" else 0
	sb.border_width_bottom = 1 if border_side == "bottom" else 0
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	return sb


func _wx_lbl(text_s: String, fs: int, col: Color, wrap: bool = false) -> Label:
	var l := Label.new()
	l.text = text_s
	l.add_theme_font_override("font", _cf())
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", col)
	l.add_theme_constant_override("line_spacing", 8)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if wrap else TextServer.AUTOWRAP_OFF
	if not wrap:
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _wx_btn(text_s: String, cb: Callable, min_w: float = 110.0, min_h: float = 48.0, style_kind: String = "plain", fs: int = 20) -> Button:
	var b := Button.new()
	b.text = text_s
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.autowrap_mode = TextServer.AUTOWRAP_OFF
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.custom_minimum_size = Vector2(min_w, min_h)
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", _cf())
	b.add_theme_font_size_override("font_size", fs)
	b.add_theme_color_override("font_color", WX_TEXT)
	b.add_theme_color_override("font_hover_color", WX_TEXT)
	b.add_theme_color_override("font_pressed_color", WX_TEXT)
	b.add_theme_color_override("font_disabled_color", Color(0.66, 0.66, 0.66, 1.0))
	var bg_n: Color = Color(0.89, 0.94, 0.98, 1.0)
	var bg_h: Color = Color(0.83, 0.91, 0.98, 1.0)
	if style_kind == "white_chip":
		bg_n = Color(1, 1, 1, 1)
		bg_h = Color(0.91, 0.97, 1.0, 1)
		b.add_theme_color_override("font_color", WX_LINK)
		b.add_theme_color_override("font_hover_color", Color(0.14, 0.40, 0.68, 1.0))
	elif style_kind == "send":
		bg_n = ANIME_ACCENT
		bg_h = ANIME_ACCENT.darkened(0.06)
		b.add_theme_color_override("font_color", WX_TEXT)
		b.add_theme_color_override("font_hover_color", WX_TEXT)
		b.add_theme_color_override("font_pressed_color", WX_TEXT)
	elif style_kind == "accent_tint":
		bg_n = Color(0.86, 0.94, 1.0, 1.0)
		bg_h = Color(0.79, 0.90, 1.0, 1.0)
		b.add_theme_color_override("font_color", Color(0.14, 0.42, 0.70, 1.0))
		b.add_theme_color_override("font_hover_color", Color(0.10, 0.36, 0.64, 1.0))
	if style_kind == "plain":
		b.add_theme_color_override("font_color", WX_TEXT)
		b.add_theme_color_override("font_hover_color", Color(0.12, 0.36, 0.60, 1.0))
	b.add_theme_stylebox_override("normal", _wx_box(bg_n, 7, 12, Color(0.55, 0.78, 0.95, 0.35) if style_kind == "white_chip" else Color(0, 0, 0, 0), 1))
	b.add_theme_stylebox_override("hover", _wx_box(bg_h, 7, 12))
	b.add_theme_stylebox_override("pressed", _wx_box(bg_h.darkened(0.04), 7, 12))
	b.add_theme_stylebox_override("disabled", _wx_box(Color(0.91, 0.91, 0.91, 1.0), 7, 12))
	b.add_theme_stylebox_override("focus", _wx_box(Color(0, 0, 0, 0), 7, 0))
	b.pressed.connect(cb)
	return b


func _archive_obj() -> RefCounted:
	return Society.chat_archive if Society != null else null


func _archive_info_for_key(key_s: String) -> Dictionary:
	if _chat_info_cache.has(key_s) and _chat_info_cache[key_s] is Dictionary:
		return _chat_info_cache[key_s] as Dictionary
	if key_s.begins_with("group:"):
		var gdefs_a: Dictionary = GroupLogic.group_defs()
		var gid_a: String = key_s.substr(6)
		var gname_a: String = str((gdefs_a.get(gid_a, {}) as Dictionary).get("name", "邻里群"))
		return {"kind": "group", "ref_id": gid_a, "name": gname_a, "role_title": "群聊"}
	if key_s.begins_with("cit:"):
		return {"kind": "cit", "ref_id": int(key_s.substr(4)), "name": "", "role_title": ""}
	return {"kind": "act", "ref_id": key_s.trim_prefix("act:"), "name": "", "role_title": ""}


func _session_for_key(key_s: String) -> Array:
	var arch: RefCounted = _archive_obj()
	if arch != null:
		var arr: Array = arch.messages_for(key_s, _archive_info_for_key(key_s))
		_chat_sessions[key_s] = arr
		return arr
	if not _chat_sessions.has(key_s):
		_chat_sessions[key_s] = []
	return _chat_sessions[key_s] as Array


func _store_archive_item(key_s: String, item: Dictionary) -> int:
	var arch: RefCounted = _archive_obj()
	if arch != null:
		var ts_now: float = float(Time.get_unix_time_from_system())
		var hm: String = Time.get_time_string_from_system().substr(0, 5)
		var dropped: int = int(arch.append_msg(key_s, _archive_info_for_key(key_s), item, Society.day, hm, ts_now))
		_session_for_key(key_s)
		_sidebar_dirty = true
		return dropped
	var fallback_arr: Array = _session_for_key(key_s)
	var m2: Dictionary = item.duplicate()
	m2["day"] = Society.day
	m2["time"] = Time.get_time_string_from_system().substr(0, 5)
	m2["ts"] = float(Time.get_unix_time_from_system())
	fallback_arr.append(m2)
	return 0


func _ensure_session_for_open(key_s: String, menu: Dictionary) -> void:
	_chat_key = key_s
	var prof: Dictionary = menu.get("profile", {}) as Dictionary
	_chat_info_cache[key_s] = {
		"kind": "cit" if external_mode else "act",
		"ref_id": external_index if external_mode else _talk_actor_id,
		"name": str(prof.get("name", "人物")),
		"role_title": str(prof.get("role_title", "")),
	}
	var existed: bool = _session_for_key(key_s).size() > 0
	# 同一天反复关闭再打开同一个人聊天：像微信一样原样回到会话，不再重刷问候与分隔线；跨天才插新问候
	var same_day_opened: bool = existed and int(_last_greet_day_by_key.get(key_s, -99999)) == int(Society.day)
	if not same_day_opened:
		if not existed:
			_store_archive_item(key_s, {"kind": "sys", "text": "第 %d 天  ·  你们现在可以开始聊天了" % Society.day})
		else:
			_store_archive_item(key_s, {"kind": "sys", "text": "—— 第 %d 天 · 继续之前的聊天 ——" % Society.day})
		var g_pron: String = str(prof.get("pronoun", "他"))
		_store_archive_item(key_s, {"kind": "npc", "text": BioLibrary.pronoun_text(str(menu.get("greeting", "……")), g_pron)})
	_last_greet_day_by_key[key_s] = int(Society.day)


func _current_session() -> Array:
	return _session_for_key(_chat_key)


func _win_chat_w() -> float:
	var vw: float = get_viewport_rect().size.x
	var win_w: float = minf(TALK_W, vw - 36.0)
	return win_w - (316.0 if _chat_sidebar_open else 0.0) - (380.0 if _drawer_open else 0.0)


func _process(delta: float) -> void:
	if _sidebar_dirty and _chat_sidebar_open and talk_panel != null and talk_panel.visible and not _bio_view:
		_sidebar_timer += delta
		if _sidebar_timer >= 0.5:
			_sidebar_timer = 0.0
			_sidebar_dirty = false
			_rebuild_sidebar_rows()


# 纯 GDScript 按字形像素宽度断行：不依赖 TextParagraph/ICU 断词（编辑器与导出模板 100% 一致）
# 预切行后用显式 \n 拼接交给 Label，Label 绝不再二次折行；含避头点、数字量词粘连与英文单词成组
var _chat_cw_cache: Dictionary = {}

func _chat_char_w(cp: int, fs: int) -> float:
	var key_i: int = fs * 100000 + cp
	if _chat_cw_cache.has(key_i):
		return float(_chat_cw_cache[key_i])
	var w: float = _cf().get_string_size(String.chr(cp), HORIZONTAL_ALIGNMENT_LEFT, -1.0, fs).x
	_chat_cw_cache[key_i] = w
	return w


func _is_ascii_digit_cp(cp: int) -> bool:
	return cp >= 48 and cp <= 57


func _is_ascii_alnum_cp2(cp: int) -> bool:
	return (cp >= 48 and cp <= 57) or (cp >= 65 and cp <= 90) or (cp >= 97 and cp <= 122)


func _wx_can_break_after(prev_cp: int, next_cp: int) -> bool:
	# 避头点：右标点不可落行首
	if _kinshu_close_simple(next_cp):
		return false
	# 避尾点：左括号引号不可开出行尾
	if _kinshu_open_simple(prev_cp):
		return false
	# 英文单词/数字内部不断（token 化已处理，双保险）
	if _is_ascii_alnum_cp2(prev_cp) and _is_ascii_alnum_cp2(next_cp):
		return false
	# 数字与量词不拆：33岁、100块、2024年 不拆开
	if _is_ascii_digit_cp(prev_cp) and "岁年元月日块个次".contains(String.chr(next_cp)):
		return false
	return true


func _kinshu_close_simple(cp: int) -> bool:
	return "，。、；：？！）」』】》”’…％,.;:?!)]}%".contains(String.chr(cp))


func _kinshu_open_simple(cp: int) -> bool:
	return "（「『【《“‘([{".contains(String.chr(cp))


func _wx_layout_text(t: String, fs: int, ls: int, max_w: float) -> Dictionary:
	var raw_norm: String = t.replace("\r", "")
	var eff_w: float = maxf(40.0, max_w - 4.0)
	var lines: PackedStringArray = []
	for para_raw in raw_norm.split("\n"):
		var clean_t: String = str(para_raw).strip_edges()
		if clean_t == "":
			continue
		_wrap_para_lines(clean_t, fs, eff_w, lines)
	if lines.is_empty():
		lines.append(" ")
	return _finish_layout_pack(lines, fs, ls, max_w)


func _wrap_para_lines(clean_t: String, fs: int, eff_w: float, out_lines: PackedStringArray) -> void:
	var L: int = clean_t.length()
	var pos: int = 0
	var guard: int = 0
	while pos < L and guard < L + 8:
		guard += 1
		var j: int = pos
		var line_w: float = 0.0
		var last_ok: int = -1
		var last_fit_end: int = pos
		while j < L:
			var tok_end: int = j + 1
			if _is_ascii_alnum_cp2(clean_t.unicode_at(j)):
				while tok_end < L and _is_ascii_alnum_cp2(clean_t.unicode_at(tok_end)):
					tok_end += 1
			var tw: float = 0.0
			for u in range(j, tok_end):
				tw += _chat_char_w(clean_t.unicode_at(u), fs)
			if line_w + tw > eff_w and j > pos:
				break
			line_w += tw
			last_fit_end = tok_end
			if tok_end < L and _wx_can_break_after(clean_t.unicode_at(tok_end - 1), clean_t.unicode_at(tok_end)):
				last_ok = tok_end
			j = tok_end
		if j >= L:
			var tail_s: String = clean_t.substr(pos, L - pos).strip_edges()
			if tail_s != "":
				out_lines.append(tail_s)
			break
		var brk: int = last_ok if last_ok > pos else (last_fit_end if last_fit_end > pos else mini(L, pos + 1))
		var line_s: String = clean_t.substr(pos, brk - pos).strip_edges()
		pos = brk
		if line_s != "":
			out_lines.append(line_s)


func _finish_layout_pack(lines: PackedStringArray, fs: int, ls: int, max_w: float) -> Dictionary:
	var max_line_w: float = 1.0
	for ln in lines:
		max_line_w = maxf(max_line_w, _cf().get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fs).x)
	var inner_w: float = minf(max_w, ceilf(max_line_w + 5.0))
	var fh: float = _cf().get_height(fs)
	var n_lines: int = lines.size()
	var th: float = float(n_lines) * fh + float(maxi(0, n_lines - 1) * ls)
	return {"text": "\n".join(lines), "lines": n_lines, "w": inner_w, "h": th}


func _wx_avatar_panel(initial_s: String, bg_col: Color) -> PanelContainer:
	var av := PanelContainer.new()
	av.custom_minimum_size = Vector2(62, 62)
	av.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	av.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	av.add_theme_stylebox_override("panel", _wx_box(bg_col, 8, 4))
	av.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := _wx_lbl(initial_s, 28, Color(1, 1, 1, 1), false)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.size_flags_vertical = Control.SIZE_EXPAND_FILL
	av.add_child(l)
	return av


func _npc_avatar_color(name_s: String) -> Color:
	var palette: Array = [
		Color(0.42, 0.56, 0.62, 1), Color(0.71, 0.55, 0.40, 1), Color(0.49, 0.60, 0.43, 1),
		Color(0.60, 0.48, 0.55, 1), Color(0.37, 0.55, 0.48, 1), Color(0.55, 0.48, 0.42, 1),
		Color(0.43, 0.50, 0.64, 1), Color(0.66, 0.48, 0.42, 1),
	]
	return palette[posmod(name_s.hash(), palette.size())] as Color


func _make_chat_row(msg: Dictionary, prof: Dictionary, chat_inner_w: float, show_time: bool = false) -> Control:
	var kind_s: String = str(msg.get("kind", "npc"))
	var text_s: String = str(msg.get("text", ""))
	if kind_s == "sys":
		var wrap_h := HBoxContainer.new()
		wrap_h.alignment = BoxContainer.ALIGNMENT_CENTER
		wrap_h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var pill := PanelContainer.new()
		pill.add_theme_stylebox_override("panel", _wx_box(Color(0.84, 0.90, 0.96, 0.88), 6, 8))
		pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sl := _wx_lbl(text_s, 17, Color(0.40, 0.50, 0.62, 1.0), false)
		sl.custom_minimum_size = Vector2(min_w_for_label(text_s, 17) + 6.0, 0)
		pill.add_child(sl)
		wrap_h.add_child(pill)
		return wrap_h

	var is_me: bool = kind_s == "me"
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 12)

	# 气泡内容区宽度上限约聊天区的 54%，短句紧贴合宽，长句按预断行排版不二次折行
	var max_tw: float = clampf(chat_inner_w * 0.56, 240.0, 780.0)
	var fs: int = 23
	var ls: int = 9
	var lay: Dictionary = _wx_layout_text(text_s, fs, ls, max_tw)
	var bw: float = floor(float(lay["w"]) + 36.0)
	var bh: float = maxf(48.0, ceil(float(lay["h"]) + (40.0 if show_time else 26.0)))

	var bub := Panel.new()
	bub.custom_minimum_size = Vector2(bw, bh)
	bub.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	bub.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	bub.mouse_filter = Control.MOUSE_FILTER_PASS
	bub.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	bub.tooltip_text = "左键点击复制这句话 · 右键更多复制选项"
	bub.set_meta("wx_bubble", "me" if is_me else "npc")
	bub.set_meta("copy_text", text_s)
	bub.gui_input.connect(_on_bubble_gui_input.bind(bub, text_s))
	var bcol: Color = ANIME_ACCENT if is_me else Color(1, 1, 1, 1)
	bub.add_theme_stylebox_override("panel", _wx_box(bcol, 8, 0, Color(0, 0, 0, 0.05) if not is_me else Color(0, 0, 0, 0), 1))

	var bl := _wx_lbl(str(lay["text"]), fs, WX_TEXT, true)
	bl.position = Vector2(18, 12)
	bl.size = Vector2(float(lay["w"]), float(lay["h"]))
	bl.custom_minimum_size = Vector2(float(lay["w"]), float(lay["h"]))
	bl.set_meta("wx_expected_lines", int(lay["lines"]))
	bl.add_theme_constant_override("line_spacing", ls)
	bub.add_child(bl)
	if show_time and str(msg.get("time", "")) != "":
		var t_stamp := _wx_lbl(str(msg.get("time", "")), 13, Color(0.30, 0.44, 0.56, 0.78) if is_me else WX_SUB, false)
		t_stamp.position = Vector2(maxf(20.0, bw - 88.0), bh - 23.0)
		t_stamp.size = Vector2(74, 18)
		t_stamp.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		bub.add_child(t_stamp)

	# 气泡小尾巴（靠头像一侧）
	var tail := Polygon2D.new()
	tail.color = bcol
	if is_me:
		tail.polygon = PackedVector2Array([Vector2(-0.5, 13), Vector2(7, 20), Vector2(-0.5, 27)])
	else:
		tail.polygon = PackedVector2Array([Vector2(0.5, 13), Vector2(-7, 20), Vector2(0.5, 27)])

	var sender_name_s: String = str(msg.get("sender_name", ""))
	var is_group_npc: bool = kind_s == "npc" and (str(msg.get("sender", "")) != "" or sender_name_s != "")
	var name_s: String = sender_name_s if (is_group_npc and sender_name_s != "") else str(prof.get("name", "街坊"))
	var first_ch: String = name_s.substr(0, 1) if name_s.length() > 0 else "友"
	if is_me:
		var sp := Control.new()
		sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(sp)
		row.add_child(bub)
		row.add_child(_wx_avatar_panel("我", Color(0.33, 0.51, 0.66, 1.0)))
		bub.add_child(tail)
		tail.position = Vector2(bw, 0)
	else:
		row.add_child(_wx_avatar_panel(first_ch, _npc_avatar_color(name_s)))
		if is_group_npc:
			var gcol := VBoxContainer.new()
			gcol.add_theme_constant_override("separation", 4)
			gcol.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			gcol.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			gcol.add_child(_wx_lbl(name_s, 15, WX_SUB, false))
			gcol.add_child(bub)
			row.add_child(gcol)
		else:
			row.add_child(bub)
		var sp2 := Control.new()
		sp2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sp2.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(sp2)
		bub.add_child(tail)
		tail.position = Vector2(0, 0)
	return row


func min_w_for_label(text_s: String, fs: int) -> float:
	return _cf().get_string_size(text_s, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fs).x


func _build_wechat_talk_layout(menu: Dictionary) -> void:
	var prof: Dictionary = menu["profile"]
	# 外层窗口：微信桌面端浅灰窗框与柔和边框
	talk_panel.add_theme_stylebox_override("panel", _wx_box(WX_BAR_BG, 12, 0, Color(0.64, 0.80, 0.94, 0.98), 2))
	place_panels()

	var root_v := VBoxContainer.new()
	root_v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_v.add_theme_constant_override("separation", 0)
	root_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	talk_panel.add_child(root_v)

	# ---------- 顶栏（仿微信会话标题栏） ----------
	var top_bar := PanelContainer.new()
	top_bar.custom_minimum_size = Vector2(0, 74)
	top_bar.add_theme_stylebox_override("panel", _wx_bar_box(WX_BAR_BG, Color(0.83, 0.83, 0.83, 1.0), "bottom"))
	root_v.add_child(top_bar)
	var top_h := HBoxContainer.new()
	top_h.add_theme_constant_override("separation", 12)
	top_bar.add_child(top_h)

	var title_v := VBoxContainer.new()
	title_v.alignment = BoxContainer.ALIGNMENT_CENTER
	title_v.add_theme_constant_override("separation", 2)
	title_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var nm_txt_s: String = str(prof.get("name", "街坊"))
	var sub_s: String = "%s · %d 岁" % [str(prof.get("role_title", "")), int(prof.get("age", 30))]
	var sub_tip_s: String = ""
	if group_mode:
		var gdef_h: Dictionary = GroupLogic.group_defs().get(_group_id, {}) as Dictionary
		var gtitle_h: String = str(gdef_h.get("title", prof.get("name", "群聊")))
		var ms_h: Array[String] = GroupLogic.member_ids_of(_group_id, Society.actors)
		var nm_parts := PackedStringArray()
		for aid_h in ms_h:
			nm_parts.append(str((Society.actors[aid_h] as Dictionary).get("name", aid_h)))
		nm_txt_s = "%s（%d）" % [gtitle_h, ms_h.size() + 1]
		sub_s = "群聊 · " + "、".join(nm_parts) + " 和你"
		sub_tip_s = "群成员：" + "、".join(nm_parts) + "、你"
	var nm_l := _wx_lbl(nm_txt_s, 26, WX_TEXT, false)
	nm_l.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	title_v.add_child(nm_l)
	var sub_l := _wx_lbl(sub_s, 16, WX_SUB, false)
	sub_l.custom_minimum_size = Vector2(200, 0)
	sub_l.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	if sub_tip_s != "":
		sub_l.tooltip_text = sub_tip_s
		sub_l.mouse_filter = Control.MOUSE_FILTER_PASS
	title_v.add_child(sub_l)
	top_h.add_child(title_v)

	# 关系速览小胶囊
	var rel_pill := PanelContainer.new()
	rel_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rel_pill.add_theme_stylebox_override("panel", _wx_box(Color(0.86, 0.94, 1.0, 1.0), 14, 8))
	var rel_txt: String = "好感 %d · 信任 %d" % [int(prof.get("affinity", 0)), int(prof.get("trust", 0))]
	if external_mode:
		rel_txt = "好感 %d / 100" % int(clampf(float(prof.get("trust", 0)), 0.0, 100.0))
	if group_mode:
		rel_txt = "群聊讨论中"
	var rel_l := _wx_lbl(rel_txt, 17, Color(0.18, 0.48, 0.74, 1.0), false)
	rel_l.custom_minimum_size = Vector2(min_w_for_label(rel_txt, 17) + 10.0, 0)
	rel_pill.add_child(rel_l)
	top_h.add_child(rel_pill)

	top_h.add_child(_wx_btn("聊天列表", _toggle_chat_sidebar, 118, 46, "accent_tint" if _chat_sidebar_open else "plain", 19))
	if not group_mode:
		var gb := _wx_btn("群聊", _on_group_toolbar_clicked, 92, 46, "plain", 19)
		gb.tooltip_text = "拉大家进群一起聊，或打开已有的邻里群"
		top_h.add_child(gb)
	top_h.add_child(_wx_btn("复制记录", func() -> void: _copy_transcript_action(false, talk_panel), 118, 46, "plain", 19))
	if not group_mode:
		top_h.add_child(_wx_btn("档案", _toggle_profile_drawer, 96, 46, "accent_tint" if _drawer_open else "plain", 19))
		top_h.add_child(_wx_btn("长篇人物传记", func() -> void: _bio_view = true; _page_cache_key = ""; refresh_talk(_last_menu), 180, 46, "plain", 19))
	# 保留精确文案供测试与快捷键契约查找
	top_h.add_child(_wx_btn("关闭 (Esc)", close_dialogs, 168, 46, "plain", 19))

	# ---------- 中部：聊天消息滚动区 + 可选右侧档案抽屉 ----------
	var mid_h := HBoxContainer.new()
	mid_h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid_h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid_h.add_theme_constant_override("separation", 0)
	root_v.add_child(mid_h)

	_chat_sidebar_p = _build_chat_sidebar()
	_chat_sidebar_p.visible = _chat_sidebar_open
	mid_h.add_child(_chat_sidebar_p)

	var chat_bg := Panel.new()
	chat_bg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chat_bg.size_flags_vertical = Control.SIZE_EXPAND_FILL
	chat_bg.add_theme_stylebox_override("panel", _wx_box(WX_BG, 0, 0))
	mid_h.add_child(chat_bg)

	_chat_scroll = ScrollContainer.new()
	_chat_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_chat_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_chat_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	chat_bg.add_child(_chat_scroll)

	var chat_mc := MarginContainer.new()
	chat_mc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chat_mc.add_theme_constant_override("margin_left", 26)
	chat_mc.add_theme_constant_override("margin_right", 30)
	chat_mc.add_theme_constant_override("margin_top", 18)
	chat_mc.add_theme_constant_override("margin_bottom", 20)
	_chat_scroll.add_child(chat_mc)

	_chat_list_v = VBoxContainer.new()
	_chat_list_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_list_v.add_theme_constant_override("separation", 16)
	chat_mc.add_child(_chat_list_v)

	_drawer_panel = PanelContainer.new()
	_drawer_panel.custom_minimum_size = Vector2(380.0, 0)
	_drawer_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_drawer_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_drawer_panel.visible = _drawer_open
	_drawer_panel.add_theme_stylebox_override("panel", _wx_bar_box(WX_BAR_BG, Color(0.84, 0.84, 0.84, 1.0), "left"))
	mid_h.add_child(_drawer_panel)
	if _drawer_open:
		_populate_profile_drawer(prof)

	# 先按当前会话数组渲染历史气泡
	_render_all_chat_rows()

	# ---------- 底部：状态行 + 话题标签面板 + 输入栏 ----------
	var bot_bar := PanelContainer.new()
	var bot_sb: StyleBoxFlat = _wx_bar_box(WX_BAR_BG, Color(0.82, 0.82, 0.82, 1.0), "top")
	bot_sb.content_margin_top = 8
	bot_sb.content_margin_bottom = 12
	bot_bar.add_theme_stylebox_override("panel", bot_sb)
	root_v.add_child(bot_bar)

	var bot_v := VBoxContainer.new()
	bot_v.add_theme_constant_override("separation", 8)
	bot_bar.add_child(bot_v)

	var st_row := HBoxContainer.new()
	st_row.add_theme_constant_override("separation", 12)
	bot_v.add_child(st_row)
	_chat_status_lbl = _wx_lbl(_status_line_text(menu), 16, WX_SUB, false)
	_chat_status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	st_row.add_child(_chat_status_lbl)
	st_row.add_child(_wx_lbl("记录仅保留在本次游玩 · Enter 发送", 14, Color(0.68, 0.68, 0.68, 1), false))

	_chips_wrap = Control.new()
	_chips_wrap.custom_minimum_size = Vector2(0, 122.0)
	_chips_wrap.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_chips_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chips_wrap.visible = _plus_panel_open
	bot_v.add_child(_chips_wrap)
	var chips_sc := ScrollContainer.new()
	chips_sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	chips_sc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_chips_wrap.add_child(chips_sc)
	_chat_opts_flow = HFlowContainer.new()
	_chat_opts_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_opts_flow.add_theme_constant_override("h_separation", 10)
	_chat_opts_flow.add_theme_constant_override("v_separation", 8)
	chips_sc.add_child(_chat_opts_flow)
	_rebuild_chat_opts()

	var in_row := HBoxContainer.new()
	in_row.add_theme_constant_override("separation", 10)
	bot_v.add_child(in_row)
	var plus_b: Button = null
	plus_b = _wx_btn("收起话题" if _plus_panel_open else "话题列表", func() -> void:
		_plus_panel_open = not _plus_panel_open
		if _chips_wrap != null and is_instance_valid(_chips_wrap):
			_chips_wrap.visible = _plus_panel_open
		if plus_b != null and is_instance_valid(plus_b):
			plus_b.text = "收起话题" if _plus_panel_open else "话题列表"
	, 118, 52, "plain", 19)
	in_row.add_child(plus_b)

	_chat_input = LineEdit.new()
	_chat_input.placeholder_text = "在群里发消息，大家会一起接话（Enter 发送 · Esc 先退出输入）" if group_mode else "打字发消息（Enter 发送 · Esc 先退出输入）"
	_chat_input.custom_minimum_size = Vector2(0, 52)
	_chat_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_input.add_theme_font_override("font", _cf())
	_chat_input.add_theme_font_size_override("font_size", 21)
	_chat_input.add_theme_color_override("font_color", WX_TEXT)
	_chat_input.add_theme_color_override("font_placeholder_color", Color(0.66, 0.66, 0.66, 1))
	_apply_line_edit_caret_style(_chat_input, ANIME_ACCENT)
	_chat_input.text_submitted.connect(func(_t: String) -> void: _send_free_text())
	_chat_input.gui_input.connect(_on_chat_input_gui_input)
	in_row.add_child(_chat_input)

	in_row.add_child(_wx_btn("发送", _send_free_text, 116, 52, "send", 21))
	_scroll_chat_bottom.call_deferred()
	_grab_chat_focus_safe.call_deferred()


func _status_line_text(menu: Dictionary) -> String:
	if menu.has("footer_text"):
		return str(menu["footer_text"])
	var prof: Dictionary = menu.get("profile", {}) as Dictionary
	return "今日剩余精力 %d 点  ·  当前心情：%s" % [Society.action_points, str(prof.get("mood", "平和")).substr(0, 20)]


func _render_all_chat_rows() -> void:
	if _chat_list_v == null or not is_instance_valid(_chat_list_v):
		return
	for c in _chat_list_v.get_children():
		_chat_list_v.remove_child(c)
		c.queue_free()
	var prof: Dictionary = (_last_menu.get("profile", {}) as Dictionary)
	var inner_w: float = maxf(600.0, _win_chat_w() - 56.0)
	var arr_r: Array = _current_session()
	for idx_r in range(arr_r.size()):
		var md_r: Dictionary = arr_r[idx_r] as Dictionary
		var show_t: bool = false
		if str(md_r.get("kind", "")) != "sys" and str(md_r.get("time", "")) != "":
			if idx_r == 0:
				show_t = true
			else:
				var prev_m: Dictionary = arr_r[idx_r - 1] as Dictionary
				show_t = str(prev_m.get("day", "")) != str(md_r.get("day", "")) or str(prev_m.get("time", "")) != str(md_r.get("time", ""))
		_chat_list_v.add_child(_make_chat_row(md_r, prof, inner_w, show_t))
	_scroll_chat_bottom.call_deferred()


func _append_chat_msg(kind_s: String, text_s: String) -> void:
	var t_clean: String = text_s.strip_edges()
	if t_clean == "":
		return
	var sess: Array = _current_session()
	var prev_time: String = str((sess[sess.size() - 1] as Dictionary).get("time", "")) if not sess.is_empty() else ""
	var prev_day: int = int((sess[sess.size() - 1] as Dictionary).get("day", -1)) if not sess.is_empty() else -1
	var item: Dictionary = {"kind": kind_s, "text": t_clean}
	var dropped: int = _store_archive_item(_chat_key, item)
	if _chat_list_v != null and is_instance_valid(_chat_list_v):
		var prof: Dictionary = (_last_menu.get("profile", {}) as Dictionary)
		var inner_w: float = maxf(600.0, _win_chat_w() - 56.0)
		var stored_arr: Array = _current_session()
		var last_st: Dictionary = stored_arr[stored_arr.size() - 1] as Dictionary
		var show_t: bool = false
		if kind_s != "sys":
			show_t = (prev_time != str(last_st.get("time", ""))) or (prev_day != Society.day)
			show_t = show_t and str(last_st.get("time", "")) != ""
		_chat_list_v.add_child(_make_chat_row(last_st, prof, inner_w, show_t))
		for i in range(dropped):
			if _chat_list_v.get_child_count() > 0:
				var first_c: Node = _chat_list_v.get_child(0)
				_chat_list_v.remove_child(first_c)
				first_c.queue_free()
	_scroll_chat_bottom.call_deferred()


# ======================= 全部人物会话列表侧栏 =======================

func _toggle_chat_sidebar() -> void:
	_chat_sidebar_open = not _chat_sidebar_open
	if _chat_sidebar_p != null and is_instance_valid(_chat_sidebar_p):
		_chat_sidebar_p.visible = _chat_sidebar_open
	_render_all_chat_rows()


func _build_chat_sidebar() -> PanelContainer:
	var pnl := PanelContainer.new()
	pnl.custom_minimum_size = Vector2(316.0, 0)
	pnl.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	pnl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pnl.add_theme_stylebox_override("panel", _wx_bar_box(Color(0.955, 0.978, 0.996, 1.0), Color(0.82, 0.89, 0.95, 1.0), "right"))
	# 调整内边距让列表更紧凑
	var sb: StyleBoxFlat = _wx_bar_box(Color(0.955, 0.978, 0.996, 1.0), Color(0.82, 0.89, 0.95, 1.0), "right")
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	pnl.add_theme_stylebox_override("panel", sb)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	pnl.add_child(v)

	_chat_search_edit = LineEdit.new()
	_chat_search_edit.placeholder_text = "搜索名字或历史聊天内容…"
	_chat_search_edit.custom_minimum_size = Vector2(0, 40)
	_chat_search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_search_edit.add_theme_font_override("font", _cf())
	_chat_search_edit.add_theme_font_size_override("font_size", 17)
	_chat_search_edit.add_theme_color_override("font_color", WX_TEXT)
	_chat_search_edit.add_theme_color_override("font_placeholder_color", Color(0.64, 0.70, 0.76, 1))
	_apply_line_edit_caret_style(_chat_search_edit, ANIME_ACCENT)
	_chat_search_edit.text_changed.connect(func(_t: String) -> void: _rebuild_sidebar_rows())
	_chat_search_edit.gui_input.connect(_on_chat_input_gui_input)
	v.add_child(_chat_search_edit)

	var f_row := HBoxContainer.new()
	f_row.add_theme_constant_override("separation", 8)
	v.add_child(f_row)
	_side_f_all = _wx_btn("全部", func() -> void: _chat_filter_mode = "all"; _rebuild_sidebar_rows(), 90, 34, "accent_tint" if _chat_filter_mode == "all" else "plain", 17)
	_side_f_chat = _wx_btn("聊过天", func() -> void: _chat_filter_mode = "chatted"; _rebuild_sidebar_rows(), 96, 34, "accent_tint" if _chat_filter_mode == "chatted" else "plain", 17)
	f_row.add_child(_side_f_all)
	f_row.add_child(_side_f_chat)
	var cnt_lbl := _wx_lbl("  ·  聊过优先排序", 14, WX_SUB, false)
	cnt_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cnt_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	f_row.add_child(cnt_lbl)

	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(sc)
	_chat_side_list_v = VBoxContainer.new()
	_chat_side_list_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_side_list_v.add_theme_constant_override("separation", 3)
	sc.add_child(_chat_side_list_v)

	_rebuild_sidebar_rows()
	return pnl


func _npc_node_for_chat() -> Node:
	if external_menu_cb.is_valid():
		var o: Object = external_menu_cb.get_object()
		if o is Node and is_instance_valid(o):
			return o as Node
	var cs: Node = get_tree().current_scene
	if cs != null:
		return cs.get_node_or_null("NPCs")
	return null


func _roster_all_people() -> Array:
	var entries: Array = []
	var seen: Dictionary = {}
	var gdefs_r: Dictionary = GroupLogic.group_defs()
	for gid_r in gdefs_r.keys():
		var gd_r: Dictionary = gdefs_r[str(gid_r)] as Dictionary
		var gk_r: String = GroupLogic.group_key(str(gid_r))
		entries.append({"key": gk_r, "kind": "group", "ref_id": str(gid_r), "name": str(gd_r["name"]), "sub": "群聊 · 多人一起讨论"})
		seen[gk_r] = true
	for aid in (Society.actors as Dictionary).keys():
		var a: Dictionary = Society.actors[aid] as Dictionary
		var aid_s: String = str(aid)
		var k_act: String = "act:" + aid_s
		entries.append({"key": k_act, "kind": "act", "ref_id": aid_s, "name": str(a.get("name", aid_s)), "sub": str(a.get("role_title", "街坊"))})
		seen[k_act] = true
	var npc_n: Node = _npc_node_for_chat()
	if npc_n != null and npc_n.get("_humans") is Array:
		for h_it in (npc_n.get("_humans") as Array):
			var h: Dictionary = h_it as Dictionary
			if not h.has("id") or not h.has("bio_name"):
				continue
			var cid: int = int(h["id"])
			var k_cit: String = "cit:" + str(cid)
			if seen.has(k_cit):
				continue
			var role_s: String = "来往行旅"
			if str(h.get("role", "")) == "keeper":
				role_s = "店主"
			elif str(h.get("role", "")) == "visitor":
				role_s = "常住居民"
			entries.append({"key": k_cit, "kind": "cit", "ref_id": cid, "name": str(h["bio_name"]), "sub": role_s})
			seen[k_cit] = true
	# 归档里有但当前不在世界名单中的会话也保留在底部，历史绝不丢
	var arch: RefCounted = _archive_obj()
	if arch != null:
		for ck in (arch.conversations as Dictionary).keys():
			var k_s: String = str(ck)
			if seen.has(k_s):
				continue
			var rec: Dictionary = (arch.conv_record(k_s) as Dictionary)
			entries.append({"key": k_s, "kind": str(rec.get("kind", "cit")), "ref_id": rec.get("ref_id", 0), "name": str(rec.get("name", "旧识")), "sub": str(rec.get("role_title", "历史记录"))})
	return entries


func _matches_search(item_e: Dictionary, q_low: String) -> bool:
	if q_low == "":
		return true
	if str(item_e["name"]).to_lower().contains(q_low) or str(item_e["sub"]).to_lower().contains(q_low):
		return true
	# 搜索最近 30 条历史消息内容
	var arr: Array = _session_for_key(str(item_e["key"]))
	for i in range(maxi(0, arr.size() - 30), arr.size()):
		if str((arr[i] as Dictionary).get("text", "")).to_lower().contains(q_low):
			return true
	return false


func _refresh_side_filter_btns() -> void:
	for pair in [[_side_f_all, _chat_filter_mode == "all"], [_side_f_chat, _chat_filter_mode == "chatted"]]:
		var b: Button = (pair as Array)[0] as Button
		if b == null or not is_instance_valid(b):
			continue
		var active_b: bool = bool((pair as Array)[1])
		b.add_theme_stylebox_override("normal", _wx_box(Color(0.86, 0.94, 1.0, 1) if active_b else Color(0.89, 0.94, 0.98, 1), 7, 10))
		b.add_theme_color_override("font_color", Color(0.14, 0.42, 0.70, 1) if active_b else WX_TEXT)


func _rebuild_sidebar_rows() -> void:
	_refresh_side_filter_btns()
	if _chat_side_list_v == null or not is_instance_valid(_chat_side_list_v):
		return
	for c in _chat_side_list_v.get_children():
		_chat_side_list_v.remove_child(c)
		c.queue_free()
	_sidebar_dirty = false

	var arch: RefCounted = _archive_obj()
	var q_low: String = _chat_search_edit.text.strip_edges().to_lower() if (_chat_search_edit != null and is_instance_valid(_chat_search_edit)) else ""
	var enriched: Array = []
	for e_it in _roster_all_people():
		var ed: Dictionary = e_it as Dictionary
		var k_s: String = str(ed["key"])
		var rec: Dictionary = arch.conv_record(k_s) if arch != null else {}
		var chatted: bool = int(rec.get("total_msgs", 0)) > 0 or rec.has("last_ts") and float(rec.get("last_ts", 0.0)) > 0.0
		var time_lbl: String = "未聊过"
		var preview_s: String = str(ed["sub"]) + "  ·  还没聊过天"
		if chatted:
			var ld: int = int(rec.get("last_day", 1))
			var lt: String = str(rec.get("last_time", ""))
			time_lbl = "第%d天 %s" % [ld, lt] if lt != "" else "聊过"
			var msgs: Array = (rec.get("messages", []) as Array)
			for mi in range(msgs.size() - 1, -1, -1):
				var mm: Dictionary = msgs[mi] as Dictionary
				if str(mm.get("kind", "")) != "sys":
					var txt_p: String = str(mm.get("text", "")).replace("\n", " ")
					var who_p: String = ""
					if str(mm.get("kind", "")) == "me":
						who_p = "我："
					elif str(mm.get("sender_name", "")) != "":
						who_p = str(mm["sender_name"]) + "："
					preview_s = who_p + txt_p
					break
		if _chat_filter_mode == "chatted" and not chatted:
			continue
		if not _matches_search(ed, q_low):
			continue
		enriched.append({
			"key": k_s, "kind": ed["kind"], "ref_id": ed["ref_id"], "name": ed["name"],
			"chatted": chatted, "last_ts": float(rec.get("last_ts", 0.0)), "time_label": time_lbl, "preview": preview_s,
		})

	enriched.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ca: bool = bool(a["chatted"])
		var cb: bool = bool(b["chatted"])
		if ca != cb:
			return ca
		if ca:
			return float(a["last_ts"]) > float(b["last_ts"])
		return str(a["name"]) < str(b["name"])
	)

	for row_g in enriched:
		if str((row_g as Dictionary)["kind"]) == "group":
			_chat_side_list_v.add_child(_make_side_row(row_g as Dictionary))
	for row_d in enriched:
		if str((row_d as Dictionary)["kind"]) != "group":
			_chat_side_list_v.add_child(_make_side_row(row_d as Dictionary))


func _make_side_row(d: Dictionary) -> Button:
	var is_cur: bool = str(d["key"]) == _chat_key
	var b := Button.new()
	b.text = ""
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 70)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_stylebox_override("normal", _wx_box(Color(0.87, 0.94, 1.0, 1) if is_cur else Color(1, 1, 1, 0.72), 7, 0))
	b.add_theme_stylebox_override("hover", _wx_box(Color(0.90, 0.96, 1.0, 1.0), 7, 0))
	b.add_theme_stylebox_override("pressed", _wx_box(Color(0.83, 0.92, 1.0, 1.0), 7, 0))
	var key_s: String = str(d["key"])
	var kind_s: String = str(d["kind"])
	var ref_v: Variant = d["ref_id"]
	b.pressed.connect(func() -> void: _on_sidebar_pick(key_s, kind_s, ref_v))

	var name_s: String = str(d["name"])
	var av := PanelContainer.new()
	av.position = Vector2(9, 11)
	av.size = Vector2(46, 46)
	av.custom_minimum_size = Vector2(46, 46)
	av.add_theme_stylebox_override("panel", _wx_box(Color(0.44, 0.70, 0.92, 1.0) if kind_s == "group" else _npc_avatar_color(name_s), 8, 2))
	av.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var av_l := _wx_lbl("群" if kind_s == "group" else name_s.substr(0, 1), 21, Color(1, 1, 1, 1), false)
	av_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	av_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	av.add_child(av_l)
	b.add_child(av)

	var nm := _wx_lbl(name_s, 18, WX_TEXT, false)
	nm.position = Vector2(65, 7)
	nm.size = Vector2(122, 26)
	b.add_child(nm)

	var tl := _wx_lbl(str(d["time_label"]), 13, Color(0.22, 0.52, 0.72, 1.0) if bool(d["chatted"]) else Color(0.64, 0.68, 0.72, 1.0), false)
	tl.anchor_left = 1.0
	tl.anchor_right = 1.0
	tl.offset_left = -114
	tl.offset_right = -8
	tl.offset_top = 9
	tl.offset_bottom = 31
	tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	b.add_child(tl)

	var pv := _wx_lbl(str(d["preview"]), 14, WX_SUB, false)
	pv.anchor_left = 0.0
	pv.anchor_right = 1.0
	pv.offset_left = 65
	pv.offset_right = -8
	pv.offset_top = 37
	pv.offset_bottom = 63
	b.add_child(pv)
	return b


func _find_society_ui_host() -> Node:
	var cur: Node = get_parent()
	var steps: int = 0
	while cur != null and steps < 8:
		if cur.has_method("open_citizen") and cur.has_method("open_talk"):
			return cur
		cur = cur.get_parent()
		steps += 1
	return null


func _on_sidebar_pick(key_s: String, kind_s: String, ref_v: Variant) -> void:
	if key_s == _chat_key:
		return
	_chat_sidebar_open = true
	if kind_s == "group":
		open_group_chat(str(ref_v))
		var host_g: Node = _find_society_ui_host()
		if host_g != null and host_g.has_method("_sync_modal"):
			host_g.call("_sync_modal")
		return
	var host: Node = _find_society_ui_host()
	if host != null:
		if kind_s == "act":
			host.call("open_talk", str(ref_v))
		else:
			host.call("open_citizen", int(ref_v))
		return
	# 独立测试环境无宿主 UI 时的内部回退
	if kind_s == "act":
		open_talk(str(ref_v))
	elif external_menu_cb.is_valid() and external_action_cb.is_valid():
		open_external(int(ref_v), external_menu_cb, external_action_cb)





func _append_npc_reply(text_s: String) -> void:
	# 把回复按换行拆成 2~3 条连续气泡，像真人连发几条消息
	var chunks: Array = []
	for part in text_s.replace("\n\n", "\n").split("\n"):
		var ps: String = str(part).strip_edges()
		if ps != "":
			chunks.append(ps)
	if chunks.is_empty():
		return
	if chunks.size() <= 3:
		for c_it in chunks:
			_append_chat_msg("npc", str(c_it))
	else:
		for i in range(2):
			_append_chat_msg("npc", str(chunks[i]))
		_append_chat_msg("npc", "\n\n".join(PackedStringArray(chunks.slice(2))))


# 把游戏模板回复拆成「纯口语台词气泡 + 灰色小动作/影响提示条」，气泡里不再念第三人称旁白或带「」书名号
func _emit_game_action_reply(text_s: String, trace_arr: Array) -> void:
	var info: Dictionary = _split_speech_and_stage(text_s)
	var extras: Array = trace_arr.duplicate() if trace_arr is Array else []
	for ex in (info["extra_sys"] as Array):
		extras.append(ex)
	var speeches: Array = info["speech"] as Array
	if speeches.is_empty():
		_append_chat_msg("npc", str(info["fallback"]))
	else:
		var max_sp: int = mini(3, speeches.size())
		for i in range(max_sp):
			_append_chat_msg("npc", str(speeches[i]))
	# 小动作提示条（简短一条，放在台词后）+ 影响明细系统条
	var stage_s: String = str(info["stage"])
	if stage_s != "":
		_append_chat_msg("sys", stage_s)
	_append_trace_sys(extras)


func _split_speech_and_stage(text_s: String) -> Dictionary:
	var quotes: Array = []
	var cursor: int = 0
	while cursor < text_s.length():
		var qa: int = text_s.find("「", cursor)
		if qa < 0:
			break
		var qb: int = text_s.find("」", qa + 1)
		if qb < 0:
			break
		var q_inner: String = text_s.substr(qa + 1, qb - qa - 1).strip_edges().replace("\n", " ")
		if q_inner != "":
			quotes.append(q_inner)
		cursor = qb + 1

	# 括号内系统机制说明收进系统提示，不进台词
	var extra_sys: Array = []
	var cleaned_all: String = text_s
	var pcur: int = 0
	var pout: String = ""
	while pcur < cleaned_all.length():
		var pa: int = cleaned_all.find("（", pcur)
		if pa < 0:
			pout += cleaned_all.substr(pcur)
			break
		var pb: int = cleaned_all.find("）", pa + 1)
		if pb < 0:
			pout += cleaned_all.substr(pcur)
			break
		pout += cleaned_all.substr(pcur, pa - pcur)
		var pin: String = cleaned_all.substr(pa + 1, pb - pa - 1).strip_edges()
		if pin != "":
			var is_mech: bool = pin.contains("信任") or pin.contains("好感") or pin.contains("隐情") or pin.contains("压力") or pin.contains("立场") or pin.contains("精力") or pin.contains("记录")
			if is_mech:
				extra_sys.append(pin)
		pcur = pb + 1
	cleaned_all = pout.strip_edges()

	var stage_s: String = ""
	var cues: Array = ["叹了口气", "笑了笑", "点了点头", "摇了摇头", "摆了摆手", "看了看你", "压低声音", "沉默片刻", "愣了一下"]
	var found_cues: Array = []
	for c_w in cues:
		if cleaned_all.contains(c_w):
			found_cues.append(c_w)
		if found_cues.size() >= 2:
			break
	if not found_cues.is_empty():
		var pron: String = str((_last_menu.get("profile", {}) as Dictionary).get("pronoun", "他"))
		stage_s = "%s%s" % [pron, "，".join(PackedStringArray(found_cues))]

	var fallback_s: String = cleaned_all.replace("「", "").replace("」", "")
	# 清理常见的第三人称引导尾句（仅在没提出台词时兜底压缩）
	return {"speech": quotes, "stage": stage_s, "extra_sys": extra_sys, "fallback": fallback_s if fallback_s != "" else text_s}


# ---------------- 聊天复制与输入框光标编辑辅助 ----------------

func _wx_input_sb(border_col: Color, bw: int) -> StyleBoxFlat:
	var sb := _wx_box(Color(1, 1, 1, 1), 7, 0, border_col, bw)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


func _apply_line_edit_caret_style(le: LineEdit, focus_col: Color) -> void:
	if le == null:
		return
	# 默认主题的 caret_color 是浅色，在白底输入框上几乎隐形——必须显式改成深青蓝
	le.add_theme_color_override("caret_color", Color(0.05, 0.45, 0.85, 1.0))
	le.add_theme_constant_override("caret_width", 3)
	le.add_theme_color_override("selection_color", Color(0.24, 0.62, 0.96, 0.32))
	le.add_theme_color_override("font_selected_color", WX_TEXT)
	le.add_theme_color_override("font_color", WX_TEXT)
	le.caret_blink = true
	le.caret_blink_interval = 0.55
	le.editable = true
	le.context_menu_enabled = true
	le.shortcut_keys_enabled = true
	le.mouse_filter = Control.MOUSE_FILTER_STOP
	le.add_theme_stylebox_override("normal", _wx_input_sb(Color(0.80, 0.86, 0.92, 1.0), 1))
	le.add_theme_stylebox_override("focus", _wx_input_sb(focus_col, 2))


func _on_bubble_gui_input(event: InputEvent, bub: Panel, clean_text: String) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb: InputEventMouseButton = event as InputEventMouseButton
	if mb.button_index == MOUSE_BUTTON_LEFT:
		if mb.pressed:
			_bub_press_pos = mb.position
			_bub_press_target = bub
		else:
			if _bub_press_target == bub and _bub_press_pos.distance_to(mb.position) < 10.0:
				_copy_text_to_clipboard(clean_text, bub)
			_bub_press_target = null
	elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
		_show_copy_menu(bub, clean_text, mb.global_position)
		if bub != null and is_instance_valid(bub):
			bub.accept_event()


func _copy_text_to_clipboard(text_c: String, src_bub: Control = null) -> void:
	if text_c == "":
		return
	DisplayServer.clipboard_set(text_c)
	if src_bub != null and is_instance_valid(src_bub) and src_bub.is_inside_tree():
		# 气泡轻微闪烁反馈，用户明确知道已复制
		var tw: Tween = create_tween()
		tw.tween_property(src_bub, "modulate:a", 0.55, 0.08)
		tw.tween_property(src_bub, "modulate:a", 1.0, 0.18)
	_show_copy_hint("已复制到剪贴板")


func _show_copy_hint(msg_s: String) -> void:
	if talk_panel == null or not is_instance_valid(talk_panel) or not talk_panel.is_inside_tree():
		return
	var hint := PanelContainer.new()
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint.add_theme_stylebox_override("panel", _wx_box(Color(0.20, 0.32, 0.44, 0.95), 8, 12))
	var l := _wx_lbl(msg_s, 17, Color(1, 1, 1, 1), false)
	l.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	l.custom_minimum_size = Vector2(min_w_for_label(msg_s, 17) + 8.0, 22.0)
	hint.add_child(l)
	hint.position = Vector2(maxf(20.0, talk_panel.size.x - 280.0), 86.0)
	talk_panel.add_child(hint)
	hint.reset_size()
	var tw: Tween = create_tween()
	tw.tween_interval(0.75)
	tw.tween_property(hint, "modulate:a", 0.0, 0.35)
	tw.tween_callback(hint.queue_free)


func _ensure_copy_menu() -> PopupMenu:
	if _copy_menu != null and is_instance_valid(_copy_menu):
		return _copy_menu
	_copy_menu = PopupMenu.new()
	_copy_menu.name = "ChatCopyMenu"
	_copy_menu.add_theme_font_override("font", _cf())
	_copy_menu.add_theme_font_size_override("font_size", 20)
	_copy_menu.add_theme_color_override("font_color", WX_TEXT)
	_copy_menu.add_theme_stylebox_override("panel", _wx_box(Color(0.98, 0.995, 1.0, 1.0), 8, 10, Color(0.72, 0.84, 0.94, 1.0), 1))
	_copy_menu.add_item("复制这条消息", 1)
	_copy_menu.add_item("复制全部聊天记录（含系统提示）", 2)
	_copy_menu.add_item("只复制我俩的对话（不含系统提示）", 3)
	_copy_menu.id_pressed.connect(_on_copy_menu_id)
	add_child(_copy_menu)
	return _copy_menu


func _show_copy_menu(bub: Panel, clean_text: String, global_pos: Vector2) -> void:
	_copy_menu_bubble_text = clean_text
	var m: PopupMenu = _ensure_copy_menu()
	m.reset_size()
	m.position = Vector2i(int(global_pos.x), int(global_pos.y))
	m.popup()


func _on_copy_menu_id(id_v: int) -> void:
	if id_v == 1:
		_copy_text_to_clipboard(_copy_menu_bubble_text, talk_panel)
	elif id_v == 2:
		_copy_transcript_action(true, talk_panel)
	elif id_v == 3:
		_copy_transcript_action(false, talk_panel)


func _format_chat_transcript(include_sys: bool) -> String:
	var prof: Dictionary = (_last_menu.get("profile", {}) as Dictionary)
	var name_s: String = str(prof.get("name", "对方"))
	var lines := PackedStringArray()
	lines.append(("群聊「%s」的聊天记录（截至第 %d 天）" % [name_s, Society.day]) if group_mode else ("与 %s 的聊天记录（截至第 %d 天）" % [name_s, Society.day]))
	for m_it in _current_session():
		var md: Dictionary = m_it as Dictionary
		var kind_s: String = str(md.get("kind", ""))
		var txt_s: String = str(md.get("text", "")).strip_edges()
		if txt_s == "":
			continue
		var t_prefix: String = ""
		if str(md.get("time", "")) != "":
			t_prefix = "[%s] " % str(md["time"])
		if kind_s == "me":
			lines.append(t_prefix + "我：" + txt_s)
		elif kind_s == "npc":
			var who_n: String = str(md.get("sender_name", "")) if str(md.get("sender_name", "")) != "" else name_s
			lines.append(t_prefix + who_n + "：" + txt_s)
		elif include_sys:
			lines.append(t_prefix + "（" + txt_s + "）")
	return "\n".join(lines)


func _copy_transcript_action(include_sys: bool, src_ctrl: Control = null) -> void:
	var txt_all: String = _format_chat_transcript(include_sys)
	_copy_text_to_clipboard(txt_all, src_ctrl)


func _append_trace_sys(trace_arr: Array) -> void:
	if trace_arr.is_empty():
		return
	var parts := PackedStringArray()
	for t_it in trace_arr:
		var ts: String = str(t_it).strip_edges()
		if ts != "" and not ts.begins_with("右侧"):
			parts.append(ts)
	if parts.is_empty():
		return
	var joined: String = "  ·  ".join(parts)
	if joined.length() > 72:
		joined = joined.substr(0, 70) + "…"
	_append_chat_msg("sys", joined)


func _scroll_chat_bottom() -> void:
	if _chat_scroll == null or not is_instance_valid(_chat_scroll):
		return
	await get_tree().process_frame
	if not is_instance_valid(_chat_scroll):
		return
	await get_tree().process_frame
	if not is_instance_valid(_chat_scroll):
		return
	var vb: VScrollBar = _chat_scroll.get_v_scroll_bar()
	if vb != null:
		_chat_scroll.scroll_vertical = int(ceil(vb.max_value))


func _rebuild_chat_opts() -> void:
	if _chat_opts_flow == null or not is_instance_valid(_chat_opts_flow):
		return
	for c in _chat_opts_flow.get_children():
		_chat_opts_flow.remove_child(c)
		c.queue_free()

	if group_mode:
		var gdef_o: Dictionary = GroupLogic.group_defs().get(_group_id, {}) as Dictionary
		for q_it in ((gdef_o.get("quick", []) as Array)):
			var qd: Dictionary = q_it as Dictionary
			var qlbl: String = str(qd["label"])
			var qsay: String = str(qd["say"])
			var qbtn := _wx_btn(qlbl, func() -> void: _send_group_quick(qsay), _chip_width_for(qlbl), 46, "white_chip", 19)
			qbtn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			_chat_opts_flow.add_child(qbtn)
		if _chat_status_lbl != null and is_instance_valid(_chat_status_lbl):
			_chat_status_lbl.text = _status_line_text(_last_menu)
		return

	if _promise_mode:
		for po in Society.promise_offers(_talk_actor_id):
			var pd: Dictionary = po as Dictionary
			var pid_s: String = str(pd["id"])
			var lbl_s: String = str(pd.get("label", pd.get("text", "许下承诺")))
			var cb := _wx_btn(lbl_s, func() -> void: _on_promise_clicked(pid_s), _chip_width_for(lbl_s), 46, "white_chip", 19)
			cb.tooltip_text = str(pd.get("text", ""))
			cb.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			_chat_opts_flow.add_child(cb)
		var back_b := _wx_btn("← 返回日常话题", func() -> void:
			_promise_mode = false
			_rebuild_chat_opts()
		, 190, 46, "plain", 19)
		back_b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		_chat_opts_flow.add_child(back_b)
	else:
		for o_it in (_last_menu.get("options", []) as Array):
			var od: Dictionary = o_it as Dictionary
			var oid_s: String = str(od["id"])
			var lbl_s: String = str(od["label"])
			var disabled_b: bool = bool(od.get("disabled", false))
			var chip := _wx_btn(_clean_chip_label(lbl_s), func() -> void: _on_talk_opt_clicked(oid_s), _chip_width_for(lbl_s), 46, "white_chip", 19)
			chip.disabled = disabled_b
			chip.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			var tip_s: String = str(od.get("desc", ""))
			if disabled_b and str(od.get("disabled_reason", "")) != "":
				tip_s = str(od["disabled_reason"]) + (" · " + tip_s if tip_s != "" else "")
			chip.tooltip_text = tip_s
			_chat_opts_flow.add_child(chip)
	if _chat_status_lbl != null and is_instance_valid(_chat_status_lbl):
		_chat_status_lbl.text = _status_line_text(_last_menu)


func _clean_chip_label(raw_s: String) -> String:
	# 标签保留简短可读形式；过长括号说明放进悬停提示
	if raw_s.length() <= 24:
		return raw_s
	return raw_s.substr(0, 23) + "…"


func _chip_width_for(lbl_s: String) -> float:
	var short_s: String = _clean_chip_label(lbl_s)
	return clampf(min_w_for_label(short_s, 19) + 32.0, 140.0, 620.0)


func _spoken_for_option(oid_s: String, fallback_label: String) -> String:
	var known: Dictionary = {
		"listen": "最近过得咋样？有啥想念叨的跟我讲讲。",
		"private": "这儿人多嘴杂，咱找个清静地方说会儿话吧。",
		"story": "跟我说说你以前的事呗？我挺想听的。",
		"tea": "走，请你喝杯热茶，暖暖手。",
		"leverage": "有件事我想私下跟你商量，不给外人讲。",
		"expose": "这事儿我觉得还是当面说清楚比较好。",
	}
	if known.has(oid_s):
		return str(known[oid_s])
	return _clean_chip_label(fallback_label)


func _toggle_profile_drawer() -> void:
	_drawer_open = not _drawer_open
	if _drawer_panel != null and is_instance_valid(_drawer_panel):
		_drawer_panel.visible = _drawer_open
		if _drawer_open:
			_populate_profile_drawer(_last_menu.get("profile", {}) as Dictionary)
	# 抽屉开关改变聊天宽度，重排气泡行宽以匹配新版心
	_render_all_chat_rows()


func _wx_bar_row(label_s: String, val_01: float, val_text: String, col: Color) -> HBoxContainer:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	var l := _wx_lbl(label_s, 16, WX_SUB, false)
	l.custom_minimum_size = Vector2(78, 0)
	l.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	hb.add_child(l)
	var pb := ProgressBar.new()
	pb.max_value = 1.0
	pb.value = clampf(val_01, 0.0, 1.0)
	pb.show_percentage = false
	pb.custom_minimum_size = Vector2(0, 14)
	pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pb.add_theme_stylebox_override("fill", _wx_box(col, 6, 0))
	pb.add_theme_stylebox_override("background", _wx_box(Color(0.89, 0.89, 0.89, 1.0), 6, 0))
	hb.add_child(pb)
	var vt := _wx_lbl(val_text, 15, WX_TEXT, false)
	vt.custom_minimum_size = Vector2(46, 0)
	vt.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	vt.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	hb.add_child(vt)
	return hb


func _drawer_card(title_s: String, body_s: String) -> PanelContainer:
	var pnl := PanelContainer.new()
	pnl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pnl.add_theme_stylebox_override("panel", _wx_box(Color(1, 1, 1, 1), 8, 12, Color(0, 0, 0, 0.04), 1))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	pnl.add_child(v)
	v.add_child(_wx_lbl(title_s, 16, WX_SUB, false))
	if body_s != "":
		v.add_child(_wx_lbl(body_s, 18, WX_TEXT, true))
	return pnl


func _populate_profile_drawer(prof: Dictionary) -> void:
	if _drawer_panel == null or not is_instance_valid(_drawer_panel):
		return
	for c in _drawer_panel.get_children():
		_drawer_panel.remove_child(c)
		c.queue_free()
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_drawer_panel.add_child(sc)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 10)
	sc.add_child(v)

	v.add_child(_wx_lbl("聊天详情 · 他的近况", 20, WX_TEXT, false))
	var bars_card := PanelContainer.new()
	bars_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bars_card.add_theme_stylebox_override("panel", _wx_box(Color(1, 1, 1, 1), 8, 12, Color(0, 0, 0, 0.04), 1))
	var bv := VBoxContainer.new()
	bv.add_theme_constant_override("separation", 10)
	bars_card.add_child(bv)
	bv.add_child(_wx_lbl("当前状态：" + str(prof.get("mood", "")).substr(0, 28), 17, WX_TEXT, true))
	bv.add_child(_wx_bar_row("压力", float(prof.get("stress", 0)) / 100.0, "%d" % int(prof.get("stress", 0)), Color(0.88, 0.40, 0.34)))
	bv.add_child(_wx_bar_row("信任", float(prof.get("trust", 0)) / 100.0, "%d" % int(prof.get("trust", 0)), Color(0.32, 0.74, 0.44)))
	bv.add_child(_wx_bar_row("好感", (float(prof.get("affinity", 0)) + 100.0) / 200.0, "%d" % int(prof.get("affinity", 0)), Color(0.35, 0.62, 0.86)))
	if not external_mode:
		bv.add_child(_wx_lbl("议题立场：%d" % int(prof.get("stance", 0)), 16, WX_SUB, false))
	v.add_child(bars_card)

	v.add_child(_drawer_card("① 最操心的事", str(prof.get("care", ""))))
	v.add_child(_drawer_card("② 对你的印象", str(prof.get("impression", ""))))
	var h_addr_s: String = _res_address_for_key(_chat_key)
	if h_addr_s != "":
		v.add_child(_drawer_card("住所门牌 · 现在状态", h_addr_s + "\n现在：" + _res_status_for_key(_chat_key)))
		var go_home_b := _wx_btn("去他家门口看看（传送到单元门前）", _teleport_to_current_home, 0, 50, "accent_tint", 18)
		go_home_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_child(go_home_b)
	v.add_child(_drawer_card("人际与性格底色", str(prof.get("social", "")) + "\n" + str(prof.get("trait_hint", "")) + "\n底线：" + str(prof.get("bottom_line", ""))))

	var sec_lines := PackedStringArray()
	for st in (prof.get("secrets", []) as Array):
		sec_lines.append("已掌握：" + str(st))
	if sec_lines.is_empty():
		sec_lines.append(str(prof.get("secret_hint", "还没听到他的心里话")))
	v.add_child(_drawer_card("隐情底牌", "\n".join(sec_lines)))

	var m_notes: Array = (prof.get("micro_notes", []) as Array) if prof.get("micro_notes", []) is Array else []
	if m_notes.size() > 0:
		var last_n: Dictionary = m_notes[m_notes.size() - 1] as Dictionary
		v.add_child(_drawer_card("心境微记（" + str(prof.get("micro_posture", "")) + "）", "第%d天：%s" % [int(last_n.get("day", Society.day)), BioLibrary.pronoun_text(str(last_n.get("text", "")), str(prof.get("pronoun", "他")))]))

	var bio_b := _wx_btn("翻看他的长篇人物传记 →", func() -> void: _bio_view = true; _page_cache_key = ""; refresh_talk(_last_menu), 0, 50, "accent_tint", 19)
	bio_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(bio_b)


func _find_opt_label(oid_s: String) -> String:
	for o_it in (_last_menu.get("options", []) as Array):
		var od: Dictionary = o_it as Dictionary
		if str(od["id"]) == oid_s:
			return str(od["label"])
	return oid_s


func _on_promise_clicked(pid_s: String) -> void:
	var ptext: String = ""
	for po in Society.promise_offers(_talk_actor_id):
		var pd: Dictionary = po as Dictionary
		if str(pd.get("id", "")) == pid_s:
			ptext = str(pd.get("text", ""))
			break
	_append_chat_msg("me", ("我向你保证：" + ptext) if ptext != "" else "我向你郑重许下一个承诺。")
	var r: Dictionary = Society.make_promise_offer(_talk_actor_id, pid_s)
	_promise_mode = false
	_talk_feedback = str(r.get("text", ""))
	_talk_trace = []
	_last_menu = Society.talk_menu(_talk_actor_id)
	_emit_game_action_reply(_talk_feedback, [])
	_rebuild_chat_opts()


# ---------------- 住宅单元门拜访面板与家门口导航 ----------------

func _find_residence_world() -> Node:
	var cur: Node = get_parent()
	var steps: int = 0
	while cur != null and steps < 8:
		var direct: Node = cur.get_node_or_null("ResidenceWorld")
		if direct != null:
			return direct
		cur = cur.get_parent()
		steps += 1
	var cs: Node = get_tree().current_scene
	if cs != null:
		return cs.get_node_or_null("ResidenceWorld")
	return null


func _res_address_for_key(key_s: String) -> String:
	var rw: Node = _find_residence_world()
	if rw != null and rw.has_method("address_for_person"):
		return str(rw.call("address_for_person", key_s))
	return ""


func _res_status_for_key(key_s: String) -> String:
	var rw: Node = _find_residence_world()
	if rw != null and rw.has_method("person_status_text"):
		return str(rw.call("person_status_text", key_s))
	return ""


func _teleport_to_current_home() -> void:
	var rw: Node = _find_residence_world()
	if rw == null or _chat_key == "":
		return
	var u: Dictionary = rw.call("unit_for_person", _chat_key) as Dictionary
	if u.is_empty():
		return
	var b: Dictionary = (rw.get("registry") as RefCounted).buildings.get(str(u["building_id"]), {}) as Dictionary if rw.get("registry") != null else {}
	var out_d: Vector2 = (b.get("out_dir", Vector2(1, 0)) as Vector2) if not b.is_empty() else Vector2(1, 0)
	var dp: Vector2 = u["door_pos"] as Vector2
	# 站在门外约 3 米处面向单元门
	var npc_n: Node = _npc_node_for_chat()
	var stand2: Vector2 = dp + out_d * 1.8
	if npc_n != null and npc_n.has_method("_free_spot_near_local"):
		stand2 = npc_n.call("_free_spot_near_local", stand2, 2.5) as Vector2
	var din: Vector2 = u["door_in"] as Vector2
	close_dialogs()
	GameState.set_view(GameState.ViewMode.FP)
	GameState.set_inspector_open(false)
	var player_n: Node = null
	if get_tree().current_scene != null:
		player_n = get_tree().current_scene.get_node_or_null("Player")
	if player_n == null:
		var found_n: Array[Node] = get_tree().root.find_children("Player", "", true, false)
		for fn in found_n:
			if fn is Node3D and fn.has_method("teleport_to"):
				player_n = fn
				break
	if player_n != null and player_n.has_method("teleport_to"):
		player_n.call("teleport_to", Vector3(stand2.x, Config.GROUND_Y + 0.05, stand2.y), Vector3(din.x, Config.GROUND_Y + 1.35, din.y))
	_recapture_after_teleport.call_deferred()


func _recapture_after_teleport() -> void:
	if GameState.view_mode == GameState.ViewMode.FP and not GameState.society_modal_open and not GameState.inspector_open and not GameState.dialog_active:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func append_context_notice(text_s: String) -> void:
	_append_chat_msg("sys", text_s)


func open_residence_visit(building_id: String) -> void:
	var rw: Node = _find_residence_world()
	if rw == null or not rw.has_method("build_entrance_info"):
		return
	var info: Dictionary = rw.call("build_entrance_info", building_id) as Dictionary
	if info.is_empty():
		return
	_bio_view = false
	if talk_panel != null:
		talk_panel.visible = false
	if meeting_panel != null:
		meeting_panel.visible = false
	if visit_panel != null and is_instance_valid(visit_panel):
		remove_child(visit_panel)
		visit_panel.queue_free()
	visit_panel = PanelContainer.new()
	visit_panel.name = "ResidenceVisitPanel"
	visit_panel.anchor_left = 0.5
	visit_panel.anchor_right = 0.5
	visit_panel.anchor_top = 0.5
	visit_panel.anchor_bottom = 0.5
	visit_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	visit_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	visit_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	visit_panel.add_theme_stylebox_override("panel", _wx_box(Color(0.97, 0.985, 1.0, 1.0), 12, 20, Color(0.64, 0.80, 0.94, 1.0), 2))
	place_panels()
	add_child(visit_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	visit_panel.add_child(v)
	var top_h := HBoxContainer.new()
	top_h.add_theme_constant_override("separation", 12)
	v.add_child(top_h)
	var title_l := _wx_lbl("%s · 敲门拜访" % str(info["label"]), 28, WX_TEXT, false)
	title_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_h.add_child(title_l)
	top_h.add_child(_wx_btn("关闭 (Esc)", close_dialogs, 168, 48, "plain", 20))

	var n_units: int = (info["units"] as Array).size()
	v.add_child(_wx_lbl("本楼/本院共 %d 户登记住户 · 楼下门牌实时显示谁在家（上门拜访不瞬移人，住户会亲自开门应答）" % n_units, 17, WX_SUB, true))

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(_scroll_holder(scroll))
	(scroll.get_parent() as Control).size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var lv := VBoxContainer.new()
	lv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lv.add_theme_constant_override("separation", 10)
	scroll.add_child(lv)

	for u_it in (info["units"] as Array):
		var ud: Dictionary = u_it as Dictionary
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.add_theme_stylebox_override("panel", _wx_box(Color(1, 1, 1, 1), 9, 14, Color(0.80, 0.89, 0.96, 1.0), 1))
		lv.add_child(card)
		var ch := HBoxContainer.new()
		ch.add_theme_constant_override("separation", 14)
		card.add_child(ch)
		var code_l := _wx_lbl(str(ud["code"]), 24, Color(0.18, 0.45, 0.72, 1.0), false)
		code_l.custom_minimum_size = Vector2(120, 0)
		code_l.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		ch.add_child(code_l)
		var info_v := VBoxContainer.new()
		info_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info_v.add_theme_constant_override("separation", 3)
		ch.add_child(info_v)
		info_v.add_child(_wx_lbl("%s  ·  第 %d 楼" % [str(ud["names"]), int(ud["floor"])], 21, WX_TEXT, false))
		var status_s: String = "有人在家" if bool(ud["any_home"]) else "此刻无人在家"
		info_v.add_child(_wx_lbl(status_s, 16, Color(0.18, 0.58, 0.40, 1.0) if bool(ud["any_home"]) else WX_SUB, false))
		var unit_cpy: Dictionary = ud.duplicate()
		var info_cpy: Dictionary = info.duplicate()
		var act_b := _wx_btn("敲门拜访" if bool(ud["any_home"]) else "敲门看看", func() -> void: _on_visit_unit_knock(info_cpy, unit_cpy), 168, 54, "accent_tint" if bool(ud["any_home"]) else "plain", 20)
		act_b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		act_b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		ch.add_child(act_b)

	_visit_msg_lbl = _wx_lbl("提示：一楼住户听到敲门会开门迎客；楼上住户会通过门铃/屋内传话回应。", 16, WX_SUB, true)
	v.add_child(_visit_msg_lbl)
	visit_panel.visible = true
	place_panels()


func _on_visit_unit_knock(info: Dictionary, unit_row: Dictionary) -> void:
	if not bool(unit_row.get("any_home", false)):
		var tips := PackedStringArray()
		for r_it in (unit_row.get("residents", []) as Array):
			var rd: Dictionary = r_it as Dictionary
			var rw: Node = _find_residence_world()
			var st_txt: String = str(rw.call("person_status_text", str(rd["key"]))) if rw != null else "外出"
			tips.append("%s 现在%s" % [str(rd["name"]), st_txt if st_txt != "在家" else "不在家"])
		if _visit_msg_lbl != null and is_instance_valid(_visit_msg_lbl):
			_visit_msg_lbl.text = "你敲了敲 %s 的门，屋里没人应。%s。" % [str(unit_row["code"]), "；".join(tips)]
		return

	# 选一位在家的住户应答（多人同住时先由第一位在家的主人开门）
	var chosen: Dictionary = {}
	for r_it2 in (unit_row.get("residents", []) as Array):
		var rd2: Dictionary = r_it2 as Dictionary
		if bool(rd2.get("home", false)):
			chosen = rd2
			break
	if chosen.is_empty():
		return

	if visit_panel != null and is_instance_valid(visit_panel):
		visit_panel.visible = false
	var rw: Node = _find_residence_world()
	var door_came: bool = bool(rw.call("summon_home_guest", str(chosen["key"]), str(unit_row["unit_id"]))) if rw != null else false
	var kind_s: String = str(chosen["kind"])
	var ref_v: Variant = chosen["ref_id"]
	var host: Node = _find_society_ui_host()
	if kind_s == "cit":
		var cid_i: int = int(ref_v)
		if host != null:
			host.call("open_citizen", cid_i)
		else:
			var npc_o: Node = _npc_node_for_chat()
			if npc_o != null:
				open_external(cid_i, Callable(npc_o, "get_citizen_talk_menu"), Callable(npc_o, "citizen_talk_action"))
	else:
		var aid_s: String = str(ref_v)
		if host != null:
			host.call("open_talk", aid_s)
		else:
			open_talk(aid_s)
	if door_came:
		append_context_notice("你敲响了 %s 的门，%s 听到后出门给你开了门（聊完就回屋）。" % [str(unit_row["label"]), str(chosen["name"])])
	else:
		append_context_notice("你在单元门旁按了 %s 的门铃，%s 正在 %d 楼家中，隔着门和你聊了起来。" % [str(unit_row["code"]), str(chosen["name"]), int(unit_row["floor"])])


func _on_talk_opt_clicked(oid_s: String) -> void:
	if external_mode:
		if oid_s == "close_citizen":
			close_dialogs()
			return
		_append_chat_msg("me", _spoken_for_option(oid_s, _find_opt_label(oid_s)))
		var re: Dictionary = external_action_cb.call(external_index, oid_s) as Dictionary
		_talk_feedback = str(re.get("text", ""))
		_talk_trace = (re.get("trace", []) as Array).duplicate() if re.get("trace", []) is Array else []
		if bool(re.get("close_after", false)):
			close_dialogs()
			return
		var m_next: Dictionary = re["menu"] as Dictionary if re.get("menu", null) is Dictionary else (external_menu_cb.call(external_index) as Dictionary)
		_last_menu = m_next
		_emit_game_action_reply(_talk_feedback, _talk_trace)
		_rebuild_chat_opts()
		_refocus_input_later()
		return
	if oid_s == "promise_menu":
		_promise_mode = true
		_talk_feedback = ""
		_talk_trace = []
		_last_menu = Society.talk_menu(_talk_actor_id)
		_append_chat_msg("sys", "承诺会记入承诺账本：兑现赢得信任，食言失去人心")
		_rebuild_chat_opts()
		return
	_append_chat_msg("me", _spoken_for_option(oid_s, _find_opt_label(oid_s)))
	var r: Dictionary = Society.talk_action(_talk_actor_id, oid_s)
	_talk_feedback = str(r.get("text", ""))
	_talk_trace = (r.get("trace", []) as Array).duplicate() if r.get("trace", []) is Array else []
	_last_menu = Society.talk_menu(_talk_actor_id)
	_emit_game_action_reply(_talk_feedback, _talk_trace)
	_rebuild_chat_opts()
	_refocus_input_later()
	emit_signal("talk_action_chosen", _talk_actor_id, oid_s)


func _on_chat_input_gui_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var k: InputEventKey = event as InputEventKey
		if k.pressed and not k.echo and k.keycode == KEY_ESCAPE:
			get_viewport().gui_release_focus()
			get_viewport().set_input_as_handled()


# 玩家自由输入一条微信文字并发送：本地按人物小传口吻即时回复（无需联网/API Key）
func _grab_chat_focus_safe() -> void:
	if _chat_input != null and is_instance_valid(_chat_input) and _chat_input.is_inside_tree():
		_chat_input.grab_focus()


func _refocus_input_later() -> void:
	if _chat_input != null and is_instance_valid(_chat_input) and talk_panel != null and talk_panel.visible and not _bio_view:
		_grab_chat_focus_safe.call_deferred()


func _release_talk_hold() -> void:
	if _held_npc_obj != null and is_instance_valid(_held_npc_obj):
		if (_held_npc_obj as Object).has_method("clear_player_talk_hold"):
			(_held_npc_obj as Object).call("clear_player_talk_hold")
	_held_npc_obj = null


func _acquire_talk_hold_for_citizen(index: int) -> void:
	_release_talk_hold()
	if external_menu_cb.is_valid():
		var obj: Object = external_menu_cb.get_object()
		if obj != null and is_instance_valid(obj):
			if obj.has_method("ensure_citizen_visible_for_chat"):
				obj.call("ensure_citizen_visible_for_chat", index)
			if obj.has_method("set_player_talk_hold"):
				obj.call("set_player_talk_hold", index)
				_held_npc_obj = obj


func _chat_api_key() -> String:
	var k1: String = OS.get_environment("BIO_LLM_API_KEY").strip_edges()
	if k1 != "":
		return k1
	return OS.get_environment("KIMI_API_KEY").strip_edges()


# 玩家自由输入一条文字并发送：默认调用 K3.2 Flash 大模型按人设回答（显示「对方正在输入…」），失败回退本地小传匹配
func _send_free_text() -> void:
	if _chat_input == null or not is_instance_valid(_chat_input):
		return
	var txt_s: String = _chat_input.text.strip_edges()
	if txt_s == "":
		return
	_chat_input.text = ""
	_refocus_input_later()
	if group_mode:
		_send_group_text(_group_id, txt_s)
		return
	_append_chat_msg("me", txt_s)
	if GroupLogic.is_group_meet_intent(txt_s):
		var aid_cur: String = _talk_actor_id if _chat_key.begins_with("act:") else ""
		var gid_t: String = GroupLogic.resolve_group_for_actor(aid_cur)
		var opener_nm: String = str((_last_menu.get("profile", {}) as Dictionary).get("name", "街坊"))
		_append_chat_msg("npc", _make_group_invite_ack(opener_nm, gid_t))
		open_group_chat(gid_t, opener_nm, txt_s)
		return
	var req_key: String = _chat_key
	if _llm_chat_enabled and _chat_api_key() != "":
		_start_llm_chat_reply(req_key, txt_s)
	else:
		_append_chat_msg("npc", _make_local_fallback_reply(txt_s))


# ======================= 多人微信群聊 =======================

func _group_info(gid: String) -> Dictionary:
	var gdef: Dictionary = GroupLogic.group_defs().get(gid, {}) as Dictionary
	return {"kind": "group", "ref_id": gid, "name": str(gdef.get("name", "邻里群")), "role_title": "群聊"}


func _make_group_invite_ack(opener_nm: String, gid: String) -> String:
	var pool: Array = []
	if gid == "six_group":
		pool = [
			"行，我把六号楼那几位业主都拉进一个群里，有啥话咱群里敞开了说。",
			"成，我去群里喊一嗓子，省得你一家家敲门跑断腿。",
			"可以，拉群这个法子快。我把赵姨、老刘他们都叫上，你自己跟大家说。",
		]
	else:
		pool = [
			"成嘞，我把左邻右舍都拉进群，咱一块儿在群里说说。",
			"这主意好，一个群里说比挨个传话强，我去把大伙儿喊进来。",
		]
	return str(pool[posmod(Society.day + opener_nm.hash(), pool.size())])


func _on_group_toolbar_clicked() -> void:
	if _group_popup != null and is_instance_valid(_group_popup):
		_group_popup.queue_free()
	_group_popup = PopupMenu.new()
	_group_popup.add_theme_font_override("font", _cf())
	_group_popup.add_theme_font_size_override("font_size", 19)
	add_child(_group_popup)
	var defs: Dictionary = GroupLogic.group_defs()
	var order_g: Array = defs.keys()
	for i in range(order_g.size()):
		var gd: Dictionary = defs[str(order_g[i])] as Dictionary
		var label_g: String = "%s（%d 人）" % [str(gd["title"]), (gd["members"] as Array).size() + 1]
		_group_popup.add_item(label_g, i)
	_group_popup.id_pressed.connect(func(id_v: int) -> void:
		if id_v >= 0 and id_v < order_g.size():
			open_group_chat(str(order_g[id_v]))
	)
	_group_popup.popup(Rect2i(Vector2i(int(get_global_mouse_position().x), int(get_global_mouse_position().y)), Vector2i(380, 0)))


func open_group_chat(group_id: String, opener_name: String = "", auto_discuss_text: String = "") -> void:
	var defs: Dictionary = GroupLogic.group_defs()
	if not defs.has(group_id):
		return
	group_mode = true
	_group_id = group_id
	_talk_actor_id = ""
	external_mode = false
	_bio_view = false
	_promise_mode = false
	_drawer_open = false
	_plus_panel_open = true
	_talk_feedback = ""
	_talk_trace = []
	_release_talk_hold()
	if talk_panel == null:
		_build_talk_shell()
	talk_panel.visible = true
	if meeting_panel != null:
		meeting_panel.visible = false
	var gdef: Dictionary = defs[group_id] as Dictionary
	_last_menu = {
		"profile": {"name": str(gdef.get("title", gdef.get("name", "群聊"))), "role_title": "群聊", "mood": "热闹"},
		"options": [],
		"footer_text": "群聊 · 大家在群里自由接话，点谁的名谁优先回 · 记录随存档保留",
	}
	_ensure_group_session(group_id, opener_name)
	refresh_talk(_last_menu)
	GameState.society_modal_open = true
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	_scroll_chat_bottom.call_deferred()
	if auto_discuss_text.strip_edges() != "":
		_append_chat_msg("me", auto_discuss_text.strip_edges())
		_start_group_round(group_id, auto_discuss_text.strip_edges())


func _ensure_group_session(gid: String, opener_name: String) -> void:
	_chat_key = GroupLogic.group_key(gid)
	_chat_info_cache[_chat_key] = _group_info(gid)
	var sess: Array = _session_for_key(_chat_key)
	var gdef: Dictionary = GroupLogic.group_defs().get(gid, {}) as Dictionary
	var ms: Array[String] = GroupLogic.member_ids_of(gid, Society.actors)
	var nm_all := PackedStringArray()
	var nm_other := PackedStringArray()
	for aid in ms:
		var n_s: String = str((Society.actors[aid] as Dictionary).get("name", aid))
		nm_all.append(n_s)
		if n_s != opener_name:
			nm_other.append(n_s)
	if sess.is_empty():
		_store_archive_item(_chat_key, {"kind": "sys", "text": "第 %d 天 · 欢迎来到「%s」" % [Society.day, str(gdef.get("title", gdef.get("name", "群聊")))]})
		var invite_s: String = ""
		if opener_name != "":
			invite_s = "%s 邀请 %s 加入了群聊（共 %d 位街坊 + 你）" % [opener_name, "、".join(nm_other), ms.size()]
		else:
			invite_s = "你加入了群聊，群里有：%s（共 %d 位街坊 + 你）" % ["、".join(nm_all), ms.size()]
		_store_archive_item(_chat_key, {"kind": "sys", "text": invite_s})
	elif opener_name != "":
		_store_archive_item(_chat_key, {"kind": "sys", "text": "%s 把大家招呼到群里接着商量。" % opener_name})


func _send_group_quick(say_text: String) -> void:
	if _group_id == "" or say_text.strip_edges() == "":
		return
	_send_group_text(_group_id, say_text.strip_edges())
	_refocus_input_later()


func _send_group_text(gid: String, txt_s: String) -> void:
	var t: String = txt_s.strip_edges()
	if t == "" or gid == "":
		return
	_append_chat_msg("me", t)
	_start_group_round(gid, t)


func _remove_thinking_row(tr: Variant) -> void:
	if tr is Control and is_instance_valid(tr as Control):
		var tc: Control = tr as Control
		_chat_thinking_nodes.erase(tc)
		if tc.get_parent() != null:
			tc.get_parent().remove_child(tc)
		tc.queue_free()


func _start_group_round(gid: String, user_text: String) -> void:
	if bool(_group_busy.get(gid, false)):
		var prev_q: String = str(_group_queued.get(gid, ""))
		_group_queued[gid] = (prev_q + "；" + user_text) if prev_q != "" else user_text
		return
	_group_busy[gid] = true
	var gkey: String = GroupLogic.group_key(gid)
	var sess_all: Array = _session_for_key(gkey)
	var speakers: Array[String] = GroupLogic.pick_speakers(gid, user_text, Society.actors, Society.day * 31 + sess_all.size())
	var view_now: bool = group_mode and _chat_key == gkey and talk_panel != null and talk_panel.visible and not _bio_view and _chat_list_v != null and is_instance_valid(_chat_list_v)
	var think_row: Control = null
	if view_now:
		var sp_names := PackedStringArray()
		for s_a in speakers.slice(0, mini(2, speakers.size())):
			sp_names.append(str((Society.actors.get(str(s_a), {}) as Dictionary).get("name", "街坊")))
		var hint_s: String = ("、".join(sp_names) + " 正在打字…") if not sp_names.is_empty() else "群里正在打字…"
		think_row = _make_typing_indicator({"name": sp_names[0] if not sp_names.is_empty() else "群"}, hint_s)
		_chat_list_v.add_child(think_row)
		_chat_thinking_nodes.append(think_row)
		_scroll_chat_bottom.call_deferred()

	if _llm_chat_enabled and _chat_api_key() != "":
		var http := HTTPRequest.new()
		http.timeout = 60.0
		add_child(http)
		http.set_meta("group_id", gid)
		http.set_meta("speakers", speakers)
		http.set_meta("user_text", user_text)
		http.set_meta("think_ref", think_row)
		http.request_completed.connect(_on_group_llm_done.bind(http))
		var sys_p: String = _build_group_sys_prompt(gid, speakers)
		var user_p: String = _build_group_user_prompt(gid, user_text)
		var model_s: String = OS.get_environment("BIO_LLM_MODEL").strip_edges()
		if model_s == "":
			model_s = "k3.2-flash"
		var body_d: Dictionary = {
			"model": model_s,
			"messages": [{"role": "system", "content": sys_p}, {"role": "user", "content": user_p}],
			"max_tokens": 6144,
			"temperature": 1.0,
		}
		var err: int = http.request(
			"https://api.kimi.com/coding/v1/chat/completions",
			PackedStringArray(["Content-Type: application/json", "Authorization: Bearer " + _chat_api_key()]),
			HTTPClient.METHOD_POST, JSON.stringify(body_d))
		if err != OK:
			print("[GroupChatLLM] request start error err=%d" % err)
			_remove_thinking_row(think_row)
			http.queue_free()
			_deliver_group_items_async(gid, GroupLogic.make_offline_replies(gid, user_text, speakers, Society.actors, _group_offline_ctx(gid)), null)
	else:
		_deliver_group_items_async(gid, GroupLogic.make_offline_replies(gid, user_text, speakers, Society.actors, _group_offline_ctx(gid)), think_row)


func _group_offline_ctx(gid: String, extra_texts: Array = []) -> Dictionary:
	var codes: Dictionary = {}
	var rw: Node = _find_residence_world()
	var ms: Array[String] = GroupLogic.member_ids_of(gid, Society.actors)
	if rw != null and rw.has_method("unit_for_person"):
		for aid_c in ms:
			var uu: Dictionary = rw.call("unit_for_person", "act:" + aid_c) as Dictionary
			if not uu.is_empty():
				codes[aid_c] = str(uu.get("code", ""))
	var r_texts: Array = []
	var sess: Array = _session_for_key(GroupLogic.group_key(gid))
	for i in range(maxi(0, sess.size() - 24), sess.size()):
		var md: Dictionary = sess[i] as Dictionary
		if str(md.get("kind", "")) == "npc":
			r_texts.append(str(md.get("text", "")))
	for et in extra_texts:
		r_texts.append(str(et))
	return {"unit_codes": codes, "recent_texts": r_texts, "flags": Society.flags}


func _group_flags_summary() -> String:
	return "区级25万补贴申报【%s】、第三方隔音采光报告【%s】、低层分摊优化【%s】、公示明白纸【%s】" % [
		("已办好" if bool(Society.flags.get("eg_subsidy_secured", false)) else "未办"),
		("已出报告" if bool(Society.flags.get("eg_acoustic_done", false)) else "未做"),
		("已调整" if bool(Society.flags.get("eg_share_tuned", false)) else "未调"),
		("已公示" if bool(Society.flags.get("eg_legal_posted", false)) else "未公示"),
	]


func _build_group_sys_prompt(gid: String, speakers: Array) -> String:
	var gdef: Dictionary = GroupLogic.group_defs().get(gid, {}) as Dictionary
	var ms: Array[String] = GroupLogic.member_ids_of(gid, Society.actors)
	var p_lines := PackedStringArray()
	for aid in ms:
		var bio: Dictionary = BioLibrary.base_bio_for_key("named:" + aid)
		var b2: Dictionary = bio.duplicate()
		b2["speech_style"] = _strip_catchphrase_examples(str(bio.get("speech_style", "")))
		p_lines.append(GroupLogic.build_persona_line(aid, Society.actors, b2))
	var sp_txt := PackedStringArray()
	for s_it in speakers:
		var aid_s: String = str(s_it)
		sp_txt.append("%s(%s)" % [str((Society.actors.get(aid_s, {}) as Dictionary).get("name", aid_s)), aid_s])
	var scene_facts_s: String = "这是一个邻里闲聊群，大家聊镇上的日常、生意、邻里关系和最近的新鲜事，各人站在各自身份说话。"
	if str(gdef.get("scene", "")) == "elevator":
		scene_facts_s = "这是六号楼邻里群，群里都是六号楼业主。硬事实：六号楼是 6 层老楼，登记 8 户（101李叔、102赵姨、201小陈、301刘老师、401王医生、402孙姐、501张奶奶、601小周），不是 12 户；表决按民法典双口径（面积与人数双 2/3 参与，参与者中双 3/4 同意，8 户人头粗算至少 6 户参与、其中至少 5 户同意）。镇上实事进度（实事与口头承诺分开）：" + _group_flags_summary() + "。已办好的实事就是真办好了，不用再嚷嚷着要报告原件；只嘴上答应而实事没办的，可以口语点一句『镇上办下来我去公示栏看』，点到为止。"

	return (
		"你在写一个非常真实的微信群「%s」的聊天片段。玩家是咱们镇管事的主任（在群里就是你的一个群友），群里有下面这些人，每人性格、利益、顾虑、语气都不同。\n"
		+ "【群成员人设与当下立场】\n%s\n"
		+ "【群与镇上的硬事实】%s\n"
		+ "【本轮群聊规则（严格遵守）】\n"
		+ "1. 你要写出好几个人你一言我一语、互相接话的微信群质感：有人直接回答玩家，有人接/呛上一个人的话头，有人插一句家常吐槽或小幽默。不要每个人都只对着玩家表决心。\n"
		+ "2. 优先让本轮候选发言成员开口：%s（aid 为括号里英文 id）。从中选 2～3 人自然先后发言（玩家点名谁就必须让谁说话）；不要替玩家写话。\n"
		+ "3. 每人只写 1～2 句口语短话，15～55 字最理想，最多不超 70 字；微信随手打字的感觉，可以有语气词和小情绪，但别句句喊苦喊口号、别排比三连词，少用 emoji。\n"
		+ "4. 严禁复读：同一轮里几个人不许说同一层意思，也不许把玩家已经回应过的条件没完没了再要一遍，更不许一字不差照搬自己前面发过的句子；对玩家的让步要接得住、会领情或嘴硬心软。\n"
		+ "5. 禁公文腔：不写『第一/第二/关于这个问题/综上所述/协议文号/官网链接』，不编造文件文号网址。不同人站位不同，反对的、摇摆的、支持的都可以真实表达，但语气像邻居聊天不像开批斗会。\n"
		+ "6. 玩家常往群里粘贴资料、规范原文、费用表，或引用群里某人刚发过的原话。他是在分享依据或核对发言：直接看懂里面的意思回应内容本身，绝对禁止说『文件没收到/没刷到附件/发错群了吧/链接打不开』这类收发室的话。玩家引用别人原话并追问时，先根据引用句内容分辨是谁说的，别把别人的话安到玩家或你自己头上。\n"
		+ "7. 玩家发来大段数字或表格时，别复述整张表，只挑跟你利益最相关的那一两个数发表一句看法（嫌贵、认可、指出不对）。\n"
		+ "8. 只输出严格 JSON 数组（字符串内换行写成 \\n 不要直接换行），不要 markdown 代码块、不要任何解释文字。格式样例（只参考格式，人物与文字按本轮实际写）：[{\"aid\":\"%s\",\"text\":\"……\"}]。"
	) % [str(gdef.get("title", gdef.get("name", "邻里群"))), "\n".join(p_lines), scene_facts_s, "、".join(sp_txt), (str(speakers[0]) if not speakers.is_empty() else ms[0])]


func _build_group_user_prompt(gid: String, user_text: String) -> String:
	var gkey: String = GroupLogic.group_key(gid)
	var arr_all: Array = _session_for_key(gkey)
	var non_sys: Array = []
	for m_it in arr_all:
		var md: Dictionary = m_it as Dictionary
		if str(md.get("kind", "")) != "sys":
			non_sys.append(md)
	if not non_sys.is_empty() and str((non_sys[non_sys.size() - 1] as Dictionary).get("kind", "")) == "me":
		non_sys.remove_at(non_sys.size() - 1)
	var h_lines := PackedStringArray()
	# 历史每条截断到 108 字，避免玩家一次粘贴几千字资料后在随后十轮里反复全量携带拖慢/撑大上下文
	for h_m in non_sys.slice(maxi(0, non_sys.size() - 10), non_sys.size()):
		var hm_d: Dictionary = h_m as Dictionary
		var raw_h: String = str(hm_d.get("text", "")).replace("\n", " ")
		if raw_h.length() > 108:
			raw_h = raw_h.substr(0, 106) + "…"
		if str(hm_d.get("kind", "")) == "me":
			h_lines.append("主任（玩家）：" + raw_h)
		else:
			var who_h: String = str(hm_d.get("sender_name", ""))
			if who_h == "":
				who_h = str((Society.actors.get(str(hm_d.get("sender", "")), {}) as Dictionary).get("name", "街坊"))
			h_lines.append(who_h + "：" + raw_h)
	var hist_txt: String = "\n".join(h_lines) if not h_lines.is_empty() else "（这是本群刚开始讨论的新话题）"
	var cur_txt: String = user_text
	if cur_txt.length() > 2000:
		cur_txt = cur_txt.substr(0, 1980) + "（后文略）"
	return "【群里最近的聊天记录】\n%s\n\n【主任刚在群里发的最新消息】\n%s\n\n请接着写 2～3 位群成员的回复，只输出 JSON 数组。" % [hist_txt, cur_txt]


func _clean_group_line(raw_t: String, aid: String, gid: String) -> String:
	var sname: String = str((Society.actors.get(aid, {}) as Dictionary).get("name", ""))
	var s: String = raw_t.replace("**", "").replace("\r", "").replace("\n", "").strip_edges().trim_prefix("`").trim_suffix("`")
	if sname != "":
		if s.begins_with(sname + "："):
			s = s.substr(sname.length() + 1).strip_edges()
		elif s.begins_with(sname + ":"):
			s = s.substr(sname.length() + 1).strip_edges()
	s = _polish_npc_chat_text(s, GroupLogic.group_key(gid))
	# 群聊里每人压到最多 2 个完整句、80 字以内，避免一轮刷屏
	var out_s: String = ""
	var scnt: int = 0
	for i in range(s.length()):
		var ch: String = s.substr(i, 1)
		out_s += ch
		if ch in ["。", "！", "？", "!", "?"]:
			scnt += 1
			if scnt >= 2:
				break
	out_s = out_s.strip_edges()
	if out_s.length() > 80:
		out_s = out_s.substr(0, 76).trim_suffix("，").trim_suffix("、") + "。"
	return out_s


# 修复模型 JSON 中常见的字面换行/制表符和尾随逗号（纯函数，便于自测）
func _repair_json_text(raw_j: String) -> String:
	var out_s := ""
	var in_str: bool = false
	var esc: bool = false
	for i in range(raw_j.length()):
		var ch: String = raw_j.substr(i, 1)
		if in_str:
			if esc:
				out_s += ch
				esc = false
			elif ch == "\\":
				out_s += ch
				esc = true
			elif ch == "\"":
				out_s += ch
				in_str = false
			elif ch == "\n":
				out_s += "\\n"
			elif ch == "\r":
				continue
			elif ch == "\t":
				out_s += "\\t"
			else:
				out_s += ch
		else:
			if ch == "\"":
				in_str = true
			out_s += ch
	var re := RegEx.new()
	if re.compile(",\\s*([\\]}])") == OK:
		out_s = re.sub(out_s, "$1", true)
	return out_s


# 容错提取群回复 JSON 条目：先整体解析修复后的数组；失败（如 token 截断尾部缺括号）则按括号深度抢救已闭合的完整对象
func _extract_group_items_from_json(raw_s: String) -> Array:
	var clean_s: String = raw_s.replace("```json", "").replace("```", "").replace("**", "")
	var lpos: int = clean_s.find("[")
	var scan_s: String = clean_s.substr(lpos) if lpos >= 0 else clean_s
	var rpos: int = scan_s.rfind("]")
	if rpos > 0:
		var slice_full: String = scan_s.substr(0, rpos + 1)
		var p_full: Variant = JSON.parse_string(_repair_json_text(slice_full))
		if p_full is Array:
			return p_full as Array

	var salvaged: Array = []
	var depth: int = 0
	var start_i: int = -1
	var in_s: bool = false
	var esc_s: bool = false
	for i in range(scan_s.length()):
		var ch: String = scan_s.substr(i, 1)
		if in_s:
			if esc_s:
				esc_s = false
			elif ch == "\\":
				esc_s = true
			elif ch == "\"":
				in_s = false
			continue
		if ch == "\"":
			in_s = true
		elif ch == "{":
			if depth == 0:
				start_i = i
			depth += 1
		elif ch == "}":
			if depth > 0:
				depth -= 1
			if depth == 0 and start_i >= 0:
				var obj_str: String = scan_s.substr(start_i, i - start_i + 1)
				var od: Variant = JSON.parse_string(_repair_json_text(obj_str))
				if od is Dictionary:
					salvaged.append(od as Dictionary)
				start_i = -1
	return salvaged


func _on_group_llm_done(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray, http: HTTPRequest) -> void:
	var gid: String = str(http.get_meta("group_id", ""))
	var speakers: Array = http.get_meta("speakers", []) as Array
	var user_text: String = str(http.get_meta("user_text", ""))
	var think_row: Variant = http.get_meta("think_ref", null)
	_remove_thinking_row(think_row)
	http.queue_free()

	var items: Array = []
	var finish_r: String = ""
	if result == HTTPRequest.RESULT_SUCCESS and response_code == 200 and gid != "":
		var d: Variant = JSON.parse_string(body.get_string_from_utf8())
		if d is Dictionary:
			var ch_v: Variant = (d as Dictionary).get("choices", [])
			if ch_v is Array and (ch_v as Array).size() > 0 and (ch_v as Array)[0] is Dictionary:
				var c0: Dictionary = (ch_v as Array)[0] as Dictionary
				finish_r = str(c0.get("finish_reason", ""))
				var m_v: Variant = c0.get("message", {})
				if m_v is Dictionary:
					var raw_arr: Array = _extract_group_items_from_json(str((m_v as Dictionary).get("content", "")))
					var valid_ms: Array[String] = GroupLogic.member_ids_of(gid, Society.actors)
					var used_aids: Dictionary = {}
					for it_v in raw_arr:
						if items.size() >= 3:
							break
						if not (it_v is Dictionary):
							continue
						var id_d: Dictionary = it_v as Dictionary
						var aid_v: String = str(id_d.get("aid", ""))
						if not valid_ms.has(aid_v) or used_aids.has(aid_v):
							continue
						var clean_t: String = _clean_group_line(str(id_d.get("text", "")), aid_v, gid)
						if clean_t == "":
							continue
						used_aids[aid_v] = true
						items.append({"aid": aid_v, "text": clean_t})

	var llm_kept: int = items.size()
	if items.size() < 2 and gid != "":
		var llm_txt_list: Array = []
		for ex_i in items:
			llm_txt_list.append(str((ex_i as Dictionary).get("text", "")))
		var fill_speakers: Array = []
		for sp_v in speakers:
			var sa: String = str(sp_v)
			var has_sa: bool = false
			for ex2 in items:
				if str((ex2 as Dictionary).get("aid", "")) == sa:
					has_sa = true
					break
			if not has_sa:
				fill_speakers.append(sa)
		for extra_m in GroupLogic.member_ids_of(gid, Society.actors):
			if fill_speakers.size() >= 4:
				break
			var has_em: bool = false
			for ex3 in items:
				if str((ex3 as Dictionary).get("aid", "")) == extra_m:
					has_em = true
					break
			if not has_em and not fill_speakers.has(extra_m):
				fill_speakers.append(extra_m)
		var off_items: Array = GroupLogic.make_offline_replies(gid, user_text, fill_speakers, Society.actors, _group_offline_ctx(gid, llm_txt_list))
		for o_it in off_items:
			if items.size() >= maxi(2, llm_kept):
				break
			items.append(o_it)
	if items.is_empty() and gid != "":
		items = GroupLogic.make_offline_replies(gid, user_text, speakers, Society.actors, _group_offline_ctx(gid))
	if llm_kept < 2:
		# 记录真实掉兜底原因到控制台/运行日志（不写 WARNING 以免污染测试告警统计）
		print("[GroupChatLLM] fallback result=%d code=%d finish=%s llm_items=%d final=%d" % [result, response_code, finish_r, llm_kept, items.size()])
	_deliver_group_items_async(gid, items, null)


func _deliver_group_items_async(gid: String, items: Array, think_row: Variant) -> void:
	if items.is_empty():
		_remove_thinking_row(think_row)
		_finish_group_busy(gid)
		return
	if is_inside_tree():
		await get_tree().create_timer(0.35).timeout
	_remove_thinking_row(think_row)
	for i in range(items.size()):
		if not is_inside_tree():
			break
		if i > 0:
			await get_tree().create_timer(0.75).timeout
		if not is_inside_tree():
			break
		_apply_group_reply_items(gid, [items[i]])
	_finish_group_busy(gid)


func _finish_group_busy(gid: String) -> void:
	_group_busy[gid] = false
	var qtxt: String = str(_group_queued.get(gid, ""))
	_group_queued.erase(gid)
	if qtxt.strip_edges() != "" and is_inside_tree():
		_start_group_round(gid, qtxt.strip_edges())


# 同步把一批群成员回复写入群会话档案；若当前正看着这个群，逐条贴上屏（与单聊不串话）
func _apply_group_reply_items(gid: String, items: Array) -> void:
	var gkey: String = GroupLogic.group_key(gid)
	for it_it in items:
		if not (it_it is Dictionary):
			continue
		var id_d: Dictionary = it_it as Dictionary
		var aid_s: String = str(id_d.get("aid", ""))
		var txt_s: String = str(id_d.get("text", "")).strip_edges()
		if aid_s == "" or txt_s == "":
			continue
		var sname: String = str((Society.actors.get(aid_s, {}) as Dictionary).get("name", aid_s))
		var viewing: bool = group_mode and _chat_key == gkey and talk_panel != null and talk_panel.visible and not _bio_view and _chat_list_v != null and is_instance_valid(_chat_list_v)
		var prev_time: String = ""
		var prev_day: int = -1
		if viewing:
			var sess_pre: Array = _current_session()
			if not sess_pre.is_empty():
				prev_time = str((sess_pre[sess_pre.size() - 1] as Dictionary).get("time", ""))
				prev_day = int((sess_pre[sess_pre.size() - 1] as Dictionary).get("day", -1))
		var dropped: int = _store_archive_item(gkey, {"kind": "npc", "text": txt_s, "sender": aid_s, "sender_name": sname})
		if viewing:
			var inner_w: float = maxf(600.0, _win_chat_w() - 56.0)
			var stored_arr: Array = _current_session()
			var last_st: Dictionary = stored_arr[stored_arr.size() - 1] as Dictionary
			var show_t: bool = (prev_time != str(last_st.get("time", ""))) or (prev_day != int(last_st.get("day", -1)))
			show_t = show_t and str(last_st.get("time", "")) != ""
			_chat_list_v.add_child(_make_chat_row(last_st, (_last_menu.get("profile", {}) as Dictionary), inner_w, show_t))
			for di in range(dropped):
				if _chat_list_v.get_child_count() > 0:
					var fc: Node = _chat_list_v.get_child(0)
					_chat_list_v.remove_child(fc)
					fc.queue_free()
		_scroll_chat_bottom.call_deferred()


# 异步回复到达后按 req_key 归属：只有当前还开着同一人的聊天才即时上屏，否则写回该人物自己的会话记录
func _append_npc_reply_to(key_s: String, text_s: String) -> void:
	if key_s == _chat_key and talk_panel != null and talk_panel.visible and not _bio_view and _chat_list_v != null and is_instance_valid(_chat_list_v):
		_append_npc_reply(text_s)
		return
	for part in text_s.replace("\n\n", "\n").split("\n"):
		var ps: String = str(part).strip_edges()
		if ps != "":
			_store_archive_item(key_s, {"kind": "npc", "text": ps})


# 从圣经 speech_style 里剥掉具体口头禅例句（如‘不怪你、你们忙’），只留语气描述，防止模型逐句照搬
func _strip_catchphrase_examples(style_raw: String) -> String:
	var out_s: String = style_raw
	for pat in ["(句尾常带一句|常说|爱说|挂在嘴边|常用)[‘'\"「][^’'\"」]*[’'\"」]", "[‘'\"「][^’'\"」]{2,}[’'\"」]"]:
		var re := RegEx.new()
		if re.compile(pat) == OK:
			out_s = re.sub(out_s, "", true)
	out_s = out_s.replace("，，", "，").replace("、，", "，").strip_edges()
	out_s = out_s.trim_suffix("句尾常带一句").trim_suffix("常说").trim_suffix("爱说").trim_suffix("挂在嘴边").strip_edges()
	if out_s.length() < 4:
		return "说话自然朴实，语气随对方亲近程度放松"
	return out_s.substr(0, 40)


func _build_chat_sys_prompt(prof: Dictionary, bb: Dictionary) -> String:
	var tps: Array = bb.get("turning_points", []) as Array
	var tp_lines := PackedStringArray()
	for tp_it in tps:
		var td: Dictionary = tp_it as Dictionary
		tp_lines.append("%d岁那年：%s" % [int(td.get("age", 20)), str(td.get("event", "")).substr(0, 48)])
		if tp_lines.size() >= 3:
			break
	var rel_s: String = str(prof.get("impression", "初次见面，有些好奇"))
	var npc_name_s: String = str(prof.get("name", "街坊"))
	var style_clean_s: String = _strip_catchphrase_examples(str(bb.get("speech_style", "")))
	return (
		"你现在就是%s（%d岁）本人，正在跟街坊用手机微信随口打字聊天。你就是个活生生的普通人，绝不是AI助手、客服、老师或谈判律师。\n"
		+ "【你的底子】出身：%s；成长环境：%s；现在干的活：%s；此刻状态：%s；平时性格的劲儿：%s；说话的感觉：%s\n"
		+ "【你亲身经历过的事（备用，别主动背书）】%s\n"
		+ "【你们俩目前的关系】%s\n"
		+ "【说话铁律（每条都要守）】\n"
		+ "1. 微信口语、短句、松一点。每次只回 1～2 句短话，总字数 12～55 字最理想，绝不超过 75 字；一句话能说清就绝不说两句。\n"
		+ "2. 先正面接住对方刚说的那句话，再自然往下接。对方问啥答啥，不绕弯、不借题发挥、不列一二三条条件。\n"
		+ "3. 绝不复读车轱辘话：你前面刚说过的话、刚提过的要求，不许换几个字再原样说一遍；同一件事最多叮嘱一次，对方回应过了就先记下，翻篇。\n"
		+ "4. 别层层加码、别每句临时发明新条件：对方已经给了让步或保证，就先领情或松一点口（『那倒行』『这条我信你一回』），最多再挑一件最要紧的事说透，说完就能聊别的。不许永远强硬要价、没完没了。\n"
		+ "5. 说大白话，不端公文腔：少用『协议草稿/法律公证/赔付责任/政策文号/原文链接/官网截图』这类官腔词，街坊日常就说『白纸黑字写清楚/贴楼下公示栏/写个字据』。绝不编造文件文号、网址链接，也不假装刚上网查证。不知道的具体数字直说『这数我记不准，得看镇上公示栏』。\n"
		+ "6. 活人感最重要：别句句谈正事，可以自然带一句眼前的日常（天儿、吃饭、忙啥、家里小事），允许带一点小情绪和口语语气词（嗐、嗨、得嘞、行吧、哎），像真人朋友发微信。不要每句结尾都反问对方或提条件，很多话平平常常说完就完了。绝不讲人生大道理、不喊口号升华、不念设定名词。\n"
		+ "7. 你们认识不止一面（参考聊天记录），像熟人那样接话，别一上来就自我介绍或复述开场白。\n"
		+ "【松紧度参考（只学这种短促口语节奏，内容别照抄）】\n"
		+ "对方：一楼又不用电梯你还拦啥 → 你：不用归不用，可别挡我家窗户光啊。打算装在哪边？\n"
		+ "对方：一楼肯定不让你出钱 → 你：这话可是你说的，回头写清楚就行。"
	) % [
		npc_name_s, int(prof.get("age", 30)),
		str(bb.get("origin", "")), str(bb.get("upbringing", "")).substr(0, 48),
		str(prof.get("role_title", "")), str(prof.get("mood", "")).substr(0, 28),
		str(prof.get("trait_hint", "")), style_clean_s,
		"；".join(tp_lines),
		rel_s,
	]


func _band_desc(v: float, lo_txt: String, mid_txt: String, hi_txt: String, lo_b: float, hi_b: float) -> String:
	if v < lo_b:
		return lo_txt
	if v >= hi_b:
		return hi_txt
	return mid_txt


# 给 LLM 注入该角色当下的真实立场、关系温度、住址与镇上已落地的治理实事（避免凭空扯皮和报错户数）
func _chat_grounding_block(req_key: String, prof: Dictionary) -> String:
	var lines := PackedStringArray()
	var rw: Node = _find_residence_world()
	if rw != null and rw.has_method("unit_for_person"):
		var uu: Dictionary = rw.call("unit_for_person", req_key) as Dictionary
		if not uu.is_empty():
			lines.append("你家登记住处是「%s %s」（%d 楼）。" % [str(uu.get("label", "")), str(uu.get("code", "")), int(uu.get("floor", 1))])
	if not req_key.begins_with("act:"):
		if not lines.is_empty():
			return "\n【你的生活硬事实】\n" + "\n".join(lines)
		return ""
	var aid: String = req_key.substr(4)
	if not Society.actors.has(aid):
		return ""
	var a: Dictionary = Society.actors[aid] as Dictionary
	lines.append("你此刻对玩家的信任感：%s；亲近感：%s。心里最惦记的是：%s。摆在台面上的顾虑：%s。底线（记在心里，别张嘴就背）：%s。" % [
		_band_desc(float(a.get("trust", 25.0)), "对他还不太信任、有点防备", "将信将疑但愿意听两句", "挺信得过他，愿意给面子", 25.0, 55.0),
		_band_desc(float(a.get("affinity", 0.0)), "跟他还有点别扭、不太亲", "关系平平，不冷不热", "关系挺亲近，有话直说", 0.0, 35.0),
		str((a.get("desire", {}) as Dictionary).get("text", prof.get("care", ""))).substr(0, 48),
		str(a.get("public_concern", "")).substr(0, 40),
		str(a.get("bottom_line", "")).substr(0, 32),
	])
	var sec_hidden := PackedStringArray()
	var sec_open := PackedStringArray()
	for s_it in (a.get("secrets", []) as Array):
		var sd: Dictionary = s_it as Dictionary
		if bool(sd.get("revealed", false)):
			sec_open.append(str(sd.get("text", "")).substr(0, 40))
		else:
			sec_hidden.append(str(sd.get("text", "")).substr(0, 40))
	if not sec_hidden.is_empty():
		lines.append("你的私密底牌（除非很信任他或已被点破，绝不主动全盘托出，顶多在试探时露一点口风）：%s" % "；".join(sec_hidden))
	if not sec_open.is_empty():
		lines.append("对方已经知道你的心事（不用死命藏着，但也别天天挂嘴边）：%s" % "；".join(sec_open))

	# 六号楼加梯情景：真实门牌户数、法定表决口径与镇上已办实事进度
	if aid.begins_with("eg_"):
		lines.append("【六号楼真实底数】六号楼在侧巷，6 层老楼，登记业主代表共 8 户，不是 12 户：101 李叔（1楼）、102 赵姨（1楼）、201 小陈（2楼）、301 刘老师（3楼）、401 王医生（4楼）、402 孙姐（4楼）、501 张奶奶（5楼）、601 小周（6楼）。若对方说『咱楼 12 户』，顺口纠正他一句咱楼统共 8 户。")
		lines.append("【加梯表决真规矩】民法典双口径：面积和人数都要双 2/3 以上参与表决，参与者里面积和人数双 3/4 以上同意。只按 8 户人头粗算：至少 6 户参与，参与的人里至少 5 户同意（面积权重街道还要核，别自己硬背小数）。")
		var st6: Dictionary = (Society.scenario_states.get("elevator_6", {}) as Dictionary)
		var stage_s: String = str(st6.get("stage", "proposal"))
		var stage_cn: String = "还在上门拉票商量阶段（没表决也没动工）"
		if stage_s == "approved" or bool(Society.flags.get("eg_stage_approved", false)):
			stage_cn = "业主表决已经通过了，正在报建筹备"
		elif stage_s == "construction" or stage_s == "building":
			stage_cn = "已经正式动工搭脚手架了"
		elif stage_s == "installed" or bool(Society.flags.get("elevator_installed", false)):
			stage_cn = "电梯已经装好了"
		elif stage_s == "stalled" or bool(Society.flags.get("eg_stage_stalled", false)):
			stage_cn = "中途因为程序/违建核查停工整改中"
		lines.append("加梯当前阶段：%s。" % stage_cn)
		lines.append("镇上真实办成的实事进度：区级 25 万补贴申报【%s】；第三方隔音采光专业报告【%s】；低层费用分摊方案优化【%s】；表决与资金监管明白纸公示【%s】。" % [
			("已办好" if bool(Society.flags.get("eg_subsidy_secured", false)) else "还没办"),
			("已出报告" if bool(Society.flags.get("eg_acoustic_done", false)) else "还没做"),
			("已调整过" if bool(Society.flags.get("eg_share_tuned", false)) else "还没正式调"),
			("已贴公示栏" if bool(Society.flags.get("eg_legal_posted", false)) else "还没贴"),
		])
		lines.append("分寸要求：上面写『已办好/已出报告/已调整过/已贴公示栏』的，是镇上真落地的实事，你心里承认它，不用再反复喊『把报告拿来我看看』。对方光在聊天里嘴上说『发你了/写进协议』而实事还没办时，可以口语点一句『光嘴上说可不算，镇上真办下来我去公示栏看』，但这句意思也最多说一两回，别一遍遍要文件、文号、链接。")
	elif aid.begins_with("nm_"):
		lines.append("夜市议题真实进展：当前阶段标记为「%s」；若已贴净化排烟/已取缔等镇上实事，以镇上公示栏为准，不编造文件文号。" % str((Society.scenario_states.get("night_market", {}) as Dictionary).get("stage", "proposal")))
	if not lines.is_empty():
		return "\n【你当下的真实处境与事实底数（按这些说，别说错）】\n" + "\n".join(lines)
	return ""


# 本地实时统计最近几条 NPC 回复里反复出现的话题与超长倾向，生成本轮专属「防啰嗦刹车」指令
func _chat_loop_guard_note(non_sys: Array) -> String:
	var npc_txts: Array[String] = []
	var me_txts: Array[String] = []
	for m_it in non_sys:
		var md: Dictionary = m_it as Dictionary
		if str(md.get("kind", "")) == "npc":
			npc_txts.append(str(md.get("text", "")))
		elif str(md.get("kind", "")) == "me":
			me_txts.append(str(md.get("text", "")))
	if npc_txts.size() < 2:
		return ""
	var recent_n: Array[String] = npc_txts.slice(maxi(0, npc_txts.size() - 6), npc_txts.size())
	var groups: Dictionary = {
		"采光/挡光/日照": ["采光", "挡光", "日照", "阳光"],
		"噪音": ["噪音", "噪声", "嗡嗡"],
		"要图纸或方案": ["图纸", "方案拿", "拿方案"],
		"签协议/合同": ["协议", "合同", "字据"],
		"赔偿损失": ["赔偿", "怎么赔", "损失谁"],
		"费用分摊/电费维保": ["分摊", "摊钱", "不出钱", "不摊", "电费", "维保"],
		"政策原文/文号/链接": ["文号", "原文", "链接", "政府网", "官网", "政策原文"],
		"公证律师": ["公证", "律师"],
		"拍照录像留底": ["拍照", "录像", "留底"],
	}
	var over: Array = []
	for label_k in groups.keys():
		var kws: Array = groups[label_k] as Array
		var cnt: int = 0
		for t_s in recent_n:
			for kw in kws:
				if t_s.contains(str(kw)):
					cnt += 1
					break
		if cnt >= 3 or (cnt >= 2 and recent_n.size() <= 3):
			over.append("%s（已提%d次）" % [str(label_k), cnt])
	var out := ""
	if not over.is_empty():
		out += "\n【本轮防啰嗦硬刹车（最高优先级）】\n你前面几条回复已经反复念叨过：%s。本轮回复里绝对禁止再把上面这些话题翻出来提要求（相关词也尽量别说；实在绕不开就只准四个字以内一笔带过，比如『那几条你记着就行』）。本轮必须照做：1）直接回应对方最新这句话的新意思，或者给个痛快态度（行/不行/先这样/还差点啥，一句话说透）；2）也可以顺势松口翻篇，随口聊句别的。最多两句、总长控制在 45 字以内。" % "、".join(PackedStringArray(over.slice(0, mini(4, over.size()))))
	var avg_len: float = 0.0
	var last_len_n: int = mini(4, recent_n.size())
	for i in range(recent_n.size() - last_len_n, recent_n.size()):
		avg_len += float(recent_n[i].length())
	avg_len /= float(maxi(1, last_len_n))
	if avg_len > 66.0:
		out += "\n【长度收紧】你最近几条回复明显偏长，这一轮收窄成随口两句短话，总长不超过 45 字，不要排比、不要连珠炮提条件。"
	var recent_me: Array[String] = me_txts.slice(maxi(0, me_txts.size() - 8), me_txts.size())
	var give_in_n: int = 0
	for mt in recent_me:
		for gk in ["不出钱", "不让你出", "不用您", "不用你", "不用一楼", "免费", "补贴", "保证", "写清楚", "写进", "公证", "送您", "发您", "放心"]:
			if mt.contains(gk):
				give_in_n += 1
				break
	if give_in_n >= 3:
		out += "\n【该领情了】对方前面已经向你让过好几步、反复作保证了，别装没听见，语气要比刚开始软一点，可以痛快松个口或者认可其中一两条，别再层层加码。"
	return out


func _shingle_overlap(a: String, b: String) -> float:
	var ca: String = a.replace("，", "").replace("。", "").replace("、", "").replace(" ", "")
	var cb: String = b.replace("，", "").replace("。", "").replace("、", "").replace(" ", "")
	if ca.length() < 6 or cb.length() < 6:
		return 0.0
	var bag_a := {}
	for i in range(ca.length() - 1):
		bag_a[ca.substr(i, 2)] = true
	var bag_b := {}
	for j in range(cb.length() - 1):
		bag_b[cb.substr(j, 2)] = true
	if bag_a.is_empty() or bag_b.is_empty():
		return 0.0
	var inter: int = 0
	for g in bag_b.keys():
		if bag_a.has(g):
			inter += 1
	return float(inter) / float(maxi(1, mini(bag_a.size(), bag_b.size())))


# LLM 回复落屏前收束：去名字前缀、消除句中换行劈开数字、去掉与近几句重复的句子和过多连排句、按完整句截长（不拦腰截断成「…」）
func _polish_npc_chat_text(raw_s: String, req_key: String) -> String:
	var s: String = raw_s.replace("**", "").replace("\r", "").replace("\n", "").strip_edges()
	var prof_name: String = ""
	if req_key.begins_with("act:"):
		prof_name = str((Society.actors.get(req_key.substr(4), {}) as Dictionary).get("name", ""))
	if prof_name == "" and req_key == _chat_key:
		prof_name = str((_last_menu.get("profile", {}) as Dictionary).get("name", ""))
	if prof_name != "" and s.begins_with(prof_name + "："):
		s = s.substr(prof_name.length() + 1).strip_edges()
	elif prof_name != "" and s.begins_with(prof_name + ":"):
		s = s.substr(prof_name.length() + 1).strip_edges()
	s = s.strip_edges().trim_prefix("“").trim_suffix("”") if (s.begins_with("“") and s.ends_with("”") and s.length() > 2 and s.substr(1, s.length() - 2).find("”") == -1) else s

	var sentences: Array[String] = []
	var cur_s: String = ""
	for i in range(s.length()):
		var ch: String = s.substr(i, 1)
		cur_s += ch
		if ch in ["。", "！", "？", "!", "?"]:
			if cur_s.strip_edges() != "":
				sentences.append(cur_s.strip_edges())
			cur_s = ""
	if cur_s.strip_edges() != "":
		sentences.append(cur_s.strip_edges())
	if sentences.is_empty():
		return s.substr(0, 120)

	var prev_replies: Array = []
	var sess_prev: Array = _chat_sessions.get(req_key, []) as Array
	for pm_it in sess_prev:
		var pm_d: Dictionary = pm_it as Dictionary
		if str(pm_d.get("kind", "")) == "npc":
			prev_replies.append(str(pm_d.get("text", "")))
	var recent_prev: Array = prev_replies.slice(maxi(0, prev_replies.size() - 3), prev_replies.size())

	var kept: Array[String] = []
	for sent_it in sentences:
		var sent: String = sent_it
		var core_s: String = sent.trim_suffix("。").trim_suffix("！")
		if core_s.length() < 2:
			continue
		var dup: bool = false
		for prev_it in kept:
			var pk: String = prev_it
			if _shingle_overlap(core_s, pk) > 0.62 or pk.contains(core_s):
				dup = true
				break
		if not dup:
			for rp_it in recent_prev:
				var rp: String = str(rp_it)
				if core_s.length() >= 6 and _shingle_overlap(core_s, rp) > 0.78:
					dup = true
					break
		if not dup:
			kept.append(sent)

	if kept.is_empty():
		kept.append(sentences[0])
	var out_parts := PackedStringArray()
	var total_len: int = 0
	for ks in kept:
		if out_parts.size() >= 3:
			break
		if out_parts.size() >= 1 and total_len + ks.length() > 105:
			break
		out_parts.append(ks)
		total_len += ks.length()
	var out_s: String = "".join(out_parts).strip_edges()
	if out_s.length() > 135:
		out_s = out_s.substr(0, 130).trim_suffix("，").trim_suffix("、").trim_suffix("的") + "。"
	return out_s


func _start_llm_chat_reply(req_key: String, user_text: String) -> void:
	var prof: Dictionary = (_last_menu.get("profile", {}) as Dictionary)
	var think_row: Control = null
	if req_key == _chat_key and _chat_list_v != null and is_instance_valid(_chat_list_v):
		think_row = _make_typing_indicator(prof)
		_chat_list_v.add_child(think_row)
		_chat_thinking_nodes.append(think_row)
		_scroll_chat_bottom.call_deferred()

	var http := HTTPRequest.new()
	http.timeout = 60.0
	add_child(http)
	http.set_meta("chat_key", req_key)
	http.set_meta("think_ref", think_row)
	http.request_completed.connect(_on_chat_llm_done.bind(http))

	var bkey: String = _current_bio_key()
	var bb: Dictionary = BioLibrary.base_bio_for_key(bkey)
	var sys_prompt: String = _build_chat_sys_prompt(prof, bb)

	var sess_all: Array = _session_for_key(req_key)
	var non_sys: Array = []
	for m_it2 in sess_all:
		var kd: String = str((m_it2 as Dictionary).get("kind", ""))
		if kd == "me" or kd == "npc":
			non_sys.append(m_it2)
	# 去掉刚追加的最后一条我方消息（最后单独作为 user 消息附上，避免重复）
	if not non_sys.is_empty() and str((non_sys[non_sys.size() - 1] as Dictionary).get("kind", "")) == "me":
		non_sys.remove_at(non_sys.size() - 1)
	var hist_start: int = maxi(0, non_sys.size() - 16)
	var older_qs: Array = []
	for oi in range(maxi(0, hist_start - 24), hist_start):
		var od_m: Dictionary = non_sys[oi] as Dictionary
		if str(od_m.get("kind", "")) == "me":
			older_qs.append(str(od_m.get("text", "")).substr(0, 24))
	if not older_qs.is_empty():
		sys_prompt += "\n【你们更早之前聊过的话题】对方还跟你聊过这些：" + "；".join(PackedStringArray(older_qs)) + "。若最新话题相关可自然呼应。"
	sys_prompt += _chat_grounding_block(req_key, prof)
	sys_prompt += _chat_loop_guard_note(non_sys)
	var msgs: Array = [{"role": "system", "content": sys_prompt}]
	for m_it3 in non_sys.slice(hist_start, non_sys.size()):
		var m_d: Dictionary = m_it3 as Dictionary
		var kind_s: String = str(m_d.get("kind", ""))
		if kind_s == "me":
			msgs.append({"role": "user", "content": str(m_d.get("text", ""))})
		elif kind_s == "npc":
			msgs.append({"role": "assistant", "content": str(m_d.get("text", ""))})
	msgs.append({"role": "user", "content": user_text})

	var model_s: String = OS.get_environment("BIO_LLM_MODEL").strip_edges()
	if model_s == "":
		model_s = "k3.2-flash"
	# k3.2-flash 为推理模型且服务端要求 temperature=1；max_tokens 预留 reasoning 部分，避免推理耗尽额度导致 content 为空
	var body_d: Dictionary = {
		"model": model_s,
		"messages": msgs,
		"max_tokens": 2048,
		"temperature": 1.0,
	}
	var err: int = http.request(
		"https://api.kimi.com/coding/v1/chat/completions",
		PackedStringArray(["Content-Type: application/json", "Authorization: Bearer " + _chat_api_key()]),
		HTTPClient.METHOD_POST, JSON.stringify(body_d))
	if err != OK:
		_finish_chat_http_cleanup(http)
		_append_npc_reply_to(req_key, _make_local_fallback_reply(_last_user_text_for_session(req_key)))


func _make_typing_indicator(prof: Dictionary, hint_s: String = "对方正在输入…") -> Control:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 12)
	var name_s: String = str(prof.get("name", "友"))
	row.add_child(_wx_avatar_panel(name_s.substr(0, 1), _npc_avatar_color(name_s)))
	var bub := Panel.new()
	var tw: float = maxf(180.0, min_w_for_label(hint_s, 19) + 6.0)
	bub.custom_minimum_size = Vector2(tw + 32.0, 48)
	bub.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	bub.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	bub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bub.add_theme_stylebox_override("panel", _wx_box(Color(1, 1, 1, 1), 8, 0))
	var l := _wx_lbl(hint_s, 19, WX_SUB, false)
	l.position = Vector2(18, 11)
	l.size = Vector2(tw, 28)
	bub.add_child(l)
	row.add_child(bub)
	return row


func _finish_chat_http_cleanup(http: HTTPRequest) -> void:
	if http == null or not is_instance_valid(http):
		return
	var t_ref: Variant = http.get_meta("think_ref", null)
	if t_ref is Control and is_instance_valid(t_ref as Control):
		var tc: Control = t_ref as Control
		_chat_thinking_nodes.erase(tc)
		if tc.get_parent() != null:
			tc.get_parent().remove_child(tc)
		tc.queue_free()
	http.queue_free()


func _on_chat_llm_done(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray, http: HTTPRequest) -> void:
	var req_key: String = str(http.get_meta("chat_key", _chat_key))
	_finish_chat_http_cleanup(http)
	var content_s: String = ""
	if result == HTTPRequest.RESULT_SUCCESS and response_code == 200:
		var d: Variant = JSON.parse_string(body.get_string_from_utf8())
		if d is Dictionary:
			var ch_v: Variant = (d as Dictionary).get("choices", [])
			if ch_v is Array and (ch_v as Array).size() > 0 and (ch_v as Array)[0] is Dictionary:
				var m_v: Variant = ((ch_v as Array)[0] as Dictionary).get("message", {})
				if m_v is Dictionary:
					content_s = str((m_v as Dictionary).get("content", ""))
	content_s = _polish_npc_chat_text(content_s, req_key)
	if content_s == "":
		content_s = _make_local_fallback_reply(_last_user_text_for_session(req_key))
	_append_npc_reply_to(req_key, content_s)
	_scroll_chat_bottom.call_deferred()


func _last_user_text_for_session(key_s: String) -> String:
	var sess: Array = _chat_sessions.get(key_s, []) as Array
	for i in range(sess.size() - 1, -1, -1):
		var md: Dictionary = sess[i] as Dictionary
		if str(md.get("kind", "")) == "me":
			return str(md.get("text", ""))
	return ""


# 本地强兜底（无网络/无 Key/限额失败时用）：按问题意图精确命中名字/工作/童年/信念/习惯/具体人生事件等圣经字段
func _make_local_fallback_reply(raw_in: String) -> String:
	_free_chat_turn += 1
	var q: String = raw_in.to_lower()
	var prof: Dictionary = (_last_menu.get("profile", {}) as Dictionary)
	var bb: Dictionary = BioLibrary.base_bio_for_key(_current_bio_key())
	var name_s: String = str(prof.get("name", "我"))
	var age_n: int = int(prof.get("age", bb.get("age", 30)))
	var origin_s: String = str(bb.get("origin", "这一带"))
	var upbring_s: String = str(bb.get("upbringing", "跟家里人学手艺长大"))
	var belief_s: String = str(bb.get("belief", "做人踏实点总没错"))
	var fear_s: String = str(bb.get("fear", "日子没个盼头"))
	var habit_s: String = str(bb.get("habits_text", "闲时爱跟街坊坐坐聊聊"))
	var life_s: String = str(prof.get("care", bb.get("belief", "把日子过好")))
	var role_s: String = str(prof.get("role_title", "街坊居民"))
	var mood_s: String = str(prof.get("mood", "歇脚"))

	if ("叫什么" in q) or ("名字" in q) or ("怎么称呼" in q) or ("你是谁" in q):
		return "我叫%s，今年 %d 岁。你直接叫我名字就行，别客气。" % [name_s, age_n]
	if ("工作" in q) or ("营生" in q) or ("干什么" in q) or ("开店" in q) or ("生意" in q) or ("职业" in q) or ("卖什么" in q) or ("做什么活" in q):
		return "我干的是%s这摊事，天天跟街坊和柴米油盐打交道。不算大买卖，自己挣口踏实饭呗。" % role_s
	if ("小时候" in q) or ("童年" in q) or ("少年" in q) or ("怎么长大" in q):
		return "我小时候啊……%s。说起来小时候吃过的那些苦，现在想想也不全是坏事。" % upbring_s
	if ("为什么" in q) or ("怎么看" in q) or ("你觉得" in q) or ("道理" in q) or ("信念" in q):
		var tp_hit: String = _match_turning_event(q, bb)
		if tp_hit != "":
			return tp_hit
		return "我这人想得简单，就觉得%s。是我一路过来慢慢明白过来的，谈不上什么大道理。" % belief_s
	if ("习惯" in q) or ("平时" in q) or ("爱好" in q) or ("喜欢干什么" in q) or ("闲下来" in q):
		return "我平时日子挺规律的，%s。都是些小毛病小习惯，自己过得自在就行。" % habit_s
	if ("哪里人" in q) or ("哪儿人" in q) or ("老家" in q) or ("家乡" in q) or ("哪里来" in q) or ("哪的人" in q):
		return "我老家在%s。刚出来那会儿谁都不认识，现在跟这条街的街坊处熟了，也跟半个家差不多了。" % origin_s
	if ("几岁" in q) or ("多大" in q) or ("年龄" in q) or ("年纪" in q):
		return "我今年 %d 岁啦，一晃就这么大岁数了。" % age_n
	if ("最近" in q) or ("怎么样" in q) or ("忙不" in q) or ("累不" in q) or ("近况" in q) or ("过得" in q):
		return "最近就这样呗，眼下%s。心里多少还惦记着%s，日子慢慢过吧。" % [mood_s, life_s]
	if ("怕" in q) or ("担心" in q) or ("心事" in q) or ("烦" in q) or ("压力" in q):
		return "要说心里犯嘀咕的，我最怕的是%s。这话平时不怎么跟人说，也就是跟你聊开了。" % fear_s
	if ("再见" in q) or ("拜拜" in q) or ("回头聊" in q) or ("先走" in q) or ("不打扰" in q):
		return "行，那你忙去吧，路上慢点。有空再过来坐坐。"

	var tp_any: String = _match_turning_event(q, bb, 2)
	if tp_any != "":
		return tp_any

	var generics: Array = [
		"你这么一说我也有点感触。我这人性格就这样，平时最惦记的还是%s这事，别的没想那么多。" % life_s,
		"哈哈，这问题问得我愣了一下。我老家在%s，打小没过过什么大富大贵的日子，就觉得实在点好。" % origin_s,
		"嗯……你这话我听着挺亲切。我眼下就盼着%s，别的慢慢来呗。" % life_s,
	]
	return BioLibrary.pronoun_text(str(generics[(_free_chat_turn - 1) % generics.size()]), str(prof.get("pronoun", "他")))


func _match_turning_event(q: String, bb: Dictionary, min_hits: int = 2) -> String:
	var cleaned: String = q
	for stop_w in ["你", "我", "他", "她", "吗", "呢", "什么", "怎么", "为什么", "请问", "告诉我", "一下", "的", "了", "呀", "啊", "，", "。", "？", "?"]:
		cleaned = cleaned.replace(stop_w, "")
	var tps: Array = bb.get("turning_points", []) as Array
	var best_s: String = ""
	var best_score: int = 0
	for tp_it in tps:
		var td: Dictionary = tp_it as Dictionary
		var ev: String = str(td.get("event", ""))
		var score: int = 0
		for bi in range(maxi(0, cleaned.length() - 1)):
			var gram: String = cleaned.substr(bi, 2)
			if gram.strip_edges().length() == 2 and ev.contains(gram):
				score += 1
		if score > best_score:
			best_score = score
			best_s = ev
	if best_s != "" and best_score >= min_hits:
		var clean_ev: String = BioLibrary.pronoun_text(best_s, str(bb.get("pronoun", "他")))
		return "你说的这个让我想起以前的事：%s。那阵子挺不容易的，也让我后来做事更看重实在两个字。" % clean_ev
	return ""


# 兼容旧调用签名
func _make_free_chat_reply(raw_in: String, _prof: Dictionary) -> String:
	return _make_local_fallback_reply(raw_in)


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



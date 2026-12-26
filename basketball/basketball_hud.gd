# ref: GF3, GF10 | NBA 2K 风格投篮 HUD：弧形投篮条(Shot Meter)、Shot Feedback 反馈卡、空位/干扰徽章、记分牌与三分大赛结算
extends Control

var court = null
var _font: Font = null
var _btn_practice_rect: Rect2 = Rect2()
var _btn_contest_rect: Rect2 = Rect2()

const C_BG := Color(0.045, 0.062, 0.10, 0.86)
const C_BORDER := Color(0.30, 0.44, 0.62, 0.85)
const C_ORANGE := Color(1.0, 0.58, 0.16, 1.0)
const C_GOLD := Color(1.0, 0.83, 0.28, 1.0)
const C_GREEN := Color(0.24, 0.98, 0.48, 1.0)
const C_CYAN := Color(0.38, 0.88, 1.0, 1.0)
const C_WHITE := Color(0.96, 0.97, 1.0, 1.0)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Microsoft YaHei", "PingFang SC", "Noto Sans CJK SC", "SimHei"])
	sf.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	_font = sf


func setup(c: Node) -> void:
	court = c


func get_mode_button_rects() -> Dictionary:
	return {"practice": _btn_practice_rect, "contest": _btn_contest_rect}


func _panel(r: Rect2, accent: Color, bg: Color = C_BG) -> void:
	draw_rect(r, bg)
	draw_rect(Rect2(r.position, Vector2(r.size.x, 4.0)), accent)
	draw_rect(r, C_BORDER, false, 1.5)


func _text(pos: Vector2, txt: String, fs: int, col: Color) -> void:
	draw_string_outline(_font, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 5, Color(0.02, 0.03, 0.06, 0.92))
	draw_string(_font, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


func _center(cx: float, base_y: float, txt: String, fs: int, col: Color) -> void:
	if _font == null:
		return
	var w: float = _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	_text(Vector2(cx - w * 0.5, base_y), txt, fs, col)


func _draw() -> void:
	if court == null or _font == null or not bool(court.get("active_minigame")):
		return
	var w: float = maxf(size.x, get_viewport_rect().size.x)
	var h: float = maxf(size.y, get_viewport_rect().size.y)
	var cx: float = w * 0.5
	var mode: String = str(court.get("mode"))
	var finished: bool = bool(court.get("finished"))

	# ---------- 顶部记分牌（2K 记分卡风格） ----------
	var card := Rect2(cx - 250.0, 74.0, 500.0, 128.0 if mode == "contest" else 112.0)
	_panel(card, C_ORANGE if mode == "contest" else C_CYAN)
	if mode == "contest":
		_text(card.position + Vector2(18, 32), "街头三分大赛  3PT CONTEST", 20, C_ORANGE)
		_text(card.position + Vector2(248, 31), "末球彩球×2分", 13, C_GOLD)
		_text(card.position + Vector2(18, 78), "%d" % int(court.get("score")), 42, C_WHITE)
		_text(card.position + Vector2(110, 76), "得分", 17, Color(0.72, 0.80, 0.90, 1.0))
		_text(card.position + Vector2(176, 74), "出手 %d/25  命中 %d" % [mini(int(court.get("shots_taken")), 25), int(court.get("makes"))], 16, C_WHITE)
		var t_left: float = float(court.get("contest_time"))
		var t_col: Color = Color(1.0, 0.32, 0.28, 1.0) if t_left <= 10.0 else C_CYAN
		_text(card.position + Vector2(382, 76), "%.1f" % t_left, 34, t_col)
		if bool(court.get("buzzer_pending")) and t_left <= 0.01:
			_text(card.position + Vector2(360, 32), "压哨球！", 20, C_GOLD)
		var rack_idx: int = int(court.get("rack_idx"))
		var ball_idx: int = int(court.get("ball_in_rack"))
		var rack_makes: Array = court.get("rack_ball_results")
		for r in range(5):
			var gx: float = card.position.x + 20.0 + float(r) * 94.0
			for b in range(5):
				var dot_c: Vector2 = Vector2(gx + float(b) * 16.0, card.position.y + 104.0)
				var col: Color = Color(0.30, 0.34, 0.40, 0.9)
				if b == 4:
					col = Color(0.85, 0.62, 0.18, 0.85)
				if r * 5 + b < rack_makes.size():
					var res_v: int = int(rack_makes[r * 5 + b])
					if res_v > 0:
						col = C_GREEN if res_v == 1 else C_GOLD
					elif res_v == -1:
						col = Color(0.95, 0.28, 0.25, 0.95)
				if r == rack_idx and b == ball_idx and not finished:
					draw_arc(dot_c, 7.0, 0.0, TAU, 20, C_WHITE, 2.0, true)
				draw_circle(dot_c, 4.5 if b < 4 else 5.5, col)
	else:
		_text(card.position + Vector2(18, 32), "自由练习  FREE SHOOT", 20, C_CYAN)
		_text(card.position + Vector2(18, 78), "%d" % int(court.get("score")), 40, C_WHITE)
		_text(card.position + Vector2(96, 76), "练习总分", 16, Color(0.72, 0.80, 0.90, 1.0))
		_text(card.position + Vector2(206, 74), "连中 x%d   出手 %d  命中 %d" % [int(court.get("streak")), int(court.get("shots_taken")), int(court.get("makes"))], 16, C_WHITE)
		_text(card.position + Vector2(206, 98), "本球 %d 分 · 绿窗即空心" % int(court.call("current_ball_points")), 14, C_GOLD)

	_btn_practice_rect = Rect2(card.position.x + 2.0, card.end.y + 8.0, 116.0, 32.0)
	_btn_contest_rect = Rect2(_btn_practice_rect.end.x + 8.0, card.end.y + 8.0, 136.0, 32.0)
	_panel(_btn_practice_rect, C_CYAN if mode == "practice" else Color(0.35, 0.42, 0.52, 0.8), Color(0.06, 0.14, 0.22, 0.88) if mode == "practice" else C_BG)
	_panel(_btn_contest_rect, C_ORANGE if mode == "contest" else Color(0.35, 0.42, 0.52, 0.8), Color(0.18, 0.10, 0.05, 0.9) if mode == "contest" else C_BG)
	_text(_btn_practice_rect.position + Vector2(16, 22), "[1] 自由练习", 15, C_WHITE)
	_text(_btn_contest_rect.position + Vector2(16, 22), "[2] 三分大赛", 15, C_WHITE)

	var streak: int = int(court.get("streak"))
	if streak >= 3 and not finished:
		var fire_pos := Vector2(card.end.x + 16.0, card.position.y + 38.0)
		_panel(Rect2(fire_pos, Vector2(156, 76)), C_ORANGE, Color(0.26, 0.08, 0.03, 0.88))
		_text(fire_pos + Vector2(12, 30), "手感火热 x%d" % streak, 18, C_GOLD)
		_text(fire_pos + Vector2(12, 58), "甜区加宽加成中", 14, C_ORANGE)

	# ---------- 左上 2K 键位说明卡 ----------
	var help_r := Rect2(20.0, 110.0, 322.0, 184.0)
	_panel(help_r, C_CYAN, Color(0.04, 0.06, 0.10, 0.80))
	var lines: Array[String] = [
		"投篮键：F / 鼠标左键 / 空格",
		"按住起跳举球，甜区松手出手",
		"轻点投篮键 = 投篮假动作",
		"WASD 走位 · Shift 跑 · 鼠标看路",
		"1 自由练习    2 三分大赛(60s)",
		"Q 跳预设点   R 要球",
		"Esc 收起球离场",
	]
	for i in range(lines.size()):
		_text(help_r.position + Vector2(12, 27 + float(i) * 22.0), lines[i], 14, C_WHITE if i < 3 else Color(0.80, 0.88, 0.96, 1.0))

	# ---------- 当前点位与位置信息（放在反馈卡上方，避开叠字） ----------
	var m_panel := Rect2(cx - 235.0, h - 222.0, 470.0, 150.0)
	var spot_txt: String = str(court.call("current_spot_label"))
	_center(cx, m_panel.position.y - 118.0, spot_txt, 15, Color(0.86, 0.92, 1.0, 1.0))

	# ---------- 2K Shot Feedback 投篮反馈卡（投篮条正上方） ----------
	if not finished:
		var fb: Dictionary = court.call("fb_info") as Dictionary
		if bool(fb.get("active", false)):
			var fc := Rect2(cx - 205.0, m_panel.position.y - 106.0, 410.0, 94.0)
			var r_col: Color = fb.get("color", C_GREEN) as Color
			_panel(fc, r_col, Color(0.05, 0.07, 0.12, 0.90))
			_center(cx, fc.position.y + 32.0, "%s  %s" % [str(fb["rating"]), str(fb["en"])], 21, r_col)
			var open_str: String = str(fb["open"])
			var open_col: Color = Color(0.45, 0.95, 0.80, 1.0) if bool(fb.get("open_good", true)) else Color(1.0, 0.52, 0.32, 1.0)
			_center(cx, fc.position.y + 58.0, "%s  ·  %s" % [str(fb["type"]), open_str], 15, open_col if not open_str.begins_with("未") else Color(0.75, 0.80, 0.88, 1.0))
			var res_s: String = str(fb["result"])
			var res_c: Color = C_GOLD if res_s.contains("+") else Color(0.84, 0.86, 0.92, 1.0)
			_center(cx, fc.position.y + 84.0, res_s, 15, res_c)

	# ---------- 2K 弧形投篮条（Arc Shot Meter） ----------
	_panel(m_panel, C_GREEN if bool(court.get("charging")) else C_ORANGE)
	var ideal_p: float = float(court.call("current_ideal_power"))
	var sw_h: float = float(court.call("current_sweet_half"))
	var pf_h: float = float(court.call("current_perfect_half"))
	var ac := Vector2(cx, m_panel.position.y + 122.0)
	var rad: float = 88.0
	var a0: float = -PI + 0.46
	var a1: float = -0.46
	# 外框暗槽与底槽
	draw_arc(ac, rad, a0 - 0.03, a1 + 0.03, 64, Color(0.03, 0.04, 0.07, 0.95), 20.0, true)
	draw_arc(ac, rad, a0, a1, 64, Color(0.14, 0.18, 0.26, 1.0), 14.0, true)
	# 甜区与完美绿窗
	var sa0: float = lerpf(a0, a1, clampf(ideal_p - sw_h, 0.0, 1.0))
	var sa1: float = lerpf(a0, a1, clampf(ideal_p + sw_h, 0.0, 1.0))
	draw_arc(ac, rad, sa0, sa1, 24, Color(0.20, 0.68, 0.36, 0.95), 14.0, true)
	draw_arc(ac, rad, lerpf(a0, a1, clampf(ideal_p - pf_h, 0.0, 1.0)), lerpf(a0, a1, clampf(ideal_p + pf_h, 0.0, 1.0)), 16, C_GREEN, 14.0, true)

	var chg_v: float = float(court.get("charge"))
	var is_charging: bool = bool(court.get("charging"))
	if is_charging:
		# 内侧橙色充能弧（外圈保留甜区显示）
		var cur_a: float = lerpf(a0, a1, clampf(chg_v, 0.0, 1.0))
		draw_arc(ac, rad - 15.0, a0, cur_a, 48, Color(1.0, 0.56, 0.12, 0.95), 6.0, true)
		var in_pf: bool = absf(chg_v - ideal_p) <= pf_h
		var in_sw: bool = absf(chg_v - ideal_p) <= sw_h
		var n_col: Color = C_GREEN if in_pf else (C_GOLD if in_sw else C_WHITE)
		var p_from: Vector2 = ac + Vector2(cos(cur_a), sin(cur_a)) * (rad - 24.0)
		var p_to: Vector2 = ac + Vector2(cos(cur_a), sin(cur_a)) * (rad + 16.0)
		draw_line(p_from, p_to, Color(0.02, 0.03, 0.05, 0.95), 7.0, true)
		draw_line(p_from, p_to, n_col, 4.0, true)
		var status_s: String = "松开！" if in_sw else "起球中"
		if in_pf:
			status_s = "绿窗！"
		_center(cx, ac.y - 34.0, status_s, 20, n_col)
		_center(cx, ac.y - 12.0, "力度 %d%%" % int(round(chg_v * 100.0)), 14, C_WHITE)
	else:
		_center(cx, ac.y - 32.0, "跳投" if mode == "practice" else "投篮", 20, C_WHITE)
		_center(cx, ac.y - 11.0, "按住 F / 左键", 13, C_CYAN)
	_center(cx, m_panel.end.y - 13.0, "甜区松手最准 · 轻点 = 假动作", 13, Color(0.76, 0.86, 0.94, 1.0))

	# ---------- 完赛结算面板 ----------
	if finished and mode == "contest":
		draw_rect(Rect2(Vector2.ZERO, Vector2(w, h)), Color(0.0, 0.0, 0.0, 0.46))
		var res_d: Dictionary = court.get("result_data") as Dictionary
		var r_card := Rect2(cx - 290.0, h * 0.5 - 225.0, 580.0, 430.0)
		_panel(r_card, C_GOLD, Color(0.05, 0.07, 0.13, 0.95))
		_center(cx, r_card.position.y + 48.0, "三分大赛 · 完赛结算", 28, C_ORANGE)
		_center(cx, r_card.position.y + 128.0, "%d 分" % int(res_d.get("score", 0)), 58, C_WHITE)
		var grade: String = str(res_d.get("grade", "C"))
		var g_col: Color = C_GOLD if grade == "S" else (C_GREEN if grade == "A" else C_CYAN)
		_center(cx + 205.0, r_card.position.y + 124.0, grade, 54, g_col)
		_center(cx, r_card.position.y + 164.0, "满分30 · 评级参考：S≥26 · A≥21 · B≥14", 14, Color(0.72, 0.80, 0.90, 1.0))
		var stat_lines: Array[String] = [
			"命中球数：%d / 25      命中率：%d%%" % [int(res_d.get("makes", 0)), int(res_d.get("accuracy", 0))],
			"完美出手：%d 次      最高连中：x%d" % [int(res_d.get("perfects", 0)), int(res_d.get("best_streak", 0))],
			"花球得分：%d 分      出手用球：%d 颗" % [int(res_d.get("money_pts", 0)), int(res_d.get("shots", 0))],
		]
		for i in range(stat_lines.size()):
			_center(cx, r_card.position.y + 212.0 + float(i) * 34.0, stat_lines[i], 18, C_WHITE)
		if bool(res_d.get("new_best", false)):
			_center(cx, r_card.position.y + 324.0, "新纪录！刷新个人历史最佳", 22, C_GOLD)
		else:
			_center(cx, r_card.position.y + 324.0, "个人历史最佳：%d 分" % int(res_d.get("best", 0)), 18, C_GOLD)
		_center(cx, r_card.position.y + 386.0, "按 2 再来一局    按 1 自由练习    Esc 离场", 20, C_CYAN)

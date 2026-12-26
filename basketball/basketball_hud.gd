# ref: GF3, GF10 | 街头篮球投篮 HUD：力度甜区条、瞄准环、得分/计时/球架指示与三分大赛结算面板（单控件自绘）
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

	# ---------- 顶部记分牌 ----------
	var card := Rect2(cx - 250.0, 74.0, 500.0, 128.0 if mode == "contest" else 112.0)
	_panel(card, C_ORANGE if mode == "contest" else C_CYAN)
	if mode == "contest":
		_text(card.position + Vector2(18, 32), "街头三分大赛  3PT CONTEST", 20, C_ORANGE)
		_text(card.position + Vector2(248, 31), "末球彩球×2分", 13, C_GOLD)
		var score: int = int(court.get("score"))
		_text(card.position + Vector2(18, 78), "%d" % score, 42, C_WHITE)
		_text(card.position + Vector2(110, 76), "得分", 17, Color(0.72, 0.80, 0.90, 1.0))
		var shots: int = int(court.get("shots_taken"))
		var makes: int = int(court.get("makes"))
		_text(card.position + Vector2(176, 74), "出手 %d/25  命中 %d" % [mini(shots, 25), makes], 16, C_WHITE)
		var t_left: float = float(court.get("contest_time"))
		var t_col: Color = Color(1.0, 0.32, 0.28, 1.0) if t_left <= 10.0 else C_CYAN
		_text(card.position + Vector2(382, 76), "%.1f" % t_left, 34, t_col)
		if bool(court.get("buzzer_pending")) and t_left <= 0.01:
			_text(card.position + Vector2(360, 32), "压哨球！", 20, C_GOLD)
		# 5 架 × 5 球圆点（第 5 球金色彩球），已投命中绿/未中红，当前待投白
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
				if r == rack_idx and b == ball_idx and not bool(court.get("finished")):
					draw_arc(dot_c, 7.0, 0.0, TAU, 20, C_WHITE, 2.0, true)
				draw_circle(dot_c, 4.5 if b < 4 else 5.5, col)
	else:
		_text(card.position + Vector2(18, 32), "自由练习  FREE SHOOT", 20, C_CYAN)
		_text(card.position + Vector2(18, 78), "%d" % int(court.get("score")), 40, C_WHITE)
		_text(card.position + Vector2(96, 76), "练习总分", 16, Color(0.72, 0.80, 0.90, 1.0))
		_text(card.position + Vector2(206, 74), "连中 x%d   出手 %d  命中 %d" % [int(court.get("streak")), int(court.get("shots_taken")), int(court.get("makes"))], 16, C_WHITE)
		_text(card.position + Vector2(206, 98), "本球分值 %d 分" % int(court.call("current_ball_points")), 14, C_GOLD)

	# 模式切换按钮（Tab 释放鼠标后可点击，键盘按 1 / 2 直接切）
	_btn_practice_rect = Rect2(card.position.x + 2.0, card.end.y + 8.0, 116.0, 32.0)
	_btn_contest_rect = Rect2(_btn_practice_rect.end.x + 8.0, card.end.y + 8.0, 136.0, 32.0)
	_panel(_btn_practice_rect, C_CYAN if mode == "practice" else Color(0.35, 0.42, 0.52, 0.8), Color(0.06, 0.14, 0.22, 0.88) if mode == "practice" else C_BG)
	_panel(_btn_contest_rect, C_ORANGE if mode == "contest" else Color(0.35, 0.42, 0.52, 0.8), Color(0.18, 0.10, 0.05, 0.9) if mode == "contest" else C_BG)
	_text(_btn_practice_rect.position + Vector2(16, 22), "[1] 自由练习", 15, C_WHITE)
	_text(_btn_contest_rect.position + Vector2(16, 22), "[2] 三分大赛", 15, C_WHITE)

	var streak: int = int(court.get("streak"))
	if streak >= 3 and not bool(court.get("finished")):
		var fire_pos := Vector2(card.end.x + 16.0, card.position.y + 38.0)
		_panel(Rect2(fire_pos, Vector2(156, 76)), C_ORANGE, Color(0.26, 0.08, 0.03, 0.88))
		_text(fire_pos + Vector2(12, 30), "手感火热 x%d" % streak, 18, C_GOLD)
		_text(fire_pos + Vector2(12, 58), "甜区加宽加成中", 14, C_ORANGE)

	# ---------- 当前点位与球状态 ----------
	var spot_txt: String = str(court.call("current_spot_label"))
	_center(cx, h - 208.0, spot_txt, 16, C_WHITE)

	# ---------- 篮筐瞄准环 ----------
	var cam: Camera3D = court.call("get_view_camera") as Camera3D
	if cam != null:
		var aim_w: Vector3 = court.call("get_aim_world_point") as Vector3
		if not cam.is_position_behind(aim_w):
			var sp: Vector2 = cam.unproject_position(aim_w)
			var r_col: Color = C_CYAN
			var charging: bool = bool(court.get("charging"))
			if charging:
				var chg: float = float(court.get("charge"))
				var ideal: float = float(court.call("current_ideal_power"))
				var ph: float = float(court.call("current_perfect_half"))
				if absf(chg - ideal) <= ph:
					r_col = C_GREEN
				elif absf(chg - ideal) <= ideal * 0.12 + 0.055:
					r_col = Color(0.62, 1.0, 0.36, 1.0)
			draw_arc(sp, 15.0, 0.0, TAU, 36, Color(0.02, 0.03, 0.05, 0.85), 4.0, true)
			draw_arc(sp, 15.0, 0.0, TAU, 36, r_col, 2.2, true)
			draw_circle(sp, 2.6, r_col)
			if bool(court.call("is_aiming_bank")):
				_text(sp + Vector2(20, -14), "打板点", 14, C_GOLD)

	# ---------- 底部投篮力度条 ----------
	var m_panel := Rect2(cx - 240.0, h - 188.0, 480.0, 114.0)
	_panel(m_panel, C_GREEN if bool(court.get("charging")) else C_ORANGE)
	_text(m_panel.position + Vector2(16, 26), "出手力度条", 15, C_WHITE)
	if bool(court.get("shot_money")) and not bool(court.get("finished")):
		_text(m_panel.position + Vector2(m_panel.size.x - 186, 26), "彩球×2分！甜区松手", 14, C_GOLD)
	else:
		_text(m_panel.position + Vector2(m_panel.size.x - 166, 26), "在绿色甜区松手最准", 14, Color(0.72, 0.86, 0.78, 1.0))

	var bar := Rect2(m_panel.position.x + 20.0, m_panel.position.y + 40.0, m_panel.size.x - 40.0, 22.0)
	draw_rect(bar, Color(0.10, 0.13, 0.19, 0.95))
	var ideal_p: float = float(court.call("current_ideal_power"))
	var sw_h: float = float(court.call("current_sweet_half"))
	var pf_h: float = float(court.call("current_perfect_half"))
	var sweet_x: float = bar.position.x + clampf(ideal_p - sw_h, 0.0, 1.0) * bar.size.x
	var sweet_w: float = clampf(ideal_p + sw_h, 0.0, 1.0) * bar.size.x - (sweet_x - bar.position.x)
	var pf_x: float = bar.position.x + clampf(ideal_p - pf_h, 0.0, 1.0) * bar.size.x
	var pf_w: float = clampf(ideal_p + pf_h, 0.0, 1.0) * bar.size.x - (pf_x - bar.position.x)
	draw_rect(Rect2(sweet_x, bar.position.y, sweet_w, bar.size.y), Color(0.20, 0.72, 0.34, 0.55))
	draw_rect(Rect2(pf_x, bar.position.y, pf_w, bar.size.y), C_GREEN)
	draw_rect(bar, Color(0.65, 0.78, 0.90, 0.8), false, 1.2)

	var chg_v: float = float(court.get("charge")) if bool(court.get("charging")) else -1.0
	if chg_v >= 0.0:
		draw_rect(Rect2(bar.position.x, bar.position.y, bar.size.x * chg_v, bar.size.y), Color(1.0, 0.62, 0.18, 0.48))
		var nx: float = bar.position.x + chg_v * bar.size.x
		var in_pf: bool = absf(chg_v - ideal_p) <= pf_h
		draw_rect(Rect2(nx - 2.0, bar.position.y - 6.0, 4.0, bar.size.y + 12.0), C_GREEN if in_pf else C_WHITE)
	else:
		var mark_x: float = bar.position.x + ideal_p * bar.size.x
		draw_line(Vector2(mark_x, bar.position.y + bar.size.y + 2.0), Vector2(mark_x, bar.position.y + bar.size.y + 7.0), C_GREEN, 2.0)
		_text(m_panel.position + Vector2(16, 102), "按住 左键 / 空格 蓄力 · 松开 出手（球随条上升）", 14, C_WHITE)
	if chg_v >= 0.0:
		_text(m_panel.position + Vector2(320, 102), "力度 %d%%" % int(round(chg_v * 100.0)), 14, C_GOLD)

	# 出手时机与进失反馈弹出字
	var pop_txt: String = str(court.get("release_feedback"))
	var pop_age: float = float(court.get("release_feedback_t"))
	if pop_txt != "" and pop_age < 2.2 and not bool(court.get("finished")):
		var a: float = clampf(1.3 - pop_age / 1.7, 0.0, 1.0)
		var col: Color = court.call("release_feedback_color") as Color
		col.a = a
		var fs: int = 26 if bool(court.get("shot_perfect")) else 21
		_center(cx, m_panel.position.y - 58.0, pop_txt, fs, col)
	var res_txt: String = str(court.get("result_popup"))
	var res_age: float = float(court.get("result_popup_t"))
	if res_txt != "" and res_age < 1.9 and not bool(court.get("finished")):
		var rc: Color = C_GOLD if res_txt.begins_with("空") or res_txt.begins_with("打板") or res_txt.begins_with("连") or res_txt.begins_with("完") else Color(1.0, 0.78, 0.52, 1.0)
		rc.a = clampf(1.4 - res_age / 1.4, 0.0, 1.0)
		_center(cx, m_panel.position.y - 98.0, res_txt, 26, rc)

	# ---------- 左上操作图例（避开提示条 y<=98 与小地图/记分牌） ----------
	var help_r := Rect2(20.0, 110.0, 306.0, 156.0)
	_panel(help_r, C_CYAN, Color(0.04, 0.06, 0.10, 0.78))
	var lines: Array[String] = [
		"鼠标：移动瞄准点 / 右键回正",
		"左键 / 空格：按住蓄力，松开出手",
		"1 自由练习    2 三分大赛(60秒)",
		"WASD 走位 · Q 跳点（E 不动）",
		"R：练习中要球    Tab：释放鼠标",
		"Esc：收起球离场",
	]
	for i in range(lines.size()):
		_text(help_r.position + Vector2(12, 25 + float(i) * 22.0), lines[i], 14, C_WHITE if i < 2 else Color(0.82, 0.88, 0.95, 1.0))

	# ---------- 完赛结算面板 ----------
	if bool(court.get("finished")) and mode == "contest":
		draw_rect(Rect2(Vector2.ZERO, Vector2(w, h)), Color(0.0, 0.0, 0.0, 0.46))
		var res_d: Dictionary = court.get("result_data") as Dictionary
		var r_card := Rect2(cx - 290.0, h * 0.5 - 225.0, 580.0, 430.0)
		_panel(r_card, C_GOLD, Color(0.05, 0.07, 0.13, 0.95))
		_center(cx, r_card.position.y + 48.0, "三分大赛 · 完赛结算", 28, C_ORANGE)
		var final_s: int = int(res_d.get("score", 0))
		_center(cx, r_card.position.y + 128.0, "%d 分" % final_s, 58, C_WHITE)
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

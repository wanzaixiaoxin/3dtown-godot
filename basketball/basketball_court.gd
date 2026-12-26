# ref: GF1, GF3, GF10 | 街角篮球场与投篮小游戏：空地半场建造、抛物线+篮筐圆环/篮板物理、2K/街头篮球式甜区蓄力与 25 球三分大赛
extends Node3D

const HUD_SCRIPT = preload("res://basketball/basketball_hud.gd")

const COURT_CENTER := Vector2(-30.0, 80.0)
const COURT_W: float = 16.0
const COURT_D: float = 16.8
const COURT_Y: float = 0.06
const RIM_H: float = 3.05
const BALL_R: float = 0.12
const GRAVITY: float = 9.81
const RIM_LOCAL := Vector3(0.0, RIM_H, -6.5)
const BOARD_LOCAL_Z: float = -6.88
const RING_CIRCLE_R: float = 0.232
const RIM_TUBE_R: float = 0.014
const SCORE_HOLE_R: float = 0.104
const CONTEST_DURATION: float = 60.0
const CHARGE_RATE: float = 0.95
const RETURN_DUR: float = 0.36
const BEST_PATH: String = "user://basketball_best.json"

# 5 个三分大赛球架点 + 第 6 个罚球线点（仅练习模式可选）；局部坐标相对场地原点 (-30, 0, 80)
const SPOTS: Array = [
	{"pos": Vector3(-6.65, 0.0, -6.2), "name": "左底角三分", "pts": 3},
	{"pos": Vector3(-4.77, 0.0, -1.73), "name": "左翼45°三分", "pts": 3},
	{"pos": Vector3(0.0, 0.0, 0.25), "name": "弧顶三分", "pts": 3},
	{"pos": Vector3(4.77, 0.0, -1.73), "name": "右翼45°三分", "pts": 3},
	{"pos": Vector3(6.65, 0.0, -6.2), "name": "右底角三分", "pts": 3},
	{"pos": Vector3(0.0, 0.0, -2.275), "name": "罚球线中投", "pts": 2},
]

var active_minigame: bool = false
var mode: String = "practice"
var score: int = 0
var shots_taken: int = 0
var makes: int = 0
var streak: int = 0
var best_streak: int = 0
var contest_time: float = CONTEST_DURATION
var buzzer_pending: bool = false
var finished: bool = false
var result_data: Dictionary = {}
var rack_idx: int = 0
var ball_in_rack: int = 0
var rack_ball_results: Array = []
var shot_money: bool = false
var shot_perfect: bool = false
var charging: bool = false
var charge: float = 0.0
var release_feedback: String = ""
var release_feedback_t: float = 99.0
var result_popup: String = ""
var result_popup_t: float = 99.0

var _player: CharacterBody3D = null
var _ball_node: MeshInstance3D = null
var _net_pivot: Node3D = null
var _sign_label: Label3D = null
var _net_node: MeshInstance3D = null
var _rim_node: MeshInstance3D = null
var _struct_mm: MultiMeshInstance3D = null
var _surface_node: MeshInstance3D = null
var _hud_layer: CanvasLayer = null
var _hud_ctrl: Control = null

var _rim_w: Vector3 = Vector3.ZERO
var _board_z_w: float = 0.0
var _board_aabb: AABB = AABB()
var _pole_aabb: AABB = AABB()

var _ball_pos: Vector3 = Vector3.ZERO
var _ball_vel: Vector3 = Vector3.ZERO
var _ball_state: String = "rest" # rest / held / flying / returning
var _flight_t: float = 0.0
var _ground_hit: bool = false
var _ground_time: float = 0.0
var _goal_scored: bool = false
var _touched_rim: bool = false
var _touched_board: bool = false
var _return_t: float = 0.0
var _return_from: Vector3 = Vector3.ZERO
var _pending_spot_move: bool = false
var _practice_spot: int = 2

var _perfects: int = 0
var _money_pts: int = 0
var _shot_pts: int = 2
var _shot_money: bool = false
var _bank_guide: bool = false
var _bank_guide_used: bool = false
var _bank_target: Vector3 = Vector3.ZERO
var _charge_time_held: float = 0.0
var _dribble_t: float = 0.0
var _dribble_sin_prev: float = 0.0
var _dribble_snd_cd: float = 0.0
var _free_look_lock_t: float = 0.0
var _pump_anim_t: float = 0.0
var _contest_override: float = -1.0
var _npcs_ref: Node = null
var _fb_rating: String = ""
var _fb_rating_en: String = ""
var _fb_type: String = ""
var _fb_open: String = ""
var _fb_open_good: bool = true
var _fb_result: String = ""
var _charge_over_t: float = 0.0
var _charge_buffered: bool = false

var _best_score: int = 0
var _best_streak_saved: int = 0
var _last_mode: String = "practice"
var _net_kick: float = 0.0
var _net_phase: float = 0.0
var _rim_sfx_cd: float = 0.0

var _sfx_bounce: AudioStreamWAV = null
var _sfx_rim: AudioStreamWAV = null
var _sfx_board: AudioStreamWAV = null
var _sfx_swish: AudioStreamWAV = null
var _sfx_chime: AudioStreamWAV = null
var _sfx_players_2d: Array[AudioStreamPlayer] = []
var _sfx_players_3d: Array[AudioStreamPlayer3D] = []
var _sfx_idx_2d: int = 0
var _sfx_idx_3d: int = 0


func _ready() -> void:
	position = Vector3(COURT_CENTER.x, 0.0, COURT_CENTER.y)
	_rim_w = to_global(RIM_LOCAL)
	_board_z_w = to_global(Vector3(0.0, 0.0, BOARD_LOCAL_Z)).z
	_board_aabb = AABB(Vector3(_rim_w.x - 0.915, RIM_H - 0.15, _board_z_w - 0.07), Vector3(1.83, 1.07, 0.07))
	_pole_aabb = AABB(to_global(Vector3(-0.14, 0.0, -7.8)), Vector3(0.28, 4.1, 0.3))

	_build_court_surface()
	_build_structures()
	_build_rim_and_net()
	_build_ball()
	_build_static_bodies()
	_build_audio()
	_build_hud()
	_load_best()

	Placement.register("basketball_hoop", AABB(to_global(Vector3(-0.6, 0.0, -8.25)), Vector3(1.2, 4.1, 1.65)))

	_gamestate_connect()
	_player = get_parent().get_node_or_null("Player") as CharacterBody3D
	_place_rest_ball()


func _gamestate_connect() -> void:
	GameState.view_changed.connect(_on_view_changed)
	GameState.inspector_toggled.connect(_on_inspector_toggled)


func _on_view_changed(m: int) -> void:
	if m != GameState.ViewMode.FP and active_minigame:
		exit_minigame()


func _on_inspector_toggled(open: bool) -> void:
	if open and active_minigame:
		exit_minigame()


func get_court_center_global() -> Vector2:
	return COURT_CENTER


func get_rim_global() -> Vector3:
	return _rim_w


func get_view_camera() -> Camera3D:
	if _player != null:
		return _player.get("camera") as Camera3D
	return get_viewport().get_camera_3d()


func is_minigame_active() -> bool:
	return active_minigame


# ---------------------------------------------------------------------------
# 建模：球场涂装贴图（1 DC）+ 结构 MultiMesh（1 DC）+ 篮筐 Torus + 篮网 + 球
# ---------------------------------------------------------------------------
func _build_court_surface() -> void:
	var img: Image = _paint_court_image()
	var tex := ImageTexture.create_from_image(img)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.roughness = 0.88
	mat.metallic = 0.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var hw: float = COURT_W * 0.5
	var hd_s: float = -8.4
	var hd_n: float = 8.4
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var vs: Array[Vector3] = [
		Vector3(-hw, COURT_Y, hd_s), Vector3(hw, COURT_Y, hd_s),
		Vector3(hw, COURT_Y, hd_n), Vector3(-hw, COURT_Y, hd_n),
	]
	var uvs: Array[Vector2] = [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	for idx in [0, 1, 2, 0, 2, 3]:
		st.set_normal(Vector3.UP)
		st.set_uv(uvs[idx])
		st.add_vertex(vs[idx])
	st.generate_normals()
	_surface_node = MeshInstance3D.new()
	_surface_node.name = "CourtSurface"
	_surface_node.mesh = st.commit()
	_surface_node.material_override = mat
	_surface_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_surface_node.visibility_range_end = 130.0
	add_child(_surface_node)


func _lxz_to_px(lx: float, lz: float, w: int, h: int) -> Vector2i:
	var px: float = (lx + 8.0) / 16.0 * float(w - 1)
	var py: float = (lz + 8.4) / 16.8 * float(h - 1)
	return Vector2i(int(round(px)), int(round(py)))


func _fill_circle_px(img: Image, cx: float, cy: float, r: float, col: Color, fill: bool = true, thick: int = 4) -> void:
	var r_in: float = maxf(0.0, r - float(thick))
	var y0: int = int(cy - r - 1)
	var y1: int = int(cy + r + 1)
	for y in range(y0, y1 + 1):
		for x in range(int(cx - r - 1), int(cx + r + 2)):
			var d: float = Vector2(float(x) - cx, float(y) - cy).length()
			if (d <= r if fill else (d <= r and d >= r_in)):
				if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height():
					img.set_pixel(x, y, col)


func _line_px(img: Image, a: Vector2, b: Vector2, col: Color, thick: int = 4) -> void:
	var dist: float = a.distance_to(b)
	var steps: int = maxi(1, int(ceil(dist / 1.5)))
	for i in range(steps + 1):
		var p: Vector2 = a.lerp(b, float(i) / float(steps))
		var x0: int = int(p.x) - thick / 2
		var y0: int = int(p.y) - thick / 2
		img.fill_rect(Rect2i(x0, y0, thick, thick), col)


func _court_line(img: Image, p0: Vector2, p1: Vector2, col: Color, thick: int = 4) -> void:
	var w: int = img.get_width()
	var h: int = img.get_height()
	var a: Vector2i = _lxz_to_px(p0.x, p0.y, w, h)
	var b: Vector2i = _lxz_to_px(p1.x, p1.y, w, h)
	_line_px(img, Vector2(a), Vector2(b), col, thick)


func _arc_court(img: Image, center_xz: Vector2, radius: float, a0: float, a1: float, col: Color, thick: int = 4) -> void:
	# 角度定义：0 = 向街心（局部 +z），正角度向 +x（东/右手边）
	var n: int = maxi(24, int(absf(a1 - a0) * radius * 2.2))
	for i in range(n + 1):
		var a: float = lerpf(a0, a1, float(i) / float(n))
		var p: Vector2 = center_xz + Vector2(sin(a), cos(a)) * radius
		var q: Vector2i = _lxz_to_px(p.x, p.y, img.get_width(), img.get_height())
		img.fill_rect(Rect2i(q.x - thick / 2, q.y - thick / 2, thick, thick), col)


func _paint_court_image() -> Image:
	var w: int = 1024
	var h: int = 1075
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var blue := Color(0.13, 0.28, 0.43, 1.0)
	var terra := Color(0.72, 0.29, 0.20, 1.0)
	var line_c := Color(0.94, 0.95, 0.96, 1.0)
	img.fill(blue)

	# 外圈暗边与场内沥青颗粒感
	img.fill_rect(Rect2i(0, 0, w, 12), Color(0.08, 0.18, 0.29, 1.0))
	img.fill_rect(Rect2i(0, h - 12, w, 12), Color(0.08, 0.18, 0.29, 1.0))
	img.fill_rect(Rect2i(0, 0, 12, h), Color(0.08, 0.18, 0.29, 1.0))
	img.fill_rect(Rect2i(w - 12, 0, 12, h), Color(0.08, 0.18, 0.29, 1.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 8801
	for i in range(5200):
		var sx: int = rng.randi_range(12, w - 14)
		var sy: int = rng.randi_range(12, h - 14)
		var c := Color(1, 1, 1, 1)
		c = blue.lightened(rng.randf_range(0.06, 0.18)) if i % 2 == 0 else blue.darkened(rng.randf_range(0.06, 0.16))
		img.fill_rect(Rect2i(sx, sy, 2, 2), c)

	# 三秒区（底线 z=-8.075，罚球线 z=-2.275，宽 4.9m）涂砖红色
	var k_tl: Vector2i = _lxz_to_px(-2.45, -8.075, w, h)
	var k_br: Vector2i = _lxz_to_px(2.45, -2.275, w, h)
	img.fill_rect(Rect2i(k_tl.x, k_tl.y, k_br.x - k_tl.x, k_br.y - k_tl.y), terra)

	# 场地边线（x=±7.8 底线 z=-8.075 南界 z=7.9）
	_court_line(img, Vector2(-7.8, -8.075), Vector2(7.8, -8.075), line_c, 5)
	_court_line(img, Vector2(-7.8, -8.075), Vector2(-7.8, 7.9), line_c, 5)
	_court_line(img, Vector2(7.8, -8.075), Vector2(7.8, 7.9), line_c, 5)
	_court_line(img, Vector2(-7.8, 7.9), Vector2(7.8, 7.9), line_c, 5)

	# 三秒区白线与罚球圈（罚球圆心 (0, -2.275)，半径 1.8m）
	_court_line(img, Vector2(-2.45, -8.075), Vector2(-2.45, -2.275), line_c, 5)
	_court_line(img, Vector2(2.45, -8.075), Vector2(2.45, -2.275), line_c, 5)
	_court_line(img, Vector2(-2.45, -2.275), Vector2(2.45, -2.275), line_c, 5)
	_arc_court(img, Vector2(0.0, -2.275), 1.8, -PI * 0.5, PI * 0.5, line_c, 4)
	# 三秒区两侧站位短线刻度
	for dz in [-6.6, -5.2, -3.8]:
		_court_line(img, Vector2(-2.45, dz), Vector2(-2.05, dz), line_c, 4)
		_court_line(img, Vector2(2.05, dz), Vector2(2.45, dz), line_c, 4)

	# 三分线：6.75m 弧 + 两侧底角直段（x=±6.6）
	var rim_xz := Vector2(0.0, -6.5)
	_arc_court(img, rim_xz, 6.75, -1.305, 1.305, line_c, 5)
	var corner_z: float = -6.5 + cos(1.305) * 6.75
	_court_line(img, Vector2(-6.6, -8.075), Vector2(-6.6, corner_z), line_c, 5)
	_court_line(img, Vector2(6.6, -8.075), Vector2(6.6, corner_z), line_c, 5)
	# 合理冲撞区小弧（半径 1.25m）
	_arc_court(img, rim_xz, 1.25, -PI * 0.5, PI * 0.5, line_c, 3)

	# 南端中圈半弧 + 地面涂字 STREETBALL + 橙色徽标圆环
	_arc_court(img, Vector2(0.0, 7.9), 1.8, PI, TAU, line_c, 4)
	_draw_block_text(img, "STREETBALL", Vector2(-4.1, 2.5), 0.12, Color(0.90, 0.92, 0.95, 0.92))
	_arc_court(img, Vector2(0.0, 1.2), 1.15, 0.0, TAU, Color(1.0, 0.62, 0.18, 0.85), 4)

	# 6 个推荐投篮点地面小圆标
	for i in range(SPOTS.size()):
		var sp: Vector3 = (SPOTS[i] as Dictionary)["pos"] as Vector3
		var cp: Vector2i = _lxz_to_px(sp.x, sp.z, w, h)
		_fill_circle_px(img, float(cp.x), float(cp.y), 22.0, Color(1.0, 0.68, 0.22, 0.85), false, 3)
	return img


func _draw_block_text(img: Image, text: String, origin_xz: Vector2, scale_m: float, col: Color) -> void:
	var glyphs: Dictionary = {
		"S": [".###.", "#...#", "#....", ".###.", "....#", "#...#", ".###."],
		"T": ["#####", "..#..", "..#..", "..#..", "..#..", "..#..", "..#.."],
		"R": ["####.", "#...#", "#...#", "####.", "#.#..", "#..#.", "#...#"],
		"E": ["#####", "#....", "#....", "####.", "#....", "#....", "#####"],
		"B": ["####.", "#...#", "#...#", "####.", "#...#", "#...#", "####."],
		"A": [".###.", "#...#", "#...#", "#####", "#...#", "#...#", "#...#"],
		"L": ["#....", "#....", "#....", "#....", "#....", "#....", "#####"],
		"3": ["####.", "....#", "....#", ".###.", "....#", "....#", "####."],
		"P": ["####.", "#...#", "#...#", "####.", "#....", "#....", "#...."],
	}
	var cell: Vector2 = origin_xz
	for ch_i in range(text.length()):
		var ch: String = text.substr(ch_i, 1)
		if glyphs.has(ch):
			var rows: Array = glyphs[ch] as Array
			for ry in range(7):
				var row_s: String = str(rows[ry])
				for rx in range(5):
					if row_s.substr(rx, 1) == "#":
						var wx: float = cell.x + float(rx) * scale_m * 1.2
						var wz: float = cell.y + float(ry) * scale_m * 1.2
						var p0: Vector2i = _lxz_to_px(wx, wz, img.get_width(), img.get_height())
						var sx_sz: int = int(ceil(scale_m * 1.2 / 16.0 * float(img.get_width()))) + 1
						var sz_sz: int = int(ceil(scale_m * 1.2 / 16.8 * float(img.get_height()))) + 1
						img.fill_rect(Rect2i(p0.x, p0.y, sx_sz, sz_sz), col)
		cell.x += scale_m * 6.8


func _build_structures() -> void:
	var boxes: Array = []
	# [center_local, size_local, color]
	boxes.append([Vector3(0, 0.26, -7.55), Vector3(1.15, 0.48, 1.35), Color(0.16, 0.18, 0.21)])
	boxes.append([Vector3(0, 2.05, -7.65), Vector3(0.22, 4.05, 0.22), Color(0.28, 0.31, 0.35)])
	boxes.append([Vector3(0, 3.35, -7.3), Vector3(0.14, 0.14, 0.78), Color(0.28, 0.31, 0.35)])
	boxes.append([Vector3(0, 3.435, -6.94), Vector3(1.86, 1.1, 0.08), Color(0.94, 0.95, 0.96)])
	boxes.append([Vector3(0, 3.435, -6.955), Vector3(1.94, 1.18, 0.06), Color(0.13, 0.16, 0.22)])
	# 篮板正面内框（橙色甜区框：中心高度 RIM_H+0.24，宽 0.59 高 0.45）与外框细线
	var bz_front: float = -6.893
	var sq_y: float = RIM_H + 0.24
	boxes.append([Vector3(0, sq_y + 0.225, bz_front), Vector3(0.62, 0.035, 0.012), Color(0.92, 0.32, 0.12)])
	boxes.append([Vector3(0, sq_y - 0.225, bz_front), Vector3(0.62, 0.035, 0.012), Color(0.92, 0.32, 0.12)])
	boxes.append([Vector3(-0.295, sq_y, bz_front), Vector3(0.035, 0.48, 0.012), Color(0.92, 0.32, 0.12)])
	boxes.append([Vector3(0.295, sq_y, bz_front), Vector3(0.035, 0.48, 0.012), Color(0.92, 0.32, 0.12)])
	# 篮筐挂接小支架
	boxes.append([Vector3(0, RIM_H - 0.03, -6.82), Vector3(0.12, 0.06, 0.18), Color(0.85, 0.28, 0.10)])

	# 围网立柱与上下横杆（北侧底线后 + 东西两侧局部，街球场半围合感）
	var fence_c := Color(0.15, 0.30, 0.25)
	for i in range(9):
		var fx: float = -8.4 + float(i) * 2.1
		boxes.append([Vector3(fx, 1.25, -8.65), Vector3(0.08, 2.5, 0.08), fence_c])
	for yy in [0.35, 1.2, 2.45]:
		boxes.append([Vector3(0, yy, -8.65), Vector3(16.9, 0.055, 0.055), fence_c])
	for side in [-1.0, 1.0]:
		for j in range(4):
			var fz: float = -8.6 + float(j) * 2.4
			boxes.append([Vector3(side * 8.45, 0.75, fz), Vector3(0.07, 1.5, 0.07), fence_c])
		boxes.append([Vector3(side * 8.45, 1.48, -5.0), Vector3(0.05, 0.05, 7.2), fence_c])
		boxes.append([Vector3(side * 8.45, 0.35, -5.0), Vector3(0.05, 0.05, 7.2), fence_c])

	# 场边休息木椅（西侧，不占 Placement 道路/树位，仅视觉 + 场地自有碰撞）
	for bz in [-0.5, 3.6]:
		boxes.append([Vector3(-9.0, 0.45, bz), Vector3(0.55, 0.08, 2.4), Color(0.48, 0.30, 0.17)])
		boxes.append([Vector3(-9.25, 0.78, bz), Vector3(0.08, 0.55, 2.4), Color(0.48, 0.30, 0.17)])
		for lz in [-0.95, 0.95]:
			boxes.append([Vector3(-9.0, 0.22, bz + lz), Vector3(0.48, 0.42, 0.09), Color(0.20, 0.21, 0.23)])

	# 场地入口广告牌（东侧 +x 朝向步行街来向）
	var sign_x: float = 7.6
	for pz in [6.2, 8.6]:
		boxes.append([Vector3(sign_x, 1.1, pz), Vector3(0.10, 2.2, 0.10), Color(0.20, 0.23, 0.28)])
	boxes.append([Vector3(sign_x, 2.35, 7.4), Vector3(0.12, 1.35, 3.0), Color(0.07, 0.13, 0.24)])

	# 场边散放几颗备用篮球造型盒（连同球网柱全部合批进一个 MultiMesh）
	boxes.append([Vector3(-8.85, 0.62, -0.4), Vector3(0.22, 0.22, 0.22), Color(0.85, 0.40, 0.14)])
	boxes.append([Vector3(-8.85, 0.62, 0.2), Vector3(0.22, 0.22, 0.22), Color(0.88, 0.44, 0.16)])

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE
	mm.mesh = bm
	mm.instance_count = boxes.size()
	for i in range(boxes.size()):
		var e: Array = boxes[i] as Array
		var sz: Vector3 = e[1] as Vector3
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(sz), e[0] as Vector3))
		mm.set_instance_color(i, e[2] as Color)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.68
	mat.metallic = 0.12
	_struct_mm = MultiMeshInstance3D.new()
	_struct_mm.name = "CourtStructures"
	_struct_mm.multimesh = mm
	_struct_mm.material_override = mat
	_struct_mm.visibility_range_end = 120.0
	add_child(_struct_mm)

	_sign_label = Label3D.new()
	_sign_label.text = "街角篮球场\nSTREETBALL\n按 E 上场投篮"
	_sign_label.font_size = 34
	_sign_label.pixel_size = 0.0105
	_sign_label.outline_size = 9
	_sign_label.modulate = Color(0.98, 0.86, 0.42, 1.0)
	_sign_label.outline_modulate = Color(0.03, 0.05, 0.10, 1.0)
	_sign_label.double_sided = true
	_sign_label.position = Vector3(sign_x + 0.08, 2.35, 7.4)
	_sign_label.rotation_degrees = Vector3(0, 90, 0)
	_sign_label.visibility_range_end = 85.0
	add_child(_sign_label)


func _build_rim_and_net() -> void:
	var torus := TorusMesh.new()
	torus.inner_radius = RING_CIRCLE_R - RIM_TUBE_R
	torus.outer_radius = RING_CIRCLE_R + RIM_TUBE_R
	torus.rings = 32
	torus.ring_segments = 12
	_rim_node = MeshInstance3D.new()
	_rim_node.name = "Rim"
	_rim_node.mesh = torus
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = Color(0.92, 0.30, 0.09, 1.0)
	rmat.roughness = 0.38
	rmat.metallic = 0.55
	_rim_node.material_override = rmat
	_rim_node.position = RIM_LOCAL
	_rim_node.visibility_range_end = 100.0
	add_child(_rim_node)

	# 篮网：12 根竖向螺旋菱格网带（单一 ArrayMesh，1 DC），挂在 NetPivot 上做进球摆动
	_net_pivot = Node3D.new()
	_net_pivot.name = "NetPivot"
	_net_pivot.position = Vector3(RIM_LOCAL.x, RIM_LOCAL.y - 0.01, RIM_LOCAL.z)
	add_child(_net_pivot)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var strands: int = 12
	var levels: int = 4
	var net_h: float = 0.40
	for s in range(strands):
		var a0: float = TAU * float(s) / float(strands)
		for lv in range(levels):
			var t0: float = float(lv) / float(levels)
			var t1: float = float(lv + 1) / float(levels)
			var r0: float = lerpf(RING_CIRCLE_R - 0.015, 0.115, pow(t0, 0.85))
			var r1: float = lerpf(RING_CIRCLE_R - 0.015, 0.115, pow(t1, 0.85))
			var twist: float = PI / float(strands)
			var p00: Vector3 = Vector3(cos(a0) * r0, -t0 * net_h, sin(a0) * r0)
			var p01: Vector3 = Vector3(cos(a0 + twist) * r0, -t0 * net_h, sin(a0 + twist) * r0)
			var p10: Vector3 = Vector3(cos(a0 + twist) * r1, -t1 * net_h, sin(a0 + twist) * r1)
			var p11: Vector3 = Vector3(cos(a0 + 2.0 * twist) * r1, -t1 * net_h, sin(a0 + 2.0 * twist) * r1)
			# 四边细条带（每个菱格画上下斜条）
			_add_ribbon(st, p00, p10, 0.008)
			_add_ribbon(st, p01, p10, 0.008)
			if lv == levels - 1:
				_add_ribbon(st, p10, p11, 0.008)
	_net_node = MeshInstance3D.new()
	_net_node.name = "Net"
	_net_node.mesh = st.commit()
	var nmat := StandardMaterial3D.new()
	nmat.albedo_color = Color(0.96, 0.97, 0.98, 1.0)
	nmat.roughness = 0.85
	nmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_net_node.material_override = nmat
	_net_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_net_node.visibility_range_end = 60.0
	_net_pivot.add_child(_net_node)


func _add_ribbon(st: SurfaceTool, a: Vector3, b: Vector3, half_w: float) -> void:
	var dir: Vector3 = (b - a)
	var side: Vector3 = dir.cross(Vector3.UP)
	if side.length() < 0.001:
		side = Vector3.RIGHT
	side = side.normalized() * half_w
	var v0: Vector3 = a - side
	var v1: Vector3 = a + side
	var v2: Vector3 = b + side
	var v3: Vector3 = b - side
	st.add_vertex(v0)
	st.add_vertex(v2)
	st.add_vertex(v1)
	st.add_vertex(v0)
	st.add_vertex(v3)
	st.add_vertex(v2)


func _build_ball() -> void:
	var sm := SphereMesh.new()
	sm.radius = BALL_R
	sm.height = BALL_R * 2.0
	sm.radial_segments = 24
	sm.rings = 12
	_ball_node = MeshInstance3D.new()
	_ball_node.name = "Ball"
	_ball_node.mesh = sm
	_ball_node.material_override = _make_ball_material()
	_ball_node.visibility_range_end = 70.0
	add_child(_ball_node)


func _make_ball_material() -> StandardMaterial3D:
	var img := Image.create(128, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.86, 0.40, 0.13, 1.0))
	for y in range(0, 64, 2):
		for x in range((y / 2) % 2, 128, 3):
			img.fill_rect(Rect2i(x, y, 1, 1), Color(0.76, 0.33, 0.10, 1.0))
	var seam := Color(0.10, 0.07, 0.05, 1.0)
	img.fill_rect(Rect2i(0, 31, 128, 2), seam)
	for u_x in [0, 64]:
		img.fill_rect(Rect2i(u_x, 0, 2, 64), seam)
	for x in range(128):
		var yy1: int = int(16.0 + sin(TAU * float(x) / 64.0) * 9.0)
		var yy2: int = int(48.0 - sin(TAU * float(x) / 64.0) * 9.0)
		img.fill_rect(Rect2i(x, yy1, 1, 2), seam)
		img.fill_rect(Rect2i(x, yy2, 1, 2), seam)
	var tex := ImageTexture.create_from_image(img)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.roughness = 0.8
	return mat


func _build_static_bodies() -> void:
	var body := StaticBody3D.new()
	body.name = "CourtBody"
	# 场地面层碰撞（玩家站到场面上）
	var slab_cs := CollisionShape3D.new()
	var slab_box := BoxShape3D.new()
	slab_box.size = Vector3(COURT_W, 0.12, COURT_D)
	slab_cs.shape = slab_box
	slab_cs.position = Vector3(0, 0.0, -0.4)
	body.add_child(slab_cs)
	# 篮架底座与立杆碰撞
	var pole_cs := CollisionShape3D.new()
	var pole_box := BoxShape3D.new()
	pole_box.size = Vector3(1.2, 4.2, 1.4)
	pole_cs.shape = pole_box
	pole_cs.position = Vector3(0, 2.1, -7.55)
	body.add_child(pole_cs)
	add_child(body)


# ---------------------------------------------------------------------------
# 音效：拍球/打铁/篮板/刷网/完美提示（纯合成 WAV，headless 不播放）
# ---------------------------------------------------------------------------
func _build_audio() -> void:
	_sfx_bounce = _synth_wav(_gen_bounce_samples())
	_sfx_rim = _synth_wav(_gen_rim_samples())
	_sfx_board = _synth_wav(_gen_board_samples())
	_sfx_swish = _synth_wav(_gen_swish_samples())
	_sfx_chime = _synth_wav(_gen_chime_samples())
	for i in range(4):
		var p2 := AudioStreamPlayer.new()
		add_child(p2)
		_sfx_players_2d.append(p2)
		var p3 := AudioStreamPlayer3D.new()
		p3.unit_size = 6.0
		add_child(p3)
		_sfx_players_3d.append(p3)


func _synth_wav(s: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(s.size() * 2)
	for i in range(s.size()):
		data.encode_s16(i * 2, int(round(clampf(s[i], -1.0, 1.0) * 32767.0)))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = 22050
	w.stereo = false
	w.data = data
	return w


func _gen_bounce_samples() -> PackedFloat32Array:
	var n: int = int(0.13 * 22050.0)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase: float = 0.0
	for i in range(n):
		var t: float = float(i) / 22050.0
		phase += TAU * lerpf(165.0, 58.0, minf(1.0, t / 0.06)) / 22050.0
		out[i] = (sin(phase) * 0.8 + sin(phase * 2.0) * 0.15) * exp(-t * 26.0)
	return out


func _gen_board_samples() -> PackedFloat32Array:
	var n: int = int(0.16 * 22050.0)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in range(n):
		var t: float = float(i) / 22050.0
		out[i] = (sin(TAU * 210.0 * t) * 0.5 + sin(TAU * 345.0 * t) * 0.35) * exp(-t * 22.0)
	return out


func _gen_rim_samples() -> PackedFloat32Array:
	var n: int = int(0.28 * 22050.0)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in range(n):
		var t: float = float(i) / 22050.0
		var env: float = minf(t * 300.0, 1.0) * exp(-t * 14.0)
		out[i] = (sin(TAU * 530.0 * t) * 0.38 + sin(TAU * 817.0 * t) * 0.3 + sin(TAU * 1290.0 * t) * 0.22) * env
	return out


func _gen_swish_samples() -> PackedFloat32Array:
	var n: int = int(0.26 * 22050.0)
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7731
	var lp: float = 0.0
	var hp_prev: float = 0.0
	for i in range(n):
		var t: float = float(i) / 22050.0
		var w: float = rng.randf_range(-1.0, 1.0)
		lp += 0.35 * (w - lp)
		var bp: float = lp - hp_prev * 0.5
		hp_prev = lp
		var env: float = sin(PI * clampf(t / 0.26, 0.0, 1.0)) * exp(-t * 5.0)
		out[i] = bp * env * 1.45
	return out


func _gen_chime_samples() -> PackedFloat32Array:
	var n: int = int(0.30 * 22050.0)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in range(n):
		var t: float = float(i) / 22050.0
		var f: float = 880.0 if t < 0.11 else 1320.0
		var env: float = minf(t * 50.0, 1.0) * exp(-t * 7.0)
		out[i] = sin(TAU * f * t) * env * 0.38
	return out


func _play_world_sfx(wav: AudioStreamWAV, pos: Vector3, gain: float, pitch: float = 1.0) -> void:
	if DisplayServer.get_name() == "headless" or not GameState.sound_enabled or wav == null:
		return
	var p: AudioStreamPlayer3D = _sfx_players_3d[_sfx_idx_3d % _sfx_players_3d.size()]
	_sfx_idx_3d += 1
	p.stream = wav
	p.global_position = pos
	p.pitch_scale = pitch
	p.volume_db = linear_to_db(maxf(GameState.volume, 0.001) * gain)
	p.play()


func _play_ui_sfx(wav: AudioStreamWAV, gain: float) -> void:
	if DisplayServer.get_name() == "headless" or not GameState.sound_enabled or wav == null:
		return
	var p: AudioStreamPlayer = _sfx_players_2d[_sfx_idx_2d % _sfx_players_2d.size()]
	_sfx_idx_2d += 1
	p.stream = wav
	p.pitch_scale = 1.0
	p.volume_db = linear_to_db(maxf(GameState.volume, 0.001) * gain)
	p.play()


func _build_hud() -> void:
	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "BasketballHUDLayer"
	_hud_layer.layer = 16
	add_child(_hud_layer)
	_hud_ctrl = HUD_SCRIPT.new() as Control
	_hud_ctrl.name = "BasketballHUD"
	_hud_layer.add_child(_hud_ctrl)
	_hud_ctrl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hud_ctrl.call("setup", self)
	_hud_layer.visible = false


func _load_best() -> void:
	_best_score = 0
	_best_streak_saved = 0
	if not GameState.persist_enabled or not FileAccess.file_exists(BEST_PATH):
		return
	var f: FileAccess = FileAccess.open(BEST_PATH, FileAccess.READ)
	if f == null:
		return
	var v: Variant = JSON.parse_string(f.get_as_text())
	if v is Dictionary:
		_best_score = int((v as Dictionary).get("best_score", 0))
		_best_streak_saved = int((v as Dictionary).get("best_streak", 0))


func _save_best() -> void:
	if not GameState.persist_enabled:
		return
	var f: FileAccess = FileAccess.open(BEST_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"best_score": _best_score, "best_streak": maxi(_best_streak_saved, best_streak)}))


# ---------------------------------------------------------------------------
# 进出投篮模式 / 模式与点位切换
# ---------------------------------------------------------------------------
func enter_minigame() -> bool:
	if active_minigame:
		return false
	if GameState.inspector_open or GameState.society_modal_open:
		return false
	_player = get_parent().get_node_or_null("Player") as CharacterBody3D
	if _player == null:
		return false
	var pp0: Vector3 = _player.global_position
	if Vector2(pp0.x - COURT_CENTER.x, pp0.z - COURT_CENTER.y).length() > 22.0:
		return false
	if GameState.view_mode != GameState.ViewMode.FP:
		GameState.set_view(GameState.ViewMode.FP)
	if GameState.dialog_active:
		GameState.close_dialog()
	GameState.set_sitting(false)

	active_minigame = true
	GameState.set_shooting_active(true)
	set_mode(_last_mode, true)
	_player.call("set_minigame_lock", true)
	_free_look_lock_t = 0.0
	_charge_time_held = 0.0
	_pump_anim_t = 0.0
	charging = false
	charge = 0.0
	shot_perfect = false
	release_feedback = ""
	result_popup = ""
	_reset_ball_to_hand()
	_hud_layer.visible = true
	_hud_ctrl.call("queue_redraw")
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	_play_ui_sfx(_sfx_chime, 0.35)
	return true


func exit_minigame() -> void:
	if not active_minigame:
		return
	active_minigame = false
	charging = false
	_charge_buffered = false
	charge = 0.0
	buzzer_pending = false
	_ball_vel = Vector3.ZERO
	GameState.set_shooting_active(false)
	_set_court_free_mode(false)
	if _player != null and is_instance_valid(_player):
		_player.call("set_minigame_lock", false)
	if _hud_layer != null:
		_hud_layer.visible = false
	_place_rest_ball()
	if GameState.view_mode == GameState.ViewMode.FP and not GameState.inspector_open and not GameState.society_modal_open:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func set_mode(new_mode: String, keep_internal: bool = false) -> void:
	if new_mode != "practice" and new_mode != "contest":
		return
	mode = new_mode
	_last_mode = new_mode
	score = 0
	shots_taken = 0
	makes = 0
	streak = 0
	best_streak = 0
	_perfects = 0
	_money_pts = 0
	finished = false
	result_data = {}
	buzzer_pending = false
	contest_time = CONTEST_DURATION
	rack_idx = 0
	ball_in_rack = 0
	rack_ball_results = []
	rack_ball_results.resize(25)
	rack_ball_results.fill(0)
	shot_money = false
	shot_perfect = false
	_pending_spot_move = false
	charging = false
	charge = 0.0
	charge_over_reset()
	release_feedback = ""
	result_popup = ""
	_charge_time_held = 0.0
	_pump_anim_t = 0.0
	_fb_rating = ""
	_fb_result = ""
	_set_court_free_mode(mode == "practice")
	if active_minigame:
		if mode == "contest":
			_move_player_to_current_spot()
		else:
			_player.call("set_minigame_lock", true)
		_reset_ball_to_hand()
	if not keep_internal and active_minigame and _hud_ctrl != null:
		_hud_ctrl.call("queue_redraw")


func _set_court_free_mode(v: bool) -> void:
	if _player != null and is_instance_valid(_player):
		_player.set("court_free_mode", v)


func charge_over_reset() -> void:
	_charge_over_t = 0.0


func _current_spot_index() -> int:
	if mode == "contest":
		return clampi(rack_idx, 0, 4)
	return clampi(_practice_spot, 0, 5)


func cycle_spot(step: int) -> void:
	if not active_minigame or mode != "practice" or finished:
		return
	if charging:
		return
	_practice_spot = posmod(_practice_spot + step, SPOTS.size())
	_charge_time_held = 0.0
	_pump_anim_t = 0.0
	_fb_rating = ""
	_fb_result = ""
	if _ball_state == "held" or _ball_state == "rest":
		_move_player_to_current_spot()
		_reset_ball_to_hand()
	else:
		_pending_spot_move = true


func current_ball_points() -> int:
	if mode == "contest":
		return 2 if _is_money_ball_now() else 1
	# 练习模式按玩家当前脚下与三分线/底角直线的真实位置判定 2 分或 3 分
	var l: Vector3 = to_local(_player.global_position) if _player != null else Vector3.ZERO
	var d_arc: float = Vector2(l.x - RIM_LOCAL.x, l.z - RIM_LOCAL.z).length()
	return 3 if (d_arc >= 6.75 or absf(l.x - RIM_LOCAL.x) >= 6.6) else 2


func _is_money_ball_now() -> bool:
	return mode == "contest" and ball_in_rack == 4


func current_spot_label() -> String:
	if mode == "contest":
		var idx_c: int = _current_spot_index()
		var sp_local: Vector3 = (SPOTS[idx_c] as Dictionary)["pos"] as Vector3
		var nm_c: String = str((SPOTS[idx_c] as Dictionary)["name"])
		var d_c: float = Vector2(sp_local.x - RIM_LOCAL.x, sp_local.z - RIM_LOCAL.z).length()
		return "球架 %d/5 · %s · 距离 %.2fm" % [rack_idx + 1, nm_c, d_c]
	var zone_s: String = "三分线外" if current_ball_points() == 3 else "三分线内"
	var cov_s: String = "空位" if contest_value() < 0.25 else "干扰"
	return "%s · 距篮 %.2fm · %d 分球 · %s" % [zone_s, _shot_horizontal_dist(), current_ball_points(), cov_s]


func _move_player_to_current_spot() -> void:
	if _player == null:
		return
	var idx: int = _current_spot_index()
	var sp_local: Vector3 = (SPOTS[idx] as Dictionary)["pos"] as Vector3
	var wp: Vector3 = to_global(Vector3(sp_local.x, COURT_Y + 0.83, sp_local.z))
	_player.call("teleport_to", wp, _rim_w)
	_player.call("set_minigame_lock", true)


func _fire_factor() -> float:
	return clampf(float(maxi(streak - 2, 0)) * 0.2, 0.0, 1.0)


func _shot_horizontal_dist() -> float:
	if _player == null:
		return 6.5
	var dx: float = _player.global_position.x - _rim_w.x
	var dz: float = _player.global_position.z - _rim_w.z
	return sqrt(dx * dx + dz * dz)


# ---------- 2K 防守干扰（附近 2.6m 内路人/店主越近干扰越大） ----------
func contest_value() -> float:
	if _contest_override >= 0.0:
		return _contest_override
	if _npcs_ref == null and get_parent() != null:
		_npcs_ref = get_parent().get_node_or_null("NPCs")
	if _npcs_ref == null or _player == null:
		return 0.0
	var humans: Variant = _npcs_ref.get("_humans")
	if not (humans is Array):
		return 0.0
	var my_p: Vector3 = _player.global_position
	var min_d: float = 99.0
	for h_it in humans as Array:
		var h: Dictionary = h_it as Dictionary
		if not bool(h.get("active", false)) or bool(h.get("indoors", false)) or bool(h.get("ghost", false)):
			continue
		if str(h.get("state", "")) == "sit":
			continue
		var hp: Vector2 = h["pos"] as Vector2
		var dd: float = Vector2(hp.x - my_p.x, hp.y - my_p.z).length()
		min_d = minf(min_d, dd)
	return clampf((2.6 - min_d) / 2.0, 0.0, 1.0)


# ---------- 2K 投篮条参数：甜区位置随距离上移，甜区宽度随射程收窄、受干扰缩窄 ----------
func current_ideal_power() -> float:
	return ideal_power_for_distance(_shot_horizontal_dist())


func ideal_power_for_distance(d: float) -> float:
	# 模拟起跳-举球-出手点节奏：近投甜区靠前(低)，远投举到更高更晚的位置
	return clampf(0.45 + (d - 4.2) * 0.027, 0.43, 0.84)


func current_sweet_half() -> float:
	var d: float = _shot_horizontal_dist()
	var base_h: float
	if d <= 3.2:
		base_h = 0.070
	elif d <= 6.2:
		base_h = lerpf(0.070, 0.058, (d - 3.2) / 3.0)
	elif d <= 8.2:
		base_h = lerpf(0.058, 0.046, (d - 6.2) / 2.0)
	else:
		base_h = lerpf(0.046, 0.028, clampf((d - 8.2) / 5.0, 0.0, 1.0))
	return base_h * (1.0 - contest_value() * 0.28) * (1.0 + 0.14 * _fire_factor())


func current_perfect_half() -> float:
	# 完美绿核约占甜区宽度的 36%（2K 绿窗比例），并随甜区一起受距离与干扰缩放
	return current_sweet_half() * 0.36


func _shot_type_label() -> String:
	var d: float = _shot_horizontal_dist()
	if d < 2.6:
		return "篮下抛投"
	if d < 4.5:
		return "急停中投"
	if current_ball_points() == 3:
		return "三分跳投"
	return "中距离跳投"


func release_feedback_color() -> Color:
	if shot_perfect:
		return Color(0.25, 1.0, 0.48, 1.0)
	if release_feedback.begins_with("稍") or release_feedback.begins_with("甜区"):
		return Color(1.0, 0.82, 0.30, 1.0)
	return Color(1.0, 0.48, 0.28, 1.0)


# 供 HUD 读取的 2K Shot Feedback 数据
func fb_info() -> Dictionary:
	return {
		"active": release_feedback != "" and release_feedback_t < 2.6 and not finished,
		"rating": _fb_rating, "en": _fb_rating_en, "type": _fb_type,
		"open": _fb_open, "open_good": _fb_open_good, "result": _fb_result,
		"color": release_feedback_color(),
	}


# ---------------------------------------------------------------------------
# 输入处理（_input 优先于 player/interaction 的 _unhandled_input，投篮态下吞掉相关按键）
# ---------------------------------------------------------------------------
func _input(event: InputEvent) -> void:
	if not active_minigame:
		return
	if event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED and _free_look_lock_t <= 0.0 and not charging and _player != null:
			# 自由练习找位置时鼠标自由看路；起跳投篮后镜头自动对筐
			var cy: float = float(_player.get("_yaw")) - mm.relative.x * 0.0022
			var cp: float = float(_player.get("_pitch")) - mm.relative.y * 0.0022
			_player.call("set_look_angles", cy, clampf(cp, -1.25, 1.25))
			get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				if Input.get_mouse_mode() != Input.MOUSE_MODE_CAPTURED:
					var rects: Dictionary = _hud_ctrl.call("get_mode_button_rects") as Dictionary
					var pr: Rect2 = rects.get("practice", Rect2()) as Rect2
					var cr: Rect2 = rects.get("contest", Rect2()) as Rect2
					if pr.has_point(mb.position):
						set_mode("practice")
					elif cr.has_point(mb.position):
						set_mode("contest")
					else:
						Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
					get_viewport().set_input_as_handled()
					return
				start_charge()
				get_viewport().set_input_as_handled()
			else:
				if charging:
					release_shot()
				get_viewport().set_input_as_handled()
			return
	if event is InputEventKey:
		var key: InputEventKey = event as InputEventKey
		if key.echo:
			if key.keycode in [KEY_SPACE, KEY_F, KEY_1, KEY_2, KEY_Q, KEY_E, KEY_R, KEY_ESCAPE, KEY_TAB]:
				get_viewport().set_input_as_handled()
			return
		# 投篮键：F / 空格（与鼠标左键等价，2K Shoot Button）
		if key.keycode in [KEY_SPACE, KEY_F]:
			if key.pressed:
				start_charge()
			elif charging:
				release_shot()
			get_viewport().set_input_as_handled()
		elif key.pressed:
			match key.keycode:
				KEY_ESCAPE:
					exit_minigame()
				KEY_TAB:
					var next_m: Input.MouseMode = Input.MOUSE_MODE_VISIBLE if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED
					Input.set_mouse_mode(next_m)
				KEY_1:
					set_mode("practice")
				KEY_2:
					set_mode("contest")
				KEY_Q:
					cycle_spot(1)
				KEY_E:
					pass
				KEY_R:
					request_ball()
				_:
					return
			get_viewport().set_input_as_handled()


func start_charge() -> void:
	if not active_minigame or finished or buzzer_pending:
		return
	if _ball_state == "returning":
		_charge_buffered = true
		return
	if _ball_state != "held":
		return
	charging = true
	charge = 0.0
	_charge_time_held = 0.0
	charge_over_reset()
	shot_perfect = false
	_pump_anim_t = 0.0
	_free_look_lock_t = 1.6


func release_shot() -> void:
	if not charging or _ball_state != "held":
		charging = false
		return
	charging = false
	charge_over_reset()
	if _charge_time_held < 0.14:
		# 2K 投篮假动作（Pump Fake）：轻点虚举不投，不计出手也不耗球
		_pump_anim_t = 0.34
		_free_look_lock_t = 0.35
		_fb_rating = "投篮假动作"
		_fb_rating_en = "PUMP FAKE"
		_fb_type = _shot_type_label()
		_fb_open = "未出手"
		_fb_open_good = true
		_fb_result = "轻点虚晃 · 不消耗球数"
		release_feedback = "投篮假动作"
		release_feedback_t = 0.0
		charge = 0.0
		return
	_free_look_lock_t = 0.95
	_shoot_with_charge_value(charge)


func request_ball() -> void:
	if not active_minigame:
		return
	if mode == "practice" or _ball_state == "returning":
		_recall_ball_now()


func _recall_ball_now() -> void:
	charging = false
	charge = 0.0
	_charge_time_held = 0.0
	_bank_guide = false
	_bank_guide_used = false
	_ball_vel = Vector3.ZERO
	_ball_state = "held"
	_reset_shot_flags()


func _reset_shot_flags() -> void:
	_goal_scored = false
	_touched_rim = false
	_touched_board = false
	_ground_hit = false
	_ground_time = 0.0
	_flight_t = 0.0
	_bank_guide = false
	_bank_guide_used = false


func _hand_ball_pos() -> Vector3:
	return _hand_ball_pos_for(charge, charging)


func _hand_ball_pos_for(pose_charge: float, is_charge_pose: bool) -> Vector3:
	var cam: Camera3D = get_view_camera()
	if cam == null:
		return _rim_w + Vector3(0, -1.0, 6.0)
	var basis: Basis = cam.global_transform.basis
	var fwd_v: Vector3 = -basis.z
	var fwd: Vector3 = Vector3(fwd_v.x, 0.0, fwd_v.z).normalized()
	var right: Vector3 = basis.x
	right.y = 0.0
	right = right.normalized()
	var hold_h: float
	var hold_fwd: float
	var right_d: float
	if is_charge_pose:
		# 起跳举球：球在视野右前方由胸前举到出手点，不遮篮筐中心且大小自然
		var rise: float = clampf(pose_charge / maxf(current_ideal_power(), 0.25), 0.0, 1.0)
		var sm: float = rise * rise * (3.0 - 2.0 * rise)
		hold_h = lerpf(-0.46, 0.22, sm)
		hold_fwd = lerpf(0.70, 0.78, sm)
		right_d = lerpf(0.34, 0.28, sm)
	else:
		# 原地/行进间运球：体侧右下方拍球；假动作时快速虚举一下
		hold_h = -0.58 + absf(sin(_dribble_t)) * 0.24
		if _pump_anim_t > 0.0:
			var pt: float = clampf(_pump_anim_t / 0.34, 0.0, 1.0)
			hold_h += sin(pt * PI) * 0.24
		hold_fwd = 0.76
		right_d = 0.34
	return cam.global_position + fwd * hold_fwd + right * right_d + Vector3(0.0, hold_h, 0.0)


func _reset_ball_to_hand() -> void:
	_ball_state = "held"
	_ball_vel = Vector3.ZERO
	_return_t = 0.0
	_reset_shot_flags()
	shot_money = _is_money_ball_now()
	_update_held_pos()
	if _charge_buffered and active_minigame and not finished and not buzzer_pending:
		_charge_buffered = false
		start_charge()


func _update_held_pos() -> void:
	_ball_pos = _hand_ball_pos()
	if _ball_node != null:
		_ball_node.global_position = _ball_pos


func _place_rest_ball() -> void:
	_ball_state = "rest"
	_ball_vel = Vector3.ZERO
	_ball_pos = to_global(Vector3(1.2, COURT_Y + BALL_R, 2.2))
	if _ball_node != null:
		_ball_node.global_position = _ball_pos
		_ball_node.visible = GameState.view_mode != GameState.ViewMode.TOP


# ---------------------------------------------------------------------------
# 投篮出手与弹道计算
# ---------------------------------------------------------------------------
func _arc_velocity(p0: Vector3, pt: Vector3, apex_y: float) -> Vector3:
	var h1: float = maxf(apex_y - p0.y, 0.04)
	var h2: float = maxf(apex_y - pt.y, 0.04)
	var t_up: float = sqrt(2.0 * h1 / GRAVITY)
	var t_down: float = sqrt(2.0 * h2 / GRAVITY)
	var t: float = maxf(t_up + t_down, 0.05)
	return Vector3((pt.x - p0.x) / t, GRAVITY * t_up, (pt.z - p0.z) / t)


func _shoot_with_charge_value(p_val: float, forced_bank: bool = false) -> void:
	if _ball_state != "held":
		return
	_shot_money = (mode == "contest" and _is_money_ball_now())
	_shot_pts = current_ball_points()
	shot_money = _shot_money
	_launch_from_pos(_hand_ball_pos_for(p_val, true), p_val, current_ideal_power(), forced_bank, true)


func _launch_from_pos(release_pos: Vector3, p_val: float, ideal: float, bank_intent: bool, advance_contest: bool) -> void:
	var sweet_h: float = current_sweet_half()
	var pf_h: float = current_perfect_half()
	var err: float = clampf(p_val - ideal, -0.8, 0.6)
	shot_perfect = absf(err) <= pf_h
	_ball_pos = release_pos
	_ball_vel = Vector3.ZERO
	_reset_shot_flags()
	var d_h: float = Vector2(release_pos.x - _rim_w.x, release_pos.z - _rim_w.z).length()
	var target: Vector3
	var apex_y: float

	if bank_intent:
		# 打板物理回归路径（供自测直接验证篮板碰撞，游戏内正常出手为 2K 自动对筐）
		target = Vector3(_rim_w.x, RIM_H + 0.24 + err * 0.8, _board_z_w + BALL_R)
		_bank_guide = absf(err) <= sweet_h
		_bank_target = Vector3(_rim_w.x + clampf(err * 0.5, -0.03, 0.03), RIM_H, _rim_w.z)
		apex_y = maxf(release_pos.y, target.y) + 1.05
	else:
		# 2K 自动对筐：落点以篮心为基准，按出手时机早晚决定偏短/偏长与偏差大小
		var to_sh: Vector2 = Vector2(release_pos.x - _rim_w.x, release_pos.z - _rim_w.z)
		if to_sh.length() < 0.05:
			to_sh = Vector2(0.0, 1.0)
		else:
			to_sh = to_sh.normalized()
		var r2 := Vector2(-to_sh.y, to_sh.x)
		var far_over: float = maxf(0.0, d_h - 9.0)
		var pos_sens: float = (1.0 + maxf(0.0, d_h - 4.0) * 0.12) * (1.0 + far_over * 0.15) * (1.0 + contest_value() * 0.35)
		var along_off: float = 0.0
		var lat_off: float = 0.0
		if shot_perfect and far_over <= 0.0:
			# 常规射程绿窗（完美核）必进空心
			pass
		elif shot_perfect:
			# 超远射程即使节奏完美也有散布，不能百发百中
			var disp: float = far_over * 0.11
			along_off = randf_range(-1.0, 1.0) * disp
			lat_off = randf_range(-1.0, 1.0) * disp
		elif absf(err) <= sweet_h:
			# 甜区非完美：越靠甜心越准，靠近甜区边缘容易弹框
			var ratio: float = clampf((absf(err) - pf_h) / maxf(sweet_h - pf_h, 0.005), 0.0, 1.0)
			var mag: float = lerpf(0.05, 0.20, ratio * 0.6 + ratio * ratio * 0.4) * pos_sens
			along_off = -signf(err) * mag
			lat_off = randf_range(-0.035, 0.035) * pos_sens
		else:
			along_off = -signf(err) * (0.38 + (absf(err) - sweet_h) * 3.4) * pos_sens
			lat_off = randf_range(-1.0, 1.0) * (0.10 + absf(err) * 1.5) * pos_sens
		var base_xz := Vector2(_rim_w.x, _rim_w.z) + to_sh * along_off + r2 * lat_off
		target = Vector3(base_xz.x, RIM_H, base_xz.y)
		apex_y = maxf(release_pos.y, RIM_H) + (1.05 + d_h * 0.055 if d_h < 3.2 else 1.22 + d_h * 0.058)

	_ball_vel = _arc_velocity(release_pos, target, apex_y)
	_ball_state = "flying"
	shots_taken += 1

	# 2K Shot Feedback：时机评级 + 投篮类型 + 空位/干扰
	var contested_now: bool = contest_value() >= 0.25
	_fb_type = _shot_type_label()
	_fb_open = "干扰 CONTESTED" if contested_now else "空位 OPEN"
	_fb_open_good = not contested_now
	_fb_result = "球在空中…"
	if shot_perfect:
		_fb_rating = "完美出手"
		_fb_rating_en = "EXCELLENT" if d_h <= 9.0 else "EXCELLENT · 超远"
		release_feedback = "完美出手！"
	elif absf(err) <= sweet_h:
		if err < 0.0:
			_fb_rating = "稍早"
			_fb_rating_en = "Slightly Early"
			release_feedback = "稍早 · 偏短"
		else:
			_fb_rating = "稍晚"
			_fb_rating_en = "Slightly Late"
			release_feedback = "稍晚 · 偏长"
	elif err < 0.0:
		if err < -0.16:
			_fb_rating = "太早"
			_fb_rating_en = "Very Early"
		else:
			_fb_rating = "偏早"
			_fb_rating_en = "Early"
		release_feedback = _fb_rating + " · 力道偏小"
	else:
		if err > 0.16:
			_fb_rating = "太晚"
			_fb_rating_en = "Very Late"
		else:
			_fb_rating = "偏晚"
			_fb_rating_en = "Late"
		release_feedback = _fb_rating + " · 力道偏大"
	release_feedback_t = 0.0

	_charge_buffered = false
	if mode == "contest" and advance_contest:
		var idx_25: int = (shots_taken - 1) % 25
		if idx_25 >= 0 and idx_25 < rack_ball_results.size():
			rack_ball_results[idx_25] = 0
		ball_in_rack += 1
		if ball_in_rack >= 5:
			ball_in_rack = 0
			rack_idx = (rack_idx + 1) % 5
		shot_money = _is_money_ball_now()
		_pending_spot_move = true
	else:
		shot_money = false


# ---------------------------------------------------------------------------
# 仿真主循环：真实位移子步积分 + 篮板/圆环碰撞 + 穿框判分 + 自动回球 + 大赛计时
# ---------------------------------------------------------------------------
func _process(delta: float) -> void:
	# 篮网进球摆动（阻尼弹簧，低成本每帧更新）
	if _net_pivot != null:
		if _net_kick > 0.001 or _net_pivot.rotation.x != 0.0:
			_net_phase += delta * 26.0
			_net_kick = move_toward(_net_kick, 0.0, delta * 2.4)
			var k: float = _net_kick
			_net_pivot.scale = Vector3(1.0 - k * 0.14, 1.0 + k * 0.28, 1.0 - k * 0.14)
			_net_pivot.rotation.x = sin(_net_phase) * k * 0.24
		elif _net_pivot.scale != Vector3.ONE:
			_net_pivot.scale = Vector3.ONE
			_net_pivot.rotation = Vector3.ZERO

	# 俯视模式隐藏细件，控制 TOP 视角 Draw Call 增量 <= 2
	var small_vis: bool = GameState.view_mode != GameState.ViewMode.TOP
	if _net_node != null and _net_node.visible != small_vis:
		_net_node.visible = small_vis
	if _sign_label != null and _sign_label.visible != small_vis:
		_sign_label.visible = small_vis
	if _ball_node != null and not active_minigame and _ball_node.visible != small_vis:
		_ball_node.visible = small_vis

	release_feedback_t += delta
	result_popup_t += delta
	_rim_sfx_cd = maxf(0.0, _rim_sfx_cd - delta)
	_free_look_lock_t = maxf(0.0, _free_look_lock_t - delta)
	_pump_anim_t = maxf(0.0, _pump_anim_t - delta)
	_dribble_snd_cd = maxf(0.0, _dribble_snd_cd - delta)

	if not active_minigame:
		return
	if GameState.inspector_open or GameState.view_mode != GameState.ViewMode.FP or GameState.society_modal_open:
		exit_minigame()
		return

	if _ball_state == "held" and not charging:
		_dribble_t += delta * 8.2
		var ds_now: float = sin(_dribble_t)
		if _dribble_sin_prev > 0.0 and ds_now <= 0.0 and _dribble_snd_cd <= 0.0:
			_play_world_sfx(_sfx_bounce, _ball_pos, 0.22, randf_range(0.86, 0.96))
			_dribble_snd_cd = 0.25
		_dribble_sin_prev = ds_now
	if charging and _ball_state == "held":
		_charge_time_held += delta
		charge = minf(1.0, charge + CHARGE_RATE * delta)
		if charge >= 1.0:
			_charge_over_t += delta
			if _charge_over_t >= 0.16:
				release_shot()
	if _ball_state == "held":
		_update_held_pos()
	_update_camera_look(delta)
	if _hud_ctrl != null:
		_hud_ctrl.call("queue_redraw")


func _update_camera_look(dt: float = 0.016) -> void:
	if _player == null:
		return
	if mode == "practice" and not charging and _free_look_lock_t <= 0.0:
		return
	var cam: Camera3D = get_view_camera()
	if cam == null:
		return
	# 自动朝筐：视线落在篮筐上方一点，举球期快速正对、出手后余光看球
	var target: Vector3 = Vector3(_rim_w.x, RIM_H + 0.08, _rim_w.z)
	var d: Vector3 = (target - cam.global_position).normalized()
	var yaw: float = atan2(-d.x, -d.z)
	var pitch: float = asin(clampf(d.y, -1.0, 1.0))
	if mode == "practice":
		var cur_yaw: float = float(_player.get("_yaw"))
		var cur_pitch: float = float(_player.get("_pitch"))
		var rate: float = 15.0 if charging else 6.5
		_player.call("set_look_angles", lerp_angle(cur_yaw, yaw, minf(1.0, dt * rate)), lerpf(cur_pitch, pitch, minf(1.0, dt * rate)))
	else:
		_player.call("set_look_angles", yaw, pitch)


func _physics_process(delta: float) -> void:
	if not active_minigame:
		return
	_step_sim(minf(delta, 0.05))


func _step_sim(dt: float) -> void:
	if _mode_active_contest() and not finished:
		if contest_time > 0.0:
			contest_time = maxf(0.0, contest_time - dt)
			if contest_time <= 0.0:
				buzzer_pending = true

	if _ball_state == "flying":
		var n: int = maxi(1, int(ceil(dt / (1.0 / 480.0))))
		var h: float = dt / float(n)
		for i in range(n):
			_integrate_ball(h)
			if _ball_state != "flying":
				break
	elif _ball_state == "returning":
		_return_t += dt / RETURN_DUR
		if _return_t >= 1.0:
			_return_t = 0.0
			_ball_state = "held"
			_reset_shot_flags()
			if _pending_spot_move:
				_pending_spot_move = false
				if mode == "practice":
					_move_player_to_current_spot()
				elif not finished and shots_taken < 25 and contest_time > 0.0:
					_move_player_to_current_spot()
			_reset_ball_to_hand()
		else:
			var t: float = _return_t
			_ball_pos = _return_from.lerp(_hand_ball_pos(), t) + Vector3(0.0, sin(t * PI) * 0.45, 0.0)
	if _ball_node != null:
		_ball_node.global_position = _ball_pos
		_ball_node.visible = true

	# 大赛结束：计时耗尽或 25 球全部出手，且最后一球已出结果（不在空中）
	if _mode_active_contest() and not finished:
		var balls_done: bool = shots_taken >= 25
		if (contest_time <= 0.0 or balls_done) and _ball_state != "flying":
			_finish_contest()


func _mode_active_contest() -> bool:
	return mode == "contest"


func _integrate_ball(h: float) -> void:
	var prev: Vector3 = _ball_pos
	_ball_vel.y -= GRAVITY * h
	_ball_pos += _ball_vel * h
	_flight_t += h
	if _ground_hit:
		_ground_time += h

	# 1) 篮板碰撞（进球穿网后不再与框/板碰撞）
	if not _goal_scored:
		_collide_sphere_aabb(_board_aabb, 0.68, true)
		_collide_sphere_aabb(_pole_aabb, 0.65, false)
		_collide_rim_ring()

	# 2) 向下穿越篮筐水平面且球心在篮口内 -> 进球
	if not _goal_scored and prev.y > RIM_H and _ball_pos.y <= RIM_H and _ball_vel.y < 0.0:
		var f: float = (prev.y - RIM_H) / maxf(prev.y - _ball_pos.y, 1e-6)
		var c: Vector3 = prev.lerp(_ball_pos, f)
		var hr: float = Vector2(c.x - _rim_w.x, c.z - _rim_w.z).length()
		if hr < SCORE_HOLE_R:
			_on_goal()
			_ball_vel.x *= 0.2
			_ball_vel.z *= 0.2
			_ball_vel.y *= 0.65

	# 3) 进球穿网后自然下坠，落到网底即触发回球
	if _goal_scored and _ball_pos.y < RIM_H - 0.42:
		_start_ball_return()
		return

	# 4) 场地地面/草皮反弹与边界软反弹
	var gy: float = COURT_Y if _inside_court_slab(_ball_pos) else 0.0
	if _ball_pos.y < gy + BALL_R:
		_ball_pos.y = gy + BALL_R
		if _ball_vel.y < 0.0:
			var impact: float = absf(_ball_vel.y)
			_ball_vel.y = impact * 0.58
			_ball_vel.x *= 0.82
			_ball_vel.z *= 0.82
			if impact > 1.2:
				_play_world_sfx(_sfx_bounce, _ball_pos, clampf(impact / 9.0, 0.25, 0.9), randf_range(0.92, 1.08))
			if _ball_vel.y < 0.65:
				_ball_vel.y = 0.0
		if not _ground_hit:
			_ground_hit = true
			if not _goal_scored:
				result_popup = "三不沾…" if (not _touched_rim and not _touched_board) else "打铁弹出"
				_fb_result = "未中 · 三不沾" if (not _touched_rim and not _touched_board) else "未中 · 弹框而出"
				result_popup_t = 0.0
	if _ground_hit and absf(_ball_vel.y) < 0.05:
		_ball_vel.x = move_toward(_ball_vel.x, 0.0, h * 4.0)
		_ball_vel.z = move_toward(_ball_vel.z, 0.0, h * 4.0)

	# 场地四周软围栏挡球（高度 1.2m 以下不让球滚出球场太远）
	var loc: Vector3 = to_local(_ball_pos)
	var clamped_loc: Vector3 = loc
	clamped_loc.x = clampf(clamped_loc.x, -8.35, 8.35)
	clamped_loc.z = clampf(clamped_loc.z, -8.55, 8.25)
	if _ball_pos.y < 1.2 and (absf(clamped_loc.x - loc.x) > 0.001 or absf(clamped_loc.z - loc.z) > 0.001):
		_ball_pos = to_global(clamped_loc)
		if absf(clamped_loc.x - loc.x) > 0.001:
			_ball_vel.x = -_ball_vel.x * 0.5
		if absf(clamped_loc.z - loc.z) > 0.001:
			_ball_vel.z = -_ball_vel.z * 0.5

	if (not _goal_scored and _ground_hit and _ground_time > 0.55) or _flight_t > 3.6:
		_start_ball_return()


func _inside_court_slab(p: Vector3) -> bool:
	var l: Vector3 = to_local(p)
	return absf(l.x) <= COURT_W * 0.5 and l.z >= -8.8 and l.z <= 8.0


func _collide_sphere_aabb(box: AABB, restitution: float, is_board: bool) -> void:
	var qx: float = clampf(_ball_pos.x, box.position.x, box.position.x + box.size.x)
	var qy: float = clampf(_ball_pos.y, box.position.y, box.position.y + box.size.y)
	var qz: float = clampf(_ball_pos.z, box.position.z, box.position.z + box.size.z)
	var q := Vector3(qx, qy, qz)
	var d: Vector3 = _ball_pos - q
	var dist: float = d.length()
	if dist < BALL_R:
		var n: Vector3 = d / dist if dist > 1e-5 else Vector3(0, 0, 1)
		_ball_pos = q + n * (BALL_R + 0.002)
		var vn: float = _ball_vel.dot(n)
		if vn < 0.0:
			_ball_vel = (_ball_vel - (1.0 + restitution) * vn * n) * 0.9
			if is_board:
				_play_world_sfx(_sfx_board, q, clampf(absf(vn) / 8.0, 0.3, 0.9))
			else:
				_play_world_sfx(_sfx_bounce, q, 0.5, 1.2)
			if is_board:
				var first_touch: bool = not _touched_board
				_touched_board = true
				if first_touch and _bank_guide and not _bank_guide_used and not _goal_scored:
					_bank_guide_used = true
					# 甜区/完美打板：板面反弹后按真实落点弹道软入篮心
					var drop_apex: float = maxf(_ball_pos.y, RIM_H) + 0.20
					_ball_vel = _arc_velocity(_ball_pos, _bank_target, drop_apex)


func _collide_rim_ring() -> void:
	var hx: float = _ball_pos.x - _rim_w.x
	var hz: float = _ball_pos.z - _rim_w.z
	var hr: float = sqrt(hx * hx + hz * hz)
	var c: Vector3
	if hr < 1e-4:
		c = Vector3(_rim_w.x + RING_CIRCLE_R, _rim_w.y, _rim_w.z)
	else:
		c = Vector3(_rim_w.x + hx / hr * RING_CIRCLE_R, _rim_w.y, _rim_w.z + hz / hr * RING_CIRCLE_R)
	var d: Vector3 = _ball_pos - c
	var dist: float = d.length()
	var min_d: float = BALL_R + RIM_TUBE_R
	if dist < min_d and dist > 1e-5:
		var n: Vector3 = d / dist
		_ball_pos = c + n * (min_d + 0.001)
		var vn: float = _ball_vel.dot(n)
		if vn < 0.0:
			_ball_vel = (_ball_vel - (1.0 + 0.62) * vn * n)
			_ball_vel.x *= 0.88
			_ball_vel.z *= 0.88
			_touched_rim = true
			if _rim_sfx_cd <= 0.0 and absf(vn) > 0.7:
				_play_world_sfx(_sfx_rim, c, clampf(absf(vn) / 7.0, 0.3, 1.0), randf_range(0.92, 1.1))
				_rim_sfx_cd = 0.08


func _on_goal() -> void:
	_goal_scored = true
	makes += 1
	streak += 1
	best_streak = maxi(best_streak, streak)
	if shot_perfect:
		_perfects += 1
	var pts: int = _shot_pts
	score += pts
	if _shot_money:
		_money_pts += pts

	# 记录三分大赛该球结果
	if mode == "contest":
		var idx_25: int = shots_taken - 1
		if idx_25 >= 0 and idx_25 < rack_ball_results.size():
			rack_ball_results[idx_25] = 2 if _shot_money else 1

	_net_kick = 1.0
	_net_phase = 0.0
	var label: String
	if shot_perfect:
		label = "完美空心！ +%d" % pts if not _touched_board else "完美打板！ +%d" % pts
	elif not _touched_rim and not _touched_board:
		label = "空心入网 +%d" % pts
	elif _touched_board and not _touched_rim:
		label = "打板入筐 +%d" % pts
	else:
		label = "颠进 +%d" % pts
	result_popup = ("连中 x%d · " % streak if streak >= 3 else "") + label
	result_popup_t = 0.0
	_fb_result = ("完美绿窗 +%d" % pts if (shot_perfect and not _touched_rim and not _touched_board) else label)
	_play_world_sfx(_sfx_swish, _rim_w, 0.85, 1.0 if not _touched_rim else 0.9)
	if shot_perfect or streak % 3 == 0:
		_play_ui_sfx(_sfx_chime, 0.4)


func _start_ball_return() -> void:
	if mode == "contest" and not _goal_scored and _ball_state == "flying":
		var idx_m: int = shots_taken - 1
		if idx_m >= 0 and idx_m < rack_ball_results.size():
			rack_ball_results[idx_m] = -1
	_ball_state = "returning"
	_return_t = 0.0
	_return_from = _ball_pos
	_ball_vel = Vector3.ZERO
	charging = false
	charge = 0.0


func _finish_contest() -> void:
	finished = true
	buzzer_pending = false
	charging = false
	charge = 0.0
	var denom: int = maxi(shots_taken, 1)
	var acc: int = int(round(float(makes) / float(denom) * 100.0))
	var grade: String = "C"
	if score >= 26:
		grade = "S"
	elif score >= 21:
		grade = "A"
	elif score >= 14:
		grade = "B"
	var new_best: bool = score > _best_score
	if new_best:
		_best_score = score
	if best_streak > _best_streak_saved:
		_best_streak_saved = best_streak
	_save_best()
	result_data = {
		"score": score, "makes": makes, "shots": shots_taken, "accuracy": acc,
		"perfects": _perfects, "best_streak": best_streak, "money_pts": _money_pts,
		"grade": grade, "best": _best_score, "new_best": new_best,
	}
	result_popup = ""
	release_feedback = ""


# ---------------------------------------------------------------------------
# 自测 / 验证钩子：驱动真实物理与状态机，快照隔离不污染正常游戏状态
# ---------------------------------------------------------------------------
func _snapshot() -> Dictionary:
	return {
		"active": active_minigame, "mode": mode, "score": score, "shots": shots_taken, "makes": makes,
		"streak": streak, "best_streak": best_streak, "time": contest_time, "buzzer": buzzer_pending,
		"fin": finished, "res": result_data.duplicate(), "rack": rack_idx, "ball": ball_in_rack,
		"rack_res": rack_ball_results.duplicate(), "ball_state": _ball_state, "pos": _ball_pos, "vel": _ball_vel,
		"ret_t": _return_t, "pending": _pending_spot_move, "charging": charging, "charge": charge,
		"charge_held": _charge_time_held, "pump_t": _pump_anim_t, "lock_t": _free_look_lock_t, "cov_ov": _contest_override,
		"perfects": _perfects, "money_pts": _money_pts, "p_spot": _practice_spot, "shot_pts": _shot_pts,
		"shot_money": _shot_money, "popup": result_popup, "fb": release_feedback, "shot_perfect": shot_perfect,
		"fbr": _fb_result, "fbrating": _fb_rating,
	}


func _restore(snap_d: Dictionary) -> void:
	active_minigame = bool(snap_d["active"])
	mode = str(snap_d["mode"])
	score = int(snap_d["score"])
	shots_taken = int(snap_d["shots"])
	makes = int(snap_d["makes"])
	streak = int(snap_d["streak"])
	best_streak = int(snap_d["best_streak"])
	contest_time = float(snap_d["time"])
	buzzer_pending = bool(snap_d["buzzer"])
	finished = bool(snap_d["fin"])
	result_data = (snap_d["res"] as Dictionary).duplicate()
	rack_idx = int(snap_d["rack"])
	ball_in_rack = int(snap_d["ball"])
	rack_ball_results = (snap_d["rack_res"] as Array).duplicate()
	_ball_state = str(snap_d["ball_state"])
	_ball_pos = snap_d["pos"] as Vector3
	_ball_vel = snap_d["vel"] as Vector3
	_return_t = float(snap_d["ret_t"])
	_pending_spot_move = bool(snap_d["pending"])
	charging = bool(snap_d["charging"])
	charge = float(snap_d["charge"])
	_charge_time_held = float(snap_d["charge_held"])
	_pump_anim_t = float(snap_d["pump_t"])
	_free_look_lock_t = float(snap_d["lock_t"])
	_contest_override = float(snap_d["cov_ov"])
	_perfects = int(snap_d["perfects"])
	_money_pts = int(snap_d["money_pts"])
	_practice_spot = int(snap_d["p_spot"])
	_shot_pts = int(snap_d["shot_pts"])
	_shot_money = bool(snap_d["shot_money"])
	result_popup = str(snap_d["popup"])
	release_feedback = str(snap_d["fb"])
	shot_perfect = bool(snap_d["shot_perfect"])
	_fb_result = str(snap_d["fbr"])
	_fb_rating = str(snap_d["fbrating"])
	_reset_shot_flags()


func debug_sim_shot(spot_index: int, err_from_ideal: float, bank: bool = false) -> Dictionary:
	if _player == null:
		_player = get_parent().get_node_or_null("Player") as CharacterBody3D
	var snap: Dictionary = _snapshot()
	var saved_pp: Vector3 = _player.global_position if _player != null else Vector3.ZERO
	var saved_pv: Vector3 = _player.velocity if _player != null else Vector3.ZERO
	var saved_cam_basis: Basis = (_player.get_node("Camera3D") as Camera3D).global_transform.basis if _player != null else Basis.IDENTITY
	var saved_net_kick: float = _net_kick
	var saved_cov: float = _contest_override
	var sp_local: Vector3 = (SPOTS[clampi(spot_index, 0, 5)] as Dictionary)["pos"] as Vector3
	var stand_w: Vector3 = to_global(Vector3(sp_local.x, COURT_Y + 0.83, sp_local.z))

	mode = "practice"
	finished = false
	buzzer_pending = false
	score = 0
	shots_taken = 0
	makes = 0
	streak = 0
	_contest_override = 0.0
	if _player != null:
		_player.call("teleport_to", stand_w, _rim_w)
	_practice_spot = clampi(spot_index, 0, 5)
	if _player != null:
		(_player.get_node("Camera3D") as Camera3D).look_at(_rim_w, Vector3.UP)
	var ideal: float = current_ideal_power()
	charge = clampf(ideal + err_from_ideal, 0.0, 1.0)
	_charge_time_held = 0.6
	charging = false
	_ball_state = "held"
	_shoot_with_charge_value(charge, bank)

	var made_goal: bool = false
	var swish_clean: bool = false
	var steps: int = 0
	var touched_board: bool = false
	while steps < 1200:
		_step_sim(1.0 / 120.0)
		steps += 1
		if _goal_scored:
			made_goal = true
			if not _touched_rim and not _touched_board:
				swish_clean = true
		if _touched_board:
			touched_board = true
		if _ball_state == "returning" or _ball_state == "held":
			break
	var out: Dictionary = {
		"made": made_goal, "swish": swish_clean, "rim": _touched_rim, "board": touched_board,
		"perfect": shot_perfect, "score_delta": score, "steps": steps,
	}
	_contest_override = saved_cov
	_restore(snap)
	if _player != null:
		_player.global_position = saved_pp
		_player.velocity = saved_pv
		(_player.get_node("Camera3D") as Camera3D).global_transform.basis = saved_cam_basis
	_net_kick = saved_net_kick
	if _ball_node != null:
		_ball_node.global_position = _ball_pos
	return out


func _exit_tree() -> void:
	for p in _sfx_players_2d:
		if is_instance_valid(p):
			p.stop()
			p.stream = null
	for p3 in _sfx_players_3d:
		if is_instance_valid(p3):
			p3.stop()
			p3.stream = null

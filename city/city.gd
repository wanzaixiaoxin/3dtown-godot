# ref: GF1, GF2, GF5, GF7 | P2 全量移植冻结 GODOT_MAC_GDD.md 13
# ref: PF2, PF7 | 原型工程冻结快照 GODOT_MAC_GDD.md 7.1
# 520m 全量城市：Config.DISTRICTS 的 19 分区 + Config.LANDMARKS 地标
# 楼体全部合并进一个多 surface ArrayMesh（墙体 / 基座 / 屋面 / 设备 / 窗），
# 园林与街道立面仍走 MultiMesh。
# 引擎: Godot 4.7.2-stable
extends Node3D

@onready var blocks: MeshInstance3D = $Blocks
@onready var green: MultiMeshInstance3D = $Green
@onready var street_fronts: MultiMeshInstance3D = $StreetFronts
@onready var real_buildings: Node3D = $RealBuildings

const CORE_HALF: float = 70.0
# 古镇核心真实 GLB 民居带：三条 x 带 × 九段 z，约 54 候选点（避让后实际更少）
const ANCIENT_X_BANDS: Array[float] = [22.0, 38.0, 54.0]
const ANCIENT_Z_STEP: float = 16.0
const ANCIENT_Z_COUNT: int = 9

# 立面风格：层高 / 开间 / 窗尺寸 / 窗台高 / 底层高 / 顶部留白 / 亮灯比例
const STYLE_LOW: Dictionary = {
	"floor_h": 3.2, "bay": 3.2, "win_w": 1.5, "win_h": 1.5, "sill": 0.9,
	"base_h": 3.6, "top_margin": 1.0, "lit": 0.42,
	"key": "win_low", "lit_key": "win_low_lit",
}
const STYLE_MID: Dictionary = {
	"floor_h": 3.6, "bay": 3.6, "win_w": 2.3, "win_h": 2.0, "sill": 0.8,
	"base_h": 4.4, "top_margin": 1.4, "lit": 0.38,
	"key": "win_mid", "lit_key": "win_mid_lit",
}
const STYLE_HIGH: Dictionary = {
	"floor_h": 3.9, "bay": 3.4, "win_w": 2.9, "win_h": 3.0, "sill": 0.4,
	"base_h": 5.0, "top_margin": 1.6, "lit": 0.30,
	"key": "win_high", "lit_key": "win_high_lit",
}

# 合并网格的 surface 顺序（固定顺序便于对照 draw call）
const SURF_ORDER: Array[String] = [
	"plaster", "brick", "beige", "granite", "base", "roof", "tile_roof", "trim",
	"win_low", "win_low_lit", "win_mid", "win_mid_lit", "win_high", "win_high_lit", "screen", "amusement_glow",
]

var _surf: Dictionary = {}
var _groups: Dictionary = {}
var _plan_boxes: Array = []
var _win_tex: Dictionary = {}
var _lit_mats: Array[StandardMaterial3D] = []
var _amusement_glow_mat: ShaderMaterial
var _amusement_lights: Array[OmniLight3D] = []
var _window_quads: int = 0


func _ready() -> void:
	for group in ["green", "street"]:
		_groups[group] = []
	for key in SURF_ORDER:
		_surf[key] = Geo.new()
	# 地标必须先于分区占位：旧顺序下 3 座地标全部与分区框重叠被跳过，
	# Landmarks MultiMesh 为 0，城市天际线缺失。
	_generate_landmarks()
	_generate_districts()
	_generate_street_fronts()
	_build_blocks()
	_build_multimeshes()
	_build_real_ancient_houses()
	GameState.time_changed.connect(_apply_night)
	_apply_night(GameState.current_time)


# ---------- 真实 GLB 古镇民居（GF7 / G4） ----------
# 用已转换的 qhouse/House/老宅模型替换核心区纯几何体，保持 Placement 避让。
func _build_real_ancient_houses() -> void:
	if real_buildings == null:
		return
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = Config.CITY_SEED + 4242
	var placed: int = 0
	for side in [-1.0, 1.0]:
		for xi in range(ANCIENT_X_BANDS.size()):
			var x: float = float(side) * ANCIENT_X_BANDS[xi]
			for zi in range(ANCIENT_Z_COUNT):
				var z: float = (float(zi) - float(ANCIENT_Z_COUNT - 1) * 0.5) * ANCIENT_Z_STEP
				# 池塘 + 六角亭保留区，不摆民居
				if absf(x + 16.0) < 13.0 and absf(z - 10.0) < 16.0:
					continue
				var h: float = rng.randf_range(8.0, 12.0)
				# ANCIENT_HOUSES 前 12 项为老宅/商铺，后项为现代楼；这里只取老宅
				var file: String = Assets.ANCIENT_HOUSES[rng.randi_range(0, 11)]
				# 按模型实测包围盒推算占地：旧实现用随机 7~10m 的方框，
				# 框比模型实际占地小、又随机斜放，导致相邻老宅互相穿插。
				var mb: AABB = Assets.measure(file)
				# 限制面宽 ≤12m / 进深 ≤9m：只按高度缩放时 shop.glb（2.48×1.39）
				# 会被拉到 21m 宽，从 x=22 一直伸到 x=11，把步行街西侧店铺位全占掉。
				var s: float = minf(h / maxf(mb.size.y, 0.001),
					minf(12.0 / maxf(maxf(mb.size.x, mb.size.z), 0.001),
						9.0 / maxf(minf(mb.size.x, mb.size.z), 0.001)))
				var fw: float = maxf(mb.size.x, mb.size.z) * s
				var fd: float = minf(mb.size.x, mb.size.z) * s
				var quarter: int = rng.randi_range(0, 3)
				var yaw: float = float(quarter) * PI * 0.5
				var w: float = fw if quarter % 2 == 0 else fd
				var d: float = fd if quarter % 2 == 0 else fw
				var box: AABB = AABB(
					Vector3(x - w * 0.5, Config.GROUND_Y, z - d * 0.5),
					Vector3(w, h, d))
				if not Placement.is_free(box):
					continue
				# 模型原点不一定在占地中心：把包围盒中心对齐到格点
				var mc: Vector3 = mb.position + mb.size * 0.5
				var pos: Vector3 = Vector3(x, Config.GROUND_Y, z) - (Basis(Vector3.UP, yaw) * Vector3(mc.x, 0.0, mc.z)) * s
				var node: Node3D = Assets.instance_model(file, real_buildings,
					pos, yaw, h, "plaster")
				if node == null:
					continue
				node.name = "AncientHouse_%d" % placed
				Placement.register("ancient_%d" % placed, box)
				placed += 1
	print("CITY real_ancient_houses=", placed, " assets=", Assets.stats())


# ---------- 生成入口 ----------

func _generate_districts() -> void:
	for index in range(Config.DISTRICTS.size()):
		_generate_one_district(Config.DISTRICTS[index], index)
	# web 版 districts.js 的街坊填充：未被功能分区占用的内环街坊布置通用居住街坊
	_generate_infill_districts()

# 与 web 版 BLOCK_CENTERS 6×6 网格一致；中心 4 格留广场/池塘，外环奇数位留白
func _generate_infill_districts() -> void:
	var infill_index: int = 0
	for x in Config.BLOCK_CENTERS:
		for z in Config.BLOCK_CENTERS:
			if absf(x) < 75.0 and absf(z) < 75.0:
				continue
			var taken: bool = false
			for d in Config.DISTRICTS:
				if Vector2(float(d["x"]) - x, float(d["z"]) - z).length() < 12.0:
					taken = true
					break
			if taken:
				continue
			if absf(x) > 180.0 and absf(z) < 180.0 and infill_index % 2 == 1:
				infill_index += 1
				continue
			var s: float = 18.0 if (absf(x) > 180.0 or absf(z) > 180.0) else 78.0
			_generate_one_district({
				"key": "infill_%d" % infill_index, "x": x, "z": z, "w": s, "d": s,
				"kind": "infill", "tier": "low", "variant": infill_index,
			}, 1000 + infill_index)
			infill_index += 1
	print("CITY infill_blocks=", infill_index)

func _generate_one_district(district: Dictionary, index: int) -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = Config.CITY_SEED + index
	var center: Vector3 = Vector3(float(district["x"]), 0.0, float(district["z"]))
	var kind: String = str(district["kind"])
	var tier: String = str(district["tier"])
	var zone_w: float = float(district.get("w", Config.DISTRICT_SIZE))
	var zone_d: float = float(district.get("d", Config.DISTRICT_SIZE))
	# 占位框取分区尺寸的 0.62，避免横跨相邻道路（web 版街坊尺寸 78，道路间距 100）
	var half_x: float = zone_w * 0.31
	var half_z: float = zone_d * 0.31
	var district_size: Vector3 = Vector3(half_x * 2.0, 2.0, half_z * 2.0)
	var district_box: AABB = AABB(
		center + Vector3(-half_x, Config.GROUND_Y, -half_z), district_size)
	if not Placement.is_free(district_box):
		var spot: Vector3 = Placement.find_nearest_free(center, district_size)
		if spot.y >= -900.0:
			center = spot
			district_box = AABB(
				center + Vector3(-half_x, Config.GROUND_Y, -half_z), district_size)
		if not Placement.is_free(district_box):
			_plan_boxes.append({
				"center": center + Vector3(0.0, 4.0, 0.0),
				"size": Vector3(zone_w * 0.86, 8.0, zone_d * 0.86),
				"color": _plan_color(kind, tier),
			})
			return
	Placement.register("district_%s" % str(district["key"]), district_box)
	match kind:
		"office": _build_office(rng, center, tier)
		"apartment": _build_apartment(rng, center, tier)
		"park": _build_park(rng, center)
		"community": _build_community(rng, center)
		"school": _build_school(rng, center)
		"hospital": _build_hospital(rng, center)
		"mall": _build_mall(rng, center)
		"amusement": _build_amusement(rng, center)
		"workshop": _build_workshop(rng, center)
		"villas": _build_villas(rng, center)
		"police": _build_police(rng, center)
		"fire": _build_fire(rng, center)
		"stadium": _build_stadium(rng, center)
		"factory": _build_factory(rng, center)
		"logistics": _build_logistics(rng, center)
		"farm": _build_farm(rng, center)
		"prison": _build_prison(rng, center)
		"station": _build_station(rng, center)
		"parking": _build_parking(rng, center)
		_: _build_generic(rng, center, tier, zone_w, zone_d)
	_plan_boxes.append({
		"center": center + Vector3(0.0, 4.0, 0.0),
		"size": Vector3(zone_w * 0.86, 8.0, zone_d * 0.86),
		"color": _plan_color(kind, tier),
	})

func _generate_landmarks() -> void:
	for index in range(Config.LANDMARKS.size()):
		var lm: Dictionary = Config.LANDMARKS[index]
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = Config.CITY_SEED + 9000 + index
		var x: float = float(lm["x"])
		var z: float = float(lm["z"])
		var h: float = float(lm["h"])
		var w: float = float(lm["w"])
		var lm_size: Vector3 = Vector3(w * 2.2, h, w * 2.2)
		var lm_box: AABB = AABB(
			Vector3(x - w * 1.1, Config.GROUND_Y, z - w * 1.1), lm_size)
		if not Placement.is_free(lm_box):
			# 不直接放弃：就近找空位，保证 3 座地标都能立起来
			var spot: Vector3 = Placement.find_nearest_free(Vector3(x, Config.GROUND_Y, z), lm_size)
			if spot.y < -900.0:
				continue
			x = spot.x
			z = spot.z
			lm_box = AABB(Vector3(x - w * 1.1, Config.GROUND_Y, z - w * 1.1), lm_size)
		Placement.register("landmark_%d" % index, lm_box)
		_box("landmark", x, h * 0.5, z, w, h, w, _glass_color(rng))
		_box("landmark", x, h + 3.0, z, w * 0.62, 6.0, w * 0.62, Config.COL_LANTERN)
		_box("landmark", x, 5.0, z, w * 2.1, 10.0, w * 2.1, Config.COL_GLASS)
		if h > 150.0:
			_box("landmark", x, h + 14.0, z, 0.8, 22.0, 0.8, Config.COL_LANTERN)
		_plan_boxes.append({
			"center": Vector3(x, h * 0.5, z),
			"size": Vector3(w, h, w),
			"color": Config.COL_LANTERN,
		})

# ---------- 分区形态 ----------

func _build_office(rng: RandomNumberGenerator, c: Vector3, tier: String) -> void:
	var podium_h: float = 6.0
	_box(tier, c.x, podium_h * 0.5, c.z, 52.0, podium_h, 52.0, _glass_color(rng, true))
	for i in range(4):
		var ox: float = (float(i % 2) - 0.5) * 26.0
		var oz: float = (float(i / 2) - 0.5) * 26.0
		var h: float = _height(rng, tier) * rng.randf_range(0.78, 1.0)
		var w: float = rng.randf_range(11.0, 16.0)
		_box(tier, c.x + ox, h * 0.5 + 2.0, c.z + oz, w, h, w, _glass_color(rng))
		_box(tier, c.x + ox, h + 3.0, c.z + oz, w * 0.68, 2.0, w * 0.68, Config.COL_TILE)

func _build_apartment(rng: RandomNumberGenerator, c: Vector3, tier: String) -> void:
	for gx in range(3):
		for gz in range(2):
			var ox: float = (float(gx) - 1.0) * 21.0
			var oz: float = (float(gz) - 0.5) * 26.0
			var h: float = _height(rng, tier) * rng.randf_range(0.82, 1.02)
			var w: float = rng.randf_range(9.0, 12.0)
			_box(tier, c.x + ox, h * 0.5, c.z + oz, w, h, w * 1.2, _glass_color(rng, true))

func _build_park(rng: RandomNumberGenerator, c: Vector3) -> void:
	_add("green", c.x, 0.15, c.z, 64.0, 0.3, 64.0, Config.COL_GREEN)
	for i in range(10):
		var x: float = c.x + rng.randf_range(-27.0, 27.0)
		var z: float = c.z + rng.randf_range(-27.0, 27.0)
		var th: float = rng.randf_range(4.0, 8.0)
		_add("green", x, th * 0.5, z, 2.2, th, 2.2, Config.COL_WOOD)
		_add("green", x, th + 2.2, z, 5.0, 4.4, 5.0, _green_color(rng))

func _build_community(rng: RandomNumberGenerator, c: Vector3) -> void:
	var width: float = 54.0
	var depth: float = 42.0
	for i in range(8):
		var side: int = i / 2
		var t: float = float(i % 2) - 0.5
		var px: float = c.x
		var pz: float = c.z
		var sx: float = 20.0
		var sz: float = 8.0
		match side:
			0:
				px = c.x + t * width * 0.5
				pz = c.z - depth * 0.5
				sx = 20.0
				sz = 8.0
			1:
				px = c.x + width * 0.5
				pz = c.z + t * depth * 0.5
				sx = 8.0
				sz = 15.0
			2:
				px = c.x + t * width * 0.5
				pz = c.z + depth * 0.5
				sx = 20.0
				sz = 8.0
			_:
				px = c.x - width * 0.5
				pz = c.z + t * depth * 0.5
				sx = 8.0
				sz = 15.0
		var h: float = _height(rng, "low")
		_box("low", px, h * 0.5, pz, sx, h, sz, _low_color(rng))
	_add("green", c.x, 0.12, c.z, 26.0, 0.24, 26.0, Config.COL_GREEN)

func _build_school(rng: RandomNumberGenerator, c: Vector3) -> void:
	var h: float = _height(rng, "low")
	_box("low", c.x - 10.0, h * 0.5, c.z - 8.0, 38.0, h, 11.0, Config.COL_WALL)
	_box("low", c.x + 18.0, h * 0.5, c.z + 4.0, 11.0, h, 30.0, Config.COL_WALL)
	_box("low", c.x - 12.0, 4.5, c.z + 16.0, 34.0, 9.0, 10.0, Config.COL_GLASS_WARM)
	_add("green", c.x + 8.0, 0.12, c.z - 18.0, 29.0, 0.24, 17.0, Color(0.18, 0.46, 0.24, 1.0))
	var track: Geo = _g("trim")
	track.color = Color(0.72, 0.22, 0.12, 1.0)
	for i in range(48):
		var a0: float = TAU * float(i) / 48.0
		var a1: float = TAU * float(i + 1) / 48.0
		_rod(track, c + Vector3(8.0 + cos(a0) * 17.0, 0.16, -18.0 + sin(a0) * 11.0),
			c + Vector3(8.0 + cos(a1) * 17.0, 0.16, -18.0 + sin(a1) * 11.0), 0.16)
	for side in [-1.0, 1.0]:
		var gx: float = c.x + 8.0 + float(side) * 12.0
		_rod(track, Vector3(gx, 0.2, c.z - 21.0), Vector3(gx, 2.3, c.z - 21.0), 0.07)
		_rod(track, Vector3(gx, 0.2, c.z - 15.0), Vector3(gx, 2.3, c.z - 15.0), 0.07)
		_rod(track, Vector3(gx, 2.3, c.z - 21.0), Vector3(gx, 2.3, c.z - 15.0), 0.07)
	_box("low", c.x - 27.0, 6.0, c.z + 19.0, 0.6, 12.0, 0.6, Config.COL_RED)
	_landmark_label("动漫学校", Vector3(c.x - 8.0, 6.4, c.z + 21.2), Color(0.96, 0.90, 0.62, 1.0))


func _build_hospital(_rng: RandomNumberGenerator, c: Vector3) -> void:
	_box("mid", c.x - 4.0, 14.0, c.z - 6.0, 46.0, 28.0, 18.0, Color(0.86, 0.90, 0.92, 1.0))
	_box("mid", c.x + 25.0, 9.0, c.z + 6.0, 12.0, 18.0, 20.0, Color(0.78, 0.86, 0.90, 1.0))
	_box("mid", c.x - 5.0, 3.8, c.z + 7.0, 16.0, 0.5, 8.0, Color(0.72, 0.80, 0.86, 1.0))
	var cross: Geo = _g("roof")
	cross.color = Color(0.88, 0.08, 0.10, 1.0)
	cross.box(Vector3(c.x - 4.0, 17.0, c.z + 3.18), Vector3(2.0, 7.0, 0.30))
	cross.box(Vector3(c.x - 4.0, 17.0, c.z + 3.20), Vector3(6.0, 2.0, 0.34))
	_landmark_label("动漫医院", Vector3(c.x - 4.0, 23.0, c.z + 3.45), Color(0.96, 0.22, 0.24, 1.0))
	for side in [-1.0, 1.0]:
		var x: float = c.x + float(side) * 11.0
		_add("street", x, 1.1, c.z + 18.0, 2.2, 1.8, 4.6, Color(0.92, 0.94, 0.95, 1.0))
		_add("street", x, 1.45, c.z + 20.35, 2.24, 0.36, 0.10, Color(0.86, 0.10, 0.12, 1.0))
		_add("street", x, 2.1, c.z + 17.2, 1.1, 0.25, 0.8, Color(0.12, 0.45, 0.90, 1.0))


func _build_mall(_rng: RandomNumberGenerator, c: Vector3) -> void:
	_box("mid", c.x, 10.0, c.z - 4.0, 56.0, 20.0, 38.0, Color(0.72, 0.76, 0.84, 1.0))
	_box("mid", c.x, 4.0, c.z + 17.0, 20.0, 0.45, 7.0, Color(0.24, 0.34, 0.48, 1.0))
	var accent: Geo = _g("roof")
	accent.color = Color(0.18, 0.42, 0.72, 1.0)
	accent.box(Vector3(c.x, 18.2, c.z + 15.15), Vector3(42.0, 2.4, 0.32))
	for side in [-1.0, 1.0]:
		_add("street", c.x + float(side) * 8.0, 2.0, c.z + 19.0, 0.45, 4.0, 0.45, Color(0.70, 0.72, 0.74, 1.0))
	_landmark_label("动漫商场", Vector3(c.x, 20.0, c.z + 15.45), Color(1.0, 0.82, 0.30, 1.0))
	_add("street", c.x, 0.06, c.z + 25.0, 60.0, 0.12, 12.0, Config.COL_ROAD)
	for i in range(10):
		_add("street", c.x - 27.0 + float(i) * 6.0, 0.14, c.z + 25.0, 0.12, 0.02, 10.0, Color(0.90, 0.90, 0.86, 1.0))


func _build_amusement(_rng: RandomNumberGenerator, c: Vector3) -> void:
	_add("green", c.x, 0.10, c.z, 64.0, 0.20, 60.0, Color(0.20, 0.42, 0.24, 1.0))
	_build_ferris_wheel(c + Vector3(-17.0, 0.0, 5.0))
	_build_roller_coaster(c + Vector3(14.0, 0.0, 1.0))
	var entry: Geo = _g("roof")
	entry.color = Color(0.86, 0.82, 0.68, 1.0)
	for side in [-1.0, 1.0]:
		entry.box(Vector3(c.x + float(side) * 7.0, 3.0, c.z + 27.0), Vector3(0.65, 6.0, 0.65))
	entry.color = Color(0.035, 0.18, 0.19, 1.0)
	entry.box(Vector3(c.x, 7.0, c.z + 27.0), Vector3(14.0, 2.8, 0.38))
	var gold: Geo = _g("trim")
	gold.color = Color(0.92, 0.68, 0.34, 1.0)
	for y in [5.55, 8.45]:
		gold.box(Vector3(c.x, float(y), c.z + 27.24), Vector3(14.3, 0.13, 0.13))
	for side in [-1.0, 1.0]:
		gold.box(Vector3(c.x + float(side) * 7.1, 7.0, c.z + 27.24), Vector3(0.13, 2.9, 0.13))
	var glow: Geo = _g("amusement_glow")
	var tube_colors: Array[Color] = [Color(1.0, 0.38, 0.22, 1.0), Color(1.0, 0.76, 0.34, 1.0), Color(0.26, 0.88, 0.64, 1.0)]
	for layer in range(3):
		glow.color = tube_colors[layer]
		for i in range(28):
			var a0: float = PI * float(i) / 28.0
			var a1: float = PI * float(i + 1) / 28.0
			var p0: Vector3 = Vector3(c.x + cos(a0) * (7.3 + float(layer) * 0.24),
				8.35 + sin(a0) * (2.0 + float(layer) * 0.26), c.z + 27.12)
			var p1: Vector3 = Vector3(c.x + cos(a1) * (7.3 + float(layer) * 0.24),
				8.35 + sin(a1) * (2.0 + float(layer) * 0.26), c.z + 27.12)
			_rod(glow, p0, p1, 0.055)
	for y in [5.6, 8.4]:
		glow.color = Color(1.0, 0.62, 0.30, 1.0)
		_rod(glow, Vector3(c.x - 6.9, float(y), c.z + 27.32), Vector3(c.x + 6.9, float(y), c.z + 27.32), 0.045)
	_sunburst(Vector3(c.x, 10.9, c.z + 27.15), 0.85)
	for side in [-1.0, 1.0]:
		glow.color = tube_colors[0] if side < 0.0 else tube_colors[2]
		glow.ellipsoid(Vector3(c.x + float(side) * 7.8, 7.4, c.z + 27.2), Vector3(0.20, 0.20, 0.20), 10, 6)
		for zp in [12.0, 20.0, 28.0]:
			_rod(gold, Vector3(c.x + float(side) * 5.5, 0.1, c.z + float(zp)),
				Vector3(c.x + float(side) * 5.5, 3.4, c.z + float(zp)), 0.045)
		var previous: Vector3 = Vector3.ZERO
		for j in range(12):
			var t: float = float(j) / 11.0
			var point: Vector3 = Vector3(c.x + float(side) * 5.5, 3.4 - sin(t * PI) * 0.55, c.z + 12.0 + t * 16.0)
			if j > 0:
				_rod(gold, previous, point, 0.015)
			glow.color = Color(1.0, 0.76, 0.40, 1.0)
			glow.ellipsoid(point, Vector3(0.12, 0.16, 0.12), 8, 4)
			previous = point
	var title: Label3D = _landmark_label("梦幻游乐场", Vector3(c.x, 7.45, c.z + 27.5), Color(2.8, 1.65, 0.65, 1.0))
	title.font_size = 96
	title.pixel_size = 0.031
	title.outline_size = 0
	var subtitle: Label3D = _landmark_label("DREAM PARK", Vector3(c.x, 5.85, c.z + 27.5), Color(0.45, 1.6, 1.2, 1.0))
	subtitle.font_size = 42
	subtitle.pixel_size = 0.023
	subtitle.outline_size = 0
	for data in [[Vector3(c.x - 5.0, 4.0, c.z + 24.0), Color(1.0, 0.68, 0.38, 1.0), 17.0],
			[Vector3(c.x + 5.0, 4.0, c.z + 24.0), Color(1.0, 0.68, 0.38, 1.0), 17.0],
			[Vector3(c.x - 17.0, 18.0, c.z + 5.0), Color(0.48, 0.82, 0.72, 1.0), 26.0],
			[Vector3(c.x, 2.5, c.z + 18.0), Color(1.0, 0.74, 0.46, 1.0), 18.0]]:
		var lamp: OmniLight3D = OmniLight3D.new()
		lamp.position = data[0]
		lamp.light_color = data[1]
		lamp.omni_range = float(data[2])
		lamp.omni_attenuation = 1.25
		lamp.shadow_enabled = false
		add_child(lamp)
		_amusement_lights.append(lamp)


func _sunburst(center: Vector3, radius: float) -> void:
	var glow: Geo = _g("amusement_glow")
	glow.color = Color(1.0, 0.72, 0.26, 1.0)
	for i in range(24):
		var a0: float = TAU * float(i) / 24.0
		var a1: float = TAU * float(i + 1) / 24.0
		_rod(glow, center + Vector3(cos(a0) * radius * 0.55, sin(a0) * radius * 0.55, 0.0),
			center + Vector3(cos(a1) * radius * 0.55, sin(a1) * radius * 0.55, 0.0), 0.05)
	for i in range(12):
		var a: float = TAU * float(i) / 12.0
		_rod(glow, center + Vector3(cos(a) * radius * 0.75, sin(a) * radius * 0.75, 0.0),
			center + Vector3(cos(a) * radius, sin(a) * radius, 0.0), 0.045)
	glow.ellipsoid(center, Vector3(0.28, 0.28, 0.18), 12, 6)


func _build_ferris_wheel(c: Vector3) -> void:
	var steel: Geo = _g("trim")
	steel.color = Color(0.70, 0.78, 0.75, 1.0)
	var cabins: Geo = _g("roof")
	var glow: Geo = _g("amusement_glow")
	var hub: Vector3 = c + Vector3(0.0, 18.0, 0.0)
	var radius: float = 13.0
	for depth in [-0.8, 0.8]:
		for i in range(48):
			var a0: float = TAU * float(i) / 48.0
			var a1: float = TAU * float(i + 1) / 48.0
			_rod(steel, hub + Vector3(cos(a0) * radius, sin(a0) * radius, float(depth)),
				hub + Vector3(cos(a1) * radius, sin(a1) * radius, float(depth)), 0.11)
			var palette: Array[Color] = [Color(1.0, 0.48, 0.28, 1.0), Color(1.0, 0.78, 0.38, 1.0), Color(0.28, 0.86, 0.66, 1.0)]
			glow.color = palette[(i / 8) % palette.size()]
			_rod(glow,
				hub + Vector3(cos(a0) * radius, sin(a0) * radius, float(depth) + 0.12),
				hub + Vector3(cos(a1) * radius, sin(a1) * radius, float(depth) + 0.12), 0.055)
	for i in range(16):
		var a: float = TAU * float(i) / 16.0
		var rim: Vector3 = hub + Vector3(cos(a) * radius, sin(a) * radius, 0.0)
		_rod(steel, hub, rim, 0.075)
		_rod(steel, rim + Vector3(0.0, 0.0, -0.8), rim + Vector3(0.0, -1.5, 0.0), 0.045)
		cabins.color = Color(0.86, 0.42, 0.38, 1.0) if i % 2 == 0 else Color(0.30, 0.68, 0.62, 1.0)
		cabins.box(rim + Vector3(0.0, -2.0, 0.0), Vector3(1.6, 1.5, 1.5))
		glow.color = Color(1.0, 0.78, 0.30, 1.0)
		glow.box(rim + Vector3(0.0, -2.80, 0.0), Vector3(1.25, 0.10, 1.10))
	for side in [-1.0, 1.0]:
		for depth in [-1.8, 1.8]:
			_rod(steel, c + Vector3(float(side) * 6.0, 0.2, float(depth)), hub + Vector3(0.0, 0.0, float(depth)), 0.22)
	steel.rod(hub, Vector3.BACK, 0.55, 2.4, 16)
	glow.color = Color(1.0, 0.36, 0.68, 1.0)
	glow.ellipsoid(hub + Vector3(0.0, 0.0, 1.3), Vector3(0.65, 0.65, 0.35), 12, 6)


func _coaster_point(c: Vector3, angle: float) -> Vector3:
	var radius: float = 17.0 + sin(angle * 2.0) * 3.0
	var height: float = 4.0 + (sin(angle * 3.0) + 1.0) * 2.6 + sin(angle * 2.0) * 1.5
	return c + Vector3(cos(angle) * radius, height, sin(angle) * radius)


func _build_roller_coaster(c: Vector3) -> void:
	var track: Geo = _g("trim")
	track.color = Color(0.86, 0.18, 0.12, 1.0)
	var support: Geo = _g("base")
	support.color = Color(0.42, 0.46, 0.50, 1.0)
	var samples: int = 144
	for i in range(samples):
		var a0: float = TAU * float(i) / float(samples)
		var a1: float = TAU * float(i + 1) / float(samples)
		var p0: Vector3 = _coaster_point(c, a0)
		var p1: Vector3 = _coaster_point(c, a1)
		var direction: Vector3 = (p1 - p0).normalized()
		var side: Vector3 = direction.cross(Vector3.UP).normalized() * 0.68
		_rod(track, p0 - side, p1 - side, 0.085)
		_rod(track, p0 + side, p1 + side, 0.085)
		if i % 3 == 0:
			_rod(track, p0 - side, p0 + side, 0.065)
		if i % 8 == 0:
			_rod(support, Vector3(p0.x, 0.15, p0.z), p0, 0.13)
	var train: Geo = _g("roof")
	for i in range(4):
		var p: Vector3 = _coaster_point(c, 0.65 + float(i) * 0.09)
		train.color = Color(0.95, 0.72, 0.12, 1.0) if i == 0 else Color(0.82, 0.12, 0.24, 1.0)
		train.box(p + Vector3(0.0, 0.65, 0.0), Vector3(1.35, 1.0, 1.8))


func _build_workshop(rng: RandomNumberGenerator, c: Vector3) -> void:
	for i in range(3):
		var ox: float = (float(i) - 1.0) * 20.0
		var h: float = _height(rng, "low")
		_box("low", c.x + ox, h * 0.5, c.z, 16.0, h, 28.0, _low_color(rng))
		for k in range(3):
			_box("low", c.x + ox, h + 1.2, c.z + (float(k) - 1.0) * 9.0, 14.4, 2.4, 3.0, Config.COL_GLASS_WARM)

func _build_villas(rng: RandomNumberGenerator, c: Vector3) -> void:
	for gx in range(4):
		for gz in range(2):
			var ox: float = (float(gx) - 1.5) * 17.0
			var oz: float = (float(gz) - 0.5) * 23.0
			var h: float = _height(rng, "low")
			_box("low", c.x + ox, h * 0.5, c.z + oz, 10.0, h, 8.0, _low_color(rng))
			_add("green", c.x + ox, 0.1, c.z + oz + 7.0, 9.0, 0.2, 5.0, Config.COL_GREEN)

func _build_police(rng: RandomNumberGenerator, c: Vector3) -> void:
	var h: float = _height(rng, "low")
	var blue: Color = Color(0.36, 0.42, 0.52, 1.0)
	_box("low", c.x, h * 0.5, c.z, 34.0, h, 20.0, blue)
	_box("low", c.x - 12.0, 9.0, c.z + 4.0, 8.0, 18.0, 8.0, blue.lerp(Color.WHITE, 0.08))
	_box("low", c.x + 10.0, 4.0, c.z + 14.0, 22.0, 8.0, 10.0, Config.COL_GLASS_WARM)
	_box("low", c.x + 25.0, 3.0, c.z - 10.0, 2.0, 6.0, 2.0, Config.COL_RED)

func _build_fire(rng: RandomNumberGenerator, c: Vector3) -> void:
	_box("low", c.x, 5.0, c.z + 4.0, 38.0, 10.0, 20.0, Config.COL_RED.lerp(Config.COL_WALL, 0.55))
	_box("low", c.x + 16.0, 13.0, c.z - 12.0, 8.0, 26.0, 8.0, Config.COL_WALL)
	for i in range(3):
		_box("low", c.x - 11.0 + float(i) * 11.0, 2.5, c.z + 14.5, 9.0, 5.0, 0.8, Config.COL_TILE)

func _build_stadium(_rng: RandomNumberGenerator, c: Vector3) -> void:
	_add("green", c.x, 0.12, c.z, 46.0, 0.24, 30.0, Config.COL_GREEN)
	for side in [-1.0, 1.0]:
		_box("mid", c.x, 5.0, c.z + side * 17.0, 50.0, 10.0, 6.0, Config.COL_GLASS_WARM)
		_box("mid", c.x + side * 26.0, 4.0, c.z, 6.0, 8.0, 32.0, Config.COL_GLASS_WARM)
		for sx in [-1.0, 1.0]:
			_box("mid", c.x + sx * 24.0, 11.0, c.z + side * 16.0, 1.5, 22.0, 1.5, Config.COL_WALL)
	var stage: Geo = _g("base")
	stage.color = Color(0.12, 0.13, 0.16, 1.0)
	stage.box(Vector3(c.x, 0.65, c.z - 8.0), Vector3(24.0, 1.3, 8.0))
	var roof: Geo = _g("roof")
	roof.color = Color(0.10, 0.12, 0.18, 1.0)
	roof.box(Vector3(c.x, 10.0, c.z - 8.0), Vector3(26.0, 0.5, 10.0))
	var screen: Geo = _g("screen")
	screen.color = Color(0.08, 0.42, 0.82, 1.0)
	screen.box(Vector3(c.x, 5.8, c.z - 12.1), Vector3(18.0, 6.2, 0.25))
	var rig: Geo = _g("trim")
	rig.color = Color(0.38, 0.42, 0.48, 1.0)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_rod(rig, Vector3(c.x + float(sx) * 12.0, 1.0, c.z - 8.0 + float(sz) * 4.0),
				Vector3(c.x + float(sx) * 12.0, 10.0, c.z - 8.0 + float(sz) * 4.0), 0.13)
		roof.box(Vector3(c.x + float(sx) * 14.0, 3.6, c.z - 8.0), Vector3(2.0, 6.0, 2.0))
		_rod(rig, Vector3(c.x + float(sx) * 18.0, 0.2, c.z - 1.0), Vector3(c.x + float(sx) * 18.0, 8.0, c.z - 1.0), 0.14)
		for k in range(3):
			screen.color = Color(0.86, 0.16, 0.60, 1.0) if k % 2 == 0 else Color(0.12, 0.64, 0.94, 1.0)
			screen.box(Vector3(c.x + float(sx) * 18.0, 7.0 - float(k) * 1.2, c.z - 1.0), Vector3(0.55, 0.45, 0.55))
	for i in range(3):
		_add("street", c.x - 3.0 + float(i) * 3.0, 1.9, c.z - 7.0, 0.5, 1.5, 0.45, Color(0.92, 0.82, 0.68, 1.0))
	var audience_colors: Array[Color] = [Color(0.90, 0.30, 0.38, 1.0), Color(0.20, 0.48, 0.88, 1.0), Color(0.94, 0.72, 0.20, 1.0)]
	for row in range(6):
		for col in range(14):
			var x: float = c.x - 17.0 + float(col) * 2.6
			var z: float = c.z + 0.5 + float(row) * 2.0
			var tint: Color = audience_colors[(row + col) % audience_colors.size()]
			_add("street", x, 0.72, z, 0.46, 1.0, 0.38, tint)
			_add("street", x, 1.42, z, 0.38, 0.38, 0.38, Color(0.82, 0.68, 0.54, 1.0))
	_landmark_label("夏日演唱会", Vector3(c.x, 6.4, c.z - 11.85), Color(1.0, 0.72, 0.92, 1.0))

func _build_factory(rng: RandomNumberGenerator, c: Vector3) -> void:
	_box("low", c.x - 8.0, 7.0, c.z, 40.0, 14.0, 32.0, Config.COL_GLASS_WARM)
	_box("low", c.x + 22.0, 5.0, c.z + 8.0, 16.0, 10.0, 16.0, Config.COL_WALL)
	var chimney_h: float = rng.randf_range(Config.SKYLINE_LOW_MAX, Config.SKYLINE_MID_MIN)
	for i in range(2):
		_box("low", c.x - 16.0 + float(i) * 14.0, chimney_h * 0.5, c.z - 10.0, 3.5, chimney_h, 3.5, Config.COL_RED)

func _build_logistics(rng: RandomNumberGenerator, c: Vector3) -> void:
	for i in range(3):
		var oz: float = (float(i) - 1.0) * 20.0
		_box("low", c.x, 6.0, c.z + oz, 42.0, 12.0, 15.0, Config.COL_GLASS_WARM)
		for k in range(3):
			_box("low", c.x - 24.0, 2.0, c.z + oz + (float(k) - 1.0) * 4.5, 6.0, 4.0, 3.0, Config.COL_TILE)

func _build_farm(rng: RandomNumberGenerator, c: Vector3) -> void:
	for i in range(4):
		var ox: float = (float(i % 2) - 0.5) * 30.0
		var oz: float = (float(i / 2) - 0.5) * 32.0
		_add("green", c.x + ox, 0.2, c.z + oz, 26.0, 0.4, 26.0, _green_color(rng))
		for k in range(3):
			_add("green", c.x + ox - 9.0 + float(k) * 9.0, 1.6, c.z + oz, 2.2, 3.2, 2.2, Config.COL_GREEN)
	_box("low", c.x, 5.0, c.z, 16.0, 10.0, 12.0, Config.COL_WOOD)

func _build_prison(rng: RandomNumberGenerator, c: Vector3) -> void:
	var h: float = _height(rng, "low")
	_box("low", c.x, h * 0.5, c.z - 12.0, 34.0, h, 14.0, Config.COL_WALL)
	_box("low", c.x + 16.0, 5.0, c.z + 12.0, 18.0, 10.0, 12.0, Config.COL_WALL)
	for side in [-1.0, 1.0]:
		_box("low", c.x + side * 30.0, 2.5, c.z, 2.0, 5.0, 54.0, Config.COL_WALL)

func _build_station(rng: RandomNumberGenerator, c: Vector3) -> void:
	_box("mid", c.x, 9.0, c.z - 12.0, 46.0, 18.0, 22.0, Config.COL_GLASS_WARM)
	_box("mid", c.x, 14.0, c.z + 14.0, 54.0, 2.0, 24.0, Config.COL_WALL)
	# 站前雨棚旧实现只有一块 y=13~15 的悬空板、无任何支撑 → 空中悬浮方块。补 6 根立柱落地。
	for i in range(3):
		for k in range(2):
			_box("mid", c.x - 22.0 + float(i) * 22.0, 6.5,
				c.z + 14.0 + (float(k) - 0.5) * 18.0, 1.4, 13.0, 1.4, Config.COL_WALL)
	for i in range(2):
		_box("mid", c.x, 0.5, c.z + 12.0 + float(i) * 12.0, 56.0, 1.0, 5.0, Config.COL_STONE)
	_box("mid", c.x - 20.0, 22.0, c.z - 12.0, 6.0, 44.0, 6.0, Config.COL_WALL)
	_box("mid", c.x - 20.0, 30.0, c.z - 8.9, 3.0, 3.0, 0.5, Config.COL_LANTERN)

func _build_generic(rng: RandomNumberGenerator, c: Vector3, tier: String,
		zone_w: float = 78.0, zone_d: float = 78.0) -> void:
	# 外环街坊只有 18m，按分区尺寸缩放体块，避免小街区塞进 14m 大方盒
	var sx: float = clampf(zone_w / 78.0, 0.22, 1.0)
	var sz: float = clampf(zone_d / 78.0, 0.22, 1.0)
	var bw: float = 14.0 * minf(sx, sz)
	for i in range(4):
		var ox: float = (float(i % 2) - 0.5) * 24.0 * sx
		var oz: float = (float(i / 2) - 0.5) * 24.0 * sz
		var h: float = _height(rng, tier)
		_box(tier, c.x + ox, h * 0.5, c.z + oz, bw, h, bw, _low_color(rng))

# 公共停车场：地坪 + 白色车位线（web 版 parking 分区）
func _build_parking(rng: RandomNumberGenerator, c: Vector3) -> void:
	_add("street", c.x, 0.06, c.z, 72.0, 0.12, 22.0, Config.COL_ROAD)
	for i in range(12):
		var x: float = c.x - 33.0 + float(i) * 6.0
		_add("street", x, 0.13, c.z, 0.12, 0.02, 18.0, Config.COL_WALL)

# ---------- 步行街骑楼（G2） ----------

func _generate_street_fronts() -> void:
	var wood: Color = Config.COL_WOOD
	var tile: Color = Config.COL_RED.lerp(Config.COL_TILE, 0.55)
	var spacing: float = 6.0
	var half: float = Config.STREET_LENGTH * 0.5
	# 骑楼段（ARCADE_Z_START~END）已由 pedestrian 模块建柱列/横梁/瓦顶/栏杆，
	# 这里只补骑楼之外的街段，避免两套构件叠在同一位置穿模；
	# 旧实现还在 y=5.7 加了一条无支撑横梁（空中悬浮方块），直接删除。
	var segments: Array = [
		[-half, Config.ARCADE_Z_START],
		[Config.ARCADE_Z_END, half],
	]
	for side in [-1.0, 1.0]:
		var post_x: float = side * (Config.STREET_HALF_WIDTH - 1.0)
		for seg in segments:
			var z0: float = float(seg[0])
			var z1: float = float(seg[1])
			if z1 - z0 < 1.0:
				continue
			var count: int = int((z1 - z0) / spacing) + 1
			for i in range(count + 1):
				var z: float = z0 + (z1 - z0) * float(i) / float(count)
				_add("street", post_x, 1.7, z, 0.45, 3.4, 0.45, wood)
			_add("street", side * (Config.STREET_HALF_WIDTH - 0.1), 3.55,
				(z0 + z1) * 0.5, 2.6, 0.30, (z1 - z0) + 1.0, tile)

# ---------- 楼体生成（立面 / 基座 / 屋面 / 设备 / 窗） ----------

func _g(key: String) -> Geo:
	return _surf[key]


func _landmark_label(text: String, pos: Vector3, color: Color = Color.WHITE, yaw: float = 0.0) -> Label3D:
	var label: Label3D = Label3D.new()
	label.text = text
	label.font_size = 72
	label.pixel_size = 0.035
	label.outline_size = 8
	label.modulate = color
	label.outline_modulate = Color(0.08, 0.10, 0.16, 1.0)
	label.position = pos
	label.rotation.y = yaw
	add_child(label)
	return label


func _rod(g: Geo, a: Vector3, b: Vector3, radius: float = 0.08) -> void:
	var direction: Vector3 = b - a
	if direction.length() < 0.001:
		return
	g.rod((a + b) * 0.5, direction.normalized(), radius, direction.length(), 8)


func _rng_for(x: float, z: float, h: float) -> RandomNumberGenerator:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = Config.CITY_SEED + int(x * 13.0) * 7919 + int(z * 13.0) * 104729 + int(h * 7.0)
	return rng


func _style_of(group: String) -> Dictionary:
	match group:
		"mid": return STYLE_MID
		"high", "landmark": return STYLE_HIGH
		_: return STYLE_LOW


func _wall_key(group: String, rng: RandomNumberGenerator) -> String:
	match group:
		"mid":
			var mids: Array[String] = ["beige", "granite", "plaster"]
			return mids[rng.randi_range(0, mids.size() - 1)]
		"high", "landmark":
			var highs: Array[String] = ["granite", "beige"]
			return highs[rng.randi_range(0, highs.size() - 1)]
		_:
			var lows: Array[String] = ["plaster", "brick", "beige", "plaster"]
			return lows[rng.randi_range(0, lows.size() - 1)]


# 古镇核心（|x|<70 且 |z|<70）只保留低层暖色体块
func _box(tier: String, x: float, cy: float, z: float, w: float, h: float, d: float, color: Color) -> void:
	var group: String = tier
	var tint: Color = color
	var height: float = h
	var center_y: float = cy
	var ancient: bool = false
	if absf(x) < CORE_HALF and absf(z) < CORE_HALF:
		group = "low"
		tint = _ancient_color(x, z)
		if height > Config.SKYLINE_LOW_MAX:
			height = Config.SKYLINE_LOW_MAX
			center_y = height * 0.5
		ancient = true
	# 幕墙楼：墙色原本直接复用玻璃色（深蓝灰），整栋楼会发黑。
	# 亮度低于 0.6 时提亮到浅色幕墙范围，保留一点原有色相。
	elif group == "high" or group == "landmark" or group == "mid":
		if tint.get_luminance() < 0.60:
			tint = tint.lerp(Color(0.87, 0.88, 0.89, 1.0), 0.74)
	if group == "green" or group == "street":
		_add(group, x, center_y, z, w, height, d, tint)
		return

	var base_y: float = center_y - height * 0.5
	var rng: RandomNumberGenerator = _rng_for(x, z, height)
	if ancient:
		if height >= 4.0 and w >= 4.0 and d >= 4.0:
			_ancient_building(x, z, w, d, height, base_y, tint, rng)
		else:
			_plain_wall("plaster", x, z, w, d, height, base_y, tint)
		return
	if height >= 5.0 and w >= 5.0 and d >= 5.0:
		if (group == "high" or group == "landmark") and height >= 40.0:
			_tower(group, x, z, w, d, height, base_y, tint, rng)
		else:
			_building(group, x, z, w, d, height, base_y, tint, rng, true)
	else:
		_plain_wall(_wall_key(group, rng), x, z, w, d, height, base_y, tint)


func _plain_wall(key: String, x: float, z: float, w: float, d: float, h: float,
		base_y: float, tint: Color) -> void:
	var g: Geo = _g(key)
	g.color = tint
	g.box(Vector3(x, base_y + h * 0.5, z), Vector3(w, h, d))


func _ancient_building(x: float, z: float, w: float, d: float, h: float,
		base_y: float, tint: Color, rng: RandomNumberGenerator) -> void:
	var wall: Geo = _g("plaster")
	wall.color = tint
	wall.box(Vector3(x, base_y + h * 0.5, z), Vector3(w, h, d))
	var base: Geo = _g("base")
	base.color = Color(0.48, 0.46, 0.42, 1.0)
	base.box(Vector3(x, base_y + 0.28, z), Vector3(w + 0.16, 0.56, d + 0.16))
	var trim: Geo = _g("trim")
	trim.color = Color(0.24, 0.16, 0.10, 1.0)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			trim.box(Vector3(x + float(sx) * (w * 0.5 - 0.08), base_y + h * 0.5,
				z + float(sz) * (d * 0.5 - 0.08)), Vector3(0.18, h, 0.18))
	var floor_count: int = maxi(1, int(round(h / 3.4)))
	for floor_i in range(1, floor_count + 1):
		var beam_y: float = base_y + minf(h - 0.18, float(floor_i) * h / float(floor_count))
		trim.box(Vector3(x, beam_y, z + d * 0.5 + 0.035), Vector3(w + 0.12, 0.16, 0.12))
		trim.box(Vector3(x, beam_y, z - d * 0.5 - 0.035), Vector3(w + 0.12, 0.16, 0.12))
		trim.box(Vector3(x + w * 0.5 + 0.035, beam_y, z), Vector3(0.12, 0.16, d + 0.12))
		trim.box(Vector3(x - w * 0.5 - 0.035, beam_y, z), Vector3(0.12, 0.16, d + 0.12))

	var eave: float = base_y + h + 0.10
	var rise: float = clampf(minf(w, d) * 0.20, 0.9, 1.8)
	var overhang: float = 0.42
	var hw: float = w * 0.5 + overhang
	var hd: float = d * 0.5 + overhang
	var roof: Geo = _g("tile_roof")
	roof.color = Color(0.42, 0.46, 0.50, 1.0)
	roof.quad(Vector3(x - hw, eave, z - hd), Vector3(x, eave + rise, z - hd),
		Vector3(x, eave + rise, z + hd), Vector3(x - hw, eave, z + hd),
		Vector3(-rise, hw, 0.0).normalized())
	roof.quad(Vector3(x, eave + rise, z - hd), Vector3(x + hw, eave, z - hd),
		Vector3(x + hw, eave, z + hd), Vector3(x, eave + rise, z + hd),
		Vector3(rise, hw, 0.0).normalized())
	wall.color = tint.darkened(0.04)
	wall.tri(Vector3(x - w * 0.5, eave, z + d * 0.5), Vector3(x + w * 0.5, eave, z + d * 0.5),
		Vector3(x, eave + rise - 0.08, z + d * 0.5), Vector3.BACK)
	wall.tri(Vector3(x + w * 0.5, eave, z - d * 0.5), Vector3(x - w * 0.5, eave, z - d * 0.5),
		Vector3(x, eave + rise - 0.08, z - d * 0.5), Vector3.FORWARD)

	_facade_windows(x, z, w, d, h, base_y, STYLE_LOW, rng)
	trim.color = Color(0.18, 0.12, 0.08, 1.0)
	trim.box(Vector3(x, base_y + 1.15, z + d * 0.5 + 0.065), Vector3(minf(1.5, w * 0.24), 2.3, 0.10))
	trim.color = Color(0.62, 0.48, 0.25, 1.0)
	trim.box(Vector3(x + minf(0.48, w * 0.08), base_y + 1.12, z + d * 0.5 + 0.125),
		Vector3(0.07, 0.07, 0.04))


# 一栋完整楼：主体 + 石材基座 + 女儿墙压顶 + 屋顶设备 + 四立面窗
func _building(group: String, x: float, z: float, w: float, d: float, h: float,
		base_y: float, tint: Color, rng: RandomNumberGenerator, equipment: bool) -> void:
	var style: Dictionary = _style_of(group)
	var wall: Geo = _g(_wall_key(group, rng))
	wall.color = tint
	wall.box(Vector3(x, base_y + h * 0.5, z), Vector3(w, h, d))

	# 底层基座：外凸 0.15m 的深色石材腰线，把「单色盒子」压出层次
	var base: Geo = _g("base")
	base.color = tint.lerp(Color(0.30, 0.29, 0.28, 1.0), 0.72)
	var bh: float = minf(float(style["base_h"]), h * 0.16)  # 基座占比过高会把窗带挤到楼顶
	base.box(Vector3(x, base_y + bh * 0.5, z), Vector3(w + 0.3, bh, d + 0.3))

	# 女儿墙 / 屋面压顶
	var roof: Geo = _g("roof")
	roof.color = tint.lerp(Color(0.20, 0.21, 0.23, 1.0), 0.80)
	roof.box(Vector3(x, base_y + h + 0.25, z), Vector3(w + 0.4, 0.5, d + 0.4))

	# 屋顶设备：空调机组 / 楼梯间 / 水箱
	if equipment:
		var trim: Geo = _g("trim")
		trim.color = Color(0.36, 0.38, 0.40, 1.0)
		var count: int = rng.randi_range(1, 3)
		for _k in range(count):
			var ew: float = rng.randf_range(1.2, maxf(1.3, minf(4.0, w * 0.4)))
			var ed: float = rng.randf_range(1.2, maxf(1.3, minf(4.0, d * 0.4)))
			var eh: float = rng.randf_range(0.8, 2.4)
			var ex: float = x + rng.randf_range(-1.0, 1.0) * maxf(0.0, w * 0.5 - ew * 0.5 - 0.6)
			var ez: float = z + rng.randf_range(-1.0, 1.0) * maxf(0.0, d * 0.5 - ed * 0.5 - 0.6)
			trim.box(Vector3(ex, base_y + h + 0.5 + eh * 0.5, ez), Vector3(ew, eh, ed))

	_facade_windows(x, z, w, d, h, base_y, style, rng)


# 高层：下部体块 + 上部收分体块 + 顶部机房，避免一根直筒
func _tower(group: String, x: float, z: float, w: float, d: float, h: float,
		base_y: float, tint: Color, rng: RandomNumberGenerator) -> void:
	var split: float = h * rng.randf_range(0.62, 0.78)
	_building(group, x, z, w, d, split, base_y, tint, rng, false)
	var w2: float = w * rng.randf_range(0.72, 0.86)
	var d2: float = d * rng.randf_range(0.72, 0.86)
	_building(group, x, z, w2, d2, h - split, base_y + split,
		tint.lerp(Color.WHITE, 0.06), rng, false)
	var trim: Geo = _g("trim")
	trim.color = Color(0.34, 0.36, 0.38, 1.0)
	trim.box(Vector3(x, base_y + h + 2.0, z), Vector3(w2 * 0.45, 3.0, d2 * 0.45))


func _facade_windows(x: float, z: float, w: float, d: float, h: float, base_y: float,
		style: Dictionary, rng: RandomNumberGenerator) -> void:
	var floor_h: float = float(style["floor_h"])
	var bay: float = float(style["bay"])
	var win_w: float = float(style["win_w"])
	var win_h: float = float(style["win_h"])
	var sill: float = float(style["sill"])
	var bh: float = minf(float(style["base_h"]), h * 0.16)  # 基座占比过高会把窗带挤到楼顶
	var top: float = float(style["top_margin"])
	var y0: float = base_y + bh
	var y1: float = base_y + h - top
	var floors: int = int(floor((y1 - y0) / floor_h))
	if floors < 1:
		return
	var dark: Geo = _g(str(style["key"]))
	var lit: Geo = _g(str(style["lit_key"]))
	var lit_ratio: float = float(style["lit"])
	var off: float = 0.05
	for face in range(4):
		var extent: float = d if face < 2 else w
		var bays: int = maxi(1, int(round(extent / bay)))
		var step: float = extent / float(bays)
		var ww: float = minf(win_w, step - 0.6)
		if ww < 0.6:
			continue
		for f in range(floors):
			var cy: float = y0 + float(f) * floor_h + sill + win_h * 0.5
			if cy + win_h * 0.5 > y1:
				break
			for b in range(bays):
				var uc: float = -extent * 0.5 + (float(b) + 0.5) * step
				var g: Geo = lit if rng.randf() < lit_ratio else dark
				_window_quad(g, face, x, z, w, d, uc, cy, ww, win_h, off)
				_window_quads += 1


# face：0=+X 1=-X 2=+Z 3=-Z；uc 为沿立面方向相对立面中心的偏移
func _window_quad(g: Geo, face: int, x: float, z: float, w: float, d: float,
		uc: float, cy: float, ww: float, wh: float, off: float) -> void:
	var px: float = 0.0
	var pz: float = 0.0
	var n: Vector3 = Vector3.UP
	var ux: float = 0.0
	var uz: float = 0.0
	match face:
		0:
			px = x + w * 0.5 + off
			pz = z + uc
			n = Vector3.RIGHT
			uz = 1.0
		1:
			px = x - w * 0.5 - off
			pz = z + uc
			n = Vector3.LEFT
			uz = 1.0
		2:
			pz = z + d * 0.5 + off
			px = x + uc
			n = Vector3.BACK
			ux = 1.0
		_:
			pz = z - d * 0.5 - off
			px = x + uc
			n = Vector3.FORWARD
			ux = 1.0
	var hw: float = ww * 0.5
	var hh: float = wh * 0.5
	g.quad(
		Vector3(px - ux * hw, cy - hh, pz - uz * hw),
		Vector3(px + ux * hw, cy - hh, pz + uz * hw),
		Vector3(px + ux * hw, cy + hh, pz + uz * hw),
		Vector3(px - ux * hw, cy + hh, pz - uz * hw),
		n, Vector2(0.0, 1.0), Vector2(1.0, 1.0), Vector2(1.0, 0.0), Vector2(0.0, 0.0))


func _add(group: String, x: float, cy: float, z: float, w: float, h: float, d: float, color: Color) -> void:
	var transform: Transform3D = Transform3D(Basis().scaled(Vector3(w, h, d)), Vector3(x, cy, z))
	var entries: Array = _groups[group]
	entries.append({"transform": transform, "color": color})

func _height(rng: RandomNumberGenerator, tier: String) -> float:
	match tier:
		"high": return rng.randf_range(Config.SKYLINE_HIGH_MIN, Config.SKYLINE_HIGH_MAX)
		"mid": return rng.randf_range(Config.SKYLINE_MID_MIN, Config.SKYLINE_MID_MAX)
		"landmark": return rng.randf_range(Config.SKYLINE_LANDMARK_MIN, Config.SKYLINE_LANDMARK_MAX)
		"green": return rng.randf_range(Config.SKYLINE_LOW_MIN, Config.SKYLINE_LOW_MAX)
		_: return rng.randf_range(Config.SKYLINE_LOW_MIN, Config.SKYLINE_LOW_MAX)

func _glass_color(rng: RandomNumberGenerator, warm: bool = false) -> Color:
	var base: Color = Config.COL_GLASS_WARM if warm else Config.COL_GLASS
	return Color(
		clampf(base.r + rng.randf_range(-0.06, 0.06), 0.0, 1.0),
		clampf(base.g + rng.randf_range(-0.06, 0.06), 0.0, 1.0),
		clampf(base.b + rng.randf_range(-0.06, 0.06), 0.0, 1.0),
		1.0,
	)

func _low_color(rng: RandomNumberGenerator) -> Color:
	return Color(
		rng.randf_range(0.46, 0.62),
		rng.randf_range(0.40, 0.52),
		rng.randf_range(0.34, 0.44),
		1.0,
	)

func _green_color(rng: RandomNumberGenerator) -> Color:
	return Color(
		rng.randf_range(0.14, 0.26),
		rng.randf_range(0.28, 0.42),
		rng.randf_range(0.16, 0.24),
		1.0,
	)

func _ancient_color(x: float, z: float) -> Color:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = Config.CITY_SEED + int(x * 7.0) * 313 + int(z * 7.0) * 71
	match rng.randi() % 4:
		0: return Config.COL_WALL
		1: return Color(0.86, 0.82, 0.72, 1.0)
		2: return Config.COL_WALL.lerp(Config.COL_RED, 0.08)
		_: return Color(0.78, 0.76, 0.69, 1.0)

func _plan_color(kind: String, tier: String) -> Color:
	if kind == "parking":
		return Config.COL_ROAD
	if kind == "infill":
		return Config.COL_WALL
	match tier:
		"high": return Config.COL_GLASS
		"mid": return Config.COL_GLASS_WARM
		"green": return Config.COL_GREEN
		"low":
			if kind == "fire" or kind == "police":
				return Config.COL_RED
			return Config.COL_WALL
		_: return Config.COL_WALL

# ---------- 材质 ----------

# 程序化窗贴图：[albedo, emission_mask]。窗框 + 玻璃 + 竖横梃。
func _window_textures(style: String) -> Array:
	if _win_tex.has(style):
		return _win_tex[style]
	var frame: Color = Color(0.24, 0.16, 0.10, 1.0)
	var glass: Color = Color(0.075, 0.14, 0.18, 1.0)
	var vdiv: int = 2
	var hdiv: int = 2
	match style:
		"mid":
			frame = Color(0.32, 0.34, 0.37, 1.0)
			glass = Color(0.14, 0.19, 0.25, 1.0)
		"high":
			frame = Color(0.22, 0.26, 0.30, 1.0)
			glass = Color(0.12, 0.20, 0.30, 1.0)
			vdiv = 3
	var size: int = 64
	var inset: int = 4
	var line: int = 2
	var albedo: Image = Image.create(size, size, true, Image.FORMAT_RGB8)
	var emit: Image = Image.create(size, size, true, Image.FORMAT_RGB8)
	for y in range(size):
		for x in range(size):
			var in_glass: bool = x >= inset and x < size - inset and y >= inset and y < size - inset
			var mullion: bool = false
			if in_glass:
				for k in range(1, vdiv):
					var cx: int = inset + int(round(float(size - inset * 2) * float(k) / float(vdiv)))
					if absi(x - cx) < line:
						mullion = true
				for k in range(1, hdiv):
					var cy: int = inset + int(round(float(size - inset * 2) * float(k) / float(hdiv)))
					if absi(y - cy) < line:
						mullion = true
			if not in_glass or mullion:
				albedo.set_pixel(x, y, frame)
				emit.set_pixel(x, y, Color(0.0, 0.0, 0.0, 1.0))
			else:
				albedo.set_pixel(x, y, glass)
				emit.set_pixel(x, y, Color(1.0, 1.0, 1.0, 1.0))
	albedo.generate_mipmaps()
	emit.generate_mipmaps()
	var pair: Array = [ImageTexture.create_from_image(albedo), ImageTexture.create_from_image(emit)]
	_win_tex[style] = pair
	return pair


func _window_material(style: String, lit: bool) -> StandardMaterial3D:
	var tex: Array = _window_textures(style)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_texture = tex[0]
	mat.metallic = 0.35
	mat.roughness = 0.22
	if lit:
		mat.emission_enabled = true
		mat.emission_texture = tex[1]
		mat.emission = Color(1.0, 0.86, 0.62, 1.0)
		mat.emission_energy_multiplier = 0.0
		_lit_mats.append(mat)
	return mat


func _wall_material(set_name: String, tiling: float) -> StandardMaterial3D:
	var mat: StandardMaterial3D = Assets.pbr_material(set_name, Color.WHITE, 0.92).duplicate() as StandardMaterial3D
	mat.metallic = 0.0
	# 楼体是程序化拼的盒子，尺寸从 6m 到 100m 都有；
	# 用世界坐标三平面投影，墙面密度与楼体尺寸无关，不会被按长宽比拉伸。
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3(tiling, tiling, tiling)
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	return mat


func _flat_material(roughness: float) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color.WHITE
	mat.roughness = roughness
	mat.metallic = 0.0
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	return mat


func _material_for(key: String) -> Material:
	match key:
		# 古镇定位「粉墙黛瓦」：程序化墙用暖米灰泥（plaster）+ 暖色顶点色 tint。
		# 不挂灰砖——灰砖墙 + 灰瓦 = 整城灰蒙蒙，与真实古镇粉墙不符。
		"plaster": return _wall_material("plaster", 0.45)
		"brick": return _wall_material("brick", 0.40)
		"beige": return _wall_material("beige_wall", 0.35)
		# 高层幕墙：浅色涂料 + 顶点色区分楼栋。granite 粗颗粒在 3m 平铺下是显眼的噪点斑块，
		# granite_tile（石材分格）本身是深色石材，叠上深色顶点色后整栋楼发黑。
		"granite": return _wall_material("plaster", 0.30)
		"base": return _wall_material("granite_tile", 0.40)
		"roof": return _flat_material(0.9)
		"tile_roof": return _wall_material("grey_roof", 0.48)
		"trim": return _flat_material(0.6)
		"win_low": return _window_material("low", false)
		"win_low_lit": return _window_material("low", true)
		"win_mid": return _window_material("mid", false)
		"win_mid_lit": return _window_material("mid", true)
		"win_high": return _window_material("high", false)
		"win_high_lit": return _window_material("high", true)
		"screen": return _screen_material()
		"amusement_glow": return _amusement_glow_material()
	return _flat_material(0.8)


func _screen_material() -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color.WHITE
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.emission_enabled = true
	mat.emission = Color(0.45, 0.75, 1.0, 1.0)
	mat.emission_energy_multiplier = 1.1
	mat.roughness = 0.32
	return mat


func _amusement_glow_material() -> ShaderMaterial:
	_amusement_glow_mat = ShaderMaterial.new()
	var shader: Shader = Shader.new()
	shader.code = "shader_type spatial;\nrender_mode unshaded;\nuniform float night_energy = 0.08;\nvarying vec4 tube_color;\nvoid vertex() { tube_color = COLOR; }\nvoid fragment() { ALBEDO = tube_color.rgb; EMISSION = tube_color.rgb * night_energy; }"
	_amusement_glow_mat.shader = shader
	_amusement_glow_mat.set_shader_parameter("night_energy", 0.08)
	return _amusement_glow_mat


func _apply_night(preset: String) -> void:
	if not Config.TIME_PRESETS.has(preset):
		return
	var n: float = float(Config.TIME_PRESETS[preset]["night"])
	for mat in _lit_mats:
		mat.emission_energy_multiplier = n * 1.2
	if _amusement_glow_mat != null:
		_amusement_glow_mat.set_shader_parameter("night_energy", 0.08 + n * 4.8)
	for lamp in _amusement_lights:
		lamp.light_energy = n * 3.2
		lamp.visible = n > 0.01


# ---------- 网格提交 ----------

func _build_blocks() -> void:
	if blocks == null:
		return
	var mesh: ArrayMesh = ArrayMesh.new()
	for key in SURF_ORDER:
		var g: Geo = _surf[key]
		if g.is_empty():
			continue
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, g.arrays())
		mesh.surface_set_material(mesh.get_surface_count() - 1, _material_for(key))
	blocks.mesh = mesh
	print("CITY blocks surfaces=", mesh.get_surface_count(), " window_quads=", _window_quads)


func _build_multimeshes() -> void:
	var box_mesh: BoxMesh = BoxMesh.new()
	box_mesh.size = Vector3.ONE
	var cyl_mesh: CylinderMesh = CylinderMesh.new()
	cyl_mesh.top_radius = 0.5
	cyl_mesh.bottom_radius = 0.5
	cyl_mesh.height = 1.0
	cyl_mesh.radial_segments = 12
	cyl_mesh.rings = 1

	_commit(green, "green", cyl_mesh, _mat(0.96, 0.0))
	_commit(street_fronts, "street", box_mesh, _wall_material("plaster", 0.45))


func _mat(roughness: float, metallic: float, emission: Color = Color.BLACK, energy: float = 0.0) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	# albedo 保持白色，让 MultiMesh 的 instance color 决定最终色
	mat.albedo_color = Color.WHITE
	mat.roughness = roughness
	mat.metallic = metallic
	if energy > 0.0:
		mat.emission_enabled = true
		mat.emission = emission
		mat.emission_energy_multiplier = energy
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	return mat


func _commit(node: MultiMeshInstance3D, group: String, mesh: Mesh, mat: StandardMaterial3D) -> void:
	var entries: Array = _groups[group]
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = entries.size()
	for i in range(entries.size()):
		var entry: Dictionary = entries[i]
		mm.set_instance_transform(i, entry["transform"])
		mm.set_instance_color(i, entry["color"])
	node.multimesh = mm
	node.material_override = mat

# ---------- 分区规划图（M 键） ----------

func get_plan_boxes() -> Array:
	return _plan_boxes.duplicate(true)

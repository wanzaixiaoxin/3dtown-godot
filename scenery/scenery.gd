# ref: GF8 | 园林景观：池塘/荷叶、六角亭、假山、树木、花坛、乌篷船、瀑布
# 引擎: Godot 4.7.2-stable。全部几何以 MultiMesh 分组，6 组 = 6 DC
extends Node3D

@onready var water: MultiMeshInstance3D = $Water
@onready var pond_bed: MultiMeshInstance3D = $PondBed
@onready var cylinders: MultiMeshInstance3D = $Cylinders
@onready var roofs: MultiMeshInstance3D = $Roofs
@onready var boxes: MultiMeshInstance3D = $Boxes
@onready var foliage: MultiMeshInstance3D = $Foliage
@onready var boats: MultiMeshInstance3D = $Boats
@onready var real_props: Node3D = $RealProps
@onready var tree_trunks: MultiMeshInstance3D = $TreeTrunks
@onready var tree_branches: MultiMeshInstance3D = $TreeBranches
@onready var leaf_green: MultiMeshInstance3D = $LeafGreen
@onready var leaf_dark: MultiMeshInstance3D = $LeafDark
@onready var leaf_autumn: MultiMeshInstance3D = $LeafAutumn
@onready var leaf_blossom: MultiMeshInstance3D = $LeafBlossom

# 真实 GLB 园林小品：模型 + 目标高度 + 期望坐标
const REAL_PROPS: Array = [
	["Well.glb",             1.8,  -8.0,   28.0],
	["Well.glb",             1.8,  34.0,   14.0],
	["Windmill.glb",        12.0, -156.0,  16.0],
	["Barn.glb",             8.0,  156.0,  14.0],
	["Barn.glb",             8.0,  150.0, -18.0],
	["ChickenCoop.glb",      1.6,  148.0,  26.0],
	["ChickenCoop.glb",      1.6, -150.0, -22.0],
	["japanesetemple.glb",  14.0,  -40.0, -50.0],
	["medieval_house.glb",  11.0,   40.0,  50.0],
]

const LOTUS_COUNT: int = 16
# 池塘 / 六角亭坐标统一走 Config.POND_* / Config.PAVILION_*（NPC 与动物也要按它避让）

const TREE_COLORS: Array[Color] = [
	Color(0.18, 0.32, 0.20, 1.0), # 青绿
	Color(0.24, 0.38, 0.22, 1.0), # 嫩绿
	Color(0.14, 0.26, 0.17, 1.0), # 深绿 / 针叶
	Color(0.55, 0.42, 0.16, 1.0), # 秋黄
	Color(0.72, 0.48, 0.52, 1.0), # 花粉
]
const FLOWER_COLORS: Array[Color] = [
	Color(0.78, 0.28, 0.30, 1.0),
	Color(0.92, 0.74, 0.28, 1.0),
	Color(0.90, 0.86, 0.80, 1.0),
	Color(0.72, 0.42, 0.68, 1.0),
	Color(0.20, 0.44, 0.24, 1.0),
]

var _water_mat: StandardMaterial3D
var _tree_sites: Array[Dictionary] = []
var _boat_base: Array[Transform3D] = []
var _elapsed: float = 0.0

func _ready() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = Config.CITY_SEED + 7
	# 先占位水域/亭子，再生成树，避免树挪进池塘或亭子
	Placement.register("pond",
		AABB(Vector3(Config.POND_X - Config.POND_R, Config.GROUND_Y, Config.POND_Z - Config.POND_R),
			Vector3(Config.POND_R * 2.0, 0.5, Config.POND_R * 2.0)), true)
	Placement.register("pavilion",
		AABB(Vector3(Config.PAVILION_X - Config.PAVILION_HALF, Config.GROUND_Y,
			Config.PAVILION_Z - Config.PAVILION_HALF),
			Vector3(Config.PAVILION_HALF * 2.0, 10.0, Config.PAVILION_HALF * 2.0)), true)
	_generate_tree_sites(rng)
	_water_mat = _make_water_mat()
	_build_water()
	_build_cylinders(rng)
	_build_roofs()
	_build_boxes(rng)
	_build_foliage(rng)
	_build_boats()
	_build_real_props()
	_build_trees_card(rng)
	GameState.time_changed.connect(_on_time_changed)

# ---------------------------------------------------------------------------
# 真实 GLB 园林小品：水井 / 风车 / 谷仓 / 鸡舍 / 寺庙，统一占位避让
# ---------------------------------------------------------------------------
func _build_real_props() -> void:
	if real_props == null:
		return
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = Config.CITY_SEED + 313
	var placed: int = 0
	var by_file: Dictionary = {}
	for i in range(REAL_PROPS.size()):
		var item: Array = REAL_PROPS[i]
		var file: String = str(item[0])
		var h: float = float(item[1])
		var wanted: Vector2 = Vector2(float(item[2]), float(item[3]))
		# 按模型实测包围盒算占地：旧实现用 h*0.55 估框 + 随机斜放，
		# 风车/谷仓/寺庙实际占地远大于估框，会插进分区建筑里。
		var mb: AABB = Assets.measure(file)
		var s: float = h / maxf(mb.size.y, 0.001)
		var fw: float = maxf(maxf(mb.size.x, mb.size.z) * s, 2.0)
		var fd: float = maxf(minf(mb.size.x, mb.size.z) * s, 2.0)
		var quarter: int = rng.randi_range(0, 3)
		var yaw: float = float(quarter) * PI * 0.5
		var w: float = fw if quarter % 2 == 0 else fd
		var d: float = fd if quarter % 2 == 0 else fw
		var box: AABB = AABB(
			Vector3(wanted.x - w * 0.5, Config.GROUND_Y, wanted.y - d * 0.5),
			Vector3(w, h, d))
		if not Placement.is_free(box):
			var spot: Vector3 = Placement.find_nearest_free(
				Vector3(wanted.x, Config.GROUND_Y, wanted.y), box.size)
			if spot.y < -900.0:
				continue
			box = AABB(Vector3(spot.x - w * 0.5, Config.GROUND_Y, spot.z - d * 0.5),
				Vector3(w, h, d))
			wanted = Vector2(spot.x, spot.z)
		var mc: Vector3 = mb.position + mb.size * 0.5
		var pos: Vector3 = Vector3(wanted.x, Config.GROUND_Y, wanted.y) - (Basis(Vector3.UP, yaw) * Vector3(mc.x, 0.0, mc.z)) * s
		if Assets.get_baked_mesh(file, "wood") == null:
			continue
		var sm: float = h / maxf(Assets.native_height(file), 0.001)
		var basis_m: Basis = Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(sm, sm, sm))
		var origin_m: Vector3 = pos - Vector3(0.0, Assets.native_min_y(file) * sm, 0.0)
		if not by_file.has(file):
			by_file[file] = []
		(by_file[file] as Array).append(Transform3D(basis_m, origin_m))
		Placement.register("prop_%d" % placed, box)
		placed += 1
	for fkey in by_file.keys():
		var fstr: String = str(fkey)
		var bmesh: ArrayMesh = Assets.get_baked_mesh(str(fkey), "wood")
		var txlist: Array = by_file[fkey]
		if bmesh == null or txlist.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = bmesh
		mm.instance_count = txlist.size()
		for i in range(txlist.size()):
			mm.set_instance_transform(i, txlist[i] as Transform3D)
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "MM_" + fstr.get_file().get_basename()
		mmi.multimesh = mm
		real_props.add_child(mmi)
	print("SCENERY real_props=", placed, " mm_groups=", by_file.size())
	_on_time_changed(GameState.current_time)

func _process(delta: float) -> void:
	_elapsed += delta
	var mm: MultiMesh = boats.multimesh
	if mm == null:
		return
	for i in range(mm.instance_count):
		var tr: Transform3D = _boat_base[i]
		var bob: float = sin(_elapsed * 0.8 + float(i) * 1.7) * 0.04
		var roll: Basis = Basis(Vector3(0, 0, 1), sin(_elapsed * 0.6 + float(i) * 1.3) * 0.02)
		mm.set_instance_transform(i, Transform3D(
			roll * tr.basis,
			tr.origin + Vector3(0, bob, 0),
		))

# ---------------------------------------------------------------------------
# 树木选址：沿路网 + 公园密植，剔除街廊/池塘/路口，数量级 200+
# ---------------------------------------------------------------------------
func _generate_tree_sites(rng: RandomNumberGenerator) -> void:
	for road in Config.ROAD_LINES:
		for ti in range(14):
			var t: float = -208.0 + float(ti) * 32.0
			for side in [-1.0, 1.0]:
				_try_tree(rng, float(road) + float(side) * 9.5, t)
				_try_tree(rng, t, float(road) + float(side) * 9.5)
	for center in [Vector2(-156.0, 0.0), Vector2(156.0, 0.0)]:
		for _i in range(46):
			var a: float = rng.randf() * TAU
			var r: float = sqrt(rng.randf()) * 30.0
			_try_tree(rng, center.x + cos(a) * r, center.y + sin(a) * r)

func _try_tree(rng: RandomNumberGenerator, x: float, z: float) -> void:
	if absf(x) > 248.0 or absf(z) > 248.0:
		return
	var h: float = rng.randf_range(3.2, 6.4)
	var crown: float = rng.randf_range(1.6, 2.8)
	var size: Vector3 = Vector3(crown * 2.0, h, crown * 2.0)
	# 占位真源：道路/广场/水域 reserved，建筑/分区 occupied，统一在这里避让
	var wanted: Vector3 = Vector3(x, Config.GROUND_Y, z)
	var spot: Vector3 = Placement.find_nearest_free(wanted, size)
	if spot.y < -900.0:
		return
	# 树干底面贴地：树冠中心按 h 计算，避免悬空或埋地
	_tree_sites.append({
		"x": spot.x,
		"z": spot.z,
		"h": h,
		"c": crown,
		"k": rng.randi_range(0, TREE_COLORS.size() - 1),
	})
	Placement.register("tree_%d" % _tree_sites.size(),
		Placement.box_at(spot + Vector3(0.0, h * 0.5, 0.0), size))

# ---------------------------------------------------------------------------
# 水面：半透明圆盘（能看见水下的锦鲤/金鱼）+ 池底卵石盘 + 夜间自发光微光
# ---------------------------------------------------------------------------
func _build_water() -> void:
	var txs: Array[Transform3D] = []
	var cols: Array[Color] = []
	txs.append(Transform3D(
		Basis().scaled(Vector3(Config.POND_R, 0.02, Config.POND_R)),
		Vector3(Config.POND_X, Config.WATER_SURFACE_Y, Config.POND_Z),
	))
	cols.append(Config.COL_WATER)
	_apply_mm(water, _cylinder_mesh(48, 1.0, 1.0), _water_mat, txs, cols)
	# 池底：盖住草地，卵石贴图压暗成深水色；鱼在池底与水面之间游
	if pond_bed != null:
		var btx: Array[Transform3D] = []
		var bcols: Array[Color] = []
		btx.append(Transform3D(
			Basis().scaled(Vector3(Config.POND_R + 0.1, 0.02, Config.POND_R + 0.1)),
			Vector3(Config.POND_X, Config.POND_BED_Y, Config.POND_Z),
		))
		bcols.append(Color(0.30, 0.36, 0.34, 1.0))
		_apply_mm(pond_bed, _cylinder_mesh(48, 1.0, 1.0), _mat(0.9, 0.0, "pebbles", 2.0), btx, bcols)

# ---------------------------------------------------------------------------
# 直圆柱：树干 + 六角亭台基/柱/鼓座 + 荷叶（1 DC）
# ---------------------------------------------------------------------------
func _build_cylinders(rng: RandomNumberGenerator) -> void:
	var txs: Array[Transform3D] = []
	var cols: Array[Color] = []
	# 树干已由 _build_trees_card 的树皮 MultiMesh 承担，这里只留亭台与荷叶
	var px: float = Config.PAVILION_X
	var pz: float = Config.PAVILION_Z
	txs.append(Transform3D(Basis().scaled(Vector3(3.8, 0.5, 3.8)), Vector3(px, 0.25, pz)))
	cols.append(Config.COL_STONE)
	for i in range(6):
		var a: float = TAU * float(i) / 6.0
		txs.append(Transform3D(
			Basis().scaled(Vector3(0.3, 3.2, 0.3)),
			Vector3(px + cos(a) * 3.2, 2.1, pz + sin(a) * 3.2),
		))
		cols.append(Config.COL_RED)
	txs.append(Transform3D(Basis().scaled(Vector3(1.5, 0.9, 1.5)), Vector3(px, 7.2, pz)))
	cols.append(Color(0.85, 0.83, 0.76, 1.0))

	# 荷叶：绿色扁圆柱
	for _i in range(LOTUS_COUNT):
		var a: float = rng.randf() * TAU
		var r: float = sqrt(rng.randf()) * (Config.POND_R - 1.3)
		txs.append(Transform3D(
			Basis().scaled(Vector3(0.42, 0.025, 0.42)),
			Vector3(Config.POND_X + cos(a) * r, Config.WATER_SURFACE_Y + 0.03, Config.POND_Z + sin(a) * r),
		))
		cols.append(Color(0.20, 0.44, 0.24, 1.0))

	_apply_mm(cylinders, _cylinder_mesh(12, 1.0, 1.0), _mat(0.84, 0.03), txs, cols)

# ---------------------------------------------------------------------------
# 锥体：六角亭双层顶（CylinderMesh 顶面半径小）+ 针叶树冠（1 DC）
# ---------------------------------------------------------------------------
func _build_roofs() -> void:
	var txs: Array[Transform3D] = []
	var cols: Array[Color] = []
	var px: float = Config.PAVILION_X
	var pz: float = Config.PAVILION_Z
	# 下层锥顶
	txs.append(Transform3D(
		Basis(Vector3.UP, PI / 6.0) * Basis.from_scale(Vector3(4.1, 3.2, 4.1)),
		Vector3(px, 5.3, pz),
	))
	cols.append(Config.COL_TILE)
	# 上层锥顶
	txs.append(Transform3D(
		Basis(Vector3.UP, PI / 6.0) * Basis.from_scale(Vector3(2.2, 2.0, 2.2)),
		Vector3(px, 8.65, pz),
	))
	cols.append(Config.COL_TILE)
	# 树冠已由交叉叶片卡片承担（见 _build_trees_card），这里只保留六角亭双层顶
	_apply_mm(roofs, _cylinder_mesh(6, 0.05, 1.0), _mat(0.86, 0.02), txs, cols)

# ---------------------------------------------------------------------------
# 盒体：石圈 + 亭梁栏杆 + 假山岩壁 + 瀑布（1 DC）
# ---------------------------------------------------------------------------
func _build_boxes(_rng: RandomNumberGenerator) -> void:
	var txs: Array[Transform3D] = []
	var cols: Array[Color] = []
	# 池塘石圈：28 段切向盒。
	# Basis(UP, θ) 把盒子的 X 轴转到 (cos θ, 0, -sin θ)，要让长边沿切线 (-sin a, 0, cos a)，
	# 必须取 θ = π/2 - a；写成 a + π/2 时只有 a=0/π 才对，其余段全部歪成放射状。
	var seg: int = 28
	var radius: float = Config.POND_R + 0.25
	var seg_len: float = TAU * radius / float(seg) * 1.06
	for i in range(seg):
		var a: float = TAU * float(i) / float(seg)
		var basis: Basis = Basis(Vector3.UP, PI * 0.5 - a) * Basis.from_scale(
			Vector3(seg_len, 0.56, 0.55))
		txs.append(Transform3D(basis, Vector3(
			Config.POND_X + cos(a) * radius, 0.30, Config.POND_Z + sin(a) * radius)))
		cols.append(Config.COL_STONE)

	# 六角亭：顶梁 + 上下横栏 + 立杆
	var px: float = Config.PAVILION_X
	var pz: float = Config.PAVILION_Z
	for i in range(6):
		var a0: float = TAU * float(i) / 6.0
		var a1: float = TAU * float(i + 1) / 6.0
		var am: float = (a0 + a1) * 0.5
		var mx: float = px + cos(am) * 3.2
		var mz: float = pz + sin(am) * 3.2
		var yaw: float = am + PI * 0.5
		txs.append(Transform3D(
			Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(3.25, 0.18, 0.18)),
			Vector3(mx, 3.75, mz)))
		cols.append(Config.COL_WOOD)
		for yy in [0.95, 1.42]:
			txs.append(Transform3D(
				Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(3.1, 0.07, 0.07)),
				Vector3(mx, yy, mz)))
			cols.append(Config.COL_RED)
		for b in range(1, 4):
			var t: float = float(b) / 4.0
			var bx: float = px + cos(a0) * 3.2 * (1.0 - t) + cos(a1) * 3.2 * t
			var bz: float = pz + sin(a0) * 3.2 * (1.0 - t) + sin(a1) * 3.2 * t
			txs.append(Transform3D(
				Basis().scaled(Vector3(0.07, 0.5, 0.07)), Vector3(bx, 1.18, bz)))
			cols.append(Config.COL_RED)

	# 瀑布：细长蓝白盒体 + 岩壁 + 底部泡沫
	_add_box(txs, cols, Vector3(3.4, 5.6, 1.2), Vector3(-26.5, 2.8, 11.4), Config.COL_STONE)
	_add_box(txs, cols, Vector3(2.2, 6.0, 0.18), Vector3(-26.5, 5.0, 12.05),
		Color(0.62, 0.82, 0.90, 1.0))
	_add_box(txs, cols, Vector3(2.6, 0.12, 1.2), Vector3(-26.5, 0.26, 12.5),
		Color(0.85, 0.93, 0.96, 1.0))

	_apply_mm(boxes, _box_mesh(), _mat(0.84, 0.04, "stone", 2.0), txs, cols)

# ---------------------------------------------------------------------------
# 球体：树冠 + 假山石块 + 灌木花坛 + 荷花 + 宝顶（1 DC）
# ---------------------------------------------------------------------------
func _build_foliage(rng: RandomNumberGenerator) -> void:
	var txs: Array[Transform3D] = []
	var cols: Array[Color] = []
	# 树冠已由 alpha 叶片卡片承担，这里只保留假山 / 花坛 / 荷花 / 宝顶
	# 假山：2 簇不规则石块 + 主峰
	for center in [Vector2(-27.0, 18.0), Vector2(-8.0, 24.0)]:
		for _i in range(15):
			var a: float = rng.randf() * TAU
			var r: float = sqrt(rng.randf()) * 2.4
			var s: float = rng.randf_range(0.5, 1.3)
			var axis: Vector3 = Vector3(rng.randf(), rng.randf(), rng.randf()).normalized()
			var basis: Basis = Basis(axis, rng.randf() * TAU) * Basis.from_scale(
				Vector3(s, s * rng.randf_range(0.7, 1.5), s * 0.9))
			txs.append(Transform3D(basis, Vector3(
				center.x + cos(a) * r, s * 0.65, center.y + sin(a) * r)))
			cols.append(Color(0.34, 0.31, 0.27, 1.0).lightened(rng.randf_range(0.0, 0.1)))
		txs.append(Transform3D(
			Basis().scaled(Vector3(1.4, 2.3, 1.2)), Vector3(center.x, 1.5, center.y)))
		cols.append(Color(0.30, 0.28, 0.25, 1.0))

	# 池塘边灌木与花丛：绿色灌木本体 + 顶部小花簇（避免整颗彩球塑料感；不额外消耗 rng 保持后续点位不变）
	var flower_txs: Array[Transform3D] = []
	var flower_cols: Array[Color] = []
	for i in range(36):
		var a: float = rng.randf() * TAU
		var r: float = Config.POND_R + rng.randf_range(1.0, 4.0)
		var s: float = rng.randf_range(0.3, 0.6)
		var base_pos := Vector3(Config.POND_X + cos(a) * r, s * 0.55, Config.POND_Z + sin(a) * r)
		txs.append(Transform3D(
			Basis().scaled(Vector3(s * 1.25, s * 0.85, s * 1.25)), base_pos))
		cols.append(Color(0.22, 0.42, 0.23, 1.0).lightened(float(i % 3) * 0.04))
		_add_blossom_cluster(base_pos, s, i, flower_txs, flower_cols)

	# 亭周花丛
	for i in range(18):
		var a: float = TAU * float(i) / 18.0
		var s: float = rng.randf_range(0.28, 0.5)
		var base_pos2 := Vector3(Config.PAVILION_X + cos(a) * 4.6, s * 0.55, Config.PAVILION_Z + sin(a) * 4.6)
		txs.append(Transform3D(
			Basis().scaled(Vector3(s * 1.2, s * 0.85, s * 1.2)), base_pos2))
		cols.append(Color(0.24, 0.44, 0.24, 1.0).lightened(float(i % 3) * 0.04))
		_add_blossom_cluster(base_pos2, s, i + 40, flower_txs, flower_cols)

	# 荷花朵
	for _i in range(6):
		var a: float = rng.randf() * TAU
		var r: float = rng.randf() * (Config.POND_R - 2.0)
		txs.append(Transform3D(
			Basis().scaled(Vector3(0.22, 0.18, 0.22)),
			Vector3(Config.POND_X + cos(a) * r, Config.WATER_SURFACE_Y + 0.12, Config.POND_Z + sin(a) * r)))
		cols.append(Color(0.96, 0.78, 0.82, 1.0))

	# 亭顶宝顶
	txs.append(Transform3D(
		Basis().scaled(Vector3(0.24, 0.24, 0.24)),
		Vector3(Config.PAVILION_X, 9.95, Config.PAVILION_Z)))
	cols.append(Color(0.85, 0.72, 0.40, 1.0))

	_apply_mm(foliage, _sphere_mesh(8, 5), _mat(0.92, 0.02), txs, cols)
	foliage.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var flower_node := MultiMeshInstance3D.new()
	flower_node.name = "FlowerTops"
	flower_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(flower_node)
	_apply_mm(flower_node, _sphere_mesh(8, 4), _mat(0.88, 0.0), flower_txs, flower_cols)

# ---------------------------------------------------------------------------
# 真实质感树木：树皮树干 + 3 分枝 + alpha 叶片交叉卡片（web 版 scenery.js 口径）
# 4 组叶色 MultiMesh + 树干 + 分枝 = 6 DC，替代原球柱树/彩色球
# ---------------------------------------------------------------------------
# 叶簇 [x, y, z, scale]（相对树干顶部，单位 s）。旧实现只有 5 簇且贴图本身覆盖率低，
# 树冠看起来像散点；扩到 9 簇并做上下两层，冠幅与厚度才够。
const LEAF_CLUSTERS: Array = [
	[0.0, 0.90, 0.0, 1.15],
	[0.85, 1.35, 0.30, 0.95],
	[-0.85, 1.30, -0.25, 0.93],
	[0.15, 1.95, -0.35, 0.86],
	[-0.35, 0.55, 0.75, 0.82],
	[0.55, 0.75, -0.80, 0.84],
	[-0.60, 1.75, 0.55, 0.80],
	[0.95, 0.80, -0.20, 0.78],
	[0.0, 2.45, 0.10, 0.72],
]

func _new_mm(mesh: Mesh, count: int) -> MultiMesh:
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = count
	return mm

# 使用网页版同款叶片贴图；卡片尺寸由调用方传入（当前 3.2×2.7）。
# UV 下=1 上=0，叶贴图与 Canvas 导出图方向一致。
func _crossed_card_mesh(w: float, h: float) -> ArrayMesh:
	var verts: PackedVector3Array = PackedVector3Array()
	var uvs: PackedVector2Array = PackedVector2Array()
	var inds: PackedInt32Array = PackedInt32Array()
	# 三向（0/60/120°）而非两向正交：叶簇从任何角度看都有厚度，
	# 两向时侧视只剩一条线，树冠显得稀疏。
	for rot in [0.0, PI / 3.0, PI * 2.0 / 3.0]:
		var ca: float = cos(rot)
		var sa: float = sin(rot)
		var base: int = verts.size()
		# 以簇中心为原点（y 从 -h/2 到 +h/2）：旧实现以底边为原点，
		# 簇偏移 0.9s 全部加在树干顶之上，树干与树冠之间出现 0.9s 空隙。
		var corners: Array[Vector3] = [
			Vector3(-w * 0.5, -h * 0.5, 0.0), Vector3(w * 0.5, -h * 0.5, 0.0),
			Vector3(w * 0.5, h * 0.5, 0.0), Vector3(-w * 0.5, h * 0.5, 0.0),
		]
		for c in corners:
			verts.append(Vector3(c.x * ca - c.z * sa, c.y, c.x * sa + c.z * ca))
		uvs.append(Vector2(0, 1)); uvs.append(Vector2(1, 1))
		uvs.append(Vector2(1, 0)); uvs.append(Vector2(0, 0))
		inds.append(base); inds.append(base + 2); inds.append(base + 1)
		inds.append(base); inds.append(base + 3); inds.append(base + 2)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = inds
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

func _leaf_material(file: String) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_texture = Assets.texture(file)
	# Godot 4.7 用 transparency + TRANSPARENCY_ALPHA_SCISSOR（无 alpha_mode 属性）
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	# 0.38 会把叶片贴图里大量半透明边缘裁掉，冠层只剩零星散点；0.22 保留完整叶形。
	mat.alpha_scissor_threshold = 0.22
	mat.roughness = 0.95
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	# 双面卡片背面法线朝外会被照成近黑；用 wrap 漫反射让背光叶面也保有亮度。
	mat.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT_WRAP
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	return mat

func _build_trees_card(rng: RandomNumberGenerator) -> void:
	if tree_trunks == null or _tree_sites.is_empty():
		return
	var count: int = _tree_sites.size()
	# 网页版 m.trunk = woodTexture(66,40,26)，不是 CC0 杉树皮。
	var bark_mat: StandardMaterial3D = Assets.pbr_material("web_trunk", Color.WHITE, 0.95).duplicate() as StandardMaterial3D
	bark_mat.vertex_color_use_as_albedo = true
	bark_mat.vertex_color_is_srgb = true
	bark_mat.uv1_scale = Vector3(1.0, 2.0, 1.0)
	var trunk_mesh: CylinderMesh = CylinderMesh.new()
	trunk_mesh.top_radius = 0.16
	trunk_mesh.bottom_radius = 0.32
	trunk_mesh.height = 1.0
	trunk_mesh.radial_segments = 8
	trunk_mesh.rings = 1
	var trunk_mm: MultiMesh = _new_mm(trunk_mesh, count)
	tree_trunks.multimesh = trunk_mm
	tree_trunks.material_override = bark_mat
	var branch_mesh: CylinderMesh = CylinderMesh.new()
	branch_mesh.top_radius = 0.04
	branch_mesh.bottom_radius = 0.09
	branch_mesh.height = 1.0
	branch_mesh.radial_segments = 5
	branch_mesh.rings = 1
	var branch_mm: MultiMesh = _new_mm(branch_mesh, count * 3)
	tree_branches.multimesh = branch_mm
	tree_branches.material_override = bark_mat

	var leaf_nodes: Array[MultiMeshInstance3D] = [leaf_green, leaf_dark, leaf_autumn, leaf_blossom]
	var leaf_files: Array[String] = ["leaf_green.png", "leaf_dark.png", "leaf_autumn.png", "blossom.png"]
	var leaf_counts: Array[int] = [0, 0, 0, 0]
	for site in _tree_sites:
		leaf_counts[_leaf_group(int(site["k"]))] += LEAF_CLUSTERS.size()
	# 与网页版 buildRealTree 一致：2.9×2.4 叶卡片比例。
	var card_mesh: ArrayMesh = _crossed_card_mesh(3.2, 2.7)
	var leaf_mms: Array[MultiMesh] = []
	for g in range(4):
		var mm: MultiMesh = _new_mm(card_mesh, maxi(leaf_counts[g], 1))
		leaf_mms.append(mm)
		leaf_nodes[g].multimesh = mm
		leaf_nodes[g].material_override = _leaf_material(leaf_files[g])

	var cursors: Array[int] = [0, 0, 0, 0]
	for i in range(count):
		var site: Dictionary = _tree_sites[i]
		var x: float = float(site["x"])
		var z: float = float(site["z"])
		var h: float = float(site["h"])
		var s: float = h / 5.2
		var trunk_h: float = 2.8 * s
		trunk_mm.set_instance_transform(i, Transform3D(
			Basis().scaled(Vector3(s, trunk_h, s)), Vector3(x, trunk_h * 0.5, z)))
		trunk_mm.set_instance_color(i, Color.WHITE)
		# 分枝：从树干顶部向外上方斜出，末端落在叶簇内。
		# 旧实现把圆柱中心放在 (cos a, sin a) 偏移处，但 basis 把 Y 轴倒向 -sin a，
		# 方向与偏移相反 → 分枝横穿树干向另一侧伸出，看起来像三条腿。
		var attach: Vector3 = Vector3(x, trunk_h * 0.84, z)
		var branch_len: float = 1.35 * s
		for b in range(3):
			var a: float = TAU * float(b) / 3.0 + float(i) * 0.37
			var basis: Basis = Basis(Vector3.UP, a) * Basis(Vector3.FORWARD, 0.62)
			var axis: Vector3 = basis.y.normalized()
			branch_mm.set_instance_transform(i * 3 + b, Transform3D(
				basis * Basis.from_scale(Vector3(s, branch_len, s)),
				attach + axis * (branch_len * 0.5)))
			branch_mm.set_instance_color(i * 3 + b, Color.WHITE)
		var gi: int = _leaf_group(int(site["k"]))
		for c in range(LEAF_CLUSTERS.size()):
			var cl: Array = LEAF_CLUSTERS[c]
			var cs: float = float(cl[3]) * s
			leaf_mms[gi].set_instance_transform(cursors[gi], Transform3D(
				Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(cs, cs, cs)),
				Vector3(x + float(cl[0]) * s, trunk_h + float(cl[1]) * s, z + float(cl[2]) * s)))
			# 必须显式写白：MultiMesh instance color 默认透明黑会把贴图乘黑/裁掉
			leaf_mms[gi].set_instance_color(cursors[gi], Color.WHITE)
			cursors[gi] += 1
	for g in range(4):
		for i in range(cursors[g], leaf_mms[g].instance_count):
			leaf_mms[g].set_instance_transform(i, Transform3D(
				Basis().scaled(Vector3(0.0001, 0.0001, 0.0001)), Vector3(0.0, -1000.0, 0.0)))
	print("SCENERY card_trees=", count, " leaf_instances=", cursors)

func _leaf_group(k: int) -> int:
	if k == 2: return 1
	if k == 3: return 2
	if k == 4: return 3
	return 0

# ---------------------------------------------------------------------------
# 乌篷船：小盒体组合，_process 中更新 instance transform 做轻微浮动
# ---------------------------------------------------------------------------
func _add_blossom_cluster(center: Vector3, s: float, seed_i: int, txs: Array[Transform3D], cols: Array[Color]) -> void:
	var soft_petals: Array[Color] = [
		Color(0.86, 0.36, 0.38, 1.0), Color(0.90, 0.76, 0.36, 1.0), Color(0.94, 0.92, 0.86, 1.0),
		Color(0.78, 0.50, 0.72, 1.0), Color(0.92, 0.56, 0.40, 1.0),
	]
	for k in range(4):
		var ang: float = float(seed_i * 7 + k * 3) * 1.1
		var off_r: float = (0.28 if k > 0 else 0.0) * s
		var top: Vector3 = center + Vector3(cos(ang) * off_r, s * 0.55 + (0.06 * s if k == 0 else 0.0), sin(ang) * off_r)
		var bs: float = maxf(s * (0.28 if k == 0 else 0.23), 0.08)
		txs.append(Transform3D(Basis().scaled(Vector3(bs, bs * 0.7, bs)), top))
		cols.append(soft_petals[(seed_i + k) % soft_petals.size()])


# 乌篷船网格：木质船底、两侧船舷、首尾挡板、弧形乌篷与小木桨（顶点色绘制，MultiMesh 实例色设白）
func _build_boat_mesh() -> ArrayMesh:
	var g := Geo.new()
	g.color = Color(0.42, 0.28, 0.16, 1.0)
	g.box(Vector3(0.0, 0.06, 0.0), Vector3(0.95, 0.12, 2.5))
	# 两侧船舷微外倾
	g.box_xform(Transform3D(Basis(Vector3.FORWARD, 0.16), Vector3(-0.46, 0.26, 0.0)), Vector3(0.07, 0.36, 2.45))
	g.box_xform(Transform3D(Basis(Vector3.FORWARD, -0.16), Vector3(0.46, 0.26, 0.0)), Vector3(0.07, 0.36, 2.45))
	g.color = Color(0.48, 0.33, 0.20, 1.0)
	g.box(Vector3(0.0, 0.20, 1.28), Vector3(0.72, 0.32, 0.16))
	g.box(Vector3(0.0, 0.20, -1.28), Vector3(0.72, 0.32, 0.16))
	g.color = Color(0.20, 0.18, 0.15, 1.0)
	# 乌篷三段弧面顶
	g.box_xform(Transform3D(Basis(Vector3.RIGHT, -0.18), Vector3(0.0, 0.72, -0.42)), Vector3(1.0, 0.05, 0.45))
	g.box(Vector3(0.0, 0.79, 0.0), Vector3(1.04, 0.05, 0.5))
	g.box_xform(Transform3D(Basis(Vector3.RIGHT, 0.18), Vector3(0.0, 0.72, 0.42)), Vector3(1.0, 0.05, 0.45))
	g.color = Color(0.36, 0.25, 0.15, 1.0)
	for sx in [-0.45, 0.45]:
		for sz in [-0.48, 0.48]:
			g.box(Vector3(float(sx), 0.55, float(sz)), Vector3(0.045, 0.42, 0.045))
	# 小木桨斜靠船尾
	g.rod(Vector3(0.58, 0.52, -0.9), Vector3(0.3, 0.5, 0.8).normalized(), 0.025, 1.5, 6)
	return g.commit()


func _build_boats() -> void:
	var txs: Array[Transform3D] = []
	var cols: Array[Color] = []
	for i in range(2):
		var bx: float = -19.0 if i == 0 else -11.5
		var bz: float = 18.0 if i == 0 else 13.5
		var yaw: float = 0.28 if i == 0 else -0.34
		txs.append(Transform3D(Basis(Vector3.UP, yaw), Vector3(bx, 0.34, bz)))
		cols.append(Color.WHITE)
	_apply_mm(boats, _build_boat_mesh(), _mat(0.86, 0.02), txs, cols)
	_boat_base = txs.duplicate()

# 夜间水面微光
func _on_time_changed(preset: String) -> void:
	var night: float = 0.0
	if Config.TIME_PRESETS.has(preset):
		night = float(Config.TIME_PRESETS[preset]["night"])
	_water_mat.emission_energy_multiplier = night * 0.45

# ---------------------------------------------------------------------------
# 通用工具
# ---------------------------------------------------------------------------
func _add_box(txs: Array[Transform3D], cols: Array[Color], size: Vector3, pos: Vector3, color: Color) -> void:
	txs.append(Transform3D(Basis().scaled(size), pos))
	cols.append(color)

func _apply_mm(node: MultiMeshInstance3D, mesh: Mesh, material: Material,
		txs: Array[Transform3D], cols: Array[Color]) -> void:
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = txs.size()
	for i in range(txs.size()):
		mm.set_instance_transform(i, txs[i])
		mm.set_instance_color(i, cols[i])
	node.multimesh = mm
	node.material_override = material

func _box_mesh() -> BoxMesh:
	var box: BoxMesh = BoxMesh.new()
	box.size = Vector3.ONE
	return box

func _cylinder_mesh(segments: int, top: float, bottom: float) -> CylinderMesh:
	var mesh: CylinderMesh = CylinderMesh.new()
	mesh.radial_segments = segments
	mesh.rings = 1
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = 1.0
	return mesh

func _sphere_mesh(radial: int, rings: int) -> SphereMesh:
	var mesh: SphereMesh = SphereMesh.new()
	mesh.radius = 1.0
	mesh.height = 2.0
	mesh.radial_segments = radial
	mesh.rings = rings
	return mesh

func _mat(roughness: float, metallic: float, set_name: String = "", tiling: float = 1.0) -> StandardMaterial3D:
	var mat: StandardMaterial3D
	if set_name != "":
		mat = Assets.pbr_material(set_name, Color.WHITE, roughness).duplicate() as StandardMaterial3D
		# 园林构件（亭台/花箱/船）尺寸差异大，BoxMesh 的 0..1 UV 会把贴图拉伸；
		# 改用世界坐标三平面投影。
		mat.uv1_triplanar = true
		mat.uv1_world_triplanar = true
		mat.uv1_scale = Vector3(0.5, 0.5, 0.5)
	else:
		mat = StandardMaterial3D.new()
		mat.albedo_color = Color.WHITE
		mat.roughness = roughness
	mat.metallic = metallic
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	return mat

func _make_water_mat() -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 1.0, 1.0, 0.58)
	# 半透明：鱼在水面之下，必须能透出来看；先画鱼（不透明）再画水面（透明）
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.16
	mat.metallic = 0.10
	mat.emission_enabled = true
	mat.emission = Config.COL_WATER
	mat.emission_energy_multiplier = 0.0
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	return mat

# ref: GF2 | 古镇风情步行街：门头 + 文字招牌 + 雨棚 + 灯笼 + 柜台货物 + 幌旗 + 外摆摊 + 骑楼 + 灯笼串
# 引擎: Godot 4.7.2-stable
# 装扮全部合并进一个多 surface ArrayMesh（solid / gloss / glow / sign / flag），
# 招牌与幌旗文字由 SubViewport 渲染成图集贴图，避免每家店一个 Label3D（50+ DC）。
extends Node3D

@onready var shop_structures: MultiMeshInstance3D = $ShopStructures
@onready var arcade_structures: MultiMeshInstance3D = $ArcadeStructures
@onready var arcade_roofs: MultiMeshInstance3D = $ArcadeRoofs
@onready var lanterns: MultiMeshInstance3D = $Lanterns
@onready var real_shops: Node3D = $RealShops
@onready var decor: MeshInstance3D = $Decor

# 26 个 z 位（对齐 town.config.json commerce.zPositions）
const SHOP_Z: Array = [
	-175.0, -163.0, -151.0, -139.0, -127.0, -115.0,
	-79.0, -67.0, -55.0, -43.0, -31.0, -19.0, -7.0,
	7.0, 19.0, 31.0, 43.0, 55.0, 67.0, 79.0,
	115.0, 127.0, 139.0, 151.0, 163.0, 175.0,
]
const EAST_TYPE_SHIFT: int = 3
const EXCLUSION_X: float = -16.0
const EXCLUSION_Z: float = 16.0
const EXCLUSION_R: float = 11.0

# 8 业态招牌色（town.config.json commerce.types，顺序对齐 Config.SHOP_TYPES）
const SHOP_COLORS: Array[Color] = [
	Color(0.6196, 0.2471, 0.1961, 1.0), # 酒  #9e3f32
	Color(0.2471, 0.4392, 0.3294, 1.0), # 茶  #3f7054
	Color(0.3216, 0.4196, 0.6157, 1.0), # 布  #526b9d
	Color(0.3216, 0.4549, 0.2627, 1.0), # 药  #527443
	Color(0.5765, 0.3608, 0.2078, 1.0), # 客栈 #935c35
	Color(0.6392, 0.4824, 0.2078, 1.0), # 米  #a37b35
	Color(0.2235, 0.4549, 0.4824, 1.0), # 瓷  #39747b
	Color(0.4118, 0.3176, 0.5137, 1.0), # 书  #695183
]

# 骑楼 / 灯串（对齐 town.config.json pedestrianStreet）
const ARCADE_X: float = 6.9
const COLUMN_SPACING: float = 4.0
const LANTERN_Y: float = 3.6
const LANTERN_SAG: float = 0.85
const LANTERN_SPACING: float = 18.0
# 街边长椅：与花箱同一条线（x=±5.45），z 落在店铺门脸之间的空档（覆盖北骑楼段与南段主街）
const BENCH_X: float = 5.45
const BENCH_Z: Array = [-87.0, -67.0, -20.0, 13.0, 37.0, 73.0, 97.0, 121.0]

const REAL_SHOP_POOL: Array[String] = [
	"shop.glb", "qhouse1_2017.glb", "qhouse2.glb", "qhouse3.glb",
	"qhouse4.glb", "qhouse5.glb", "medieval_house.glb",
]

# 外摆摊位置（对齐 web 版 commerce.js stallSpots，z 取两店之间空档中点）
const STALL_SPOTS: Array = [
	[-5.65, -169.0], [5.65, -145.0], [-5.65, -61.0],
	[5.65, 61.0], [-5.65, 145.0], [5.65, 169.0],
]

# 常用色
const C_WOOD: Color = Color(0.420, 0.290, 0.196, 1.0)
const C_WOOD_DARK: Color = Color(0.235, 0.165, 0.114, 1.0)
const C_WOOD_LIGHT: Color = Color(0.596, 0.435, 0.286, 1.0)
const C_STONE: Color = Color(0.520, 0.500, 0.470, 1.0)
const C_GOLD: Color = Color(0.851, 0.643, 0.255, 1.0)
const C_LANTERN: Color = Color(0.659, 0.204, 0.165, 1.0)
const C_PORCELAIN: Color = Color(0.910, 0.925, 0.941, 1.0)
const C_COBALT: Color = Color(0.227, 0.431, 0.659, 1.0)
const C_LINEN: Color = Color(0.796, 0.749, 0.635, 1.0)
const C_PAPER: Color = Color(0.894, 0.843, 0.706, 1.0)
const C_CLAY: Color = Color(0.486, 0.290, 0.188, 1.0)
const C_POT: Color = Color(0.486, 0.290, 0.188, 1.0)
const C_POT_DARK: Color = Color(0.361, 0.208, 0.133, 1.0)
const C_INK: Color = Color(0.227, 0.227, 0.259, 1.0)
const C_GREEN: Color = Color(0.333, 0.494, 0.275, 1.0)
# 6 种招牌样式的底板色 / 边框色（与 tools/gen_sign_atlas.gd 的 STYLES 对应）
const SIGN_BOARD_COLORS: Array[Color] = [
	Color(0.118, 0.086, 0.063, 1.0),  # 黑底金字
	Color(0.545, 0.106, 0.086, 1.0),  # 朱红
	Color(0.741, 0.612, 0.435, 1.0),  # 原木
	Color(0.106, 0.196, 0.357, 1.0),  # 靛蓝
	Color(0.086, 0.235, 0.176, 1.0),  # 墨绿
	Color(0.925, 0.906, 0.855, 1.0),  # 白底黑字
]
const SIGN_FRAME_COLORS: Array[Color] = [
	Color(0.851, 0.643, 0.255, 1.0),
	Color(0.902, 0.741, 0.345, 1.0),
	Color(0.290, 0.196, 0.125, 1.0),
	Color(0.863, 0.843, 0.780, 1.0),
	Color(0.800, 0.647, 0.290, 1.0),
	Color(0.180, 0.140, 0.110, 1.0),
]

const ATLAS_COLS: int = 2
const ATLAS_ROWS: int = 4

var _lantern_mat: StandardMaterial3D
var _emit_mat: StandardMaterial3D
var _sign_mats: Dictionary = {}      # 6 种招牌样式各一个材质
var _flag_mats: Dictionary = {}      # 8 业态单字幌旗
var _vsign_mat: StandardMaterial3D
var _promo_mat: StandardMaterial3D
var _couplet_mat: StandardMaterial3D
var _real_shop_sites: Array[Dictionary] = []
# 供 NPC 查询：每家店的柜台 / 店主位 / 顾客位
var shops: Array[Dictionary] = []
# 供 NPC 查询：街边长椅（pos / yaw / taken）
var benches: Array[Dictionary] = []
var _pending_sign: bool = false


func _ready() -> void:
	_build_shops()
	_build_real_shops()
	_build_arcade()
	_build_lanterns()
	_build_sign_atlas()
	_build_decor()
	GameState.time_changed.connect(_on_time_changed)
	_on_time_changed(GameState.current_time)


# ---------------------------------------------------------------------------
# 店铺位：占位注册 + 门头（柱 / 楣 / 招牌底板 / 雨棚 / 灯笼 / 柜台 / 幌旗 / 杂物）
# ---------------------------------------------------------------------------
func _build_shops() -> void:
	var solid: Geo = Geo.new()
	var gloss: Geo = Geo.new()
	var glow: Geo = Geo.new()
	# 招牌按「样式 × 业态」分桶：6 种样式各一张贴图，每张贴图里 8 业态各占一行
	var signs: Dictionary = {}
	var flags: Dictionary = {}
	for st in range(Config.SIGN_STYLE_COUNT):
		signs[st] = Geo.new()
	for t in range(Config.SHOP_TYPES.size()):
		flags[t] = Geo.new()
	var vsigns: Geo = Geo.new()
	var promos: Geo = Geo.new()
	var couplets: Geo = Geo.new()

	for side in [-1.0, 1.0]:
		for i in range(SHOP_Z.size()):
			var z: float = float(SHOP_Z[i])
			var x: float = float(side) * Config.SHOP_X_OFFSET
			# 与网页版一致：西南角池塘留空，剔除 2 家 -> 26*2-2 = 50 家
			if Vector2(x - EXCLUSION_X, z - EXCLUSION_Z).length() < EXCLUSION_R:
				continue
			# 店铺主体（GLB 房屋）占位：进深 4.8m，前脸让到门头线之后。
			# 只避让 occupied（建筑/树），不避让 reserved：z=0 那条 14m 宽的横向路
			# 在步行街段已被石板铺装盖住，店铺位是固定商业布局，不能被它挤掉。
			# 被古镇民居挡住时沿街微调 ±1.5 / ±2.5m 找空位，而不是直接放弃。
			var placed_z: float = z
			var shop_box: AABB = AABB(
				Vector3(x - 2.4, Config.GROUND_Y, z - 4.3), Vector3(4.8, 4.6, 8.6))
			var site_ok: bool = false
			for dz in [0.0, 1.5, -1.5, 2.5, -2.5]:
				var trial: AABB = AABB(
					Vector3(x - 2.4, Config.GROUND_Y, z + float(dz) - 4.3), Vector3(4.8, 4.6, 8.6))
				if Placement.is_free_actor(trial):
					placed_z = z + float(dz)
					shop_box = trial
					site_ok = true
					break
			if not site_ok:
				print("PEDESTRIAN skip site side=", side, " z=", z)
				continue
			z = placed_z
			Placement.register("shop_%s_%d" % [str(side), i], shop_box)
			var shift: int = EAST_TYPE_SHIFT if side > 0.0 else 0
			var type_index: int = (i + shift) % SHOP_COLORS.size()
			var accent: Color = SHOP_COLORS[type_index]
			_real_shop_sites.append({"x": x, "z": z, "side": side, "type": type_index})

			# 门面区（门柱 + 柜台）占位：NPC 不得穿过门面，但顾客位在它外侧
			var fz0: float = z - 4.3
			var fx0: float = 7.05 if side > 0.0 else -8.75
			Placement.register("shopfront_%s_%d" % [str(side), i],
				AABB(Vector3(fx0, Config.GROUND_Y, fz0), Vector3(1.7, 2.2, 8.6)))

			shops.append({
				# index 必须与 _build_shopfront 收到的 i 一致：招牌样式按它轮换，
				# 外摆摊字号幌也按它算，两边不一致会出现「摊位幌子与店招不同款」。
				"side": side, "z": z, "type": type_index, "index": i,
				"front_x": float(side) * Config.SHOP_FRONT_X,
				"counter_x": float(side) * Config.SHOP_COUNTER_X,
				"keeper_x": float(side) * Config.SHOP_KEEPER_X,
				"customer_x": float(side) * Config.SHOP_CUSTOMER_X,
			})

			_build_shopfront(solid, gloss, glow, signs, flags, vsigns, promos, couplets,
				side, z, accent, type_index, i)

	_build_stalls(solid, gloss, glow, signs)
	_decor_geo = {"solid": solid, "gloss": gloss, "glow": glow}
	_decor_signs = signs
	_decor_flags = flags
	_decor_vsigns = vsigns
	_decor_promos = promos
	_decor_couplets = couplets


var _decor_geo: Dictionary = {}
var _decor_signs: Dictionary = {}
var _decor_flags: Dictionary = {}
var _decor_vsigns: Geo
var _decor_promos: Geo
var _decor_couplets: Geo


# 图集里第 idx 格的 UV 矩形（cols × rows 排布，格间留 gutter 防 mipmap 串色）
func _cell_uv(idx: int, cols: int, cell_w: float, cell_h: float, gutter: float,
		atlas_w: float, atlas_h: float) -> Rect2:
	var c: int = idx % cols
	var r: int = idx / cols
	return Rect2(
		float(c) * (cell_w + gutter) / atlas_w,
		float(r) * (cell_h + gutter) / atlas_h,
		cell_w / atlas_w,
		cell_h / atlas_h)


func _sign_uv(style: int, type_index: int) -> Rect2:
	return _cell_uv(type_index, 1, Config.SIGN_CELL_W, Config.SIGN_CELL_H,
		Config.SIGN_GUTTER, Config.SIGN_ATLAS_W, Config.SIGN_ATLAS_H)


func _flag_uv(type_index: int) -> Rect2:
	return _cell_uv(type_index, 4, Config.FLAG_CELL_W, Config.FLAG_CELL_H,
		Config.FLAG_GUTTER, Config.FLAG_ATLAS_W, Config.FLAG_ATLAS_H)


func _vsign_uv(type_index: int) -> Rect2:
	return _cell_uv(type_index, 4, Config.VSIGN_CELL_W, Config.VSIGN_CELL_H,
		Config.VSIGN_GUTTER, Config.VSIGN_ATLAS_W, Config.VSIGN_ATLAS_H)


func _promo_uv(idx: int) -> Rect2:
	return _cell_uv(idx, 1, Config.PROMO_CELL_W, Config.PROMO_CELL_H,
		Config.PROMO_GUTTER, Config.PROMO_ATLAS_W, Config.PROMO_ATLAS_H)


func _couplet_uv(idx: int) -> Rect2:
	return _cell_uv(idx, 8, Config.COUPLET_CELL_W, Config.COUPLET_CELL_H,
		Config.COUPLET_GUTTER, Config.COUPLET_ATLAS_W, Config.COUPLET_ATLAS_H)


# 单家店的门头。全部用绝对坐标：side 决定朝街心方向（-side * x）。
func _build_shopfront(solid: Geo, gloss: Geo, glow: Geo, signs: Dictionary, flags: Dictionary,
		vsigns: Geo, promos: Geo, couplets: Geo,
		side: float, z: float, accent: Color, type_index: int, index: int) -> void:
	# 招牌样式按店序轮换：同一条街 6 种样式交替出现，不再千店一面
	var sign_style: int = (index * 5 + int(side + 2.0)) % Config.SIGN_STYLE_COUNT
	var sign: Geo = signs[sign_style]
	var flag: Geo = flags[type_index]
	var fx: float = side * Config.SHOP_FRONT_X
	var cx: float = side * Config.SHOP_COUNTER_X
	var toward: float = -side   # 朝街心的 x 方向

	# --- 门柱 + 柱础 + 门楣 ---
	for dz in [-3.9, 3.9]:
		solid.color = C_STONE
		solid.box(Vector3(fx, 0.16, z + float(dz)), Vector3(0.44, 0.32, 0.44))
		solid.color = C_WOOD_DARK
		solid.box(Vector3(fx, 1.90, z + float(dz)), Vector3(0.24, 3.5, 0.24))
		# 雀替：柱与楣之间的斜撑
		solid.box(Vector3(fx, 3.18, z + float(dz) - signf(float(dz)) * 0.36), Vector3(0.14, 0.14, 0.62))
	solid.color = C_WOOD_DARK
	solid.box(Vector3(fx, 3.50, z), Vector3(0.26, 0.26, 8.3))
	solid.color = C_WOOD
	solid.box(Vector3(fx, 3.70, z), Vector3(0.34, 0.14, 8.6))
	# 门楣下的门帘（业态色）
	solid.color = accent.darkened(0.15)
	for k in range(5):
		solid.box(Vector3(fx - toward * 0.02, 2.06, z - 1.5 + float(k) * 0.75),
			Vector3(0.03, 0.88 + float(k % 2) * 0.10, 0.68))

	# --- 招牌：木底板 + 金边 + 文字贴图（朝街心） ---
	# 招牌挂在门楣下、雨棚之上：雨棚顶边最高 2.59，招牌底边 2.66，互不遮挡
	var sy: float = 3.02
	# 底板与边框颜色跟随招牌样式（黑底金字 / 朱红 / 原木 / 靛蓝 / 墨绿 / 白底黑字）
	solid.color = SIGN_BOARD_COLORS[sign_style]
	solid.box(Vector3(fx + toward * 0.12, sy, z), Vector3(0.10, 0.86, 3.00))
	solid.color = SIGN_FRAME_COLORS[sign_style]
	solid.box(Vector3(fx + toward * 0.16, sy + 0.43, z), Vector3(0.06, 0.05, 3.06))
	solid.box(Vector3(fx + toward * 0.16, sy - 0.43, z), Vector3(0.06, 0.05, 3.06))
	solid.box(Vector3(fx + toward * 0.16, sy, z - 1.50), Vector3(0.06, 0.90, 0.05))
	solid.box(Vector3(fx + toward * 0.16, sy, z + 1.50), Vector3(0.06, 0.90, 0.05))
	var sc: Vector3 = Vector3(fx + toward * 0.19, sy, z)
	_sign_quad(sign, sc, Vector3(0.0, 0.0, side), 2.74, 0.66, _sign_uv(sign_style, type_index))

	# --- 竖招牌：门柱外侧挑出的竖排店名牌（隔店出现，避免全是横匾） ---
	if index % 2 == 0:
		var vz: float = z + 3.9 * (1.0 if index % 4 == 0 else -1.0)
		var vpos: Vector3 = Vector3(side * 7.72, 2.52, vz)
		solid.color = C_WOOD_DARK
		solid.rod(vpos + Vector3(0.0, 1.14, 0.0), Vector3(0.0, 0.0, 1.0), 0.026, 0.72, 6)
		solid.box(vpos, Vector3(0.05, 2.10, 0.60))
		_flag_quad(vsigns, vpos + Vector3(toward * 0.03, 0.0, 0.0),
			Vector3(0.0, 0.0, side), 0.54, 2.02, _vsign_uv(type_index))

	# --- 对联：门柱内侧的竖条红纸（每店一副，按店序轮换） ---
	if index % 3 != 2:
		var pair: int = index % Config.COUPLET_PAIRS.size()
		for k in range(2):
			var cz: float = z + (3.62 if k == 0 else -3.62)
			var cpos: Vector3 = Vector3(fx + toward * 0.14, 1.72, cz)
			solid.color = Color(0.741, 0.118, 0.098)
			solid.box(cpos, Vector3(0.02, 1.90, 0.30))
			_sign_quad(couplets, cpos + Vector3(toward * 0.015, 0.0, 0.0),
				Vector3(0.0, 0.0, side), 0.27, 1.84, _couplet_uv(pair * 2 + k))

	# --- 促销横幅：雨棚下的红底黄字条幅（接地气，隔店出现） ---
	if index % 4 == 1:
		var pidx: int = index % Config.PROMO_TEXTS.size()
		var ppos: Vector3 = Vector3(side * 7.10, 1.86, z)
		solid.color = Color(0.780, 0.110, 0.090)
		solid.box(ppos, Vector3(0.02, 0.30, 2.40))
		_sign_quad(promos, ppos + Vector3(toward * 0.015, 0.0, 0.0),
			Vector3(0.0, 0.0, side), 2.30, 0.26, _promo_uv(pidx))

	# --- 雨棚：业态色斜布 + 波浪垂边 + 挑杆 ---
	var awn_c: Vector3 = Vector3(side * 7.86, 2.50, z)
	var awn_basis: Basis = Basis(Vector3(0.0, 0.0, 1.0), side * 0.13)
	solid.color = accent
	solid.box_xform(Transform3D(awn_basis, awn_c), Vector3(1.52, 0.06, 5.4))
	solid.color = accent.darkened(0.12)
	for k in range(7):
		solid.box_xform(
			Transform3D(awn_basis, Vector3(side * 7.14, 2.28, z - 2.1 + float(k) * 0.70)),
			Vector3(0.04, 0.30 + float(k % 2) * 0.10, 0.66))
	solid.color = C_WOOD_DARK
	solid.rod(Vector3(side * 7.12, 2.42, z), Vector3(0.0, 0.0, 1.0), 0.035, 5.5, 6)
	solid.rod(Vector3(side * 7.86, 2.38, z - 2.6), Vector3(1.0, 0.0, 0.0), 0.03, 1.5, 6)
	solid.rod(Vector3(side * 7.86, 2.38, z + 2.6), Vector3(1.0, 0.0, 0.0), 0.03, 1.5, 6)
	# 雨棚与门楣之间的吊杆
	solid.rod(Vector3(side * 8.56, 2.92, z - 2.6), Vector3(0.0, 1.0, 0.0), 0.022, 1.10, 5)
	solid.rod(Vector3(side * 8.56, 2.92, z + 2.6), Vector3(0.0, 1.0, 0.0), 0.022, 1.10, 5)

	# --- 店门两侧灯笼（红身 + 金箍 + 流苏），夜间自发光 ---
	for dz in [-2.75, 2.75]:
		var lp: Vector3 = Vector3(side * 7.22, 2.02, z + float(dz))
		glow.color = C_LANTERN
		glow.ellipsoid(lp, Vector3(0.34, 0.40, 0.34), 10, 6)
		solid.color = C_GOLD
		solid.cylinder(lp + Vector3(0.0, 0.21, 0.0), 0.085, 0.085, 0.05, 8)
		solid.cylinder(lp + Vector3(0.0, -0.21, 0.0), 0.085, 0.085, 0.05, 8)
		solid.rod(lp + Vector3(0.0, -0.31, 0.0), Vector3(0.0, 1.0, 0.0), 0.014, 0.18, 5)
		solid.rod(lp + Vector3(0.0, 0.30, 0.0), Vector3(0.0, 1.0, 0.0), 0.012, 0.20, 5)

	# --- 柜台 + 台面 ---
	solid.color = C_WOOD
	solid.box(Vector3(cx, 0.45, z), Vector3(0.80, 0.90, 2.60))
	solid.color = C_WOOD_DARK
	solid.box(Vector3(cx, 0.935, z), Vector3(0.92, 0.07, 2.76))
	solid.color = C_WOOD_LIGHT
	solid.box(Vector3(cx + toward * 0.41, 0.45, z), Vector3(0.03, 0.70, 2.30))
	# 柜台两侧的货架立柱
	for dz in [-1.36, 1.36]:
		solid.color = C_WOOD_DARK
		solid.box(Vector3(cx, 0.95, z + float(dz)), Vector3(0.10, 1.90, 0.10))

	# --- 货物：8 业态各自一套 ---
	_add_goods(solid, gloss, glow, type_index, Vector3(cx, 0.97, z), side)

	# --- 幌旗：门柱外侧竖挂的单字布幌（布面垂直于街道，迎着人流） ---
	var fpos: Vector3 = Vector3(side * 7.75, 2.30, z + 4.35 * (1.0 if index % 2 == 0 else -1.0))
	solid.color = C_WOOD_DARK
	solid.rod(fpos + Vector3(0.0, 0.86, 0.0), Vector3(1.0, 0.0, 0.0), 0.028, 0.9, 6)
	_flag_quad(flag, fpos, Vector3(1.0, 0.0, 0.0), 0.70, 1.50, _flag_uv(type_index))

	# --- 门口杂物：按 index 轮换，避免 50 家店一模一样 ---
	var style: int = index % 4
	var px: float = side * 7.55
	if style == 0:
		# 木箱堆 + 陶罐盆栽
		solid.color = C_WOOD_LIGHT
		solid.box(Vector3(px, 0.30, z - 3.1), Vector3(0.62, 0.60, 0.62))
		solid.color = C_WOOD
		solid.box(Vector3(px + side * 0.05, 0.85, z - 3.05), Vector3(0.52, 0.50, 0.52))
		solid.color = C_POT
		solid.lathe([[0.16, 0.0], [0.24, 0.10], [0.24, 0.34], [0.17, 0.42]], Vector3(px, 0.0, z + 3.1), 10)
		solid.color = C_GREEN
		solid.ellipsoid(Vector3(px, 0.72, z + 3.1), Vector3(0.66, 0.60, 0.66), 8, 5)
	elif style == 1:
		# 石墩 + 铜环
		solid.color = C_STONE
		solid.box(Vector3(px, 0.32, z - 3.1), Vector3(0.56, 0.64, 0.56))
		solid.box(Vector3(px, 0.70, z - 3.1), Vector3(0.66, 0.12, 0.66))
		solid.color = C_POT
		solid.lathe([[0.20, 0.0], [0.28, 0.12], [0.26, 0.40], [0.18, 0.50], [0.22, 0.58]],
			Vector3(px, 0.0, z + 3.1), 10)
	elif style == 2:
		# 长凳 + 盆栽
		solid.color = C_WOOD
		solid.box(Vector3(px, 0.42, z - 3.1), Vector3(0.42, 0.06, 1.30))
		solid.color = C_WOOD_DARK
		solid.box(Vector3(px, 0.20, z - 3.55), Vector3(0.36, 0.40, 0.08))
		solid.box(Vector3(px, 0.20, z - 2.65), Vector3(0.36, 0.40, 0.08))
		solid.color = C_POT
		solid.lathe([[0.18, 0.0], [0.26, 0.08], [0.26, 0.30], [0.20, 0.36]], Vector3(px, 0.0, z + 3.1), 10)
		solid.color = C_GREEN
		solid.ellipsoid(Vector3(px, 0.64, z + 3.1), Vector3(0.70, 0.56, 0.70), 8, 5)
	else:
		# 画架 + 展板
		solid.color = C_WOOD_DARK
		solid.rod(Vector3(px, 0.60, z - 3.0), Vector3(0.12, 1.0, 0.0).normalized(), 0.025, 1.30, 5)
		solid.rod(Vector3(px, 0.60, z - 3.3), Vector3(-0.12, 1.0, 0.0).normalized(), 0.025, 1.30, 5)
		solid.color = C_PAPER
		solid.box(Vector3(px + toward * 0.04, 0.72, z - 3.15), Vector3(0.04, 0.66, 0.52))
		solid.color = C_POT
		solid.lathe([[0.16, 0.0], [0.24, 0.10], [0.24, 0.32], [0.17, 0.40]], Vector3(px, 0.0, z + 3.1), 10)
		solid.color = C_GREEN
		solid.ellipsoid(Vector3(px, 0.66, z + 3.1), Vector3(0.62, 0.52, 0.62), 8, 5)


# ---------------------------------------------------------------------------
# 8 业态货物（柜台台面 y = base.y）。du = 沿街偏移，dv = 朝街心偏移。
# ---------------------------------------------------------------------------
func _add_goods(solid: Geo, gloss: Geo, glow: Geo, type_index: int, base: Vector3, side: float) -> void:
	var toward: float = -side
	var at: Callable = func(du: float, dv: float, dy: float) -> Vector3:
		return base + Vector3(toward * dv, dy, du)
	var sign_char: String = str(Config.SHOP_TYPES[type_index])
	match sign_char:
		"酒":
			for k in range(3):
				var p: Vector3 = at.call(-0.85 + float(k) * 0.80, 0.10 if k == 1 else -0.10, 0.0)
				solid.color = C_POT
				solid.lathe([[0.12, 0.0], [0.20, 0.06], [0.27, 0.22], [0.26, 0.42], [0.17, 0.60], [0.13, 0.68], [0.15, 0.74]], p, 12)
				solid.color = C_LINEN
				solid.cylinder(p + Vector3(0.0, 0.77, 0.0), 0.14, 0.145, 0.07, 10)
				solid.color = C_LANTERN
				solid.ellipsoid(p + Vector3(0.0, 0.82, 0.0), Vector3(0.11, 0.08, 0.11), 8, 4)
			solid.color = C_CLAY
			solid.lathe([[0.06, 0.0], [0.16, 0.05], [0.18, 0.20], [0.10, 0.32], [0.07, 0.36]], at.call(-0.42, 0.26, 0.0), 10)
			for k in range(3):
				gloss.color = C_LINEN
				gloss.lathe([[0.035, 0.0], [0.07, 0.01], [0.12, 0.09], [0.105, 0.09], [0.055, 0.035]],
					at.call(0.42, 0.26, float(k) * 0.055), 10)
		"茶":
			gloss.color = Color(0.725, 0.788, 0.753, 1.0)
			gloss.lathe([[0.07, 0.0], [0.19, 0.04], [0.22, 0.18], [0.14, 0.30], [0.11, 0.33]], at.call(-0.65, 0.0, 0.0), 12)
			gloss.color = Color(0.561, 0.655, 0.612, 1.0)
			gloss.cylinder(at.call(-0.65, 0.0, 0.35), 0.11, 0.08, 0.04, 10)
			gloss.rod(at.call(-0.86, 0.0, 0.18), Vector3(0.0, 0.55, 0.0).normalized(), 0.025, 0.20, 6)
			for k in range(4):
				gloss.color = Color(0.875, 0.910, 0.886, 1.0)
				gloss.lathe([[0.03, 0.0], [0.055, 0.01], [0.10, 0.085], [0.09, 0.085], [0.045, 0.03]],
					at.call(-0.10 + float(k % 2) * 0.03, 0.20 + float(k % 2) * 0.06, float(k / 2) * 0.06), 10)
			for du in [0.42, 0.72]:
				solid.color = C_POT
				solid.lathe([[0.10, 0.0], [0.12, 0.03], [0.12, 0.26], [0.09, 0.30]], at.call(float(du), -0.08, 0.0), 10)
				solid.color = C_LINEN
				solid.cylinder(at.call(float(du), -0.08, 0.31), 0.10, 0.10, 0.02, 10)
			for k in range(3):
				solid.color = Color(0.424, 0.490, 0.306, 1.0)
				solid.cylinder(at.call(0.52 + float(k) * 0.04, 0.24, 0.02 + float(k) * 0.04), 0.11, 0.11, 0.035, 10)
		"布":
			var cloth: Array[Color] = [
				Color(0.616, 0.318, 0.318, 1.0), Color(0.333, 0.478, 0.608, 1.0),
				Color(0.702, 0.580, 0.314, 1.0), Color(0.424, 0.490, 0.306, 1.0),
				Color(0.553, 0.420, 0.612, 1.0),
			]
			for k in range(5):
				solid.color = cloth[k]
				solid.rod(at.call(-0.85 + float(k) * 0.42, -0.06, 0.15), Vector3(1.0, 0.0, 0.0), 0.14, 0.60, 10)
				solid.color = C_LINEN
				solid.rod(at.call(-0.85 + float(k) * 0.42, -0.06, 0.15), Vector3(1.0, 0.0, 0.0), 0.055, 0.64, 8)
			for k in range(3):
				solid.color = cloth[(k + 2) % cloth.size()]
				solid.box(at.call(-0.40, 0.24, 0.42 + float(k) * 0.08), Vector3(0.38, 0.07, 0.56))
			solid.color = cloth[0]
			solid.box(at.call(0.88, -0.02, 0.45), Vector3(0.04, 0.80, 0.62))
		"药":
			solid.color = C_WOOD_DARK
			solid.box(at.call(-0.55, -0.18, 0.34), Vector3(0.30, 0.62, 0.92))
			for r in range(3):
				for c in range(4):
					solid.color = Color(0.725, 0.604, 0.431, 1.0)
					solid.box(at.call(-0.88 + float(c) * 0.24, -0.03, 0.14 + float(r) * 0.20), Vector3(0.03, 0.17, 0.19))
			for du in [0.25, 0.55, 0.82]:
				solid.color = Color(0.604, 0.420, 0.271, 1.0)
				solid.lathe([[0.09, 0.0], [0.12, 0.04], [0.12, 0.20], [0.08, 0.24]], at.call(float(du), 0.06, 0.0), 10)
			for k in range(5):
				solid.color = Color(0.478, 0.545, 0.290, 1.0)
				solid.rod(at.call(-0.55 + float(k) * 0.05, 0.26, 0.16),
					Vector3(0.30 + float(k) * 0.12, 1.0, 0.0).normalized(), 0.025, 0.30, 5)
			solid.color = C_POT
			solid.lathe([[0.04, 0.0], [0.13, 0.08], [0.15, 0.20], [0.07, 0.30], [0.055, 0.38], [0.09, 0.44]], at.call(0.78, 0.30, 0.0), 10)
			solid.color = Color(0.710, 0.604, 0.388, 1.0)
			solid.cylinder(at.call(0.20, -0.28, 0.03), 0.30, 0.34, 0.05, 12)
			for k in range(6):
				solid.color = Color(0.541, 0.420, 0.235, 1.0)
				solid.ellipsoid(at.call(0.05 + float(k % 3) * 0.10, -0.28, 0.07 + float(k / 3) * 0.08),
					Vector3(0.06, 0.05, 0.06), 6, 4)
		"米":
			for k in range(3):
				var p2: Vector3 = at.call(-0.80 + float(k) * 0.78, 0.06 if k == 1 else -0.06, 0.0)
				solid.color = Color(0.796, 0.725, 0.541, 1.0)
				solid.ellipsoid(p2 + Vector3(0.0, 0.27, 0.0), Vector3(0.56, 0.58, 0.46), 10, 6)
				solid.color = C_LINEN
				solid.cylinder(p2 + Vector3(0.0, 0.57, 0.0), 0.13, 0.10, 0.12, 8)
			solid.color = C_WOOD_DARK
			solid.lathe([[0.18, 0.0], [0.26, 0.30]], at.call(0.42, 0.28, 0.0), 4, true, true)
			solid.color = Color(0.878, 0.812, 0.612, 1.0)
			solid.lathe([[0.0, 0.30], [0.23, 0.30]], at.call(0.42, 0.28, 0.0), 4, false, false)
			for k in range(6):
				solid.color = Color(0.902, 0.839, 0.643, 1.0)
				solid.ellipsoid(at.call(-0.12 + float(k % 3) * 0.08, 0.26, 0.03 + float(k / 3) * 0.07),
					Vector3(0.05, 0.04, 0.05), 6, 4)
		"瓷":
			for k in range(3):
				var p3: Vector3 = at.call(-0.78 + float(k) * 0.76, -0.04, 0.0)
				gloss.color = C_PORCELAIN
				gloss.lathe([[0.09, 0.0], [0.20, 0.05], [0.25, 0.24], [0.18, 0.46], [0.10, 0.58], [0.12, 0.68], [0.15, 0.72]], p3, 14)
				gloss.color = C_COBALT
				gloss.lathe([[0.245, 0.24], [0.265, 0.26], [0.245, 0.28]], p3, 14, false, false)
				gloss.lathe([[0.19, 0.44], [0.205, 0.46], [0.19, 0.48]], p3, 14, false, false)
			for k in range(4):
				gloss.color = C_PORCELAIN
				gloss.lathe([[0.04, 0.0], [0.08, 0.01], [0.14, 0.09], [0.125, 0.09], [0.065, 0.035]],
					at.call(0.42, 0.26, float(k) * 0.05), 10)
			gloss.color = C_COBALT
			gloss.lathe([[0.05, 0.0], [0.14, 0.04], [0.16, 0.14], [0.08, 0.22]], at.call(-0.40, 0.26, 0.0), 10)
		"书":
			var covers: Array[Color] = [
				Color(0.420, 0.290, 0.227, 1.0), Color(0.310, 0.400, 0.518, 1.0),
				Color(0.478, 0.357, 0.235, 1.0), Color(0.333, 0.420, 0.322, 1.0),
			]
			for s in range(2):
				for k in range(5):
					var bp: Vector3 = at.call(-0.72 + float(s) * 0.74, -0.04, 0.04 + float(k) * 0.075)
					solid.color = covers[(k + s) % covers.size()]
					solid.box(bp, Vector3(0.40, 0.07, 0.60))
					solid.color = C_PAPER
					solid.box(bp + Vector3(0.0, 0.0, 0.0), Vector3(0.35, 0.05, 0.56))
			for k in range(3):
				solid.color = C_PAPER
				solid.rod(at.call(0.72, 0.22, 0.06 + float(k) * 0.11), Vector3(1.0, 0.0, 0.0), 0.05, 0.40, 8)
			solid.color = C_POT_DARK
			solid.box(at.call(-0.40, 0.28, 0.05), Vector3(0.10, 0.05, 0.34))
			for k in range(3):
				solid.color = C_INK
				solid.rod(at.call(-0.50 + float(k) * 0.10, 0.28, 0.20), Vector3(0.0, 1.0, 0.08).normalized(), 0.012, 0.30, 5)
		_:  # 客栈
			for du in [-0.72, 0.74]:
				glow.color = C_LANTERN
				glow.lathe([[0.05, 0.0], [0.16, 0.06], [0.18, 0.20], [0.10, 0.28]], at.call(float(du), -0.04, 0.45), 10)
				solid.color = C_GOLD
				solid.cylinder(at.call(float(du), -0.04, 0.76), 0.09, 0.09, 0.03, 8)
			solid.color = C_WOOD_DARK
			solid.box(at.call(-0.02, 0.26, 0.18), Vector3(0.05, 0.30, 0.50))
			for r in range(3):
				solid.color = Color(0.851, 0.753, 0.541, 1.0)
				solid.box(at.call(-0.02, 0.285, 0.08 + float(r) * 0.09), Vector3(0.03, 0.05, 0.44))
			solid.color = C_LINEN
			solid.lathe([[0.06, 0.0], [0.16, 0.04], [0.18, 0.17], [0.10, 0.26]], at.call(0.12, -0.06, 0.0), 10)
			for k in range(2):
				solid.color = C_LINEN
				solid.lathe([[0.03, 0.0], [0.06, 0.01], [0.11, 0.085], [0.10, 0.085], [0.05, 0.03]],
					at.call(0.48, 0.14, float(k) * 0.05), 10)
			solid.color = C_PAPER
			solid.box(at.call(0.62, -0.20, 0.30), Vector3(0.03, 0.50, 0.34))


# ---------------------------------------------------------------------------
# 招牌 / 幌旗贴图四边形（UV 指向图集对应格）
# ---------------------------------------------------------------------------
func _sign_quad(g: Geo, center: Vector3, u_dir: Vector3, width: float, height: float,
		uv_rect: Rect2 = Rect2(0.0, 0.0, 1.0, 1.0)) -> void:
	# Godot 纹理 UV 原点在图像左上角、v 向下递增。quad 的 p0/p1 是底边，
	# 底边必须取 v 的最大值，否则整张贴图上下颠倒（文字倒着）。
	var hw: Vector3 = u_dir * (width * 0.5)
	var up: Vector3 = Vector3(0.0, height * 0.5, 0.0)
	var n: Vector3 = u_dir.cross(Vector3.UP).normalized()
	var u0: float = uv_rect.position.x
	var u1: float = uv_rect.position.x + uv_rect.size.x
	var v_top: float = uv_rect.position.y
	var v_bot: float = uv_rect.position.y + uv_rect.size.y
	g.quad(center - hw - up, center + hw - up, center + hw + up, center - hw + up, n,
		Vector2(u0, v_bot), Vector2(u1, v_bot), Vector2(u1, v_top), Vector2(u0, v_top))


func _flag_quad(g: Geo, center: Vector3, u_dir: Vector3, width: float, height: float,
		uv_rect: Rect2 = Rect2(0.0, 0.0, 1.0, 1.0)) -> void:
	var hw: Vector3 = u_dir * (width * 0.5)
	var up: Vector3 = Vector3(0.0, height * 0.5, 0.0)
	var n: Vector3 = u_dir.cross(Vector3.UP).normalized()
	var u0: float = uv_rect.position.x
	var u1: float = uv_rect.position.x + uv_rect.size.x
	var v_top: float = uv_rect.position.y
	var v_bot: float = uv_rect.position.y + uv_rect.size.y
	# 双面：正反各一片，文字在两面都是正的（背面的 u 反向，v 不变）
	g.quad(center - hw - up, center + hw - up, center + hw + up, center - hw + up, n,
		Vector2(u0, v_bot), Vector2(u1, v_bot), Vector2(u1, v_top), Vector2(u0, v_top))
	# 背面：观察者的屏幕右方是 -u_dir，所以 -hw 侧必须取 u1、+hw 侧取 u0，
	# 否则背面的文字左右镜像（竖招牌/幌旗朝街心的那一面就是背面）。
	var back: Vector3 = center - n * 0.02
	g.quad(back - hw - up, back + hw - up, back + hw + up, back - hw + up, -n,
		Vector2(u1, v_bot), Vector2(u0, v_bot), Vector2(u0, v_top), Vector2(u1, v_top))


# ---------------------------------------------------------------------------
# 招牌 / 幌旗图集：SubViewport 渲染 8 个业态的店名与单字
# ---------------------------------------------------------------------------
func _build_sign_atlas() -> void:
	# 招牌按样式分：6 张贴图，每张里 8 业态各占一行（行间留 gutter 防 mipmap 串色）。
	# 早期用 2 列 × 4 行图集 + 单张贴图，寻址会取到相邻业态那一行；现在的排版每格
	# 都是整行宽度，且 UV 由 _cell_uv 按格精确换算，不存在寻址误差。
	_sign_mats = {}
	_flag_mats = {}
	for st in range(Config.SIGN_STYLE_COUNT):
		var sm: StandardMaterial3D = _atlas_material()
		var stex: Texture2D = _load_atlas("res://assets/textures/shop_sign_%d.png" % st)
		if stex != null:
			sm.albedo_texture = stex
		_sign_mats[st] = sm
	for t in range(Config.SHOP_TYPES.size()):
		var fm: StandardMaterial3D = _atlas_material()
		fm.albedo_texture = _load_atlas("res://assets/textures/shop_flag.png")
		_flag_mats[t] = fm
	_vsign_mat = _atlas_material()
	_vsign_mat.albedo_texture = _load_atlas("res://assets/textures/shop_vsign.png")
	_promo_mat = _atlas_material()
	_promo_mat.albedo_texture = _load_atlas("res://assets/textures/shop_promo.png")
	_couplet_mat = _atlas_material()
	_couplet_mat.albedo_texture = _load_atlas("res://assets/textures/shop_couplet.png")
	_pending_sign = false


func _load_atlas(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	# 未 import（首次生成贴图后还没跑 --import）：直接按原始 PNG 读
	if FileAccess.file_exists(path):
		var img: Image = Image.load_from_file(ProjectSettings.globalize_path(path))
		if img != null and not img.is_empty():
			return ImageTexture.create_from_image(img)
	push_warning("PEDESTRIAN 缺少招牌图集 %s，请先运行 tools/gen_sign_atlas.tscn" % path)
	return null


func _atlas_material() -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color.WHITE
	mat.roughness = 0.82
	mat.metallic = 0.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return mat


# ---------------------------------------------------------------------------
# 装扮合并网格
# ---------------------------------------------------------------------------
func _build_decor() -> void:
	if decor == null or _decor_geo.is_empty():
		return
	var mesh: ArrayMesh = ArrayMesh.new()
	var order: Array[String] = ["solid", "gloss", "glow"]
	for key in order:
		var g: Geo = _decor_geo[key]
		if g == null or g.is_empty():
			continue
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, g.arrays())
		var idx: int = mesh.get_surface_count() - 1
		match key:
			"solid":
				mesh.surface_set_material(idx, _solid_material())
			"gloss":
				mesh.surface_set_material(idx, _gloss_material())
			"glow":
				_emit_mat = _emit_material()
				mesh.surface_set_material(idx, _emit_mat)
	for st in range(Config.SIGN_STYLE_COUNT):
		var sg: Geo = _decor_signs.get(st) as Geo
		if sg != null and not sg.is_empty():
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, sg.arrays())
			mesh.surface_set_material(mesh.get_surface_count() - 1, _sign_mats[st] as Material)
	# 8 组幌旗共用同一张 shop_flag.png 与相同材质参数，合成 1 个 surface 减少 7 次 DC
	var flag_merged := Geo.new()
	for t in range(Config.SHOP_TYPES.size()):
		var fg: Geo = _decor_flags.get(t) as Geo
		if fg != null and not fg.is_empty():
			flag_merged.append_geo(fg)
	if not flag_merged.is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, flag_merged.arrays())
		mesh.surface_set_material(mesh.get_surface_count() - 1, _flag_mats[0] as Material)
	# 竖招牌 / 促销横幅 / 对联各自一张贴图：每个业态一个 surface 以便独立取材质，
	# 但几何是同一批（按业态分桶只为对齐 _flag_mats 的索引）。
	if _decor_vsigns != null and not _decor_vsigns.is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _decor_vsigns.arrays())
		mesh.surface_set_material(mesh.get_surface_count() - 1, _vsign_mat)
	if _decor_promos != null and not _decor_promos.is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _decor_promos.arrays())
		mesh.surface_set_material(mesh.get_surface_count() - 1, _promo_mat)
	if _decor_couplets != null and not _decor_couplets.is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _decor_couplets.arrays())
		mesh.surface_set_material(mesh.get_surface_count() - 1, _couplet_mat)
	decor.mesh = mesh
	print("PEDESTRIAN decor surfaces=", mesh.get_surface_count(),
		" shops=", shops.size(), " verts=", _decor_geo["solid"].vertex_count())


func _solid_material() -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color.WHITE
	mat.roughness = 0.82
	mat.metallic = 0.0
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	# 门头 solid 混了木/石/布/货物多种部件，顶点色已按部件调好配色。
	# 不挂整片法线贴图：上一版给木柱/布幔/货物统一蒙灰泥法线，木构件发灰违和。
	return mat


func _gloss_material() -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color.WHITE
	mat.roughness = 0.22
	mat.metallic = 0.05
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	return mat


func _emit_material() -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color.WHITE
	mat.roughness = 0.5
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.55, 0.25, 1.0)
	mat.emission_energy_multiplier = 0.25
	return mat


# ---------------------------------------------------------------------------
# 真实 GLB 店面：50 家轮换 7 种古镇建筑，门面朝街心
# ---------------------------------------------------------------------------
func _build_real_shops() -> void:
	if real_shops == null:
		return
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = Config.CITY_SEED + 777
	var placed: int = 0
	var by_file: Dictionary = {}
	for site in _real_shop_sites:
		var side: float = float(site["side"])
		var z: float = float(site["z"])
		var x: float = float(site["x"])
		var file: String = REAL_SHOP_POOL[rng.randi_range(0, REAL_SHOP_POOL.size() - 1)]
		# 模型正面多为 +Z；让门面朝街心（右侧店铺朝 -X，左侧朝 +X）
		var yaw: float = -side * PI * 0.5
		var mb: AABB = Assets.measure(file)
		# 进深上限 4.8m：前脸必须让到门头线（x=8.7）之后，否则柜台/雨棚/招牌放不下
		var s: float = minf(4.6 / maxf(mb.size.y, 0.001),
			minf(8.6 / maxf(mb.size.x, 0.001), 4.8 / maxf(mb.size.z, 0.001)))
		var h: float = mb.size.y * s
		var mc: Vector3 = mb.position + mb.size * 0.5
		var pos: Vector3 = Vector3(x, Config.GROUND_Y, z) - (Basis(Vector3.UP, yaw) * Vector3(mc.x, 0.0, mc.z)) * s
		if Assets.get_baked_mesh(file, "wood") == null:
			continue
		var sm: float = h / maxf(Assets.native_height(file), 0.001)
		var basis_m: Basis = Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(sm, sm, sm))
		var origin_m: Vector3 = pos - Vector3(0.0, Assets.native_min_y(file) * sm, 0.0)
		if not by_file.has(file):
			by_file[file] = []
		(by_file[file] as Array).append(Transform3D(basis_m, origin_m))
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
		real_shops.add_child(mmi)
	print("PEDESTRIAN real_shops=", placed, " mm_groups=", by_file.size())


# ---------------------------------------------------------------------------
# 骑楼样板段（ARCADE_Z_START..END，84m）：柱列 + 横梁 + 瓦顶 + 二层栏杆
# 另含灯笼绳（细盒段近似垂链）、两端牌坊、街边花箱
# ---------------------------------------------------------------------------
func _build_arcade() -> void:
	var txs: Array[Transform3D] = []
	var cols: Array[Color] = []
	var roof_txs: Array[Transform3D] = []
	var roof_cols: Array[Color] = []
	var z0: float = Config.ARCADE_Z_START
	var z1: float = Config.ARCADE_Z_END
	var span: float = z1 - z0
	var zmid: float = (z0 + z1) * 0.5
	var col_count: int = int(span / COLUMN_SPACING) + 1

	for side in [-1.0, 1.0]:
		var px: float = float(side) * ARCADE_X
		# 柱列
		for i in range(col_count):
			var z: float = z0 + span * float(i) / float(col_count - 1)
			_add_box(txs, cols, Vector3(0.28, 3.15, 0.28), Vector3(px, 1.575, z), Config.COL_WOOD)
			Placement.register("arcade_col_%s_%d" % [str(side), i],
				AABB(Vector3(px - 0.2, Config.GROUND_Y, z - 0.2), Vector3(0.4, 3.2, 0.4)))
		# 连续横梁
		_add_box(txs, cols, Vector3(0.34, 0.22, span + 0.6), Vector3(px, 3.22, zmid), Config.COL_WOOD)
		# 瓦顶：向店铺一侧挑出 3.4m。单独一组 MultiMesh，用瓦片 PBR 而不是石板贴图
		_add_box(roof_txs, roof_cols, Vector3(3.4, 0.18, span + 0.8),
			Vector3(float(side) * (ARCADE_X + 1.7), 3.58, zmid), Config.COL_TILE)
		# 檐口压条
		_add_box(roof_txs, roof_cols, Vector3(0.22, 0.18, span + 0.8),
			Vector3(px, 3.62, zmid), Color(0.28, 0.33, 0.37, 1.0))
		# 二层栏杆：上扶手 + 立杆
		_add_box(txs, cols, Vector3(0.12, 0.1, span + 0.8), Vector3(px, 4.45, zmid), Config.COL_WOOD)
		var rail_count: int = int(span / 2.0) + 1
		for i in range(rail_count):
			var z: float = z0 + span * float(i) / float(rail_count - 1)
			_add_box(txs, cols, Vector3(0.08, 0.9, 0.08), Vector3(px, 4.0, z), Config.COL_WOOD)

	# 跨街灯笼绳：每 18m 一组，12 段折线模拟垂链
	var z: float = z0 + 10.0
	while z < z1 - 2.0:
		for s in range(1, 13):
			var prev: Vector3 = _lantern_point(z, float(s - 1) / 12.0)
			var p: Vector3 = _lantern_point(z, float(s) / 12.0)
			var d: Vector3 = p - prev
			var basis: Basis = Basis(Vector3(0, 0, 1), atan2(d.y, d.x)) * Basis.from_scale(
				Vector3(d.length(), 0.028, 0.028))
			txs.append(Transform3D(basis, (prev + p) * 0.5))
			cols.append(Config.COL_WOOD)
		z += LANTERN_SPACING

	# 两端牌坊：朱红柱 + 横匾 + 金字内框
	for zp in [z0 + 0.6, z1 - 0.6]:
		var pz: float = float(zp)
		for side in [-1.0, 1.0]:
			_add_box(txs, cols, Vector3(0.38, 4.6, 0.38),
				Vector3(float(side) * (ARCADE_X + 0.4), 2.3, pz), Config.COL_RED)
		_add_box(txs, cols, Vector3((ARCADE_X + 0.4) * 2.0 + 0.5, 0.3, 0.5),
			Vector3(0, 4.6, pz), Config.COL_WOOD)
		_add_box(txs, cols, Vector3(2.8, 0.62, 0.14), Vector3(0, 4.12, pz), Config.COL_RED)
		_add_box(txs, cols, Vector3(2.4, 0.42, 0.16),
			Vector3(0, 4.12, pz + 0.02), Color(0.85, 0.72, 0.45, 1.0))

	# 街边花箱（木箱 + 绿植，绿植用扁盒代替球体以共用网格）
	for zp in [z0 + 22.0, zmid, z1 - 22.0]:
		for side in [-1.0, 1.0]:
			var fxp: float = float(side) * 5.45
			_add_box(txs, cols, Vector3(1.0, 0.45, 1.5),
				Vector3(fxp, 0.3, float(zp)), Config.COL_WOOD)
			_add_box(txs, cols, Vector3(0.86, 0.62, 1.18),
				Vector3(fxp, 0.78, float(zp)), Config.COL_GREEN)
			Placement.register("planter_%s_%d" % [str(side), int(zp)],
				AABB(Vector3(fxp - 0.5, Config.GROUND_Y, float(zp) - 0.75), Vector3(1.0, 1.2, 1.5)))

	# 街边长椅：供 NPC 坐下歇脚。z 取各店铺之间的空档（避开摊位、花箱，不抢顾客站位）。
	# 额外做程序化距离保护：任何长椅距外摆摊 < 4.5m 或距花箱 < 2.5m 都不放置，杜绝「长椅建在摊位里」。
	var planter_zs: Array[float] = [z0 + 22.0, zmid, z1 - 22.0]
	for zp in BENCH_Z:
		var bz_c: float = float(zp)
		var too_close_stall: bool = false
		for spot in STALL_SPOTS:
			if absf(bz_c - float(spot[1])) < 4.5:
				too_close_stall = true
		for pz_c in planter_zs:
			if absf(bz_c - pz_c) < 2.5:
				too_close_stall = true
		if too_close_stall:
			push_warning("Bench z=%.1f skipped due to overlap with stall/planter" % bz_c)
			continue
		for side in [-1.0, 1.0]:
			var bx: float = float(side) * BENCH_X
			var bz: float = float(zp)
			_add_box(txs, cols, Vector3(0.46, 0.07, 1.70), Vector3(bx, 0.33, bz), Config.COL_WOOD)
			for lz in [-0.70, 0.70]:
				_add_box(txs, cols, Vector3(0.40, 0.30, 0.10),
					Vector3(bx, 0.15, bz + float(lz)), Config.COL_WOOD)
			# 靠背在店铺一侧，人朝街心坐
			_add_box(txs, cols, Vector3(0.07, 0.42, 1.70),
				Vector3(bx + float(side) * 0.22, 0.60, bz), Config.COL_WOOD)
			Placement.register("bench_%s_%d" % [str(side), int(bz)],
				AABB(Vector3(bx - 0.25, Config.GROUND_Y, bz - 0.85), Vector3(0.5, 0.9, 1.7)))
			benches.append({
				"pos": Vector2(bx, bz),
				"yaw": -float(side) * PI * 0.5,
				"side": side,
				"taken": false,
			})

	_apply_mm(arcade_structures, _box_mesh(), _stone_mat(), txs, cols)
	_apply_mm(arcade_roofs, _box_mesh(), _roof_mat(), roof_txs, roof_cols)


# ---------------------------------------------------------------------------
# 外摆摊：木架 + 斜布棚 + 柜台 + 货物 + 店名字号幌，业态跟随最近的店铺
# ---------------------------------------------------------------------------
func _build_stalls(solid: Geo, gloss: Geo, glow: Geo, signs: Dictionary) -> void:
	for spot in STALL_SPOTS:
		var sx: float = float(spot[0])
		var sz: float = float(spot[1])
		var shop: Dictionary = _nearest_shop(sx, sz)
		if shop.is_empty():
			continue
		var side: float = float(shop["side"])
		var accent: Color = SHOP_COLORS[int(shop["type"])]
		var toward: float = -side
		Placement.register("stall_%d" % int(sz),
			AABB(Vector3(sx - 0.95, Config.GROUND_Y, sz - 1.25), Vector3(1.9, 2.3, 2.5)))

		# 木架四柱 + 斜撑
		solid.color = C_WOOD_DARK
		for px in [-0.95, 0.95]:
			for pz in [-0.55, 0.55]:
				solid.box(Vector3(sx + float(px), 1.05, sz + float(pz)), Vector3(0.09, 2.10, 0.09))
		solid.rod(Vector3(sx - 0.95, 1.93, sz), Vector3(0.0, 0.45, 1.0).normalized(), 0.035, 1.16, 5)
		solid.rod(Vector3(sx + 0.95, 1.93, sz), Vector3(0.0, 0.45, -1.0).normalized(), 0.035, 1.16, 5)
		# 斜布棚 + 波浪垂边 + 挑杆
		var basis: Basis = Basis(Vector3(0.0, 0.0, 1.0), side * 0.14)
		solid.color = accent
		solid.box_xform(Transform3D(basis, Vector3(sx, 2.18, sz)), Vector3(2.4, 0.07, 1.6))
		solid.color = accent.darkened(0.12)
		for k in range(5):
			solid.box_xform(
				Transform3D(basis, Vector3(sx + toward * 1.15, 1.98, sz - 0.92 + float(k) * 0.46)),
				Vector3(0.04, 0.28 + float(k % 2) * 0.09, 0.44))
		solid.color = C_WOOD_DARK
		solid.rod(Vector3(sx + toward * 1.17, 2.06, sz), Vector3(0.0, 0.0, 1.0), 0.03, 2.44, 6)
		# 柜台 + 前挡板
		solid.color = C_WOOD
		solid.box(Vector3(sx, 0.38, sz), Vector3(0.85, 0.72, 2.0))
		solid.color = C_WOOD_DARK
		solid.box(Vector3(sx, 0.78, sz), Vector3(0.92, 0.10, 2.05))
		solid.box(Vector3(sx + toward * 0.46, 0.51, sz), Vector3(0.05, 0.42, 2.0))
		_add_goods(solid, gloss, glow, int(shop["type"]), Vector3(sx, 0.83, sz), side)
		# 店名字号幌（与店铺招牌同款同色）
		var st_idx: int = (int(shop["index"]) * 5 + int(side + 2.0)) % Config.SIGN_STYLE_COUNT
		_sign_quad(signs[st_idx] as Geo,
			Vector3(sx + toward * 0.95, 1.72, sz), Vector3(0.0, 0.0, side), 1.50, 0.47,
			_sign_uv(st_idx, int(shop["type"])))
		# 小秤 + 灯笼
		solid.color = C_WOOD_DARK
		solid.box(Vector3(sx - toward * 0.30, 0.86, sz + 0.78), Vector3(0.08, 0.05, 0.32))
		var lp: Vector3 = Vector3(sx + toward * 0.85, 1.55, sz - 0.80)
		glow.color = C_LANTERN
		glow.ellipsoid(lp, Vector3(0.26, 0.30, 0.26), 8, 5)
		solid.color = C_GOLD
		solid.cylinder(lp + Vector3(0.0, 0.16, 0.0), 0.07, 0.07, 0.04, 8)
		solid.cylinder(lp + Vector3(0.0, -0.16, 0.0), 0.07, 0.07, 0.04, 8)


func _nearest_shop(x: float, z: float) -> Dictionary:
	var best: Dictionary = {}
	var best_d: float = 1e9
	for s in shops:
		var d: float = Vector2(float(s["side"]) * Config.SHOP_X_OFFSET - x, float(s["z"]) - z).length()
		if d < best_d:
			best_d = d
			best = s
	return best


# ---------------------------------------------------------------------------
# 灯笼：自发光暖色，夜间由 time_changed 增强
# ---------------------------------------------------------------------------
func _build_lanterns() -> void:
	var txs: Array[Transform3D] = []
	var cols: Array[Color] = []
	var z0: float = Config.ARCADE_Z_START
	var z1: float = Config.ARCADE_Z_END
	var z: float = z0 + 10.0
	while z < z1 - 2.0:
		for t in [0.18, 0.38, 0.62, 0.82]:
			var p: Vector3 = _lantern_point(z, float(t))
			p.y -= 0.18
			# 跨街灯笼：真实古镇是竖长红灯笼，不是黄色气球。
			# 收窄横向、拉长纵向做灯笼比例；instance color 单独给中国红。
			txs.append(Transform3D(
				Basis().scaled(Vector3(0.15, 0.24, 0.15)), p))
			cols.append(C_LANTERN)
		z += LANTERN_SPACING

	_lantern_mat = StandardMaterial3D.new()
	_lantern_mat.albedo_color = Color.WHITE
	_lantern_mat.roughness = 0.5
	_lantern_mat.emission_enabled = true
	_lantern_mat.emission = C_LANTERN
	_lantern_mat.emission_energy_multiplier = 0.14
	_lantern_mat.vertex_color_use_as_albedo = true
	_lantern_mat.vertex_color_is_srgb = true
	_apply_mm(lanterns, _sphere_mesh(), _lantern_mat, txs, cols)


func _lantern_point(z: float, t: float) -> Vector3:
	return Vector3(
		lerpf(-ARCADE_X, ARCADE_X, t),
		LANTERN_Y - sin(t * PI) * LANTERN_SAG,
		z,
	)


func _on_time_changed(preset: String) -> void:
	var night: float = 0.0
	if Config.TIME_PRESETS.has(preset):
		var data: Dictionary = Config.TIME_PRESETS[preset]
		night = float(data["night"])
	_lantern_mat.emission_energy_multiplier = 0.2 + night * 1.6
	if _emit_mat != null:
		_emit_mat.emission_energy_multiplier = 0.25 + night * 2.2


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


func _sphere_mesh() -> SphereMesh:
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 10
	sphere.rings = 6
	return sphere


func _stone_mat() -> StandardMaterial3D:
	# 石板 / 木构共享材质：PBR 三通道 + 适度平铺，instance color 决定业态配色
	var mat: StandardMaterial3D = Assets.pbr_material("stone", Color.WHITE, 0.8).duplicate() as StandardMaterial3D
	# BoxMesh 的 UV 是每面 0..1，构件尺寸从 0.16m 到 85m 不等，uv1_scale 会把
	# 贴图按长宽比拉伸；改用世界坐标三平面投影，所有构件密度一致。
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3(0.6, 0.6, 0.6)
	mat.metallic = 0.06
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	return mat


func _roof_mat() -> StandardMaterial3D:
	# 骑楼瓦顶：灰瓦 PBR。旧实现复用石板材质，屋面看起来像一整块石板。
	var mat: StandardMaterial3D = Assets.pbr_material("grey_roof", Color.WHITE, 0.85).duplicate() as StandardMaterial3D
	# 同上：3.4m × 85m 的瓦顶面用归一化 UV 会被拉成条纹。
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3(0.45, 0.45, 0.45)
	mat.metallic = 0.0
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	return mat

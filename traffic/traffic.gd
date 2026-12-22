# ref: GF5 | 全量车流：128 辆 8 车型、右行制、车道标线对齐、三相位信号灯、贝塞尔转弯、夜间车灯
# 引擎: Godot 4.7.2-stable
# 车身按「车体形状」分 6 组 MultiMesh（每组 2 个 surface：车漆 / 玻璃），
# 车轮 / 轮毂 / 前后灯 / 保险杠 / 货箱 / 顶灯各 1 组，每帧只改 instance transform。
extends Node3D

@onready var _body_nodes: Array[MultiMeshInstance3D] = [
	$Body0, $Body1, $Body2, $Body3, $Body4, $Body5,
]
@onready var _wheels: MultiMeshInstance3D = $Wheels
@onready var _rims: MultiMeshInstance3D = $Rims
@onready var _headlights: MultiMeshInstance3D = $Headlights
@onready var _taillights: MultiMeshInstance3D = $Taillights
@onready var _brakelights: MultiMeshInstance3D = $BrakeLights
@onready var _trim: MultiMeshInstance3D = $Trim
@onready var _cargo: MultiMeshInstance3D = $Cargo
@onready var _extras: MultiMeshInstance3D = $Extras
@onready var _signal_poles: MultiMeshInstance3D = $SignalPoles
@onready var _signal_heads: MultiMeshInstance3D = $SignalHeads
@onready var _signal_red: MultiMeshInstance3D = $SignalRed
@onready var _signal_yellow: MultiMeshInstance3D = $SignalYellow
@onready var _signal_green: MultiMeshInstance3D = $SignalGreen
@onready var _plate_nodes: Array[MultiMeshInstance3D] = [$PlateGreen, $PlateBlue, $PlateYellow]
@onready var _badge_nodes: Array[MultiMeshInstance3D] = [$Badge0, $Badge1, $Badge2, $Badge3]

const PLATE_GREEN: int = 0
const PLATE_BLUE: int = 1
const PLATE_YELLOW: int = 2
const BRAND_NAMES: Array[String] = ["比亚迪", "问界", "东风风神", "特斯拉"]
const HIDDEN: float = 0.0001
const MAX_DELTA: float = 0.05
# 路面顶面高度：道路盒中心 ROAD_SURFACE_Y、厚 0.04 → 顶面 0.04
const ROAD_TOP: float = 0.04
# 信号灯灯头中心高度 / 三色灯间距（放大到远景也能辨认的尺寸）
const SIGNAL_HEAD_Y: float = 3.45
const SIGNAL_LAMP_GAP: float = 0.42
const SIGNAL_LINES: Array[float] = [-200.0, -100.0, 0.0, 100.0, 200.0]

# 6 种车体形状；出租车复用轿车、警车复用 SUV
const SHAPES: Array[String] = ["sedan", "hatch", "suv", "van", "bus", "truck"]
const TYPE_SHAPE: Array[int] = [0, 1, 2, 3, 4, 5, 0, 2]

# lower：车身下部放样截面 [z, y_bot, y_top, half_w]（从车尾到车头）
# cabin：座舱梯形棱柱（玻璃）+ 车顶（车漆）
# band：公交车的通长车窗带
# cargo：货车货箱（独立 MultiMesh，颜色与驾驶室不同）
const SHAPE_SPECS: Dictionary = {
	"sedan": {
		"lower": [
			[-2.10, 0.46, 0.76, 0.80], [-1.98, 0.32, 0.92, 0.91], [-1.55, 0.28, 0.98, 0.95],
			[-0.80, 0.28, 1.00, 0.95], [0.85, 0.28, 1.00, 0.95], [1.55, 0.28, 0.94, 0.95],
			[1.98, 0.32, 0.82, 0.91], [2.10, 0.46, 0.68, 0.80],
		],
		"cabin": {"yb": 1.00, "yt": 1.40, "zb0": -1.30, "zb1": 0.95, "zt0": -0.80, "zt1": 0.30,
			"wb": 0.90, "wt": 0.74,
			"side": [[0.07, 0.44], [0.50, 0.94]], "ends": [[0.10, 0.90]],
			"v_lo": 0.22, "v_hi": 0.86},
		"wheel": {"r": 0.31, "w": 0.22, "zf": 1.30, "zr": -1.28, "x": 0.855},
		"lamp": {"y": 0.72, "x": 0.62, "zf": 2.11, "zr": -2.11},
	},
	"hatch": {
		"lower": [
			[-1.80, 0.46, 0.78, 0.76], [-1.70, 0.32, 0.94, 0.86], [-1.30, 0.28, 1.00, 0.90],
			[0.70, 0.28, 1.00, 0.90], [1.30, 0.28, 0.94, 0.90], [1.68, 0.32, 0.82, 0.86],
			[1.80, 0.46, 0.68, 0.74],
		],
		"cabin": {"yb": 1.00, "yt": 1.44, "zb0": -1.58, "zb1": 0.95, "zt0": -1.18, "zt1": 0.32,
			"wb": 0.86, "wt": 0.70,
			"side": [[0.06, 0.42], [0.48, 0.94]], "ends": [[0.10, 0.90]],
			"v_lo": 0.22, "v_hi": 0.86},
		"wheel": {"r": 0.30, "w": 0.20, "zf": 1.15, "zr": -1.12, "x": 0.815},
		"lamp": {"y": 0.72, "x": 0.56, "zf": 1.81, "zr": -1.81},
	},
	"suv": {
		"lower": [
			[-2.30, 0.54, 0.92, 0.84], [-2.18, 0.40, 1.08, 0.96], [-1.70, 0.36, 1.14, 1.05],
			[0.95, 0.36, 1.14, 1.05], [1.65, 0.36, 1.08, 1.05], [2.16, 0.40, 0.96, 0.96],
			[2.30, 0.54, 0.80, 0.84],
		],
		"cabin": {"yb": 1.14, "yt": 1.68, "zb0": -2.08, "zb1": 1.05, "zt0": -1.78, "zt1": 0.42,
			"wb": 0.98, "wt": 0.84,
			"side": [[0.05, 0.33], [0.38, 0.67], [0.72, 0.96]], "ends": [[0.10, 0.90]],
			"v_lo": 0.20, "v_hi": 0.86},
		"wheel": {"r": 0.37, "w": 0.26, "zf": 1.45, "zr": -1.42, "x": 0.935},
		"lamp": {"y": 0.88, "x": 0.68, "zf": 2.31, "zr": -2.31},
	},
	"van": {
		"lower": [
			[-2.60, 0.54, 1.12, 0.90], [-2.50, 0.40, 1.24, 1.00], [-2.10, 0.36, 1.24, 1.05],
			[1.70, 0.36, 1.24, 1.05], [2.20, 0.36, 1.12, 1.02], [2.50, 0.40, 0.96, 0.94],
			[2.60, 0.54, 0.82, 0.84],
		],
		"cabin": {"yb": 1.24, "yt": 1.98, "zb0": -2.48, "zb1": 2.05, "zt0": -2.34, "zt1": 1.40,
			"wb": 1.00, "wt": 0.90,
			"side": [[0.60, 0.95]], "ends": [[0.12, 0.88]],
			"v_lo": 0.24, "v_hi": 0.84},
		"wheel": {"r": 0.35, "w": 0.24, "zf": 1.65, "zr": -1.65, "x": 0.945},
		"lamp": {"y": 0.86, "x": 0.66, "zf": 2.61, "zr": -2.61},
	},
	"bus": {
		"lower": [
			[-4.50, 0.58, 2.80, 1.18], [-4.42, 0.44, 2.96, 1.23], [-4.20, 0.42, 3.00, 1.25],
			[4.20, 0.42, 3.00, 1.25], [4.42, 0.44, 2.96, 1.23], [4.50, 0.58, 2.80, 1.18],
		],
		"band": {"y0": 1.55, "y1": 2.58, "z0": -4.05, "z1": 4.05, "hx": 1.26,
			"front_z": 4.51, "rear_z": -4.51, "front_hw": 1.04, "segments": 6},
		"wheel": {"r": 0.46, "w": 0.28, "zf": 2.95, "zr": -2.95, "x": 1.125},
		"lamp": {"y": 1.00, "x": 0.84, "zf": 4.52, "zr": -4.52},
	},
	"truck": {
		"lower": [
			[1.95, 0.52, 1.46, 1.12], [2.05, 0.47, 1.52, 1.20], [3.35, 0.47, 1.52, 1.20],
			[3.62, 0.47, 1.30, 1.16], [3.75, 0.57, 1.06, 1.06],
		],
		"cabin": {"yb": 1.52, "yt": 2.50, "zb0": 2.00, "zb1": 3.35, "zt0": 2.10, "zt1": 3.00,
			"wb": 1.18, "wt": 1.10,
			"side": [[0.10, 0.88]], "ends": [[0.10, 0.90]],
			"v_lo": 0.22, "v_hi": 0.86},
		"cargo": {"z0": -3.75, "z1": 1.90, "y0": 1.00, "y1": 2.90, "hw": 1.25},
		"chassis": {"z0": -3.70, "z1": 1.95, "y0": 0.58, "y1": 1.00, "hw": 1.05},
		"wheel": {"r": 0.46, "w": 0.28, "zf": 2.90, "zr": -2.35, "x": 1.125},
		"lamp": {"y": 0.96, "x": 0.82, "zf": 3.76, "zr": -3.76},
	},
}

var _roads: Array[float] = []
var _vehicles: Array[Dictionary] = []
var _shape_mm: Array[MultiMesh] = []
var _wheel_mm: MultiMesh = null
var _rim_mm: MultiMesh = null
var _head_mm: MultiMesh = null
var _tail_mm: MultiMesh = null
var _brake_mm: MultiMesh = null
var _trim_mm: MultiMesh = null
var _cargo_mm: MultiMesh = null
var _extra_mm: MultiMesh = null
var _pole_mm: MultiMesh = null
var _head_box_mm: MultiMesh = null
var _red_mm: MultiMesh = null
var _yellow_mm: MultiMesh = null
var _green_mm: MultiMesh = null
var _signals: Array[Dictionary] = []
var _time: float = 0.0
var _night_target: float = 0.0
var _night_amount: float = 0.0
var _allowed: int = Config.VEHICLE_COUNT
var _head_mat: StandardMaterial3D = null
var _tail_mat: StandardMaterial3D = null
var _brake_mat: StandardMaterial3D = null
var _paint_tex: Texture2D = null
var _plate_mm: Dictionary = {}
var _brand_mm: Array[MultiMesh] = []
var _plate_atlases: Dictionary = {}
var _labels_ready: bool = false


func _ready() -> void:
	_night_target = 1.0 if GameState.current_time == "night" else 0.0
	_night_amount = _night_target
	_allowed = int(round(float(Config.VEHICLE_COUNT) * (1.0 - (1.0 - Config.TRAFFIC_NIGHT_RATIO) * _night_amount)))

	# 车辆走 ±100 / ±200 与 z=0 中央横向道路；x=0 步行街不允许转入。
	_roads = []
	for line in Config.TRAFFIC_ROADS:
		_roads.append(float(line))

	GameState.time_changed.connect(_on_time_changed)
	_build_vehicles()
	await _setup_vehicle_labels()
	_build_signals()
	_apply_lamp_energy()
	_render()
	_update_signals()


func _on_time_changed(_preset: String) -> void:
	_night_target = 1.0 if GameState.current_time == "night" else 0.0


# ---------- 材质 ----------

func _paint_material() -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color.WHITE
	mat.metallic = 0.42
	mat.roughness = 0.24
	mat.clearcoat_enabled = true
	mat.clearcoat = 1.0
	mat.clearcoat_roughness = 0.08
	mat.albedo_texture = _paint_flake_texture()
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(5.0, 5.0, 5.0)
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	return mat


func _paint_flake_texture() -> Texture2D:
	if _paint_tex != null:
		return _paint_tex
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = Config.CITY_SEED + 811
	var image: Image = Image.create(64, 64, false, Image.FORMAT_RGB8)
	for y in range(64):
		for x in range(64):
			var v: float = rng.randf_range(0.90, 1.0)
			image.set_pixel(x, y, Color(v, v, v, 1.0))
	image.generate_mipmaps()
	_paint_tex = ImageTexture.create_from_image(image)
	return _paint_tex


func _glass_material() -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(0.035, 0.07, 0.10, 1.0)
	mat.metallic = 0.28
	mat.roughness = 0.06
	mat.clearcoat_enabled = true
	mat.clearcoat = 0.85
	mat.clearcoat_roughness = 0.05
	return mat


func _dark_material() -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(0.08, 0.08, 0.09, 1.0)
	mat.roughness = 0.85
	mat.metallic = 0.0
	return mat


func _emit_material(color: Color, energy: float) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = energy
	mat.roughness = 0.3
	return mat


func _plain_material(color: Color, roughness: float, metallic: float) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	mat.metallic = metallic
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	return mat


# ---------- 车体网格 ----------

func _shape_mesh(shape: String) -> ArrayMesh:
	var spec: Dictionary = SHAPE_SPECS[shape]
	var paint: Geo = Geo.new()
	var glass: Geo = Geo.new()
	var dark: Geo = Geo.new()
	var lower: Array = spec["lower"]
	var z_mid: float = (float(lower[0][0]) + float(lower[lower.size() - 1][0])) * 0.5
	var y_mid: float = (float(lower[0][1]) + float(lower[0][2])) * 0.5
	paint.loft(lower, Vector3(0.0, y_mid, z_mid))
	if spec.has("cabin"):
		_add_cabin(paint, glass, spec["cabin"])
	if spec.has("band"):
		_add_band(paint, glass, spec["band"])
	_add_dark(dark, spec)
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, paint.arrays())
	mesh.surface_set_material(0, _paint_material())
	if not glass.is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, glass.arrays())
		mesh.surface_set_material(1, _glass_material())
	if not dark.is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, dark.arrays())
		mesh.surface_set_material(mesh.get_surface_count() - 1, _dark_material())
	return mesh


# 轮拱（半圆）+ 侧裙 + 进气格栅：没有轮拱时车轮像贴在车身外面的圆盘
func _add_dark(dark: Geo, spec: Dictionary) -> void:
	var wheel: Dictionary = spec["wheel"]
	var r: float = float(wheel["r"])
	var lower: Array = spec["lower"]
	var half_w: float = float(lower[2][3])
	var y_bot: float = float(lower[2][1])
	var zf: float = float(wheel["zf"])
	var zr: float = float(wheel["zr"])
	var has_cargo: bool = spec.has("cargo")
	var seg: int = 10
	var arch_r: float = r + 0.10
	for side in [-1.0, 1.0]:
		var x: float = side * (half_w + 0.006)
		var n: Vector3 = Vector3(side, 0.0, 0.0)
		var wheel_zs: Array = [zf] if has_cargo else [zf, zr]
		for wz in wheel_zs:
			var prev: Vector3 = Vector3(x, r, float(wz) + arch_r)
			for k in range(1, seg + 1):
				var a: float = PI * float(k) / float(seg)
				var cur: Vector3 = Vector3(x, r + sin(a) * arch_r, float(wz) + cos(a) * arch_r)
				dark.tri(Vector3(x, r, float(wz)), prev, cur, n)
				prev = cur
		if not has_cargo:
			var z0: float = zr + r + 0.14
			var z1: float = zf - r - 0.14
			if z1 - z0 > 0.3:
				# 侧裙：从车身底边向下延伸到接近地面，把前后轮之间封死，
				# 否则从侧面能透过车底看到另一侧的轮子（看起来像多出两个轮子）
				var xs: float = side * (half_w - 0.02)
				dark.quad(Vector3(xs, 0.15, z0), Vector3(xs, 0.15, z1),
					Vector3(xs, y_bot, z1), Vector3(xs, y_bot, z0), n)
	# 进气格栅
	var front: Array = lower[lower.size() - 1]
	var fz: float = float(front[0]) + 0.012
	var fy0: float = float(front[1]) + 0.04
	var fy1: float = float(front[2]) - 0.02
	var fw: float = float(front[3]) * 0.62
	if fy1 - fy0 > 0.05:
		dark.quad(Vector3(-fw, fy0, fz), Vector3(fw, fy0, fz),
			Vector3(fw, fy1, fz), Vector3(-fw, fy1, fz), Vector3.BACK)
	# 底盘护板（朝下）：只封车轮之间的底面，不能伸出车头车尾
	var rear: Array = lower[0]
	var bz0: float = float(rear[0]) + r + 0.3
	var bz1: float = float(front[0]) - r - 0.3
	var bw: float = half_w - 0.04
	if bz1 - bz0 > 0.5:
		dark.quad(Vector3(-bw, 0.15, bz0), Vector3(bw, 0.15, bz0),
			Vector3(bw, 0.15, bz1), Vector3(-bw, 0.15, bz1), Vector3.DOWN)


# 座舱：整面先铺车漆，再把内缩的玻璃略微外凸盖在上面。
# pillars 是沿底边方向的分段 [u0,u1]，段间缝隙就是 A/B/C 柱；
# v_lo / v_hi 留出底部窗台线与顶部车顶边。
func _add_cabin(paint: Geo, glass: Geo, c: Dictionary) -> void:
	var yb: float = float(c["yb"])
	var yt: float = float(c["yt"])
	var zb0: float = float(c["zb0"])
	var zb1: float = float(c["zb1"])
	var zt0: float = float(c["zt0"])
	var zt1: float = float(c["zt1"])
	var wb: float = float(c["wb"])
	var wt: float = float(c["wt"])
	var b0: Vector3 = Vector3(-wb, yb, zb0)
	var b1: Vector3 = Vector3(wb, yb, zb0)
	var b2: Vector3 = Vector3(wb, yb, zb1)
	var b3: Vector3 = Vector3(-wb, yb, zb1)
	var t0: Vector3 = Vector3(-wt, yt, zt0)
	var t1: Vector3 = Vector3(wt, yt, zt0)
	var t2: Vector3 = Vector3(wt, yt, zt1)
	var t3: Vector3 = Vector3(-wt, yt, zt1)
	var center: Vector3 = Vector3(0.0, (yb + yt) * 0.5, (zb0 + zb1 + zt0 + zt1) * 0.25)
	# 车顶（车漆）
	paint.quad(t0, t1, t2, t3, Vector3.UP)

	var side: Array = c.get("side", [[0.07, 0.45], [0.51, 0.94]])
	var ends: Array = c.get("ends", [[0.09, 0.91]])
	var v_lo: float = float(c.get("v_lo", 0.20))
	var v_hi: float = float(c.get("v_hi", 0.86))
	# 后窗 / 前挡风 / 右侧 / 左侧
	_cabin_face(paint, glass, b0, b1, t1, t0, center, ends, v_lo, v_hi)
	_cabin_face(paint, glass, b3, b2, t2, t3, center, ends, v_lo, v_hi)
	_cabin_face(paint, glass, b1, b2, t2, t1, center, side, v_lo, v_hi)
	_cabin_face(paint, glass, b0, b3, t3, t0, center, side, v_lo, v_hi)


func _cabin_pt(b0: Vector3, b1: Vector3, t0: Vector3, t1: Vector3, u: float, v: float) -> Vector3:
	return b0.lerp(b1, u).lerp(t0.lerp(t1, u), v)


func _cabin_face(paint: Geo, glass: Geo, b0: Vector3, b1: Vector3, t1: Vector3, t0: Vector3,
		center: Vector3, pillars: Array, v_lo: float, v_hi: float) -> void:
	var n: Vector3 = Geo.outward(b0, b1, t1, t0, center)
	paint.quad(b0, b1, t1, t0, n)
	var off: Vector3 = n * 0.012
	for seg in pillars:
		var u0: float = float(seg[0])
		var u1: float = float(seg[1])
		glass.quad(
			_cabin_pt(b0, b1, t0, t1, u0, v_lo) + off,
			_cabin_pt(b0, b1, t0, t1, u1, v_lo) + off,
			_cabin_pt(b0, b1, t0, t1, u1, v_hi) + off,
			_cabin_pt(b0, b1, t0, t1, u0, v_hi) + off, n)


# 公交/货车通长窗带：车身已铺车漆，这里贴分段外凸的玻璃 + 车漆立柱
func _add_band(paint: Geo, glass: Geo, b: Dictionary) -> void:
	var y0: float = float(b["y0"])
	var y1: float = float(b["y1"])
	var z0: float = float(b["z0"])
	var z1: float = float(b["z1"])
	var hx: float = float(b["hx"])
	var fz: float = float(b["front_z"])
	var rz: float = float(b["rear_z"])
	var fw: float = float(b["front_hw"])
	var n_seg: int = int(b.get("segments", 6))
	var e: float = 0.012
	# 两侧通长玻璃
	glass.quad(Vector3(hx + e, y0, z0), Vector3(hx + e, y0, z1),
		Vector3(hx + e, y1, z1), Vector3(hx + e, y1, z0), Vector3.RIGHT)
	glass.quad(Vector3(-hx - e, y0, z0), Vector3(-hx - e, y0, z1),
		Vector3(-hx - e, y1, z1), Vector3(-hx - e, y1, z0), Vector3.LEFT)
	# 前后风挡
	glass.quad(Vector3(-fw, y0, fz + e), Vector3(fw, y0, fz + e),
		Vector3(fw, y1, fz + e), Vector3(-fw, y1, fz + e), Vector3.BACK)
	glass.quad(Vector3(-fw, y0, rz - e), Vector3(fw, y0, rz - e),
		Vector3(fw, y1, rz - e), Vector3(-fw, y1, rz - e), Vector3.FORWARD)
	# 车漆立柱：把通长玻璃切成一格一格（用 paint surface，立柱颜色随车身）
	var pe: float = 0.022
	var hw: float = 0.075
	for k in range(n_seg + 1):
		var u: float = 0.02 + 0.96 * float(k) / float(n_seg)
		var pz: float = lerpf(z0, z1, u)
		for sgn in [1.0, -1.0]:
			var px: float = sgn * (hx + pe)
			paint.quad(Vector3(px, y0 - 0.03, pz - hw), Vector3(px, y0 - 0.03, pz + hw),
				Vector3(px, y1 + 0.03, pz + hw), Vector3(px, y1 + 0.03, pz - hw),
				Vector3(sgn, 0.0, 0.0))


# 圆柱烘焙成轴向沿 X 的单位轮（半径 0.5、宽 1.0），实例只用缩放 + 偏航
func _wheel_mesh() -> ArrayMesh:
	var cyl: CylinderMesh = CylinderMesh.new()
	cyl.top_radius = 0.5
	cyl.bottom_radius = 0.5
	cyl.height = 1.0
	cyl.radial_segments = 24
	cyl.rings = 1
	var g: Geo = Geo.new()
	g.append_mesh(cyl, Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3.ZERO))
	return g.commit()


func _new_multimesh(mesh: Mesh, count: int, colored: bool = false, custom: bool = false) -> MultiMesh:
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = colored
	mm.use_custom_data = custom
	mm.mesh = mesh
	mm.instance_count = maxi(count, 1)
	return mm


func _box_mesh() -> BoxMesh:
	var box: BoxMesh = BoxMesh.new()
	box.size = Vector3.ONE
	return box


# ---------- 车辆构建 ----------

func _plate_type_for(kind: String, index: int) -> int:
	if kind == "bus":
		return PLATE_YELLOW
	return PLATE_GREEN if index % 5 < 3 else PLATE_BLUE


func _brand_for(kind: String, index: int) -> int:
	if kind == "bus" or kind == "truck":
		return 2
	if kind == "taxi":
		return 0
	if kind == "police":
		return 3
	return index % BRAND_NAMES.size()


func _plate_color(type: int) -> Color:
	match type:
		PLATE_GREEN: return Color(0.08, 0.56, 0.34, 1.0)
		PLATE_YELLOW: return Color(0.94, 0.72, 0.10, 1.0)
		_: return Color(0.04, 0.24, 0.66, 1.0)


func _lane_offset(road: float, lane: int) -> float:
	var offsets: Array[float] = Config.lane_offsets(road)
	return offsets[clampi(lane, 0, offsets.size() - 1)]


func _pick_lane(road: float, rng: RandomNumberGenerator) -> int:
	return rng.randi_range(0, Config.lane_offsets(road).size() - 1)


func _pose(axis: String, road: float, dir: int, off: float, p: float) -> Vector3:
	# 右行制（Godot 右手系，Y 轴向上）：
	#   沿 +z 行驶时 right = cross(forward, up) = (-1,0,0) → 右侧在 -x
	#   沿 +x 行驶时 right = (0,0,1) → 右侧在 +z
	if axis == "z":
		return Vector3(road - off * float(dir), 0.0, p)
	return Vector3(p, 0.0, road + off * float(dir))


func _yaw_of(axis: String, dir: int) -> float:
	# 车头方向 forward = (sin yaw, 0, cos yaw)
	if axis == "z":
		return 0.0 if dir > 0 else PI
	return PI * 0.5 if dir > 0 else -PI * 0.5


# 沿路取初始位置，避开交叉口。
# slot/slots 由调用方按「同一条路同一方向」分组给出；
# 旧实现用 idx % 16 取槽，而 road 由 (idx>>1)%4 决定，导致 idx 与 idx+32 的车
# 落在同一条路同一位置的同一位置（完全重叠穿模）。
func _spawn_p(slot: int, slots: int) -> float:
	var half: float = 236.0
	var p: float = -half + (half * 2.0 / float(maxi(1, slots))) * (float(slot) + 0.5)
	for other in _roads:
		var ow: float = Config.road_width(other)
		if absf(p - other) < ow * 0.5 + 9.0:
			p += 16.0
	return p


func _build_vehicles() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = Config.CITY_SEED + 5150

	# 按 weight 装袋分配车型，保证 64 辆的车型比例与配置一致
	var bag: Array[int] = []
	for ti in range(Config.VEHICLE_TYPES.size()):
		var spec: Dictionary = Config.VEHICLE_TYPES[ti]
		for _k in range(int(spec["weight"])):
			bag.append(ti)
	var type_indices: Array[int] = []
	var shape_counts: Array[int] = [0, 0, 0, 0, 0, 0]
	for i in range(Config.VEHICLE_COUNT):
		var ti: int = bag[int(float(i) * float(bag.size()) / float(Config.VEHICLE_COUNT))]
		type_indices.append(ti)
		shape_counts[TYPE_SHAPE[ti]] += 1

	_shape_mm = []
	for s in range(SHAPES.size()):
		var mm: MultiMesh = _new_multimesh(_shape_mesh(SHAPES[s]), shape_counts[s], true)
		_body_nodes[s].multimesh = mm
		_shape_mm.append(mm)

	var wheel_mesh: ArrayMesh = _wheel_mesh()
	_wheel_mm = _new_multimesh(wheel_mesh, Config.VEHICLE_COUNT * 4)
	_wheels.multimesh = _wheel_mm
	_wheels.material_override = _plain_material(Color(0.06, 0.06, 0.07, 1.0), 0.92, 0.0)
	_rim_mm = _new_multimesh(wheel_mesh, Config.VEHICLE_COUNT * 4)
	_rims.multimesh = _rim_mm
	_rims.material_override = _plain_material(Color(0.58, 0.60, 0.63, 1.0), 0.38, 0.6)

	var box: BoxMesh = _box_mesh()
	_head_mm = _new_multimesh(box, Config.VEHICLE_COUNT * 2)
	_headlights.multimesh = _head_mm
	_head_mat = _emit_material(Color(1.0, 0.94, 0.80, 1.0), 2.6)
	_headlights.material_override = _head_mat
	_tail_mm = _new_multimesh(box, Config.VEHICLE_COUNT * 2)
	_taillights.multimesh = _tail_mm
	_tail_mat = _emit_material(Color(0.78, 0.10, 0.08, 1.0), 1.2)
	_taillights.material_override = _tail_mat
	_brake_mm = _new_multimesh(box, Config.VEHICLE_COUNT * 2)
	_brakelights.multimesh = _brake_mm
	_brake_mat = _emit_material(Color(1.0, 0.16, 0.10, 1.0), 4.2)
	_brakelights.material_override = _brake_mat

	_trim_mm = _new_multimesh(box, Config.VEHICLE_COUNT * 3)
	_trim.multimesh = _trim_mm
	_trim.material_override = _plain_material(Color(0.11, 0.11, 0.12, 1.0), 0.6, 0.2)
	_cargo_mm = _new_multimesh(box, Config.VEHICLE_COUNT, true)
	_cargo.multimesh = _cargo_mm
	_cargo.material_override = _plain_material(Color.WHITE, 0.62, 0.12)
	_extra_mm = _new_multimesh(box, Config.VEHICLE_COUNT * 8, true)
	_extras.multimesh = _extra_mm
	_extras.material_override = _plain_material(Color.WHITE, 0.4, 0.1)

	var cursor: Array[int] = [0, 0, 0, 0, 0, 0]
	# 先确定每辆车的路 / 方向，再按「同路同向」分组编号，避免初始位置重叠
	var plans: Array[Dictionary] = []
	var group_count: Dictionary = {}
	for i in range(Config.VEHICLE_COUNT):
		var axis: String = "x" if i % 2 == 1 else "z"
		var road: float = _roads[(i >> 1) % _roads.size()]
		var dir: int = 1 if (i % 4) < 2 else -1
		var gkey: String = "%s_%d_%d" % [axis, int(road), dir]
		var slot: int = int(group_count.get(gkey, 0))
		group_count[gkey] = slot + 1
		plans.append({"axis": axis, "road": road, "dir": dir, "gkey": gkey, "slot": slot})

	_vehicles = []
	for i in range(Config.VEHICLE_COUNT):
		var ti: int = type_indices[i]
		var shape: int = TYPE_SHAPE[ti]
		var kind: String = str(Config.VEHICLE_TYPES[ti]["kind"])
		var spec: Dictionary = Config.VEHICLE_TYPES[ti]
		var plan: Dictionary = plans[i]
		var axis: String = str(plan["axis"])
		var road: float = float(plan["road"])
		var dir: int = int(plan["dir"])
		var lane: int = _pick_lane(road, rng)
		var speed: float = Config.TRAFFIC_SPEED * (0.82 + float(i % 5) * 0.06)
		if kind == "bus" or kind == "truck":
			speed *= 0.78

		var paint: Color = Config.VEHICLE_PAINTS[rng.randi_range(0, Config.VEHICLE_PAINTS.size() - 1)]
		if kind == "taxi":
			paint = Config.VEHICLE_PAINT_TAXI
		elif kind == "police":
			paint = Config.VEHICLE_PAINT_POLICE
		elif kind == "bus":
			paint = Config.VEHICLE_PAINT_BUS[rng.randi_range(0, Config.VEHICLE_PAINT_BUS.size() - 1)]
		var cargo_color: Color = Config.VEHICLE_PAINT_CARGO[rng.randi_range(0, Config.VEHICLE_PAINT_CARGO.size() - 1)]

		_vehicles.append({
			"type": ti, "kind": kind, "shape": shape, "local": cursor[shape],
			"axis": axis, "road": road, "dir": dir, "lane": lane,
			"p": _spawn_p(int(plan["slot"]), int(group_count[plan["gkey"]])),
			"speed": 2.0 + float(i % 4), "target": speed,
			"size": spec["size"], "paint": paint, "cargo_color": cargo_color,
			"plate_type": _plate_type_for(kind, i), "brand": _brand_for(kind, i),
			"plate_local": 0, "brand_local": 0,
			"turn": null, "rx": 0.0, "rz": 0.0, "ryaw": 0.0, "brake": false,
		})
		cursor[shape] += 1


func _setup_vehicle_labels() -> void:
	for type in range(3):
		_plate_atlases[type] = await _make_plate_atlas(type)
	var badge_textures: Array[Texture2D] = []
	for brand in range(BRAND_NAMES.size()):
		badge_textures.append(await _make_badge_texture(brand))
	var plate_counts: Array[int] = [0, 0, 0]
	var brand_counts: Array[int] = [0, 0, 0, 0]
	for v in _vehicles:
		var type: int = int(v["plate_type"])
		var brand: int = int(v["brand"])
		v["plate_local"] = plate_counts[type]
		v["brand_local"] = brand_counts[brand]
		plate_counts[type] += 1
		brand_counts[brand] += 1
	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2.ONE
	for type in range(3):
		var mm: MultiMesh = _new_multimesh(quad, plate_counts[type] * 2, false, true)
		_plate_mm[type] = mm
		_plate_nodes[type].multimesh = mm
		_plate_nodes[type].material_override = _plate_atlas_material(_plate_atlases[type])
	_brand_mm.clear()
	for brand in range(BRAND_NAMES.size()):
		var mm: MultiMesh = _new_multimesh(quad, brand_counts[brand])
		_brand_mm.append(mm)
		_badge_nodes[brand].multimesh = mm
		_badge_nodes[brand].material_override = _badge_material(badge_textures[brand])
	_labels_ready = true


func _plate_atlas_material(texture: Texture2D) -> ShaderMaterial:
	var shader: Shader = Shader.new()
	shader.code = "shader_type spatial;\nrender_mode unshaded, cull_disabled;\nuniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_disable;\nvarying vec4 custom_data;\nvoid vertex() { custom_data = INSTANCE_CUSTOM; }\nvoid fragment() { vec2 cell = custom_data.rg; vec2 uv = (UV + cell) * 0.25; vec4 tex = texture(atlas, uv); ALBEDO = tex.rgb; ALPHA = tex.a; }"
	var material: ShaderMaterial = ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("atlas", texture)
	return material


func _badge_material(texture: Texture2D) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_texture = texture
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat


func _plate_number(type: int, variant: int) -> String:
	var prefix: String = "D" if type == PLATE_GREEN else ("B" if type == PLATE_YELLOW else "A")
	return "鄂S %s%05d" % [prefix, 10001 + type * 20000 + variant * 137]


func _make_plate_atlas(type: int) -> Texture2D:
	var viewport: SubViewport = SubViewport.new()
	viewport.size = Vector2i(1024, 256)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	for variant in range(16):
		var label: Label = Label.new()
		label.text = _plate_number(type, variant)
		label.position = Vector2(float(variant % 4) * 256.0, float(variant / 4) * 64.0)
		label.size = Vector2(256.0, 64.0)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", 34)
		label.add_theme_color_override("font_color", Color.BLACK if type == PLATE_YELLOW else Color.WHITE)
		label.add_theme_stylebox_override("normal", _label_background(_plate_color(type)))
		viewport.add_child(label)
	await get_tree().process_frame
	await get_tree().process_frame
	var image: Image = viewport.get_texture().get_image()
	image.generate_mipmaps()
	var texture: ImageTexture = ImageTexture.create_from_image(image)
	viewport.queue_free()
	return texture


func _make_badge_texture(brand: int) -> Texture2D:
	var viewport: SubViewport = SubViewport.new()
	viewport.size = Vector2i(512, 96)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	var label: Label = Label.new()
	label.text = BRAND_NAMES[brand]
	label.size = Vector2(512.0, 96.0)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 52)
	label.add_theme_color_override("font_color", Color(0.92, 0.94, 0.96, 1.0))
	label.add_theme_stylebox_override("normal", _label_background(Color(0.06, 0.08, 0.11, 1.0)))
	viewport.add_child(label)
	await get_tree().process_frame
	await get_tree().process_frame
	var image: Image = viewport.get_texture().get_image()
	image.generate_mipmaps()
	var texture: ImageTexture = ImageTexture.create_from_image(image)
	viewport.queue_free()
	return texture


func _label_background(color: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = color
	return style


func _build_signals() -> void:
	_signals = []
	var zs: float = Config.STOP_LINE_OFFSET
	for v in SIGNAL_LINES:
		for h in SIGNAL_LINES:
			var wv: float = Config.road_width(v)
			var wh: float = Config.road_width(h)
			# 四个进口方向各立一盏，灯头朝向迎面来车（立在停止线右侧）
			_signals.append({"pos": Vector3(v + wv * 0.5 + 0.8, 0.0, h - wh * 0.5 - zs),
				"yaw": PI, "axis": "z"})
			_signals.append({"pos": Vector3(v - wv * 0.5 - 0.8, 0.0, h + wh * 0.5 + zs),
				"yaw": 0.0, "axis": "z"})
			_signals.append({"pos": Vector3(v - wv * 0.5 - zs, 0.0, h - wh * 0.5 - 0.8),
				"yaw": -PI * 0.5, "axis": "x"})
			_signals.append({"pos": Vector3(v + wv * 0.5 + zs, 0.0, h + wh * 0.5 + 0.8),
				"yaw": PI * 0.5, "axis": "x"})

	var box: BoxMesh = _box_mesh()
	_pole_mm = _new_multimesh(box, _signals.size())
	_signal_poles.multimesh = _pole_mm
	_signal_poles.material_override = _plain_material(Color(0.22, 0.25, 0.26, 1.0), 0.7, 0.4)
	_head_box_mm = _new_multimesh(box, _signals.size())
	_signal_heads.multimesh = _head_box_mm
	_signal_heads.material_override = _plain_material(Color(0.10, 0.11, 0.12, 1.0), 0.6, 0.3)

	for i in range(_signals.size()):
		var s: Dictionary = _signals[i]
		var pos: Vector3 = s["pos"]
		var yaw: float = float(s["yaw"])
		_write(_pole_mm, i, Vector3(pos.x, 1.95, pos.z), Vector3(0.18, 3.9, 0.18), 0.0)
		_write(_head_box_mm, i, Vector3(pos.x, SIGNAL_HEAD_Y, pos.z), Vector3(0.52, 1.50, 0.34), yaw)

	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = 0.165
	sphere.height = 0.33
	sphere.radial_segments = 14
	sphere.rings = 7
	_red_mm = _new_multimesh(sphere, _signals.size())
	_signal_red.multimesh = _red_mm
	_signal_red.material_override = _emit_material(Color(1.0, 0.20, 0.14, 1.0), 3.2)
	_yellow_mm = _new_multimesh(sphere, _signals.size())
	_signal_yellow.multimesh = _yellow_mm
	_signal_yellow.material_override = _emit_material(Color(1.0, 0.76, 0.12, 1.0), 3.2)
	_green_mm = _new_multimesh(sphere, _signals.size())
	_signal_green.multimesh = _green_mm
	_signal_green.material_override = _emit_material(Color(0.26, 0.95, 0.42, 1.0), 3.2)


func _write(mm: MultiMesh, index: int, pos: Vector3, scale: Vector3, yaw: float) -> void:
	# Basis.scaled() 是「全局轴」缩放（矩阵行乘），对已旋转的基使用会把尺寸加到世界轴上，
	# 造成货箱 / 车轮 / 车灯 / 保险杠的长宽错位（实测 cargo_basis_z 变成 (-2.5,0,0)）。
	# 必须「先缩放、再旋转」：R * S。
	mm.set_instance_transform(index, Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(scale), pos))


func _render_vehicle_labels(i: int, v: Dictionary, base: Vector3, forward: Vector3,
		yaw: float, front: Array, rear: Array, plate_y: float) -> void:
	var type: int = int(v["plate_type"])
	var plate_local: int = int(v["plate_local"])
	var cell: Color = Color(float(i % 4), float((i / 4) % 4), 0.0, 0.0)
	var front_pos: Vector3 = base + forward * (float(front[0]) + 0.07) + Vector3(0.0, plate_y, 0.0)
	_write(_plate_mm[type], plate_local * 2, front_pos, Vector3(0.44, 0.16, 1.0), yaw)
	_plate_mm[type].set_instance_custom_data(plate_local * 2, cell)
	var rear_pos: Vector3 = base + forward * (float(rear[0]) - 0.07) + Vector3(0.0, plate_y, 0.0)
	_write(_plate_mm[type], plate_local * 2 + 1, rear_pos, Vector3(0.44, 0.16, 1.0), yaw + PI)
	_plate_mm[type].set_instance_custom_data(plate_local * 2 + 1, cell)
	var brand: int = int(v["brand"])
	var badge_pos: Vector3 = rear_pos + Vector3(0.0, 0.19, 0.0)
	_write(_brand_mm[brand], int(v["brand_local"]), badge_pos, Vector3(0.60, 0.15, 1.0), yaw + PI)


func _hide_vehicle_labels(i: int, v: Dictionary) -> void:
	var type: int = int(v["plate_type"])
	var plate_local: int = int(v["plate_local"])
	_hide(_plate_mm[type], plate_local * 2)
	_hide(_plate_mm[type], plate_local * 2 + 1)
	_hide(_brand_mm[int(v["brand"])], int(v["brand_local"]))


# 隐藏整车（验收截图用：逐张特写时把其他车移走，避免互相遮挡）
func _hide_vehicle(i: int) -> void:
	if i < 0 or i >= _vehicles.size():
		return
	var v: Dictionary = _vehicles[i]
	_hide(_shape_mm[int(v["shape"])], int(v["local"]))
	for wk in range(4):
		_hide(_wheel_mm, i * 4 + wk)
		_hide(_rim_mm, i * 4 + wk)
	for k in range(2):
		_hide(_head_mm, i * 2 + k)
		_hide(_tail_mm, i * 2 + k)
		_hide(_brake_mm, i * 2 + k)
	for k in range(8):
		_hide(_extra_mm, i * 8 + k)
	for k in range(3):
		_hide(_trim_mm, i * 3 + k)
	_hide(_cargo_mm, i)
	_hide_vehicle_labels(i, v)


func _hide(mm: MultiMesh, index: int) -> void:
	mm.set_instance_transform(index, Transform3D(
		Basis().scaled(Vector3(HIDDEN, HIDDEN, HIDDEN)),
		Vector3(0.0, -1000.0, 0.0),
	))


# ---------- 行驶逻辑 ----------

func _next_intersection(v: Dictionary) -> Dictionary:
	var best: float = 1.0e9
	var cross: float = 0.0
	for line in SIGNAL_LINES:
		var d: float = (float(line) - float(v["p"])) * float(v["dir"])
		if d > 0.5 and d < best:
			best = d
			cross = float(line)
	return {"distance": best, "cross": cross}


func _begin_turn(v: Dictionary, cross: float, rng: RandomNumberGenerator) -> void:
	var old_axis: String = str(v["axis"])
	var old_road: float = float(v["road"])
	var old_dir: int = int(v["dir"])
	var old_off: float = _lane_offset(old_road, int(v["lane"]))
	var from: Vector3 = _pose(old_axis, old_road, old_dir, old_off, float(v["p"]))

	var new_axis: String = "x" if old_axis == "z" else "z"
	var new_dir: int = 1 if rng.randf() < 0.5 else -1
	var new_lane: int = _pick_lane(cross, rng)
	var new_off: float = _lane_offset(cross, new_lane)
	var old_w: float = Config.road_width(old_road)
	var new_p: float = old_road + float(new_dir) * (old_w * 0.5 + 6.0)
	var to: Vector3 = _pose(new_axis, cross, new_dir, new_off, new_p)

	# 二次贝塞尔：控制点取两条车道线的交点，转弯才是圆弧而不是斜切
	var corner: Vector3 = Vector3(from.x, 0.0, to.z) if old_axis == "z" else Vector3(to.x, 0.0, from.z)
	var length: float = from.distance_to(corner) + corner.distance_to(to)
	v["turn"] = {
		"t": 0.0,
		"dur": maxf(0.9, length / maxf(float(v["speed"]), 3.5)),
		"p0": from, "p1": corner, "p2": to,
		"axis": new_axis, "road": cross, "dir": new_dir, "lane": new_lane, "p": new_p,
	}
	v["rx"] = from.x
	v["rz"] = from.z
	v["ryaw"] = _yaw_of(old_axis, old_dir)


func _advance_turn(v: Dictionary, dt: float) -> void:
	var turn: Dictionary = v["turn"]
	turn["t"] = float(turn["t"]) + dt / float(turn["dur"])
	var t: float = clampf(float(turn["t"]), 0.0, 1.0)
	var p0: Vector3 = turn["p0"]
	var p1: Vector3 = turn["p1"]
	var p2: Vector3 = turn["p2"]
	var a: float = (1.0 - t) * (1.0 - t)
	var b: float = 2.0 * (1.0 - t) * t
	var c: float = t * t
	var pos: Vector3 = p0 * a + p1 * b + p2 * c
	var tangent: Vector3 = (p1 - p0) * (2.0 * (1.0 - t)) + (p2 - p1) * (2.0 * t)
	v["rx"] = pos.x
	v["rz"] = pos.z
	if tangent.length() > 0.001:
		# 车头跟随轨迹切线，方向不再突变
		v["ryaw"] = atan2(tangent.x, tangent.z)
	if t >= 1.0:
		v["axis"] = turn["axis"]
		v["road"] = turn["road"]
		v["dir"] = turn["dir"]
		v["lane"] = turn["lane"]
		v["p"] = turn["p"]
		v["turn"] = null
		v["speed"] = maxf(2.5, float(v["speed"]) * 0.75)


func _update_vehicles(dt: float) -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = int(_time * 1000.0) + 17
	var pose_data: Array[Dictionary] = []
	pose_data.resize(_allowed)
	var grid: Dictionary = {}
	for j in range(_allowed):
		var other: Dictionary = _vehicles[j]
		var pose: Vector3
		var yaw: float
		if other["turn"] != null:
			pose = Vector3(float(other["rx"]), 0.0, float(other["rz"]))
			yaw = float(other["ryaw"])
		else:
			pose = _pose(str(other["axis"]), float(other["road"]), int(other["dir"]),
				_lane_offset(float(other["road"]), int(other["lane"])), float(other["p"]))
			yaw = _yaw_of(str(other["axis"]), int(other["dir"]))
		pose_data[j] = {"pose": pose, "yaw": yaw}
		var cell: Vector2i = Vector2i(floori(pose.x / 12.0), floori(pose.z / 12.0))
		if not grid.has(cell):
			grid[cell] = []
		(grid[cell] as Array).append(j)
	for i in range(_vehicles.size()):
		if i >= _allowed:  # 夜间休眠车辆保留状态，不更新也不渲染
			continue
		var v: Dictionary = _vehicles[i]
		if v["turn"] != null:
			_advance_turn(v, dt)
			continue

		var target: float = float(v["target"])
		var nxt: Dictionary = _next_intersection(v)
		var dist: float = float(nxt["distance"])
		var cross: float = float(nxt["cross"])
		var box_half: float = Config.road_width(cross) * 0.5
		# 停止线在路口框外 STOP_LINE_OFFSET 处，再加半个车长
		var stop_dist: float = box_half + Config.STOP_LINE_OFFSET + float(v["size"].z) * 0.5 + 0.4
		var state: int = Config.signal_state(str(v["axis"]), _time)
		var braking: bool = false

		if state != 0:
			if dist > box_half and dist <= stop_dist:
				target = 0.0
				braking = true
			elif dist > stop_dist and dist < stop_dist + 14.0:
				target = minf(target, maxf(0.0, (dist - stop_dist) * 1.2))
				braking = true

		# 跟车：空间避让。任何落在本车「前方走廊」内的车都算前车（含正在转弯的车），
		# 不再只比对同车道编号 —— 旧实现会漏掉转弯车与邻车道加宽车，造成穿模。
		var half_w: float = float(v["size"].x) * 0.5
		var half_l: float = float(v["size"].z) * 0.5
		var my_off: float = _lane_offset(float(v["road"]), int(v["lane"]))
		var my_pose: Vector3 = _pose(str(v["axis"]), float(v["road"]), int(v["dir"]), my_off, float(v["p"]))
		var my_yaw: float = _yaw_of(str(v["axis"]), int(v["dir"]))
		var my_fwd: Vector3 = Vector3(sin(my_yaw), 0.0, cos(my_yaw))
		var my_right: Vector3 = Vector3(cos(my_yaw), 0.0, -sin(my_yaw))
		var base_cell: Vector2i = Vector2i(floori(my_pose.x / 12.0), floori(my_pose.z / 12.0))
		var axis: String = str(v["axis"])
		var direction: int = int(v["dir"])
		for step in range(5):
			for lane in [-1, 0, 1]:
				var cell: Vector2i = base_cell + (Vector2i(lane, step * direction) if axis == "z" else Vector2i(step * direction, lane))
				for j in grid.get(cell, []) as Array:
					if j == i:
						continue
					var other: Dictionary = _vehicles[j]
					var data: Dictionary = pose_data[j]
					var rel: Vector3 = (data["pose"] as Vector3) - my_pose
					var ahead: float = rel.dot(my_fwd)
					if ahead <= 0.0 or ahead > 34.0:
						continue
					var lateral: float = absf(rel.dot(my_right))
					var o_half_w: float = float(other["size"].x) * 0.5
					if lateral > half_w + o_half_w + 0.35:
						continue
					var o_fwd: Vector3 = Vector3(sin(float(data["yaw"])), 0.0, cos(float(data["yaw"])))
					if o_fwd.dot(my_fwd) < -0.3 and float(other["speed"]) > 1.0:
						continue
					var gap: float = ahead - half_l - float(other["size"].z) * 0.5
					var min_gap: float = 2.6
					if gap < min_gap + 8.0:
						target = minf(target, maxf(0.0, (gap - min_gap) * 1.4))
						if gap < min_gap + 2.0:
							braking = true

		v["brake"] = braking or float(v["speed"]) < 0.6
		v["speed"] = float(v["speed"]) + (target - float(v["speed"])) * minf(1.0, dt * 3.0)
		v["p"] = float(v["p"]) + float(v["speed"]) * float(v["dir"]) * dt

		# 步行街只直行通过，不允许车辆转入。
		if dist <= box_half and state == 0 and Config.is_traffic_road(cross) and rng.randf() < Config.TRAFFIC_TURN_PROB:
			_begin_turn(v, cross, rng)

		# 出城折返，保持路上车辆总数恒定
		if absf(float(v["p"])) > 236.0:
			v["p"] = signf(float(v["p"])) * 234.0
			v["dir"] = -int(v["dir"])
			v["speed"] = 1.5


func _apply_lamp_energy() -> void:
	if _head_mat != null:
		_head_mat.emission_energy_multiplier = 1.2 + _night_amount * 7.0
	if _tail_mat != null:
		_tail_mat.emission_energy_multiplier = 0.8 + _night_amount * 2.0
	if _brake_mat != null:
		_brake_mat.emission_energy_multiplier = 2.5 + _night_amount * 3.5


# ---------- 渲染 ----------

func _render() -> void:
	for i in range(_vehicles.size()):
		var v: Dictionary = _vehicles[i]
		var shape: int = int(v["shape"])
		var mm: MultiMesh = _shape_mm[shape]
		var local: int = int(v["local"])
		var spec: Dictionary = SHAPE_SPECS[SHAPES[shape]]
		if i >= _allowed:
			_hide(mm, local)
			for wk in range(4):
				_hide(_wheel_mm, i * 4 + wk)
				_hide(_rim_mm, i * 4 + wk)
			for k in range(2):
				_hide(_head_mm, i * 2 + k)
				_hide(_tail_mm, i * 2 + k)
				_hide(_brake_mm, i * 2 + k)
			for k in range(8):
				_hide(_extra_mm, i * 8 + k)
			for k in range(3):
				_hide(_trim_mm, i * 3 + k)
			_hide(_cargo_mm, i)
			_hide_vehicle_labels(i, v)
			continue

		var pose: Vector3
		var yaw: float
		if v["turn"] != null:
			pose = Vector3(float(v["rx"]), 0.0, float(v["rz"]))
			yaw = float(v["ryaw"])
		else:
			var off: float = _lane_offset(float(v["road"]), int(v["lane"]))
			pose = _pose(str(v["axis"]), float(v["road"]), int(v["dir"]), off, float(v["p"]))
			yaw = _yaw_of(str(v["axis"]), int(v["dir"]))
		var base: Vector3 = Vector3(pose.x, ROAD_TOP, pose.z)
		var forward: Vector3 = Vector3(sin(yaw), 0.0, cos(yaw))
		var right: Vector3 = Vector3(cos(yaw), 0.0, -sin(yaw))

		mm.set_instance_transform(local, Transform3D(Basis(Vector3.UP, yaw), base))
		mm.set_instance_color(local, v["paint"])

		# 车轮 + 轮毂
		var wheel: Dictionary = spec["wheel"]
		var wr: float = float(wheel["r"])
		var ww: float = float(wheel["w"])
		var wx: float = float(wheel["x"])
		for wk in range(4):
			var fs: float = 1.0 if wk < 2 else -1.0
			var ss: float = 1.0 if wk % 2 == 0 else -1.0
			var wz: float = float(wheel["zf"]) if fs > 0.0 else float(wheel["zr"])
			var wp: Vector3 = base + forward * wz + right * (wx * ss) + Vector3(0.0, wr, 0.0)
			_write(_wheel_mm, i * 4 + wk, wp, Vector3(ww, wr * 2.0, wr * 2.0), yaw)
			_write(_rim_mm, i * 4 + wk, wp, Vector3(ww * 1.05, wr * 1.1, wr * 1.1), yaw)

		# 前大灯 / 尾灯 / 刹车灯
		var lamp: Dictionary = spec["lamp"]
		var ly: float = float(lamp["y"])
		var lx: float = float(lamp["x"])
		var braking: bool = bool(v["brake"])
		for k in range(2):
			var side: float = -1.0 if k == 0 else 1.0
			var hp: Vector3 = base + forward * float(lamp["zf"]) + right * (lx * side) + Vector3(0.0, ly, 0.0)
			_write(_head_mm, i * 2 + k, hp, Vector3(0.30, 0.12, 0.05), yaw)
			var tp: Vector3 = base + forward * float(lamp["zr"]) + right * (lx * side) + Vector3(0.0, ly, 0.0)
			_write(_tail_mm, i * 2 + k, tp, Vector3(0.30, 0.11, 0.05), yaw)
			if braking:
				_write(_brake_mm, i * 2 + k, tp + forward * -0.012, Vector3(0.34, 0.14, 0.05), yaw)
			else:
				_hide(_brake_mm, i * 2 + k)

		# 保险杠 / 底盘（深色件）
		var lower: Array = spec["lower"]
		var front: Array = lower[lower.size() - 1]
		var rear: Array = lower[0]
		_write(_trim_mm, i * 3, base + forward * (float(front[0]) + 0.005) + Vector3(0.0, float(front[1]) + 0.06, 0.0),
			Vector3(float(front[3]) * 1.8, 0.10, 0.08), yaw)
		if spec.has("chassis"):
			var ch: Dictionary = spec["chassis"]
			var cz: float = (float(ch["z0"]) + float(ch["z1"])) * 0.5
			var cy: float = (float(ch["y0"]) + float(ch["y1"])) * 0.5
			_write(_trim_mm, i * 3 + 1, base + forward * cz + Vector3(0.0, cy, 0.0),
				Vector3(float(ch["hw"]) * 2.0, float(ch["y1"]) - float(ch["y0"]), float(ch["z1"]) - float(ch["z0"])), yaw)
			_hide(_trim_mm, i * 3 + 2)
		else:
			_write(_trim_mm, i * 3 + 1, base + forward * (float(rear[0]) - 0.005) + Vector3(0.0, float(rear[1]) + 0.06, 0.0),
				Vector3(float(rear[3]) * 1.8, 0.10, 0.08), yaw)
			_hide(_trim_mm, i * 3 + 2)

		# 货车货箱（颜色独立于驾驶室）
		if spec.has("cargo"):
			var cg: Dictionary = spec["cargo"]
			var gz: float = (float(cg["z0"]) + float(cg["z1"])) * 0.5
			var gy: float = (float(cg["y0"]) + float(cg["y1"])) * 0.5
			_write(_cargo_mm, i, base + forward * gz + Vector3(0.0, gy, 0.0),
				Vector3(float(cg["hw"]) * 2.0, float(cg["y1"]) - float(cg["y0"]), float(cg["z1"]) - float(cg["z0"])), yaw)
			_cargo_mm.set_instance_color(i, v["cargo_color"])
		else:
			_hide(_cargo_mm, i)

		# 出租车顶灯 / 警车警灯
		var kind: String = str(v["kind"])
		if kind == "taxi" and spec.has("cabin"):
			var roof_y: float = float(spec["cabin"]["yt"])
			var zc: float = (float(spec["cabin"]["zt0"]) + float(spec["cabin"]["zt1"])) * 0.5
			_write(_extra_mm, i * 8, base + forward * zc + Vector3(0.0, roof_y + 0.09, 0.0),
				Vector3(0.52, 0.18, 0.22), yaw)
			_extra_mm.set_instance_color(i * 8, Color(1.0, 0.86, 0.20, 1.0))
			_hide(_extra_mm, i * 8 + 1)
		elif kind == "police" and spec.has("cabin"):
			var roof_y2: float = float(spec["cabin"]["yt"])
			var zc2: float = (float(spec["cabin"]["zt0"]) + float(spec["cabin"]["zt1"])) * 0.5
			var ep: Vector3 = base + forward * zc2 + Vector3(0.0, roof_y2 + 0.07, 0.0)
			_write(_extra_mm, i * 8, ep + right * 0.28, Vector3(0.52, 0.12, 0.26), yaw)
			_extra_mm.set_instance_color(i * 8, Color(0.10, 0.30, 0.95, 1.0))
			_write(_extra_mm, i * 8 + 1, ep - right * 0.28, Vector3(0.52, 0.12, 0.26), yaw)
			_extra_mm.set_instance_color(i * 8 + 1, Color(0.92, 0.12, 0.10, 1.0))
		else:
			_hide(_extra_mm, i * 8)
			_hide(_extra_mm, i * 8 + 1)

		var mirror_y: float = 1.55
		var mirror_z: float = float(front[0]) - 0.9
		var mirror_x: float = float(front[3]) + 0.12
		var handle_y: float = 1.0
		if spec.has("cabin"):
			var cabin: Dictionary = spec["cabin"]
			mirror_y = float(cabin["yb"]) + 0.10
			mirror_z = float(cabin["zb1"]) - 0.20
			mirror_x = float(cabin["wb"]) + 0.14
			handle_y = float(cabin["yb"]) - 0.10
		for side in [-1.0, 1.0]:
			var detail_i: int = i * 8 + 2 + (0 if side < 0.0 else 1)
			var mp: Vector3 = base + forward * mirror_z + right * mirror_x * float(side) + Vector3(0.0, mirror_y, 0.0)
			_write(_extra_mm, detail_i, mp, Vector3(0.22, 0.12, 0.32), yaw)
			_extra_mm.set_instance_color(detail_i, (v["paint"] as Color).darkened(0.08))
			var hp: Vector3 = base + forward * (mirror_z - 0.85) + right * (mirror_x - 0.06) * float(side) + Vector3(0.0, handle_y, 0.0)
			_write(_extra_mm, i * 8 + 6 + (0 if side < 0.0 else 1), hp, Vector3(0.055, 0.055, 0.24), yaw)
			_extra_mm.set_instance_color(i * 8 + 6 + (0 if side < 0.0 else 1), Color(0.65, 0.68, 0.70, 1.0))
		var plate_y: float = maxf(0.40, float(front[1]) + 0.14)
		_write(_extra_mm, i * 8 + 4, base + forward * (float(front[0]) + 0.045) + Vector3(0.0, plate_y, 0.0),
			Vector3(0.42, 0.16, 0.04), yaw)
		_extra_mm.set_instance_color(i * 8 + 4, _plate_color(int(v["plate_type"])))
		_write(_extra_mm, i * 8 + 5, base + forward * (float(rear[0]) - 0.045) + Vector3(0.0, plate_y, 0.0),
			Vector3(0.42, 0.16, 0.04), yaw)
		_extra_mm.set_instance_color(i * 8 + 5, _plate_color(int(v["plate_type"])))
		_render_vehicle_labels(i, v, base, forward, yaw, front, rear, plate_y)


func _update_signals() -> void:
	for i in range(_signals.size()):
		var s: Dictionary = _signals[i]
		var pos: Vector3 = s["pos"]
		var yaw: float = float(s["yaw"])
		var forward: Vector3 = Vector3(sin(yaw), 0.0, cos(yaw))
		var state: int = Config.signal_state(str(s["axis"]), _time)
		var origin: Vector3 = Vector3(pos.x, 0.0, pos.z) + forward * 0.19
		var red_scale: float = 1.0 if state == 2 else HIDDEN
		var yellow_scale: float = 1.0 if state == 1 else HIDDEN
		var green_scale: float = 1.0 if state == 0 else HIDDEN
		_write(_red_mm, i, origin + Vector3(0.0, SIGNAL_HEAD_Y + SIGNAL_LAMP_GAP, 0.0), Vector3(red_scale, red_scale, red_scale), 0.0)
		_write(_yellow_mm, i, origin + Vector3(0.0, SIGNAL_HEAD_Y, 0.0), Vector3(yellow_scale, yellow_scale, yellow_scale), 0.0)
		_write(_green_mm, i, origin + Vector3(0.0, SIGNAL_HEAD_Y - SIGNAL_LAMP_GAP, 0.0), Vector3(green_scale, green_scale, green_scale), 0.0)


func _process(delta: float) -> void:
	if not _labels_ready:
		return
	var dt: float = minf(delta, MAX_DELTA)
	_time += dt
	_night_amount += (_night_target - _night_amount) * minf(1.0, dt * 2.5)
	var ratio: float = 1.0 - _night_amount * (1.0 - Config.TRAFFIC_NIGHT_RATIO)
	_allowed = clampi(int(round(float(Config.VEHICLE_COUNT) * ratio)), 0, Config.VEHICLE_COUNT)
	_apply_lamp_energy()
	_update_vehicles(dt)
	_render()
	_update_signals()

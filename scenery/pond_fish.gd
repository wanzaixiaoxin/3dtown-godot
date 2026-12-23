# ref: GF8 | 池塘鱼群：锦鲤 + 金鱼（程序化鱼体 + 着色器摆尾 + boids 群体游动）
# 引擎: Godot 4.7.2-stable
# 鱼体全部程序化（无外部模型）：椭圆截面放样成鱼身 + 尾鳍/背鳍/胸鳍 + 眼睛。
# 摆尾走顶点着色器（TIME + INSTANCE_CUSTOM 相位），每帧只更新 MultiMesh 的 transform。
# 游动用 boids：同群聚拢 + 对齐 + 全体分离 + 池壁/乌篷船回避。
extends Node3D

@onready var koi: MultiMeshInstance3D = $Koi
@onready var goldfish: MultiMeshInstance3D = $Goldfish

# 鱼体本地坐标：头在 +Z，尾在 -Z，单位长度约 1.1
const SEG: int = 10
const KOI_PROFILE: Array = [
	[0.50, 0.012, 0.014],
	[0.44, 0.055, 0.062],
	[0.32, 0.092, 0.105],
	[0.14, 0.112, 0.128],
	[-0.06, 0.108, 0.124],
	[-0.22, 0.082, 0.098],
	[-0.34, 0.045, 0.058],
	[-0.42, 0.016, 0.030],
]
const GOLDFISH_PROFILE: Array = [
	[0.40, 0.012, 0.014],
	[0.35, 0.060, 0.070],
	[0.24, 0.105, 0.125],
	[0.08, 0.128, 0.155],
	[-0.08, 0.120, 0.150],
	[-0.20, 0.085, 0.110],
	[-0.28, 0.040, 0.058],
	[-0.33, 0.016, 0.028],
]

# 锦鲤配色：白底红斑 / 红底白斑 / 金黄 / 墨底红斑
const KOI_COLORS: Array[Color] = [
	Color(0.96, 0.94, 0.90, 1.0),
	Color(0.90, 0.36, 0.12, 1.0),
	Color(0.93, 0.68, 0.22, 1.0),
	Color(0.13, 0.13, 0.15, 1.0),
	Color(0.95, 0.55, 0.18, 1.0),
]
const GOLDFISH_COLORS: Array[Color] = [
	Color(0.97, 0.50, 0.10, 1.0),
	Color(0.98, 0.72, 0.24, 1.0),
	Color(0.93, 0.36, 0.10, 1.0),
	Color(0.97, 0.88, 0.78, 1.0),
]

# boids 参数
const NEI_RADIUS: float = 2.4
const SEP_RADIUS: float = 0.55
const COHESION: float = 0.55
const ALIGN: float = 0.9
const SEP_GAIN: float = 3.2
const EDGE_GAIN: float = 7.0
# 鱼可游范围：比石圈内沿再收 0.7m
const EDGE_MARGIN: float = 0.75
# 乌篷船（scenery.gd 的 _build_boats 坐标），鱼要绕开
const BOATS: Array[Vector2] = [Vector2(-19.0, 18.0), Vector2(-11.5, 13.5)]
const BOAT_RADIUS: float = 1.65

var _fish: Array[Dictionary] = []
var _school_center: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _school_target: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _school_timer: Array[float] = [0.0, 0.0]
var _elapsed: float = 0.0
var _mm: Array[MultiMesh] = []
var _feed_point: Vector2 = Vector2.ZERO
var _feed_timer: float = 0.0
var feed_count: int = 0
var _pellet_mm: MultiMesh = null
const PELLET_COUNT: int = 20
const FEED_DURATION: float = 12.0


func _ready() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = Config.CITY_SEED + 5150
	var koi_mesh: ArrayMesh = _build_fish_mesh(KOI_PROFILE, 0.66, 0.17, 0.085, 0.22)
	var gold_mesh: ArrayMesh = _build_fish_mesh(GOLDFISH_PROFILE, 0.72, 0.25, 0.095, 0.18)
	koi.multimesh = _new_mm(koi_mesh, Config.POND_KOI_COUNT)
	goldfish.multimesh = _new_mm(gold_mesh, Config.POND_GOLDFISH_COUNT)
	koi.material_override = _fish_material(1.0, 0.075)
	goldfish.material_override = _fish_material(0.0, 0.095)
	_mm = [koi.multimesh, goldfish.multimesh]
	koi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	goldfish.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# 鱼在水面之下：离相机远时不必画
	koi.visibility_range_end = 90.0
	goldfish.visibility_range_end = 60.0

	var pond: Vector2 = Vector2(Config.POND_X, Config.POND_Z)
	for s in range(2):
		_school_center[s] = pond + Vector2(rng.randf_range(-2.5, 2.5), rng.randf_range(-2.5, 2.5))
		_school_target[s] = pond + Vector2(rng.randf_range(-3.0, 3.0), rng.randf_range(-3.0, 3.0))
		_school_timer[s] = rng.randf_range(4.0, 9.0)

	for i in range(Config.POND_KOI_COUNT):
		_fish.append(_spawn_fish(rng, 0, i))
	for i in range(Config.POND_GOLDFISH_COUNT):
		_fish.append(_spawn_fish(rng, 1, i))
	_init_static_instance_data()
	_setup_pellets()
	_sync_all()
	print("POND fish koi=", Config.POND_KOI_COUNT, " goldfish=", Config.POND_GOLDFISH_COUNT)


func _spawn_fish(rng: RandomNumberGenerator, school: int, index: int) -> Dictionary:
	var pond: Vector2 = Vector2(Config.POND_X, Config.POND_Z)
	var a: float = rng.randf() * TAU
	var r: float = sqrt(rng.randf()) * (Config.POND_R - 2.2)
	var p: Vector2 = pond + Vector2(cos(a), sin(a)) * r
	var dir: float = rng.randf() * TAU
	var koi_like: bool = school == 0
	var scale: float = rng.randf_range(0.36, 0.56) if koi_like else rng.randf_range(0.17, 0.25)
	var cruise: float = rng.randf_range(0.32, 0.55) if koi_like else rng.randf_range(0.22, 0.40)
	var depth: float = rng.randf_range(0.09, 0.16) if koi_like else rng.randf_range(0.14, 0.20)
	var palette: Array[Color] = KOI_COLORS if koi_like else GOLDFISH_COLORS
	var col: Color = palette[rng.randi_range(0, palette.size() - 1)]
	# 斑色：深色底配红斑，浅色/橙色底配白斑
	var patch_mode: float = 1.0 if (col.r + col.g + col.b) < 1.2 or col.r > 0.9 and col.g < 0.5 else 0.0
	return {
		"school": school,
		"index": index,
		"pos": p,
		"vel": Vector2(cos(dir), sin(dir)) * cruise,
		"yaw": dir,
		"scale": scale,
		"cruise": cruise,
		"depth": depth,
		"color": col,
		"seed": rng.randf(),
		"rate": rng.randf(),
		"patch": rng.randf(),
		"patch_mode": patch_mode,
	}


func _new_mm(mesh: Mesh, count: int) -> MultiMesh:
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = count
	return mm


# ---------------------------------------------------------------------------
# 程序化鱼体
# ---------------------------------------------------------------------------
func _build_fish_mesh(profile: Array, tail_len: float, tail_h: float,
		dorsal_h: float, pect_z: float) -> ArrayMesh:
	var g: Geo = Geo.new()
	var n: int = profile.size()
	# 鱼身：椭圆截面放样
	g.color = Color.WHITE
	for i in range(n - 1):
		var a: Array = profile[i]
		var b: Array = profile[i + 1]
		var za: float = float(a[0])
		var wa: float = float(a[1])
		var ha: float = float(a[2])
		var zb: float = float(b[0])
		var wb: float = float(b[1])
		var hb: float = float(b[2])
		var center: Vector3 = Vector3(0.0, 0.0, (za + zb) * 0.5)
		for s in range(SEG):
			var a0: float = TAU * float(s) / float(SEG)
			var a1: float = TAU * float(s + 1) / float(SEG)
			var p0: Vector3 = Vector3(cos(a0) * wa, sin(a0) * ha, za)
			var p1: Vector3 = Vector3(cos(a1) * wa, sin(a1) * ha, za)
			var p2: Vector3 = Vector3(cos(a1) * wb, sin(a1) * hb, zb)
			var p3: Vector3 = Vector3(cos(a0) * wb, sin(a0) * hb, zb)
			g.quad(p0, p1, p2, p3, Geo.outward(p0, p1, p2, p3, center))
	# 鳍：半透一点的浅色（乘实例色后仍是同色系）
	g.color = Color(1.0, 1.0, 1.0, 1.0)
	var tail_base: float = float(profile[n - 1][0])
	var tip: float = tail_base - tail_len
	# 尾鳍：上下两叶 + 中间缺刻
	g.tri(Vector3(0.0, 0.0, tail_base), Vector3(0.0, tail_h, tip),
		Vector3(0.0, 0.03, tail_base - tail_len * 0.58), Vector3.RIGHT)
	g.tri(Vector3(0.0, 0.0, tail_base), Vector3(0.0, -tail_h, tip),
		Vector3(0.0, -0.03, tail_base - tail_len * 0.58), Vector3.RIGHT)
	# 背鳍
	var d0: float = float(profile[3][0])
	var d1: float = float(profile[5][0])
	var h0: float = float(profile[3][2])
	var h1: float = float(profile[5][2])
	g.tri(Vector3(0.0, h0 * 0.92, d0), Vector3(0.0, h0 + dorsal_h, (d0 + d1) * 0.5),
		Vector3(0.0, h1 * 0.92, d1), Vector3.RIGHT)
	# 胸鳍（左右各一，向后外侧展开）
	var pz: float = pect_z
	var pw: float = _half_width_at(profile, pz)
	var ph: float = _half_height_at(profile, pz)
	for sx in [-1.0, 1.0]:
		var root: Vector3 = Vector3(sx * pw * 0.95, -ph * 0.25, pz)
		g.tri(root, root + Vector3(sx * 0.11, -0.045, -0.10),
			root + Vector3(sx * 0.02, -0.015, -0.11), Vector3.UP)
	# 眼睛：黑色小凸起（从上方俯视也能看到）
	g.color = Color(0.04, 0.04, 0.05, 1.0)
	var ez: float = float(profile[1][0]) - 0.02
	var ew: float = _half_width_at(profile, ez)
	for sx in [-1.0, 1.0]:
		g.ellipsoid(Vector3(sx * ew * 0.92, _half_height_at(profile, ez) * 0.35, ez),
			Vector3(0.026, 0.026, 0.030), 6, 4)
	return g.commit()


func _half_width_at(profile: Array, z: float) -> float:
	for i in range(profile.size() - 1):
		var a: Array = profile[i]
		var b: Array = profile[i + 1]
		var za: float = float(a[0])
		var zb: float = float(b[0])
		if z <= za and z >= zb:
			var t: float = (za - z) / maxf(za - zb, 0.0001)
			return lerpf(float(a[1]), float(b[1]), t)
	return float(profile[profile.size() - 1][1])


func _half_height_at(profile: Array, z: float) -> float:
	for i in range(profile.size() - 1):
		var a: Array = profile[i]
		var b: Array = profile[i + 1]
		var za: float = float(a[0])
		var zb: float = float(b[0])
		if z <= za and z >= zb:
			var t: float = (za - z) / maxf(za - zb, 0.0001)
			return lerpf(float(a[2]), float(b[2]), t)
	return float(profile[profile.size() - 1][2])


func _fish_material(patch_amount: float, wave_amp: float) -> ShaderMaterial:
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = preload("res://shaders/pond_fish.gdshader") as Shader
	mat.set_shader_parameter("patch_amount", patch_amount)
	mat.set_shader_parameter("wave_amp", wave_amp)
	return mat


# 颜色和 custom_data 在鱼生成后不变，只在初始化写一次，避免每帧重复上传
func _init_static_instance_data() -> void:
	for f in _fish:
		var school: int = int(f["school"])
		var idx: int = int(f["index"])
		_mm[school].set_instance_color(idx, f["color"] as Color)
		_mm[school].set_instance_custom_data(idx, Color(
			float(f["seed"]), float(f["rate"]), float(f["patch"]), float(f["patch_mode"])))


func _setup_pellets() -> void:
	var node := MultiMeshInstance3D.new()
	node.name = "FoodPellets"
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var sm := SphereMesh.new()
	sm.radius = 0.09
	sm.height = 0.07
	sm.radial_segments = 6
	sm.rings = 3
	_pellet_mm = MultiMesh.new()
	_pellet_mm.transform_format = MultiMesh.TRANSFORM_3D
	_pellet_mm.mesh = sm
	_pellet_mm.instance_count = PELLET_COUNT
	node.multimesh = _pellet_mm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.98, 0.80, 0.34, 1.0)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	node.material_override = mat
	add_child(node)
	_hide_pellets()


func _hide_pellets() -> void:
	if _pellet_mm == null:
		return
	var hidden := Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), Vector3(0, -500, 0))
	for i in range(PELLET_COUNT):
		_pellet_mm.set_instance_transform(i, hidden)


func is_feeding() -> bool:
	return _feed_timer > 0.0


func feed_point() -> Vector2:
	return _feed_point


# 在玩家附近池内撒食：鱼群目标点与转向力向食物点聚拢，水面出现会逐渐消失的颗粒
func feed_at(world_pos: Vector3) -> bool:
	var pond := Vector2(Config.POND_X, Config.POND_Z)
	var target := Vector2(world_pos.x, world_pos.z)
	var to_center: Vector2 = pond - target
	var max_r: float = Config.POND_R - 2.2
	if target.distance_to(pond) > max_r:
		var dir: Vector2 = (pond - target).normalized()
		if dir.length_squared() < 0.01:
			dir = Vector2.RIGHT
		target = pond + dir * max_r
	for b in BOATS:
		var away: Vector2 = target - b
		if away.length() < 2.4:
			target = b + away.normalized() * 2.4 if away.length() > 0.01 else pond
	_feed_point = target
	_feed_timer = FEED_DURATION
	feed_count += 1
	return true

# ---------------------------------------------------------------------------
# 游动
# ---------------------------------------------------------------------------
func _process(delta: float) -> void:
	var dt: float = minf(delta, 0.05)
	_elapsed += dt
	var pond: Vector2 = Vector2(Config.POND_X, Config.POND_Z)
	var limit: float = Config.POND_R - EDGE_MARGIN
	# 鱼群中心在池子里慢慢游走（投喂期间改为向食物点聚拢）
	if _feed_timer > 0.0:
		_feed_timer = maxf(0.0, _feed_timer - dt)
		for s in range(2):
			_school_target[s] = _school_target[s].lerp(_feed_point, minf(1.0, dt * 3.0))
	if _pellet_mm != null:
		if _feed_timer > 0.0:
			var life_ratio: float = clampf(_feed_timer / FEED_DURATION, 0.0, 1.0)
			for i in range(PELLET_COUNT):
				var ang: float = float(i) * 2.39996
				var rr: float = sqrt(float(i) / float(PELLET_COUNT)) * 1.6 * (0.65 + 0.35 * life_ratio)
				var px: float = _feed_point.x + cos(ang) * rr
				var pz: float = _feed_point.y + sin(ang) * rr
				var sc: float = (0.35 + 0.65 * life_ratio)
				_pellet_mm.set_instance_transform(i, Transform3D(
					Basis.from_scale(Vector3.ONE * sc),
					Vector3(px, Config.WATER_SURFACE_Y + 0.03 + sin(_elapsed * 4.0 + float(i)) * 0.01, pz)))
		elif _pellet_mm.get_instance_transform(0).origin.y > -100.0:
			_hide_pellets()
	for s in range(2):
		_school_timer[s] -= dt
		var to: Vector2 = _school_target[s] - _school_center[s]
		var d: float = to.length()
		if d > 0.05:
			_school_center[s] += to / d * minf(d, 0.55 * dt)
		if _school_timer[s] <= 0.0 or d < 0.3:
			_school_timer[s] = randf_range(5.0, 11.0)
			var a: float = randf() * TAU
			var r: float = sqrt(randf()) * (limit * 0.72)
			_school_target[s] = pond + Vector2(cos(a), sin(a)) * r

	var count: int = _fish.size()
	for i in range(count):
		var f: Dictionary = _fish[i]
		var p: Vector2 = f["pos"]
		var v: Vector2 = f["vel"]
		var school: int = int(f["school"])
		var acc: Vector2 = (_school_center[school] - p) * COHESION
		if _feed_timer > 0.0:
			var to_food: Vector2 = _feed_point - p
			var df: float = to_food.length()
			if df > 0.6 and df < 22.0:
				acc += to_food / df * minf(df, 5.0) * 1.6
		var align: Vector2 = Vector2.ZERO
		var align_n: int = 0
		for j in range(count):
			if j == i:
				continue
			var o: Dictionary = _fish[j]
			var d: Vector2 = p - (o["pos"] as Vector2)
			var l: float = d.length()
			if l < SEP_RADIUS:
				if l < 0.0001:
					d = Vector2(0.01, 0.01)
					l = d.length()
				acc += d / l * (SEP_RADIUS - l) * SEP_GAIN
			elif l < NEI_RADIUS and int(o["school"]) == school:
				align += o["vel"] as Vector2
				align_n += 1
		if align_n > 0:
			var want: Vector2 = (align / float(align_n)).normalized() * float(f["cruise"])
			acc += (want - v) * ALIGN
		# 池壁
		var rel: Vector2 = p - pond
		var r: float = rel.length()
		if r > limit:
			acc -= rel / r * (r - limit) * EDGE_GAIN
		# 乌篷船
		for b in BOATS:
			var db: Vector2 = p - b
			var lb: float = db.length()
			if lb < BOAT_RADIUS and lb > 0.0001:
				acc += db / lb * (BOAT_RADIUS - lb) * EDGE_GAIN
		v += acc * dt
		var sp: float = v.length()
		var cruise: float = float(f["cruise"])
		if sp < 0.0001:
			v = Vector2(1.0, 0.0) * cruise
			sp = cruise
		var max_sp: float = cruise * (2.2 if _feed_timer > 0.0 else 1.5)
		var target_sp: float = clampf(sp, cruise * 0.55, max_sp)
		v = v / sp * target_sp
		p += v * dt
		# 硬约束：无论如何不许游出池子
		rel = p - pond
		r = rel.length()
		var hard: float = Config.POND_R - 0.35
		if r > hard:
			p = pond + rel / r * hard
			var nrm: Vector2 = rel / r
			if v.dot(nrm) > 0.0:
				v -= nrm * v.dot(nrm) * 1.6
		f["pos"] = p
		f["vel"] = v
		f["yaw"] = lerp_angle(float(f["yaw"]), atan2(v.x, v.y), minf(1.0, dt * 6.0))
	_sync_all()


func _sync_all() -> void:
	for f in _fish:
		var school: int = int(f["school"])
		var idx: int = int(f["index"])
		var mm: MultiMesh = _mm[school]
		if mm == null:
			continue
		var s: float = float(f["scale"])
		var p: Vector2 = f["pos"]
		var y: float = Config.POND_BED_Y + float(f["depth"]) \
			+ sin(_elapsed * 0.7 + float(f["seed"]) * 20.0) * 0.018
		mm.set_instance_transform(idx, Transform3D(
			Basis(Vector3.UP, float(f["yaw"])) * Basis.from_scale(Vector3(s, s, s)),
			Vector3(p.x, y, p.y)))

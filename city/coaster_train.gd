# ref: GF7, GF10 | 过山车列车：沿闭合轨道按弧长运行的 5 节编组车厢（举手乘客、车灯、安全压杆、重力坡度调速与弯道侧倾）
# 每类部件一个 MultiMesh：车厢外壳 / 乘客躯干举手 / 乘客头部 / 车头灯，共 4 个 Draw Call。
extends Node3D

const CAR_COUNT: int = 5
const CAR_SPACING: float = 2.12
const WHEELBASE: float = 1.26
const MAX_SPEED: float = 18.5
const MIN_SPEED: float = 6.0
const CRUISE_SPEED: float = 11.6

const CAR_COLORS: Array[Color] = [
	Color(1.0, 0.76, 0.10, 1.0),
	Color(0.90, 0.14, 0.20, 1.0),
	Color(0.96, 0.24, 0.16, 1.0),
	Color(0.86, 0.12, 0.22, 1.0),
	Color(0.94, 0.18, 0.16, 1.0),
]
const SHIRT_COLORS: Array[Color] = [
	Color(0.28, 0.62, 0.95), Color(0.95, 0.78, 0.22), Color(0.28, 0.78, 0.52), Color(0.92, 0.36, 0.52),
	Color(0.56, 0.38, 0.88), Color(0.96, 0.56, 0.20), Color(0.34, 0.82, 0.86), Color(0.94, 0.94, 0.92),
]
const SKIN_COLORS: Array[Color] = [
	Color(0.94, 0.76, 0.60), Color(0.86, 0.64, 0.48), Color(0.96, 0.82, 0.68), Color(0.68, 0.46, 0.32),
]

var car_count: int = CAR_COUNT
var speed: float = 10.5
var track_length: float = 0.0

var _pts: PackedVector3Array = PackedVector3Array()
var _cum: PackedFloat32Array = PackedFloat32Array()
var _head_s: float = 6.0
var _time: float = 0.0

var _car_mm: MultiMesh = null
var _car_xforms: Array[Transform3D] = []
var _torso_mm: MultiMesh = null
var _head_mm: MultiMesh = null
var _lamp_mm: MultiMesh = null
var _mmis: Array[MultiMeshInstance3D] = []


func setup_coaster(track_pts: Array) -> void:
	if track_pts.size() < 8:
		return
	var n: int = track_pts.size()
	_pts = PackedVector3Array()
	_cum = PackedFloat32Array()
	_pts.resize(n + 1)
	_cum.resize(n + 1)
	var acc: float = 0.0
	for i in range(n):
		_pts[i] = track_pts[i] as Vector3
		_cum[i] = acc
		acc += (_pts[i] as Vector3).distance_to(track_pts[(i + 1) % n] as Vector3)
	_pts[n] = _pts[0]
	_cum[n] = acc
	track_length = acc
	_head_s = track_length * 0.05
	_build_meshes()
	_sync_transforms()
	visible = true


func _build_meshes() -> void:
	# 1) 车厢网格（外壳白顶点色吃实例色；座椅/底架/车轮深灰；压杆银灰）
	var car_g := Geo.new()
	car_g.color = Color(0.16, 0.17, 0.19, 1.0)
	car_g.box(Vector3(0, 0.20, 0), Vector3(1.20, 0.20, 1.84))
	car_g.box(Vector3(0, 0.20, 1.00), Vector3(0.16, 0.11, 0.26))
	for wx in [-0.66, 0.66]:
		for wz in [-0.60, 0.60]:
			car_g.box(Vector3(wx, 0.07, wz), Vector3(0.22, 0.24, 0.30))

	car_g.color = Color(1, 1, 1, 1)
	car_g.box(Vector3(0, 0.33, 0), Vector3(1.32, 0.10, 1.86))
	for sx in [-1.0, 1.0]:
		car_g.box(Vector3(sx * 0.62, 0.54, 0.0), Vector3(0.08, 0.40, 1.82))
	car_g.box(Vector3(0, 0.54, 0.88), Vector3(1.30, 0.40, 0.08))
	# 流线前鼻罩（前倾 18°）
	car_g.box_xform(Transform3D(Basis(Vector3.RIGHT, 0.30), Vector3(0, 0.55, -0.74)), Vector3(1.30, 0.32, 0.44))
	car_g.color = Color(0.96, 0.90, 0.62, 1.0)
	car_g.box(Vector3(0, 0.72, -0.86), Vector3(1.22, 0.05, 0.06))

	# 双排座位 + 黑色靠背 + 银灰安全压杆
	car_g.color = Color(0.20, 0.22, 0.26, 1.0)
	for sz in [0.16, -0.40]:
		car_g.box(Vector3(0, 0.44, sz), Vector3(1.08, 0.12, 0.44))
		car_g.box_xform(Transform3D(Basis(Vector3.RIGHT, -0.16), Vector3(0, 0.70, sz + 0.21)), Vector3(1.08, 0.48, 0.10))
	car_g.color = Color(0.82, 0.84, 0.88, 1.0)
	for sz in [0.16, -0.40]:
		car_g.box(Vector3(0, 0.76, sz - 0.10), Vector3(1.06, 0.055, 0.06))
		for sx in [-0.48, 0.48]:
			car_g.box(Vector3(sx, 0.62, sz - 0.06), Vector3(0.045, 0.26, 0.045))
	var car_mesh: ArrayMesh = car_g.commit()

	# 2) 乘客上躯干 + 高举双臂（白顶点色乘衣服实例色）
	var torso_g := Geo.new()
	torso_g.color = Color(1, 1, 1, 1)
	torso_g.box(Vector3(0, 0, 0), Vector3(0.36, 0.44, 0.23))
	for sx in [-1.0, 1.0]:
		torso_g.box_xform(Transform3D(Basis(Vector3(0, 0, 1), sx * -0.24), Vector3(sx * 0.26, 0.34, -0.02)), Vector3(0.10, 0.52, 0.10))
	var torso_mesh: ArrayMesh = torso_g.commit()

	# 3) 头部球
	var sm := SphereMesh.new()
	sm.radius = 0.13
	sm.height = 0.26
	sm.radial_segments = 12
	sm.rings = 6

	# 4) 车头灯方块
	var lamp_box := BoxMesh.new()
	lamp_box.size = Vector3(0.22, 0.14, 0.06)

	_car_mm = _make_mm("CoasterCars", car_mesh, _mat_vertex(false), CAR_COUNT, true)
	_torso_mm = _make_mm("CoasterTorsos", torso_mesh, _mat_vertex(false), CAR_COUNT * 4, true)
	_head_mm = _make_mm("CoasterHeads", sm, _mat_vertex(false), CAR_COUNT * 4, true)
	_lamp_mm = _make_mm("CoasterHeadlights", lamp_box, _mat_emissive_lamp(), CAR_COUNT * 2, true)

	for i in range(CAR_COUNT):
		_car_mm.set_instance_color(i, CAR_COLORS[i % CAR_COLORS.size()])
	for i in range(CAR_COUNT * 4):
		_torso_mm.set_instance_color(i, SHIRT_COLORS[(i * 3 + 1) % SHIRT_COLORS.size()])
		_head_mm.set_instance_color(i, SKIN_COLORS[(i * 5 + int(i / 4)) % SKIN_COLORS.size()])
	for i in range(CAR_COUNT * 2):
		_lamp_mm.set_instance_color(i, Color(1.0, 0.95, 0.78))


func _mat_vertex(_has: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.55
	m.metallic = 0.12
	return m


func _mat_emissive_lamp() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1.0, 0.95, 0.8, 1.0)
	m.emission_enabled = true
	m.emission = Color(1.0, 0.88, 0.55, 1.0)
	m.emission_energy_multiplier = 1.6
	m.roughness = 0.4
	return m


func _make_mm(nm: String, mesh: Mesh, mat: Material, count: int, use_col: bool) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = use_col
	mm.mesh = mesh
	mm.instance_count = count
	var mmi := MultiMeshInstance3D.new()
	mmi.name = nm
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.visibility_range_end = 165.0
	add_child(mmi)
	_mmis.append(mmi)
	return mm


func _pos_at_s(s: float) -> Vector3:
	if _cum.size() < 2 or track_length <= 0.0:
		return Vector3.ZERO
	var sw: float = fposmod(s, track_length)
	var lo: int = 0
	var hi: int = _cum.size() - 2
	while lo < hi:
		var mid: int = (lo + hi + 1) >> 1
		if float(_cum[mid]) <= sw:
			lo = mid
		else:
			hi = mid - 1
	var seg: float = maxf(float(_cum[lo + 1]) - float(_cum[lo]), 1e-5)
	var t: float = clampf((sw - float(_cum[lo])) / seg, 0.0, 1.0)
	return _pts[lo].lerp(_pts[lo + 1], t)


func car_transform(index: int) -> Transform3D:
	if index >= 0 and index < _car_xforms.size():
		return _car_xforms[index]
	return Transform3D.IDENTITY


func car_world_position(index: int) -> Vector3:
	var s: float = _head_s - float(index) * CAR_SPACING
	var pf: Vector3 = _pos_at_s(s + WHEELBASE * 0.5)
	var pb: Vector3 = _pos_at_s(s - WHEELBASE * 0.5)
	return (pf + pb) * 0.5 + Vector3(0.0, 0.06, 0.0)


func _physics_process(delta: float) -> void:
	if _car_mm == null:
		return
	_step_coaster(minf(delta, 0.05))


func _step_coaster(dt: float) -> void:
	_time += dt
	var pa: Vector3 = _pos_at_s(_head_s + 2.6)
	var pb: Vector3 = _pos_at_s(_head_s - 2.6)
	var slope: float = (pa.y - pb.y) / 5.2
	# 重力坡度阻力 + 链条巡航牵引：上坡减速、下坡加速、巡航不失速
	var accel: float = (CRUISE_SPEED - speed) * 1.35 - slope * 9.81 * 1.65
	speed = clampf(speed + accel * dt, MIN_SPEED, MAX_SPEED)
	_head_s = fposmod(_head_s + speed * dt, track_length)
	_sync_transforms()


func _sync_transforms() -> void:
	var t_norm: float = clampf(speed / MAX_SPEED, 0.2, 1.0)
	for i in range(CAR_COUNT):
		var s_i: float = _head_s - float(i) * CAR_SPACING
		var pf: Vector3 = _pos_at_s(s_i + WHEELBASE * 0.5)
		var pb: Vector3 = _pos_at_s(s_i - WHEELBASE * 0.5)
		var pos: Vector3 = (pf + pb) * 0.5 + Vector3(0.0, 0.06, 0.0)
		var dir: Vector3 = (pf - pb).normalized()
		var flat_dir: Vector3 = Vector3(dir.x, 0.0, dir.z).normalized()
		var dir_ahead: Vector3 = _pos_at_s(s_i + 3.0) - _pos_at_s(s_i - 3.0)
		dir_ahead = Vector3(dir_ahead.x, 0.0, dir_ahead.z).normalized()
		var turn_rate: float = 0.0
		if flat_dir.length() > 0.05 and dir_ahead.length() > 0.05:
			var a0: float = atan2(flat_dir.x, flat_dir.z)
			var a1: float = atan2(dir_ahead.x, dir_ahead.z)
			turn_rate = wrapf(a1 - a0, -PI, PI) / 6.0
		var roll: float = clampf(turn_rate * speed * 0.16, -0.30, 0.30)
		var basis: Basis = Transform3D().looking_at(dir, Vector3.UP).basis * Basis(Vector3(0, 0, 1), -roll)
		var xf_car := Transform3D(basis, pos)
		if _car_xforms.size() <= i:
			_car_xforms.resize(CAR_COUNT)
		_car_xforms[i] = xf_car
		_car_mm.set_instance_transform(i, xf_car)

		var vi: int = 0
		for row_z in [0.16, -0.40]:
			for seat_x in [-0.25, 0.25]:
				var rider: int = i * 4 + vi
				vi += 1
				var bob: float = sin(_time * 15.0 + float(rider) * 1.7) * 0.016 * t_norm
				var local_t: Vector3 = Vector3(seat_x, 0.76 + bob, row_z)
				_torso_mm.set_instance_transform(rider, Transform3D(basis, pos + basis * local_t))
				var local_h: Vector3 = Vector3(seat_x, 1.12 + bob, row_z - 0.01)
				_head_mm.set_instance_transform(rider, Transform3D(basis, pos + basis * local_h))
		for lamp_x in [-0.40, 0.40]:
			var lamp_local := Vector3(lamp_x, 0.43, -0.98)
			_lamp_mm.set_instance_transform(i * 2 + int(lamp_x > 0.0), Transform3D(basis, pos + basis * lamp_local))

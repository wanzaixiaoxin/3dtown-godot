# ref: GF7, GF10 | 摩天轮：轮盘持续绕 Z 轴旋转，16 个悬挂座舱绕轴公转同时保持重力水平不翻转
# Draw Call 控制：轮架 1 + 霓虹灯圈 1 + 座舱 MultiMesh 1 = 3 个 Draw Call。
extends Node3D

const CABIN_COUNT: int = 16
const ANGULAR_SPEED: float = TAU / 38.0 # 约 38 秒一圈的观光摩天轮转速

var radius: float = 13.0
var angle: float = 0.0
var rotation_speed: float = ANGULAR_SPEED

var _wheel_rot: Node3D = null
var _cabins_mm: MultiMesh = null
var _cabin_xforms: Array[Transform3D] = []


func setup_wheel(r: float) -> void:
	radius = r
	angle = 0.0
	_build_structure()
	_build_cabins()
	_step_ferris(0.0)


func _build_structure() -> void:
	_wheel_rot = Node3D.new()
	_wheel_rot.name = "WheelRot"
	add_child(_wheel_rot)

	var steel := Geo.new()
	steel.color = Color(0.74, 0.82, 0.80, 1.0)
	for depth in [-0.8, 0.8]:
		for i in range(48):
			var a0: float = TAU * float(i) / 48.0
			var a1: float = TAU * float(i + 1) / 48.0
			_rod_to(steel, Vector3(cos(a0) * radius, sin(a0) * radius, depth),
				Vector3(cos(a1) * radius, sin(a1) * radius, depth), 0.11)
	for i in range(CABIN_COUNT):
		var a: float = TAU * float(i) / float(CABIN_COUNT)
		var rim_pt := Vector3(cos(a) * radius, sin(a) * radius, 0.0)
		for depth in [-0.7, 0.7]:
			_rod_to(steel, Vector3(0, 0, depth), Vector3(rim_pt.x, rim_pt.y, depth), 0.075)
		# 每根轮辐挂臂连到前后外圈（增强立体桁架感）
		_rod_to(steel, Vector3(rim_pt.x, rim_pt.y, -0.8), Vector3(rim_pt.x, rim_pt.y, 0.8), 0.05)
		# 每根外圈之间交叉拉索
		var an: float = a + TAU / float(CABIN_COUNT)
		_rod_to(steel, Vector3(cos(a) * radius, sin(a) * radius, -0.8),
			Vector3(cos(an) * radius, sin(an) * radius, 0.8), 0.04)
	steel.color = Color(0.62, 0.68, 0.70, 1.0)
	steel.box(Vector3.ZERO, Vector3(1.4, 1.4, 1.8))
	steel.rod(Vector3.ZERO, Vector3.BACK, 0.85, 2.3, 14)

	var frame_mi := MeshInstance3D.new()
	frame_mi.name = "RimFrame"
	frame_mi.mesh = steel.commit()
	var smat := StandardMaterial3D.new()
	smat.vertex_color_use_as_albedo = true
	smat.roughness = 0.5
	smat.metallic = 0.35
	frame_mi.material_override = smat
	frame_mi.visibility_range_end = 165.0
	_wheel_rot.add_child(frame_mi)

	# 霓虹外圈灯带：无光照高饱和色，夜里自发光感清晰
	var glow := Geo.new()
	var palette: Array[Color] = [
		Color(1.0, 0.40, 0.26, 1.0), Color(1.0, 0.78, 0.30, 1.0), Color(0.28, 0.92, 0.68, 1.0),
		Color(0.42, 0.68, 1.0, 1.0), Color(1.0, 0.42, 0.78, 1.0),
	]
	for depth in [-0.92, 0.92]:
		for i in range(48):
			glow.color = palette[(i / 8) % palette.size()]
			var a0: float = TAU * float(i) / 48.0
			var a1: float = TAU * float(i + 1) / 48.0
			_rod_to(glow, Vector3(cos(a0) * radius, sin(a0) * radius, depth),
				Vector3(cos(a1) * radius, sin(a1) * radius, depth), 0.062)
		# 内圈细光环
		for i in range(32):
			glow.color = palette[(i / 4 + 1) % palette.size()]
			var b0: float = TAU * float(i) / 32.0
			var b1: float = TAU * float(i + 1) / 32.0
			_rod_to(glow, Vector3(cos(b0) * radius * 0.62, sin(b0) * radius * 0.62, depth * 0.5),
				Vector3(cos(b1) * radius * 0.62, sin(b1) * radius * 0.62, depth * 0.5), 0.045)
	var glow_mi := MeshInstance3D.new()
	glow_mi.name = "RimNeon"
	glow_mi.mesh = glow.commit()
	var gmat := StandardMaterial3D.new()
	gmat.vertex_color_use_as_albedo = true
	gmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow_mi.material_override = gmat
	glow_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	glow_mi.visibility_range_end = 165.0
	_wheel_rot.add_child(glow_mi)


func _rod_to(g: Geo, p0: Vector3, p1: Vector3, radius_rod: float) -> void:
	var d: Vector3 = p1 - p0
	if d.length() < 0.001:
		return
	g.rod((p0 + p1) * 0.5, d.normalized(), radius_rod, d.length(), 8)


func _build_cabins() -> void:
	# 单个座舱以「轮缘挂点 (0,0,0)」为原点向下悬挂：吊杆 + 顶棚 + 厢体 + 窗带 + 底裙
	var cg := Geo.new()
	cg.color = Color(0.28, 0.30, 0.34, 1.0)
	cg.box(Vector3(0, -0.62, 0), Vector3(0.11, 1.24, 0.11))
	cg.box(Vector3(0, -1.15, 0), Vector3(0.78, 0.09, 0.11))
	cg.color = Color(1, 1, 1, 1)
	cg.box(Vector3(0, -1.24, 0), Vector3(1.80, 0.16, 1.70))
	cg.box(Vector3(0, -2.02, 0), Vector3(1.62, 1.50, 1.52))
	cg.color = Color(0.16, 0.24, 0.34, 1.0)
	cg.box(Vector3(0, -1.80, 0), Vector3(1.65, 0.44, 1.55))
	cg.color = Color(0.24, 0.26, 0.30, 1.0)
	cg.box(Vector3(0, -2.72, 0), Vector3(1.66, 0.12, 1.56))

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = cg.commit()
	mm.instance_count = CABIN_COUNT
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Cabins"
	mmi.multimesh = mm
	var cmat := StandardMaterial3D.new()
	cmat.vertex_color_use_as_albedo = true
	cmat.roughness = 0.55
	mmi.material_override = cmat
	mmi.visibility_range_end = 165.0
	add_child(mmi)
	_cabins_mm = mm
	_cabin_xforms.resize(CABIN_COUNT)
	for i in range(CABIN_COUNT):
		_cabins_mm.set_instance_color(i, Color(0.88, 0.42, 0.38, 1.0) if i % 2 == 0 else Color(0.30, 0.70, 0.64, 1.0))


func _process(delta: float) -> void:
	_step_ferris(minf(delta, 0.05))


func _step_ferris(dt: float) -> void:
	angle = fposmod(angle + rotation_speed * dt, TAU)
	if _wheel_rot != null:
		_wheel_rot.transform.basis = Basis(Vector3(0, 0, 1), angle)
	for i in range(CABIN_COUNT):
		var a: float = TAU * float(i) / float(CABIN_COUNT) + angle
		var p := Vector3(cos(a) * radius, sin(a) * radius, 0.0)
		# 座舱只做平移跟随圆周，基向量保持正立（吊舱不随轮盘翻转）
		var xf := Transform3D(Basis.IDENTITY, p)
		_cabin_xforms[i] = xf
		if _cabins_mm != null:
			_cabins_mm.set_instance_transform(i, xf)


func cabin_transform(index: int) -> Transform3D:
	if index >= 0 and index < _cabin_xforms.size():
		return _cabin_xforms[index]
	return Transform3D.IDENTITY

# ref: GF1, GF7 | P2 全量移植冻结 GODOT_MAC_GDD.md 13
# ref: PF2, PF3 | 原型工程冻结快照 GODOT_MAC_GDD.md 7.1
# 520m 城域地面：7 纵 + 7 横路网、中央广场、4 面城墙与 4 处城门、步行街石板铺装
# 5 个 MeshInstance（Base/Roads/Plaza/Wall/StreetPaving），draw call 可控
# 引擎: Godot 4.7.2-stable
extends Node3D

@onready var base: MeshInstance3D = $Base
@onready var roads: MeshInstance3D = $Roads
@onready var plaza: MeshInstance3D = $Plaza
@onready var wall: MeshInstance3D = $Wall
@onready var street_paving: MeshInstance3D = $StreetPaving
@onready var markings: MeshInstance3D = $Markings
@onready var floor_body: StaticBody3D = $FloorBody
@onready var floor_shape: CollisionShape3D = $FloorBody/FloorShape

const GATE_HALF: float = 9.0

# 贴图平铺周期（世界米 / 一次重复）。UV 在网格里按世界坐标生成，材质 uv1_scale 恒为 1。
const GRASS_TILE: float = 5.0
const ROAD_TILE: float = 5.0
const PLAZA_TILE: float = 4.0
const WALL_TILE: float = 3.0
const PAVING_TILE: float = 3.0

func _ready() -> void:
	var half: float = Config.CITY_HALF
	var span: float = half * 2.0

	# 所有地面网格统一用「世界空间 UV（米 / tile）」，不再依赖 PlaneMesh/CylinderMesh
	# 自带的 0..1 UV —— 520m 地面、14m×180m 步行街铺装用归一化 UV 会被拉成条纹。
	base.mesh = _quad_world(span, span, GRASS_TILE)
	base.material_override = _mat(Color(0.84, 0.90, 0.80, 1.0), 1.0, "grass")
	# 单张 520m 大 quad 自建网格：绕序与 PlaneMesh 相反时会被背面剔除而整片消失，
	# 关掉剔除最稳妥（地面永远只从上方看，双面无额外开销）。
	(base.material_override as StandardMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED
	base.position.y = Config.GROUND_Y - 0.02

	roads.mesh = _merge_boxes(_road_boxes(span), ROAD_TILE)
	# 柏油路面：程序化沥青颗粒贴图。旧实现用石板 PBR，城市道路看起来像人行广场。
	roads.material_override = _asphalt_material()

	plaza.mesh = _disc_world(Config.PLAZA_RADIUS, PLAZA_TILE, 48)
	plaza.material_override = _mat(Color(0.95, 0.92, 0.88, 1.0), 0.98, "stone")
	(plaza.material_override as StandardMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED
	plaza.position.y = Config.PAVING_SURFACE_Y - 0.002

	wall.mesh = _merge_boxes(_wall_boxes(half), WALL_TILE)
	wall.material_override = _mat(Color(0.92, 0.93, 0.94, 1.0), 1.0, "brick")

	# 步行街廊道 x≈0：只保留铺装，不放任何路障；城门缺口也对齐这条廊道
	street_paving.mesh = _quad_world(Config.STREET_PAVING_HALF * 2.0, Config.STREET_LENGTH, PAVING_TILE)
	street_paving.material_override = _mat(Color(0.93, 0.90, 0.86, 1.0), 0.98, "stone")
	street_paving.position.y = Config.PAVING_SURFACE_Y

	# 车道标线：中心线 / 车道分隔线 / 边线 / 停止线 / 斑马线
	# 标线网格自带两个 surface 的材质（白 / 黄），不要再设 material_override。
	if markings != null:
		markings.mesh = _build_markings(span)

	for flat in [base, roads, plaza, street_paving, markings]:
		if flat != null:
			(flat as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# 地板碰撞：BoxShape3D 顶面与 GROUND_Y 对齐，玩家落在这里
	var floor_box: BoxShape3D = BoxShape3D.new()
	floor_box.size = Vector3(span, 2.0, span)
	floor_shape.shape = floor_box
	floor_body.position = Vector3(0.0, Config.GROUND_Y - 1.0, 0.0)

	_register_reserved(span)

func _road_boxes(span: float) -> Array[Transform3D]:
	var boxes: Array[Transform3D] = []
	for line in Config.ROAD_LINES:
		var width: float = Config.road_width(line)
		# 纵向道路
		boxes.append(Transform3D(
			Basis().scaled(Vector3(width, 0.04, span)),
			Vector3(line, Config.ROAD_SURFACE_Y, 0.0),
		))
		# 横向道路：比纵向低 4mm，避免十字路口两块共面沥青 z-fighting
		boxes.append(Transform3D(
			Basis().scaled(Vector3(span, 0.04, width)),
			Vector3(0.0, Config.ROAD_SURFACE_Y - 0.004, line),
		))
	return boxes

# 道路/广场/步行街注册为 reserved：任何实体不得压在路上
func _register_reserved(span: float) -> void:
	var road_y: float = Config.GROUND_Y
	var road_h: float = 1.0
	for line in Config.ROAD_LINES:
		var width: float = Config.road_width(line)
		Placement.register("road_v_%s" % str(line),
			AABB(Vector3(line - width * 0.5, road_y, -span * 0.5),
				Vector3(width, road_h, span)), true)
		Placement.register("road_h_%s" % str(line),
			AABB(Vector3(-span * 0.5, road_y, line - width * 0.5),
				Vector3(span, road_h, width)), true)
	Placement.register("plaza",
		AABB(Vector3(-Config.PLAZA_RADIUS, road_y, -Config.PLAZA_RADIUS),
			Vector3(Config.PLAZA_RADIUS * 2.0, road_h, Config.PLAZA_RADIUS * 2.0)), true)
	# 步行街廊道也保留，避免建筑/树侵占
	# 廊道只保留纯通行带 ±5.5m，避免与 x=±10.1 的店铺（占地宽约 6m）重叠
	var corridor_half: float = Config.STREET_HALF_WIDTH - 1.5
	Placement.register("street_corridor",
		AABB(Vector3(-corridor_half, road_y, -Config.STREET_LENGTH * 0.5),
			Vector3(corridor_half * 2.0, road_h, Config.STREET_LENGTH)), true)
	# 城墙段注册为占用（有实体高度，但不是道路）
	var seg: float = Config.CITY_HALF - GATE_HALF
	var off: float = (Config.CITY_HALF + GATE_HALF) * 0.5
	for z in [-Config.CITY_HALF, Config.CITY_HALF]:
		for side in [-1.0, 1.0]:
			Placement.register("wall_z_%s_%s" % [str(z), str(side)],
				AABB(Vector3(side * off - seg * 0.5, road_y, z - Config.WALL_THICKNESS),
					Vector3(seg, Config.WALL_HEIGHT, Config.WALL_THICKNESS * 2.0)))
	for x in [-Config.CITY_HALF, Config.CITY_HALF]:
		for side in [-1.0, 1.0]:
			Placement.register("wall_x_%s_%s" % [str(x), str(side)],
				AABB(Vector3(x - Config.WALL_THICKNESS, road_y, side * off - seg * 0.5),
					Vector3(Config.WALL_THICKNESS * 2.0, Config.WALL_HEIGHT, seg)))

func _wall_boxes(half: float) -> Array[Transform3D]:
	var boxes: Array[Transform3D] = []
	var height: float = Config.WALL_HEIGHT
	var thickness: float = Config.WALL_THICKNESS
	var seg: float = half - GATE_HALF
	var offset: float = (half + GATE_HALF) * 0.5

	# 南北两面墙，各留 x=0 的城门缺口
	for z in [-half, half]:
		for side in [-1.0, 1.0]:
			boxes.append(Transform3D(
				Basis().scaled(Vector3(seg, height, thickness)),
				Vector3(side * offset, height * 0.5, z),
			))
	# 东西两面墙，各留 z=0 的城门缺口
	for x in [-half, half]:
		for side in [-1.0, 1.0]:
			boxes.append(Transform3D(
				Basis().scaled(Vector3(thickness, height, seg)),
				Vector3(x, height * 0.5, side * offset),
			))
	# 缺口两侧门柱，强化 4 处城门的辨识度
	for z in [-half, half]:
		for side in [-1.0, 1.0]:
			boxes.append(Transform3D(
				Basis().scaled(Vector3(2.0, height * 1.3, 2.0)),
				Vector3(side * GATE_HALF, height * 0.65, z),
			))
	for x in [-half, half]:
		for side in [-1.0, 1.0]:
			boxes.append(Transform3D(
				Basis().scaled(Vector3(2.0, height * 1.3, 2.0)),
				Vector3(x, height * 0.65, side * GATE_HALF),
			))
	return boxes

func _mat(color: Color, roughness: float, set_name: String = "") -> StandardMaterial3D:
	var mat: StandardMaterial3D
	if set_name != "":
		mat = Assets.pbr_material(set_name, color, roughness).duplicate() as StandardMaterial3D
		# 不再设 uv1_scale：UV 已在网格里按世界坐标生成（米 / tile），
		# 旧实现靠 uv1_scale 放大 PlaneMesh 的 0..1 UV，长宽比悬殊时会被拉成条纹。
	else:
		mat = StandardMaterial3D.new()
		mat.albedo_color = color
		mat.roughness = roughness
	mat.metallic = 0.0
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if set_name == "stone":
		mat.normal_scale = 0.45
	# 这些是普通 MeshInstance3D（无 instance color），开 vertex_color_use_as_albedo
	# 只会引入无意义的顶点色相乘，去掉以免路面被乘暗。
	return mat

# ---------- 柏油路面 ----------
# 程序化沥青：细噪点 + 少量亮骨料 + 少量暗坑，另生成一张法线贴图。
# 工程里没有沥青贴图，用石板 PBR 会让城市道路看起来像人行广场。
func _asphalt_material() -> StandardMaterial3D:
	var size: int = 256
	var img: Image = Image.create(size, size, true, Image.FORMAT_RGB8)
	var nimg: Image = Image.create(size, size, true, Image.FORMAT_RGB8)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = Config.CITY_SEED + 77
	var h: PackedFloat32Array = PackedFloat32Array()
	h.resize(size * size)
	for y in range(size):
		for x in range(size):
			var n: float = rng.randf()
			var v: float = 0.185 + n * 0.075
			if n > 0.962:
				v += 0.17
			elif n < 0.05:
				v -= 0.06
			h[y * size + x] = v
	for y in range(size):
		for x in range(size):
			var v: float = h[y * size + x]
			img.set_pixel(x, y, Color(v, v, v * 1.03))
			var xl: int = (x - 1 + size) % size
			var xr: int = (x + 1) % size
			var yu: int = (y - 1 + size) % size
			var yd: int = (y + 1) % size
			var dx: float = (h[y * size + xr] - h[y * size + xl]) * 2.2
			var dy: float = (h[yd * size + x] - h[yu * size + x]) * 2.2
			var nrm: Vector3 = Vector3(-dx, -dy, 1.0).normalized()
			nimg.set_pixel(x, y, Color(nrm.x * 0.5 + 0.5, nrm.y * 0.5 + 0.5, nrm.z * 0.5 + 0.5))
	img.generate_mipmaps()
	nimg.generate_mipmaps()
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_texture = ImageTexture.create_from_image(img)
	mat.normal_enabled = true
	mat.normal_texture = ImageTexture.create_from_image(nimg)
	mat.normal_scale = 0.7
	mat.roughness = 0.92
	mat.metallic = 0.0
	return mat

# ---------- 车道标线 ----------
const COL_MARK_WHITE: Color = Color(0.93, 0.93, 0.90, 1.0)
const COL_MARK_YELLOW: Color = Color(0.93, 0.74, 0.18, 1.0)

func _marking_material(color: Color) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.62
	mat.metallic = 0.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat

func _build_markings(span: float) -> ArrayMesh:
	var white: Geo = Geo.new()
	var yellow: Geo = Geo.new()
	var half: float = span * 0.5
	for line in Config.ROAD_LINES:
		var width: float = Config.road_width(line)
		# x=0 是古镇步行街廊道：不画机动车标线
		if absf(line) > 0.01:
			_road_markings(white, yellow, line, width, true, half)
		# z=0 横贯全城，穿过中心广场：标线在广场处断开
		_road_markings(white, yellow, line, width, false, half)
	var mesh: ArrayMesh = ArrayMesh.new()
	for pair in [[white, COL_MARK_WHITE], [yellow, COL_MARK_YELLOW]]:
		var g: Geo = pair[0]
		if g.is_empty():
			continue
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, g.arrays())
		mesh.surface_set_material(mesh.get_surface_count() - 1, _marking_material(pair[1]))
	return mesh

# 一条道路的全部标线。vertical=true 表示道路沿 z 延伸、位于 x=line；
# u 为沿路方向坐标，v 为横向偏移（相对中线）。
func _road_markings(white: Geo, yellow: Geo, line: float, width: float, vertical: bool, half: float) -> void:
	var y: float = Config.MARK_Y
	var main: bool = width > 12.0
	# 右行制下「沿 +u 行驶」的右侧符号（Godot 右手系）：
	# 纵向路（沿 z）沿 +z 行驶时右侧是 -x → v 为负；横向路（沿 x）沿 +x 行驶时右侧是 +z → v 为正。
	var right_sign: float = -1.0 if vertical else 1.0
	# 车道线在停止线前断开，不能压到斑马线上
	var line_gap: float = Config.STOP_LINE_OFFSET + Config.STOP_LINE_W + 0.4

	# 与横向/纵向道路的交叉口缺口
	var gaps: Array = []
	for other in Config.ROAD_LINES:
		var ow: float = Config.road_width(other)
		gaps.append([other - ow * 0.5, other + ow * 0.5, other])
	if absf(line) < 0.01:
		# z=0 穿过中心广场：广场范围内不画线
		gaps.append([-Config.PLAZA_RADIUS - 1.5, Config.PLAZA_RADIUS + 1.5, 0.0])
	gaps.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))

	var cursor: float = -half
	for gap in gaps:
		var g0: float = float(gap[0])
		var g1: float = float(gap[1])
		var cross: float = float(gap[2])
		var is_plaza: bool = absf(line) < 0.01 and absf(cross) < 0.01
		var gap_len: float = 0.0 if is_plaza else line_gap
		if g0 - gap_len > cursor:
			_segment_lines(white, yellow, line, width, vertical, y, cursor, g0 - gap_len, main)
		# 斑马线 + 停止线
		if not is_plaza:
			_zebra(white, line, width, vertical, y, g0 - Config.ZEBRA_OFFSET - Config.ZEBRA_LEN,
				g0 - Config.ZEBRA_OFFSET)
			_zebra(white, line, width, vertical, y, g1 + Config.ZEBRA_OFFSET,
				g1 + Config.ZEBRA_OFFSET + Config.ZEBRA_LEN)
			if Config.is_traffic_road(line) and (Config.is_traffic_road(cross) or absf(cross) < 0.01):
				var stop_u0: float = g0 - Config.STOP_LINE_OFFSET - Config.STOP_LINE_W
				_mark(white, line, vertical, y, stop_u0, stop_u0 + Config.STOP_LINE_W,
					0.0, right_sign * (width * 0.5 - 0.5))
				var stop_u1: float = g1 + Config.STOP_LINE_OFFSET
				_mark(white, line, vertical, y, stop_u1, stop_u1 + Config.STOP_LINE_W,
					0.0, -right_sign * (width * 0.5 - 0.5))
		cursor = maxf(cursor, g1 + gap_len)
	if cursor < half:
		_segment_lines(white, yellow, line, width, vertical, y, cursor, half, main)

func _segment_lines(white: Geo, yellow: Geo, line: float, width: float, vertical: bool,
		y: float, u0: float, u1: float, main: bool) -> void:
	if u1 - u0 < 2.0:
		return
	var edge: float = width * 0.5 - 0.4
	# 边线（白色实线）
	_mark(white, line, vertical, y, u0, u1, -edge - Config.LINE_W, -edge)
	_mark(white, line, vertical, y, u0, u1, edge, edge + Config.LINE_W)
	if main:
		# 主干道：中心双黄实线 + 两侧白色虚线车道分隔
		_mark(yellow, line, vertical, y, u0, u1, -0.27, -0.13)
		_mark(yellow, line, vertical, y, u0, u1, 0.13, 0.27)
		_dashes(white, line, vertical, y, u0, u1, -Config.LANE_WIDTH - Config.LINE_W * 0.5,
			-Config.LANE_WIDTH + Config.LINE_W * 0.5)
		_dashes(white, line, vertical, y, u0, u1, Config.LANE_WIDTH - Config.LINE_W * 0.5,
			Config.LANE_WIDTH + Config.LINE_W * 0.5)
	else:
		# 次干道：中心单黄虚线
		_dashes(yellow, line, vertical, y, u0, u1, -Config.LINE_W * 0.5, Config.LINE_W * 0.5)

func _dashes(g: Geo, line: float, vertical: bool, y: float, u0: float, u1: float,
		v0: float, v1: float) -> void:
	var u: float = u0 + 1.0
	while u + Config.DASH_LEN <= u1 - 1.0:
		_mark(g, line, vertical, y, u, u + Config.DASH_LEN, v0, v1)
		u += Config.DASH_LEN + Config.DASH_GAP

# 斑马线：条纹沿行驶方向拉长，沿横向等距排列
func _zebra(g: Geo, line: float, width: float, vertical: bool, y: float, u0: float, u1: float) -> void:
	var v: float = -width * 0.5 + 0.5
	var limit: float = width * 0.5 - 0.5
	while v + Config.ZEBRA_STRIPE <= limit:
		_mark(g, line, vertical, y, u0, u1, v, v + Config.ZEBRA_STRIPE)
		v += Config.ZEBRA_STRIPE + Config.ZEBRA_GAP

func _mark(g: Geo, line: float, vertical: bool, y: float, u0: float, u1: float,
		v0: float, v1: float) -> void:
	var p0: Vector3
	var p1: Vector3
	var p2: Vector3
	var p3: Vector3
	if vertical:
		p0 = Vector3(line + v0, y, u0)
		p1 = Vector3(line + v1, y, u0)
		p2 = Vector3(line + v1, y, u1)
		p3 = Vector3(line + v0, y, u1)
	else:
		p0 = Vector3(u0, y, line + v0)
		p1 = Vector3(u1, y, line + v0)
		p2 = Vector3(u1, y, line + v1)
		p3 = Vector3(u0, y, line + v1)
	g.quad(p0, p1, p2, p3, Vector3.UP)

# 世界空间平面投影 UV：按面法线选两个轴，UV = 世界坐标 / tile（米）
func _world_uv(p: Vector3, n: Vector3, tile: float) -> Vector2:
	var ax: Vector3 = n.abs()
	if ax.y >= ax.x and ax.y >= ax.z:
		return Vector2(p.x, p.z) / tile
	if ax.x >= ax.z:
		return Vector2(p.z, p.y) / tile
	return Vector2(p.x, p.y) / tile

func _plane(width: float, depth: float) -> PlaneMesh:
	var mesh: PlaneMesh = PlaneMesh.new()
	mesh.size = Vector2(width, depth)
	return mesh

# 水平矩形（中心在原点），带世界空间 UV
func _quad_world(width: float, depth: float, tile: float) -> ArrayMesh:
	var hw: float = width * 0.5
	var hd: float = depth * 0.5
	var verts: PackedVector3Array = PackedVector3Array([
		Vector3(-hw, 0.0, -hd), Vector3(hw, 0.0, -hd),
		Vector3(hw, 0.0, hd), Vector3(-hw, 0.0, hd),
	])
	var uvs: PackedVector2Array = PackedVector2Array()
	for v in verts:
		uvs.append(_world_uv(v, Vector3.UP, tile))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
	arrays[Mesh.ARRAY_TANGENT] = PackedFloat32Array([1, 0, 0, 1, 1, 0, 0, 1, 1, 0, 0, 1, 1, 0, 0, 1])
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	# Godot 正面为逆时针：(v1-v0)×(v2-v0) 必须指向 +Y。
	# 旧顺序 [0,2,1,0,3,2] 的叉积指向 -Y，整片草地被背面剔除。
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

# 水平圆盘（中心在原点），带世界空间 UV
func _disc_world(radius: float, tile: float, segments: int) -> ArrayMesh:
	var verts: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var tangents: PackedFloat32Array = PackedFloat32Array()
	var uvs: PackedVector2Array = PackedVector2Array()
	var inds: PackedInt32Array = PackedInt32Array()
	verts.append(Vector3.ZERO)
	normals.append(Vector3.UP)
	tangents.append_array([1.0, 0.0, 0.0, 1.0])
	uvs.append(_world_uv(Vector3.ZERO, Vector3.UP, tile))
	for i in range(segments):
		var a: float = TAU * float(i) / float(segments)
		var p: Vector3 = Vector3(cos(a) * radius, 0.0, sin(a) * radius)
		verts.append(p)
		normals.append(Vector3.UP)
		tangents.append_array([1.0, 0.0, 0.0, 1.0])
		uvs.append(_world_uv(p, Vector3.UP, tile))
	for i in range(segments):
		var a0: int = 1 + i
		var a1: int = 1 + (i + 1) % segments
		inds.append_array([0, a1, a0])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TANGENT] = tangents
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = inds
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

func _merge_boxes(transforms: Array[Transform3D], tile: float = 4.0) -> ArrayMesh:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	var vertices: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var tangents: PackedFloat32Array = PackedFloat32Array()
	var uvs: PackedVector2Array = PackedVector2Array()
	var indices: PackedInt32Array = PackedInt32Array()

	var faces: Array = [
		[Vector3(-0.5, -0.5, -0.5), Vector3(-0.5, -0.5, 0.5), Vector3(-0.5, 0.5, 0.5), Vector3(-0.5, 0.5, -0.5), Vector3(-1, 0, 0)],
		[Vector3(0.5, -0.5, 0.5), Vector3(0.5, -0.5, -0.5), Vector3(0.5, 0.5, -0.5), Vector3(0.5, 0.5, 0.5), Vector3(1, 0, 0)],
		[Vector3(-0.5, -0.5, 0.5), Vector3(0.5, -0.5, 0.5), Vector3(0.5, 0.5, 0.5), Vector3(-0.5, 0.5, 0.5), Vector3(0, 0, 1)],
		[Vector3(0.5, -0.5, -0.5), Vector3(-0.5, -0.5, -0.5), Vector3(-0.5, 0.5, -0.5), Vector3(0.5, 0.5, -0.5), Vector3(0, 0, -1)],
		[Vector3(-0.5, 0.5, -0.5), Vector3(-0.5, 0.5, 0.5), Vector3(0.5, 0.5, 0.5), Vector3(0.5, 0.5, -0.5), Vector3(0, 1, 0)],
		[Vector3(-0.5, -0.5, 0.5), Vector3(-0.5, -0.5, -0.5), Vector3(0.5, -0.5, -0.5), Vector3(0.5, -0.5, 0.5), Vector3(0, -1, 0)],
	]

	for transform in transforms:
		for face in faces:
			var normal: Vector3 = (transform.basis * face[4]).normalized()
			# 必须给切线：材质开了法线贴图，缺 ARRAY_TANGENT 时法线扰动失效，
			# 路面会被渲染成全黑（旧版道路全黑的根因）。
			var tangent: Vector3 = normal.cross(Vector3.UP)
			if tangent.length() < 0.001:
				tangent = Vector3.RIGHT
			tangent = tangent.normalized()
			var start: int = vertices.size()
			for corner in range(4):
				var v: Vector3 = transform * face[corner]
				vertices.append(v)
				normals.append(normal)
				tangents.append_array([tangent.x, tangent.y, tangent.z, 1.0])
				# 世界空间 UV：旧实现完全没有 ARRAY_TEX_UV，贴图被采成单像素并拉成条纹。
				uvs.append(_world_uv(v, normal, tile))
			# Godot 正面为顺时针：(p1-p0)×(p2-p0) 与外法线反向时才是正面，
			# 所以索引取 [0,2,1] / [0,3,2]。旧顺序会让顶面被剔除、只看到盒底内侧。
			indices.append_array([start, start + 2, start + 1, start, start + 3, start + 2])

	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TANGENT] = tangents
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

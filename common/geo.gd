# ref: GF5 | 几何拼装工具：自动修正绕序的 quad / box，合并为 ArrayMesh
# 引擎: Godot 4.7.2-stable
# 用途：车体放样、楼体立面、路面标线等「程序化拼网格」场景统一走这里，
#       避免每处手写索引时把绕序弄反（Godot 正面为逆时针，绕序反了整片被背面剔除）。
class_name Geo
extends RefCounted

var verts: PackedVector3Array = PackedVector3Array()
var normals: PackedVector3Array = PackedVector3Array()
var uvs: PackedVector2Array = PackedVector2Array()
var colors: PackedColorArray = PackedColorArray()
var inds: PackedInt32Array = PackedInt32Array()

# 之后添加的所有顶点都带这个颜色（材质开 vertex_color_use_as_albedo 时生效）
var color: Color = Color.WHITE


func is_empty() -> bool:
	return verts.is_empty()


func vertex_count() -> int:
	return verts.size()


# 四边形：n 为期望的外法线，绕序自动修正。
# Godot 正面为顺时针：三角形 (p0,p1,p2) 的 (p1-p0)×(p2-p0) 与外法线反向时才是正面。
# （经 tools/dbg_geo.tscn 实测：约定写反时盒子从内部能看到四壁，从外部反而被剔除。）
func quad(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, n: Vector3,
		uv0: Vector2 = Vector2.ZERO, uv1: Vector2 = Vector2.ZERO,
		uv2: Vector2 = Vector2.ZERO, uv3: Vector2 = Vector2.ZERO) -> void:
	var cross: Vector3 = (p1 - p0).cross(p2 - p0)
	var base: int = verts.size()
	if cross.dot(n) <= 0.0:
		verts.append_array([p0, p1, p2, p3])
		uvs.append_array([uv0, uv1, uv2, uv3])
	else:
		verts.append_array([p0, p3, p2, p1])
		uvs.append_array([uv0, uv3, uv2, uv1])
	for _i in range(4):
		normals.append(n)
		colors.append(color)
	inds.append_array([base, base + 1, base + 2, base, base + 2, base + 3])


# 三角形：n 为期望外法线，绕序自动修正（约定同 quad）。
func tri(p0: Vector3, p1: Vector3, p2: Vector3, n: Vector3) -> void:
	var cross: Vector3 = (p1 - p0).cross(p2 - p0)
	var base: int = verts.size()
	if cross.dot(n) <= 0.0:
		verts.append_array([p0, p1, p2])
	else:
		verts.append_array([p0, p2, p1])
	for _i in range(3):
		normals.append(n)
		uvs.append(Vector2.ZERO)
		colors.append(color)
	inds.append_array([base, base + 1, base + 2])


# 朝外法线：按「面中心 - 物体中心」定向，用于放样体的侧面。
static func outward(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, center: Vector3) -> Vector3:
	var n: Vector3 = (p1 - p0).cross(p2 - p0)
	if n.length() < 0.000001:
		return Vector3.UP
	n = n.normalized()
	var face_center: Vector3 = (p0 + p1 + p2 + p3) * 0.25
	if n.dot(face_center - center) < 0.0:
		n = -n
	return n


# 轴对齐长方体：center 为中心，size 为全尺寸。tile > 0 时按世界坐标生成米制 UV。
func box(center: Vector3, size: Vector3, tile: float = 0.0, top_tile: float = -1.0) -> void:
	var hx: float = size.x * 0.5
	var hy: float = size.y * 0.5
	var hz: float = size.z * 0.5
	var c: Vector3 = center
	var p000: Vector3 = c + Vector3(-hx, -hy, -hz)
	var p100: Vector3 = c + Vector3(hx, -hy, -hz)
	var p010: Vector3 = c + Vector3(-hx, hy, -hz)
	var p110: Vector3 = c + Vector3(hx, hy, -hz)
	var p001: Vector3 = c + Vector3(-hx, -hy, hz)
	var p101: Vector3 = c + Vector3(hx, -hy, hz)
	var p011: Vector3 = c + Vector3(-hx, hy, hz)
	var p111: Vector3 = c + Vector3(hx, hy, hz)

	var tt: float = tile
	var top: float = top_tile if top_tile > 0.0 else tile
	_face(p100, p101, p111, p110, Vector3.RIGHT, tt)
	_face(p001, p000, p010, p011, Vector3.LEFT, tt)
	_face(p001, p101, p111, p011, Vector3.BACK, tt)
	_face(p100, p000, p010, p110, Vector3.FORWARD, tt)
	_face(p011, p111, p110, p010, Vector3.UP, top)
	_face(p000, p100, p101, p001, Vector3.DOWN, tt)


# 变换后的长方体：xform 作用于单位盒，size 为变换前尺寸。
func box_xform(xform: Transform3D, size: Vector3, tile: float = 0.0) -> void:
	var hx: float = size.x * 0.5
	var hy: float = size.y * 0.5
	var hz: float = size.z * 0.5
	var corners: Array[Vector3] = []
	for sy in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			for sx in [-1.0, 1.0]:
				corners.append(xform * Vector3(sx * hx, sy * hy, sz * hz))
	# corners 索引：sy(0,1) sz(0,1) sx(0,1)
	_face(corners[1], corners[3], corners[7], corners[5], (xform.basis * Vector3.RIGHT).normalized(), tile)
	_face(corners[2], corners[0], corners[4], corners[6], (xform.basis * Vector3.LEFT).normalized(), tile)
	_face(corners[2], corners[3], corners[7], corners[6], (xform.basis * Vector3.BACK).normalized(), tile)
	_face(corners[1], corners[0], corners[4], corners[5], (xform.basis * Vector3.FORWARD).normalized(), tile)
	_face(corners[6], corners[7], corners[5], corners[4], (xform.basis * Vector3.UP).normalized(), tile)
	_face(corners[0], corners[1], corners[3], corners[2], (xform.basis * Vector3.DOWN).normalized(), tile)


func _face(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, n: Vector3, tile: float) -> void:
	if tile <= 0.0:
		quad(p0, p1, p2, p3, n)
		return
	quad(p0, p1, p2, p3, n, _uv(p0, n, tile), _uv(p1, n, tile), _uv(p2, n, tile), _uv(p3, n, tile))


static func _uv(p: Vector3, n: Vector3, tile: float) -> Vector2:
	var ax: Vector3 = n.abs()
	if ax.y >= ax.x and ax.y >= ax.z:
		return Vector2(p.x, p.z) / tile
	if ax.x >= ax.z:
		return Vector2(p.z, p.y) / tile
	return Vector2(p.x, p.y) / tile


# 放样：stations 为 [z, y_bot, y_top, half_w]，从后（-z）到前（+z）。平直着色，两端封口。
# center 只用于判定各面法线朝外，取物体内部一点即可。
func loft(stations: Array, center: Vector3 = Vector3(0.0, 0.6, 0.0)) -> void:
	for i in range(stations.size() - 1):
		var a: Array = stations[i]
		var b: Array = stations[i + 1]
		var za: float = float(a[0])
		var zb: float = float(b[0])
		var ab: float = float(a[1])
		var at: float = float(a[2])
		var bb: float = float(b[1])
		var bt: float = float(b[2])
		var aw: float = float(a[3])
		var bw: float = float(b[3])
		# 顶面
		quad(Vector3(-aw, at, za), Vector3(aw, at, za), Vector3(bw, bt, zb), Vector3(-bw, bt, zb),
			outward(Vector3(-aw, at, za), Vector3(aw, at, za), Vector3(bw, bt, zb), Vector3(-bw, bt, zb), center))
		# 底面
		quad(Vector3(-aw, ab, za), Vector3(aw, ab, za), Vector3(bw, bb, zb), Vector3(-bw, bb, zb),
			outward(Vector3(-aw, ab, za), Vector3(aw, ab, za), Vector3(bw, bb, zb), Vector3(-bw, bb, zb), center))
		# 左右侧面
		quad(Vector3(aw, ab, za), Vector3(aw, at, za), Vector3(bw, bt, zb), Vector3(bw, bb, zb),
			outward(Vector3(aw, ab, za), Vector3(aw, at, za), Vector3(bw, bt, zb), Vector3(bw, bb, zb), center))
		quad(Vector3(-aw, ab, za), Vector3(-aw, at, za), Vector3(-bw, bt, zb), Vector3(-bw, bb, zb),
			outward(Vector3(-aw, ab, za), Vector3(-aw, at, za), Vector3(-bw, bt, zb), Vector3(-bw, bb, zb), center))
	# 前后封口
	var first: Array = stations[0]
	var last: Array = stations[stations.size() - 1]
	var fz: float = float(first[0])
	var lz: float = float(last[0])
	quad(Vector3(-float(first[3]), float(first[1]), fz), Vector3(float(first[3]), float(first[1]), fz),
		Vector3(float(first[3]), float(first[2]), fz), Vector3(-float(first[3]), float(first[2]), fz), Vector3.FORWARD)
	quad(Vector3(-float(last[3]), float(last[1]), lz), Vector3(float(last[3]), float(last[1]), lz),
		Vector3(float(last[3]), float(last[2]), lz), Vector3(-float(last[3]), float(last[2]), lz), Vector3.BACK)


# 旋转体：profile 为 [半径, 高度] 序列（自下而上），绕 Y 轴旋转 seg 段。
# 侧面法线按相邻截面斜率求，绕序由 quad/tri 自动修正。用于酒坛/瓷瓶/茶壶/碗等。
func lathe(profile: Array, center: Vector3, seg: int = 12, cap_top: bool = true, cap_bottom: bool = false) -> void:
	var n: int = profile.size()
	if n < 2:
		return
	for i in range(n - 1):
		var r0: float = float(profile[i][0])
		var y0: float = float(profile[i][1])
		var r1: float = float(profile[i + 1][0])
		var y1: float = float(profile[i + 1][1])
		var dr: float = r1 - r0
		var dy: float = y1 - y0
		var slope: Vector2 = Vector2(dy, -dr).normalized()  # 截面法线（径向, 竖向）
		for s in range(seg):
			var a0: float = TAU * float(s) / float(seg)
			var a1: float = TAU * float(s + 1) / float(seg)
			var d0: Vector3 = Vector3(cos(a0), 0.0, sin(a0))
			var d1: Vector3 = Vector3(cos(a1), 0.0, sin(a1))
			var am: float = (a0 + a1) * 0.5
			var nrm: Vector3 = Vector3(cos(am) * slope.x, slope.y, sin(am) * slope.x).normalized()
			var p0: Vector3 = center + d0 * r0 + Vector3(0.0, y0, 0.0)
			var p1: Vector3 = center + d1 * r0 + Vector3(0.0, y0, 0.0)
			var p2: Vector3 = center + d1 * r1 + Vector3(0.0, y1, 0.0)
			var p3: Vector3 = center + d0 * r1 + Vector3(0.0, y1, 0.0)
			if r0 < 0.0001:
				tri(p0, p2, p3, nrm)
			elif r1 < 0.0001:
				tri(p0, p1, p2, nrm)
			else:
				quad(p0, p1, p2, p3, nrm)
	if cap_top and float(profile[n - 1][0]) > 0.0001:
		_disc(center + Vector3(0.0, float(profile[n - 1][1]), 0.0), float(profile[n - 1][0]), seg, Vector3.UP)
	if cap_bottom and float(profile[0][0]) > 0.0001:
		_disc(center + Vector3(0.0, float(profile[0][1]), 0.0), float(profile[0][0]), seg, Vector3.DOWN)


func _disc(center: Vector3, radius: float, seg: int, n: Vector3) -> void:
	for s in range(seg):
		var a0: float = TAU * float(s) / float(seg)
		var a1: float = TAU * float(s + 1) / float(seg)
		tri(center,
			center + Vector3(cos(a0), 0.0, sin(a0)) * radius,
			center + Vector3(cos(a1), 0.0, sin(a1)) * radius, n)


# 竖直圆柱（上下封口）。radius_top / radius_bottom 可不同。
func cylinder(center: Vector3, radius_bottom: float, radius_top: float, height: float,
		seg: int = 12, xform: Transform3D = Transform3D.IDENTITY) -> void:
	var half: float = height * 0.5
	lathe([[radius_bottom, -half], [radius_top, half]], center, seg, true, true)


# 任意朝向的圆柱：axis 为轴向单位向量，center 为中心。
func rod(center: Vector3, axis: Vector3, radius: float, length: float, seg: int = 8) -> void:
	var up: Vector3 = axis.normalized()
	var ref: Vector3 = Vector3.RIGHT if absf(up.x) < 0.9 else Vector3.FORWARD
	var side: Vector3 = up.cross(ref).normalized()
	var fwd: Vector3 = side.cross(up).normalized()
	var half: float = length * 0.5
	for s in range(seg):
		var a0: float = TAU * float(s) / float(seg)
		var a1: float = TAU * float(s + 1) / float(seg)
		var d0: Vector3 = side * cos(a0) + fwd * sin(a0)
		var d1: Vector3 = side * cos(a1) + fwd * sin(a1)
		var am: float = (a0 + a1) * 0.5
		var nrm: Vector3 = (side * cos(am) + fwd * sin(am)).normalized()
		quad(center - up * half + d0 * radius, center - up * half + d1 * radius,
			center + up * half + d1 * radius, center + up * half + d0 * radius, nrm)
		tri(center + up * half, center + up * half + d0 * radius, center + up * half + d1 * radius, up)
		tri(center - up * half, center - up * half + d0 * radius, center - up * half + d1 * radius, -up)


# 椭球：size 为三轴全尺寸，seg / rings 控制面数。
func ellipsoid(center: Vector3, size: Vector3, seg: int = 12, rings: int = 8) -> void:
	var rx: float = size.x * 0.5
	var ry: float = size.y * 0.5
	var rz: float = size.z * 0.5
	for i in range(rings):
		var t0: float = PI * float(i) / float(rings)
		var t1: float = PI * float(i + 1) / float(rings)
		var y0: float = -cos(t0)
		var y1: float = -cos(t1)
		var r0: float = sin(t0)
		var r1: float = sin(t1)
		for s in range(seg):
			var a0: float = TAU * float(s) / float(seg)
			var a1: float = TAU * float(s + 1) / float(seg)
			var p0: Vector3 = center + Vector3(cos(a0) * r0 * rx, y0 * ry, sin(a0) * r0 * rz)
			var p1: Vector3 = center + Vector3(cos(a1) * r0 * rx, y0 * ry, sin(a1) * r0 * rz)
			var p2: Vector3 = center + Vector3(cos(a1) * r1 * rx, y1 * ry, sin(a1) * r1 * rz)
			var p3: Vector3 = center + Vector3(cos(a0) * r1 * rx, y1 * ry, sin(a0) * r1 * rz)
			var am: float = (a0 + a1) * 0.5
			var tm: float = (t0 + t1) * 0.5
			var nrm: Vector3 = Vector3(cos(am) * sin(tm) / maxf(rx, 0.001),
				-cos(tm) / maxf(ry, 0.001), sin(am) * sin(tm) / maxf(rz, 0.001)).normalized()
			if r0 < 0.0001:
				tri(p0, p2, p3, nrm)
			elif r1 < 0.0001:
				tri(p0, p1, p2, nrm)
			else:
				quad(p0, p1, p2, p3, nrm)


func append_geo(other: Geo) -> void:
	var base: int = verts.size()
	verts.append_array(other.verts)
	normals.append_array(other.normals)
	uvs.append_array(other.uvs)
	colors.append_array(other.colors)
	for idx in other.inds:
		inds.append(base + int(idx))


func arrays() -> Array:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = inds
	return arrays


func commit() -> ArrayMesh:
	var mesh: ArrayMesh = ArrayMesh.new()
	if verts.is_empty():
		return mesh
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays())
	return mesh


# 把已有 Mesh 烘焙进本几何体（用于把 PrimitiveMesh 旋转后合并）。
func append_mesh(mesh: Mesh, xform: Transform3D, surface: int = 0) -> void:
	var arrays: Array = mesh.surface_get_arrays(surface)
	var src_verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var src_normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var src_uvs: PackedVector2Array = PackedVector2Array()
	if typeof(arrays[Mesh.ARRAY_TEX_UV]) == TYPE_PACKED_VECTOR2_ARRAY:
		src_uvs = arrays[Mesh.ARRAY_TEX_UV]
	var src_inds: PackedInt32Array = PackedInt32Array()
	if typeof(arrays[Mesh.ARRAY_INDEX]) == TYPE_PACKED_INT32_ARRAY:
		src_inds = arrays[Mesh.ARRAY_INDEX]
	var base: int = verts.size()
	var nb: Basis = xform.basis.inverse().transposed()
	for i in range(src_verts.size()):
		verts.append(xform * src_verts[i])
		normals.append((nb * src_normals[i]).normalized())
		uvs.append(src_uvs[i] if i < src_uvs.size() else Vector2.ZERO)
		colors.append(color)
	if src_inds.is_empty():
		for i in range(src_verts.size()):
			inds.append(base + i)
	else:
		for i in range(src_inds.size()):
			inds.append(base + src_inds[i])

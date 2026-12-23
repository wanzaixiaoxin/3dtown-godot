# ref: GF7, GF10 | GLB 模型网格表面合并烘焙（降 Draw Call，保留贴图与原配色）
# 非发光、不透明表面把 albedo_color 线性值烘入顶点色，桶材质保留原 albedo/normal/roughness 贴图，
# 设 albedo_color=白、vertex_color_use_as_albedo=true、is_srgb=false，与原「贴图 × 颜色」逐像素一致。
class_name ModelBaker
extends RefCounted

static var _merged_surf_cache: Dictionary = {}
static var _static_bake_cache: Dictionary = {}
static var _bucket_mats: Dictionary = {}


static func optimize(node: Node, cache_key: String = "") -> void:
	if node is Node3D and not _has_skeleton_node(node) and _has_static_meshes(node):
		_merge_static_model(node as Node3D, cache_key)
		return
	_walk_skinned_mi(node, cache_key)


static func _has_skeleton_node(n: Node) -> bool:
	if n is Skeleton3D:
		return true
	for c in n.get_children():
		if _has_skeleton_node(c):
			return true
	return false


static func _has_static_meshes(n: Node) -> bool:
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		return true
	for c in n.get_children():
		if _has_static_meshes(c):
			return true
	return false


static func _walk_skinned_mi(n: Node, cache_key: String) -> void:
	if n is MeshInstance3D:
		_optimize_mi_surfaces(n as MeshInstance3D, cache_key)
	for c in n.get_children():
		_walk_skinned_mi(c, cache_key)


static func _bucket_info(sm: StandardMaterial3D, fallback_mat: Material) -> Dictionary:
	if not sm.emission_enabled and sm.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
		var albedo_id: int = sm.albedo_texture.get_instance_id() if sm.albedo_texture != null else 0
		var norm_id: int = (sm.normal_texture.get_instance_id() if sm.normal_texture != null else 0) if sm.normal_enabled else 0
		var rough_id: int = sm.roughness_texture.get_instance_id() if sm.roughness_texture != null else 0
		var bkey: String = "b_%d_%d_%d_%.2f_%.2f_%.3f" % [
			albedo_id, norm_id, rough_id,
			snappedf(sm.roughness, 0.05), snappedf(sm.metallic, 0.05), sm.normal_scale]
		var bmat: StandardMaterial3D = _bucket_mats.get(bkey) as StandardMaterial3D
		if bmat == null:
			bmat = sm.duplicate() as StandardMaterial3D
			bmat.albedo_color = Color.WHITE
			bmat.vertex_color_use_as_albedo = true
			bmat.vertex_color_is_srgb = false
			_bucket_mats[bkey] = bmat
		return {"key": bkey, "mat": bmat, "vc": true}
	var mkey: String = "m_%d" % fallback_mat.get_instance_id()
	return {"key": mkey, "mat": fallback_mat, "vc": false}


static func _new_bucket_accum(mat: Material, is_vc: bool) -> Dictionary:
	return {
		"mat": mat, "vc": is_vc,
		"v": PackedVector3Array(), "n": PackedVector3Array(), "uv": PackedVector2Array(),
		"c": PackedColorArray(), "b": PackedInt32Array(), "w": PackedFloat32Array(),
		"i": PackedInt32Array(), "stride": -1,
	}


static func _accum_surface(acc: Dictionary, arr: Array, xf: Transform3D, nb: Basis, tint: Color, mul_src: bool = false, src_srgb: bool = false) -> void:
	acc["mul_src"] = mul_src
	acc["src_srgb"] = src_srgb
	var sv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	if sv.is_empty():
		return
	var sn: PackedVector3Array = PackedVector3Array()
	if arr[Mesh.ARRAY_NORMAL] is PackedVector3Array:
		sn = arr[Mesh.ARRAY_NORMAL]
	var sn_ok: bool = sn.size() == sv.size()
	var suv: PackedVector2Array = PackedVector2Array()
	if arr[Mesh.ARRAY_TEX_UV] is PackedVector2Array:
		suv = arr[Mesh.ARRAY_TEX_UV]
	var suv_ok: bool = suv.size() == sv.size()
	var sc: PackedColorArray = PackedColorArray()
	if arr[Mesh.ARRAY_COLOR] is PackedColorArray:
		sc = arr[Mesh.ARRAY_COLOR]
	var sc_size_ok: bool = sc.size() == sv.size()
	var sc_ok: bool = (not bool(acc["vc"])) and sc_size_ok
	var sb: PackedInt32Array = PackedInt32Array()
	if arr[Mesh.ARRAY_BONES] is PackedInt32Array:
		sb = arr[Mesh.ARRAY_BONES]
	var sw: PackedFloat32Array = PackedFloat32Array()
	if arr[Mesh.ARRAY_WEIGHTS] is PackedFloat32Array:
		sw = arr[Mesh.ARRAY_WEIGHTS]
	if not sb.is_empty() and int(acc["stride"]) < 0:
		acc["stride"] = int(sb.size() / sv.size())

	var av: PackedVector3Array = acc["v"]
	var an: PackedVector3Array = acc["n"]
	var auv: PackedVector2Array = acc["uv"]
	var ac: PackedColorArray = acc["c"]
	var ab: PackedInt32Array = acc["b"]
	var aw: PackedFloat32Array = acc["w"]
	var ai: PackedInt32Array = acc["i"]
	var base: int = av.size()
	var is_vc: bool = bool(acc["vc"])
	var lc: Color = tint.srgb_to_linear() if is_vc else Color.WHITE
	for k in range(sv.size()):
		av.append(xf * sv[k])
		an.append((nb * (sn[k] if sn_ok else Vector3.UP)).normalized())
		auv.append(suv[k] if suv_ok else Vector2.ZERO)
		if is_vc:
			if bool(acc.get("mul_src", false)) and sc_size_ok:
				var scc: Color = sc[k]
				if bool(acc.get("src_srgb", false)):
					scc = scc.srgb_to_linear()
				# 原材质已开启顶点色：新顶点色 = 原顶点色(线性) × 材质色(转线性)
				var comb: Color = Color(scc.r * lc.r, scc.g * lc.g, scc.b * lc.b, 1.0)
				ac.append(comb)
			else:
				ac.append(Color(lc.r, lc.g, lc.b, 1.0))
		elif sc_ok:
			ac.append(sc[k])
		else:
			ac.append(Color.WHITE)
	if sb.size() > 0:
		ab.append_array(sb)
		aw.append_array(sw)
	var si: PackedInt32Array = PackedInt32Array()
	if arr[Mesh.ARRAY_INDEX] is PackedInt32Array:
		si = arr[Mesh.ARRAY_INDEX]
	if si.is_empty():
		for k in range(sv.size()):
			ai.append(base + k)
	else:
		for idx in si:
			ai.append(base + int(idx))


static func _build_mesh_from_buckets(accum: Dictionary, order: Array) -> ArrayMesh:
	var out_mesh := ArrayMesh.new()
	for bkey in order:
		var acc: Dictionary = accum[bkey]
		var verts: PackedVector3Array = acc["v"]
		if verts.is_empty():
			continue
		var out: Array = []
		out.resize(Mesh.ARRAY_MAX)
		out[Mesh.ARRAY_VERTEX] = verts
		out[Mesh.ARRAY_NORMAL] = acc["n"]
		out[Mesh.ARRAY_TEX_UV] = acc["uv"]
		out[Mesh.ARRAY_COLOR] = acc["c"]
		out[Mesh.ARRAY_INDEX] = acc["i"]
		if int(acc["stride"]) > 0 and (acc["b"] as PackedInt32Array).size() > 0:
			out[Mesh.ARRAY_BONES] = acc["b"]
			out[Mesh.ARRAY_WEIGHTS] = acc["w"]
		out_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
		out_mesh.surface_set_material(out_mesh.get_surface_count() - 1, acc["mat"] as Material)
	return out_mesh


static func _merge_static_model(root: Node3D, cache_key: String) -> void:
	var list: Array = []
	_collect_static_meshes(root, root, Transform3D.IDENTITY, list)
	if list.is_empty():
		return
	var sig: String = cache_key
	for item in list:
		var mi: MeshInstance3D = item["mi"]
		sig += "|%d:" % mi.mesh.get_instance_id()
		for s in range(mi.mesh.get_surface_count()):
			var m: Material = mi.get_active_material(s)
			sig += "%d," % (m.get_instance_id() if m != null else 0)
	var merged: ArrayMesh = _static_bake_cache.get(sig) as ArrayMesh
	if merged == null:
		var accum: Dictionary = {}
		var order: Array = []
		for item in list:
			var mi: MeshInstance3D = item["mi"]
			var xf: Transform3D = item["xf"]
			var nb: Basis = xf.basis.inverse().transposed()
			for s in range(mi.mesh.get_surface_count()):
				var m: Material = mi.get_active_material(s)
				if not (m is StandardMaterial3D):
					continue
				var sm := m as StandardMaterial3D
				var binfo: Dictionary = _bucket_info(sm, m)
				var bkey: String = binfo["key"]
				if not accum.has(bkey):
					accum[bkey] = _new_bucket_accum(binfo["mat"] as Material, bool(binfo["vc"]))
					order.append(bkey)
				_accum_surface(accum[bkey], mi.mesh.surface_get_arrays(s), xf, nb, sm.albedo_color, sm.vertex_color_use_as_albedo, sm.vertex_color_is_srgb)
		merged = _build_mesh_from_buckets(accum, order)
		_static_bake_cache[sig] = merged
	if merged.get_surface_count() == 0:
		return
	for item in list:
		var mi: MeshInstance3D = item["mi"]
		mi.get_parent().remove_child(mi)
		mi.free()
	var baked := MeshInstance3D.new()
	baked.name = "BakedMesh"
	baked.mesh = merged
	root.add_child(baked)


static func _collect_static_meshes(cur: Node, root: Node, rel: Transform3D, out: Array) -> void:
	var next_rel: Transform3D = rel
	if cur is Node3D and cur != root:
		next_rel = rel * (cur as Node3D).transform
	if cur is MeshInstance3D and (cur as MeshInstance3D).mesh != null:
		out.append({"mi": cur, "xf": next_rel})
	for c in cur.get_children():
		_collect_static_meshes(c, root, next_rel, out)


static func _optimize_mi_surfaces(mi: MeshInstance3D, cache_key: String) -> void:
	var src: Mesh = mi.mesh
	if src == null or src.get_surface_count() <= 1:
		return
	var key: String = cache_key + "|" + str(src.get_instance_id())
	for s in range(src.get_surface_count()):
		var m_tmp: Material = mi.get_active_material(s)
		key += "_%d" % (m_tmp.get_instance_id() if m_tmp != null else 0)
	var merged: ArrayMesh = _merged_surf_cache.get(key) as ArrayMesh
	if merged == null:
		var accum: Dictionary = {}
		var order: Array = []
		for s in range(src.get_surface_count()):
			var m: Material = mi.get_active_material(s)
			if not (m is StandardMaterial3D):
				return
			var sm := m as StandardMaterial3D
			var binfo: Dictionary = _bucket_info(sm, m)
			var bkey: String = binfo["key"]
			if not accum.has(bkey):
				accum[bkey] = _new_bucket_accum(binfo["mat"] as Material, bool(binfo["vc"]))
				order.append(bkey)
			_accum_surface(accum[bkey], src.surface_get_arrays(s), Transform3D.IDENTITY, Basis.IDENTITY, sm.albedo_color, sm.vertex_color_use_as_albedo, sm.vertex_color_is_srgb)
		merged = _build_mesh_from_buckets(accum, order)
		_merged_surf_cache[key] = merged
	if merged.get_surface_count() == 0:
		return
	for s in range(src.get_surface_count()):
		mi.set_surface_override_material(s, null)
	mi.material_override = null
	mi.mesh = merged


# 人物换装网格烘焙：按 HUMAN_SURFACE_ROLES 角色映射给每个面着色，RGB 存线性色、Alpha 存粗糙度，
# 保留骨骼索引与权重数组，合并为单 surface（1 Draw Call）并使用角色专用 shader。
static func build_human_variant_mesh(src: Mesh, roles: Array, palette: Dictionary, mat: Material) -> ArrayMesh:
	var v_all := PackedVector3Array()
	var n_all := PackedVector3Array()
	var uv_all := PackedVector2Array()
	var c_all := PackedColorArray()
	var b_all := PackedInt32Array()
	var w_all := PackedFloat32Array()
	var i_all := PackedInt32Array()
	var bone_stride: int = -1

	for s in range(src.get_surface_count()):
		if s >= roles.size():
			break
		var role: String = str(roles[s])
		var arr: Array = src.surface_get_arrays(s)
		var sv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		if sv.is_empty():
			continue
		var sn: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		if sn.size() != sv.size():
			sn.clear()
			for _i in range(sv.size()):
				sn.append(Vector3.UP)
		var suv: PackedVector2Array = PackedVector2Array()
		if arr[Mesh.ARRAY_TEX_UV] is PackedVector2Array:
			suv = arr[Mesh.ARRAY_TEX_UV]
		if suv.size() != sv.size():
			suv.resize(sv.size())
		var sb: PackedInt32Array = PackedInt32Array()
		if arr[Mesh.ARRAY_BONES] is PackedInt32Array:
			sb = arr[Mesh.ARRAY_BONES]
		var sw: PackedFloat32Array = PackedFloat32Array()
		if arr[Mesh.ARRAY_WEIGHTS] is PackedFloat32Array:
			sw = arr[Mesh.ARRAY_WEIGHTS]
		if not sb.is_empty() and bone_stride < 0:
			bone_stride = int(sb.size() / sv.size())

		var rc: Color = palette.get("c_" + role, Color(0.6, 0.6, 0.6)) as Color
		var lcol: Color = rc.srgb_to_linear()
		var rough: float = float(palette.get("r_" + role, 0.85))

		var base: int = v_all.size()
		v_all.append_array(sv)
		n_all.append_array(sn)
		uv_all.append_array(suv)
		for _k in range(sv.size()):
			c_all.append(Color(lcol.r, lcol.g, lcol.b, rough))
		if sb.size() > 0:
			b_all.append_array(sb)
			w_all.append_array(sw)
		var si: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		if si.is_empty():
			for k in range(sv.size()):
				i_all.append(base + k)
		else:
			for idx in si:
				i_all.append(base + int(idx))

	var out: Array = []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = v_all
	out[Mesh.ARRAY_NORMAL] = n_all
	out[Mesh.ARRAY_TEX_UV] = uv_all
	out[Mesh.ARRAY_COLOR] = c_all
	out[Mesh.ARRAY_INDEX] = i_all
	if bone_stride > 0 and b_all.size() > 0:
		out[Mesh.ARRAY_BONES] = b_all
		out[Mesh.ARRAY_WEIGHTS] = w_all
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
	am.surface_set_material(0, mat)
	return am


# 动物换装/补色网格烘焙：把各原始 surface 的颜色（材质色×顶点色，或指定分面毛色）写入 COLOR.rgb（线性），
# 粗糙度写入 COLOR.a，保留骨骼权重合并为单 surface（单 Draw Call），配合 animal_coat.gdshader 使用。
static func build_animal_variant_mesh(mi: MeshInstance3D, overrides: Dictionary, mat: Material) -> ArrayMesh:
	var src: Mesh = mi.mesh
	var v_all := PackedVector3Array()
	var n_all := PackedVector3Array()
	var uv_all := PackedVector2Array()
	var c_all := PackedColorArray()
	var b_all := PackedInt32Array()
	var w_all := PackedFloat32Array()
	var i_all := PackedInt32Array()
	var bone_stride: int = -1

	for s in range(src.get_surface_count()):
		var arr: Array = src.surface_get_arrays(s)
		var sv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		if sv.is_empty():
			continue
		var sn: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		if sn.size() != sv.size():
			sn.clear()
			for _k in range(sv.size()):
				sn.append(Vector3.UP)
		var suv: PackedVector2Array = PackedVector2Array()
		if arr[Mesh.ARRAY_TEX_UV] is PackedVector2Array:
			suv = arr[Mesh.ARRAY_TEX_UV]
		if suv.size() != sv.size():
			suv.resize(sv.size())
		var sb: PackedInt32Array = PackedInt32Array()
		if arr[Mesh.ARRAY_BONES] is PackedInt32Array:
			sb = arr[Mesh.ARRAY_BONES]
		var sw: PackedFloat32Array = PackedFloat32Array()
		if arr[Mesh.ARRAY_WEIGHTS] is PackedFloat32Array:
			sw = arr[Mesh.ARRAY_WEIGHTS]
		if not sb.is_empty() and bone_stride < 0:
			bone_stride = int(sb.size() / sv.size())

		var sm: StandardMaterial3D = mi.get_active_material(s) as StandardMaterial3D
		if sm == null:
			sm = src.surface_get_material(s) as StandardMaterial3D
		var rough: float = 0.80
		var use_vertex_col: bool = false
		var base_lin := Vector3(1.0, 1.0, 1.0)
		if overrides.has(s):
			var oc: Color = (overrides[s] as Color).srgb_to_linear()
			base_lin = Vector3(oc.r, oc.g, oc.b)
		elif sm != null:
			var al: Color = sm.albedo_color.srgb_to_linear()
			base_lin = Vector3(al.r, al.g, al.b)
			use_vertex_col = sm.vertex_color_use_as_albedo

		var vc_arr: PackedColorArray = PackedColorArray()
		if use_vertex_col and arr[Mesh.ARRAY_COLOR] is PackedColorArray:
			vc_arr = arr[Mesh.ARRAY_COLOR]
			if vc_arr.size() != sv.size():
				vc_arr.clear()
		var vc_srgb: bool = sm != null and sm.vertex_color_is_srgb

		var base: int = v_all.size()
		v_all.append_array(sv)
		n_all.append_array(sn)
		uv_all.append_array(suv)
		for k in range(sv.size()):
			var rgb: Vector3 = base_lin
			if vc_arr.size() == sv.size():
				var vc: Color = vc_arr[k]
				if vc_srgb:
					vc = vc.srgb_to_linear()
				rgb = base_lin * Vector3(vc.r, vc.g, vc.b)
			c_all.append(Color(rgb.x, rgb.y, rgb.z, rough))
		if sb.size() > 0:
			b_all.append_array(sb)
			w_all.append_array(sw)
		var si: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		if si.is_empty():
			for k in range(sv.size()):
				i_all.append(base + k)
		else:
			for idx in si:
				i_all.append(base + int(idx))

	var out: Array = []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = v_all
	out[Mesh.ARRAY_NORMAL] = n_all
	out[Mesh.ARRAY_TEX_UV] = uv_all
	out[Mesh.ARRAY_COLOR] = c_all
	out[Mesh.ARRAY_INDEX] = i_all
	if bone_stride > 0 and b_all.size() > 0:
		out[Mesh.ARRAY_BONES] = b_all
		out[Mesh.ARRAY_WEIGHTS] = w_all
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
	am.surface_set_material(0, mat)
	return am

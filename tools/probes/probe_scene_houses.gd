# ref: GF2 | 探测场景中真实存在的民居节点：模型来源、材质、顶点色状态
extends SceneTree

func _init() -> void:
	var main: Node = load("res://main/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	var city: Node = main.get_node_or_null("City")
	if city == null:
		print("SCENE no City")
		quit(0)
		return
	var real: Node = city.get_node_or_null("RealAncientHouses")
	if real == null:
		# 找包含 AncientHouse 的节点
		real = _find_named(city, "AncientHouse")
	if real == null:
		print("SCENE no ancient houses node")
		quit(0)
		return
	var cnt: int = 0
	for c in real.get_children():
		if c is Node3D and cnt < 12:
			cnt += 1
			var mi: MeshInstance3D = _first_mesh(c)
			var mname: String = "?"
			var has_col: bool = false
			var vcol: bool = false
			if mi != null and mi.mesh != null:
				var arr: Array = mi.mesh.surface_get_arrays(0)
				has_col = arr.size() > Mesh.ARRAY_COLOR and arr[Mesh.ARRAY_COLOR] != null
				var ov: Material = mi.get_surface_override_material(0)
				if ov is StandardMaterial3D:
					vcol = (ov as StandardMaterial3D).vertex_color_use_as_albedo
					mname = "vcol_albedo" if vcol else "override"
			# 从文件名节点名推断模型
			print("SCENE %s mesh=%s col=%s vcol=%s mat=%s pos=%s" % [
				c.name, (mi.name if mi != null else "?"), str(has_col), str(vcol), mname,
				str((c as Node3D).global_position)])
	print("SCENE total children=", real.get_child_count())
	quit(0)

func _find_named(n: Node, prefix: String) -> Node:
	for c in n.get_children():
		if c.name.begins_with(prefix):
			return c
		if c.get_child_count() > 0:
			var r: Node = _find_named(c, prefix)
			if r != null:
				return r
	return null

func _first_mesh(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D:
		return n as MeshInstance3D
	for c in n.get_children():
		var m: MeshInstance3D = _first_mesh(c)
		if m != null:
			return m
	return null

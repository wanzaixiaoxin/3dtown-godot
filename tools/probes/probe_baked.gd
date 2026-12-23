# ref: GF2 | 探测烘焙后白模顶点色分布与材质状态
extends SceneTree

func _init() -> void:
	var a: Node = load("res://autoload/assets.gd").new()
	a.name = "Assets"
	root.add_child(a)
	# 直接调内部逻辑：用 qhouse1 场景，模拟 enhance
	var scene: PackedScene = load("res://assets/models/qhouse1_2017.glb")
	var node: Node3D = scene.instantiate() as Node3D
	var mi: MeshInstance3D = _first_mesh(node)
	if mi == null:
		print("BAKE no mesh")
		quit(0)
		return
	print("BAKE before surf=%d albedo=%s" % [mi.mesh.get_surface_count(), str((mi.mesh.surface_get_material(0) as StandardMaterial3D).albedo_color)])
	a.sanitize_materials(node)
	a.enhance_model(node, "plaster")
	var mesh: Mesh = mi.mesh
	var arr: Array = mesh.surface_get_arrays(0)
	var has_col: bool = arr.size() > Mesh.ARRAY_COLOR and arr[Mesh.ARRAY_COLOR] != null
	print("BAKE after has_col=%s surf=%d" % [str(has_col), mesh.get_surface_count()])
	if has_col:
		var cols: PackedColorArray = arr[Mesh.ARRAY_COLOR]
		var buckets: Dictionary = {}
		for k in range(cols.size()):
			var c: Color = cols[k]
			var key: String = "%.2f_%.2f_%.2f" % [c.r, c.g, c.b]
			buckets[key] = int(buckets.get(key, 0)) + 1
		var keys: Array = buckets.keys()
		keys.sort()
		for kk in keys:
			print("BAKE COLOR ", kk, " x", buckets[kk])
	var ov: Material = mi.get_surface_override_material(0)
	if ov is StandardMaterial3D:
		var sm: StandardMaterial3D = ov as StandardMaterial3D
		print("BAKE MAT vcol=%s srgb=%s albedo=%s tex=%s" % [str(sm.vertex_color_use_as_albedo), str(sm.vertex_color_is_srgb), str(sm.albedo_color), str(sm.albedo_texture != null)])
	quit(0)

func _first_mesh(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D:
		return n as MeshInstance3D
	for c in n.get_children():
		var m: MeshInstance3D = _first_mesh(c)
		if m != null:
			return m
	return null

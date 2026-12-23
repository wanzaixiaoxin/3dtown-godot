# ref: GF2 | 精细探测 qhouse 白模：顶点色/UV/法线聚类，判断能否按墙/顶/窗框分区上色
extends SceneTree

func _init() -> void:
	var files: Array[String] = [
		"qhouse1_2017.glb", "qhouse2.glb", "qhouse3.glb", "qhouse4.glb", "qhouse5.glb", "shop.glb",
	]
	for f in files:
		var path: String = "res://assets/models/" + f
		if not ResourceLoader.exists(path):
			continue
		var scene: PackedScene = load(path) as PackedScene
		if scene == null:
			continue
		var node: Node3D = scene.instantiate() as Node3D
		print("DETAIL === ", f)
		_walk(node)
		node.free()
	quit(0)

func _walk(n: Node) -> void:
	if n is MeshInstance3D:
		var mi: MeshInstance3D = n as MeshInstance3D
		var mesh: Mesh = mi.mesh
		if mesh != null:
			for i in range(mesh.get_surface_count()):
				var arr: Array = mesh.surface_get_arrays(i)
				var vcnt: int = 0
				if arr.size() > Mesh.ARRAY_VERTEX and arr[Mesh.ARRAY_VERTEX] != null:
					vcnt = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
				var has_col: bool = arr.size() > Mesh.ARRAY_COLOR and arr[Mesh.ARRAY_COLOR] != null
				var has_uv: bool = arr.size() > Mesh.ARRAY_TEX_UV and arr[Mesh.ARRAY_TEX_UV] != null
				# 顶点色聚类：取前 2000 个，统计不同颜色
				var col_set: Dictionary = {}
				if has_col:
					var cols: PackedColorArray = arr[Mesh.ARRAY_COLOR]
					for k in range(mini(cols.size(), 4000)):
						var c: Color = cols[k]
						var key: String = "%d_%d_%d" % [int(c.r * 10), int(c.g * 10), int(c.b * 10)]
						col_set[key] = int(col_set.get(key, 0)) + 1
				# 法线与高度聚类：把顶点按 (法线朝上? 高度段) 分组
				var up_hi: int = 0
				var up_mid: int = 0
				var up_lo: int = 0
				var miny: float = 999.0
				var maxy: float = -999.0
				if arr.size() > Mesh.ARRAY_VERTEX and arr[Mesh.ARRAY_VERTEX] != null:
					var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
					for k in range(vs.size()):
						miny = minf(miny, vs[k].y)
						maxy = maxf(maxy, vs[k].y)
				if arr.size() > Mesh.ARRAY_NORMAL and arr[Mesh.ARRAY_NORMAL] != null:
					var ns: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
					var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
					for k in range(mini(ns.size(), vs.size())):
						var hrat: float = (vs[k].y - miny) / maxf(maxy - miny, 0.001)
						if ns[k].y > 0.6:
							up_hi += 1
						elif absf(ns[k].y) < 0.4 and hrat > 0.75:
							up_mid += 1
						else:
							up_lo += 1
				var col_str: String = "none"
				if has_col:
					var keys: Array = col_set.keys()
					keys.sort()
					var top: Array = []
					for kk in keys:
						top.append("%s:%d" % [kk, col_set[kk]])
					col_str = str(top.slice(0, 8))
				print("   mi=%s surf=%d verts=%d col=%s uv=%s y=[%.2f,%.2f] up_hi=%d up_mid=%d up_lo=%d" % [
					mi.name, i, vcnt, has_col, has_uv, miny, maxy, up_hi, up_mid, up_lo])
				if has_col:
					print("      COLORS ", col_str)
	for c in n.get_children():
		_walk(c)

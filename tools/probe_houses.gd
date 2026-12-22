# ref: GF2 | 探测 GLB 白模结构：mesh/surface 数、法线朝上比例、原色，判断能否按 web 版分墙/顶上色
extends SceneTree

func _init() -> void:
	var files: Array[String] = [
		"qhouse1_2017.glb", "qhouse2.glb", "qhouse3.glb", "qhouse4.glb", "qhouse5.glb",
		"medieval_house.glb", "shop.glb", "House1.glb", "House2.glb",
	]
	for f in files:
		var path: String = "res://assets/models/" + f
		if not ResourceLoader.exists(path):
			continue
		var scene: PackedScene = load(path) as PackedScene
		if scene == null:
			continue
		var node: Node3D = scene.instantiate() as Node3D
		print("PROBE === ", f)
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
				var up: float = -1.0
				if arr.size() > Mesh.ARRAY_NORMAL and arr[Mesh.ARRAY_NORMAL] != null:
					var normals: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
					var cnt: int = 0
					for k in range(normals.size()):
						if normals[k].y > 0.7:
							cnt += 1
					up = float(cnt) / float(maxi(1, normals.size()))
				var m: Material = mesh.surface_get_material(i)
				var col: String = "?"
				if m is StandardMaterial3D:
					col = str((m as StandardMaterial3D).albedo_color)
				var vcnt: int = 0
				if arr.size() > Mesh.ARRAY_VERTEX and arr[Mesh.ARRAY_VERTEX] != null:
					vcnt = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
				print("   mi=%s surf=%d verts=%d up=%.2f albedo=%s" % [mi.name, i, vcnt, up, col])
	for c in n.get_children():
		_walk(c)

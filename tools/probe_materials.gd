# ref: GF2 | 材质诊断：实测 GLB 房屋/商铺的 UV、贴图与三平面状态
extends SceneTree

const MODEL_DIR: String = "res://assets/models/"

func _init() -> void:
	var files: Array[String] = [
		"qhouse1_2017.glb", "qhouse2.glb", "qhouse3.glb", "qhouse4.glb", "qhouse5.glb",
		"medieval_house.glb", "shop.glb", "House1.glb", "House2.glb",
	]
	for f in files:
		var path: String = MODEL_DIR + f
		if not ResourceLoader.exists(path):
			print("PROBE %s MISSING" % f)
			continue
		var scene: PackedScene = load(path) as PackedScene
		if scene == null:
			print("PROBE %s LOADFAIL" % f)
			continue
		var node: Node3D = scene.instantiate() as Node3D
		var st: Dictionary = {"surfaces": 0, "tex": 0, "uv": 0, "tri": 0, "sample": ""}
		_walk(node, st)
		print("PROBE %s surfaces=%d tex=%d uv=%d triplanar=%d sample=%s" % [
			f, st["surfaces"], st["tex"], st["uv"], st["tri"], st["sample"]])
		node.free()
	quit(0)

func _walk(n: Node, st: Dictionary) -> void:
	if n is MeshInstance3D:
		var mi: MeshInstance3D = n as MeshInstance3D
		var mesh: Mesh = mi.mesh
		if mesh != null:
			var arr: Array = mesh.surface_get_arrays(0)
			if arr.size() > Mesh.ARRAY_TEX_UV and arr[Mesh.ARRAY_TEX_UV] != null:
				st["uv"] = int(st["uv"]) + 1
			for i in range(mesh.get_surface_count()):
				st["surfaces"] = int(st["surfaces"]) + 1
				var m: Material = mesh.surface_get_material(i)
				if m is StandardMaterial3D:
					var sm: StandardMaterial3D = m as StandardMaterial3D
					if sm.albedo_texture != null:
						st["tex"] = int(st["tex"]) + 1
					if sm.uv1_triplanar:
						st["tri"] = int(st["tri"]) + 1
					if str(st["sample"]).is_empty():
						st["sample"] = "albedo=%s rough=%.2f tex=%s" % [str(sm.albedo_color), sm.roughness, "Y" if sm.albedo_texture != null else "N"]
	for c in n.get_children():
		_walk(c, st)

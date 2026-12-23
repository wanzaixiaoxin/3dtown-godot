# ref: GF2 | 探测全场景 MeshInstance 的材质分布：多少走顶点色/白模/贴图
extends Node

func _ready() -> void:
	GameState.persist_enabled = false
	var main: Node = load("res://main/main.tscn").instantiate()
	add_child(main)
	for i in range(20):
		await get_tree().process_frame
	var stats: Dictionary = {}
	var samples: Array = []
	_walk(main, stats, samples)
	print("SCENE STATS ", str(stats))
	for s in samples:
		print("SCENE SAMPLE ", s)

func _walk(n: Node, stats: Dictionary, samples: Array) -> void:
	if n is MeshInstance3D:
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi.mesh != null:
			var key: String = "other"
			var detail: String = ""
			var ov: Material = mi.get_surface_override_material(0)
			if ov is StandardMaterial3D:
				var sm: StandardMaterial3D = ov as StandardMaterial3D
				if sm.vertex_color_use_as_albedo:
					key = "VCOL"
					detail = "vcol albedo=%s" % str(sm.albedo_color)
				elif sm.albedo_texture != null:
					key = "TEXTURED"
					detail = "tex albedo=%s" % str(sm.albedo_color)
				else:
					key = "SOLID"
					detail = "albedo=%s" % str(sm.albedo_color)
			stats[key] = int(stats.get(key, 0)) + 1
			if key == "VCOL" and samples.size() < 6:
				samples.append("%s %s" % [mi.name, detail])
	for c in n.get_children():
		_walk(c, stats, samples)

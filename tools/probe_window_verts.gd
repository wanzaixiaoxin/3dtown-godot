# ref: GF2 | 探测 qhouse 窗框顶点几何特征：按高度段+法线统计，找窗框识别规则
extends SceneTree

func _init() -> void:
	var f: String = "qhouse1_2017.glb"
	var scene: PackedScene = load("res://assets/models/" + f)
	var node: Node3D = scene.instantiate() as Node3D
	var mi: MeshInstance3D = _first_mesh(node)
	var mesh: Mesh = mi.mesh
	var arr: Array = mesh.surface_get_arrays(0)
	var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var ns: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var miny: float = 1e9
	var maxy: float = -1e9
	for v in vs:
		miny = minf(miny, v.y)
		maxy = maxf(maxy, v.y)
	var span: float = maxy - miny
	# 按 y 段 + 法线朝上程度统计，输出每段顶点数与法线分布
	for seg in range(10):
		var lo: float = miny + span * float(seg) / 10.0
		var hi: float = miny + span * float(seg + 1) / 10.0
		var n: int = 0
		var up: int = 0
		var flat: int = 0
		for k in range(vs.size()):
			if vs[k].y >= lo and vs[k].y < hi:
				n += 1
				if ns[k].y > 0.6:
					up += 1
				elif absf(ns[k].y) < 0.3:
					flat += 1
		print("SEG %d y=[%.2f,%.2f] n=%d up=%d flat=%d" % [seg, lo, hi, n, up, flat])
	quit(0)

func _first_mesh(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D:
		return n as MeshInstance3D
	for c in n.get_children():
		var m: MeshInstance3D = _first_mesh(c)
		if m != null:
			return m
	return null

# ref: GF10 | 场景几何审计：悬空构件 / 模型实测尺寸 / NPC 尺寸与位移
# 用法: Godot --path . res://tools/audit.tscn
extends Node

func _ready() -> void:
	var main: Node = load("res://main/main.tscn").instantiate()
	add_child(main)
	for i in range(6):
		await get_tree().process_frame
	_audit_multimesh()
	_audit_models()
	await _audit_npc_motion()
	get_tree().quit(0)

# Transform3D * AABB 在本引擎下不会变换包围盒，手动算中心与半轴
func _xform_aabb(t: Transform3D, b: AABB) -> AABB:
	var c: Vector3 = t * (b.position + b.size * 0.5)
	var ex: Vector3 = t.basis * Vector3(b.size.x * 0.5, 0.0, 0.0)
	var ey: Vector3 = t.basis * Vector3(0.0, b.size.y * 0.5, 0.0)
	var ez: Vector3 = t.basis * Vector3(0.0, 0.0, b.size.z * 0.5)
	var half: Vector3 = Vector3(
		absf(ex.x) + absf(ey.x) + absf(ez.x),
		absf(ex.y) + absf(ey.y) + absf(ez.y),
		absf(ex.z) + absf(ey.z) + absf(ez.z))
	return AABB(c - half, half * 2.0)

func _audit_npc_motion() -> void:
	var npc: Node = get_tree().root.find_child("NPCs", true, false)
	if npc == null:
		return
	var humans: Node = npc.get_node_or_null("RealHumans")
	if humans == null:
		return
	var before: Array[Vector3] = []
	for c in humans.get_children():
		before.append((c as Node3D).global_position)
	for i in range(90):
		await get_tree().process_frame
	var moved: int = 0
	var max_d: float = 0.0
	for i in range(humans.get_child_count()):
		var p: Vector3 = (humans.get_child(i) as Node3D).global_position
		var d: float = p.distance_to(before[i])
		max_d = maxf(max_d, d)
		if d > 0.05:
			moved += 1
	print("AUDIT_NPC_MOTION humans=%d moved=%d max_delta=%.2f" % [humans.get_child_count(), moved, max_d])

func _audit_multimesh() -> void:
	var floaters: Dictionary = {}
	var total: int = 0
	_walk_mm(get_tree().root, floaters, total)

func _walk_mm(node: Node, out: Dictionary, _t: int) -> void:
	if node is MultiMeshInstance3D:
		var mmi: MultiMeshInstance3D = node as MultiMeshInstance3D
		var mm: MultiMesh = mmi.multimesh
		if mm != null and mm.mesh != null:
			var base: AABB = mm.mesh.get_aabb()
			var floating: int = 0
			var live: int = 0
			var min_bottom: float = 1e9
			var max_top: float = -1e9
			var sample: String = ""
			for i in range(mm.instance_count):
				var t: Transform3D = mm.get_instance_transform(i)
				if t.origin.y < -500.0:
					continue
				var b: AABB = _xform_aabb(mmi.global_transform * t, base)
				if b.size.y < 0.001:
					continue
				live += 1
				min_bottom = minf(min_bottom, b.position.y)
				max_top = maxf(max_top, b.position.y + b.size.y)
				# 底面离地 1m 以上记为可疑悬空（屋檐/女儿墙/天线属正常，需人工判断）
				if b.position.y > 1.0:
					floating += 1
					if sample == "":
						sample = "pos=(%.1f,%.1f,%.1f) size=(%.1f,%.1f,%.1f)" % [
							b.position.x, b.position.y, b.position.z,
							b.size.x, b.size.y, b.size.z]
			print("AUDIT_MM node=%s live=%d/%d bottom_min=%.2f top_max=%.2f floating=%d %s" % [
				mmi.name, live, mm.instance_count, min_bottom, max_top, floating, sample])
	elif node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh != null and mi.name != "Base":
			var b2: AABB = _xform_aabb(mi.global_transform, mi.mesh.get_aabb())
			if b2.position.y > 1.0 and b2.size.y > 0.05:
				print("AUDIT_FLOAT mesh=%s bottom=%.2f size=(%.1f,%.1f,%.1f)" % [
					mi.name, b2.position.y, b2.size.x, b2.size.y, b2.size.z])
	for c in node.get_children():
		_walk_mm(c, out, _t)

func _audit_models() -> void:
	for f in ["char_male_casual.glb", "char_female_casual.glb", "char_male_longsleeve.glb",
			"Cow.glb", "Sheep.glb", "Pig.glb", "Horse.glb", "Pug.glb",
			"animal_fox.glb", "animal_bird.glb"]:
		var b: AABB = Assets.measure(f)
		print("AUDIT_MODEL %s size=(%.2f,%.2f,%.2f) min_y=%.2f" % [f, b.size.x, b.size.y, b.size.z, b.position.y])
	var npc: Node = get_tree().root.find_child("NPCs", true, false)
	if npc != null:
		var humans: Node = npc.get_node_or_null("RealHumans")
		if humans != null and humans.get_child_count() > 0:
			var n: Node3D = humans.get_child(0) as Node3D
			var aabb: AABB = _node_aabb(n)
			print("AUDIT_NPC first_human aabb_size=(%.2f,%.2f,%.2f) bottom=%.2f" % [
				aabb.size.x, aabb.size.y, aabb.size.z, aabb.position.y])
		var animals: Node = npc.get_node_or_null("RealAnimals")
		if animals != null and animals.get_child_count() > 0:
			var an: Node3D = animals.get_child(0) as Node3D
			var ab: AABB = _node_aabb(an)
			print("AUDIT_NPC first_animal aabb_size=(%.2f,%.2f,%.2f) bottom=%.2f" % [
				ab.size.x, ab.size.y, ab.size.z, ab.position.y])

func _node_aabb(root: Node3D) -> AABB:
	var box: AABB = AABB()
	var found: bool = false
	var stack: Array = [[root, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var item: Array = stack.pop_back()
		var n: Node = item[0]
		var t: Transform3D = item[1]
		if n is Node3D:
			t = t * (n as Node3D).transform
		if n is MeshInstance3D:
			var mi: MeshInstance3D = n as MeshInstance3D
			if mi.mesh != null:
				var b: AABB = t * mi.mesh.get_aabb()
				box = b if not found else box.merge(b)
				found = true
		for c in n.get_children():
			stack.append([c, t])
	return box

# ref: GF10 | 场景几何与资产运行审计：车辆生成、模型实测尺寸、NPC 位移
# 用法: Godot --path . res://tools/audit.tscn （等待异步资产就绪后断言，失败退出码为 1）
extends Node

var _audit_failed: bool = false

func _ready() -> void:
	GameState.persist_enabled = false
	var main: Node = load("res://main/main.tscn").instantiate()
	add_child(main)
	var traffic: Node = main.get_node("Traffic")
	for i in range(240):
		await get_tree().process_frame
		if bool(traffic.get("_labels_ready")):
			break
	for i in range(15):
		await get_tree().process_frame
	_audit_models()
	_audit_multimesh(traffic)
	await _audit_npc_motion()
	_finish_audit.call_deferred()

func _triangle_mesh_live_count(mm: MultiMesh) -> int:
	var live: int = 0
	for i in range(mm.instance_count):
		if mm.get_instance_transform(i).origin.y > -500.0:
			live += 1
	return live

func _audit_multimesh(traffic: Node) -> void:
	var vehicle_nodes: Array = traffic.get("_body_nodes")
	var total_live: int = 0
	for n in vehicle_nodes:
		var mm: MultiMesh = (n as MultiMeshInstance3D).multimesh
		if mm != null:
			total_live += _triangle_mesh_live_count(mm)
	print("AUDIT_VEHICLES live=%d" % total_live)
	if total_live < 60:
		push_error("AUDIT_FAIL vehicles not rendered: %d" % total_live)
		_audit_failed = true

func _audit_models() -> void:
	for fn in ["char_male_casual.glb", "Well.glb", "medieval_house.glb"]:
		var a: AABB = Assets.measure(fn)
		print("AUDIT_MODEL %s size=%s" % [fn, str(a.size)])
		if a.size.y <= 0.05:
			push_error("AUDIT_FAIL zero-size model " + fn)
			_audit_failed = true

func _audit_npc_motion() -> void:
	var npc: Node = get_tree().root.find_child("NPCs", true, false)
	if npc == null:
		push_error("AUDIT_FAIL NPCs missing")
		_audit_failed = true
		return
	var humans: Array = npc.get("_humans")
	var before: Array[Vector2] = []
	for h in humans:
		before.append(h["pos"])
	var t0: float = float(npc.get("_time"))
	for i in range(3000):
		await get_tree().process_frame
		if float(npc.get("_time")) - t0 >= 1.5:
			break
	var moved: int = 0
	for i in range(humans.size()):
		var p: Vector2 = humans[i]["pos"]
		if p.distance_to(before[i]) > 0.05:
			moved += 1
	print("AUDIT_NPC_MOTION active_humans=%d moved=%d" % [humans.size(), moved])
	if moved < 3:
		push_error("AUDIT_FAIL NPC logical positions not moving")
		_audit_failed = true


func _finish_audit() -> void:
	get_tree().quit(1 if _audit_failed else 0)

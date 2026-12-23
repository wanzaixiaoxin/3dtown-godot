# ref: GF11 | 交通诊断：打印每辆车的车道归属 / 位姿 / 越界情况，以及信号灯实例数
# 用法: Godot --path . res://tools/diag_traffic.tscn
extends Node

func _ready() -> void:
	GameState.persist_enabled = false
	var main: Node = load("res://main/main.tscn").instantiate()
	add_child(main)
	GameState.set_time("noon")
	for i in range(60):
		await get_tree().process_frame
	var traffic: Node = main.get_node("Traffic")
	var vehicles: Array = traffic.get("_vehicles")
	print("DIAG vehicles=", vehicles.size())
	var bad: int = 0
	for i in range(vehicles.size()):
		var v: Dictionary = vehicles[i]
		var axis: String = str(v["axis"])
		var road: float = float(v["road"])
		var lane: int = int(v["lane"])
		var dir: int = int(v["dir"])
		var off: float = float(traffic.call("_lane_offset", road, lane))
		var w: float = Config.road_width(road)
		var half: float = float(Config.VEHICLE_TYPES[int(v["type"])]["size"].x) * 0.5
		var pose: Vector3 = traffic.call("_pose", axis, road, dir, off, float(v["p"]))
		if v["turn"] != null:
			pose = Vector3(float(v["rx"]), 0.0, float(v["rz"]))
		var lat: float = absf(pose.x - road) if axis == "z" else absf(pose.z - road)
		var ok: bool = lat + half <= w * 0.5 + 0.01
		if not ok or v["turn"] != null:
			bad += 1
		if i < 12 or not ok:
			print("DIAG #%d type=%s axis=%s road=%.0f dir=%d lane=%d off=%.2f p=%.1f lat=%.2f half=%.2f roadHalf=%.2f turn=%s ok=%s" % [
				i, str(Config.VEHICLE_TYPES[int(v["type"])]["kind"]), axis, road, dir, lane, off,
				float(v["p"]), lat, half, w * 0.5, str(v["turn"] != null), str(ok)])
	print("DIAG out_of_lane_or_turning=", bad)

	# 信号灯节点实例数
	for n in ["SignalPoles", "SignalHeads", "SignalRed", "SignalYellow", "SignalGreen",
			"Body0", "Body1", "Body2", "Body3", "Body4", "Body5", "Wheels", "Rims",
			"Headlights", "Taillights", "BrakeLights", "Trim", "Cargo", "Extras"]:
		var node: Node = traffic.get_node_or_null(n)
		if node == null:
			print("DIAG node ", n, " MISSING")
			continue
		var mm: MultiMesh = (node as MultiMeshInstance3D).multimesh if node is MultiMeshInstance3D else null
		print("DIAG node %s visible=%s instances=%s aabb=%s" % [n, str(node.visible),
			str(mm.instance_count if mm != null else -1),
			str(mm.get_aabb() if mm != null else Vector3.ZERO)])
	# 各车体形状网格的本地 AABB（车头应为 +z）
	var shape_mms: Array = traffic.get("_shape_mm")
	var names: Array = ["sedan", "hatch", "suv", "van", "bus", "truck"]
	for s in range(shape_mms.size()):
		var mm2: MultiMesh = shape_mms[s]
		var mesh: Mesh = mm2.mesh
		print("DIAG shape %s aabb=%s surfaces=%d" % [names[s], str(mesh.get_aabb()), mesh.get_surface_count()])
	# 货车：车辆记录 vs Body5 实例 vs Cargo 实例
	for i in range(vehicles.size()):
		var v: Dictionary = vehicles[i]
		if str(v["kind"]) != "truck":
			continue
		var off2: float = float(traffic.call("_lane_offset", float(v["road"]), int(v["lane"])))
		var pose2: Vector3 = traffic.call("_pose", str(v["axis"]), float(v["road"]), int(v["dir"]), off2, float(v["p"]))
		var body_xf: Transform3D = (shape_mms[5] as MultiMesh).get_instance_transform(int(v["local"]))
		var cargo_xf: Transform3D = (traffic.get("_cargo_mm") as MultiMesh).get_instance_transform(i)
		print("DIAG truck #%d local=%d pose=%s body_origin=%s cargo_origin=%s cargo_basis_z=%s" % [
			i, int(v["local"]), str(pose2), str(body_xf.origin), str(cargo_xf.origin), str(cargo_xf.basis.z)])
	# 车辆重叠检测（按各自朝向的有向矩形相交）
	var poses: Array[Vector3] = []
	var yaws: Array[float] = []
	for i in range(vehicles.size()):
		var v: Dictionary = vehicles[i]
		if v["turn"] != null:
			poses.append(Vector3(float(v["rx"]), 0.0, float(v["rz"])))
			yaws.append(float(v["ryaw"]))
		else:
			var o2: float = float(traffic.call("_lane_offset", float(v["road"]), int(v["lane"])))
			poses.append(traffic.call("_pose", str(v["axis"]), float(v["road"]), int(v["dir"]), o2, float(v["p"])))
			yaws.append(traffic.call("_yaw_of", str(v["axis"]), int(v["dir"])))
	var overlap: int = 0
	for a in range(vehicles.size()):
		for b in range(a + 1, vehicles.size()):
			var rel: Vector3 = poses[b] - poses[a]
			var fa: Vector3 = Vector3(sin(yaws[a]), 0.0, cos(yaws[a]))
			var ra: Vector3 = Vector3(cos(yaws[a]), 0.0, -sin(yaws[a]))
			var sa: Vector3 = Config.VEHICLE_TYPES[int(vehicles[a]["type"])]["size"]
			var sb: Vector3 = Config.VEHICLE_TYPES[int(vehicles[b]["type"])]["size"]
			if absf(rel.dot(fa)) < (sa.z + sb.z) * 0.5 and absf(rel.dot(ra)) < (sa.x + sb.x) * 0.5:
				overlap += 1
				print("DIAG OVERLAP #%d(%s) #%d(%s) dist=%.2f" % [a, str(vehicles[a]["kind"]), b, str(vehicles[b]["kind"]), rel.length()])
	print("DIAG overlapping_pairs=", overlap)
	get_tree().quit(0)
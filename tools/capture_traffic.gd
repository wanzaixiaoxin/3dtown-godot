# ref: GF10 | 交通与建筑验收：路口 / 车辆 / 标线 / 立面（引擎内截图）
# 用法: Godot --path . res://tools/capture_traffic.tscn
extends Node

func _ready() -> void:
	GameState.persist_enabled = false
	DirAccess.make_dir_recursive_absolute("res://proof")
	var main: Node = load("res://main/main.tscn").instantiate()
	add_child(main)
	GameState.set_time("noon")
	get_tree().debug_collisions_hint = false
	var col: Node3D = main.get_node_or_null("Collision") as Node3D
	if col != null:
		col.visible = false
	for i in range(60):
		await get_tree().process_frame
	var cam: Camera3D = Camera3D.new()
	cam.fov = 55.0
	main.add_child(cam)
	cam.current = true

	# 1) 十字路口俯视：标线 / 斑马线 / 信号灯 / 车道
	await _shot(cam, Vector3(100.0, 46.0, 96.0), Vector3(100.0, 0.0, 100.0), "tr_cross")
	# 2) 路口平视：看车辆是否靠右行驶、是否压线
	await _shot(cam, Vector3(96.0, 4.2, 84.0), Vector3(101.0, 0.8, 100.0), "tr_cross_low")
	# 3) 车辆近景：冻结车流后，从「朝道路中线一侧」的侧前方平视，
	#    避免相机落到路外被建筑遮挡。
	var traffic: Node = main.get_node("Traffic")
	traffic.set_process(false)
	var vehicles: Array = traffic.get("_vehicles")
	if not vehicles.is_empty():
		var v: Dictionary = vehicles[0]
		var pose: Vector3 = _pose_of(traffic, v)
		var yaw: float = _yaw_of(v)
		var fwd: Vector3 = Vector3(sin(yaw), 0.0, cos(yaw))
		var side: Vector3 = _toward_center(v, pose)
		await _shot(cam, pose + fwd * 5.0 + side * 3.4 + Vector3(0.0, 1.45, 0.0),
			pose + Vector3(0.0, 0.7, 0.0), "tr_car0")
		if vehicles.size() > 4:
			var v2: Dictionary = vehicles[4]
			var pose2: Vector3 = _pose_of(traffic, v2)
			var yaw2: float = _yaw_of(v2)
			var fwd2: Vector3 = Vector3(sin(yaw2), 0.0, cos(yaw2))
			var side2: Vector3 = _toward_center(v2, pose2)
			await _shot(cam, pose2 + fwd2 * 6.2 + side2 * 4.2 + Vector3(0.0, 1.8, 0.0),
				pose2 + Vector3(0.0, 1.0, 0.0), "tr_car4")
	traffic.set_process(true)
	# 4) 主干道低角度：柏油 + 标线 + 车队
	await _shot(cam, Vector3(103.5, 2.2, 60.0), Vector3(102.0, 0.8, 100.0), "tr_road")
	# 5) 建筑立面：全部从道路上取机位，避免相机落进楼体内部
	await _shot(cam, Vector3(100.0, 22.0, -112.0), Vector3(150.0, 30.0, -150.0), "bd_office")
	await _shot(cam, Vector3(-100.0, 10.0, -128.0), Vector3(-50.0, 6.0, -150.0), "bd_low")
	await _shot(cam, Vector3(100.0, 18.0, -28.0), Vector3(150.0, 20.0, -50.0), "bd_apt")
	await _shot(cam, Vector3(100.0, 2.2, -96.0), Vector3(150.0, 14.0, -142.0), "bd_street")
	print("TR_DONE")
	get_tree().quit(0)


func _pose_of(traffic: Node, v: Dictionary) -> Vector3:
	if v["turn"] != null:
		return Vector3(float(v["rx"]), 0.0, float(v["rz"]))
	var off: float = float(traffic.call("_lane_offset", float(v["road"]), int(v["lane"])))
	return traffic.call("_pose", str(v["axis"]), float(v["road"]), int(v["dir"]), off, float(v["p"]))


# 车辆所在车道朝道路中线的水平单位向量（近景机位必须落在路内，不能压到路外建筑）
func _toward_center(v: Dictionary, pose: Vector3) -> Vector3:
	var road: float = float(v["road"])
	if str(v["axis"]) == "z":
		var dx: float = road - pose.x
		return Vector3(signf(dx) if absf(dx) > 0.01 else 1.0, 0.0, 0.0)
	var dz: float = road - pose.z
	return Vector3(0.0, 0.0, signf(dz) if absf(dz) > 0.01 else 1.0)


func _yaw_of(v: Dictionary) -> float:
	if v["turn"] != null:
		return float(v["ryaw"])
	if str(v["axis"]) == "z":
		return 0.0 if int(v["dir"]) > 0 else PI
	return PI * 0.5 if int(v["dir"]) > 0 else -PI * 0.5


func _shot(cam: Camera3D, from: Vector3, to: Vector3, shot_name: String) -> void:
	cam.global_transform = Transform3D(Basis.IDENTITY, from).looking_at(to, Vector3.UP)
	for i in range(6):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	if img != null:
		img.save_png("res://proof/%s.png" % shot_name)
		print("TR ", shot_name, " ", img.get_size())

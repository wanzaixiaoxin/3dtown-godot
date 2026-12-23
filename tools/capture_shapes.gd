# ref: GF12 | 车型特写：把每种车体形状摆到同一条空旷道路的中段，逐张拍侧 / 前 / 后
# 用法: Godot --path . res://tools/capture_shapes.tscn
extends Node

# 展示位：x=100 主干道（14m 宽），沿 +z 行驶，取远离路口的中段
const SHOW_ROAD: float = 100.0
const SHOW_P: float = -40.0

func _ready() -> void:
	GameState.persist_enabled = false
	DirAccess.make_dir_recursive_absolute("res://proof")
	var main: Node = load("res://main/main.tscn").instantiate()
	add_child(main)
	GameState.set_time("noon")
	for i in range(40):
		await get_tree().process_frame
	var traffic: Node = main.get_node("Traffic")
	traffic.set_process(false)
	var vehicles: Array = traffic.get("_vehicles")

	var cam: Camera3D = Camera3D.new()
	cam.fov = 40.0
	main.add_child(cam)
	cam.current = true

	var seen: Dictionary = {}
	for i in range(vehicles.size()):
		var v: Dictionary = vehicles[i]
		var kind: String = str(Config.VEHICLE_TYPES[int(v["type"])]["kind"])
		if kind == "taxi" or kind == "police" or seen.has(kind):
			continue
		seen[kind] = true
		# 强制摆到展示位，并隐藏其余全部车辆
		v["turn"] = null
		v["axis"] = "z"
		v["road"] = SHOW_ROAD
		v["dir"] = 1
		v["lane"] = 0
		v["p"] = SHOW_P
		traffic.call("_render")
		# 必须在 _render() 之后隐藏：_render() 会重写全部实例，顺序反了隐藏会被覆盖
		for k in range(vehicles.size()):
			if k != i:
				traffic.call("_hide_vehicle", k)

		var size: Vector3 = Config.VEHICLE_TYPES[int(v["type"])]["size"]
		var pose: Vector3 = Vector3(SHOW_ROAD - 1.75, 0.0, SHOW_P)
		var fwd: Vector3 = Vector3(0.0, 0.0, 1.0)
		var side: Vector3 = Vector3(1.0, 0.0, 0.0)  # 朝道路中线（+x）
		var d: float = size.z * 0.82 + 1.6
		var mid: Vector3 = pose + Vector3(0.0, size.y * 0.5, 0.0)
		await _shot(cam, pose + side * d + Vector3(0.0, size.y * 0.55, 0.0), mid, "shape_%s_side" % kind)
		await _shot(cam, pose + (fwd * 0.75 + side * 0.66).normalized() * d + Vector3(0.0, size.y * 0.8, 0.0), mid, "shape_%s_front" % kind)
		await _shot(cam, pose + (-fwd * 0.75 + side * 0.66).normalized() * d + Vector3(0.0, size.y * 0.8, 0.0), mid, "shape_%s_rear" % kind)
		print("SHAPE ", kind, " idx=", i)
	print("SHAPES_DONE ", seen.keys())
	get_tree().quit(0)


func _shot(cam: Camera3D, from: Vector3, to: Vector3, shot_name: String) -> void:
	cam.global_transform = Transform3D(Basis.IDENTITY, from).looking_at(to, Vector3.UP)
	for i in range(5):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	if img != null:
		img.save_png("res://proof/%s.png" % shot_name)

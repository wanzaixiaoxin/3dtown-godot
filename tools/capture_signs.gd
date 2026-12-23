# ref: GF10 | 招牌样式 / 朝向 / 第一人称视角验收截图
extends Node

func _ready() -> void:
	GameState.persist_enabled = false
	DirAccess.make_dir_recursive_absolute("res://proof")
	var main: Node = load("res://main/main.tscn").instantiate()
	add_child(main)
	GameState.set_time("noon")
	for i in range(30):
		await get_tree().process_frame
	var ped: Node = main.get_node("PedestrianStreet")
	var shops: Array = ped.get("shops")
	var cam: Camera3D = Camera3D.new()
	cam.fov = 55.0
	cam.far = 2000.0
	main.add_child(cam)
	cam.current = true

	# 1) 街景全景：看招牌样式是否多样
	await _shot(cam, Vector3(0.0, 6.2, -88.0), Vector3(0.0, 2.4, -52.0), "sg_street")
	await _shot(cam, Vector3(2.5, 2.2, -70.0), Vector3(-8.5, 2.6, -52.0), "sg_row_w")
	await _shot(cam, Vector3(-2.5, 2.2, -70.0), Vector3(8.5, 2.6, -52.0), "sg_row_e")

	# 2) 逐样式近景：每种样式挑一家店，正对招牌
	for st in range(Config.SIGN_STYLE_COUNT):
		var pick: Dictionary = {}
		var best_dist: float = INF
		for s in shops:
			var side: float = float(s["side"])
			var style: int = (int(s["index"]) * 5 + int(side + 2.0)) % Config.SIGN_STYLE_COUNT
			if style != st:
				continue
			var d: float = absf(float(s["z"]) + 43.0)
			if d < best_dist:
				best_dist = d
				pick = s
		if pick.is_empty():
			continue
		var pz: float = float(pick["z"])
		var ps: float = float(pick["side"])
		await _shot(cam, Vector3(ps * 2.0, 2.6, pz - 4.5), Vector3(ps * 8.5, 2.7, pz),
			"sg_style_%d" % st)

	# 3) 竖招牌 / 对联 / 促销横幅特写
	for s in shops:
		var idx: int = int(s["index"])
		var sd: float = float(s["side"])
		var sz: float = float(s["z"])
		if idx % 4 == 0 and absf(sz + 43.0) < 30.0:
			await _shot(cam, Vector3(sd * 3.0, 2.4, sz + 3.9 * (1.0 if idx % 8 == 0 else -1.0) - 2.0),
				Vector3(sd * 7.7, 2.5, sz + 3.9 * (1.0 if idx % 8 == 0 else -1.0)), "sg_vsign")
			break
	for s in shops:
		var idx2: int = int(s["index"])
		var sd2: float = float(s["side"])
		var sz2: float = float(s["z"])
		if idx2 % 3 != 2 and absf(sz2 + 43.0) < 30.0:
			await _shot(cam, Vector3(sd2 * 3.5, 1.8, sz2 + 3.6), Vector3(sd2 * 8.7, 1.8, sz2 + 3.62),
				"sg_couplet")
			break
	for s in shops:
		var idx3: int = int(s["index"])
		var sd3: float = float(s["side"])
		var sz3: float = float(s["z"])
		if idx3 % 4 == 1 and absf(sz3 + 43.0) < 40.0:
			await _shot(cam, Vector3(sd3 * 3.0, 1.9, sz3 - 1.5), Vector3(sd3 * 7.1, 1.9, sz3),
				"sg_promo")
			break

	# 4) 第一人称：站在街心平视，检查是否还像超广角 / 地面像上坡
	var player: Node3D = main.get_node("Player") as Node3D
	var pcam: Camera3D = player.get_node("Camera3D") as Camera3D
	player.position = Vector3(0.0, 0.83, -60.0)
	player.set("_enabled", false)
	pcam.current = true
	pcam.rotation = Vector3(0.0, 0.0, 0.0)
	print("SIGNS fp fov=", pcam.fov, " cam_local_y=", pcam.position.y,
		" world_y=", pcam.global_position.y)
	for i in range(6):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://proof/sg_fp_street.png")
	print("SIGNS sg_fp_street")
	# 第一人称：站在路中间看远处（地平线应在画面正中）
	player.position = Vector3(0.0, 0.83, 120.0)
	for i in range(6):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://proof/sg_fp_road.png")
	print("SIGNS sg_fp_road")
	# 第一人称：略微俯视看地面
	pcam.rotation = Vector3(-0.35, 0.0, 0.0)
	for i in range(6):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://proof/sg_fp_down.png")
	print("SIGNS sg_fp_down")
	# 夜间
	GameState.set_time("night")
	for i in range(20):
		await get_tree().process_frame
	await _shot(cam, Vector3(0.0, 6.2, -88.0), Vector3(0.0, 2.4, -52.0), "sg_street_night")
	get_tree().quit(0)


func _shot(cam: Camera3D, from: Vector3, to: Vector3, name: String) -> void:
	cam.global_transform = Transform3D(Basis.IDENTITY, from).looking_at(to, Vector3.UP)
	for i in range(6):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://proof/%s.png" % name)
	print("SIGNS ", name)

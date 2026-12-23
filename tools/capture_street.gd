# ref: GF10 | 步行街与 NPC 验收：商铺装扮 / 招牌 / 人物形态与行为（引擎内截图）
# 用法: Godot --path . res://tools/capture_street.tscn
extends Node

func _ready() -> void:
	GameState.persist_enabled = false
	DirAccess.make_dir_recursive_absolute("res://proof")
	var main: Node = load("res://main/main.tscn").instantiate()
	add_child(main)
	GameState.set_time("noon")
	var col: Node3D = main.get_node_or_null("Collision") as Node3D
	if col != null:
		col.visible = false
	for i in range(90):
		await get_tree().process_frame
	var cam: Camera3D = Camera3D.new()
	cam.fov = 55.0
	main.add_child(cam)
	cam.current = true

	# 1) 骑楼段全景：从街心看两侧店铺
	await _shot(cam, Vector3(0.0, 2.4, -80.0), Vector3(0.0, 2.2, -40.0), "st_arcade")
	# 2) 单家店铺近景：正对东侧店门
	await _shot(cam, Vector3(1.5, 1.9, -55.0), Vector3(10.1, 2.0, -55.0), "st_shop_e")
	# 3) 单家店铺近景：正对西侧店门
	await _shot(cam, Vector3(-1.5, 1.9, -43.0), Vector3(-10.1, 2.0, -43.0), "st_shop_w")
	# 4) 招牌特写（贴近招牌，排查文字断裂）
	await _shot(cam, Vector3(3.6, 3.0, -55.0), Vector3(9.0, 3.0, -55.0), "st_sign")
	await _shot(cam, Vector3(6.0, 3.02, -55.0), Vector3(8.6, 3.02, -55.0), "st_sign_close")
	# 4b) 长焦正对招牌：确认文字内容与业态一致（东侧 z=-55 应为「回春药铺」）
	cam.fov = 14.0
	await _shot(cam, Vector3(0.0, 3.02, -55.0), Vector3(8.5, 3.02, -55.0), "st_sign_tele")
	cam.fov = 55.0
	# 5) 摊位
	await _shot(cam, Vector3(0.5, 1.8, -55.0), Vector3(-5.65, 1.2, -61.0), "st_stall")
	# 6) 街上行人中景
	await _shot(cam, Vector3(0.0, 1.7, -66.0), Vector3(0.0, 1.3, -40.0), "st_people")
	# 6b) 让模拟多跑一会儿，等 NPC 进入逛店 / 交谈 / 歇脚状态再拍
	for i in range(900):
		await get_tree().process_frame
	await _shot(cam, Vector3(0.0, 2.6, -92.0), Vector3(0.0, 1.4, -50.0), "st_crowd")
	await _shot(cam, Vector3(2.2, 1.7, -70.0), Vector3(-2.0, 1.3, -52.0), "st_crowd2")
	# 7) 行人近景：找最近的人物
	var npc: Node = main.get_node("NPCs")
	var humans: Array = npc.get("_humans")
	# 7c) 歇脚：没有人在坐就强制安排一个，保证每次验收都能看到坐姿
	var sitter: Dictionary = {}
	for h in humans:
		if str(h["state"]) == "sit" and bool(h["active"]):
			sitter = h
	if sitter.is_empty():
		for h in humans:
			if str(h["role"]) != "keeper" and bool(h["active"]) and str(h["state"]) != "sit":
				if bool(npc.call("_start_sit", h)):
					break
		for i in range(600):
			await get_tree().process_frame
		for h in humans:
			if str(h["state"]) == "sit" and bool(h["active"]):
				sitter = h
	npc.set_process(false)
	var best: Dictionary = {}
	var best_d: float = 1e9
	for h in humans:
		if not bool(h["active"]):
			continue
		var p: Vector2 = h["pos"]
		var d: float = absf(p.y + 50.0)
		if d < best_d:
			best_d = d
			best = h
	if not best.is_empty():
		var bp: Vector2 = best["pos"]
		var yaw: float = float(best["yaw"])
		var fwd: Vector3 = Vector3(sin(yaw), 0.0, cos(yaw))
		var side: Vector3 = Vector3(cos(yaw), 0.0, -sin(yaw))
		var c: Vector3 = Vector3(bp.x, 1.2, bp.y)
		await _shot(cam, c + fwd * 2.6 + side * 1.6 + Vector3(0.0, 0.35, 0.0), c, "st_person")
		await _shot(cam, c + side * 3.0 + Vector3(0.0, 0.2, 0.0), c, "st_person_side")
	# 7b) 店主：站在柜台后
	for h in humans:
		if str(h["role"]) == "keeper" and bool(h["active"]):
			var kp: Vector2 = h["pos"]
			var ky: float = float(h["yaw"])
			var kf: Vector3 = Vector3(sin(ky), 0.0, cos(ky))
			var kc: Vector3 = Vector3(kp.x, 1.25, kp.y)
			await _shot(cam, kc + kf * 3.2 + Vector3(0.0, 0.5, 0.0), kc, "st_keeper")
			break
	# 7c) 歇脚：坐在长椅上
	if not sitter.is_empty():
		var sp: Vector2 = sitter["pos"]
		var sy: float = float(sitter["yaw"])
		var sf: Vector3 = Vector3(sin(sy), 0.0, cos(sy))
		var sc: Vector3 = Vector3(sp.x, 0.8, sp.y)
		await _shot(cam, sc + sf * 2.6 + Vector3(0.9, 0.5, 0.0), sc, "st_sitter")
		await _shot(cam, sc + sf * 2.4 + Vector3(-1.4, 0.3, 0.0), sc, "st_sitter2")
	# 7d) 逛店：站在柜台前
	for h in humans:
		if str(h["state"]) == "browse" and bool(h["active"]):
			var qp: Vector2 = h["pos"]
			var qy: float = float(h["yaw"])
			var qf: Vector3 = Vector3(sin(qy), 0.0, cos(qy))
			var qc: Vector3 = Vector3(qp.x, 1.2, qp.y)
			await _shot(cam, qc + Vector3(-qf.x * 2.0, 0.6, -qf.z * 2.0 + 2.2), qc, "st_browser")
			break
	npc.set_process(true)
	# 8) 夜间招牌与灯笼
	GameState.set_time("night")
	for i in range(60):
		await get_tree().process_frame
	await _shot(cam, Vector3(0.0, 2.4, -80.0), Vector3(0.0, 2.2, -40.0), "st_arcade_night")
	await _shot(cam, Vector3(1.5, 1.9, -55.0), Vector3(10.1, 2.0, -55.0), "st_shop_night")
	print("ST_DONE")
	get_tree().quit(0)


func _shot(cam: Camera3D, from: Vector3, to: Vector3, shot_name: String) -> void:
	cam.global_transform = Transform3D(Basis.IDENTITY, from).looking_at(to, Vector3.UP)
	for i in range(6):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	if img != null:
		img.save_png("res://proof/%s.png" % shot_name)
		print("ST ", shot_name, " ", img.get_size())

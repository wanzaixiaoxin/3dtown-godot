# ref: GF10 | 池塘验收：锦鲤/金鱼群、水体、动物步态与避让（引擎内截图）
# 用法: Godot --path . res://tools/capture_pond.tscn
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
	# 先让鱼群与动物跑一会儿
	for i in range(240):
		await get_tree().process_frame
	var cam: Camera3D = Camera3D.new()
	cam.fov = 55.0
	main.add_child(cam)
	cam.current = true

	# 1) 池塘全景（网页版「水」机位）
	await _shot(cam, Vector3(-16.0, 10.0, 38.0), Vector3(-16.0, 0.8, 14.0), "pd_overview")
	# 2) 俯视：看鱼群分布
	await _shot(cam, Vector3(-16.0, 15.0, 22.0), Vector3(-16.0, 0.3, 15.0), "pd_top")
	# 3) 贴近水面看锦鲤
	await _shot(cam, Vector3(-14.0, 2.4, 22.5), Vector3(-17.0, 0.25, 16.0), "pd_koi")
	# 4) 长焦盯住一条鱼
	var fish: Node = main.get_node("Scenery/PondFish")
	var list: Array = fish.get("_fish")
	if not list.is_empty():
		var f: Dictionary = list[0]
		var fp: Vector2 = f["pos"]
		var fc: Vector3 = Vector3(fp.x, 0.25, fp.y)
		cam.fov = 24.0
		await _shot(cam, fc + Vector3(1.2, 1.6, 2.6), fc, "pd_fish_tele")
		cam.fov = 55.0
	# 5) 池边：确认动物不再下水
	await _shot(cam, Vector3(-30.0, 3.2, 30.0), Vector3(-16.0, 0.6, 16.0), "pd_bank")
	# 6) 动物：找一只正在走的
	var npc: Node = main.get_node("NPCs")
	var critters: Array = npc.get("_critters")
	var nodes: Dictionary = npc.get("_critter_nodes")
	# 6a) 步态自检：实际速度 / 片段自然速度 必须 = 动画播放速率
	var checked: int = 0
	var bad: int = 0
	for i in range(critters.size()):
		var cc: Dictionary = critters[i]
		if not nodes.has(i):
			continue
		var info: Dictionary = nodes[i]
		var ap: AnimationPlayer = info.get("anim") as AnimationPlayer
		if ap == null:
			continue
		checked += 1
		var v: float = float(cc["cur_speed"])
		var nat: float = float(cc["nat_walk"])
		# 严格判定：不允许靠 clamp 蒙混（速度必须真的落在动画能表达的区间里）
		var want: float = v / maxf(nat, 0.01) if v > 0.06 else 1.0
		var got: float = ap.speed_scale
		if absf(want - got) > 0.02:
			bad += 1
		print("PD gait %-16s kind=%-6s v=%.3f nat=%.3f ratio=%.2f ap=%.2f clip=%s" % [
			str(info["file"]), str(cc["kind"]), v, nat, v / maxf(nat, 0.01), got, ap.current_animation])
	print("PD gait checked=", checked, " mismatch=", bad)
	var mover: Dictionary = {}
	for c in critters:
		if str(c["kind"]) != "bird" and float(c["cur_speed"]) > 0.2:
			mover = c
			break
	# 6c) 每只陆生动物各拍一张近景：相机位置必须在空地上（否则会钻进旁边的房子）
	for i in range(critters.size()):
		var ac: Dictionary = critters[i]
		if str(ac["kind"]) == "bird":
			continue
		var ap2: Vector2 = ac["pos"]
		var acen: Vector3 = Vector3(ap2.x, 0.6, ap2.y)
		var eye: Vector3 = acen + Vector3(0.0, 7.0, 0.6)
		for k in range(12):
			var ang: float = TAU * float(k) / 12.0
			var cand: Vector3 = acen + Vector3(cos(ang) * 3.6, 2.8, sin(ang) * 3.6)
			if Placement.is_free(Placement.box_at(cand, Vector3(1.0, 1.0, 1.0))):
				eye = cand
				break
		await _shot(cam, eye, acen, "pd_animal_%02d" % i)
	# 6b) 断言：没有动物在池子里，也没有动物站在占位（建筑/树）里
	var in_pond: int = 0
	var in_occ: int = 0
	for c in critters:
		if str(c["kind"]) == "bird":
			continue
		var cp: Vector2 = c["pos"]
		if cp.distance_to(Vector2(Config.POND_X, Config.POND_Z)) < Config.POND_R + 0.6:
			in_pond += 1
		var body: Vector3 = c.get("body", Vector3(0.9, 0.8, 1.3)) as Vector3
		if not Placement.is_free_actor(Placement.box_at(
				Vector3(cp.x, Config.GROUND_Y + 0.4, cp.y), body)):
			in_occ += 1
	print("PD assert in_pond=", in_pond, " in_occupied=", in_occ)
	# 7) 动物常驻区俯视（相机放在空地上方，避免钻进房子）
	await _shot(cam, Vector3(-52.0, 16.0, 31.0), Vector3(-52.0, 0.6, 25.0), "pd_animals")
	await _shot(cam, Vector3(52.0, 16.0, 31.0), Vector3(52.0, 0.6, 25.0), "pd_animals2")
	# 8) 鸟：抬头看池塘上空
	await _shot(cam, Vector3(-4.0, 3.0, 42.0), Vector3(-12.0, 13.0, 20.0), "pd_birds")
	# 9) 夜间
	GameState.set_time("night")
	for i in range(90):
		await get_tree().process_frame
	await _shot(cam, Vector3(-14.0, 2.6, 22.5), Vector3(-17.0, 0.25, 16.0), "pd_koi_night")
	print("PD_DONE")
	get_tree().quit(0)


func _shot(cam: Camera3D, from: Vector3, to: Vector3, shot_name: String) -> void:
	cam.global_transform = Transform3D(Basis.IDENTITY, from).looking_at(to, Vector3.UP)
	for i in range(6):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	if img != null:
		img.save_png("res://proof/%s.png" % shot_name)
		print("PD ", shot_name, " ", img.get_size())

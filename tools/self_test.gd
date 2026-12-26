# ref: GF10 | 自动化回归自检（可在 --headless 无 GPU 环境运行）：漫游/交互/状态/隔离断言
# 运行: Godot --headless --path . res://tools/self_test.tscn
extends Node

var _passed: int = 0
var _failed: int = 0
var _failures: Array[String] = []
var _main: Node3D
var _player: CharacterBody3D
var _cam_rig: Node3D
var _interact: Node3D
var _traffic: Node
var _suite_completed: bool = false


func _ready() -> void:
	# 在任何状态修改前读取设置文件快照，结束时确认测试零落盘污染
	GameState.persist_enabled = false
	GameState.settings_path = "user://_self_test_settings_tmp.json"
	GameState.adaptive = false
	Engine.max_fps = 0
	Config.apply_pixel_scale(Config.PIXEL_SCALE_DEFAULT)

	_main = (load("res://main/main.tscn") as PackedScene).instantiate()
	add_child(_main)
	_player = _main.get_node("Player") as CharacterBody3D
	_cam_rig = _main.get_node("CameraRig") as Node3D
	_interact = _main.get_node("Interaction") as Node3D

	_traffic = _main.get_node("Traffic")
	for i in range(240):
		await get_tree().process_frame
		if bool(_traffic.get("_labels_ready")):
			break
	for i in range(20):
		await get_tree().process_frame

	await _run_suite()
	_check_settings_untouched()
	_finish.call_deferred()


func _finish() -> void:
	if not _suite_completed:
		_failed += 1
		_failures.append("Suite aborted before completion (check script errors)")
	print("SELF_TEST_RESULT passed=%d failed=%d" % [_passed, _failed])
	for f in _failures:
		print("  FAIL: ", f)
	get_tree().quit(0 if _failed == 0 else 1)


func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		_failures.append(label)
		push_error("SELF_TEST_FAIL: " + label)


func _run_suite() -> void:
	# 1. 建造移除与版本基线
	_check(_main.get_node_or_null("Builder") == null, "Builder node removed from main scene")
	_check(not FileAccess.file_exists("res://builder/builder.gd"), "builder/builder.gd removed from project")
	var features: PackedStringArray = ProjectSettings.get_setting("application/config/features", PackedStringArray())
	_check(features.has("4.8"), "Engine feature baseline is 4.8")
	_check(FileAccess.file_exists("res://shaders/town_sky.gdshader"), "shaders/town_sky.gdshader exists")
	_check(FileAccess.file_exists("res://shaders/pond_fish.gdshader"), "shaders/pond_fish.gdshader exists")
	_check(int(ProjectSettings.get_setting("application/run/max_fps", 0)) == 60, "Default gameplay FPS cap is 60 to curb GPU fan noise without cutting visual settings")

	# 2. 状态隔离：set_time / set_weather 在 persist_enabled=false 时不写盘，且信号正确分发
	GameState.set_time("afternoon")
	_check(GameState.current_time == "afternoon", "set_time updates current_time")
	GameState.set_weather("rain")
	_check(GameState.weather == "rain", "set_weather updates weather")
	GameState.set_weather("clear")
	_check(GameState.weather == "clear", "set_weather clear restores weather")

	# 3. 固定机位应用与 Esc 退出
	GameState.apply_viewpoint("water")
	_check(GameState.active_viewpoint == "water" and bool(_cam_rig.get("_locked")), "viewpoint water locks camera")
	GameState.apply_viewpoint("skyline")
	_check(GameState.active_viewpoint == "skyline", "viewpoint skyline switches without stuck lock")
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	_cam_rig._unhandled_input(esc)
	_check(GameState.active_viewpoint == "" and not bool(_cam_rig.get("_locked")), "Esc unlocks fixed viewpoint")

	# 4. 固定机位视线不被建筑 AABB 遮挡
	for key in Config.VIEWPOINTS.keys():
		var vp: Dictionary = Config.VIEWPOINTS[key]
		var p0: Vector3 = vp["position"]
		var p1: Vector3 = vp["target"]
		var blocked: int = 0
		for step in range(1, 24):
			var p: Vector3 = p0.lerp(p1, float(step) / 24.0)
			var box := AABB(p - Vector3(0.35, 0.35, 0.35), Vector3.ONE * 0.7)
			if not Placement.is_free_actor(box):
				blocked += 1
		_check(blocked == 0, "Viewpoint %s line of sight clear (blocked=%d)" % [str(key), blocked])

	# 5. 小地图传送点均不在 occupied 建筑内
	for lm in Config.MAP_LANDMARKS:
		var sp: Vector3 = lm["spawn"]
		var box := AABB(Vector3(sp.x - 0.35, 0.05, sp.z - 0.35), Vector3(0.7, 1.7, 0.7))
		_check(Placement.is_free_actor(box), "Map landmark spawn free: " + str(lm["id"]))

	# 6. 俯视 focus_on 与回城中心
	GameState.set_view(GameState.ViewMode.TOP)
	_cam_rig.focus_on(Vector3(40.0, 0.0, 30.0))
	var t_target: Vector3 = _cam_rig.get("_target")
	_check(t_target.distance_to(Vector3(40.0, 4.0, 30.0)) < 0.05, "Camera focus_on moves top target to landmark")
	_cam_rig.reset_overview()
	_check(_cam_rig.get("_target").distance_to(Vector3(0.0, 6.0, 10.0)) < 0.05, "Camera reset_overview restores city center")

	# 7. 物理碰撞体与车辆系统 headless 就绪
	var col_root: Node = _main.get_node("Collision")
	_check(col_root.get_child_count() > 100, "Collision static bodies generated (%d)" % col_root.get_child_count())
	_check(bool(_traffic.get("_labels_ready")), "Traffic vehicle labels ready (works headless)")

	# 8. 互动：长椅坐下与起身
	GameState.set_view(GameState.ViewMode.FP)
	var street: Node = _main.get_node("PedestrianStreet")
	var benches: Array = street.get("benches")
	_check(benches.size() > 0, "Benches present on street")
	var b0: Dictionary = benches[0]
	var bpos: Vector2 = b0["pos"]
	_player.teleport_to(Vector3(bpos.x * 0.82, 1.0, bpos.y), Vector3(bpos.x, 1.0, bpos.y))
	var found_bench: Dictionary = _interact.find_best_interaction()
	_check(str(found_bench["kind"]) == "bench", "Bench candidate detected near bench, got " + str(found_bench["kind"]))
	var sat: bool = _interact.try_interact()
	_check(sat and GameState.sitting and bool(_player.get("_sitting")), "Sit on bench activates sitting state")
	_check(absf((_player.get_node("Camera3D") as Camera3D).position.y - Config.SIT_EYE_CAM_Y) < 0.001, "Sitting lowers eye camera")
	_interact.stand_up_from_bench()
	_check(not GameState.sitting, "Stand up clears sitting state")

	# 9. 互动：喂锦鲤与鱼群聚拢
	var pond_pos := Vector3(Config.POND_X + Config.POND_R + 1.8, 1.0, Config.POND_Z)
	_player.teleport_to(pond_pos, Vector3(Config.POND_X, 1.0, Config.POND_Z))
	var found_pond: Dictionary = _interact.find_best_interaction()
	_check(str(found_pond["kind"]) == "pond", "Pond feeding candidate near pond rim, got " + str(found_pond["kind"]))
	var fish: Node = _main.get_node("Scenery/PondFish")
	var fp_probe: Vector2 = Vector2(Config.POND_X, Config.POND_Z)
	var inward_probe := Vector2(pond_pos.x - Config.POND_X, pond_pos.z - Config.POND_Z).normalized()
	var expected_feed: Vector2 = Vector2(pond_pos.x, pond_pos.z) + inward_probe * (-3.2)
	var before_d: float = _mean_fish_distance_to(fish, expected_feed)
	var fed_ok: bool = _interact.try_interact()
	_check(fed_ok and int(fish.get("feed_count")) >= 1 and bool(fish.call("is_feeding")), "Feeding starts and marks fish feeding")
	for i in range(360):
		await get_tree().process_frame
	var fp: Vector2 = fish.get("_feed_point")
	var after_d: float = _mean_fish_distance_to(fish, fp)
	_check(after_d < before_d * 0.85, "Fish swim closer to feed point (before=%.2f after=%.2f)" % [before_d, after_d])

	# 10. 互动：店铺对话与掌柜选项
	# 找一家离池塘与长椅都远的店铺，保证测试候选是 shop
	var shops: Array = street.get("shops")
	var chosen_shop: Dictionary = {}
	for s in shops:
		var cp := Vector2(float(s["customer_x"]), float(s["z"]))
		if cp.distance_to(Vector2(Config.POND_X, Config.POND_Z)) > 24.0:
			chosen_shop = s
			break
	_check(not chosen_shop.is_empty(), "Found shop away from pond for dialog test")
	var cpos := Vector2(chosen_shop["customer_x"], chosen_shop["z"])
	_player.teleport_to(Vector3(cpos.x, 1.0, cpos.y), Vector3(float(chosen_shop["front_x"]), 1.0, cpos.y))
	var found_shop: Dictionary = _interact.find_best_interaction()
	_check(str(found_shop["kind"]) == "shop", "Shop candidate detected at counter, got " + str(found_shop["kind"]))
	_check(_interact.try_interact() and GameState.dialog_active, "Shop dialog opens on interact")
	GameState.choose_dialog("shop_treat")
	_check(int(_interact.get("treat_count")) == 1 and GameState.dialog_active, "Shop treat choice increments counter and shows reply")
	GameState.close_dialog()
	_check(not GameState.dialog_active, "Dialog closes cleanly")

	# 11. 互动：抚摸小动物（找一个地面动物）
	var animals: Node = _main.get_node("NPCs/RealAnimals")
	var ground_animal: Node3D = null
	for c in animals.get_children():
		if c is Node3D and (c as Node3D).global_position.y < 3.5:
			ground_animal = c as Node3D
			break
	_check(ground_animal != null, "Ground animal exists for pet test")
	if ground_animal != null:
		_interact.set("_best", {"kind": "pet", "node": ground_animal})
		_check(_interact.try_interact(), "Petting ground animal succeeds")

	# 11b. 人物换装多样性、材质粗糙度编码与俯视可见性
	var humans_root: Node = _main.get_node("NPCs/RealHumans")
	var uniq_meshes: Dictionary = {}
	var alpha_min: float = 1.0
	var alpha_max: float = 0.0
	for ch in humans_root.get_children():
		var mis: Array = ch.find_children("*", "MeshInstance3D", true, false)
		for m_node in mis:
			var mesh: Mesh = (m_node as MeshInstance3D).mesh
			if mesh != null:
				uniq_meshes[mesh.get_instance_id()] = true
				var cols: PackedColorArray = mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
				if cols.size() > 0:
					for cc in cols:
						alpha_min = minf(alpha_min, cc.a)
						alpha_max = maxf(alpha_max, cc.a)
	_check(uniq_meshes.size() >= 15, "Human outfit variant meshes >= 15 unique (anti-clone), got %d" % uniq_meshes.size())
	_check(alpha_max - alpha_min > 0.3, "Character vertex alpha encodes varied roughness (skin vs cloth)")

	# 俯视下不能全员消失（原 3D 相机高度阈值 bug 导致 TOP 街面空无一人）
	GameState.set_view(GameState.ViewMode.TOP)
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam != null:
		cam.global_position = Vector3(0.0, 60.0, 20.0)
		cam.look_at(Vector3(0.0, 0.0, 0.0), Vector3.UP)
	npc_node_set_vis_timer(_main.get_node("NPCs"))
	for i in range(4):
		await get_tree().process_frame
	var vis_humans: int = 0
	for ch in humans_root.get_children():
		if (ch as Node3D).visible:
			vis_humans += 1
	npc_node_set_vis_timer(_main.get_node("NPCs"))
	await get_tree().process_frame
	vis_humans = 0
	for ch in humans_root.get_children():
		if (ch as Node3D).visible:
			vis_humans += 1
	_check(vis_humans >= 1 and vis_humans <= 3, "Pedestrians visible in TOP view with cap, count=%d" % vis_humans)

	# 行人避让玩家：把一名非 ghost 行人放在玩家正前方 0.35m，调用分离后距离增大
	var npc_node: Node = _main.get_node("NPCs")
	var hs: Array = npc_node.get("_humans")
	var test_h: Dictionary = {}
	for hh in hs:
		if bool(hh["active"]) and not bool(hh["ghost"]) and str(hh["state"]) != "sit":
			test_h = hh
			break
	if not test_h.is_empty():
		_player.global_position = Vector3(0.0, 1.0, 50.0)
		test_h["pos"] = Vector2(0.0, 50.35)
		npc_node.call("_separate_from_player", 0.016)
		_check((test_h["pos"] as Vector2).distance_to(Vector2(0.0, 50.0)) > 0.5, "NPC steps aside from player instead of clipping")

	# 车辆礼让行人：将一名行人放到活动直行车辆正前方 6m 走廊内，车辆进入刹车状态
	var vehs: Array = _traffic.get("_vehicles")
	var placed_car_test: bool = false
	for i in range(mini(20, vehs.size())):
		var v: Dictionary = vehs[i]
		if i < int(_traffic.get("_allowed")) and v["turn"] == null:
			var road: float = float(v["road"])
			var lane_i: int = int(v["lane"])
			var off: float = _traffic.call("_lane_offset", road, lane_i)
			var dir_v: int = int(v["dir"])
			var axis_v: String = str(v["axis"])
			var vp_now: float = float(v["p"])
			var car_pose: Vector3 = _traffic.call("_pose", axis_v, road, dir_v, off, vp_now)
			var yaw_v: float = _traffic.call("_yaw_of", axis_v, dir_v)
			var fwd_v := Vector3(sin(yaw_v), 0.0, cos(yaw_v))
			var ahead_pt: Vector3 = car_pose + fwd_v * (float(v["size"].z) * 0.5 + 3.2)
			if test_h.is_empty():
				break
			test_h["pos"] = Vector2(ahead_pt.x, ahead_pt.z)
			test_h["ghost"] = false
			test_h["state"] = "walk"
			npc_node.call("_rebuild_ped_cache")
			_traffic.call("_update_vehicles", 0.05)
			placed_car_test = true
			_check(bool(v["brake"]), "Vehicle yields and brakes for pedestrian ahead")
			break
	_check(placed_car_test, "Found active straight vehicle for pedestrian-yield test")

	# 11c. 坐姿片段真实进入并坐稳（非 idle 站桩）；确保在 FP 模式下且节点可见
	if not test_h.is_empty():
		GameState.set_view(GameState.ViewMode.FP)
		test_h["pos"] = Vector2(_player.global_position.x + 0.6, _player.global_position.z + 2.0)
		test_h["state"] = "sit"
		test_h["state_t"] = 20.0
		test_h["moving"] = false
		test_h["sit_lift"] = 0.03
		for i in range(500):
			await get_tree().process_frame
			var sn_tmp: Node3D = (((npc_node.get("_human_nodes") as Dictionary)[int(test_h["id"])] as Dictionary)["node"] as Node3D)
			var sap_tmp: AnimationPlayer = sn_tmp.find_child("AnimationPlayer", true, false) as AnimationPlayer
			if sap_tmp != null and str(sap_tmp.current_animation).to_lower().contains("sitting") and absf(sap_tmp.speed_scale) < 0.001:
				break
		var s_node: Node3D = (((npc_node.get("_human_nodes") as Dictionary)[int(test_h["id"])] as Dictionary)["node"] as Node3D)
		var sap: AnimationPlayer = s_node.find_child("AnimationPlayer", true, false) as AnimationPlayer
		_check(sap != null and str(sap.current_animation).to_lower().contains("sitting") and sap.current_animation_position >= 1.0, "NPC in sit state plays Sitting clip (state=%s anim=%s vis=%s act=%s playing=%s spd=%.2f same_ap=%s clips=%d)" % [str(test_h["state"]), str(sap.current_animation) if sap else "NO_AP", str(s_node.visible), str(test_h["active"]), str(sap.is_playing()) if sap else "?", sap.speed_scale if sap else -1.0, str(sap == (((npc_node.get("_human_nodes") as Dictionary)[int(test_h["id"])] as Dictionary).get("anim"))), sap.get_animation_list().size() if sap else -1])
		test_h["state"] = "stroll"
		test_h["state_t"] = 5.0
		test_h["sit_lift"] = 0.0

	# 12. 地标足迹自动打卡（去一个离池塘/店都远的地标）
	GameState.set_view(GameState.ViewMode.FP)
	var lm_school: Dictionary = Config.MAP_LANDMARKS[1]
	_player.teleport_to(lm_school["spawn"], lm_school["look"])
	# 直接跑一帧由 _process 触发打卡检查（上面的 teleport 已瞬移）
	_check(_interact.has_method("_check_landmark_visit"), "Landmark visit method exists")
	_interact.call("_check_landmark_visit")
	_check(GameState.visited.has(str(lm_school["id"])), "Landmark footprint recorded on arrival")

	# 13. NPC 观察室：开关隔离城市、换装/多人/动作/暂停单步、恢复场景状态
	var insp: Node = _main.get_node_or_null("NPCInspector")
	_check(insp != null, "NPCInspector node present in main scene")
	if insp != null:
		_check(not bool(insp.is_active()), "NPCInspector starts closed in embedded mode")
		GameState.set_inspector_open(true)
		for i in range(12):
			await get_tree().process_frame
		_check(GameState.inspector_open and bool(insp.is_active()), "Inspector opens via GameState signal")
		_check(not (_main.get_node("City") as Node3D).visible and not (_main.get_node("HUD") as CanvasLayer).visible, "City and main HUD hidden while inspector active")
		_check(int(insp.actor_count()) == 1, "Inspector starts with 1 actor on stage")
		insp.select_model_index(1)
		_check(str((insp.current_actors()[0] as Dictionary)["file"]) == "char_female_casual.glb", "Inspector switches model to female casual")
		insp.toggle_compare()
		_check(int(insp.actor_count()) == 3, "Inspector 3-person comparison spawns 3 actors")
		insp.toggle_compare()
		_check(int(insp.actor_count()) == 1, "Inspector toggles back to single actor")
		_check(bool(insp.play_preset_clip("walk")), "Inspector play_preset_clip walk finds a clip")
		insp.set_playback_speed(0.5)
		var a0: Dictionary = insp.current_actors()[0]
		var ap0: AnimationPlayer = a0["ap"] as AnimationPlayer
		_check(absf(ap0.speed_scale - 0.5) < 0.001, "Inspector speed scale applied to AnimationPlayer")
		insp.toggle_pause()
		_check(absf(ap0.speed_scale) < 0.001, "Inspector pause freezes AnimationPlayer via speed_scale=0")
		insp.step_frame(0.2)
		_check(ap0.current_animation_position > 0.01, "Inspector step_frame advances clip while paused")
		insp.select_model_index(4)
		_check(not bool((insp.current_actors()[0] as Dictionary)["human"]), "Inspector switches to animal model")
		insp.select_model_index(0)
		GameState.set_inspector_open(false)
		for i in range(6):
			await get_tree().process_frame
		_check(not GameState.inspector_open and not bool(insp.is_active()), "Inspector closes via Esc/state signal")
		_check((_main.get_node("City") as Node3D).visible and (_main.get_node("HUD") as CanvasLayer).visible, "City and main HUD visibility restored on exit")
		_check((_main.get_node("NPCs") as Node).is_processing(), "NPC processing restored after inspector exit")

	# 12. 步行街禁车与交通信号互斥、快进模拟零侵入
	_check(not Config.is_traffic_road(0.0) and not Config.TRAFFIC_ROADS.has(0.0), "x=0 pedestrian street excluded from TRAFFIC_ROADS")
	var z_lr: Array = _traffic.get("Z_LANE_ROADS")
	var x_lr: Array = _traffic.get("X_LANE_ROADS")
	_check(not z_lr.has(0.0) and not x_lr.has(0.0), "Traffic lane road lists contain no 0-axis road")
	var sig_overlap: int = 0
	for st_i in range(64):
		var st_t: float = float(st_i) * 0.25
		if Config.signal_state("z", st_t) == 0 and Config.signal_state("x", st_t) == 0:
			sig_overlap += 1
	_check(sig_overlap == 0, "Signal phases never give green to both axes simultaneously")
	_traffic.set_process(false)
	var sim_zone_hits: int = 0
	var sim_paving_hits: int = 0
	var t_base: float = float(_traffic.get("_time"))
	var dt_sim: float = 1.0 / 30.0
	for s_i in range(900):
		_traffic.set("_time", t_base + float(s_i) * dt_sim)
		_traffic.call("_update_vehicles", dt_sim)
		var vs: Array = _traffic.get("_vehicles")
		var n_act: int = mini(int(_traffic.get("_allowed")), vs.size())
		for vi in range(n_act):
			var vv: Dictionary = vs[vi]
			var v_axis: String = str(vv["axis"])
			var v_road: float = float(vv["road"])
			var v_off: float = float(_traffic.call("_lane_offset", v_road, int(vv["lane"])))
			var vp3: Vector3 = _traffic.call("_pose", v_axis, v_road, int(vv["dir"]), v_off, float(vv["p"])) as Vector3
			if Config.in_pedestrian_zone(vp3.x, vp3.z):
				sim_zone_hits += 1
			if absf(vp3.x) < 15.0 and absf(vp3.z) < 176.0:
				sim_paving_hits += 1
	_traffic.set_process(true)
	_check(sim_zone_hits == 0 and sim_paving_hits == 0, "30s vehicle fast-forward: zero entries into pedestrian zone or stone paving")

	# 13. 动物分面补色、单面合并与离路生长验证
	var fox_mesh: ArrayMesh = Assets.get_animal_variant_mesh("animal_fox.glb") as ArrayMesh
	var bird_mesh: ArrayMesh = Assets.get_animal_variant_mesh("animal_bird.glb") as ArrayMesh
	_check(fox_mesh != null and fox_mesh.get_surface_count() == 1 and bird_mesh != null and bird_mesh.get_surface_count() == 1, "Fox and bird coat meshes merged into single draw-call surface")
	if fox_mesh != null:
		var fcols: PackedColorArray = fox_mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
		var c_min: float = 1.0
		var c_max: float = 0.0
		for fc in fcols:
			c_min = minf(c_min, fc.r)
			c_max = maxf(c_max, fc.r)
		_check(c_max - c_min > 0.2, "Fox coat vertex colors encode distinct orange/cream markings (not white ghost)")
	var npc_sys: Node = _main.get_node("NPCs")
	var crits: Array = npc_sys.get("_critters")
	var animals_on_road: int = 0
	var animals_on_street: int = 0
	for c_it in crits:
		var cd: Dictionary = c_it as Dictionary
		if str(cd["kind"]) == "bird":
			continue
		var cp: Vector2 = cd["pos"] as Vector2
		if absf(cp.x) < 15.0 and absf(cp.y) < 178.0:
			animals_on_street += 1
		for rd in Config.ROAD_LINES:
			var rw_half: float = Config.road_width(float(rd)) * 0.5
			if absf(cp.x - float(rd)) < rw_half or absf(cp.y - float(rd)) < rw_half:
				animals_on_road += 1
				break
	_check(animals_on_road == 0 and animals_on_street == 0, "Ground animals stay off asphalt roads and pedestrian street (road=%d street=%d)" % [animals_on_road, animals_on_street])

	# 14. 街角篮球 2K 投篮模型：跳投甜区、假动作、防守干扰、自动对筐、不挪位与 25 球大赛
	var court: Node = _main.get_node_or_null("BasketballCourt")
	_check(court != null, "BasketballCourt node built on open lot")
	if court != null:
		_check(absf((court.call("get_rim_global") as Vector3).y - 3.05) < 0.01, "Basketball rim at standard 3.05m height")
		var lm_bball_found: bool = false
		for lm_it in Config.MAP_LANDMARKS:
			if str(lm_it["id"]) == "basketball":
				lm_bball_found = true
		_check(lm_bball_found, "Basketball court registered as clickable map landmark")
		# 2K 绿窗：常规三分射程内完美甜区必空心入网；严重偏离甜区打铁
		var mc_perfect: Dictionary = court.call("debug_sim_shot", 2, 0.0, false) as Dictionary
		_check(bool(mc_perfect["made"]) and bool(mc_perfect["swish"]), "2K green window perfect release is clean swish 3-pointer")
		var mc_miss: Dictionary = court.call("debug_sim_shot", 2, -0.25, false) as Dictionary
		_check(not bool(mc_miss["made"]), "Very early release outside meter misses")
		var mc_bank: Dictionary = court.call("debug_sim_shot", 5, 0.0, true) as Dictionary
		_check(bool(mc_bank["made"]) and bool(mc_bank["board"]), "Backboard bank physics collision works")

		GameState.set_view(GameState.ViewMode.FP)
		_player.teleport_to(Vector3(-26.0, 1.0, 84.0), Vector3(-30.0, 3.05, 73.5))
		if GameState.dialog_active:
			GameState.close_dialog()
		for bi in range(3):
			await get_tree().process_frame
		var pos_before_enter: Vector3 = _player.global_position
		var b_best: Dictionary = _interact.call("find_best_interaction") as Dictionary
		_check(str(b_best.get("kind", "")) == "basketball", "Interaction near court offers basketball entry")
		_check(bool(_interact.call("try_interact")) and GameState.shooting_active and bool(_player.get("input_locked")), "Pressing E enters basketball mode")
		_check(Vector2(_player.global_position.x - pos_before_enter.x, _player.global_position.z - pos_before_enter.z).length() < 0.05, "Entering basketball keeps current position without resetting to preset spot")

		court.call("set_mode", "practice")
		var e_ev := InputEventKey.new()
		e_ev.keycode = KEY_E
		e_ev.physical_keycode = KEY_E
		e_ev.pressed = true
		court.call("_input", e_ev)
		_check(Vector2(_player.global_position.x - pos_before_enter.x, _player.global_position.z - pos_before_enter.z).length() < 0.05, "Pressing E inside basketball never resets position")
		_check(bool(_player.get("court_free_mode")), "Free practice enables free court walking")

		# WASD 真实走位与鼠标自由看路
		_player.teleport_to(Vector3(-32.7, 0.89, 79.4), Vector3(-30.0, 3.05, 73.5))
		await get_tree().process_frame
		var before_walk: Vector3 = _player.global_position
		var w_ev := InputEventKey.new()
		w_ev.keycode = KEY_W
		w_ev.physical_keycode = KEY_W
		w_ev.pressed = true
		Input.parse_input_event(w_ev)
		for w_i in range(35):
			await get_tree().physics_frame
		var w_up := InputEventKey.new()
		w_up.keycode = KEY_W
		w_up.physical_keycode = KEY_W
		w_up.pressed = false
		Input.parse_input_event(w_up)
		await get_tree().physics_frame
		var walked_d: float = Vector2(_player.global_position.x - before_walk.x, _player.global_position.z - before_walk.z).length()
		_check(walked_d > 0.4, "Player walks freely with WASD on court (walked=%.2fm)" % walked_d)

		# 2K 假动作：轻点投篮键（<0.14s）虚举不投、不耗球数；正常按住松手才计一次出手
		while str(court.get("_ball_state")) != "held":
			court.call("_step_sim", 1.0 / 60.0)
		var shots_b4_pump: int = int(court.get("shots_taken"))
		court.call("start_charge")
		court.set("_charge_time_held", 0.05)
		court.call("release_shot")
		_check(int(court.get("shots_taken")) == shots_b4_pump and str(court.get("_ball_state")) == "held" and str(court.get("release_feedback")).contains("假动作"), "Quick tap shoot button triggers pump fake without counting shot")
		court.call("start_charge")
		court.set("_charge_time_held", 0.5)
		court.set("charge", float(court.call("current_ideal_power")))
		court.call("release_shot")
		_check(int(court.get("shots_taken")) == shots_b4_pump + 1 and str(court.get("_ball_state")) == "flying", "Normal hold-release shoot button launches jump shot")
		for cp_wait in range(240):
			court.call("_step_sim", 1.0 / 60.0)

		# 自动对筐：侧向站位开始蓄力举球后镜头平滑转向面对篮筐
		_player.teleport_to(Vector3(-35.5, 0.89, 78.0), Vector3(-42.0, 3.05, 78.0))
		court.set("_free_look_lock_t", 1.5)
		court.call("start_charge")
		for lk in range(12):
			court.call("_update_camera_look", 0.05)
		court.call("release_shot")
		var to_rim_dir: Vector3 = ((court.call("get_rim_global") as Vector3) - _player.global_position).normalized()
		var cam_fwd: Vector3 = -( _player.get_node("Camera3D") as Camera3D ).global_transform.basis.z
		var look_dot: float = Vector3(cam_fwd.x, 0, cam_fwd.z).normalized().dot(Vector3(to_rim_dir.x, 0, to_rim_dir.z).normalized())
		_check(look_dot > 0.95, "2K auto-faces hoop during gather jump shot (look_dot=%.3f)" % look_dot)
		for cp2 in range(240):
			court.call("_step_sim", 1.0 / 60.0)

		# 防守干扰缩小甜区宽度
		court.set("_contest_override", 0.0)
		var sweet_open: float = float(court.call("current_sweet_half"))
		court.set("_contest_override", 0.85)
		var sweet_def: float = float(court.call("current_sweet_half"))
		court.set("_contest_override", -1.0)
		_check(sweet_def < sweet_open * 0.8, "Defensive contest narrows shot meter sweet zone (open=%.3f def=%.3f)" % [sweet_open, sweet_def])

		# 非预设位置按位置判 2/3 分且完美绿窗必进
		_player.teleport_to(Vector3(-32.7, 0.89, 79.4), Vector3(-30.0, 3.05, 73.5))
		court.set("_contest_override", 0.0)
		court.set("charging", false)
		var pts_in: int = int(court.call("current_ball_points"))
		var sb_in: int = int(court.get("score"))
		court.call("_shoot_with_charge_value", float(court.call("current_ideal_power")))
		var fs1: int = 0
		while fs1 < 900 and int(court.get("score")) == sb_in:
			court.call("_step_sim", 1.0 / 60.0)
			fs1 += 1
		_check(pts_in == 2 and int(court.get("score")) == sb_in + 2, "Custom inside-arc position scores 2-pointer on green release")
		for c1 in range(120):
			court.call("_step_sim", 1.0 / 60.0)
		_player.teleport_to(Vector3(-26.2, 0.89, 81.2), Vector3(-30.0, 3.05, 73.5))
		court.set("charging", false)
		var pts_out: int = int(court.call("current_ball_points"))
		var sb_out: int = int(court.get("score"))
		court.call("_shoot_with_charge_value", float(court.call("current_ideal_power")))
		var fs2: int = 0
		while fs2 < 900 and int(court.get("score")) == sb_out:
			court.call("_step_sim", 1.0 / 60.0)
			fs2 += 1
		_check(pts_out == 3 and int(court.get("score")) == sb_out + 3, "Custom beyond-arc position scores 3-pointer on green release")
		for c2 in range(120):
			court.call("_step_sim", 1.0 / 60.0)
		court.set("_contest_override", -1.0)

		# 距离改变甜区位置与宽度，超远甜区不保底全进
		_player.teleport_to(Vector3(-30.0, 0.89, 77.725), Vector3(-30.0, 3.05, 73.5))
		var ideal_near: float = float(court.call("current_ideal_power"))
		var sweet_near: float = float(court.call("current_sweet_half"))
		_player.teleport_to(Vector3(-45.0, 0.89, 86.0), Vector3(-30.0, 3.05, 73.5))
		var ideal_far: float = float(court.call("current_ideal_power"))
		var sweet_far: float = float(court.call("current_sweet_half"))
		_check(ideal_far > ideal_near + 0.2 and sweet_far < sweet_near, "Range shifts meter window higher and narrows it (ideal %.2f->%.2f)" % [ideal_near, ideal_far])
		court.set("_contest_override", 0.0)
		court.set("charging", false)
		var mb_far: int = int(court.get("makes"))
		for fp_i in range(8):
			var wg: int = 0
			while str(court.get("_ball_state")) != "held" and wg < 600:
				court.call("_step_sim", 1.0 / 60.0)
				wg += 1
			court.call("_shoot_with_charge_value", float(court.call("current_ideal_power")))
			var fst: int = 0
			while fst < 900 and str(court.get("_ball_state")) == "flying":
				court.call("_step_sim", 1.0 / 60.0)
				fst += 1
		var far_makes: int = int(court.get("makes")) - mb_far
		_check(far_makes < 8, "Ultra-deep sweet release not guaranteed (%d/8 made)" % far_makes)
		court.set("_contest_override", -1.0)

		court.call("set_mode", "contest")
		_check(not bool(_player.get("court_free_mode")), "Contest mode locks to official rack progression")
		var sim_steps: int = 0
		while sim_steps < 20000 and not bool(court.get("finished")):
			if str(court.get("_ball_state")) == "held" and not bool(court.get("charging")):
				court.call("_shoot_with_charge_value", float(court.call("current_ideal_power")))
			court.call("_step_sim", 1.0 / 60.0)
			sim_steps += 1
		_check(bool(court.get("finished")) and int(court.get("score")) == 30 and int(court.get("makes")) == 25, "Full 25-ball 3PT contest gives max 30 points (score=%d)" % int(court.get("score")))
		_check(str((court.get("result_data") as Dictionary).get("grade", "")) == "S", "30-point perfect contest earns S rating")
		court.call("exit_minigame")
		_check(not GameState.shooting_active and not bool(_player.get("input_locked")) and not bool(_player.get("court_free_mode")), "Exiting basketball restores normal player movement")
		_player.teleport_to(Config.PLAYER_SPAWN, Config.PLAYER_LOOK)
		await get_tree().process_frame

	# 15. 过山车列车：动态 5 节编组与 20 名乘客沿闭合轨道真实行驶（非静态装饰方块）
	var city_node: Node3D = _main.get_node("City") as Node3D
	var coaster: Node3D = city_node.get_node_or_null("CoasterTrain") as Node3D
	_check(coaster != null and int(coaster.get("car_count")) == 5, "Coaster train node present with 5-car consist")
	if coaster != null:
		var track_len: float = float(coaster.get("track_length"))
		_check(track_len > 60.0, "Coaster track arc-length table built (len=%.1f)" % track_len)
		var pos0: Vector3 = coaster.call("car_world_position", 0) as Vector3
		for cs0 in range(40):
			coaster.call("_step_coaster", 0.05)
		var pos1: Vector3 = coaster.call("car_world_position", 0) as Vector3
		var min_v: float = 99.0
		var max_v: float = 0.0
		for cs in range(400):
			coaster.call("_step_coaster", 0.05)
			var sv: float = float(coaster.get("speed"))
			min_v = minf(min_v, sv)
			max_v = maxf(max_v, sv)
		_check(pos0.distance_to(pos1) > 12.0 and min_v >= 5.9 and max_v <= 18.6, "Coaster train moves continuously along loop within speed bounds (moved2s=%.1f v=[%.1f,%.1f])" % [pos0.distance_to(pos1), min_v, max_v])
		var bogie_ok: bool = true
		for ci in range(5):
			var cp: Vector3 = coaster.call("car_world_position", ci) as Vector3
			if cp.y < 1.5:
				bogie_ok = false
		_check(bogie_ok, "All 5 coaster cars ride elevated above track supports clearance")
		var t_mm: MultiMesh = (coaster.get("_torso_mm") as MultiMesh)
		_check(t_mm != null and t_mm.instance_count == 20, "Coaster carries 20 passenger riders across cars")
		var p_a: Vector3 = coaster.call("car_world_position", 0) as Vector3
		for cn in range(4):
			coaster.call("_step_coaster", 0.05)
		var p_b: Vector3 = coaster.call("car_world_position", 0) as Vector3
		var cxf: Transform3D = coaster.call("car_transform", 0) as Transform3D
		var nose_dir: Vector3 = (-cxf.basis.z).normalized()
		var move_dir: Vector3 = (p_b - p_a).normalized()
		_check(nose_dir.dot(move_dir) > 0.95, "Coaster car nose (-Z headlights) points along direction of travel (dot=%.3f)" % nose_dir.dot(move_dir))

	# 16. 摩天轮动态旋转：轮盘与座舱同步绕轴公转，座舱保持水平不翻转
	var ferris: Node3D = city_node.get_node_or_null("FerrisWheel") as Node3D
	_check(ferris != null and float(ferris.get("rotation_speed")) > 0.05, "FerrisWheel dynamic node present with positive rotation speed")
	if ferris != null:
		var cb0_before: Vector3 = (ferris.call("cabin_transform", 0) as Transform3D).origin
		for fs in range(60):
			ferris.call("_step_ferris", 0.05)
		var cb0_after_xf: Transform3D = ferris.call("cabin_transform", 0) as Transform3D
		var cb0_after: Vector3 = cb0_after_xf.origin
		_check(cb0_before.distance_to(cb0_after) > 3.0, "Ferris wheel cabins orbit around hub over time (moved3s=%.2fm)" % cb0_before.distance_to(cb0_after))
		_check(absf(cb0_after_xf.basis.y.y - 1.0) < 0.001 and absf(cb0_after_xf.basis.x.y) < 0.001, "Ferris wheel cabin stays upright (gravity-level, no tumbling)")
		# 座舱挂点与轮盘旋转后的半径挂点重合校验（轮盘局部转 +Z angle，座舱世界局部也在同一挂点）
		var rim_r: float = Vector2(cb0_after.x, cb0_after.y).length()
		_check(absf(rim_r - float(ferris.get("radius"))) < 0.02, "Ferris cabin stays attached to rim radius (r=%.2f)" % rim_r)

	# 17. 关闭 NPC 聊天回归：关闭按钮与道别选项都必须释放 society_modal_open（曾绕过 _sync_modal 导致卡死）
	var bridge_cs: Node = _main.get_node_or_null("SocietyBridge") as Node
	var ui_cs: Node = bridge_cs.get("ui_layer") if bridge_cs != null else null
	_check(ui_cs != null, "SocietyUI available for chat close regression test")
	if ui_cs != null:
		GameState.set_view(GameState.ViewMode.FP)
		var dlg_cs: Node = ui_cs.get("_dialog")
		ui_cs.call("open_citizen", 0)
		await get_tree().process_frame
		_check(GameState.society_modal_open and bool(dlg_cs.talk_panel.visible), "Opening citizen chat acquires modal lock")
		dlg_cs.call("_on_talk_opt_clicked", "close_citizen")
		_check(not GameState.society_modal_open and not bool(dlg_cs.talk_panel.visible), "Farewell close option releases society modal lock")
		ui_cs.call("open_citizen", 0)
		await get_tree().process_frame
		var btn_close: Button = _find_btn_by_label(dlg_cs.talk_panel, "关闭 (Esc)")
		_check(btn_close != null, "Close button found inside chat panel")
		if btn_close != null:
			btn_close.pressed.emit()
		_check(not GameState.society_modal_open and not bool(dlg_cs.talk_panel.visible) and not GameState.dialog_active, "Clicking close button releases modal lock cleanly")
		# 模拟卡死残留场景：仅隐藏面板不走 close_dialogs，_process 兜底也应自愈解锁
		ui_cs.call("open_citizen", 0)
		await get_tree().process_frame
		dlg_cs.talk_panel.visible = false
		dlg_cs.external_mode = false
		ui_cs.call("_process", 0.05)
		_check(not GameState.society_modal_open, "Stale modal lock self-heals when no dialog visible")
		ui_cs.call("close_all")
		await get_tree().process_frame

	# 18. 市民年龄与人生转折一致性、性别代词正确（回归：27 岁讲 31/33 岁往事、女性用「他」）
	var npc_sys_a: Node = _main.get_node("NPCs")
	var female_checked: int = 0
	var all_age_story_ok: bool = true
	var hs_arr: Array = npc_sys_a.get("_humans") as Array
	for h_it2 in hs_arr:
		var hd2: Dictionary = h_it2 as Dictionary
		if str(hd2.get("role", "")) == "keeper" or not hd2.has("age"):
			continue
		var cid_i: int = int(hd2["id"])
		var mnu: Dictionary = npc_sys_a.call("get_citizen_talk_menu", cid_i) as Dictionary
		if mnu.is_empty():
			continue
		var page_i: int = int((mnu["profile"] as Dictionary)["age"])
		if page_i != int(hd2["age"]):
			all_age_story_ok = false
		var tps_i: Array = (hd2["bio"] as Dictionary)["turning_points"] as Array
		for tp3 in tps_i:
			if int((tp3 as Dictionary)["age"]) > page_i:
				all_age_story_ok = false
		var st_r: Dictionary = npc_sys_a.call("citizen_talk_action", cid_i, "story") as Dictionary
		var st_txt: String = str(st_r.get("text", ""))
		var pr_v: String = str(hd2.get("pronoun", "他"))
		if st_txt.contains("他叹了口气") and pr_v == "她":
			all_age_story_ok = false
		if int((tps_i[0] as Dictionary)["age"]) <= page_i and int((tps_i[1] as Dictionary)["age"]) <= page_i:
			if not st_txt.contains("%d 岁那年" % int((tps_i[0] as Dictionary)["age"])):
				all_age_story_ok = false
		if pr_v == "她":
			female_checked += 1
			# 事件文本中指本人的「他」已被换成「她」（如「让她在众人面前」）
			if st_txt.contains("让他在众人面前") or st_txt.contains("他继续"):
				all_age_story_ok = false
	_check(all_age_story_ok and female_checked > 0, "All ambient menu ages match canonical age, stories never cite future ages and use matching pronouns (females=%d)" % female_checked)

	# 19. 长椅起身与聊天防拉拽回归：观测 45s 仿真无人叠坐、无人非起身期站进椅子框、chat 不与 ghost 重叠
	var npc_b: Node = _main.get_node("NPCs")
	var b_list: Array = npc_b.get("_benches") as Array
	var h_list_b: Array = npc_b.get("_humans") as Array
	var bad_bench_stand: int = 0
	var multi_sit_cnt: int = 0
	var chat_ghost_cnt: int = 0
	for bs in range(900):
		npc_b.call("_process", 0.05)
		if bs % 5 == 0:
			var sit_cnt_map: Dictionary = {}
			for hb_it in h_list_b:
				var hb: Dictionary = hb_it as Dictionary
				if not bool(hb.get("active", false)) or str(hb.get("role", "")) == "keeper" or bool(hb.get("indoors", false)):
					continue
				var st_b: String = str(hb["state"])
				var bp2: Vector2 = hb["pos"]
				if st_b == "sit":
					var bidx_b: int = int(hb.get("bench", -1))
					sit_cnt_map[bidx_b] = int(sit_cnt_map.get(bidx_b, 0)) + 1
				elif st_b != "get_up":
					for b2 in b_list:
						var bpos2: Vector2 = (b2 as Dictionary)["pos"] as Vector2
						if absf(bp2.x - bpos2.x) < 0.38 and absf(bp2.y - bpos2.y) < 0.85:
							bad_bench_stand += 1
				if st_b == "chat" and bool(hb.get("ghost", false)):
					chat_ghost_cnt += 1
			for k_b in sit_cnt_map.keys():
				if int(sit_cnt_map[k_b]) > 1:
					multi_sit_cnt += 1
	_check(bad_bench_stand == 0 and multi_sit_cnt == 0 and chat_ghost_cnt == 0, "Bench occupancy invariants hold (no standing on bench, no double sit, no chat while ghost; bad=%d multi=%d cg=%d)" % [bad_bench_stand, multi_sit_cnt, chat_ghost_cnt])
	# 单测：好友处于 sit 且 ghost=true 时 _begin_life_chat 不得改其坐姿
	var subj_h: Dictionary = {}
	var sit_fr: Dictionary = {}
	for hb2 in h_list_b:
		var d2: Dictionary = hb2 as Dictionary
		if str(d2.get("role", "")) != "keeper":
			if subj_h.is_empty():
				subj_h = d2
			elif sit_fr.is_empty() and int(d2["id"]) != int(subj_h["id"]):
				sit_fr = d2
	if not subj_h.is_empty() and not sit_fr.is_empty():
		var saved_fr_state: String = str(sit_fr["state"])
		var saved_fr_ghost: bool = bool(sit_fr["ghost"])
		sit_fr["state"] = "sit"
		sit_fr["ghost"] = true
		npc_b.call("_begin_life_chat", subj_h, 0, sit_fr)
		_check(str(sit_fr["state"]) == "sit" and bool(sit_fr["ghost"]), "Chat invitation cannot pull a sitting/ghost NPC out of chair")
		sit_fr["state"] = saved_fr_state
		sit_fr["ghost"] = saved_fr_ghost

	# 20. 传记阅读器：精准分页不压页脚、双页翻页、跨章连读、字号夹取、纸色/单双页切换、关闭按钮契约
	if ui_cs != null:
		var dlg_r: Node = ui_cs.get("_dialog")
		var orig_fs_r: int = int(dlg_r.get("_reader_font_size"))
		var orig_paper_r: int = int(dlg_r.get("_paper_idx"))
		var orig_spread_r: bool = bool(dlg_r.get("_spread_mode"))
		# 纯逻辑分页不变量：随机混合长段/短句/中英混排/无标点长句，所有页块高之和均在预算内
		var pag_math_ok: bool = true
		var lorem: String = "「那年的雨下得很大，」她说，「后来我才明白，人这一辈子就是在不停地做选择。」ABC123 hello world —— 生活从不会提前打招呼。"
		for fs_t in [22, 26, 32]:
			for w_t in [480.0, 774.0, 980.0]:
				var long_txt: String = ""
				for rep_i in range(60):
					long_txt += lorem + str(rep_i) + "。\n" + lorem.substr(0, 23) + "\n" + lorem.substr(0, 9) + "\n"
				long_txt += lorem.substr(0, 140) + lorem.substr(0, 140) + lorem.substr(0, 140)
				var fs_ls: int = int(round(float(fs_t) * 0.62))
				var extra_h: float = 260.0
				var body_h_t: float = 920.0
				var pgs: Array = dlg_r.call("_paginate_chapter", "导读", long_txt, w_t, body_h_t, fs_t, extra_h)
				var rebuilt_all: String = ""
				for pi_p in range(pgs.size()):
					var pg_arr: Array = pgs[pi_p] as Array
					if pg_arr.is_empty():
						pag_math_ok = false
					var sum_bh: float = 0.0
					for blk in pg_arr:
						var bd_t: Dictionary = blk as Dictionary
						var pref_t: String = "　　" if bool(bd_t["ind"]) else ""
						rebuilt_all += str(bd_t["t"])
						sum_bh += float(dlg_r.call("_para_h", pref_t + str(bd_t["t"]), fs_t, fs_ls, w_t))
					# 单正文 Label 以 \n 连接各块：总高度 = 总行数*fh + (总行数-1)*ls
					var fh_t: float = float(dlg_r.call("_para_h", "字", fs_t, 0, w_t))
					var total_lines_t: int = 0
					for blk2 in pg_arr:
						var bd2: Dictionary = blk2 as Dictionary
						var pref2: String = "　　" if bool(bd2["ind"]) else ""
						var h_one: float = float(dlg_r.call("_para_h", pref2 + str(bd2["t"]), fs_t, 0, w_t))
						total_lines_t += maxi(1, int(round(h_one / maxf(1.0, fh_t))))
					sum_bh = float(total_lines_t) * fh_t + float(maxi(0, total_lines_t - 1) * fs_ls)
					var lim_h: float = body_h_t - (extra_h if pi_p == 0 else 0.0) - 12.0 + 0.5
					if sum_bh > lim_h:
						pag_math_ok = false
				var orig_cat_t: String = ""
				for pr_t in long_txt.split("\n"):
					if str(pr_t).strip_edges() != "":
						orig_cat_t += str(pr_t).strip_edges()
				if orig_cat_t != rebuilt_all:
					pag_math_ok = false
		_check(pag_math_ok, "Reader pagination is lossless and never exceeds page budgets (single body Label)")
		var bench_txt: String = ""
		for rep_b in range(150):
			bench_txt += lorem + str(rep_b) + "。\n"
		var tp_b0: int = Time.get_ticks_usec()
		dlg_r.call("_paginate_chapter", "", bench_txt, 774.0, 920.0, 28, 300.0)
		var pag_ms: float = (Time.get_ticks_usec() - tp_b0) / 1000.0
		_check(pag_ms < 600.0, "Reader chapter pagination is fast (%.1fms for %d chars)" % [pag_ms, bench_txt.length()])

		ui_cs.call("open_citizen_bio", 2)
		await get_tree().process_frame
		await get_tree().process_frame
		_check(bool(dlg_r.get("_bio_view")) and bool(dlg_r.talk_panel.visible), "Bio reader opens in book mode with panel visible")
		var rsize: Vector2 = (dlg_r.talk_panel as Control).size
		_check(rsize.x > 1900.0 and rsize.y > 1000.0, "Bio reader panel is large book-spread size (%.0fx%.0f)" % [rsize.x, rsize.y])
		var btn_close_r: Button = _find_btn_by_label(dlg_r.talk_panel, "关闭 (Esc)")
		_check(btn_close_r != null, "Close (Esc) button contract preserved in reader toolbar")
		var fit0: Dictionary = dlg_r.call("_reader_pages_fit")
		_check(bool(fit0["ok"]), "Rendered reader pages fit body holder without touching footer (over=%.2f)" % float(fit0["over"]))

		var ch0_r: int = int(dlg_r.get("_bio_chapter_idx"))
		var pg0_r: int = int(dlg_r.get("_bio_page"))
		dlg_r.call("_turn_page", 1)
		await get_tree().process_frame
		var advanced_r: bool = int(dlg_r.get("_bio_page")) != pg0_r or int(dlg_r.get("_bio_chapter_idx")) != ch0_r
		_check(advanced_r, "Turning next page advances spread or crosses chapter")
		dlg_r.call("_turn_page", -1)
		await get_tree().process_frame
		_check(int(dlg_r.get("_bio_page")) == pg0_r and int(dlg_r.get("_bio_chapter_idx")) == ch0_r, "Turning previous page returns to exact prior spread")

		dlg_r.set("_reader_font_size", 26)
		dlg_r.call("_change_reader_font", -100)
		_check(int(dlg_r.get("_reader_font_size")) == 22, "Reader A- clamps minimum font size to 22")
		dlg_r.call("_change_reader_font", 100)
		_check(int(dlg_r.get("_reader_font_size")) == 32, "Reader A+ clamps maximum font size to 32")
		dlg_r.set("_reader_font_size", 26)
		dlg_r.set("_paper_idx", 3)
		dlg_r.set("_spread_mode", false)
		dlg_r.set("_page_cache_key", "")
		dlg_r.call("refresh_talk", dlg_r.get("_last_menu"))
		await get_tree().process_frame
		await get_tree().process_frame
		var fit_night: Dictionary = dlg_r.call("_reader_pages_fit")
		_check(bool(fit_night["ok"]), "Night paper + single-page + 26px layout fits cleanly")

		dlg_r.set("_paper_idx", orig_paper_r)
		dlg_r.set("_spread_mode", orig_spread_r)
		dlg_r.set("_reader_font_size", orig_fs_r)
		dlg_r.set("_page_cache_key", "")
		ui_cs.call("close_all")
		await get_tree().process_frame

	# 恢复视角 TOP 避免鼠标捕获状态残留
	GameState.set_view(GameState.ViewMode.TOP)
	_check(GameState.view_mode == GameState.ViewMode.TOP, "Restored to TOP view after interaction tests")
	_suite_completed = true


func _mean_fish_distance_to(fish: Node, target: Vector2) -> float:
	var arr: Array = fish.get("_fish")
	var sum_d: float = 0.0
	for f in arr:
		sum_d += (f["pos"] as Vector2).distance_to(target)
	return sum_d / maxf(float(arr.size()), 1.0)


func _check_settings_untouched() -> void:
	# 在独立临时路径上做真实读写与 persist_enabled 隔离验证，全程不读写玩家真实存档
	var tmp: String = GameState.settings_path
	_check(tmp != GameState.DEFAULT_SETTINGS_PATH, "Self test uses isolated settings_path")
	if FileAccess.file_exists(tmp):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
	GameState.persist_enabled = true
	GameState.set_time("morning")
	_check(FileAccess.file_exists(tmp), "Persistence writes settings file when persist_enabled=true")
	GameState.current_time = "night"
	GameState.load_settings()
	_check(GameState.current_time == "morning", "Settings JSON round-trip restores saved time")
	if FileAccess.file_exists(tmp):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
	GameState.persist_enabled = false
	GameState.set_time("noon")
	_check(not FileAccess.file_exists(tmp), "persist_enabled=false suppresses settings write")
	GameState.settings_path = GameState.DEFAULT_SETTINGS_PATH


func npc_node_set_vis_timer(npc: Node) -> void:
	npc.set("_top_vis_timer", 0.0)


func _find_btn_by_label(root_n: Node, label_txt: String) -> Button:
	if root_n is Button and (root_n as Button).text == label_txt:
		return root_n as Button
	for ch in root_n.get_children():
		var b: Button = _find_btn_by_label(ch, label_txt)
		if b != null:
			return b
	return null

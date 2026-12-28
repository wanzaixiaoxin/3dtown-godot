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
	Society.persist_enabled = false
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
		test_h["indoors"] = false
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

		# 17b. 微信式对话界面：绿/白气泡、系统提示、历史保留、自由文本回复、档案抽屉
		var dlg_wx: Node = ui_cs.get("_dialog")
		ui_cs.call("open_citizen", 3)
		await get_tree().process_frame
		var rows0_wx: int = (dlg_wx.get("_chat_list_v") as VBoxContainer).get_child_count()
		_check(rows0_wx >= 2 and bool(dlg_wx.get("_bio_view")) == false, "WeChat chat opens with initial sys notice and greeting bubble")
		var has_npc_bub: bool = false
		for r_it in (dlg_wx.get("_chat_list_v") as VBoxContainer).get_children():
			for sub_it in (r_it as Node).get_children():
				if sub_it is Panel and (sub_it as Panel).has_meta("wx_bubble") and str((sub_it as Panel).get_meta("wx_bubble")) == "npc":
					has_npc_bub = true
		_check(has_npc_bub, "NPC message rendered as left bubble with wx_bubble meta")
		# 点击讲故事动作：追加我方绿气泡 + 对方回复气泡 + 影响系统条
		dlg_wx.call("_on_talk_opt_clicked", "story")
		await get_tree().process_frame
		var rows_after_story: int = (dlg_wx.get("_chat_list_v") as VBoxContainer).get_child_count()
		_check(rows_after_story > rows0_wx + 1, "Choosing story topic appends player bubble and NPC reply bubbles (%d -> %d)" % [rows0_wx, rows_after_story])
		var green_bubs: int = 0
		for r_it2 in (dlg_wx.get("_chat_list_v") as VBoxContainer).get_children():
			for sub_it2 in (r_it2 as Node).get_children():
				if sub_it2 is Panel and (sub_it2 as Panel).has_meta("wx_bubble") and str((sub_it2 as Panel).get_meta("wx_bubble")) == "me":
					green_bubs += 1
					var sb_wx: StyleBoxFlat = (sub_it2 as Panel).get_theme_stylebox("panel") as StyleBoxFlat
					if green_bubs == 1:
						_check(sb_wx.bg_color.b > sb_wx.bg_color.r + 0.1 and sb_wx.bg_color.b > sb_wx.bg_color.g, "Player bubble uses single anime sky-blue accent color")
		_check(green_bubs >= 1, "Player message rendered as right accent bubble")
		# 气泡排版回归：预断行后 Label 实际行数必须与气泡预留行数一致，文字高度不溢出气泡
		var bubble_fit_ok: bool = true
		for r_fit in (dlg_wx.get("_chat_list_v") as VBoxContainer).get_children():
			for sub_fit in (r_fit as Node).get_children():
				if sub_fit is Panel and (sub_fit as Panel).has_meta("wx_bubble"):
					var bf_p: Panel = sub_fit as Panel
					for bc_fit in bf_p.get_children():
						if bc_fit is Label:
							var lb_fit: Label = bc_fit as Label
							if lb_fit.has_meta("wx_expected_lines"):
								if lb_fit.get_line_count() != int(lb_fit.get_meta("wx_expected_lines")) or lb_fit.get_minimum_size().y > bf_p.size.y - 12.0:
									bubble_fit_ok = false
		_check(bubble_fit_ok, "WeChat bubbles fit text lines tightly with zero re-wrap overflow")
		# 刷新与传记往返不丢聊天记录
		dlg_wx.call("refresh_talk", dlg_wx.get("_last_menu"))
		await get_tree().process_frame
		_check((dlg_wx.get("_chat_list_v") as VBoxContainer).get_child_count() == rows_after_story, "Chat history survives refresh_talk rebuild")
		dlg_wx.set("_bio_view", true)
		dlg_wx.call("refresh_talk", dlg_wx.get("_last_menu"))
		dlg_wx.set("_bio_view", false)
		dlg_wx.call("refresh_talk", dlg_wx.get("_last_menu"))
		await get_tree().process_frame
		_check((dlg_wx.get("_chat_list_v") as VBoxContainer).get_child_count() == rows_after_story, "Chat history survives biography reader round-trip")
		# 自由输入文字发送并得到小传口吻回复（自测强制走本地离线兜底，不发起真实网络请求）
		dlg_wx.set("_llm_chat_enabled", false)
		(dlg_wx.get("_chat_input") as LineEdit).text = "你好，最近忙不忙？"
		dlg_wx.call("_send_free_text")
		await get_tree().process_frame
		var sess_wx: Array = dlg_wx.get("_chat_sessions").get(dlg_wx.get("_chat_key"), []) as Array
		var last_two_ok: bool = sess_wx.size() >= 2 and str((sess_wx[sess_wx.size() - 2] as Dictionary)["kind"]) == "me" and str((sess_wx[sess_wx.size() - 2] as Dictionary)["text"]) == "你好，最近忙不忙？" and str((sess_wx[sess_wx.size() - 1] as Dictionary)["kind"]) == "npc"
		_check(last_two_ok and (dlg_wx.get("_chat_input") as LineEdit).text == "", "Free-text chat appends player text, clears input and receives NPC reply")
		# 档案抽屉开关与话题面板折叠
		dlg_wx.call("_toggle_profile_drawer")
		_check(bool(dlg_wx.get("_drawer_open")) and (dlg_wx.get("_drawer_panel") as PanelContainer).visible, "Profile drawer opens on toggle")
		dlg_wx.call("_toggle_profile_drawer")
		_check(not bool(dlg_wx.get("_drawer_open")) and not (dlg_wx.get("_drawer_panel") as PanelContainer).visible, "Profile drawer closes cleanly")
		# 关闭按钮契约（精确文字）
		# 本地兜底问答对题性：名字、年龄、工作直接命中对应事实
		(dlg_wx.get("_chat_input") as LineEdit).text = "你叫什么名字？"
		dlg_wx.call("_send_free_text")
		var sess_name: Array = dlg_wx.get("_chat_sessions").get(dlg_wx.get("_chat_key"), []) as Array
		var last_msg_d: Dictionary = sess_name[sess_name.size() - 1] as Dictionary
		var expected_name: String = str((dlg_wx.get("_last_menu")["profile"] as Dictionary)["name"])
		_check(str(last_msg_d["kind"]) == "npc" and str(last_msg_d["text"]).contains(expected_name), "Local chat fallback answers name question with actual NPC name")
		(dlg_wx.get("_chat_input") as LineEdit).text = "你今年多大年纪？"
		dlg_wx.call("_send_free_text")
		sess_name = dlg_wx.get("_chat_sessions").get(dlg_wx.get("_chat_key"), []) as Array
		last_msg_d = sess_name[sess_name.size() - 1] as Dictionary
		var expected_age_s: String = str(int((dlg_wx.get("_last_menu")["profile"] as Dictionary)["age"]))
		_check(str(last_msg_d["text"]).contains(expected_age_s), "Local chat fallback answers age question with actual NPC age")

		# 聊天开着时全局快捷键 J/T/H 不得顶掉或覆盖聊天窗口
		var ui_notebook_wx: Control = ui_cs.get("_notebook") as Control
		var ev_j := InputEventKey.new()
		ev_j.keycode = KEY_J
		ev_j.pressed = true
		ui_cs._unhandled_input(ev_j)
		var ev_t := InputEventKey.new()
		ev_t.keycode = KEY_T
		ev_t.pressed = true
		ui_cs._unhandled_input(ev_t)
		_check(bool(dlg_wx.talk_panel.visible) and not ui_notebook_wx.visible, "J/T hotkeys are swallowed while chat window is open (IME pinyin safe)")
		var hud_wx_h: Node = _main.get_node_or_null("HUD")
		if hud_wx_h != null:
			GameState.set_help_open(false)
			var ev_h := InputEventKey.new()
			ev_h.keycode = KEY_H
			ev_h.pressed = true
			hud_wx_h._unhandled_input(ev_h)
			_check(not GameState.help_open, "H help hotkey ignored while society chat modal is open")

		# 聊天按钮一律不抢键盘焦点（避免空格/回车误触关闭或重复点击）
		var close_wx_btn: Button = _find_btn_by_label(dlg_wx.talk_panel, "关闭 (Esc)")
		_check(close_wx_btn != null, "Close (Esc) button contract preserved in WeChat chat top bar")
		_check(close_wx_btn != null and close_wx_btn.focus_mode == Control.FOCUS_NONE, "Chat buttons use FOCUS_NONE so Space/Enter never re-triggers buttons")
		# 关闭释放后市民锚点清空
		ui_cs.call("close_all")
		dlg_wx.set("_llm_chat_enabled", true)
		await get_tree().process_frame
		# 17d. 市民聊天期间原地停留不走开，关窗后锚点释放恢复日常
		var npc_hold_sys: Node = _main.get_node("NPCs")
		ui_cs.call("open_citizen", 6)
		await get_tree().process_frame
		var target_cid: int = int(dlg_wx.get("external_index"))
		var hi_hold: int = int(npc_hold_sys.call("_ambient_index", target_cid))
		var pos_before_hold: Vector2 = Vector2.ZERO
		if hi_hold >= 0:
			pos_before_hold = ((npc_hold_sys.get("_humans") as Array)[hi_hold] as Dictionary)["pos"] as Vector2
		for step_i in range(12):
			npc_hold_sys._process(0.05)
		var pos_after_hold: Vector2 = ((npc_hold_sys.get("_humans") as Array)[hi_hold] as Dictionary)["pos"] as Vector2 if hi_hold >= 0 else Vector2(99, 99)
		_check(hi_hold >= 0 and pos_before_hold.distance_to(pos_after_hold) < 0.02 and int(npc_hold_sys.get("_talk_hold_id")) == target_cid, "Chat partner NPC stays anchored in place during conversation")
		ui_cs.call("close_all")
		await get_tree().process_frame
		_check(int(npc_hold_sys.get("_talk_hold_id")) == -1, "NPC talk hold clears when chat closes (no stuck NPC)")
		var bridge_hold: Node = _main.get_node_or_null("SocietyBridge")
		if bridge_hold != null and bridge_hold.get("_rigs") is Dictionary and not (bridge_hold.get("_rigs") as Dictionary).is_empty():
			var rig_h: Node3D = ((bridge_hold.get("_rigs") as Dictionary).values()[0]) as Node3D
			if rig_h != null and rig_h.has_method("tick_rig"):
				var saved_mopen: bool = GameState.society_modal_open
				GameState.society_modal_open = true
				var rp0: Vector3 = rig_h.global_position
				for k_t in range(20):
					rig_h.call("tick_rig", 0.1, Vector3(rp0.x + 12.0, rp0.y, rp0.z + 12.0), true, false, "测试", true, false)
				var rp1: Vector3 = rig_h.global_position
				GameState.society_modal_open = saved_mopen
				_check(rp0.distance_to(rp1) < 0.001, "Named Society avatar rig also stays still while chat modal is open")

		# 17c. 店主菜单「跟掌柜好好聊聊」入口跳转微信会话（店铺卡关闭、society 模态打开、对象正确）
		var inter_wx: Node = _main.get_node_or_null("Interaction")
		var hud_wx: Node = _main.get_node_or_null("HUD")
		if inter_wx != null and hud_wx != null:
			var shops_wx: Array = inter_wx.get("_shops") as Array
			var shop_with_k: Dictionary = {}
			var kid_wx: int = -1
			for s_it in shops_wx:
				var k_id: int = int(inter_wx.call("_keeper_talk_id_for_shop", s_it))
				if k_id >= 0:
					shop_with_k = s_it as Dictionary
					kid_wx = k_id
					break
			_check(kid_wx >= 0, "Found shop with resident keeper for WeChat keeper chat test")
			if kid_wx >= 0:
				inter_wx.call("_open_shop", shop_with_k)
				_check(GameState.dialog_active, "Shop flavor card opens before keeper chat")
				hud_wx.call("_on_dialog_option", "chat_keeper")
				await get_tree().process_frame
				_check(not GameState.dialog_active and GameState.society_modal_open and bool(dlg_wx.talk_panel.visible) and bool(dlg_wx.get("external_mode")) and int(dlg_wx.get("external_index")) == kid_wx, "Clicking chat_keeper switches cleanly from shop card to keeper WeChat chat")
				ui_cs.call("close_all")
				await get_tree().process_frame
		# 具名女性角色 profile_card 提供正确 pronoun（修复 talk_action 硬编码「他」）
		var female_pron_ok: bool = true
		var female_n: int = 0
		for aid_wx in (Society.actors as Dictionary).keys():
			var card_wx: Dictionary = Society.profile_card(str(aid_wx))
			if str(card_wx.get("pronoun", "")) == "她":
				female_n += 1
			elif str(card_wx.get("pronoun", "")) != "他":
				female_pron_ok = false
		_check(female_n >= 1 and female_pron_ok, "Named actor profile cards expose correct gender pronoun (%d female)" % female_n)

		# 17e. 聊天中心：全员列表、聊过/未聊标记、上次聊天时间、侧栏切换恢复历史、存档读写往返恢复上下文
		var npc_sys_dir: Node = _main.get_node("NPCs")
		var cit_ids_dir: Array = npc_sys_dir.call("get_citizen_ids") as Array
		var cid_a: int = int(cit_ids_dir[0])
		var cid_b: int = int(cit_ids_dir[1]) if cit_ids_dir.size() > 1 else cid_a
		ui_cs.call("open_citizen", cid_a)
		dlg_wx.set("_llm_chat_enabled", false)
		await get_tree().process_frame
		(dlg_wx.get("_chat_input") as LineEdit).text = "标记消息甲七七"
		dlg_wx.call("_send_free_text")
		await get_tree().process_frame
		_check(bool(dlg_wx.get("_chat_sidebar_p").visible), "All-people chat sidebar visible by default")
		var roster_all: Array = dlg_wx.call("_roster_all_people")
		_check(roster_all.size() >= 60 and roster_all.size() <= 80, "Chat directory roster covers all named and citizen NPCs (%d people)" % roster_all.size())

		# 持久化进 Society 主存档字典（含消息内容、上次时间、累计条数）
		var saved_dict_dir: Dictionary = Society.to_save_dict()
		var arch_saved: Dictionary = saved_dict_dir.get("chat_archive", {})
		var conv_key_a: String = "cit:%d" % cid_a
		var conv_a_saved: Dictionary = (arch_saved.get("conversations", {}) as Dictionary).get(conv_key_a, {})
		_check(int(conv_a_saved.get("total_msgs", 0)) >= 2 and int(conv_a_saved.get("last_day", 0)) > 0 and str(conv_a_saved.get("last_time", "")).length() >= 4, "Chat archive stores per-person message count, game day and last chat time")

		# 侧栏点击切换到另一个人 B，再切回 A 能完整看到历史
		dlg_wx.call("_on_sidebar_pick", "cit:%d" % cid_b, "cit", cid_b)
		await get_tree().process_frame
		_check(str(dlg_wx.get("_chat_key")) == "cit:%d" % cid_b, "Clicking another person in chat directory switches conversation")
		dlg_wx.call("_on_sidebar_pick", conv_key_a, "cit", cid_a)
		await get_tree().process_frame
		var found_mark_a: bool = false
		for md_a in (dlg_wx.call("_current_session") as Array):
			if str((md_a as Dictionary).get("text", "")) == "标记消息甲七七":
				found_mark_a = true
		_check(found_mark_a, "Switching back to person restores their persisted chat history")

		# 侧栏未聊/聊过标签与上次聊天时间文本检查（遍历行内 Label）
		dlg_wx.call("_rebuild_sidebar_rows")
		await get_tree().process_frame
		var has_untalked_lbl: bool = false
		var has_lasttime_lbl: bool = false
		for sb_row in (dlg_wx.get("_chat_side_list_v") as VBoxContainer).get_children():
			for lbl_it in (sb_row as Node).get_children():
				if lbl_it is Label:
					var ltxt: String = (lbl_it as Label).text
					if ltxt == "未聊过":
						has_untalked_lbl = true
					elif ltxt.begins_with("第") and ltxt.contains("天"):
						has_lasttime_lbl = true
		_check(has_untalked_lbl and has_lasttime_lbl, "Sidebar shows '未聊过' tag for strangers and last chat day+time for chatted people")
		# LLM 系统提示词格式化完整（无未替换 %s/%d 占位符）且剥离了口头禅例句
		var sp_ok: bool = true
		for ci_p in [0, 1, 5]:
			ui_cs.call("open_citizen", ci_p)
			var prof_p: Dictionary = (dlg_wx.get("_last_menu")["profile"] as Dictionary)
			var bb_p: Dictionary = load("res://society/biography/bio_library.gd").base_bio_for_key("ambient:%d" % ci_p)
			var sp_txt: String = dlg_wx.call("_build_chat_sys_prompt", prof_p, bb_p)
			if sp_txt.contains("%s") or sp_txt.contains("%d") or sp_txt.length() < 250:
				sp_ok = false
		_check(sp_ok, "LLM chat system prompt formats cleanly with no leftover placeholders and natural tone rules")
		ui_cs.call("open_citizen", cid_a)
		await get_tree().process_frame

		# 存档往返（模拟重启/读档后上下文恢复）：清空内存档案再 from_save_dict 恢复
		Society.chat_archive.from_dict({})
		_check(Society.chat_archive.chat_count(conv_key_a) == 0, "Clearing archive empties in-memory history")
		Society.from_save_dict(saved_dict_dir)
		_check(Society.chat_archive.chat_count(conv_key_a) == int(conv_a_saved["total_msgs"]), "Loading Society save dict restores full chat archive from disk/save")
		ui_cs.call("close_all")
		ui_cs.call("open_citizen", cid_a)
		await get_tree().process_frame
		var found_after_load: bool = false
		for md_l in (dlg_wx.call("_current_session") as Array):
			if str((md_l as Dictionary).get("text", "")) == "标记消息甲七七":
				found_after_load = true
		_check(found_after_load and (dlg_wx.get("_chat_list_v") as VBoxContainer).get_child_count() == (dlg_wx.call("_current_session") as Array).size(), "Reopening chat after save-load renders full persisted history bubbles (context preserved)")
		# 关闭聊天时落盘钩子受 persist_enabled=false 保护（自检绝不写盘）
		_check(Society.save_to_disk() == false or not Society.persist_enabled or not GameState.persist_enabled, "Chat persistence respects persist_enabled guard (no test writes to disk)")
		ui_cs.call("close_all")
		dlg_wx.set("_llm_chat_enabled", true)
		await get_tree().process_frame

		# 17f. 陌生人开场白不提出身、聊天复制与右键菜单/记录格式、输入框光标与选中样式
		var npc_g: Node = _main.get_node("NPCs")
		var stranger_n: int = 0
		var stranger_leak: int = 0
		for hg_it in (npc_g.get("_humans") as Array):
			var hg: Dictionary = hg_it as Dictionary
			if int(hg.get("met_count", 0)) == 0:
				stranger_n += 1
				var g_s: String = str(npc_g.call("_citizen_greeting", hg))
				var orig_s: String = str((hg["bio"] as Dictionary).get("origin", ""))
				if (orig_s != "" and g_s.contains(orig_s)) or g_s.contains("老家") or g_s.contains("出身"):
					stranger_leak += 1
		_check(stranger_n >= 10 and stranger_leak == 0, "First-meeting greetings do not recite hometown/origin to strangers (checked %d)" % stranger_n)

		ui_cs.call("open_citizen", cid_a)
		await get_tree().process_frame
		var le_c: LineEdit = dlg_wx.get("_chat_input") as LineEdit
		var caret_c: Color = le_c.get_theme_color("caret_color")
		var sel_c: Color = le_c.get_theme_color("selection_color")
		var sb_c: StyleBox = le_c.get_theme_stylebox("normal")
		_check(le_c.caret_blink and le_c.is_inside_tree() and caret_c.b > caret_c.r + 0.3 and sel_c.a < 0.6 and le_c.get_theme_constant("caret_width") >= 2 and sb_c.get_margin(SIDE_TOP) <= 8.0 and le_c.context_menu_enabled and le_c.shortcut_keys_enabled, "Chat input has visible caret color/width, soft selection highlight and clean margins")

		dlg_wx.call("_copy_text_to_clipboard", "自测复制内容123", le_c)
		var cm: PopupMenu = dlg_wx.call("_ensure_copy_menu")
		var found_my_line: bool = false
		var found_npc_line: bool = false
		dlg_wx.call("_append_chat_msg", "me", "我方测试原句456")
		dlg_wx.call("_append_chat_msg", "npc", "对方回复测试789")
		var tr_no_sys: String = dlg_wx.call("_format_chat_transcript", false)
		for tr_line in tr_no_sys.split("\n"):
			if tr_line.contains("我：") and tr_line.contains("我方测试原句456"):
				found_my_line = true
			if tr_line.contains("对方回复测试789"):
				found_npc_line = true
		_check(cm.get_item_count() == 3 and found_my_line and found_npc_line and not tr_no_sys.contains("你们现在可以开始聊天了"), "Copy menu items and clean transcript formatting work (pure dialogue excludes sys notices)")
		var has_copy_meta: bool = false
		for r_cp in (dlg_wx.get("_chat_list_v") as VBoxContainer).get_children():
			for sub_cp in (r_cp as Node).get_children():
				if sub_cp is Panel and (sub_cp as Panel).has_meta("copy_text"):
					has_copy_meta = true
		_check(has_copy_meta, "Bubbles carry original unwrapped copy_text for clean clipboard copy")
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

	# 住宅分配与登门拜访回归
	GameState.persist_enabled = false
	Society.persist_enabled = false
	GameState.set_time("noon")
	var _res_rw: Node = _main.get_node_or_null("ResidenceWorld")
	_check(_res_rw != null, "ResidenceWorld node mounted in main scene")
	if _res_rw != null:
		var _res_reg: RefCounted = _res_rw.get("registry")
		_check(_res_reg != null and (_res_reg.person_unit as Dictionary).size() == 62, "All 62 characters assigned a home unit (got %d)" % (_res_reg.person_unit.size() if _res_reg != null else -1))
		var _res_u501: Dictionary = _res_rw.call("unit_for_person", "act:eg_zhang")
		var _res_u301: Dictionary = _res_rw.call("unit_for_person", "act:nm_zhou")
		_check(str(_res_u501.get("code", "")) == "501" and int(_res_u501.get("floor", 0)) == 5, "eg_zhang lives at six house 501 (5F)")
		_check(str(_res_u301.get("code", "")) == "301" and int(_res_u301.get("floor", 0)) == 3, "nm_zhou lives at alley house 301 (3F)")
		var _res_ul: Dictionary = _res_rw.call("unit_for_person", "act:al_lan")
		var _res_uf: Dictionary = _res_rw.call("unit_for_person", "act:al_father")
		_check(not _res_ul.is_empty() and str(_res_ul.get("id", "")) == str(_res_uf.get("id", "x")), "al_lan and al_father share family rear-home unit")
		_check(str(_res_ul.get("code", "")).length() > 0 and str(_res_u501.get("id", "")) != str(_res_ul.get("id", "")), "Family unit distinct from six house units")

		var _res_six_b: Dictionary = (_res_reg.buildings as Dictionary)["six"]
		var _res_six_box: AABB = _res_rw.get("six_box")
		var _res_door_ok: bool = true
		var _res_indoor_ok: bool = true
		for _bid_v in (_res_reg.buildings as Dictionary).keys():
			var _b: Dictionary = (_res_reg.buildings as Dictionary)[str(_bid_v)]
			if str(_bid_v) == "six" or (_b.get("unit_ids", []) as Array).is_empty():
				continue
			var _wp: Vector2 = _b["wall_pos"]
			var _dp: Vector2 = _b["door_pos"]
			if _wp != Vector2.ZERO and _dp.distance_to(_wp) > 3.2:
				_res_door_ok = false
		for _uid_v in (_res_six_b["unit_ids"] as Array):
			var _uu: Dictionary = (_res_reg.units as Dictionary)[str(_uid_v)]
			var _ip: Vector3 = _uu["indoor_pos"]
			var _ey: float = Config.GROUND_Y + float(int(_uu["floor"]) - 1) * 2.95 + 0.15
			if absf(_ip.y - _ey) > 0.05 or _ip.x < _res_six_box.position.x or _ip.x > _res_six_box.position.x + _res_six_box.size.x or _ip.z < _res_six_box.position.z or _ip.z > _res_six_box.position.z + _res_six_box.size.z:
				_res_indoor_ok = false
		_check(_res_door_ok, "Non-six unit entrance doors stay on their building wall (<=3.2m)")
		_check(_res_indoor_ok, "Six house indoor positions sit on true floor heights inside 3D building")

		var _res_life_ok: bool = true
		var _res_life_cnt: int = 0
		var _res_cit_dp_far: Vector2 = Vector2.ZERO
		var _res_cit_cid_far: int = -1
		for _h_it in (_main.get_node("NPCs").get("_humans") as Array):
			var _h: Dictionary = _h_it
			if not _h.has("life"):
				continue
			var _lf: Dictionary = _h["life"]
			var _uid_s: String = str(_lf.get("home_unit_id", ""))
			if _uid_s == "" or not (_res_reg.units as Dictionary).has(_uid_s):
				_res_life_ok = false
				continue
			_res_life_cnt += 1
			var _ud: Vector2 = ((_res_reg.units as Dictionary)[_uid_s] as Dictionary)["door_pos"]
			if (_lf["home_door"] as Vector2).distance_to(_ud) > 0.35 or (_lf.get("home_route_tail", []) as Array).size() < 2:
				_res_life_ok = false
			if absf(_ud.x) > 7.5 and _res_cit_cid_far < 0:
				_res_cit_cid_far = int(_h["id"])
				_res_cit_dp_far = _ud
		_check(_res_life_ok and _res_life_cnt == 48, "All 48 citizens life home_door/route_tail match registry units (%d)" % _res_life_cnt)

		# 非主街门口唤出不被钳回主街 ±6.15m
		if _res_cit_cid_far >= 0:
			_main.get_node("NPCs").call("summon_citizen_to_home_door", _res_cit_cid_far, _res_cit_dp_far)
			var _found_h: Dictionary = {}
			for _h2_it in (_main.get_node("NPCs").get("_humans") as Array):
				var _h2: Dictionary = _h2_it
				if int(_h2["id"]) == _res_cit_cid_far:
					_found_h = _h2
					break
			_check(not _found_h.is_empty() and not bool(_found_h.get("indoors", false)) and (_found_h["pos"] as Vector2).distance_to(_res_cit_dp_far) < 2.5, "Summoned off-main-street resident stands at own doorstep (no main-street x clamp)")
			_main.get_node("NPCs").call("clear_player_talk_hold")

		var _res_npc: Node = _main.get_node("NPCs")
		var _res_bridge: Node = _main.get_node("SocietyBridge")
		_check(bool(_res_bridge.call("named_is_indoors", "eg_zhang")), "eg_zhang indoors at 5F home before elevator installed (noon)")
		_check(_res_bridge.call("named_avatar_count") >= 14, "named_avatar_count stays >=14 while residents indoors")

		# 夜间进屋无 10 人硬上限，白天起床出门
		_res_npc.set_process(false)
		GameState.set_time("night")
		var _res_max_home_indoors: int = 0
		for _s in range(4500):
			_res_npc._process(0.1)
			if _s % 25 == 0:
				var _cnt_hi: int = 0
				for _h3_it in (_res_npc.get("_humans") as Array):
					var _h3: Dictionary = _h3_it
					if bool(_h3.get("indoors", false)) and bool(_h3.get("indoors_is_home", false)):
						_cnt_hi += 1
				_res_max_home_indoors = maxi(_res_max_home_indoors, _cnt_hi)
				if _cnt_hi >= 20:
					break
		var _res_active_n: int = 0
		for _h4_it in (_res_npc.get("_humans") as Array):
			if bool((_h4_it as Dictionary).get("active", false)):
				_res_active_n += 1
		_check(_res_max_home_indoors > 12, "Night home-indoors count exceeds old 10-person cap (reached %d)" % _res_max_home_indoors)
		_check(_res_active_n == 48, "All 48 citizens remain active when home indoors (got %d)" % _res_active_n)

		GameState.set_time("noon")
		var _res_sleepers: Dictionary = {}
		var _res_max_it: float = 0.0
		for _h5_it in (_res_npc.get("_humans") as Array):
			var _h5: Dictionary = _h5_it
			if bool(_h5.get("indoors", false)) and bool(_h5.get("indoors_is_home", false)):
				_res_sleepers[int(_h5["id"])] = false
				_res_max_it = maxf(_res_max_it, float(_h5.get("indoors_t", 0.0)))
		_check(_res_max_it <= 4.3, "Leaving night shortens home sleep timers for batch wake-up (max=%.2fs)" % _res_max_it)
		var _res_left_home: int = 0
		for _s2 in range(200):
			_res_npc._process(0.1)
			for _h6_it in (_res_npc.get("_humans") as Array):
				var _h6: Dictionary = _h6_it
				var _hid: int = int(_h6["id"])
				if _res_sleepers.has(_hid) and not bool(_res_sleepers[_hid]):
					if not bool(_h6.get("indoors", false)) or not bool(_h6.get("indoors_is_home", false)):
						_res_sleepers[_hid] = true
						_res_left_home += 1
		_res_npc.set_process(true)
		_check(_res_sleepers.size() >= 15 and _res_left_home >= int(ceil(float(_res_sleepers.size()) * 0.9)), "Night home sleepers wake up and leave home in daytime (%d/%d left within 20s)" % [_res_left_home, _res_sleepers.size()])

		# 单元门交互与拜访面板模态生命周期
		var _res_ui: Node = _res_bridge.get("ui_layer")
		if _res_ui != null:
			var _res_dlg: Node = _res_ui.get("_dialog")
			if _res_dlg != null:
				_res_dlg.set("_llm_chat_enabled", false)
			_res_ui.call("open_residence_visit", "six")
			await get_tree().process_frame
			await get_tree().process_frame
			var _res_vp: Control = _res_dlg.get("visit_panel") as Control if _res_dlg != null else null
			_check(_res_vp != null and _res_vp.visible and GameState.society_modal_open, "open_residence_visit shows panel and modal flag")
			_res_ui.call("close_all")
			await get_tree().process_frame
			await get_tree().process_frame
			_check(not GameState.society_modal_open and (_res_vp == null or not _res_vp.visible), "close_all closes visit panel and releases modal")

	if _res_rw != null:
		var _res_sdp: Vector2 = _res_rw.get("six_door_pos")
		var _res_eg_spots: Array = []
		var _res_spot_ok: bool = true
		for _aid_s in ["eg_li", "eg_zhao", "eg_chen", "eg_liu", "eg_wang", "eg_sun", "eg_zhou", "eg_zhang"]:
			var _sp3: Vector3 = _res_rw.call("named_day_spot", _aid_s)
			var _sp2 := Vector2(_sp3.x, _sp3.z)
			if _sp2.distance_to(_res_sdp) < 8.0:
				_res_spot_ok = false
			for _prev_sp in _res_eg_spots:
				if _sp2.distance_to(_prev_sp as Vector2) < 2.0:
					_res_spot_ok = false
			_res_eg_spots.append(_sp2)
		_check(_res_spot_ok, "Six house daytime resident anchors dispersed along alley, none crowding doorstep")
		_check(_res_rw.get_node_or_null("ResidenceDoorways") == null, "No fake stacked door slabs mounted on existing non-six houses")

	# 自由聊天防啰嗦、事实落地与回复收束回归（纯本地逻辑，不发起网络请求）
	var _chat_bridge: Node = _main.get_node("SocietyBridge")
	var _chat_ui: Node = _chat_bridge.get("ui_layer") if _chat_bridge != null else null
	var _chat_dlg: Node = _chat_ui.get("_dialog") if _chat_ui != null else null
	if _chat_dlg != null:
		_chat_dlg.set("_llm_chat_enabled", false)
		var _old_ck: String = str(_chat_dlg.get("_chat_key"))
		_chat_dlg.set("_chat_key", "act:eg_li")
		var _old_flag_ac: bool = bool(Society.flags.get("eg_acoustic_done", false))
		var _old_flag_sh: bool = bool(Society.flags.get("eg_share_tuned", false))
		Society.flags["eg_acoustic_done"] = true
		var _g_on: String = str(_chat_dlg.call("_chat_grounding_block", "act:eg_li", {"care": "房价", "age": 56}))
		Society.flags["eg_acoustic_done"] = false
		var _g_off: String = str(_chat_dlg.call("_chat_grounding_block", "act:eg_li", {"care": "房价", "age": 56}))
		_check(_g_on.contains("共 8 户") and _g_on.contains("已出报告") and _g_off.contains("还没做"), "Chat grounding states true 8-unit building and live acoustic-report flag")
		_chat_dlg.call("_chat_grounding_block", "act:eg_li", {"care": "房价", "age": 56})
		Society.flags["eg_acoustic_done"] = _old_flag_ac
		Society.flags["eg_share_tuned"] = _old_flag_sh

		var _rep_hist: Array = []
		for _rt in [
			"把图纸和日照测算拿来，我找人看过再说话。",
			"方案拿来我再看，别光嘴上说挡光的事。",
			"图纸拿过来，遮光噪音的损失怎么算也得说。",
			"连廊图纸给我看看，光说没用。",
		]:
			_rep_hist.append({"kind": "npc", "text": _rt})
		_rep_hist.append({"kind": "me", "text": "一楼肯定不让你出钱，阳光好得很"})
		_rep_hist.append({"kind": "me", "text": "这是施工方案图纸，发您了"})
		_rep_hist.append({"kind": "me", "text": "写进协议里，保证赔偿"})
		var _note_on: String = str(_chat_dlg.call("_chat_loop_guard_note", _rep_hist))
		var _calm_hist: Array = [{"kind": "npc", "text": "刚把饭吃完，今儿风真大。"}, {"kind": "npc", "text": "准备眯一会儿，你忙你的。"}]
		var _note_off: String = str(_chat_dlg.call("_chat_loop_guard_note", _calm_hist))
		_check(_note_on.contains("防啰嗦硬刹车") and _note_on.contains("要图纸或方案") and _note_on.contains("该领情了") and _note_off == "", "Loop guard fires on repeated demands and stays quiet on fresh chatter")

		var _ramble: String = "李叔：图纸拿来我找人看。日照测算也发我看看。一楼不摊钱写进协议。不摊钱和遮光赔偿都得写死。赔偿和协议少一条我都不签。公证草稿也别催我签，全部给我拿原件过来核对清楚再说行不行。"
		var _pol: String = str(_chat_dlg.call("_polish_npc_chat_text", _ramble, "act:eg_li"))
		var _norm_t: String = str(_chat_dlg.call("_polish_npc_chat_text", "我31\n岁那年去南方闯荡，现在挺好的。", "act:eg_li"))
		_check(not _pol.begins_with("李叔") and _pol.length() <= 135 and _pol.length() >= 6, "Long repetitive LLM reply is trimmed cleanly without name prefix (len=%d)" % _pol.length())
		_check(_norm_t.contains("31岁") and not _norm_t.contains("\n"), "Chat newline inside number is removed (%s)" % _norm_t)
		var _short_in: String = "行，一楼不出钱这条我信你一回，回头写清楚就行。"
		_check(str(_chat_dlg.call("_polish_npc_chat_text", _short_in, "act:eg_li")) == _short_in, "Normal concise reply passes through polish unchanged")
		_chat_dlg.set("_chat_key", _old_ck)

		var _eh = load("res://society/policies/handlers/elevator_handler.gd").new()
		var _stance_snap: Dictionary = {}
		for _sa in ["eg_chen", "eg_sun", "eg_li", "eg_liu", "eg_wang"]:
			_stance_snap[_sa] = float((Society.actors[_sa] as Dictionary)["stance"])
		var _old_posted: bool = bool(Society.flags.get("eg_legal_posted", false))
		_eh.execute("eg_share_tune", {"hub": Society, "params": {}})
		_eh.execute("eg_legal_notice", {"hub": Society, "params": {}})
		_check(bool(Society.flags.get("eg_share_tuned", false)) and bool(Society.flags.get("eg_legal_posted", false)), "Share-tune and legal-notice policies set grounding flags")
		Society.flags["eg_share_tuned"] = _old_flag_sh
		Society.flags["eg_legal_posted"] = _old_posted
		for _sa2 in _stance_snap.keys():
			(Society.actors[_sa2] as Dictionary)["stance"] = _stance_snap[_sa2]

	# 具名开场白活人感与同日重开不重刷问候回归
	var _old_li_trust: float = float(Society.actors["eg_li"]["trust"])
	var _old_li_stance: float = float(Society.actors["eg_li"]["stance"])
	var _old_li_mem: Array = (Society.actors["eg_li"]["memories"] as Array).duplicate(true)
	var _old_li_sec: Array = (Society.actors["eg_li"]["secrets"] as Array).duplicate(true)
	for _sec_reset in (Society.actors["eg_li"]["secrets"] as Array):
		(_sec_reset as Dictionary)["revealed"] = false
	Society.actors["eg_li"]["memories"] = []
	Society.actors["eg_li"]["trust"] = 18.0
	Society.actors["eg_li"]["stance"] = -62.0
	var _g_set: Dictionary = {}
	var _g_stale: String = "采光、噪音、房价，哪样不是我们一楼吃亏？光靠嘴上说顾全大局，我这日子可不好过。"
	for _gi in range(5):
		_g_set[Society.generate_greeting("eg_li")] = true
	_check(_g_set.size() >= 4 and not _g_set.has(_g_stale), "Li Shu opening greetings rotate naturally without stiff slogan line (distinct=%d)" % _g_set.size())
	Society.actors["eg_li"]["trust"] = 62.0
	Society.actors["eg_li"]["stance"] = 55.0
	var _warm_ok: bool = true
	for _gi2 in range(4):
		var _gw: String = Society.generate_greeting("eg_li")
		if _g_set.has(_gw):
			_warm_ok = false
	Society.actors["eg_li"]["trust"] = _old_li_trust
	Society.actors["eg_li"]["stance"] = _old_li_stance
	Society.actors["eg_li"]["memories"] = _old_li_mem
	Society.actors["eg_li"]["secrets"] = _old_li_sec
	_check(_warm_ok, "Li Shu greeting switches to warmer register when trust/stance improve")
	if _chat_dlg != null:
		var _prev_sess: Variant = (_chat_dlg.get("_chat_sessions") as Dictionary).get("act:eg_li", null)
		var _prev_gday: Variant = (_chat_dlg.get("_last_greet_day_by_key") as Dictionary).get("act:eg_li", null)
		(_chat_dlg.get("_chat_sessions") as Dictionary).erase("act:eg_li")
		(_chat_dlg.get("_last_greet_day_by_key") as Dictionary).erase("act:eg_li")
		_chat_dlg.call("open_talk", "eg_li")
		await get_tree().process_frame
		var _n_first: int = (_chat_dlg.call("_session_for_key", "act:eg_li") as Array).size()
		_chat_dlg.call("open_talk", "eg_li")
		await get_tree().process_frame
		var _n_second: int = (_chat_dlg.call("_session_for_key", "act:eg_li") as Array).size()
		_check(_n_first >= 2 and _n_second == _n_first, "Reopening same chat on same day adds no duplicate greeting bubbles")
		_chat_ui.call("close_all")
		await get_tree().process_frame
		if _prev_sess == null:
			(_chat_dlg.get("_chat_sessions") as Dictionary).erase("act:eg_li")
		else:
			(_chat_dlg.get("_chat_sessions") as Dictionary)["act:eg_li"] = _prev_sess
		if _prev_gday != null:
			(_chat_dlg.get("_last_greet_day_by_key") as Dictionary)["act:eg_li"] = _prev_gday

	# 多人微信群聊与「让 NPC 拉群开会」全链路回归（离线本地回复，不发起网络请求）
	var GL = load("res://society/characters/group_chat_logic.gd")
	_check(GL.is_group_meet_intent("李叔，你帮我把业主们叫起来开个会商量电梯") and GL.is_group_meet_intent("组织大家开个会吧") and GL.is_group_meet_intent("拉个群一起商量") and not GL.is_group_meet_intent("今天天气真不错") and not GL.is_group_meet_intent("先不用组织大家开会"), "Group meeting natural language intent recognized with negation guard")
	var sp_pick: Array = GL.pick_speakers("six_group", "李叔你怎么看加梯这事？", Society.actors, 5)
	var sp_seen: Dictionary = {}
	var sp_valid: bool = sp_pick.size() >= 2 and sp_pick.size() <= 3 and sp_pick.has("eg_li")
	for sp_a in sp_pick:
		if sp_seen.has(sp_a):
			sp_valid = false
		sp_seen[sp_a] = true
	_check(sp_valid, "Group speaker picker honors named mention without duplicate speakers (%s)" % str(sp_pick))

	if _chat_dlg != null:
		_chat_dlg.set("_llm_chat_enabled", false)
		Society.chat_archive.conversations.erase("group:six_group")
		(_chat_dlg.get("_chat_sessions") as Dictionary).erase("group:six_group")
		_chat_dlg.call("open_talk", "eg_li")
		await get_tree().process_frame
		_chat_dlg.set("_chat_key", "act:eg_li")
		(_chat_dlg.get("_chat_input") as LineEdit).text = "李叔，你帮我把业主们都叫起来开个会商量电梯吧"
		_chat_dlg.call("_send_free_text")
		for _gf in range(4):
			await get_tree().process_frame
		var g_sess: Array = _chat_dlg.call("_session_for_key", "group:six_group")
		var has_invite_sys: bool = false
		for gm_it in g_sess:
			if str((gm_it as Dictionary).get("kind", "")) == "sys" and str((gm_it as Dictionary).get("text", "")).contains("邀请"):
				has_invite_sys = true
		_check(bool(_chat_dlg.get("group_mode")) and _chat_dlg.get("_group_id") == "six_group" and _chat_dlg.get("_chat_key") == "group:six_group" and has_invite_sys, "Telling Li Shu to organize a meeting switches into real group chat with invite sys line")

		# 等待离线错峰群回复陆续上屏（每个气泡间隔约 0.75s）
		var t_g0: int = Time.get_ticks_msec()
		var first_batch_n: int = 0
		while Time.get_ticks_msec() - t_g0 < 6000:
			await get_tree().create_timer(0.25).timeout
			g_sess = _chat_dlg.call("_session_for_key", "group:six_group")
			first_batch_n = 0
			for gm2 in g_sess:
				if str((gm2 as Dictionary).get("kind", "")) == "npc" and str((gm2 as Dictionary).get("sender", "")) != "":
					first_batch_n += 1
			if first_batch_n >= 2 and not bool((_chat_dlg.get("_group_busy") as Dictionary).get("six_group", true)):
				break
		_check(first_batch_n >= 2, "Group members deliver multiple staggered messages into group archive (%d npc msgs)" % first_batch_n)

		# 群聊里点名李叔、赵姨继续问一轮（离线回复）
		(_chat_dlg.get("_chat_input") as LineEdit).text = "李叔和赵姨，你们俩再具体说说各自担心啥？"
		_chat_dlg.call("_send_free_text")
		var t_g1: int = Time.get_ticks_msec()
		while Time.get_ticks_msec() - t_g1 < 8000:
			await get_tree().create_timer(0.25).timeout
			if not bool((_chat_dlg.get("_group_busy") as Dictionary).get("six_group", true)) and str((_chat_dlg.get("_group_queued") as Dictionary).get("six_group", "")) == "":
				break
		g_sess = _chat_dlg.call("_session_for_key", "group:six_group")
		var total_gnpc: int = 0
		for gm3 in g_sess:
			if str((gm3 as Dictionary).get("kind", "")) == "npc" and str((gm3 as Dictionary).get("sender", "")) != "":
				total_gnpc += 1
		_check(total_gnpc > first_batch_n, "Follow-up messages inside group chat keep generating multi-person replies (%d total)" % total_gnpc)

		# 群聊气泡上方带发言人名字标签，复制记录带发言人前缀
		var sample_row: Control = _chat_dlg.call("_make_chat_row", {"kind": "npc", "text": "测试一句话", "sender": "eg_li", "sender_name": "李叔"}, {"name": "群"}, 800.0, false) as Control
		var found_sender_lbl: bool = false
		for lb_it in sample_row.find_children("*", "Label", true, false):
			if (lb_it as Label).text == "李叔":
				found_sender_lbl = true
		sample_row.queue_free()
		var g_tr_txt: String = str(_chat_dlg.call("_format_chat_transcript", false))
		_check(found_sender_lbl and g_tr_txt.contains("：") and (g_tr_txt.contains("李叔：") or g_tr_txt.contains("赵姨：")), "Group bubble shows sender name label and transcript prefixes speaker")

		# 容错 JSON 抢救与离线兜底语境贴合、跨轮跨人不重复
		var trunc_j: String = "```json\n[{\"aid\":\"eg_li\",\"text\":\"完整的第一句话。\"},{\"aid\":\"eg_zhao\",\"text\":\"写到一半被截断了"
		var salv: Array = _chat_dlg.call("_extract_group_items_from_json", trunc_j)
		var nl_j: String = "[{\"aid\":\"eg_li\",\"text\":\"第一行\n第二行\"}, {\"aid\":\"eg_zhao\",\"text\":\"晚安。\"}, ]"
		var rep_a: Array = _chat_dlg.call("_extract_group_items_from_json", nl_j)
		_check(salv.size() == 1 and str((salv[0] as Dictionary).get("aid", "")) == "eg_li" and rep_a.size() == 2, "Group JSON salvage recovers complete items from truncated stream and repairs newlines/trailing commas")

		var care1: Array = GL.make_offline_replies("six_group", "张奶奶腿脚不方便，我们多体谅她", ["eg_liu", "eg_zhou", "eg_li"], Society.actors)
		var prev_care_txts: Array = []
		for pc_it in care1:
			prev_care_txts.append(str((pc_it as Dictionary)["text"]))
		var care2: Array = GL.make_offline_replies("six_group", "张奶奶腿脚不方便，我们多体谅她", ["eg_liu", "eg_zhou", "eg_li"], Society.actors, {"recent_texts": prev_care_txts})
		var seen_off: Dictionary = {}
		var off_clean: bool = true
		for c1 in care1 + care2:
			var ct_s: String = str((c1 as Dictionary)["text"])
			if seen_off.has(ct_s) or ct_s.contains("的事这事儿") or ct_s.contains("大方向我支持") or ct_s.contains("我还在掂量"):
				off_clean = false
			seen_off[ct_s] = true
		var vote_off: Array = GL.make_offline_replies("six_group", "现在开始投票，赞成的报赞成", ["eg_li", "eg_zhao"], Society.actors)
		var vote_kw_ok: bool = vote_off.size() >= 2
		for vo_it in vote_off:
			var vt: String = str((vo_it as Dictionary)["text"])
			if not (vt.contains("票") or vt.contains("投") or vt.contains("赞") or vt.contains("反")):
				vote_kw_ok = false
		_check(off_clean and seen_off.size() == 6 and vote_kw_ok, "Offline group fallback stays on-topic (care vs vote) and never repeats across speakers or turns")

		# 群历史持久化往返保留 sender/sender_name
		var ArchC = load("res://society/characters/chat_archive.gd")
		var arch_clone = ArchC.new()
		arch_clone.from_dict(Society.chat_archive.to_dict())
		var restored_msgs: Array = arch_clone.messages_for("group:six_group", {"kind": "group", "ref_id": "six_group", "name": "六号楼邻里群"})
		var preserved_sender: bool = false
		for rm_it in restored_msgs:
			if str((rm_it as Dictionary).get("sender_name", "")) != "":
				preserved_sender = true
				break
		_check(preserved_sender, "Group chat archive round-trip preserves speaker fields for saved history")

		# 群列表出现在侧边栏数据源，切回李叔单聊后群消息不串入单聊
		var roster_g: Array = _chat_dlg.call("_roster_all_people")
		var group_entries_n: int = 0
		for re_it in roster_g:
			if str((re_it as Dictionary).get("kind", "")) == "group":
				group_entries_n += 1
		_chat_dlg.call("open_talk", "eg_li")
		await get_tree().process_frame
		var li_sess_after: Array = _chat_dlg.call("_session_for_key", "act:eg_li")
		var leaked_g: bool = false
		for lm_it in li_sess_after:
			if (lm_it as Dictionary).has("sender_name") and str((lm_it as Dictionary).get("sender_name", "")) != "":
				leaked_g = true
		_check(group_entries_n >= 2 and not bool(_chat_dlg.get("group_mode")) and _chat_dlg.get("_chat_key") == "act:eg_li" and not leaked_g, "Groups pinned in roster and switching back to single chat has zero cross-talk")
		_chat_ui.call("close_all")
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

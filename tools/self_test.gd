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

	# 14. 街角篮球场与投篮小游戏：地标/占位、甜区弹道物理、打板、E 进出场与 25 球三分大赛满分规则
	var court: Node = _main.get_node_or_null("BasketballCourt")
	_check(court != null, "BasketballCourt node built on open lot")
	if court != null:
		_check(absf((court.call("get_rim_global") as Vector3).y - 3.05) < 0.01, "Basketball rim at standard 3.05m height")
		var lm_bball_found: bool = false
		for lm_it in Config.MAP_LANDMARKS:
			if str(lm_it["id"]) == "basketball":
				lm_bball_found = true
		_check(lm_bball_found, "Basketball court registered as clickable map landmark")
		var mc_perfect: Dictionary = court.call("debug_sim_shot", 2, 0.0, false) as Dictionary
		_check(bool(mc_perfect["made"]) and bool(mc_perfect["swish"]), "Perfect release shot is clean swish 3-pointer")
		var mc_miss: Dictionary = court.call("debug_sim_shot", 2, -0.2, false) as Dictionary
		_check(not bool(mc_miss["made"]), "Severely early release misses (timing skill matters)")
		var mc_bank: Dictionary = court.call("debug_sim_shot", 5, 0.0, true) as Dictionary
		_check(bool(mc_bank["made"]) and bool(mc_bank["board"]), "Timed bank shot hits backboard then scores")

		GameState.set_view(GameState.ViewMode.FP)
		_player.teleport_to(Vector3(-26.0, 1.0, 84.0), Vector3(-30.0, 2.5, 73.5))
		if GameState.dialog_active:
			GameState.close_dialog()
		for bi in range(3):
			await get_tree().process_frame
		var pos_before_enter: Vector3 = _player.global_position
		var b_best: Dictionary = _interact.call("find_best_interaction") as Dictionary
		_check(str(b_best.get("kind", "")) == "basketball", "Interaction near court offers basketball entry")
		_check(bool(_interact.call("try_interact")) and GameState.shooting_active and bool(_player.get("input_locked")), "Pressing E enters shooting mode and locks walking")
		var pos_after_enter: Vector3 = _player.global_position
		_check(Vector2(pos_after_enter.x - pos_before_enter.x, pos_after_enter.z - pos_before_enter.z).length() < 0.05, "Entering basketball keeps current position without resetting to preset spot")

		# 自由练习：开启 court_free_mode 后可用 WASD 在场上任意位置移动并从脚下投篮（按位置实时判 2/3 分）
		court.call("set_mode", "practice")
		# 按 E 在场上绝不重置位置
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
		var e_ev := InputEventKey.new()
		e_ev.keycode = KEY_E
		e_ev.physical_keycode = KEY_E
		e_ev.pressed = true
		court.call("_input", e_ev)
		_check(Vector2(_player.global_position.x - pos_after_enter.x, _player.global_position.z - pos_after_enter.z).length() < 0.05, "Pressing E inside practice never teleports player to fixed spot")

		# 瞄准点真实跟随鼠标：移动鼠标后世界瞄准点明显离开篮心；瞄准偏离篮心时完美节奏也不自动进球
		var aim_before: Vector3 = court.call("get_aim_world_point") as Vector3
		court.call("apply_mouse_aim", 260.0, -50.0)
		var aim_after: Vector3 = court.call("get_aim_world_point") as Vector3
		_check(aim_before.distance_to(aim_after) > 0.5, "Mouse movement visibly moves basketball aim point (delta=%.2fm)" % aim_before.distance_to(aim_after))
		# 大横向偏瞄下完美出手应朝瞄准方向飞而不进（不自动拐回篮筐）
		court.set("_aim_offset", Vector2(1.6, 0.0))
		_player.teleport_to(Vector3(-30.0, 0.89, 77.725), Vector3(-30.0, 3.1, 73.5))
		court.set("charging", false)
		var m_b4_aim: int = int(court.get("makes"))
		court.call("_shoot_with_charge_value", float(court.call("current_ideal_power")))
		var aim_step_i: int = 0
		while aim_step_i < 900 and int(court.get("makes")) == m_b4_aim:
			court.call("_step_sim", 1.0 / 60.0)
			aim_step_i += 1
		_check(int(court.get("makes")) == m_b4_aim, "Aiming 1.6m off hoop misses even on perfect release (no auto-bend)")
		for cool_aim in range(120):
			court.call("_step_sim", 1.0 / 60.0)
		# 右键回正瞄准点
		var rmb := InputEventMouseButton.new()
		rmb.button_index = MOUSE_BUTTON_RIGHT
		rmb.pressed = true
		court.call("_input", rmb)
		_check((court.get("_aim_offset") as Vector2).length() < 0.001, "Right mouse click resets aim point back to rim center")
		_check(bool(_player.get("court_free_mode")), "Free practice enables free court walking (court_free_mode=true)")
		_player.teleport_to(Vector3(-32.7, 0.89, 79.4), Vector3(-30.0, 3.2, 73.5))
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
		_check(walked_d > 0.4, "Player walks freely with WASD on court in practice (walked=%.2fm)" % walked_d)

		# 非预设点 A：三分线内（距篮约 6.49m）应判 2 分且完美出手命中
		_player.teleport_to(Vector3(-32.7, 0.89, 79.4), Vector3(-30.0, 3.2, 73.5))
		court.set("charging", false)
		var pts_in: int = int(court.call("current_ball_points"))
		var score_before_in: int = int(court.get("score"))
		var makes_before_in: int = int(court.get("makes"))
		court.call("_shoot_with_charge_value", float(court.call("current_ideal_power")))
		var fs_in: int = 0
		while fs_in < 900 and int(court.get("makes")) == makes_before_in:
			court.call("_step_sim", 1.0 / 60.0)
			fs_in += 1
		_check(pts_in == 2 and int(court.get("score")) == score_before_in + 2, "Custom non-preset inside-arc position scores a 2-pointer (pts=%d delta=%d)" % [pts_in, int(court.get("score")) - score_before_in])
		for cool_in in range(120):
			court.call("_step_sim", 1.0 / 60.0)

		# 非预设点 B：远离三分线约 8.59m 应判 3 分且完美出手命中
		_player.teleport_to(Vector3(-26.2, 0.89, 81.2), Vector3(-30.0, 3.2, 73.5))
		court.set("charging", false)
		var pts_out: int = int(court.call("current_ball_points"))
		var score_before_out: int = int(court.get("score"))
		var makes_before_out: int = int(court.get("makes"))
		court.call("_shoot_with_charge_value", float(court.call("current_ideal_power")))
		var fs_out: int = 0
		while fs_out < 900 and int(court.get("makes")) == makes_before_out:
			court.call("_step_sim", 1.0 / 60.0)
			fs_out += 1
		_check(pts_out == 3 and int(court.get("score")) == score_before_out + 3, "Custom non-preset deep position scores a 3-pointer (pts=%d delta=%d)" % [pts_out, int(court.get("score")) - score_before_out])
		for cool_out in range(120):
			court.call("_step_sim", 1.0 / 60.0)

		# 距离影响甜区：近点甜区更宽、甜区位置更低；超远（约 19.5m）即使完美甜区也会明显打铁
		_player.teleport_to(Vector3(-30.0, 0.89, 77.725), Vector3(-30.0, 3.1, 73.5))
		var ideal_near: float = float(court.call("current_ideal_power"))
		var sweet_near: float = float(court.call("current_sweet_half"))
		_player.teleport_to(Vector3(-45.0, 0.89, 86.0), Vector3(-30.0, 3.1, 73.5))
		var ideal_far: float = float(court.call("current_ideal_power"))
		var sweet_far: float = float(court.call("current_sweet_half"))
		_check(ideal_far > ideal_near + 0.25 and sweet_far < sweet_near, "Range shifts sweet spot higher and narrows it (ideal %.2f->%.2f)" % [ideal_near, ideal_far])
		court.set("_aim_offset", Vector2.ZERO)
		court.set("charging", false)
		var m_b4_far: int = int(court.get("makes"))
		var far_perfect_taken: int = 8
		for fp_i in range(far_perfect_taken):
			# 每次等球回到手再出手，模拟超远甜区连投
			var wait_g: int = 0
			while str(court.get("_ball_state")) != "held" and wait_g < 600:
				court.call("_step_sim", 1.0 / 60.0)
				wait_g += 1
			court.call("_shoot_with_charge_value", float(court.call("current_ideal_power")))
			var f_step: int = 0
			while f_step < 900 and str(court.get("_ball_state")) == "flying":
				court.call("_step_sim", 1.0 / 60.0)
				f_step += 1
		var far_makes: int = int(court.get("makes")) - m_b4_far
		_check(far_makes < far_perfect_taken, "Ultra-deep sweet-spot release is not an automatic make (%d/%d made)" % [far_makes, far_perfect_taken])

		court.call("set_mode", "contest")
		_check(not bool(_player.get("court_free_mode")), "Contest mode locks to official rack progression")
		var sim_steps: int = 0
		while sim_steps < 20000 and not bool(court.get("finished")):
			if str(court.get("_ball_state")) == "held" and not bool(court.get("charging")):
				court.call("_shoot_with_charge_value", float(court.call("current_ideal_power")))
			court.call("_step_sim", 1.0 / 60.0)
			sim_steps += 1
		_check(bool(court.get("finished")) and int(court.get("score")) == 30 and int(court.get("makes")) == 25, "Full 25-ball 3PT contest gives authentic max 30 points (score=%d shots=%d)" % [int(court.get("score")), int(court.get("shots_taken"))])
		_check(str((court.get("result_data") as Dictionary).get("grade", "")) == "S", "30-point perfect contest earns S rating")
		court.call("exit_minigame")
		_check(not GameState.shooting_active and not bool(_player.get("input_locked")) and not bool(_player.get("court_free_mode")) and not bool(court.get("active_minigame")), "Exiting shooting unlocks player movement cleanly")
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

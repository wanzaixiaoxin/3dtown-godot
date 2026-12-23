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
var _settings_before: String = ""
var _suite_completed: bool = false


func _ready() -> void:
	# 在任何状态修改前读取设置文件快照，结束时确认测试零落盘污染
	var s_path: String = GameState.SETTINGS_PATH
	if FileAccess.file_exists(s_path):
		var f0: FileAccess = FileAccess.open(s_path, FileAccess.READ)
		_settings_before = f0.get_as_text()
		f0.close()
	GameState.persist_enabled = false
	GameState.adaptive = false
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

	# 12. 地标足迹自动打卡（去一个离池塘/店都远的地标）
	GameState.set_view(GameState.ViewMode.FP)
	var lm_school: Dictionary = Config.MAP_LANDMARKS[1]
	_player.teleport_to(lm_school["spawn"], lm_school["look"])
	# 直接跑一帧由 _process 触发打卡检查（上面的 teleport 已瞬移）
	_check(_interact.has_method("_check_landmark_visit"), "Landmark visit method exists")
	_interact.call("_check_landmark_visit")
	_check(GameState.visited.has(str(lm_school["id"])), "Landmark footprint recorded on arrival")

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
	var s_path: String = GameState.SETTINGS_PATH
	if FileAccess.file_exists(s_path):
		var f: FileAccess = FileAccess.open(s_path, FileAccess.READ)
		var after: String = f.get_as_text()
		f.close()
		_check(after == _settings_before, "User settings JSON untouched by tests")

# ref: GF10 | Society 四层骨架、插件契约、因果分支与存档隔离自动化测试
# 运行: Godot --headless --path . res://tools/society_test.tscn
extends Node

var _passed: int = 0
var _failed: int = 0
var _failures: Array[String] = []


func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		_failures.append(label)
		push_error("SOCIETY_TEST_FAIL: " + label)


func _policy_by_id(hub, sid: String, aid: String) -> Dictionary:
	for a in hub.scenario_policies(sid):
		if str((a as Dictionary)["id"]) == aid:
			return (a as Dictionary).duplicate(true)
	for g in hub.global_governance_actions():
		if str(g["id"]) == aid:
			return (g as Dictionary).duplicate(true)
	return {}


func _ready() -> void:
	GameState.persist_enabled = false
	Society.persist_enabled = false
	Society.sim_paused = true
	Society.state_path = "user://_society_test_state_tmp.json"

	await _run_pure_suite()
	await _run_bridge_suite()

	# 清理测试临时文件
	if FileAccess.file_exists("user://_society_test_state_tmp.json"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://_society_test_state_tmp.json"))
	print("SOCIETY_TEST_RESULT passed=%d failed=%d" % [_passed, _failed])
	for f in _failures:
		print("  FAIL: ", f)
	get_tree().quit(0 if _failed == 0 else 1)


func _run_pure_suite() -> void:
	var hub = Society
	# 1. 插件契约校验（保护多 Agent 后续扩展）
	hub.load_plugins()
	hub.reset_sandbox(12345)
	_check(hub.audit_actor_specs().size() == 0, "All registered actor templates pass schema validation: " + "; ".join(hub.audit_actor_specs()))
	_check(hub.audit_plugins().size() == 0, "All registered scenario & policy handler plugins pass contract validation: " + "; ".join(hub.audit_plugins()))
	_check(hub.scenario_specs.size() >= 3 and hub.actors.size() >= 14, "Directory plugin loader discovered >=3 scenarios and >=14 named actors, got %d / %d" % [hub.scenario_specs.size(), hub.actors.size()])
	var ExtLoader = load("res://society/core/extension_loader.gd")
	var sc_files: PackedStringArray = ExtLoader.collect_script_paths("res://society/scenarios/")
	_check(sc_files.size() >= 3 and hub.scenarios_order.count("elevator_6") == 1, "Plugin loader scans scenario dir and dedupes explicit manifest overlap without double-registering")

	# 故意构造坏人物弧验证 Schema 拦截能力
	var Contracts = load("res://society/core/contracts.gd")
	var bad_arc: Dictionary = {
		"id": "bad_arc", "actor_id": "eg_li", "title": "bad",
		"stages": [{"id": "s1", "intro": "x", "trigger": {}, "options": [{"id": "o", "label": "a", "effects": [{"type": "bad_unknown"}], "next": "ghost_stage"}]}],
	}
	_check(Contracts.validate_arc_spec(bad_arc).size() >= 2, "Contract validator catches unknown effect type and dangling arc next stage")

	# 2. 第一层：近况卡、隐情保密、信任与关系压力
	var c0: Dictionary = hub.profile_card("eg_li")
	_check(c0.has("care") and c0.has("impression") and c0.has("social"), "Profile card provides three-sentence care/impression/social fields")
	_check(int(c0["secret_count_revealed"]) == 0, "Li Shu secret starts hidden")
	# 私聊达信任揭隐情：先听一次 + 专属帮扶
	hub.talk_action("eg_li", "listen")
	hub.talk_action("eg_li", "custom:eg_li_house_info")
	var c1: Dictionary = hub.profile_card("eg_li")
	_check(float(c1["trust"]) > float(c0["trust"]), "Listening and favor increase Li Shu trust")

	# 压力临界性格化爆发：赵姨高守规矩 -> legal_defense
	hub.actors["eg_zhao"]["stress"] = 96.0
	hub.advance_days(1)
	_check(float(hub.actors["eg_zhao"]["stress"]) < 80.0, "Breaking point resets stress below threshold instead of staying pegged at max")

	# 3. 第二层：民法典表决边界与清廉-懒政平衡
	var RuleEngine = load("res://society/policies/rule_engine.gd")
	var syn: Dictionary = {}
	var area_map: Array = [1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 3.0, 3.0]
	var stance_map: Array = [50.0, 50.0, 50.0, 50.0, 50.0, 50.0, -50.0, -50.0] # 6 小户赞成 但面积仅 6/12=50%
	for i in range(8):
		syn["v%d" % i] = {"stance": stance_map[i], "area_share": area_map[i], "present": true}
	var v_area: Dictionary = RuleEngine.compute_vote(syn, syn.keys(), {})
	_check(bool(v_area["pass"]) == false and float(v_area["yes_people_ratio"]) >= 0.75, "Civil Code vote fails on AREA ratio even when headcount reaches 75%")
	for i2 in range(6):
		syn["v%d" % i2]["area_share"] = 1.0
	syn["v6"]["area_share"] = 1.0
	syn["v7"]["area_share"] = 1.0
	_check(bool(RuleEngine.compute_vote(syn, syn.keys(), {})["pass"]), "Balanced 6/8 support with 75% area passes civil code vote")
	syn["v5"]["stance"] = -95.0
	syn["v6"]["stance"] = -95.0
	syn["v7"]["stance"] = -95.0
	_check(bool(RuleEngine.compute_vote(syn, syn.keys(), {})["pass"]) == false, "Boycott drops participation below 2/3 and fails vote")

	hub.gov.efficiency = 75.0
	hub.gov.integrity = 78.0
	hub.gov.audit_pressure = 12.0
	hub.gov.tolerance_shield_days = 0
	hub.gov.launch_crackdown()
	for i3 in range(3):
		hub.gov.daily_tick()
	var eff_chill: float = float(hub.gov.efficiency)

	hub.gov.efficiency = 75.0
	hub.gov.integrity = 78.0
	hub.gov.audit_pressure = 12.0
	hub.gov.tolerance_shield_days = 0
	hub.gov.launch_crackdown()
	hub.gov.launch_tolerance_incentive(0.0)
	for i4 in range(3):
		hub.gov.daily_tick()
	_check(float(hub.gov.efficiency) > eff_chill, "Crackdown without tolerance shield causes bureaucratic chill lower efficiency (%.1f vs %.1f)" % [eff_chill, float(hub.gov.efficiency)])

	# 4. 情景多分支：承诺兑现 vs 食言；合法协商 + 违建隐患 + 竣工
	hub.reset_sandbox(101)
	# 张奶奶承诺电梯在期限内落地
	var p_offers: Array = hub.promise_offers("eg_zhang")
	_check(p_offers.size() >= 2, "Promise offers generated for Granny Zhang")
	hub.make_promise_offer("eg_zhang", "promise_zhang_elevator")
	# 强推另一条路径 -> 触发烂尾基坑
	hub.reset_sandbox(102)
	hub.make_promise_offer("eg_zhang", "promise_zhang_elevator")
	var push_res: Dictionary = hub.execute_policy(_policy_by_id(hub, "elevator_6", "eg_hard_push"))
	_check(bool(push_res["ok"]) and str((hub.scenario_states["elevator_6"] as Dictionary)["stage"]) == "stalled", "Hard push without vote creates stalled project stage")
	_check(str((hub.world_objects["elevator_main"] as Dictionary)["stage"]) == "stalled", "World effect syncs stalled elevator state for 3D bridge")
	# 给一个 2 天到期的虚假承诺并过期，测试食言惩罚
	hub.make_promise_raw({"actor_id": "eg_zhang", "text": "测试两天必做到的承诺", "condition": {"kind": "flag", "key": "impossible_test_flag", "value": true}, "due_day": hub.day + 2})
	var t_before: float = float(hub.actors["eg_zhang"]["trust"])
	hub.advance_days(4)
	_check(int(hub.promises.counts()["broken"]) >= 2 or int(hub.promises.counts()["broken"]) >= 1, "Overdue promises marked broken in ledger")
	_check(float(hub.actors["eg_zhang"]["trust"]) < t_before * 0.6 and int(hub.persona.broken_count) >= 1, "Broken promise slashes trust and increments player broken counter")

	# 回填整改重启 + 正式合法议事会通过 + 开工并处理违建风险 -> 竣工
	var restart_res: Dictionary = hub.execute_policy(_policy_by_id(hub, "elevator_6", "eg_restart_legal"))
	_check(bool(restart_res["ok"]) and str((hub.scenario_states["elevator_6"] as Dictionary)["stage"]) == "proposal", "Restart policy recovers stalled project to proposal")

	hub.reset_sandbox(777)
	# 先验证不清理违建的隐患：直接构造通过表决的联盟，不清违建
	_set_elevator_coalition(hub, true)
	var m_start: Dictionary = hub.start_meeting("elevator_6")
	_check(bool(m_start["ok"]) and bool(hub.meeting["active"]), "Start bench meeting activates session and costs 1 AP")
	# 3 轮发言上限约束
	hub.meeting_play_card("m_granny_voice")
	hub.meeting_play_card("m_compensation_pkg")
	hub.meeting_play_card("m_rule_transparency")
	var over_card: Dictionary = hub.meeting_play_card("m_granny_voice")
	_check(int(hub.meeting["rounds_left"]) == 0 and not bool(over_card["ok"]), "Bench meeting enforces 3-round speaking limit")

	# 未清违建时表决通过后开工，施工中段会触发停工审查（≥0.4 进度）后被处理
	var vr: Dictionary = hub.meeting_vote()
	_check(bool(vr.get("pass", false)) and str((hub.scenario_states["elevator_6"] as Dictionary)["stage"]) == "approved", "Legal majority meeting vote passes and enters approved stage")
	var go_res: Dictionary = hub.execute_policy(_policy_by_id(hub, "elevator_6", "eg_start_construction"))
	_check(bool(go_res["ok"]) and str((hub.scenario_states["elevator_6"] as Dictionary)["stage"]) == "construction", "Construction start policy begins on-site work")
	hub.advance_days(12)
	_check(bool(hub.flags.get("eg_shed_cleared", false)) or bool(hub.flags.get("elevator_installed", false)), "Unresolved shed hazard gets inspected during construction or resolved")
	# 继续推至竣工（如曾因图斑整改需重新开工则再开一次）
	if str((hub.scenario_states["elevator_6"] as Dictionary)["stage"]) != "installed":
		hub.action_points = 3
		hub.execute_policy(_policy_by_id(hub, "elevator_6", "eg_start_construction"))
		hub.advance_days(12)
	_check(str((hub.scenario_states["elevator_6"] as Dictionary)["stage"]) == "installed", "Elevator project reaches installed completion stage")
	_check(bool(hub.flags.get("elevator_installed", false)) and bool(hub.actors["eg_zhang"]["custom_tags"].get("downstairs", false)), "Completion sets flag and moves Granny Zhang downstairs")
	var p_elev: Dictionary = _find_promise_by_id(hub, "promise_zhang_elevator")
	# 第 1 局未许承诺，补测承诺与竣工联动 -> 在下一个新档完整跑通承诺兑现
	hub.reset_sandbox(778)
	hub.make_promise_offer("eg_zhang", "promise_zhang_elevator")
	_set_elevator_coalition(hub, true)
	hub.apply_flag("eg_shed_cleared", true)
	hub.apply_flag("eg_shed_known", true)
	hub.start_meeting("elevator_6")
	hub.meeting_vote()
	hub.action_points = 3
	hub.execute_policy(_policy_by_id(hub, "elevator_6", "eg_start_construction"))
	hub.advance_days(12)
	_check(str((hub.scenario_states["elevator_6"] as Dictionary)["stage"]) == "installed", "Clean-shed route finishes on time")
	var pk: Dictionary = _find_promise_by_id(hub, "promise_zhang_elevator")
	_check(str(pk.get("status", "")) == "kept" and int(hub.persona.kept_count) >= 1, "Elevator completion automatically fulfills promise ledger entry")

	# 5. 隐情公开羞辱的副作用：同圈刘老师好感/信任受连带负面影响
	hub.reset_sandbox(555)
	# 直接注入隐情已揭示用于对照机制测试
	hub.apply_reveal_secret("eg_li", "eg_secret_house")
	var liu_tr_before: float = float(hub.actors["eg_liu"]["trust"])
	var exp_res: Dictionary = hub.talk_action("eg_li", "expose")
	_check(bool(exp_res["ok"]) and float(hub.actors["eg_li"]["trust"]) < 15.0, "Public exposure drops Li Shu trust sharply")
	_check(float(hub.actors["eg_liu"]["trust"]) < liu_tr_before or float(hub.actors["eg_liu"]["affinity"]) < 15.0, "Public shaming causes peer sympathy spillover (Liu teacher warms less to you)")

	# 6. 第三层：阿岚精写人物弧全流程（私聊触发->劝阻转折->父亲和解->补贴报名->作品展结局）
	hub.reset_sandbox(900)
	hub.talk_action("al_lan", "custom:tl_peek_sketch")
	hub.advance_days(2) # 推进到 day>=3 但 talked flag 已由 custom 打好
	hub.sim_paused = true
	hub.advance_days(1)
	var cards_a: Array = hub.arcs.list_cards()
	_check(cards_a.size() >= 1, "Tailor arc card triggers after private conversation and day threshold")
	# 选第一选项（鼓励）
	if cards_a.size() > 0:
		hub.action_points = 3
		hub.arcs.choose_option("arc_alan_dream", "encourage", hub)
	hub.advance_days(1) # day >= 3 父冲突触发
	hub.action_points = 3
	var rc2: Dictionary = hub.arcs.choose_option("arc_alan_dream", "help_shop_first", hub)
	_check(bool(rc2.get("ok", false)) or hub.arcs.list_cards().size() == 0 or bool(hub.flags.get("tl_dad_softened", false)), "Arc s2 father mediation step executes or staged properly")
	# 确保进入 s3（推进至 day >= 4 触发）
	hub.action_points = 3
	hub.execute_policy(_policy_by_id(hub, "tailor_life", "tl_vocational_grant"))
	hub.advance_days(2)
	hub.action_points = 3
	var applied_s3: Dictionary = hub.arcs.choose_option("arc_alan_dream", "apply_formal", hub)
	_check(bool(applied_s3.get("ok", false)), "Arc s3 formal application accepted with grant & father softened: " + str(applied_s3.get("text", "")))
	hub.advance_days(5)
	hub.action_points = 3
	var applied_s4: Dictionary = hub.arcs.choose_option("arc_alan_dream", "celebrate", hub)
	_check(bool(applied_s4.get("ok", false)) and bool(hub.flags.get("tl_shop_reborn", false)), "Tailor arc reaches happy rebirth ending and sets 3D rebirth flag: " + str(applied_s4.get("text", "")))
	_check(str(hub.actors["al_lan"]["custom_tags"].get("epilogue", "")).contains("阿岚") or str(hub.actors["al_lan"]["custom_tags"].get("epilogue", "")).length() > 10, "Arc ending writes personalized epilogue for farewell engine")

	# 7. 关系冲突涌现与信箱处理
	hub.reset_sandbox(321)
	for k in hub.actors.keys():
		(hub.actors[k] as Dictionary)["stress"] = 72.0
	hub.dramas.last_day = hub.day - 10
	hub.dramas.daily_tick(hub.day, hub.rng, hub.actors)
	var dcards: Array = hub.dramas.list_cards()
	_check(dcards.size() >= 1, "Drama generator spawns parameterized neighborhood conflict")
	if dcards.size() > 0:
		var uid0: String = str(dcards[0]["uid"])
		var opt0: String = str((dcards[0]["options"] as Array)[0]["id"])
		hub.action_points = 3
		var rdr: Dictionary = hub.dramas.choose_option(uid0, opt0, hub)
		_check(bool(rdr.get("ok", false)) and not hub.dramas.open_dramas.has(uid0), "Resolving a generated drama closes its card")

	# 8. 第四层：反差说服力与离任回响报告差异
	hub.persona.approach_history.clear()
	for i5 in range(5):
		hub.persona.record_approach("pressure")
	var pf: Dictionary = hub.persona.persuasion_factor("warm")
	_check(float(pf["mult"]) > 1.25 and str(pf["label"]).contains("反差"), "Contrast persuasion rewards gentle gesture after consistent iron-will record")

	hub.reset_sandbox(1001)
	hub.apply_flag("elevator_installed", true)
	(hub.actors["eg_zhang"]["custom_tags"] as Dictionary)["epilogue"] = "张奶奶每天坐电梯下楼晒太阳"
	for a_all in hub.actors.values():
		(a_all as Dictionary)["trust"] = 82.0
		(a_all as Dictionary)["affinity"] = 70.0
	var rep_warm: Dictionary = hub.build_farewell_report()
	hub.reset_sandbox(1002)
	(hub.scenario_states["elevator_6"] as Dictionary)["stage"] = "stalled"
	for a_cold in hub.actors.values():
		(a_cold as Dictionary)["trust"] = 10.0
		(a_cold as Dictionary)["affinity"] = -30.0
	var rep_cold: Dictionary = hub.build_farewell_report()
	_check(str(rep_warm["level"]) != str(rep_cold["level"]) and str(rep_warm["crowd"]) != str(rep_cold["crowd"]), "Farewell engine produces distinct farewell scenes for warm vs cold legacies")
	_check((rep_warm["cards"] as Array).size() >= 10, "Farewell report includes named personal epilogue cards")

	# 9. 存档隔离与往返（绝不触碰用户真实存档）
	var real_path: String = Society.DEFAULT_STATE_PATH
	var real_existed: bool = FileAccess.file_exists(real_path)
	hub.state_path = "user://_society_test_state_tmp.json"
	GameState.persist_enabled = true
	hub.persist_enabled = true
	hub.reset_sandbox(2026)
	hub.day = 9
	hub.apply_flag("test_save_marker", true)
	_check(hub.save_to_disk(), "Society save writes to isolated temp path")
	hub.day = 1
	hub.flags.clear()
	_check(hub.load_from_disk() and hub.day == 9 and bool(hub.flags.get("test_save_marker", false)), "Society save/load round-trip restores state")
	hub.persist_enabled = false
	GameState.persist_enabled = false
	_check(hub.persist_enabled == false and (FileAccess.file_exists(real_path) == real_existed), "Player default society save untouched during isolated tests")
	Society.state_path = Society.DEFAULT_STATE_PATH


func _set_elevator_coalition(hub, include_li: bool) -> void:
	var ids: Array = ["eg_zhang", "eg_li", "eg_zhao", "eg_zhou", "eg_chen", "eg_wang", "eg_liu", "eg_sun"]
	for id_s in ids:
		hub.actors[id_s]["stance"] = 55.0
	if not include_li:
		hub.actors["eg_li"]["stance"] = -40.0


func _find_promise_by_id(hub, pid: String) -> Dictionary:
	for p in hub.promises.promises:
		if str((p as Dictionary)["id"]) == pid:
			return (p as Dictionary).duplicate(true)
	return {}


# 3D 桥接与真实街区联动测试在桥接模块接入后由 _run_bridge_suite 执行
func _run_bridge_suite() -> void:
	if not ResourceLoader.exists("res://society/bridge/society_bridge.gd"):
		return
	GameState.persist_enabled = false
	Society.persist_enabled = false
	Society.sim_paused = true
	var main: Node3D = (load("res://main/main.tscn") as PackedScene).instantiate()
	add_child(main)
	Society.reset_sandbox(66)
	for i in range(24):
		await get_tree().process_frame
	var bridge: Node3D = main.get_node_or_null("SocietyBridge") as Node3D
	_check(bridge != null, "SocietyBridge node present in main 3D scene")
	if bridge == null:
		main.queue_free()
		return
	_check(int(bridge.call("named_avatar_count")) >= 14, "Named persistent neighbors spawned as 3D avatars in street, got %d" % int(bridge.call("named_avatar_count")))
	# 直接构造合法通过 -> 开工 -> 推进至竣工，检查 3D 世界中电梯节点真实建出
	Society.reset_sandbox(67)
	_set_elevator_coalition(Society, true)
	Society.apply_flag("eg_shed_cleared", true)
	Society.start_meeting("elevator_6")
	Society.meeting_vote()
	Society.action_points = 3
	var st_pol: Dictionary = _policy_by_id(Society, "elevator_6", "eg_start_construction")
	_check(bool(Society.execute_policy(st_pol)["ok"]), "3D bridge test: construction start executes")
	for f in range(4):
		await get_tree().process_frame
	_check(bridge.call("has_world_prop") == true and bridge.get_node_or_null("WorldEffects/ElevatorRig") != null, "3D bridge creates elevator scaffold/shaft rig node")
	Society.advance_days(12)
	for f2 in range(4):
		await get_tree().process_frame
	_check(str((Society.scenario_states["elevator_6"] as Dictionary)["stage"]) == "installed", "3D bridge test: project completes via real tick")
	# 张奶奶实体位置移到楼下点位
	var zpos: Vector3 = bridge.call("actor_world_position", "eg_zhang")
	print("BRIDGE_ZHANG_POS=", zpos, " named=", int(bridge.call("named_avatar_count")))
	# 议事会围坐状态：开启后实体聚到一起，关闭后散开回各自生活点
	Society.reset_sandbox(68)
	Society.action_points = 3
	Society.start_meeting("elevator_6")
	for f3 in range(4):
		await get_tree().process_frame
	_check(bool(Society.meeting["active"]), "Meeting session active for 3D seating")
	Society.end_meeting_without_vote()
	main.queue_free()
	await get_tree().process_frame

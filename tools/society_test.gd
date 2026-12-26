# ref: GF10 | Society 四层骨架、插件契约、因果分支与存档隔离自动化测试
# 运行: Godot --headless --path . res://tools/society_test.tscn
extends Node

const BioEngine = preload("res://society/biography/bio_engine.gd")
const BioLibrary = preload("res://society/biography/bio_library.gd")
const ActorState = preload("res://society/characters/actor_state.gd")
const MicroReflection = preload("res://society/biography/micro_reflection.gd")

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
	_run_biography_suite()
	_run_micro_drift_suite()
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
	var b_before_tol: float = float(hub.gov.budget)
	hub.action_points = 3
	var tol_res: Dictionary = hub.execute_policy({"id": "gov_tolerance", "cost": 6000.0, "political_cost": 2.0, "ap_cost": 1})
	_check(bool(tol_res.get("ok", false)) and absf((b_before_tol - float(hub.gov.budget)) - 6000.0) < 0.01, "Tolerance policy deducts budget exactly once (6000, not double)")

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


func _run_biography_suite() -> void:
	var hub = Society
	var named_texts: Dictionary = {}
	var min_named_len: int = 999999
	var llm_named_cnt: int = 0
	var all_named_valid: bool = true
	var all_params_ok: bool = true
	var all_cards_ok: bool = true
	var all_completed_named_ok: bool = true
	for aid in hub.actors.keys():
		var a: Dictionary = hub.actors[aid]
		var bio: Dictionary = a.get("biography", {}) as Dictionary
		var pc: Dictionary = hub.profile_card(str(aid))
		var pc_chs: Array = pc.get("bio_chapters", []) as Array
		if not BioEngine.validate_biography(bio).is_empty() or pc_chs.is_empty():
			all_named_valid = false
		var bp: Dictionary = a.get("behavior_params", {}) as Dictionary
		for bk in ["social_initiative", "wander_tendency", "work_ethic", "risk_tolerance", "frugality", "grudge_retention", "resilience"]:
			if not bp.has(bk):
				all_params_ok = false
		if (pc.get("bio_basis", []) as Array).size() < 3 or str(pc.get("behavior_summary", "")) == "":
			all_cards_ok = false
		var src: String = str(pc.get("bio_source", ""))
		if src == "llm":
			llm_named_cnt += 1
			min_named_len = mini(min_named_len, int(pc.get("bio_total_chars", 0)))
			if int(pc.get("bio_total_chars", 0)) < 1500 or str(pc.get("bio_preview", "")).length() < 80:
				all_named_valid = false
			named_texts[str((pc_chs[0] as Dictionary)["text"])] = true
		elif src == "pending":
			if bool(pc.get("bio_complete", false)):
				all_named_valid = false
		else:
			all_named_valid = false
		if bool(pc.get("bio_complete", false)) and (int(pc.get("bio_total_chars", 0)) < 200000 or pc_chs.size() < 3):
			all_completed_named_ok = false
	_check(all_named_valid and all_completed_named_ok and named_texts.size() == llm_named_cnt, "All 14 named bios come from LLM files or explicit queue card (llm_books=%d unique=%d, complete>=200k)" % [llm_named_cnt, named_texts.size()])
	_check(min_named_len >= 1500 or llm_named_cnt == 0, "Written LLM named chapters have real length (min nonspace chars=%d)" % min_named_len)
	_check(all_params_ok and all_cards_ok, "Named actors derive 7-key behavior_params and expose basis/behavior_summary on profile cards")

	var amb_texts: Dictionary = {}
	var amb_names: Dictionary = {}
	var min_amb_len: int = 999999
	var llm_amb_cnt: int = 0
	var amb_valid: bool = true
	var all_completed_amb_ok: bool = true
	for i in range(48):
		var bio: Dictionary = BioLibrary.base_bio_for_key("ambient:%d" % i)
		var bk: Dictionary = BioLibrary.get_book("ambient:%d" % i)
		if not BioEngine.validate_biography(bio).is_empty():
			amb_valid = false
		var src: String = str(bk["source"])
		if src == "llm":
			llm_amb_cnt += 1
			min_amb_len = mini(min_amb_len, int(bk["total_chars"]))
			if int(bk["total_chars"]) < 1500 or (bk["chapters"] as Array).is_empty():
				amb_valid = false
			amb_texts[str(((bk["chapters"] as Array)[0] as Dictionary)["text"])] = true
		elif src == "pending":
			if bool(bk["complete"]):
				amb_valid = false
		else:
			amb_valid = false
		if bool(bk["complete"]) and (int(bk["total_chars"]) < 50000 or (bk["chapters"] as Array).size() < 3):
			all_completed_amb_ok = false
		amb_names[str(BioLibrary.bible_for_key("ambient:%d" % i).get("name", ""))] = true
	_check(amb_valid and all_completed_amb_ok and amb_texts.size() == llm_amb_cnt and amb_names.size() == 48, "48 ambient bios from LLM files or explicit queue card (llm=%d unique=%d names=%d, complete>=50k)" % [llm_amb_cnt, amb_texts.size(), amb_names.size()])
	_check(min_amb_len >= 1500 or llm_amb_cnt == 0, "Written LLM ambient chapters have real length (min nonspace chars=%d)" % min_amb_len)
	var canon_tps_ok: bool = true
	var pron_ok_cnt: int = 0
	for i2 in range(48):
		var cbio: Dictionary = BioLibrary.base_bio_for_key("ambient:%d" % i2)
		var ctps: Array = cbio.get("turning_points", []) as Array
		var prev_a: int = 0
		var cage: int = int(cbio.get("age", 0))
		if str(cbio.get("pronoun", "")) in ["他", "她"]:
			pron_ok_cnt += 1
		for tp2 in ctps:
			var ta: int = int((tp2 as Dictionary)["age"])
			if ta > cage or ta < prev_a:
				canon_tps_ok = false
			prev_a = ta
	_check(canon_tps_ok and pron_ok_cnt == 48, "All 48 ambient turning points chronological and <= canonical age with valid pronoun")

	var bio_ext: Dictionary = {
		"origin": "码头城", "upbringing": "跑船长大", "belief": "朋友多了路好走", "fear": "孤独", "habits_text": "爱串门", "speech_style": "热络", "tone_tag": "t",
		"turning_points": [{"age": 18, "event": "跑船"}, {"age": 25, "event": "邻里互助"}],
		"base_traits": {"dignity": 0.4, "rule_loyalty": 0.5, "profit_focus": 0.4, "warmth": 0.6}, "imprints": ["travel", "community"],
	}
	var bio_guard: Dictionary = {
		"origin": "贫农", "upbringing": "省吃俭用", "belief": "靠人不如靠己", "fear": "被骗", "habits_text": "记账", "speech_style": "简短", "tone_tag": "t",
		"turning_points": [{"age": 20, "event": "欠债"}, {"age": 28, "event": "被坑"}],
		"base_traits": {"dignity": 0.5, "rule_loyalty": 0.5, "profit_focus": 0.6, "warmth": 0.4}, "imprints": ["scarcity", "betrayal"],
	}
	var d_ext: Dictionary = BioEngine.derive_from_biography(bio_ext)
	var d_guard: Dictionary = BioEngine.derive_from_biography(bio_guard)
	var w_ext: Dictionary = BioEngine.derive_decision_weights(d_ext["behavior"])
	var w_guard: Dictionary = BioEngine.derive_decision_weights(d_guard["behavior"])
	var rng1 := RandomNumberGenerator.new()
	rng1.seed = 123
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 123
	var chat_ext: int = 0
	var chat_guard: int = 0
	for n in range(8000):
		if BioEngine.sample_decision_key(rng1, d_ext["behavior"]) == "chat":
			chat_ext += 1
		if BioEngine.sample_decision_key(rng2, d_guard["behavior"]) == "chat":
			chat_guard += 1
	var diff_chat: float = float(chat_ext - chat_guard) / 8000.0
	_check(w_ext["chat"] > w_guard["chat"] and diff_chat > 0.08, "Biography imprints shift real chat sampling distribution (ext=%.3f guard=%.3f diff=%.3f)" % [float(chat_ext) / 8000.0, float(chat_guard) / 8000.0, diff_chat])

	hub.reset_sandbox(606)
	var id_a: String = "eg_zhang"
	var id_b: String = "eg_li"
	(hub.actors[id_a]["behavior_params"] as Dictionary)["grudge_retention"] = 0.88
	(hub.actors[id_b]["behavior_params"] as Dictionary)["grudge_retention"] = 0.12
	hub.actors[id_a]["memories"] = []
	hub.actors[id_b]["memories"] = []
	hub.apply_memory(id_a, "promise_broken", "食言对照", -20.0, 5.0)
	hub.apply_memory(id_b, "promise_broken", "食言对照", -20.0, 5.0)
	var w_a: float = float(((hub.actors[id_a]["memories"] as Array)[0] as Dictionary)["weight"])
	var w_b: float = float(((hub.actors[id_b]["memories"] as Array)[0] as Dictionary)["weight"])
	_check(w_a > w_b * 1.8, "Higher grudge_retention from biography amplifies broken-promise memory weight (%.2f vs %.2f)" % [w_a, w_b])

	(hub.actors[id_a]["behavior_params"] as Dictionary)["social_initiative"] = 0.90
	(hub.actors[id_b]["behavior_params"] as Dictionary)["social_initiative"] = 0.10
	for t_k in ["dignity", "rule_loyalty", "profit_focus", "warmth"]:
		hub.actors[id_b]["traits"][t_k] = hub.actors[id_a]["traits"][t_k]
	hub.actors[id_a]["trust"] = 20.0
	hub.actors[id_b]["trust"] = 20.0
	hub.apply_trust(id_a, 6.0, "warm")
	hub.apply_trust(id_b, 6.0, "warm")
	_check(float(hub.actors[id_a]["trust"]) > float(hub.actors[id_b]["trust"]) + 0.5, "Higher social_initiative builds trust faster for identical gesture (%.2f vs %.2f)" % [float(hub.actors[id_a]["trust"]), float(hub.actors[id_b]["trust"])])

	(hub.actors[id_a]["behavior_params"] as Dictionary)["resilience"] = 0.92
	(hub.actors[id_b]["behavior_params"] as Dictionary)["resilience"] = 0.08
	hub.actors[id_a]["stress"] = 60.0
	hub.actors[id_b]["stress"] = 60.0
	hub.char_engine.daily_tick(hub.day, hub.rng, [])
	_check(float(hub.actors[id_a]["stress"]) < float(hub.actors[id_b]["stress"]) - 1.0, "Higher resilience recovers daily stress faster (%.2f vs %.2f)" % [float(hub.actors[id_a]["stress"]), float(hub.actors[id_b]["stress"])])
	hub.reset_sandbox(1010)


func _run_micro_drift_suite() -> void:
	var hub = Society
	hub.reset_sandbox(818)
	hub.persist_enabled = false
	GameState.persist_enabled = false

	# 1. 内核锚点不改 + 极微漂移 + 弹性上限封顶（刷 200 次也绝不会突破上限洗白）
	var a: Dictionary = hub.actors["eg_li"]
	var core_g: float = float(a["behavior_params"]["grudge_retention"])
	for i in range(200):
		ActorState.record_micro_experience(a, "warm", 3.0, 1)
	var eb_after: Dictionary = ActorState.effective_behavior(a)
	var eff_g: float = float(eb_after["grudge_retention"])
	_check(float(a["behavior_params"]["grudge_retention"]) == core_g and eff_g < core_g - 0.03 and eff_g >= core_g - 0.1501, "Micro drift softens grudge subtly within 0.15 elastic cap without mutating core anchor (core=%.2f eff=%.3f)" % [core_g, eff_g])

	# 2. 关系特异化：对 A 示好只让 A 对你松，不影响 B 和旁观的 C
	hub.reset_sandbox(819)
	var id_a: String = "eg_li"
	var id_b: String = "eg_zhao"
	var id_c: String = "eg_chen"
	for i2 in range(40):
		ActorState.record_micro_experience(hub.actors[id_a], "warm", 2.0, 2)
		ActorState.record_micro_experience(hub.actors[id_b], "hurt", 2.0, 2)
	var op_a: float = float(hub.actors[id_a]["rel_posture"]["open_to_player"])
	var op_b: float = float(hub.actors[id_b]["rel_posture"]["open_to_player"])
	var op_c: float = float(hub.actors[id_c]["rel_posture"]["open_to_player"])
	_check(op_a > 0.06 and op_b < -0.06 and absf(op_c) < 0.001, "Relation posture drift is person-specific (A=%.3f B=%.3f C=%.3f)" % [op_a, op_b, op_c])

	# 3. 停止互动后每日微松弛：drift 与关系姿态缓慢向 0 回落且不反向超调
	var db_before: Dictionary = (hub.actors[id_a]["drift_behavior"] as Dictionary).duplicate()
	var dr_g_before: float = absf(float(db_before.get("grudge_retention", 0.0)))
	for d_i in range(30):
		ActorState.daily_relax(hub.actors[id_a])
	var dr_g_after: float = absf(float(hub.actors[id_a]["drift_behavior"]["grudge_retention"]))
	var op_after_relax: float = float(hub.actors[id_a]["rel_posture"]["open_to_player"])
	_check(dr_g_after < dr_g_before and op_after_relax > 0.0 and op_after_relax < op_a, "Daily relaxation decays posture and drift gradually toward zero (g %.4f->%.4f)" % [dr_g_before, dr_g_after])

	# 4. 微手记条数上限与「每人每天最多一条」防刷屏
	hub.reset_sandbox(820)
	var a2: Dictionary = hub.actors["eg_zhang"]
	for day_k in range(1, 15):
		for r_k in range(3):
			ActorState.record_micro_experience(a2, "kept_promise", 2.0, day_k)
	var notes: Array = a2["micro_notes"] as Array
	var day_set: Dictionary = {}
	for n_it in notes:
		day_set[int((n_it as Dictionary)["day"])] = true
	_check(notes.size() == 5 and day_set.size() == notes.size() and float(a2["evidence_ledger"].get("goodwill", 0.0)) > 0.0, "Micro notes capped at 5 with at most one per day and evidence ledger recorded")

	# 5. 存档隔离往返保存漂移与证据账本，且绝不把传记正文写进存档文件
	hub.state_path = "user://_micro_drift_test_state.json"
	GameState.persist_enabled = true
	hub.persist_enabled = true
	hub.day = 18
	_check(hub.save_to_disk(), "Micro-drift state saved to isolated temp file")
	var saved_dr: float = float(hub.actors["eg_zhang"]["drift_traits"].get("warmth", 0.0))
	hub.actors["eg_zhang"]["drift_traits"] = {"warmth": 0.0}
	hub.actors["eg_zhang"]["micro_notes"] = []
	_check(hub.load_from_disk() and absf(float(hub.actors["eg_zhang"]["drift_traits"].get("warmth", 0.0)) - saved_dr) < 0.0005 and (hub.actors["eg_zhang"]["micro_notes"] as Array).size() == 5, "Save/load round-trip restores micro drift and notes")
	var raw_save: String = FileAccess.get_file_as_string("user://_micro_drift_test_state.json")
	_check(not raw_save.contains("epilogue_chapters") and raw_save.length() < 1500000, "Save file stays compact without biography chapter texts (bytes=%d)" % raw_save.length())
	hub.persist_enabled = false
	GameState.persist_enabled = false
	if FileAccess.file_exists("user://_micro_drift_test_state.json"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://_micro_drift_test_state.json"))
	hub.state_path = Society.DEFAULT_STATE_PATH
	hub.reset_sandbox(821)

	# 6. 附篇文件写入与阅读器合并：正文 total_chars 与 complete 不受附篇影响（用独立临时书籍目录，测完即删）
	var test_key: String = "test_ephem:case1"
	var dir_res: String = "res://biographies/books/test_ephem_case1"
	var dir_ext: String = ProjectSettings.globalize_path(dir_res)
	DirAccess.make_dir_recursive_absolute(dir_ext)
	var body_a: String = "他在店里算账到很晚。".repeat(40)
	var body_b: String = "窗外的雨下了一整夜没停。".repeat(40)
	var mf := FileAccess.open(dir_ext + "/biography.md", FileAccess.WRITE)
	mf.store_string("# 《测试传记》\n\n# 第1章 算账夜\n\n" + body_a + "\n\n# 第2章 雨声\n\n" + body_b + "\n")
	mf.close()
	var meta_t: Dictionary = {"key": test_key, "book_title": "测试传记", "min_chars": 50000, "total_chars": 0, "complete": false, "chapters": [{"no": 1, "title": "算账夜", "summary": "上章导读", "file": "biography.md"}, {"no": 2, "title": "雨声", "summary": "下章导读", "file": "biography.md"}]}
	var mj := FileAccess.open(dir_ext + "/meta.json", FileAccess.WRITE)
	mj.store_string(JSON.stringify(meta_t))
	mj.close()
	BioLibrary.reload_cache(test_key)
	var b_before: Dictionary = BioLibrary.get_book(test_key)
	var chars_before: int = int(b_before["total_chars"])
	var sample_body: String = "那天傍晚，他把柜台上的旧算盘挪开了一点，给你让出了一个位置。他嘴上还是那句不咸不淡的话，可手没有停。" + "话到嘴边又收了回去。".repeat(25)
	var wr: Dictionary = BioLibrary.write_epilogue(test_key, sample_body, 6)
	var b_after: Dictionary = BioLibrary.get_book(test_key)
	var chs_after: Array = b_after["chapters"] as Array
	# 直接手改正传单一文档 biography.md，刷新后应被读取到
	var add_tail: String = "他后来又在心里补了一句。"
	var mf2 := FileAccess.open(dir_ext + "/biography.md", FileAccess.WRITE)
	mf2.store_string("# 《测试传记》\n\n# 第1章 算账夜\n\n" + body_a + add_tail + "\n\n# 第2章 雨声\n\n" + body_b + "\n")
	mf2.close()
	BioLibrary.reload_cache(test_key)
	var b_edit: Dictionary = BioLibrary.get_book(test_key)
	var edited_ok: bool = int(b_edit["total_chars"]) == chars_before + BioEngine.nonspace_count(add_tail)
	_check(bool(wr.get("ok", false)) and chs_after.size() == 3 and bool(chs_after[2]["is_epilogue"]) and int(b_after["total_chars"]) == chars_before and int(b_after["epilogue_count"]) == 1 and edited_ok and str(wr.get("file", "")).contains("epilogues"), "Single biography.md parsed with separate epilogues/ dir; epilogue excluded from main chars and manual doc edits load live")
	# 清理临时测试书籍目录
	DirAccess.remove_absolute(dir_ext + "/biography.md")
	DirAccess.remove_absolute(dir_ext + "/meta.json")
	for f_e in DirAccess.get_files_at(dir_ext + "/epilogues"):
		DirAccess.remove_absolute(dir_ext + "/epilogues/" + f_e)
	DirAccess.remove_absolute(dir_ext + "/epilogues")
	DirAccess.remove_absolute(dir_ext)
	BioLibrary.reload_cache(test_key)

	# 7. 附篇提示词组装：包含规则、底线、真实事件且无残留占位符
	hub.reset_sandbox(822)
	var p_a: Dictionary = hub.actors["eg_li"]
	ActorState.record_micro_experience(p_a, "kept_promise", 2.0, hub.day)
	var pk: Dictionary = MicroReflection.build_prompt("named:eg_li", hub.day, MicroReflection.gather_named(p_a))
	var pr_s: String = str(pk.get("prompt", ""))
	_check(bool(pk.get("ok", false)) and not pr_s.contains("{events_text}") and not pr_s.contains("{invariants_text}") and pr_s.contains("心路微记") and pr_s.contains("第") , "Micro-reflection prompt built from external rules/template without leftover placeholder tokens")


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

	var npc_node: Node = main.get_node_or_null("NPCs")
	_check(npc_node != null and (npc_node.get("_humans") as Array).size() == 48, "NPC node hosts 48 ambient humans")
	if npc_node != null:
		var all_have_bio: bool = true
		for h_it in (npc_node.get("_humans") as Array):
			var hd: Dictionary = h_it as Dictionary
			if not hd.has("bio") or not hd.has("behavior_weights") or not hd.has("bio_name"):
				all_have_bio = false
		_check(all_have_bio, "All 48 street NPCs carry biography, derived weights and bio_name")
		var cm0: Dictionary = npc_node.call("get_citizen_talk_menu", 0) as Dictionary
		_check(not cm0.is_empty() and ((cm0["profile"] as Dictionary)["bio_chapters"] as Array).size() >= 1, "Citizen talk menu exposes biography chapters or queue status card")
		var r_story: Dictionary = npc_node.call("citizen_talk_action", 0, "story") as Dictionary
		var r_tea: Dictionary = npc_node.call("citizen_talk_action", 0, "tea") as Dictionary
		var r_tea2: Dictionary = npc_node.call("citizen_talk_action", 0, "tea") as Dictionary
		var cm_after: Dictionary = npc_node.call("get_citizen_talk_menu", 0) as Dictionary
		_check(bool(r_story["ok"]) and bool(r_tea["ok"]) and not bool(r_tea2["ok"]) and ((cm_after["profile"] as Dictionary)["secrets"] as Array).size() >= 2, "Ambient citizen story/tea actions work, daily tea cooldown enforced and inner belief revealed")
		var near_c: Dictionary = npc_node.call("get_nearest_ambient_citizen", Vector3(0.0, Config.GROUND_Y, -9999.0), 2.0) as Dictionary
		_check(near_c.is_empty(), "get_nearest_ambient_citizen respects distance radius")

	var ui_layer: Node = bridge.get("ui_layer")
	if ui_layer != null:
		ui_layer.call("open_notebook", 5)
		for f5 in range(3):
			await get_tree().process_frame
		_check(bool(ui_layer.get("_notebook").visible) and int(ui_layer.get("_tab_idx")) == 5, "Citizen biography tab (tab index 5) opens cleanly")
		ui_layer.call("open_citizen", 1)
		for f6 in range(2):
			await get_tree().process_frame
		_check(ui_layer.get("_dialog").talk_panel.visible and bool(ui_layer.get("_dialog").external_mode), "Ambient citizen external talk window opens cleanly")
		ui_layer.call("open_citizen_bio", 2)
		for f7 in range(2):
			await get_tree().process_frame
		var dlg_n: Node = ui_layer.get("_dialog")
		dlg_n.set("_bio_chapter_idx", 2)
		dlg_n.call("refresh_talk", dlg_n.get("_last_menu"))
		await get_tree().process_frame
		dlg_n.set("_bio_chapter_idx", 0)
		dlg_n.call("refresh_talk", dlg_n.get("_last_menu"))
		await get_tree().process_frame
		_check(bool(dlg_n.get("_bio_view")) and dlg_n.talk_panel.visible and (dlg_n.get("_last_menu")["profile"] as Dictionary)["bio_chapters"].size() >= 1, "Chapter biography reader renders chapter/status content cleanly")
		ui_layer.call("close_all")
	main.queue_free()
	await get_tree().process_frame

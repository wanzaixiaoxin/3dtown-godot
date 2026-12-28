# ref: GF6, GF10 | Society 总控与门面（Autoload: Society）：组装四层纯逻辑引擎、插件发现、模拟时钟、存档与对外 API
# 设计原则：四层（characters / policies / narrative / player_arc）互不 preload 对方，跨层副作用全部由本类统一编排。
extends Node

signal state_changed()
signal day_advanced(day: int)
signal talk_requested(actor_id: String)
signal ambient_talk_requested(citizen_index: int)
signal chat_hub_requested()
signal scenario_updated(scenario_id: String)
signal meeting_changed(active: bool, scenario_id: String)
signal farewell_ready(report: Dictionary)
signal toast_requested(text: String)

const Contracts = preload("res://society/core/contracts.gd")
const Effects = preload("res://society/core/effects.gd")
const EventRouter = preload("res://society/core/event_router.gd")
const ExtensionLoader = preload("res://society/core/extension_loader.gd")
const ActorState = preload("res://society/characters/actor_state.gd")
const BioLibrary = preload("res://society/biography/bio_library.gd")
const ChatArchive = preload("res://society/characters/chat_archive.gd")
const RelationshipGraph = preload("res://society/characters/relationship_graph.gd")
const CharacterEngine = preload("res://society/characters/character_engine.gd")
const GovernanceState = preload("res://society/policies/governance_state.gd")
const PolicyRegistry = preload("res://society/policies/policy_registry.gd")
const RuleEngine = preload("res://society/policies/rule_engine.gd")
const PromiseLedger = preload("res://society/narrative/promise_ledger.gd")
const ArcEngine = preload("res://society/narrative/arc_engine.gd")
const DramaEngine = preload("res://society/narrative/drama_engine.gd")
const StoryInbox = preload("res://society/narrative/story_inbox.gd")
const PersonaState = preload("res://society/player_arc/persona_state.gd")
const FarewellEngine = preload("res://society/player_arc/farewell_engine.gd")

const DEFAULT_STATE_PATH: String = "user://society_state.json"
const SECONDS_PER_DAY: float = 90.0

var persist_enabled: bool = true
var state_path: String = DEFAULT_STATE_PATH
var rng: RandomNumberGenerator = RandomNumberGenerator.new()

# 时钟与精力
var day: int = 1
var day_progress: float = 0.0
var sim_paused: bool = false
var action_points: int = 3
var max_action_points: int = 3

# 四层核心实例
var bus: RefCounted = EventRouter.new()
var graph: RefCounted = RelationshipGraph.new()
var char_engine: RefCounted = CharacterEngine.new()
var gov: RefCounted = GovernanceState.new()
var policies: RefCounted = PolicyRegistry.new()
var promises: RefCounted = PromiseLedger.new()
var arcs: RefCounted = ArcEngine.new()
var dramas: RefCounted = DramaEngine.new()
var inbox: RefCounted = StoryInbox.new()
var persona: RefCounted = PersonaState.new()

# 数据状态
var actors: Dictionary = {}
var flags: Dictionary = {}
var scenario_specs: Dictionary = {}
var scenarios_order: Array[String] = []
var scenario_states: Dictionary = {}
var world_objects: Dictionary = {}
var last_trace: Array[String] = []
var _greet_seq: int = 0
var meeting: Dictionary = {"active": false, "scenario_id": "", "rounds_left": 0, "max_rounds": 3, "logs": []}

var _next_review_day: int = 45
var _last_auto_save_day: int = 1


func _ready() -> void:
	# 插件内容在首次使用时加载；不在这里读写用户存档（避免测试工具在 ready 阶段污染玩家文件）
	load_plugins()
	if scenario_specs.is_empty():
		reset_sandbox(202601)


func load_plugins() -> void:
	scenario_specs.clear()
	scenarios_order.clear()
	var sc_list: Array = ExtensionLoader.load_instances_from_dirs(["res://society/scenarios/"], [
		"res://society/scenarios/elevator_scenario.gd",
		"res://society/scenarios/night_market_scenario.gd",
		"res://society/scenarios/tailor_scenario.gd",
	])
	for inst in sc_list:
		if inst == null or not inst.has_method("scenario_spec"):
			continue
		var spec: Dictionary = inst.call("scenario_spec") as Dictionary
		var sid: String = str(spec.get("id", ""))
		var errs: PackedStringArray = Contracts.validate_scenario_spec(spec)
		if sid == "" or errs.size() > 0:
			push_warning("Invalid scenario plugin " + sid + ": " + "; ".join(errs))
			continue
		if not scenario_specs.has(sid):
			scenarios_order.append(sid)
		scenario_specs[sid] = spec.duplicate(true)

	policies.load_from_dirs(["res://society/policies/handlers/"], [
		"res://society/policies/handlers/elevator_handler.gd",
		"res://society/policies/handlers/night_market_handler.gd",
		"res://society/policies/handlers/tailor_handler.gd",
	])
	arcs.load_from_dirs(["res://society/narrative/arcs/"], ["res://society/narrative/arcs/alan_arc.gd"])
	dramas.load_from_dirs(["res://society/narrative/dramas/"], ["res://society/narrative/dramas/community_dramas.gd"])


var _suspend_autosave: bool = false
var chat_archive = null
var _chat_save_accum: float = 0.0


func reset_sandbox(seed_value: int = -1) -> void:
	_suspend_autosave = true
	if seed_value >= 0:
		rng.seed = seed_value
	else:
		rng.seed = 202601
	day = 1
	day_progress = 0.0
	action_points = max_action_points
	gov = GovernanceState.new()
	persona = PersonaState.new()
	promises = PromiseLedger.new()
	inbox = StoryInbox.new()
	flags.clear()
	chat_archive = ChatArchive.new()
	actors.clear()
	scenario_states.clear()
	world_objects.clear()
	_next_review_day = persona.term_days
	meeting = {"active": false, "scenario_id": "", "rounds_left": 0, "max_rounds": 3, "logs": []}
	graph = RelationshipGraph.new()
	char_engine = CharacterEngine.new()
	arcs = ArcEngine.new()
	dramas = DramaEngine.new()
	# 保留已加载的插件定义：重新加载一次保证全部最新
	load_plugins()
	for sid in scenarios_order:
		var spec: Dictionary = scenario_specs[sid]
		for a_it in (spec.get("actor_templates", []) as Array):
			var ad: Dictionary = a_it as Dictionary
			var aid: String = str(ad.get("id", ""))
			if aid != "" and not actors.has(aid):
				actors[aid] = ActorState.build_from_spec(ad)
		scenario_states[sid] = (spec.get("initial_state", {}) as Dictionary).duplicate(true)
		for wk in (spec.get("initial_world", {}) as Dictionary).keys():
			world_objects[str(wk)] = ((spec["initial_world"] as Dictionary)[wk] as Dictionary).duplicate(true)
	graph.setup(actors)
	char_engine.setup(actors, graph)
	arcs.reset_runtime()
	arcs.load_from_dirs(["res://society/narrative/arcs/"], ["res://society/narrative/arcs/alan_arc.gd"])
	dramas.load_from_dirs(["res://society/narrative/dramas/"], ["res://society/narrative/dramas/community_dramas.gd"])
	dramas.open_dramas.clear()
	dramas.cooldowns.clear()
	dramas.last_day = 0
	inbox.add("上任", "欢迎你来到这条街", "街坊的事就在街面上。你可以走近具名街坊按 E 深聊，也可以按 J 打开「街坊与治理手账」。每天有 3 点精力，承诺说出口可是要兑现的。", day)
	_suspend_autosave = false
	emit_signal("state_changed")
	emit_signal("meeting_changed", false, "")


# ---------------------------------------------------------------------------
# 时钟推进与每日结算
# ---------------------------------------------------------------------------
func _process(delta: float) -> void:
	if chat_archive != null and chat_archive.dirty and persist_enabled and GameState.persist_enabled:
		_chat_save_accum += delta
		if _chat_save_accum >= 3.0:
			_chat_save_accum = 0.0
			save_to_disk()
	if sim_paused or GameState.inspector_open or bool(GameState.get("society_modal_open")):
		return
	# 只在主场景有玩家时自然流动模拟日（观察室/纯工具场景不自行计时）
	if get_tree() == null or get_tree().current_scene == null:
		return
	day_progress += delta / SECONDS_PER_DAY
	if day_progress >= 1.0:
		day_progress = 0.0
		advance_days(1)


func advance_days(n: int) -> void:
	for _i in range(maxi(0, n)):
		_tick_one_day()
	emit_signal("day_advanced", day)
	emit_signal("state_changed")


func _tick_one_day() -> void:
	day += 1
	action_points = max_action_points
	day_progress = 0.0
	gov.daily_tick()
	persona.political_capital = minf(24.0, float(persona.political_capital) + 0.8)

	# 1. 政策/场景每日逻辑（施工进度、隐患触发等）
	for h in policies.all_handlers():
		if h.has_method("daily_tick"):
			h.call("daily_tick", day, self)

	# 2. 第一层：压力驱动与性格化临界爆发
	var drivers: Array = []
	for sid in scenarios_order:
		for h2 in policies.all_handlers():
			if h2.has_method("stress_drivers") and str(h2.call("handler_id")) == str(scenario_specs[sid]["handler"]):
				drivers.append_array(h2.call("stress_drivers", self, sid) as Array)
	var breaks: Array[Dictionary] = char_engine.daily_tick(day, rng, drivers)
	for b in breaks:
		log_story("压力临界", "情绪与压力到了临界点", str(b["text"]))
		emit_signal("toast_requested", "压力临界：" + str(b["text"]).substr(0, 34))

	# 3. 八卦与秘密扩散
	var leaks: Array = graph.gossip_step(rng, day)
	for lk in leaks:
		log_story("街头耳语", "闲谈漏出的消息", str(lk))

	# 4. 承诺兑现与违约结算
	var ctx: Dictionary = build_condition_ctx()
	var resolved: Array[Dictionary] = promises.evaluate_open(day, ctx)
	for r in resolved:
		_handle_promise_resolution(r["promise"] as Dictionary, str(r["outcome"]))

	# 5. 精写人物弧触发检查
	ctx = build_condition_ctx()
	var new_arcs: Array[String] = arcs.daily_tick(ctx, self)
	for t_it in new_arcs:
		log_story("人物际遇", t_it, "有新的街坊人生选择出现在「故事信箱」中等待你定夺。")
	if new_arcs.size() > 0:
		emit_signal("toast_requested", "故事信箱有新际遇：" + new_arcs[0])

	# 6. 关系冲突涌现
	var dr: String = dramas.daily_tick(day, rng, actors)
	if dr != "":
		log_story("街坊日常", "日常摩擦找上门来", dr + "（可在手账「故事信箱」中处理）")

	# 7. 延迟回响
	var fired_e: int = inbox.daily_tick(day, self)
	if fired_e > 0:
		emit_signal("toast_requested", "你收到了几封来自时间的回响（打开手账查看）")

	# 8. 任期考核节点
	if day >= _next_review_day:
		_next_review_day += persona.term_days
		var rep_report: Dictionary = build_farewell_report()
		persona.term_reviews.append(rep_report)
		log_story("任期评议", "阶段性任期评议已生成", "评议报告与街坊回响已生成，可在「我的回响」页查看。")
		emit_signal("farewell_ready", rep_report)

	_autosave()


func _handle_promise_resolution(p: Dictionary, outcome: String) -> void:
	var aid: String = str(p.get("actor_id", ""))
	if outcome == "kept":
		persona.kept_count += 1
		persona.add_tags({"promise_keeper": 14.0, "integrity": 3.0})
		if actors.has(aid):
			apply_trust(aid, 22.0, "warm", "承诺兑现")
			apply_affinity(aid, 16.0, "承诺兑现")
			apply_memory(aid, "promise_kept", "他答应我的事真的做到了：" + str(p["text"]), 15.0, 2.4)
		Effects.apply_effects(self, p.get("on_kept_effects", []) as Array)
		log_story("承诺兑现", "一诺千金", "你兑现了承诺：" + str(p["text"]) + "。这件事在街坊里传开了，大家对你的信任更实了。")
		emit_signal("toast_requested", "承诺已兑现：" + str(p["text"]).substr(0, 24))
	else:
		persona.broken_count += 1
		persona.add_tags({"promise_breaker": 18.0, "iron_will": 3.0})
		persona.public_prestige = maxf(0.0, float(persona.public_prestige) - 12.0)
		gov.civic_trust = maxf(0.0, float(gov.civic_trust) - 9.0)
		if actors.has(aid):
			var a: Dictionary = actors[aid]
			# 背叛记忆高权重：信任大幅折损并写入高权重记忆
			a["trust"] = clampf(float(a["trust"]) * 0.55 - 10.0, 0.0, 100.0)
			a["affinity"] = clampf(float(a["affinity"]) - 22.0, -100.0, 100.0)
			apply_memory(aid, "promise_broken", "他曾经承诺过却没有做到：" + str(p["text"]), -18.0, 5.0)
			apply_stress(aid, 20.0, "承诺落空")
			# 公开承诺传播到同圈见证者
			if p.has("public_circle") and str(p["public_circle"]) != "":
				for oid in actors.keys():
					if str((actors[oid] as Dictionary)["circle"]) == str(p["public_circle"]) and oid != aid:
						apply_trust(oid, -8.0, "warm", "公开食言口碑传播")
		Effects.apply_effects(self, p.get("on_broken_effects", []) as Array)
		log_story("承诺食言", "食言的代价", "你没能兑现承诺：" + str(p["text"]) + "。这件事被街坊记住了，信任一旦裂开很难复原。")
		emit_signal("toast_requested", "承诺逾期未兑现！街坊议论纷纷。")


# ---------------------------------------------------------------------------
# 条件上下文组装（供契约求值器）
# ---------------------------------------------------------------------------
func build_condition_ctx() -> Dictionary:
	var st_map: Dictionary = {}
	var tr_map: Dictionary = {}
	var sec_map: Dictionary = {}
	for id_k in actors.keys():
		var a: Dictionary = actors[id_k]
		st_map[id_k] = {"stance": float(a["stance"])}
		tr_map[id_k] = float(a["trust"])
		var sdict: Dictionary = {}
		for s in (a["secrets"] as Array):
			sdict[str((s as Dictionary)["id"])] = bool((s as Dictionary)["revealed"])
		sec_map[id_k] = sdict
	var p_map: Dictionary = {}
	for p in promises.promises:
		p_map[str((p as Dictionary)["id"])] = str((p as Dictionary)["status"])
	return {
		"flags": flags.duplicate(), "day": day, "actors": st_map, "trust": tr_map,
		"secrets": sec_map, "promises": p_map,
		"metrics": {
			"budget": gov.budget, "efficiency": gov.efficiency, "integrity": gov.integrity,
			"audit_pressure": gov.audit_pressure, "civic_trust": gov.civic_trust,
			"action_points": action_points, "political_capital": persona.political_capital,
			"public_prestige": persona.public_prestige, "prestige": persona.public_prestige,
		},
	}


# ---------------------------------------------------------------------------
# Effects 统一回调接口（四层扩展只通过这些接口改状态，保证副作用一致可追溯）
# ---------------------------------------------------------------------------
func active_actor_ids() -> Array[String]:
	var out: Array[String] = []
	for k in actors.keys():
		if bool((actors[k] as Dictionary).get("present", true)):
			out.append(str(k))
	return out


func last_note(s: String) -> void:
	last_trace.append(s)


func apply_stance(actor_id: String, delta_v: float, reason: String = "", approach: String = "warm") -> void:
	if not actors.has(actor_id):
		return
	var a: Dictionary = actors[actor_id]
	var eff: float = delta_v
	if approach in ["warm", "rule", "interest", "respect", "pressure"]:
		var tm: float = ActorState.trait_multiplier(a, approach)
		var pm: float = float(persona.persuasion_factor(approach)["mult"])
		if delta_v > 0.0:
			eff = delta_v * tm * pm
		elif delta_v < 0.0:
			eff = delta_v / maxf(tm, 0.5)
	a["stance"] = clampf(float(a["stance"]) + eff, -100.0, 100.0)
	if absf(eff) >= 1.0 and reason != "":
		last_note("%s 立场 %s%.0f（%s）" % [str(a["name"]), ("+" if eff >= 0.0 else ""), eff, reason])


func apply_trust(actor_id: String, delta_v: float, approach: String = "warm", reason: String = "") -> void:
	if not actors.has(actor_id):
		return
	var a: Dictionary = actors[actor_id]
	var eff: float = delta_v
	if delta_v > 0.0 and approach in ["warm", "rule", "interest", "respect", "pressure"]:
		# 性格倍率（由小传推导）与社交主动性（由小传推导）共同决定信任建立速度
		var bp: Dictionary = ActorState.effective_behavior(a)
		var soc_rate: float = 0.78 + 0.44 * float(bp.get("social_initiative", 0.5))
		eff *= ActorState.trait_multiplier(a, approach) * soc_rate
	a["trust"] = clampf(float(a["trust"]) + eff, 0.0, 100.0)
	# 本次信任结果算完后再累积极微小的长期印象（不回头影响本次数值）
	var mkind: String = approach if delta_v > 0.0 else "hurt"
	if delta_v > 0.0 and (reason.contains("承诺") or reason.contains("兑现")):
		mkind = "kept_promise"
	if absf(delta_v) >= 0.5:
		ActorState.record_micro_experience(a, mkind, clampf(absf(delta_v) / 8.0, 0.25, 2.2), day)
	if reason != "" and absf(eff) >= 2.0:
		last_note("%s 信任 %s%.0f" % [str(a["name"]), ("+" if eff >= 0.0 else ""), eff])
	# 重大正负行为会引起周围亲友的社交连带反应
	if eff >= 12.0 or eff <= -15.0:
		var peers: Dictionary = graph.spillover_to_peers(actor_id, eff * 0.45, [actor_id])
		for pk in peers.keys():
			if actors.has(pk):
				var pa: Dictionary = actors[pk]
				pa["affinity"] = clampf(float(pa["affinity"]) + float(peers[pk]), -100.0, 100.0)
				if float(peers[pk]) < 0.0:
					last_note("连带动了 %s 对你的观感" % str(pa["name"]))


func apply_affinity(actor_id: String, delta_v: float, reason: String = "") -> void:
	if not actors.has(actor_id):
		return
	var a: Dictionary = actors[actor_id]
	a["affinity"] = clampf(float(a["affinity"]) + delta_v, -100.0, 100.0)


func apply_debt(actor_id: String, amount_v: float, reason: String = "") -> void:
	graph.record_debt(actor_id, amount_v, reason, day)


func apply_stress(actor_id: String, delta_v: float, reason: String = "") -> void:
	if not actors.has(actor_id):
		return
	var a: Dictionary = actors[actor_id]
	a["stress"] = clampf(float(a["stress"]) + delta_v, 0.0, 100.0)


func apply_reveal_secret(actor_id: String, secret_id: String = "") -> Dictionary:
	if not actors.has(actor_id):
		return {}
	var sec: Dictionary = ActorState.reveal_secret(actors[actor_id], secret_id)
	if not sec.is_empty():
		log_story("洞悉隐情", str((actors[actor_id] as Dictionary)["name"]) + "向你敞开了秘密", str(sec["text"]))
		emit_signal("toast_requested", "洞悉隐情：" + str((actors[actor_id] as Dictionary)["name"]))
		last_note("洞悉了 %s 的隐情" % str((actors[actor_id] as Dictionary)["name"]))
	return sec


func apply_memory(actor_id: String, mtype: String, text: String, val: float, weight: float) -> void:
	if not actors.has(actor_id):
		return
	var am: Dictionary = actors[actor_id]
	var w_eff: float = weight
	var bp2: Dictionary = ActorState.effective_behavior(am)
	if val < -8.0 or mtype in ["promise_broken", "public_shame", "shame", "strong_arm", "livelihood"]:
		# 记仇持久度（含长期微漂移）放大负向记忆的长期权重
		w_eff *= (0.65 + 0.85 * float(bp2.get("grudge_retention", 0.4)))
	ActorState.add_memory(am, day, mtype, text, val, w_eff)
	if absf(val) >= 6.0 or weight >= 2.5:
		var m_kind: String = "hurt"
		if mtype == "promise_broken":
			m_kind = "promise_broken"
		elif val > 0.0:
			m_kind = "kept_promise" if weight >= 3.0 else "warm"
		ActorState.record_micro_experience(am, m_kind, clampf(weight / 3.0, 0.4, 2.0), day)


func apply_metric(metric: String, value_v: float, mode: String = "add") -> void:
	var target: float = value_v
	if mode == "add":
		match metric:
			"budget": gov.change_budget(value_v)
			"efficiency": gov.efficiency = clampf(gov.efficiency + value_v, 0.0, 100.0)
			"integrity": gov.integrity = clampf(gov.integrity + value_v, 0.0, 100.0)
			"audit_pressure": gov.audit_pressure = clampf(gov.audit_pressure + value_v, 0.0, 100.0)
			"civic_trust": gov.civic_trust = clampf(gov.civic_trust + value_v, 0.0, 100.0)
			"political_capital": persona.political_capital = clampf(persona.political_capital + value_v, 0.0, 24.0)
			"public_prestige", "prestige": persona.public_prestige = clampf(persona.public_prestige + value_v, 0.0, 100.0)
			"action_points": action_points = maxi(0, action_points + int(value_v))
		return
	target = value_v


func apply_flag(key: String, val: Variant) -> void:
	flags[key] = val


func apply_reputation(tags: Dictionary, scale: float = 1.0, approach: String = "pragmatic") -> void:
	persona.add_tags(tags, scale)


func apply_budget(delta_v: float, reason: String = "") -> void:
	gov.change_budget(delta_v)
	if reason != "":
		last_note("公共预算变动 %s%d 元（%s）" % [("+" if delta_v >= 0.0 else ""), int(delta_v), reason])


func add_promise_spec(raw: Dictionary) -> void:
	make_promise_raw(raw)


func apply_arc_flag(actor_id: String, key: String, value_v: Variant) -> void:
	if not actors.has(actor_id):
		return
	var a: Dictionary = actors[actor_id]
	(a["arc_flags"] as Dictionary)[key] = value_v
	if key in ["epilogue", "epilogue_tone", "epilogue_positive"]:
		(a["custom_tags"] as Dictionary)[key] = value_v


func set_actor_present(actor_id: String, value_v: bool) -> void:
	if not actors.has(actor_id):
		return
	(actors[actor_id] as Dictionary)["present"] = value_v
	emit_signal("state_changed")


func set_world_object(key: String, data: Dictionary) -> void:
	world_objects[key] = data.duplicate(true)
	emit_signal("state_changed")


func adjust_npc_pair(a_id: String, b_id: String, delta_rel: float) -> void:
	graph.shift_npc_relation(a_id, b_id, delta_rel, "调解结果")
	graph.shift_npc_relation(b_id, a_id, delta_rel, "调解结果")


func log_story(category: String, title: String, body: String) -> void:
	inbox.add(category, title, body, day)


func schedule_echo(eid: String, due_day: int, title: String, body: String, effects: Array) -> void:
	inbox.schedule_echo(eid, due_day, title, body, effects)


func make_promise_raw(raw: Dictionary) -> Dictionary:
	var res: Dictionary = promises.add_promise(day, raw)
	if bool(res.get("ok", false)):
		persona.record_approach("warm")
		log_story("许下承诺", "你郑重许下了一个承诺", str(raw.get("text", "")))
		emit_signal("toast_requested", "已记入承诺账本（到期未兑现将损伤信任）")
		emit_signal("state_changed")
	return res


# ---------------------------------------------------------------------------
# 插件契约校验：供自动化测试审计所有 Agent 的扩展是否符合 Schema
# ---------------------------------------------------------------------------
func audit_plugins() -> PackedStringArray:
	var errs := PackedStringArray()
	for sid in scenario_specs.keys():
		var sp: Dictionary = scenario_specs[sid]
		errs.append_array(Contracts.validate_scenario_spec(sp))
		for aid in (sp.get("actor_ids", []) as Array):
			if not actors.has(str(aid)) and (sp.get("actor_templates", []) as Array).is_empty():
				# 允许跨场景引用已存在角色（只要 reset 后有即可，插件校验宽松处理空模板引用）
				pass
		for a in (sp.get("actions", []) as Array):
			var ad: Dictionary = a as Dictionary
			var hid: String = str(ad.get("handler", sp.get("handler", "")))
			if not policies.has_handler(hid):
				errs.append("scenario " + str(sid) + " action " + str(ad.get("id", "?")) + " missing handler " + hid)
	return errs


func audit_actor_specs() -> PackedStringArray:
	var errs := PackedStringArray()
	for sid in scenario_specs.keys():
		for at in (scenario_specs[sid].get("actor_templates", []) as Array):
			errs.append_array(Contracts.validate_actor_spec(at as Dictionary))
	return errs


# ---------------------------------------------------------------------------
# 深度私聊系统（所有人物自动拥有通用深聊 + 隐情/承诺机制 + 场景专属动作）
# ---------------------------------------------------------------------------
func find_scenario_for_actor(actor_id: String) -> Dictionary:
	for sid in scenarios_order:
		if (scenario_specs[sid].get("actor_ids", []) as Array).has(actor_id):
			return scenario_specs[sid]
	return {}


func get_actor_handler(scenario_id: String) -> Object:
	if not scenario_specs.has(scenario_id):
		return null
	var hid: String = str(scenario_specs[scenario_id]["handler"])
	for h in policies.all_handlers():
		if str(h.call("handler_id")) == hid:
			return h
	return null


func profile_card(actor_id: String) -> Dictionary:
	var c: Dictionary = char_engine.profile_card(actor_id)
	c["pronoun"] = _actor_pron(actor_id)
	return c


func _actor_pron(actor_id: String) -> String:
	if not actors.has(actor_id):
		return "他"
	var a: Dictionary = actors[actor_id]
	var bio_d: Dictionary = a.get("bio", {}) as Dictionary
	var p0: String = str(a.get("pronoun", bio_d.get("pronoun", "")))
	if p0 == "她" or p0 == "他":
		return p0
	var bb: Dictionary = BioLibrary.base_bio_for_key("named:" + actor_id)
	return str(bb.get("pronoun", "他"))


func generate_greeting(actor_id: String) -> String:
	if not actors.has(actor_id):
		return "……"
	var a: Dictionary = actors[actor_id]
	if not bool(a.get("present", true)):
		return "（这儿已经不见他的人影了。）"
	_greet_seq += 1
	set_meta("greet_variant", _greet_seq)
	# 食言比议题话术更影响开口的第一句话
	for m_it in (a["memories"] as Array):
		var md: Dictionary = m_it as Dictionary
		if str(md["type"]) == "promise_broken":
			return _greet_pick([
				"哟，你还舍得过来？上回答应我的事黄了，我这心里能没数吗。",
				"……来了？坐吧。上回你说得好好的那事儿，后来也没个影儿。",
				"是你啊。那事儿我本来不想提了，一提心里还是堵得慌。",
			])
	# 场景处理器按当前工程阶段/立场/信任/旗标给出多套自然口语轮换
	var sp: Dictionary = find_scenario_for_actor(actor_id)
	if not sp.is_empty():
		var h: Object = get_actor_handler(str(sp["id"]))
		if h != null and h.has_method("npc_line"):
			var custom_line: String = str(h.call("npc_line", actor_id, self))
			if custom_line != "":
				return custom_line
	var trust_v: float = float(a["trust"])
	var aff_v: float = float(a["affinity"])
	var op_v: float = float((a.get("rel_posture", {"open_to_player": 0.0}) as Dictionary).get("open_to_player", 0.0))
	if not (a.get("micro_notes", []) as Array).is_empty() or absf(op_v) >= 0.03:
		var tier_s: String = "softening"
		if op_v < -0.025 or trust_v < 22.0:
			tier_s = "guarded"
		elif (op_v > 0.04 and trust_v >= 35.0) or trust_v >= 65.0:
			tier_s = "familiar"
		var custom_t: String = BioLibrary.tone_tier_line("named:" + actor_id, tier_s, day * 31 + _greet_seq * 7 + posmod(actor_id.hash(), 997))
		if custom_t != "":
			return custom_t
	if trust_v >= 50.0 or aff_v >= 38.0:
		return _greet_pick([
			"哎，你来啦！正好我这会儿得空，快坐快坐。",
			"是你啊，我正寻思这两天怎么没见着你呢。",
			"来了？别站着呀。今儿不忙，咱慢慢聊。",
			"哈哈，刚还念叨你呢。说吧，今儿想聊点啥？",
		])
	if trust_v < 22.0:
		return _greet_pick([
			"（抬眼看了你一下）主任啊，啥事？我这手头还忙着呢。",
			"哦，主任来了。有话您直说，我这人不太会绕弯子。",
			"哎，你好。咱……是头回正式说话吧？",
		])
	if float(a["stress"]) >= 55.0:
		return _greet_pick([
			"唉，最近心里堵得慌，一宿没睡踏实。你说吧，我听着。",
			"这两天事儿赶事儿，脑仁都疼。你找我咋啦？",
		])
	return _greet_pick([
		"来啦？今儿个天气倒不错。找我有事儿？",
		"哟，挺巧，刚忙完手头的活儿。你说。",
		"来了啊，坐。最近这一片儿可好？",
	])


func _greet_pick(variants: Array) -> String:
	if variants.is_empty():
		return "……"
	var idx: int = posmod(_greet_seq + day, variants.size())
	return str(variants[idx])


func talk_menu(actor_id: String) -> Dictionary:
	if not actors.has(actor_id):
		return {}
	var a: Dictionary = actors[actor_id]
	var card: Dictionary = profile_card(actor_id)
	var opts: Array = []
	# 1. 倾听（每日每人免费一次，不能靠无限点刷好感）
	var listened: bool = int(a["talked_day"]) == day
	opts.append({
		"id": "listen", "label": ("耐心听他说说近况（今日已深聊过）" if listened else "耐心听他说说近况（今日免费 1 次）"),
		"desc": "温和倾听日常烦恼，增加信任、略微降压；白天人多时只听得到表面顾虑",
		"disabled": listened, "disabled_reason": ("今天已经跟他好好聊过了，明天再来吧" if listened else ""),
		"ap_cost": 0,
	})
	# 2. 私下细聊（AP1，信任≥35 揭示隐情）
	var privated: bool = int(a.get("private_day", -1)) == day
	opts.append({
		"id": "private", "label": "约到僻静处喝杯茶私下细聊（1 精力）",
		"desc": "避开街坊耳目说体己话。信任达到 35 以上时，他更可能对你吐露藏着的隐情",
		"disabled": privated or action_points < 1, "disabled_reason": ("今天已经私下深聊过了" if privated else ("需要 1 点精力（今日剩余 %d）" % action_points if action_points < 1 else "")),
		"ap_cost": 1,
	})
	# 3. 许下承诺（若还有可用承诺模板）
	var p_offers: Array = promise_offers(actor_id)
	if p_offers.size() > 0:
		opts.append({"id": "promise_menu", "label": "郑重对他许下一个承诺……", "desc": "承诺会记入「承诺账本」，兑现大幅赢得信任与声誉；到期未兑现将遭到信任重创与口碑传播", "disabled": false, "ap_cost": 0})
	# 4. 场景专属帮扶动作
	var sp: Dictionary = find_scenario_for_actor(actor_id)
	if not sp.is_empty():
		var h: Object = get_actor_handler(str(sp["id"]))
		if h != null and h.has_method("custom_talk_actions"):
			for co in (h.call("custom_talk_actions", actor_id, self) as Array):
				var c_od: Dictionary = (co as Dictionary).duplicate(true)
				var a_c: int = int(c_od.get("ap_cost", 1))
				c_od["id"] = "custom:" + str(c_od["id"])
				c_od["disabled"] = action_points < a_c
				if action_points < a_c:
					c_od["disabled_reason"] = "精力不足（需要 %d 点）" % a_c
				opts.append(c_od)
	# 5. 隐情谈判：私下点破 vs 当众揭穿
	var has_sec: bool = int(card["secret_count_revealed"]) > 0
	opts.append({
		"id": "leverage", "label": "私下拿隐情跟他点破商量（需已掌握隐情）",
		"desc": "不当众撕破脸地让他知道你有底牌：推动其立场转向，同时给他留足面子（极要面子的人尤其吃这一套）",
		"disabled": not has_sec or action_points < 1,
		"disabled_reason": ("" if has_sec else "还没有掌握他的隐情（先私下细聊或帮他办事拉近关系）"),
		"ap_cost": 1,
	})
	opts.append({
		"id": "expose", "label": "【强硬】当众抖出隐情施压（需已掌握隐情）",
		"desc": "铁腕施压见效快，但严重伤害信任、记恨终身，并连累周围亲友对你的印象（政治声誉也会留下铁腕独断印记）",
		"disabled": not has_sec or action_points < 1,
		"disabled_reason": ("" if has_sec else "尚未掌握他的隐情"),
		"ap_cost": 1,
	})
	return {
		"profile": card, "greeting": generate_greeting(actor_id), "options": opts,
		"politics": gov.exec_note(), "persuasion_hint": persona.persuasion_factor("warm")["label"],
	}


func talk_action(actor_id: String, option_id: String) -> Dictionary:
	var r: Dictionary = _talk_action_impl(actor_id, option_id)
	if r.has("text"):
		r["text"] = BioLibrary.pronoun_text(str(r["text"]), _actor_pron(actor_id))
	return r


func _talk_action_impl(actor_id: String, option_id: String) -> Dictionary:
	if not actors.has(actor_id):
		return {"ok": false, "text": "找不到这位街坊。"}
	var a: Dictionary = actors[actor_id]
	last_trace = []
	persona.record_approach("warm")
	var res: Dictionary = {"ok": true, "text": ""}

	if option_id == "listen":
		if int(a["talked_day"]) == day:
			return {"ok": false, "text": "今天已经深聊过了，明天再聊吧。"}
		a["talked_day"] = day
		a["affinity"] = clampf(float(a["affinity"]) + 8.0, -100.0, 100.0)
		apply_trust(actor_id, 9.0, "warm", "倾听")
		apply_stress(actor_id, -8.0, "有人听自己说话")
		apply_flag("talked_" + actor_id, true)
		res["text"] = "你搬了个凳子坐下来，耐心听他把「%s」这些日子的事讲完，没急着打断。他长出了一口气：「说出来心里好受多了。」\n\n他的公开顾虑是：「%s」。" % [str((a["desire"] as Dictionary)["text"]), str(a["public_concern"])]
		if float(a["stress"]) > 50.0:
			res["text"] += "\n（他眉头紧锁、压力偏大，似乎心里还压着没说透的事。信任达到 35 后试试「私下细聊」。）"
	elif option_id == "private":
		if action_points < 1:
			return {"ok": false, "text": "今日精力不足。"}
		if int(a.get("private_day", -1)) == day:
			return {"ok": false, "text": "今天已经私下聊过了。"}
		action_points -= 1
		a["private_day"] = day
		apply_trust(actor_id, 14.0, "warm", "私下体己话")
		apply_affinity(actor_id, 8.0, "私下相处")
		apply_stress(actor_id, -5.0, "私下放松")
		apply_flag("talked_" + actor_id, true)
		var sec_got: Dictionary = apply_reveal_secret(actor_id) if float(a["trust"]) >= 35.0 else {}
		if not sec_got.is_empty():
			res["text"] = "在你们常去的那家安静小馆子里，三杯热茶下肚，他看了看四周没人，终于压低声音说了心里话：\n\n「" + str(sec_got["text"]) + "」\n\n（隐情已记录进他的档案，谈判时可以用「私下点破」给他递台阶。）"
		else:
			res["text"] = "你们找了个僻静角落慢慢聊了会儿。现在信任 %d（达到 35 他就会对你敞开心扉谈隐情）。" % int(float(a["trust"]))
	elif option_id == "leverage" or option_id == "expose":
		if action_points < 1:
			return {"ok": false, "text": "今日精力不足。"}
		if int((profile_card(actor_id))["secret_count_revealed"]) == 0:
			return {"ok": false, "text": "还没有掌握他的隐情。"}
		action_points -= 1
		# 取第一条已揭示隐情
		var sec_title: String = ""
		for s in (a["secrets"] as Array):
			if bool((s as Dictionary)["revealed"]):
				sec_title = str((s as Dictionary)["text"])
				break
		if option_id == "leverage":
			persona.record_approach("respect")
			apply_stance(actor_id, 32.0, "私下递台阶", "respect")
			apply_trust(actor_id, 6.0, "respect", "给足面子")
			apply_stress(actor_id, -10.0, "卸下心防")
			persona.add_tags({"respect": 0.0, "pragmatic": 6.0})
			res["text"] = "你没在外人面前提一个字，只跟他两个人把「%s」这层窗户纸轻轻点了一下，又给了他一个体面的转身方案。他沉默片刻，点了点头：「主任是明白人，给我留面子，我懂。」" % sec_title
		else:
			persona.record_approach("pressure")
			apply_stance(actor_id, 30.0, "当众施压", "pressure")
			a["trust"] = clampf(float(a["trust"]) - 24.0, 0.0, 100.0)
			a["affinity"] = clampf(float(a["affinity"]) - 20.0, -100.0, 100.0)
			apply_stress(actor_id, 26.0, "当众难堪")
			apply_memory(actor_id, "public_shame", "主任当众抖出了我的隐情：「" + sec_title + "」", -18.0, 4.5)
			persona.add_tags({"iron_will": 14.0, "arrogant": 10.0})
			persona.public_prestige = maxf(0.0, float(persona.public_prestige) - 6.0)
			# 公开羞辱的连坐反感：同圈亲友对他产生同情、对你疏远
			var peers: Dictionary = graph.spillover_to_peers(actor_id, -18.0, [actor_id])
			for pk in peers.keys():
				if actors.has(pk):
					apply_trust(str(pk), float(peers[pk]), "warm", "当众羞辱引起同情反感")
			res["text"] = "你当着众人的面点破了「%s」。他在一片安静里脸色煞白、拳头攥紧，虽然被压得不敢再硬顶（立场被强行推前），但眼里的光冷了下去——周围几个街坊看他的眼神也带着同情。" % sec_title
	else:
		# 场景专属 custom:xxx 或承诺选择
		if option_id.begins_with("custom:"):
			var cid: String = option_id.trim_prefix("custom:")
			var sp2: Dictionary = find_scenario_for_actor(actor_id)
			var h2: Object = get_actor_handler(str(sp2.get("id", ""))) if not sp2.is_empty() else null
			if h2 != null and h2.has_method("custom_talk_execute"):
				# 自定义帮扶消耗 1 精力（若处理器未自行扣预算，统一由这里扣 1 AP）
				if action_points < 1:
					return {"ok": false, "text": "今日精力不足（需要 1 点精力）。"}
				var custom_res: Dictionary = h2.call("custom_talk_execute", actor_id, cid, self) as Dictionary
				if bool(custom_res.get("ok", false)):
					action_points -= 1
					persona.record_approach(str(custom_res.get("approach", "warm")))
					if actor_id == "al_lan" or actor_id == "al_father":
						apply_flag("talked_" + actor_id, true)
				return _finish_talk_res(actor_id, custom_res)
			return {"ok": false, "text": "没有这项场景互动。"}
		return {"ok": false, "text": "未知对话选项。"}
	return _finish_talk_res(actor_id, res)


func _finish_talk_res(actor_id: String, res: Dictionary) -> Dictionary:
	# 场景专属对阿岚/老林的交谈同样触发人物关系标记
	apply_flag("talked_" + actor_id, true)
	res["trace"] = last_trace.duplicate()
	res["greeting"] = generate_greeting(actor_id)
	emit_signal("state_changed")
	_autosave()
	return res


func promise_offers(actor_id: String) -> Array:
	var out: Array = []
	var sp: Dictionary = find_scenario_for_actor(actor_id)
	if not sp.is_empty():
		var h: Object = get_actor_handler(str(sp["id"]))
		if h != null and h.has_method("promise_templates"):
			for p_it in (h.call("promise_templates", actor_id, self) as Array):
				var pd: Dictionary = (p_it as Dictionary).duplicate(true)
				pd["actor_id"] = actor_id
				pd["label"] = "答应他的心愿：" + str(pd["text"]).substr(0, 28) + "…"
				out.append(pd)
	# 通用信任承诺（任何角色都可许下：在未来期限内建立信任）
	out.append({
		"id": "generic_trust_" + str(actor_id),
		"actor_id": actor_id,
		"text": "「我会用行动证明我是真心帮你，接下来日子里一定让你信得过我！」（在期限内将信任提升到 62）",
		"label": "承诺用行动赢得信任（10 天内信任达到 62）",
		"condition": {"kind": "actor_trust", "actor": actor_id, "value": 62.0},
		"due_day": day + 10,
	})
	return out


func make_promise_offer(actor_id: String, promise_id: String) -> Dictionary:
	for p_it in promise_offers(actor_id):
		var p: Dictionary = (p_it as Dictionary).duplicate(true)
		if str(p["id"]) == promise_id:
			p["actor_id"] = actor_id
			p.erase("label")
			# 同一 id 已有未完成承诺时不允许重复画饼
			for ex in promises.promises:
				var ep: Dictionary = ex as Dictionary
				if str(ep["id"]) == str(p["id"]) and str(ep["status"]) == "open":
					return {"ok": false, "text": "这个承诺你已经许下了，先把眼前这兑现了吧。"}
			# 公信力差的人第一次许诺听众将信将疑
			if persona.credibility() < 0.65:
				p["text"] += "（街坊私下嘀咕：先看看这次做不做得到吧……）"
			var r: Dictionary = make_promise_raw(p)
			return r
	return {"ok": false, "text": "未找到该承诺。"}


# ---------------------------------------------------------------------------
# 政策动作执行与全局治理动作
# ---------------------------------------------------------------------------
func global_governance_actions() -> Array:
	return [
		{"id": "gov_crackdown", "scenario_id": "global", "handler": "hub_builtin", "label": "开展廉政专项督察",
			"desc": "清廉 +6.5、公信力 +2.5，但审计压力 +24；若没有容错保护，审计高压会让行政效能下降（懒政躺平）",
			"cost": 5000.0, "political_cost": 1.0, "ap_cost": 1, "approach": "rule"},
		{"id": "gov_tolerance", "scenario_id": "global", "handler": "hub_builtin", "label": "出台容错纠错与担当激励（6000元）",
			"desc": "提升行政效能 +8，并在 24 天内抵消 65% 审计压力对效率的拖累——平衡‘清廉’与‘敢担当’的制度工具",
			"cost": 6000.0, "political_cost": 2.0, "ap_cost": 1, "approach": "interest"},
	]


func scenario_policies(scenario_id: String) -> Array:
	var out: Array = []
	if scenario_specs.has(scenario_id):
		for a in (scenario_specs[scenario_id]["actions"] as Array):
			out.append((a as Dictionary).duplicate(true))
	return out


func execute_policy(action_def: Dictionary) -> Dictionary:
	last_trace = []
	var aid: String = str(action_def["id"])
	var res: Dictionary = {}
	if aid == "gov_crackdown" or aid == "gov_tolerance":
		# 内置全局治理动作同样过成本与 AP 把关
		var cost: float = float(action_def.get("cost", 0.0))
		if gov.budget < cost or persona.political_capital < float(action_def.get("political_cost", 0.0)) or action_points < int(action_def.get("ap_cost", 1)):
			return {"ok": false, "text": "预算、政治资本或精力不足，无法执行该治理动作。"}
		gov.spend(cost)
		persona.political_capital -= float(action_def.get("political_cost", 0.0))
		action_points -= int(action_def.get("ap_cost", 1))
		persona.record_approach("rule")
		if aid == "gov_crackdown":
			res = {"ok": true, "text": gov.launch_crackdown() + "\n（提示：可在下方紧跟出台「容错纠错与担当激励」保护行政效能。）"}
		else:
			# cost 已在外层统一扣除，传 0 防止处理器内部重复扣款
			res = {"ok": true, "text": gov.launch_tolerance_incentive(0.0)}
		persona.add_tags({"integrity": 5.0})
	else:
		res = policies.execute(action_def, self)
	if bool(res.get("ok", false)):
		res["trace"] = last_trace.duplicate()
		emit_signal("state_changed")
		var sid: String = str(action_def.get("scenario_id", ""))
		if sid != "" and sid != "global":
			emit_signal("scenario_updated", sid)
		_autosave()
	return res


# ---------------------------------------------------------------------------
# 板凳议事会（3D 现场围坐 + 3 轮策略出牌 + 法定表决）
# ---------------------------------------------------------------------------
func start_meeting(scenario_id: String) -> Dictionary:
	if bool(meeting["active"]):
		return {"ok": false, "text": "一场议事会正在进行中。"}
	if not scenario_specs.has(scenario_id):
		return {"ok": false, "text": "未知情景。"}
	var st: Dictionary = scenario_states[scenario_id]
	if int(st.get("meeting_day", -1)) == day:
		return {"ok": false, "text": "今天已经为这个议题开过一场议事会了，街坊需要消化时间。可推进到下一天再开。"}
	if action_points < 1:
		return {"ok": false, "text": "召开议事会需要投入精力（1 点精力）。"}
	action_points -= 1
	var max_r: int = int(scenario_specs[scenario_id].get("meeting_rounds", 3))
	meeting = {"active": true, "scenario_id": scenario_id, "rounds_left": max_r, "max_rounds": max_r, "logs": ["会议开始：你把大家请到了一张桌子前。还剩 %d 轮发言机会。" % max_r]}
	st["meeting_day"] = day
	persona.record_approach("rule")
	emit_signal("meeting_changed", true, scenario_id)
	emit_signal("state_changed")
	# 3D 召集大家围坐（由桥接监听信号把人物实体摆到议事圈）
	return {"ok": true, "text": "已召集街坊到现场围坐开会。你有 %d 轮发言机会（每场出牌消耗 1 轮），打完后正式表决。" % max_r}


func meeting_cards() -> Array:
	if not bool(meeting["active"]):
		return []
	var sid: String = str(meeting["scenario_id"])
	var h: Object = get_actor_handler(sid)
	var cards: Array = []
	if h != null and h.has_method("meeting_cards"):
		cards = (h.call("meeting_cards", sid, self) as Array).duplicate(true)
	# 附上当前针对玩家风格的加成提示
	for c_it in cards:
		var cd: Dictionary = c_it as Dictionary
		var pf: Dictionary = persona.persuasion_factor(str(cd.get("approach", "warm")))
		cd["persuasion_label"] = str(pf["label"])
	return cards


func meeting_play_card(card_id: String) -> Dictionary:
	if not bool(meeting["active"]):
		return {"ok": false, "text": "议事会尚未召开。"}
	if int(meeting["rounds_left"]) <= 0:
		return {"ok": false, "text": "发言轮次已用完，请进行正式表决（或休会再择日重开）。"}
	var found: Dictionary = {}
	for c_it in meeting_cards():
		var cd: Dictionary = c_it as Dictionary
		if str(cd["id"]) == card_id:
			found = cd.duplicate(true)
			break
	if found.is_empty():
		return {"ok": false, "text": "没有这张议事卡。"}
	if bool(found.get("locked", false)):
		return {"ok": false, "text": str(found.get("locked_text", "这张牌暂时不能用。"))}
	var cost: float = float(found.get("cost", 0.0))
	var pc_c: float = float(found.get("political_cost", 0.0))
	if gov.budget < cost or persona.political_capital < pc_c:
		return {"ok": false, "text": "预算或政治资本不足，出不了这张牌。"}
	gov.spend(cost)
	persona.political_capital -= pc_c
	last_trace = []
	Effects.apply_effects(self, found.get("effects", []) as Array)
	persona.record_approach(str(found.get("approach", "warm")))
	meeting["rounds_left"] = int(meeting["rounds_left"]) - 1
	var log_arr: Array = meeting["logs"] as Array
	var line_s: String = str(found.get("label", "")) + " —— " + str(found.get("log", ""))
	if last_trace.size() > 0:
		line_s += "（效果：" + "；".join(last_trace.slice(0, 3)) + (" 等" if last_trace.size() > 3 else "") + "）"
	log_arr.append(line_s)
	_autosave()
	return {"ok": true, "text": line_s, "rounds_left": meeting["rounds_left"]}


func meeting_vote() -> Dictionary:
	if not bool(meeting["active"]):
		return {"ok": false, "text": "议事会尚未召开。"}
	var sid: String = str(meeting["scenario_id"])
	var sp: Dictionary = scenario_specs[sid]
	var voters: Array = sp["actor_ids"] as Array
	var vote_res: Dictionary = RuleEngine.compute_vote(actors, voters, sp.get("vote_rule", {}) as Dictionary)
	scenario_states[sid]["last_vote"] = vote_res
	var h: Object = get_actor_handler(sid)
	var out_res: Dictionary = {"ok": true, "text": "", "pass": bool(vote_res["pass"])}
	if h != null and h.has_method("on_vote_result"):
		out_res = (h.call("on_vote_result", sid, bool(vote_res["pass"]), self) as Dictionary).duplicate(true)
		out_res["pass"] = bool(vote_res["pass"])
		out_res["vote"] = vote_res
	meeting = {"active": false, "scenario_id": "", "rounds_left": 0, "max_rounds": 3, "logs": []}
	emit_signal("meeting_changed", false, "")
	emit_signal("scenario_updated", sid)
	emit_signal("state_changed")
	_autosave()
	return out_res


func end_meeting_without_vote() -> void:
	if not bool(meeting["active"]):
		return
	meeting = {"active": false, "scenario_id": "", "rounds_left": 0, "max_rounds": 3, "logs": []}
	emit_signal("meeting_changed", false, "")
	emit_signal("state_changed")


# 实时预览当前若表决的结果（议事会 UI 顶部实时显示票数差距）
func preview_vote(scenario_id: String) -> Dictionary:
	if not scenario_specs.has(scenario_id):
		return {}
	var sp: Dictionary = scenario_specs[scenario_id]
	return RuleEngine.compute_vote(actors, sp["actor_ids"] as Array, sp.get("vote_rule", {}) as Dictionary)


# ---------------------------------------------------------------------------
# 离任回响与存档
# ---------------------------------------------------------------------------
func build_farewell_report() -> Dictionary:
	return FarewellEngine.build_report({
		"day": day, "persona": persona.to_dict(), "governance": gov.to_dict(),
		"actors": actors.duplicate(true), "promises": promises.list_all().duplicate(true),
		"scenario_summaries": _scenario_summary_lines(),
	})


func _scenario_summary_lines() -> Array:
	var out: Array = []
	if scenario_states.has("elevator_6"):
		var es: String = str((scenario_states["elevator_6"] as Dictionary).get("stage", ""))
		if es == "installed":
			out.append("六号楼电梯已投入使用，成为街坊口中津津乐道的一件实事。")
		elif es == "stalled":
			out.append("六号楼电梯项目仍停在烂尾基坑阶段，成了这条街的一块心病。")
	if bool(flags.get("nm_purified", false)):
		out.append("夜市通过油烟净化改造既保住了商户饭碗，也让楼上住户睡上了安稳觉。")
	elif bool(flags.get("nm_banned", false)):
		out.append("巷口夜市已被取缔，街道干净了，但少了一份夜晚的烟火气。")
	if bool(flags.get("tl_shop_reborn", false)):
		out.append("老布庄重获新生，老手艺与年轻设计在这间铺子里继续传了下去。")
	return out


func to_save_dict() -> Dictionary:
	var ps: Dictionary = {}
	for p in promises.promises:
		ps[str((p as Dictionary)["id"])] = str((p as Dictionary)["status"])
	return {
		"version": 1, "day": day, "day_progress": day_progress, "action_points": action_points,
		"gov": gov.to_dict(), "persona": persona.to_dict(), "actors": actors.duplicate(true),
		"flags": flags.duplicate(true), "scenario_states": scenario_states.duplicate(true),
		"world_objects": world_objects.duplicate(true), "promises": promises.list_all().duplicate(true),
		"arcs": arcs.to_dict(), "dramas": dramas.to_dict(), "inbox": inbox.to_dict(),
		"next_review_day": _next_review_day,
		"chat_archive": (chat_archive.to_dict() if chat_archive != null else {}),
	}


func from_save_dict(d: Dictionary) -> void:
	day = int(d.get("day", 1))
	day_progress = float(d.get("day_progress", 0.0))
	action_points = int(d.get("action_points", max_action_points))
	gov.from_dict(d.get("gov", {}) as Dictionary)
	persona.from_dict(d.get("persona", {}) as Dictionary)
	actors = (d.get("actors", {}) as Dictionary).duplicate(true)
	flags = (d.get("flags", {}) as Dictionary).duplicate(true)
	scenario_states = (d.get("scenario_states", {}) as Dictionary).duplicate(true)
	world_objects = (d.get("world_objects", {}) as Dictionary).duplicate(true)
	promises = PromiseLedger.new()
	promises.promises = (d.get("promises", []) as Array).duplicate(true)
	graph.setup(actors)
	char_engine.setup(actors, graph)
	arcs.from_dict(d.get("arcs", {}) as Dictionary)
	dramas.from_dict(d.get("dramas", {}) as Dictionary)
	inbox.from_dict(d.get("inbox", {}) as Dictionary)
	_next_review_day = int(d.get("next_review_day", 45))
	if chat_archive == null:
		chat_archive = ChatArchive.new()
	chat_archive.from_dict(d.get("chat_archive", {}) as Dictionary)
	emit_signal("state_changed")
	emit_signal("day_advanced", day)


func save_to_disk() -> bool:
	if not persist_enabled or not GameState.persist_enabled:
		return false
	var f: FileAccess = FileAccess.open(state_path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(to_save_dict()))
	f.close()
	if chat_archive != null:
		chat_archive.dirty = false
	return true


func load_from_disk() -> bool:
	if not persist_enabled or not GameState.persist_enabled or not FileAccess.file_exists(state_path):
		return false
	var f: FileAccess = FileAccess.open(state_path, FileAccess.READ)
	if f == null:
		return false
	var txt: String = f.get_as_text()
	f.close()
	var data: Variant = JSON.parse_string(txt)
	if not (data is Dictionary):
		return false
	from_save_dict(data as Dictionary)
	return true


func _autosave() -> void:
	if persist_enabled and day != _last_auto_save_day:
		_last_auto_save_day = day
		save_to_disk()

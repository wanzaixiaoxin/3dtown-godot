# ref: GF10 | 【第三层】精写多幕人物弧引擎：条件触发卡牌、分支跳转与延迟触发阶段
extends RefCounted

const Contracts = preload("res://society/core/contracts.gd")
const Effects = preload("res://society/core/effects.gd")
const ExtensionLoader = preload("res://society/core/extension_loader.gd")

var _arcs: Dictionary = {}
var _order: Array[String] = []
# arc_states[id] = {stage_id, done, activated}
var _states: Dictionary = {}
var _active_cards: Dictionary = {}


func register_spec(spec: Dictionary) -> void:
	var errs: PackedStringArray = Contracts.validate_arc_spec(spec)
	if errs.size() > 0:
		push_warning("Invalid arc spec " + str(spec.get("id", "?")) + ": " + "; ".join(errs))
		return
	var aid: String = str(spec["id"])
	if not _arcs.has(aid):
		_order.append(aid)
	_arcs[aid] = spec.duplicate(true)
	if not _states.has(aid):
		_states[aid] = {"stage_id": "", "done": false}


func load_from_dirs(dir_paths: Array, explicit_paths: Array = []) -> void:
	var list: Array = ExtensionLoader.load_instances_from_dirs(dir_paths, explicit_paths)
	for inst in list:
		if inst.has_method("arc_spec"):
			register_spec(inst.call("arc_spec") as Dictionary)


func reset_runtime() -> void:
	_states.clear()
	_active_cards.clear()
	for aid in _order:
		_states[aid] = {"stage_id": "", "done": false}


func list_cards() -> Array:
	var out: Array = []
	for aid in _order:
		if _active_cards.has(aid):
			out.append((_active_cards[aid] as Dictionary).duplicate(true))
	return out


func find_stage(arc_id: String, stage_id: String) -> Dictionary:
	if not _arcs.has(arc_id):
		return {}
	for s in ((_arcs[arc_id] as Dictionary)["stages"] as Array):
		if str((s as Dictionary)["id"]) == stage_id:
			return (s as Dictionary).duplicate(true)
	return {}


func daily_tick(ctx: Dictionary, hub) -> Array[String]:
	var new_titles: Array[String] = []
	for aid in _order:
		var st: Dictionary = _states[aid]
		if bool(st["done"]):
			continue
		if _active_cards.has(aid):
			continue
		var arc: Dictionary = _arcs[aid]
		var sid: String = str(st["stage_id"])
		if sid == "":
			# 寻找第一个触发条件满足的起始幕
			for s0 in (arc["stages"] as Array):
				var stage0: Dictionary = s0 as Dictionary
				if Contracts.evaluate_condition(ctx, stage0.get("trigger", {}) as Dictionary):
					sid = str(stage0["id"])
					st["stage_id"] = sid
					_open_card(aid, stage0, new_titles)
					break
		else:
			var stage1: Dictionary = find_stage(aid, sid)
			if not stage1.is_empty() and Contracts.evaluate_condition(ctx, stage1.get("trigger", {}) as Dictionary):
				_open_card(aid, stage1, new_titles)
	return new_titles


func _open_card(arc_id: String, stage: Dictionary, out_titles: Array[String]) -> void:
	_active_cards[arc_id] = {
		"arc_id": arc_id,
		"key": arc_id + ":" + str(stage["id"]),
		"stage_id": str(stage["id"]),
		"title": str(_arcs[arc_id]["title"]) + " · " + str(stage.get("title", "")),
		"body": str(stage["intro"]),
		"options": (stage["options"] as Array).duplicate(true),
		"kind": "arc",
	}
	out_titles.append(str(_active_cards[arc_id]["title"]))


func choose_option(arc_id: String, option_id: String, hub) -> Dictionary:
	if not _active_cards.has(arc_id):
		return {"ok": false, "text": "这段人物际遇已经不在当前可处理列表中。"}
	var card: Dictionary = _active_cards[arc_id]
	var chosen: Dictionary = {}
	for o in (card["options"] as Array):
		if str((o as Dictionary)["id"]) == option_id:
			chosen = (o as Dictionary).duplicate(true)
			break
	if chosen.is_empty():
		return {"ok": false, "text": "没有这个选项。"}
	var ap_c: int = int(chosen.get("ap_cost", 0))
	var b_c: float = float(chosen.get("cost", 0.0))
	if hub.action_points < ap_c:
		return {"ok": false, "text": "今日精力不够（需要 %d 点精力），可推进到下一天再继续。" % ap_c}
	if hub.gov.budget < b_c:
		return {"ok": false, "text": "公共预算不足（需要 %d 元）。" % int(b_c)}
	if chosen.has("req") and (chosen["req"] is Dictionary) and not (chosen["req"] as Dictionary).is_empty():
		if not Contracts.evaluate_condition(hub.build_condition_ctx(), chosen["req"] as Dictionary):
			return {"ok": false, "text": str(chosen.get("req_fail", "当前条件还不满足，做不了这个决定。"))}
	hub.action_points -= ap_c
	hub.gov.spend(b_c)
	hub.persona.record_approach(str(chosen.get("approach", "warm")))
	Effects.apply_effects(hub, chosen.get("effects", []) as Array)
	var result_text: String = str(chosen.get("result_text", "事情有了进展。"))
	hub.log_story("人物弧", str(card["title"]), result_text)
	_active_cards.erase(arc_id)
	var nx: String = str(chosen.get("next", "END"))
	var st: Dictionary = _states[arc_id]
	if nx == "END_NIGHT":
		Effects.apply_effects(hub, [
			{"type": "arc_flag", "actor": "al_lan", "key": "epilogue", "value": "阿岚选了半工半读。她顺利拿到了夜校文凭，只是有两年时间里，街坊常看见她傍晚在巷口靠着柱子就睡着了。"},
			{"type": "arc_flag", "actor": "al_lan", "key": "epilogue_tone", "value": "neutral"},
		])
	if nx == "END" or nx == "" or nx.begins_with("END_"):
		st["done"] = true
		# 标记人物弧结束，触发结局标签供离任回响读取
		var arc: Dictionary = _arcs[arc_id]
		var actor_id: String = str(arc["actor_id"])
		if hub.actors.has(actor_id):
			var a: Dictionary = hub.actors[actor_id]
			a["arc_finished"] = true
			if not (a["custom_tags"] as Dictionary).has("epilogue"):
				(a["custom_tags"] as Dictionary)["epilogue"] = result_text
	else:
		st["stage_id"] = nx
		# 立刻检查下一阶段是否条件已就绪，若就绪直接接续呈现（限制单链不递归超过 2 步）
		var ns: Dictionary = find_stage(arc_id, nx)
		if not ns.is_empty() and Contracts.evaluate_condition(hub.build_condition_ctx(), ns.get("trigger", {}) as Dictionary):
			_open_card(arc_id, ns, [])
	return {"ok": true, "text": result_text}


func to_dict() -> Dictionary:
	return {"states": _states.duplicate(true), "cards": _active_cards.duplicate(true)}


func from_dict(d: Dictionary) -> void:
	_states = (d.get("states", {}) as Dictionary).duplicate(true)
	_active_cards = (d.get("cards", {}) as Dictionary).duplicate(true)
	for aid in _order:
		if not _states.has(aid):
			_states[aid] = {"stage_id": "", "done": false}

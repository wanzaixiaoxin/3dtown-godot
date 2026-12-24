# ref: GF10 | 【第二层】政策动作注册表：数据定义动作元信息，具体规则由 handlers/ 下插件处理器实现
# 多 Agent 新增政策处理器：只需在 handlers/ 放一个实现 handler_id() 与 execute(action_id, ctx) 的脚本。
extends RefCounted

const ExtensionLoader = preload("res://society/core/extension_loader.gd")

var _handlers: Dictionary = {}


func register_handler(inst: Object) -> void:
	if inst == null or not inst.has_method("handler_id"):
		return
	var hid: String = str(inst.call("handler_id"))
	if hid != "":
		_handlers[hid] = inst


func load_from_dirs(dir_paths: Array, explicit_paths: Array = []) -> void:
	_handlers.clear()
	var list: Array = ExtensionLoader.load_instances_from_dirs(dir_paths, explicit_paths)
	for inst in list:
		register_handler(inst)


func has_handler(hid: String) -> bool:
	return _handlers.has(hid)


func all_handlers() -> Array:
	var out: Array = []
	for k in _handlers.keys():
		out.append(_handlers[k])
	return out


func execute(action_def: Dictionary, hub) -> Dictionary:
	var hid: String = str(action_def.get("handler", ""))
	if not _handlers.has(hid):
		return {"ok": false, "text": "未找到政策规则处理器：" + hid}
	var handler: Object = _handlers[hid]
	# 政策元信息附加到 ctx 供处理器读取成本与参数，成本扣除统一在这里把关
	var cost: float = float(action_def.get("cost", 0.0)) * float(action_def.get("cost_scale", 1.0))
	if bool(action_def.get("ignore_exec_scale", false)):
		cost = float(action_def.get("cost", 0.0))
	var pc_cost: float = float(action_def.get("political_cost", 0.0))
	var ap_cost: int = int(action_def.get("ap_cost", 0))
	if hub.gov.budget < cost:
		return {"ok": false, "text": "街道公共预算不足（需要 %d 元，当前剩余 %d 元）" % [int(cost), int(hub.gov.budget)]}
	if hub.persona.political_capital < pc_cost:
		return {"ok": false, "text": "政治资本不足（需要 %.1f，当前 %.1f）" % [pc_cost, hub.persona.political_capital]}
	if hub.action_points < ap_cost:
		return {"ok": false, "text": "今日精力不足（需要 %d 点精力，今日剩余 %d 点；可推进到下一天恢复）" % [ap_cost, hub.action_points]}
	# 检查前置条件（可选 cond）
	if action_def.has("cond") and (action_def["cond"] is Dictionary):
		var C = load("res://society/core/contracts.gd")
		if not bool(C.evaluate_condition(hub.build_condition_ctx(), action_def["cond"] as Dictionary)):
			return {"ok": false, "text": str(action_def.get("cond_fail_text", "当前前置条件尚未满足，暂时无法执行这项行动。"))}
	hub.gov.spend(cost)
	hub.persona.political_capital = maxf(0.0, hub.persona.political_capital - pc_cost)
	hub.action_points -= ap_cost
	var ctx: Dictionary = {
		"hub": hub, "def": action_def, "params": (action_def.get("params", {}) as Dictionary).duplicate(true),
		"paid_cost": cost, "scenario_id": str(action_def.get("scenario_id", "")),
	}
	var res: Dictionary = handler.call("execute", str(action_def["id"]), ctx) as Dictionary
	hub.persona.record_approach(str(action_def.get("approach", "pragmatic")))
	return res

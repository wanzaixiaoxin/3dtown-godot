# ref: GF10 | 【第三层】承诺账本：结构化条件兑现、违约提前触发与逾期判定（全部数据驱动）
extends RefCounted

const Contracts = preload("res://society/core/contracts.gd")

var promises: Array = []
var _seq: int = 0


func add_promise(day: int, raw: Dictionary) -> Dictionary:
	_seq += 1
	var p: Dictionary = raw.duplicate(true)
	if not p.has("id") or str(p["id"]).is_empty():
		p["id"] = "p_%d_%d" % [day, _seq]
	for existing in promises:
		if str((existing as Dictionary)["id"]) == str(p["id"]):
			return {"ok": false, "text": "同样的承诺已经在账本上了，先兑现它再说。"}
	p["made_day"] = day
	p["status"] = "open"
	if not p.has("status_text"):
		p["status_text"] = "待兑现"
	var err_list: PackedStringArray = Contracts.validate_promise(p)
	if err_list.size() > 0:
		return {"ok": false, "text": "承诺条件不合法：" + "; ".join(err_list)}
	promises.append(p)
	return {"ok": true, "text": "已记入承诺账本：" + str(p["text"]), "promise": p}



func list_all() -> Array:
	return promises


func counts() -> Dictionary:
	var kept: int = 0
	var broken: int = 0
	var open_c: int = 0
	for p in promises:
		match str((p as Dictionary)["status"]):
			"kept": kept += 1
			"broken": broken += 1
			_: open_c += 1
	return {"kept": kept, "broken": broken, "open": open_c}


# 返回本日状态发生变化的承诺记录列表，由调用方统一结算信任、声誉与传播后果
func evaluate_open(day: int, ctx: Dictionary) -> Array[Dictionary]:
	var resolved: Array[Dictionary] = []
	for p_it in promises:
		var p: Dictionary = p_it as Dictionary
		if str(p["status"]) != "open":
			continue
		var outcome: String = ""
		if p.has("fail_condition") and (p["fail_condition"] is Dictionary) and not (p["fail_condition"] as Dictionary).is_empty():
			if Contracts.evaluate_condition(ctx, p["fail_condition"] as Dictionary):
				outcome = "broken"
		if outcome == "" and Contracts.evaluate_condition(ctx, p["condition"] as Dictionary):
			outcome = "kept"
		if outcome == "" and day > int(p.get("due_day", day + 99999)):
			outcome = "broken"
		if outcome != "":
			p["status"] = outcome
			p["resolved_day"] = day
			p["status_text"] = "已兑现" if outcome == "kept" else "已食言"
			resolved.append({"promise": p, "outcome": outcome})
	return resolved

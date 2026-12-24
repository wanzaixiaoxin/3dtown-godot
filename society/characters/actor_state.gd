# ref: GF6, GF10 | 【第一层】个体人性状态：欲望/底线/特质/秘密/事件记忆/压力与立场（纯数据可序列化）
extends RefCounted


static func build_from_spec(spec: Dictionary) -> Dictionary:
	var secrets_arr: Array = []
	for s in (spec.get("secrets", []) as Array):
		var sd: Dictionary = (s as Dictionary).duplicate(true)
		sd["revealed"] = bool(sd.get("revealed", false))
		secrets_arr.append(sd)
	var tr: Dictionary = (spec.get("traits", {}) as Dictionary).duplicate(true)
	return {
		"id": str(spec["id"]),
		"name": str(spec["name"]),
		"role_title": str(spec["role_title"]),
		"circle": str(spec["circle"]),
		"floor": int(spec.get("floor", 0)),
		"area_share": float(spec.get("area_share", 1.0)),
		"age": int(spec.get("age", 40)),
		"desire": (spec.get("desire", {"text": "安稳过日子", "tag": "peace"}) as Dictionary).duplicate(true),
		"traits": {
			"dignity": float(tr.get("dignity", 0.5)),
			"rule_loyalty": float(tr.get("rule_loyalty", 0.5)),
			"profit_focus": float(tr.get("profit_focus", 0.5)),
			"warmth": float(tr.get("warmth", 0.5)),
		},
		"bottom_line": str(spec.get("bottom_line", "不能被当众揭短")),
		"secrets": secrets_arr,
		"stress": float(spec.get("stress", 15.0)),
		"pressure_threshold": float(spec.get("pressure_threshold", 80.0)),
		"stance": float(spec.get("stance", 0.0)),
		"public_concern": str(spec.get("public_concern", "还在观望大家的态度")),
		"open_concern_fixed": false,
		"affinity": float(spec.get("affinity", 10.0)),
		"trust": float(spec.get("trust", 25.0)),
		"debt_to_player": float(spec.get("debt_to_player", 0.0)),
		"fear_of_player": float(spec.get("fear_of_player", 0.0)),
		"memories": [],
		"talked_day": -1,
		"favor_day": -1,
		"broken_promise_cooldown": 0,
		"arc_flags": {},
		"arc_stage": str(spec.get("arc_stage", "")),
		"arc_finished": false,
		"present": true,
		"custom_tags": (spec.get("custom_tags", {}) as Dictionary).duplicate(true),
		"relations": (spec.get("relations", {}) as Dictionary).duplicate(true),
	}


# 可信度/性格系数：给定沟通风格，输出 0.5~1.6 的性格匹配倍率
static func trait_multiplier(a: Dictionary, approach: String) -> float:
	var tr: Dictionary = a["traits"] as Dictionary
	var m: float = 1.0
	match approach:
		"warm": m = 0.75 + 0.55 * float(tr["warmth"]) - 0.15 * float(tr["rule_loyalty"])
		"rule": m = 0.75 + 0.55 * float(tr["rule_loyalty"])
		"interest": m = 0.75 + 0.55 * float(tr["profit_focus"])
		"respect": m = 0.75 + 0.55 * float(tr["dignity"])
		"pressure":
			m = 1.15 - 0.45 * float(tr["dignity"]) + 0.2 * float(tr["profit_focus"])
			if float(tr["rule_loyalty"]) > 0.75:
				m *= 0.7
	return clampf(m, 0.45, 1.65)


# 记忆加权总分（食言与公开羞辱的记忆权重高于日常帮助，长期主导对人的印象）
static func impression_score(a: Dictionary) -> float:
	var sum: float = 0.0
	for m in (a["memories"] as Array):
		var md: Dictionary = m as Dictionary
		var w: float = float(md.get("weight", 1.0))
		var val: float = float(md.get("val", 0.0))
		sum += val * w
	return sum


static func add_memory(a: Dictionary, day: int, mtype: String, text: String, val: float, weight: float) -> void:
	(a["memories"] as Array).append({
		"day": day, "type": mtype, "text": text, "val": val, "weight": weight,
	})
	var arr: Array = a["memories"] as Array
	while arr.size() > 24:
		arr.pop_front()


static func reveal_secret(a: Dictionary, secret_id: String = "") -> Dictionary:
	var list: Array = a["secrets"] as Array
	for s in list:
		var sd: Dictionary = s as Dictionary
		if secret_id == "" or str(sd["id"]) == secret_id:
			if not bool(sd["revealed"]):
				sd["revealed"] = true
				return sd
	return {}

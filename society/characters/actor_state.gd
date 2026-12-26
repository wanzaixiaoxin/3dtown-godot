# ref: GF6, GF10 | 【第一层】个体人性状态：欲望/底线/特质/秘密/事件记忆/压力与立场 + 渐进微变化（纯数据可序列化）
extends RefCounted

const BioEngine = preload("res://society/biography/bio_engine.gd")
const BioLibrary = preload("res://society/biography/bio_library.gd")

# 微漂移弹性上限：内核 traits / behavior_params 字段本身永不改写，漂移量最多在锚点 ±上限 内挪动
const DRIFT_LIMIT_TR: Dictionary = {
	"dignity": 0.10, "rule_loyalty": 0.10, "profit_focus": 0.12, "warmth": 0.12,
}
const DRIFT_LIMIT_BEH: Dictionary = {
	"social_initiative": 0.14, "wander_tendency": 0.12, "work_ethic": 0.10,
	"risk_tolerance": 0.12, "frugality": 0.10, "grudge_retention": 0.15, "resilience": 0.14,
}


static func build_from_spec(spec: Dictionary) -> Dictionary:
	var secrets_arr: Array = []
	for s in (spec.get("secrets", []) as Array):
		var sd: Dictionary = (s as Dictionary).duplicate(true)
		sd["revealed"] = bool(sd.get("revealed", false))
		secrets_arr.append(sd)
	var tr: Dictionary = (spec.get("traits", {}) as Dictionary).duplicate(true)
	var bio: Dictionary = (spec.get("biography", {}) as Dictionary).duplicate(true)
	if bio.is_empty():
		bio = BioLibrary.base_bio_for_key("named:" + str(spec["id"]))
	var behavior_p: Dictionary = {"social_initiative": 0.5, "wander_tendency": 0.5, "work_ethic": 0.5, "risk_tolerance": 0.5, "frugality": 0.45, "grudge_retention": 0.4, "resilience": 0.5}
	var basis: Array[String] = []
	if not bio.is_empty() and BioEngine.validate_biography(bio).is_empty():
		var der: Dictionary = BioEngine.derive_from_biography(bio)
		tr = (der["traits"] as Dictionary).duplicate(true)
		behavior_p = (der["behavior"] as Dictionary).duplicate(true)
		basis = der["basis"] as Array[String]
	# 若离线已从传记文件提取人格画像卡：锚点取 65% 原印记公式 + 35% 传记评估值（保留印记大方向又融入长篇细节）
	var pc: Dictionary = BioLibrary.personality_card("named:" + str(spec["id"]))
	if not pc.is_empty():
		var ca_t: Dictionary = (pc.get("anchor_traits", {}) as Dictionary) if pc.get("anchor_traits", {}) is Dictionary else {}
		var ca_b: Dictionary = (pc.get("anchor_behavior", {}) as Dictionary) if pc.get("anchor_behavior", {}) is Dictionary else {}
		for tk in tr.keys():
			if ca_t.has(tk):
				tr[tk] = clampf(snappedf(float(tr[tk]) * 0.65 + float(ca_t[tk]) * 0.35, 0.01), 0.05, 0.98)
		for bk in behavior_p.keys():
			if ca_b.has(bk):
				behavior_p[bk] = clampf(snappedf(float(behavior_p[bk]) * 0.65 + float(ca_b[bk]) * 0.35, 0.01), 0.05, 0.98)
	var a: Dictionary = {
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
		"biography": bio,
		"bio_basis": basis,
		"behavior_params": behavior_p,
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
	ensure_drift_fields(a)
	return a


# ---------------------------------------------------------------------------
# 渐进微变化模型：内核锚点（traits/behavior_params）不变 + 极小漂移 + 关系姿态 + 证据账本
# ---------------------------------------------------------------------------
static func ensure_drift_fields(a: Dictionary) -> void:
	if not a.get("drift_traits", null) is Dictionary:
		a["drift_traits"] = {}
	if not a.get("drift_behavior", null) is Dictionary:
		a["drift_behavior"] = {}
	if not a.get("rel_posture", null) is Dictionary:
		a["rel_posture"] = {"open_to_player": 0.0}
	if not a.get("evidence_ledger", null) is Dictionary:
		a["evidence_ledger"] = {}
	if not a.get("micro_notes", null) is Array:
		a["micro_notes"] = []
	if not a.has("last_note_day"):
		a["last_note_day"] = -1


static func effective_traits(a: Dictionary) -> Dictionary:
	ensure_drift_fields(a)
	var out: Dictionary = {}
	var base: Dictionary = a.get("traits", {}) as Dictionary
	var dr: Dictionary = a["drift_traits"] as Dictionary
	for k in DRIFT_LIMIT_TR.keys():
		out[k] = clampf(float(base.get(k, 0.5)) + clampf(float(dr.get(k, 0.0)), -float(DRIFT_LIMIT_TR[k]), float(DRIFT_LIMIT_TR[k])), 0.05, 0.98)
	return out


static func effective_behavior(a: Dictionary) -> Dictionary:
	ensure_drift_fields(a)
	var out: Dictionary = {}
	var base: Dictionary = a.get("behavior_params", {}) as Dictionary
	var dr: Dictionary = a["drift_behavior"] as Dictionary
	for k in DRIFT_LIMIT_BEH.keys():
		out[k] = clampf(float(base.get(k, 0.5)) + clampf(float(dr.get(k, 0.0)), -float(DRIFT_LIMIT_BEH[k]), float(DRIFT_LIMIT_BEH[k])), 0.05, 0.98)
	return out


static func _nudge(d: Dictionary, key: String, raw_delta: float, limit: float) -> void:
	var cur: float = float(d.get(key, 0.0))
	var ratio: float = clampf(absf(cur) / maxf(limit, 0.001), 0.0, 1.0)
	var step: float = raw_delta * (1.0 - ratio)  # 越接近弹性上限越难推动
	d[key] = snappedf(clampf(cur + step, -limit, limit), 0.0001)


static func _note_pool(kind: String, positive: bool) -> Array[String]:
	if not positive:
		if kind == "promise_broken" or kind == "hurt":
			return [
				"他又翻起旧账，说信人不能太满",
				"提到约定时，他的语气比平日冷了几分",
				"他嘴上说算了，手里的账本却合得很响",
				"他今天没把话说绝，但眼神又退回了防备",
			]
		return [
			"他把一句顶人的话咽回了肚子里",
			"跟你说话时，他刻意多留了三分余地",
			"他把手里的活计放下了片刻，眉头仍皱着",
			"这回他没有当场接话，沉默比先前长了一点",
		]
	match kind:
		"kept_promise":
			return [
				"你兑现了说过的话，他没再提旧日的疑心",
				"他把答应过的事对上了号，嘴角松了一下",
				"说起你时，他少讲了一句提防的话",
				"他翻旧账本的手停了一下，没往下算",
			]
		"tea":
			return [
				"那杯热茶他捧在手里，热气熏得眉眼软了些",
				"一杯热茶下肚，他话匣子比刚才多开了一道缝",
			]
		"respect":
			return [
				"在外人面前给足了他台阶，他把这份情记下了",
				"他没说谢，只把椅子往你这边挪了半寸",
			]
	return [
		"他把茶杯往你那边轻轻推了推",
		"他今天没跟你计较那几块钱零头",
		"他愿意多听你把半句话说完了",
		"临分别时他多问了一句你路上慢点",
		"他嘴还硬，语气却比先前缓了一分",
		"他有一搭没一搭地跟你多说了两句闲话",
	]


static func _micro_pron_text(text_s: String, a: Dictionary) -> String:
	var bio_d: Dictionary = a.get("bio", {}) as Dictionary
	var pron: String = str(a.get("pronoun", bio_d.get("pronoun", "他")))
	if pron != "她" or not text_s.contains("他"):
		return text_s
	var t: String = text_s.replace("其他", "\uE001").replace("他们", "\uE002")
	t = t.replace("他", "她")
	return t.replace("\uE001", "其他").replace("\uE002", "他们")


static func record_micro_experience(a: Dictionary, kind: String, intensity: float, day: int) -> void:
	ensure_drift_fields(a)
	var it: float = clampf(intensity, 0.1, 3.0)
	var ledger: Dictionary = a["evidence_ledger"] as Dictionary
	var d_tr: Dictionary = a["drift_traits"] as Dictionary
	var d_bh: Dictionary = a["drift_behavior"] as Dictionary
	var posture: Dictionary = a["rel_posture"] as Dictionary
	var eb: Dictionary = effective_behavior(a)
	var base_grudge: float = float(eb["grudge_retention"])

	var positive: bool = kind in ["warm", "respect", "kept_promise", "tea", "story", "rule", "interest"]
	var open_cur: float = float(posture.get("open_to_player", 0.0))
	var open_lim: float = 0.15
	var open_target_ratio: float = clampf(absf(open_cur) / open_lim, 0.0, 1.0)
	var open_step: float = 0.0

	if positive:
		var gain_kind: float = it
		if kind in ["rule", "interest"]:
			ledger["fairness"] = float(ledger.get("fairness", 0.0)) + gain_kind
			open_step = 0.007 * gain_kind * (1.0 - open_target_ratio)
			_nudge(d_bh, "grudge_retention", -0.0015 * gain_kind, float(DRIFT_LIMIT_BEH["grudge_retention"]))
		else:
			ledger["goodwill"] = float(ledger.get("goodwill", 0.0)) + gain_kind
			open_step = 0.011 * gain_kind * (1.0 - open_target_ratio)
			_nudge(d_bh, "grudge_retention", -0.0035 * gain_kind, float(DRIFT_LIMIT_BEH["grudge_retention"]))
			_nudge(d_bh, "social_initiative", 0.0026 * gain_kind, float(DRIFT_LIMIT_BEH["social_initiative"]))
			_nudge(d_tr, "warmth", 0.0025 * gain_kind, float(DRIFT_LIMIT_TR["warmth"]))
			if kind in ["kept_promise", "respect"]:
				_nudge(d_bh, "resilience", 0.0018 * gain_kind, float(DRIFT_LIMIT_BEH["resilience"]))
			if kind == "respect":
				_nudge(d_tr, "dignity", 0.0012 * gain_kind, float(DRIFT_LIMIT_TR["dignity"]))
	else:
		ledger["hurt"] = float(ledger.get("hurt", 0.0)) + it
		var grudge_sens: float = 0.65 + 0.7 * base_grudge
		open_step = -0.012 * it * grudge_sens * (1.0 - open_target_ratio)
		_nudge(d_bh, "grudge_retention", 0.0038 * it * grudge_sens, float(DRIFT_LIMIT_BEH["grudge_retention"]))
		_nudge(d_bh, "social_initiative", -0.0022 * it, float(DRIFT_LIMIT_BEH["social_initiative"]))
		_nudge(d_tr, "warmth", -0.0018 * it, float(DRIFT_LIMIT_TR["warmth"]))

	# 关系姿态只代表「对你这个人松/紧一点」，别人对他仍照旧
	posture["open_to_player"] = snappedf(clampf(open_cur + open_step, -open_lim, open_lim), 0.0001)

	# 微手记：每人每天最多记一条（不刷屏），且要有足够的变化幅度才值得写
	var notes: Array = a["micro_notes"] as Array
	if int(a.get("last_note_day", -1)) != day and (it >= 1.0 or absf(open_cur + open_step) >= 0.03):
		var pool: Array[String] = _note_pool(kind, open_step >= 0.0)
		var idx: int = posmod(day * 7 + str(a.get("id", "x")).hash(), pool.size())
		notes.append({"day": day, "text": _micro_pron_text(pool[idx], a)})
		while notes.size() > 5:
			notes.pop_front()
		a["last_note_day"] = day


# 每日自然微松弛：关系热乎气淡得快一点，性格漂移回弹得极慢
static func daily_relax(a: Dictionary) -> void:
	ensure_drift_fields(a)
	var d_tr: Dictionary = a["drift_traits"] as Dictionary
	for k in d_tr.keys():
		d_tr[k] = snappedf(move_toward(float(d_tr[k]), 0.0, 0.00025), 0.0001)
	var d_bh: Dictionary = a["drift_behavior"] as Dictionary
	for k2 in d_bh.keys():
		d_bh[k2] = snappedf(move_toward(float(d_bh[k2]), 0.0, 0.00025), 0.0001)
	var posture: Dictionary = a["rel_posture"] as Dictionary
	posture["open_to_player"] = snappedf(move_toward(float(posture.get("open_to_player", 0.0)), 0.0, 0.0008), 0.0001)
	var ledger: Dictionary = a["evidence_ledger"] as Dictionary
	for ek in ledger.keys():
		ledger[ek] = snappedf(float(ledger[ek]) * 0.96, 0.01)


static func micro_posture_text(a: Dictionary) -> String:
	ensure_drift_fields(a)
	var op: float = float((a["rel_posture"] as Dictionary).get("open_to_player", 0.0))
	if op >= 0.07:
		return "对你已少了大半初见时的客套与防备，肯跟你掏些实在话"
	if op >= 0.035:
		return "对你的防备比先前松了一些，更愿意听你把话说完"
	if op >= 0.012:
		return "待你还算平和，眉宇间比初见时略缓了一分"
	if op <= -0.06:
		return "提及与你有关的事戒心明显，话里多了防备"
	if op <= -0.025:
		return "跟你说话比先前更留三分余地，不再轻易接茬"
	return "待你的分寸与平日相仿，没有明显起伏"


# 可信度/性格系数：给定沟通风格，输出 0.5~1.6 的性格匹配倍率（含极小微漂移，内核 traits 不变）
static func trait_multiplier(a: Dictionary, approach: String) -> float:
	var tr: Dictionary = effective_traits(a)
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

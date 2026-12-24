# ref: GF10 | Society 主干数据契约与校验器（所有四层扩展的数据 Schema 唯一权威定义）
# 纯静态方法、不依赖场景节点：任何 Agent 新增人物/政策/场景/人物弧数据后都可直接调用校验，错误在测试期暴露。
extends RefCounted

const CONDITION_KINDS: Array[String] = [
	"all", "any", "not", "flag", "actor_stance", "actor_trust", "secret_revealed",
	"metric", "day_gte", "day_lte", "promise_status",
]

const EFFECT_TYPES: Array[String] = [
	"stance", "trust", "affinity", "debt", "stress", "reveal_secret", "memory",
	"metric", "flag", "reputation", "budget", "promise_add", "log", "arc_flag", "actor_present",
]

# ---------------- Schema 校验 ----------------
static func validate_actor_spec(d: Dictionary) -> PackedStringArray:
	var errs := PackedStringArray()
	for key in ["id", "name", "role_title", "circle"]:
		if not d.has(key) or str(d[key]).strip_edges().is_empty():
			errs.append("actor missing string key: " + str(key))
	if d.has("id") and d.has("name") and str(d["id"]) == str(d["name"]):
		errs.append("actor id should be machine key, distinct from display name")
	var tr: Variant = d.get("traits")
	if not (tr is Dictionary):
		errs.append("actor " + str(d.get("id", "?")) + " missing traits Dictionary")
	else:
		for tk in ["dignity", "rule_loyalty", "profit_focus", "warmth"]:
			if not (tr as Dictionary).has(tk):
				errs.append("actor " + str(d["id"]) + " traits missing " + str(tk))
			else:
				var v: float = float((tr as Dictionary)[tk])
				if v < 0.0 or v > 1.0:
					errs.append("actor " + str(d["id"]) + " trait out of 0..1: " + str(tk))
	var des: Variant = d.get("desire")
	if not (des is Dictionary) or not (des as Dictionary).has("text"):
		errs.append("actor " + str(d.get("id", "?")) + " missing desire.text")
	if not (d.get("secrets", []) is Array):
		errs.append("actor " + str(d.get("id", "?")) + " secrets must be Array")
	else:
		for s in (d["secrets"] as Array):
			if not (s is Dictionary):
				errs.append("actor secret must be Dictionary")
			else:
				var sd: Dictionary = s
				for sk in ["id", "text", "hint"]:
					if not sd.has(sk):
						errs.append("actor " + str(d.get("id", "?")) + " secret missing " + str(sk))
	if float(d.get("area_share", 1.0)) <= 0.0:
		errs.append("actor " + str(d.get("id", "?")) + " area_share must be > 0")
	return errs


static func validate_scenario_spec(d: Dictionary) -> PackedStringArray:
	var errs := PackedStringArray()
	for key in ["id", "title", "summary", "handler"]:
		if not d.has(key) or str(d[key]).is_empty():
			errs.append("scenario missing key: " + str(key))
	if not (d.get("actor_ids", []) is Array) or (d.get("actor_ids", []) as Array).is_empty():
		errs.append("scenario " + str(d.get("id", "?")) + " needs non-empty actor_ids Array")
	if not (d.get("actions", []) is Array):
		errs.append("scenario " + str(d.get("id", "?")) + " actions must be Array")
	else:
		for a in (d["actions"] as Array):
			if not (a is Dictionary):
				errs.append("scenario action must be Dictionary")
			else:
				var ad: Dictionary = a
				for ak in ["id", "label", "desc"]:
					if not ad.has(ak):
						errs.append("scenario " + str(d.get("id", "?")) + " action missing " + str(ak))
	return errs


static func validate_arc_spec(d: Dictionary) -> PackedStringArray:
	var errs := PackedStringArray()
	for key in ["id", "actor_id", "title"]:
		if not d.has(key) or str(d[key]).is_empty():
			errs.append("arc missing key: " + str(key))
	var stages: Variant = d.get("stages")
	if not (stages is Array) or (stages as Array).is_empty():
		errs.append("arc " + str(d.get("id", "?")) + " needs non-empty stages Array")
		return errs
	var ids: Dictionary = {}
	for s in (stages as Array):
		if not (s is Dictionary):
			errs.append("arc stage must be Dictionary")
			continue
		var sd: Dictionary = s
		var sid: String = str(sd.get("id", ""))
		if sid.is_empty() or ids.has(sid):
			errs.append("arc " + str(d["id"]) + " stage id empty or duplicate: " + sid)
		ids[sid] = true
		if not (sd.get("trigger", {}) is Dictionary):
			errs.append("arc stage " + sid + " trigger must be Dictionary")
		if not (sd.get("options", []) is Array) or (sd.get("options", []) as Array).is_empty():
			errs.append("arc stage " + sid + " options must be non-empty Array")
		else:
			for o in (sd["options"] as Array):
				if o is Dictionary:
					var od: Dictionary = o
					for ek in (od.get("effects", []) as Array):
						if not (ek is Dictionary) or not EFFECT_TYPES.has(str((ek as Dictionary).get("type", ""))):
							errs.append("arc " + sid + " unknown effect type in option " + str(od.get("id", "?")))
				else:
					errs.append("arc option must be Dictionary")
	# 阶段跳转 next 目标必须存在（或 "END"）
	for s2 in (stages as Array):
		for o2 in ((s2 as Dictionary)["options"] as Array):
			var nx: String = str((o2 as Dictionary).get("next", "END"))
			if nx != "END" and not nx.begins_with("END_") and not ids.has(nx):
				errs.append("arc " + str(d["id"]) + " option next points to missing stage: " + nx)
	return errs


static func validate_promise(p: Dictionary) -> PackedStringArray:
	var errs := PackedStringArray()
	for key in ["id", "actor_id", "text", "status"]:
		if not p.has(key) or str(p[key]).is_empty():
			errs.append("promise missing key: " + str(key))
	if not (p.get("condition", {}) is Dictionary):
		errs.append("promise " + str(p.get("id", "?")) + " condition must be Dictionary")
	else:
		errs.append_array(validate_condition(p["condition"] as Dictionary))
	return errs


static func validate_condition(cond: Dictionary) -> PackedStringArray:
	var errs := PackedStringArray()
	var kind: String = str(cond.get("kind", ""))
	if not CONDITION_KINDS.has(kind):
		errs.append("unknown condition kind: " + kind)
		return errs
	match kind:
		"all", "any":
			if not (cond.get("items", []) is Array) or (cond.get("items", []) as Array).is_empty():
				errs.append(kind + " condition needs non-empty items Array")
			else:
				for sub in (cond["items"] as Array):
					if sub is Dictionary:
						errs.append_array(validate_condition(sub as Dictionary))
					else:
						errs.append(kind + " item must be Dictionary")
		"not":
			if not (cond.get("item", {}) is Dictionary):
				errs.append("not condition needs item Dictionary")
			else:
				errs.append_array(validate_condition(cond["item"] as Dictionary))
		"flag":
			if not cond.has("key"):
				errs.append("flag condition needs key")
		"actor_stance", "actor_trust":
			if not cond.has("actor") or not cond.has("value"):
				errs.append(kind + " needs actor and value")
		"secret_revealed":
			if not cond.has("actor") or not cond.has("secret"):
				errs.append("secret_revealed needs actor and secret")
		"metric":
			if not cond.has("metric") or not cond.has("value"):
				errs.append("metric condition needs metric and value")
		"day_gte", "day_lte":
			if not cond.has("value"):
				errs.append(kind + " needs value")
		"promise_status":
			if not cond.has("promise_id") or not cond.has("status"):
				errs.append("promise_status needs promise_id and status")
	return errs


# ---------------- 结构化条件求值器（无 eval，全部数据驱动） ----------------
# ctx 结构约定（由 SocietyHub 组装）：
# { "flags": Dictionary, "day": int, "actors": {id: {"stance":float}}, "trust": {id:float},
#   "secrets": {actor_id: {secret_id: true}}, "metrics": Dictionary, "promises": {id: status} }
static func evaluate_condition(ctx: Dictionary, cond: Dictionary) -> bool:
	var kind: String = str(cond.get("kind", ""))
	match kind:
		"all":
			for sub in (cond.get("items", []) as Array):
				if not evaluate_condition(ctx, sub as Dictionary):
					return false
			return true
		"any":
			for sub in (cond.get("items", []) as Array):
				if evaluate_condition(ctx, sub as Dictionary):
					return true
			return false
		"not":
			return not evaluate_condition(ctx, cond.get("item", {}) as Dictionary)
		"flag":
			var flags: Dictionary = ctx.get("flags", {})
			return flags.get(str(cond.get("key", "")), false) == cond.get("value", true)
		"actor_stance":
			var actors: Dictionary = ctx.get("actors", {})
			var ad: Dictionary = actors.get(str(cond.get("actor", "")), {})
			return float(ad.get("stance", 0.0)) >= float(cond.get("value", 0.0))
		"actor_trust":
			var trust_map: Dictionary = ctx.get("trust", {})
			return float(trust_map.get(str(cond.get("actor", "")), 0.0)) >= float(cond.get("value", 0.0))
		"secret_revealed":
			var secrets: Dictionary = ctx.get("secrets", {})
			var amap: Dictionary = secrets.get(str(cond.get("actor", "")), {})
			return bool(amap.get(str(cond.get("secret", "")), false))
		"metric":
			var metrics: Dictionary = ctx.get("metrics", {})
			var v: float = float(metrics.get(str(cond.get("metric", "")), 0.0))
			if cond.has("value") and not cond.has("compare"):
				return v >= float(cond.get("value"))
			var cmp_s: String = str(cond.get("compare", "gte"))
			var target_v: float = float(cond.get("value", 0.0))
			match cmp_s:
				"lte": return v <= target_v
				"eq": return absf(v - target_v) < 0.001
				"gt": return v > target_v
				"lt": return v < target_v
			return v >= target_v
		"day_gte":
			return int(ctx.get("day", 0)) >= int(cond.get("value", 0))
		"day_lte":
			return int(ctx.get("day", 0)) <= int(cond.get("value", 0))
		"promise_status":
			var pm: Dictionary = ctx.get("promises", {})
			return str(pm.get(str(cond.get("promise_id", "")), "")) == str(cond.get("status", ""))
	return false

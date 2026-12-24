# ref: GF10 | 统一声明式效果解释器：政策、人物弧选项、关系冲突、延迟回响共用同一套效果字典规范
# 支持的 actor 占位符：具体角色 id，或 "A" / "B"（由上下文 slots 提供，用于关系冲突模板），或 "ALL"（全体场景角色）。
extends RefCounted

const Contracts = preload("res://society/core/contracts.gd")


static func apply_effects(hub, effects: Array, slots: Dictionary = {}) -> Array[String]:
	var notes: Array[String] = []
	for e in effects:
		if not (e is Dictionary):
			continue
		var ed: Dictionary = e as Dictionary
		var t: String = str(ed.get("type", ""))
		if not Contracts.EFFECT_TYPES.has(t):
			push_warning("Unknown society effect type: " + t)
			continue
		var targets: Array[String] = _resolve_targets(hub, ed, slots)
		match t:
			"stance":
				for tid in targets:
					hub.apply_stance(tid, float(ed.get("value", 0.0)), str(ed.get("reason", "")), str(ed.get("approach", "warm")))
			"trust":
				for tid in targets:
					hub.apply_trust(tid, float(ed.get("value", 0.0)), str(ed.get("approach", "warm")), str(ed.get("reason", "")))
			"affinity":
				for tid in targets:
					hub.apply_affinity(tid, float(ed.get("value", 0.0)), str(ed.get("reason", "")))
			"debt":
				for tid in targets:
					hub.apply_debt(tid, float(ed.get("value", 1.0)), str(ed.get("reason", "人情往来")))
			"stress":
				for tid in targets:
					hub.apply_stress(tid, float(ed.get("value", 5.0)), str(ed.get("reason", "")))
			"reveal_secret":
				for tid in targets:
					hub.apply_reveal_secret(tid, str(ed.get("secret", "")))
			"memory":
				for tid in targets:
					hub.apply_memory(tid, str(ed.get("mtype", "event")), str(ed.get("text", "一段记忆")),
						float(ed.get("val", 5.0)), float(ed.get("weight", 1.0)))
			"metric":
				hub.apply_metric(str(ed.get("metric", "")), ed.get("value", 0.0), str(ed.get("mode", "add")))
			"flag":
				hub.apply_flag(str(ed.get("key", "")), ed.get("value", true))
			"reputation":
				hub.apply_reputation(ed.get("tags", {}) as Dictionary, float(ed.get("scale", 1.0)), str(ed.get("approach", "pragmatic")))
			"budget":
				hub.apply_budget(float(ed.get("value", 0.0)), str(ed.get("reason", "")))
			"promise_add":
				hub.add_promise_spec((ed.get("promise", {}) as Dictionary).duplicate(true))
			"actor_present":
				for tid in targets:
					hub.set_actor_present(tid, bool(ed.get("value", true)))
			"arc_flag":
				for tid in targets:
					hub.apply_arc_flag(tid, str(ed.get("key", "")), ed.get("value", true))
			"log":
				var msg_s: String = str(ed.get("text", ""))
				for ph in slots.keys():
					msg_s = msg_s.replace("{" + str(ph) + "}", str((slots[ph] as Dictionary).get("name", slots[ph])))
				hub.log_story(str(ed.get("category", "记事")), str(ed.get("title", "街区记事")), msg_s)
				notes.append(msg_s)
	return notes


static func _resolve_targets(hub, ed: Dictionary, slots: Dictionary) -> Array[String]:
	var out: Array[String] = []
	if ed.has("actor"):
		var raw_a: String = str(ed["actor"])
		if raw_a == "ALL":
			return hub.active_actor_ids()
		if slots.has(raw_a):
			var sv: Variant = slots[raw_a]
			if sv is Dictionary:
				out.append(str((sv as Dictionary)["id"]))
			else:
				out.append(str(sv))
			return out
		out.append(raw_a)
		return out
	if ed.has("actors") and ed["actors"] is Array:
		for a in (ed["actors"] as Array):
			var s_a: String = str(a)
			if slots.has(s_a) and (slots[s_a] is Dictionary):
				out.append(str((slots[s_a] as Dictionary)["id"]))
			else:
				out.append(s_a)
	return out

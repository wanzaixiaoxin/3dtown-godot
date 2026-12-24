# ref: GF10 | 【第三层】关系冲突涌现器：模板槽位 + 真实人物参数，自动生成街坊日常矛盾并持久存在待玩家处理
extends RefCounted

const Effects = preload("res://society/core/effects.gd")
const ExtensionLoader = preload("res://society/core/extension_loader.gd")

var templates: Array = []
var open_dramas: Dictionary = {}
var cooldowns: Dictionary = {}
var last_day: int = 0
var min_interval: int = 4
var max_open: int = 3


func load_from_dirs(dir_paths: Array, explicit_paths: Array = []) -> void:
	templates.clear()
	var list: Array = ExtensionLoader.load_instances_from_dirs(dir_paths, explicit_paths)
	for inst in list:
		if inst.has_method("drama_templates"):
			templates.append_array(inst.call("drama_templates") as Array)


func daily_tick(day: int, rng: RandomNumberGenerator, actors: Dictionary) -> String:
	# 清理超过 12 天未处理的旧冲突（自然平息，但关系留下小裂痕）
	for uid in open_dramas.keys():
		if day - int((open_dramas[uid] as Dictionary)["day"]) > 12:
			_expire_drama(str(uid), actors)
	if day - last_day < min_interval or open_dramas.size() >= max_open or templates.is_empty():
		return ""
	if actors.is_empty():
		return ""
	# 优先挑压力偏大、或关系相对疏远的一对同圈/邻里人物
	var ids: Array[String] = []
	for k in actors.keys():
		if bool((actors[k] as Dictionary).get("present", true)):
			ids.append(str(k))
	if ids.size() < 2:
		return ""
	ids.sort()
	var best_a: String = ""
	var best_b: String = ""
	var best_score: float = -1.0
	for i in range(mini(ids.size(), 10)):
		var a: Dictionary = actors[ids[i]]
		var b: Dictionary = actors[ids[(i + 1 + int(rng.randi() % maxi(1, ids.size() - 1))) % ids.size()]]
		if str(a["id"]) == str(b["id"]):
			continue
		var score: float = float(a["stress"]) + float(b["stress"]) + rng.randf() * 30.0
		if str(a["circle"]) == str(b["circle"]):
			score += 18.0
		if score > best_score:
			best_score = score
			best_a = str(a["id"])
			best_b = str(b["id"])
	if best_a == "" or best_b == "":
		return ""
	# 过滤冷却中的模板
	var avail: Array = []
	for t_it in templates:
		var t: Dictionary = t_it as Dictionary
		if day - int(cooldowns.get(str(t["id"]), -999)) >= int(t.get("cooldown_days", 12)):
			avail.append(t)
	if avail.is_empty():
		return ""
	var tpl: Dictionary = avail[rng.randi() % avail.size()]
	cooldowns[str(tpl["id"])] = day
	last_day = day
	var na: String = str((actors[best_a] as Dictionary)["name"])
	var nb: String = str((actors[best_b] as Dictionary)["name"])
	var body_s: String = str(tpl["text"]).replace("{A}", na).replace("{B}", nb)
	body_s = body_s.replace("{A_stress}", str(int(float((actors[best_a] as Dictionary)["stress"])))).replace("{B_stance}", str(int(float((actors[best_b] as Dictionary)["stance"]))))
	var opts: Array = []
	for o_it in (tpl["options"] as Array):
		var od: Dictionary = (o_it as Dictionary).duplicate(true)
		od["label"] = str(od["label"]).replace("{A}", na).replace("{B}", nb)
		opts.append(od)
	var uid: String = "drama_%d_%d" % [day, rng.randi() % 99999]
	open_dramas[uid] = {
		"uid": uid, "template_id": str(tpl["id"]), "A": best_a, "B": best_b,
		"day": day, "title": str(tpl["title"]).replace("{A}", na).replace("{B}", nb),
		"body": body_s, "options": opts, "kind": "drama",
	}
	return "街坊新事：" + str(open_dramas[uid]["title"])


func _expire_drama(uid: String, actors: Dictionary) -> void:
	if not open_dramas.has(uid):
		return
	var d: Dictionary = open_dramas[uid]
	var a_id: String = str(d["A"])
	var b_id: String = str(d["B"])
	if actors.has(a_id) and actors.has(b_id):
		(actors[a_id] as Dictionary)["stress"] = clampf(float((actors[a_id] as Dictionary)["stress"]) + 4.0, 0.0, 100.0)
	open_dramas.erase(uid)


func list_cards() -> Array:
	var out: Array = []
	for k in open_dramas.keys():
		out.append((open_dramas[k] as Dictionary).duplicate(true))
	return out


func choose_option(uid: String, option_id: String, hub) -> Dictionary:
	if not open_dramas.has(uid):
		return {"ok": false, "text": "这件事已经平息或处理过了。"}
	var card: Dictionary = open_dramas[uid]
	var chosen: Dictionary = {}
	for o in (card["options"] as Array):
		if str((o as Dictionary)["id"]) == option_id:
			chosen = (o as Dictionary).duplicate(true)
			break
	if chosen.is_empty():
		return {"ok": false, "text": "没有这个处理方式。"}
	var ap_c: int = int(chosen.get("ap_cost", 1))
	var b_c: float = float(chosen.get("cost", 0.0))
	if hub.action_points < ap_c:
		return {"ok": false, "text": "今日精力不足（需要 %d 点精力），推进到下一天可恢复。" % ap_c}
	if hub.gov.budget < b_c:
		return {"ok": false, "text": "公共预算不足（需要 %d 元）。" % int(b_c)}
	hub.gov.spend(b_c)
	var slots: Dictionary = {
		"A": hub.actors.get(str(card["A"]), {}),
		"B": hub.actors.get(str(card["B"]), {}),
	}
	hub.action_points -= ap_c
	hub.persona.record_approach(str(chosen.get("approach", "warm")))
	Effects.apply_effects(hub, chosen.get("effects", []) as Array, slots)
	# 双方关系同步微调（调解成功拉近两人关系，和稀泥小涨，偏袒一方则另一方疏远）
	var ab_delta: float = float(chosen.get("ab_relation", 0.0))
	hub.adjust_npc_pair(str(card["A"]), str(card["B"]), ab_delta)
	open_dramas.erase(uid)
	var res_txt: String = str(chosen.get("result_text", "事情暂时压了下去。"))
	hub.log_story("街坊纠纷", str(card["title"]), res_txt)
	return {"ok": true, "text": res_txt}


func to_dict() -> Dictionary:
	return {"open": open_dramas.duplicate(true), "cooldowns": cooldowns.duplicate(true), "last_day": last_day}


func from_dict(d: Dictionary) -> void:
	open_dramas = (d.get("open", {}) as Dictionary).duplicate(true)
	cooldowns = (d.get("cooldowns", {}) as Dictionary).duplicate(true)
	last_day = int(d.get("last_day", 0))

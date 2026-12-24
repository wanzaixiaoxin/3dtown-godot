# ref: GF6, GF10 | 【第一层】人物引擎门面：每日压力演化、性格化临界爆发、近况三句话卡与情绪标签
extends RefCounted

const ActorState = preload("res://society/characters/actor_state.gd")

var actors: Dictionary = {}
var graph: RefCounted = null


func setup(actors_ref: Dictionary, graph_ref: RefCounted) -> void:
	actors = actors_ref
	graph = graph_ref


# 情绪标签用于头顶标记与近况描述（压力与立场优先，直观可读）
static func mood_tag(a: Dictionary) -> String:
	var st: float = float(a["stress"])
	var stance_v: float = float(a["stance"])
	if st >= 75.0:
		return "濒临崩溃"
	if st >= 55.0:
		return "焦虑不安"
	if stance_v >= 35.0:
		return "态度积极"
	if stance_v <= -35.0:
		return "心存抵触"
	if float(a["affinity"]) >= 45.0:
		return "很信任你"
	return "平静观望"


func daily_tick(day: int, rng: RandomNumberGenerator, stress_drivers: Array = []) -> Array[Dictionary]:
	var breaking: Array[Dictionary] = []
	for id_k in actors.keys():
		var a: Dictionary = actors[id_k]
		if not bool(a.get("present", true)):
			continue
		var stress: float = float(a["stress"])
		# 自然压力有回落，但有驱动因素时压力上行
		stress = move_toward(stress, 18.0, 2.2)
		for drv in stress_drivers:
			var d: Dictionary = drv as Dictionary
			if d.get("actors", []).has(id_k) or str(d.get("actor", "")) == str(id_k):
				stress += float(d.get("per_day", 5.0))
		a["stress"] = clampf(stress, 0.0, 100.0)
		if float(a["stress"]) >= float(a["pressure_threshold"]):
			a["stress"] = float(a["pressure_threshold"]) - 22.0
			breaking.append(_trigger_breaking_point(a, day, rng))
	return breaking


# 性格化临界爆发：高重情低底线 -> 隐忍求助；高守规矩 -> 走规则抗争；高要面子 -> 爆发冲突；高重利 -> 消极算计
func _trigger_breaking_point(a: Dictionary, day: int, rng: RandomNumberGenerator) -> Dictionary:
	var tr: Dictionary = a["traits"] as Dictionary
	var name_s: String = str(a["name"])
	var kind_s: String = "vent"
	var text_s: String = ""
	if float(tr["rule_loyalty"]) >= 0.72:
		kind_s = "legal_defense"
		text_s = "%s 不堪压力，开始翻法规、写材料，准备走正式规则程序讨说法。" % name_s
		a["stance"] = clampf(float(a["stance"]) - 8.0, -100.0, 100.0)
	elif float(tr["warmth"]) >= 0.68 and float(tr["dignity"]) < 0.6:
		kind_s = "cry_for_help"
		text_s = "%s 压力到了极限，私下找到你，声音有些发抖地说了自己的难处。" % name_s
		a["trust"] = clampf(float(a["trust"]) + 10.0, 0.0, 100.0)
	elif float(tr["dignity"]) >= 0.68:
		kind_s = "outburst"
		text_s = "%s 在街坊面前情绪爆发，觉得受了委屈和轻视，场面一度很僵。" % name_s
		a["affinity"] = clampf(float(a["affinity"]) - 10.0, -100.0, 100.0)
	else:
		kind_s = "withdraw"
		text_s = "%s 开始回避人群和议事，做事提不起劲，对什么都淡淡的。" % name_s
	ActorState.add_memory(a, day, "pressure_break", text_s, -4.0, 1.2)
	return {"actor": str(a["id"]), "kind": kind_s, "text": text_s, "severity": snappedf(rng.randf(), 0.01)}


# 近况三句话卡片（UI 直接消费的结构）
func profile_card(id_s: String, relations_extra: Dictionary = {}) -> Dictionary:
	var a: Dictionary = actors.get(id_s, {})
	if a.is_empty():
		return {}
	var tr: Dictionary = a["traits"]
	var impression: String = _impression_phrase(a)
	var social: String = _social_phrase(id_s, a)
	var revealed_cnt: int = 0
	var secret_hint_txt: String = "暂未发现有什么隐瞒的隐情"
	var secret_texts: Array[String] = []
	for s in (a["secrets"] as Array):
		var sd: Dictionary = s as Dictionary
		if bool(sd["revealed"]):
			revealed_cnt += 1
			secret_texts.append(str(sd["text"]))
		elif secret_hint_txt.begins_with("暂未"):
			secret_hint_txt = "似乎有心事：" + str(sd.get("hint", "待人更深聊后才会开口"))
	return {
		"id": id_s,
		"name": str(a["name"]),
		"role_title": str(a["role_title"]),
		"circle": str(a["circle"]),
		"age": int(a["age"]),
		"present": bool(a.get("present", true)),
		"care": str((a["desire"] as Dictionary)["text"]),
		"impression": impression,
		"social": social,
		"concern": ("（已打消顾虑）" if bool(a["open_concern_fixed"]) else str(a["public_concern"])),
		"mood": mood_tag(a),
		"stress": snappedf(float(a["stress"]), 0.1),
		"stance": snappedf(float(a["stance"]), 0.1),
		"affinity": snappedf(float(a["affinity"]), 0.1),
		"trust": snappedf(float(a["trust"]), 0.1),
		"debt": snappedf(float(a["debt_to_player"]), 0.1),
		"secret_hint": secret_hint_txt,
		"secret_count_revealed": revealed_cnt,
		"secrets": secret_texts,
		"trait_hint": _trait_phrase(tr),
		"bottom_line": str(a["bottom_line"]),
		"arc_finished": bool(a["arc_finished"]),
		"relations_extra": relations_extra,
	}


static func _impression_phrase(a: Dictionary) -> String:
	var t_val: float = float(a["trust"])
	var aff: float = float(a["affinity"])
	var mem_sum: float = ActorState.impression_score(a)
	if t_val >= 75.0 and mem_sum > 15.0:
		return "很信任你，把你当自家人"
	if aff <= -25.0 or mem_sum < -25.0:
		return "对你有很深的芥蒂与防备"
	if t_val >= 50.0:
		return "认可你这个人，愿意听你说"
	if aff < 0.0:
		return "对你有些抵触和观望"
	return "还算客气，但还没交心（你对他的印象点差 %d）" % int(roundf(mem_sum))


static func _social_phrase(id_s: String, a: Dictionary) -> String:
	var rel: Dictionary = a["relations"] as Dictionary
	var best_friend: String = ""
	var best_val: float = -1.0
	for other in rel.keys():
		var r: Dictionary = rel[other] as Dictionary
		var v: float = float(r.get("affinity", 0.0))
		if v > best_val:
			best_val = v
			best_friend = str(other)
	return ("与同圈人走动较多" if best_val < 30.0 else "和同圈街坊来往亲近（关系热度 %.0f）" % best_val)


static func _trait_phrase(tr: Dictionary) -> String:
	var tags: Array[String] = []
	if float(tr["dignity"]) >= 0.7:
		tags.append("极要面子")
	elif float(tr["dignity"]) <= 0.3:
		tags.append("随和")
	if float(tr["rule_loyalty"]) >= 0.7:
		tags.append("认规矩讲程序")
	if float(tr["profit_focus"]) >= 0.7:
		tags.append("精打细算")
	if float(tr["warmth"]) >= 0.7:
		tags.append("重情念旧")
	if tags.is_empty():
		return "性情平和稳重"
	return "、".join(tags)

# ref: GF6, GF10 | 【第一层】人物引擎门面：每日压力演化、性格化临界爆发、近况三句话卡与情绪标签
extends RefCounted

const BioLibrary = preload("res://society/biography/bio_library.gd")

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
		# 心理韧性（内核 + 极小微漂移）决定压力自然回落速度
		var bp: Dictionary = ActorState.effective_behavior(a)
		var res_v: float = float(bp.get("resilience", 0.5))
		stress = move_toward(stress, 18.0, (1.4 + 1.8 * res_v))
		for drv in stress_drivers:
			var d: Dictionary = drv as Dictionary
			if d.get("actors", []).has(id_k) or str(d.get("actor", "")) == str(id_k):
				stress += float(d.get("per_day", 5.0)) * clampf(1.35 - 0.7 * res_v, 0.4, 1.4)
		a["stress"] = clampf(stress, 0.0, 100.0)
		ActorState.daily_relax(a)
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
	var bk_prof: Dictionary = BioLibrary.get_book("named:" + str(a["id"]))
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
		"bio_preview": str(bk_prof["preview"]), "bio_chapters": bk_prof["chapters"],
		"bio_source": str(bk_prof["source"]), "bio_complete": bool(bk_prof["complete"]),
		"bio_min_chars": int(bk_prof["min_chars"]), "bio_total_chars": int(bk_prof["total_chars"]),
		"bio_title": str(bk_prof["title"]),
		"bio_basis": (a.get("bio_basis", []) as Array).duplicate() if a.get("bio_basis", []) is Array else [],
		"behavior_summary": behavior_summary_text(a),
		"behavior_params": (a.get("behavior_params", {}) as Dictionary).duplicate(true),
		"micro_notes": (a.get("micro_notes", []) as Array).duplicate(true),
		"micro_posture": ActorState.micro_posture_text(a),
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


static func behavior_summary_text(a: Dictionary) -> String:
	var bp: Dictionary = a.get("behavior_params", {}) as Dictionary
	var soc_s: String = "外向爱攀谈" if float(bp.get("social_initiative", 0.5)) >= 0.55 else ("内敛慢热" if float(bp.get("social_initiative", 0.5)) <= 0.38 else "待人适中")
	var wn_s: String = "爱走动" if float(bp.get("wander_tendency", 0.5)) >= 0.58 else ("喜静坐少走动" if float(bp.get("wander_tendency", 0.5)) <= 0.38 else "动静适中")
	var gr_s: String = "记仇记恩长久" if float(bp.get("grudge_retention", 0.4)) >= 0.6 else ("宽厚易释怀" if float(bp.get("grudge_retention", 0.4)) <= 0.25 else "恩怨有度")
	var fr_s: String = "精打细算" if float(bp.get("frugality", 0.45)) >= 0.65 else ("舍得投入" if float(bp.get("frugality", 0.45)) <= 0.32 else "量入为出")
	return soc_s + " · " + wn_s + " · " + gr_s + " · " + fr_s

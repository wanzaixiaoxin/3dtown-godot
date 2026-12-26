# ref: GF6, GF10 | 心路微记附篇提示词组装器（纯函数：读取外部规则与提示词模板文件，拼装真实互动事件与锚点底线）
extends RefCounted

const BioEngine = preload("res://society/biography/bio_engine.gd")
const BioLibrary = preload("res://society/biography/bio_library.gd")
const BioLibraryActor = preload("res://society/characters/actor_state.gd")


static func render_template(tpl: String, mapping: Dictionary) -> String:
	var out: String = tpl
	for k in mapping.keys():
		out = out.replace("{" + str(k) + "}", str(mapping[k]))
	return out


static func _bible_brief_text(key: String) -> String:
	var b: Dictionary = BioLibrary.bible_for_key(key)
	var bb: Dictionary = BioLibrary.base_bio_for_key(key)
	var pron_v: String = str(bb.get("pronoun", b.get("pronoun", "他")))
	return "姓名：%s（代词「%s」），%d 岁，身份：%s。出身：%s。信念：「%s」。最怕：%s。日常习惯：%s。说话口吻：%s。人生理想：%s" % [
		str(b.get("name", "")), pron_v, int(bb.get("age", b.get("age", 40))), str(b.get("role_title", "街坊")),
		str(b.get("origin", "")), str(b.get("belief", "")), str(b.get("fear", "")),
		str(b.get("habits_text", "")), str(b.get("speech_style", "")), str(b.get("desire", b.get("life_goal", ""))),
	]


static func _invariants_text(key: String, posture_text: String) -> String:
	var card: Dictionary = BioLibrary.personality_card(key)
	var invs: Array = (card.get("invariants", []) as Array) if card.get("invariants", []) is Array else []
	var lines: Array[String] = []
	for it in invs:
		lines.append("· " + str(it))
	if lines.is_empty():
		var b: Dictionary = BioLibrary.bible_for_key(key)
		lines.append("· 人生信念不变：「%s」" % str(b.get("belief", "把日子过好")))
		lines.append("· 说话口吻与习惯不变：%s" % str(b.get("speech_style", "保持个人习惯")))
	return "\n".join(lines)


static func _tone_sample_text(key: String) -> String:
	var card: Dictionary = BioLibrary.personality_card(key)
	var tiers: Dictionary = (card.get("tone_tiers", {}) as Dictionary) if card.get("tone_tiers", {}) is Dictionary else {}
	var parts: Array[String] = []
	for t_key in ["guarded", "softening", "familiar"]:
		var arr: Array = (tiers.get(t_key, []) as Array) if tiers.get(t_key, []) is Array else []
		for a_it in arr.slice(0, 2):
			parts.append("· 「%s」" % str(a_it))
	if parts.is_empty():
		return "参考人物圣经里的说话口吻描述，保持其一贯分寸。"
	return "\n".join(parts)


static func _prev_tail_text(key: String) -> String:
	var book: Dictionary = BioLibrary.get_book(key)
	var chs: Array = book.get("chapters", []) as Array
	if chs.is_empty():
		return "（暂无正文片段）"
	var last_ch: Dictionary = chs[chapters_last_index(chs)] as Dictionary
	var txt: String = str(last_ch.get("text", ""))
	return txt.substr(maxi(0, txt.length() - 1200))


static func chapters_last_index(chs: Array) -> int:
	return maxi(0, chs.size() - 1)


static func drift_direction_text(drift_b: Dictionary, posture_open: float) -> String:
	var notes: Array[String] = []
	if posture_open >= 0.03:
		notes.append("他/她对玩家的防备在一点点松开（当前关系松动度 +%.3f）" % posture_open)
	elif posture_open <= -0.03:
		notes.append("他/她对玩家的戒心比先前更重（当前关系松动度 %.3f）" % posture_open)
	else:
		notes.append("对玩家的关系姿态总体平稳，仅有极细微的日常印象变化（%+.3f）" % posture_open)
	if drift_b.has("grudge_retention"):
		var g: float = float(drift_b["grudge_retention"])
		if absf(g) >= 0.01:
			notes.append("记仇与翻旧账倾向略微" + ("减轻" if g < 0.0 else "加重") + "（漂移量 %+.3f，极轻微）" % g)
	if drift_b.has("social_initiative"):
		var s: float = float(drift_b["social_initiative"])
		if absf(s) >= 0.01:
			notes.append("主动与人攀谈的意愿略微" + ("提高" if s > 0.0 else "降低") + "（漂移量 %+.3f）" % s)
	return "\n".join(notes)


static func gather_named(a: Dictionary) -> Dictionary:
	var notes: Array = (a.get("micro_notes", []) as Array).duplicate(true)
	var ev_lines: Array[String] = []
	for n_it in notes:
		var nd: Dictionary = n_it as Dictionary
		ev_lines.append("· 第%d天观察到：%s" % [int(nd.get("day", 1)), str(nd.get("text", ""))])
	var mems: Array = (a.get("memories", []) as Array)
	for m_it in mems.slice(maxi(0, mems.size() - 5)):
		var md: Dictionary = m_it as Dictionary
		ev_lines.append("· 第%d天发生的事（%s）：%s" % [int(md.get("day", 1)), str(md.get("type", "事件")), str(md.get("text", ""))])
	if ev_lines.is_empty():
		ev_lines.append("· 你们近期只有几次寻常照面，没有发生惊天动地的大事——请写寻常往来里的微差。")
	var posture_t: String = BioLibraryActor.micro_posture_text(a)
	var pb: Dictionary = (a.get("drift_behavior", {}) as Dictionary) if a.get("drift_behavior", {}) is Dictionary else {}
	var p_open: float = float((a.get("rel_posture", {"open_to_player": 0.0}) as Dictionary).get("open_to_player", 0.0))
	return {"events_text": "\n".join(ev_lines), "drift_text": drift_direction_text(pb, p_open) + "\n" + posture_t}


static func gather_ambient(h: Dictionary) -> Dictionary:
	var notes: Array = (h.get("micro_notes", []) as Array).duplicate(true)
	var ev_lines: Array[String] = []
	for n_it in notes:
		var nd: Dictionary = n_it as Dictionary
		ev_lines.append("· 第%d天：%s" % [int(nd.get("day", 1)), str(nd.get("text", ""))])
	for cm in (h.get("citizen_memories", []) as Array).slice(-3):
		ev_lines.append("· 他记住的事：" + str(cm))
	ev_lines.append("· 你们至今已交谈 %d 次，他当前对你的好感为 %d（满分 100）。" % [int(h.get("met_count", 0)), int(h.get("citizen_affinity", 18))])
	if ev_lines.size() <= 2:
		ev_lines.append("· 近日常在街面碰见，多是点头寒暄的寻常时刻。")
	var pb: Dictionary = (h.get("drift_behavior", {}) as Dictionary) if h.get("drift_behavior", {}) is Dictionary else {}
	var p_open: float = float((h.get("rel_posture", {"open_to_player": 0.0}) as Dictionary).get("open_to_player", 0.0))
	return {"events_text": "\n".join(ev_lines), "drift_text": drift_direction_text(pb, p_open)}


static func build_prompt(key: String, day: int, pack: Dictionary) -> Dictionary:
	var rules_text: String = BioLibrary.read_text_any("res://biographies/rules/micro_change_rules.md")
	var tpl: String = BioLibrary.read_text_any("res://biographies/prompts/micro_shift_prompt.md")
	if rules_text == "" or tpl == "":
		return {"ok": false, "text": "找不到外部规则或提示词文件（micro_change_rules.md / micro_shift_prompt.md）。"}
	var prompt: String = render_template(tpl, {
		"rules_text": rules_text,
		"bible_brief": _bible_brief_text(key),
		"invariants_text": _invariants_text(key, ""),
		"tone_sample": _tone_sample_text(key),
		"events_text": str(pack.get("events_text", "")),
		"drift_text": str(pack.get("drift_text", "")) + "（当前游戏日：第%d天）" % day,
		"prev_tail": _prev_tail_text(key),
	})
	return {"ok": true, "prompt": prompt, "model": "k3.2-flash"}


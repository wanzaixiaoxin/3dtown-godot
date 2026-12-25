# ref: GF6, GF10 | 人物性格与行为推导引擎：人生印记/基础特质推导 traits 与 7 键 behavior_params
# 纯参数与数学推导、Markdown 文件解析，不包含任何传记文本生成模板（传记正文全部由大模型离线写入独立文件）。
extends RefCounted


const IMPRINTS: Dictionary = {
	"scarcity": {"label": "匮乏与精打细算", "traits": {"profit_focus": 0.18, "dignity": 0.05}, "behavior": {"frugality": 0.22, "risk_tolerance": -0.14, "work_ethic": 0.08}},
	"betrayal": {"label": "被辜负/被骗的经历", "traits": {"rule_loyalty": 0.08, "warmth": -0.14, "dignity": 0.10}, "behavior": {"grudge_retention": 0.28, "social_initiative": -0.12, "resilience": -0.06}},
	"caregiving": {"label": "照护家人的责任", "traits": {"warmth": 0.18, "rule_loyalty": 0.08, "profit_focus": -0.06}, "behavior": {"work_ethic": 0.16, "resilience": 0.14, "social_initiative": 0.05}},
	"discipline": {"label": "军队/师范/体制纪律训练", "traits": {"rule_loyalty": 0.24, "profit_focus": -0.08, "dignity": 0.05}, "behavior": {"work_ethic": 0.18, "risk_tolerance": -0.08, "resilience": 0.10}},
	"travel": {"label": "走南闯北见过世面", "traits": {"dignity": 0.05, "warmth": 0.06}, "behavior": {"social_initiative": 0.20, "risk_tolerance": 0.16, "wander_tendency": 0.18, "frugality": -0.06}},
	"study": {"label": "书香求学与知识熏陶", "traits": {"rule_loyalty": 0.14, "profit_focus": -0.12, "dignity": 0.08}, "behavior": {"social_initiative": -0.08, "risk_tolerance": 0.04, "frugality": 0.04, "work_ethic": 0.08}},
	"craft": {"label": "手艺匠人与精细活训练", "traits": {"rule_loyalty": 0.10, "profit_focus": 0.06, "dignity": 0.08}, "behavior": {"work_ethic": 0.22, "risk_tolerance": -0.06, "wander_tendency": -0.08, "frugality": 0.08}},
	"shame": {"label": "公开受挫/丢面子阴影", "traits": {"dignity": 0.24, "warmth": -0.05}, "behavior": {"grudge_retention": 0.20, "social_initiative": -0.16, "risk_tolerance": -0.12}},
	"community": {"label": "街坊互助与集体温暖", "traits": {"warmth": 0.20, "rule_loyalty": 0.06, "dignity": -0.05}, "behavior": {"social_initiative": 0.22, "grudge_retention": -0.18, "resilience": 0.08}},
	"ambition": {"label": "不服输想出人头地的劲头", "traits": {"dignity": 0.14, "profit_focus": 0.08}, "behavior": {"risk_tolerance": 0.20, "work_ethic": 0.20, "grudge_retention": 0.06}},
	"loss": {"label": "早年失去至亲/家的漂泊", "traits": {"warmth": 0.10, "dignity": 0.10, "rule_loyalty": -0.05}, "behavior": {"grudge_retention": 0.14, "social_initiative": -0.14, "frugality": 0.10, "resilience": -0.05}},
	"forgiveness": {"label": "被人宽容帮扶过的幸运", "traits": {"warmth": 0.18, "dignity": -0.10}, "behavior": {"grudge_retention": -0.26, "resilience": 0.18, "social_initiative": 0.14}},
	"authority": {"label": "长期管理岗位惯于拍板", "traits": {"dignity": 0.16, "rule_loyalty": 0.08}, "behavior": {"risk_tolerance": 0.10, "social_initiative": 0.06, "work_ethic": 0.10}},
	"quiet_life": {"label": "清淡独处自得其乐", "traits": {"dignity": -0.06, "profit_focus": -0.08}, "behavior": {"social_initiative": -0.22, "wander_tendency": -0.14, "grudge_retention": -0.10, "resilience": 0.12}},
	"greed_lesson": {"label": "见过世面繁华也见过泡沫", "traits": {"profit_focus": 0.10, "dignity": 0.04}, "behavior": {"risk_tolerance": -0.04, "frugality": 0.12, "work_ethic": 0.06}},
}


static func validate_biography(b: Dictionary) -> PackedStringArray:
	var errs := PackedStringArray()
	for k in ["origin", "upbringing", "belief", "fear", "habits_text", "speech_style", "tone_tag"]:
		if not b.has(k) or str(b.get(k, "")).strip_edges().is_empty():
			errs.append("biography missing non-empty field: " + str(k))
	if not (b.get("turning_points", []) is Array) or (b.get("turning_points", []) as Array).size() < 2:
		errs.append("biography turning_points needs >= 2 items (age/event)")
	else:
		for tp in (b["turning_points"] as Array):
			if not (tp is Dictionary) or not (tp as Dictionary).has("age") or not (tp as Dictionary).has("event"):
				errs.append("turning_point must be {age, event, imprints}")
	if not (b.get("imprints", []) is Array) or (b.get("imprints", []) as Array).size() < 2:
		errs.append("biography imprints needs >= 2 imprint keys")
	else:
		for im in (b["imprints"] as Array):
			if not IMPRINTS.has(str(im)):
				errs.append("unknown imprint key: " + str(im))
	if not (b.get("base_traits", {}) is Dictionary):
		errs.append("biography base_traits must be Dictionary")
	if b.has("chapters"):
		if not (b["chapters"] is Array) or (b["chapters"] as Array).is_empty():
			errs.append("biography chapters must be non-empty Array")
		else:
			for c_it in (b["chapters"] as Array):
				if not (c_it is Dictionary) or str((c_it as Dictionary).get("title", "")).strip_edges() == "" or str((c_it as Dictionary).get("text", "")).strip_edges() == "":
					errs.append("each chapter needs non-empty title and text")
	return errs


static func derive_from_biography(bio: Dictionary) -> Dictionary:
	var base_t: Dictionary = bio.get("base_traits", {}) as Dictionary
	var traits: Dictionary = {
		"dignity": float(base_t.get("dignity", 0.5)),
		"rule_loyalty": float(base_t.get("rule_loyalty", 0.5)),
		"profit_focus": float(base_t.get("profit_focus", 0.5)),
		"warmth": float(base_t.get("warmth", 0.5)),
	}
	var beh: Dictionary = {
		"social_initiative": 0.50,
		"wander_tendency": 0.50,
		"work_ethic": 0.50,
		"risk_tolerance": 0.50,
		"frugality": 0.45,
		"grudge_retention": 0.40,
		"resilience": 0.50,
	}
	var base_b: Dictionary = bio.get("base_behavior", {}) as Dictionary
	for bk in beh.keys():
		if base_b.has(bk):
			beh[bk] = float(base_b[bk])

	var imprints_used: Array[String] = []
	for im_it in (bio.get("imprints", []) as Array):
		var ik: String = str(im_it)
		if not IMPRINTS.has(ik):
			continue
		imprints_used.append(str((IMPRINTS[ik] as Dictionary)["label"]))
		var imp: Dictionary = IMPRINTS[ik]
		for tk in (imp["traits"] as Dictionary).keys():
			traits[tk] = float(traits[tk]) + float((imp["traits"] as Dictionary)[tk])
		for bk2 in (imp["behavior"] as Dictionary).keys():
			beh[bk2] = float(beh.get(bk2, 0.5)) + float((imp["behavior"] as Dictionary)[bk2])

	for tk2 in traits.keys():
		traits[tk2] = clampf(snappedf(float(traits[tk2]), 0.01), 0.05, 0.98)
	for bk3 in beh.keys():
		beh[bk3] = clampf(snappedf(float(beh[bk3]), 0.01), 0.05, 0.98)

	var basis: Array[String] = []
	basis.append("成长印记组合（" + "、".join(imprints_used) + "）塑造了当前的「" + trait_phrase(traits) + "」性格")
	basis.append("社交主动性 %.2f 决定了他主动攀谈与交友的倾向；好动倾向 %.2f 决定了更爱走动还是坐下" % [beh["social_initiative"], beh["wander_tendency"]])
	basis.append("记仇持久度 %.2f 影响负面记忆权重（越高越难释怀、越难原谅食言）；心理韧性 %.2f 影响压力回落速度" % [beh["grudge_retention"], beh["resilience"]])
	basis.append("节俭度 %.2f 与风险承受 %.2f 决定他在费用分摊、开店投资与改革提案上的态度" % [beh["frugality"], beh["risk_tolerance"]])

	return {"traits": traits, "behavior": beh, "basis": basis, "imprints_used": imprints_used}


static func trait_phrase(t: Dictionary) -> String:
	var tags: Array[String] = []
	if float(t["dignity"]) >= 0.65: tags.append("自尊要强")
	if float(t["rule_loyalty"]) >= 0.65: tags.append("守规矩重程序")
	if float(t["profit_focus"]) >= 0.65: tags.append("精打细算")
	if float(t["warmth"]) >= 0.65: tags.append("重情念旧")
	if float(t["warmth"]) <= 0.32: tags.append("外冷内热/戒备")
	if tags.is_empty(): return "性情平和、有分寸"
	return "、".join(tags)


static func derive_decision_weights(behavior: Dictionary) -> Dictionary:
	var soc: float = float(behavior.get("social_initiative", 0.5))
	var wander: float = float(behavior.get("wander_tendency", 0.5))
	var frugal: float = float(behavior.get("frugality", 0.45))
	var work: float = float(behavior.get("work_ethic", 0.5))
	return {
		"browse": maxf(4.0, 38.0 * (0.75 + 0.4 * wander) * (1.12 - 0.35 * frugal)),
		"chat": maxf(2.0, 18.0 * (0.35 + 1.3 * soc)),
		"sit": maxf(2.0, 12.0 * (1.25 - 0.7 * wander)),
		"pause": maxf(2.0, 11.0 * (0.7 + 0.7 * frugal)),
		"work_tend_bias": 0.7 + 0.7 * work,
		"social_greet_bias": 0.6 + 0.9 * soc,
	}


static func sample_decision_key(rng: RandomNumberGenerator, behavior: Dictionary) -> String:
	var w: Dictionary = derive_decision_weights(behavior)
	var keys: Array[String] = ["browse", "chat", "sit", "pause"]
	var total: float = 0.0
	for k in keys:
		total += float(w[k])
	var r: float = rng.randf() * total
	for k2 in keys:
		r -= float(w[k2])
		if r <= 0.0:
			return str(k2)
	return "stroll"


static func nonspace_count(text_s: String) -> int:
	var n: int = 0
	for i in range(text_s.length()):
		var u: int = text_s.unicode_at(i)
		if u > 32 and u != 0x3000:
			n += 1
	return n


static func parse_markdown_chapters(md: String) -> Array:
	var out: Array = []
	var cur_title: String = ""
	var cur_lines: Array = []
	for raw_ln in md.split("\n"):
		var ln: String = String(raw_ln).strip_edges()
		if ln.begins_with(">") and cur_title == "":
			continue
		if ln.begins_with("# ") or ln.begins_with("## "):
			_append_parsed_chapter(out, cur_title, cur_lines)
			cur_lines = []
			cur_title = ln.substr(3).strip_edges() if ln.begins_with("## ") else ln.substr(2).strip_edges()
			if cur_title.begins_with("《") or cur_title == "":
				cur_title = ""
			continue
		cur_lines.append(String(raw_ln))
	_append_parsed_chapter(out, cur_title, cur_lines)
	return out


static func _append_parsed_chapter(out: Array, title_s: String, lines: Array) -> void:
	var body: String = "\n".join(PackedStringArray(lines)).strip_edges()
	if body != "":
		var t: String = title_s if title_s != "" else "正文"
		out.append({"title": t, "text": body, "summary": "", "chars": nonspace_count(body)})

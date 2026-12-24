# ref: GF10 | 【第四层】玩家政治人格与声誉状态：执政风格一致性、承诺公信力与「反差说服力」
extends RefCounted

const TAGS: Array[String] = [
	"iron_will", "gentle", "rule_loyal", "pragmatic", "integrity", "promise_keeper",
	"promise_breaker", "arrogant",
]

var political_capital: float = 14.0
var public_prestige: float = 52.0
var reputation: Dictionary = {}
var approach_history: Array = []
var term_days: int = 45
var term_reviews: Array = []
var kept_count: int = 0
var broken_count: int = 0


func _init() -> void:
	reset_reputation()


func reset_reputation() -> void:
	reputation.clear()
	for t in TAGS:
		reputation[t] = 0.0


func record_approach(style: String) -> void:
	if style == "":
		return
	approach_history.append(style)
	while approach_history.size() > 10:
		approach_history.pop_front()


func add_tags(tags: Dictionary, scale: float = 1.0) -> void:
	for k in tags.keys():
		var ks: String = str(k)
		if reputation.has(ks):
			reputation[ks] = clampf(float(reputation[ks]) + float(tags[k]) * scale, 0.0, 100.0)


# 反差说服力：平时雷厉风行的人偶尔温言软语格外动人；一贯温和的人突然硬气一次震慑力翻倍
# 返回 {mult, label, approach_class}
static func style_class(approach: String) -> String:
	match approach:
		"warm": return "gentle"
		"respect": return "gentle"
		"pressure": return "iron"
		"rule": return "rule"
		_: return "pragmatic"


static func is_contrast(a_class: String, b_class: String) -> bool:
	return (a_class == "gentle" and b_class == "iron") or (a_class == "iron" and b_class == "gentle")


func persuasion_factor(approach: String) -> Dictionary:
	var cls: String = style_class(approach)
	var counts: Dictionary = {"gentle": 0, "iron": 0, "rule": 0, "pragmatic": 0}
	for h in approach_history:
		var hc: String = style_class(str(h))
		counts[hc] = int(counts.get(hc, 0)) + 1
	var dom: String = "pragmatic"
	var dom_n: int = 0
	for ck in counts.keys():
		if int(counts[ck]) > dom_n:
			dom_n = int(counts[ck])
			dom = str(ck)
	# 承诺失信会直接削弱说话分量
	var cred: float = credibility()
	if is_contrast(cls, dom) and dom_n >= 3:
		return {"mult": snappedf(1.42 * cred, 0.01), "label": "反差说服力：你一贯%s，此刻%s格外打动人" % [_class_word(dom), _style_word(approach)], "cls": cls}
	if dom == cls and dom_n >= 5:
		return {"mult": snappedf(1.12 * cred, 0.01), "label": "作风一贯稳定，大家信你说到做到", "cls": cls}
	return {"mult": snappedf(1.0 * cred, 0.01), "label": ("承诺记录影响说话分量（系数 %.2f）" % cred) if cred < 0.9 else "常规沟通效果", "cls": cls}


func credibility() -> float:
	var total_p: int = kept_count + broken_count
	if total_p == 0:
		return 1.0
	var kept_r: float = float(kept_count) / float(total_p)
	return clampf(0.40 + kept_r * 0.72 - float(broken_count) * 0.035, 0.28, 1.12)


static func _class_word(c: String) -> String:
	match c:
		"gentle": return "温厚好说话"
		"iron": return "雷厉风行"
		"rule": return "重程序法理"
	return "精打细算"


static func _style_word(a: String) -> String:
	match a:
		"warm": return "温言共情"
		"respect": return "照顾体面"
		"pressure": return "强硬拍板"
		"rule": return "搬出规矩"
	return "算利益账"


func dominant_tags_text() -> String:
	var pairs: Array = []
	for t in TAGS:
		if float(reputation[t]) >= 8.0:
			pairs.append({"tag": t, "v": float(reputation[t])})
	pairs.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return float(x["v"]) > float(y["v"]))
	if pairs.is_empty():
		return "尚未形成鲜明的民间印象"
	var out: Array[String] = []
	for i in range(mini(3, pairs.size())):
		out.append("%s(%d)" % [_tag_cn(str(pairs[i]["tag"])), int(pairs[i]["v"])])
	return "、".join(out)


static func _tag_cn(t: String) -> String:
	match t:
		"iron_will": return "铁腕强硬"
		"gentle": return "温和体恤"
		"rule_loyal": return "讲程序法治"
		"pragmatic": return "务实灵活"
		"integrity": return "清廉自律"
		"promise_keeper": return "一诺千金"
		"promise_breaker": return "善变失信"
		"arrogant": return "强势独断"
	return t


func to_dict() -> Dictionary:
	return {
		"political_capital": political_capital, "public_prestige": public_prestige,
		"reputation": reputation.duplicate(true), "approach_history": approach_history.duplicate(),
		"term_days": term_days, "term_reviews": term_reviews.duplicate(true), "kept_count": kept_count, "broken_count": broken_count,
	}


func from_dict(d: Dictionary) -> void:
	political_capital = float(d.get("political_capital", 14.0))
	public_prestige = float(d.get("public_prestige", 52.0))
	reputation = (d.get("reputation", {}) as Dictionary).duplicate(true)
	for t in TAGS:
		if not reputation.has(t):
			reputation[t] = 0.0
	approach_history = (d.get("approach_history", []) as Array).duplicate()
	term_days = int(d.get("term_days", 45))
	term_reviews = (d.get("term_reviews", []) as Array).duplicate(true)
	kept_count = int(d.get("kept_count", 0))
	broken_count = int(d.get("broken_count", 0))

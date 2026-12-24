# ref: GF10 | 【第四层】任期评议与离任回响报告：不打空洞分数，生成具体人物结局卡片与送别场面
extends RefCounted


# snap 结构：{day, persona, governance, actors, promises, scenario_summaries}
static func build_report(snap: Dictionary) -> Dictionary:
	var actors: Dictionary = snap.get("actors", {})
	var persona: Dictionary = snap.get("persona", {})
	var gov: Dictionary = snap.get("governance", {})
	var promises: Array = snap.get("promises", [])
	var rep: Dictionary = persona.get("reputation", {})

	var kept: int = 0
	var broken: int = 0
	var kept_names: Array[String] = []
	var broken_names: Array[String] = []
	for p_it in promises:
		var p: Dictionary = p_it as Dictionary
		if str(p["status"]) == "kept":
			kept += 1
			kept_names.append(str(p["text"]))
		elif str(p["status"]) == "broken":
			broken += 1
			broken_names.append(str(p["text"]))

	var warm_points: float = 0.0
	var cards: Array = []
	# 优先取被人物弧/剧情写入的专属 epilogue，其次根据信任、记忆与承诺状态生成
	var ids: Array = actors.keys()
	ids.sort()
	for id_v in ids:
		var a: Dictionary = actors[id_v] as Dictionary
		if not bool(a.get("present", true)) and str((a["custom_tags"] as Dictionary).get("epilogue", "")) == "":
			continue
		var custom_t: Dictionary = a["custom_tags"] as Dictionary
		var text_line: String = str(custom_t.get("epilogue", ""))
		var tone: String = "neutral"
		var score_pts: float = (float(a["trust"]) - 40.0) * 0.5 + float(a["affinity"]) * 0.4
		if text_line == "":
			if float(a["trust"]) >= 68.0 or float(a["affinity"]) >= 55.0:
				text_line = "%s 一直记着你当年的好处，逢人便说这条街难得来了个肯听人说话的人。" % str(a["name"])
			elif float(a["trust"]) <= 25.0 or float(a["affinity"]) <= -20.0:
				text_line = "提起你当年的做派，%s 到现在还直摇头：有些事伤了街坊的心，补不回来了。" % str(a["name"])
				score_pts -= 12.0
			else:
				text_line = "关于这段任期，%s 只淡淡说了一句：「日子嘛，总得往前过。」" % str(a["name"])
		if text_line != "" and (float(a["trust"]) >= 55.0 or custom_t.has("epilogue_positive")):
			tone = "warm"
		elif float(a["trust"]) < 32.0 or score_pts < -15.0:
			tone = "cold"
		if custom_t.has("epilogue_tone"):
			tone = str(custom_t["epilogue_tone"])
		warm_points += clampf(score_pts, -25.0, 30.0) * 0.55
		cards.append({"name": str(a["name"]), "title": str(a["role_title"]), "text": text_line, "tone": tone, "present": bool(a.get("present", true))})

	var civic: float = float(gov.get("civic_trust", 50.0))
	warm_points += (civic - 50.0) * 0.9 + float(kept) * 9.0 - float(broken) * 14.0
	warm_points += float(rep.get("promise_keeper", 0.0)) * 0.4 - float(rep.get("promise_breaker", 0.0)) * 0.6

	var level: String = "mixed"
	var crowd: String = ""
	if broken >= 2 and float(rep.get("promise_breaker", 0.0)) >= 15.0:
		level = "disgraced"
		crowd = "离任那天，巷口冷冷清清，只有一辆公务车停在树下。你在窗边看见有老街坊经过，却没有人停下脚步，只留下长长的影子。"
	elif warm_points >= 85.0 and broken == 0:
		level = "warm"
		crowd = "你离开那天没有通知任何人。可推开楼门，石板路上站满了人：有人提着热茶，有人拎着还冒热气的包子，还有人塞来一面针脚不匀的手写锦旗。当年你帮过的人，一个个上前握你的手。"
	elif warm_points >= 40.0:
		level = "decent"
		crowd = "巷口来送你的人不算轰动，却都是熟面孔。几位街坊握了握你的手说了句「常回来看看」，也有人远远站着点了点头，各自心里有一本账。"
	else:
		level = "mixed"
		crowd = "送别的人来了几拨，气氛却有些微妙：受过你恩惠的夸你实干，被你食言或强硬伤过的人站在人群边缘，客气而疏远。"

	var epitaph: String = _build_epitaph(level, rep, broken, kept)
	return {
		"day": int(snap.get("day", 0)),
		"level": level,
		"title": "任期评议与街坊回响",
		"crowd": crowd,
		"epitaph": epitaph,
		"kept": kept,
		"broken": broken,
		"kept_examples": kept_names.slice(0, 3),
		"broken_examples": broken_names.slice(0, 3),
		"cards": cards,
		"summary_metrics": {
			"budget": snappedf(float(gov.get("budget", 0.0)), 1.0),
			"efficiency": snappedf(float(gov.get("efficiency", 0.0)), 0.1),
			"integrity": snappedf(float(gov.get("integrity", 0.0)), 0.1),
			"civic_trust": snappedf(civic, 0.1),
		},
		"scenario_summaries": (snap.get("scenario_summaries", []) as Array).duplicate(),
	}


static func _build_epitaph(level: String, rep: Dictionary, broken: int, kept: int) -> String:
	if level == "warm":
		return "「这是一个把承诺当回事、把街坊放在心里的人。」"
	if level == "disgraced":
		return "「大家怕的不是办错事，而是话说出去不算数。」"
	var dom_tag: String = "务实做事"
	if float(rep.get("iron_will", 0.0)) > float(rep.get("gentle", 0.0)) and float(rep.get("iron_will", 0.0)) > 15.0:
		dom_tag = "雷厉风行，说一不二，只是有些人跟不上你的脚步"
	elif float(rep.get("gentle", 0.0)) > 15.0:
		dom_tag = "温和厚道，愿意替人着想"
	elif float(rep.get("rule_loyal", 0.0)) > 15.0:
		dom_tag = "讲程序守规矩，凡事有据可查"
	return "「大家对你的评价是：%s。」（兑现承诺 %d 件，留下遗憾 %d 件）" % [dom_tag, kept, broken]

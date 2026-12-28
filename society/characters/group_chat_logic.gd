# ref: GF10 | 多人微信群聊纯逻辑：群定义、拉群开会自然语言意图识别、发言人挑选与离线人设回复兜底
extends RefCounted


static func group_defs() -> Dictionary:
	return {
		"six_group": {
			"id": "six_group",
			"name": "六号楼邻里群",
			"title": "六号楼邻里议事群",
			"scene": "elevator",
			"members": ["eg_zhang", "eg_li", "eg_zhao", "eg_zhou", "eg_chen", "eg_wang", "eg_liu", "eg_sun"],
			"quick": [
				{"label": "加梯顾虑摊开说", "say": "各位街坊，加梯这事儿咱们在群里敞开了聊，心里有啥顾虑直接说。"},
				{"label": "问一二楼担心啥", "say": "一楼和二楼的几位，你们最担心电梯哪一点？我想听实话。"},
				{"label": "聊费用分摊与补贴", "say": "费用分摊和区里补贴的事，大家心里都有本什么账？说说看。"},
				{"label": "号召大家出把力", "say": "这事想让楼上楼下都顺心，谁愿意帮把手、表个态？"},
			],
		},
		"town_group": {
			"id": "town_group",
			"name": "街坊茶话群",
			"title": "街坊邻里茶话群",
			"scene": "town",
			"members": ["eg_li", "al_lan", "nm_zhou", "eg_liu", "al_father", "nm_zhang"],
			"quick": [
				{"label": "问最近镇上新鲜事", "say": "群里都忙啥呢？最近镇上有什么新鲜事，说来听听。"},
				{"label": "聊聊开店与生意", "say": "开店和做手艺的几位，最近生意顺不顺？"},
				{"label": "商量街坊互助", "say": "咱们街坊之间要是有啥难处互相搭把手，大家觉得先从哪件小事做起？"},
				{"label": "招呼大家闲聊两句", "say": "大伙儿这会儿都歇下来没有？群里随便聊聊。"},
			],
		},
	}


static func group_key(gid: String) -> String:
	return "group:" + gid


static func member_ids_of(gid: String, actors: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var defs: Dictionary = group_defs()
	if not defs.has(gid):
		return out
	for m_it in ((defs[gid] as Dictionary)["members"] as Array):
		var aid_s: String = str(m_it)
		if actors.has(aid_s) and bool((actors[aid_s] as Dictionary).get("present", true)):
			out.append(aid_s)
	return out


# 玩家单聊里要求对方组织大家开会/拉群的自然语言识别（纯本地判断，确保动作一定触发而不只靠模型嘴上答应）
static func is_group_meet_intent(text_s: String) -> bool:
	var t: String = text_s.strip_edges()
	if t.length() < 3:
		return false
	for neg_w in ["不用组织", "不用召集", "别组织", "别召集", "别开群", "先别开会", "暂时不用开会"]:
		if t.contains(neg_w):
			return false
	for direct_p in ["拉群", "拉个群", "建群", "建个群", "群聊", "群里聊", "群里说", "群里开会", "群里商量", "开群会"]:
		if t.contains(direct_p):
			return true
	var meet_verbs: Array = ["开会", "组织会", "召集", "开个会", "开个会", "把大家叫", "把邻居叫", "把业主叫", "叫大家", "喊大家", "叫邻居们", "聚在一起", "聚一聚", "碰个头", "碰头会", "组织一下大家", "请大家一起"]
	var people_words: Array = ["大家", "大伙", "大伙儿", "业主", "邻居", "邻里", "街坊", "楼里", "全楼", "各位", "住户", "他们", "她们", "咱们楼", "大家们"]
	var has_verb: bool = false
	var has_people: bool = false
	for v_w in meet_verbs:
		if t.contains(str(v_w)):
			has_verb = true
			break
	for p_w in people_words:
		if t.contains(str(p_w)):
			has_people = true
			break
	return has_verb and has_people


static func resolve_group_for_actor(aid: String) -> String:
	var six_ms: Array = ((group_defs()["six_group"] as Dictionary)["members"] as Array)
	if aid != "" and six_ms.has(aid):
		return "six_group"
	return "town_group"


static func _bigram_rel(text_s: String, ref_s: String) -> int:
	if text_s.length() < 2 or ref_s.length() < 2:
		return 0
	var seen := {}
	var cnt: int = 0
	for i in range(text_s.length() - 1):
		var g: String = text_s.substr(i, 2)
		if seen.has(g):
			continue
		seen[g] = true
		if ref_s.contains(g):
			cnt += 1
	return cnt


# 挑选本轮发言的 2~4 位成员：被玩家点名的人优先说，其余按话题关切重合度与轮换种子挑，避免每轮都同一拨人
static func pick_speakers(gid: String, user_text: String, actors: Dictionary, seed_val: int, max_n: int = 3) -> Array[String]:
	var members: Array[String] = member_ids_of(gid, actors)
	var out: Array[String] = []
	if members.is_empty():
		return out

	var mentioned: Array[String] = []
	var name_pos: Dictionary = {}
	for aid in members:
		var nm_s: String = str((actors[aid] as Dictionary).get("name", ""))
		if nm_s != "":
			var fpos: int = user_text.find(nm_s)
			if fpos >= 0:
				mentioned.append(aid)
				name_pos[aid] = fpos
	mentioned.sort_custom(func(a: String, b: String) -> bool: return int(name_pos.get(a, 0)) < int(name_pos.get(b, 0)))

	var rest: Array = []
	for aid2 in members:
		if mentioned.has(aid2):
			continue
		var a2: Dictionary = actors[aid2] as Dictionary
		var ref_txt: String = str(a2.get("public_concern", "")) + str((a2.get("desire", {}) as Dictionary).get("text", "")) + str(a2.get("role_title", ""))
		var rel_n: int = _bigram_rel(user_text, ref_txt)
		var tie_u: float = float(posmod(aid2.hash() + seed_val * 37, 101)) / 101.0
		var score: float = float(rel_n) * 2.6 + absf(float(a2.get("stance", 0.0))) * 0.006 + tie_u * 1.4
		rest.append({"aid": aid2, "score": score})
	rest.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["score"]) > float(b["score"]))

	if not mentioned.is_empty():
		for m_aid in mentioned.slice(0, mini(max_n, mentioned.size())):
			out.append(m_aid)
		# 只点名一人时顺带挑一位相关成员补充（共 2 人）；点名多人时都让他们说上话
		var target_cnt: int = 2 if mentioned.size() == 1 else out.size()
		for r_it in rest:
			if out.size() >= target_cnt or out.size() >= max_n:
				break
			out.append(str((r_it as Dictionary)["aid"]))
	else:
		var want_n: int = 3 if posmod(seed_val, 3) != 0 else 2
		want_n = maxi(2, mini(max_n, want_n))
		for r3_it in rest:
			if out.size() >= want_n:
				break
			out.append(str((r3_it as Dictionary)["aid"]))

	# 人数少的群兜底补齐到可用人数
	if out.is_empty():
		out = members.slice(0, mini(max_n, members.size()))
	return out


static func build_persona_line(aid: String, actors: Dictionary, bio: Dictionary) -> String:
	if not actors.has(aid):
		return ""
	var a: Dictionary = actors[aid] as Dictionary
	var st_v: float = float(a.get("stance", 0.0))
	var st_txt: String = "倾向支持"
	if st_v < -20.0:
		st_txt = "有顾虑/偏反对"
	elif st_v > 20.0:
		st_txt = "比较支持"
	return "[%s] %s（%d岁，%s）：当前立场「%s」（数值%d），公开顾虑：%s；最惦记：%s；对玩家信任%d/100；说话风格：%s" % [
		aid, str(a.get("name", aid)), int(a.get("age", bio.get("age", 35))), str(a.get("role_title", "街坊")),
		st_txt, int(st_v), str(a.get("public_concern", "")).substr(0, 30),
		str((a.get("desire", {}) as Dictionary).get("text", "")).substr(0, 32),
		int(a.get("trust", 30.0)), str(bio.get("speech_style", "口语自然")).substr(0, 28),
	]


# 群消息语境粗分类（供离线兜底按玩家刚说的话题回应，不串到无关的通用口号上）
static func topic_kind_of(text_s: String) -> String:
	var t: String = text_s
	for k in ["投票", "赞成", "反对", "表决", "投赞同"]:
		if t.contains(k):
			return "vote"
	for k2 in ["参与", "到场", "实到", "举手", "还差", "缺席", "@all"]:
		if t.contains(k2):
			return "attend"
	for k3 in ["都发了", "发大家", "发给", "发您", "发了", "资料", "图纸", "报告都", "公示"]:
		if t.contains(k3):
			return "doc"
	for k4 in ["体谅", "腿脚", "不方便", "照顾", "心疼", "辛苦", "搀扶"]:
		if t.contains(k4):
			return "care"
	for k5 in ["补贴", "分摊", "摊钱", "费用", "出资", "首装费", "维保", "电费", "每年", "年费", "钱"]:
		if t.contains(k5):
			return "cost"
	for k6 in ["采光", "挡光", "日照", "晒不着", "噪音", "噪声", "嗡嗡", "睡不着"]:
		if t.contains(k6):
			return "light_noise"
	for k7 in ["报告", "测算", "分贝", "标准", "检测", "验收", "规范", "方案"]:
		if t.contains(k7):
			return "report"
	return "general"


# 离线/失败兜底：按当前语境 + 角色专属立场/门牌/关切生成候选句，避开最近群里说过的话与同批重复，绝不跨角色念同一句模板
static func make_offline_replies(gid: String, user_text: String, speaker_ids: Array, actors: Dictionary, ctx_extra: Dictionary = {}) -> Array:
	var out: Array = []
	var unit_codes: Dictionary = ctx_extra.get("unit_codes", {}) as Dictionary
	var recent_texts: Array = ctx_extra.get("recent_texts", []) as Array
	var flags_d: Dictionary = ctx_extra.get("flags", {}) as Dictionary
	var mode_k: String = topic_kind_of(user_text)
	var used_lines: Dictionary = {}
	var used_clauses: Dictionary = {}
	var openers: Array[String] = ["", "哎，", "我说，", "嗐，", "依我看，", "我说句实在话，"]

	var idx_n: int = 0
	for aid_v in speaker_ids:
		var aid_s: String = str(aid_v)
		if not actors.has(aid_s):
			continue
		var a: Dictionary = actors[aid_s] as Dictionary
		var clauses: Array = _offline_clauses(aid_s, a, mode_k, unit_codes, flags_d)
		# 轮换起点 + 遍历所有候选，挑既不重复最近群聊又不撞同批的干净整句
		var rot_start: int = posmod(idx_n * 3 + user_text.length() * 2 + aid_s.hash(), maxi(1, clauses.size()))
		var chosen: String = ""
		for step_i in range(clauses.size()):
			var cl_i: String = str(clauses[(rot_start + step_i) % clauses.size()])
			if used_clauses.has(cl_i):
				continue
			var seen_recent: bool = false
			for rt_v in recent_texts:
				var rt_s: String = str(rt_v)
				if rt_s.contains(cl_i):
					seen_recent = true
					break
			if seen_recent:
				continue
			var op_v: String = openers[posmod(rot_start + step_i + idx_n, openers.size())]
			var cand: String = op_v + cl_i
			if used_lines.has(cand):
				continue
			chosen = cand
			used_clauses[cl_i] = true
			used_lines[cand] = true
			break
		if chosen == "":
			var last_cl: String = str(clauses[rot_start % clauses.size()]) if not clauses.is_empty() else "这事儿我先记下了，回头再细聊。"
			chosen = str(openers[idx_n % openers.size()]) + last_cl
			used_lines[chosen] = true
		out.append({"aid": aid_s, "text": chosen})
		idx_n += 1
		if out.size() >= 3:
			break
	return out


static func _vote_word(aid: String, st_v: float) -> String:
	if aid in ["eg_li"]:
		return "反对"
	if aid in ["eg_zhang", "eg_zhou", "eg_chen"]:
		return "赞成" if st_v > -10.0 else "反对"
	if st_v >= 12.0:
		return "赞成"
	if st_v <= -12.0:
		return "反对"
	return "先不表态"


static func _offline_clauses(aid: String, a: Dictionary, mode_k: String, unit_codes: Dictionary, flags_d: Dictionary) -> Array:
	var st_v: float = float(a.get("stance", 0.0))
	var uc: String = str(unit_codes.get(aid, ""))
	var self_u: String = (uc + " ") if uc != "" else ""
	var vote_w: String = _vote_word(aid, st_v)
	var arr: Array = []
	match mode_k:
		"vote":
			arr = [
				"我 %s投的是%s，主任记票的时候给我记准喽。" % [self_u, vote_w],
				("我这票还是%s，别把到场和赞成给我记混了。" % vote_w) if vote_w != "先不表态" else "我还没拍板呢，记参与可以，别替我填赞成。",
				("该我 %s投%s就投%s，说话算话。" % [self_u, vote_w, vote_w]) if vote_w != "先不表态" else "我得再听两句准信儿再落票，先别催我。",
				"票我先拿稳当，%s。" % ("条件写明白了我再改" if vote_w == "反对" else "该支持我还是支持"),
				("我 %s投过%s了，汇总别把我漏下。" % [self_u, vote_w]) if vote_w != "先不表态" else "我 %s还没投，方案再给我看一眼。" % self_u,
				"投归投，话可得说到前头，别回头拿票数压咱。",
			]
			if aid == "eg_li":
				arr = ["我 101 这票还是反对，采光和损失没落明白我不改。", "101 反对，我人到了票可没投赞成，别记岔了。", "你记你的数，我这儿反对票不变。", "让我改投赞成也行，先把一楼那两条答应落到实处。", "我不怕投票，就怕稀里糊涂让我点头。"] + arr
			elif aid == "eg_zhang":
				arr = ["501 赞成，名字给我写清楚喽，我盼着下楼晒太阳。", "我投赞成，阿婆说话不反悔，就是盼个方便。", "记我 501 赞成，我上楼慢可心里亮堂着呢。"] + arr
			elif aid == "eg_sun":
				arr = ["402 还是反对，维保电费一年多少钱没个数我不签字。", "维保年成本写清楚了，我这票再谈改不改。", "别催我改票，账没算清之前我坚持原票。"] + arr
		"attend":
			arr = [
				"我在呢，我 %s算参与，到归到、赞成归赞成。" % self_u,
				"人到啦，%s这户在群里呢，正式投票再喊我。" % self_u,
				"我 %s参加，还差谁您点名，别漏了就行。" % self_u,
				"举手举手，%s算一个，咱把人数凑齐好办事。" % self_u,
				"我在，参与我参加，票怎么投等会儿看方案再说。",
				"报个到，%s在这呢。主任您接着数。" % self_u,
			]
			if aid == "eg_li":
				arr = ["101 到场，算参与哈，赞成票我可没举。", "我 101 人到了，别把到场给我记成同意。", "参与就参与，话说清楚，101 不缺席。"] + arr
		"doc":
			var ac_ok: bool = bool(flags_d.get("eg_acoustic_done", false))
			arr = [
				"资料里我主要看跟我家有关的数，别写那些虚词儿就行。",
				("隔音采光报告既然出了，把卧室夜里测出来的数贴出来给大家看。" if ac_ok else "报告那块要是镇上正式做了，把结论页直接贴楼下公示栏吧。"),
				"你发的这些数我看到了，我就想知道落到我家门前是哪条。",
				"材料我看了一大半，关键那两条给个结论别让我翻半天。",
				"标准这玩意儿我们也不懂，你就告诉我咱楼合不合、超不超。",
				"写清楚哪条是硬杠杠、哪条咱已经做到，大家心里就踏实。",
			]
			if aid == "eg_li":
				arr = ["你发的数我瞅了，采光那条到底保不保证我家窗前不暗？", "什么标准我不研究，我就问一句：挡了我 101 的光算不算数？", "别整那些名词，告诉我距离挡不挡光就行。"] + arr
			elif aid == "eg_zhao":
				arr = ["几分贝我不懂，我只问卧室夜里能不能不超规定那条线。", "报告里夜间测的数给我划出来，我睡得好不好全看它。"] + arr
		"care":
			arr = [
				"是这个理儿，老人腿脚不方便，咱年轻人多跑两趟应该的。",
				"对呀，别什么事都让老人爬楼来回跑，上门问一句多好。",
				"邻里之间不就图个互相体谅嘛，张奶奶那儿咱照顾周全点。",
				"这话说得暖心，老人舒心了，咱楼上楼下才真和睦。",
				"我看就这么办，不方便出门的人咱把手续送上门。",
				"是啊，做事不能只图快，也得顾着慢的人跟不跟得上。",
			]
			if aid == "eg_zhang":
				arr = ["哎哟，你们还惦记着我这把老骨头，我心里领这份情。", "阿婆不着急，你们忙你们的，别为了我来回跑累了。", "有你们这句话我就知足了，慢点投我不慌。"] + arr
			elif aid == "eg_liu":
				arr = ["说得对，表决图个公道，先该把老人不方便的地方替她想周到。", "上门听意见这个办法好，既不耽误事也不折腾老姐姐。", "都是几十年的老街坊了，谁家不方便伸手帮一把才叫邻里。"] + arr
		"cost":
			arr = [
				"钱得一笔是一笔算清楚，补贴归补贴、分摊归分摊别搅一块儿。",
				"我就问一句：我家头一回掏多少、往后每年掏多少，给我个数。",
				"低层要是能少出点，大家伙儿心里那口气就顺多了。",
				"账写明白我绝对支持，可别到了半路又冒出新的名目来。",
				"补贴没批下来之前，先按没补贴的数算给我看看底儿。",
				"算细账不怕，怕就怕稀里糊涂摊到我头上。",
			]
			if aid == "eg_li":
				arr = ["一楼本来就用不上，费用别打我家主意，这账就清楚一半了。", "我家首装费不想出，可这采光损失谁来认，不能装糊涂。"] + arr
		"light_noise":
			arr = [
				"光别挡着窗、声别吵着人，这两条真能做到比什么都强。",
				"我关心的就两件事：冬天屋里晒不晒得着太阳，晚上关窗吵不吵。",
				"真能按标准把光和声都控住，咱楼的矛盾能少一大半。",
				"别光口头说不吵不挡，真测过数了摆在眼前我才信。",
				"楼上想方便没错，可也得让我们一楼睡得着觉、见得着亮。",
			]
		"report":
			arr = [
				"看报告就得看具体怎么测的、在哪儿测的，光写个合格俩字不够。",
				"数据摆出来最管用，省得咱在这儿你一言我一语地猜。",
				"专业的事交给专业的人测，测完把结论给大伙念一念。",
				"有报告垫底咱说话都硬气，就怕报告来得比工期慢。",
				"图纸和数据我不懂行，我就看最后那个结论过不过关。",
			]
		_:
			arr = [
				"各有各的难处，能把话说开就离解决办法近一步了。",
				"我听明白你的意思了，大家伙儿都是为了自家日子过得顺当。",
				"慢慢商量呗，咱一栋楼住了这么多年，总能找到折中的法子。",
				"这话在理，楼上方便和楼下舒坦都兼顾着才叫办好。",
				"我没什么新花样补充，就盼着说到的事都能落到实处。",
				"先这么往下推吧，有变化咱群里再及时说。",
				"反正我这儿把话放桌上说，不藏着掖着。",
			]
			if st_v > 20.0:
				arr = [
					"我是盼着这事成的，有什么我能搭手的你尽管说。",
					"好事不怕磨，只要方向对咱多跑两趟腿也值得。",
					"楼里老人不方便是实情，能帮上忙的我都乐意。",
					"只要按规矩来、不糊弄人，我这边全力支持。",
					"一步一步来吧，先把眼前这关稳稳当当过去。",
				]
			elif st_v < -20.0:
				arr = [
					"话我听着呢，可我心里的顾虑你还没完全说到点子上。",
					"你们先说着，我这儿有数的账还得再算一遍。",
					"不是我不给面子，换你家是这情况你也得多问两句。",
					"先别急着让我表态，把该讲明白的地方讲明白。",
					"道理我都懂，可落到自家头上总得心里踏实才行。",
				]
	return arr

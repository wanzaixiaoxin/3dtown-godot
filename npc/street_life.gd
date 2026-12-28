# ref: GF6 | 街头生活计划器：按身份（店主/居民/送货员/行客商旅）与时辰生成「有目的的生活任务链」，绑定住所、常去熟店与熟人圈
# 纯逻辑模块：不访问场景节点，输入人物字典与店铺/时辰上下文输出下一步具体任务。
extends RefCounted

const KIND_KEEPER: String = "shopkeeper"
const KIND_RESIDENT: String = "resident"
const KIND_COURIER: String = "courier"
const KIND_TRAVELER: String = "traveler"


# 业态索引（与 Config.SHOP_TYPES 对齐）：酒0 茶1 布2 药3 客栈4 米5 瓷6 书7
# 选择该人物常去的熟店集合（同类人偏好相近业态，但按 seed 固定具体哪几家，形成稳定主顾关系）
static func pick_favorite_shops(role: String, life_kind: String, idx: int, shop_kind_now: String, shops: Array, rng: RandomNumberGenerator, anchor_z: float = -40.0) -> Array[int]:
	var pref: Array[String] = []
	match life_kind:
		KIND_KEEPER:
			pref = ["茶", "酒", "米", "布", "药"]
		KIND_COURIER:
			pref = ["米", "布", "瓷", "药", "酒", "客栈"]
		KIND_TRAVELER:
			pref = ["客栈", "茶", "酒", "米", "书"]
		_:
			pref = ["米", "布", "茶", "药", "酒", "书"]
	# 偏爱 2 家首选业态 + 2 家其它业态，形成稳定生活圈
	var out: Array[int] = []
	var first_p: String = pref[0]
	var sec_p: String = pref[1]
	var third_p: String = pref[2]
	var groups: Array = [[], [], []]
	for i in range(shops.size()):
		var sz: float = float(shops[i]["z"])
		if absf(sz - anchor_z) > 42.0 or sz < -116.0 or sz > 174.0:
			continue
		if role == "shopkeeper" and i == idx:
			continue
		var ch: String = _shop_char_local(shops, i)
		if ch == first_p:
			groups[0].append(i)
		elif ch == sec_p:
			groups[1].append(i)
		elif ch == third_p or (life_kind != KIND_TRAVELER and ch != ""):
			groups[2].append(i)
	for g_it in groups:
		var g: Array = g_it as Array
		g.shuffle()
		for id_v in g:
			if out.size() < 4 and not out.has(int(id_v)):
				out.append(int(id_v))
		if out.size() >= 4:
			break
	# 万一热区店不够，从全部店里补
	for i2 in range(shops.size()):
		if out.size() >= 4:
			break
		if not out.has(i2) and i2 != idx:
			out.append(i2)
	return out


# 计算某店铺前、按人物 id 错开的站位（东/西铺对称偏移），永不返回 (0,0) 兜底点
static func _shop_spot(shops: Array, si: int, hid: int) -> Vector2:
	if si < 0 or si >= shops.size():
		return Vector2(0.0, float(hid % 20) * 3.0)
	var sh: Dictionary = shops[si]
	var cx: float = float(sh.get("customer_x", 6.15))
	var sz: float = float(sh.get("z", 0.0))
	var off: float = float(posmod(hid * 29, 5) - 2) * 0.62
	return Vector2(cx, sz + off)


static func _shop_char_local(shops: Array, idx: int) -> String:
	var names: Array[String] = ["酒", "茶", "布", "药", "客栈", "米", "瓷", "书"]
	var t: int = int(shops[idx].get("type", 0))
	return names[posmod(t, names.size())]


# 选择下一条生活任务：{kind, pos, shop, target_id, dur, prop, bubble}
static func choose_task(h: Dictionary, time_preset: String, shops: Array, humans: Array, rng: RandomNumberGenerator) -> Dictionary:
	var life: Dictionary = h.get("life", {}) as Dictionary
	var kind: String = str(life.get("kind", KIND_RESIDENT))
	var beh: Dictionary = h.get("behavior", {}) as Dictionary
	var soc: float = float(beh.get("social_initiative", 0.5))
	var night: bool = time_preset == "night"

	if kind == KIND_COURIER:
		return _courier_next(h, shops, rng)

	if kind == KIND_TRAVELER:
		return _traveler_next(h, time_preset, shops, humans, rng)

	# 居民与店主：夜晚大幅倾向回家进屋休息（店主收工晚一些）
	if night:
		if kind == KIND_KEEPER and rng.randf() < 0.22:
			return {"kind": "stroll_view", "pos": life.get("home_door", Vector2.ZERO), "shop": -1, "target_id": -1, "dur": 5.0, "prop": "", "bubble": "打烊了，在门口透口气就回"}
		var p_home: float = 0.94 if kind == KIND_RESIDENT else 0.86
		if rng.randf() < p_home:
			return {"kind": "enter_home", "pos": life.get("home_door", Vector2.ZERO), "shop": -1, "target_id": -1, "dur": rng.randf_range(95.0, 170.0), "prop": "", "bubble": "夜深了，回家睡觉"}

	# 店主白天偶尔去隔壁买茶/串门（由 npc.gd 控制同时外出店主数量）
	if kind == KIND_KEEPER:
		var fav0: Array = life.get("fav_shops", []) as Array
		if not fav0.is_empty() and rng.randf() < 0.26:
			var si: int = int(fav0[rng.randi() % fav0.size()])
			var spot: Vector2 = _shop_spot(shops, si, int(h.get("id", 0)))
			return {"kind": "keeper_visit", "pos": spot, "shop": si, "target_id": -1, "dur": rng.randf_range(6.0, 11.0), "prop": "", "bubble": "老邻居，来串个门讨杯茶喝"}
		return {"kind": "keeper_work", "pos": life.get("post_pos", Vector2.ZERO), "shop": int(h.get("shop", -1)), "target_id": -1, "dur": rng.randf_range(14.0, 26.0), "prop": "", "bubble": ""}

	# 普通常住居民的生活任务：按身份权重做「无重叠」累积概率抽样（买货/串门/喝茶/歇脚/回家/散步）
	var w_buy: float = 36.0 * (1.0 + 0.3 * float(beh.get("frugality", 0.45)))
	var w_friend: float = 19.0 * (0.6 + soc)
	var w_tea: float = 14.0
	var w_bench: float = 8.0
	var w_home: float = 5.0
	var w_stroll: float = 18.0
	var tot: float = w_buy + w_friend + w_tea + w_bench + w_home + w_stroll
	var roll: float = rng.randf() * tot
	var gs: Array = life.get("goods_shops", []) as Array
	if gs.is_empty():
		gs = life.get("fav_shops", []) as Array
	if roll < w_buy and not gs.is_empty():
		var home_yb: float = (life.get("home_door", h.get("pos", Vector2.ZERO)) as Vector2).y
		var near_gs: Array = []
		for g_v in gs:
			var gi_b: int = int(g_v)
			if gi_b >= 0 and gi_b < shops.size() and absf(float(shops[gi_b]["z"]) - home_yb) <= 28.0:
				near_gs.append(gi_b)
		if near_gs.is_empty():
			for si_nb in range(shops.size()):
				var ch_nb: String = _shop_char_local(shops, si_nb)
				if ch_nb != "茶" and ch_nb != "酒" and ch_nb != "客栈" and absf(float(shops[si_nb]["z"]) - home_yb) <= 28.0:
					near_gs.append(si_nb)
		if near_gs.is_empty():
			for si_nb2 in range(shops.size()):
				if absf(float(shops[si_nb2]["z"]) - home_yb) <= 45.0:
					near_gs.append(si_nb2)
		var si_b: int = int(near_gs[rng.randi() % near_gs.size()]) if not near_gs.is_empty() else int(gs[rng.randi() % gs.size()])
		return _make_shop_task("buy", si_b, shops, life, rng, h)
	roll -= w_buy
	if roll < w_friend:
		var my_p: Vector2 = h.get("pos", Vector2.ZERO) as Vector2
		var cand_f: Array = []
		for fid_v in (life.get("friends", []) as Array):
			var fid_i: int = int(fid_v)
			for oh in humans:
				var od: Dictionary = oh as Dictionary
				if int(od.get("id", -999)) != fid_i:
					continue
				if not bool(od.get("active", false)) or bool(od.get("indoors", false)):
					continue
				if str(od.get("state", "")) in ["sit", "get_up", "entering", "chat"]:
					continue
				var op: Vector2 = od["pos"] as Vector2
				if op.distance_to(my_p) <= 28.0:
					cand_f.append({"id": fid_i, "pos": op})
				break
		if not cand_f.is_empty():
			var fpick: Dictionary = cand_f[rng.randi() % cand_f.size()]
			return {"kind": "visit_friend", "pos": fpick["pos"], "shop": -1, "target_id": int(fpick["id"]), "dur": rng.randf_range(5.5, 9.0), "prop": "", "bubble": "去找老朋友唠两句"}
	roll -= w_friend
	if roll < w_tea:
		var home_yt: float = (life.get("home_door", h.get("pos", Vector2.ZERO)) as Vector2).y
		var near_t: Array = []
		for ti_c in range(shops.size()):
			var tch: String = _shop_char_local(shops, ti_c)
			if (tch == "茶" or tch == "酒") and absf(float(shops[ti_c]["z"]) - home_yt) <= 32.0:
				near_t.append(ti_c)
		var t_si: int = int(near_t[rng.randi() % near_t.size()]) if not near_t.is_empty() else int(life.get("tea_shop", -1))
		if not near_t.is_empty():
			return _make_shop_task("tea", t_si, shops, life, rng, h)
		if t_si >= 0 and t_si < shops.size():
			return {"kind": "tea", "pos": _shop_spot(shops, t_si, int(h.get("id", 0))), "shop": t_si, "target_id": -1, "dur": rng.randf_range(5.0, 8.0), "prop": "", "bubble": _drink_line_for(shops, t_si, h)}
	roll -= w_tea
	if roll < w_bench:
		return {"kind": "bench_rest", "pos": Vector2.ZERO, "shop": -1, "target_id": -1, "dur": 0.0, "prop": "", "bubble": "坐会儿晒晒太阳"}
	roll -= w_bench
	if roll < w_home:
		return {"kind": "enter_home", "pos": life.get("home_door", Vector2.ZERO), "shop": -1, "target_id": -1, "dur": rng.randf_range(8.0, 14.0), "prop": "", "bubble": "回家拿点东西"}
	# 逛橱窗/沿街看铺面：走到附近一家店前，短暂看看就接着逛（不站街心发愣）
	var my_pos: Vector2 = h.get("pos", Vector2(0.0, 60.0)) as Vector2
	var win_cand: Array = []
	for wi in range(shops.size()):
		var wz: float = float(shops[wi]["z"])
		if absf(wz - my_pos.y) <= 22.0 and wz >= -112.0 and wz <= 172.0:
			win_cand.append(wi)
	if not win_cand.is_empty():
		var wsi: int = int(win_cand[rng.randi() % win_cand.size()])
		var wside: float = float(shops[wsi]["side"])
		var wpos: Vector2 = Vector2(wside * 4.9, float(shops[wsi]["z"]) + rng.randf_range(-2.2, 2.2))
		var win_bubbles: Array[String] = ["", "", "这家的字号挺响亮", "看看有没有新到的货", "这家点心闻着真香"]
		return {"kind": "stroll_view", "pos": wpos, "shop": wsi, "target_id": -1, "dur": rng.randf_range(2.0, 3.4), "prop": "", "bubble": win_bubbles[int(h.get("id", 0)) % win_bubbles.size()]}
	var view_spots: Array[Vector2] = [
		Vector2(rng.randf_range(-3.2, 3.2), clampf(my_pos.y + rng.randf_range(-22.0, 22.0), -108.0, 168.0)),
	]
	return {"kind": "stroll_view", "pos": view_spots[0], "shop": -1, "target_id": -1, "dur": rng.randf_range(2.0, 3.2), "prop": "", "bubble": ""}


static func find_nearby_drink_shop(shops: Array, anchor_z: float, rng: RandomNumberGenerator) -> int:
	var cand: Array[int] = []
	for i in range(shops.size()):
		var ch: String = _shop_char_local(shops, i)
		if ch == "茶" or ch == "酒":
			cand.append(i)
	if cand.is_empty():
		return _find_shop_kind(shops, "客栈", rng)
	# 在饮品店里优先挑离住处 55m 内的
	var near_c: Array[int] = []
	for c in cand:
		if absf(float(shops[c]["z"]) - anchor_z) < 55.0:
			near_c.append(c)
	var pool: Array = near_c if not near_c.is_empty() else cand
	return int(pool[rng.randi() % pool.size()])


static func _drink_line_for(shops: Array, si: int, h: Dictionary) -> String:
	var ch: String = _shop_char_local(shops, si)
	var arr: Array[String] = ["掌柜，来一壶热茶歇歇脚", "老规矩，泡壶好茶", "今儿闲下来喝一盏"]
	if ch == "酒":
		arr = ["温一壶桂花酿暖暖身子", "来半斤米酒解解乏", "掌柜，来壶好酒"]
	elif ch == "客栈":
		arr = ["要一碗热汤面，歇个脚", "打尖喝碗热汤", "掌柜，来碗馄饨"]
	return str(arr[int(h.get("id", 0)) % arr.size()])


static func _make_shop_task(act: String, si: int, shops: Array, life: Dictionary, rng: RandomNumberGenerator, h: Dictionary) -> Dictionary:
	var spot: Vector2 = _shop_spot(shops, si, int(h.get("id", 0)))
	var ch: String = _shop_char_local(shops, si) if si >= 0 and si < shops.size() else "茶"
	var dur: float = rng.randf_range(5.0, 7.5) if act == "buy" else rng.randf_range(6.0, 9.0)
	var lines: Array[String] = []
	match ch:
		"米": lines = ["掌柜，新米给我称二十斤", "这袋米熬粥香不香？", "家里米缸见底了，来一袋"]
		"布": lines = ["这匹布做褂子挺括不？", "看看今季新到的花色", "给我裁二尺这块料子"]
		"药": lines = ["配一副安神的香囊", "换季湿气重，抓点祛湿的", "掌柜，这药怎么煎服？"]
		"茶": lines = ["泡壶好茶，歇歇脚", "老规矩，来一盏热茶", "尝尝新到的明前茶"]
		"酒": lines = ["温一壶桂花酿暖暖身子", "来半斤你家的米酒", "掌柜，添一壶好酒"]
		"客栈": lines = ["歇个脚喝碗热汤", "打尖，要一碗热汤面", "屋里还有干净客房不？"]
		"瓷": lines = ["这只青瓷杯花色真好看", "拿两只碗看看底足", "这窑货色不错"]
		"书": lines = ["有新到的话本游记不？", "借我看两页这本书", "给娃买本启蒙画册"]
		_: lines = ["随便看看", "掌柜生意好啊"]
	var b_txt: String = str(lines[int(h.get("id", 0)) % lines.size()])
	if str(h.get("carry_kind", "")) == "bag" and act == "buy":
		# 已经拎着一袋东西又买了新的，台词体现
		pass
	return {"kind": act, "pos": spot, "shop": si, "target_id": -1, "dur": dur, "prop": "bag" if act == "buy" else "", "bubble": b_txt}


static func _courier_next(h: Dictionary, shops: Array, rng: RandomNumberGenerator) -> Dictionary:
	var life: Dictionary = h.get("life", {}) as Dictionary
	var fav: Array = life.get("fav_shops", []) as Array
	if fav.size() < 2:
		return {"kind": "stroll_view", "pos": Vector2(2.0, -40.0), "shop": -1, "target_id": -1, "dur": 5.0, "prop": "", "bubble": "没活儿干，走两步"}
	var cur_carry: String = str(h.get("carry_kind", ""))
	var pairs: Dictionary = life.get("delivery_pairs", {}) as Dictionary
	if cur_carry == "box":
		# 正扛着货：送到对应的交货店
		var di: int = int(life.get("deliver_target", -1))
		if di < 0 or not fav.has(di):
			di = int(fav[rng.randi() % fav.size()])
		var dspot: Vector2 = _shop_spot(shops, di, int(h.get("id", 0)))
		return {"kind": "deliver_box", "pos": dspot, "shop": di, "target_id": -1, "dur": rng.randf_range(3.0, 5.0), "prop": "", "bubble": "您订的货送到了，给您搁这儿！"}
	# 空手：先去货源店取下一单箱子
	var src: int = int(fav[rng.randi() % fav.size()])
	var src_z: float = float(shops[src]["z"])
	var near_dst: Array[int] = []
	for c_id in fav:
		var ci: int = int(c_id)
		if ci != src and absf(float(shops[ci]["z"]) - src_z) <= 42.0:
			near_dst.append(ci)
	var dst: int = int(near_dst[rng.randi() % near_dst.size()]) if not near_dst.is_empty() else int(fav[(int(fav.find(src)) + 1) % fav.size()])
	life["deliver_target"] = dst
	h["life"] = life
	var sspot: Vector2 = _shop_spot(shops, src, int(h.get("id", 0)))
	return {"kind": "fetch_box", "pos": sspot, "shop": src, "target_id": -1, "dur": rng.randf_range(2.5, 4.0), "prop": "box", "bubble": "来取货喽，这箱给对面铺子送去"}


static func _traveler_next(h: Dictionary, time_preset: String, shops: Array, humans: Array, rng: RandomNumberGenerator) -> Dictionary:
	var life: Dictionary = h.get("life", {}) as Dictionary
	var rounds: int = int(life.get("task_rounds", 0))
	if time_preset == "night" and rounds >= 1:
		# 行旅夜里去客栈投宿，睡一觉再出来继续走
		var inn: int = _find_shop_kind(shops, "客栈", rng)
		if inn >= 0:
			var spot: Vector2 = _shop_spot(shops, inn, int(h.get("id", 0)))
			return {"kind": "enter_shop_inn", "pos": spot, "shop": inn, "target_id": -1, "dur": rng.randf_range(20.0, 32.0), "prop": "", "bubble": "天色晚了，在客栈投宿一晚"}
		return {"kind": "enter_home", "pos": life.get("home_door", Vector2.ZERO), "shop": -1, "target_id": -1, "dur": 22.0, "prop": "", "bubble": "找个地方歇脚过夜"}

	var fav: Array = life.get("fav_shops", []) as Array
	if fav.is_empty():
		return {"kind": "stroll_view", "pos": Vector2(2.0, (h.get("pos", Vector2(0.0, 40.0)) as Vector2).y), "shop": -1, "target_id": -1, "dur": 3.0, "prop": "", "bubble": "头回来这条街，到处看看"}
	if rounds >= maxi(3, fav.size()):
		# 买齐一轮后不跑出城门消失：轮换常去铺顺序，接着在这条街上逛下一批
		fav.append(fav.pop_front())
		life["task_rounds"] = 0
		h["life"] = life
		rounds = 0
	var si: int = int(fav[rounds % fav.size()])
	var ch: String = _shop_char_local(shops, si)
	if rounds == 0 or ch == "茶" or ch == "酒" or ch == "客栈":
		return _make_shop_task("tea", si, shops, life, rng, h)
	return _make_shop_task("buy", si, shops, life, rng, h)


static func _find_shop_kind(shops: Array, want: String, rng: RandomNumberGenerator) -> int:
	var cand: Array[int] = []
	for i in range(shops.size()):
		if _shop_char_local(shops, i) == want:
			cand.append(i)
	if cand.is_empty():
		return -1
	return int(cand[rng.randi() % cand.size()])

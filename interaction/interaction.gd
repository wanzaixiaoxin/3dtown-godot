# ref: GF3, GF6, GF7, GF10 | 人在城市互动：喂锦鲤、长椅歇脚、店铺对话、摸小动物、地标导览与足迹打卡
extends Node3D

const SHOP_FLAVOR: Dictionary = {
	"酒": {"greet": "客官里边请！今儿刚启了一坛桂花酿，满街都是香味儿。", "label": "小酌一壶桂花酿", "reply": "掌柜温了一壶桂花酿，清甜温润。你在窗边小坐片刻，看灯笼街人来人往。", "toast": "小酌了桂花酿，微醺惬意"},
	"茶": {"greet": "欢迎光临，新到的明前龙井刚沏好，坐下来暖暖手吧。", "label": "点一盏龙井热茶", "reply": "茶汤清亮，入口回甘。听着街上的吆喝声，整个人都慢下来了。", "toast": "品了一盏热茶，神清气爽"},
	"布": {"greet": "看看新到的苏杭绸缎，花色都是今季最流行的。", "label": "请掌柜拿两匹料子瞧瞧", "reply": "掌柜铺开云锦和素缎给你比划，顺手赠了一段系腕的红丝线。", "toast": "挑了心仪的布料花色"},
	"药": {"greet": "最近换季湿气重，要不要带只安神香囊回去？", "label": "买一只安神香囊", "reply": "掌柜包好一只绣花香囊，里面有淡淡的艾草与白芷香。", "toast": "随身多了一只安神香囊"},
	"客栈": {"greet": "打尖还是住店？灶上正炖着热汤，楼上客房干净敞亮。", "label": "在店里喝碗热汤歇脚", "reply": "一碗热汤下肚，走了半座城的乏意都散了。", "toast": "喝了一碗热汤，体力满满"},
	"米": {"greet": "今年新收的大米，颗粒饱满，熬粥蒸饭都香。", "label": "尝尝店家新蒸的米糕", "reply": "店家切了一块热腾腾的米糕请你尝，松软清甜。", "toast": "尝到了热乎米糕"},
	"瓷": {"greet": "小店瓷器薄如纸、声如磬，轻拿轻放随便看。", "label": "请掌柜拿青瓷杯赏玩", "reply": "掌柜取来一只釉色温润的青瓷杯，对着天光给你看冰裂纹。", "toast": "赏玩了青瓷冰裂纹"},
	"书": {"greet": "架上有新刻的画本和游记，客官随便翻翻。", "label": "坐下翻一会儿小镇游记", "reply": "游记里画着六角亭和灯市，原来你脚下的这条街有这么多老故事。", "toast": "读了几页小镇游记"},
}

const PET_LINES: Array[String] = [
	"小家伙开心地蹭了蹭你的手",
	"小狗欢快地摇了摇尾巴",
	"它眯起眼睛，发出满足的呼噜声",
	"小动物亲昵地凑近了一点",
]

var _player: CharacterBody3D
var _cam: Camera3D
var _society_bridge: Node = null
var _street: Node
var _npcs: Node
var _fish: Node
var audio: Node
var _shops: Array = []
var _benches: Array = []
var _bball: Node = null

var _scan_timer: float = 0.0
var _best: Dictionary = {}
var _feed_cooldown: float = 0.0
var _pet_cooldown: float = 0.0
var _dialog_context: Dictionary = {}
var treat_count: int = 0


func _ready() -> void:
	var main: Node = get_parent()
	_player = main.get_node("Player") as CharacterBody3D
	_cam = _player.get_node("Camera3D") as Camera3D
	_street = main.get_node("PedestrianStreet")
	_npcs = main.get_node("NPCs")
	_fish = main.get_node("Scenery/PondFish")
	var s: Variant = _street.get("shops")
	if s is Array:
		_shops = s
	var b: Variant = _street.get("benches")
	if b is Array:
		_benches = b
	_society_bridge = main.get_node_or_null("SocietyBridge")
	audio = load("res://interaction/ambient_audio.gd").new()
	audio.name = "AmbientAudio"
	add_child(audio)
	audio.setup(_player)

	GameState.dialog_chosen.connect(_on_dialog_chosen)
	GameState.view_changed.connect(func(_m: int) -> void: GameState.set_interact_prompt(""))
	_scan_best()


func _unhandled_input(event: InputEvent) -> void:
	if GameState.inspector_open or GameState.society_modal_open or GameState.shooting_active:
		return
	if not (event is InputEventKey):
		return
	var key: InputEventKey = event as InputEventKey
	if not key.pressed or key.echo:
		return
	if key.keycode == KEY_E:
		if GameState.dialog_active:
			GameState.close_dialog()
			if GameState.view_mode == GameState.ViewMode.FP:
				_recapture_mouse.call_deferred()
			get_viewport().set_input_as_handled()
			return
		if GameState.help_open:
			return
		if GameState.view_mode == GameState.ViewMode.FP:
			try_interact()
			get_viewport().set_input_as_handled()


func _recapture_mouse() -> void:
	if GameState.view_mode == GameState.ViewMode.FP and not GameState.dialog_active and not GameState.help_open:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func _process(delta: float) -> void:
	if GameState.inspector_open or GameState.shooting_active:
		GameState.set_interact_prompt("")
		return
	if _feed_cooldown > 0.0:
		_feed_cooldown -= delta
	if _pet_cooldown > 0.0:
		_pet_cooldown -= delta
	if GameState.view_mode != GameState.ViewMode.FP:
		GameState.set_interact_prompt("")
		return
	_scan_timer -= delta
	if _scan_timer <= 0.0:
		_scan_timer = 0.08
		_scan_best()
	_check_landmark_visit()


# 查询当前最佳可交互目标（供提示与自检调用）
func find_best_interaction() -> Dictionary:
	var pos: Vector3 = _player.global_position
	var best: Dictionary = {"kind": ""}
	var best_score: float = -1.0
	var p2 := Vector2(pos.x, pos.z)

	var d_pond: float = p2.distance_to(Vector2(Config.POND_X, Config.POND_Z))
	if d_pond > Config.POND_R - 0.5 and d_pond < Config.POND_R + 6.0:
		best = {"kind": "pond", "dist": d_pond}
		best_score = 45.0

	for b in _benches:
		var bpos: Vector2 = b["pos"]
		var db: float = p2.distance_to(bpos)
		if db < 3.2:
			var sc: float = 60.0 - db * 5.0
			if sc > best_score:
				best_score = sc
				best = {"kind": "bench", "data": b, "dist": db}

	for s in _shops:
		var cp := Vector2(float(s["customer_x"]), float(s["z"]))
		var ds: float = p2.distance_to(cp)
		if ds < Config.INTERACT_RANGE:
			var sc2: float = 50.0 - ds * 4.0
			if sc2 > best_score:
				best_score = sc2
				best = {"kind": "shop", "data": s, "dist": ds}

	var animals: Node = _npcs.get_node_or_null("RealAnimals")
	if animals != null:
		for c in animals.get_children():
			if not (c is Node3D) or not (c as Node3D).is_visible_in_tree():
				continue
			var n3: Node3D = c as Node3D
			if n3.global_position.y > 3.5:
				continue
			var da: float = p2.distance_to(Vector2(n3.global_position.x, n3.global_position.z))
			if da < 2.8:
				var sc3: float = 55.0 - da * 5.0
				if sc3 > best_score:
					best_score = sc3
					best = {"kind": "pet", "node": n3, "dist": da}

	# 具名街坊深聊候选（桥接器已保证避开所有长椅与店铺顾客点，互不抢交互）
	if _society_bridge == null:
		_society_bridge = get_parent().get_node_or_null("SocietyBridge")
	if _society_bridge != null and _society_bridge.has_method("nearest_actor_interaction"):
		var ns: Dictionary = _society_bridge.call("nearest_actor_interaction", pos, 2.6) as Dictionary
		if not ns.is_empty():
			var ds_n: float = float(ns.get("dist", 1.0))
			var sc_n: float = 85.0 - ds_n * 5.0
			if sc_n > best_score:
				best_score = sc_n
				best = {"kind": "society_actor", "actor_id": str(ns.get("actor_id", "")), "dist": ds_n}

	# 街角篮球场：距场地中心 16.5m 内优先提示上场（周边无长椅/店铺，不抢占既有交互）
	if best_score < 85.0:
		if _bball == null:
			_bball = get_parent().get_node_or_null("BasketballCourt")
		if _bball != null and _bball.has_method("get_court_center_global"):
			var cc: Vector2 = _bball.call("get_court_center_global") as Vector2
			var dc_b: float = p2.distance_to(cc)
			if dc_b < 16.5:
				var sc_b: float = 62.0 - dc_b * 1.5
				if sc_b > best_score:
					best_score = sc_b
					best = {"kind": "basketball", "dist": dc_b}

	# 单元门/住宅院门敲门拜访：只在没有任何优先交互时触发，绝不抢占既有商店/长椅/篮球/具名角色交互
	if best_score < 0.0:
		var rw_node: Node = get_parent().get_node_or_null("ResidenceWorld")
		if rw_node != null and rw_node.has_method("get_nearby_entrance"):
			var ed: Dictionary = rw_node.call("get_nearby_entrance", pos, 2.45) as Dictionary
			if not ed.is_empty():
				var dd: float = float(ed.get("dist", 1.0))
				best_score = 14.0 - dd * 1.2
				best = {"kind": "residence_door", "building_id": str(ed.get("building_id", "")), "label": str(ed.get("label", "住宅")), "dist": dd}
	# 街头普通市民偶遇深聊：仅在长椅/店铺/池塘/动物/具名街坊都不在候选范围时触发，绝不抢占既有交互
	if best_score < 0.0 and _npcs != null and _npcs.has_method("get_nearest_ambient_citizen"):
		var near_c: Dictionary = _npcs.get_nearest_ambient_citizen(pos, 2.1)
		if not near_c.is_empty():
			best_score = 20.0 - float(near_c.get("dist", 1.0))
			best = {"kind": "ambient_citizen", "index": int(near_c.get("index", 0)), "name": str(near_c.get("name", "市民")), "dist": float(near_c.get("dist", 1.0))}
	if best_score < 0.0:
		for lm in Config.MAP_LANDMARKS:
			var lp: Vector2 = lm["pos"]
			var dl: float = p2.distance_to(lp)
			if dl < 22.0 and 10.0 - dl * 0.2 > best_score:
				best_score = 10.0 - dl * 0.2
				best = {"kind": "landmark", "data": lm, "dist": dl}
	return best


func _scan_best() -> void:
	if GameState.society_modal_open:
		GameState.set_interact_prompt("")
		return
	if GameState.sitting:
		GameState.set_interact_prompt("按 E 起身继续逛（或按方向键站起）")
		return
	if GameState.dialog_active:
		GameState.set_interact_prompt("")
		return
	_best = find_best_interaction()
	match str(_best["kind"]):
		"pond":
			if _feed_cooldown > 0.0:
				GameState.set_interact_prompt("锦鲤正在抢食，稍等片刻…")
			else:
				GameState.set_interact_prompt("按 E 撒食喂锦鲤")
		"bench":
			GameState.set_interact_prompt("按 E 在长椅坐下歇歇")
		"shop":
			var s: Dictionary = _best["data"]
			var name: String = str(Config.SHOP_NAMES[int(s["type"]) % Config.SHOP_NAMES.size()])
			GameState.set_interact_prompt("按 E 与「%s」店主聊聊" % name)
		"pet":
			GameState.set_interact_prompt("按 E 轻轻摸摸小动物")
		"landmark":
			GameState.set_interact_prompt("按 E 查看「%s」导览" % str((_best["data"] as Dictionary)["name"]))
		"society_actor":
			var sn: String = str((Society.actors.get(str(_best["actor_id"]), {}) as Dictionary).get("name", "街坊"))
			GameState.set_interact_prompt("按 E 与「%s」深聊（倾听/隐情/承诺）" % sn)
		"residence_door":
			GameState.set_interact_prompt("按 E 敲门拜访 · %s（查看住户与是否在家）" % str(_best.get("label", "住宅")))
		"ambient_citizen":
			GameState.set_interact_prompt("按 E 与市民「%s」聊聊（小传与人生故事）" % str(_best.get("name", "")))
		"basketball":
			GameState.set_interact_prompt("按 E 上场打篮球（左键/空格蓄力投篮 · 1 自由练习 · 2 三分大赛）")
		_:
			GameState.set_interact_prompt("")


func try_interact() -> bool:
	if GameState.society_modal_open:
		return false
	if GameState.view_mode != GameState.ViewMode.FP:
		return false
	if GameState.sitting:
		stand_up_from_bench()
		return true
	if GameState.dialog_active:
		GameState.close_dialog()
		_recapture_mouse.call_deferred()
		return true
	_best = find_best_interaction()
	match str(_best["kind"]):
		"pond":
			return interact_pond()
		"bench":
			return interact_bench()
		"shop":
			return interact_shop()
		"pet":
			return interact_pet()
		"landmark":
			return interact_landmark()
		"society_actor":
			Society.talk_requested.emit(str(_best["actor_id"]))
			return true
		"ambient_citizen":
			Society.ambient_talk_requested.emit(int(_best.get("index", 0)))
			return true
		"basketball":
			return interact_basketball()
		"residence_door":
			var rw_id: String = str(_best.get("building_id", ""))
			if _society_bridge == null:
				_society_bridge = get_parent().get_node_or_null("SocietyBridge")
			var ui_l: Node = _society_bridge.get("ui_layer") if _society_bridge != null else null
			if ui_l != null and ui_l.has_method("open_residence_visit"):
				ui_l.call("open_residence_visit", rw_id)
				return true
			return false
	return false


func interact_basketball() -> bool:
	if _bball == null:
		_bball = get_parent().get_node_or_null("BasketballCourt")
	if _bball == null or not _bball.has_method("enter_minigame"):
		return false
	var ok: bool = bool(_bball.call("enter_minigame"))
	if ok:
		_recapture_mouse.call_deferred()
	return ok


func interact_pond() -> bool:
	if _feed_cooldown > 0.0:
		GameState.request_toast("鱼群还在享用上一把鱼食，稍等片刻")
		return false
	# 从玩家朝池塘中心方向向池内延伸约 3m 作为撒食点
	var p: Vector3 = _player.global_position
	var inward := Vector3(Config.POND_X - p.x, 0.0, Config.POND_Z - p.z).normalized()
	var target: Vector3 = p + inward * 3.2
	if _fish == null or not _fish.has_method("feed_at"):
		return false
	var ok: bool = bool(_fish.feed_at(target))
	if ok:
		_feed_cooldown = 4.5
		if audio != null:
			audio.play_feed_splash()
		GameState.request_toast("撒下一把鱼食，锦鲤正朝这边聚拢…")
	return ok


func interact_bench() -> bool:
	if GameState.sitting or _best.is_empty():
		return false
	var b: Dictionary = _best.get("data", _benches[0] if not _benches.is_empty() else {})
	if b.is_empty():
		return false
	var bpos: Vector2 = b["pos"]
	# 面向街心（与长椅靠背相反方向）
	var yaw: float = float(b.get("yaw", 0.0))
	_player.sit_at(Vector3(bpos.x, 0.9, bpos.y), yaw)
	# 确保玩家朝向街道中心一侧看过去更自然：bench yaw 面向街心（原定义 -side*PI/2）
	GameState.set_interact_prompt("按 E 起身继续逛（或按方向键站起）")
	GameState.request_toast("在长椅上坐下歇脚，看看人来人往")
	return true


func stand_up_from_bench() -> void:
	if _player == null or not GameState.sitting:
		return
	var pos: Vector3 = _player.global_position
	var outward := Vector3(-signf(pos.x) if absf(pos.x) > 0.2 else 0.0, 0.0, 0.0) * 0.8
	_player.stand_up(outward)
	_scan_best()


func interact_shop() -> bool:
	var s: Dictionary = _best.get("data", {})
	if s.is_empty() and not _shops.is_empty():
		# 允许自检或外部直接调用时取最近店铺
		_best = find_best_interaction()
		s = _best.get("data", {})
	if s.is_empty():
		return false
	_open_shop(s)
	return true


func open_shop_by_index(index: int) -> bool:
	if index < 0 or index >= _shops.size():
		return false
	_open_shop(_shops[index])
	return true


func _open_shop(s: Dictionary) -> void:
	var type_idx: int = int(s["type"]) % Config.SHOP_NAMES.size()
	var char_key: String = str(Config.SHOP_TYPES[type_idx])
	var shop_name: String = str(Config.SHOP_NAMES[type_idx])
	var flavor: Dictionary = SHOP_FLAVOR.get(char_key, SHOP_FLAVOR["茶"])
	_dialog_context = {"kind": "shop", "shop": s, "flavor": flavor, "name": shop_name, "keeper_id": _keeper_talk_id_for_shop(s)}
	if audio != null:
		audio.play_interact_chime()
	var shop_opts: Array = [{"id": "shop_treat", "label": str(flavor["label"])}]
	if int(_dialog_context["keeper_id"]) >= 0:
		shop_opts.append({"id": "chat_keeper", "label": "坐下来跟掌柜好好聊聊（微信式私聊）"})
	shop_opts.append({"id": "close", "label": "继续逛街"})
	GameState.open_dialog("「%s」" % shop_name, str(flavor["greet"]), shop_opts)


func _keeper_talk_id_for_shop(s: Dictionary) -> int:
	if _npcs == null or not is_instance_valid(_npcs):
		return -1
	var n_shops_v: Variant = _npcs.get("_shops")
	if not (n_shops_v is Array):
		return -1
	var n_shops: Array = n_shops_v as Array
	var target_si: int = -1
	for i in range(n_shops.size()):
		var os: Dictionary = n_shops[i] as Dictionary
		if is_equal_approx(float(os.get("z", 0.0)), float(s.get("z", -999.0))) and is_equal_approx(float(os.get("customer_x", 0.0)), float(s.get("customer_x", -999.0))):
			target_si = i
			break
	if target_si < 0:
		return -1
	var hs_v: Variant = _npcs.get("_humans")
	if not (hs_v is Array):
		return -1
	for h_it in (hs_v as Array):
		var h: Dictionary = h_it as Dictionary
		if str(h.get("role", "")) == "keeper" and int(h.get("shop", -2)) == target_si:
			return int(h.get("id", -1))
	return -1


func interact_pet() -> bool:
	if _pet_cooldown > 0.0:
		return false
	var node: Node3D = _best.get("node", null) as Node3D
	if node == null:
		return false
	_spawn_heart(node.global_position + Vector3(0.0, 1.6, 0.0))
	_pet_cooldown = 1.2
	if audio != null:
		audio.play_pet_sound()
	GameState.request_toast(PET_LINES[int(Time.get_ticks_msec() / 1000) % PET_LINES.size()])
	return true


func interact_landmark() -> bool:
	var lm: Dictionary = _best.get("data", {})
	if lm.is_empty():
		return false
	_game_open_landmark(lm)
	return true


func _game_open_landmark(lm: Dictionary) -> void:
	if audio != null:
		audio.play_interact_chime()
	GameState.open_dialog(str(lm["name"]), str(lm.get("desc", "小镇地标之一。")), [
		{"id": "goto_pond", "label": "传送到湖畔喂锦鲤"},
		{"id": "close", "label": "继续漫游"},
	])


func _check_landmark_visit() -> void:
	var p2 := Vector2(_player.global_position.x, _player.global_position.z)
	for lm in Config.MAP_LANDMARKS:
		var lp: Vector2 = lm["pos"]
		var sp: Vector3 = lm["spawn"]
		var sp2 := Vector2(sp.x, sp.z)
		if p2.distance_to(lp) < 24.0 or p2.distance_to(sp2) < 12.0:
			if GameState.mark_visited(str(lm["id"])):
				GameState.request_toast("解锁足迹：%s（累计 %d/%d）" % [str(lm["name"]), GameState.visited.size(), Config.MAP_LANDMARKS.size()])
				if audio != null:
					audio.play_interact_chime()


func _on_dialog_chosen(id: String) -> void:
	match id:
		"shop_treat":
			if _dialog_context.get("kind") == "shop":
				treat_count += 1
				var flavor: Dictionary = _dialog_context["flavor"]
				if audio != null:
					audio.play_interact_chime()
				GameState.request_toast(str(flavor["toast"]))
				var after_opts: Array = []
				if int(_dialog_context.get("keeper_id", -1)) >= 0:
					after_opts.append({"id": "chat_keeper", "label": "继续和掌柜聊聊（微信式私聊）"})
				after_opts.append({"id": "close", "label": "谢谢掌柜，继续逛"})
				GameState.open_dialog("「%s」" % str(_dialog_context["name"]), str(flavor["reply"]), after_opts)
		"chat_keeper":
			var kid: int = int(_dialog_context.get("keeper_id", -1))
			if kid >= 0:
				Society.ambient_talk_requested.emit(kid)
		"goto_pond":
			var pond_lm: Dictionary = Config.MAP_LANDMARKS[Config.MAP_LANDMARKS.size() - 1]
			for item in Config.MAP_LANDMARKS:
				if str(item["id"]) == "pond":
					pond_lm = item
			_player.teleport_to(pond_lm["spawn"], pond_lm["look"])
			_recapture_mouse.call_deferred()
		_:
			pass


func _spawn_heart(world_pos: Vector3) -> void:
	var label := Label3D.new()
	label.text = "♥ 开心"
	label.font_size = 48
	label.pixel_size = 0.012
	label.modulate = Color(1.0, 0.45, 0.55, 1.0)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	label.position = world_pos
	add_child(label)
	var tw: Tween = create_tween()
	tw.set_parallel(true)
	tw.tween_property(label, "position:y", world_pos.y + 1.1, 1.4).set_trans(Tween.TRANS_SINE)
	tw.tween_property(label, "modulate:a", 0.0, 1.4)
	tw.chain().tween_callback(label.queue_free)

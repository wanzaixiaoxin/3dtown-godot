# ref: GF6, GF10 | 夜市油烟风波规则处理器：取缔、净化改造、限时公约、室内搬迁与街面摊位联动
extends RefCounted

const Effects = preload("res://society/core/effects.gd")


func handler_id() -> String:
	return "night_market_handler"


func _set_stalls(hub, vis: bool, purifier: bool, crowd: float) -> void:
	hub.set_world_object("night_stalls", {"type": "night_stalls", "visible": vis, "purifier": purifier, "crowd": crowd})


func execute(action_id: String, ctx: Dictionary) -> Dictionary:
	var hub = ctx["hub"]
	match action_id:
		"nm_ban_all":
			_set_stalls(hub, false, false, 0.0)
			hub.apply_flag("nm_resolved", true)
			hub.apply_flag("nm_banned", true)
			hub.apply_flag("nm_zhang_kept_stall", false)
			hub.apply_flag("nm_purified", false)
			Effects.apply_effects(hub, [
				{"type": "metric", "metric": "civic_trust", "value": -4.0},
				{"type": "stance", "actor": "nm_zhou", "value": 70.0},
				{"type": "stress", "actor": "nm_zhou", "value": -32.0},
				{"type": "stance", "actor": "nm_zhang", "value": -85.0},
				{"type": "trust", "actor": "nm_zhang", "value": -35.0},
				{"type": "stress", "actor": "nm_zhang", "value": 45.0},
				{"type": "stance", "actor": "nm_chair", "value": -35.0},
				{"type": "memory", "actor": "nm_zhang", "mtype": "livelihood", "text": "主任一刀切端了她的摊子，当月网贷差点还不上", "val": -18.0, "weight": 4.0},
				{"type": "arc_flag", "actor": "nm_zhang", "key": "epilogue", "value": "摊子被取缔后，张姨去亲戚家餐馆洗了半年碗，网贷差点逾期，见到你只客气地点个头。"},
				{"type": "arc_flag", "actor": "nm_zhang", "key": "epilogue_tone", "value": "cold"},
			])
			hub.log_story("治理抉择", "夜市被一刀切取缔", "巷口第二天就干净了，半夜也安静了。只是傍晚路过时，曾经排队的街角变得空荡荡，张姨把烤炉推上三轮车时手一直在抖。")
			return {"ok": true, "text": "夜市已取缔：街面立竿见影恢复干净安静（周先生如释重负），但张姨失去了生计、网贷告急，夜间街景摊位也已撤走。"}
		"nm_purifier":
			_set_stalls(hub, true, true, 0.88)
			hub.apply_flag("nm_resolved", true)
			hub.apply_flag("nm_purified", true)
			hub.apply_flag("nm_zhang_kept_stall", true)
			hub.apply_flag("nm_banned", false)
			Effects.apply_effects(hub, [
				{"type": "metric", "metric": "civic_trust", "value": 8.0},
				{"type": "stance", "actor": "nm_zhou", "value": 68.0},
				{"type": "stress", "actor": "nm_zhou", "value": -28.0},
				{"type": "stance", "actor": "nm_zhang", "value": 28.0},
				{"type": "trust", "actor": "nm_zhang", "value": 18.0},
				{"type": "stress", "actor": "nm_zhang", "value": -20.0},
				{"type": "stance", "actor": "nm_officer", "value": 25.0},
				{"type": "arc_flag", "actor": "nm_zhang", "key": "epilogue", "value": "装了净化管的摊子干净亮堂，生意比以前还好。张姨把女儿寄来的第一张奖状裱在了摊位最显眼处。"},
				{"type": "arc_flag", "actor": "nm_zhang", "key": "epilogue_positive", "value": true},
				{"type": "arc_flag", "actor": "nm_zhang", "key": "epilogue_tone", "value": "warm"},
			])
			hub.log_story("治理成效", "油烟净化改造工程落成", "银白色的排烟管和净化箱架到了摊位上方，明晚开摊时油烟气味明显淡了。你晚上路过时，张姨正笑着给排队的客人翻串，三楼窗户也终于能打开透气了。")
			return {"ok": true, "text": "净化改造完成：3D 街面上的夜市摊位已加装净化排烟管，张姨生计保住，周先生顾虑解除——烟火气与干净两全。"}
		"nm_time_limit":
			hub.apply_flag("nm_time_law", true)
			hub.apply_flag("nm_zhang_kept_stall", true)
			var purified: bool = bool(hub.flags.get("nm_purified", false))
			_set_stalls(hub, true, purified, 0.55)
			Effects.apply_effects(hub, [
				{"type": "stance", "actor": "nm_zhou", "value": 16.0 if not purified else 10.0},
				{"type": "stance", "actor": "nm_zhang", "value": -10.0},
				{"type": "stance", "actor": "nm_officer", "value": 20.0},
			])
			hub.log_story("治理折中", "夜市限时外摆公约签订", "约定每晚 22:30 收摊并控制说话音量。摊贩觉得少做了晚场生意，住户觉得稍好点但油烟味还在。")
			return {"ok": true, "text": "限时公约落地：摊位密度与热度略降（街面上可见），夜噪稍减；但油烟问题未根治。"}
		"nm_move_indoor":
			_set_stalls(hub, false, false, 0.0)
			hub.apply_flag("nm_resolved", true)
			hub.apply_flag("nm_moved", true)
			Effects.apply_effects(hub, [
				{"type": "stance", "actor": "nm_zhou", "value": 65.0},
				{"type": "stress", "actor": "nm_zhou", "value": -26.0},
				{"type": "stance", "actor": "nm_zhang", "value": -22.0},
				{"type": "stress", "actor": "nm_zhang", "value": 18.0},
				{"type": "stance", "actor": "nm_chair", "value": 10.0},
			])
			hub.log_story("治理抉择", "摊贩迁入室内美食城", "街面一下清净宽敞了，大家不再被烟呛；搬进室内美食城的摊位虽然合规干净，可租金平摊后客流掉了一半。")
			return {"ok": true, "text": "搬迁完成：街外夜市摊位撤除，三楼彻底清净；张姨进了室内摊位但担心客流下滑。"}
	return {"ok": false, "text": "未知夜市政策动作：" + action_id}


func custom_talk_actions(actor_id: String, hub) -> Array:
	if actor_id == "nm_zhou" and not bool(hub.flags.get("nm_zhou_heard", false)):
		return [{"id": "nm_zhou_hear", "label": "陪周先生夜查一次油烟与咳嗽根源（1精力）", "desc": "了解他真正痛苦的原因，而不只是噪音"}]
	if actor_id == "nm_zhang":
		return [{"id": "nm_zhang_book", "label": "帮张姨算一笔净化改造回本账（1精力）", "desc": "用商户听得懂的账目消除她对投入的本能抗拒"}]
	return []


func custom_talk_execute(actor_id: String, action_id: String, hub) -> Dictionary:
	match action_id:
		"nm_zhou_hear":
			hub.apply_flag("nm_zhou_heard", true)
			Effects.apply_effects(hub, [
				{"type": "trust", "actor": "nm_zhou", "value": 20.0, "approach": "warm"},
				{"type": "stress", "actor": "nm_zhou", "value": -12.0},
			])
			var extra: String = ""
			var sec: Dictionary = hub.apply_reveal_secret("nm_zhou", "nm_secret_asthma")
			if not sec.is_empty():
				extra = "他揉着胸口坦白：自己其实是过敏性哮喘，最近半夜咳嗽加重偷偷去看了两次急诊——他要的不是欺负摊贩，只是想呼吸顺畅一点。"
			return {"ok": true, "text": "夜里你在周先生家楼下站了半小时，烟气顺着巷风直往上冒。" + extra}
		"nm_zhang_book":
			Effects.apply_effects(hub, [
				{"type": "trust", "actor": "nm_zhang", "value": 15.0, "approach": "interest"},
				{"type": "stress", "actor": "nm_zhang", "value": -8.0},
			])
			return {"ok": true, "text": "你帮她算了笔账：净化设备一次性有政府补贴大头，每月少被投诉、多留住回头客，半年就能回本。张姨心里的抵触松了不少。"}
	return {"ok": false, "text": "未知夜市互动。"}


func daily_tick(day: int, hub) -> void:
	return


func promise_templates(actor_id: String, hub) -> Array:
	if actor_id == "nm_zhang" and not bool(hub.flags.get("nm_purified", false)) and not bool(hub.flags.get("nm_banned", false)):
		return [{
			"id": "promise_nm_zhang_livelihood",
			"text": "「张姨我跟你保证：在整治油烟的同时，绝不随便端掉你吃饭的这个摊子。」",
			"condition": {"kind": "flag", "key": "nm_zhang_kept_stall", "value": true},
			"fail_condition": {"kind": "flag", "key": "nm_banned", "value": true},
			"due_day": hub.day + 18,
			"public_circle": "街坊商户",
		}]
	return []

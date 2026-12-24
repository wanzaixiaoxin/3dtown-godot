# ref: GF6, GF10 | 布庄与青年职业支持规则处理器：橱窗补贴与技能进修补贴，支撑阿岚人物弧世界联动
extends RefCounted

const Effects = preload("res://society/core/effects.gd")


func handler_id() -> String:
	return "tailor_handler"


func execute(action_id: String, ctx: Dictionary) -> Dictionary:
	var hub = ctx["hub"]
	match action_id:
		"tl_vocational_grant":
			hub.apply_flag("tl_grant_ok", true)
			Effects.apply_effects(hub, [
				{"type": "stress", "actor": "al_lan", "value": -14.0},
				{"type": "trust", "actor": "al_lan", "value": 12.0},
				{"type": "log", "category": "政策落地", "title": "职业技能进修补贴批下来了", "text": "区人社条线的青年技艺传承专项补贴有了着落，设计进修学费的大头有着落了。阿岚听到消息后抱着速写本高兴得说不出话。"},
			])
			return {"ok": true, "text": "进修补贴已落实：阿岚人物弧已具备继续深造的资金条件（注意看「故事信箱」里阿岚的近况选择）。"}
		"tl_shop_support":
			hub.apply_flag("tl_shop_fixed", true)
			hub.apply_flag("tl_dad_softened", true)
			hub.set_world_object("tailor_banner", {"type": "tailor_banner", "visible": true, "reborn": false})
			Effects.apply_effects(hub, [
				{"type": "trust", "actor": "al_father", "value": 18.0, "approach": "interest"},
				{"type": "stress", "actor": "al_father", "value": -15.0},
			])
			return {"ok": true, "text": "布庄橱窗与门楣修缮完成：3D 布庄门脸挂起了崭新的招牌布幔，老林的眉头舒展了些，对店倒下的恐惧小了。"}
	return {"ok": false, "text": "未知布庄政策动作：" + action_id}


func custom_talk_actions(actor_id: String, hub) -> Array:
	if actor_id == "al_lan":
		return [{"id": "tl_peek_sketch", "label": "问她借那本从不离身的速写本看看（1精力）", "desc": "也许能看到她藏在心里的东西"}]
	if actor_id == "al_father":
		return [{"id": "tl_check_books", "label": "帮老林核对一批老订单流水（1精力）", "desc": "老先生嘴硬，账本不会撒谎"}]
	return []


func custom_talk_execute(actor_id: String, action_id: String, hub) -> Dictionary:
	match action_id:
		"tl_peek_sketch":
			Effects.apply_effects(hub, [
				{"type": "trust", "actor": "al_lan", "value": 12.0, "approach": "respect"},
				{"type": "memory", "actor": "al_lan", "mtype": "respect", "text": "主任很认真地翻完了我的设计稿，还说纸样线条画得好", "val": 10.0, "weight": 1.5},
			])
			var sec: Dictionary = hub.apply_reveal_secret("al_lan", "al_dream")
			if not sec.is_empty():
				return {"ok": true, "text": "速写本里全是改良旗袍与盘扣草图，最后一页夹着进修学校的招生简章。她脸涨红了：「……我偷偷报的，别告诉我爸。」"}
			return {"ok": true, "text": "阿岚大大方方把新画的几张纹样拿给你看，眼里有光。"}
		"tl_check_books":
			Effects.apply_effects(hub, [
				{"type": "trust", "actor": "al_father", "value": 16.0, "approach": "respect"},
			])
			var sec: Dictionary = hub.apply_reveal_secret("al_father", "al_shop_debt")
			if not sec.is_empty():
				return {"ok": true, "text": "账本翻开全是红字。老林沉默了很久才开口：「店早就在亏本硬撑了……我不让阿岚走，是怕她走了店倒了，她回来连口热饭都没得吃。」"}
			return {"ok": true, "text": "帮老林理清了两笔糊涂账，老人家嘴上不说，心里记了你的好。"}
	return {"ok": false, "text": "未知布庄互动。"}


func daily_tick(day: int, hub) -> void:
	if bool(hub.flags.get("tl_shop_reborn", false)):
		hub.set_world_object("tailor_banner", {"type": "tailor_banner", "visible": true, "reborn": true})



func npc_line(actor_id: String, hub) -> String:
	match actor_id:
		"al_lan":
			if bool(hub.flags.get("tl_shop_reborn", false)):
				return "（抱着新做的盘扣手拎包跑过来）你看！这个包用的是店里最老的那卷苏杭绸！爸昨天还主动问我下个季度想做什么新样子呢。"
			if bool(hub.actors["al_lan"]["arc_finished"]) and str(hub.actors["al_lan"]["arc_stage"]) == "" and not hub.actors["al_lan"]["arc_flags"].get("path_school", false) and not hub.actors["al_lan"]["arc_flags"].get("supported_dream", false):
				return "店里的活儿我都会做了，主任你放心吧……这样也挺好的，挺好的。"
			if bool(hub.flags.get("talked_al_lan", false)):
				return "速写本我带来了……可我一想到我爸那脾气，腿肚子就有点转筋。你说，我真能去试一次吗？"
			return "欢迎光临！想扯点什么布？……（她手上忙着裁布，目光却悄悄瞟向柜台下压着的一本厚本子）"
		"al_father":
			if bool(hub.flags.get("tl_shop_reborn", false)):
				return "（摸着新做的样包，嘴硬心软）这丫头手是巧，就是以前藏着不说……现在好了，老铺子有她的新花样，也算是后继有人喽！"
			return "老手艺不能丢！我爹当年把这块招牌传给我，我就要守它一辈子。阿岚她懂什么……店里的生意好得很，不用外人操心。"
	return ""

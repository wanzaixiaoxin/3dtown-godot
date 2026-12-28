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



func _tg(hub, arr: Array) -> String:
	if arr.is_empty():
		return ""
	var gv: int = int(hub.get_meta("greet_variant", 0))
	return str(arr[posmod(gv, arr.size())])


func npc_line(actor_id: String, hub) -> String:
	match actor_id:
		"al_lan":
			if bool(hub.flags.get("tl_shop_reborn", false)):
				return _tg(hub, [
					"你看你看！新做的这个包用的是店里最老的那卷苏杭绸，爸昨天还夸好看呢！",
					"最近来问包的年轻姑娘可多了，我爸现在天天追着我画新样子，你说稀奇不？",
				])
			if bool(hub.actors["al_lan"]["arc_finished"]) and str(hub.actors["al_lan"]["arc_stage"]) == "" and not hub.actors["al_lan"]["arc_flags"].get("path_school", false) and not hub.actors["al_lan"]["arc_flags"].get("supported_dream", false):
				return "店里的活儿我都拿得下，爸也挺省心……就、就是有时候不知道还能干啥。挺好的。"
			if bool(hub.flags.get("talked_al_lan", false)):
				return _tg(hub, [
					"速写本我带来了……可我一想到我爸那脾气，腿肚子就有点转筋。你说我真能去试吗？",
					"哎，你来了。我又偷偷画了两张，你帮我瞅瞅，是不是还没老法子好看？",
				])
			return _tg(hub, [
				"你来啦！想扯布还是随便看看？……（手上裁着布，柜台下还压着半本没画完的速写）",
				"先自己看看布啊，花色都在架子上。我就这点零碎活儿，马上裁完这刀。",
			])
		"al_father":
			if bool(hub.flags.get("tl_shop_reborn", false)):
				return _tg(hub, [
					"这丫头手是巧，以前净藏着掖着……现在好了，铺子里有她的新花样，我也省心喽。",
					"别看那包样式新，针脚还是我手把手教的！老底子加新花样，够使。",
				])
			return _tg(hub, [
				"扯布吗？这几卷都是实诚料子，不糊弄人。……阿岚？那丫头又跑后院去了。",
				"铺子传到我手上三十来年了，一针一线糊弄不得。来，慢慢挑。",
				"哟，今天得空过来转转？我这儿生意稳当着呢，不用替我瞎操心。",
			])
	return ""

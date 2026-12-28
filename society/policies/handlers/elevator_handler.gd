# ref: GF6, GF10 | 六号楼加装电梯议题规则处理器：政策申报、隐情机制、3回合议事会谈判、民法典表决与工期推进
extends RefCounted

const Effects = preload("res://society/core/effects.gd")
const RuleEngine = preload("res://society/policies/rule_engine.gd")

const ELEV_KEY: String = "elevator_main"


func handler_id() -> String:
	return "elevator_handler"


func _st(hub) -> Dictionary:
	return hub.scenario_states.get("elevator_6", {}) as Dictionary


# ---------------- 政策行动 ----------------
func execute(action_id: String, ctx: Dictionary) -> Dictionary:
	var hub = ctx["hub"]
	var p: Dictionary = ctx["params"] as Dictionary
	match action_id:
		"eg_start_construction":
			var st0: Dictionary = _st(hub)
			if str(st0.get("stage", "")) != "approved":
				return {"ok": false, "text": "项目尚未通过表决进入报建筹备状态。"}
			st0["stage"] = "construction"
			st0["progress"] = 0.05
			hub.apply_flag("eg_stage_approved", false)
			hub.set_world_object(ELEV_KEY, {"type": "elevator", "stage": "construction", "progress": 0.05})
			return {"ok": true, "text": "施工队正式进场！脚手架与井道已经开始搭起来了，推进天数查看 3D 现场施工变化。"}
		"eg_subsidy_apply":
			hub.apply_flag("eg_subsidy_secured", true)
			# 户均摊派下降：对费用敏感的孙姐与摇摆的小陈明显有利
			Effects.apply_effects(hub, [
				{"type": "stance", "actor": "eg_sun", "value": 30.0, "approach": "interest"},
				{"type": "stance", "actor": "eg_chen", "value": 14.0, "approach": "interest"},
				{"type": "log", "category": "政策落地", "title": "加装电梯补贴申报包完成", "text": "区级 25 万补贴申报材料已报上去，区里初审反馈积极，户均分摊压力下降。"},
			])
			return {"ok": true, "text": "补贴申报完成：孙姐与小陈对摊派费用的顾虑缓解（执行系数已作用于部分立场）。"}
		"eg_acoustic_plan":
			hub.apply_flag("eg_acoustic_done", true)
			Effects.apply_effects(hub, [
				{"type": "stance", "actor": "eg_wang", "value": 26.0, "approach": "rule"},
				{"type": "stance", "actor": "eg_zhao", "value": 12.0, "approach": "rule"},
				{"type": "log", "category": "政策落地", "title": "第三方隔音采光报告出炉", "text": "评估报告证明低层噪音可控，王医生认可方案专业性；赵姨仍想亲自试听才放心。"},
			])
			return {"ok": true, "text": "隔音采光报告完成：王医生转为倾向支持；赵姨只听纸面报告仍半信半疑。"}
		"eg_share_tune":
			hub.apply_flag("eg_share_tuned", true)
			Effects.apply_effects(hub, [
				{"type": "stance", "actor": "eg_chen", "value": 20.0, "approach": "interest"},
				{"type": "stance", "actor": "eg_sun", "value": 12.0, "approach": "interest"},
				{"type": "stance", "actor": "eg_li", "value": 8.0, "approach": "interest"},
			])
			return {"ok": true, "text": "重新优化楼层分摊系数：低层出得更少、中低层压力减轻，几户摇摆家庭态度松动。"}
		"eg_legal_notice":
			hub.apply_flag("eg_legal_posted", true)
			Effects.apply_effects(hub, [
				{"type": "stance", "actor": "eg_liu", "value": 16.0, "approach": "rule"},
				{"type": "stance", "actor": "eg_wang", "value": 10.0, "approach": "rule"},
				{"type": "log", "category": "政策落地", "title": "加梯议事程序公开明白纸", "text": "把民法典表决比例、资金监管与工期验收规则逐条贴到楼下公示栏，讲程序的住户心里有了底。"},
			])
			return {"ok": true, "text": "程序明白纸公示：重程序的住户认为办事有章法。"}
		"eg_hard_push":
			# 未依法表决就行政强推开工：高风险分支
			var st: Dictionary = _st(hub)
			if str(st.get("stage", "proposal")) in ["construction", "installed"]:
				return {"ok": false, "text": "电梯工程已经在推进了，不需要强推。"}
			st["stage"] = "stalled"
			st["progress"] = 0.15
			hub.apply_flag("eg_stage_stalled", true)
			hub.apply_flag("elevator_installed", false)
			hub.set_world_object(ELEV_KEY, {"type": "elevator", "stage": "stalled", "progress": 0.15})
			Effects.apply_effects(hub, [
				{"type": "metric", "metric": "civic_trust", "value": -18.0},
				{"type": "stress", "actor": "eg_zhang", "value": 28.0},
				{"type": "stress", "actor": "eg_li", "value": 32.0},
				{"type": "stance", "actor": "eg_li", "value": -20.0},
				{"type": "memory", "actor": "eg_li", "mtype": "strong_arm", "text": "主任不讲程序强推开工，挖掘机都开到门口了", "val": -15.0, "weight": 4.0},
				{"type": "reputation", "tags": {"iron_will": 18.0, "arrogant": 15.0}},
				{"type": "log", "category": "重大挫折", "title": "未达标强推引发阻工叫停", "text": "李叔躺在了挖掘机前拍下视频发到网上，上级以侵害业主合法权益为由紧急叫停，现场只剩围了半圈的基坑与脚手架！"},
			])
			hub.schedule_echo("eg_stall_fallout", hub.day + 6, "停工基坑后续",
				"停了工的基坑积水长草，楼上楼下都说看着堵心。要重启项目，必须先解决群众诉求并重新组织表决。", [
					{"type": "stress", "actor": "eg_zhang", "value": 12.0},
				])
			return {"ok": true, "text": "强推失败：现场爆发阻工并被上级叫停！六号楼门前变成了停滞的基坑，公信力受损。可在「政策」里重新争取表决合法推进（或由专项处置修复）。"}
		"eg_restart_legal":
			var st2: Dictionary = _st(hub)
			if str(st2.get("stage", "")) != "stalled":
				return {"ok": false, "text": "只有处于停工整改状态的电梯项目需要复工修复。"}
			st2["stage"] = "proposal"
			st2["progress"] = 0.0
			hub.apply_flag("eg_stage_stalled", false)
			hub.set_world_object(ELEV_KEY, {"type": "elevator", "stage": "cleared", "progress": 0.0})
			Effects.apply_effects(hub, [
				{"type": "metric", "metric": "civic_trust", "value": 8.0},
				{"type": "stress", "actor": "eg_li", "value": -18.0},
				{"type": "log", "category": "整改", "title": "清退违规基坑并承诺依法表决", "text": "停工基坑被回填清理，街道公开承诺后续一切按民法典表决程序走，重新赢得了重新谈判的资格。"},
			])
			return {"ok": true, "text": "基坑已回填，项目退回方案阶段，可以重新沟通、召集板凳议事会依法表决。"}
	return {"ok": false, "text": "未知电梯政策动作：" + action_id}


# ---------------- 私聊扩展动作 ----------------
func custom_talk_actions(actor_id: String, hub) -> Array:
	var st: Dictionary = _st(hub)
	if str(st.get("stage", "proposal")) == "installed":
		return []
	match actor_id:
		"eg_zhao":
			return [{"id": "eg_zhao_listen_test", "label": "带赵姨去隔壁已装楼亲耳试听静音电梯（1精力）",
				"desc": "眼见为实，彻底打消她对噪音的担心"}]
		"eg_li":
			return [{"id": "eg_li_house_info", "label": "帮李叔儿子留意一套合适婚房信息并上门探望（1精力）",
				"desc": "以真心换信任，他可能愿意对你敞露真正的心事"}]
		"eg_zhang":
			return [{"id": "eg_zhang_sun", "label": "今天先扶张奶奶下楼到巷口晒一小时太阳（1精力）",
				"desc": "哪怕电梯还没好，也让她今天能晒到太阳"}]
		"eg_zhou":
			return [{"id": "eg_zhou_shed_help", "label": "帮小周协调合规杂物柜并协助自拆申报处理（1精力 + 6000元）",
				"desc": "消除顶楼铁棚违建隐患，免得报建与验收时前功尽弃"}]
		"eg_liu":
			return [{"id": "eg_liu_tea", "label": "陪刘老师聊聊楼上老人难处，请他帮作公道人（1精力）",
				"desc": "老校长重情重理，他的态度会影响一圈老邻居"}]
	return []


func custom_talk_execute(actor_id: String, action_id: String, hub) -> Dictionary:
	match action_id:
		"eg_zhao_listen_test":
			hub.apply_flag("eg_zhao_fixed_noise", true)
			var a: Dictionary = hub.actors["eg_zhao"]
			a["open_concern_fixed"] = true
			Effects.apply_effects(hub, [
				{"type": "stance", "actor": "eg_zhao", "value": 58.0, "approach": "warm"},
				{"type": "trust", "actor": "eg_zhao", "value": 16.0, "approach": "warm"},
				{"type": "memory", "actor": "eg_zhao", "mtype": "help", "text": "主任亲自陪我去隔壁楼试听电梯，花了一下午", "val": 12.0, "weight": 1.5},
			])
			return {"ok": true, "text": "赵姨在隔壁电梯里站了十分钟，出来时笑了：「原来真没什么声儿！」她的噪音顾虑彻底打消，转为支持加梯。"}
		"eg_li_house_info":
			Effects.apply_effects(hub, [
				{"type": "trust", "actor": "eg_li", "value": 22.0, "approach": "respect"},
				{"type": "affinity", "actor": "eg_li", "value": 12.0},
				{"type": "stress", "actor": "eg_li", "value": -10.0},
			])
			var extra: String = ""
			if float((hub.actors["eg_li"] as Dictionary)["trust"]) >= 40.0:
				var sec: Dictionary = hub.apply_reveal_secret("eg_li", "eg_secret_house")
				if not sec.is_empty():
					extra = "\n临走时他犹豫半天压低声音跟你说实话了：「主任，其实我不是光怕吵……我是想趁老太太愿意搬，把她楼上那套旧房便宜盘下来给我儿子结婚。我要是支持装电梯，她住着舒服就不搬了……」"
			return {"ok": true, "text": "你给李叔儿子带了几套性价比不错的新房源资料，又关心了他家近况。" + extra}
		"eg_zhang_sun":
			Effects.apply_effects(hub, [
				{"type": "trust", "actor": "eg_zhang", "value": 18.0, "approach": "warm"},
				{"type": "affinity", "actor": "eg_zhang", "value": 18.0},
				{"type": "stress", "actor": "eg_zhang", "value": -26.0},
				{"type": "stance", "actor": "eg_liu", "value": 8.0, "approach": "warm"},
			])
			return {"ok": true, "text": "你扶着张奶奶慢慢下楼，在巷口梧桐树下坐了一个钟头。她晒着太阳眯着眼笑，周围老邻居都看在眼里（刘老师对你的为人也多了几分认可）。"}
		"eg_zhou_shed_help":
			if hub.gov.budget < 6000.0:
				return {"ok": false, "text": "协调补贴与清运预算不足（需 6000 元）。"}
			hub.gov.spend(6000.0)
			hub.apply_flag("eg_shed_cleared", true)
			hub.apply_flag("eg_shed_known", true)
			Effects.apply_effects(hub, [
				{"type": "trust", "actor": "eg_zhou", "value": 20.0, "approach": "warm"},
				{"type": "stance", "actor": "eg_zhou", "value": 20.0, "approach": "warm"},
				{"type": "stress", "actor": "eg_zhou", "value": -30.0},
			])
			return {"ok": true, "text": "你帮小周对接了楼下物业的合规储物间，又按政策申请了自拆助拆补贴，顶楼铁皮棚顺利拆掉。他心头大石落地，报建验收再无暗雷。"}
		"eg_liu_tea":
			Effects.apply_effects(hub, [
				{"type": "trust", "actor": "eg_liu", "value": 16.0, "approach": "warm"},
				{"type": "stance", "actor": "eg_liu", "value": 30.0, "approach": "warm"},
				{"type": "stance", "actor": "eg_chen", "value": 6.0, "approach": "warm"},
			])
			return {"ok": true, "text": "刘老师端着茶杯听了半天，点点头：「肯为楼上老人跑腿是好事。我明天在院里替你跟大家说道说道。」"}
	return {"ok": false, "text": "未知专属互动。"}


# ---------------- 议事会卡牌（每场 3 轮发言机会，用完即表决） ----------------
func meeting_cards(scenario_id: String, hub) -> Array:
	var has_li_secret: bool = false
	if hub.actors.has("eg_li"):
		for s in ((hub.actors["eg_li"] as Dictionary)["secrets"] as Array):
			if str((s as Dictionary)["id"]) == "eg_secret_house" and bool((s as Dictionary)["revealed"]):
				has_li_secret = true
	var shed_clear: bool = bool(hub.flags.get("eg_shed_cleared", false))
	return [
		{"id": "m_granny_voice", "label": "请张奶奶说说窗边的心愿（情感牌）", "cost": 0.0, "political_cost": 0.0,
			"desc": "重情与摇摆的住户被打动；精打细算者触动较小",
			"approach": "warm", "effects": [
				{"type": "stance", "actors": ["eg_zhang", "eg_liu", "eg_chen"], "value": 20.0, "approach": "warm"},
				{"type": "stance", "actors": ["eg_wang", "eg_zhao"], "value": 12.0, "approach": "warm"},
				{"type": "stance", "actor": "eg_li", "value": 5.0, "approach": "warm"},
			], "log": "张奶奶慢慢说了句「半年没下楼摸过树叶了」，屋里安静了几秒。"},
		{"id": "m_compensation_pkg", "label": "现场公布一楼减免与采光补偿包（15,000元 利益牌）", "cost": 15000.0, "political_cost": 0.0,
			"desc": "直接拿补偿方案消除实际损失顾虑，重利与低层住户反应强烈",
			"approach": "interest", "effects": [
				{"type": "stance", "actor": "eg_li", "value": 30.0, "approach": "interest"},
				{"type": "stance", "actor": "eg_zhao", "value": 20.0, "approach": "interest"},
				{"type": "stance", "actor": "eg_sun", "value": 14.0, "approach": "interest"},
			], "log": "补贴叠加补偿包一摊开，一楼与费用敏感户低头重新算起账来。"},
		{"id": "m_rule_transparency", "label": "亮明表决规则与违建审查边界（法理牌）", "cost": 0.0, "political_cost": 0.0,
			"desc": "重程序者放心；但若小周铁棚未清理，他听到严格审查会心慌退缩",
			"approach": "rule", "effects": (
				[
					{"type": "stance", "actors": ["eg_liu", "eg_wang", "eg_zhao"], "value": 20.0, "approach": "rule"},
					{"type": "stance", "actor": "eg_zhou", "value": -14.0, "approach": "rule"},
					{"type": "log", "category": "议事现场", "title": "严格审查引发小周不安", "text": "讲到报建审查红线时，小周下意识捏紧了杯子——他家的铁皮棚还没处理。"},
				] if not shed_clear else [
					{"type": "stance", "actors": ["eg_liu", "eg_wang", "eg_zhao"], "value": 20.0, "approach": "rule"},
					{"type": "stance", "actor": "eg_zhou", "value": 12.0, "approach": "rule"},
				]
			), "log": ""},
		{"id": "m_private_note_li", "label": "私下给李叔递台阶（凭已洞悉隐情点破）", "cost": 0.0, "political_cost": 1.0,
			"desc": "不当众撕破脸地点到他的真实盘算，给足面子换支持", "locked": not has_li_secret,
			"locked_text": "尚未掌握李叔的真实隐情（可私聊细聊或帮他儿子留意房源）",
			"approach": "respect", "effects": [
				{"type": "stance", "actor": "eg_li", "value": 52.0, "approach": "respect"},
				{"type": "stress", "actor": "eg_li", "value": -15.0},
			], "log": "散会间隙你只递了张纸条写了四个字「房子的事」。李叔看完盯了你一会儿，把纸条收进了兜里。"},
		{"id": "m_iron_pressure", "label": "拍桌子要求顾全大局（铁腕施压）", "cost": 0.0, "political_cost": 1.0,
			"desc": "部分怕事摇摆户会暂时服从，但要面子的人和公道人会强烈反感",
			"approach": "pressure", "effects": [
				{"type": "stance", "actors": ["eg_chen", "eg_sun"], "value": 12.0, "approach": "pressure"},
				{"type": "stance", "actor": "eg_li", "value": -18.0, "approach": "pressure"},
				{"type": "stance", "actors": ["eg_liu", "eg_zhao"], "value": -10.0, "approach": "pressure"},
				{"type": "trust", "actor": "eg_li", "value": -14.0, "approach": "pressure"},
				{"type": "reputation", "tags": {"iron_will": 10.0, "arrogant": 6.0}},
			], "log": "你拍了桌子。小陈和孙姐不敢吭声点了点头，李叔脸涨得通红，刘老师皱起了眉头。"},
	]


func on_meeting_start(scenario_id: String, hub) -> void:
	# 同圈同伴压力微调：把当前他人倾向对摇摆者做个提示，不改硬数值（保证可预判）
	return


func on_vote_result(scenario_id: String, passed: bool, hub) -> Dictionary:
	var st: Dictionary = _st(hub)
	var vote_info: Dictionary = st.get("last_vote", {}) as Dictionary
	if passed:
		# 表决通过仍需正式报建审查：若小周违建未解决，埋下施工中段停工风险（若已清理则顺利推进）
		st["stage"] = "approved"
		st["approved_day"] = hub.day
		hub.apply_flag("eg_stage_approved", true)
		hub.set_world_object(ELEV_KEY, {"type": "elevator", "stage": "approved", "progress": 0.0})
		hub.log_story("表决结果", "六号楼加梯表决依法通过",
			"%s（人数支持 %.0f%%，面积支持 %.0f%%）。接下来进入报建与筹备阶段，可执行「推进开工」。" % [
				str(vote_info.get("reason", "")), float(vote_info.get("yes_people_ratio", 0.0)) * 100.0,
				float(vote_info.get("yes_area_ratio", 0.0)) * 100.0])
		return {"ok": true, "text": "表决通过！报建筹备开启，在政策页点击「正式开工施工」后现场将开始搭建脚手架。", "stage": "approved"}
	else:
		hub.apply_flag("eg_stage_approved", false)
		Effects.apply_effects(hub, [
			{"type": "stress", "actors": ["eg_zhang", "eg_liu"], "value": 10.0},
		])
		hub.log_story("表决结果", "六号楼加梯表决未通过", str(vote_info.get("reason", "未达法定比例")))
		return {"ok": true, "text": "表决未通过：" + str(vote_info.get("reason", "")), "stage": str(st.get("stage", "proposal"))}


func daily_tick(day: int, hub) -> void:
	var st: Dictionary = _st(hub)
	if st.is_empty():
		return
	var stage_s: String = str(st.get("stage", "proposal"))
	if stage_s == "construction":
		# 若未清违建的隐患未引爆且施工到 40% 时触发停工检查
		if not bool(hub.flags.get("eg_shed_cleared", true)) and not bool(st.get("shed_busted", false)) and float(st.get("progress", 0.0)) >= 0.4:
			st["shed_busted"] = true
			st["stage"] = "approved"
			st["progress"] = 0.12
			hub.apply_flag("eg_stage_approved", true)
			hub.apply_flag("eg_stage_approved", true)
			hub.gov.spend(8000.0)
			hub.apply_flag("eg_shed_cleared", true)
			hub.set_world_object(ELEV_KEY, {"type": "elevator", "stage": "approved", "progress": 0.12})
			Effects.apply_effects(hub, [
				{"type": "metric", "metric": "civic_trust", "value": -8.0},
				{"type": "stress", "actors": ["eg_zhang", "eg_zhou"], "value": 20.0},
				{"type": "log", "category": "突发停工", "title": "顶楼铁棚被卫星图斑拍到，报建受阻", "text": "小周家未处理的铁皮储物棚在电梯井道测量复核时暴露为新增违建，审批临时冻结，整改花费 8000 元、工期被打断！张奶奶听到消息急得直叹气。"},
			])
			return
		var res: Dictionary = RuleEngine.daily_construction_step(st, hub.gov.exec_factor())
		hub.set_world_object(ELEV_KEY, {"type": "elevator", "stage": str(st["stage"]), "progress": float(st.get("progress", 0.0))})
		if bool(res.get("completed", false)):
			hub.apply_flag("elevator_installed", true)
			Effects.apply_effects(hub, [
				{"type": "metric", "metric": "civic_trust", "value": 12.0},
				{"type": "trust", "actor": "eg_zhang", "value": 30.0},
				{"type": "affinity", "actor": "eg_zhang", "value": 35.0},
				{"type": "stress", "actor": "eg_zhang", "value": -40.0},
				{"type": "arc_flag", "actor": "eg_zhang", "key": "epilogue", "value": "六号楼的电梯装好后，张奶奶每天都下楼晒太阳，见人就说当年那个没食言的年轻主任。"},
				{"type": "arc_flag", "actor": "eg_zhang", "key": "epilogue_positive", "value": true},
				{"type": "arc_flag", "actor": "eg_li", "key": "epilogue", "value": "李叔后来没盘下那套便宜房，儿子最终在别处买了房。电梯上下方便了，他见面冲你点个头，话不多却不再红脸。"},
			])
			# 张奶奶下楼到院里晒太阳（3D 桥接读取 custom_tags.downstairs = true 自动改变实体位置与行为）
			(hub.actors["eg_zhang"]["custom_tags"] as Dictionary)["downstairs"] = true
			hub.log_story("梦想成真", "六号楼电梯竣工启用",
				"崭新的玻璃幕墙电梯通过了验收。运行第一天，张奶奶主动找到你，手有点抖地拉着你陪她坐了一趟下去——阳光照在院子里，她在树下坐了好久好久。")


func stress_drivers(hub, scenario_id: String) -> Array:
	var st: Dictionary = _st(hub)
	var stage_s: String = str(st.get("stage", "proposal"))
	if stage_s == "stalled":
		return [{"actors": ["eg_zhang"], "per_day": 4.0}]
	if stage_s == "proposal" and hub.day >= 5:
		# 拖得越久，老人越焦虑
		return [{"actors": ["eg_zhang"], "per_day": 2.5}]
	return []


func promise_templates(actor_id: String, hub) -> Array:
	if actor_id == "eg_zhang":
		var st: Dictionary = _st(hub)
		if str(st.get("stage", "proposal")) != "installed":
			return [{
				"id": "promise_zhang_elevator",
				"text": "「张奶奶您放心，我保证在本届内让您坐上六号楼的电梯下楼晒太阳！」",
				"condition": {"kind": "flag", "key": "elevator_installed", "value": true},
				"due_day": hub.day + 24,
				"public_circle": "六号楼业主",
			}]
	return []



func _g(hub, arr: Array) -> String:
	if arr.is_empty():
		return ""
	var gv: int = int(hub.get_meta("greet_variant", 0))
	return str(arr[posmod(gv, arr.size())])


func npc_line(actor_id: String, hub) -> String:
	var st: Dictionary = _st(hub)
	var stage_s: String = str(st.get("stage", "proposal"))
	match actor_id:
		"eg_zhang":
			if stage_s == "installed" or bool(hub.flags.get("elevator_installed", false)):
				return _g(hub, [
					"今儿个我没让人扶，自己按个钮就下楼喽！在梧桐树下坐着吹吹风，真舒坦。",
					"电梯我天天坐，昨儿又下去晒了半天太阳。还是你说话算数。",
				])
			if stage_s == "stalled" or bool(hub.flags.get("eg_stage_stalled", false)):
				return _g(hub, [
					"门口那坑围了好些天了……唉，没事，我不催，就是心里老惦记着。",
					"后来又停工了？哎，你们办事也难。我就是怕我这把老骨头等不起喽。",
				])
			if stage_s == "construction":
				return _g(hub, [
					"外头那架子一天一个样儿，我扒窗户看了好几回。你说啥时候能坐上头一回？",
					"听见楼下叮叮当当我就高兴。工人师傅们歇晌的时候你替我喊他们喝口水。",
				])
			var z_trust: float = float((hub.actors["eg_zhang"] as Dictionary).get("trust", 30.0))
			if z_trust >= 45.0:
				return _g(hub, [
					"哎，是你呀！今儿太阳可好了，快跟我说说外头的新鲜事。",
					"我正剥豆子呢，你来了我就不剥了，陪你聊会儿。",
				])
			return _g(hub, [
				"哎，主任来了。外头风大不大？我这屋里闷了一天了。",
				"我正泡了杯茶慢慢喝呢，你坐，咱俩说说话。",
				"半年没下楼踩踩地气了……你说我这腿，还有机会自己走下去不？",
			])
		"eg_li":
			var li_a: Dictionary = hub.actors.get("eg_li", {}) as Dictionary
			var li_trust: float = float(li_a.get("trust", 18.0))
			var li_stance: float = float(li_a.get("stance", -62.0))
			if bool(hub.flags.get("elevator_installed", false)):
				return _g(hub, [
					"电梯装了也就装了，前两天我上去坐了一回，快是快。往后费用别摊到一楼就行。",
					"装都装了，还能拆了不成？反正我用的少，物业可别说以后也得找我加钱。",
				])
			for s in (li_a.get("secrets", []) as Array):
				if bool((s as Dictionary).get("revealed", false)):
					return _g(hub, [
						"（把你拉到一边，声音压低）上回跟你说的那几句私房话，你没跟外头人学吧？我这人就认个面子。",
						"那事儿你可得替我兜着点。当着满楼人的面，我还得绷着点儿。",
					])
			if li_trust >= 45.0 or li_stance >= 18.0:
				return _g(hub, [
					"哎，来了。说句掏心窝子的，你办事还算实诚，这事儿我也不是死咬着不松口。",
					"正想找你唠两句呢。咱楼的事好商量，只要你别拿我当外人糊弄。",
				])
			if bool(hub.flags.get("eg_share_tuned", false)) and li_trust >= 26.0:
				return _g(hub, [
					"听说分摊那块儿你们调过了？这还像句实话，回头把咋算的说给我听听。",
					"低层少出点儿这个理儿我认。你要早这么办事，咱也不至于呛着来。",
				])
			if bool(hub.flags.get("eg_subsidy_secured", false)) and li_stance > -40.0:
				return _g(hub, [
					"区里那补贴真能下来？那能省不少钱呢，你这趟腿脚没白跑。",
					"补贴要落实了是大好事。我就怕上头雷声大雨点小，最后还得咱自己掏。",
				])
			return _g(hub, [
				"哟，主任。又为电梯的事儿来的吧？先说好，我这人嘴直，你别嫌难听。",
				"来了？坐会儿，我这儿没好茶，凉白开管够。今儿又想说啥？",
				"刚我还跟老赵头下棋呢，一局没下完呢。你是有啥急事找我？",
				"我不是不通情理，可我家窗户前头啥光景，总得让我心里有个数吧。",
			])
		"eg_zhao":
			if bool((hub.actors["eg_zhao"] as Dictionary).get("open_concern_fixed", false)):
				return _g(hub, [
					"隔壁那电梯我去试过了，关上门真听不见啥动静！按这个标准弄，我不拦。",
					"哟，你这耳朵比我灵，挑的那家电梯还真不吵。我这心算是放下一大半了。",
				])
			return _g(hub, [
				"哎，主任。不是我爱较真，我这觉轻得很，一点嗡嗡声就睡不着。",
				"来坐坐？我正纳鞋底呢。那电梯要是夜里老响，我这日子可咋熬。",
			])
		"eg_zhou":
			if bool(hub.flags.get("eg_shed_cleared", false)):
				return _g(hub, [
					"铁棚那事多亏你帮忙，现在报建审查我一点不带怵的，赶紧装！",
					"棚子清干净了，我心里这块石头总算落地。这电梯咱可得支持到底。",
				])
			return _g(hub, [
				"六楼天天爬得我腿肚子转筋，真想快点装上……就是那审查别卡太死就行。",
				"来了？快请坐。你说装电梯这事儿，手续到底麻不麻烦啊？",
			])
		"eg_chen":
			return _g(hub, [
				"主任来了？我正给孩子检查作业呢。加梯那事……要是别让我们掏太多就行。",
				"哟，稀客。你说咱二楼到底划算不划算？我媳妇总问我。",
			])
		"eg_wang":
			return _g(hub, [
				"刚下门诊回来，衣服还没换。采光噪音有专业测算数据吗？咱拿数据说话。",
				"来啦。先说好，我个人支持老人下楼方便，但安全性评估不能省。",
			])
		"eg_liu":
			return _g(hub, [
				"来了，喝茶不？我这儿有今年的新茶。楼上楼下都是几十年的老邻居了。",
				"电梯是好东西，就看你手心手背怎么摆平。别寒了任何一户的心。",
			])
		"eg_sun":
			return _g(hub, [
				"正算账呢。我就想知道，往后每个月电费维保，我家到底要掏多少？",
				"主任你来啦。咱明人不说暗话，钱花在明处我都配合，糊里糊涂可不行。",
			])
	return ""

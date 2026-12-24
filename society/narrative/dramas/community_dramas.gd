# ref: GF6, GF10 | 社区关系冲突涌现模板库：槽位 {A}/{B} 与实时数值槽位 {A_stress}/{B_stance}，无限组合街坊小剧场
extends RefCounted


func drama_templates() -> Array:
	return [
		{
			"id": "dr_noise_square",
			"title": "{A}与{B}的早晚作息摩擦",
			"text": "{A}最近压力一直很大（压力值 {A_stress}），睡眠浅、心里烦，觉得{B}在楼下/巷子里动静太大、不顾及旁人；{B}则觉得自己忙了一天就这点放松时间，凭什么处处让着。两个人见面已经不带笑脸了。",
			"cooldown_days": 11,
			"options": [
				{"id": "mediate_rule", "label": "按社区公约划定活动时段与音量线（1精力，讲规则不偏袒）", "approach": "rule", "ap_cost": 1,
					"ab_relation": 10.0, "effects": [
						{"type": "stress", "actor": "A", "value": -14.0},
						{"type": "stance", "actor": "A", "value": 10.0, "approach": "rule"},
						{"type": "trust", "actor": "B", "value": 6.0, "approach": "rule"},
						{"type": "reputation", "tags": {"rule_loyal": 8.0}},
					],
					"result_text": "你把社区公约摊开给双方逐条对：几点到几点、分贝上限多少写清楚贴出来。两边虽然都觉得少了点自在，但都认可有个公道标准，火气消了大半。"},
				{"id": "side_a", "label": "先紧着被吵得受不了的{A}安抚（协调{B}退让）", "approach": "pressure", "ap_cost": 1,
					"ab_relation": -14.0, "effects": [
						{"type": "stress", "actor": "A", "value": -20.0},
						{"type": "trust", "actor": "A", "value": 12.0},
						{"type": "trust", "actor": "B", "value": -14.0},
						{"type": "stress", "actor": "B", "value": 16.0},
						{"type": "reputation", "tags": {"gentle": 4.0, "iron_will": 5.0}},
					],
					"result_text": "{A}终于睡上了安稳觉，逢人就说主任向着自己；可{B}觉得受了委屈偏心眼，见你面也不主动打招呼了。"},
				{"id": "compromise", "label": "约两人喝杯茶各让一步：调时间换空间，送个小耳塞和一副耳机", "approach": "warm", "ap_cost": 1,
					"ab_relation": 22.0, "effects": [
						{"type": "stress", "actor": "A", "value": -10.0},
						{"type": "stress", "actor": "B", "value": -6.0},
						{"type": "trust", "actor": "A", "value": 10.0},
						{"type": "trust", "actor": "B", "value": 8.0},
						{"type": "reputation", "tags": {"gentle": 8.0, "pragmatic": 5.0}},
					],
					"result_text": "两人坐在茶馆里起初别别扭扭，喝着热茶你把两边的难处都替对方说了一句好话。临走时{B}说‘那我明天早点收’，{A}摆摆手说‘互相体谅嘛’。"},
			],
		},
		{
			"id": "dr_borrow_face",
			"title": "{A}向{B}借钱引出的面子疙瘩",
			"text": "{A}手头紧开口找{B}周转了一笔钱，约好的日子没还上，{A_stress} 压力大得睡不着觉；{B}自己也不宽裕，又不好撕破脸催，旁敲侧击了几句，{B}现在对{A}颇有微词。",
			"cooldown_days": 14,
			"options": [
				{"id": "bridge_temp", "label": "街道临时周转互助金先垫付过桥（预算 6000 元，约期归还）", "approach": "interest", "ap_cost": 1,
					"ab_relation": 18.0, "cost": 6000.0, "effects": [
						{"type": "stress", "actor": "A", "value": -24.0},
						{"type": "trust", "actor": "A", "value": 18.0},
						{"type": "debt", "actor": "A", "value": 1.5, "reason": "主任帮忙周转渡过了急难关"},
						{"type": "trust", "actor": "B", "value": 10.0},
					],
					"result_text": "你把互助金借款协议摆上桌，把私人欠债变成了有明确日期的规范借款。{A}松了口气，{B}的钱也马上回了账，两人的交情保住了。"},
				{"id": "face_plan", "label": "给双方留足面子，私下定一个分期小计划", "approach": "respect", "ap_cost": 1,
					"ab_relation": 14.0, "effects": [
						{"type": "stress", "actor": "A", "value": -14.0},
						{"type": "trust", "actor": "A", "value": 12.0},
						{"type": "trust", "actor": "B", "value": 9.0},
					],
					"result_text": "你分开跟两人谈，谁也不让对方下不来台，定下了每月小额慢慢还的纸条。钱不多，情分没断。"},
				{"id": "lecture_a", "label": "当众批评{A}借钱不讲信用", "approach": "pressure", "ap_cost": 0,
					"ab_relation": -20.0, "effects": [
						{"type": "stress", "actor": "A", "value": 25.0},
						{"type": "trust", "actor": "A", "value": -25.0},
						{"type": "affinity", "actor": "A", "value": -25.0},
						{"type": "memory", "actor": "A", "mtype": "shame", "text": "主任当着邻居面说我借钱不还，面子全丢尽了", "val": -15.0, "weight": 4.0},
						{"type": "reputation", "tags": {"iron_will": 6.0, "arrogant": 8.0}},
					],
					"result_text": "话是骂痛快了，钱却还是没着落。{A}涨红了脸摔门就走，在街角蹲了一下午，从此见了你绕着走。"},
			],
		},
		{
			"id": "dr_credit_work",
			"title": "{A}觉得功劳被{B}抢走了",
			"text": "前阵子社区里办的一件漂亮事，汇报材料上写的净是{B}的名字，{A}忙前忙后跑断了腿却没人提。{A}近来干活提不起劲（压力 {A_stress}），逢人便说干多干少一个样；{B}嘴上不说，心里也觉得有点对不住。",
			"cooldown_days": 13,
			"options": [
				{"id": "public_credit", "label": "在下一次议事会上当众把{A}做的事一件件说公道", "approach": "respect", "ap_cost": 1,
					"ab_relation": 15.0, "effects": [
						{"type": "stress", "actor": "A", "value": -20.0},
						{"type": "affinity", "actor": "A", "value": 20.0},
						{"type": "trust", "actor": "A", "value": 20.0},
						{"type": "trust", "actor": "B", "value": -4.0},
						{"type": "reputation", "tags": {"integrity": 6.0, "gentle": 6.0}},
					],
					"result_text": "你把{A}跑腿的照片、记录的台账拿给大家看，实事求是讲清了每个人的贡献。{A}坐在下面眼眶红了，腰板挺得笔直。"},
				{"id": "process_rule", "label": "立一条以后分工留痕、署名清晰的规矩，不翻旧账", "approach": "rule", "ap_cost": 1,
					"ab_relation": 8.0, "effects": [
						{"type": "stress", "actor": "A", "value": -10.0},
						{"type": "trust", "actor": "A", "value": 10.0},
						{"type": "reputation", "tags": {"rule_loyal": 8.0}},
					],
					"result_text": "你没有只做个好人哄一个，而是把‘分工记录上墙、功劳谁干谁署名’写进了工作规矩。{A}觉得以后至少有章可循。"},
			],
		},
		{
			"id": "dr_care_shift",
			"title": "{A}与{B}的家庭照护轮班起摩擦",
			"text": "家里老人需要人照看，原本说好轮着来，可{A}总说自己店里走不开（压力已到 {A_stress}），{B}觉得担子全压在自己一个人肩上，这两天说话阴阳怪气的，街坊都能听出不对味。",
			"cooldown_days": 14,
			"options": [
				{"id": "day_care", "label": "对接街道日间照料点名额，白天送照料点晚上接回（1精力+补贴）", "approach": "warm", "ap_cost": 1, "cost": 4500.0,
					"ab_relation": 20.0, "effects": [
						{"type": "stress", "actor": "A", "value": -22.0},
						{"type": "stress", "actor": "B", "value": -22.0},
						{"type": "trust", "actor": "A", "value": 14.0},
						{"type": "trust", "actor": "B", "value": 14.0},
						{"type": "reputation", "tags": {"gentle": 10.0}},
					],
					"result_text": "街道日间照料中心刚好空出一张床位，白天有专人看护做康复，晚上各自接回。兄弟俩一下子都没了借口，松了一大口气。"},
				{"id": "family_table", "label": "把两人叫到一起吃顿便饭，把轮班表和难处说开", "approach": "warm", "ap_cost": 1,
					"ab_relation": 16.0, "effects": [
						{"type": "stress", "actor": "A", "value": -12.0},
						{"type": "stress", "actor": "B", "value": -12.0},
						{"type": "trust", "actor": "A", "value": 8.0},
						{"type": "trust", "actor": "B", "value": 8.0},
					],
					"result_text": "饭桌上起初都不说话，你提了句老人小时候怎么带他们的往事，两个人都沉默了，最后把轮班日子重新商量妥了。"},
			],
		},
	]

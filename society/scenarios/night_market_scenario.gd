# ref: GF6, GF10 | 情景插件：烟火夜市油烟风波（环境整洁 vs 就业烟火 vs 法规执行）
extends RefCounted


func scenario_spec() -> Dictionary:
	return {
		"id": "night_market",
		"title": "烟火夜市油烟风波",
		"subtitle": "环境整洁、商户就业与居住安宁的三方拉扯",
		"summary": "巷口夜市养活了几家人，也让三楼住户被油烟吵得睡不着。一纸取缔令最省事，可取缔之后这条街还剩多少烟火气？",
		"handler": "night_market_handler",
		"actor_ids": ["nm_zhang", "nm_zhou", "nm_chair", "nm_officer"],
		"anchor_tag": "night_stalls",
		"meeting_title": "夜市外摆与油烟治理协调会",
		"meeting_rounds": 3,
		"vote_rule": {"mode": "simple_majority", "threshold": 0.5},
		"initial_state": {"stage": "dispute", "progress": 0.0},
		"initial_world": {"night_stalls": {"type": "night_stalls", "visible": true, "purifier": false, "crowd": 0.85}},
		"actor_templates": [
			{
				"id": "nm_zhang", "name": "张姨", "role_title": "巷口烧烤夜宵摊主", "circle": "街坊商户",
				"area_share": 1.0, "age": 48,
				"traits": {"dignity": 0.55, "rule_loyalty": 0.45, "profit_focus": 0.72, "warmth": 0.72},
				"bottom_line": "不能断了全家吃饭的活路", "stress": 34.0,
				"stance": 40.0, "public_concern": "全家老小就靠这个摊子吃饭，不让我们摆怎么活？", "affinity": 14.0, "trust": 32.0,
				"desire": {"text": "靠小摊供女儿念完卫校，再攒点养老钱", "tag": "living"},
				"secrets": [{"id": "nm_secret_debt", "text": "上个月为了进新烤炉还借了三万块钱网贷，这个月是还款期限，摊位一停就逾期了", "hint": "算账时总念叨‘本钱’两个字"}],
			},
			{
				"id": "nm_zhou", "name": "周先生", "role_title": "巷口三楼住户 · 程序员", "circle": "楼上住户",
				"area_share": 1.0, "age": 34,
				"traits": {"dignity": 0.62, "rule_loyalty": 0.76, "profit_focus": 0.45, "warmth": 0.45},
				"bottom_line": "不接受和稀泥式踢皮球", "stress": 44.0, "pressure_threshold": 76.0,
				"stance": -45.0, "public_concern": "半夜一点油烟味还在往窗户里钻，第二天根本没法上班", "affinity": -4.0, "trust": 24.0,
				"desire": {"text": "居家办公需要安静，只想睡个没有油烟味的觉", "tag": "health"},
				"secrets": [{"id": "nm_secret_asthma", "text": "他小时候有过敏性哮喘病史，最近夜里咳得厉害偷偷去看了两次急诊，不只是怕吵", "hint": "说话时常清嗓子咳嗽"}],
			},
			{
				"id": "nm_chair", "name": "陈会长", "role_title": "街道餐饮商会会长", "circle": "街坊商户",
				"area_share": 1.0, "age": 52,
				"traits": {"dignity": 0.60, "rule_loyalty": 0.50, "profit_focus": 0.85, "warmth": 0.45},
				"bottom_line": "别动不动一刀切砸商户饭碗", "stress": 25.0,
				"stance": 15.0, "public_concern": "严管可以，但别把客流管没了；最好给个正规名分", "affinity": 8.0, "trust": 25.0,
				"desire": {"text": "保住商户营业额，少受突击检查折腾", "tag": "business"},
				"secrets": [],
			},
			{
				"id": "nm_officer", "name": "小赵", "role_title": "社区网格员", "circle": "基层治理",
				"area_share": 1.0, "age": 25,
				"traits": {"dignity": 0.40, "rule_loyalty": 0.66, "profit_focus": 0.25, "warmth": 0.76},
				"bottom_line": "想好好干，又怕出了事领导担责", "stress": 38.0,
				"stance": 0.0, "public_concern": "两边都找我诉苦，我一个小网格员夹在中间难做人", "affinity": 18.0, "trust": 38.0,
				"desire": {"text": "想把网格工作干好又不伤邻里和气，渴望有个可执行的标准", "tag": "order"},
				"secrets": [],
			},
		],
		"actions": [
			{"id": "nm_ban_all", "scenario_id": "night_market", "handler": "night_market_handler", "label": "一刀切取缔夜市外摆（3000元 行政执行）",
				"desc": "环境当天见效，但摊主生计受创、夜里街道冷清；不可逆改变街面摊位", "cost": 3000.0, "political_cost": 2.0, "ap_cost": 1, "approach": "pressure"},
			{"id": "nm_purifier", "scenario_id": "night_market", "handler": "night_market_handler", "label": "补贴加装油烟净化与排烟管（42000元）",
				"desc": "花大钱换‘既有烟火气又没油烟’：摊位保留并装上净化排烟设备，楼上住户顾虑解除", "cost": 42000.0, "political_cost": 1.0, "ap_cost": 1, "approach": "rule"},
			{"id": "nm_time_limit", "scenario_id": "night_market", "handler": "night_market_handler", "label": "签定时限外摆与降噪公约（6000元）",
				"desc": "22:30 收摊、控制音量；成本较低但缓解有限（未装净化时油烟依旧）", "cost": 6000.0, "political_cost": 1.0, "ap_cost": 1, "approach": "rule"},
			{"id": "nm_move_indoor", "scenario_id": "night_market", "handler": "night_market_handler", "label": "协调迁入商场美食城集中经营（35000元 补贴搬迁）",
				"desc": "室内合规无扰民，但街边烟火气消失、老摊位客流下滑", "cost": 35000.0, "political_cost": 2.0, "ap_cost": 1, "approach": "pragmatic"},
		],
	}

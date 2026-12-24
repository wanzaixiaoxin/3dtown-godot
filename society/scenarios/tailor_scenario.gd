# ref: GF6, GF10 | 情景/人物插件：布庄父女与阿岚梦想线（绑定街面真实布庄位置，配精写人物弧使用）
extends RefCounted


func scenario_spec() -> Dictionary:
	return {
		"id": "tailor_life",
		"title": "布庄父女与旧针线",
		"subtitle": "一家老布庄的生计、面子与年轻人的梦想",
		"summary": "布庄老林死活不让女儿去考服装设计，嘴上说手艺不能丢，心里却藏着另一本账。阿岚枕头底下压着一本画满的速写本。",
		"handler": "tailor_handler",
		"actor_ids": ["al_lan", "al_father"],
		"anchor_tag": "tailor_shop",
		"meeting_title": "老街商户扶持协商会",
		"meeting_rounds": 3,
		"vote_rule": {"mode": "simple_majority", "threshold": 0.5},
		"initial_state": {"stage": "quiet", "progress": 0.0},
		"initial_world": {},
		"actor_templates": [
			{
				"id": "al_lan", "name": "阿岚", "role_title": "老布庄之女 · 23岁", "circle": "老街商户",
				"area_share": 1.0, "age": 23,
				"traits": {"dignity": 0.45, "rule_loyalty": 0.32, "profit_focus": 0.30, "warmth": 0.78},
				"bottom_line": "怕伤爸爸的心", "stress": 32.0, "pressure_threshold": 76.0,
				"stance": 0.0, "public_concern": "店里忙不忙、最近花色好不好卖", "affinity": 18.0, "trust": 30.0,
				"desire": {"text": "想光明正大去考服装设计进修班，让爸爸看见她的作品", "tag": "dream"},
				"secrets": [{"id": "al_dream", "text": "枕头底下压着一整本旗袍改良设计速写稿，并且偷偷报了线上预科测验，就等学费有着落", "hint": "聊到新款服装样式时眼睛会发亮，又赶紧低头"}],
			},
			{
				"id": "al_father", "name": "老林", "role_title": "锦绣布庄掌柜 · 52岁", "circle": "老街商户",
				"area_share": 1.0, "age": 52,
				"traits": {"dignity": 0.76, "rule_loyalty": 0.60, "profit_focus": 0.58, "warmth": 0.60},
				"bottom_line": "老字号招牌不能砸在自己手上", "stress": 40.0, "pressure_threshold": 78.0,
				"stance": 0.0, "public_concern": "老手艺不能丢，店里生意steady得很，不用瞎操心", "affinity": 10.0, "trust": 24.0,
				"desire": {"text": "守住父辈传下来的布庄招牌，把女儿留在身边有个照应", "tag": "legacy"},
				"secrets": [{"id": "al_shop_debt", "text": "布庄被网上成衣冲得厉害，这两年其实一直亏本硬撑，不肯让女儿走是怕店倒了更没退路，也不想让人笑话", "hint": "说到生意好时，手指一直在摩挲旧算盘"}],
			},
		],
		"actions": [
			{"id": "tl_vocational_grant", "scenario_id": "tailor_life", "handler": "tailor_handler", "label": "争取青年职业技能进修补贴（6000元）",
				"desc": "预算 -6000：为辖区青年申请设计进修专项补贴，解决阿岚学费门槛（触发人物弧后续条件）", "cost": 6000.0, "political_cost": 1.0, "ap_cost": 1, "approach": "interest"},
			{"id": "tl_shop_support", "scenario_id": "tailor_life", "handler": "tailor_handler", "label": "布庄橱窗微更新与非遗展示补贴（9000元）",
				"desc": "预算 -9000：帮老店稳住门面形象与订单渠道；让老林卸下‘店倒了怎么办’的后顾之忧", "cost": 9000.0, "political_cost": 1.0, "ap_cost": 1, "approach": "interest"},
		],
	}

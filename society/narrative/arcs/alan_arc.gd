# ref: GF6, GF10 | 精写人物弧插件：阿岚的裁缝铺与梦想（4 幕分支、补贴条件门槛、结局直接改写人物去留与3D店面）
extends RefCounted


func arc_spec() -> Dictionary:
	return {
		"id": "arc_alan_dream",
		"actor_id": "al_lan",
		"title": "阿岚与未拆封的速写本",
		"stages": [
			{
				"id": "s1_confide",
				"title": "巷口的犹豫",
				"intro": "傍晚布庄快打烊时，阿岚追出来叫住你，手里攥着那个边角磨白的速写本，指尖把封面捏得发皱：「主任……有句话我不知道该不该说。我不想一辈子只守着这几匹布。」",
				"trigger": {"kind": "flag", "key": "talked_al_lan", "value": true},
				"options": [
					{"id": "encourage", "label": "认真告诉她：年轻人的路该自己选，我帮你争取条件", "approach": "warm", "ap_cost": 1,
						"effects": [
							{"type": "reveal_secret", "actor": "al_lan", "secret": "al_dream"},
							{"type": "trust", "actor": "al_lan", "value": 20.0},
							{"type": "affinity", "actor": "al_lan", "value": 16.0},
							{"type": "arc_flag", "actor": "al_lan", "key": "supported_dream", "value": true},
							{"type": "log", "category": "人物弧", "title": "她第一次跟人说了实话", "text": "你告诉她人生不该只有一种过法。阿岚眼圈有点红，把速写本塞进怀里跑了回去。"},
						],
						"result_text": "你明确支持她追寻设计梦想，她对你打开了心扉。接下来得面对她父亲那一关。", "next": "s2_father"},
					{"id": "steady", "label": "劝她稳妥些：老手艺也是铁饭碗，别折腾", "approach": "pragmatic", "ap_cost": 0,
						"effects": [
							{"type": "trust", "actor": "al_lan", "value": -6.0},
							{"type": "stress", "actor": "al_lan", "value": 16.0},
						],
						"result_text": "你劝她现实一点。她勉强笑了笑说「也是」，转身回店时肩膀垮了下来，好几天不太想跟你多说心里话。", "next": "s2_steady"},
				],
			},
			{
				"id": "s2_steady",
				"title": "压在箱底的画笔",
				"trigger": {"kind": "day_gte", "value": 4},
				"intro": "几天后在店里碰到阿岚，她正低头锁边，针脚一丝不苟。只有桌上那张画废了的领样草稿，露出她其实一直没放下。现在想要弥补当时的敷衍还来得及吗？",
				"options": [
					{"id": "re_encourage", "label": "改变主意：主动问她还想不想试一次", "approach": "respect", "ap_cost": 1,
						"effects": [
							{"type": "reveal_secret", "actor": "al_lan", "secret": "al_dream"},
							{"type": "trust", "actor": "al_lan", "value": 16.0},
							{"type": "arc_flag", "actor": "al_lan", "key": "supported_dream", "value": true},
						],
						"result_text": "她愣了几秒，重新把那张草稿展平抚好，轻轻点了点头。", "next": "s3_choice"},
					{"id": "let_go", "label": "维持原建议，不再提起", "approach": "pragmatic", "ap_cost": 0,
						"effects": [
							{"type": "arc_flag", "actor": "al_lan", "key": "epilogue", "value": "阿岚最终守着家里的老布庄。针头线脚依旧精细，只是偶尔看到年轻人背着画夹走过，目光会多停留一会儿。"},
							{"type": "arc_flag", "actor": "al_lan", "key": "epilogue_tone", "value": "neutral"},
							{"type": "stress", "actor": "al_lan", "value": 10.0},
						],
						"result_text": "那页草稿后来被收进了抽屉最底层。这条街多了一个本分守店的姑娘，少了一个敢做梦的设计师。", "next": "END"},
				],
			},
			{
				"id": "s2_father",
				"title": "摔在地上的速写本",
				"trigger": {"kind": "day_gte", "value": 3},
				"intro": "出事了：老林在收拾阿岚房间时翻出了速写本和报名表，当场撕了半页摔在地上，父女俩在店里大吵一架。老林红着眼吼：「店都快保不住了，她还要往外面跑！」你赶过去时两人正在冷战。",
				"options": [
					{"id": "help_shop_first", "label": "先帮布庄争取微更新补贴稳住生计，再私下跟老林谈女儿（预算 8000 元）", "approach": "respect", "ap_cost": 1, "cost": 8000.0,
						"effects": [
							{"type": "reveal_secret", "actor": "al_father", "secret": "al_shop_debt"},
							{"type": "trust", "actor": "al_father", "value": 24.0},
							{"type": "stress", "actor": "al_father", "value": -20.0},
							{"type": "flag", "key": "tl_dad_softened", "value": true},
						],
						"result_text": "老林摸着修好的橱窗叹了口气，说出实话：店一直在亏本硬撑，他只是怕店倒了女儿跟着吃苦。心结松了。", "next": "s3_choice"},
					{"id": "hard_rule", "label": "拿政策与道理直接批评老林阻碍青年发展", "approach": "pressure", "ap_cost": 1,
						"effects": [
							{"type": "trust", "actor": "al_father", "value": -22.0},
							{"type": "affinity", "actor": "al_father", "value": -25.0},
							{"type": "stress", "actor": "al_lan", "value": 14.0},
							{"type": "flag", "key": "tl_dad_angry", "value": true},
							{"type": "memory", "actor": "al_father", "mtype": "shame", "text": "主任拿大道理当街教训我这个当爹的，一点面子没给留", "val": -14.0, "weight": 3.0},
						],
						"result_text": "老林最吃软不吃硬，你越拿道理压他他越梗着脖子不肯松口，父女关系反而僵到了冰点。阿岚夹在中间偷偷抹眼泪。", "next": "s3_choice"},
				],
			},
			{
				"id": "s3_choice",
				"title": "一张报名表的距离",
				"trigger": {"kind": "day_gte", "value": 4},
				"intro": "预赛选拔的报名截止只剩几天了。有了梦想和初步的方向，摆在面前的是最现实的问题：学费从哪来、爸爸那一关怎么过。",
				"options": [
					{"id": "apply_formal", "label": "用已批的职业技能补贴报名正规进修班（需已批补贴且父亲态度缓和）", "approach": "warm", "ap_cost": 1,
						"req": {"kind": "all", "items": [{"kind": "flag", "key": "tl_grant_ok", "value": true}, {"kind": "flag", "key": "tl_dad_softened", "value": true}]},
						"req_fail": "需要先在政策里办好「职业技能进修补贴」，并通过微更新补贴（布庄橱窗微更新政策）或协商让老林卸下心防（tl_dad_softened）。也可先执行政策页「布庄橱窗微更新」或直接自费资助。",
						"effects": [
							{"type": "arc_flag", "actor": "al_lan", "key": "path_school", "value": true},
						],
						"result_text": "阿岚揣着补贴批复和报名表走出了布庄，那天她走路的脚步都是轻飘的。几个月后等她的好消息吧。", "next": "s4_result"},
					{"id": "self_fund", "label": "以青年创业关怀基金特批一笔定向助学金（12000 元预算，特事特办）", "approach": "warm", "ap_cost": 1, "cost": 12000.0,
						"effects": [
							{"type": "arc_flag", "actor": "al_lan", "key": "path_school", "value": true},
						],
						"result_text": "你特批了一笔青年创业关怀助学金帮她垫付学费，老林看着盖了红章的正规文件半晌没说话，最后默默把桌上的半碗茶喝了。", "next": "s4_result"},
					{"id": "self_study", "label": "不花财政钱：帮她联系夜校半工半读，自己打工攒学费", "approach": "rule", "ap_cost": 1,
						"effects": [
							{"type": "stress", "actor": "al_lan", "value": 24.0},
							{"type": "trust", "actor": "al_lan", "value": 8.0},
						],
						"result_text": "她白天守店、晚上去夜校画图，常常熬到后半夜。路走通了，只是走得格外辛苦。", "next": "END_NIGHT"},
					{"id": "give_up", "label": "现实一点：留下来帮父亲守住这个家", "approach": "pragmatic", "ap_cost": 0,
						"effects": [
							{"type": "arc_flag", "actor": "al_lan", "key": "epilogue", "value": "阿岚最后放下了画笔，接手了父亲的布庄。店前挂起了新式的灯牌，可她再没在你面前翻开过那本速写本。"},
							{"type": "arc_flag", "actor": "al_lan", "key": "epilogue_tone", "value": "neutral"},
						],
						"result_text": "生活回到原来的轨道。老林很高兴，阿岚也很懂事，只是那双眼睛再没有那天巷口那么亮了。", "next": "END"},
				],
			},
			{
				"id": "s4_result",
				"title": "半年后的一封信（时间回响）",
				"trigger": {"kind": "day_gte", "value": 8},
				"intro": "几个月学习期满，阿岚带着她的结业作品回来了——一组把传统盘扣和布庄老纹样改成现代通勤包的系列设计，还在区里的青年设计展上拿了入围奖。她第一件事就是跑到店里给老林看自己做的包。",
				"options": [
					{"id": "celebrate", "label": "在布庄办一场小小的父女作品展（6000元 街区活动经费）", "approach": "warm", "ap_cost": 1, "cost": 6000.0,
						"effects": [
							{"type": "flag", "key": "tl_shop_reborn", "value": true},
							{"type": "trust", "actor": "al_lan", "value": 25.0},
							{"type": "affinity", "actor": "al_lan", "value": 25.0},
							{"type": "trust", "actor": "al_father", "value": 20.0},
							{"type": "arc_flag", "actor": "al_lan", "key": "epilogue", "value": "布庄二楼改成了阿岚的设计小工坊，老布庄挂上了‘老林布庄·阿岚手作’的新牌子。老顾客来扯布，年轻人来订手作包，父女俩一个算账一个画图，谁也离不开谁。"},
							{"type": "arc_flag", "actor": "al_lan", "key": "epilogue_positive", "value": true},
							{"type": "arc_flag", "actor": "al_lan", "key": "epilogue_tone", "value": "warm"},
						],
						"result_text": "展览那天老街坊挤满了小店。老林嘴上说着‘瞎折腾’，却偷偷把自己最喜欢的一块苏杭绸缎剪下来给女儿做了展品衬里。布庄从此有了新的活法。", "next": "END"},
					{"id": "quiet_return", "label": "简单为她祝贺，看他们自己慢慢磨合", "approach": "warm", "ap_cost": 0,
						"effects": [
							{"type": "flag", "key": "tl_shop_reborn", "value": true},
							{"type": "arc_flag", "actor": "al_lan", "key": "epilogue", "value": "阿岚没有远走高飞，而是留在老布庄里支起了一张绘图桌。老式裁缝机旁边多了一台缝纫机，布庄慢慢有了新样子。"},
							{"type": "arc_flag", "actor": "al_lan", "key": "epilogue_positive", "value": true},
							{"type": "arc_flag", "actor": "al_lan", "key": "epilogue_tone", "value": "warm"},
						],
						"result_text": "老布庄没有消失，只是悄悄多了一张属于年轻人的绘图桌。", "next": "END"},
				],
			},
		],
	}

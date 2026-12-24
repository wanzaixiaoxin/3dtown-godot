# ref: GF6, GF10 | 【第一层】关系网络：社交连带、人情债账本与八卦传播（非独立好感度模型）
extends RefCounted

const ActorStateRef = preload("res://society/characters/actor_state.gd")

var actors: Dictionary = {}

func setup(actors_ref: Dictionary) -> void:
	actors = actors_ref
	# 初始化人际关系向量：relations[other_id] = {affinity, grudge, closeness}
	for id_a in actors.keys():
		var a: Dictionary = actors[id_a]
		var rel: Dictionary = a.get("relations", {}) as Dictionary
		for id_b in actors.keys():
			if id_a == id_b:
				continue
			if not rel.has(id_b):
				rel[id_b] = {"affinity": 0.0, "closeness": 0.2}
		a["relations"] = rel

# 改变 NPC-NPC 关系，并自动按社交圈连带影响旁观者对玩家（或第三方）的印象
func shift_npc_relation(from_id: String, to_id: String, delta_affinity: float, reason: String = "") -> void:
	if not actors.has(from_id) or not actors.has(to_id):
		return
	var a: Dictionary = actors[from_id]
	var rel: Dictionary = a["relations"] as Dictionary
	var r: Dictionary = rel.get(to_id, {"affinity": 0.0, "closeness": 0.2}) as Dictionary
	r["affinity"] = clampf(float(r.get("affinity", 0.0)) + delta_affinity, -100.0, 100.0)
	rel[to_id] = r

# 当玩家对 target 做了 val 正负的行为时，其亲友/同圈人以加权比例感同身受（社交连带）
# 返回受连带影响的 {npc_id: 变化量}，由调用方决定落地
func spillover_to_peers(target_id: String, player_delta: float, exclude_ids: Array = []) -> Dictionary:
	var out: Dictionary = {}
	if not actors.has(target_id):
		return out
	var circle_t: String = str((actors[target_id] as Dictionary)["circle"])
	for id_b in actors.keys():
		if id_b == target_id or exclude_ids.has(id_b):
			continue
		var b: Dictionary = actors[id_b]
		var rel: Dictionary = b["relations"] as Dictionary
		var link: Dictionary = rel.get(target_id, {"affinity": 0.0, "closeness": 0.2}) as Dictionary
		var aff_bt: float = float(link.get("affinity", 0.0))
		var close_b: float = float(link.get("closeness", 0.2))
		if str(b["circle"]) == circle_t:
			close_b = minf(1.0, close_b + 0.25)
		# 正向行为偏重于目标亲友；负向行为（尤其是公开羞辱）会引发旁观者基础同情与反感，亲近者更甚
		var coeff: float = 0.0
		if player_delta >= 0.0:
			coeff = clampf((aff_bt / 60.0) * (0.35 + 0.45 * close_b), -0.3, 0.7)
		else:
			coeff = clampf(0.16 + 0.22 * close_b + aff_bt / 160.0, 0.05, 0.65)
		var delta_b: float = player_delta * coeff
		if absf(delta_b) >= 0.3:
			out[id_b] = snappedf(delta_b, 0.1)
	return out

func record_debt(npc_id: String, amount: float, reason: String, day: int) -> void:
	if not actors.has(npc_id):
		return
	var a: Dictionary = actors[npc_id]
	a["debt_to_player"] = maxf(0.0, float(a["debt_to_player"]) + amount)
	# 人情债是玩家为对方垫付的东西：对方记你一份好，信任同步上升
	a["trust"] = clampf(float(a["trust"]) + amount * 4.0, 0.0, 100.0)
	ActorStateRef.add_memory(a, day, "debt", reason, 6.0, 1.2)

#  gossip：高传播性秘密在不保守秘密的熟人之间按概率扩散（返回本轮新泄露者）
func gossip_step(rng: RandomNumberGenerator, day: int) -> Array[String]:
	var leaked: Array[String] = []
	for id_a in actors.keys():
		var a: Dictionary = actors[id_a]
		var list: Array = a["secrets"] as Array
		for s in list:
			var sd: Dictionary = s as Dictionary
			if bool(sd["revealed"]):
				continue
			# 性格越外向重情、压力越大越容易酒后漏嘴（每日小概率，保证可控）
			var gossip_chance: float = 0.008 + 0.012 * float((a["traits"] as Dictionary)["warmth"]) + float(a["stress"]) * 0.0002
			if rng.randf() < gossip_chance:
				sd["revealed"] = true
				leaked.append("%s 在闲谈中无意漏出了隐情：%s" % [str(a["name"]), str(sd["text"])])
	return leaked

# 议事会同伴压力：同圈子已倾向支持/反对的人会影响摇摆者（返回对该成员的立场微调建议值）
func peer_pressure_hint(npc_id: String) -> Dictionary:
	if not actors.has(npc_id):
		return {"influence": 0.0, "ally_hint": ""}
	var a: Dictionary = actors[npc_id]
	var my_circle: String = str(a["circle"])
	var sum: float = 0.0
	var cnt: int = 0
	var leader_name: String = ""
	var leader_abs: float = 0.0
	for id_b in actors.keys():
		if id_b == npc_id:
			continue
		var b: Dictionary = actors[id_b]
		if str(b["circle"]) != my_circle:
			continue
		var st: float = float(b["stance"])
		sum += st * float(b.get("area_share", 1.0))
		cnt += 1
		if absf(st) > leader_abs:
			leader_abs = absf(st)
			leader_name = str(b["name"])
	var avg: float = sum / maxf(float(cnt), 1.0) if cnt > 0 else 0.0
	return {"influence": avg * 0.15, "ally_hint": leader_name}

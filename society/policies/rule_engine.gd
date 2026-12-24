# ref: GF10 | 【第二层】法定表决与项目工期推进引擎（支持民法典双2/3参与+双3/4同意规则与普通多数决）
extends RefCounted


# stance >= 20 记为赞成，其余（含弃权/反对）计入参与但不算赞成（符合真实表决含义）
static func compute_vote(actors: Dictionary, voter_ids: Array, rule: Dictionary = {}) -> Dictionary:
	var mode: String = str(rule.get("mode", "civil_code"))
	var total_area: float = 0.0
	var part_area: float = 0.0
	var yes_area: float = 0.0
	var total_n: int = 0
	var part_n: int = 0
	var yes_n: int = 0
	for vid in voter_ids:
		var id_s: String = str(vid)
		if not actors.has(id_s):
			continue
		var a: Dictionary = actors[id_s]
		if not bool(a.get("present", true)):
			continue
		var w: float = float(a.get("area_share", 1.0))
		total_area += w
		total_n += 1
		# 参与门槛：未明确抵制的或已被玩家邀请沟通的视为参与；stance <= -85 拒绝出席
		if float(a["stance"]) > -85.0:
			part_area += w
			part_n += 1
			if float(a["stance"]) >= 20.0:
				yes_area += w
				yes_n += 1
	if total_n == 0 or part_n == 0:
		return {"pass": false, "part_people_ratio": 0.0, "part_area_ratio": 0.0,
			"yes_people_ratio": 0.0, "yes_area_ratio": 0.0, "yes_n": 0, "part_n": 0, "total_n": total_n,
			"reason": "参与人数不足，无法形成有效表决"}
	var part_p: float = float(part_n) / float(maxi(total_n, 1))
	var part_a: float = part_area / maxf(total_area, 0.001)
	var yes_p: float = float(yes_n) / float(maxi(part_n, 1))
	var yes_a: float = yes_area / maxf(part_area, 0.001)
	if mode == "simple_majority":
		var th: float = float(rule.get("threshold", 0.5))
		var ok_s: bool = (float(yes_n) / float(maxi(total_n, 1))) >= th
		return {"pass": ok_s, "part_people_ratio": part_p, "part_area_ratio": part_a,
			"yes_people_ratio": float(yes_n) / float(maxi(total_n, 1)), "yes_area_ratio": yes_area / maxf(total_area, 0.001),
			"yes_n": yes_n, "part_n": part_n, "total_n": total_n, "yes_area": yes_area, "part_area": part_area,
			"reason": ("表决通过（赞成占比达到 %.0f%%）" if ok_s else "表决未通过（赞成占比未达 %.0f%%）") % (th * 100.0)}
	# 民法典第278条：双 2/3 参与、双 3/4 同意（加微小容差防浮点除法误差）
	var need_part: float = float(rule.get("part_req", 2.0 / 3.0))
	var need_yes: float = float(rule.get("yes_req", 0.75))
	var p_ok: bool = part_p >= need_part - 0.0005 and part_a >= need_part - 0.0005
	var y_ok: bool = yes_p >= need_yes - 0.0005 and yes_a >= need_yes - 0.0005
	var ok: bool = p_ok and y_ok
	var why: String = ""
	if ok:
		why = "满足双2/3参与、双3/4同意，表决依法通过"
	elif not p_ok:
		why = "参与率未达标（需人数与面积均≥66.7%%）：当前人数 %.1f%%、面积 %.1f%%" % [part_p * 100.0, part_a * 100.0]
	else:
		why = "同意比例未达标（参与者中需人数与面积均≥75%%）：当前人数 %.1f%%、面积 %.1f%%" % [yes_p * 100.0, yes_a * 100.0]
	return {"pass": ok, "part_people_ratio": part_p, "part_area_ratio": part_a,
		"yes_people_ratio": yes_p, "yes_area_ratio": yes_a, "yes_n": yes_n, "part_n": part_n,
		"total_n": total_n, "yes_area": yes_area, "part_area": part_area, "reason": why}


static func daily_construction_step(project: Dictionary, exec_factor: float) -> Dictionary:
	if str(project.get("stage", "")) != "construction":
		return {}
	var base_days: float = maxf(1.0, float(project.get("base_days", 6.0)))
	# 行政效能与清廉共同影响工期：执行系数越低工期越长
	var effective_total: float = base_days / clampf(exec_factor, 0.45, 1.25)
	project["eff_days"] = effective_total
	var prog: float = float(project.get("progress", 0.0)) + 1.0 / effective_total
	project["progress"] = clampf(prog, 0.0, 1.0)
	if float(project["progress"]) >= 1.0:
		project["stage"] = "installed"
		project["progress"] = 1.0
		return {"completed": true, "text": "工程按期建成并通过验收！"}
	return {"completed": false, "text": "工程推进中，当前进度 %d%%（预计总工期 %.1f 天）" % [int(roundf(float(project["progress"]) * 100.0)), effective_total]}

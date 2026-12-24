# ref: GF10 | 【第二层】治理财政与行政执行状态：清廉与效能不是同义词（审计高压无容错激励会导致官僚躺平）
extends RefCounted

var budget: float = 260000.0
var efficiency: float = 68.0
var integrity: float = 76.0
var audit_pressure: float = 12.0
var civic_trust: float = 58.0
var tolerance_shield_days: int = 0


func exec_factor() -> float:
	# 执行折损系数：所有政策实际落地效果乘以它（贪腐或低效能都会让纸面政策打折）
	return clampf(0.30 + 0.0055 * efficiency + 0.0035 * integrity, 0.25, 1.25)


# 政策落地折损说明（UI 提示玩家这笔预算实际能发挥几成作用）
func exec_note() -> String:
	return "执行系数 %.2f（行政效能 %.0f / 清廉 %.0f）" % [exec_factor(), efficiency, integrity]


func spend(cost: float) -> bool:
	if cost <= 0.0:
		return true
	if budget < cost:
		return false
	budget -= cost
	return true


func change_budget(delta_v: float) -> void:
	budget = maxf(0.0, budget + delta_v)


# 廉洁专项整顿：清廉短期上升，但审计压力升高；没有容错保护时随后几天行政效率被拖累
func launch_crackdown() -> String:
	integrity = clampf(integrity + 6.5, 0.0, 100.0)
	audit_pressure = clampf(audit_pressure + 24.0, 0.0, 100.0)
	civic_trust = clampf(civic_trust + 2.5, 0.0, 100.0)
	return "开展一轮专项廉政督察：清廉 +6.5，但审计压力升至 %.0f；若缺少容错担当保护，干部可能因怕出错而放缓审批。" % audit_pressure


func launch_tolerance_incentive(cost: float) -> String:
	if not spend(cost):
		return "预算不足，无法出台容错与担当激励方案。"
	tolerance_shield_days = 24
	efficiency = clampf(efficiency + 8.0, 0.0, 100.0)
	audit_pressure = maxf(0.0, audit_pressure - 10.0)
	return "出台容错纠错清单与担当激励机制：未来 24 天审计压力对行政效能的折损降低 65%，行政效能 +8。"


func daily_tick() -> void:
	audit_pressure = move_toward(audit_pressure, 12.0, 1.6)
	var shield_mul: float = 0.35 if tolerance_shield_days > 0 else 1.0
	if tolerance_shield_days > 0:
		tolerance_shield_days -= 1
	var excess_audit: float = maxf(0.0, audit_pressure - 26.0)
	var target_eff: float = clampf(56.0 + integrity * 0.28 - excess_audit * 0.52 * shield_mul, 15.0, 97.0)
	efficiency += (target_eff - efficiency) * 0.28


func to_dict() -> Dictionary:
	return {
		"budget": budget, "efficiency": efficiency, "integrity": integrity,
		"audit_pressure": audit_pressure, "civic_trust": civic_trust,
		"tolerance_shield_days": tolerance_shield_days,
	}


func from_dict(d: Dictionary) -> void:
	budget = float(d.get("budget", budget))
	efficiency = float(d.get("efficiency", efficiency))
	integrity = float(d.get("integrity", integrity))
	audit_pressure = float(d.get("audit_pressure", audit_pressure))
	civic_trust = float(d.get("civic_trust", civic_trust))
	tolerance_shield_days = int(d.get("tolerance_shield_days", 0))

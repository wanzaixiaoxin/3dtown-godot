# ref: GF10 | 住所世界层：真实路网横街/侧巷预计算、严格贴楼门牌与单元室内坐标、六号楼 3D 六层住宅楼与拜访查询
extends Node3D

const Geo = preload("res://common/geo.gd")
const BuildingRegistry = preload("res://residence/building_registry.gd")

const FLOOR_H: float = 2.95
const ASSIGN_PATH: String = "res://residence/resident_homes.json"

var registry = null
var six_box: AABB = AABB()
var six_out_dir: Vector2 = Vector2(0, 1)
var six_door_pos: Vector2 = Vector2(-20.0, -100.0)
var six_door_in: Vector2 = Vector2(-20.0, -99.0)
var six_elevator_pos: Vector2 = Vector2(-15.0, -102.0)
var six_alley_x: float = -20.0
var _named_day_spot_cache: Dictionary = {}

var _shops: Array = []
var _npc_node: Node = null
var _assign_json: Dictionary = {}
var _label_pool: Array[Label3D] = []
var _six_label: Label3D = null
var _six_board_label: Label3D = null
var _shed_node: MeshInstance3D = null
var _label_timer: float = 0.0
var _font: Font = null

# 预验证街道走廊中心线：横街（沿 x 贯通）与侧巷（沿 z 贯通）
var _hz_lines: Array[float] = []
var _vx_lines: Array[float] = []


func _ready() -> void:
	registry = BuildingRegistry.new()
	_load_assign_json()
	_npc_node = get_parent().get_node_or_null("NPCs")
	var street: Node = get_parent().get_node_or_null("PedestrianStreet")
	if street != null and street.get("shops") is Array:
		_shops = street.get("shops") as Array
	_build_font()
	_precompute_street_corridors()
	_build_all_residences()
	_build_label_pool()
	if _npc_node != null and _npc_node.has_method("apply_residence_overrides"):
		_npc_node.call("apply_residence_overrides", registry)


func _load_assign_json() -> void:
	if not FileAccess.file_exists(ASSIGN_PATH):
		return
	var f: FileAccess = FileAccess.open(ASSIGN_PATH, FileAccess.READ)
	if f != null:
		var v: Variant = JSON.parse_string(f.get_as_text())
		f.close()
		if v is Dictionary:
			_assign_json = v as Dictionary


func _build_font() -> void:
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Microsoft YaHei", "SimHei", "PingFang SC", "Noto Sans CJK SC"])
	sf.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	sf.multichannel_signed_distance_field = true
	sf.msdf_size = 64
	sf.msdf_pixel_range = 8
	_font = sf


func _af(p: Vector2) -> bool:
	if _npc_node != null and _npc_node.has_method("_actor_free"):
		return bool(_npc_node.call("_actor_free", p))
	return Placement.is_free_actor(Placement.box_at(Vector3(p.x, Config.GROUND_Y + 0.9, p.y), Vector3(0.8, 1.8, 0.8)))


func _seg_ok(a: Vector2, b: Vector2) -> bool:
	var d: float = a.distance_to(b)
	var steps: int = maxi(1, int(ceil(d / 0.65)))
	for i in range(steps + 1):
		if not _af(a.lerp(b, float(i) / float(steps))):
			return false
	return true


func _free_spot_near(ideal: Vector2, r: float = 3.0) -> Vector2:
	if _npc_node != null and _npc_node.has_method("_find_free_spot"):
		return _npc_node.call("_find_free_spot", ideal, r) as Vector2
	return ideal if _af(ideal) else Vector2(clampf(ideal.x, -4.0, 4.0), ideal.y)


# 扫描主街向两侧延伸的真实横街（x 贯通），以及侧向纵巷（z 贯通的南北巷）
func _precompute_street_corridors() -> void:
	_hz_lines.clear()
	_vx_lines.clear()
	# 横街：中心线从主街 x=±2.8 贯通到 x=±46 全程可走（且离相邻其他占位有净宽）
	for side in [-1.0, 1.0]:
		var z_runs: Array = []
		var start_z: float = -999.0
		var prev_z: float = -999.0
		for zi in range(-240, 360):
			var z: float = float(zi) * 0.5
			var ok: bool = _seg_ok(Vector2(side * 2.8, z), Vector2(side * 46.0, z))
			if ok:
				if start_z < -900.0:
					start_z = z
				prev_z = z
			else:
				if start_z > -900.0 and prev_z - start_z >= 2.2:
					z_runs.append([start_z, prev_z])
				start_z = -999.0
		if start_z > -900.0 and prev_z - start_z >= 2.2:
			z_runs.append([start_z, prev_z])
		for run in z_runs:
			var mid_z: float = (float(run[0]) + float(run[1])) * 0.5
			if _seg_ok(Vector2(side * 2.8, mid_z), Vector2(side * 46.0, mid_z)):
				if not _hz_lines.has(mid_z):
					_hz_lines.append(mid_z)
	# 侧巷：x 位于 ±11~48 之间、在 z=-95~95 内连续贯通 ≥35m 的纵向巷中心线
	for xi in range(-48, 49):
		var x: float = float(xi)
		if absf(x) < 10.5:
			continue
		var best_len: float = 0.0
		var best_mid: float = 0.0
		var s0: float = -999.0
		var p0: float = -999.0
		for zi2 in range(-200, 200):
			var z2: float = float(zi2)
			if _seg_ok(Vector2(x, z2 - 0.5), Vector2(x, z2 + 0.5)):
				if s0 < -900.0:
					s0 = z2
				p0 = z2
			else:
				if s0 > -900.0 and p0 - s0 > best_len:
					best_len = p0 - s0
					best_mid = (s0 + p0) * 0.5
				s0 = -999.0
		if s0 > -900.0 and p0 - s0 > best_len:
			best_len = p0 - s0
			best_mid = (s0 + p0) * 0.5
		if best_len >= 40.0 and _seg_ok(Vector2(x, best_mid - best_len * 0.4), Vector2(x, best_mid + best_len * 0.4)):
			_vx_lines.append(x)


# 为一栋楼找到一个紧邻墙边（距墙面 ≤2.3m）且有完整「主街→横街→侧巷→门口」可达路径的入户门
# 返回 {} 表示这栋楼周边没有干净可达的门口（绝不把门拉到几十米外）
func _find_entrance_for_box(bx: AABB, prefer_out: Vector2 = Vector2.ZERO) -> Dictionary:
	var dirs: Array = [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]
	if prefer_out.length_squared() > 0.5:
		dirs.erase(prefer_out)
		dirs.push_front(prefer_out.normalized())
	var best_ent: Dictionary = {}
	var best_cost: float = 1e9
	for out_v in dirs:
		var out: Vector2 = (out_v as Vector2).normalized()
		var side_sign: float = -1.0 if (bx.get_center().x + out.x * 5.0) < 0.0 else 1.0
		for off_lat in [0.0, -2.2, 2.2, -3.6, 3.6]:
			var wall_p: Vector2
			if absf(out.x) > 0.5:
				wall_p = Vector2((bx.position.x + bx.size.x) if out.x > 0.0 else bx.position.x, bx.get_center().z + float(off_lat))
			else:
				wall_p = Vector2(bx.get_center().x + float(off_lat), (bx.position.z + bx.size.z) if out.y > 0.0 else bx.position.z)
			var door_p: Vector2 = wall_p + out * 1.5
			var door_in: Vector2 = wall_p + out * 0.3
			if not _af(door_p) or not _af(door_in):
				continue
			# 单横街直达路线：评估长度取最短
			for hz_v in _hz_lines:
				var hz: float = float(hz_v)
				if absf(hz - door_p.y) > 26.0:
					continue
				var p_main := Vector2(side_sign * 2.8, hz)
				var p_lane := Vector2(door_p.x, hz)
				if _seg_ok(p_main, p_lane) and _seg_ok(p_lane, door_p):
					var cost1: float = absf(hz - door_p.y) + p_main.distance_to(p_lane)
					if cost1 < best_cost:
						best_cost = cost1
						best_ent = _pack_ent(wall_p, door_p, door_in, out, [p_main, p_lane])
			# 横街+侧巷路线：同样选最短
			for hz_v2 in _hz_lines:
				var hz2: float = float(hz_v2)
				if absf(hz2 - door_p.y) > 28.0:
					continue
				for vx_v in _vx_lines:
					var vx: float = float(vx_v)
					if absf(door_p.x - vx) > 18.0:
						continue
					var p_main2 := Vector2(side_sign * 2.8, hz2)
					var p_c1 := Vector2(vx, hz2)
					var p_c2 := Vector2(vx, door_p.y)
					var leg_last: float = p_c2.distance_to(door_p)
					if leg_last > 18.0:
						continue
					if _seg_ok(p_main2, p_c1) and _seg_ok(p_c1, p_c2) and _seg_ok(p_c2, door_p):
						var cost2: float = p_main2.distance_to(p_c1) + absf(door_p.y - hz2) + leg_last
						if cost2 < best_cost:
							best_cost = cost2
							best_ent = _pack_ent(wall_p, door_p, door_in, out, [p_main2, p_c1, p_c2])
	return best_ent


func _pack_ent(wall_p: Vector2, door_p: Vector2, door_in: Vector2, out: Vector2, tail_pts: Array) -> Dictionary:
	return {
		"wall_pos": wall_p, "door_pos": door_p, "door_in": door_in, "out_dir": out,
		"enter_yaw": atan2(-out.x, -out.y), "out_yaw": atan2(out.x, out.y), "route_tail": tail_pts.duplicate(),
	}


func _pick_ancient_boxes(count: int, near_pos: Vector2, used_boxes: Array, min_sep: float = 11.0) -> Array:
	var cands: Array = []
	for e in Placement.all_occupied():
		var tag_s: String = str((e as Dictionary).get("tag", ""))
		if not tag_s.begins_with("ancient_"):
			continue
		var bx: AABB = (e as Dictionary)["box"] as AABB
		if absf(bx.position.x) > 60.0 or bx.position.z < -112.0 or bx.position.z > 165.0:
			continue
		var center := Vector2(bx.get_center().x, bx.get_center().z)
		if center.distance_to(near_pos) > 105.0:
			continue
		# 必须存在真实可贴楼可达的入户门才入候选池
		var ent: Dictionary = _find_entrance_for_box(bx, Vector2(-signf(center.x), 0.0) if absf(center.x) > 1.0 else Vector2(1, 0))
		if ent.is_empty():
			continue
		cands.append({"box": bx, "center": center, "d": center.distance_to(near_pos), "ent": ent})
	cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["d"]) < float(b["d"]))
	var out: Array = []
	for c_it in cands:
		if out.size() >= count:
			break
		var c: Vector2 = (c_it as Dictionary)["center"] as Vector2
		var too_close: bool = false
		for prev_b in used_boxes:
			if Vector2((prev_b as AABB).get_center().x, (prev_b as AABB).get_center().z).distance_to(c) < min_sep:
				too_close = true
				break
		if not too_close:
			out.append((c_it as Dictionary)["box"] as AABB)
			used_boxes.append((c_it as Dictionary)["box"] as AABB)
	return out


# 按已验证入口创建楼栋与单元（所有单元门都严格贴该楼墙面，且 indoor_pos 在楼内对应楼层）
func _build_all_residences() -> void:
	var used_boxes: Array = []
	_build_six_house(used_boxes)
	_build_named_other_homes(used_boxes)
	_build_inns_and_citizens(used_boxes)
	_backfill_missing_citizens(used_boxes)


func _build_six_house(used_boxes: Array) -> void:
	# 在真实南北侧巷边上建 6 层 8 户六号楼：立面朝向 ±X 正对侧巷（与桥接电梯井朝向完全兼容），
	# 路径为「主街路点 → 横街交叉口 → 侧巷直行点 → 单元门阶」全段预验证可达。
	var depth_x: float = 10.4
	var width_z: float = 14.0
	var h_total: float = FLOOR_H * 6.0 + 0.6
	var chosen := AABB()
	var best_sc: float = 1e9
	var best_out: Vector2 = Vector2(1, 0)
	var best_route: Array = []
	var best_hz: float = 0.0
	var best_vx: float = -22.0
	for vx_v in _vx_lines:
		var vx: float = float(vx_v)
		# 优先选离主街不太远的侧巷（x 绝对值 12~34），保证回家与步行拜访方便
		if absf(vx) > 36.0:
			continue
		for hz_v in _hz_lines:
			var hz: float = float(hz_v)
			if absf(hz) > 95.0 or absf(hz - 4.0) < 8.0:
				continue
			var sx_main: float = -2.8 if vx < 0.0 else 2.8
			# 横街主街段须可达该侧巷路口
			if not _seg_ok(Vector2(sx_main, hz), Vector2(vx, hz)):
				continue
			for side_rel in [-1.0, 1.0]:
				# 楼在侧巷哪一侧：out 指向侧巷（从立面朝 lane 方向）
				var out_x: float = float(side_rel) # side_rel=1 表示楼在 lane 西边，门朝 +X 开向 lane
				# 楼中心 x = vx - out_x*(depth_x/2 + 3.6)
				var bx_cx: float = vx - out_x * (depth_x * 0.5 + 3.6)
				for z_cand in range(-80, 105, 5):
					var zc: float = float(z_cand)
					if absf(zc - hz) > 36.0:
						continue
					# 侧巷从横街路口 (vx,hz) 沿 x=vx 到 (vx,zc) 必须畅通
					var p_int := Vector2(vx, hz)
					var p_lane_pt := Vector2(vx, zc)
					if not _seg_ok(p_int, p_lane_pt):
						continue
					var trial := AABB(Vector3(bx_cx - depth_x * 0.5, Config.GROUND_Y, zc - width_z * 0.5), Vector3(depth_x, h_total, width_z))
					if not Placement.is_free(trial):
						continue
					# 远离篮球场、池塘等地标交互区，保证单元门口按 E 优先是「敲门拜访」
					var trial_door := Vector2(front_x_of_trial(trial, out_x) + out_x * 1.5, zc)
					if trial_door.distance_to(Vector2(-30.0, 80.0)) < 22.0:
						continue
					var out_v := Vector2(out_x, 0.0)
					var front_x: float = (trial.position.x + trial.size.x) if out_x > 0.0 else trial.position.x
					var door_p := Vector2(front_x + out_x * 1.5, zc)
					if not _af(door_p) or not _seg_ok(door_p, p_lane_pt):
						continue
					# 电梯井在单元门侧旁（沿 z 错开 4.8m，向外贴近楼前 2.0m），自身小占位盒与楼不重叠且 Placement 可放
					var el_p := Vector2(front_x + out_x * 1.9, zc + 4.9)
					var shaft_b := AABB(Vector3(el_p.x - 1.05, Config.GROUND_Y, el_p.y - 1.05), Vector3(2.1, 3.0, 2.1))
					if shaft_b.intersects(trial) or not Placement.is_free(shaft_b) or not _af(el_p):
						continue
					var sc: float = trial.get_center().distance_to(Vector3(-20.0, Config.GROUND_Y, -45.0)) + absf(zc - hz) * 0.35
					if vx > 0.0:
						sc += 3.0
					if sc < best_sc:
						best_sc = sc
						chosen = trial
						best_out = out_v
						best_route = [Vector2(sx_main, hz), p_int, p_lane_pt, door_p]
						best_hz = hz
						best_vx = vx
						six_elevator_pos = el_p
	if chosen.size.x < 1.0:
		var fb_x: float = -22.0
		chosen = AABB(Vector3(fb_x - 5.2, Config.GROUND_Y, -62.0), Vector3(depth_x, h_total, width_z))
		best_out = Vector2(1, 0)

	six_box = chosen
	six_out_dir = best_out
	Placement.register("district_res_six", chosen)
	used_boxes.append(chosen)
	var front_fx: float = (chosen.position.x + chosen.size.x) if best_out.x > 0.0 else chosen.position.x
	var door_final := Vector2(front_fx + best_out.x * 1.5, chosen.get_center().z)
	six_door_pos = door_final
	six_door_in = Vector2(front_fx + best_out.x * 0.3, door_final.y)
	six_alley_x = best_vx
	# 重算精确电梯位与尾段路径末端
	var lat_v := Vector2(0.0, 1.0)
	var el_final := Vector2(front_fx + best_out.x * 1.9, door_final.y + 4.9)
	var shaft_final := AABB(Vector3(el_final.x - 1.05, Config.GROUND_Y, el_final.y - 1.05), Vector3(2.1, 3.0, 2.1))
	if shaft_final.intersects(chosen) or not _af(el_final):
		el_final = Vector2(front_fx + best_out.x * 1.9, door_final.y - 4.9)
	six_elevator_pos = el_final
	var sx_m2: float = -2.8 if door_final.x < 0.0 else 2.8
	var rt: Array = [Vector2(sx_m2, door_final.y), door_final]
	for hz_r in _hz_lines:
		var hzr: float = float(hz_r)
		var pm := Vector2(sx_m2, hzr)
		var px := Vector2(door_final.x, hzr)
		if _seg_ok(pm, px) and _seg_ok(px, door_final):
			rt = [pm, px]
			break
	six_route_tail = rt

	registry.register_building({
		"id": "six", "label": "六号楼", "kind": "apartment", "floors": 6,
		"door_pos": six_door_pos, "door_in": six_door_in, "door_yaw": atan2(-best_out.x, -best_out.y),
		"wall_pos": Vector2(front_fx, door_final.y), "out_dir": best_out, "route_tail": six_route_tail,
	})

	var six_specs: Array = [
		{"uid": "six_101", "code": "101", "floor": 1, "l": -3.2},
		{"uid": "six_102", "code": "102", "floor": 1, "l": 3.2},
		{"uid": "six_201", "code": "201", "floor": 2, "l": 0.0},
		{"uid": "six_301", "code": "301", "floor": 3, "l": 0.0},
		{"uid": "six_401", "code": "401", "floor": 4, "l": -2.4},
		{"uid": "six_402", "code": "402", "floor": 4, "l": 2.4},
		{"uid": "six_501", "code": "501", "floor": 5, "l": 0.0},
		{"uid": "six_601", "code": "601", "floor": 6, "l": 0.0},
	]
	var unit_specs: Array = []
	for sp_it in six_specs:
		var sp: Dictionary = sp_it as Dictionary
		unit_specs.append({"id": str(sp["uid"]), "code": str(sp["code"]), "floor": int(sp["floor"]), "bay": float(sp["l"]) / 2.2, "door_off": float(sp["l"]) * 0.08, "label_override": "六号楼 %s" % str(sp["code"]), "capacity": 1})
	_apply_six_units(unit_specs, six_box, best_out)

	var named_map: Dictionary = (_assign_json.get("named", {}) as Dictionary)
	for aid_v in named_map.keys():
		var nd: Dictionary = named_map[aid_v] as Dictionary
		if str(nd.get("unit_id", "")).begins_with("six_"):
			registry.assign("act:" + str(aid_v), str(nd["unit_id"]))

	_build_six_geometry()


var six_route_tail: Array = []


func _apply_six_units(unit_specs: Array, bx: AABB, out_d: Vector2) -> void:
	var lat := Vector2(-out_d.y, out_d.x)
	for us_it in unit_specs:
		var us: Dictionary = us_it as Dictionary
		var fl: int = int(us["floor"])
		var in_xz: Vector2 = Vector2(bx.get_center().x, bx.get_center().z) + lat * float(us.get("bay", 0.0)) * 2.2 + out_d * (-2.0)
		registry.register_unit({
			"id": str(us["id"]), "building_id": "six", "floor": fl, "code": str(us["code"]),
			"label": str(us["label_override"]), "indoor_pos": Vector3(in_xz.x, Config.GROUND_Y + float(fl - 1) * FLOOR_H + 0.15, in_xz.y),
			"door_pos": six_door_pos + lat * float(us.get("door_off", 0.0)), "door_in": six_door_in,
			"door_yaw": atan2(-out_d.x, -out_d.y), "kind": "apartment", "capacity": 1,
		})


func _build_six_geometry() -> void:
	var wall := Geo.new()
	var trim := Geo.new()
	var glass := Geo.new()
	var wood := Geo.new()
	var roof := Geo.new()
	var shed := Geo.new()
	var bx: AABB = six_box
	var out: Vector2 = six_out_dir
	var lat := Vector2(-out.y, out.x)
	var out3 := Vector3(out.x, 0.0, out.y)
	var lat3 := Vector3(lat.x, 0.0, lat.y)
	var floor_h: float = FLOOR_H
	var h_body: float = floor_h * 6.0
	# 主体与腰线（正交网格盒子直接按世界轴对齐）
	wall.box(Vector3(bx.get_center().x, Config.GROUND_Y + h_body * 0.5, bx.get_center().z), Vector3(bx.size.x, h_body, bx.size.z))
	for f in range(7):
		trim.box(Vector3(bx.get_center().x, Config.GROUND_Y + float(f) * floor_h, bx.get_center().z), Vector3(bx.size.x + 0.34, 0.22, bx.size.z + 0.34))
	trim.box(Vector3(bx.get_center().x, Config.GROUND_Y + h_body + 0.3, bx.get_center().z), Vector3(bx.size.x + 0.5, 0.6, bx.size.z + 0.5))

	# 前后立面窗户（沿 lat 方向开间排布）
	var span_lat: float = bx.size.x if absf(lat.x) > 0.5 else bx.size.z
	for fl2 in range(6):
		var wy: float = Config.GROUND_Y + float(fl2) * floor_h + 1.55
		for bay in [-1.5, 0.0, 1.5]:
			if fl2 == 0 and bay == 0.0:
				continue
			for face_s in [1.0, -1.0]:
				var f_out: Vector2 = out * face_s
				var face_edge: Vector2 = Vector2(bx.position.x + bx.size.x if f_out.x > 0.0 else bx.position.x, bx.position.z + bx.size.z if f_out.y > 0.0 else bx.position.z) if absf(f_out.x) > 0.5 else Vector2(bx.get_center().x, (bx.position.z + bx.size.z) if f_out.y > 0.0 else bx.position.z)
				var base_xz: Vector2 = Vector2(bx.get_center().x, face_edge.y) if absf(f_out.x) > 0.5 else Vector2(face_edge.x, face_edge.y)
				if absf(f_out.x) > 0.5:
					base_xz = Vector2((bx.position.x + bx.size.x) if f_out.x > 0.0 else bx.position.x, bx.get_center().z)
				else:
					base_xz = Vector2(bx.get_center().x, (bx.position.z + bx.size.z) if f_out.y > 0.0 else bx.position.z)
				var lat_dir := Vector2(-f_out.y, f_out.x)
				var c_xz: Vector2 = base_xz + lat_dir * float(bay) * (span_lat * 0.22) + f_out * 0.05
				var sz_w := Vector3(absf(lat_dir.x) * 1.5 + absf(f_out.x) * 0.08, 1.35, absf(lat_dir.y) * 1.5 + absf(f_out.y) * 0.08)
				glass.box(Vector3(c_xz.x, wy, c_xz.y), sz_w)
				# 窗台线
				trim.box(Vector3(c_xz.x, wy - 0.72, c_xz.y), Vector3(sz_w.x + absf(lat_dir.x) * 0.2, 0.1, sz_w.z + absf(lat_dir.y) * 0.2))

	# 单元门（门框、木门、雨棚、台阶、楼名牌）
	var front_p: Vector2 = Vector2(chosen_front_x(bx, out), six_door_pos.y) if absf(out.x) > 0.5 else Vector2(six_door_pos.x, chosen_front_z(bx, out))
	var basis_f := Basis(Vector3.UP, atan2(out.x, out.y))
	var org_f := Vector3(front_p.x, Config.GROUND_Y, front_p.y)
	_box_on(wood, basis_f, org_f, Vector3(0, 1.16, 0.06), Vector3(1.96, 2.32, 0.1))
	_box_on(trim, basis_f, org_f, Vector3(-1.1, 1.19, 0.1), Vector3(0.24, 2.38, 0.24))
	_box_on(trim, basis_f, org_f, Vector3(1.1, 1.19, 0.1), Vector3(0.24, 2.38, 0.24))
	_box_on(trim, basis_f, org_f, Vector3(0, 2.45, 0.1), Vector3(2.44, 0.2, 0.28))
	_box_on(trim, basis_f, org_f, Vector3(0, 2.63, 0.9), Vector3(3.6, 0.16, 1.8))
	_box_on(trim, basis_f, org_f, Vector3(0, 0.08, 0.7), Vector3(3.0, 0.16, 1.4))
	_box_on(wood, basis_f, org_f, Vector3(-1.65, 1.275, 1.65), Vector3(0.12, 2.55, 0.12))
	_box_on(wood, basis_f, org_f, Vector3(1.65, 1.275, 1.65), Vector3(0.12, 2.55, 0.12))
	_box_on(wood, basis_f, org_f, Vector3(0, 3.47, 0.12), Vector3(2.9, 0.62, 0.12))
	_box_on(wood, basis_f, org_f, Vector3(2.84, 1.72, 0.06), Vector3(1.86, 0.86, 0.1))
	roof.box(Vector3(bx.get_center().x, Config.GROUND_Y + h_body + 1.1, bx.get_center().z - 2.0), Vector3(3.4, 1.7, 3.0))
	shed.box(Vector3(bx.get_center().x + 2.4, Config.GROUND_Y + h_body + 0.95, bx.get_center().z + 2.8), Vector3(2.2, 1.4, 2.4))

	var root_n := Node3D.new()
	root_n.name = "SixBuildingMesh"
	add_child(root_n)
	var opaque_g := Geo.new()
	_tinted_append(opaque_g, wall, Color(0.87, 0.82, 0.72))
	_tinted_append(opaque_g, trim, Color(0.64, 0.60, 0.54))
	_tinted_append(opaque_g, wood, Color(0.32, 0.24, 0.19))
	_tinted_append(opaque_g, roof, Color(0.46, 0.33, 0.27))
	_add_geo_node(root_n, "OpaqueBody", opaque_g, _vc_rough_mat())
	var glass_mi := _add_geo_node(root_n, "Glass", glass, _mat("six_glass", Color(0.22, 0.30, 0.37), 0.35))
	glass_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shed_node = _add_geo_node(root_n, "RoofShed", shed, _mat("six_shed", Color(0.48, 0.54, 0.56), 0.6))

	_six_label = Label3D.new()
	_six_label.text = "六号楼"
	if _font != null:
		_six_label.font = _font
	_six_label.font_size = 54
	_six_label.pixel_size = 0.0068
	_six_label.modulate = Color(1.0, 0.94, 0.74)
	_six_label.outline_size = 7
	_six_label.outline_modulate = Color(0.14, 0.10, 0.08, 1.0)
	_six_label.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	_six_label.rotation.y = atan2(out.x, out.y)
	_six_label.position = org_f + basis_f * Vector3(0, 3.47, 0.25)
	add_child(_six_label)

	_six_board_label = Label3D.new()
	if _font != null:
		_six_board_label.font = _font
	_six_board_label.font_size = 32
	_six_board_label.pixel_size = 0.004
	_six_board_label.modulate = Color(1.0, 0.93, 0.76)
	_six_board_label.outline_size = 5
	_six_board_label.outline_modulate = Color(0.14, 0.10, 0.08, 1.0)
	_six_board_label.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	_six_board_label.rotation.y = atan2(out.x, out.y)
	_six_board_label.position = org_f + basis_f * Vector3(2.84, 1.72, 0.16)
	_six_board_label.text = _residents_board_text("six")
	add_child(_six_board_label)


func front_x_of_trial(t: AABB, ox: float) -> float:
	return (t.position.x + t.size.x) if ox > 0.0 else t.position.x


func chosen_front_x(bx: AABB, o: Vector2) -> float:
	return (bx.position.x + bx.size.x) if o.x > 0.0 else bx.position.x


func chosen_front_z(bx: AABB, o: Vector2) -> float:
	return (bx.position.z + bx.size.z) if o.y > 0.0 else bx.position.z


func _box_on(g: RefCounted, basis_f: Basis, origin_f: Vector3, center_local: Vector3, size_l: Vector3) -> void:
	var wc: Vector3 = origin_f + basis_f * center_local
	g.box_xform(Transform3D(basis_f, wc), size_l)


func _mat(key_s: String, col: Color, rough: float = 0.85) -> StandardMaterial3D:
	if has_meta("mats") and (get_meta("mats") as Dictionary).has(key_s):
		return (get_meta("mats") as Dictionary)[key_s] as StandardMaterial3D
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	if not has_meta("mats"):
		set_meta("mats", {})
	(get_meta("mats") as Dictionary)[key_s] = m
	return m


func _add_geo_node(parent: Node3D, name_s: String, g: RefCounted, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = name_s
	mi.mesh = g.call("commit") as ArrayMesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi


func _find_shop_box(si: int) -> AABB:
	if si < 0 or si >= _shops.size():
		return AABB()
	var sh: Dictionary = _shops[si] as Dictionary
	var side_s: float = float(sh.get("side", 1.0))
	var z_c: float = float(sh.get("z", 0.0))
	for e in Placement.all_occupied():
		var tag_s: String = str((e as Dictionary).get("tag", ""))
		if tag_s.begins_with("shop_"):
			var bx: AABB = (e as Dictionary)["box"] as AABB
			if absf(bx.get_center().z - z_c) < 3.5 and signf(bx.get_center().x) == signf(side_s):
				return bx
	return AABB(Vector3(float(sh.get("x", side_s * Config.SHOP_X_OFFSET)) - 2.4, Config.GROUND_Y, z_c - 4.3), Vector3(4.8, 4.6, 8.6))


func _build_named_other_homes(used_boxes: Array) -> void:
	# 1. 锦绣布庄后宅（老林+阿岚父女同住）：优先布庄店屋后宅入口（有可达贴店门时），否则找附近可达古宅
	var tailor_si: int = -1
	for i in range(_shops.size()):
		var t_i: int = int((_shops[i] as Dictionary).get("type", -1))
		if t_i >= 0 and t_i < Config.SHOP_TYPES.size() and str(Config.SHOP_TYPES[t_i]) == "布":
			tailor_si = i
			break
	var b_tailor := _find_shop_box(tailor_si)
	var ent_tailor: Dictionary = _find_entrance_for_box(b_tailor, Vector2((-1.0 if float((_shops[tailor_si] as Dictionary).get("side", 1)) < 0.0 else 1.0), 0.0)) if b_tailor.size.x > 0.1 else {}
	if ent_tailor.is_empty():
		var cands_t: Array = _pick_ancient_boxes(1, Vector2(-18.0, -30.0), used_boxes, 8.0)
		if not cands_t.is_empty():
			b_tailor = cands_t[0] as AABB
			ent_tailor = _find_entrance_for_box(b_tailor)
	if not ent_tailor.is_empty():
		used_boxes.append(b_tailor)
		_register_valid_building("tailor_back", "锦绣布庄后宅", "shop_house", b_tailor, ent_tailor, [
			{"id": "tailor_house", "code": "后宅", "floor": 2, "label_override": "锦绣布庄后宅（老林家）", "capacity": 2},
		])
		registry.assign("act:al_lan", "tailor_house")
		registry.assign("act:al_father", "tailor_house")

	# 2. 其余具名非六号楼住宅：从有可达入口的古宅池里按地段就近选取
	var specs_other: Array = [
		{"bid": "alley_bldg", "label": "巷口小楼", "kind": "apartment", "uid": "alley_301", "code": "301", "fl": 3, "actor": "nm_zhou", "near": Vector2(18.0, -50.0)},
		{"bid": "houxiang_yard", "label": "后巷小院", "kind": "courtyard", "uid": "houxiang_1", "code": "1号", "fl": 1, "actor": "nm_zhang", "near": Vector2(20.0, -58.0)},
		{"bid": "shanghui_bldg", "label": "商会家属楼", "kind": "apartment", "uid": "shanghui_302", "code": "302", "fl": 3, "actor": "nm_chair", "near": Vector2(-20.0, -48.0)},
		{"bid": "community_dorm", "label": "社区宿舍", "kind": "apartment", "uid": "dorm_202", "code": "202", "fl": 2, "actor": "nm_officer", "near": Vector2(22.0, -35.0)},
	]
	for sp in specs_other:
		var d_sp: Dictionary = sp as Dictionary
		var picked: Array = _pick_ancient_boxes(1, d_sp["near"] as Vector2, used_boxes, 8.0)
		if picked.is_empty():
			picked = _pick_ancient_boxes(1, Vector2(0.0, -20.0), used_boxes, 4.0)
		if picked.is_empty():
			continue
		var bx_o: AABB = picked[0] as AABB
		var ent_o: Dictionary = _find_entrance_for_box(bx_o)
		used_boxes.append(bx_o)
		_register_valid_building(str(d_sp["bid"]), str(d_sp["label"]), str(d_sp["kind"]), bx_o, ent_o, [
			{"id": str(d_sp["uid"]), "code": str(d_sp["code"]), "floor": int(d_sp["fl"]), "capacity": 1},
		])
		registry.assign("act:" + str(d_sp["actor"]), str(d_sp["uid"]))


func _register_valid_building(bid: String, blabel: String, bkind: String, bx: AABB, ent: Dictionary, unit_specs: Array) -> void:
	var out_d: Vector2 = ent["out_dir"] as Vector2
	var lat := Vector2(-out_d.y, out_d.x)
	registry.register_building({
		"id": bid, "label": blabel, "kind": bkind, "floors": 4,
		"door_pos": ent["door_pos"], "door_in": ent["door_in"], "door_yaw": ent["enter_yaw"],
		"wall_pos": ent["wall_pos"], "out_dir": out_d, "route_tail": (ent["route_tail"] as Array).duplicate(),
	})
	for us_it in unit_specs:
		var us: Dictionary = us_it as Dictionary
		var fl: int = int(us["floor"])
		var in_xz: Vector2 = Vector2(bx.get_center().x, bx.get_center().z) + lat * float(us.get("bay", 0.0)) * 1.8 + out_d * (-2.0)
		registry.register_unit({
			"id": str(us["id"]), "building_id": bid, "floor": fl, "code": str(us["code"]),
			"label": str(us["label_override"]) if us.has("label_override") else "%s %s" % [blabel, str(us["code"])],
			"indoor_pos": Vector3(in_xz.x, Config.GROUND_Y + float(fl - 1) * 2.85 + 0.15, in_xz.y),
			"door_pos": ent["door_pos"], "door_in": ent["door_in"], "door_yaw": ent["enter_yaw"],
			"kind": bkind, "capacity": int(us.get("capacity", 1)),
		})


func _build_inns_and_citizens(used_boxes: Array) -> void:
	var cits_cfg: Dictionary = (_assign_json.get("citizens", {}) as Dictionary)
	# 1. 客栈客房（真实客栈店铺门口或紧邻巷院入口）
	var inn_shops: Array[int] = []
	for i in range(_shops.size()):
		var t_i: int = int((_shops[i] as Dictionary).get("type", -1))
		if t_i >= 0 and t_i < Config.SHOP_TYPES.size() and str(Config.SHOP_TYPES[t_i]) == "客栈":
			inn_shops.append(i)
	var inn_unit_ids: Array = []
	for ii in range(mini(2, inn_shops.size())):
		var si: int = inn_shops[ii]
		var sbox: AABB = _find_shop_box(si)
		var iname: String = str(Config.SHOP_NAMES[4])
		for j_i in range(_shops.size()):
			var tj: int = int((_shops[j_i] as Dictionary).get("type", 0))
			if j_i == si and tj < Config.SHOP_NAMES.size():
				iname = str(Config.SHOP_NAMES[tj])
		var ent_i: Dictionary = _find_entrance_for_box(sbox) if sbox.size.x > 0.1 else {}
		if ent_i.is_empty():
			continue
		used_boxes.append(sbox)
		var uspecs: Array = []
		for r_i in range(6):
			var uid_s: String = "inn_%d_r%d" % [ii, r_i]
			var fl: int = (r_i / 3) + 1
			var code_r: String = ("天字%d号" % (r_i + 1)) if ii == 0 else ("地字%d号" % (r_i + 1))
			var room_label: String = ("天字%d号房" % (r_i + 1)) if ii == 0 else ("地字%d号房" % (r_i + 1))
			uspecs.append({"id": uid_s, "code": code_r, "floor": fl, "label_override": "%s %s" % [iname, room_label]})
			inn_unit_ids.append(uid_s)
		_register_valid_building("inn_%d" % ii, iname, "inn", sbox, ent_i, uspecs)

	var inn_idx: int = 0
	for cid_s in cits_cfg.keys():
		if str((cits_cfg[cid_s] as Dictionary).get("res_class", "")) == "inn" and not inn_unit_ids.is_empty():
			registry.assign("cit:" + str(cid_s), str(inn_unit_ids[inn_idx % inn_unit_ids.size()]))
			inn_idx += 1

	# 2. 前店后宅店主：各自店铺二层后宅（贴自家店侧/后墙门）
	var need_home_keepers: Array = []
	for k_i in range(16):
		var kcs: String = str(k_i)
		if registry.person_unit.has("cit:" + kcs):
			continue
		if str((cits_cfg.get(kcs, {}) as Dictionary).get("res_class", "")) == "shop_house":
			var h_k: Dictionary = _cit_human(k_i)
			var si_k: int = int(h_k.get("shop", -1))
			var b_k: AABB = _find_shop_box(si_k)
			var ent_k: Dictionary = _find_entrance_for_box(b_k) if b_k.size.x > 0.1 else {}
			if not ent_k.is_empty():
				var shop_nm: String = _shop_label_of(si_k)
				used_boxes.append(b_k)
				_register_valid_building("keeper_home_%d" % si_k, shop_nm + "后宅", "shop_house", b_k, ent_k, [
					{"id": "unit_shop_house_%d" % si_k, "code": "后宅", "floor": 2, "label_override": "%s后宅（二层）" % shop_nm},
				])
				registry.assign("cit:" + kcs, "unit_shop_house_%d" % si_k)
			else:
				need_home_keepers.append(kcs)
		else:
			need_home_keepers.append(kcs)

	# 3. 其余常住市民（古院/单元 + 没分到后宅的店主）：用贴楼可达门口的古宅楼，每栋 4 户 101/102/201/202
	for r_i in range(need_home_keepers.size()):
		need_home_keepers[r_i] = str(need_home_keepers[r_i])
	var res_ids: Array = []
	for cid_s2 in cits_cfg.keys():
		if not registry.person_unit.has("cit:" + str(cid_s2)):
			res_ids.append(str(cid_s2))
	for nk_s in need_home_keepers:
		if not res_ids.has(str(nk_s)):
			res_ids.append(str(nk_s))
	res_ids.sort_custom(func(a: String, b: String) -> bool: return int(a) < int(b))

	var label_names: Array = ["槐树巷民宅", "糖坊巷住宅", "河东老院", "北门里居", "柳荫巷住宅", "文庙后街宅", "永安里", "杏花巷民宅", "石桥胡同", "长乐里", "桑树街老院", "临河住宅楼", "皂荚巷住宅", "双井胡同"]
	var b_serial: int = 0
	for rc_id in res_ids:
		if registry.person_unit.has("cit:" + str(rc_id)):
			continue
		var placed_u: bool = false
		# 优先复用已有未住满的民宅楼单元
		for bid_old in registry.buildings.keys():
			var bid_str: String = str(bid_old)
			if not bid_str.begins_with("civ_res_"):
				continue
			for u_c in registry.unit_ids_of_building(bid_str):
				var uu_c: Dictionary = registry.units[str(u_c)] as Dictionary
				if (uu_c["residents"] as Array).is_empty() and int(uu_c["capacity"]) >= 1:
					registry.assign("cit:" + str(rc_id), str(u_c))
					placed_u = true
					break
			if placed_u:
				break
		if placed_u:
			continue
		# 新建一栋古宅民宅（挑一栋未被使用且门可达的楼）
		var cands_n: Array = _pick_ancient_boxes(1, Vector2(0.0, -10.0), used_boxes, 6.0)
		if cands_n.is_empty():
			cands_n = _pick_ancient_boxes(1, Vector2(0.0, 10.0), used_boxes, 3.0)
		if cands_n.is_empty():
			continue
		var bx_n: AABB = cands_n[0] as AABB
		var ent_n: Dictionary = _find_entrance_for_box(bx_n)
		var bid_new: String = "civ_res_%d" % b_serial
		var bl_n: String = str(label_names[b_serial % label_names.size()])
		b_serial += 1
		used_boxes.append(bx_n)
		_register_valid_building(bid_new, bl_n, "apartment", bx_n, ent_n, [
			{"id": bid_new + "_101", "code": "101", "floor": 1},
			{"id": bid_new + "_102", "code": "102", "floor": 1, "bay": 1.0},
			{"id": bid_new + "_201", "code": "201", "floor": 2},
			{"id": bid_new + "_202", "code": "202", "floor": 2, "bay": 1.0},
		])
		registry.assign("cit:" + str(rc_id), bid_new + "_101")


func _backfill_missing_citizens(used_boxes: Array) -> void:
	for i in range(48):
		var key_s: String = "cit:%d" % i
		if registry.person_unit.has(key_s):
			continue
		# 复用任意有空单元且贴楼门可达的已注册建筑
		var done: bool = false
		for bid in registry.buildings.keys():
			for u_free in registry.unit_ids_of_building(str(bid)):
				var uf: Dictionary = registry.units[str(u_free)] as Dictionary
				if (uf["residents"] as Array).size() < int(uf["capacity"]):
					registry.assign(key_s, str(u_free))
					done = true
					break
			if done:
				break
		if not done:
			# 最后兜底：放进六号楼有剩余容量的单元（六号楼容量 1 已满则建一间社区周转房）
			var bx_bf := AABB(Vector3(-20.0, Config.GROUND_Y, -40.0), Vector3(8.0, 9.0, 8.0))
			var bid_bf: String = "civ_emergency_%d" % i
			_register_valid_building(bid_bf, "社区周转住宅", "apartment", bx_bf, {"wall_pos": Vector2(0, -40), "door_pos": Vector2(-4.4, -40.0 + i * 0.5), "door_in": Vector2(-4.2, -40.0), "out_dir": Vector2(-1, 0), "enter_yaw": 0.0, "route_tail": [Vector2(-2.8, -40.0)]}, [
				{"id": bid_bf + "_u", "code": "101", "floor": 1},
			])
			registry.assign(key_s, bid_bf + "_u")


func _cit_human(cid: int) -> Dictionary:
	if _npc_node != null and _npc_node.get("_humans") is Array:
		for h_it in (_npc_node.get("_humans") as Array):
			if int((h_it as Dictionary).get("id", -1)) == cid:
				return h_it as Dictionary
	return {}


func _shop_label_of(si: int) -> String:
	if si < 0 or si >= _shops.size():
		return "临街老铺"
	var t_i: int = int((_shops[si] as Dictionary).get("type", 0))
	if t_i >= 0 and t_i < Config.SHOP_NAMES.size():
		return str(Config.SHOP_NAMES[t_i])
	return "临街老铺"


func _tinted_append(dst: Geo, src: Geo, col: Color) -> void:
	if src.verts.is_empty():
		return
	var cs := PackedColorArray()
	cs.resize(src.verts.size())
	cs.fill(col.srgb_to_linear())
	src.colors = cs
	dst.append_geo(src)


func _vc_rough_mat() -> StandardMaterial3D:
	if has_meta("vc_rough_mat"):
		return get_meta("vc_rough_mat") as StandardMaterial3D
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.87
	set_meta("vc_rough_mat", m)
	return m


func _build_label_pool() -> void:
	for i in range(6):
		var l := Label3D.new()
		if _font != null:
			l.font = _font
		l.font_size = 30
		l.pixel_size = 0.0038
		l.modulate = Color(1.0, 0.95, 0.84)
		l.outline_size = 7
		l.outline_modulate = Color(0.12, 0.09, 0.07, 1.0)
		l.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		l.visible = false
		add_child(l)
		_label_pool.append(l)


func six_anchor_spec() -> Dictionary:
	var door_v := Vector3(six_door_pos.x, Config.GROUND_Y, six_door_pos.y)
	var el_v := Vector3(six_elevator_pos.x, Config.GROUND_Y, six_elevator_pos.y)
	# bridge 约定 front_dir 指向远离建筑朝街外一侧
	return {"door": door_v, "elevator": el_v, "front_dir": six_out_dir, "out_dir": six_out_dir}


func _process(delta: float) -> void:
	_label_timer -= delta
	if _label_timer > 0.0:
		return
	_label_timer = 0.25
	if _shed_node != null and is_instance_valid(_shed_node):
		_shed_node.visible = not bool(Society.flags.get("eg_shed_cleared", false))
	var fp_mode: bool = GameState.view_mode == GameState.ViewMode.FP and not GameState.society_modal_open and not GameState.inspector_open
	if _six_label != null and is_instance_valid(_six_label):
		_six_label.visible = GameState.view_mode == GameState.ViewMode.FP and not GameState.inspector_open
	if _six_board_label != null and is_instance_valid(_six_board_label):
		var _bt: String = _residents_board_text("six")
		if _six_board_label.text != _bt:
			_six_board_label.text = _bt
		_six_board_label.visible = GameState.view_mode == GameState.ViewMode.FP and not GameState.inspector_open
	if not fp_mode:
		for l in _label_pool:
			l.visible = false
		return
	var cam: Camera3D = get_viewport().get_camera_3d()
	var p_ref: Vector3 = cam.global_position if cam != null else Vector3.ZERO
	var cands: Array = []
	for bid_v in registry.buildings.keys():
		if str(bid_v) == "six":
			continue
		var b: Dictionary = registry.buildings[str(bid_v)] as Dictionary
		var dp: Vector2 = b["door_pos"] as Vector2
		var d: float = Vector2(p_ref.x, p_ref.z).distance_to(dp)
		if d < 9.0:
			cands.append({"b": b, "d": d})
	cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["d"]) < float(b["d"]))
	for i in range(_label_pool.size()):
		var l: Label3D = _label_pool[i]
		if i >= cands.size():
			l.visible = false
			continue
		var bb: Dictionary = ((cands[i] as Dictionary)["b"]) as Dictionary
		var wp: Vector2 = bb["wall_pos"] as Vector2
		var out: Vector2 = bb["out_dir"] as Vector2
		var resident_names := PackedStringArray()
		for u_id in (bb["unit_ids"] as Array).slice(0, mini(4, (bb["unit_ids"] as Array).size())):
			var uu: Dictionary = registry.units[str(u_id)] as Dictionary
			for pk in (uu["residents"] as Array):
				var nm_s: String = _name_of_key(str(pk))
				if nm_s != "" and not resident_names.has(nm_s):
					resident_names.append(nm_s)
		var line2: String = "、".join(resident_names)
		var line1: String = str(bb["label"])
		if line1.length() > 7:
			line1 = line1.substr(0, 7)
		if line2.length() > 9:
			line2 = line2.substr(0, 8) + "…"
		var dp_b: Vector2 = bb["door_pos"] as Vector2
		var lp_b: Vector2 = wp.lerp(dp_b, 0.35)
		l.text = "%s\n%s" % [line1, line2]
		l.rotation.y = atan2(out.x, out.y)
		l.position = Vector3(lp_b.x, Config.GROUND_Y + 2.32, lp_b.y)
		l.visible = true


func named_day_spot(aid: String) -> Vector3:
	if _named_day_spot_cache.has(aid):
		return _named_day_spot_cache[aid] as Vector3
	var chosen_pts: Array = []
	for kv in _named_day_spot_cache.values():
		var cv: Vector3 = kv as Vector3
		chosen_pts.append(Vector2(cv.x, cv.z))
	var lane_axis := Vector2(six_alley_x, six_door_pos.y)
	var lane_ok: bool = _seg_ok(six_door_pos, lane_axis)
	var dz_order: Array[float] = [-12.0, 12.0, -18.0, 18.0, -24.0, 24.0, -30.0, 30.0, -36.0, 36.0, -15.0, 15.0, -21.0, 21.0, -42.0, 42.0]
	var rot: int = absi(aid.hash()) % dz_order.size()
	var found := Vector2.ZERO
	var got: bool = false
	if lane_ok:
		for pass_i in range(2):
			var min_sep: float = 5.0 if pass_i == 0 else 3.4
			var ring_r: float = 2.1 if pass_i == 0 else 1.5
			for i in range(dz_order.size()):
				if got:
					break
				var dz_i: float = dz_order[(i + rot) % dz_order.size()]
				for lat_v in [0.0, -0.9, 0.9]:
					var c2 := Vector2(six_alley_x + float(lat_v), six_door_pos.y + dz_i)
					if c2.distance_to(six_door_pos) < 8.5 or not _af(c2) or not _seg_ok(lane_axis, c2):
						continue
					var too_close: bool = false
					for pv in chosen_pts:
						if c2.distance_to(pv as Vector2) < min_sep:
							too_close = true
							break
					if too_close:
						continue
					var ring_ok: bool = true
					for k in range(8):
						var ang: float = float(k) * TAU / 8.0
						if not _seg_ok(c2, c2 + Vector2(cos(ang), sin(ang)) * ring_r):
							ring_ok = false
							break
					if ring_ok:
						found = c2
						got = true
						break
	if not got:
		# 沿巷心线按 6m 网格找不与已选点重叠的空位，保证绝不重复坐标或挤在门口
		for step_i in range(-9, 10):
			var dz_s: float = float(step_i) * 6.0
			if absf(dz_s) < 8.5:
				continue
			var cs := Vector2(six_alley_x, six_door_pos.y + dz_s)
			if cs.distance_to(six_door_pos) < 8.5:
				continue
			var dup: bool = false
			for pv2 in chosen_pts:
				if cs.distance_to(pv2 as Vector2) < 3.0:
					dup = true
					break
			if not dup:
				found = cs
				got = true
				break
	if not got:
		found = six_door_pos + six_out_dir * (10.0 + float(absi(aid.hash()) % 5) * 4.0)
	var res_v := Vector3(found.x, Config.GROUND_Y, found.y)
	_named_day_spot_cache[aid] = res_v
	return res_v


func _residents_board_text(bid: String) -> String:
	if not registry.buildings.has(bid):
		return ""
	var b: Dictionary = registry.buildings[bid] as Dictionary
	var resident_names := PackedStringArray()
	var uids: Array = b["unit_ids"] as Array
	for u_id in uids.slice(0, mini(6, uids.size())):
		var uu: Dictionary = registry.units[str(u_id)] as Dictionary
		for pk in (uu["residents"] as Array):
			var nm_s: String = _name_of_key(str(pk))
			if nm_s != "" and not resident_names.has(nm_s):
				resident_names.append(nm_s)
	var line2: String = "、".join(resident_names)
	if line2.length() > 10:
		line2 = line2.substr(0, 9) + "…"
	return "%s · 住户\n%s" % [str(b["label"]), line2]


func _name_of_key(key: String) -> String:
	if key.begins_with("act:"):
		var aid: String = key.substr(4)
		if Society.actors.has(aid):
			return str((Society.actors[aid] as Dictionary).get("name", ""))
		return ""
	if key.begins_with("cit:"):
		var h: Dictionary = _cit_human(int(key.substr(4)))
		return str(h.get("bio_name", "")) if not h.is_empty() else ""
	return ""


func unit_for_person(key: String) -> Dictionary:
	return registry.unit_for(key) if registry != null else {}


func address_for_person(key: String) -> String:
	return registry.address_for(key) if registry != null else ""


func kind_for_person(key: String) -> String:
	return registry.kind_for(key) if registry != null else ""


func should_named_be_home(aid: String) -> bool:
	if not Society.actors.has(aid):
		return false
	if aid == "eg_zhang":
		var a: Dictionary = Society.actors[aid] as Dictionary
		var down: bool = bool((a.get("custom_tags", {}) as Dictionary).get("downstairs", false)) or bool(Society.flags.get("elevator_installed", false))
		if not down:
			return true
		return GameState.current_time == "night"
	if aid in ["nm_zhang", "nm_officer"]:
		return false
	return GameState.current_time == "night"


func is_person_home(key: String) -> bool:
	if key.begins_with("cit:"):
		var h: Dictionary = _cit_human(int(key.substr(4)))
		if h.is_empty():
			return false
		return bool(h.get("indoors", false)) and bool(h.get("indoors_is_home", false))
	if key.begins_with("act:"):
		var aid: String = key.substr(4)
		if not bool((Society.actors.get(aid, {}) as Dictionary).get("present", true)):
			return false
		var bridge: Node = get_parent().get_node_or_null("SocietyBridge")
		if bridge != null and bridge.get("_door_guest_active") is Dictionary and (bridge.get("_door_guest_active") as Dictionary).has(aid):
			return true
		return should_named_be_home(aid)
	return false


func person_status_text(key: String) -> String:
	if is_person_home(key):
		return "在家"
	if key.begins_with("cit:"):
		var h: Dictionary = _cit_human(int(key.substr(4)))
		if h.is_empty():
			return "不在家"
		if _npc_node != null and _npc_node.has_method("citizen_doing_text"):
			return str(_npc_node.call("citizen_doing_text", h)).substr(0, 14)
		return "外出中"
	if key.begins_with("act:"):
		var aid2: String = key.substr(4)
		if aid2 == "al_father":
			return "在布庄照看生意"
		if aid2 == "al_lan":
			return "在铺子里帮忙"
		if aid2 == "nm_zhang":
			return "在摊位忙活"
		return "外出办事"
	return "外出"


func get_nearby_entrance(player_pos: Vector3, max_dist: float = 2.6) -> Dictionary:
	if registry == null:
		return {}
	var best: Dictionary = {}
	var best_d: float = max_dist
	for bid_v in registry.buildings.keys():
		var b: Dictionary = registry.buildings[str(bid_v)] as Dictionary
		var dp: Vector2 = b["door_pos"] as Vector2
		var d: float = Vector2(player_pos.x, player_pos.z).distance_to(dp)
		if d < best_d:
			best_d = d
			best = {"building_id": str(bid_v), "label": str(b["label"]), "dist": d, "door_pos": dp}
	return best


func build_entrance_info(building_id: String) -> Dictionary:
	if registry == null or not registry.buildings.has(building_id):
		return {}
	var b: Dictionary = registry.buildings[building_id] as Dictionary
	var rows: Array = []
	for uid_s in (b["unit_ids"] as Array):
		var u: Dictionary = registry.units[str(uid_s)] as Dictionary
		var r_entries: Array = []
		var any_home: bool = false
		var name_parts := PackedStringArray()
		for pk in (u["residents"] as Array):
			var ks: String = str(pk)
			var nm: String = _name_of_key(ks)
			if nm != "":
				name_parts.append(nm)
			var rh: bool = is_person_home(ks)
			if rh:
				any_home = true
			r_entries.append({"key": ks, "kind": "cit" if ks.begins_with("cit:") else "act", "ref_id": int(ks.substr(4)) if ks.begins_with("cit:") else ks.substr(4), "name": nm, "home": rh})
		rows.append({
			"unit_id": str(uid_s), "code": str(u["code"]), "floor": int(u["floor"]),
			"label": str(u["label"]), "names": "、".join(name_parts), "any_home": any_home, "residents": r_entries,
		})
	var dp: Vector2 = b["door_pos"] as Vector2
	var out: Vector2 = b["out_dir"] as Vector2
	return {
		"building_id": building_id, "label": str(b["label"]), "kind": str(b["kind"]),
		"door_pos": Vector3(dp.x, Config.GROUND_Y, dp.y), "out_dir": out, "units": rows,
	}


func end_home_visits() -> void:
	var bridge: Node = get_parent().get_node_or_null("SocietyBridge")
	if bridge != null and bridge.has_method("clear_all_named_door_guests"):
		bridge.call("clear_all_named_door_guests")


func summon_home_guest(key: String, unit_id: String) -> bool:
	if not registry.units.has(unit_id):
		return false
	var u: Dictionary = registry.units[unit_id] as Dictionary
	if int(u["floor"]) > 1:
		return false
	var dp: Vector2 = u["door_pos"] as Vector2
	if key.begins_with("cit:"):
		var cid: int = int(key.substr(4))
		if _npc_node != null and _npc_node.has_method("summon_citizen_to_home_door"):
			_npc_node.call("summon_citizen_to_home_door", cid, dp)
			return true
		return false
	if key.begins_with("act:"):
		var bridge: Node = get_parent().get_node_or_null("SocietyBridge")
		if bridge != null and bridge.has_method("set_named_door_guest"):
			bridge.call("set_named_door_guest", key.substr(4), true, Vector3(dp.x, Config.GROUND_Y, dp.y))
			return true
	return false

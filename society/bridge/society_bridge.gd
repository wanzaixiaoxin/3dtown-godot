# ref: GF6, GF10 | Society 3D 街区桥接：具名街坊实体投放、议题 3D 世界构件（电梯/夜市/布庄）与现场板凳议事会座位
# 性能纪律：仅在第一人称 FP 且未打开观察室时显示本层 3D 构件，俯视/航拍/基准测试下 0 Draw Call 增量。
extends Node3D

signal world_props_synced()

const AvatarRig = preload("res://society/bridge/avatar_rig.gd")
const CharacterMood = preload("res://society/characters/character_engine.gd")
const STYLE = preload("res://npc/human_style.gd")

var avatars_root: Node3D = null
var world_root: Node3D = null
var meeting_props: Node3D = null
var meeting_cam: Camera3D = null
var ui_layer: Node = null

var _rigs: Dictionary = {}
var _prop_cache_key: String = ""
var _anchors: Dictionary = {}
var _named_indoors: Dictionary = {}
var _door_guest_active: Dictionary = {}
var _door_guest_origin: Dictionary = {}
var _prev_cam: Camera3D = null
var _font: Font = null

var _mat_cache: Dictionary = {}


func _ready() -> void:
	name = "SocietyBridge"
	_font = _sys_font()
	avatars_root = Node3D.new()
	avatars_root.name = "NamedAvatars"
	add_child(avatars_root)
	world_root = Node3D.new()
	world_root.name = "WorldEffects"
	add_child(world_root)
	meeting_props = Node3D.new()
	meeting_props.name = "MeetingCircleProps"
	add_child(meeting_props)

	# 玩家真实存档在普通游戏中恢复（测试工具 persist_enabled=false 时绝不读写玩家文件）
	if GameState.persist_enabled and Society.persist_enabled:
		Society.load_from_disk()
	if Society.actors.is_empty():
		Society.reset_sandbox()

	_compute_anchors()
	_spawn_avatars()
	print("SOCIETY_BRIDGE_READY actors=", Society.actors.size(), " scenarios=", Society.scenarios_order.size(), " anchor_elev=", (_anchors.get("six_elevator_pos", Vector3.ZERO) as Vector3))
	_build_meeting_stools()

	meeting_cam = Camera3D.new()
	meeting_cam.name = "MeetingCamera"
	meeting_cam.fov = 50.0
	meeting_cam.far = 600.0
	add_child(meeting_cam)

	var ui_scr: Script = load("res://society/ui/society_ui.gd") as Script
	ui_layer = ui_scr.new() as Node
	ui_layer.call("setup", self)
	add_child(ui_layer)

	Society.connect("state_changed", Callable(self, "_on_state_changed"))
	Society.connect("meeting_changed", Callable(self, "_on_meeting_changed"))
	Society.connect("talk_requested", Callable(self, "_on_talk_requested"))
	Society.connect("ambient_talk_requested", Callable(self, "_on_ambient_talk_requested"))
	Society.connect("chat_hub_requested", Callable(self, "_on_chat_hub_requested"))
	_on_state_changed()


func _sys_font() -> Font:
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Microsoft YaHei", "PingFang SC", "Noto Sans CJK SC"])
	return sf


# ---------------------------------------------------------------------------
# 空间锚点解析：全部用 Placement 找空闲处，且避开所有长椅和店铺顾客点保护既有交互与测试
# ---------------------------------------------------------------------------
func _compute_anchors() -> void:
	_anchors.clear()
	var all_occ: Array = Placement.all_occupied()
	var benches: Array = []
	var street: Node = get_parent().get_node_or_null("PedestrianStreet")
	if street != null:
		var b: Variant = street.get("benches")
		if b is Array:
			benches = b
	var shops: Array = []
	if street != null:
		var s: Variant = street.get("shops")
		if s is Array:
			shops = s
	_anchors["benches"] = benches
	_anchors["shops"] = shops

	# 1. 找一栋朝向步行街的真实古建作为“六号楼”单元所在楼栋，门前留出电梯井与议事空间
	var best_box: AABB = AABB()
	var best_score: float = 1e9
	var best_side: float = 1.0
	for e in all_occ:
		var ed: Dictionary = e as Dictionary
		var tag_s: String = str(ed.get("tag", ""))
		if not tag_s.begins_with("ancient_"):
			continue
		var bx: AABB = ed["box"] as AABB
		var cx: float = bx.position.x + bx.size.x * 0.5
		var cz: float = bx.position.z + bx.size.z * 0.5
		if absf(cx) < 11.0 or absf(cx) > 52.0 or absf(cz) > 85.0:
			continue
		var side_s: float = -signf(cx)
		var elev_x: float = (bx.position.x + bx.size.x + 2.7 * side_s) if side_s > 0.0 else (bx.position.x - 2.7)
		# 电梯井与建筑正面不重叠、不压 x=0 路权保留带（|x|>=9.5）
		var ex_test: float = maxf(absf(elev_x), 9.8) * signf(elev_x)
		var shaft_box: AABB = AABB(Vector3(ex_test - 0.95, Config.GROUND_Y, cz + 1.5 - 1.05), Vector3(1.9, 2.5, 2.1))
		if not Placement.is_free(shaft_box):
			continue
		# 门前还要能站人
		var door_box: AABB = AABB(Vector3(ex_test - 2.2, Config.GROUND_Y, cz - 2.5), Vector3(4.4, 2.0, 5.0))
		if not Placement.is_free(door_box):
			continue
		var score_c: float = absf(cz + 28.0) + absf(absf(ex_test) - 18.0) * 1.5
		if score_c < best_score:
			best_score = score_c
			best_box = bx
			best_side = side_s
	if best_box.size.x > 0.1:
		var cx0: float = best_box.position.x + best_box.size.x * 0.5
		var side0: float = -signf(cx0)
		var facade_x: float = (best_box.position.x + best_box.size.x) if side0 > 0.0 else best_box.position.x
		var ex0: float = maxf(absf(facade_x + side0 * 2.8), 9.8) * signf(facade_x + side0)
		var cz0: float = best_box.position.z + best_box.size.z * 0.5
		_anchors["six_elevator_pos"] = Vector3(ex0, Config.GROUND_Y, cz0 + 1.5)
		_anchors["six_door_pos"] = Vector3(facade_x + side0 * 1.4, Config.GROUND_Y, cz0)
		_anchors["six_front_dir"] = Vector2(side0, 0.0)
		# 议事会圆圈放在门前/广场开阔无建筑遮挡处，并校验镜头到圆圈视线无楼体遮挡
		var meet_want := Vector3(ex0 + side0 * 5.5, Config.GROUND_Y, cz0 - 3.0)
		_anchors["meeting_center"] = _find_meeting_spot(meet_want)
	else:
		# 兜底空地：中心附近广场边缘
		_anchors["six_elevator_pos"] = _find_free_center(Vector3(-19.0, Config.GROUND_Y, -32.0), 1.2)
		_anchors["six_door_pos"] = _anchors["six_elevator_pos"] + Vector3(-2.5, 0.0, -1.5)
		_anchors["six_front_dir"] = Vector2(1.0, 0.0)
		_anchors["meeting_center"] = _find_meeting_spot(Vector3(-8.0, Config.GROUND_Y, -24.0))

	# 若住所世界已建好真实六号楼，则直接用该楼的单元门与门前电梯位
	var rw_anchor: Node = get_parent().get_node_or_null("ResidenceWorld")
	if rw_anchor != null and rw_anchor.has_method("six_anchor_spec"):
		var s6: Dictionary = rw_anchor.call("six_anchor_spec") as Dictionary
		_anchors["six_elevator_pos"] = s6["elevator"] as Vector3
		_anchors["six_door_pos"] = s6["door"] as Vector3
		_anchors["six_front_dir"] = s6["front_dir"] as Vector2
		var el6: Vector3 = _anchors["six_elevator_pos"] as Vector3
		var fd6: Vector2 = _anchors["six_front_dir"] as Vector2
		_anchors["meeting_center"] = _find_meeting_spot(el6 + Vector3(fd6.x, 0.0, fd6.y) * 4.6)

	# 2. 布庄位置：挑真实业态为“布”的店
	var tailor_s: Dictionary = {}
	for sh in shops:
		var shd: Dictionary = sh as Dictionary
		var t_idx: int = int(shd.get("type", 0)) % maxi(Config.SHOP_TYPES.size(), 1)
		if str(Config.SHOP_TYPES[t_idx]) == "布":
			tailor_s = shd
			break
	if tailor_s.is_empty() and shops.size() > 3:
		tailor_s = shops[3]
	if not tailor_s.is_empty():
		var side_sh: float = float(tailor_s.get("side", -1.0))
		var cx_s: float = float(tailor_s.get("customer_x", side_sh * 6.15))
		var cz_s: float = float(tailor_s.get("z", 0.0))
		_anchors["tailor_shop_pos"] = Vector3(cx_s - side_sh * 0.6, Config.GROUND_Y, cz_s)
	else:
		_anchors["tailor_shop_pos"] = Vector3(-7.0, Config.GROUND_Y, -20.0)

	# 3. 夜市摊位空地：主街东侧与店铺之后的巷道旁（不压步行街通行廊道、不压道路）
	var night_want := Vector3(19.5, Config.GROUND_Y, -56.0)
	var night_pos: Vector3 = Vector3.ZERO
	for ox in [0.0, 4.0, 8.0, -3.0, 12.0]:
		for oz in [0.0, 6.0, -6.0, 12.0, -12.0, 18.0]:
			var cand := Vector3(night_want.x + ox, Config.GROUND_Y, night_want.z + oz)
			if _box_free_ground(cand, Vector3(6.2, 2.5, 5.5)) and absf(cand.x) > 14.8:
				night_pos = cand
				break
		if night_pos != Vector3.ZERO:
			break
	if night_pos == Vector3.ZERO:
		night_pos = _find_free_center(Vector3(28.0, Config.GROUND_Y, -40.0), 3.0)
	_anchors["night_stalls_pos"] = night_pos


func _box_free_ground(center: Vector3, size_v: Vector3) -> bool:
	var box := AABB(Vector3(center.x - size_v.x * 0.5, Config.GROUND_Y, center.z - size_v.z * 0.5), Vector3(size_v.x, size_v.y, size_v.z))
	if not Placement.is_free(box):
		return false
	for road in Config.ROAD_LINES:
		var rw: float = Config.road_width(float(road)) * 0.5 + 1.5
		if absf(center.x - float(road)) < rw + size_v.x * 0.3 or absf(center.z - float(road)) < rw + size_v.z * 0.3:
			return false
	return true


func _find_free_center(want: Vector3, clear_radius: float) -> Vector3:
	if _box_free_ground(want, Vector3(clear_radius * 2.0, 2.0, clear_radius * 2.0)):
		return want
	for rad in [2.0, 4.0, 7.0, 11.0, 16.0]:
		for k in range(12):
			var a: float = TAU * float(k) / 12.0
			var cand: Vector3 = want + Vector3(cos(a) * rad, 0.0, sin(a) * rad)
			if absf(cand.x) < 9.5:
				continue
			if _box_free_ground(cand, Vector3(clear_radius * 2.0, 2.0, clear_radius * 2.0)):
				return cand
	return Vector3(want.x, Config.GROUND_Y, want.z)


func _pick_person_spot(want: Vector3, min_sep_other: float = 1.3) -> Vector3:
	var benches: Array = _anchors.get("benches", [])
	var shops: Array = _anchors.get("shops", [])
	var offsets: Array = [Vector2(0.0, 0.0)]
	for d in [1.6, 2.8, 4.2, 5.8]:
		offsets.append(Vector2(0.0, d))
		offsets.append(Vector2(0.0, -d))
		offsets.append(Vector2(d * 0.8, 0.0))
		offsets.append(Vector2(-d * 0.8, 0.0))
		offsets.append(Vector2(d * 0.6, d * 0.6))
		offsets.append(Vector2(-d * 0.6, -d * 0.6))
	for o in offsets:
		var c: Vector3 = want + Vector3((o as Vector2).x, 0.0, (o as Vector2).y)
		if absf(c.x) < 4.8:
			continue
		if not _box_free_ground(c, Vector3(0.8, 2.0, 0.8)):
			continue
		var c2 := Vector2(c.x, c.z)
		var bad: bool = false
		for b in benches:
			if c2.distance_to((b as Dictionary)["pos"] as Vector2) < 5.2:
				bad = true
				break
		if bad:
			continue
		for sh in shops:
			var cp2 := Vector2(float((sh as Dictionary)["customer_x"]), float((sh as Dictionary)["z"]))
			if c2.distance_to(cp2) < 5.6:
				bad = true
				break
		if not bad:
			return c
	return Vector3(want.x, Config.GROUND_Y, want.z)


func set_named_door_guest(aid: String, active: bool, door_w: Vector3 = Vector3.ZERO) -> void:
	if not _rigs.has(aid):
		return
	if active:
		var r: Node3D = _rigs[aid]
		if not _door_guest_origin.has(aid):
			_door_guest_origin[aid] = r.get("home_pos") as Vector3
		_door_guest_active[aid] = door_w
		_named_indoors[aid] = false
		r.global_position = door_w
		r.visible = true
	else:
		_door_guest_active.erase(aid)


func clear_all_named_door_guests() -> void:
	for aid_k in _door_guest_origin.keys():
		if _rigs.has(str(aid_k)):
			(_rigs[str(aid_k)] as Node3D).set("home_pos", _door_guest_origin[aid_k] as Vector3)
	_door_guest_origin.clear()
	_door_guest_active.clear()


func named_is_indoors(aid: String) -> bool:
	return bool(_named_indoors.get(aid, false))


func _home_for_actor(actor_id: String) -> Vector3:
	if actor_id.begins_with("eg_"):
		var rw_spot: Node = get_parent().get_node_or_null("ResidenceWorld")
		if rw_spot != null and rw_spot.has_method("named_day_spot"):
			return rw_spot.call("named_day_spot", actor_id) as Vector3
		var base: Vector3 = _anchors.get("six_door_pos", Vector3(-14, 0, -30))
		var idx_map: Dictionary = {"eg_zhang": 0, "eg_li": 1, "eg_zhao": 2, "eg_zhou": 3, "eg_chen": 4, "eg_wang": 5, "eg_liu": 6, "eg_sun": 7}
		var idx_i: int = int(idx_map.get(actor_id, 0))
		var off_z: float = (float(idx_i) - 3.5) * 1.35
		var out_x: float = 0.4 + float(idx_i % 3) * 0.9
		var w: Vector3 = base + Vector3(out_x * signf(base.x) * 0.2, 0.0, off_z)
		if absf(base.x) < 12.0:
			w.x = base.x + (0.5 + float(idx_i % 3) * 1.0)
		else:
			w.x = base.x + signf(base.x) * (0.2 + float(idx_i % 2) * 1.2)
		return _pick_person_spot(w)
	if actor_id.begins_with("al_"):
		var ts: Vector3 = _anchors.get("tailor_shop_pos", Vector3(-7, 0, -20))
		var dz_a: float = -2.6 if actor_id == "al_lan" else 2.8
		return _pick_person_spot(ts + Vector3(signf(ts.x) * 0.8, 0.0, dz_a))
	if actor_id.begins_with("nm_"):
		var ns: Vector3 = _anchors.get("night_stalls_pos", Vector3(19, 0, -56))
		var offsets_nm: Dictionary = {"nm_zhang": Vector3(-3.8, 0, -1.5), "nm_zhou": Vector3(-5.2, 0, 2.4), "nm_chair": Vector3(3.8, 0, -2.2), "nm_officer": Vector3(-3.6, 0, 2.0)}
		var o_nm: Vector3 = offsets_nm.get(actor_id, Vector3(0, 0, 4.0)) as Vector3
		return _pick_person_spot(ns + o_nm)
	return _pick_person_spot(_anchors.get("meeting_center", Vector3(0, 0, 0)))


func _actor_visual(actor_id: String) -> Dictionary:
	# 返回 {file, h, palette}：按人物年龄性别与性格配专属服色与发色（老人灰发、角色辨识度高）
	var is_f: bool = actor_id in ["eg_zhang", "eg_zhao", "eg_sun", "al_lan"]
	var elder: bool = actor_id in ["eg_zhang", "eg_li", "eg_zhao", "eg_liu", "nm_zhang", "nm_chair", "al_father"]
	var file_s: String = "char_female_casual.glb" if is_f else ("char_male_longsleeve.glb" if actor_id in ["eg_wang", "nm_officer", "al_father"] else "char_male_casual.glb")
	var p: Dictionary = STYLE.make_palette(abs(actor_id.hash()) % 53, is_f)
	var h_v: float = 1.66
	if elder:
		p["c_hair"] = Color(0.78, 0.77, 0.74)
		h_v = 1.56
	if actor_id == "eg_zhang":
		p["c_top"] = Color(0.48, 0.30, 0.36)
		h_v = 1.53
	elif actor_id == "al_lan":
		p["c_top"] = Color(0.30, 0.54, 0.58)
		p["c_hair"] = Color(0.16, 0.13, 0.12)
		h_v = 1.65
	elif actor_id == "eg_li":
		p["c_top"] = Color(0.36, 0.32, 0.24)
	elif actor_id == "eg_liu":
		p["c_top"] = Color(0.26, 0.34, 0.46)
	return {"file": file_s, "h": h_v, "palette": p}


func _spawn_avatars() -> void:
	for c in avatars_root.get_children():
		c.queue_free()
	_rigs.clear()
	var ids: Array = Society.actors.keys()
	ids.sort()
	for id_v in ids:
		var aid: String = str(id_v)
		var vis: Dictionary = _actor_visual(aid)
		var rig: Node3D = AvatarRig.new()
		rig.name = "Named_" + aid
		avatars_root.add_child(rig)
		rig.call("setup", aid, str(vis["file"]), float(vis["h"]), vis["palette"] as Dictionary, _font)
		var hp: Vector3 = _home_for_actor(aid)
		rig.set("home_pos", hp)
		rig.global_position = hp
		rig.rotation.y = float(abs(aid.hash()) % 628) * 0.01
		_rigs[aid] = rig
	_on_state_changed()


# ---------------------------------------------------------------------------
# 3D 世界构件（Geo 合并少量面，控制 DC）
# ---------------------------------------------------------------------------
func _mat(key: String, col: Color, rough: float = 0.7, metal: float = 0.0, emit_e: float = 0.0, alpha_transparent: bool = false) -> StandardMaterial3D:
	if _mat_cache.has(key):
		return _mat_cache[key] as StandardMaterial3D
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	if alpha_transparent:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color.a = col.a
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if emit_e > 0.0:
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = emit_e
	_mat_cache[key] = m
	return m


func _build_geo_mesh(parent: Node3D, name_s: String, geo: Geo, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = name_s
	mi.mesh = geo.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if mat.get("transparency") != BaseMaterial3D.TRANSPARENCY_DISABLED else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi


func _rebuild_elevator(spec: Dictionary) -> void:
	for c in world_root.get_children():
		if str(c.name).begins_with("ElevatorRig"):
			world_root.remove_child(c)
			c.queue_free()
	var stage_s: String = str(spec.get("stage", "none"))
	if stage_s in ["none", "cleared"]:
		return
	var prog: float = clampf(float(spec.get("progress", 0.0)), 0.0, 1.0)
	var bucket: String = str(int(prog * 8.0))
	var root_n := Node3D.new()
	root_n.name = "ElevatorRig"
	var pos: Vector3 = _anchors.get("six_elevator_pos", Vector3(-16, 0, -30))
	var side: float = float((_anchors.get("six_front_dir", Vector2(1, 0)) as Vector2).x)
	root_n.position = Vector3(pos.x, Config.GROUND_Y, pos.z)
	# 模型局部 +X 指向远离建筑朝街外一侧（旋转 0 或 PI）
	root_n.rotation.y = 0.0 if side > 0.0 else PI
	world_root.add_child(root_n)

	var metal_geo := Geo.new()
	var wall_geo := Geo.new()
	var warn_geo := Geo.new()
	var glass_geo := Geo.new()
	var glow_geo := Geo.new()

	if stage_s == "approved":
		# 筹备公示：公示栏牌与四角放线桩
		metal_geo.box(Vector3(0.0, 0.6, 0.0), Vector3(0.08, 1.2, 0.08))
		wall_geo.box(Vector3(0.0, 1.2, 0.0), Vector3(1.5, 0.85, 0.06))
		warn_geo.box(Vector3(0.0, 1.2, 0.035), Vector3(1.36, 0.72, 0.02))
		_build_geo_mesh(root_n, "Solid", metal_geo, _mat("m_steel", Color(0.38, 0.42, 0.46), 0.45, 0.5))
		_build_geo_mesh(root_n, "Board", wall_geo, _mat("m_wood", Color(0.56, 0.42, 0.28), 0.8))
		_build_geo_mesh(root_n, "Paper", warn_geo, _mat("m_paper", Color(0.92, 0.93, 0.88), 0.9))
		_add_world_label(root_n, "六号楼加梯筹备公示", Vector3(0, 1.95, 0), Color(1.0, 0.88, 0.5))
		return

	var shaft_h: float = 0.0
	if stage_s == "stalled":
		# 烂尾基坑 + 锈色残架 + 警示围挡
		wall_geo.box(Vector3(0, 0.02, 0), Vector3(2.4, 0.06, 2.6))
		var water_geo := Geo.new()
		water_geo.box(Vector3(0, 0.05, 0), Vector3(1.7, 0.02, 1.9))
		_build_geo_mesh(root_n, "Water", water_geo, _mat("m_stagnant", Color(0.18, 0.24, 0.20, 0.95), 0.15))
		shaft_h = 2.2
		_scaffold_geo(metal_geo, shaft_h, true)
		# 警示围挡一圈（前侧留缺口）
		for sx in [-1.35, 1.35]:
			warn_geo.box(Vector3(sx, 0.55, 0.0), Vector3(0.06, 0.1, 3.2))
			warn_geo.box(Vector3(sx, 0.25, 0.0), Vector3(0.04, 0.04, 3.2))
		warn_geo.box(Vector3(0.0, 0.55, 1.6), Vector3(2.8, 0.1, 0.06))
		warn_geo.box(Vector3(0.0, 0.55, -1.6), Vector3(2.8, 0.1, 0.06))
		_build_geo_mesh(root_n, "Metal", metal_geo, _mat("m_rust", Color(0.46, 0.29, 0.19), 0.8, 0.2))
		_build_geo_mesh(root_n, "Pit", wall_geo, _mat("m_pit", Color(0.20, 0.19, 0.17), 0.95))
		_build_geo_mesh(root_n, "Warn", warn_geo, _mat("m_warn", Color(0.95, 0.45, 0.12), 0.55))
		_add_world_label(root_n, "停工待整改", Vector3(1.6, 1.7, 1.4), Color(1.0, 0.62, 0.36))
		return

	# approved -> construction / installed
	if stage_s == "construction":
		# 脚手架骨架 + 已浇筑至一定高度的井道核心
		shaft_h = clampf(prog, 0.05, 1.0) * 15.2
		_scaffold_geo(metal_geo, maxf(shaft_h + 1.2, 3.5), false)
		wall_geo.box(Vector3(0, shaft_h * 0.5, 0), Vector3(1.55, maxf(shaft_h, 0.8), 1.65))
		# 施工围挡网色带
		for level_y in range(1, int(shaft_h) + 1, 3):
			warn_geo.box(Vector3(0.0, float(level_y), 1.05), Vector3(2.3, 0.08, 0.04))
		_build_geo_mesh(root_n, "ShaftCore", wall_geo, _mat("m_concrete", Color(0.68, 0.67, 0.63), 0.88))
		_build_geo_mesh(root_n, "Scaffold", metal_geo, _mat("m_scaf", Color(0.58, 0.62, 0.66), 0.42, 0.65))
		_build_geo_mesh(root_n, "Bands", warn_geo, _mat("m_green_band", Color(0.22, 0.62, 0.38), 0.6))
		_add_world_label(root_n, "施工中 %d%%" % int(roundf(prog * 100.0)), Vector3(1.55, 1.9, 1.1), Color(1.0, 0.9, 0.55))
		return

	# installed：完整玻璃幕墙电梯井 + 金属竖梃楼层线 + 顶层机房 + 入户连廊 + 底座台阶 + 暖光灯带
	var H: float = 15.6
	glass_geo.box(Vector3(0, H * 0.5, 0), Vector3(1.62, H, 1.72))
	# 四角立柱
	for cx_s in [-0.83, 0.83]:
		for cz_s in [-0.88, 0.88]:
			metal_geo.box(Vector3(cx_s, H * 0.5, cz_s), Vector3(0.1, H, 0.1))
	# 楼层水平横梁（6 层约每 2.6m 一层）+ 入户连廊（朝建筑 -X 方向延伸回墙面）
	for fl in range(6):
		var ly: float = 0.25 + float(fl) * 2.6
		metal_geo.box(Vector3(0, ly, 0), Vector3(1.76, 0.12, 1.84))
		# 每层朝建筑一侧连廊梁（局部 -X 朝向楼体）
		metal_geo.box(Vector3(-1.15, ly, 0), Vector3(0.9, 0.1, 1.3))
		wall_geo.box(Vector3(-1.15, ly - 1.2, 0), Vector3(0.04, 2.1, 1.1))
	# 顶部机房层盖板与挑檐
	metal_geo.box(Vector3(0, H + 0.12, 0), Vector3(2.05, 0.22, 2.05))
	wall_geo.box(Vector3(0, H + 0.42, 0), Vector3(1.5, 0.38, 1.5))
	# 底部门厅台阶与无障碍坡道台（朝 +X 朝街一侧开门）
	wall_geo.box(Vector3(0.95, 0.09, 0), Vector3(0.75, 0.18, 1.8))
	glow_geo.box(Vector3(0, H + 0.26, 0.0), Vector3(1.9, 0.06, 1.9))
	glow_geo.box(Vector3(0.85, 1.3, 0), Vector3(0.04, 2.2, 1.2))

	_build_geo_mesh(root_n, "Glass", glass_geo, _mat("m_glass", Color(0.58, 0.82, 0.92, 0.42), 0.12, 0.2, 0.0, true))
	_build_geo_mesh(root_n, "Frame", metal_geo, _mat("m_alu", Color(0.78, 0.80, 0.83), 0.32, 0.75))
	_build_geo_mesh(root_n, "Bridge", wall_geo, _mat("m_corr", Color(0.78, 0.84, 0.88, 0.55), 0.2, 0.1, 0.0, true))
	_build_geo_mesh(root_n, "Glow", glow_geo, _mat("m_warm_glow", Color(1.0, 0.86, 0.58), 0.5, 0.0, 1.6))
	_add_world_label(root_n, "电梯竣工启用", Vector3(1.55, 1.9, 1.1), Color(0.72, 1.0, 0.78))
	# 给建好的实体电梯井加物理碰撞体（玩家不会穿墙走进玻璃井道）
	if root_n.get_node_or_null("StaticBody3D") == null:
		var sb := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(1.85, H, 1.95)
		cs.shape = bs
		cs.position = Vector3(0, H * 0.5, 0)
		sb.add_child(cs)
		root_n.add_child(sb)


func _scaffold_geo(g: Geo, h: float, sparse: bool) -> void:
	# 四角立杆与外挑架横杆
	for x_s in [-1.05, 1.05]:
		for z_s in [-1.08, 1.08]:
			g.box(Vector3(x_s, h * 0.5, z_s), Vector3(0.07, h, 0.07))
	var step_y: float = 1.8 if sparse else 2.2
	var y_cur: float = step_y
	while y_cur <= h:
		g.box(Vector3(0, y_cur, 1.08), Vector3(2.2, 0.06, 0.06))
		g.box(Vector3(0, y_cur, -1.08), Vector3(2.2, 0.06, 0.06))
		g.box(Vector3(1.05, y_cur, 0), Vector3(0.06, 0.06, 2.2))
		g.box(Vector3(-1.05, y_cur, 0), Vector3(0.06, 0.06, 2.2))
		y_cur += step_y


func _add_world_label(parent: Node3D, text_s: String, pos_l: Vector3, col: Color) -> void:
	var l := Label3D.new()
	l.text = text_s
	l.font = _font
	l.font_size = 30
	l.pixel_size = 0.0075
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.modulate = col
	l.outline_size = 8
	l.position = pos_l
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(l)


func _rebuild_night_stalls(spec: Dictionary) -> void:
	for c in world_root.get_children():
		if str(c.name).begins_with("NightStalls"):
			world_root.remove_child(c)
			c.queue_free()
	if not bool(spec.get("visible", false)):
		return
	var purifier: bool = bool(spec.get("purifier", false))
	var crowd: float = float(spec.get("crowd", 0.8))
	var root_n := Node3D.new()
	root_n.name = "NightStalls"
	root_n.position = _anchors.get("night_stalls_pos", Vector3(19.5, 0, -56.0))
	world_root.add_child(root_n)
	var wood_g := Geo.new()
	var red_g := Geo.new()
	var blue_g := Geo.new()
	var lamp_g := Geo.new()
	var pipe_g := Geo.new()
	var xs: Array = [-2.1, 0.0, 2.1]
	for i in range(xs.size()):
		if float(i) / maxf(float(xs.size()), 1.0) > crowd + 0.15 and i == 2:
			continue
		var sx: float = float(xs[i])
		wood_g.box(Vector3(sx, 0.45, 0), Vector3(1.6, 0.9, 0.95))
		for px in [sx - 0.72, sx + 0.72]:
			wood_g.box(Vector3(px, 1.15, -0.42), Vector3(0.05, 2.2, 0.05))
			wood_g.box(Vector3(px, 1.15, 0.42), Vector3(0.05, 2.2, 0.05))
		if i % 2 == 0:
			red_g.box(Vector3(sx, 2.28, 0), Vector3(1.9, 0.12, 1.45))
		else:
			blue_g.box(Vector3(sx, 2.28, 0), Vector3(1.9, 0.12, 1.45))
		lamp_g.box(Vector3(sx - 0.6, 2.02, 0.62), Vector3(0.2, 0.28, 0.2))
		lamp_g.box(Vector3(sx + 0.6, 2.02, 0.62), Vector3(0.2, 0.28, 0.2))
		if purifier:
			# 银色集烟罩 + 向上排烟管
			pipe_g.box(Vector3(sx, 1.86, -0.1), Vector3(1.3, 0.3, 0.85))
			pipe_g.box(Vector3(sx, 3.1, -0.1), Vector3(0.32, 2.3, 0.32))
	_build_geo_mesh(root_n, "Counters", wood_g, _mat("m_stall_wood", Color(0.52, 0.36, 0.23), 0.8))
	_build_geo_mesh(root_n, "CanopyRed", red_g, _mat("m_can_red", Color(0.78, 0.22, 0.20), 0.7))
	_build_geo_mesh(root_n, "CanopyBlue", blue_g, _mat("m_can_blue", Color(0.20, 0.42, 0.70), 0.7))
	_build_geo_mesh(root_n, "Lanterns", lamp_g, _mat("m_stall_lamp", Color(1.0, 0.68, 0.24), 0.4, 0.0, 2.4))
	if purifier:
		_build_geo_mesh(root_n, "Pipes", pipe_g, _mat("m_alu_pipe", Color(0.76, 0.79, 0.82), 0.28, 0.8))
	_add_world_label(root_n, "烟火夜市（已装净化）" if purifier else "巷口烟火夜市", Vector3(0, 3.3, 0), Color(1.0, 0.84, 0.55))


func _rebuild_tailor_banner(spec: Dictionary) -> void:
	for c in world_root.get_children():
		if str(c.name).begins_with("TailorBanner"):
			world_root.remove_child(c)
			c.queue_free()
	if not bool(spec.get("visible", false)):
		return
	var reborn: bool = bool(spec.get("reborn", false))
	var root_n := Node3D.new()
	root_n.name = "TailorBanner"
	var ts: Vector3 = _anchors.get("tailor_shop_pos", Vector3(-7, 0, -20))
	root_n.position = Vector3(ts.x, Config.GROUND_Y, ts.z)
	world_root.add_child(root_n)
	var frame_g := Geo.new()
	var cloth_g := Geo.new()
	var flower_g := Geo.new()
	# 绑在店铺外侧街面上的落地招牌旗架与花盆（不压原有店铺几何，放在店铺外 1.6m 处侧边）
	var sx_off: float = -signf(ts.x) * 1.4
	frame_g.box(Vector3(sx_off, 1.2, -3.3), Vector3(0.07, 2.4, 0.07))
	frame_g.box(Vector3(sx_off, 2.3, -2.65), Vector3(0.06, 0.06, 1.4))
	cloth_g.box(Vector3(sx_off, 1.55, -2.65), Vector3(0.04, 1.4, 1.2))
	if reborn:
		flower_g.box(Vector3(sx_off, 0.22, -1.7), Vector3(0.42, 0.42, 0.42))
		flower_g.box(Vector3(sx_off, 0.22, -3.6), Vector3(0.42, 0.42, 0.42))
	_build_geo_mesh(root_n, "BannerFrame", frame_g, _mat("m_bamboo", Color(0.60, 0.45, 0.27), 0.8))
	_build_geo_mesh(root_n, "BannerCloth", cloth_g, _mat("m_banner_new" if reborn else "m_banner_cloth", Color(0.18, 0.52, 0.54) if reborn else Color(0.42, 0.36, 0.58), 0.85))
	if reborn:
		_build_geo_mesh(root_n, "Flowers", flower_g, _mat("m_flower_red", Color(0.88, 0.34, 0.38), 0.7))
	_add_world_label(root_n, "老林布庄·阿岚手作" if reborn else "锦绣布庄", Vector3(sx_off, 2.75, -2.65), Color(1.0, 0.9, 0.7))


# ---------------------------------------------------------------------------
# 议事会现场围坐与板凳圈
# ---------------------------------------------------------------------------
func _build_meeting_stools() -> void:
	for c in meeting_props.get_children():
		c.queue_free()
	var g := Geo.new()
	var center: Vector3 = _anchors.get("meeting_center", Vector3(-12, 0, -36))
	var n_seats: int = 8
	for i in range(n_seats):
		var a: float = TAU * float(i) / float(n_seats)
		var p_st: Vector3 = center + Vector3(cos(a), 0.0, sin(a)) * 2.9
		g.box(Vector3(p_st.x - center.x, 0.165, p_st.z - center.z), Vector3(0.45, 0.33, 0.45))
	# 中间一张小方桌与一壶茶
	g.box(Vector3(0, 0.34, 0), Vector3(1.05, 0.08, 1.05))
	g.box(Vector3(0, 0.16, 0), Vector3(0.5, 0.3, 0.5))
	g.box(Vector3(0, 0.44, 0), Vector3(0.18, 0.14, 0.18))
	var mi := _build_geo_mesh(meeting_props, "Stools", g, _mat("m_stool_bamboo", Color(0.62, 0.46, 0.28), 0.85))
	meeting_props.position = center
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _building_boxes() -> Array:
	var out_b: Array = []
	for e_b in Placement.all_occupied():
		out_b.append((e_b as Dictionary)["box"] as AABB)
	return out_b


func _sightline_clear(from_p: Vector3, to_p: Vector3) -> bool:
	for b_it in _building_boxes():
		var bb: AABB = (b_it as AABB).grow(0.2)
		if bb.intersects_segment(from_p, to_p) != null:
			return false
	return true


func _find_meeting_spot(want: Vector3) -> Vector3:
	var candidates: Array[Vector3] = []
	for rad in [0.0, 3.0, 6.0, 10.0, 15.0, 22.0]:
		for k in range(16):
			var a: float = TAU * float(k) / 16.0
			var c: Vector3 = want + Vector3(cos(a) * rad, 0.0, sin(a) * rad)
			if absf(c.x) < 3.0:
				continue
			if not Placement.is_free_actor(Placement.box_at(Vector3(c.x, Config.GROUND_Y + 0.8, c.z), Vector3(6.6, 1.6, 6.6))):
				continue
			var seats_ok: bool = true
			for si in range(8):
				var sa: float = TAU * float(si) / 8.0
				var sp: Vector3 = c + Vector3(cos(sa) * 2.9, 0, sin(sa) * 2.9)
				if not Placement.is_free_actor(Placement.box_at(Vector3(sp.x, Config.GROUND_Y + 0.4, sp.z), Vector3(0.6, 0.8, 0.6))):
					seats_ok = false
					break
			if not seats_ok:
				continue
			candidates.append(c)
	for cand_c in candidates:
		var cam_pos_c: Vector3 = cand_c + Vector3(sin(0.55) * 11.5, 8.2, cos(0.55) * 11.5)
		if _sightline_clear(cam_pos_c, cand_c + Vector3(0, 0.8, 0)):
			return cand_c
	return candidates[0] if candidates.size() > 0 else _find_free_center(want, 3.2)


func _on_meeting_changed(active: bool, scenario_id: String) -> void:
	meeting_props.visible = active
	if active:
		var sid: String = scenario_id
		if not Society.scenario_specs.has(sid):
			return
		var voter_ids: Array = Society.scenario_specs[sid]["actor_ids"] as Array
		var center: Vector3 = _meeting_center_for_scenario(sid)
		meeting_props.position = center
		# 若当前在场景内没有 voters（跨场景备用），跳过
		var prev_cam: Camera3D = get_viewport().get_camera_3d()
		if prev_cam != null and prev_cam != meeting_cam:
			_prev_cam = prev_cam
		var n_cnt: int = maxi(voter_ids.size(), 1)
		for i in range(voter_ids.size()):
			var aid: String = str(voter_ids[i])
			if not _rigs.has(aid):
				continue
			var a_ang: float = TAU * float(i) / float(n_cnt)
			# 坐姿节点脚下位置略偏向桌心，髋部落座在矮凳面高度
			# 坐姿髋部在节点局部后方约 0.214m：节点原点放在凳心朝桌心前 0.22m 处，屁股恰好落在凳面中心
			var seat: Vector3 = center + Vector3(cos(a_ang), 0.0, sin(a_ang)) * 2.68 + Vector3(0, 0.012, 0)
			var rig: Node3D = _rigs[aid]
			rig.set("seat_pos", seat)
			rig.global_position = seat
			# 面向圆圈中心
			rig.rotation.y = atan2(center.x - seat.x, center.z - seat.z)
		# 站位圈外镜头俯看圆桌；注视点略向右偏使 3D 圆圈落在屏幕左半边（右侧留给议事出牌面板）
		var cam_off := Vector3(sin(0.55) * 11.5, 8.2, cos(0.55) * 11.5)
		var cam_p: Vector3 = center + cam_off
		meeting_cam.global_position = cam_p
		var fwd_d: Vector3 = (center - cam_p).normalized()
		var right_d: Vector3 = fwd_d.cross(Vector3.UP).normalized()
		meeting_cam.look_at(center + Vector3(0, 0.6, 0) + right_d * 3.6, Vector3.UP)
		meeting_cam.current = true
	else:
		# 复位回家/当前生活位置并交还相机
		for aid_k in _rigs.keys():
			var r: Node3D = _rigs[aid_k]
			var hp: Vector3 = _home_for_actor(str(aid_k))
			if str(aid_k) == "eg_zhang" and bool((Society.actors.get(aid_k, {}) as Dictionary).get("custom_tags", {}).get("downstairs", false)):
				hp = _sunny_spot()
			r.set("home_pos", hp)
		if meeting_cam != null:
			meeting_cam.current = false
		if _prev_cam != null and is_instance_valid(_prev_cam):
			_prev_cam.current = true
		else:
			GameState.set_view(GameState.view_mode)


func _meeting_center_for_scenario(sid: String) -> Vector3:
	if sid == "night_market":
		var ns: Vector3 = _anchors.get("night_stalls_pos", Vector3(19, 0, -56))
		return _find_free_center(ns + Vector3(-7.0, 0, 4.0), 3.2)
	return _anchors.get("meeting_center", Vector3(-14, 0, -36))


func _sunny_spot() -> Vector3:
	var c: Vector3 = _anchors.get("meeting_center", Vector3(-14, 0, -36))
	return _pick_person_spot(c + Vector3(2.2, 0.0, 2.0))


# ---------------------------------------------------------------------------
# 帧更新与可见性（FP 下可见，TOP 下隐藏零 DC）
# ---------------------------------------------------------------------------
func _process(delta: float) -> void:
	var fp_mode: bool = GameState.view_mode == GameState.ViewMode.FP and not GameState.inspector_open
	if avatars_root != null:
		avatars_root.visible = fp_mode or bool(Society.meeting.get("active", false))
	if world_root != null:
		world_root.visible = fp_mode or bool(Society.meeting.get("active", false))
	if meeting_props != null and bool(Society.meeting.get("active", false)):
		meeting_props.visible = true
	elif meeting_props != null:
		meeting_props.visible = false

	var player: Node3D = get_parent().get_node_or_null("Player") as Node3D
	var p_pos: Vector3 = player.global_position if player != null else Vector3(0, 0, 0)
	var in_meet: bool = bool(Society.meeting.get("active", false))
	var cam: Camera3D = get_viewport().get_camera_3d()
	var cam_pos: Vector3 = cam.global_position if cam != null else p_pos

	for aid in _rigs.keys():
		var rig: Node3D = _rigs[aid]
		if not Society.actors.has(aid):
			rig.visible = false
			continue
		var a: Dictionary = Society.actors[aid]
		var hp_target: Vector3 = r_home_target(str(aid))
		var aid_s: String = str(aid)
		var was_ind: bool = bool(_named_indoors.get(aid_s, false))
		var guest_on: bool = _door_guest_active.has(aid_s)
		var rw_n: Node = get_parent().get_node_or_null("ResidenceWorld")
		var want_home: bool = false
		if not in_meet and not guest_on and rw_n != null and rw_n.has_method("should_named_be_home"):
			want_home = bool(rw_n.call("should_named_be_home", aid_s))
		if in_meet and was_ind:
			rig.global_position = rig.get("seat_pos") as Vector3
		_named_indoors[aid_s] = want_home
		var mood_s: String = "%s · %s" % [str(a["name"]), CharacterMood.mood_tag(a)]
		if a["id"] == "eg_zhang" and bool((a["custom_tags"] as Dictionary).get("downstairs", false)) and str((Society.scenario_states.get("elevator_6", {}) as Dictionary).get("stage", "")) == "installed":
			mood_s = str(a["name"]) + " · 下楼晒太阳了"
		if want_home:
			if rw_n != null:
				var uw: Dictionary = rw_n.call("unit_for_person", "act:" + aid_s) as Dictionary
				if not uw.is_empty():
					rig.global_position = uw["indoor_pos"] as Vector3
			rig.set("indoors_hidden", true)
			rig.call("tick_rig", delta, p_pos, false, false, mood_s, false, Society.sim_paused)
			continue
		rig.set("indoors_hidden", false)
		if guest_on:
			var gp: Vector3 = _door_guest_active[aid_s] as Vector3
			if not _door_guest_origin.has(aid_s):
				_door_guest_origin[aid_s] = rig.get("home_pos") as Vector3
			rig.global_position = gp
			rig.set("home_pos", gp)
		elif was_ind:
			if rw_n != null:
				var uo: Dictionary = rw_n.call("unit_for_person", "act:" + aid_s) as Dictionary
				if not uo.is_empty():
					var udo: Vector2 = uo["door_pos"] as Vector2
					rig.global_position = Vector3(udo.x, Config.GROUND_Y, udo.y)
			if not in_meet:
				rig.set("home_pos", hp_target)
		elif not in_meet and not guest_on:
			var cur_h: Vector3 = rig.get("home_pos") as Vector3
			if cur_h.distance_to(hp_target) > 0.5:
				rig.set("home_pos", hp_target)
		rig.call("tick_rig", delta, p_pos, fp_mode and not in_meet, in_meet, mood_s, bool(a.get("present", true)), Society.sim_paused)

	if in_meet:
		# 议事期间把闲逛的普通路人温和请到圆圈外，避免穿过议事桌
		var npc_node: Node = get_parent().get_node_or_null("NPCs")
		if npc_node != null and npc_node.get("_humans") is Array:
			var mc: Vector3 = _meeting_center_for_scenario(str(Society.meeting.get("scenario_id", "elevator_6")))
			for h_it in (npc_node.get("_humans") as Array):
				var hd: Dictionary = h_it as Dictionary
				if not bool(hd.get("active", true)) or bool(hd.get("ghost", false)):
					continue
				var hp2: Vector2 = hd["pos"] as Vector2
				var d_c: float = hp2.distance_to(Vector2(mc.x, mc.z))
				if d_c < 5.4 and d_c > 0.01:
					var dir_p: Vector2 = (hp2 - Vector2(mc.x, mc.z)) / d_c
					var push_p: Vector2 = Vector2(mc.x, mc.z) + dir_p * 5.6
					if bool(npc_node.call("_actor_free", push_p)):
						hd["pos"] = push_p

	# 施工进度持续变化时按 1/8 桶刷新施工井道高度（不做每帧重建）
	if Society.world_objects.has("elevator_main"):
		var es: Dictionary = Society.world_objects["elevator_main"]
		if str(es.get("stage", "")) == "construction":
			var bk_s: String = "constr_" + str(int(float(es.get("progress", 0.0)) * 8.0))
			if _prop_cache_key != bk_s:
				_prop_cache_key = bk_s
				_rebuild_elevator(es)


func r_home_target(aid: String) -> Vector3:
	if aid == "eg_zhang" and bool((Society.actors.get(aid, {}) as Dictionary).get("custom_tags", {}).get("downstairs", false)):
		return _sunny_spot()
	return _home_for_actor(aid)



func _on_state_changed() -> void:
	var wo: Dictionary = Society.world_objects
	var e_part: Dictionary = wo.get("elevator_main", {"stage": "none"}) as Dictionary
	_rebuild_elevator(e_part)
	if wo.has("night_stalls"):
		_rebuild_night_stalls(wo["night_stalls"] as Dictionary)
	if wo.has("tailor_banner"):
		_rebuild_tailor_banner(wo["tailor_banner"] as Dictionary)
	emit_signal("world_props_synced")




func named_avatar_count() -> int:
	# 持久存在的具名街坊实体数（在家屋内或在外街面都计入；是否在场由 present 字段控制）
	var c: int = 0
	for k in _rigs.keys():
		if Society.actors.has(k) and bool((Society.actors[k] as Dictionary).get("present", true)):
			c += 1
	return c


func has_world_prop() -> bool:
	return world_root != null and world_root.get_child_count() > 0


func actor_world_position(actor_id: String) -> Vector3:
	if _rigs.has(actor_id):
		return (_rigs[actor_id] as Node3D).global_position
	return Vector3.ZERO


# 供 Interaction 系统查询最近可深聊具名街坊
func nearest_actor_interaction(player_pos: Vector3, max_dist: float = 2.8) -> Dictionary:
	if GameState.view_mode != GameState.ViewMode.FP:
		return {}
	var p2 := Vector2(player_pos.x, player_pos.z)
	var best_id: String = ""
	var best_d: float = max_dist
	for aid in _rigs.keys():
		if not Society.actors.has(aid) or not bool((Society.actors[aid] as Dictionary).get("present", true)):
			continue
		var r: Node3D = _rigs[aid]
		if r.get("indoors_hidden") == true or bool(_named_indoors.get(str(aid), false)):
			continue
		var d: float = p2.distance_to(Vector2(r.global_position.x, r.global_position.z))
		if d < best_d:
			best_d = d
			best_id = str(aid)
	if best_id == "":
		return {}
	return {"actor_id": best_id, "name": str((Society.actors[best_id] as Dictionary)["name"]), "dist": best_d}


# 供 UI/测试调用：把玩家传送到某位具名街坊附近方便直接体验（不压建筑）
func teleport_player_near_actor(actor_id: String, player: CharacterBody3D) -> bool:
	if not _rigs.has(actor_id) or player == null:
		return false
	var p: Vector3 = (_rigs[actor_id] as Node3D).global_position
	var stand_p: Vector3 = p + Vector3(0.0, 0.0, 1.8)
	if absf(p.x) > 4.5:
		# 放在靠近街心一侧的空处
		stand_p = p + Vector3(-signf(p.x) * 1.6, 0.0, 0.0)
	if not _box_free_ground(stand_p, Vector3(0.7, 2.0, 0.7)):
		stand_p = p + Vector3(0.0, 0.0, -1.8)
	player.teleport_to(Vector3(stand_p.x, Config.GROUND_Y + 0.1, stand_p.z), Vector3(p.x, Config.GROUND_Y + 1.2, p.z))
	return true



func _on_talk_requested(actor_id: String) -> void:
	if ui_layer != null and ui_layer.has_method("open_talk"):
		ui_layer.call("open_talk", actor_id)


func _on_ambient_talk_requested(citizen_index: int) -> void:
	if ui_layer != null and ui_layer.has_method("open_citizen"):
		ui_layer.call("open_citizen", citizen_index)


func _on_chat_hub_requested() -> void:
	if ui_layer != null and ui_layer.has_method("open_chat_directory"):
		ui_layer.call("open_chat_directory")

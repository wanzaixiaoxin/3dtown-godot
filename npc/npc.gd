# ref: GF6 | NPC：全部真实 GLB 人物（骨骼动画）+ 行为状态机 + 动物
# 引擎: Godot 4.7.2-stable
# 行为：店主（站柜 / 吆喝 / 整理货物 / 迎客）、访客（漫步 / 逛店 / 交谈 / 歇脚）、
#       行旅与流动池（城门 → 沿路肩 → 步行街 → 逛店 → 另一城门）。
# 防穿模：NPC-NPC 分离力 + Placement.is_free_actor 避让 occupied + yaw 平滑转向 + 沿路网行走。
# 旧实现的问题：20 人以外是盒子拼的人；行为只有 waypoint 直线往返；traveler/flow 走直线穿楼；
# 没有 NPC 之间的避让（互相穿模）；动画只有 Idle/Walk 两态。
extends Node3D

@onready var _real_humans: Node3D = $RealHumans
@onready var _real_animals: Node3D = $RealAnimals

const ANIMAL_MODEL_POOL: Array[String] = [
	"Cow.glb", "Sheep.glb", "Pig.glb", "Horse.glb", "Pug.glb",
	"animal_fox.glb", "animal_bird.glb",
]
const ANIMAL_TARGET_H: Array[float] = [1.50, 1.10, 1.00, 1.80, 0.45, 0.60, 0.48]

# 每种模型的步态片段后缀 + 实测自然速度（模型单位/秒）。
# 数值来自 tools 探针：播放片段时蹄/爪在着地期相对身体的后退速度，
# 也就是这个片段被设计成的前进速度。移动速度由它反推，步态与速度永远一致。
# 旧实现 speed 写死 0.45~0.63 m/s、动画恒定 1.0 倍速，且 fox/bird 的 Walk 片段
# 根本没有关键帧（播了也是静止姿态）→ 牛在滑步、狐狸和鸟原地不动。
const ANIMAL_GAIT: Dictionary = {
	"Cow.glb":   {"walk": "Walk", "walk_v": 2.674, "run": "Run", "run_v": 5.765, "idle": "Idle"},
	"Sheep.glb": {"walk": "Walk", "walk_v": 2.674, "run": "Run", "run_v": 5.765, "idle": "Idle"},
	"Pig.glb":   {"walk": "Walk", "walk_v": 2.702, "run": "Run", "run_v": 6.002, "idle": "Idle"},
	"Horse.glb": {"walk": "WalkSlow", "walk_v": 2.335, "run": "Run", "run_v": 5.888, "idle": "Idle"},
	"Pug.glb":   {"walk": "Walk", "walk_v": 2.674, "run": "Run", "run_v": 5.765, "idle": "Idle"},
	# fox/bird 的 Walk/Idle 全是单关键帧（静止），只有 ArmatureAction* 有真动作
	"animal_fox.glb": {"walk": "ArmatureAction_001", "walk_v": 1.482,
		"run": "ArmatureAction_001", "run_v": 1.482, "idle": "ArmatureAction"},
}
# 鸟唯一的动作是扇翅（ArmatureAction），所以它飞而不是在地上走
const BIRD_FLAP: String = "ArmatureAction"

const MAX_DELTA: float = 0.05
const PARTS_PER_CRITTER: int = 6
# NPC 之间的最小间距：小于它就互相推开（防止两个人叠在一起）
const SEP_RADIUS: float = 0.64
const BODY_SIZE: Vector3 = Vector3(0.6, 1.8, 0.6)
# Man_Walk 片段 1.08s 一个步态周期，对应自然步速约 1.35 m/s；按实际速度缩放播放速率
const WALK_REF_SPEED: float = 1.35
# 超过这个距离直接不渲染（48 个 6-surface 骨骼角色，全量绘制不划算）
const VISIBLE_RANGE: float = 95.0
# 街心安全行走带：|x| <= 4.2 内没有骑楼柱（6.9）、花箱/长椅（5.45）、外摆摊（5.65）
const LANE_HALF: float = 4.2
const STREET_Z_MIN: float = -170.0
const STREET_Z_MAX: float = 170.0
# 骑楼样板段是相机主要看的区域：行人优先聚在这里，否则 48 人散在 340m 长的街上，
# 镜头里永远只有两三个人。
const HOT_Z_MIN: float = -106.0
const HOT_Z_MAX: float = -2.0
# 主干道（半宽 7m）外侧路肩：外侧车道占 4.3~6.2m，路肩 6.3~6.9m 正好走人
const ROAD_EDGE: float = 6.6
# 坐姿实测（tools 探针）：髋关节 y=0.461、膝 y=0.475、脚 y=0.019，
# 小腿在节点原点后方 0.014m。所以椅面顶高 0.365（大腿底面约 0.37）、节点放在椅心前 0.30m。
const SIT_LIFT: float = 0.0
const SIT_FORWARD: float = 0.30

# 四城门（与网页版 town.config.json 一致）：北 / 南 / 东 / 西
const GATES = [
	Vector2(0.0, 258.5), Vector2(0.0, -258.5),
	Vector2(258.5, 0.0), Vector2(-258.5, 0.0),
]

# 农场动物 / 小型兽的常驻区域：都落在中心区的大块空地上（旧值 (-18,18) 就在池塘里，
# (-22,10) 也在池边，动物直接在池子里走）
const ANIMAL_HOMES = [
	Vector2(-46.0, 25.0), Vector2(-66.0, 26.0),
	Vector2(46.0, 25.0), Vector2(66.0, 26.0),
	Vector2(-40.0, 78.0), Vector2(40.0, 78.0),
	Vector2(-70.0, 80.0), Vector2(70.0, 80.0),
]
const SMALL_HOMES = [
	Vector2(-24.0, 26.0), Vector2(24.0, 26.0),
	Vector2(-40.0, -82.0), Vector2(40.0, -82.0),
]
# 鸟的盘旋中心（池塘上空）与半径
const BIRD_ORBIT: Vector2 = Vector2(-12.0, 20.0)
const BIRD_ALT: float = 13.0
# 动物转向速率（弧度/秒）：走的是朝向而不是「直接朝目标平移」，转弯时步态才对得上
const CRITTER_TURN: float = 2.4
const CRITTER_BODY: Vector3 = Vector3(0.9, 0.8, 1.3)
const CRITTER_SEP: float = 1.3

var _humans: Array[Dictionary] = []
var _critters: Array[Dictionary] = []
var _time: float = 0.0
var _night_target: float = 0.0
var _night_amount: float = 0.0
var _speed_scale: float = 1.0
var _spawn_timer: float = 0.0
# 索引 -> {node, file, offset, anim, scale, gender}
var _human_nodes: Dictionary = {}
var _critter_nodes: Dictionary = {}
# AnimationPlayer 实例 id -> {idle, walk}（动物用）
var _anim_cache: Dictionary = {}
# AnimationPlayer 实例 id -> {idle, walk, run, standing, clapping, sitting}（人物用）
var _anim_maps: Dictionary = {}
# PedestrianStreet 提供的店铺位 / 长椅
var _shops: Array[Dictionary] = []
var _benches: Array[Dictionary] = []


func _ready() -> void:
	GameState.time_changed.connect(_on_time_changed)
	_night_target = 1.0 if GameState.current_time == "night" else 0.0
	_night_amount = _night_target
	_speed_scale = 1.0 - _night_amount * (1.0 - Config.NPC_NIGHT_SPEED_SCALE)
	_read_street()
	_build_humans()
	_build_critters()
	_build_real_npcs()
	_sync_all()


func _read_street() -> void:
	var parent: Node = get_parent()
	if parent == null:
		return
	var street: Node = parent.get_node_or_null("PedestrianStreet")
	if street == null:
		return
	var s: Variant = street.get("shops")
	if s is Array:
		_shops = s
	var b: Variant = street.get("benches")
	if b is Array:
		_benches = b
	print("NPC street shops=", _shops.size(), " benches=", _benches.size())


# ---------------------------------------------------------------------------
# 真实 GLB：48 个人全部用 char_*.glb（6 surface + 骨骼动画），动物轮换 7 种
# ---------------------------------------------------------------------------
func _build_real_npcs() -> void:
	if _real_humans == null or _real_animals == null:
		return
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = Config.CITY_SEED + 909
	for i in range(_humans.size()):
		var h: Dictionary = _humans[i]
		var file: String = Assets.HUMAN_MODELS[rng.randi_range(0, Assets.HUMAN_MODELS.size() - 1)]
		var target_h: float = 1.72 * float(h["scale"])
		# pbr_set 传空：人物必须保留 GLB 自带贴图与配色，
		# 传 "plaster" 会把角色 albedo 覆盖成米色墙面、normal 换成墙面法线。
		var node: Node3D = Assets.instance_model(file, _real_humans,
			Vector3(float(h["pos"].x), Config.GROUND_Y, float(h["pos"].y)),
			float(h["yaw"]), target_h, "")
		if node == null:
			print("NPC missing model ", file)
			continue
		node.name = "RealHuman_%d" % i
		var s: float = target_h / maxf(Assets.native_height(file), 0.001)
		var off: float = Assets.native_min_y(file) * s
		var ap: AnimationPlayer = node.find_child("AnimationPlayer", true, false) as AnimationPlayer
		_set_visible_range(node, VISIBLE_RANGE)
		_human_nodes[i] = {"node": node, "file": file, "offset": off, "anim": ap, "scale": s}

	for idx in range(_critters.size()):
		var c: Dictionary = _critters[idx]
		var pick: int
		if str(c["kind"]) == "small":
			pick = 4 + (idx % 2)
		elif str(c["kind"]) == "bird":
			pick = 6
		else:
			pick = idx % 4
		var afile: String = ANIMAL_MODEL_POOL[pick]
		var ah: float = ANIMAL_TARGET_H[pick] * float(c["scale"])
		var anode: Node3D = Assets.instance_model(afile, _real_animals,
			Vector3(float(c["pos"].x), Config.GROUND_Y, float(c["pos"].y)),
			float(c["yaw"]), ah, "")
		if anode == null:
			continue
		anode.name = "RealAnimal_%d" % idx
		var ascale: float = ah / maxf(Assets.native_height(afile), 0.001)
		var aoff: float = Assets.native_min_y(afile) * ascale
		var aap: AnimationPlayer = anode.find_child("AnimationPlayer", true, false) as AnimationPlayer
		_set_visible_range(anode, VISIBLE_RANGE)
		# 占地按模型实测尺寸算：牛身长 2.7m，旧的 0.9×1.3 固定框让它半个身子插进墙里
		var amb: AABB = Assets.measure(afile)
		var side: float = maxf(maxf(amb.size.x, amb.size.z) * ascale, 0.6) * 0.9
		c["body"] = Vector3(side, 0.8, side)
		# 步态自然速度换算到世界尺寸：模型单位/秒 × 实例缩放
		if str(c["kind"]) == "bird":
			c["nat_walk"] = 5.0
			c["nat_run"] = 5.0
		else:
			var gait: Dictionary = ANIMAL_GAIT.get(afile, {})
			c["nat_walk"] = float(gait.get("walk_v", 2.0)) * ascale
			c["nat_run"] = float(gait.get("run_v", 4.0)) * ascale
		_critter_nodes[idx] = {"node": anode, "file": afile, "offset": aoff, "anim": aap,
			"scale": ascale, "gait": ANIMAL_GAIT.get(afile, {})}
		_play_critter_anim(c, _critter_nodes[idx])
	print("NPC real_humans=", _human_nodes.size(), "/", _humans.size(),
		" real_animals=", _critter_nodes.size(), "/", _critters.size())


func _set_visible_range(node: Node, range_m: float) -> void:
	if node is GeometryInstance3D:
		var gi: GeometryInstance3D = node as GeometryInstance3D
		gi.visibility_range_end = range_m
		gi.visibility_range_end_margin = 15.0
		gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	for child in node.get_children():
		_set_visible_range(child, range_m)


# ---------------------------------------------------------------------------
# 人物动画：只用 HumanArmature|* 这套真动画。
# Armature|* 那套手臂旋转轨道只有 1 个关键帧且等于绑定姿势，播了也还是 T-pose。
# ---------------------------------------------------------------------------
func _anim_map(ap: AnimationPlayer, file: String) -> Dictionary:
	var key: int = ap.get_instance_id()
	if _anim_maps.has(key):
		return _anim_maps[key]
	var female: bool = file.to_lower().contains("female")
	var prefix: String = "HumanArmature|HumanArmature|" + ("Female_" if female else "Man_")
	var m: Dictionary = {}
	for a in ap.get_animation_list():
		if not a.begins_with(prefix):
			continue
		var low: String = a.to_lower()
		if low.ends_with("idle"):
			m["idle"] = a
		elif low.ends_with("walk"):
			m["walk"] = a
		elif low.ends_with("run"):
			m["run"] = a
		elif low.ends_with("standing"):
			m["standing"] = a
		elif low.ends_with("clapping"):
			m["clapping"] = a
		elif low.ends_with("sitting"):
			m["sitting"] = a
		var an: Animation = ap.get_animation(a)
		if an != null and an.loop_mode == Animation.LOOP_NONE:
			an.loop_mode = Animation.LOOP_LINEAR
	if not m.has("walk") and m.has("run"):
		m["walk"] = m["run"]
	_anim_maps[key] = m
	return m


func _play_human_anim(h: Dictionary, info: Dictionary) -> void:
	var ap: AnimationPlayer = info.get("anim") as AnimationPlayer
	if ap == null:
		return
	var m: Dictionary = _anim_map(ap, str(info["file"]))
	var clip_key: String = "idle"
	var speed: float = 1.0
	var st: String = str(h["state"])
	if st == "sit":
		clip_key = "sitting"
	elif st == "hail":
		clip_key = "clapping"
	elif bool(h["moving"]):
		clip_key = "walk"
		speed = clampf(float(h["speed"]) * float(h["speed_mul"]) * _speed_scale / WALK_REF_SPEED, 0.55, 1.6)
	elif st == "chat":
		# 交谈：大部分时间站着，偶尔拍手比划
		clip_key = "clapping" if fmod(_time * 0.22 + float(h["phase"]), 1.0) < 0.3 else "idle"
	elif st == "browse" or st == "greet":
		clip_key = "standing" if fmod(_time * 0.27 + float(h["phase"]), 1.0) < 0.45 else "idle"
	if not m.has(clip_key):
		clip_key = "idle"
	if not m.has(clip_key):
		return
	var clip: String = str(m[clip_key])
	if clip_key == "sitting":
		# Man_Sitting 是「坐下 → 保持坐姿 8s」，循环播放会每隔 8s 站起来一次。
		# 正常播放到坐稳（0.6s）就暂停，人就稳稳坐在长椅上。
		if ap.current_animation != clip:
			ap.play(clip, 0.25)
		elif ap.is_playing() and ap.current_animation_position >= 0.6:
			ap.pause()
		ap.speed_scale = 1.0
		return
	if ap.current_animation != clip:
		ap.play(clip, 0.3)
	ap.speed_scale = speed


# ---------------------------------------------------------------------------
# 动物动画：按「实测自然速度」反推播放速率，步态与移动速度永远一致。
# 片段自然速度 v_nat（模型单位/秒）× 实例缩放 = 世界自然速度；
# 播放速率 = 实际速度 / 世界自然速度，所以既不会滑步也不会原地踏步。
# ---------------------------------------------------------------------------
func _find_clip(ap: AnimationPlayer, suffix: String) -> String:
	for a in ap.get_animation_list():
		if a.ends_with("|" + suffix):
			return a
	return ""


func _play_critter_anim(c: Dictionary, info: Dictionary) -> void:
	var ap: AnimationPlayer = info.get("anim") as AnimationPlayer
	if ap == null:
		return
	var key: int = ap.get_instance_id()
	var is_bird: bool = str(c["kind"]) == "bird"
	var clip_key: String = "idle"
	var ref_v: float = 1.0
	var v: float = float(c["cur_speed"])
	var gait: Dictionary = info.get("gait", {}) as Dictionary
	if is_bird:
		clip_key = "flap"
		ref_v = float(c["nat_walk"])
	elif v > 0.06:
		if float(c["trot_t"]) > 0.0 and v > float(c["nat_walk"]) * 1.15:
			clip_key = "run"
			ref_v = float(c["nat_run"])
		else:
			clip_key = "walk"
			ref_v = float(c["nat_walk"])
	# 每个 AnimationPlayer 要按「片段用途」分别缓存：旧实现一个实例只存一条，
	# 站着播过 Idle 之后永远切不回 Walk。
	var cache_key: String = "%d_%s" % [key, clip_key]
	if not _anim_cache.has(cache_key):
		var suffix: String = BIRD_FLAP if is_bird else str(gait.get(clip_key, "Idle"))
		var found: String = _find_clip(ap, suffix)
		if found != "":
			var an: Animation = ap.get_animation(found)
			if an != null and an.loop_mode == Animation.LOOP_NONE:
				an.loop_mode = Animation.LOOP_LINEAR
		_anim_cache[cache_key] = found
	var clip: String = str(_anim_cache[cache_key])
	if clip == "":
		return
	if ap.current_animation != clip:
		ap.play(clip, 0.25)
	# 站立时按原速播；行走时播放速率 = 实际速度 / 片段自然速度
	ap.speed_scale = 1.0 if (not is_bird and v <= 0.06) else clampf(v / maxf(ref_v, 0.01), 0.45, 1.9)


func _on_time_changed(_preset: String) -> void:
	_night_target = 1.0 if GameState.current_time == "night" else 0.0


# ---------------------------------------------------------------------------
# 构建：店主 / 访客 / 行旅 / 流动池
# ---------------------------------------------------------------------------
func _add_human(role: String, index: int, speed: float) -> Dictionary:
	var h: Dictionary = {
		"id": index,
		"role": role,
		"pos": Vector2.ZERO,
		"yaw": 0.0,
		"target_yaw": 0.0,
		"speed": speed,
		"speed_mul": 1.0,
		"scale": 0.94 + float(index % 5) * 0.03,
		"phase": float(index) * 1.37,
		"moving": false,
		"active": true,
		"anchored": false,
		"ghost": false,
		"state": "idle",
		"state_t": 0.0,
		"path": [],
		"path_i": 0,
		"stuck": 0.0,
		"last_pos": Vector2.ZERO,
		"visits": 0,
		"shop": -1,
		"bench": -1,
		"partner": -1,
		"home": Vector2.ZERO,
		"home_yaw": 0.0,
		"gate": false,
		"sit_lift": 0.0,
	}
	_humans.append(h)
	return h


func _build_humans() -> void:
	_humans = []
	var keeper_n: int = mini(Config.NPC_KEEPER_COUNT, Config.NPC_VILLAGER_COUNT)
	var keeper_shops: Array[int] = _pick_keeper_shops(keeper_n)

	for i in range(Config.NPC_VILLAGER_COUNT):
		if i < keeper_n:
			var h: Dictionary = _add_human("keeper", i, Config.NPC_SPEED * 0.8)
			var shop_idx: int = keeper_shops[i] if i < keeper_shops.size() else -1
			h["shop"] = shop_idx
			if shop_idx >= 0:
				var shop: Dictionary = _shops[shop_idx]
				var side: float = float(shop["side"])
				var home: Vector2 = Vector2(float(shop["keeper_x"]), float(shop["z"]) + randf_range(-1.6, 1.6))
				h["home"] = home
				h["pos"] = home
				h["home_yaw"] = -side * PI * 0.5
			else:
				h["home"] = Vector2(Config.SHOP_KEEPER_X, Config.ARCADE_Z_START + 10.0 * float(i))
				h["pos"] = h["home"]
				h["home_yaw"] = -PI * 0.5
			h["yaw"] = h["home_yaw"]
			h["target_yaw"] = h["home_yaw"]
			# 店主站在柜台后的 shopfront 占位里，必须豁免占位检测，否则一出生就被卡住
			h["ghost"] = true
			h["anchored"] = true
			h["state"] = "tend"
			h["state_t"] = randf_range(1.0, 5.0)
		elif i < Config.NPC_TRAVELER_FROM:
			var h2: Dictionary = _add_human("visitor", i, Config.NPC_SPEED * 0.82)
			h2["pos"] = Vector2(randf_range(-LANE_HALF, LANE_HALF), _street_z(0.85))
			h2["state"] = "stroll"
			_decide(h2, i)
		else:
			var h3: Dictionary = _add_human("traveler", i, Config.NPC_SPEED * 1.05)
			# 每 3 个行旅里有 1 个走城门（给城市远景留点行人），其余在街内循环
			h3["gate"] = (i % 3 == 0)
			# 开局直接散布在街上（否则要等一两分钟才从城门走到步行街）
			_place_on_street(h3)

	for k in range(Config.NPC_FLOW_POOL):
		var index: int = Config.NPC_VILLAGER_COUNT + k
		var hf: Dictionary = _add_human("flow", index, Config.NPC_SPEED)
		if k < Config.NPC_FLOW_INITIAL:
			_place_on_street(hf)
		else:
			_enter_route(hf, index)
			hf["active"] = false


# 开局把已经在街上的人放到随机位置：85% 落在骑楼样板段
func _street_z(hot_ratio: float) -> float:
	if randf() < hot_ratio:
		return randf_range(HOT_Z_MIN, HOT_Z_MAX)
	return randf_range(STREET_Z_MIN, STREET_Z_MAX)


func _place_on_street(h: Dictionary) -> void:
	h["pos"] = Vector2(randf_range(-LANE_HALF, LANE_HALF), _street_z(0.85))
	h["active"] = true
	h["anchored"] = false
	h["ghost"] = false
	h["visits"] = 0
	h["stuck"] = 0.0
	h["yaw"] = randf_range(0.0, TAU)
	h["target_yaw"] = h["yaw"]
	h["state"] = "stroll"
	_decide(h, int(h["id"]))


# 店主优先放在骑楼样板段（相机主要看这段），沿 z 均匀取点
func _pick_keeper_shops(n: int) -> Array[int]:
	var cand: Array[int] = []
	for i in range(_shops.size()):
		var z: float = float(_shops[i]["z"])
		if z >= Config.ARCADE_Z_START + 4.0 and z <= Config.ARCADE_Z_END - 4.0:
			cand.append(i)
	if cand.size() < n:
		cand = []
		for i in range(_shops.size()):
			cand.append(i)
	var out: Array[int] = []
	if cand.is_empty() or n <= 0:
		return out
	cand.sort_custom(func(a: int, b: int) -> bool:
		return float(_shops[a]["z"]) < float(_shops[b]["z"]))
	var last: int = -1
	for k in range(n):
		var idx: int = int(round(float(k) * float(cand.size() - 1) / float(maxi(n - 1, 1))))
		if idx == last and idx + 1 < cand.size():
			idx += 1
		last = idx
		out.append(cand[idx])
	return out


# ---------------------------------------------------------------------------
# 路网：城门 → 路肩 → 步行街入口；街内一律走 |x| <= LANE_HALF 的安全带
# ---------------------------------------------------------------------------
func _enter_path(gi: int, lane_x: float, use_gate: bool) -> Array:
	var e: float = ROAD_EDGE
	if not use_gate:
		# 街口进出：直接出现在步行街两端（z=±182 仍在纵向道路上，两侧无建筑）
		var sz: float = 182.0 if gi % 2 == 0 else -182.0
		return [Vector2(lane_x, sz), Vector2(lane_x, sz - signf(sz) * 6.0)]
	match gi % 4:
		0:  # 北门 (0, +258.5)
			return [Vector2(e, 250.0), Vector2(e, 184.0), Vector2(lane_x, 176.0)]
		1:  # 南门 (0, -258.5)
			return [Vector2(-e, -250.0), Vector2(-e, -184.0), Vector2(lane_x, -176.0)]
		2:  # 东门 (+258.5, 0)
			return [Vector2(250.0, e), Vector2(16.5, e), Vector2(15.5, 0.0), Vector2(lane_x, 0.0)]
		_:  # 西门 (-258.5, 0)
			return [Vector2(-250.0, -e), Vector2(-16.5, -e), Vector2(-15.5, 0.0), Vector2(lane_x, 0.0)]


func _exit_path(gi: int, lane_x: float, from: Vector2, use_gate: bool) -> Array:
	var e: float = ROAD_EDGE
	var pts: Array = []
	var entry_z: float = 0.0
	if not use_gate:
		entry_z = 176.0 if gi % 2 == 0 else -176.0
		pts = [Vector2(lane_x, entry_z), Vector2(lane_x, entry_z + signf(entry_z) * 6.0)]
	else:
		match gi % 4:
			0:
				entry_z = 176.0
				pts = [Vector2(lane_x, 176.0), Vector2(e, 184.0), Vector2(e, 250.0)]
			1:
				entry_z = -176.0
				pts = [Vector2(lane_x, -176.0), Vector2(-e, -184.0), Vector2(-e, -250.0)]
			2:
				pts = [Vector2(lane_x, 0.0), Vector2(15.5, 0.0), Vector2(16.5, e), Vector2(250.0, e)]
			_:
				pts = [Vector2(lane_x, 0.0), Vector2(-15.5, 0.0), Vector2(-16.5, -e), Vector2(-250.0, -e)]
	var out: Array = []
	# 先在安全带里把 z 走到入口，再出街
	if absf(from.y - entry_z) > 6.0:
		out.append(Vector2(clampf(from.x, -LANE_HALF, LANE_HALF), entry_z))
	for p in pts:
		out.append(p)
	return out


func _enter_route(h: Dictionary, index: int) -> void:
	var gi: int = (index + int(_time * 0.13)) % GATES.size()
	var lane_x: float = randf_range(-LANE_HALF, LANE_HALF)
	var use_gate: bool = bool(h["gate"])
	var path: Array = _enter_path(gi, lane_x, use_gate)
	h["pos"] = path[0]
	h["path"] = path
	h["path_i"] = 1
	h["state"] = "walk"
	h["visits"] = 0
	h["active"] = true
	h["anchored"] = false
	h["ghost"] = false
	h["speed_mul"] = 1.0
	h["stuck"] = 0.0
	var d: Vector2 = (path[1] as Vector2) - (path[0] as Vector2)
	h["target_yaw"] = atan2(d.x, d.y)
	h["yaw"] = h["target_yaw"]


func _actor_free(p: Vector2) -> bool:
	# 池塘与六角亭对行人同样禁入（reserved 框是方形的，这里按圆形判）
	if p.distance_to(Vector2(Config.POND_X, Config.POND_Z)) < Config.POND_R + 0.6:
		return false
	if absf(p.x - Config.PAVILION_X) < Config.PAVILION_HALF and \
			absf(p.y - Config.PAVILION_Z) < Config.PAVILION_HALF:
		return false
	return Placement.is_free_actor(Placement.box_at(
		Vector3(p.x, Config.GROUND_Y + 0.9, p.y), BODY_SIZE))


# 沿 path 走一步；返回 true 表示已走完
func _advance(h: Dictionary, dt: float) -> bool:
	var path: Array = h["path"]
	var i: int = int(h["path_i"])
	if path.is_empty() or i >= path.size():
		return true
	var pos: Vector2 = h["pos"]
	var target: Vector2 = path[i]
	var to: Vector2 = target - pos
	var dist: float = to.length()
	var v: float = float(h["speed"]) * float(h["speed_mul"]) * _speed_scale
	var step: float = v * dt
	if dist <= maxf(step, 0.18):
		h["pos"] = target
		h["path_i"] = i + 1
		h["stuck"] = 0.0
		return int(h["path_i"]) >= path.size()
	var dir: Vector2 = to / dist
	var next_pos: Vector2 = pos + dir * step
	if not bool(h["ghost"]) and not _actor_free(next_pos):
		next_pos = pos
		var best_dist: float = dist
		var candidates: Array[Vector2] = [
			pos + Vector2(dir.x * step, 0.0),
			pos + Vector2(0.0, dir.y * step),
			pos + Vector2(-dir.y, dir.x) * step,
			pos + Vector2(dir.y, -dir.x) * step,
		]
		for c in candidates:
			var remaining: float = c.distance_to(target)
			if remaining < best_dist and _actor_free(c):
				next_pos = c
				best_dist = remaining
	var progress: float = dist - next_pos.distance_to(target)
	h["pos"] = next_pos
	if progress > step * 0.15:
		h["stuck"] = maxf(0.0, float(h["stuck"]) - dt * 2.0)
	else:
		h["stuck"] = float(h["stuck"]) + dt
	if float(h["stuck"]) > 0.9:
		h["path_i"] = i + 1
		h["stuck"] = 0.0
		return int(h["path_i"]) >= path.size()
	if next_pos.distance_to(pos) > 0.0001:
		var actual_dir: Vector2 = (next_pos - pos).normalized()
		h["target_yaw"] = atan2(actual_dir.x, actual_dir.y)
	return false


func _nearest_human(index: int, radius: float, allow_keeper: bool = false) -> int:
	var best: int = -1
	var best_d: float = radius
	var p: Vector2 = _humans[index]["pos"]
	for j in range(_humans.size()):
		if j == index:
			continue
		var o: Dictionary = _humans[j]
		if not bool(o["active"]):
			continue
		if not allow_keeper and str(o["role"]) == "keeper":
			continue
		var d: float = p.distance_to(o["pos"] as Vector2)
		if d < best_d:
			best_d = d
			best = j
	return best


# ---------------------------------------------------------------------------
# 决策：逛店 / 交谈 / 歇脚 / 继续漫步 / 离开
# ---------------------------------------------------------------------------
func _decide(h: Dictionary, index: int) -> void:
	var role: String = str(h["role"])
	var visits: int = int(h["visits"])
	var max_visits: int = 1 if role == "flow" else 2
	if role != "visitor" and visits >= max_visits:
		_start_leave(h, index)
		return
	var r: float = randf()
	if r < 0.42 and _start_browse(h):
		return
	if r < 0.56 and _start_chat(h, index):
		return
	if r < 0.68 and _start_sit(h):
		return
	_start_stroll(h)


func _start_stroll(h: Dictionary) -> void:
	var p: Vector2 = h["pos"]
	var tz: float
	if p.y < HOT_Z_MIN or p.y > HOT_Z_MAX:
		# 人在样板段之外：65% 概率直接往样板段走
		tz = randf_range(HOT_Z_MIN, HOT_Z_MAX) if randf() < 0.65 else \
			clampf(p.y + randf_range(-30.0, 30.0), STREET_Z_MIN, STREET_Z_MAX)
	else:
		# 样板段内：只走一小段（≤28m），避免一个人闷头走一分钟什么都不做
		tz = clampf(p.y + randf_range(-28.0, 28.0), STREET_Z_MIN, STREET_Z_MAX)
	var lane_x: float = randf_range(-LANE_HALF, LANE_HALF)
	h["path"] = [Vector2(lane_x, tz)]
	h["path_i"] = 0
	h["state"] = "stroll"
	h["anchored"] = false
	h["speed_mul"] = randf_range(0.7, 0.95)


func _start_browse(h: Dictionary) -> bool:
	if _shops.is_empty():
		return false
	var p: Vector2 = h["pos"]
	# 只挑 70m 内的店，避免横穿整条街；65% 概率优先骑楼样板段的店
	var cand: Array[int] = []
	for i in range(_shops.size()):
		var sz: float = float(_shops[i]["z"])
		if absf(sz - p.y) > 70.0:
			continue
		if randf() < 0.65 and (sz < HOT_Z_MIN or sz > HOT_Z_MAX):
			continue
		cand.append(i)
	if cand.is_empty():
		return false
	var shop_idx: int = cand[randi() % cand.size()]
	var shop: Dictionary = _shops[shop_idx]
	var base: Vector2 = Vector2(float(shop["customer_x"]), float(shop["z"]))
	var spot: Vector2 = base
	var ok: bool = false
	for dz in [0.0, 1.2, -1.2, 2.2, -2.2, 3.0, -3.0]:
		var c: Vector2 = base + Vector2(0.0, float(dz))
		if _actor_free(c):
			spot = c
			ok = true
			break
	if not ok:
		return false
	h["shop"] = shop_idx
	h["path"] = [Vector2(clampf(p.x, -LANE_HALF, LANE_HALF), spot.y), spot]
	h["path_i"] = 0
	h["state"] = "to_shop"
	h["anchored"] = false
	h["speed_mul"] = randf_range(0.75, 0.95)
	return true


func _start_sit(h: Dictionary) -> bool:
	if _benches.is_empty():
		return false
	var free: Array[int] = []
	for i in range(_benches.size()):
		if not bool(_benches[i]["taken"]):
			free.append(i)
	if free.is_empty():
		return false
	var bi: int = free[randi() % free.size()]
	var bench: Dictionary = _benches[bi]
	var bp: Vector2 = bench["pos"]
	var side: float = float(bench["side"])
	# 长椅本体是占位，先走到它朝街心一侧的空地
	var approach: Vector2 = Vector2(bp.x - side * 0.95, bp.y)
	if not _actor_free(approach):
		return false
	bench["taken"] = true
	h["bench"] = bi
	h["path"] = [Vector2(clampf((h["pos"] as Vector2).x, -LANE_HALF, LANE_HALF), bp.y), approach]
	h["path_i"] = 0
	h["state"] = "to_bench"
	h["anchored"] = false
	h["speed_mul"] = 0.8
	return true


func _start_chat(h: Dictionary, index: int) -> bool:
	var j: int = _nearest_human(index, 9.0)
	if j < 0:
		return false
	var other: Dictionary = _humans[j]
	var st: String = str(other["state"])
	if st == "chat" or st == "sit" or st == "hail" or st == "tend" or st == "arrange":
		return false
	var p: Vector2 = h["pos"]
	var q: Vector2 = other["pos"]
	var d: Vector2 = p - q
	if d.length() < 0.05:
		return false
	var stop: Vector2 = q + d.normalized() * 0.95
	if not _actor_free(stop):
		return false
	var t: float = randf_range(5.0, 10.0)
	h["partner"] = j
	h["path"] = [stop]
	h["path_i"] = 0
	h["state"] = "to_chat"
	h["anchored"] = false
	h["speed_mul"] = 0.85
	# 对方立刻停下并转向这边
	other["partner"] = index
	other["state"] = "chat"
	other["state_t"] = t + 2.0
	other["anchored"] = true
	other["path"] = []
	other["path_i"] = 0
	other["target_yaw"] = atan2(-d.x, -d.y)
	return true


func _start_leave(h: Dictionary, index: int) -> void:
	var gi: int = (index + int(_time * 0.17) + 1) % GATES.size()
	h["path"] = _exit_path(gi, randf_range(-LANE_HALF, LANE_HALF), h["pos"] as Vector2, bool(h["gate"]))
	h["path_i"] = 0
	h["state"] = "leave"
	h["anchored"] = false
	h["speed_mul"] = 1.05


func _release(h: Dictionary) -> void:
	var bi: int = int(h["bench"])
	if bi >= 0 and bi < _benches.size():
		_benches[bi]["taken"] = false
	h["bench"] = -1
	var pi: int = int(h["partner"])
	if pi >= 0 and pi < _humans.size():
		var o: Dictionary = _humans[pi]
		if int(o["partner"]) == int(h.get("id", -1)):
			o["partner"] = -1
			if str(o["state"]) == "chat":
				o["state_t"] = 0.0
	h["partner"] = -1


func _on_arrive(h: Dictionary, index: int) -> void:
	var st: String = str(h["state"])
	match st:
		"walk":
			_decide(h, index)
		"stroll":
			_decide(h, index)
		"to_shop":
			h["state"] = "browse"
			h["state_t"] = randf_range(4.0, 9.0)
			h["anchored"] = true
			var si: int = int(h["shop"])
			if si >= 0 and si < _shops.size():
				h["target_yaw"] = float(_shops[si]["side"]) * PI * 0.5
		"to_bench":
			var bi: int = int(h["bench"])
			if bi >= 0 and bi < _benches.size():
				var bside: float = float(_benches[bi]["side"])
				# 坐姿下髋关节在节点后方 0.243m、小腿在节点后方 0.014m：
				# 节点放在椅心朝街心 0.30m，屁股落在椅面、膝盖与小腿伸出椅沿外。
				h["pos"] = (_benches[bi]["pos"] as Vector2) + Vector2(-bside * SIT_FORWARD, 0.0)
				h["target_yaw"] = float(_benches[bi]["yaw"])
				h["yaw"] = h["target_yaw"]
			h["state"] = "sit"
			h["state_t"] = randf_range(12.0, 24.0)
			h["anchored"] = true
			h["ghost"] = true
			h["sit_lift"] = SIT_LIFT
		"to_chat":
			h["state"] = "chat"
			h["state_t"] = randf_range(5.0, 10.0)
			h["anchored"] = true
		"leave":
			if str(h["role"]) == "flow":
				h["active"] = false
			else:
				_enter_route(h, index)


# ---------------------------------------------------------------------------
# 每帧更新
# ---------------------------------------------------------------------------
func _update_keeper(h: Dictionary, index: int, dt: float) -> void:
	var st: String = str(h["state"])
	if st == "arrange":
		h["anchored"] = false
		if _advance(h, dt):
			h["state"] = "tend"
			h["state_t"] = randf_range(3.0, 7.0)
			h["anchored"] = true
			h["target_yaw"] = h["home_yaw"]
		return
	h["anchored"] = true
	h["state_t"] = float(h["state_t"]) - dt
	if st == "tend" or st == "greet":
		# 迎客：街面上有人靠近就转身看过去
		var j: int = _nearest_human(index, 4.0)
		if j >= 0:
			var d: Vector2 = (_humans[j]["pos"] as Vector2) - (h["pos"] as Vector2)
			if d.length() > 0.4:
				h["target_yaw"] = atan2(d.x, d.y)
		elif st == "tend":
			h["target_yaw"] = h["home_yaw"]
	if float(h["state_t"]) > 0.0:
		return
	var r: float = randf()
	if r < 0.34:
		h["state"] = "tend"
		h["state_t"] = randf_range(3.0, 7.0)
		h["target_yaw"] = h["home_yaw"]
	elif r < 0.58:
		h["state"] = "hail"
		h["state_t"] = randf_range(2.2, 3.6)
		h["target_yaw"] = h["home_yaw"]
	elif r < 0.84:
		var home: Vector2 = h["home"]
		var dz: float = randf_range(0.8, 1.5) * (1.0 if randf() < 0.5 else -1.0)
		h["state"] = "arrange"
		h["path"] = [home + Vector2(0.0, dz), home]
		h["path_i"] = 0
		h["speed_mul"] = 0.7
	else:
		h["state"] = "greet"
		h["state_t"] = randf_range(2.0, 3.4)


func _update_walker(h: Dictionary, index: int, dt: float) -> void:
	var st: String = str(h["state"])
	if st == "chat":
		h["anchored"] = true
		h["state_t"] = float(h["state_t"]) - dt
		var pi: int = int(h["partner"])
		if pi >= 0 and pi < _humans.size():
			var d: Vector2 = (_humans[pi]["pos"] as Vector2) - (h["pos"] as Vector2)
			if d.length() > 0.2:
				h["target_yaw"] = atan2(d.x, d.y)
		if float(h["state_t"]) <= 0.0:
			_release(h)
			_decide(h, index)
		return
	if st == "browse" or st == "sit":
		h["anchored"] = true
		h["state_t"] = float(h["state_t"]) - dt
		if float(h["state_t"]) <= 0.0:
			h["visits"] = int(h["visits"]) + 1
			h["ghost"] = false
			h["sit_lift"] = 0.0
			_release(h)
			_decide(h, index)
		return
	# 行进态
	h["anchored"] = false
	if _advance(h, dt):
		_on_arrive(h, index)


func _separate() -> void:
	var n: int = _humans.size()
	var sep_sq: float = SEP_RADIUS * SEP_RADIUS
	for i in range(n):
		var a: Dictionary = _humans[i]
		if not bool(a["active"]):
			continue
		var pa: Vector2 = a["pos"]
		var a_fixed: bool = bool(a["anchored"]) or bool(a["ghost"])
		for j in range(i + 1, n):
			var b: Dictionary = _humans[j]
			if not bool(b["active"]):
				continue
			var d: Vector2 = pa - (b["pos"] as Vector2)
			var len_sq: float = d.length_squared()
			if len_sq >= sep_sq:
				continue
			var b_fixed: bool = bool(b["anchored"]) or bool(b["ghost"])
			if a_fixed and b_fixed:
				continue
			var len: float = sqrt(len_sq)
			if len < 0.0001:
				d = Vector2(0.01, 0.01)
				len = d.length()
			var push: Vector2 = d / len * (SEP_RADIUS - len)
			if not a_fixed:
				_try_shift(a, push * (1.0 if b_fixed else 0.5))
			if not b_fixed:
				_try_shift(b, -push * (1.0 if a_fixed else 0.5))
			pa = a["pos"]


func _try_shift(h: Dictionary, delta: Vector2) -> void:
	var np: Vector2 = (h["pos"] as Vector2) + delta
	if bool(h["ghost"]) or _actor_free(np):
		h["pos"] = np


func _update_flow_spawner(dt: float) -> void:
	_spawn_timer -= dt
	if _spawn_timer > 0.0:
		return
	_spawn_timer = randf_range(0.8, 1.8)
	for i in range(_humans.size()):
		var h: Dictionary = _humans[i]
		if str(h["role"]) == "flow" and not bool(h["active"]):
			_enter_route(h, i)
			return


# ---------------------------------------------------------------------------
# 渲染同步
# ---------------------------------------------------------------------------
func _sync_human(h: Dictionary, info: Dictionary) -> void:
	var node: Node3D = info["node"] as Node3D
	if node == null:
		return
	if not bool(h["active"]):
		if node.visible:
			node.visible = false
		return
	var pos: Vector2 = h["pos"]
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam != null and cam.global_position.distance_squared_to(Vector3(pos.x, 0.0, pos.y)) > (VISIBLE_RANGE + 15.0) * (VISIBLE_RANGE + 15.0):
		if node.visible:
			node.visible = false
		return
	if not node.visible:
		node.visible = true
	_play_human_anim(h, info)
	var s: float = float(h["scale"])
	var model_s: float = float(info.get("scale", 1.0))
	var bob: float = 0.0
	if bool(h["moving"]):
		bob = absf(sin(_time * 7.0 + float(h["phase"]))) * 0.028 * s
	# 必须带模型缩放：旧实现每帧用未缩放 basis 覆盖 transform，
	# instance_model 设好的缩放被丢弃，人物以 4.84m 原生高度渲染（巨人）。
	# 另外 Basis.scaled() 是全局轴缩放，必须先缩放再旋转。
	var basis: Basis = Basis(Vector3.UP, float(h["yaw"])) * Basis.from_scale(
		Vector3(model_s, model_s, model_s))
	node.transform = Transform3D(basis, Vector3(
		pos.x, Config.GROUND_Y - float(info["offset"]) + bob + float(h["sit_lift"]), pos.y))


func _sync_critter(c: Dictionary, info: Dictionary) -> void:
	var node: Node3D = info["node"] as Node3D
	if node == null:
		return
	_play_critter_anim(c, info)
	var pos: Vector2 = c["pos"]
	var cs: float = float(info.get("scale", 1.0))
	var basis: Basis = Basis(Vector3.UP, float(c["yaw"])) * Basis.from_scale(Vector3(cs, cs, cs))
	if str(c["kind"]) == "bird":
		# 盘旋时向圆心侧倾
		basis = basis * Basis(Vector3(0.0, 0.0, 1.0), 0.28)
		var alt: float = float(c["alt"]) + sin(_time * 0.9 + float(c["phase"])) * 0.9
		node.transform = Transform3D(basis, Vector3(pos.x, alt, pos.y))
		return
	# 不再加人工上下颠：动画自带重心起伏，人工 bob 会让蹄子离地/陷地，步态失配
	node.transform = Transform3D(basis,
		Vector3(pos.x, Config.GROUND_Y - float(info["offset"]), pos.y))


func _sync_all() -> void:
	for i in range(_humans.size()):
		var h: Dictionary = _humans[i]
		var pos: Vector2 = h["pos"]
		var previous: Vector2 = h.get("last_pos", pos) as Vector2
		var locomotion: bool = str(h["state"]) in ["walk", "stroll", "to_shop", "to_bench", "to_chat", "leave", "arrange"]
		h["moving"] = locomotion and not bool(h["anchored"]) and pos.distance_to(previous) > 0.0005
		h["last_pos"] = pos
		if _human_nodes.has(i):
			_sync_human(h, _human_nodes[i])
	for idx in range(_critters.size()):
		if _critter_nodes.has(idx):
			_sync_critter(_critters[idx], _critter_nodes[idx])


# ---------------------------------------------------------------------------
# 动物：按步态自然速度行走 + 平滑转向 + 池塘/建筑避让；鸟改为盘旋飞行
# ---------------------------------------------------------------------------
func _build_critters() -> void:
	_critters = []
	for i in range(Config.NPC_ANIMAL_COUNT):
		var home: Vector2 = _safe_home(ANIMAL_HOMES[i % ANIMAL_HOMES.size()])
		_critters.append({
			"kind": "animal",
			"idx": i,
			"pos": home,
			"home": home,
			"target": home + Vector2(1.0, 0.0),
			"yaw": randf_range(0.0, TAU),
			"nat_walk": 0.6,
			"nat_run": 1.2,
			"cur_speed": 0.0,
			"speed_jit": 1.0,
			"trot_t": 0.0,
			"blocked": 0.0,
			"radius": 6.0 + float(i % 3) * 1.5,
			"scale": 1.0,
			"phase": float(i) * 0.9,
			"dwell": randf_range(0.0, 1.5),
			"moving": false,
		})
	for i in range(Config.NPC_SMALL_COUNT):
		var home2: Vector2 = _safe_home(SMALL_HOMES[i % SMALL_HOMES.size()])
		_critters.append({
			"kind": "small",
			"idx": i,
			"pos": home2,
			"home": home2,
			"target": home2 + Vector2(0.8, 0.6),
			"yaw": randf_range(0.0, TAU),
			"nat_walk": 0.4,
			"nat_run": 0.8,
			"cur_speed": 0.0,
			"speed_jit": 1.0,
			"trot_t": 0.0,
			"blocked": 0.0,
			"radius": 6.0 + float(i % 2) * 2.0,
			"scale": 1.0,
			"phase": float(i) * 1.1,
			"dwell": randf_range(0.0, 1.5),
			"moving": false,
		})
	# 鸟：唯一的动作是扇翅，所以让它在池塘上空盘旋而不是在地上走
	for i in range(Config.NPC_BIRD_COUNT):
		var a: float = TAU * float(i) / float(maxi(Config.NPC_BIRD_COUNT, 1))
		var r: float = 7.0 + float(i % 3) * 2.5
		_critters.append({
			"kind": "bird",
			"idx": i,
			"pos": BIRD_ORBIT + Vector2(cos(a), sin(a)) * r,
			"home": BIRD_ORBIT,
			"target": BIRD_ORBIT,
			"yaw": 0.0,
			"nat_walk": 5.0,
			"nat_run": 5.0,
			"cur_speed": 5.0,
			"speed_jit": 1.0,
			"trot_t": 0.0,
			"blocked": 0.0,
			"radius": r,
			"orbit_rate": 0.34 + float(i % 2) * 0.06,
			"alt": BIRD_ALT + float(i % 3) * 1.6,
			"scale": 1.0,
			"phase": a,
			"dwell": 0.0,
			"moving": true,
		})


# 常驻点可能被建筑/树占了：挪到最近的空地
func _safe_home(wanted: Vector2) -> Vector2:
	var spot: Vector3 = Placement.find_nearest_free(
		Vector3(wanted.x, Config.GROUND_Y, wanted.y), Vector3(3.0, 1.0, 3.0))
	if spot.y < -900.0:
		return wanted
	return Vector2(spot.x, spot.z)


# 动物可走判定：occupied 之外还要避开池塘（圆形）与六角亭。
# 旧实现只用 is_free_actor，reserved 的水域被忽略 → 牛羊直接在池子里走。
func _critter_free(p: Vector2, c: Dictionary = {}) -> bool:
	if p.distance_to(Vector2(Config.POND_X, Config.POND_Z)) < Config.POND_R + 1.15:
		return false
	if absf(p.x - Config.PAVILION_X) < Config.PAVILION_HALF + 0.7 and \
			absf(p.y - Config.PAVILION_Z) < Config.PAVILION_HALF + 0.7:
		return false
	var body: Vector3 = c.get("body", CRITTER_BODY) as Vector3
	return Placement.is_free_actor(Placement.box_at(
		Vector3(p.x, Config.GROUND_Y + 0.4, p.y), body))


func _pick_critter_target(c: Dictionary, arrived: bool) -> void:
	var home: Vector2 = c["home"]
	var radius: float = float(c["radius"])
	var chosen: Vector2 = c["pos"]
	for attempt in range(10):
		var a: float = randf() * TAU
		var r: float = sqrt(randf()) * radius * (1.0 - float(attempt) * 0.07)
		var p: Vector2 = home + Vector2(cos(a), sin(a)) * r
		if not _critter_free(p, c):
			continue
		var crowded: bool = false
		var my_r: float = maxf(CRITTER_SEP, float((c.get("body", CRITTER_BODY) as Vector3).x))
		for o in _critters:
			if o == c or str(o["kind"]) == "bird":
				continue
			var o_r: float = maxf(CRITTER_SEP, float((o.get("body", CRITTER_BODY) as Vector3).x))
			if (o["pos"] as Vector2).distance_to(p) < (my_r + o_r) * 0.5:
				crowded = true
				break
		if crowded:
			continue
		chosen = p
		break
	c["target"] = chosen
	# arrived=true：走到目标后原地待一会儿再走；false：待够了 / 被挡住，立刻动身
	c["dwell"] = randf_range(1.5, 6.0) if arrived else 0.0
	c["speed_jit"] = randf_range(0.88, 1.12)
	c["trot_t"] = randf_range(2.5, 4.5) if (arrived and randf() < 0.2) else 0.0
	c["blocked"] = 0.0


func _move_critter(c: Dictionary, dt: float) -> void:
	if str(c["kind"]) == "bird":
		_fly_bird(c, dt)
		return
	if float(c["dwell"]) > 0.0:
		c["dwell"] = float(c["dwell"]) - dt
		var slow: float = move_toward(float(c["cur_speed"]), 0.0, 1.5 * dt)
		# 收步时速度掉到动画最低速率（0.45 倍）以下就直接站定，
		# 否则最后半秒会出现「腿还在迈、身体已经不动」的滑步
		c["cur_speed"] = 0.0 if slow < float(c["nat_walk"]) * 0.45 else slow
		c["moving"] = float(c["cur_speed"]) > 0.06
		if float(c["dwell"]) <= 0.0:
			_pick_critter_target(c, false)
		return
	var pos: Vector2 = c["pos"]
	var to: Vector2 = (c["target"] as Vector2) - pos
	var dist: float = to.length()
	if dist < 0.5:
		_pick_critter_target(c, true)
		return
	# 走朝向而不是直接朝目标平移：转弯半径有限，步态才对得上
	var want: float = atan2(to.x, to.y)
	var diff: float = wrapf(want - float(c["yaw"]), -PI, PI)
	var turn: float = CRITTER_TURN * dt
	c["yaw"] = float(c["yaw"]) + clampf(diff, -turn, turn)
	var align: float = maxf(0.0, cos(diff))
	var trotting: bool = float(c["trot_t"]) > 0.0
	var nat: float = float(c["nat_run"]) if trotting else float(c["nat_walk"])
	var v: float = nat * float(c["speed_jit"]) * (0.25 + 0.75 * align)
	# 速度必须落在动画可表达的区间里（播放速率 0.45~1.9 倍），
	# 否则宁可让动物走快/走慢一点，也不让它滑步。
	v = clampf(v, nat * 0.45, nat * 1.9)
	c["cur_speed"] = maxf(move_toward(float(c["cur_speed"]), v, 1.4 * dt), nat * 0.45)
	var step: float = float(c["cur_speed"]) * dt
	var fwd: Vector2 = Vector2(sin(float(c["yaw"])), cos(float(c["yaw"])))
	var next_pos: Vector2 = pos + fwd * step
	if not _critter_free(next_pos, c):
		c["blocked"] = float(c["blocked"]) + dt
		var side: Vector2 = Vector2(fwd.y, -fwd.x)
		if _critter_free(pos + side * step, c):
			next_pos = pos + side * step
		elif _critter_free(pos - side * step, c):
			next_pos = pos - side * step
		else:
			c["cur_speed"] = 0.0
			c["moving"] = false
			if float(c["blocked"]) > 0.6:
				_pick_critter_target(c, false)
			return
	else:
		c["blocked"] = 0.0
	c["pos"] = next_pos
	c["moving"] = float(c["cur_speed"]) > 0.06
	if trotting:
		c["trot_t"] = float(c["trot_t"]) - dt


func _fly_bird(c: Dictionary, dt: float) -> void:
	var t: float = _time * float(c["orbit_rate"]) + float(c["phase"])
	var r: float = float(c["radius"]) + sin(t * 0.7) * 1.4
	var p: Vector2 = (c["home"] as Vector2) + Vector2(cos(t), sin(t)) * r
	var d: Vector2 = p - (c["pos"] as Vector2)
	if d.length() > 0.0001:
		c["yaw"] = lerp_angle(float(c["yaw"]), atan2(d.x, d.y), minf(1.0, dt * 6.0))
		c["cur_speed"] = float(c["nat_walk"]) * (1.0 + 0.12 * sin(t * 1.9))
	c["pos"] = p
	c["moving"] = true


func _separate_critters() -> void:
	var n: int = _critters.size()
	for i in range(n):
		var a: Dictionary = _critters[i]
		if str(a["kind"]) == "bird":
			continue
		for j in range(i + 1, n):
			var b: Dictionary = _critters[j]
			if str(b["kind"]) == "bird":
				continue
			var ra: float = maxf(CRITTER_SEP, float((a.get("body", CRITTER_BODY) as Vector3).x))
			var rb: float = maxf(CRITTER_SEP, float((b.get("body", CRITTER_BODY) as Vector3).x))
			var need: float = (ra + rb) * 0.5
			var d: Vector2 = (a["pos"] as Vector2) - (b["pos"] as Vector2)
			var l: float = d.length()
			if l >= need:
				continue
			if l < 0.0001:
				d = Vector2(0.01, 0.01)
				l = d.length()
			var push: Vector2 = d / l * (need - l) * 0.5
			var na: Vector2 = (a["pos"] as Vector2) + push
			if _critter_free(na, a):
				a["pos"] = na
			var nb: Vector2 = (b["pos"] as Vector2) - push
			if _critter_free(nb, b):
				b["pos"] = nb


func _process(delta: float) -> void:
	var dt: float = minf(delta, MAX_DELTA)
	_time += dt
	_night_amount += (_night_target - _night_amount) * minf(1.0, dt * 2.5)
	_speed_scale = 1.0 - _night_amount * (1.0 - Config.NPC_NIGHT_SPEED_SCALE)

	for i in range(_humans.size()):
		var h: Dictionary = _humans[i]
		if not bool(h["active"]):
			continue
		h["moving"] = false
		if str(h["role"]) == "keeper":
			_update_keeper(h, i, dt)
		else:
			_update_walker(h, i, dt)
		# yaw 平滑转向：旧实现每帧直接赋值，人物会瞬间 180° 掉头
		h["yaw"] = lerp_angle(float(h["yaw"]), float(h["target_yaw"]), minf(1.0, dt * 7.0))
	_update_flow_spawner(dt)
	_separate()
	for c in _critters:
		_move_critter(c, dt)
	_separate_critters()
	_sync_all()

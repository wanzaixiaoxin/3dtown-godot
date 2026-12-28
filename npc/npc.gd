# ref: GF6 | NPC：全部真实 GLB 人物（骨骼动画）+ 行为状态机 + 动物
# 引擎: Godot 4.8-stable
# 行为：店主（站柜 / 吆喝 / 整理货物 / 迎客）、访客（漫步 / 逛店 / 交谈 / 歇脚）、
#       行旅与流动池（城门 → 沿路肩 → 步行街 → 逛店 → 另一城门）。
# 防穿模：NPC-NPC 分离力 + Placement.is_free_actor 避让 occupied + yaw 平滑转向 + 沿路网行走。
# 旧实现的问题：20 人以外是盒子拼的人；行为只有 waypoint 直线往返；traveler/flow 走直线穿楼；
# 没有 NPC 之间的避让（互相穿模）；动画只有 Idle/Walk 两态。
extends Node3D

const _STYLE = preload("res://npc/human_style.gd")
const _ANIMAL = preload("res://npc/animal_style.gd")
const BIO_ENGINE = preload("res://society/biography/bio_engine.gd")
const BIO_LIBRARY = preload("res://society/biography/bio_library.gd")
const ACTOR_STATE = preload("res://society/characters/actor_state.gd")
const STREET_LIFE = preload("res://npc/street_life.gd")
const StreetBubbles = preload("res://npc/street_bubbles.gd")

@onready var _real_humans: Node3D = $RealHumans
@onready var _real_animals: Node3D = $RealAnimals

const BIRD_FLAP: String = "ArmatureAction"
# 每种物种在世界中的三维体型、朝向修正、毛色与实测自然步速统一放在 npc/animal_style.gd。
# 注意狐狸源模型的 Walk/WalkSlow/Run/Idle 经骨骼位移探针实测全部为零位移静态轨道，
# 四足真步态只有 ArmatureAction_001；其 s0/s1 材质丢失颜色的问题也在共享表内修复。

const MAX_DELTA: float = 0.05
const PARTS_PER_CRITTER: int = 6
# NPC 之间的最小间距：小于它就互相推开（防止两个人叠在一起）
const SEP_RADIUS: float = 0.64
const BODY_SIZE: Vector3 = Vector3(0.6, 1.8, 0.6)
# 实测支撑相足底后移速度（1.72m 身高基准，Man/Female_Walk 片段长 1.083s）：
# 男休闲 1.55 m/s、男长袖 1.56 m/s、女休闲 1.62 m/s；播放速率 = 实际世界步速 / 该自然步速
const HUMAN_WALK_REF: Dictionary = {
	"char_male_casual.glb": 1.55,
	"char_female_casual.glb": 1.62,
	"char_male_longsleeve.glb": 1.56,
}
# 超过这个距离直接不渲染（48 个 6-surface 骨骼角色，全量绘制不划算）
const VISIBLE_RANGE: float = 115.0
const TOP_MAX_VISIBLE_HUMANS: int = 3
# 街心安全行走带：|x| <= 4.2 内没有骑楼柱（6.9）、花箱/长椅（5.45）、外摆摊（5.65）
const LANE_HALF: float = 4.2
const STREET_Z_MIN: float = -170.0
const STREET_Z_MAX: float = 170.0
# 主街生活热区：玩家出生在 z=160 望向 z=85，商铺与骑楼贯穿 z∈[-115,175]；热区须覆盖整条商铺走廊
const HOT_Z_MIN: float = -108.0
const HOT_Z_MAX: float = 170.0
# 主干道（半宽 7m）外侧路肩：外侧车道占 4.3~6.2m，路肩 6.3~6.9m 正好走人
const ROAD_EDGE: float = 6.6
# 坐姿实测（tools 探针）：髋关节 y=0.461、膝 y=0.475、脚 y=0.019，
# 小腿在节点原点后方 0.014m。所以椅面顶高 0.365（大腿底面约 0.37）、节点放在椅心前 0.30m。
# 坐姿骨骼实测：髋部局部 y=0.392~0.407、z=-0.214；脚底局部 y=0.019、z=-0.014。
# 骨骼探针实测（1.70m 身高）：坐姿片段 0.5s 后髋部已稳定在局部 y≈0.39、z≈-0.21，脚底 y≈0.048。
# 椅面顶 0.365、铺装面 0.048：SIT_LIFT=0.03 使脚底正好踩铺装，髋部落座椅面；SIT_FORWARD=0.25 使鞋尖落在座板前沿之外且臀部稳落椅面。
const SIT_LIFT: float = 0.03
const SIT_FORWARD: float = 0.25

# 四城门（与网页版 town.config.json 一致）：北 / 南 / 东 / 西
const GATES = [
	Vector2(0.0, 258.5), Vector2(0.0, -258.5),
	Vector2(258.5, 0.0), Vector2(-258.5, 0.0),
]

# 农牧动物按物种成群落在中心区四大象限的草地牧场（远离 0/±100/±200 车行道与步行街石板铺装）：
# NW 牛群、NE 羊群、SW 猪群、SE 马群；哈巴狗在池塘外草地，狐狸在更外围的林缘草地。
const LARGE_PLAN = [
	{"model": "Cow.glb", "home": Vector2(-52.0, -46.0), "radius": 11.0},
	{"model": "Cow.glb", "home": Vector2(-62.0, -34.0), "radius": 11.0},
	{"model": "Sheep.glb", "home": Vector2(52.0, -46.0), "radius": 10.0},
	{"model": "Sheep.glb", "home": Vector2(62.0, -34.0), "radius": 10.0},
	{"model": "Pig.glb", "home": Vector2(-50.0, 54.0), "radius": 9.0},
	{"model": "Pig.glb", "home": Vector2(-36.0, 62.0), "radius": 9.0},
	{"model": "Horse.glb", "home": Vector2(52.0, 54.0), "radius": 11.0},
	{"model": "Horse.glb", "home": Vector2(40.0, 62.0), "radius": 11.0},
]
const SMALL_PLAN = [
	{"model": "Pug.glb", "home": Vector2(-32.0, -26.0), "radius": 5.5},
	{"model": "Pug.glb", "home": Vector2(34.0, -26.0), "radius": 5.5},
	{"model": "animal_fox.glb", "home": Vector2(-74.0, 42.0), "radius": 8.0},
	{"model": "animal_fox.glb", "home": Vector2(74.0, 42.0), "radius": 8.0},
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
var _player_ref: CharacterBody3D = null
var _last_dt: float = 1.0 / 60.0
var _top_vis_timer: float = 0.0
var _top_vis_set: Dictionary = {}
var _ped_xz_cache: PackedVector2Array = PackedVector2Array()
var _life_rng := RandomNumberGenerator.new()
var _life_ready: bool = false
var _prop_mm: MultiMeshInstance3D = null
var _mm_res: MultiMesh = null
var _bubbles_layer: CanvasLayer = null
var _keeper_by_shop: Dictionary = {}


func _ready() -> void:
	GameState.time_changed.connect(_on_time_changed)
	_night_target = 1.0 if GameState.current_time == "night" else 0.0
	_night_amount = _night_target
	_speed_scale = 1.0 - _night_amount * (1.0 - Config.NPC_NIGHT_SPEED_SCALE)
	_read_street()
	_build_humans()
	_build_critters()
	_player_ref = get_parent().get_node_or_null("Player") as CharacterBody3D
	_build_real_npcs()
	_life_rng.seed = int(Config.CITY_SEED) + 4242
	_init_life_profiles()
	_build_carry_props_mm()
	_build_bubbles_layer()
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
		_apply_human_outfit(node, file, i)
		var ap: AnimationPlayer = node.find_child("AnimationPlayer", true, false) as AnimationPlayer
		_set_visible_range(node, VISIBLE_RANGE)
		_human_nodes[i] = {"node": node, "file": file, "offset": off, "anim": ap, "scale": s}

	for idx in range(_critters.size()):
		var c: Dictionary = _critters[idx]
		var afile: String = str(c["model"])
		var spec: Dictionary = _ANIMAL.SPECS[afile] as Dictionary
		var sv: Vector3 = _ANIMAL.scale_vec_for(Assets.measure(afile).size, afile)
		var anode: Node3D = Assets.instance_model(afile, _real_animals,
			Vector3(float(c["pos"].x), Config.GROUND_Y, float(c["pos"].y)),
			float(c["yaw"]), -1.0, "", sv)
		if anode == null:
			continue
		anode.name = "RealAnimal_%d" % idx
		var base_y: float = anode.position.y
		var yaw_off: float = float(spec.get("yaw_off", 0.0))
		anode.transform = Transform3D(Basis(Vector3.UP, float(c["yaw"]) + yaw_off) * Basis.from_scale(sv),
			anode.position)
		_ANIMAL.apply_coat(anode, afile, Assets)
		Assets.fix_animal_node_scale_tracks(anode, afile)
		var aap: AnimationPlayer = anode.find_child("AnimationPlayer", true, false) as AnimationPlayer
		_set_critter_visibility_range(anode, 75.0)
		var tsz: Vector3 = _ANIMAL.size_for(afile)
		c["body"] = Vector3(maxf(tsz.x, 0.3) * 0.85, 1.0, maxf(tsz.z, 0.4) * 0.7)
		c["sep_r"] = maxf(0.7, maxf(tsz.x, tsz.z * 0.45))
		c["nat_walk"] = float(spec.get("nat_walk", 0.6))
		c["nat_run"] = float(spec.get("nat_run", 1.2))
		if afile == "animal_fox.glb":
			c["idle_speed"] = 0.55
		c["idle_suffix"] = _pick_idle_suffix(c)
		_critter_nodes[idx] = {"node": anode, "file": afile, "base_y": base_y, "anim": aap,
			"scale_vec": sv, "yaw_off": yaw_off, "gait": spec}
		_play_critter_anim(c, _critter_nodes[idx])
	print("NPC real_humans=", _human_nodes.size(), "/", _humans.size(),
		" real_animals=", _critter_nodes.size(), "/", _critters.size())



# 依据人物 id 确定性分配肤色/发色/上下装/鞋配色（规则与观察室共享于 npc/human_style.gd）
func _apply_human_outfit(root_node: Node3D, file: String, index: int) -> void:
	var palette: Dictionary = _STYLE.make_palette(index, file.contains("female"))
	_STYLE.apply_palette_to_node(root_node, file, palette, Assets)


func _has_skeleton(mi: MeshInstance3D) -> bool:
	return mi.get_parent() is Skeleton3D or mi.skin != null


func _set_critter_visibility_range(node: Node, range_m: float) -> void:
	if node is GeometryInstance3D:
		var gi: GeometryInstance3D = node as GeometryInstance3D
		gi.visibility_range_end = range_m
		gi.visibility_range_end_margin = 10.0
		gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	for child in node.get_children():
		_set_critter_visibility_range(child, range_m)


func _set_visible_range(node: Node, range_m: float) -> void:
	if node is GeometryInstance3D:
		var gi: GeometryInstance3D = node as GeometryInstance3D
		gi.visibility_range_end = 0.0
	for child in node.get_children():
		_set_visible_range(child, range_m)


# ---------------------------------------------------------------------------
# 人物动画：只用 HumanArmature|* 这套真动画。
# Armature|* 那套手臂旋转轨道只有 1 个关键帧且等于绑定姿势，播了也还是 T-pose。
# ---------------------------------------------------------------------------
func _anim_map(ap: AnimationPlayer, file: String) -> Dictionary:
	var key: String = "%d_%s" % [ap.get_instance_id(), file]
	# 防御性：只在映射非空或动画库确实为空时信任缓存；避免第 0 帧 GLB 动画库未就绪导致缓存空表后永不播放
	if _anim_maps.has(key):
		var cached: Dictionary = _anim_maps[key]
		if cached.size() > 0 or ap.get_animation_list().is_empty():
			return cached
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
			# 注意：GLB 里的 Man_Standing/Female_Standing 是「从坐姿起身」的 0.88s 片段，绝不是站立待机！
			m["stand_up"] = a
		elif low.ends_with("clapping"):
			m["clapping"] = a
		elif low.ends_with("sitting"):
			m["sitting"] = a
		var an: Animation = ap.get_animation(a)
		if an != null and an.loop_mode == Animation.LOOP_NONE and not low.ends_with("standing"):
			an.loop_mode = Animation.LOOP_LINEAR
	# 站立待机统一用平静的 idle（不用起身片段），避免假悬空坐下与假鼓掌
	if m.has("idle"):
		m["standing"] = m["idle"]
	if not m.has("walk") and m.has("run"):
		m["walk"] = m["run"]
	if m.size() > 0:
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
	elif st == "get_up":
		clip_key = "stand_up"
		speed = 1.0
	elif bool(h["moving"]):
		clip_key = "walk"
		var rs: float = float(h.get("real_speed", float(h["speed"])))
		var wref: float = float(HUMAN_WALK_REF.get(str(info.get("file", "")), 1.55)) * float(h.get("scale", 1.0))
		speed = clampf(rs / wref, 0.55, 1.6)
	else:
		# 全部原地站姿（聊天/看橱窗/驻足/店主招呼）统一用平静呼吸 idle：
		# 不用 Clapping 鼓掌，也不用 Man_Standing（那其实是起身动作）。
		clip_key = "idle"
		speed = float(h.get("idle_speed", 1.0))
	if not m.has(clip_key):
		clip_key = "idle"
	if not m.has(clip_key):
		return
	var clip: String = str(m[clip_key])
	if clip_key == "sitting":
		# 坐姿必须 0 交叉淡入再定格：play(clip, 0.15) 后立即 speed_scale=0 会把混合冻在 0%（人还在站着却悬在椅子上方）。
		if ap.current_animation != clip:
			ap.play(clip, 0.0)
			ap.seek(1.2, true)
		ap.speed_scale = 0.0
		return
	if clip_key == "stand_up":
		# 真正的起身片段只在起身时从头播一次（LOOP_NONE），播完由 get_up 状态计时切回走路/待机
		if ap.current_animation != clip:
			ap.play(clip, 0.0)
			ap.seek(0.0, true)
		ap.speed_scale = 1.0
		return
	if ap.current_animation != clip:
		ap.play(clip, 0.35)
		if clip_key == "idle":
			var an: Animation = ap.get_animation(clip)
			if an != null and an.length > 0.5:
				var off_t: float = fposmod(float(h["phase"]) * 0.73 + float(h["id"]) * 0.41, an.length * 0.85)
				ap.seek(off_t, true)
	ap.speed_scale = move_toward(ap.speed_scale, speed, 0.12)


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


func _pick_idle_suffix(c: Dictionary) -> String:
	var gait: Dictionary = _ANIMAL.SPECS.get(str(c.get("model", "Cow.glb")), {}) as Dictionary
	var arr: Array = gait.get("idles", ["Idle"]) as Array
	if arr.is_empty():
		return "Idle"
	var n: int = int(c.get("idle_cycle", 0))
	c["idle_cycle"] = n + 1
	return str(arr[posmod(n + int(c.get("idx", 0)), arr.size())])


func _play_critter_anim(c: Dictionary, info: Dictionary) -> void:
	var ap: AnimationPlayer = info.get("anim") as AnimationPlayer
	if ap == null:
		return
	var is_bird: bool = str(c["kind"]) == "bird"
	var v: float = float(c["cur_speed"])
	var gait: Dictionary = info.get("gait", {}) as Dictionary
	var clip_key: String = "idle"
	var suffix: String = ""
	var ref_v: float = maxf(float(c["nat_walk"]), 0.05)
	var speed: float = 1.0
	if is_bird:
		suffix = BIRD_FLAP
		speed = 1.15
	elif v > 0.06:
		if float(c["trot_t"]) > 0.0 and v > float(c["nat_walk"]) * 1.15:
			clip_key = "run"
			suffix = str(gait.get("run", "Run"))
			ref_v = maxf(float(c["nat_run"]), 0.05)
		else:
			clip_key = "walk"
			suffix = str(gait.get("walk", "Walk"))
		speed = clampf(v / ref_v, 0.8, 1.65)
	else:
		var idles: Array = gait.get("idles", ["Idle"]) as Array
		var def_idle: String = str(idles[0]) if idles.size() > 0 else "Idle"
		suffix = str(c.get("idle_suffix", def_idle))
		speed = float(c.get("idle_speed", 1.0))
	# 缓存 key 含片段后缀：轮换 Idle_001/002 等站姿变体时不会互相覆盖缓存
	var cache_key: String = "%d_%s" % [ap.get_instance_id(), suffix]
	if not _anim_cache.has(cache_key):
		var found: String = _find_clip(ap, suffix)
		if found == "" and clip_key != "idle":
			found = _find_clip(ap, str(gait.get("walk", "Walk")))
		if found == "" and clip_key == "idle":
			found = _find_clip(ap, "Idle")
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
		if clip_key == "idle":
			var an_i: Animation = ap.get_animation(clip)
			if an_i != null and an_i.length > 0.2:
				ap.seek(fposmod(float(c.get("idle_seek", 0.0)), an_i.length), true)
	ap.speed_scale = speed


func _on_time_changed(_preset: String) -> void:
	_night_target = 1.0 if GameState.current_time == "night" else 0.0
	if GameState.current_time != "night":
		for i in range(_humans.size()):
			var hw: Dictionary = _humans[i]
			if bool(hw.get("indoors", false)) and bool(hw.get("indoors_is_home", false)):
				hw["indoors_t"] = minf(float(hw.get("indoors_t", 10.0)), randf_range(0.3, 4.2))
	elif _life_ready and _humans.size() > 0:
		# 入夜不久：大部分户外住户开始收工往自己家走（留约四分之一夜归人保持街面生气）
		for i in range(_humans.size()):
			var hn: Dictionary = _humans[i]
			if bool(hn.get("indoors", false)) or int(hn.get("id", -1)) == _talk_hold_id:
				continue
			if str(hn.get("role", "")) == "keeper":
				continue
			if str(hn.get("state", "")) in ["idle", "stroll", "greet", "browse"] and (int(hn.get("id", 0)) % 4) != 0:
				_assign_next_life_task(hn, i)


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
		"idle_speed": 0.88 + fposmod(float(index) * 0.371, 0.24),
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
		"real_speed": 0.0,
		"visits": 0,
		"shop": -1,
		"bench": -1,
		"partner": -1,
		"home": Vector2.ZERO,
		"home_yaw": 0.0,
		"gate": false,
		"sit_lift": 0.0,
	}
	_attach_biography(h)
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
			_attach_biography(h)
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
		_place_on_street(hf)


# ---------------------------------------------------------------------------
# 人物小传：为每一位街头居民/店主挂载独立小传，行为权重、步速与交谈时长全部由此推导
# ---------------------------------------------------------------------------
func _shop_kind_of(h: Dictionary) -> String:
	var si: int = int(h.get("shop", -1))
	if str(h.get("role", "")) == "keeper" and si >= 0 and si < _shops.size():
		return str(Config.SHOP_TYPES[int(_shops[si]["type"]) % Config.SHOP_TYPES.size()])
	return ""


func _attach_biography(h: Dictionary) -> void:
	var idx: int = int(h.get("id", 0))
	var role: String = str(h.get("role", "visitor"))
	var bio: Dictionary = BIO_LIBRARY.base_bio_for_key("ambient:%d" % idx)
	var der: Dictionary = BIO_ENGINE.derive_from_biography(bio)
	h["bio"] = bio
	h["age"] = int(bio.get("age", 30))
	h["pronoun"] = str(bio.get("pronoun", "他"))
	h["bio_basis"] = (der["basis"] as Array).duplicate()
	h["bio_traits"] = (der["traits"] as Dictionary).duplicate()
	h["behavior"] = (der["behavior"] as Dictionary).duplicate()
	# 人格画像卡（如已离线生成）融合 35% 传记评估值作为锚点，之后漂移只存 drift 字段不改锚点
	var pcard: Dictionary = BIO_LIBRARY.personality_card("ambient:%d" % idx)
	var pc_b: Dictionary = (pcard.get("anchor_behavior", {}) as Dictionary) if pcard.get("anchor_behavior", {}) is Dictionary else {}
	var pc_t: Dictionary = (pcard.get("anchor_traits", {}) as Dictionary) if pcard.get("anchor_traits", {}) is Dictionary else {}
	for bk in (h["behavior"] as Dictionary).keys():
		if pc_b.has(bk):
			h["behavior"][bk] = clampf(snappedf(float(h["behavior"][bk]) * 0.65 + float(pc_b[bk]) * 0.35, 0.01), 0.05, 0.98)
	for tk in (h["bio_traits"] as Dictionary).keys():
		if pc_t.has(tk):
			h["bio_traits"][tk] = clampf(snappedf(float(h["bio_traits"][tk]) * 0.65 + float(pc_t[tk]) * 0.35, 0.01), 0.05, 0.98)
	h["traits"] = (h["bio_traits"] as Dictionary).duplicate(true)
	h["behavior_params"] = (h["behavior"] as Dictionary).duplicate(true)
	ACTOR_STATE.ensure_drift_fields(h)
	h["behavior_weights"] = BIO_ENGINE.derive_decision_weights(h["behavior"] as Dictionary)
	h["bio_name"] = str(BIO_LIBRARY.bible_for_key("ambient:%d" % idx).get("name", "市民%d" % idx))
	h["bio_tone"] = str(bio["tone_tag"])
	if not h.has("citizen_affinity"):
		h["citizen_affinity"] = 18.0
		h["met_count"] = 0
		h["tea_day"] = -1
		h["listen_day"] = -1
		h["story_told"] = false
		h["citizen_memories"] = []


func _pace_bias(h: Dictionary) -> float:
	var b: Dictionary = h.get("behavior", {})
	return clampf(0.86 + 0.26 * float(b.get("wander_tendency", 0.5)), 0.88, 1.18)


func _behavior_summary_text(b: Dictionary) -> String:
	var soc_s: String = "外向爱攀谈" if float(b.get("social_initiative", 0.5)) >= 0.55 else ("内敛慢热" if float(b.get("social_initiative", 0.5)) <= 0.38 else "待人适中")
	var wn_s: String = "爱走动" if float(b.get("wander_tendency", 0.5)) >= 0.58 else ("喜静坐少走动" if float(b.get("wander_tendency", 0.5)) <= 0.38 else "动静适中")
	var gr_s: String = "记仇记恩长久" if float(b.get("grudge_retention", 0.4)) >= 0.6 else ("宽厚易释怀" if float(b.get("grudge_retention", 0.4)) <= 0.25 else "恩怨有度")
	var fr_s: String = "精打细算" if float(b.get("frugality", 0.45)) >= 0.65 else ("舍得投入" if float(b.get("frugality", 0.45)) <= 0.32 else "量入为出")
	return soc_s + " · " + wn_s + " · " + gr_s + " · " + fr_s


func citizen_doing_text(h: Dictionary) -> String:
	if bool(h.get("indoors", false)):
		return "正在家里或店里屋内歇着/办事"
	var st_now: String = str(h.get("state", ""))
	var tk: Dictionary = h.get("task", {}) as Dictionary
	if not tk.is_empty() and st_now in ["to_task", "task_do", "entering"]:
		var si_t: int = int(tk.get("shop", -1))
		var shop_nm: String = str(Config.SHOP_NAMES[int(_shops[si_t]["type"]) % Config.SHOP_NAMES.size()]) if si_t >= 0 and si_t < _shops.size() else "铺子"
		match str(tk.get("kind", "")):
			"buy": return "正去「%s」买货置办东西" % shop_nm
			"tea": return "正要去「%s」喝茶歇脚" % shop_nm
			"fetch_box": return "正去「%s」取货准备搬运" % shop_nm
			"deliver_box": return "正扛着货箱给「%s」送货" % shop_nm
			"visit_friend": return "正去找熟人朋友串门聊天"
			"enter_home": return "正往家里走准备进屋" if st_now == "to_task" else "正要跨进家门进屋"
			"enter_shop_inn": return "正往客栈走去投宿"
			"keeper_visit": return "正出门去邻店串门"
	match st_now:
		"stroll": return "在街上散步闲逛"
		"walk": return "正赶路进城/过街"
		"to_shop": return "正走去店铺看看货"
		"browse": return "正在橱窗前挑选东西"
		"to_bench": return "正走去长椅歇脚"
		"sit": return "坐在长椅上歇脚晒太阳"
		"get_up": return "正从长椅上起身"
		"to_chat": return "正迎上去找熟人搭话"
		"chat": return "正和街坊站着聊天"
		"greet": return "正驻足看街景与橱窗"
		"tend": return "正在柜台后照看生意"
		"hail": return "正在店门口吆喝招呼客人"
		"arrange": return "正在店里整理货品"
		"leave": return "逛得差不多了，正往城外赶路"
	return "在街上慢悠悠走着"


# 玩家正在和某位市民聊天时的原地停留锚点（关窗或模态关闭自动释放，绝不会把人锁死）
var _talk_hold_id: int = -1
var _talk_hold_pos: Vector2 = Vector2.ZERO

func set_player_talk_hold(citizen_id: int) -> void:
	_talk_hold_id = citizen_id
	var ii: int = _ambient_index(citizen_id)
	if ii >= 0:
		_talk_hold_pos = (_humans[ii]["pos"] as Vector2)

func clear_player_talk_hold() -> void:
	var old_id: int = _talk_hold_id
	_talk_hold_id = -1
	if old_id >= 0:
		var oi: int = _ambient_index(old_id)
		if oi >= 0 and oi < _humans.size():
			var oh: Dictionary = _humans[oi]
			if bool(oh.get("visit_return_home", false)) and not bool(oh.get("indoors", false)):
				oh["visit_return_home"] = false
				_force_home_task_for(oh, oi)


func apply_residence_overrides(registry: RefCounted) -> void:
	if registry == null:
		return
	for i in range(_humans.size()):
		var h: Dictionary = _humans[i]
		var cid: int = int(h.get("id", -1))
		var key_s: String = "cit:%d" % cid
		var u: Dictionary = registry.unit_for(key_s)
		if u.is_empty():
			continue
		if not h.has("life"):
			continue
		var life: Dictionary = h["life"]
		life["home_door"] = u["door_pos"] as Vector2
		life["home_door_in"] = u["door_in"] as Vector2
		life["home_door_yaw"] = float(u.get("door_yaw", 0.0))
		life["home_unit_id"] = str(u["id"])
		if str(h.get("role", "")) != "keeper":
			life["kind"] = STREET_LIFE.KIND_RESIDENT
		var bid_u: String = str(u.get("building_id", ""))
		if registry.buildings.has(bid_u):
			var b_d: Dictionary = registry.buildings[bid_u] as Dictionary
			life["home_route_tail"] = (b_d.get("route_tail", []) as Array).duplicate()
		h["life"] = life
		h["home_address"] = str(u.get("label", ""))
		h["res_kind"] = str(u.get("kind", "apartment"))
		h["has_assigned_home"] = true


func summon_citizen_to_home_door(cit_id: int, door_p: Vector2) -> void:
	var ii: int = _ambient_index(cit_id)
	if ii < 0 or ii >= _humans.size():
		return
	var h: Dictionary = _humans[ii]
	h["indoors"] = false
	h["indoors_t"] = 0.0
	h["indoors_is_home"] = false
	h["ghost"] = false
	h["anchored"] = true
	h["active"] = true
	h["path"] = []
	h["task"] = {}
	h["state"] = "idle"
	h["state_t"] = 8.0
	var spot: Vector2 = _free_spot_near_local(door_p, 2.2)
	h["pos"] = spot
	h["exit_pos"] = spot
	h["visit_return_home"] = true
	h["bubble_t"] = 0.0
	if _player_ref != null:
		var dx: float = _player_ref.global_position.x - spot.x
		var dz: float = _player_ref.global_position.z - spot.y
		h["target_yaw"] = atan2(dx, dz)
	h["yaw"] = float(h["target_yaw"])
	_sync_all()


func _free_spot_near_local(ideal: Vector2, search_r: float) -> Vector2:
	if _actor_free(ideal) and _clear_of_benches(ideal, 1.2):
		return ideal
	for r in [0.6, 1.2, 1.8, 2.6, search_r + 1.0]:
		for k in range(12):
			var a: float = float(k) * TAU / 12.0
			var c: Vector2 = ideal + Vector2(cos(a), sin(a)) * float(r)
			if _actor_free(c) and _clear_of_benches(c, 1.1):
				return c
	return ideal


func ensure_citizen_visible_for_chat(cit_id: int) -> void:
	var ii: int = _ambient_index(cit_id)
	if ii < 0 or ii >= _humans.size():
		return
	var h: Dictionary = _humans[ii]
	if bool(h.get("indoors", false)):
		var dp: Vector2 = h["pos"] as Vector2
		if h.has("life") and (h["life"] as Dictionary).has("home_door"):
			dp = (h["life"] as Dictionary)["home_door"] as Vector2
		summon_citizen_to_home_door(cit_id, dp)


func _seg_ok_walk(a: Vector2, b: Vector2) -> bool:
	var d: float = a.distance_to(b)
	var steps: int = maxi(1, int(ceil(d / 0.6)))
	for i in range(steps + 1):
		if not _actor_free(a.lerp(b, float(i) / float(steps))):
			return false
	return true


func _build_home_path(h: Dictionary, door_p: Vector2) -> Array:
	var cur: Vector2 = h["pos"] as Vector2
	if h.has("life"):
		var tail: Array = (h["life"] as Dictionary).get("home_route_tail", []) as Array
		if tail.size() >= 2:
			var tail0: Vector2 = tail[0] as Vector2
			var lane_cx: float = clampf(tail0.x, -3.0, 3.0)
			var head_p: Array = []
			# 先沿当前 z 平移到主街安全带（若此段受阻则先斜切到 lane_cx 再下到横街）
			if _seg_ok_walk(cur, Vector2(lane_cx, cur.y)):
				head_p = [Vector2(lane_cx, cur.y), Vector2(lane_cx, tail0.y), tail0]
			else:
				head_p = [Vector2(lane_cx, cur.y), tail0]
			var out_p: Array = []
			var last_p: Vector2 = cur
			for wp_all in head_p:
				var wv: Vector2 = wp_all as Vector2
				if wv.distance_to(last_p) >= 0.5:
					out_p.append(wv)
					last_p = wv
			for wp_t in tail.slice(1, tail.size()):
				var wv2: Vector2 = wp_t as Vector2
				if wv2.distance_to(last_p) >= 0.45:
					out_p.append(wv2)
					last_p = wv2
			if door_p.distance_to(last_p) >= 0.2:
				out_p.append(door_p)
			if not out_p.is_empty():
				return out_p
	# 优先标准街心折线路径：若全程不撞建筑占位就直接走
	var standard: Array = _build_life_path(cur, door_p)
	var prev: Vector2 = cur
	var all_ok: bool = true
	for wp in standard:
		if not _seg_ok_walk(prev, wp as Vector2):
			all_ok = false
			break
		prev = wp as Vector2
	if all_ok:
		return standard
	# 否则搜索一条「街心纵巷 / 侧巷走廊」绕行路径到楼栋单元门
	var side_s: float = -1.0 if cur.x < 0.0 else 1.0
	var side_d: float = -1.0 if door_p.x < 0.0 else 1.0
	var cxs: Array = [side_d * 3.0, side_s * 3.0, side_d * 4.8, side_s * 4.8, side_d * 8.2, side_s * 8.2, side_d * 12.5, 0.0]
	for cx_v in cxs:
		var cx: float = float(cx_v)
		var wps: Array = [Vector2(cx, cur.y), Vector2(cx, door_p.y), door_p]
		var clean_w: Array = []
		var p0: Vector2 = cur
		var ok2: bool = true
		for w_it in wps:
			var wp2: Vector2 = w_it as Vector2
			if wp2.distance_to(p0) < 0.35:
				continue
			if not _seg_ok_walk(p0, wp2):
				ok2 = false
				break
			clean_w.append(wp2)
			p0 = wp2
		if ok2 and not clean_w.is_empty():
			return clean_w
	return standard


func _force_home_task_for(h: Dictionary, index: int) -> void:
	if not h.has("life") or str(h.get("state", "")) in ["sit", "get_up"]:
		return
	var life: Dictionary = h["life"]
	var dp: Vector2 = life.get("home_door", h["pos"]) as Vector2
	var dur_n: float = randf_range(80.0, 140.0) if GameState.current_time == "night" else randf_range(14.0, 24.0)
	var t: Dictionary = {"kind": "enter_home", "pos": dp, "shop": -1, "target_id": -1, "dur": dur_n, "prop": "", "bubble": "回家了"}
	h["task"] = t
	h["path"] = _build_home_path(h, dp)
	h["path_i"] = 0
	h["state"] = "to_task"
	h["task_walk_t"] = 0.0
	h["anchored"] = false
	h["ghost"] = false
	h["moving"] = false


func _ambient_index(idx: int) -> int:
	for i in range(_humans.size()):
		if int(_humans[i]["id"]) == idx:
			return i
	return -1


func get_citizen_count() -> int:
	return _humans.size()


func get_citizen_ids() -> Array:
	var out: Array = []
	for h in _humans:
		out.append(int(h["id"]))
	return out


func get_citizen_brief(index: int) -> Dictionary:
	var ii: int = _ambient_index(index)
	if ii < 0:
		return {}
	var h: Dictionary = _humans[ii]
	var p: Vector2 = h["pos"]
	var bk: Dictionary = BIO_LIBRARY.get_book("ambient:%d" % index)
	return {
		"index": index, "name": str(h["bio_name"]), "role": str(h["role"]),
		"pos": Vector3(p.x, Config.GROUND_Y, p.y), "active": bool(h["active"]),
		"doing": citizen_doing_text(h), "bio_preview": str(bk["preview"]),
		"bio_total_chars": int(bk["total_chars"]), "bio_complete": bool(bk["complete"]),
		"bio_source": str(bk["source"]), "bio_min_chars": int(bk["min_chars"]),
		"behavior_summary": _behavior_summary_text(h.get("behavior", {})),
		"behavior": (h.get("behavior", {}) as Dictionary).duplicate(),
		"bio": h["bio"],
		"bio_basis": (h.get("bio_basis", []) as Array).duplicate(),
	}


func get_nearest_ambient_citizen(player_pos: Vector3, max_dist: float = 2.2) -> Dictionary:
	var p2 := Vector2(player_pos.x, player_pos.z)
	var best: Dictionary = {}
	var best_d: float = max_dist
	for h in _humans:
		if not bool(h["active"]):
			continue
		if str(h["role"]) == "keeper" or str(h["state"]) == "sit" or bool(h["ghost"]):
			continue
		var hp: Vector2 = h["pos"]
		var d: float = p2.distance_to(hp)
		if d < best_d:
			best_d = d
			best = {"index": int(h["id"]), "name": str(h["bio_name"]), "dist": d}
	return best


func _citizen_greeting(h: Dictionary) -> String:
	var doing_s: String = citizen_doing_text(h)
	var met: int = int(h["met_count"])
	var cid: int = int(h.get("id", 0))
	var tone: String = str(h["bio_tone"])
	var is_keeper: bool = str(h.get("role", "")) == "keeper"

	# 初次见面/还不熟：只说当下街头的自然搭话，绝不主动背老家、出身、人生履历
	if met <= 0:
		if is_keeper:
			var k_lines: Array = ["来啦？随便看看，不急着买。", "你好呀，进店坐会儿，需要啥跟我说。", "客官来了，慢慢看，看中啥喊我一声。"]
			return str(k_lines[posmod(cid, k_lines.size())])
		var s_lines: Array = []
		match tone:
			"sociable_granny", "forgiven_healer":
				s_lines = ["哟，面生得很呐！找我有事？", "你好呀！刚想找人唠两句呢，啥事？"]
			"proud_veteran", "rule_guardian":
				s_lines = ["你好。有什么事吗？", "你好，找我有什么事？"]
			"bookworm_lonely":
				s_lines = ["啊……你好。你也在这附近逛？", "你好。刚才走神了，你找我有事？"]
			"wandering_traveler":
				s_lines = ["你好，也是路过这条街的？", "朋友，面生得很，有事吗？"]
			_:
				s_lines = ["你好呀，有什么事吗？", "你好，有什么事需要帮忙的吗？"]
		return str(s_lines[posmod(cid + met, s_lines.size())])

	# 见过一两面：认得对方，自然打招呼，不重复背出身
	if met < 3:
		var a_lines: Array = ["哎，又是你呀，今儿个不忙？", "是你呀，又在这条街碰见了。", "你好呀，又遇见你了，随便聊两句？"]
		return str(a_lines[posmod(cid + met, a_lines.size())])

	# 老熟人了：可以带出熟悉感、共同记忆或当下状态
	var aff_g: float = float(h.get("citizen_affinity", 18.0))
	var op_cg: float = float((h.get("rel_posture", {"open_to_player": 0.0}) as Dictionary).get("open_to_player", 0.0))
	if not (h.get("micro_notes", []) as Array).is_empty() or absf(op_cg) >= 0.02:
		var tier_g: String = "softening"
		if op_cg < -0.025:
			tier_g = "guarded"
		elif aff_g >= 55.0 and op_cg > 0.03:
			tier_g = "familiar"
		var cline: String = BIO_LIBRARY.tone_tier_line("ambient:%d" % cid, tier_g, Society.day + cid * 3)
		if cline != "":
			return cline
	if int(h.get("tea_day", -1)) >= 0:
		return "哟，是你呀！上次那碗热茶我到现在还记着呢。这会儿%s——来，再跟我说道说道。" % doing_s
	return "哟，老朋友来了！我正%s呢，今儿个想聊点啥？" % doing_s


func get_citizen_talk_menu(index: int) -> Dictionary:
	var ii: int = _ambient_index(index)
	if ii < 0:
		return {}
	var h: Dictionary = _humans[ii]
	var bio: Dictionary = h["bio"]
	var beh: Dictionary = h.get("behavior", {})
	var aff: float = float(h["citizen_affinity"])
	var met: int = int(h["met_count"])
	var role_s: String = "店主 · " + _shop_kind_of(h) + "字号掌柜" if str(h["role"]) == "keeper" else ("客栈住客" if str(h.get("res_kind", "")) == "inn" else "常住居民")
	var pron: String = str(h.get("pronoun", "他"))
	var doing_s: String = citizen_doing_text(h)
	var impression: String = "初次见面，对你有些好奇" if met == 0 else ("觉得你是个懂礼貌、愿意听人说话的朋友" if aff >= 45.0 else "跟你聊过几句，还算聊得来")
	if aff >= 75.0:
		impression = "把你当成能说心里话的知己了"
	var listen_done: bool = int(h["listen_day"]) == Society.day
	var tea_done: bool = int(h["tea_day"]) == Society.day
	var secrets: Array = []
	if met >= 2:
		secrets.append("心底信念：「%s」" % str(bio["belief"]))
		secrets.append("最怕的事：%s" % str(bio["fear"]))
	var bk_menu: Dictionary = BIO_LIBRARY.get_book("ambient:%d" % index)
	var prof: Dictionary = {
		"name": str(h["bio_name"]),
		"role_title": role_s,
		"mood": doing_s,
		"age": int(h.get("age", int(bio.get("age", 32)))),
		"pronoun": pron,
		"care": str(bio.get("life_goal", "把眼前的日子过好")),
		"impression": impression,
		"social": "来自%s；说话风格：%s" % [str(bio["origin"]), str(bio["speech_style"])],
		"trait_hint": BIO_ENGINE.trait_phrase(h.get("bio_traits", {})),
		"bottom_line": str(bio["fear"]),
		"stress": 20 + int((1.0 - float(beh.get("resilience", 0.5))) * 45.0),
		"trust": aff,
		"affinity": clampf(aff - 30.0, -100.0, 100.0),
		"stance": 0,
		"concern": str(bio.get("life_goal", "")),
		"secret_count_revealed": secrets.size(),
		"secrets": secrets,
		"secret_hint": "再跟%s聊一两次（或请%s喝杯热茶），多了解几次后%s会跟你说心里话" % [pron, pron, pron],
		"bio_preview": str(bk_menu["preview"]),
		"bio_chapters": bk_menu["chapters"],
		"bio_source": str(bk_menu["source"]), "bio_complete": bool(bk_menu["complete"]),
		"bio_min_chars": int(bk_menu["min_chars"]), "bio_total_chars": int(bk_menu["total_chars"]),
		"bio_title": str(bk_menu["title"]),
		"bio_basis": (h["bio_basis"] as Array).duplicate(),
		"behavior_summary": _behavior_summary_text(beh),
		"micro_notes": (h.get("micro_notes", []) as Array).duplicate(true),
		"micro_posture": ACTOR_STATE.micro_posture_text(h),
		"home_address": str(h.get("home_address", "")),
	}
	var opts: Array = [
		{"id": "listen", "label": ("跟%s聊聊%s正惦记的事（今天已经聊过，仍可闲聊）" % [pron, pron] if listen_done else "耐心听%s聊聊最近的心事（今天首次深聊加分）" % pron), "desc": "聊%s的人生心愿与眼下挂念的事" % pron, "disabled": false},
		{"id": "story", "label": "听%s讲讲自己的出身与人生经历（人物小传）" % pron, "desc": "听%s亲口讲述小传里最关键的人生转折" % pron, "disabled": false},
		{"id": "tea", "label": ("请%s喝杯路边热茶（今天已经请过了）" % pron if tea_done else "请%s喝杯路边热茶（拉近关系，每天一次）" % pron), "desc": "一杯热茶的善意，由%s的小传性格决定%s有多感动" % [pron, pron], "disabled": tea_done, "disabled_reason": "今天已经请过%s喝茶了" % pron},
		{"id": "close_citizen", "label": "微笑道别，不打扰%s赶路" % pron, "desc": "结束这次街头偶遇", "disabled": false},
	]
	return {
		"profile": prof, "greeting": _citizen_greeting(h), "options": opts,
		"politics": "这是一位由独立小传驱动的街头市民：性格、说话口吻与日常行为都由他的经历推导，街头闲聊不消耗治理精力。",
		"footer_text": "街头偶遇 · 不消耗精力 · 好感 %d / 100 · 已交谈 %d 次" % [int(aff), met],
	}


func citizen_talk_action(index: int, action_id: String) -> Dictionary:
	var ii: int = _ambient_index(index)
	if ii < 0:
		return {"ok": false, "text": "这位市民已经走远了。"}
	var h: Dictionary = _humans[ii]
	var pron: String = str(h.get("pronoun", "他"))
	if action_id == "close_citizen":
		return {"ok": true, "text": "你们互相点头道别，%s继续自己的行程。" % pron, "trace": [], "close_after": true}
	var bio: Dictionary = h["bio"]
	var beh: Dictionary = h.get("behavior", {})
	var aff: float = float(h["citizen_affinity"])
	var trace: Array = []
	var text_s: String = ""
	var mult: float = 0.75 + 0.55 * float(beh.get("social_initiative", 0.5))
	if action_id == "listen":
		var bonus: float = 3.0 if int(h["listen_day"]) == Society.day else 6.0
		h["listen_day"] = Society.day
		h["met_count"] = int(h["met_count"]) + 1
		aff = clampf(aff + bonus * mult, 0.0, 100.0)
		text_s = "「我这辈子就想%s。可别看我平时这样，最怕的还是%s。」%s一边说一边看了看你，语气比刚才放松了不少。" % [str(bio.get("life_goal", "踏实过日子")), str(bio["fear"]), pron]
		trace = ["信任/好感 +%d（受%s的社交主动性 %.2f 影响）" % [int(bonus * mult), pron, float(beh.get("social_initiative", 0.5))], "交谈次数 +1"]
	elif action_id == "story":
		var tps: Array = bio["turning_points"]
		var t0: Dictionary = tps[0] as Dictionary
		var t1: Dictionary = tps[1] as Dictionary
		var a0: int = int(t0["age"])
		var a1: int = int(t1["age"])
		var ev0: String = BIO_LIBRARY.pronoun_text(str(t0["event"]), pron)
		var ev1: String = BIO_LIBRARY.pronoun_text(str(t1["event"]), pron)
		var later_phrase: String = ("后来 %d 岁那年，又" % a1) if a1 > a0 else "同一年里又"
		text_s = "「不瞒你说，我是%s出来的。」%s叹了口气又笑了笑，「%d 岁那年，%s；%s%s。打那以后我就认准了一个理：%s。」" % [
			str(bio["origin"]), pron, a0, ev0, later_phrase, ev1, str(bio["belief"])]
		if not bool(h["story_told"]):
			h["story_told"] = true
			h["met_count"] = int(h["met_count"]) + 1
			aff = clampf(aff + 5.0, 0.0, 100.0)
			trace = ["首次讲述人生故事：好感 +5，隐情（信念/恐惧）已解锁", "右侧「人物小传」可查看完整经历与行为逻辑溯源"]
		else:
			trace = ["重温经历（好感已加过）"]
	elif action_id == "tea":
		if int(h["tea_day"]) == Society.day:
			return {"ok": false, "text": "今天已经请%s喝过茶啦，%s摆摆手说不能再让你破费。明天再请吧。" % [pron, pron], "trace": [], "menu": get_citizen_talk_menu(index)}
		h["tea_day"] = Society.day
		h["met_count"] = int(h["met_count"]) + 1
		var tea_gain: float = 10.0 + 8.0 * float(beh.get("frugality", 0.45))
		aff = clampf(aff + tea_gain, 0.0, 100.0)
		(h["citizen_memories"] as Array).append("第%d天请我喝过热茶" % Society.day)
		text_s = "%s双手接过热茶，捧在手心里暖了暖：「%s……哎，出门在外有人惦记着的感觉真好。」（%s的节俭度 %.2f 让%s对这杯热茶格外珍惜）" % [pron, str(bio["speech_style"]), pron, float(beh.get("frugality", 0.45)), pron]
		trace = ["好感 +%d（节俭度越高越觉得这份心意珍贵）" % int(tea_gain), "记住了一份温暖记忆"]
	else:
		return {"ok": false, "text": "未知动作。", "trace": []}
	h["citizen_affinity"] = aff
	if action_id == "tea":
		ACTOR_STATE.record_micro_experience(h, "tea", 1.5, Society.day)
	elif action_id == "story":
		ACTOR_STATE.record_micro_experience(h, "story", 1.1, Society.day)
	else:
		ACTOR_STATE.record_micro_experience(h, "warm", 1.2, Society.day)
	return {"ok": true, "text": text_s, "trace": trace, "menu": get_citizen_talk_menu(index)}


# 开局把已经在街上的人放到随机位置：75% 落在主街核心 [-50,164]（含骑楼与南段商业街），25% 在北段
func _street_z(_hot_ratio: float) -> float:
	if randf() < 0.75:
		return randf_range(-50.0, 164.0)
	return randf_range(-108.0, -50.0)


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
		var sz: float = float(_shops[i]["z"])
		if sz >= -135.0 and sz <= 100.0:
			cand.append(i)
	if cand.size() < n:
		cand.clear()
		for i in range(_shops.size()):
			cand.append(i)
	cand.sort_custom(func(a: int, b: int) -> bool:
		var za: float = float(_shops[a]["z"])
		var zb: float = float(_shops[b]["z"])
		if absf(za - zb) < 0.1:
			return float(_shops[a]["side"]) < float(_shops[b]["side"])
		return za < zb)
	var out: Array[int] = []
	var m: int = cand.size()
	if m == 0 or n <= 0:
		return out
	var used: Dictionary = {}
	for k in range(n):
		var idx_pos: int = int(round(float(k) * float(m - 1) / float(maxi(n - 1, 1))))
		while used.has(idx_pos) and idx_pos < m - 1:
			idx_pos += 1
		used[idx_pos] = true
		out.append(cand[idx_pos])
	return out

# ---------------------------------------------------------------------------
# 路网：城门 → 路肩 → 步行街入口；街内一律走 |x| <= LANE_HALF 的安全带
# ---------------------------------------------------------------------------
func _enter_path(gi: int, lane_x: float, use_gate: bool) -> Array:
	var e: float = ROAD_EDGE
	if not use_gate:
		# 街口进出：直接出现在步行街两端（z=±182 仍在纵向道路上，两侧无建筑）
		var sz: float = 152.0 if gi % 2 == 0 else -152.0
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
	if h.has("life"):
		(h["life"] as Dictionary)["task_rounds"] = 0
	h["carry_kind"] = ""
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
	var spd_scale_eff: float = _speed_scale
	if str(h.get("state", "")) == "to_task" and str((h.get("task", {}) as Dictionary).get("kind", "")) == "enter_home":
		spd_scale_eff = maxf(_speed_scale, 0.95)
	var v: float = float(h["speed"]) * float(h["speed_mul"]) * spd_scale_eff
	var step: float = v * dt
	var arrive_r: float = maxf(step, 0.85 if i < path.size() - 1 else 0.18)
	if dist <= arrive_r:
		h["path_i"] = i + 1
		h["stuck"] = 0.0
		if i < path.size() - 1:
			# 中间路点提前切向，拐角走圆弧而不是直角折线
			return false
		h["pos"] = target
		return true
	var dir: Vector2 = to / dist
	var want_yaw: float = atan2(dir.x, dir.y)
	var yaw_diff: float = wrapf(want_yaw - float(h["yaw"]), -PI, PI)
	var yaw_rate: float = 6.5
	h["yaw"] = float(h["yaw"]) + clampf(yaw_diff, -yaw_rate * dt, yaw_rate * dt)
	h["target_yaw"] = want_yaw
	# 位移方向紧贴身体当前朝向：急转弯时先转身再迈步，杜绝横移螃蟹步
	var fwd: Vector2 = Vector2(sin(float(h["yaw"])), cos(float(h["yaw"])))
	var blend: float = clampf(1.0 - absf(yaw_diff) / 1.35, 0.0, 0.85)
	var move_dir: Vector2 = fwd.lerp(dir, blend).normalized()
	# 急转弯时适当放慢脚步，real_speed 同步驱动步频，避免原地快转或滑步
	var turn_slow: float = clampf(cos(yaw_diff), 0.45, 1.0)
	step *= turn_slow
	var next_pos: Vector2 = pos + move_dir * step
	if not bool(h["ghost"]) and not _actor_free(next_pos):
		next_pos = pos
		var best_score: float = INF
		for ang in [0.55, -0.55, 1.05, -1.05, 1.45, -1.45]:
			var cd: Vector2 = pos + dir.rotated(ang) * step * 1.4
			if _actor_free(cd):
				var sc: float = cd.distance_to(target) + absf(ang) * 0.06
				if sc < best_score:
					best_score = sc
					next_pos = cd
	var progress: float = dist - next_pos.distance_to(target)
	h["pos"] = next_pos
	if progress > step * 0.15:
		h["stuck"] = maxf(0.0, float(h["stuck"]) - dt * 2.0)
	else:
		h["stuck"] = float(h["stuck"]) + dt
	if float(h["stuck"]) > 1.4:
		if i < path.size() - 1:
			h["path_i"] = i + 1
			h["stuck"] = 0.0
			return false
		# 终点前最后一小段受阻：够近就算到；否则去长椅的放弃该椅，生活任务的等 stuck>2.4 换任务
		if pos.distance_to(target) < 1.6:
			h["path_i"] = i + 1
			h["stuck"] = 0.0
			return true
		if str(h["state"]) == "to_bench" and float(h["stuck"]) > 2.2:
			h["stuck"] = 0.0
			_release(h)
			h["ghost"] = false
			h["sit_lift"] = 0.0
			_start_stroll(h)
		return false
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
	if _life_ready and str(h.get("role", "")) != "keeper" and h.has("life"):
		_assign_next_life_task(h, index)
		return
	var just_stood_now: bool = bool(h.get("just_stood", false))
	h["just_stood"] = false
	var role: String = str(h["role"])
	var visits: int = int(h["visits"])
	var max_visits: int = 2
	if role != "visitor" and visits >= max_visits:
		_start_leave(h, index)
		return
	var w: Dictionary = (h.get("behavior_weights", BIO_ENGINE.derive_decision_weights(h.get("behavior", {}))) as Dictionary).duplicate()
	var op_c: float = float((h.get("rel_posture", {"open_to_player": 0.0}) as Dictionary).get("open_to_player", 0.0))
	w["chat"] = float(w["chat"]) * (1.0 + clampf(op_c, -0.08, 0.12) * 4.0)
	var keys: Array[String] = ["browse", "chat", "sit", "pause"]
	var total: float = 0.0
	for k in keys:
		total += float(w.get(k, 10.0))
	var r: float = randf() * total
	var pick: String = "stroll"
	for k2 in keys:
		r -= float(w.get(k2, 10.0))
		if r <= 0.0:
			pick = k2
			break
	match pick:
		"browse":
			if _start_browse(h):
				return
		"chat":
			if _start_chat(h, index):
				return
		"sit":
			if just_stood_now:
				_start_stroll(h)
				return
			if _start_sit(h):
				return
		"pause":
			_start_pause(h)
			return
	_start_stroll(h)


func _start_pause(h: Dictionary) -> void:
	# 驻足观望橱窗/街景：停顿片刻让逛街有走-停-看的节奏
	h["path"] = []
	h["path_i"] = 0
	h["state"] = "greet"
	h["state_t"] = randf_range(1.8, 3.8)
	h["anchored"] = true
	var look_side: float = -signf((h["pos"] as Vector2).x)
	if absf(look_side) < 0.1:
		look_side = 1.0
	h["target_yaw"] = look_side * PI * 0.5 + randf_range(-0.35, 0.35)


func _start_stroll(h: Dictionary) -> void:
	h["just_stood"] = false
	var p: Vector2 = h["pos"]
	var tz: float
	if p.y < HOT_Z_MIN or p.y > HOT_Z_MAX:
		# 人在热区之外：85% 概率直接往主街热区走，避免人群外散
		tz = randf_range(HOT_Z_MIN, HOT_Z_MAX) if randf() < 0.85 else \
			clampf(p.y + randf_range(-30.0, 30.0), STREET_Z_MIN, STREET_Z_MAX)
	else:
		# 样板段内：只走一小段（≤28m），避免一个人闷头走一分钟什么都不做
		tz = clampf(p.y + randf_range(-28.0, 28.0), STREET_Z_MIN, STREET_Z_MAX)
	var lane_x: float = randf_range(-LANE_HALF, LANE_HALF)
	h["path"] = [Vector2(lane_x, tz)]
	h["path_i"] = 0
	h["state"] = "stroll"
	h["anchored"] = false
	h["speed_mul"] = randf_range(0.94, 1.12) * _pace_bias(h)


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
	h["speed_mul"] = randf_range(0.96, 1.14) * _pace_bias(h)
	return true


func _start_sit(h: Dictionary) -> bool:
	if _benches.is_empty() or float(h.get("bench_cd", 0.0)) > 0.0:
		return false
	var free: Array[int] = []
	var my_bp: Vector2 = h["pos"] as Vector2
	for i in range(_benches.size()):
		if not bool(_benches[i]["taken"]) and (_benches[i]["pos"] as Vector2).distance_to(my_bp) <= 35.0:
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
	h["speed_mul"] = 1.05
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


func _release_partner_only(h: Dictionary) -> void:
	var pi: int = int(h.get("partner", -1))
	if pi >= 0 and pi < _humans.size():
		var o: Dictionary = _humans[pi]
		if int(o.get("partner", -2)) == int(h.get("id", -1)):
			o["partner"] = -1
			if str(o["state"]) == "chat":
				o["state_t"] = 0.0
	h["partner"] = -1


func _release(h: Dictionary) -> void:
	var bi: int = int(h["bench"])
	if bi >= 0 and bi < _benches.size():
		_benches[bi]["taken"] = false
	h["bench"] = -1
	_release_partner_only(h)


# 起身离开长椅后的落地点：椅子朝街心一侧、经验证不与长椅/摊位/花箱重叠的空地
func _bench_exit_pos(h: Dictionary) -> Vector2:
	var bi: int = int(h.get("bench", -1))
	if bi < 0 or bi >= _benches.size():
		return (h["pos"] as Vector2) + Vector2(0.0, 0.8)
	var bp: Vector2 = _benches[bi]["pos"] as Vector2
	var bside: float = float(_benches[bi]["side"])
	for dx_out in [1.15, 1.0, 1.35, 1.6]:
		for dz in [0.0, 0.5, -0.5, 1.0, -1.0, 1.5, -1.5]:
			var c := Vector2(bp.x - bside * float(dx_out), bp.y + float(dz))
			if _actor_free(c):
				return c
	# 兜底走街心安全带（长椅在 x=±5.45，街心 x=±2.6 远离椅面）
	var safe_c := Vector2(clampf(bp.x - bside * 2.2, -LANE_HALF, LANE_HALF), bp.y)
	return safe_c


func _on_arrive(h: Dictionary, index: int) -> void:
	var st: String = str(h["state"])
	match st:
		"walk":
			_decide(h, index)
		"stroll":
			_decide(h, index)
		"to_shop":
			h["state"] = "browse"
			h["state_t"] = randf_range(4.0, 9.0) * (1.15 - 0.3 * float((h.get("behavior", {}) as Dictionary).get("frugality", 0.45)))
			h["anchored"] = true
			var si: int = int(h["shop"])
			if si >= 0 and si < _shops.size():
				h["target_yaw"] = float(_shops[si]["side"]) * PI * 0.5
		"to_bench":
			var bi: int = int(h["bench"])
			if bi >= 0 and bi < _benches.size():
				var bside: float = float(_benches[bi]["side"])
				# 落座点：椅心朝街心 SIT_FORWARD（髋部局部 z≈-0.21 正好落椅面中心）
				var seat_node_p: Vector2 = (_benches[bi]["pos"] as Vector2) + Vector2(-bside * SIT_FORWARD, 0.0)
				# 必须确实走到长椅旁（<2.5m）才落座；绝不在远处瞬移到椅子上造成悬空坐
				if (h["pos"] as Vector2).distance_to(seat_node_p) < 2.5:
					h["pos"] = seat_node_p
					h["target_yaw"] = float(_benches[bi]["yaw"])
					h["yaw"] = h["target_yaw"]
					h["state"] = "sit"
					h["state_t"] = randf_range(11.0, 20.0)
					h["anchored"] = true
					h["ghost"] = true
					h["sit_lift"] = SIT_LIFT
				else:
					_release(h)
					_start_stroll(h)
			else:
				_start_stroll(h)
		"to_chat":
			h["state"] = "chat"
			h["state_t"] = randf_range(5.0, 10.0) * (0.7 + 0.65 * float((h.get("behavior", {}) as Dictionary).get("social_initiative", 0.5)))
			h["anchored"] = true
		"leave":
			if str(h["role"]) == "flow" and not bool(h.get("has_assigned_home", false)):
				h["active"] = false
			elif bool(h.get("has_assigned_home", false)) and h.has("life"):
				_assign_next_life_task(h, index)
			else:
				_enter_route(h, index)


# ---------------------------------------------------------------------------
# 每帧更新
# ---------------------------------------------------------------------------
func _update_keeper(h: Dictionary, index: int, dt: float) -> void:
	if bool(h.get("indoors", false)):
		_update_indoors(h, index, dt)
		return
	var st: String = str(h["state"])
	if st == "to_task" or st == "task_do" or st == "return_post" or st == "entering":
		_update_life_state(h, index, dt, st)
		return
	if GameState.current_time == "night" and h.has("life") and (int(h.get("id", 0)) % 4) != 0 and int(h.get("id", -1)) != _talk_hold_id:
		_force_home_task_for(h, index)
		return
	# 掌柜优先照看正在自家店前选购/喝茶的顾客：转身面向顾客、前倾招呼
	var cust: int = _customer_at_shop(int(h.get("shop", -1)))
	if cust >= 0 and cust < _humans.size():
		var cd: Dictionary = _humans[cust] as Dictionary
		var dvec: Vector2 = (cd["pos"] as Vector2) - (h["pos"] as Vector2)
		if dvec.length() > 0.2:
			h["target_yaw"] = atan2(dvec.x, dvec.y)
		if st == "arrange":
			h["state"] = "tend"
			h["path"] = []
			h["anchored"] = true
		h["lean_hint"] = 0.12
		return
	# 白天非用餐高峰时偶尔去邻店串门买茶（每次最多 2 位掌柜在外，避免铺面全空）
	if st == "tend" or st == "greet":
		h["keeper_out_t"] = float(h.get("keeper_out_t", 0.0)) - dt
		if h["keeper_out_t"] <= 0.0 and GameState.current_time != "night" and _count_keepers_out() < 2 and h.has("life"):
			h["keeper_out_t"] = randf_range(55.0, 95.0)
			_start_keeper_outing(h, index)
			return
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
		if _player_ref != null:
			var pp: Vector2 = Vector2(_player_ref.global_position.x, _player_ref.global_position.z)
			var dp: Vector2 = pp - (h["pos"] as Vector2)
			if dp.length() < 6.5:
				h["target_yaw"] = atan2(dp.x, dp.y)
				if st == "tend" and dp.length() < 4.5:
					h["state"] = "greet"
		var j: int = _nearest_human(index, 4.0)
		if j >= 0 and st != "greet":
			var d: Vector2 = (_humans[j]["pos"] as Vector2) - (h["pos"] as Vector2)
			if d.length() > 0.4:
				h["target_yaw"] = atan2(d.x, d.y)
		elif st == "tend":
			h["target_yaw"] = h["home_yaw"]
	if float(h["state_t"]) > 0.0:
		return
	var bw: Dictionary = h.get("behavior_weights", {})
	var w_tend: float = 36.0 * float(bw.get("work_tend_bias", 1.0))
	var w_hail: float = 9.0 * float(bw.get("social_greet_bias", 1.0))
	var w_arrange: float = 39.0
	var w_greet: float = 16.0 * float(bw.get("social_greet_bias", 1.0))
	var rr: float = randf() * (w_tend + w_hail + w_arrange + w_greet)
	if rr < w_tend:
		h["state"] = "tend"
		h["state_t"] = randf_range(3.5, 7.5)
		h["target_yaw"] = h["home_yaw"]
	elif rr < w_tend + w_hail:
		h["state"] = "hail"
		h["state_t"] = randf_range(1.5, 2.3)
		h["target_yaw"] = h["home_yaw"]
	elif rr < w_tend + w_hail + w_arrange:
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
	if bool(h.get("indoors", false)):
		_update_indoors(h, index, dt)
		return
	var st_life: String = str(h["state"])
	if st_life == "to_task" or st_life == "task_do" or st_life == "entering" or st_life == "return_post":
		_update_life_state(h, index, dt, st_life)
		return
	var st: String = str(st_life)
	if st == "chat":
		h["anchored"] = true
		h["state_t"] = float(h["state_t"]) - dt
		var pi: int = int(h["partner"])
		if pi >= 0 and pi < _humans.size():
			var d: Vector2 = (_humans[pi]["pos"] as Vector2) - (h["pos"] as Vector2)
			if d.length() > 0.2:
				var base_y: float = atan2(d.x, d.y)
				h["target_yaw"] = base_y + sin(_time * 0.9 + float(h["phase"])) * 0.12
		if float(h["state_t"]) <= 0.0:
			_release(h)
			_decide(h, index)
		return
	if st == "sit":
		h["anchored"] = true
		h["state_t"] = float(h["state_t"]) - dt
		if float(h["state_t"]) <= 0.0:
			h["visits"] = int(h["visits"]) + 1
			# 只释放对话伙伴，长椅在起身并迈离椅面之前一直保留占用，杜绝下一个人提前叠坐
			_release_partner_only(h)
			h["state"] = "get_up"
			h["state_t"] = 0.86
			h["get_up_from"] = h["pos"]
			h["get_up_to"] = _bench_exit_pos(h)
			h["anchored"] = true
			h["ghost"] = true
			h["just_stood"] = true
		return
	if st == "get_up":
		h["state_t"] = float(h["state_t"]) - dt
		# 前 0.28s 撑椅起身，后段身体前倾迈出到椅前地面并同步把脚底落回铺装面
		var elapsed_g: float = 0.86 - maxf(float(h["state_t"]), 0.0)
		var step_t: float = clampf((elapsed_g - 0.22) / 0.64, 0.0, 1.0)
		var step_sm: float = step_t * step_t * (3.0 - 2.0 * step_t)
		var gp_from: Vector2 = h.get("get_up_from", h["pos"]) as Vector2
		var gp_to: Vector2 = h.get("get_up_to", gp_from) as Vector2
		h["pos"] = gp_from.lerp(gp_to, step_sm)
		h["sit_lift"] = SIT_LIFT * (1.0 - step_sm)
		var exit_dir: Vector2 = gp_to - gp_from
		if exit_dir.length() > 0.1:
			h["target_yaw"] = atan2(exit_dir.x, exit_dir.y)
		if float(h["state_t"]) <= 0.0:
			# 彻底离开椅面且落在无占位空地后才交还长椅、恢复碰撞并接下一个生活任务
			if _actor_free(gp_to):
				h["pos"] = gp_to
			_release(h)
			h["bench_cd"] = 18.0
			h["sit_lift"] = 0.0
			h["ghost"] = false
			h["anchored"] = false
			_decide(h, index)
		return
	if st == "browse" or st == "greet":
		h["anchored"] = true
		h["state_t"] = float(h["state_t"]) - dt
		if float(h["state_t"]) <= 0.0:
			# 驻足看街景只是短暂停顿，不算一次进店浏览，避免两次看一眼橱窗就被迫离城
			if st == "browse":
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
		if not bool(a["active"]) or bool(a.get("indoors", false)):
			continue
		var pa: Vector2 = a["pos"]
		var a_fixed: bool = bool(a["anchored"]) or bool(a["ghost"])
		for j in range(i + 1, n):
			var b: Dictionary = _humans[j]
			if not bool(b["active"]) or bool(b.get("indoors", false)):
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
			var ez: float = randf_range(158.0, 170.0) if randf() < 0.6 else randf_range(-108.0, -98.0)
			h["pos"] = Vector2(randf_range(-3.2, 3.2), ez)
			h["active"] = true
			h["indoors"] = false
			h["anchored"] = false
			h["ghost"] = false
			_assign_next_life_task(h, i)
			return


# ---------------------------------------------------------------------------
# 渲染同步
# ---------------------------------------------------------------------------
func _sync_human(h: Dictionary, info: Dictionary) -> void:
	var node: Node3D = info["node"] as Node3D
	if node == null:
		return
	if not bool(h["active"]) or bool(h.get("indoors", false)):
		if node.visible:
			node.visible = false
		return
	var pos: Vector2 = h["pos"]
	var allow_vis: bool = true
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam != null:
		var horiz_d: float = Vector2(pos.x - cam.global_position.x, pos.y - cam.global_position.z).length()
		if GameState.view_mode == GameState.ViewMode.TOP:
			allow_vis = bool(_top_vis_set.get(int(h["id"]), false))
		elif GameState.view_mode == GameState.ViewMode.AIR:
			allow_vis = horiz_d < 85.0
		else:
			allow_vis = horiz_d < VISIBLE_RANGE
	if not allow_vis:
		if node.visible:
			node.visible = false
		return
	if not node.visible:
		node.visible = true
	_play_human_anim(h, info)
	# 骨骼 Walk 片段本身已含髋部重心起伏，不再叠人工 bob（旧 bob 导致脚离地/滑步）
	var model_s: float = float(info.get("scale", 1.0))
	var basis: Basis = Basis(Vector3.UP, float(h["yaw"])) * Basis(Vector3.RIGHT, float(h.get("lean_cur", 0.0))) * Basis.from_scale(
		Vector3(model_s, model_s, model_s))
	var base_y: float = Config.GROUND_Y - float(info["offset"]) + maxf(0.03, float(h["sit_lift"]))
	node.transform = Transform3D(basis, Vector3(pos.x, base_y, pos.y))


func _sync_critter(c: Dictionary, info: Dictionary) -> void:
	var node: Node3D = info["node"] as Node3D
	if node == null:
		return
	_play_critter_anim(c, info)
	var pos: Vector2 = c["pos"]
	# 非均匀三维体型缩放必须每帧保留（旧实现用 uniform scale 重写 transform 会把体型比例冲掉）
	var sv: Vector3 = info.get("scale_vec", Vector3.ONE) as Vector3
	var total_yaw: float = float(c["yaw"]) + float(info.get("yaw_off", 0.0))
	if str(c["kind"]) == "bird":
		# 盘旋侧倾在局部缩放之前作用（R_yaw * R_roll * S），避免非均匀缩放下剪切变形
		var bb: Basis = Basis(Vector3.UP, total_yaw) * Basis(Vector3.BACK, -0.26) * Basis.from_scale(sv)
		var alt: float = float(c["alt"]) + sin(_time * 0.9 + float(c["phase"])) * 0.9
		node.transform = Transform3D(bb, Vector3(pos.x, alt, pos.y))
		return
	var basis: Basis = Basis(Vector3.UP, total_yaw) * Basis.from_scale(sv)
	node.transform = Transform3D(basis, Vector3(pos.x, float(info["base_y"]), pos.y))


func _sync_all() -> void:
	for i in range(_humans.size()):
		var h: Dictionary = _humans[i]
		var pos: Vector2 = h["pos"]
		var previous: Vector2 = h.get("last_pos", pos) as Vector2
		var inst_speed: float = pos.distance_to(previous) / maxf(_last_dt, 0.001)
		var rs: float = move_toward(float(h.get("real_speed", 0.0)), inst_speed, _last_dt * 8.0)
		h["real_speed"] = rs
		var locomotion: bool = str(h["state"]) in ["walk", "stroll", "to_shop", "to_bench", "to_chat", "leave", "arrange", "to_task", "return_post", "entering"]
		var mv_thresh: float = 0.09 if bool(h.get("moving", false)) else 0.16
		h["moving"] = locomotion and not bool(h["anchored"]) and rs > mv_thresh
		h["last_pos"] = pos
		if _human_nodes.has(i):
			_sync_human(h, _human_nodes[i])
	for idx in range(_critters.size()):
		if _critter_nodes.has(idx):
			_sync_critter(_critters[idx], _critter_nodes[idx])


# ---------------------------------------------------------------------------
# 动物：按步态自然速度行走 + 平滑转向 + 池塘/建筑避让；鸟改为盘旋飞行
# ---------------------------------------------------------------------------
func _make_ground_critter(kind_str: String, idx: int, model_file: String, wanted: Vector2, radius: float) -> Dictionary:
	var probe: Dictionary = {"kind": kind_str}
	var home: Vector2 = _safe_home(wanted, kind_str)
	if not _critter_free(home, probe):
		home = wanted
	return {
		"kind": kind_str,
		"model": model_file,
		"idx": idx,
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
		"radius": radius,
		"sep_r": 1.0,
		"idle_suffix": "Idle",
		"idle_seek": float(idx) * 1.37,
		"idle_speed": 0.86 + fposmod(float(idx) * 0.29, 0.26),
		"idle_cycle": 0,
		"phase": float(idx) * 0.9,
		"dwell": randf_range(0.0, 2.0),
		"moving": false,
	}


func _build_critters() -> void:
	_critters = []
	for i in range(Config.NPC_ANIMAL_COUNT):
		var plan: Dictionary = LARGE_PLAN[i % LARGE_PLAN.size()]
		_critters.append(_make_ground_critter("animal", i, str(plan["model"]),
			plan["home"] as Vector2, float(plan["radius"])))
	for i in range(Config.NPC_SMALL_COUNT):
		var plan2: Dictionary = SMALL_PLAN[i % SMALL_PLAN.size()]
		_critters.append(_make_ground_critter("small", i, str(plan2["model"]),
			plan2["home"] as Vector2, float(plan2["radius"])))
	# 鸟：唯一的动作是扇翅，所以让它在池塘上空盘旋而不是在地上走
	for i in range(Config.NPC_BIRD_COUNT):
		var a: float = TAU * float(i) / float(maxi(Config.NPC_BIRD_COUNT, 1))
		var r: float = 7.0 + float(i % 3) * 2.5
		_critters.append({
			"kind": "bird",
			"model": "animal_bird.glb",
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


# 常驻点可能被建筑/树/道路占了：环形探测同时满足 _critter_free 的最近空地
func _safe_home(wanted: Vector2, kind_str: String = "animal") -> Vector2:
	var probe: Dictionary = {"kind": kind_str}
	if _critter_free(wanted, probe):
		return wanted
	for rad in [3.0, 6.0, 10.0, 15.0, 22.0, 30.0]:
		for k in range(16):
			var a: float = TAU * float(k) / 16.0
			var cand: Vector2 = wanted + Vector2(cos(a), sin(a)) * float(rad)
			if _critter_free(cand, probe):
				return cand
	return wanted


# 动物可走判定：道路/路缘/步行街铺装/广场/池塘/建筑全避让。
# 关键根因：Placement.is_free_actor 只查 _occupied 不查 _reserved（道路/广场/廊道/水域保留带），
# 导致动物走远后直接走上柏油路；这里改用 Placement.is_free 并额外加路缘 1.3m 安全余量。
func _critter_free(p: Vector2, c: Dictionary = {}) -> bool:
	if p.distance_to(Vector2(Config.POND_X, Config.POND_Z)) < Config.POND_R + 1.6:
		return false
	if absf(p.x - Config.PAVILION_X) < Config.PAVILION_HALF + 0.8 and \
			absf(p.y - Config.PAVILION_Z) < Config.PAVILION_HALF + 0.8:
		return false
	for road in Config.ROAD_LINES:
		var rw: float = Config.road_width(road) * 0.5 + 1.3
		if absf(p.x - road) < rw or absf(p.y - road) < rw:
			return false
	if absf(p.x) < 16.0 and absf(p.y) < 178.0:
		return false
	var body: Vector3 = c.get("body", CRITTER_BODY) as Vector3
	return Placement.is_free(Placement.box_at(
		Vector3(p.x, Config.GROUND_Y + 0.65, p.y), body))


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
		var my_r: float = float(c.get("sep_r", CRITTER_SEP))
		for o in _critters:
			if o == c or str(o["kind"]) == "bird":
				continue
			var o_r: float = float(o.get("sep_r", CRITTER_SEP))
			if (o["pos"] as Vector2).distance_to(p) < (my_r + o_r) * 0.6:
				crowded = true
				break
		if crowded:
			continue
		chosen = p
		break
	c["target"] = chosen
	# arrived=true：走到目标后原地待一会儿（吃草/张望/摆尾），再挑一个错开相位的站姿片段
	c["dwell"] = randf_range(2.5, 7.5) if arrived else 0.0
	c["speed_jit"] = randf_range(1.20, 1.48) if str(c["model"]) == "animal_fox.glb" else randf_range(0.92, 1.10)
	c["trot_t"] = randf_range(1.8, 3.2) if (arrived and randf() < 0.08) else 0.0
	if arrived:
		c["idle_suffix"] = _pick_idle_suffix(c)
		c["idle_seek"] = randf() * 4.5
		c["idle_speed"] = 0.55 if str(c["model"]) == "animal_fox.glb" else randf_range(0.86, 1.12)
	c["blocked"] = 0.0


func _move_critter(c: Dictionary, dt: float) -> void:
	if str(c["kind"]) == "bird":
		_fly_bird(c, dt)
		return
	if float(c["dwell"]) > 0.0:
		c["dwell"] = float(c["dwell"]) - dt
		var slow: float = move_toward(float(c["cur_speed"]), 0.0, 1.5 * dt)
		# 收步时速度掉到动画最低倍率（0.80 倍）以下就直接站定，杜绝慢动作滑步
		c["cur_speed"] = 0.0 if slow < float(c["nat_walk"]) * 0.80 else slow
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
	# 速度落在动画可表达的紧致区间（播放速率 0.80~1.65 倍），不出现慢放踱步或抽搐快放
	v = clampf(v, nat * 0.80, nat * 1.60)
	c["cur_speed"] = maxf(move_toward(float(c["cur_speed"]), v, 1.4 * dt), nat * 0.80)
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
	if _player_ref != null:
		var cp2 := Vector2(_player_ref.global_position.x, _player_ref.global_position.z)
		var away: Vector2 = next_pos - cp2
		var dl: float = away.length()
		if dl < 1.9 and dl > 0.01:
			var cand: Vector2 = cp2 + away / dl * 1.9
			if _critter_free(cand, c):
				next_pos = cand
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
			var ra: float = float(a.get("sep_r", CRITTER_SEP))
			var rb: float = float(b.get("sep_r", CRITTER_SEP))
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
	_last_dt = maxf(dt, 0.001)
	_time += dt
	_night_amount += (_night_target - _night_amount) * minf(1.0, dt * 2.5)
	_speed_scale = 1.0 - _night_amount * (1.0 - Config.NPC_NIGHT_SPEED_SCALE)
	if _talk_hold_id >= 0 and not GameState.society_modal_open:
		_talk_hold_id = -1

	for i in range(_humans.size()):
		var h: Dictionary = _humans[i]
		if not bool(h["active"]):
			continue
		h["moving"] = false
		if _talk_hold_id >= 0 and int(h["id"]) == _talk_hold_id:
			# 被玩家拉住聊天：不推进行程与移动状态，原地转身面向玩家
			h["path"] = []
			if _player_ref != null and str(h["state"]) != "sit":
				var dv_hold: Vector2 = (h["pos"] as Vector2) - Vector2(_player_ref.global_position.x, _player_ref.global_position.z)
				if dv_hold.length_squared() > 0.01 and dv_hold.length() < 24.0:
					h["target_yaw"] = atan2(-dv_hold.x, -dv_hold.y)
			h["yaw"] = lerp_angle(float(h["yaw"]), float(h["target_yaw"]), minf(1.0, dt * 5.0))
			continue
		_tick_social_timers(h, dt)
		if str(h["role"]) == "keeper":
			_update_keeper(h, i, dt)
		else:
			_update_walker(h, i, dt)
		_update_lean_target(h, dt)
		# yaw 平滑转向：行进态的 yaw 由 _advance 与位移同步积分，原地态在这里转向目标朝向
		var loco_state: String = str(h["state"])
		if loco_state not in ["walk", "stroll", "to_shop", "to_bench", "to_chat", "leave", "arrange", "to_task", "return_post"]:
			h["yaw"] = lerp_angle(float(h["yaw"]), float(h["target_yaw"]), minf(1.0, dt * 6.0))
	_update_flow_spawner(dt)
	_separate()
	_separate_from_player(dt)
	for c in _critters:
		_move_critter(c, dt)
	_separate_critters()
	_update_top_visibility(dt)
	if _talk_hold_id >= 0:
		# 隔离/推挤结算后把位置吸回聊天锚点，保证聊天全程一步也不挪走
		var ii_hold: int = _ambient_index(_talk_hold_id)
		if ii_hold >= 0 and bool(_humans[ii_hold]["active"]):
			(_humans[ii_hold] as Dictionary)["pos"] = _talk_hold_pos
			(_humans[ii_hold] as Dictionary)["moving"] = false
	_sync_all()
	_sync_carry_props()
	_rebuild_ped_cache()

# NPC 不与玩家穿模：走近时推开并检查建筑占位；站立中的路人面向玩家打招呼
func _separate_from_player(dt: float) -> void:
	if _player_ref == null:
		return
	var ppos: Vector2 = Vector2(_player_ref.global_position.x, _player_ref.global_position.z)
	for i in range(_humans.size()):
		var h: Dictionary = _humans[i]
		if not bool(h["active"]) or bool(h["ghost"]) or bool(h.get("indoors", false)):
			continue
		if str(h["state"]) == "sit":
			continue
		var hp: Vector2 = h["pos"]
		var dvec: Vector2 = hp - ppos
		var d: float = dvec.length()
		if d < 1.05 and d > 0.001:
			var push: Vector2 = dvec / d * (1.05 - d)
			_try_shift(h, push)
		elif d < 4.0 and not bool(h["moving"]) and str(h["state"]) in ["idle", "browse", "greet", "hail", "chat"]:
			h["target_yaw"] = atan2(-dvec.x, -dvec.y)


# 俯视视角：选取屏幕中心地面投影附近最近的 N 个活跃行人显示，既保留街面生气又控制 DC
func _update_top_visibility(dt: float) -> void:
	_top_vis_timer -= dt
	if _top_vis_timer > 0.0:
		return
	_top_vis_timer = 0.25
	_top_vis_set.clear()
	if GameState.view_mode != GameState.ViewMode.TOP:
		return
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		return
	var cp: Vector3 = cam.global_position
	var fwd: Vector3 = -cam.global_transform.basis.z
	var focus := Vector2(cp.x, cp.z)
	if fwd.y < -0.1:
		var t: float = -cp.y / fwd.y
		focus = Vector2(cp.x + fwd.x * t, cp.z + fwd.z * t)
	var ranked: Array = []
	for i in range(_humans.size()):
		var h: Dictionary = _humans[i]
		if not bool(h["active"]) or bool(h.get("indoors", false)):
			continue
		var hp: Vector2 = h["pos"]
		var d: float = hp.distance_to(focus)
		if d < 75.0:
			ranked.append([d, int(h["id"])])
	ranked.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	for k in range(mini(TOP_MAX_VISIBLE_HUMANS, ranked.size())):
		_top_vis_set[int(ranked[k][1])] = true


# 供车流礼让行人：返回非坐非店主幽灵态的行人位置缓存（每帧一次，零重复分配）
func get_pedestrian_positions() -> PackedVector2Array:
	return _ped_xz_cache


func _rebuild_ped_cache() -> void:
	_ped_xz_cache.clear()
	for h in _humans:
		if not bool(h["active"]):
			continue
		if str(h["state"]) == "sit" or bool(h["ghost"]):
			continue
		var p: Vector2 = h["pos"]
		_ped_xz_cache.append(p)



# ---------------------------------------------------------------------------
# 身份生活计划系统：身份 → 住所/熟店/熟人圈 → 有目的的任务链（进屋、买货、搬运、串门、喝茶）
# ---------------------------------------------------------------------------
func _init_life_profiles() -> void:
	_keeper_by_shop.clear()
	for i in range(_humans.size()):
		var h: Dictionary = _humans[i] as Dictionary
		if str(h["role"]) == "keeper":
			var si_k: int = int(h.get("shop", -1))
			if si_k >= 0 and not _keeper_by_shop.has(si_k):
				_keeper_by_shop[si_k] = i
	for i2 in range(_humans.size()):
		var h2: Dictionary = _humans[i2] as Dictionary
		var role: String = str(h2["role"])
		var idx: int = int(h2["id"])
		var kind_s: String = STREET_LIFE.KIND_RESIDENT
		if role == "keeper":
			kind_s = STREET_LIFE.KIND_KEEPER
		elif role == "visitor":
			kind_s = STREET_LIFE.KIND_RESIDENT
		elif role == "traveler":
			kind_s = STREET_LIFE.KIND_TRAVELER
		else:
			kind_s = STREET_LIFE.KIND_COURIER if idx % 4 == 0 else (STREET_LIFE.KIND_TRAVELER if idx % 4 == 1 else STREET_LIFE.KIND_RESIDENT)
		var life: Dictionary = {
			"kind": kind_s, "fav_shops": [], "shop_spots": {}, "friends": [],
			"task_rounds": 0, "deliver_target": -1, "home_door": Vector2.ZERO, "home_door_in": Vector2.ZERO,
		}
		if kind_s == STREET_LIFE.KIND_KEEPER:
			life["post_pos"] = h2["home"] as Vector2
			life["home_door"] = Vector2(signf((h2["pos"] as Vector2).x) * 4.4, (h2["pos"] as Vector2).y)
			var favk: Array[int] = STREET_LIFE.pick_favorite_shops(role, kind_s, int(h2.get("shop", -1)), "", _shops, _life_rng, (h2["pos"] as Vector2).y)
			life["fav_shops"] = favk
		else:
			# 在骑楼样板段给每人固定一个建筑门口作为「家」（避开摊位/花箱/长椅碰撞）
			var side_d: float = -1.0 if idx % 2 == 0 else 1.0
			var cand_shops: Array[int] = []
			for si_c in range(_shops.size()):
				var sz_c: float = float(_shops[si_c]["z"])
				if sz_c >= -112.0 and sz_c <= 170.0:
					cand_shops.append(si_c)
			var init_y: float = (h2["pos"] as Vector2).y
			var home_z: float = clampf(init_y + _life_rng.randf_range(-8.0, 8.0), -108.0, 166.0)
			if not cand_shops.is_empty():
				var best_si: int = cand_shops[0]
				var best_cost: float = INF
				for si_c2 in cand_shops:
					var cost_c: float = absf(float(_shops[si_c2]["z"]) - home_z) + _life_rng.randf_range(0.0, 14.0)
					if cost_c < best_cost:
						best_cost = cost_c
						best_si = si_c2
				var sh_pick: Dictionary = _shops[best_si]
				home_z = float(sh_pick["z"]) + _life_rng.randf_range(-2.0, 2.0)
				side_d = float(sh_pick["side"])
			var hd_out: Vector2 = _find_free_spot(Vector2(side_d * 4.85, home_z), 3.5)
			life["home_door"] = hd_out
			life["home_door_in"] = _find_free_spot(hd_out + Vector2(side_d * 0.8, 0.0), 1.8)
			var fav: Array[int] = STREET_LIFE.pick_favorite_shops(role, kind_s, idx, _shop_kind_of(h2), _shops, _life_rng, home_z)
			life["fav_shops"] = fav
		# 预计算每家熟店的安全购物站位（避开长椅与摊位碰撞）
		var spots: Dictionary = {}
		for si_v in (life["fav_shops"] as Array):
			var si: int = int(si_v)
			if si >= 0 and si < _shops.size():
				var sh: Dictionary = _shops[si]
				var ideal: Vector2 = Vector2(float(sh["customer_x"]), float(sh["z"]) + _life_rng.randf_range(-1.2, 1.2))
				spots[str(si)] = _find_free_spot(ideal, 2.6)
		life["shop_spots"] = spots
		# 细分常去铺类型：真百货铺（买米布药瓷书）与真茶酒客栈（喝茶吃酒），杜绝去米店喝茶
		var goods_list: Array = []
		for f_si in (life["fav_shops"] as Array):
			var c_ch: String = STREET_LIFE._shop_char_local(_shops, int(f_si))
			if c_ch != "茶" and c_ch != "酒" and c_ch != "客栈":
				goods_list.append(int(f_si))
		if goods_list.is_empty():
			for si_g in range(_shops.size()):
				var cg: String = STREET_LIFE._shop_char_local(_shops, si_g)
				if cg != "茶" and cg != "酒" and cg != "客栈":
					goods_list.append(si_g)
					if goods_list.size() >= 3: break
					if not spots.has(str(si_g)):
						spots[str(si_g)] = _find_free_spot(Vector2(float(_shops[si_g]["customer_x"]), float(_shops[si_g]["z"])), 2.6)
		life["goods_shops"] = goods_list
		life["shop_spots"] = spots
		var t_si: int = STREET_LIFE.find_nearby_drink_shop(_shops, (life.get("home_door", h2["pos"]) as Vector2).y, _life_rng)
		if t_si < 0: t_si = int((life.get("fav_shops", []) as Array)[0]) if (life.get("fav_shops", []) as Array).size() > 0 else 0
		life["tea_shop"] = t_si
		if not spots.has(str(t_si)):
			spots[str(t_si)] = _find_free_spot(Vector2(float(_shops[t_si]["customer_x"]), float(_shops[t_si]["z"])), 2.6)
		life["shop_spots"] = spots
		life["tea_spot"] = spots.get(str(t_si), Vector2.ZERO)
		h2["life"] = life
		h2["carry_kind"] = ""
		h2["lean_cur"] = 0.0
		h2["lean_target"] = 0.0
		h2["indoors"] = false
		h2["indoors_t"] = 0.0
		h2["bubble_text"] = ""
		h2["bubble_t"] = 0.0
		h2["bow_t"] = 0.0
		h2["keeper_out_t"] = _life_rng.randf_range(25.0, 70.0)

	# 为每人挑 4 位「住得近的邻居/常碰面的人」当熟人（优先非店主）
	for i3 in range(_humans.size()):
		var h3: Dictionary = _humans[i3] as Dictionary
		if str(h3["role"]) == "keeper" or not h3.has("life"):
			continue
		var my_home: Vector2 = (h3["life"] as Dictionary).get("home_door", h3["pos"]) as Vector2
		var cand_f: Array = []
		for j in range(_humans.size()):
			if j == i3:
				continue
			var o: Dictionary = _humans[j] as Dictionary
			if str(o["role"]) == "keeper":
				continue
			var oh: Vector2 = (o.get("life", {}) as Dictionary).get("home_door", o["pos"]) as Vector2
			cand_f.append({"id": int(o["id"]), "d": my_home.distance_to(oh) + float(j % 5)})
		cand_f.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["d"]) < float(b["d"]))
		var frs: Array = []
		for cf in cand_f.slice(0, mini(4, cand_f.size())):
			frs.append(int((cf as Dictionary)["id"]))
		(h3["life"] as Dictionary)["friends"] = frs

	_life_ready = true
	var rw_init: Node = get_parent().get_node_or_null("ResidenceWorld") if get_parent() != null else null
	if rw_init != null and rw_init.get("registry") != null:
		apply_residence_overrides(rw_init.get("registry"))
	for i4 in range(_humans.size()):
		var h4: Dictionary = _humans[i4] as Dictionary
		if str(h4["role"]) != "keeper" and h4.has("life"):
			if not bool(h4["active"]):
				_place_on_street(h4)
			_assign_next_life_task(h4, i4)


func _find_free_spot(ideal: Vector2, search_r: float) -> Vector2:
	if _actor_free(ideal) and _clear_of_benches(ideal, 1.4):
		return ideal
	var max_x: float = maxf(LANE_HALF, minf(6.15, absf(ideal.x)))
	for dz in [0.8, -0.8, 1.6, -1.6, 2.4, -2.4, 3.4, -3.4]:
		if absf(dz) > search_r + 1.2:
			continue
		var cz: Vector2 = Vector2(clampf(ideal.x, -max_x, max_x), ideal.y + float(dz))
		if absf(cz.y) > STREET_Z_MAX - 5.0:
			continue
		if _actor_free(cz) and _clear_of_benches(cz, 1.3):
			return cz
	var step_r: Array[float] = [0.6, 1.2, 2.0, 3.0]
	for r in step_r:
		for k in range(8):
			var a: float = float(k) * TAU / 8.0
			var c: Vector2 = ideal + Vector2(cos(a), sin(a)) * r
			c.x = clampf(c.x, -max_x, max_x)
			if absf(c.y) > STREET_Z_MAX - 5.0:
				continue
			if _actor_free(c) and _clear_of_benches(c, 1.3):
				return c
	# 最后兜底放回街心安全带（安全带内无固定占位）
	return Vector2(clampf(ideal.x, -LANE_HALF, LANE_HALF), ideal.y)


func _clear_of_benches(p: Vector2, min_d: float) -> bool:
	for b in _benches:
		if p.distance_to(b["pos"] as Vector2) < min_d:
			return false
	return true


func _build_life_path(p_from: Vector2, p_to: Vector2) -> Array:
	var lane_x: float = clampf((p_from.x + p_to.x) * 0.35, -3.4, 3.4)
	var raw: Array = []
	if absf(p_from.x - lane_x) > 1.2:
		raw.append(Vector2(lane_x, p_from.y))
	if absf(p_from.y - p_to.y) > 1.0 or raw.is_empty():
		raw.append(Vector2(lane_x, p_to.y))
	raw.append(p_to)
	var out: Array = []
	var prev: Vector2 = p_from
	for rp in raw:
		var rv: Vector2 = rp as Vector2
		if rv.distance_to(prev) >= 0.55:
			out.append(rv)
			prev = rv
	if out.is_empty():
		out.append(p_to)
	return out


func _find_human_by_id(hid: int) -> Dictionary:
	for h in _humans:
		if int((h as Dictionary).get("id", -999)) == hid:
			return h as Dictionary
	return {}


func _assign_next_life_task(h: Dictionary, index: int) -> void:
	if not h.has("life"):
		_start_stroll(h)
		return
	var life: Dictionary = h["life"] as Dictionary
	var t: Dictionary = STREET_LIFE.choose_task(h, GameState.current_time, _shops, _humans, _life_rng)
	var kind: String = str(t.get("kind", "stroll_view"))
	# 回家任务不再受全街 10 人上限截断：每户回自己的单元，街上人数由真实在外人数自然决定
	if kind == "bench_rest":
		h["task"] = t
		if _start_sit(h):
			return
		t["kind"] = "stroll_view"
		t["pos"] = _find_free_spot((h["pos"] as Vector2) + Vector2(_life_rng.randf_range(-2.5, 2.5), _life_rng.randf_range(-20.0, 20.0)), 2.0)
		kind = "stroll_view"
	elif kind == "leave_street_end":
		t["kind"] = "stroll_view"
		t["pos"] = Vector2(_life_rng.randf_range(-3.0, 3.0), clampf((h["pos"] as Vector2).y + _life_rng.randf_range(-25.0, 25.0), -105.0, 168.0))
		t["dur"] = 2.5
		t["bubble"] = ""
		kind = "stroll_view"

	if kind in ["buy", "tea", "fetch_box", "deliver_box", "keeper_visit"]:
		var sh_i: int = int(t.get("shop", -1))
		if sh_i >= 0 and sh_i < _shops.size():
			var base_sp: Vector2 = STREET_LIFE._shop_spot(_shops, sh_i, int(h.get("id", 0)))
			var cur_tp: Vector2 = t.get("pos", base_sp) as Vector2
			if cur_tp == Vector2.ZERO or cur_tp.distance_to(base_sp) > 6.0:
				t["pos"] = base_sp
			t["pos"] = _find_free_spot(t["pos"] as Vector2, 3.2)
	if kind == "stroll_view" and (t["pos"] as Vector2) != Vector2.ZERO:
		t["pos"] = _find_free_spot(t["pos"] as Vector2, 2.0)
		t["pos"] = Vector2(clampf((t["pos"] as Vector2).x, -4.6, 4.6), clampf((t["pos"] as Vector2).y, -112.0, 172.0))
	h["task"] = t
	if kind == "enter_home":
		h["path"] = _build_home_path(h, t["pos"] as Vector2)
	else:
		h["path"] = _build_life_path(h["pos"] as Vector2, t["pos"] as Vector2)
	h["path_i"] = 0
	h["state"] = "to_task"
	h["task_phase"] = "walk"
	h["task_walk_t"] = 0.0
	h["anchored"] = false
	if str(h.get("role", "")) != "keeper":
		h["ghost"] = false
	h["moving"] = false
	var pace: float = 1.2
	if str(h.get("carry_kind", "")) == "box":
		pace = 1.05  # 扛箱子走得稳一点
	h["speed_mul"] = pace * _pace_bias(h)
	h["visits"] = mini(int(h.get("visits", 0)), 1)


func _update_life_state(h: Dictionary, index: int, dt: float, st: String) -> void:
	var task: Dictionary = h.get("task", {}) as Dictionary
	if task.is_empty() and st != "return_post":
		_assign_next_life_task(h, index)
		return
	if st == "to_task":
		h["task_walk_t"] = float(h.get("task_walk_t", 0.0)) + dt
		if str(task.get("kind", "")) == "visit_friend":
			var fid: int = int(task.get("target_id", -1))
			var fr: Dictionary = _find_human_by_id(fid)
			if fr.is_empty() or not bool(fr.get("active", false)) or bool(fr.get("indoors", false)):
				_assign_next_life_task(h, index)
				return
			var fp: Vector2 = fr["pos"] as Vector2
			var dist_f: float = (h["pos"] as Vector2).distance_to(fp)
			h["task_repath"] = float(h.get("task_repath", 0.0)) - dt
			if h["task_repath"] <= 0.0:
				h["task_repath"] = 0.6
				var stop_to: Vector2 = fp + ((h["pos"] as Vector2) - fp).normalized() * 1.35
				if _actor_free(stop_to):
					task["pos"] = stop_to
					h["task"] = task
					h["path"] = _build_life_path(h["pos"] as Vector2, stop_to)
					h["path_i"] = 0
			if dist_f < 2.1:
				var fst: String = str(fr.get("state", ""))
				if not (fst in ["idle", "stroll", "walk", "to_task", "task_do", "tend", "greet", "browse"]) or bool(fr.get("ghost", false)):
					h["state"] = "greet"
					h["state_t"] = 1.6
					h["anchored"] = true
					h["target_yaw"] = atan2(fp.x - (h["pos"] as Vector2).x, fp.y - (h["pos"] as Vector2).y)
					h["bubble_text"] = "哟，正忙着呢？那你先忙！"
					h["bubble_t"] = 1.6
					h["task"] = {}
				else:
					_begin_life_chat(h, index, fr)
				return
		var arrived: bool = _advance(h, dt)
		var d_goal: float = (h["pos"] as Vector2).distance_to(task["pos"] as Vector2)
		if d_goal < 1.2:
			arrived = true
		var is_home_walk: bool = str(task.get("kind", "")) == "enter_home"
		var max_walk_t: float = 120.0 if is_home_walk else 26.0
		var max_stuck_t: float = 4.5 if is_home_walk else 2.4
		if float(h.get("stuck", 0.0)) > max_stuck_t or float(h.get("task_walk_t", 0.0)) > max_walk_t:
			# 目标暂时挤不过去或走太久：换一件事做，绝不瞬移也不死卡
			_assign_next_life_task(h, index)
			return
		if arrived:
			_start_task_action(h, index, task)
		return

	if st == "entering":
		h["state_t"] = float(h["state_t"]) - dt
		h["moving"] = false
		h["anchored"] = true
		var din: Vector2 = h.get("door_in", h["pos"]) as Vector2
		var np: Vector2 = (h["pos"] as Vector2).lerp(din, minf(1.0, dt * 5.0))
		if str(task.get("kind", "")) == "enter_home" or _actor_free(np) or din == (h["pos"] as Vector2):
			h["pos"] = np
		if float(h["state_t"]) <= 0.0:
			h["indoors"] = true
			h["indoors_t"] = float(task.get("dur", 18.0))
			h["indoors_is_home"] = str(task.get("kind", "")) == "enter_home"
			if not task.has("kind") or str(task.get("kind", "")) != "enter_shop_inn":
				h["indoors_gives_bag"] = false
			if bool(h["indoors_is_home"]):
				h["carry_kind"] = ""  # 买的东西拎回家了
			h["bubble_t"] = 0.0
		return

	if st == "task_do":
		h["state_t"] = float(h["state_t"]) - dt
		h["moving"] = false
		h["anchored"] = true
		var si_do: int = int(task.get("shop", -1))
		var ph_do: float = float(h.get("phase", 0.0))
		if str(h.get("task_action", "")) == "stroll_view":
			var side_look: float = signf((h["pos"] as Vector2).x)
			if absf(side_look) < 0.1:
				side_look = 1.0
			h["target_yaw"] = side_look * PI * 0.5 + sin(_time * 0.85 + ph_do) * 0.22
		elif si_do >= 0 and si_do < _shops.size():
			h["target_yaw"] = float(_shops[si_do]["side"]) * PI * 0.5 + sin(_time * 0.9 + ph_do) * 0.09
		if float(h["state_t"]) <= 0.0:
			var act: String = str(h.get("task_action", ""))
			var life: Dictionary = h.get("life", {}) as Dictionary
			if act == "buy":
				h["carry_kind"] = "bag"
				if not life.is_empty():
					life["task_rounds"] = int(life.get("task_rounds", 0)) + 1
			elif act == "tea":
				if not life.is_empty():
					life["task_rounds"] = int(life.get("task_rounds", 0)) + 1
			elif act == "fetch_box":
				h["carry_kind"] = "box"
			elif act == "deliver_box":
				h["carry_kind"] = ""
				_keeper_respond(si_do, h, "谢谢伙计，辛苦了！钱给你结清")
			var go_in_after: String = str((task as Dictionary).get("after_shop_action", ""))
			var t_pos_save: Vector2 = task["pos"] as Vector2
			h["task"] = {}
			if go_in_after == "go_inside":
				var fake_in: Dictionary = {"kind": "enter_shop_inn", "pos": t_pos_save, "shop": si_do, "dur": _life_rng.randf_range(4.0, 7.0), "bubble": "进去店里挑挑看"}
				h["task"] = fake_in
				h["state"] = "entering"
				h["state_t"] = 0.9
				h["exit_pos"] = t_pos_save
				h["indoors_gives_bag"] = (act == "buy")
				return
			if str(h.get("role", "")) == "keeper":
				_assign_keeper_return_post(h, index)
			else:
				_assign_next_life_task(h, index)
		return

	if st == "return_post":
		h["task_walk_t"] = float(h.get("task_walk_t", 0.0)) + dt
		var arrived_r: bool = _advance(h, dt)
		if arrived_r or float(h.get("task_walk_t", 0.0)) > 28.0 or (h["pos"] as Vector2).distance_to(h["home"] as Vector2) < 0.7:
			h["pos"] = h["home"]
			h["state"] = "tend"
			h["state_t"] = 4.0
			h["anchored"] = true
			h["ghost"] = true
			h["path"] = []
			h["path_i"] = 0
			h["target_yaw"] = h["home_yaw"]
			h["task"] = {}


func _start_task_action(h: Dictionary, index: int, task: Dictionary) -> void:
	var kind: String = str(task.get("kind", "stroll_view"))
	h["path"] = []
	h["path_i"] = 0
	if kind == "buy" or kind == "tea" or kind == "fetch_box" or kind == "deliver_box":
		h["state"] = "task_do"
		h["task_action"] = kind
		var si: int = int(task.get("shop", -1))
		var has_kc: bool = (kind in ["fetch_box", "deliver_box"]) or _keeper_at_counter(si)
		var after_mode: String = ""
		if kind == "buy" and not has_kc and _life_rng.randf() < 0.22 and _count_indoors_non_keeper() < 4:
			after_mode = "go_inside"
		elif kind == "tea" and not has_kc and _life_rng.randf() < 0.3 and _count_indoors_non_keeper() < 4:
			after_mode = "go_inside"
		task["after_shop_action"] = after_mode
		h["task"] = task
		h["state_t"] = float(task.get("dur", 7.0)) if has_kc else (2.4 if kind == "buy" else 3.5)
		h["anchored"] = true
		h["bubble_text"] = str(task.get("bubble", "")) if has_kc else ""
		h["bubble_t"] = minf(h["state_t"] - 0.3, 5.5)
		if si >= 0 and si < _shops.size():
			h["target_yaw"] = float(_shops[si]["side"]) * PI * 0.5
		if kind == "fetch_box":
			h["carry_kind"] = ""
		_keeper_respond(si, h, _shopkeeper_reply_for(si, kind))
	elif kind == "enter_home" or kind == "enter_shop_inn":
		h["state"] = "entering"
		h["state_t"] = 1.1
		h["anchored"] = true
		h["exit_pos"] = task["pos"]
		h["indoors_gives_bag"] = false
		var life_d: Dictionary = h.get("life", {}) as Dictionary
		if kind == "enter_home" and life_d.has("home_door_in"):
			h["door_in"] = life_d["home_door_in"] as Vector2
			h["target_yaw"] = float(life_d.get("home_door_yaw", 0.0))
			h["home_unit_id_now"] = str(life_d.get("home_unit_id", ""))
		else:
			var side_e: float = signf((task["pos"] as Vector2).x)
			if absf(side_e) < 0.1: side_e = 1.0
			h["target_yaw"] = side_e * PI * 0.5
			var din_ideal: Vector2 = (task["pos"] as Vector2) + Vector2(side_e * 0.75, 0.0)
			h["door_in"] = din_ideal if _actor_free(din_ideal) else (task["pos"] as Vector2)
		h["bubble_text"] = str(task.get("bubble", ""))
		h["bubble_t"] = 2.0
	elif kind == "keeper_visit":
		h["state"] = "task_do"
		h["task_action"] = "keeper_visit"
		h["state_t"] = float(task.get("dur", 8.0))
		h["anchored"] = true
		h["bubble_text"] = "老邻居，生意可好？讨杯茶喝"
		h["bubble_t"] = 5.0
		_keeper_respond(int(task.get("shop", -1)), h, "哟，稀客稀客！快尝尝刚沏的茶")
	elif kind == "visit_friend":
		var fr: Dictionary = _find_human_by_id(int(task.get("target_id", -1)))
		if not fr.is_empty():
			_begin_life_chat(h, index, fr)
		else:
			_assign_next_life_task(h, index)
	else:
		h["state"] = "task_do"
		h["task_action"] = "stroll_view"
		h["state_t"] = float(task.get("dur", 2.8))
		h["anchored"] = true
		var side_sv: float = signf((h["pos"] as Vector2).x)
		if absf(side_sv) < 0.1:
			side_sv = 1.0
		h["target_yaw"] = side_sv * PI * 0.5
		h["bubble_text"] = str(task.get("bubble", ""))
		h["bubble_t"] = minf(3.0, float(task.get("dur", 2.8)))


func _begin_life_chat(h: Dictionary, index: int, friend: Dictionary) -> void:
	# 绝不把正在坐椅、起身中、去椅子路上、进屋中或已聊天的熟人拉进对话（防打断 get_up 把人留在椅面上）
	var friend_st: String = str(friend.get("state", "")) if not friend.is_empty() else ""
	if friend.is_empty() or bool(friend.get("indoors", false)) or bool(friend.get("ghost", false)) or not (friend_st in ["idle", "stroll", "walk", "to_task", "task_do", "tend", "greet", "browse"]):
		_assign_next_life_task(h, index)
		return
	var dur: float = randf_range(5.5, 9.0)
	h["state"] = "chat"
	h["partner"] = int(friend["id"])
	h["state_t"] = dur
	h["anchored"] = true
	h["moving"] = false
	h["path"] = []
	h["task"] = {}
	friend["state"] = "chat"
	friend["partner"] = int(h["id"])
	friend["state_t"] = dur + 2.0
	friend["anchored"] = true
	friend["moving"] = false
	friend["path"] = []
	friend["task"] = {}
	var hp: Vector2 = h["pos"] as Vector2
	var fp: Vector2 = friend["pos"] as Vector2
	if hp.distance_to(fp) > 0.2:
		h["target_yaw"] = atan2(fp.x - hp.x, fp.y - hp.y)
		friend["target_yaw"] = atan2(hp.x - fp.x, hp.y - fp.y)
	var pairs: Array = [
		["哟，是你啊！吃了没？", "刚吃过，正出来走走呢"],
		["上回多亏你搭把手", "客气啥，街坊邻居应该的"],
		["今年这生意还凑合吧？", "也就混口饭吃，凑合过"],
		["你家娃念书还顺利不？", "还行，省心多了"],
		["今儿天气不错，适合晒被子", "是啊，太阳暖洋洋的"],
	]
	var pr: Array = pairs[(index + int(friend["id"])) % pairs.size()]
	h["bubble_text"] = str(pr[0])
	h["bubble_t"] = 4.5
	friend["bubble_text"] = str(pr[1])
	friend["bubble_t"] = 4.8


func _update_indoors(h: Dictionary, index: int, dt: float) -> void:
	h["indoors_t"] = float(h.get("indoors_t", 10.0)) - dt
	h["moving"] = false
	h["anchored"] = true
	if float(h["indoors_t"]) <= 0.0:
		h["indoors"] = false
		h["ghost"] = false
		h["anchored"] = false
		h["sit_lift"] = 0.0
		if bool(h.get("indoors_gives_bag", false)):
			h["carry_kind"] = "bag"
			h["bubble_text"] = "买齐啦，拎着走"
			h["bubble_t"] = 2.8
			h["indoors_gives_bag"] = false
		if h.has("exit_pos"):
			h["pos"] = h["exit_pos"]
		if bool(h.get("indoors_is_home", false)):
			h["visits"] = 0
			if h.has("life"):
				(h["life"] as Dictionary)["task_rounds"] = 0
		h["indoors_is_home"] = false
		h["bubble_text"] = ""
		h["bubble_t"] = 0.0
		_assign_next_life_task(h, index)


func _keeper_at_counter(si: int) -> bool:
	if si < 0 or not _keeper_by_shop.has(si):
		return false
	var ki: int = int(_keeper_by_shop[si])
	if ki < 0 or ki >= _humans.size():
		return false
	var k: Dictionary = _humans[ki] as Dictionary
	if not bool(k.get("active", true)) or bool(k.get("indoors", false)):
		return false
	if str(k.get("state", "")) in ["to_task", "return_post"]:
		return false
	return (k["pos"] as Vector2).distance_to(Vector2(float(_shops[si]["customer_x"]), float(_shops[si]["z"]))) < 4.5


func _customer_at_shop(si: int) -> int:
	if si < 0:
		return -1
	for i in range(_humans.size()):
		var h: Dictionary = _humans[i] as Dictionary
		if str(h.get("role", "")) == "keeper" or bool(h.get("indoors", false)):
			continue
		if str(h.get("state", "")) == "task_do" and int((h.get("task", {}) as Dictionary).get("shop", -2)) == si:
			return i
	return -1


func _count_indoors_non_keeper() -> int:
	var n: int = 0
	for h in _humans:
		var hd: Dictionary = h as Dictionary
		if str(hd.get("role", "")) == "keeper":
			continue
		if bool(hd.get("indoors", false)) and bool(hd.get("active", false)):
			n += 1
	return n


func _make_alt_buy_task(si: int, life: Dictionary, h: Dictionary) -> Dictionary:
	if si < 0 or si >= _shops.size():
		return {"kind": "stroll_view", "pos": (h["pos"] as Vector2), "shop": -1, "target_id": -1, "dur": 2.5, "prop": "", "bubble": ""}
	var spot: Vector2 = STREET_LIFE._shop_spot(_shops, si, int(h.get("id", 0)))
	var ch: String = STREET_LIFE._shop_char_local(_shops, si)
	var lines: Dictionary = {"米": "来称十斤新米", "布": "看看新到的花布", "药": "配点常备的凉茶料", "瓷": "挑两只趁手的碗", "书": "看看新到的话本"}
	return {"kind": "buy", "pos": spot, "shop": si, "target_id": -1, "dur": _life_rng.randf_range(4.2, 6.5), "prop": "bag", "bubble": str(lines.get(ch, "掌柜，随便看看"))}


func _count_keepers_out() -> int:
	var n: int = 0
	for h in _humans:
		if str((h as Dictionary).get("role", "")) == "keeper" and str((h as Dictionary).get("state", "")) in ["to_task", "task_do", "return_post"]:
			n += 1
	return n


func _start_keeper_outing(h: Dictionary, index: int) -> void:
	var life: Dictionary = h.get("life", {}) as Dictionary
	var fav: Array = life.get("fav_shops", []) as Array
	if fav.is_empty():
		h["keeper_out_t"] = 40.0
		return
	var si: int = int(fav[_life_rng.randi() % fav.size()])
	var spot: Vector2 = (life.get("shop_spots", {}) as Dictionary).get(str(si), Vector2.ZERO)
	if spot == Vector2.ZERO:
		h["keeper_out_t"] = 40.0
		return
	h["task"] = {"kind": "keeper_visit", "pos": spot, "shop": si, "target_id": -1, "dur": _life_rng.randf_range(6.0, 10.0)}
	h["path"] = _build_life_path(h["pos"] as Vector2, spot)
	h["path_i"] = 0
	h["state"] = "to_task"
	h["task_walk_t"] = 0.0
	h["anchored"] = false
	h["speed_mul"] = 0.95


func _assign_keeper_return_post(h: Dictionary, index: int) -> void:
	var home_p: Vector2 = h["home"] as Vector2
	h["task"] = {"kind": "return_post", "pos": home_p, "shop": int(h.get("shop", -1)), "target_id": -1, "dur": 0.0}
	h["path"] = _build_life_path(h["pos"] as Vector2, home_p)
	h["path_i"] = 0
	h["state"] = "return_post"
	h["task_walk_t"] = 0.0
	h["anchored"] = false
	h["bubble_text"] = "得回自己铺子看店喽"
	h["bubble_t"] = 3.0


func _shopkeeper_reply_for(si: int, act: String) -> String:
	if act == "tea":
		return "里边坐，茶马上给您沏好！"
	if act == "deliver_box":
		return "辛苦辛苦，货齐着呢"
	if act == "fetch_box":
		return "货给您备好了，慢点扛"
	var ch: String = "茶"
	if si >= 0 and si < _shops.size():
		ch = str(Config.SHOP_TYPES[int(_shops[si]["type"]) % Config.SHOP_TYPES.size()])
	match ch:
		"米": return "好嘞，给您挑今年最饱满的新米！"
		"布": return "这料子结实，穿三年不变样！"
		"药": return "药材都是地道货，分量只多不少"
		"瓷": return "您眼光好，这只冰裂纹最润"
		"书": return "这本新到的，客官随便翻"
	return "好嘞，包您满意！拿好慢走啊"


func _keeper_respond(si: int, customer: Dictionary, reply_s: String) -> void:
	if si < 0 or not _keeper_by_shop.has(si):
		return
	var ki: int = int(_keeper_by_shop[si])
	if ki < 0 or ki >= _humans.size():
		return
	var k: Dictionary = _humans[ki] as Dictionary
	if not bool(k.get("active", true)) or str(k.get("state", "")) in ["to_task", "return_post"]:
		return
	var dp: Vector2 = (customer["pos"] as Vector2) - (k["pos"] as Vector2)
	if dp.length() > 0.1:
		k["target_yaw"] = atan2(dp.x, dp.y)
	k["bubble_text"] = reply_s
	k["bubble_t"] = 4.2
	k["bow_t"] = 1.7
	if str(k.get("state", "")) in ["tend", "greet", "hail"]:
		k["state"] = "tend"
		k["state_t"] = maxf(float(k.get("state_t", 0.0)), 2.0)


func _tick_social_timers(h: Dictionary, dt: float) -> void:
	h["bench_cd"] = maxf(0.0, float(h.get("bench_cd", 0.0)) - dt)
	if float(h.get("bubble_t", 0.0)) > 0.0:
		h["bubble_t"] = maxf(0.0, float(h["bubble_t"]) - dt)
	if float(h.get("bow_t", 0.0)) > 0.0:
		h["bow_t"] = maxf(0.0, float(h["bow_t"]) - dt)
	if float(h.get("lean_hint", 0.0)) > 0.0:
		h["lean_hint"] = move_toward(float(h["lean_hint"]), 0.0, dt * 0.2)


func _update_lean_target(h: Dictionary, dt: float) -> void:
	var target: float = 0.0
	var st: String = str(h.get("state", ""))
	var ph: float = float(h.get("phase", 0.0))
	if float(h.get("bow_t", 0.0)) > 0.0:
		target = 0.11
	elif st == "task_do":
		match str(h.get("task_action", "")):
			"buy": target = 0.07 + 0.02 * sin(_time * 2.2 + ph)
			"tea": target = 0.04
			"fetch_box", "deliver_box": target = 0.11 + 0.03 * sin(_time * 2.4 + ph)
			_: target = 0.02
	elif st == "entering":
		target = 0.08
	elif st == "arrange":
		target = 0.13 + 0.04 * sin(_time * 3.0 + ph)
	elif st == "hail":
		target = 0.07 + 0.03 * sin(_time * 4.4)
	elif st == "chat":
		var is_speaker: bool = posmod(int(_time / 2.6) + int(h.get("id", 0)), 2) == 0
		target = (0.055 + 0.02 * sin(_time * 3.8)) if is_speaker else 0.015
	elif st == "greet":
		target = 0.05
	target = maxf(target, float(h.get("lean_hint", 0.0)))
	h["lean_cur"] = move_toward(float(h.get("lean_cur", 0.0)), target, dt * 2.4)


# ---------------------------------------------------------------------------
# 手持包裹/货箱 MultiMesh（全场共 1 个 Draw Call；俯视模式整体隐藏为 0 增量）
# ---------------------------------------------------------------------------
func _build_carry_props_mm() -> void:
	_mm_res = MultiMesh.new()
	_mm_res.transform_format = MultiMesh.TRANSFORM_3D
	_mm_res.use_colors = true
	var bm := BoxMesh.new()
	bm.size = Vector3(0.38, 0.30, 0.28)
	_mm_res.mesh = bm
	_mm_res.instance_count = _humans.size()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color.WHITE
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.85
	_prop_mm = MultiMeshInstance3D.new()
	_prop_mm.name = "CarryProps"
	_prop_mm.multimesh = _mm_res
	_prop_mm.material_override = mat
	_prop_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_prop_mm.visibility_range_end = 42.0
	add_child(_prop_mm)


func _sync_carry_props() -> void:
	if _mm_res == null or _prop_mm == null:
		return
	var hide_all: bool = GameState.view_mode == GameState.ViewMode.TOP
	_prop_mm.visible = not hide_all
	if hide_all:
		return
	for i in range(_humans.size()):
		var h: Dictionary = _humans[i] as Dictionary
		var ck: String = str(h.get("carry_kind", ""))
		if ck == "" or bool(h.get("indoors", false)) or not bool(h["active"]) or not _human_nodes.has(int(h["id"])):
			_mm_res.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
			continue
		var info: Dictionary = _human_nodes[int(h["id"])]
		var nd: Node3D = info["node"] as Node3D
		if nd == null or not nd.visible:
			_mm_res.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
			continue
		var yaw: float = float(h["yaw"])
		var fwd := Vector3(sin(yaw), 0.0, cos(yaw))
		var s: float = float(h.get("scale", 1.0))
		var yaw_b: Basis = Basis(Vector3.UP, yaw)
		var base_p: Vector3
		var sc_v: Vector3
		if ck == "box":
			base_p = Vector3((h["pos"] as Vector2).x, Config.GROUND_Y + Config.PAVING_SURFACE_Y + 0.86 * s, (h["pos"] as Vector2).y) + fwd * 0.32
			sc_v = Vector3(1.05, 1.0, 1.0)
		else:
			base_p = yaw_b * Vector3(0.30, 0.64, 0.05) + Vector3((h["pos"] as Vector2).x, Config.GROUND_Y + Config.PAVING_SURFACE_Y, (h["pos"] as Vector2).y)
			sc_v = Vector3(0.78, 1.05, 0.72)
		var b: Basis = yaw_b * Basis.from_scale(sc_v)
		_mm_res.set_instance_transform(i, Transform3D(b, base_p))
		_mm_res.set_instance_color(i, Color(0.56, 0.39, 0.23) if ck == "box" else Color(0.85, 0.72, 0.5))


# ---------------------------------------------------------------------------
# 第一人称互动小气泡（CanvasItem 自绘，无额外 Label3D 节点）
# ---------------------------------------------------------------------------
func _build_bubbles_layer() -> void:
	_bubbles_layer = CanvasLayer.new()
	_bubbles_layer.name = "StreetBubblesLayer"
	_bubbles_layer.layer = 12
	add_child(_bubbles_layer)
	var ctrl: Control = StreetBubbles.new() as Control
	ctrl.call("setup", self)
	_bubbles_layer.add_child(ctrl)


func get_active_bubbles(max_d: float, limit: int) -> Array:
	var out: Array = []
	if GameState.view_mode != GameState.ViewMode.FP or GameState.inspector_open:
		return out
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		return out
	var ref_p: Vector2 = Vector2(cam.global_position.x, cam.global_position.z)
	var cand: Array = []
	for h_it in _humans:
		var h: Dictionary = h_it as Dictionary
		if float(h.get("bubble_t", 0.0)) <= 0.0 or str(h.get("bubble_text", "")) == "":
			continue
		if bool(h.get("indoors", false)) or not bool(h.get("active", false)) or str(h.get("state", "")) == "sit":
			continue
		var hid: int = int(h.get("id", 0))
		if not _human_nodes.has(hid):
			continue
		var nd: Node3D = (_human_nodes[hid] as Dictionary)["node"] as Node3D
		if nd == null or not nd.visible:
			continue
		var p2: Vector2 = h["pos"] as Vector2
		var d: float = p2.distance_to(ref_p)
		if d < max_d:
			cand.append({"d": d, "node": nd, "text": str(h["bubble_text"]), "s": float(h.get("scale", 1.0))})
	cand.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["d"]) < float(b["d"]))
	var used_screen: Array[Vector2] = []
	for c_it in cand:
		var cd: Dictionary = c_it as Dictionary
		var nd2: Node3D = cd["node"] as Node3D
		var hp: Vector3 = nd2.global_position + Vector3(0.0, 1.92 * float(cd["s"]), 0.0)
		if cam.is_position_behind(hp):
			continue
		var sp: Vector2 = cam.unproject_position(hp)
		var too_close: bool = false
		for us in used_screen:
			if us.distance_to(sp) < 72.0:
				too_close = true
				break
		if too_close:
			continue
		used_screen.append(sp)
		out.append({"pos": hp, "text": str(cd["text"])})
		if out.size() >= limit:
			break
	return out

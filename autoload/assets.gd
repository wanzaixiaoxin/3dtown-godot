# ref: GF1, GF2, GF7, GF8 | 资产库：PBR 贴图 / HDRI 天空 / GLB 模型统一入口
# 网页版 52 张贴图（22 主 PBR + 30 free_resources）与 8 张 HDRI 的部分迁移
# 引擎: Godot 4.8-stable
extends Node

const _MODEL_BAKER = preload("res://common/model_baker.gd")
const _ANIMAL_STYLE = preload("res://npc/animal_style.gd")

const TEX_DIR: String = "res://assets/textures/"
const HDRI_DIR: String = "res://assets/hdri/"
const MODEL_DIR: String = "res://assets/models/"

# 6 套 PBR 三通道（网页版 materials.js 口径）
const PBR_SETS: Dictionary = {
	"plaster": {"color": "plaster_color.jpg", "normal": "plaster_normal.jpg", "rough": "plaster_roughness.jpg"},
	"brick": {"color": "brick_color.jpg", "normal": "brick_normal.jpg", "rough": "brick_roughness.jpg"},
	"roof": {"color": "roof_tile_color.jpg", "normal": "roof_tile_normal.jpg", "rough": "roof_tile_roughness.jpg"},
	"wood": {"color": "wood_plank_color.jpg", "normal": "wood_plank_normal.jpg", "rough": "wood_plank_roughness.jpg"},
	"granite": {"color": "granite_color.jpg", "normal": "granite_normal.jpg", "rough": "granite_roughness.jpg"},
	"stone": {"color": "stone_paving_color.jpg", "normal": "stone_paving_normal.jpg", "rough": "stone_paving_roughness.jpg"},
	# 10 套 Poly Haven CC0 贴图（web 版 free_resources，本轮补齐）
	"cobblestone":   {"color": "cobblestone_02_color.jpg", "normal": "cobblestone_02_normal.jpg", "rough": "cobblestone_02_roughness.jpg"},
	"brick_pavement":{"color": "brick_pavement_03_color.jpg", "normal": "brick_pavement_03_normal.jpg", "rough": "brick_pavement_03_roughness.jpg"},
	"pebbles":       {"color": "clean_pebbles_color.jpg", "normal": "clean_pebbles_normal.jpg", "rough": "clean_pebbles_roughness.jpg"},
	"grey_roof":     {"color": "grey_roof_tiles_color.jpg", "normal": "grey_roof_tiles_normal.jpg", "rough": "grey_roof_tiles_roughness.jpg"},
	"clay_roof":     {"color": "clay_roof_tiles_02_color.jpg", "normal": "clay_roof_tiles_02_normal.jpg", "rough": "clay_roof_tiles_02_roughness.jpg"},
	"beige_wall":    {"color": "beige_wall_001_color.jpg", "normal": "beige_wall_001_normal.jpg", "rough": "beige_wall_001_roughness.jpg"},
	"cedar_planks":  {"color": "japanese_cedar_planks_color.jpg", "normal": "japanese_cedar_planks_normal.jpg", "rough": "japanese_cedar_planks_roughness.jpg"},
	"cedar_bark":    {"color": "chinese_cedar_bark_color.jpg", "normal": "chinese_cedar_bark_normal.jpg", "rough": "chinese_cedar_bark_roughness.jpg"},
	"mossy_brick":   {"color": "brick_moss_001_color.jpg", "normal": "brick_moss_001_normal.jpg", "rough": "brick_moss_001_roughness.jpg"},
	"granite_tile":  {"color": "granite_tile_02_color.jpg", "normal": "granite_tile_02_normal.jpg", "rough": "granite_tile_02_roughness.jpg"},
	# web 版 materials.js 的 grassTexture(60) / woodTexture(66,40,26)
	# 由 tools/generate_web_textures.py 按同一 Canvas 算法导出
	"grass": {"color": "ground_grass.png"},
	"web_trunk": {"color": "trunk_wood.png"},
}

# 4 时辰 HDRI（网页版 textures.js 口径）
const HDRI_SETS: Dictionary = {
	"morning": "spruit_sunrise.hdr",
	"noon": "kloppenheim_06_puresky.hdr",
	"afternoon": "sunset_jhbcentral.hdr",
	"night": "dikhololo_night.hdr",
	"dawn": "aarfontein_dawn_2_1k.hdr",
	"courtyard_night": "courtyard_night_1k.hdr",
	"dusk": "qwantani_dusk_2_puresky_1k.hdr",
	"twilight": "twilight_sunset_1k.hdr",
	"day_clouds": "kloofendal_48d_partly_cloudy_puresky_4k.hdr",
	"rain_clouds": "overcast_soil_puresky_4k.hdr",
}

# GLB 原生规格：探针实测 [高度 m, 网格包围盒中心 y（原点在底部时 cy≈h/2）]
# 来源: tools/probe_models.gd，37/37 模型均有 MeshInstance3D
const MODEL_SPEC: Dictionary = {
	"Barn.glb":                  [6.01, 3.01],
	"Building2_Small.glb":       [4.97, 2.46],
	"Building4.glb":             [5.49, 2.73],
	"ChickenCoop.glb":           [1.85, 0.92],
	"Cow.glb":                   [5.15, 2.51],
	"Horse.glb":                 [6.91, 3.47],
	"House1.glb":                [3.18, 1.58],
	"House2.glb":                [2.93, 1.45],
	"Pig.glb":                   [4.59, 2.29],
	"Pug.glb":                   [1.05, 0.52],
	"Sheep.glb":                 [4.36, 2.17],
	"Well.glb":                  [2.15, 1.07],
	"Windmill.glb":              [11.20, 5.60],
	"animal_bird.glb":           [2.61, 0.15],
	"animal_fox.glb":            [2.31, -0.62],
	"bank.glb":                  [2.92, 1.47],
	"building1_large.glb":       [4.67, 2.32],
	"building2_large.glb":       [5.92, 2.95],
	"building3_big.glb":         [5.68, 2.83],
	"char_female_casual.glb":    [4.66, 2.31],
	"char_male_casual.glb":      [4.84, 2.42],
	"char_male_longsleeve.glb":  [4.84, 2.42],
	"flat.glb":                  [3.17, 1.58],
	"flat2.glb":                 [3.17, 1.58],
	"hospital.glb":              [4.75, 2.37],
	"house.glb":                 [1.42, 0.71],
	"house3.glb":                [1.99, 1.00],
	"house4.glb":                [1.34, 0.67],
	"house5.glb":                [1.34, 0.67],
	"japanesetemple.glb":        [3.00, 1.49],
	"medieval_house.glb":        [1.92, 0.97],
	"qhouse1_2017.glb":          [1.42, 0.71],
	"qhouse2.glb":               [1.34, 0.68],
	"qhouse3.glb":               [1.99, 1.00],
	"qhouse4.glb":               [1.34, 0.67],
	"qhouse5.glb":               [1.34, 0.67],
	"shop.glb":                  [1.39, 0.70],
}

const ANCIENT_HOUSES: Array[String] = [
	"qhouse1_2017.glb", "qhouse2.glb", "qhouse3.glb", "qhouse4.glb", "qhouse5.glb",
	"House1.glb", "House2.glb", "house3.glb", "house4.glb", "house5.glb",
	"medieval_house.glb", "shop.glb",
]
const MODERN_HOUSES: Array[String] = [
	"house.glb", "flat.glb", "flat2.glb", "Building2_Small.glb", "Building4.glb",
	"building1_large.glb", "building2_large.glb", "building3_big.glb",
	"bank.glb", "hospital.glb",
]
const HUMAN_MODELS: Array[String] = [
	"char_male_casual.glb", "char_female_casual.glb", "char_male_longsleeve.glb",
]
const ANIMAL_MODELS: Array[String] = [
	"Cow.glb", "Sheep.glb", "Pig.glb", "Horse.glb", "Pug.glb",
	"animal_fox.glb", "animal_bird.glb",
]

var _tex_cache: Dictionary = {}
var _mat_cache: Dictionary = {}
var _hdri_cache: Dictionary = {}
var _model_cache: Dictionary = {}
var _enhanced_cache: Dictionary = {}
var _measure_cache: Dictionary = {}
var _instance_count: int = 0

func _ready() -> void:
	pass

func texture(name: String) -> Texture2D:
	if _tex_cache.has(name):
		return _tex_cache[name] as Texture2D
	var path: String = TEX_DIR + name
	if not ResourceLoader.exists(path):
		return null
	var tex: Texture2D = load(path) as Texture2D
	_tex_cache[name] = tex
	return tex

# 生成带 PBR 三通道的材质；tiling 用 uv 缩放近似（Godot 无独立 uv transform 时用 texture repeat）
func pbr_material(set_name: String, tint: Color = Color.WHITE, roughness: float = 0.85) -> StandardMaterial3D:
	var key: String = "%s_%s_%d" % [set_name, str(tint), int(roughness * 100.0)]
	if _mat_cache.has(key):
		return _mat_cache[key] as StandardMaterial3D
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	if PBR_SETS.has(set_name):
		var s: Dictionary = PBR_SETS[set_name]
		var albedo: Texture2D = texture(str(s.get("color", "")))
		var normal: Texture2D = texture(str(s.get("normal", "")))
		var rough: Texture2D = texture(str(s.get("rough", "")))
		if albedo != null:
			mat.albedo_texture = albedo
		if normal != null:
			mat.normal_enabled = true
			mat.normal_texture = normal
		if rough != null:
			mat.roughness_texture = rough
	mat.albedo_color = tint
	mat.roughness = roughness
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_mat_cache[key] = mat
	return mat


func optimize_model_surfaces(node: Node, cache_key: String = "") -> void:
	_MODEL_BAKER.optimize(node, cache_key)



var _raw_human_mesh_cache: Dictionary = {}
var _human_var_mesh_cache: Dictionary = {}
var _human_shader_mat: ShaderMaterial = null

func _get_character_material() -> ShaderMaterial:
	if _human_shader_mat == null:
		_human_shader_mat = ShaderMaterial.new()
		_human_shader_mat.shader = preload("res://shaders/character.gdshader") as Shader
	return _human_shader_mat


# 获取人物按调色板变体烘焙的共享网格（按 variant["key"] 缓存，同组合跨人共享）
func get_human_variant_mesh(file: String, roles: Array, palette: Dictionary) -> ArrayMesh:
	var key: String = file + "|" + str(palette.get("key", "default"))
	if _human_var_mesh_cache.has(key):
		return _human_var_mesh_cache[key] as ArrayMesh
	var src: Mesh = _raw_human_mesh_cache.get(file) as Mesh
	if src == null:
		var ps: PackedScene = model(file)
		if ps == null:
			return null
		var tmp: Node = ps.instantiate()
		var found: Mesh = null
		for n in tmp.find_children("*", "MeshInstance3D", true, false):
			if (n as MeshInstance3D).mesh != null:
				found = (n as MeshInstance3D).mesh
				break
		tmp.free()
		src = found
		_raw_human_mesh_cache[file] = src
	if src == null:
		return null
	var built: ArrayMesh = _MODEL_BAKER.build_human_variant_mesh(src, roles, palette, _get_character_material())
	_human_var_mesh_cache[key] = built
	return built

func hdri(preset: String) -> Texture2D:
	if not HDRI_SETS.has(preset):
		return null
	var name: String = str(HDRI_SETS[preset])
	if _hdri_cache.has(name):
		return _hdri_cache[name] as Texture2D
	var path: String = HDRI_DIR + name
	if not ResourceLoader.exists(path):
		return null
	var tex: Texture2D = load(path) as Texture2D
	_hdri_cache[name] = tex
	return tex

func model(file: String) -> PackedScene:
	if _model_cache.has(file):
		return _model_cache[file] as PackedScene
	var path: String = MODEL_DIR + file
	if not ResourceLoader.exists(path):
		return null
	var scene: PackedScene = load(path) as PackedScene
	_model_cache[file] = scene
	return scene

func has_model(file: String) -> bool:
	return ResourceLoader.exists(MODEL_DIR + file)

func native_height(file: String) -> float:
	# 运行时实测优先：MODEL_SPEC 是探针按「未乘节点缩放」的粗值，
	# 人物/动物 FBX 根节点带缩放，静态表会让 NPC 尺寸整体偏差。
	var box: AABB = measure(file)
	if box.size.y > 0.0001:
		return box.size.y
	if not MODEL_SPEC.has(file):
		return 1.0
	return float((MODEL_SPEC[file] as Array)[0])

func native_center_y(file: String) -> float:
	var box: AABB = measure(file)
	if box.size.y > 0.0001:
		return box.position.y + box.size.y * 0.5
	if not MODEL_SPEC.has(file):
		return 0.5
	return float((MODEL_SPEC[file] as Array)[1])

# 模型本地包围盒（已累乘子节点 transform）。骨架模型取绑定姿势 AABB。
func measure(file: String) -> AABB:
	if _measure_cache.has(file):
		return _measure_cache[file] as AABB
	var scene: PackedScene = model(file)
	if scene == null:
		_measure_cache[file] = AABB()
		return AABB()
	var node: Node3D = scene.instantiate() as Node3D
	var box: AABB = AABB()
	var found: bool = false
	var stack: Array = [[node, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var item: Array = stack.pop_back()
		var n: Node = item[0]
		var t: Transform3D = item[1]
		if n is Node3D:
			t = t * (n as Node3D).transform
		if n is MeshInstance3D:
			var mi: MeshInstance3D = n as MeshInstance3D
			if mi.mesh != null:
				var b: AABB = t * mi.mesh.get_aabb()
				box = b if not found else box.merge(b)
				found = true
		for c in n.get_children():
			stack.append([c, t])
	node.free()
	if not found:
		box = AABB()
	_measure_cache[file] = box
	return box

# 模型本地最低点（乘缩放前）。用于把底面精确贴到地面。
func native_min_y(file: String) -> float:
	var box: AABB = measure(file)
	if box.size.y > 0.0001:
		return box.position.y
	return native_center_y(file) - native_height(file) * 0.5

var _animal_var_mesh_cache: Dictionary = {}
var _animal_coat_mat: ShaderMaterial = null

# 动物单面合并毛色网格：保留原生顶点色花纹（如奶牛黑白斑）或对丢色模型分面上色，单 Draw Call
var _animal_scale_fix_cache: Dictionary = {}

# 修复 FBX 导入的动物动画节点缩放轨道与绑定缩放不一致（如哈巴狗 Armature 绑定缩放 0.395、动画关键帧却是 1.0，
# 导致播放 Idle/Walk 后整只狗被撑大 2.53 倍）。只处理节点轨道（不含骨骼子名称轨道），键值钉回节点当前绑定缩放。
func fix_animal_node_scale_tracks(inst: Node3D, file: String) -> void:
	if _animal_scale_fix_cache.has(file):
		return
	var ap: AnimationPlayer = inst.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if ap == null:
		return
	var base_n: Node = ap.get_node_or_null(ap.root_node) if not ap.root_node.is_empty() else ap
	if base_n == null:
		base_n = ap
	for a_name in ap.get_animation_list():
		var an: Animation = ap.get_animation(a_name)
		if an == null:
			continue
		for ti in range(an.get_track_count()):
			if an.track_get_type(ti) != Animation.TYPE_SCALE_3D:
				continue
			var path: NodePath = an.track_get_path(ti)
			if path.get_subname_count() > 0:
				continue
			var tn: Node3D = base_n.get_node_or_null(path) as Node3D
			if tn == null:
				tn = ap.get_node_or_null(path) as Node3D
			if tn == null:
				continue
			var bind_s: Vector3 = tn.scale
			for ki in range(an.track_get_key_count(ti)):
				an.track_set_key_value(ti, ki, bind_s)
	_animal_scale_fix_cache[file] = true


func get_animal_variant_mesh(file: String) -> ArrayMesh:
	if _animal_var_mesh_cache.has(file):
		return _animal_var_mesh_cache[file] as ArrayMesh
	var ps: PackedScene = model(file)
	if ps == null:
		return null
	var tmp: Node = ps.instantiate()
	if _animal_coat_mat == null:
		_animal_coat_mat = ShaderMaterial.new()
		_animal_coat_mat.shader = preload("res://shaders/animal_coat.gdshader") as Shader
	var built: ArrayMesh = null
	for n in tmp.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh != null and mi.mesh.get_surface_count() > 0:
			var overrides: Dictionary = {}
			if _ANIMAL_STYLE.has_spec(file):
				overrides = (_ANIMAL_STYLE.SPECS[file] as Dictionary).get("tints", {}) as Dictionary
			built = _MODEL_BAKER.build_animal_variant_mesh(mi, overrides, _animal_coat_mat)
			break
	tmp.free()
	_animal_var_mesh_cache[file] = built
	return built


# 实例化 GLB，按目标高度自动缩放，并把网格底部对齐到 pos.y。
# scale_vec 非零时优先使用非均匀三维缩放（先局部缩放再绕 Y 旋转 yaw），底面仍按 scale_vec.y 贴地。
# target_h <= 0 时按原生尺寸（scale=1）。返回 null 表示模型缺失。
func instance_model(file: String, parent: Node, pos: Vector3, yaw: float = 0.0,
		target_h: float = -1.0, pbr_set: String = "", scale_vec: Vector3 = Vector3.ZERO) -> Node3D:
	var scene: PackedScene = model(file)
	if scene == null:
		return null
	var node: Node3D = scene.instantiate() as Node3D
	if node == null:
		return null
	var min_y: float = native_min_y(file)
	if scale_vec != Vector3.ZERO:
		node.transform = Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(scale_vec),
			pos - Vector3(0.0, min_y * scale_vec.y, 0.0))
	else:
		var s: float = 1.0
		if target_h > 0.0:
			s = target_h / maxf(native_height(file), 0.001)
		node.transform = Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(s, s, s)),
			pos - Vector3(0.0, min_y * s, 0.0))
	# FBX→GLB 转换后人物/动物材质的 transparency=ALPHA_SCISSOR 且 albedo alpha=0，
	# 整张网格被 alpha 裁掉 → 角色完全不可见。必须先修透明，再做材质增强，
	# 否则 sanitize 会用 fix_ 材质覆盖掉 enhance 设的 surface_override（白模顶点色丢失）。
	sanitize_materials(node)
	if pbr_set != "":
		enhance_model(node, pbr_set)
	optimize_model_surfaces(node, file + "|" + pbr_set)
	if parent != null:
		parent.add_child(node)
	_instance_count += 1
	return node


var _baked_mesh_cache: Dictionary = {}

# 返回按模型与材质增强预烘焙后的共享 ArrayMesh（1~2 个合并 surface），供 MultiMesh 复用。
func get_baked_mesh(file: String, pbr_set: String = "") -> ArrayMesh:
	var key: String = file + "|" + pbr_set
	if _baked_mesh_cache.has(key):
		return _baked_mesh_cache[key] as ArrayMesh
	var tmp: Node3D = instance_model(file, null, Vector3.ZERO, 0.0, -1.0, pbr_set)
	if tmp == null:
		return null
	var found: Mesh = null
	for c in tmp.get_children():
		if c is MeshInstance3D and (c as MeshInstance3D).mesh != null:
			found = (c as MeshInstance3D).mesh
			break
	if found == null:
		for n in tmp.find_children("*", "MeshInstance3D", true, false):
			if (n as MeshInstance3D).mesh != null:
				found = (n as MeshInstance3D).mesh
				break
	_baked_mesh_cache[key] = found
	tmp.free()
	return found as ArrayMesh

# 修正无贴图材质的透明状态：alpha=0 + ALPHA_SCISSOR 会让模型整体消失
func sanitize_materials(node: Node) -> void:
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		var mesh: Mesh = mi.mesh
		if mesh != null:
			for i in range(mesh.get_surface_count()):
				var src: Material = mesh.surface_get_material(i)
				if not (src is StandardMaterial3D):
					continue
				var sm: StandardMaterial3D = src as StandardMaterial3D
				if sm.albedo_texture != null:
					continue
				if sm.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED and sm.albedo_color.a > 0.99:
					continue
				var key: String = "fix_%d" % sm.get_instance_id()
				var fixed: Material = _enhanced_cache.get(key) as Material
				if fixed == null:
					var d: StandardMaterial3D = sm.duplicate() as StandardMaterial3D
					d.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
					d.albedo_color = Color(d.albedo_color.r, d.albedo_color.g, d.albedo_color.b, 1.0)
					_enhanced_cache[key] = d
					fixed = d
				mi.set_surface_override_material(i, fixed)
	for child in node.get_children():
		sanitize_materials(child)

# 给 GLB 原有材质补 normal/roughness 贴图，保留原 albedo 配色与多材质分区。
# 按 (材质 id, set_name) 缓存，避免 40 个人物各自复制材质。
# 白模严格对齐 web 版 paintUntexturedBuildings：古镇定位是「粉墙黛瓦木门面」，
# 白模墙用暖米灰泥（plaster）+ 按模型哈希选明快墙色，绝不刷灰砖（灰墙+灰瓦=灰蒙蒙）。
const ENHANCE_SETS: Dictionary = {
	"plaster": "plaster",
	"wood": "wood",
	"stone": "granite_tile",
}

# 白模民居分区色（web 版 paintUntexturedBuildings「粉墙黛瓦」口径）。
# 单 surface 白模（qhouse/shop）无法按 surface 分材质，按法线+局部高度烘焙顶点色：
# 朝上的屋顶面刷黛瓦深灰、底部墙脚刷石基、其余粉墙暖白。
# 不再给白模叠三平面 albedo：贴图在窗框/墙脚凸面采样错乱会成「白线框」。
# 注意：vertex_color_is_srgb=false 时顶点色是线性值，HDR tonemap 会提亮；
# 0.20 线性在屏幕上呈浅灰白，黛瓦需压到 0.045 才呈深灰。
const HOUSE_ROOF_COLOR: Color = Color(0.045, 0.052, 0.065, 1.0)
const HOUSE_WALL_COLOR: Color = Color(0.78, 0.75, 0.68, 1.0)
const HOUSE_BASE_COLOR: Color = Color(0.20, 0.19, 0.17, 1.0)

# web 版同款 8 色板（明快墙色），按模型名哈希取色，避免整街同色。
# 古镇偏暖：以米黄/沙棕/暖灰为主，压掉蓝灰/青绿的冷感。
const WHITE_MODEL_WALL_COLORS: Array[Color] = [
	Color(0.80, 0.63, 0.45),  # 陶土暖棕
	Color(0.84, 0.72, 0.50),  # 暖黄
	Color(0.78, 0.74, 0.66),  # 沙棕
	Color(0.70, 0.68, 0.62),  # 暖灰
	Color(0.82, 0.70, 0.56),  # 红棕
	Color(0.86, 0.80, 0.68),  # 米白
]

func _hash_color(p_key: String) -> Color:
	var h: int = 0
	for i in range(p_key.length()):
		h = (h * 31 + p_key.unicode_at(i)) & 0x7FFFFFFF
	return WHITE_MODEL_WALL_COLORS[h % WHITE_MODEL_WALL_COLORS.size()]

func enhance_model(node: Node, set_name: String) -> void:
	if not PBR_SETS.has(set_name) and not ENHANCE_SETS.has(set_name):
		return
	var tex_set: String = str(ENHANCE_SETS.get(set_name, set_name))
	var s: Dictionary = PBR_SETS.get(tex_set, {})
	var normal_tex: Texture2D = texture(str(s.get("normal", "")))
	var rough_tex: Texture2D = texture(str(s.get("rough", "")))
	var wall_col: Color = _hash_color(node.name)
	_enhance_walk(node, normal_tex, rough_tex, set_name, tex_set, wall_col)

# 单 surface 灰白模判定：整模型只有一个 surface、无顶点色、材质近灰白(≈0.9063)。
# 这类模型（qhouse1-5/shop）墙/顶/窗框几何拱在一个 mesh 里，只能靠顶点色分区上色。
func _is_white_shell(mi: MeshInstance3D) -> bool:
	var mesh: Mesh = mi.mesh
	if mesh == null or mesh.get_surface_count() != 1:
		return false
	var arr: Array = mesh.surface_get_arrays(0)
	if arr.size() > Mesh.ARRAY_COLOR and arr[Mesh.ARRAY_COLOR] != null:
		return false  # 已有顶点色：按原样保留
	var m: Material = mesh.surface_get_material(0)
	if not (m is StandardMaterial3D):
		return false
	var sm: StandardMaterial3D = m as StandardMaterial3D
	if sm.albedo_texture != null:
		return false
	var c: Color = sm.albedo_color
	return absf(c.r - 0.9063) < 0.02 and absf(c.g - 0.9063) < 0.02 and absf(c.b - 0.9063) < 0.02

# 给白模烘焙顶点色：法线朝上→黛瓦；局部最低 14%→石基；其余→粉墙。
# 深色玻璃窗与木框直接并入同一 surface，不增加 draw call。
# 按源 mesh id 缓存（同模型复用），墙色统一——避免每栋一个 mesh 破坏合批。
func _bake_house_mesh(src: Mesh, wall_color: Color) -> Mesh:
	var key: String = "house_%d_%s" % [src.get_instance_id(), str(wall_color)]
	if _enhanced_cache.has(key):
		return _enhanced_cache[key] as Mesh
	var arr: Array = src.surface_get_arrays(0).duplicate(true)
	var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX] as PackedVector3Array
	var ns: PackedVector3Array = arr[Mesh.ARRAY_NORMAL] as PackedVector3Array
	if vs == null or ns == null:
		return src
	var min_y: float = 1e9
	var max_y: float = -1e9
	for v in vs:
		min_y = minf(min_y, v.y)
		max_y = maxf(max_y, v.y)
	var span: float = maxf(max_y - min_y, 0.001)
	var base_h: float = min_y + span * 0.14
	var cols: PackedColorArray = PackedColorArray()
	cols.resize(vs.size())
	for k in range(vs.size()):
		var ny: float = ns[k].y
		var c: Color = HOUSE_WALL_COLOR.lerp(wall_color, 0.22)
		if ny > 0.62:
			c = HOUSE_ROOF_COLOR
		elif vs[k].y < base_h:
			c = HOUSE_BASE_COLOR
		cols[k] = c
	arr[Mesh.ARRAY_COLOR] = cols
	_append_white_shell_windows(arr, src.get_aabb())
	var out: ArrayMesh = ArrayMesh.new()
	out.add_surface_from_arrays(src.surface_get_primitive_type(0), arr)
	var m: Material = src.surface_get_material(0)
	if m != null:
		out.surface_set_material(0, m)
	_enhanced_cache[key] = out
	return out


func _append_white_shell_windows(arr: Array, bounds: AABB) -> void:
	var g: Geo = Geo.new()
	var source_vertices: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var center: Vector3 = bounds.position + bounds.size * 0.5
	var rows: Array[float] = [0.48]
	if bounds.size.y > 1.65:
		rows = [0.34, 0.67]
	for face in range(4):
		var n: Vector3 = Vector3.RIGHT
		var u: Vector3 = Vector3.BACK
		var extent: float = bounds.size.z
		if face == 1:
			n = Vector3.LEFT
		elif face == 2:
			n = Vector3.BACK
			u = Vector3.RIGHT
			extent = bounds.size.x
		elif face == 3:
			n = Vector3.FORWARD
			u = Vector3.RIGHT
			extent = bounds.size.x
		var bays: int = clampi(int(floor(extent / 0.36)), 2, 5)
		var usable: float = maxf(0.1, extent - 0.28)
		var step: float = usable / float(bays)
		var ww: float = minf(0.22, step * 0.62)
		for row in rows:
			var cy: float = bounds.position.y + bounds.size.y * float(row)
			var wh: float = bounds.size.y * (0.14 if rows.size() > 1 else 0.20)
			var plane: float = -1e9 if face == 0 or face == 2 else 1e9
			for v in source_vertices:
				if absf(v.y - cy) > wh * 0.65:
					continue
				var coordinate: float = v.x if face < 2 else v.z
				plane = maxf(plane, coordinate) if face == 0 or face == 2 else minf(plane, coordinate)
			if absf(plane) > 1e8:
				plane = center.x if face < 2 else center.z
			for b in range(bays):
				var uc: float = -usable * 0.5 + (float(b) + 0.5) * step
				var at: Vector3 = center + u * uc
				at.y = cy
				if face == 0:
					at.x = plane + 0.012
				elif face == 1:
					at.x = plane - 0.012
				elif face == 2:
					at.z = plane + 0.012
				else:
					at.z = plane - 0.012
				g.color = Color(0.035, 0.075, 0.095, 1.0)
				g.quad(at - u * ww * 0.5 - Vector3.UP * wh * 0.5,
					at + u * ww * 0.5 - Vector3.UP * wh * 0.5,
					at + u * ww * 0.5 + Vector3.UP * wh * 0.5,
					at - u * ww * 0.5 + Vector3.UP * wh * 0.5, n)
				g.color = Color(0.12, 0.075, 0.035, 1.0)
				var t: float = 0.018
				for side in [-1.0, 1.0]:
					var vc: Vector3 = at + u * float(side) * ww * 0.5 + n * 0.004
					g.quad(vc - u * t * 0.5 - Vector3.UP * (wh * 0.5 + t),
						vc + u * t * 0.5 - Vector3.UP * (wh * 0.5 + t),
						vc + u * t * 0.5 + Vector3.UP * (wh * 0.5 + t),
						vc - u * t * 0.5 + Vector3.UP * (wh * 0.5 + t), n)
					var hc: Vector3 = at + Vector3.UP * float(side) * wh * 0.5 + n * 0.004
					g.quad(hc - u * (ww * 0.5 + t) - Vector3.UP * t * 0.5,
						hc + u * (ww * 0.5 + t) - Vector3.UP * t * 0.5,
						hc + u * (ww * 0.5 + t) + Vector3.UP * t * 0.5,
						hc - u * (ww * 0.5 + t) + Vector3.UP * t * 0.5, n)

	var base_count: int = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var vertices: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var colors: PackedColorArray = arr[Mesh.ARRAY_COLOR]
	var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var tangents: PackedFloat32Array = arr[Mesh.ARRAY_TANGENT]
	var indices: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	vertices.append_array(g.verts)
	normals.append_array(g.normals)
	colors.append_array(g.colors)
	uvs.append_array(g.uvs)
	for n in g.normals:
		var tangent: Vector3 = n.cross(Vector3.UP)
		if tangent.length() < 0.001:
			tangent = Vector3.RIGHT
		tangent = tangent.normalized()
		tangents.append_array([tangent.x, tangent.y, tangent.z, 1.0])
	for index in g.inds:
		indices.append(index + base_count)
	arr[Mesh.ARRAY_VERTEX] = vertices
	arr[Mesh.ARRAY_NORMAL] = normals
	arr[Mesh.ARRAY_COLOR] = colors
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_TANGENT] = tangents
	arr[Mesh.ARRAY_INDEX] = indices


func _enhance_walk(node: Node, normal_tex: Texture2D, rough_tex: Texture2D,
		set_name: String, tex_set: String, wall_col: Color) -> void:
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		var mesh: Mesh = mi.mesh
		if mesh != null:
			# 单 surface 灰白模（qhouse/shop）：顶点色分区粉墙黛瓦，不叠 albedo 贴图。
			if tex_set == "plaster" and _is_white_shell(mi):
				var baked: Mesh = _bake_house_mesh(mesh, wall_col)
				if baked != mesh:
					mi.mesh = baked
					# 材质只建一次并全局复用，保证 41 栋白模可合批（DC 不膨胀）。
					var wm_key: String = "house_mat_plaster"
					var wm: StandardMaterial3D = _enhanced_cache.get(wm_key) as StandardMaterial3D
					if wm == null:
						wm = StandardMaterial3D.new()
						wm.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
						wm.albedo_color = Color.WHITE
						wm.vertex_color_use_as_albedo = true
						wm.vertex_color_is_srgb = false  # 顶点色为线性 albedo，避免 sRGB 二次解码发灰
						wm.roughness = 0.90
						wm.metallic = 0.0
						if normal_tex != null:
							wm.normal_enabled = true
							wm.normal_texture = normal_tex
							wm.normal_scale = 0.25
							wm.uv1_triplanar = true
							wm.uv1_world_triplanar = true
							wm.uv1_scale = Vector3(1.8, 1.8, 1.8)
						if rough_tex != null:
							wm.roughness_texture = rough_tex
						_enhanced_cache[wm_key] = wm
					mi.set_surface_override_material(0, wm)
				for child in node.get_children():
					_enhance_walk(child, normal_tex, rough_tex, set_name, tex_set, wall_col)
				return
			for i in range(mesh.get_surface_count()):
				var src: Material = mesh.surface_get_material(i)
				if not (src is StandardMaterial3D):
					continue
				# 自带贴图的材质一律不动：人物/动物/带贴图建筑必须保留原配色。
				if (src as StandardMaterial3D).albedo_texture != null:
					continue
				var ck: String = "%d_%s_%s" % [src.get_instance_id(), tex_set, str(wall_col)]
				var enhanced: Material = null
				if _enhanced_cache.has(ck):
					enhanced = _enhanced_cache[ck] as Material
				else:
					var sm: StandardMaterial3D = (src as StandardMaterial3D).duplicate() as StandardMaterial3D
					sm.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
					var s2: Dictionary = PBR_SETS.get(tex_set, {})
					var color_tex: Texture2D = texture(str(s2.get("color", "")))
					if color_tex != null:
						sm.albedo_texture = color_tex
						# 白模墙：暖米灰泥贴图 × 明快墙色（web 版口径），不再叠灰砖。
						# 木构件：木纹贴图 × 浅木色，保留木香不刷墙色。
						if tex_set == "plaster":
							sm.albedo_color = wall_col
						elif tex_set == "wood":
							sm.albedo_color = Color(0.86, 0.80, 0.70, 1.0)
						else:
							sm.albedo_color = Color.WHITE
					if normal_tex != null:
						sm.normal_enabled = true
						sm.normal_texture = normal_tex
						sm.normal_scale = 0.45
					if rough_tex != null:
						sm.roughness_texture = rough_tex
					sm.roughness = 0.88
					sm.metallic = 0.0
					# GLB 自带 UV 是展开图集，直接采样压成纯色 → 世界三平面按米制铺开。
					sm.uv1_triplanar = true
					sm.uv1_world_triplanar = true
					var tile: float = 0.34 if tex_set == "plaster" else 0.38
					sm.uv1_scale = Vector3(tile, tile, tile)
					_enhanced_cache[ck] = sm
					enhanced = sm
				mi.set_surface_override_material(i, enhanced)
	for child in node.get_children():
		_enhance_walk(child, normal_tex, rough_tex, set_name, tex_set, wall_col)

func stats() -> Dictionary:
	return {
		"textures": _tex_cache.size(),
		"materials": _mat_cache.size(),
		"hdri": _hdri_cache.size(),
		"models": _model_cache.size(),
		"enhanced": _enhanced_cache.size(),
		"instances": _instance_count,
	}

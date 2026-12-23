# ref: GF6 | 人物外观共享规则：表面部位映射、肤色/发色/衣装配色板与换装应用
# 供城市 NPC（npc.gd）与 NPC 观察室（inspector/npc_inspector.gd）共同使用，保证外观口径完全一致。
extends RefCounted

const HUMAN_SURFACE_ROLES: Dictionary = {
	"char_male_casual.glb": ["skin", "accent_dark", "hair", "top", "bottom", "sole"],
	"char_female_casual.glb": ["skin", "accent_dark", "hair", "top", "bottom", "sock", "shoes", "accent_neutral"],
	"char_male_longsleeve.glb": ["skin", "accent_dark", "hair", "top", "bottom"],
}

const SKIN_TONES: Array[Color] = [
	Color(0.86, 0.72, 0.60), Color(0.80, 0.65, 0.52), Color(0.73, 0.60, 0.45),
	Color(0.62, 0.48, 0.36), Color(0.50, 0.36, 0.27), Color(0.39, 0.28, 0.20),
]
const HAIR_COLORS: Array[Color] = [
	Color(0.12, 0.11, 0.11), Color(0.20, 0.15, 0.12), Color(0.33, 0.21, 0.14),
	Color(0.45, 0.31, 0.20), Color(0.40, 0.20, 0.13), Color(0.58, 0.58, 0.60),
]
const TOP_COLORS: Array[Color] = [
	Color(0.20, 0.28, 0.45), Color(0.36, 0.46, 0.58), Color(0.42, 0.55, 0.67),
	Color(0.37, 0.44, 0.31), Color(0.22, 0.36, 0.28), Color(0.49, 0.21, 0.24),
	Color(0.62, 0.33, 0.23), Color(0.71, 0.56, 0.25), Color(0.86, 0.82, 0.72),
	Color(0.73, 0.74, 0.75), Color(0.26, 0.27, 0.29), Color(0.68, 0.46, 0.50),
	Color(0.41, 0.28, 0.43), Color(0.25, 0.47, 0.49), Color(0.43, 0.30, 0.22),
	Color(0.88, 0.88, 0.86),
]
const BOTTOM_COLORS: Array[Color] = [
	Color(0.20, 0.24, 0.32), Color(0.33, 0.41, 0.53), Color(0.24, 0.24, 0.25),
	Color(0.55, 0.49, 0.37), Color(0.43, 0.44, 0.45), Color(0.30, 0.33, 0.25),
	Color(0.31, 0.25, 0.20), Color(0.16, 0.16, 0.17),
]
const SHOE_COLORS: Array[Color] = [
	Color(0.17, 0.17, 0.18), Color(0.26, 0.19, 0.15), Color(0.82, 0.82, 0.80),
	Color(0.28, 0.28, 0.30), Color(0.38, 0.22, 0.16),
]


# 与城市默认 NPC 完全一致的确定性配色（按 index 哈希）
static func make_palette(index: int, female: bool) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = Config.CITY_SEED + index * 977 + (13 if female else 7)
	return _pick_from_rng(rng, female, index % 11 != 0)


# 观察室换一套穿搭用的随机配色
static func random_palette(female: bool) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	return _pick_from_rng(rng, female, rng.randf() > 0.12)


static func _pick_from_rng(rng: RandomNumberGenerator, female: bool, allow_non_grey: bool) -> Dictionary:
	var si: int = rng.randi_range(0, SKIN_TONES.size() - 1)
	var max_h: int = (HAIR_COLORS.size() - 2) if allow_non_grey else (HAIR_COLORS.size() - 1)
	var hi: int = rng.randi_range(0, maxi(max_h, 0))
	var ti: int = rng.randi_range(0, TOP_COLORS.size() - 1)
	var bi: int = rng.randi_range(0, BOTTOM_COLORS.size() - 1)
	var shi: int = rng.randi_range(0, SHOE_COLORS.size() - 1)
	return {
		"key": "%d_%d_%d_%d_%d" % [si, hi, ti, bi, shi],
		"c_skin": SKIN_TONES[si],
		"c_hair": HAIR_COLORS[hi],
		"c_top": TOP_COLORS[ti],
		"c_bottom": BOTTOM_COLORS[bi],
		"c_shoes": SHOE_COLORS[shi],
		"c_sole": Color(0.80, 0.79, 0.76) if shi != 2 else Color(0.88, 0.88, 0.86),
		"c_sock": Color(0.80, 0.80, 0.78),
		"c_accent_dark": Color(0.16, 0.16, 0.17) if shi < 2 else Color(0.20, 0.18, 0.18),
		"c_accent_neutral": Color(0.42, 0.40, 0.38),
		"r_skin": 0.48,
		"r_hair": 0.54,
		"r_top": 0.86,
		"r_bottom": 0.84,
		"r_shoes": 0.38,
		"r_sole": 0.78,
		"r_sock": 0.82,
		"r_accent_dark": 0.42,
		"r_accent_neutral": 0.60,
	}


static func apply_palette_to_node(root_node: Node3D, file: String, palette: Dictionary, assets: Node) -> void:
	if not HUMAN_SURFACE_ROLES.has(file):
		return
	var roles: Array = HUMAN_SURFACE_ROLES[file]
	var mesh: ArrayMesh = assets.get_human_variant_mesh(file, roles, palette)
	if mesh == null:
		return
	for n in root_node.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh != null and (mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_BONES] != null or mi.skin != null):
			mi.mesh = mesh
			mi.material_override = null
			return

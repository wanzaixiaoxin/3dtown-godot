# ref: GF6 | 动物外观与步态共享配置：体型三维尺寸、分面毛色覆盖、朝向修正、自然步速与动作片段
# 城市 NPC 与 NPC 观察室共用本表，保证同一物种在街景和观察室里的比例、毛色、动作完全一致。
extends RefCounted

const SPECS: Dictionary = {
	"Cow.glb": {
		"size": Vector3(0.74, 1.45, 2.55),
		"yaw_off": 0.0,
		"walk": "Walk", "nat_walk": 0.81,
		"run": "Run", "nat_run": 1.58,
		"idles": ["Idle"],
		"tints": {},
	},
	"Sheep.glb": {
		"size": Vector3(0.46, 0.82, 1.12),
		"yaw_off": 0.0,
		"walk": "Walk", "nat_walk": 0.55,
		"run": "Run", "nat_run": 1.08,
		"idles": ["Idle", "Idle_001", "Idle_002"],
		"tints": {},
	},
	"Pig.glb": {
		"size": Vector3(0.50, 0.68, 1.32),
		"yaw_off": 0.0,
		"walk": "Walk", "nat_walk": 0.38,
		"run": "Run", "nat_run": 0.77,
		"idles": ["Idle", "Idle_001", "Idle_002"],
		"tints": {},
	},
	"Horse.glb": {
		"size": Vector3(0.66, 1.78, 2.38),
		"yaw_off": 0.0,
		"walk": "Walk", "nat_walk": 0.75,
		"run": "Run", "nat_run": 1.47,
		"idles": ["Idle", "Idle_001"],
		"tints": {},
	},
	"Pug.glb": {
		"size": Vector3(0.26, 0.33, 0.50),
		# 哈巴狗动画的骨骼位移单位空间与绑定姿势不同（播放动画后骨架跨度约为绑定 AABB 的 2.53 倍），
		# 故以动画态实测网格尺寸作为缩放参考，确保播放 Idle/Walk 时身高仍精确为 0.33m。
		"ref_size": Vector3(1.4543, 2.6590, 3.5091),
		"yaw_off": 0.0,
		"walk": "Walk", "nat_walk": 1.05,
		"run": "Run", "nat_run": 2.05,
		"idles": ["Idle", "Idle_001", "Idle_002", "Idle_003"],
		"tints": {},
	},
	# 狐狸源模型 Walk/Run/Idle 全为零位移静态轨道；四足联动步态在 ArmatureAction_001，
	# ArmatureAction 是后腿挠痒/扒地小动作，适合作短促站立小动作。
	# 源模型 s0/s1 材质色丢失（全灰白且无贴图无顶点色），在此补回赤狐橘棕+奶白尾尖/吻部。
	"animal_fox.glb": {
		"size": Vector3(0.24, 0.38, 0.92),
		"yaw_off": PI,
		"walk": "ArmatureAction_001", "nat_walk": 0.21,
		"run": "ArmatureAction_001", "nat_run": 0.21,
		"idles": ["ArmatureAction"],
		"tints": {0: Color(0.79, 0.35, 0.12), 1: Color(0.95, 0.92, 0.84)},
	},
	# 鸟源模型材质色同样丢失：s0 主体羽毛、s1 翼侧斑纹；配色为城市鸽的蓝灰羽+深翼斑。
	"animal_bird.glb": {
		"size": Vector3(0.56, 0.30, 0.55),
		"yaw_off": 0.0,
		"walk": "ArmatureAction", "nat_walk": 5.0,
		"run": "ArmatureAction", "nat_run": 5.0,
		"idles": ["ArmatureAction"],
		"tints": {0: Color(0.45, 0.50, 0.59), 1: Color(0.18, 0.20, 0.25)},
	},
}


static func has_spec(file: String) -> bool:
	return SPECS.has(file)


static func size_for(file: String) -> Vector3:
	var s: Dictionary = SPECS.get(file, {})
	return s.get("size", Vector3(0.6, 1.0, 1.2)) as Vector3


static func scale_vec_for(native_size: Vector3, file: String) -> Vector3:
	var t: Vector3 = size_for(file)
	var spec: Dictionary = SPECS.get(file, {})
	var ref_sz: Vector3 = spec.get("ref_size", native_size) as Vector3
	return Vector3(
		t.x / maxf(ref_sz.x, 0.001),
		t.y / maxf(ref_sz.y, 0.001),
		t.z / maxf(ref_sz.z, 0.001))


static func apply_coat(root_node: Node3D, file: String, assets: Node) -> void:
	var mesh: ArrayMesh = assets.get_animal_variant_mesh(file) as ArrayMesh
	if mesh == null:
		return
	var mis: Array = root_node.find_children("*", "MeshInstance3D", true, false)
	for n in mis:
		var mi := n as MeshInstance3D
		if mi.mesh != null and (mi.get_parent() is Skeleton3D or mi.skin != null or mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_BONES] != null):
			mi.mesh = mesh
			mi.material_override = null
			return
	for n in mis:
		var mi := n as MeshInstance3D
		if mi.mesh != null:
			mi.mesh = mesh
			mi.material_override = null
			return

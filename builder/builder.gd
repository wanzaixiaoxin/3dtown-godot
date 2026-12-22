# ref: GF9 | P2 全量移植冻结 GODOT_MAC_GDD.md 13
# 建造模式：4 工具（place/select/move/delete）+ 15 类放置物 + ghost 预览 + 网格存档
# 用 MultiMesh 承载已放置物（按类别分组），动态增删时重建受影响的组
# 引擎: Godot 4.7.2-stable
extends Node3D

const ITEM_SIZES: Dictionary = {
	"小民居": Vector3(7.0, 5.0, 7.0),   "双层楼阁": Vector3(9.0, 9.0, 8.0),
	"凉亭": Vector3(5.0, 4.0, 5.0),     "假山": Vector3(4.0, 3.0, 4.0),
	"阔叶树": Vector3(2.4, 6.0, 2.4),   "花树": Vector3(2.2, 5.0, 2.2),
	"松": Vector3(2.0, 7.0, 2.0),       "垂柳": Vector3(2.6, 6.0, 2.6),
	"竹": Vector3(1.4, 7.0, 1.4),       "灌木": Vector3(1.8, 1.4, 1.8),
	"花坛": Vector3(3.0, 0.6, 3.0),     "石狮": Vector3(1.2, 1.8, 1.2),
	"铜鼎": Vector3(1.4, 1.6, 1.4),     "幌旗": Vector3(0.8, 3.2, 0.8),
	"酒": Vector3(6.0, 4.0, 7.0),       "茶": Vector3(6.0, 4.0, 7.0),
	"布": Vector3(6.0, 4.0, 7.0),       "药": Vector3(6.0, 4.0, 7.0),
	"客栈": Vector3(8.0, 6.0, 8.0),     "书": Vector3(6.0, 4.0, 7.0),
}

var _items: Array[Dictionary] = []
var _ghost: MeshInstance3D
var _selected_index: int = -1
var _enabled: bool = false
var _place_kind: String = "小民居"
var _palette_index: int = 0

func _ready() -> void:
	_ghost = MeshInstance3D.new()
	var box: BoxMesh = BoxMesh.new()
	box.size = Vector3.ONE
	_ghost.mesh = box
	var ghost_mat: StandardMaterial3D = StandardMaterial3D.new()
	ghost_mat.albedo_color = Color(0.30, 0.85, 0.45, 0.45)
	ghost_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ghost_mat.emission_enabled = true
	ghost_mat.emission = Color(0.20, 0.60, 0.30, 1.0)
	ghost_mat.emission_energy_multiplier = 0.4
	_ghost.material_override = ghost_mat
	_ghost.visible = false
	add_child(_ghost)

	GameState.builder_toggled.connect(_on_builder_toggled)
	GameState.tool_changed.connect(_on_tool_changed)
	load_items()

func _on_builder_toggled(enabled: bool) -> void:
	_enabled = enabled
	_ghost.visible = false
	_rebuild()

func _on_tool_changed(tool: String) -> void:
	_place_kind = tool if ITEM_SIZES.has(tool) else _place_kind

func _unhandled_input(event: InputEvent) -> void:
	if not _enabled:
		return
	# aptic: 键鼠操作在俯视相机下进行，射线用相机射线与 y=0 平面求交
	if event is InputEventMouseMotion:
		_update_ghost()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if GameState.active_tool == "delete":
				_delete_at_mouse()
			elif GameState.active_tool == "place":
				_place_at_mouse()
			elif GameState.active_tool == "select":
				_select_at_mouse()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			_delete_at_mouse()
	elif event is InputEventKey and event.pressed:
		var key: InputEventKey = event as InputEventKey
		if key.keycode == KEY_DELETE and _selected_index >= 0:
			_items.remove_at(_selected_index)
			_selected_index = -1
			_rebuild()
			save_items()
		elif key.keycode == KEY_ESCAPE:
			_selected_index = -1
			GameState.set_tool("select")
		elif key.keycode == KEY_R and _selected_index >= 0:
			_items[_selected_index]["rot"] = fposmod(
				float(_items[_selected_index].get("rot", 0.0)) + PI * 0.25, TAU)
			_rebuild()
			save_items()
		elif key.keycode == KEY_G:
			_palette_index = (_palette_index + 1) % 3
			_rebuild()
			save_items()

func _world_point_under_mouse() -> Vector3:
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		return Vector3.ZERO
	var from: Vector3 = cam.global_position
	var dir: Vector3 = cam.global_transform.basis.z.normalized()
	if absf(dir.y) < 0.0001:
		return Vector3.ZERO
	var t: float = -from.y / dir.y
	if t < 0.0:
		return Vector3.ZERO
	return from + dir * t

func _snap(p: Vector3) -> Vector3:
	return Vector3(
		roundf(p.x / Config.BUILD_GRID) * Config.BUILD_GRID,
		0.0,
		roundf(p.z / Config.BUILD_GRID) * Config.BUILD_GRID,
	)

func _update_ghost() -> void:
	if not _enabled or GameState.active_tool != "place":
		_ghost.visible = false
		return
	var size: Vector3 = ITEM_SIZES.get(_place_kind, Vector3.ONE)
	var p: Vector3 = _snap(_world_point_under_mouse())
	_ghost.position = p + Vector3(0.0, size.y * 0.5, 0.0)
	_ghost.scale = size
	var legal: bool = absf(p.x) < Config.CITY_HALF * 0.8 and absf(p.z) < Config.CITY_HALF * 0.8
	var mat: StandardMaterial3D = _ghost.material_override as StandardMaterial3D
	mat.albedo_color = Color(0.30, 0.85, 0.45, 0.45) if legal else Color(0.90, 0.28, 0.22, 0.45)
	_ghost.visible = true

func _place_at_mouse() -> void:
	var p: Vector3 = _snap(_world_point_under_mouse())
	if absf(p.x) >= Config.CITY_HALF * 0.8 or absf(p.z) >= Config.CITY_HALF * 0.8:
		return
	_items.append({"kind": _place_kind, "x": p.x, "z": p.z, "rot": 0.0, "color": _palette_index})
	_rebuild()
	save_items()

func _select_at_mouse() -> void:
	var p: Vector3 = _snap(_world_point_under_mouse())
	var best: int = -1
	var best_dist: float = 8.0
	for i in range(_items.size()):
		var item: Dictionary = _items[i]
		var d: float = Vector2(float(item["x"]) - p.x, float(item["z"]) - p.z).length()
		if d < best_dist:
			best_dist = d
			best = i
	_selected_index = best

func _delete_at_mouse() -> void:
	var p: Vector3 = _snap(_world_point_under_mouse())
	var best: int = -1
	var best_dist: float = 8.0
	for i in range(_items.size()):
		var item: Dictionary = _items[i]
		var d: float = Vector2(float(item["x"]) - p.x, float(item["z"]) - p.z).length()
		if d < best_dist:
			best_dist = d
			best = i
	if best >= 0:
		_items.remove_at(best)
		_rebuild()
		save_items()

func _palette_color(kind: String) -> Color:
	if kind == "阔叶树" or kind == "竹" or kind == "垂柳":
		return Color(0.20, 0.42, 0.22, 1.0)
	if kind == "松":
		return Color(0.14, 0.30, 0.20, 1.0)
	if kind == "花树" or kind == "花坛":
		return Color(0.72, 0.40, 0.52, 1.0)
	if kind == "假山":
		return Color(0.40, 0.40, 0.42, 1.0)
	if kind == "石狮" or kind == "铜鼎":
		return Color(0.55, 0.48, 0.30, 1.0)
	return Config.COL_WALL

func _rebuild() -> void:
	for child in get_children():
		if child != _ghost and child is MultiMeshInstance3D:
			child.queue_free()
	# 按 kind 分组，每组一个 MultiMesh
	var groups: Dictionary = {}
	for item in _items:
		var kind: String = str(item["kind"])
		if not groups.has(kind):
			groups[kind] = []
		(groups[kind] as Array).append(item)
	var box: BoxMesh = BoxMesh.new()
	box.size = Vector3.ONE
	for kind in groups.keys():
		var list: Array = groups[kind]
		var mm: MultiMesh = MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = box
		mm.instance_count = list.size()
		for i in range(list.size()):
			var item: Dictionary = list[i]
			var size: Vector3 = ITEM_SIZES.get(kind, Vector3.ONE)
			# 先缩放再旋转（局部缩放）；Basis.scaled() 是全局轴缩放，会让旋转后的长宽错位
			var basis: Basis = Basis(Vector3.UP, float(item.get("rot", 0.0))) * Basis.from_scale(size)
			mm.set_instance_transform(i, Transform3D(basis,
				Vector3(float(item["x"]), size.y * 0.5, float(item["z"]))))
			var c: Color = _palette_color(kind)
			c = c.lightened(0.06 * float(item.get("color", 0)))
			mm.set_instance_color(i, c)
		var inst: MultiMeshInstance3D = MultiMeshInstance3D.new()
		inst.name = "Group_" + kind
		inst.multimesh = mm
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.roughness = 0.78
		inst.material_override = mat
		add_child(inst)

func save_items() -> void:
	var file: FileAccess = FileAccess.open(Config.BUILD_SAVE_PATH, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify(_items))

func load_items() -> void:
	if not FileAccess.file_exists(Config.BUILD_SAVE_PATH):
		return
	var file: FileAccess = FileAccess.open(Config.BUILD_SAVE_PATH, FileAccess.READ)
	if file == null:
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_ARRAY:
		return
	_items.clear()
	for raw in parsed as Array:
		if typeof(raw) == TYPE_DICTIONARY:
			var item: Dictionary = raw as Dictionary
			if item.has("kind") and ITEM_SIZES.has(str(item["kind"])):
				_items.append(item)
	_rebuild()

func item_count() -> int:
	return _items.size()

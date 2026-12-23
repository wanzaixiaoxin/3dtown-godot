# ref: GF1, GF2, GF5, GF6, GF8 | 唯一占位真源（GODOT_GAP_ANALYSIS.md 4.P0-2）
# 所有立体物生成前查询 is_free / find_nearest_free，生成后 register。
# reserved = 道路/广场/水域（禁放）；occupied = 建筑/店铺/树木/道具（占用）。
# 引擎: Godot 4.7.2-stable
extends Node

const CELL_SIZE: float = 16.0
const MAX_PROBE: int = 12

# Vector2i(grid_x, grid_z) -> Array[Dictionary{box:AABB, tag:String}]
var _reserved: Dictionary = {}
var _occupied: Dictionary = {}
# tag -> Array[Vector2i]，便于 unregister
var _tag_cells: Dictionary = {}

func clear() -> void:
	_reserved.clear()
	_occupied.clear()
	_tag_cells.clear()

func _cells(box: AABB) -> Array[Vector2i]:
	var lo_x: int = floori(box.position.x / CELL_SIZE)
	var lo_z: int = floori(box.position.z / CELL_SIZE)
	var hi_x: int = floori((box.position.x + box.size.x) / CELL_SIZE)
	var hi_z: int = floori((box.position.z + box.size.z) / CELL_SIZE)
	var out: Array[Vector2i] = []
	for gx in range(lo_x, hi_x + 1):
		for gz in range(lo_z, hi_z + 1):
			out.append(Vector2i(gx, gz))
	return out

func _insert(dict: Dictionary, box: AABB, tag: String) -> void:
	var cells: Array[Vector2i] = _cells(box)
	for cell in cells:
		if not dict.has(cell):
			dict[cell] = []
		(dict[cell] as Array).append({"box": box, "tag": tag})
	_tag_cells[tag] = cells

func register(tag: String, box: AABB, reserved: bool = false) -> void:
	if tag.is_empty():
		return
	unregister(tag)
	_insert(_reserved if reserved else _occupied, box, tag)

func unregister(tag: String) -> void:
	if not _tag_cells.has(tag):
		return
	for cell in _tag_cells[tag] as Array[Vector2i]:
		for dict in [_reserved, _occupied]:
			if not dict.has(cell):
				continue
			var list: Array = dict[cell]
			for i in range(list.size() - 1, -1, -1):
				if str((list[i] as Dictionary)["tag"]) == tag:
					list.remove_at(i)
			if list.is_empty():
				dict.erase(cell)
	_tag_cells.erase(tag)

func is_free(box: AABB, ignore_tag: String = "") -> bool:
	for dict in [_reserved, _occupied]:
		for cell in _cells(box):
			if not dict.has(cell):
				continue
			for entry in dict[cell] as Array:
				var d: Dictionary = entry as Dictionary
				if not ignore_tag.is_empty() and str(d["tag"]) == ignore_tag:
					continue
				if box.intersects(d["box"] as AABB):
					return false
	return true

# 行人/动物专用：只避让 occupied（建筑/树/店铺），忽略 reserved（道路/广场/步行街廊道）。
# 旧实现用 is_free 让 NPC 也避开道路，步行街与路网上的 NPC 会被永久卡死。
func is_free_actor(box: AABB) -> bool:
	var cell := Vector2i(
		floori(box.position.x / CELL_SIZE),
		floori(box.position.z / CELL_SIZE),
	)
	if floori((box.position.x + box.size.x) / CELL_SIZE) == cell.x and \
			floori((box.position.z + box.size.z) / CELL_SIZE) == cell.y:
		if not _occupied.has(cell):
			return true
		for entry in _occupied[cell] as Array:
			if box.intersects((entry as Dictionary)["box"] as AABB):
				return false
		return true
	for c in _cells(box):
		if not _occupied.has(c):
			continue
		for entry in _occupied[c] as Array:
			if box.intersects((entry as Dictionary)["box"] as AABB):
				return false
	return true

# 在 pos 附近找一个不碰撞的位置；找不到返回 Vector3(p.x, -1000.0, p.z) 供调用方隐藏
func find_nearest_free(pos: Vector3, box_size: Vector3, ignore_tag: String = "") -> Vector3:
	var base: AABB = AABB(pos - box_size * 0.5, box_size)
	if is_free(base, ignore_tag):
		return pos
	var radii: Array[float] = [3.0, 6.0, 10.0, 15.0, 22.0, 30.0, 44.0, 60.0]
	for radius in radii:
		for i in range(MAX_PROBE):
			var angle: float = TAU * float(i) / float(MAX_PROBE)
			var candidate: Vector3 = pos + Vector3(
				cos(angle) * radius, 0.0, sin(angle) * radius)
			var box: AABB = AABB(candidate - box_size * 0.5, box_size)
			if is_free(box, ignore_tag):
				return candidate
	return Vector3(pos.x, -1000.0, pos.z)

# 返回所有 occupied 占位（供碰撞层批量生成 StaticBody3D）
func all_occupied() -> Array:
	var out: Array = []
	var seen: Dictionary = {}
	for cell in _occupied.keys():
		for entry in _occupied[cell] as Array:
			var d: Dictionary = entry as Dictionary
			var tag: String = str(d["tag"])
			if seen.has(tag):
				continue
			seen[tag] = true
			out.append(d)
	return out

func box_at(pos: Vector3, size: Vector3) -> AABB:
	return AABB(pos - size * 0.5, size)

func count() -> Dictionary:
	var reserved_n: int = 0
	var occupied_n: int = 0
	for dict in [_reserved, _occupied]:
		for cell in dict.keys():
			for entry in dict[cell] as Array:
				if dict == _reserved:
					reserved_n += 1
				else:
					occupied_n += 1
	return {"reserved": reserved_n, "occupied": occupied_n}

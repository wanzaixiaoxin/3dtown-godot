# ref: GF1, GF3 | 物理碰撞层：从 Placement 的 occupied 占位生成 StaticBody3D
# 只给建筑/城墙/店铺/地标生成碰撞，树与装饰不生成（避免物理体过多）
# 引擎: Godot 4.7.2-stable
extends Node3D

const COLLIDABLE_PREFIXES: Array[String] = [
	"district_", "landmark_", "wall_", "shop_", "pavilion",
	"ancient_", "prop_",
]

func _ready() -> void:
	# 等一帧，确保所有生成模块（City/Ground/Pedestrian/Scenery）已 register
	await get_tree().process_frame
	_build()

func _build() -> void:
	var entries: Array = Placement.all_occupied()
	var built: int = 0
	for entry in entries:
		var d: Dictionary = entry as Dictionary
		var tag: String = str(d["tag"])
		if not _is_collidable(tag):
			continue
		var box: AABB = d["box"] as AABB
		# 太扁的占位（如树冠）不做碰撞
		if box.size.y < 1.5:
			continue
		var body: StaticBody3D = StaticBody3D.new()
		body.name = "Col_" + tag
		var shape_node: CollisionShape3D = CollisionShape3D.new()
		var shape: BoxShape3D = BoxShape3D.new()
		shape.size = box.size
		shape_node.shape = shape
		body.add_child(shape_node)
		body.position = box.position + box.size * 0.5
		add_child(body)
		built += 1
	print("COLLISION built=", built, " of ", entries.size(), " occupied")

func _is_collidable(tag: String) -> bool:
	for prefix in COLLIDABLE_PREFIXES:
		if tag.begins_with(prefix):
			return true
	return false

# ref: GF10 | 近景验收：人物 / 树木 / 路面（引擎内截图）
# 用法: Godot --path . res://tools/capture_close.tscn
extends Node

func _ready() -> void:
	GameState.persist_enabled = false
	DirAccess.make_dir_recursive_absolute("res://proof")
	var main: Node = load("res://main/main.tscn").instantiate()
	add_child(main)
	GameState.set_time("noon")
	# 关闭碰撞调试体绘制（编辑器二进制运行时可能绘制半透明蓝色碰撞盒）
	get_tree().debug_collisions_hint = false
	var col: Node3D = main.get_node_or_null("Collision") as Node3D
	if col != null:
		col.visible = false
	for i in range(50):
		await get_tree().process_frame
	var cam: Camera3D = Camera3D.new()
	cam.fov = 55.0
	main.add_child(cam)
	cam.current = true
	if cam == null:
		print("CLOSE no camera")
		get_tree().quit(1)
		return

	# 1) 人物近景：站到步行街中段，平视
	await _shot(cam, Vector3(0.0, 1.9, -64.0), Vector3(3.5, 1.2, -57.0), "close_people")
	# 2) 树木近景：取第一棵树，相机在 9m 外平视树冠
	var scenery: Node = main.get_node("Scenery")
	var sites: Array = scenery.get("_tree_sites")
	if not sites.is_empty():
		var s: Dictionary = sites[0]
		var tx: float = float(s["x"])
		var tz: float = float(s["z"])
		var th: float = float(s["h"])
		await _shot(cam, Vector3(tx + 7.0, th * 0.7, tz + 5.0), Vector3(tx, th * 0.75, tz), "close_tree")
	# 3) 路面平视
	await _shot(cam, Vector3(0.0, 1.7, -40.0), Vector3(0.0, 0.4, -20.0), "close_road")
	# 4) 俯视定位：左前方那块浅蓝大方块到底是什么
	await _shot(cam, Vector3(0.0, 14.0, -70.0), Vector3(-8.0, 1.0, -58.0), "close_top")
	print("CLOSE_DONE")
	get_tree().quit(0)

func _shot(cam: Camera3D, from: Vector3, to: Vector3, name: String) -> void:
	cam.global_transform = Transform3D(Basis.IDENTITY, from).looking_at(to, Vector3.UP)
	print("CLOSE_CAM ", name, " at=", cam.global_position, " fwd=", -cam.global_transform.basis.z, " current=", cam.current)
	for i in range(6):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	if img != null:
		img.save_png("res://proof/%s.png" % name)
		print("CLOSE ", name, " ", img.get_size())

func _find_camera(node: Node) -> Camera3D:
	if node is Camera3D:
		return node as Camera3D
	for c in node.get_children():
		var r: Camera3D = _find_camera(c)
		if r != null:
			return r
	return null

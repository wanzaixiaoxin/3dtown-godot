# ref: GF2 | 白模民居分区材质验收截图
extends Node

func _ready() -> void:
	GameState.persist_enabled = false
	DirAccess.make_dir_recursive_absolute("res://proof")
	var main: Node = load("res://main/main.tscn").instantiate()
	add_child(main)
	GameState.set_time("noon")
	for i in range(30):
		await get_tree().process_frame
	var cam: Camera3D = Camera3D.new()
	cam.fov = 60.0
	cam.far = 2000.0
	main.add_child(cam)
	cam.current = true
	# 核心区东侧民居带 x=22/38/54，沿 z 排列；复现用户侧视低机位
	await _shot(cam, Vector3(14.0, 4.2, -40.0), Vector3(30.0, 3.0, -18.0), "hs_east")
	await _shot(cam, Vector3(30.0, 3.2, -55.0), Vector3(24.0, 3.2, -20.0), "hs_row")
	await _shot(cam, Vector3(-14.0, 4.2, -40.0), Vector3(-30.0, 3.0, -18.0), "hs_west")
	await _shot(cam, Vector3(0.0, 22.0, -80.0), Vector3(0.0, 0.0, -20.0), "hs_overview")
	print("HOUSES capture done")

func _shot(cam: Camera3D, from: Vector3, to: Vector3, name: String) -> void:
	cam.global_position = from
	cam.look_at(to, Vector3.UP)
	await get_tree().process_frame
	await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("res://proof/%s.png" % name)
	print("HOUSES ", name)

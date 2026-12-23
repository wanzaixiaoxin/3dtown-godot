# ref: GF11 | 四时辰光照对比：同一机位拍晨/午/夕/夜，验收反光与色偏
extends Node

const VIEW: Vector3 = Vector3(0.0, 6.2, -88.0)
const TARGET: Vector3 = Vector3(0.0, 2.4, -52.0)
const ROW_VIEW: Vector3 = Vector3(2.5, 2.2, -70.0)
const ROW_TARGET: Vector3 = Vector3(-8.5, 2.6, -52.0)

func _ready() -> void:
	GameState.persist_enabled = false
	DirAccess.make_dir_recursive_absolute("res://proof")
	var main: Node = load("res://main/main.tscn").instantiate()
	add_child(main)
	var cam: Camera3D = Camera3D.new()
	cam.fov = 55.0
	cam.far = 2000.0
	main.add_child(cam)
	cam.current = true
	for t in ["morning", "noon", "afternoon", "night"]:
		GameState.set_time(t)
		for i in range(30):
			await get_tree().process_frame
		await _shot(cam, VIEW, TARGET, "lt_%s_wide" % t)
		await _shot(cam, ROW_VIEW, ROW_TARGET, "lt_%s_row" % t)
		print("LIGHT ", t, " done")

func _shot(cam: Camera3D, from: Vector3, to: Vector3, name: String) -> void:
	cam.global_transform = Transform3D(Basis.IDENTITY, from).looking_at(to, Vector3.UP)
	for i in range(6):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://proof/%s.png" % name)
	print("LIGHT shot ", name)

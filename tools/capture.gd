# ref: GF10 | 引擎内截图验收（不依赖系统截图权限）
# 用法: Godot --path . res://tools/capture.tscn
extends Node

const SHOTS: Array[String] = ["street", "water", "skyline"]

func _ready() -> void:
	GameState.persist_enabled = false
	DirAccess.make_dir_recursive_absolute("res://proof")
	var main_scene: PackedScene = load("res://main/main.tscn") as PackedScene
	add_child(main_scene.instantiate())
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	for name in SHOTS:
		# 夜景
		GameState.apply_viewpoint(name)
		# 等 45 帧让 GLB 的 Idle/Walk 骨骼动画离开 T-pose 初始帧
		for _i in range(45):
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img: Image = get_viewport().get_texture().get_image()
		if img != null:
			var path: String = "res://proof/%s.png" % name
			var err: int = img.save_png(path)
			print("CAPTURE ", path, " err=", err, " size=", img.get_size())
		# 同机位白天：定位夜景过暗 / 材质异常
		GameState.set_time("noon")
		await get_tree().process_frame
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var day_img: Image = get_viewport().get_texture().get_image()
		if day_img != null:
			var day_path: String = "res://proof/%s_day.png" % name
			var day_err: int = day_img.save_png(day_path)
			print("CAPTURE ", day_path, " err=", day_err)
		GameState.set_time("night")
	print("CAPTURE_DONE")
	get_tree().quit(0)

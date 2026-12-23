# ref: GF10 | 绕序约定验证：Geo 生成的盒子从外部看是否实心
# 用法: Godot --path . res://tools/dbg_geo.tscn
extends Node3D

func _ready() -> void:
	GameState.persist_enabled = false
	var mesh: ArrayMesh = Geo.new().commit()
	var g: Geo = Geo.new()
	g.box(Vector3(0.0, 2.0, 0.0), Vector3(4.0, 4.0, 4.0))
	mesh = g.commit()

	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = mesh
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(0.8, 0.5, 0.3)
	mat.roughness = 0.8
	mi.material_override = mat
	add_child(mi)

	var light: DirectionalLight3D = DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-40.0, -35.0, 0.0)
	light.light_energy = 1.2
	add_child(light)

	var env: WorldEnvironment = WorldEnvironment.new()
	var e: Environment = Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.5, 0.6, 0.7)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.6, 0.6, 0.7)
	e.ambient_light_energy = 0.8
	env.environment = e
	add_child(env)

	var cam: Camera3D = Camera3D.new()
	cam.fov = 55.0
	add_child(cam)
	cam.current = true
	cam.global_transform = Transform3D(Basis.IDENTITY, Vector3(7.0, 5.0, 9.0)).looking_at(
		Vector3(0.0, 2.0, 0.0), Vector3.UP)

	for i in range(8):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	img.save_png("res://proof/dbg_geo.png")
	print("GEO_DONE ", img.get_size())

	# 决定性验证：相机放进盒子内部。
	# 绕序正确（面朝外）→ 从内部看全部是背面 → 被剔除 → 只看到背景。
	# 绕序反了（面朝内）→ 从内部看全部是正面 → 能看到四壁。
	cam.global_transform = Transform3D(Basis.IDENTITY, Vector3(0.0, 2.0, 0.0)).looking_at(
		Vector3(1.0, 2.0, 0.4), Vector3.UP)
	for i in range(8):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img2: Image = get_viewport().get_texture().get_image()
	img2.save_png("res://proof/dbg_geo_inside.png")
	print("GEO_INSIDE_DONE ", img2.get_size())
	get_tree().quit(0)

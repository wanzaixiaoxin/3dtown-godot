# ref: GF12 | 天空验收：晴/朝霞/晚霞/星空/乌云，同机位对比
extends Node

const VIEW: Vector3 = Vector3(0.0, 6.2, -88.0)
const TARGET: Vector3 = Vector3(0.0, 10.0, -52.0)

func _ready() -> void:
	GameState.persist_enabled = false
	DirAccess.make_dir_recursive_absolute("res://proof")
	var main: Node = load("res://main/main.tscn").instantiate()
	add_child(main)
	var cam: Camera3D = Camera3D.new()
	cam.fov = 62.0
	cam.far = 2000.0
	main.add_child(cam)
	cam.current = true
	var lights: Node = main.get_node_or_null("Lights")
	var sm: ShaderMaterial = lights.get("_sky_mat") as ShaderMaterial if lights != null else null
	for t in ["morning", "noon", "afternoon", "night"]:
		GameState.set_weather("clear")
		GameState.set_time(t)
		for i in range(30):
			await get_tree().process_frame
		if sm != null:
			print("SKY SHOT ", t, " horizon=", sm.get_shader_parameter("horizon_color"), " cloud=", sm.get_shader_parameter("cloud_amount"), " glow=", sm.get_shader_parameter("glow_amount"))
		await _shot(cam, "sky_%s" % t)
	GameState.set_time("noon")
	GameState.set_weather("rain")
	for i in range(30):
		await get_tree().process_frame
	if sm != null:
		print("SKY SHOT rain horizon=", sm.get_shader_parameter("horizon_color"), " cloud=", sm.get_shader_parameter("cloud_amount"))
	await _shot(cam, "sky_rain")
	print("SKY ALL DONE")
	get_tree().quit()

func _shot(cam: Camera3D, name: String) -> void:
	cam.global_transform = Transform3D(Basis.IDENTITY, VIEW).looking_at(TARGET, Vector3.UP)
	for i in range(6):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://proof/%s.png" % name)

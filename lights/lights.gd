# ref: GF7 | 昼夜天气系统：时辰预设 / 晴雨 / 星空 / 雨丝 / 路灯光池
# 引擎: Godot 4.7.2-stable（Environment 与 MultiMesh API 经引擎探针核验）
extends Node3D

@onready var world_environment: WorldEnvironment = $WorldEnvironment
@onready var moon: DirectionalLight3D = $Moon
@onready var pools: MultiMeshInstance3D = $Pools
@onready var stars: MultiMeshInstance3D = $Stars
@onready var rain: MultiMeshInstance3D = $Rain

const LAMP_SPACING: float = 24.0
const STAR_COUNT: int = 220
const RAIN_COUNT: int = 340
const RAIN_SPEED: float = 34.0
const CLOUD_DRIFT: Vector2 = Vector2(0.0012, 0.00045)
const CLOUD_UPDATE_INTERVAL: float = 0.5
const FOG_DEPTH_BEGIN: float = 38.0
const FOG_DEPTH_END: float = 250.0

var _env: Environment
var _sky_mat: ShaderMaterial
var _day_panorama: Texture2D
var _rain_panorama: Texture2D
var _pool_mat: StandardMaterial3D
var _lamp_glow_mat: StandardMaterial3D
var _lamp_sites: Array[Dictionary] = []
var _street_lights: Array[OmniLight3D] = []
var _rain_transforms: Array[Transform3D] = []
var _rain_count: int = 0
var _cloud_elapsed: float = 0.0
var _cloud_update_accum: float = 0.0
var _current_time: String = "night"
var _current_weather: String = "clear"

func _ready() -> void:
	_setup_environment()
	_setup_moon()
	_setup_street_lamps()
	_setup_pools()
	_setup_stars()
	_setup_rain()
	_current_time = GameState.current_time
	_current_weather = GameState.weather
	_apply_time(_current_time)
	GameState.time_changed.connect(_apply_time)
	GameState.weather_changed.connect(_apply_weather)
	GameState.settings_changed.connect(_on_settings_changed)

func _setup_environment() -> void:
	_env = Environment.new()
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.fog_mode = Environment.FOG_MODE_DEPTH
	_env.fog_enabled = GameState.fog_enabled
	# Godot 4.7 默认 fog_sky_affect=1，深度雾会把天空整片染成雾色，
	# 导致 sky shader 的蓝天白云/朝霞/晚霞全部看不见。设为 0 让雾只作用于地表几何。
	_env.fog_sky_affect = 0.0
	_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_env.glow_enabled = true
	_env.glow_intensity = 0.45
	_env.glow_strength = 1.10
	_env.glow_bloom = 0.05
	_env.glow_hdr_threshold = 1.60
	var shader: Shader = Shader.new()
	shader.code = _sky_shader_code()
	_sky_mat = ShaderMaterial.new()
	_sky_mat.shader = shader
	_day_panorama = Assets.hdri("day_clouds")
	_rain_panorama = Assets.hdri("rain_clouds")
	_sky_mat.set_shader_parameter("day_panorama", _day_panorama)
	var sky_res: Sky = Sky.new()
	sky_res.sky_material = _sky_mat
	_env.sky = sky_res
	_env.background_mode = Environment.BG_SKY
	world_environment.environment = _env


func _sky_shader_code() -> String:
	var c: String = ""
	c += "shader_type sky;\n"
	c += "uniform vec3 zenith_color : source_color = vec3(0.2, 0.45, 0.8);\n"
	c += "uniform vec3 horizon_color : source_color = vec3(0.6, 0.75, 0.9);\n"
	c += "uniform vec3 ground_color : source_color = vec3(0.5, 0.55, 0.6);\n"
	c += "uniform vec3 cloud_light : source_color = vec3(1.0, 1.0, 1.0);\n"
	c += "uniform vec3 cloud_dark : source_color = vec3(0.7, 0.75, 0.82);\n"
	c += "uniform vec3 glow_color : source_color = vec3(1.0, 0.7, 0.45);\n"
	c += "uniform float cloud_amount = 0.55;\n"
	c += "uniform float glow_amount = 0.2;\n"
	c += "uniform float star_amount = 0.0;\n"
	c += "uniform vec3 sun_dir = vec3(0.4, 0.3, -0.8);\n"
	c += "uniform vec2 cloud_offset = vec2(0.0);\n"
	c += "uniform sampler2D day_panorama : source_color, filter_linear_mipmap, repeat_enable;\n"
	c += "uniform float photo_amount = 0.0;\n"
	c += "uniform vec3 photo_tint : source_color = vec3(1.0);\n"
	c += "float hash21(vec2 p) {\n"
	c += "  vec3 q = fract(vec3(p.xyx) * 0.1031);\n"
	c += "  q += dot(q, q.yzx + 33.33);\n"
	c += "  return fract((q.x + q.y) * q.z);\n"
	c += "}\n"
	c += "float noise21(vec2 p) {\n"
	c += "  vec2 i = floor(p); vec2 f = fract(p);\n"
	c += "  f = f * f * (3.0 - 2.0 * f);\n"
	c += "  return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),\n"
	c += "             mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);\n"
	c += "}\n"
	c += "float fbm(vec2 p) {\n"
	c += "  float v = 0.0; float a = 0.52;\n"
	c += "  mat2 turn = mat2(vec2(0.80, -0.60), vec2(0.60, 0.80));\n"
	c += "  for (int i = 0; i < 5; i++) {\n"
	c += "    v += a * noise21(p);\n"
	c += "    p = turn * p * 2.03 + vec2(1.7, 9.2);\n"
	c += "    a *= 0.49;\n"
	c += "  }\n"
	c += "  return v;\n"
	c += "}\n"
	c += "void sky() {\n"
	c += "  vec3 dir = normalize(EYEDIR);\n"
	c += "  float h = dir.y;\n"
	c += "  vec3 col = mix(horizon_color, zenith_color, smoothstep(0.0, 0.72, h));\n"
	c += "  if (h < 0.0) col = mix(ground_color, horizon_color, smoothstep(-0.28, 0.0, h));\n"
	c += "  // 地平线霞光：朝太阳方向聚拢，正午极弱\n"
	c += "  vec2 sd = normalize(dir.xz + vec2(0.0001));\n"
	c += "  vec2 ss = normalize(sun_dir.xz + vec2(0.0001));\n"
	c += "  float sa = max(dot(sd, ss), 0.0);\n"
	c += "  float band = pow(max(1.0 - abs(h) * 2.2, 0.0), 3.0);\n"
	c += "  col += glow_color * glow_amount * band * (0.35 + 0.65 * sa);\n"
	c += "  // 白天使用真实 4K 全景云图，只让水平方位极慢漂移。\n"
	c += "  if (h > 0.0 && photo_amount > 0.001) {\n"
	c += "    vec2 puv = vec2(fract(SKY_COORDS.x + cloud_offset.x * 0.015), SKY_COORDS.y);\n"
	c += "    vec3 photo = texture(day_panorama, puv).rgb * photo_tint;\n"
	c += "    photo += glow_color * glow_amount * band * (0.20 + 0.40 * sa);\n"
	c += "    col = mix(col, photo, photo_amount * smoothstep(0.0, 0.06, h));\n"
	c += "  }\n"
	c += "  // 夜间与雨天保留程序化云层；位置由 GDScript 低频更新而非 TIME。\n"
	c += "  if (h > 0.0 && cloud_amount > 0.001 && photo_amount < 0.001) {\n"
	c += "    vec2 cuv = dir.xz / max(h + 0.18, 0.08);\n"
	c += "    vec2 p = cuv * 1.45 + cloud_offset;\n"
	c += "    float wx = noise21(p * 0.62 + vec2(4.2, 1.3));\n"
	c += "    float wy = noise21(p * 0.62 + vec2(8.7, 5.9));\n"
	c += "    vec2 q = p + vec2(wx, wy) * 1.15;\n"
	c += "    float macro = fbm(q * 0.82);\n"
	c += "    float body = fbm(q * 2.25 + macro * 0.9);\n"
	c += "    float detail = noise21(q * 7.5);\n"
	c += "    float n = body * 0.72 + macro * 0.20 + detail * 0.08;\n"
	c += "    float airy = 1.0 - smoothstep(0.78, 0.96, cloud_amount);\n"
	c += "    float edge = 0.78 - cloud_amount * 0.40 + airy * 0.025;\n"
	c += "    float density = n + (detail - 0.5) * 0.065;\n"
	c += "    float core = smoothstep(edge + 0.005, edge + 0.055, density);\n"
	c += "    float feather = smoothstep(edge - 0.075, edge + 0.005, density) * 0.38;\n"
	c += "    float cover = max(core, feather) * smoothstep(0.015, 0.12, h);\n"
	c += "    float nx = fbm(q * 2.25 + macro * 0.9 + vec2(0.045, 0.0));\n"
	c += "    float ny = fbm(q * 2.25 + macro * 0.9 + vec2(0.0, 0.045));\n"
	c += "    float lit = clamp(0.56 + (body - nx) * 9.0 + (body - ny) * 5.0 + (detail - 0.5) * 0.35, 0.0, 1.0);\n"
	c += "    vec3 base = mix(cloud_dark, cloud_light, airy * 0.22);\n"
	c += "    vec3 cc = mix(base, cloud_light, lit);\n"
	c += "    cc *= 0.84 + 0.16 * smoothstep(0.30, 0.70, body);\n"
	c += "    float rim = pow(1.0 - cover, 2.0) * cover * 0.14;\n"
	c += "    cc += cloud_light * rim;\n"
	c += "    float alpha = cover * min(cloud_amount * 1.35, 1.0) * mix(1.0, 0.68, airy);\n"
	c += "    col = mix(col, cc, alpha);\n"
	c += "    float fiber_noise = noise21(vec2(q.x * 2.2, q.y * 11.5) + macro * 1.4);\n"
	c += "    float fiber = smoothstep(0.55, 0.78, fiber_noise) * 0.16 * airy;\n"
	c += "    fiber *= (1.0 - cover * 0.65) * smoothstep(0.30, 0.68, macro);\n"
	c += "    col = mix(col, cloud_light, fiber * smoothstep(0.03, 0.18, h));\n"
	c += "  }\n"
	c += "  // 星点：夜空细星（另有 Stars MultiMesh 亮星）\n"
	c += "  if (star_amount > 0.001 && h > 0.02) {\n"
	c += "    float yaw = atan(dir.z, dir.x);\n"
	c += "    vec2 suv = vec2(yaw * 42.0, asin(clamp(h, -1.0, 1.0)) * 68.0);\n"
	c += "    vec2 gid = floor(suv);\n"
	c += "    vec2 gf = fract(suv) - 0.5;\n"
	# 关键：旧版整格加亮会渲染成大白方块；用格内径向衰减做成细小圆点。
	c += "    float dot_shape = smoothstep(0.20, 0.01, length(gf));\n"
	c += "    float st = step(0.992, hash21(gid)) * (0.35 + 0.45 * hash21(gid + 13.7)) * dot_shape;\n"
	c += "    col += vec3(0.85, 0.90, 1.0) * st * star_amount;\n"
	c += "  }\n"
	c += "  COLOR = col;\n"
	c += "}\n"
	return c

func _setup_moon() -> void:
	moon.light_color = Color(0.60, 0.70, 0.92, 1.0)
	moon.light_energy = 0.55
	moon.shadow_enabled = false
	moon.rotation_degrees = Vector3(-48.0, -35.0, 0.0)

func _add_lamp_site(x: float, z: float, facing: Vector3, pool_yaw: float) -> void:
	_lamp_sites.append({"pos": Vector3(x, Config.GROUND_Y, z), "facing": facing, "pool_yaw": pool_yaw})


func _setup_street_lamps() -> void:
	_lamp_sites.clear()
	var z: float = -156.0
	while z <= 156.0:
		for side in [-1.0, 1.0]:
			_add_lamp_site(float(side) * 4.8, z, Vector3(-float(side), 0.0, 0.0), PI * 0.5)
		z += LAMP_SPACING
	for line in Config.ROAD_LINES:
		var edge: float = Config.road_width(line) * 0.5 + 0.65
		var p: float = -216.0
		while p <= 216.0:
			for side in [-1.0, 1.0]:
				if absf(line) > 0.01:
					_add_lamp_site(line + float(side) * edge, p, Vector3(-float(side), 0.0, 0.0), PI * 0.5)
				_add_lamp_site(p, line + float(side) * edge, Vector3(0.0, 0.0, -float(side)), 0.0)
			p += 36.0

	var metal: Geo = Geo.new()
	metal.color = Color(0.16, 0.18, 0.19, 1.0)
	var glass: Geo = Geo.new()
	glass.color = Color(1.0, 0.78, 0.43, 1.0)
	for site in _lamp_sites:
		var pos: Vector3 = site["pos"]
		var facing: Vector3 = site["facing"]
		metal.cylinder(pos + Vector3(0.0, 0.14, 0.0), 0.16, 0.11, 0.28, 10)
		metal.cylinder(pos + Vector3(0.0, 2.30, 0.0), 0.075, 0.055, 4.35, 10)
		var top: Vector3 = pos + Vector3(0.0, 4.43, 0.0)
		metal.rod(top + facing * 0.35, facing, 0.045, 0.85, 8)
		var head: Vector3 = top + facing * 0.78
		var head_size: Vector3 = Vector3(0.58, 0.18, 0.34) if absf(facing.x) > 0.5 else Vector3(0.34, 0.18, 0.58)
		metal.box(head, head_size)
		glass.box(head - Vector3(0.0, 0.105, 0.0), Vector3(head_size.x * 0.78, 0.055, head_size.z * 0.78))
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, metal.arrays())
	var metal_mat: StandardMaterial3D = StandardMaterial3D.new()
	metal_mat.albedo_color = Color.WHITE
	metal_mat.vertex_color_use_as_albedo = true
	metal_mat.vertex_color_is_srgb = true
	metal_mat.metallic = 0.65
	metal_mat.roughness = 0.38
	mesh.surface_set_material(0, metal_mat)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, glass.arrays())
	_lamp_glow_mat = StandardMaterial3D.new()
	_lamp_glow_mat.albedo_color = Color.WHITE
	_lamp_glow_mat.vertex_color_use_as_albedo = true
	_lamp_glow_mat.vertex_color_is_srgb = true
	_lamp_glow_mat.emission_enabled = true
	_lamp_glow_mat.emission = Color(1.0, 0.66, 0.28, 1.0)
	_lamp_glow_mat.emission_energy_multiplier = 0.0
	mesh.surface_set_material(1, _lamp_glow_mat)
	var fixtures: MeshInstance3D = MeshInstance3D.new()
	fixtures.name = "StreetFixtures"
	fixtures.mesh = mesh
	add_child(fixtures)

	_street_lights.clear()
	for i in [3, 5, 6, 7, 9]:
		var site: Dictionary = _lamp_sites[i]
		var lamp: OmniLight3D
		if i == 6:
			lamp = $StreetLamp as OmniLight3D
		elif i == 7:
			lamp = $StreetLamp2 as OmniLight3D
		else:
			lamp = OmniLight3D.new()
			add_child(lamp)
		var pos: Vector3 = site["pos"]
		lamp.position = pos + Vector3(0.0, 4.15, 0.0)
		lamp.light_color = Color(1.0, 0.72, 0.40, 1.0)
		lamp.omni_range = 11.0
		lamp.omni_attenuation = 1.35
		lamp.shadow_enabled = false
		_street_lights.append(lamp)


func _setup_pools() -> void:
	var transforms: Array[Transform3D] = []
	for site in _lamp_sites:
		var pos: Vector3 = site["pos"]
		transforms.append(_pool_transform(pos.x, pos.z, float(site["pool_yaw"])))
	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2(1.0, 1.0)
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = plane
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
	pools.multimesh = mm
	_pool_mat = _pool_material()
	pools.material_override = _pool_mat

func _pool_transform(x: float, z: float, yaw: float) -> Transform3D:
	var flat: Basis = Basis(Vector3.RIGHT, -PI * 0.5)
	var spin: Basis = Basis(Vector3.UP, yaw)
	return Transform3D(
		spin * flat * Basis.from_scale(Vector3(9.0, 5.0, 1.0)),
		Vector3(x, 0.10, z),
	)

func _pool_material() -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(0.0, 0.0, 0.0, 1.0)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.72, 0.38, 1.0)
	mat.emission_energy_multiplier = 0.9
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	return mat

func _setup_stars() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 99173
	var mesh: SphereMesh = SphereMesh.new()
	# 亮星只做点缀：半径 0.55+4 分段在 200m 外会渲染成刺眼白方块，
	# 缩小到 0.09 并提高分段，配合 sky shader 的细星点形成层次。
	mesh.radius = 0.09
	mesh.height = 0.09
	mesh.radial_segments = 8
	mesh.rings = 4
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = STAR_COUNT
	for i in range(STAR_COUNT):
		var yaw: float = rng.randf_range(0.0, TAU)
		var pitch: float = rng.randf_range(0.10, 1.25)
		var radius: float = rng.randf_range(200.0, 300.0)
		var dir: Vector3 = Vector3(
			cos(pitch) * cos(yaw),
			sin(pitch) * 0.85 + 0.15,
			cos(pitch) * sin(yaw),
		)
		var s: float = rng.randf_range(0.5, 1.5)
		mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3(s, s, s)), dir * radius))
	stars.multimesh = mm
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
	mat.emission_enabled = true
	mat.emission = Color(0.92, 0.95, 1.0, 1.0)
	mat.emission_energy_multiplier = 0.55
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	stars.material_override = mat
	stars.visible = false

func _setup_rain() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261129
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = Vector3(0.05, 2.4, 0.05)
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = RAIN_COUNT
	_rain_transforms.clear()
	for i in range(RAIN_COUNT):
		var t: Transform3D = Transform3D(Basis(), Vector3(
			rng.randf_range(-110.0, 110.0),
			rng.randf_range(0.5, 48.0),
			rng.randf_range(-110.0, 110.0),
		))
		_rain_transforms.append(t)
		mm.set_instance_transform(i, t)
	_rain_count = _rain_transforms.size()
	rain.multimesh = mm
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(0.72, 0.82, 0.92, 0.55)
	mat.emission_enabled = true
	mat.emission = Color(0.55, 0.68, 0.85, 1.0)
	mat.emission_energy_multiplier = 0.8
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	rain.material_override = mat
	rain.visible = false

func _process(delta: float) -> void:
	_cloud_elapsed += delta
	_cloud_update_accum += delta
	if _cloud_update_accum >= CLOUD_UPDATE_INTERVAL:
		_cloud_update_accum = fmod(_cloud_update_accum, CLOUD_UPDATE_INTERVAL)
		_sky_mat.set_shader_parameter("cloud_offset", CLOUD_DRIFT * _cloud_elapsed)
	if rain == null or not rain.visible:
		return
	var mm: MultiMesh = rain.multimesh
	if mm == null:
		return
	for i in range(_rain_count):
		var t: Transform3D = _rain_transforms[i]
		var origin: Vector3 = t.origin
		origin.y -= RAIN_SPEED * delta
		origin.x += 6.0 * delta
		if origin.y < 0.3:
			origin.y = 46.0 + fmod(float(i) * 1.37, 4.0)
		if origin.x > 110.0:
			origin.x = -110.0
		t.origin = origin
		_rain_transforms[i] = t
		mm.set_instance_transform(i, t)

# 按 Config.TIME_PRESETS 应用时辰；雨天叠加 WEATHER_* 系数
func _apply_time(preset: String) -> void:
	if not Config.TIME_PRESETS.has(preset):
		return
	_current_time = preset
	var p: Dictionary = Config.TIME_PRESETS[preset]
	# 天空按时辰选 SKY_PRESETS；雨天覆盖为乌云密布。
	# 仅改 shader 参数，不动下面的光照/雾参数（上一轮已按物理调好）。
	var sky_key: String = preset
	if _current_weather == "rain":
		sky_key = "rain"
	elif not Config.SKY_PRESETS.has(sky_key):
		sky_key = "noon"
	var sp: Dictionary = Config.SKY_PRESETS[sky_key]
	_sky_mat.set_shader_parameter("zenith_color", sp["zenith"])
	_sky_mat.set_shader_parameter("horizon_color", sp["horizon"])
	_sky_mat.set_shader_parameter("ground_color", sp["ground"])
	_sky_mat.set_shader_parameter("cloud_light", sp["cloud_light"])
	_sky_mat.set_shader_parameter("cloud_dark", sp["cloud_dark"])
	_sky_mat.set_shader_parameter("glow_color", sp["glow"])
	_sky_mat.set_shader_parameter("glow_amount", float(sp["glow_amount"]))
	_sky_mat.set_shader_parameter("cloud_amount", float(sp["cloud_amount"]))
	_sky_mat.set_shader_parameter("star_amount", float(sp["star_amount"]))
	_sky_mat.set_shader_parameter("cloud_offset", CLOUD_DRIFT * _cloud_elapsed)
	var photographic: bool = ((_current_weather == "clear" and _day_panorama != null and preset in ["morning", "noon", "afternoon"]) or (_current_weather == "rain" and _rain_panorama != null))
	_sky_mat.set_shader_parameter("photo_amount", 1.0 if photographic else 0.0)
	var photo_tint: Color = Color.WHITE
	if _current_weather == "rain":
		_sky_mat.set_shader_parameter("day_panorama", _rain_panorama)
		photo_tint = Color(0.72, 0.78, 0.86, 1.0)
		if preset == "night":
			photo_tint = Color(0.20, 0.26, 0.38, 1.0)
	else:
		_sky_mat.set_shader_parameter("day_panorama", _day_panorama)
		if preset == "morning":
			photo_tint = Color(1.0, 0.95, 0.88, 1.0)
		elif preset == "afternoon":
			photo_tint = Color(1.0, 0.84, 0.70, 1.0)
	_sky_mat.set_shader_parameter("photo_tint", photo_tint)
	var ambient: float = float(p["ambient"])
	var sun: float = float(p["sun"])
	var sun_color: Color = p["sun_color"] as Color
	var fog_color: Color = p["fog"] as Color
	var exposure: float = float(p["exposure"])
	var night: float = float(p["night"])
	var sun_rotation: Vector3 = p["sun_rotation"] as Vector3
	# 霞光方位：让太阳水平投影落在街尽头（+Z）附近，晨偏左、夕偏右，保证朝霞/晚霞可见。
	var sun_yaw: float = deg_to_rad(sun_rotation.y)
	_sky_mat.set_shader_parameter("sun_dir", Vector3(sin(sun_yaw), 0.0, cos(sun_yaw)).normalized())
	var rainy: bool = _current_weather == "rain"
	if rainy:
		sun *= Config.WEATHER_SUN_SCALE
		ambient *= Config.WEATHER_AMBIENT_SCALE
		exposure *= Config.WEATHER_EXPOSURE_SCALE
		fog_color = fog_color.darkened(0.18).lerp(sp["horizon"] as Color, 0.45)

	_env.background_mode = Environment.BG_SKY
	# 环境光不能直接用天空色：夜间天空接近纯黑，会把路面压成全黑。
	# 关键：旧版固定 lerp 到冷蓝灰(0.62,0.68,0.82) 0.55，把正午粉墙/石板洗成冷灰。
	# 改为按夜色浓度混合：白天环境光中性偏暖（保住材质本色），夜间才转冷蓝。
	var day_ambient: Color = Color(0.78, 0.76, 0.72, 1.0)
	if rainy:
		day_ambient = Color(0.52, 0.55, 0.60, 1.0)
	var night_ambient: Color = Color(0.42, 0.50, 0.68, 1.0)
	_env.ambient_light_color = day_ambient.lerp(night_ambient, night)
	_env.ambient_light_energy = ambient
	_env.fog_light_color = fog_color
	_env.fog_enabled = GameState.fog_enabled
	var fog_begin: float = FOG_DEPTH_BEGIN
	var fog_end: float = FOG_DEPTH_END
	if rainy:
		fog_begin *= Config.WEATHER_FOG_NEAR_SCALE
		fog_end *= Config.WEATHER_FOG_FAR_SCALE
	_env.fog_depth_begin = fog_begin
	_env.fog_depth_end = fog_end
	# 雾密度随时辰：正午最淡（能见度高、不洗白街景），晨昏略浓，夜间淡。
	var fog_density: float = float(p.get("fog_density", 0.008))
	_env.fog_density = fog_density * (2.2 if rainy else 1.0)
	_env.tonemap_exposure = exposure

	moon.light_color = sun_color
	moon.light_energy = sun
	moon.rotation_degrees = sun_rotation

	_pool_mat.emission_energy_multiplier = night * 0.72
	pools.visible = night > 0.01
	_lamp_glow_mat.emission_energy_multiplier = night * 4.0
	for lamp in _street_lights:
		lamp.light_energy = night * 2.2
		lamp.visible = night > 0.01

	stars.visible = night > 0.25 and not rainy
	rain.visible = rainy

func _apply_weather(mode: String) -> void:
	_current_weather = mode
	_apply_time(_current_time)

func _on_settings_changed() -> void:
	if _env != null:
		_env.fog_enabled = GameState.fog_enabled

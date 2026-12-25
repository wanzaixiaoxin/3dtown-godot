# ref: GF1-GF10 | P2 全量移植冻结 GODOT_MAC_GDD.md 13
# 引擎: Godot 4.7.2-stable。全量配置：渲染/城市/分区/配色/时辰/车流/NPC/机位/建造
# 所有模块只读本文件；运行期状态在 GameState。
extends Node

# ---------- 渲染 ----------
const PIXEL_SCALE_MIN: float = 0.5
const PIXEL_SCALE_MAX: float = 1.0
const PIXEL_SCALE_DEFAULT: float = 0.7
const VIEWPORT_W: int = 2560
const VIEWPORT_H: int = 1440

var pixel_scale: float = PIXEL_SCALE_DEFAULT

func _ready() -> void:
	var viewport: Viewport = get_viewport()
	viewport.msaa_3d = Viewport.MSAA_2X
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	apply_pixel_scale(pixel_scale)

func apply_pixel_scale(value: float) -> void:
	pixel_scale = clampf(value, PIXEL_SCALE_MIN, PIXEL_SCALE_MAX)
	var viewport: Viewport = get_viewport()
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	viewport.scaling_3d_scale = pixel_scale

func pixel_scale_steps() -> Array[float]:
	return [0.5, 0.6, 0.7, 0.85, 1.0] as Array[float]

# ---------- 城市尺度 ----------
# 统一地面基准：所有立体物底面对齐 GROUND_Y，薄层只做视觉铺装不参与占位
const GROUND_Y: float = 0.0
const ROAD_SURFACE_Y: float = 0.02
# 步行街铺装必须高于柏油路面（路面盒顶面 = ROAD_SURFACE_Y + 0.02 = 0.04），
# 否则 x=0 那条 14m 宽的柏油会把石板整片盖住。
const PAVING_SURFACE_Y: float = 0.048
# 水面必须低于池塘石圈顶面（石圈盒 y 0.03~0.45），又要给鱼留出水体厚度：
# 旧值 0.035 贴着地面，鱼只能「放在水面上」，看着像浮在草地上。
const WATER_SURFACE_Y: float = 0.42
# 池底必须高于步行街铺装（0.048）与柏油路面（0.04）：池塘东侧压在步行街铺装上，
# 池底低于铺装时，池子右半边会直接透出石板路。
const POND_BED_Y: float = 0.07

# 池塘 / 六角亭：NPC 与动物都要按它避让（Placement 里是方形 reserved 框，
# 圆形判定另算，避免把池子四个角也禁掉）
const POND_X: float = -16.0
const POND_Z: float = 16.0
const POND_R: float = 8.5
const PAVILION_X: float = -16.0
const PAVILION_Z: float = 4.0
const PAVILION_HALF: float = 5.2
# 鱼群规模（锦鲤 / 金鱼）
const POND_KOI_COUNT: int = 22
const POND_GOLDFISH_COUNT: int = 18

const CITY_SEED: int = 20261129
const CITY_HALF: float = 260.0
const AREA_SIZE: float = 100.0
const DISTRICT_SIZE: float = 78.0
const ROAD_LINES: Array[float] = [-240.0, -200.0, -100.0, 0.0, 100.0, 200.0, 240.0]
const ROAD_WIDTH_MAIN: float = 14.0
const ROAD_WIDTH_MINOR: float = 11.0
const STREET_HALF_WIDTH: float = 7.0
const STREET_LENGTH: float = 350.0
const ARCADE_Z_START: float = -96.0
const ARCADE_Z_END: float = -12.0
const PLAZA_RADIUS: float = 11.0
const WALL_HEIGHT: float = 3.6
const WALL_THICKNESS: float = 1.4

# 车流通行线：±100（主干道）与 ±200（次干道）。x=0 是步行街廊道，禁止任何车辆驶入；
# 横向车辆即使在 z=±100 上行驶，也不允许横穿 x∈(-18.5,18.5) 的步行街铺装核心。
const TRAFFIC_ROADS: Array[float] = [-200.0, -100.0, 100.0, 200.0]
const PED_ZONE_HALF_X: float = 18.5
const PED_ZONE_HALF_Z: float = 180.0

static func in_pedestrian_zone(x: float, z: float) -> bool:
	return absf(x) < PED_ZONE_HALF_X and absf(z) < PED_ZONE_HALF_Z

# 道路宽度：±100 主干道 14m（双向 4 车道），其余 11m（双向 2 车道）。
# 旧实现把 14m 给了 x=0/z=0（车不走的那两条），车流实际走的 ±100/±200 只有 9m，
# 外侧车道中心 5.0m 已经压到路肩外的草地上。
static func road_width(line: float) -> float:
	return ROAD_WIDTH_MAIN if absf(line) <= 100.01 else ROAD_WIDTH_MINOR

static func is_traffic_road(line: float) -> bool:
	for r in TRAFFIC_ROADS:
		if absf(r - line) < 0.01:
			return true
	return false

# ---------- 车道与标线 ----------
const LANE_WIDTH: float = 3.5
# 车道中心到道路中线的距离（按车道序号，从内到外）
const LANE_OFFSETS_MAIN: Array[float] = [1.75, 5.25]
const LANE_OFFSETS_MINOR: Array[float] = [1.75]
const MARK_Y: float = 0.078
const DASH_LEN: float = 2.0
const DASH_GAP: float = 4.0
const LINE_W: float = 0.15
const ZEBRA_LEN: float = 3.2
const ZEBRA_STRIPE: float = 0.45
const ZEBRA_GAP: float = 0.5
const ZEBRA_OFFSET: float = 1.2
const STOP_LINE_W: float = 0.4
const STOP_LINE_OFFSET: float = 5.4

static func lane_offsets(line: float) -> Array[float]:
	return LANE_OFFSETS_MAIN if road_width(line) > 12.0 else LANE_OFFSETS_MINOR


# 天际线四档（米）
const SKYLINE_LOW_MIN: float = 8.0
const SKYLINE_LOW_MAX: float = 12.0
const SKYLINE_MID_MIN: float = 24.0
const SKYLINE_MID_MAX: float = 48.0
const SKYLINE_HIGH_MIN: float = 60.0
const SKYLINE_HIGH_MAX: float = 100.0
const SKYLINE_LANDMARK_MIN: float = 140.0
const SKYLINE_LANDMARK_MAX: float = 180.0

# ---------- 19 分区 ----------
# kind: office/apartment/park/community/school/hospital/mall/amusement/workshop/villas/police/fire/stadium/
#       factory/logistics/farm/prison/station/parking/market/infill/gate
# tier: low/mid/high/landmark/green
# 与 web 版 districts.js CITY_ZONES 对齐：原始格坐标 ×3.125，内环 4×4 功能分区
# + 外环带状设施。旧 gx×78 网格使分区中心错位 28~72m，是「布局不对」的根因。
const ZONE_SCALE: float = 3.125
const BLOCK_CENTERS: Array[float] = [-220.0, -150.0, -50.0, 50.0, 150.0, 220.0]
const DISTRICTS: Array = [
	{"key":"office",      "x":150.0, "z":-150.0, "w":78.0,"d":78.0, "kind":"office",     "tier":"high"},
	{"key":"apartment",   "x":150.0, "z":-50.0,  "w":78.0,"d":78.0, "kind":"apartment",  "tier":"mid"},
	{"key":"hospital",    "x":50.0,  "z":-150.0, "w":78.0,"d":78.0, "kind":"hospital",   "tier":"mid"},
	{"key":"community_n", "x":-50.0, "z":-150.0, "w":78.0,"d":78.0, "kind":"community",  "tier":"low"},
	{"key":"school",      "x":-150.0,"z":-150.0, "w":78.0,"d":78.0, "kind":"school",     "tier":"low"},
	{"key":"workshop",    "x":-150.0,"z":-50.0,  "w":78.0,"d":78.0, "kind":"workshop",   "tier":"low"},
	{"key":"villas",      "x":-150.0,"z":50.0,   "w":78.0,"d":78.0, "kind":"villas",     "tier":"low"},
	{"key":"police",      "x":150.0, "z":50.0,   "w":78.0,"d":78.0, "kind":"police",     "tier":"low"},
	{"key":"fire",        "x":50.0,  "z":150.0,  "w":78.0,"d":78.0, "kind":"fire",       "tier":"low"},
	{"key":"mall",        "x":150.0, "z":150.0,  "w":78.0,"d":78.0, "kind":"mall",       "tier":"mid"},
	{"key":"stadium",     "x":-50.0, "z":150.0,  "w":78.0,"d":78.0, "kind":"stadium",    "tier":"mid"},
	{"key":"amusement",   "x":-150.0,"z":150.0,  "w":78.0,"d":78.0, "kind":"amusement",  "tier":"green"},
	{"key":"factory",     "x":219.0, "z":-150.0, "w":26.0,"d":78.0, "kind":"factory",    "tier":"low"},
	{"key":"logistics",   "x":219.0, "z":-219.0, "w":26.0,"d":26.0, "kind":"logistics",  "tier":"low"},
	{"key":"farm_e",      "x":219.0, "z":50.0,   "w":26.0,"d":78.0, "kind":"farm",       "tier":"green"},
	{"key":"farm_w",      "x":-219.0,"z":50.0,   "w":26.0,"d":78.0, "kind":"farm",       "tier":"green"},
	{"key":"prison",      "x":-219.0,"z":-219.0, "w":26.0,"d":26.0, "kind":"prison",     "tier":"low"},
	{"key":"station",     "x":-50.0, "z":-219.0, "w":78.0,"d":26.0, "kind":"station",    "tier":"mid"},
	{"key":"parking",     "x":-50.0, "z":219.0,  "w":78.0,"d":26.0, "kind":"parking",    "tier":"low"},
]

# 核心天际线锚点：地标与两栋高层，避开古镇中轴视线
const LANDMARKS: Array = [
	{"x": 75.0,"z": 50.0,"h": 165.0,"w": 16.0,"kind":"landmark"},
	{"x": 120.0,"z":-120.0,"h":  92.0,"w": 13.0,"kind":"tower"},
	{"x":-75.0,"z": 50.0,"h":  78.0,"w": 12.0,"kind":"tower"},
]

# ---------- 配色（古镇暖街 / 现代冷城） ----------
const COL_WALL: Color = Color(0.914, 0.882, 0.824, 1.0)
const COL_TILE: Color = Color(0.180, 0.227, 0.267, 1.0)
const COL_WOOD: Color = Color(0.420, 0.290, 0.196, 1.0)
const COL_RED: Color = Color(0.659, 0.227, 0.169, 1.0)
const COL_LANTERN: Color = Color(1.0, 0.706, 0.353, 1.0)
const COL_GLASS: Color = Color(0.318, 0.392, 0.475, 1.0)
const COL_GLASS_WARM: Color = Color(0.470, 0.443, 0.388, 1.0)
const COL_GROUND: Color = Color(0.110, 0.130, 0.150, 1.0)
const COL_ROAD: Color = Color(0.160, 0.170, 0.180, 1.0)
const COL_STONE: Color = Color(0.340, 0.310, 0.270, 1.0)
const COL_WATER: Color = Color(0.090, 0.180, 0.220, 1.0)
const COL_GREEN: Color = Color(0.180, 0.320, 0.200, 1.0)

# 店铺 8 业态
const SHOP_TYPES: Array = ["酒", "茶", "布", "药", "客栈", "米", "瓷", "书"]
# 8 业态主色（与 pedestrian.gd 的 SHOP_COLORS 同源，供贴图生成器用）
const SHOP_COLORS: Array[Color] = [
	Color(0.6196, 0.2471, 0.1961, 1.0), # 酒
	Color(0.2471, 0.4392, 0.3294, 1.0), # 茶
	Color(0.3216, 0.4196, 0.6157, 1.0), # 布
	Color(0.3216, 0.4549, 0.2627, 1.0), # 药
	Color(0.5765, 0.3608, 0.2078, 1.0), # 客栈
	Color(0.6392, 0.4824, 0.2078, 1.0), # 米
	Color(0.2235, 0.4549, 0.4824, 1.0), # 瓷
	Color(0.4118, 0.3176, 0.5137, 1.0), # 书
]
const SHOP_NAMES: Array = [
	"醉仙酒馆", "清风茶肆", "锦绣布庄", "回春药铺",
	"悦来客栈", "丰年米行", "青瓷雅集", "文渊书肆",
]
const SHOP_Z_POSITIONS: int = 26

# ---------- 招牌样式（每种样式一张贴图，8 业态各占一行，行间留 GUTTER 防 mipmap 串色） ----------
const SIGN_STYLE_COUNT: int = 6
const SIGN_CELL_W: float = 1024.0
const SIGN_CELL_H: float = 320.0
const SIGN_GUTTER: float = 32.0
const SIGN_ATLAS_W: float = 1024.0
const SIGN_ATLAS_H: float = 8.0 * (320.0 + 32.0)
# 幌旗（单字，竖长 0.70×1.50m）：4 列 × 2 行
const FLAG_CELL_W: float = 352.0
const FLAG_CELL_H: float = 752.0
const FLAG_GUTTER: float = 24.0
const FLAG_ATLAS_W: float = 4.0 * 352.0 + 3.0 * 24.0
const FLAG_ATLAS_H: float = 2.0 * (752.0 + 24.0)
# 竖招牌（竖排店名）：4 列 × 2 行
const VSIGN_CELL_W: float = 256.0
const VSIGN_CELL_H: float = 1024.0
const VSIGN_GUTTER: float = 24.0
const VSIGN_ATLAS_W: float = 4.0 * 256.0 + 3.0 * 24.0
const VSIGN_ATLAS_H: float = 2.0 * (1024.0 + 24.0)
# 促销横幅（接地气）：6 条一行一条
const PROMO_TEXTS: Array = [
	"开业大吉", "清仓大甩卖", "特价促销", "新品上市", "全场五折", "买一送一",
]
const PROMO_CELL_W: float = 1024.0
const PROMO_CELL_H: float = 176.0
const PROMO_GUTTER: float = 24.0
const PROMO_ATLAS_W: float = 1024.0
const PROMO_ATLAS_H: float = 6.0 * (176.0 + 24.0)
# 对联（4 副，8 条横排）
const COUPLET_PAIRS: Array = [
	["生意兴隆通四海", "财源茂盛达三江"],
	["和气生财长富贵", "顺意平安永吉祥"],
	["货真价实招天下客", "诚信经营引四方财"],
	["春风得意财源广", "和气致祥生意兴"],
]
const COUPLET_CELL_W: float = 144.0
const COUPLET_CELL_H: float = 1024.0
const COUPLET_GUTTER: float = 16.0
const COUPLET_ATLAS_W: float = 8.0 * 144.0 + 7.0 * 16.0
const COUPLET_ATLAS_H: float = 1024.0
# 店铺主体（GLB 古镇房屋）中心到街心的距离。旧值 10.1 让房屋前脸落在 x≈7.3，
# 与骑楼柱（6.9）之间只剩 0.4m，柜台/雨棚/招牌全部放不下。
const SHOP_X_OFFSET: float = 11.4
# 门头立柱线：门柱、门楣、招牌、雨棚都挂在这条线上，店铺前脸必须让到它后面
const SHOP_FRONT_X: float = 8.7
# 柜台中心线（门头与街面之间）
const SHOP_COUNTER_X: float = 7.72
# 店主站位（柜台后、门头内）与顾客站位（柜台前、骑楼柱外）
const SHOP_KEEPER_X: float = 8.36
const SHOP_CUSTOMER_X: float = 6.15
# 步行街铺装半宽：必须盖到店铺后墙，否则店铺坐在草地上
const STREET_PAVING_HALF: float = 14.4

# ---------- 时辰 ----------
# 物理口径（真实建筑在不同光照下的表现）：
#   1) 太阳能量随高度角变化：正午最高、晨昏低、夜仅月光；
#   2) 环境光随日照衰减：昼亮夜暗（旧版夜 ambient 0.85 > 昼 0.66 是反物理的，导致夜地面发白）；
#   3) 色温：晨昏暖但收敛饱和（旧版夕 1.0/0.68/0.42 过橙，叠紫红天空染出紫红地面）；
#   4) 雾：正午能见度最高、雾最淡（旧版正午雾色 0.66/0.72/0.78 把街景洗成灰白）；
#   5) night=夜色浓度（0=昼 1=深夜），只驱动路灯/灯笼，不再让傍晚提前亮灯。
# fog_density 为时辰雾密度，正午最低。
const TIME_PRESETS: Dictionary = {
	"morning": {
		"sky": Color(0.44, 0.56, 0.72, 1.0), "ambient": 0.55, "sun": 0.78,
		"sun_color": Color(1.0, 0.91, 0.80, 1.0), "fog": Color(0.55, 0.62, 0.70, 1.0),
		"exposure": 0.98, "night": 0.0, "fog_density": 0.008,
		"sun_rotation": Vector3(-30.0, -35.0, 0.0),
	},
	"noon": {
		# 正午：太阳最高、中性白、雾最淡。地面石板/粉墙保持本色，不再被亮灰雾洗白。
		"sky": Color(0.48, 0.64, 0.82, 1.0), "ambient": 0.62, "sun": 1.15,
		"sun_color": Color(1.0, 0.98, 0.94, 1.0), "fog": Color(0.56, 0.64, 0.72, 1.0),
		"exposure": 1.0, "night": 0.0, "fog_density": 0.004,
		"sun_rotation": Vector3(-68.0, -20.0, 0.0),
	},
	"afternoon": {
		# 傍晚：暖但收敛；night=0.12 表示天色将暗、路灯微亮，不再 0.35 大面积亮灯。
		"sky": Color(0.52, 0.47, 0.48, 1.0), "ambient": 0.50, "sun": 0.62,
		"sun_color": Color(1.0, 0.80, 0.60, 1.0), "fog": Color(0.56, 0.50, 0.48, 1.0),
		"exposure": 0.98, "night": 0.12, "fog_density": 0.010,
		"sun_rotation": Vector3(-20.0, 40.0, 0.0),
	},
	"night": {
		# 夜：环境光昼高夜低（0.32），月光仅 0.22；路灯是局部光池，不把整街照白。
		"sky": Color(0.035, 0.045, 0.075, 1.0), "ambient": 0.32, "sun": 0.22,
		"sun_color": Color(0.55, 0.65, 0.88, 1.0), "fog": Color(0.08, 0.10, 0.16, 1.0),
		"exposure": 1.10, "night": 1.0, "fog_density": 0.006,
		"sun_rotation": Vector3(-52.0, -35.0, 0.0),
	},
}

# ---------- 天空 ----------
# 程序化 sky shader 参数（lights.gd 的 SKY_SHADER）。
# 与 TIME_PRESETS 分离：时辰只管光照能量/色温/雾，天空单独管云与霞，互不污染。
# zenith/horizon/ground = 天顶/地平线/地平线下基色；cloud_light/dark = 云的受光/背光面；
# cloud_amount = 云量 0..1（越大越阴）；glow_amount = 地平线霞光；star_amount = 星点强度。
const SKY_PRESETS: Dictionary = {
	"morning": {
		# 朝霞：蓝紫天顶 + 橙粉地平线 + 粉橙云，霞光朝太阳
		"zenith": Color(0.30, 0.42, 0.68, 1.0), "horizon": Color(0.98, 0.60, 0.38, 1.0),
		"ground": Color(0.60, 0.50, 0.46, 1.0),
		"cloud_light": Color(1.0, 0.80, 0.64, 1.0), "cloud_dark": Color(0.70, 0.44, 0.44, 1.0),
		"glow": Color(1.0, 0.55, 0.30, 1.0), "glow_amount": 0.55,
		"cloud_amount": 0.68, "star_amount": 0.0,
	},
	"noon": {
		# 晴：蓝天 + 成片白云
		"zenith": Color(0.20, 0.46, 0.84, 1.0), "horizon": Color(0.60, 0.78, 0.94, 1.0),
		"ground": Color(0.56, 0.64, 0.70, 1.0),
		"cloud_light": Color(0.99, 0.99, 1.0, 1.0), "cloud_dark": Color(0.70, 0.77, 0.86, 1.0),
		"glow": Color(1.0, 0.93, 0.78, 1.0), "glow_amount": 0.10,
		"cloud_amount": 0.60, "star_amount": 0.0,
	},
	"afternoon": {
		# 晚霞：收敛紫红，天顶深蓝灰 + 橙金地平线 + 暖灰燃烧云；
		# 避免旧版大面积极艳粉紫（用户反馈过「早晚颜色过于艳丽」）。
		"zenith": Color(0.20, 0.24, 0.38, 1.0), "horizon": Color(0.92, 0.48, 0.30, 1.0),
		"ground": Color(0.48, 0.42, 0.40, 1.0),
		"cloud_light": Color(0.96, 0.70, 0.50, 1.0), "cloud_dark": Color(0.48, 0.34, 0.34, 1.0),
		"glow": Color(1.0, 0.48, 0.26, 1.0), "glow_amount": 0.48,
		"cloud_amount": 0.70, "star_amount": 0.0,
	},
	"night": {
		# 星空：深蓝黑夜空 + 稀疏薄云 + 星点（另有 Stars MultiMesh 亮星）
		"zenith": Color(0.012, 0.022, 0.068, 1.0), "horizon": Color(0.045, 0.080, 0.16, 1.0),
		"ground": Color(0.025, 0.035, 0.06, 1.0),
		"cloud_light": Color(0.13, 0.16, 0.23, 1.0), "cloud_dark": Color(0.05, 0.06, 0.10, 1.0),
		"glow": Color(0.28, 0.36, 0.58, 1.0), "glow_amount": 0.08,
		"cloud_amount": 0.14, "star_amount": 1.0,
	},
	"rain": {
		# 乌云密布：低明度灰云铺满全天，无霞光
		"zenith": Color(0.19, 0.21, 0.24, 1.0), "horizon": Color(0.32, 0.34, 0.37, 1.0),
		"ground": Color(0.30, 0.31, 0.33, 1.0),
		"cloud_light": Color(0.26, 0.28, 0.31, 1.0), "cloud_dark": Color(0.11, 0.12, 0.14, 1.0),
		"glow": Color(0.28, 0.30, 0.32, 1.0), "glow_amount": 0.0,
		"cloud_amount": 1.0, "star_amount": 0.0,
	},
}

# ---------- 天气 ----------
const WEATHER_SUN_SCALE: float = 0.32
const WEATHER_AMBIENT_SCALE: float = 0.52
const WEATHER_EXPOSURE_SCALE: float = 0.82
const WEATHER_FOG_NEAR_SCALE: float = 0.45
const WEATHER_FOG_FAR_SCALE: float = 0.55

# ---------- 车流 ----------
const VEHICLE_COUNT: int = 128
const VEHICLE_TYPES: Array = [
	{"kind":"sedan",   "weight":30, "size":Vector3(1.9,1.45,4.2)},
	{"kind":"hatch",   "weight":18, "size":Vector3(1.8,1.50,3.6)},
	{"kind":"suv",     "weight":10, "size":Vector3(2.1,1.75,4.6)},
	{"kind":"van",     "weight":10, "size":Vector3(2.1,2.05,5.2)},
	{"kind":"bus",     "weight": 6, "size":Vector3(2.5,3.0,9.0)},
	{"kind":"truck",   "weight":12, "size":Vector3(2.5,2.9,7.5)},
	{"kind":"taxi",    "weight": 4, "size":Vector3(1.9,1.45,4.2)},
	{"kind":"police",  "weight": 4, "size":Vector3(2.1,1.75,4.6)},
]
# 车身漆色（14 种真实车漆）；出租车/警车/公交另有专属涂装
const VEHICLE_PAINTS: Array = [
	Color(0.92, 0.92, 0.90, 1.0),  # 珍珠白
	Color(0.74, 0.76, 0.78, 1.0),  # 银灰
	Color(0.15, 0.16, 0.18, 1.0),  # 曜石黑
	Color(0.40, 0.42, 0.45, 1.0),  # 石墨灰
	Color(0.62, 0.12, 0.11, 1.0),  # 烈焰红
	Color(0.12, 0.25, 0.52, 1.0),  # 宝石蓝
	Color(0.08, 0.15, 0.33, 1.0),  # 午夜蓝
	Color(0.15, 0.35, 0.27, 1.0),  # 松石绿
	Color(0.78, 0.68, 0.50, 1.0),  # 香槟金
	Color(0.35, 0.21, 0.14, 1.0),  # 咖啡棕
	Color(0.85, 0.41, 0.11, 1.0),  # 落日橙
	Color(0.29, 0.41, 0.55, 1.0),  # 雾霾蓝
	Color(0.54, 0.57, 0.49, 1.0),  # 橄榄灰
	Color(0.69, 0.71, 0.77, 1.0),  # 冰川银
]
const VEHICLE_PAINT_TAXI: Color = Color(0.95, 0.74, 0.10, 1.0)
const VEHICLE_PAINT_POLICE: Color = Color(0.94, 0.95, 0.97, 1.0)
const VEHICLE_PAINT_BUS: Array = [
	Color(0.16, 0.42, 0.66, 1.0), Color(0.72, 0.20, 0.16, 1.0),
	Color(0.20, 0.52, 0.36, 1.0), Color(0.88, 0.62, 0.16, 1.0),
]
const VEHICLE_PAINT_CARGO: Array = [
	Color(0.90, 0.90, 0.88, 1.0), Color(0.24, 0.36, 0.52, 1.0),
	Color(0.66, 0.24, 0.18, 1.0), Color(0.30, 0.32, 0.34, 1.0),
	Color(0.84, 0.70, 0.24, 1.0),
]
const TRAFFIC_LIGHT_CYCLE: float = 16.0
const TRAFFIC_TURN_PROB: float = 0.42
const TRAFFIC_SPEED: float = 8.0
const TRAFFIC_NIGHT_RATIO: float = 0.55

# 信号相位：16s 周期两轴各 5.8s 绿 + 1.2s 黄 + 1.0s 全红清空窗（黄/全红共 2.2s 供框内车辆驶离）；z 轴先绿。
const SIGNAL_GREEN: float = 5.8
const SIGNAL_YELLOW: float = 1.2

# 返回 0=绿 1=黄 2=红
static func signal_state(axis: String, t: float) -> int:
	var phase: float = fposmod(t, TRAFFIC_LIGHT_CYCLE)
	var half: float = TRAFFIC_LIGHT_CYCLE * 0.5
	var local: float = phase if axis == "z" else fposmod(phase - half, TRAFFIC_LIGHT_CYCLE)
	if local < SIGNAL_GREEN:
		return 0
	if local < SIGNAL_GREEN + SIGNAL_YELLOW:
		return 1
	return 2


# ---------- NPC ----------
const NPC_VILLAGER_COUNT: int = 26
const NPC_KEEPER_COUNT: int = 16
const NPC_TRAVELER_FROM: int = 20
const NPC_FLOW_POOL: int = 22
const NPC_FLOW_INITIAL: int = 18
const NPC_ANIMAL_COUNT: int = 8
const NPC_SMALL_COUNT: int = 4
const NPC_BIRD_COUNT: int = 4
const NPC_SPEED: float = 1.42
const NPC_NIGHT_SPEED_SCALE: float = 0.6

# ---------- 小地图 ----------
const MAP_LANDMARKS: Array = [
	{"id":"street", "name":"商业街", "short":"街", "pos":Vector2(0.0, -55.0), "spawn":Vector3(0.0, 1.0, -70.0), "look":Vector3(0.0, 3.0, -52.0), "color":Color(1.0, 0.72, 0.30, 1.0), "desc": "古镇风情步行街主街，两侧是 8 种老字号的骑楼店铺、幌子与灯笼串，傍晚和入夜后最有味道。"},
	{"id":"school", "name":"动漫学校", "short":"校", "pos":Vector2(-150.0, -150.0), "spawn":Vector3(-150.0, 1.0, -115.0), "look":Vector3(-150.0, 5.0, -150.0), "color":Color(0.96, 0.82, 0.36, 1.0), "desc": "镇东文教片区里的学校街区，红砖与坡顶建筑围合，放学时段常有行人经过。"},
	{"id":"hospital", "name":"动漫医院", "short":"医", "pos":Vector2(50.0, -150.0), "spawn":Vector3(50.0, 1.0, -115.0), "look":Vector3(50.0, 10.0, -150.0), "color":Color(1.0, 0.40, 0.42, 1.0), "desc": "带红十字标识的综合医院大楼，周边是规整的城市干道与绿化。"},
	{"id":"mall", "name":"动漫商场", "short":"商", "pos":Vector2(150.0, 150.0), "spawn":Vector3(150.0, 1.0, 190.0), "look":Vector3(150.0, 8.0, 150.0), "color":Color(0.36, 0.78, 1.0, 1.0), "desc": "南部商业片区的购物中心建筑，玻璃幕墙立面，靠近城市道路交叉口。"},
	{"id":"amusement", "name":"梦幻游乐场", "short":"玩", "pos":Vector2(-150.0, 150.0), "spawn":Vector3(-150.0, 1.0, 188.0), "look":Vector3(-150.0, 10.0, 150.0), "color":Color(0.52, 0.94, 0.68, 1.0), "desc": "旋转摩天轮与环园过山车所在的主题游乐区：16 个吊舱绕轴公转且始终保持水平悬挂；五节编组过山车满载乘客沿红色轨道运行，上坡减速下坡加速；夜里霓虹全开。"},
	{"id":"concert", "name":"夏日演唱会", "short":"演", "pos":Vector2(-50.0, 150.0), "spawn":Vector3(-50.0, 1.0, 184.0), "look":Vector3(-50.0, 5.0, 147.0), "color":Color(0.94, 0.52, 0.90, 1.0), "desc": "夏季露天演唱会场地，舞台灯光与看台座位齐全，适合傍晚散步来看。"},
	{"id":"pond", "name":"湖畔", "short":"水", "pos":Vector2(-16.0, 16.0), "spawn":Vector3(-2.0, 1.0, 36.0), "look":Vector3(-16.0, 1.0, 16.0), "color":Color(0.30, 0.72, 0.96, 1.0), "desc": "步行街旁的荷塘小景：六角亭、乌篷船与锦鲤池，靠近池边可以撒食喂锦鲤。"},
	{"id":"basketball", "name":"街角篮球场", "short":"球", "pos":Vector2(-30.0, 80.0), "spawn":Vector3(-25.5, 1.0, 85.5), "look":Vector3(-30.0, 2.6, 73.5), "color":Color(1.0, 0.56, 0.18, 1.0), "desc": "主街西侧社区空地改建的街角篮球场：标准 3.05m 篮筐与 6.75m 三分线，支持 2K/街头篮球式力度甜区投篮、六点自由练习与 60 秒 25 球三分大赛（每架末球彩球双倍分）。走近球场按 E 上场，或点小地图「球」徽章直达。"},
]

# ---------- 固定机位 ----------
# Godot 相机朝向：position -> target；参数对齐 town.config.json viewpoints
const VIEWPOINTS: Dictionary = {
	"street":  {"position":Vector3(0.0,6.2,-88.0),  "target":Vector3(0.0,1.6,-52.0)},
	"water":   {"position":Vector3(-7.6,9.6,33.5),  "target":Vector3(-16.0,0.6,14.0)},
	"skyline": {"position":Vector3(-6.0,68.0,232.0), "target":Vector3(8.0,28.0,-20.0)},
}

# ---------- 第一人称与交互 ----------
# 步行街南段入口内侧（x=0 石板廊道，z=158 位于 175m 街长内），面朝灯笼主街
const PLAYER_SPAWN: Vector3 = Vector3(3.6, 1.0, 160.0)
const PLAYER_LOOK: Vector3 = Vector3(-1.0, 2.4, 85.0)
const INTERACT_RANGE: float = 3.8
const SIT_EYE_CAM_Y: float = 0.21

# ---------- 阴影与画质 ----------
const SHADOW_MAX_DISTANCE: float = 105.0

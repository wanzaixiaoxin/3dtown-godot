# ref: GF10 | 生成招牌 / 幌旗 / 竖招牌 / 促销横幅 / 对联贴图（一次性落盘，运行时直接 load）
# 用法: Godot --path . res://tools/gen_sign_atlas.tscn
# 运行时用 SubViewport 渲染贴图有两个坑：ViewportTexture 在 3D 材质里上下翻转、
# 且导出包不保证视口按预期初始化。落盘成 PNG 最稳。
# 每张图集按「格 + GUTTER」排版：GUTTER 防止 mipmap 降采样时相邻格串色。
extends Node

const SERIF: Array = [
	"Songti SC", "STSong", "Noto Serif CJK SC", "Source Han Serif SC", "SimSun",
	"PingFang SC", "Hiragino Sans GB", "Microsoft YaHei",
]
const HEI: Array = [
	"PingFang SC", "Hiragino Sans GB", "Heiti SC", "STHeiti",
	"Noto Sans CJK SC", "Source Han Sans SC", "Microsoft YaHei", "SimHei",
]
const KAI: Array = [
	"Kaiti SC", "STKaiti", "KaiTi", "BiauKai", "Songti SC", "PingFang SC",
]

# 6 种招牌样式：底色 / 描边色 / 字色 / 字体族 / 字号 / 描边粗细 / 是否加印章
const STYLES: Array = [
	{ # 0 黑底金字（老字号匾额）
		"bg": Color(0.118, 0.086, 0.063), "edge": Color(0.851, 0.643, 0.255),
		"text": Color(0.949, 0.875, 0.706), "font": SERIF, "size": 168,
		"outline": 10, "ol": Color(0.05, 0.03, 0.02), "seal": true,
	},
	{ # 1 朱红底金字（喜庆）
		"bg": Color(0.545, 0.106, 0.086), "edge": Color(0.902, 0.741, 0.345),
		"text": Color(0.980, 0.878, 0.518), "font": SERIF, "size": 168,
		"outline": 8, "ol": Color(0.25, 0.03, 0.02), "seal": false,
	},
	{ # 2 原木底墨字（素雅）
		"bg": Color(0.741, 0.612, 0.435), "edge": Color(0.290, 0.196, 0.125),
		"text": Color(0.118, 0.090, 0.071), "font": KAI, "size": 176,
		"outline": 0, "ol": Color(0.0, 0.0, 0.0), "seal": true,
	},
	{ # 3 靛蓝底白字（药铺 / 布庄常用）
		"bg": Color(0.106, 0.196, 0.357), "edge": Color(0.863, 0.843, 0.780),
		"text": Color(0.953, 0.945, 0.910), "font": SERIF, "size": 168,
		"outline": 6, "ol": Color(0.03, 0.06, 0.12), "seal": false,
	},
	{ # 4 墨绿底金字（茶肆 / 瓷行）
		"bg": Color(0.086, 0.235, 0.176), "edge": Color(0.800, 0.647, 0.290),
		"text": Color(0.925, 0.855, 0.620), "font": SERIF, "size": 168,
		"outline": 8, "ol": Color(0.02, 0.08, 0.05), "seal": true,
	},
	{ # 5 白底黑字（现代感，黑体）
		"bg": Color(0.925, 0.906, 0.855), "edge": Color(0.180, 0.140, 0.110),
		"text": Color(0.090, 0.075, 0.070), "font": HEI, "size": 160,
		"outline": 0, "ol": Color(0.0, 0.0, 0.0), "seal": false,
	},
]


func _ready() -> void:
	GameState.persist_enabled = false
	DirAccess.make_dir_recursive_absolute("res://assets/textures")
	# 每种样式一张招牌图集（8 业态各一行）
	for st in range(Config.SIGN_STYLE_COUNT):
		var img: Image = await _render_sign_style(st)
		img.save_png("res://assets/textures/shop_sign_%d.png" % st)
		print("ATLAS sign style ", st, " ", img.get_size())
	var flag: Image = await _render_grid(
		Config.FLAG_ATLAS_W, Config.FLAG_ATLAS_H, 4, 2,
		Config.FLAG_CELL_W, Config.FLAG_CELL_H, Config.FLAG_GUTTER, _fill_flag)
	flag.save_png("res://assets/textures/shop_flag.png")
	print("ATLAS flag ", flag.get_size())
	var vs: Image = await _render_grid(
		Config.VSIGN_ATLAS_W, Config.VSIGN_ATLAS_H, 4, 2,
		Config.VSIGN_CELL_W, Config.VSIGN_CELL_H, Config.VSIGN_GUTTER, _fill_vsign)
	vs.save_png("res://assets/textures/shop_vsign.png")
	print("ATLAS vsign ", vs.get_size())
	var pr: Image = await _render_grid(
		Config.PROMO_ATLAS_W, Config.PROMO_ATLAS_H, 1, Config.PROMO_TEXTS.size(),
		Config.PROMO_CELL_W, Config.PROMO_CELL_H, Config.PROMO_GUTTER, _fill_promo)
	pr.save_png("res://assets/textures/shop_promo.png")
	print("ATLAS promo ", pr.get_size())
	var cp: Image = await _render_grid(
		Config.COUPLET_ATLAS_W, Config.COUPLET_ATLAS_H, 8, 1,
		Config.COUPLET_CELL_W, Config.COUPLET_CELL_H, Config.COUPLET_GUTTER, _fill_couplet)
	cp.save_png("res://assets/textures/shop_couplet.png")
	print("ATLAS couplet ", cp.get_size())
	get_tree().quit(0)


# 招牌样式：8 行（业态），每行整幅
func _render_sign_style(style: int) -> Image:
	var st: Dictionary = STYLES[style]
	return await _render_grid(
		Config.SIGN_ATLAS_W, Config.SIGN_ATLAS_H, 1, Config.SHOP_TYPES.size(),
		Config.SIGN_CELL_W, Config.SIGN_CELL_H, Config.SIGN_GUTTER,
		func(vp: SubViewport, origin: Vector2, cell: Vector2, idx: int) -> void:
			_plate(vp, origin, cell, st["bg"], st["edge"], 18.0)
			var lbl: Label = _label(str(Config.SHOP_NAMES[idx]), st["font"],
				int(st["size"]), st["text"], int(st["outline"]), st["ol"])
			lbl.position = origin
			lbl.size = cell
			vp.add_child(lbl)
			if bool(st["seal"]):
				# 右下角朱红印章（老字号的落款）
				var seal: ColorRect = ColorRect.new()
				seal.color = Color(0.686, 0.145, 0.118, 1.0)
				seal.position = origin + Vector2(cell.x - 112.0, cell.y - 96.0)
				seal.size = Vector2(64.0, 60.0)
				vp.add_child(seal)
	)


func _fill_flag(vp: SubViewport, origin: Vector2, cell: Vector2, idx: int) -> void:
	var accent: Color = Config.SHOP_COLORS[idx]
	_plate(vp, origin, cell, accent.darkened(0.25), Color(0.902, 0.741, 0.345), 14.0)
	var lbl: Label = _label(str(Config.SHOP_TYPES[idx]), SERIF, 240,
		Color(0.976, 0.918, 0.780), 10, Color(0.10, 0.05, 0.03))
	lbl.position = origin
	lbl.size = cell
	vp.add_child(lbl)


func _fill_vsign(vp: SubViewport, origin: Vector2, cell: Vector2, idx: int) -> void:
	var st: Dictionary = STYLES[idx % STYLES.size()]
	_plate(vp, origin, cell, st["bg"], st["edge"], 12.0)
	# 竖排：逐字堆叠
	var name: String = str(Config.SHOP_NAMES[idx])
	var n: int = name.length()
	var step: float = (cell.y - 60.0) / float(maxi(n, 1))
	for k in range(n):
		var lbl: Label = _label(name.substr(k, 1), st["font"],
			int(minf(float(st["size"]) * 1.05, step * 0.92)), st["text"],
			int(st["outline"]), st["ol"])
		lbl.position = origin + Vector2(0.0, 30.0 + step * float(k))
		lbl.size = Vector2(cell.x, step)
		vp.add_child(lbl)


func _fill_promo(vp: SubViewport, origin: Vector2, cell: Vector2, idx: int) -> void:
	# 红底黄字促销横幅（接地气）
	_plate(vp, origin, cell, Color(0.780, 0.110, 0.090), Color(0.980, 0.820, 0.250), 10.0)
	var lbl: Label = _label(str(Config.PROMO_TEXTS[idx]), HEI, 112,
		Color(1.0, 0.918, 0.290), 6, Color(0.30, 0.02, 0.02))
	lbl.position = origin
	lbl.size = cell
	vp.add_child(lbl)


func _fill_couplet(vp: SubViewport, origin: Vector2, cell: Vector2, idx: int) -> void:
	_plate(vp, origin, cell, Color(0.741, 0.118, 0.098), Color(0.949, 0.820, 0.420), 8.0)
	var pair: Array = Config.COUPLET_PAIRS[int(idx / 2)]
	var line: String = str(pair[idx % 2])
	var n: int = line.length()
	var step: float = (cell.y - 40.0) / float(maxi(n, 1))
	for k in range(n):
		var lbl: Label = _label(line.substr(k, 1), KAI, int(minf(104.0, step * 0.94)),
			Color(0.090, 0.060, 0.045), 0, Color(0.0, 0.0, 0.0))
		lbl.position = origin + Vector2(0.0, 20.0 + step * float(k))
		lbl.size = Vector2(cell.x, step)
		vp.add_child(lbl)


# 通用网格图集渲染：cols × rows 格，格间留 gutter
func _render_grid(w: float, h: float, cols: int, rows: int,
		cell_w: float, cell_h: float, gutter: float,
		fill: Callable) -> Image:
	var vp: SubViewport = SubViewport.new()
	vp.size = Vector2i(int(w), int(h))
	vp.disable_3d = true
	vp.transparent_bg = false
	vp.msaa_2d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(vp)
	var bg: ColorRect = ColorRect.new()
	bg.color = Color(0.09, 0.06, 0.04, 1.0)
	bg.size = Vector2(w, h)
	vp.add_child(bg)
	for r in range(rows):
		for c in range(cols):
			var origin: Vector2 = Vector2(
				float(c) * (cell_w + gutter), float(r) * (cell_h + gutter))
			fill.call(vp, origin, Vector2(cell_w, cell_h), r * cols + c)
	for i in range(6):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img: Image = vp.get_texture().get_image()
	vp.queue_free()
	return img


func _plate(vp: SubViewport, origin: Vector2, cell: Vector2,
		bg: Color, edge: Color, bw: float) -> void:
	var base: ColorRect = ColorRect.new()
	base.color = bg
	base.position = origin
	base.size = cell
	vp.add_child(base)
	for e in range(4):
		var bar: ColorRect = ColorRect.new()
		bar.color = edge
		match e:
			0:
				bar.position = origin
				bar.size = Vector2(cell.x, bw)
			1:
				bar.position = origin + Vector2(0.0, cell.y - bw)
				bar.size = Vector2(cell.x, bw)
			2:
				bar.position = origin
				bar.size = Vector2(bw, cell.y)
			_:
				bar.position = origin + Vector2(cell.x - bw, 0.0)
				bar.size = Vector2(bw, cell.y)
		vp.add_child(bar)


func _label(text: String, fonts: Array, size: int, color: Color,
		outline: int, outline_color: Color) -> Label:
	var font: SystemFont = SystemFont.new()
	font.font_names = PackedStringArray(fonts)
	font.font_weight = 700
	var lbl: Label = Label.new()
	lbl.text = text
	lbl.add_theme_font_override("font", font)
	lbl.add_theme_font_size_override("font_size", size)
	lbl.add_theme_color_override("font_color", color)
	if outline > 0:
		lbl.add_theme_color_override("font_outline_color", outline_color)
		lbl.add_theme_constant_override("outline_size", outline)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.clip_text = true
	return lbl

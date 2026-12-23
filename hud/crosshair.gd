# ref: GF10 | 第一人称屏幕准星（只在鼠标捕获且无弹窗时显示）
extends Control


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var c: Vector2 = size * 0.5
	draw_arc(c, 8.0, 0.0, TAU, 32, Color(0.05, 0.05, 0.05, 0.85), 3.2, true)
	draw_arc(c, 8.0, 0.0, TAU, 32, Color(1.0, 0.95, 0.82, 0.95), 1.5, true)
	draw_circle(c, 2.8, Color(0.05, 0.05, 0.05, 0.9))
	draw_circle(c, 1.6, Color(1.0, 0.88, 0.55, 1.0))

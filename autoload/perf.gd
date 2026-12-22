# ref: PF6 | 原型工程冻结快照 GODOT_MAC_GDD.md 7.1
# 引擎: Godot 4.7.2-stable
extends Node

const SAMPLE_COUNT: int = 90

var _frame_ms: PackedFloat32Array = PackedFloat32Array()
var _cursor: int = 0

func _ready() -> void:
	_frame_ms.resize(SAMPLE_COUNT)
	_frame_ms.fill(0.0)

func sample(delta_seconds: float) -> void:
	_frame_ms[_cursor] = delta_seconds * 1000.0
	_cursor = (_cursor + 1) % SAMPLE_COUNT

func average_ms() -> float:
	var sum: float = 0.0
	var count: int = 0
	for value in _frame_ms:
		if value > 0.0:
			sum += value
			count += 1
	if count == 0:
		return 0.0
	return sum / float(count)

func draw_calls() -> int:
	return int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))

func primitives() -> int:
	return int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))

func fps() -> float:
	return float(Performance.get_monitor(Performance.TIME_FPS))

func snapshot() -> Dictionary:
	return {
		"fps": fps(),
		"frame_ms": average_ms(),
		"draw_calls": draw_calls(),
		"primitives": primitives(),
		"pixel_scale": Config.pixel_scale,
	}

# ref: PF1-PF8 | 冻结编号合法性自检（Godot 4.7.2-stable）
# 用法: Godot --headless --path <project> --script res://tools/check_freeze.gd
extends SceneTree

func _init() -> void:
	var files: Array[String] = _collect("res://")
	var total: int = 0
	var marked: int = 0
	var unmarked: Array[String] = []
	var invalid: Array[String] = []

	for path in files:
		if not path.ends_with(".gd"):
			continue
		total += 1
		var file: FileAccess = FileAccess.open(path, FileAccess.READ)
		if file == null:
			unmarked.append(path + " (unreadable)")
			continue
		var head: String = ""
		for _i in range(6):
			head += file.get_line() + "\n"
		file.close()

		if head.contains("# ref: PF") or head.contains("# ref: GF"):
			marked += 1
			continue
		else:
			unmarked.append(path)

	print("=== freeze traceability ===")
	print("gd files: %d | marked: %d | unmarked: %d" % [total, marked, unmarked.size()])
	for path in unmarked:
		print("  UNMARKED  ", path)
	for path in invalid:
		print("  INVALID   ", path)
	print("coverage: %.0f%%" % (100.0 * float(marked) / float(maxi(total, 1))))
	quit(1 if unmarked.size() > 0 or invalid.size() > 0 else 0)

func _collect(dir_path: String) -> Array[String]:
	var result: Array[String] = []
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return result
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while entry != "":
		if not entry.begins_with("."):
			var full: String = dir_path.path_join(entry)
			if dir.current_is_dir():
				result.append_array(_collect(full))
			elif entry.ends_with(".gd"):
				result.append(full)
		entry = dir.get_next()
	dir.list_dir_end()
	return result

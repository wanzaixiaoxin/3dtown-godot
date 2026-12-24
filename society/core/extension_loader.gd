# ref: GF10 | 插件扩展加载器：支持目录增量投放 + 显式清单兜底（兼容编辑器源码与导出 PCK 的 .remap/.gdc）
# 多 Agent 并行新增内容文件时无需修改共享清单文件：只需放入约定目录并实现约定接口，加载器自动合并去重。
extends RefCounted


static func collect_script_paths(dir_path: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var seen: Dictionary = {}
	var entries: Array = []
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir != null:
		dir.list_dir_begin()
		var name_s: String = dir.get_next()
		while name_s != "":
			if not dir.current_is_dir() and not name_s.begins_with("."):
				var clean: String = name_s
				if clean.ends_with(".remap"):
					clean = clean.trim_suffix(".remap")
				if clean.ends_with(".gdc"):
					clean = clean.trim_suffix(".gdc") + ".gd"
				if clean.ends_with(".gd") and clean != "index.gd":
					entries.append(clean)
			name_s = dir.get_next()
		dir.list_dir_end()
	entries.sort()
	for e in entries:
		var full: String = dir_path.path_join(str(e))
		if not seen.has(full):
			seen[full] = true
			out.append(full)
	return out


static func load_instances_from_dirs(dir_paths: Array, explicit_paths: Array) -> Array:
	var paths: Array = []
	var seen: Dictionary = {}
	for p in explicit_paths:
		var ps: String = str(p)
		if ps.ends_with(".gd") and not seen.has(ps) and ResourceLoader.exists(ps):
			seen[ps] = true
			paths.append(ps)
	for dp in dir_paths:
		for found_p in collect_script_paths(str(dp)):
			if not seen.has(found_p) and ResourceLoader.exists(found_p):
				seen[found_p] = true
				paths.append(found_p)
	var out: Array = []
	for p2 in paths:
		var sc: Script = load(str(p2)) as Script
		if sc == null:
			push_warning("Society extension script failed to load: " + str(p2))
			continue
		var inst: Object = sc.new()
		if inst != null:
			out.append(inst)
	return out

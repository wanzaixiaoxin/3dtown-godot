# ref: GF6, GF10 | 传记文件库（只读大模型离线产出的正式传记文件、人格画像卡与运行时附篇；代码绝不生成传记正文）
# 支持双路径读取：打包 PCK 内文件 + 外部磁盘热写文件（运行期追加的心路附篇写入外部目录并立即热读）。
extends RefCounted

const BioEngine = preload("res://society/biography/bio_engine.gd")

const BIBLES_PATH: String = "res://biographies/rules/character_bibles.json"
const BOOKS_DIR: String = "res://biographies/books"
const PERSONALITY_DIR: String = "res://biographies/personality"

static var _cache: Dictionary = {}
static var _p_cache: Dictionary = {}
static var _bibles_loaded: bool = false
static var _bibles_by_key: Dictionary = {}


static func abs_external(res_path: String) -> String:
	return ProjectSettings.globalize_path(res_path)


static func _file_exists_dual(res_path: String) -> bool:
	if FileAccess.file_exists(res_path):
		return true
	var ext_p: String = abs_external(res_path)
	return ext_p != res_path and FileAccess.file_exists(ext_p)


static func read_text_any(res_path: String) -> String:
	var ext_p: String = abs_external(res_path)
	# 外部文件优先（运行期追加的附篇/更新的 meta 在打包版里也能热读）；项目模式下两者同路径
	if FileAccess.file_exists(ext_p):
		var f1 := FileAccess.open(ext_p, FileAccess.READ)
		if f1 != null:
			var s1: String = f1.get_as_text()
			f1.close()
			if s1.strip_edges() != "" or not FileAccess.file_exists(res_path):
				return s1
	if FileAccess.file_exists(res_path):
		return FileAccess.get_file_as_string(res_path)
	return ""


static func read_json_any(res_path: String) -> Dictionary:
	var t: String = read_text_any(res_path)
	if t == "":
		return {}
	var d: Variant = JSON.parse_string(t)
	return d as Dictionary if d is Dictionary else {}


static func _ensure_bibles() -> void:
	if _bibles_loaded:
		return
	_bibles_loaded = true
	_bibles_by_key.clear()
	var data: Dictionary = read_json_any(BIBLES_PATH)
	var raw_arr: Variant = data.get("characters", [])
	var arr: Array = (raw_arr as Array) if raw_arr is Array else []
	for it in arr:
		if it is Dictionary:
			_bibles_by_key[str((it as Dictionary).get("key", ""))] = it


static func bible_for_key(key: String) -> Dictionary:
	_ensure_bibles()
	return _bibles_by_key.get(key, {}) as Dictionary


# 人生转折点按年龄稳定升序排列，保证讲述时先后次序与书稿章节一致
static func _sorted_tps(raw_tps: Array) -> Array:
	var out: Array = []
	for i in range(raw_tps.size()):
		if raw_tps[i] is Dictionary:
			out.append({"age": int((raw_tps[i] as Dictionary).get("age", 18)), "event": str((raw_tps[i] as Dictionary).get("event", "")), "imprints": ((raw_tps[i] as Dictionary).get("imprints", []) as Array).duplicate() if (raw_tps[i] as Dictionary).get("imprints", []) is Array else [], "_ord": i})
	for i in range(1, out.size()):
		var cur: Dictionary = out[i]
		var j: int = i - 1
		while j >= 0 and (int((out[j] as Dictionary)["age"]) > int(cur["age"]) or (int((out[j] as Dictionary)["age"]) == int(cur["age"]) and int((out[j] as Dictionary)["_ord"]) > int(cur["_ord"]))):
			out[j + 1] = out[j]
			j -= 1
		out[j + 1] = cur
	for d_it in out:
		(d_it as Dictionary).erase("_ord")
	return out


# 将叙述片段中指代本人的「他」替换为对应性别代词（保护「其他」「他们」等词）
static func pronoun_text(text_s: String, pron: String) -> String:
	if pron != "她" or not text_s.contains("他"):
		return text_s
	var t: String = text_s.replace("其他", "\uE001").replace("他们", "\uE002")
	t = t.replace("他", "她")
	return t.replace("\uE001", "其他").replace("\uE002", "他们")


static func base_bio_for_key(key: String) -> Dictionary:
	var b: Dictionary = bible_for_key(key)
	if b.is_empty():
		return {}
	var s_tps: Array = _sorted_tps((b.get("turning_points", []) as Array))
	# 校准当前年龄：书稿按转折点年龄展开后续人生章节时，当前年龄须不早于任何已发生转折
	var canon_age: int = int(b.get("age", 32))
	for tp_it in s_tps:
		canon_age = maxi(canon_age, int((tp_it as Dictionary).get("age", canon_age)))
	canon_age = clampi(canon_age, 16, 95)
	return {
		"age": canon_age,
		"pronoun": str(b.get("pronoun", "他")),
		"origin": str(b.get("origin", "")),
		"upbringing": str(b.get("upbringing", "")),
		"belief": str(b.get("belief", "")),
		"fear": str(b.get("fear", "")),
		"habits_text": str(b.get("habits_text", "")),
		"speech_style": str(b.get("speech_style", "")),
		"tone_tag": str(b.get("tone_tag", "")),
		"turning_points": s_tps,
		"imprints": (b.get("imprints", []) as Array).duplicate(),
		"base_traits": (b.get("base_traits", {}) as Dictionary).duplicate(true),
		"base_behavior": (b.get("base_behavior", {}) as Dictionary).duplicate(true),
	}


static func _p_file(key: String) -> String:
	return "%s/%s.json" % [PERSONALITY_DIR, key.replace(":", "_")]


# 人格画像卡：由离线大模型从传记文件提取（锚点参考值、invariants 底线、三档定制口吻、核心心结）
static func personality_card(key: String) -> Dictionary:
	if _p_cache.has(key):
		return _p_cache[key] as Dictionary
	var data: Dictionary = read_json_any(_p_file(key))
	_p_cache[key] = data
	return data


static func reload_cache(key: String = "") -> void:
	if key == "":
		_cache.clear()
		_p_cache.clear()
	else:
		_cache.erase(key)
		_p_cache.erase(key)


static func _load_meta_entry(dir_path: String, cd: Dictionary, is_extra: bool) -> Dictionary:
	var fn: String = str(cd.get("file", ""))
	if fn == "":
		return {}
	var raw_md: String = read_text_any(dir_path + "/" + fn).strip_edges()
	if raw_md == "":
		return {}
	var body: String = raw_md
	var lines: PackedStringArray = raw_md.split("\n")
	if lines.size() > 0 and lines[0].strip_edges().begins_with("# "):
		lines.remove_at(0)
		body = "\n".join(lines).strip_edges()
	var cnt: int = BioEngine.nonspace_count(body)
	if cnt < 50:
		return {}
	return {
		"title": str(cd.get("title", "章节")),
		"text": body,
		"summary": str(cd.get("summary", "")),
		"chars": cnt,
		"no": int(cd.get("no", 1)),
		"is_epilogue": is_extra,
	}


static func get_book(key: String) -> Dictionary:
	if _cache.has(key):
		return _cache[key] as Dictionary
	_ensure_bibles()
	var parts: PackedStringArray = key.split(":", true, 1)
	var group: String = parts[0] if parts.size() > 0 else "ambient"
	var ident: String = parts[1] if parts.size() > 1 else key
	var b: Dictionary = bible_for_key(key)
	var min_chars: int = int(b.get("min_chars", 50000 if group == "ambient" else 200000))
	var display_name: String = str(b.get("name", ident))

	var folder: String = "%s_%s" % [group, ident]
	var dir_path: String = "%s/%s" % [BOOKS_DIR, folder]
	var meta: Dictionary = read_json_any(dir_path + "/meta.json")

	var chapters: Array = []
	var total_chars: int = 0
	var title_s: String = display_name + "传"
	var source: String = "pending"

	# 正传章节：唯一事实源是单一文档 biography.md（直接解析文档，手改文档刷新即生效）；
	# 字数底线与 complete 判定只看正传，绝不受 epilogues/ 附篇影响。
	var bio_doc_md: String = read_text_any(dir_path + "/biography.md").strip_edges()
	var meta_chs: Array = (meta.get("chapters", []) as Array) if meta.get("chapters", []) is Array else []
	if bio_doc_md != "":
		title_s = str(meta.get("book_title", title_s))
		var parsed: Array = BioEngine.parse_markdown_chapters(bio_doc_md)
		for i in range(parsed.size()):
			var pd: Dictionary = parsed[i] as Dictionary
			var p_title: String = str(pd.get("title", "第%d章" % (i + 1)))
			if p_title.begins_with("第") and p_title.contains("章"):
				var z_idx: int = p_title.find("章")
				if z_idx > 0 and z_idx < 8:
					p_title = p_title.substr(z_idx + 1).strip_edges().lstrip(" ·：:")
			var summ_s: String = ""
			if i < meta_chs.size() and meta_chs[i] is Dictionary:
				summ_s = str((meta_chs[i] as Dictionary).get("summary", ""))
			chapters.append({
				"title": p_title, "text": str(pd.get("text", "")), "summary": summ_s,
				"chars": int(pd.get("chars", 0)), "no": i + 1, "is_epilogue": false,
			})
			total_chars += int(pd.get("chars", 0))
		if not chapters.is_empty():
			source = "llm"
	elif meta_chs.size() > 0:
		title_s = str(meta.get("book_title", title_s))
		for c_it in meta_chs:
			if c_it is Dictionary:
				var ce: Dictionary = _load_meta_entry(dir_path, c_it as Dictionary, false)
				if not ce.is_empty():
					total_chars += int(ce["chars"])
					chapters.append(ce)
		if not chapters.is_empty():
			source = "llm"

	# 心路微记附篇（epilogue_chapters）：追加到阅读器目录末尾
	var extra_count: int = 0
	if meta.get("epilogue_chapters", []) is Array:
		for ex_it in (meta.get("epilogue_chapters", []) as Array):
			if ex_it is Dictionary:
				var xe: Dictionary = _load_meta_entry(dir_path, ex_it as Dictionary, true)
				if not xe.is_empty():
					chapters.append(xe)
					extra_count += 1

	if source != "llm":
		title_s = display_name + " 传记（离线写作排队中）"
		var status_txt: String = "这位人物的长篇传记正由大模型离线撰写，目前尚未有正式章节写入磁盘（目标正文 ≥ %d 字）。\n\n离线写作脚本按「整本大纲规划 → 逐章调用大模型创作 → 单章字数补足 → 全本字数验收」流程执行，每完成一章会自动写入 biographies/books/ 目录。在本界面点击「刷新文件」即可立即读取新写好的章节，无需重启游戏。" % min_chars
		chapters.push_front({
			"title": "离线传记创作状态", "text": status_txt, "summary": "",
			"chars": BioEngine.nonspace_count(status_txt), "no": 1, "is_epilogue": false,
		})
		total_chars = 0

	var complete: bool = bool(meta.get("complete", false)) and source == "llm" and total_chars >= min_chars and chapters.size() >= 3
	var preview_s: String = ""
	if source == "llm" and not chapters.is_empty():
		preview_s = str((chapters[0] as Dictionary)["text"]).substr(0, 480)

	var book: Dictionary = {
		"key": key, "title": title_s, "chapters": chapters,
		"preview": preview_s, "total_chars": total_chars, "epilogue_count": extra_count,
		"min_chars": min_chars, "complete": complete, "source": source, "name": display_name,
	}
	_cache[key] = book
	return book


# 原子写入一篇「心路微记」附篇到外部书籍目录（不写进正传 chapters，不进存档）
static func write_epilogue(key: String, raw_text: String, day: int) -> Dictionary:
	var clean: String = raw_text.strip_edges().replace("**", "")
	var lines: PackedStringArray = clean.split("\n")
	while lines.size() > 0 and (lines[0].strip_edges().begins_with("#") or lines[0].strip_edges().length() == 0):
		lines.remove_at(0)
	clean = "\n".join(lines).strip_edges()
	if BioEngine.nonspace_count(clean) < 300:
		return {"ok": false, "text": "大模型返回的正文太短，未写入附篇。"}

	var parts: PackedStringArray = key.split(":", true, 1)
	var folder: String = "%s_%s" % [parts[0], parts[1]]
	var dir_res: String = "%s/%s" % [BOOKS_DIR, folder]
	var dir_ext: String = abs_external(dir_res)
	DirAccess.make_dir_recursive_absolute(dir_ext)

	var meta_path_res: String = dir_res + "/meta.json"
	var meta: Dictionary = read_json_any(meta_path_res)
	if meta.is_empty():
		return {"ok": false, "text": "找不到这本书的 meta.json（该角色传记文件尚未初始化）。"}

	# 附篇单独存放在 epilogues/ 子目录，不写进正传 biography.md，也不混入 main chapters
	var ep_dir_ext: String = dir_ext + "/epilogues"
	DirAccess.make_dir_recursive_absolute(ep_dir_ext)
	var extras: Array = (meta.get("epilogue_chapters", []) as Array) if meta.get("epilogue_chapters", []) is Array else []
	var idx: int = extras.size() + 1
	var fn: String = "%03d_心路微记.md" % idx
	while FileAccess.file_exists(ep_dir_ext + "/" + fn):
		idx += 1
		fn = "%03d_心路微记.md" % idx

	var same_day_n: int = 1
	for ex_it in extras:
		if ex_it is Dictionary and str((ex_it as Dictionary).get("title", "")).contains("第%d日" % day):
			same_day_n += 1
	var title: String = "心路微记 · 第%d日%s" % [day, ("（%d）" % same_day_n if same_day_n > 1 else "")]

	var content: String = "# " + title + "\n\n" + clean + "\n"
	var f := FileAccess.open(ep_dir_ext + "/" + fn, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "text": "无法写入附篇文件。"}
	f.store_string(content)
	f.close()

	extras.append({
		"no": 900 + extras.size(),
		"title": title,
		"summary": clean.substr(0, 60),
		"file": "epilogues/" + fn,
		"chars": BioEngine.nonspace_count(clean),
	})
	meta["epilogue_chapters"] = extras
	meta["updated_at"] = Time.get_datetime_string_from_system(false, true)

	var meta_target: String = dir_ext + "/meta.json"
	var meta_tmp: String = meta_target + ".tmp"
	var mf := FileAccess.open(meta_tmp, FileAccess.WRITE)
	if mf == null:
		return {"ok": false, "text": "无法更新 meta.json。"}
	mf.store_string(JSON.stringify(meta, "  ", false))
	mf.close()
	if DirAccess.rename_absolute(meta_tmp, meta_target) != OK:
		DirAccess.remove_absolute(meta_target)
		DirAccess.rename_absolute(meta_tmp, meta_target)

	reload_cache(key)
	var book: Dictionary = get_book(key)
	return {
		"ok": true, "title": title, "file": ep_dir_ext + "/" + fn,
		"chapter_index": maxi(0, (book["chapters"] as Array).size() - 1),
		"epilogue_count": extras.size(),
	}


# 从画像卡的三档定制口吻中按稳定索引取一句（同日同人不变，跨天/跨阶段自然变化）
static func tone_tier_line(key: String, tier: String, seed_i: int) -> String:
	var card: Dictionary = personality_card(key)
	var tiers: Dictionary = (card.get("tone_tiers", {}) as Dictionary) if card.get("tone_tiers", {}) is Dictionary else {}
	var arr: Array = (tiers.get(tier, []) as Array) if tiers.get(tier, []) is Array else []
	if arr.is_empty():
		return ""
	return str(arr[posmod(seed_i, arr.size())])

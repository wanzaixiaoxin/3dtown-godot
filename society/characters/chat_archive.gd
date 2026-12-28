# ref: GF10 | 人物聊天记录持久化档案（纯数据模块，随 Society 主存档读写）
extends RefCounted

const MAX_MSGS_PER_PERSON: int = 400

var conversations: Dictionary = {}
var dirty: bool = false


func ensure_conv(key_s: String, info: Dictionary) -> Dictionary:
	if not conversations.has(key_s) or not (conversations[key_s] is Dictionary):
		conversations[key_s] = {
			"key": key_s,
			"kind": str(info.get("kind", "cit")),
			"ref_id": info.get("ref_id", 0),
			"name": str(info.get("name", "人物")),
			"role_title": str(info.get("role_title", "")),
			"last_day": 0,
			"last_time": "",
			"last_ts": 0.0,
			"total_msgs": 0,
			"messages": [],
		}
	var conv: Dictionary = conversations[key_s] as Dictionary
	if str(info.get("name", "")) != "":
		conv["name"] = str(info["name"])
	if str(info.get("role_title", "")) != "":
		conv["role_title"] = str(info["role_title"])
	if not conv.has("messages") or not (conv["messages"] is Array):
		conv["messages"] = []
	return conv


func messages_for(key_s: String, info: Dictionary) -> Array:
	var conv: Dictionary = ensure_conv(key_s, info)
	return conv["messages"] as Array


# 追加一条消息并更新最近聊天时间/累计条数，返回因上限从头部挤掉的老消息条数（供 UI 同步移除）
func append_msg(key_s: String, info: Dictionary, item: Dictionary, day: int, time_hm: String, ts_val: float) -> int:
	var conv: Dictionary = ensure_conv(key_s, info)
	var m: Dictionary = item.duplicate()
	m["day"] = day
	m["time"] = time_hm
	m["ts"] = ts_val
	var arr: Array = conv["messages"] as Array
	arr.append(m)
	conv["last_day"] = day
	conv["last_time"] = time_hm
	conv["last_ts"] = ts_val
	conv["total_msgs"] = int(conv.get("total_msgs", 0)) + 1
	var dropped: int = 0
	while arr.size() > MAX_MSGS_PER_PERSON:
		arr.pop_front()
		dropped += 1
	dirty = true
	return dropped


func conv_record(key_s: String) -> Dictionary:
	if conversations.has(key_s) and conversations[key_s] is Dictionary:
		return conversations[key_s] as Dictionary
	return {}


func chat_count(key_s: String) -> int:
	return int(conv_record(key_s).get("total_msgs", 0))


func has_chatted(key_s: String) -> bool:
	return chat_count(key_s) > 0


func latest_key() -> String:
	var best_k: String = ""
	var best_ts: float = -1.0
	for k in conversations.keys():
		var ts: float = float(conv_record(str(k)).get("last_ts", 0.0))
		if ts > best_ts:
			best_ts = ts
			best_k = str(k)
	return best_k


func to_dict() -> Dictionary:
	return {"version": 1, "conversations": conversations.duplicate(true)}


func from_dict(d: Dictionary) -> void:
	conversations.clear()
	var src: Dictionary = d.get("conversations", {}) as Dictionary
	for k in src.keys():
		if src[k] is Dictionary:
			var cd: Dictionary = (src[k] as Dictionary).duplicate(true)
			if not (cd.get("messages", []) is Array):
				cd["messages"] = []
			if not cd.has("total_msgs"):
				cd["total_msgs"] = (cd["messages"] as Array).size()
			conversations[str(k)] = cd
	dirty = false


func clear_all() -> void:
	conversations.clear()
	dirty = true

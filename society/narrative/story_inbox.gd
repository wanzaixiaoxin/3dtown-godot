# ref: GF10 | 【第三层】故事信箱与时间回响队列：记录事件日志、调度数月/数天后的命运回响
extends RefCounted

const Effects = preload("res://society/core/effects.gd")

var items: Array = []
var echoes: Array = []
var unread: int = 0


func add(category: String, title: String, body: String, day: int) -> void:
	items.append({"day": day, "category": category, "title": title, "body": body})
	while items.size() > 90:
		items.pop_front()
	unread += 1


func recent(limit_n: int = 20) -> Array:
	var out: Array = []
	var start_i: int = maxi(0, items.size() - limit_n)
	for i in range(items.size() - 1, start_i - 1, -1):
		out.append(items[i])
	return out


func schedule_echo(echo_id: String, due_day: int, title: String, body: String, effects: Array) -> void:
	# 同 id 回响已存在则忽略（防止重复调度）
	for e in echoes:
		if str((e as Dictionary)["id"]) == echo_id:
			return
	echoes.append({
		"id": echo_id, "due_day": due_day, "title": title, "body": body,
		"effects": effects.duplicate(true), "fired": false,
	})


func daily_tick(day: int, hub) -> int:
	var fired_count: int = 0
	for e_it in echoes:
		var e: Dictionary = e_it as Dictionary
		if bool(e["fired"]) or day < int(e["due_day"]):
			continue
		e["fired"] = true
		Effects.apply_effects(hub, e["effects"] as Array)
		add("命运回响", str(e["title"]), str(e["body"]), day)
		fired_count += 1
	return fired_count


func to_dict() -> Dictionary:
	return {"items": items.duplicate(true), "echoes": echoes.duplicate(true), "unread": unread}


func from_dict(d: Dictionary) -> void:
	items = (d.get("items", []) as Array).duplicate(true)
	echoes = (d.get("echoes", []) as Array).duplicate(true)
	unread = int(d.get("unread", 0))

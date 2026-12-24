# ref: GF10 | Society 跨层事件路由：四层之间只通过事件与数据字典通信，禁止跨层 preload 互相引用
extends RefCounted

var _subs: Dictionary = {}


func on(topic: String, cb: Callable) -> void:
	if not _subs.has(topic):
		_subs[topic] = []
	(_subs[topic] as Array).append(cb)


func emit(topic: String, payload: Dictionary = {}) -> void:
	if not _subs.has(topic):
		return
	var p: Dictionary = payload.duplicate(true)
	p["topic"] = topic
	for cb in (_subs[topic] as Array).duplicate():
		var fn: Callable = cb as Callable
		if fn.is_valid():
			fn.call(p)


func clear() -> void:
	_subs.clear()

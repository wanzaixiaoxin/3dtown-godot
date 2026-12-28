# ref: GF10 | 建筑与住户单元注册中心（纯数据模型）：楼栋、楼层、门牌单元、住户归属与居住类型
extends RefCounted

var buildings: Dictionary = {}
var units: Dictionary = {}
var person_unit: Dictionary = {}


func register_building(b: Dictionary) -> void:
	var bid: String = str(b["id"])
	var item: Dictionary = {
		"id": bid,
		"label": str(b.get("label", bid)),
		"kind": str(b.get("kind", "apartment")),
		"floors": int(b.get("floors", 1)),
		"door_pos": b.get("door_pos", Vector2.ZERO),
		"door_in": b.get("door_in", b.get("door_pos", Vector2.ZERO)),
		"door_yaw": float(b.get("door_yaw", 0.0)),
		"wall_pos": b.get("wall_pos", b.get("door_pos", Vector2.ZERO)),
		"out_dir": b.get("out_dir", Vector2(1, 0)),
		"route_tail": (b.get("route_tail", []) as Array).duplicate(),
		"unit_ids": [],
		"meta": (b.get("meta", {}) as Dictionary).duplicate(true),
	}
	if b.has("unit_ids"):
		item["unit_ids"] = (b["unit_ids"] as Array).duplicate()
	buildings[bid] = item


func register_unit(u: Dictionary) -> void:
	var uid_s: String = str(u["id"])
	var bid: String = str(u["building_id"])
	var item: Dictionary = {
		"id": uid_s,
		"building_id": bid,
		"floor": int(u.get("floor", 1)),
		"code": str(u.get("code", "101")),
		"label": str(u.get("label", str(u.get("code", "101")))),
		"indoor_pos": u.get("indoor_pos", Vector3.ZERO),
		"door_pos": u.get("door_pos", Vector2.ZERO),
		"door_in": u.get("door_in", u.get("door_pos", Vector2.ZERO)),
		"door_yaw": float(u.get("door_yaw", 0.0)),
		"kind": str(u.get("kind", "apartment")),
		"residents": [],
		"capacity": maxi(1, int(u.get("capacity", 1))),
	}
	units[uid_s] = item
	if buildings.has(bid):
		var bl: Array = (buildings[bid] as Dictionary)["unit_ids"] as Array
		if not bl.has(uid_s):
			bl.append(uid_s)


func assign(person_key: String, unit_id: String) -> bool:
	if not units.has(unit_id):
		return false
	var u: Dictionary = units[unit_id] as Dictionary
	var res: Array = u["residents"] as Array
	if res.has(person_key):
		person_unit[person_key] = unit_id
		return true
	# 允许同房合租（家庭户），但不把同名重复塞入；容量只作软上限保护，不挤掉既有住户
	res.append(person_key)
	person_unit[person_key] = unit_id
	return true


func unit_for(person_key: String) -> Dictionary:
	if person_unit.has(person_key) and units.has(str(person_unit[person_key])):
		return units[str(person_unit[person_key])] as Dictionary
	return {}


func address_for(person_key: String) -> String:
	return str(unit_for(person_key).get("label", ""))


func kind_for(person_key: String) -> String:
	return str(unit_for(person_key).get("kind", ""))


func residents_of_unit(unit_id: String) -> Array:
	return ((units.get(unit_id, {}) as Dictionary).get("residents", []) as Array)


func unit_ids_of_building(building_id: String) -> Array:
	return ((buildings.get(building_id, {}) as Dictionary).get("unit_ids", []) as Array)


func unit_ids_of_floor(building_id: String, floor_no: int) -> Array:
	var out: Array = []
	for uid_s in unit_ids_of_building(building_id):
		if int((units[str(uid_s)] as Dictionary).get("floor", 1)) == floor_no:
			out.append(str(uid_s))
	return out

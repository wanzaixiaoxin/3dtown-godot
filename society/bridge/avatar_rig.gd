# ref: GF6, GF10 | 具名街坊 3D 实体封装：骨骼人物模型、专属配色、动画状态机、平滑朝向与头顶名牌
extends Node3D

const STYLE = preload("res://npc/human_style.gd")

var actor_id: String = ""
var target_height: float = 1.68
var model_node: Node3D = null
var anim: AnimationPlayer = null
var anim_map: Dictionary = {}
var label: Label3D = null

var home_pos: Vector3 = Vector3.ZERO
var indoors_hidden: bool = false
var seat_pos: Vector3 = Vector3.ZERO
var wander_target: Vector3 = Vector3.ZERO
var has_wander: bool = false
var cur_anim_key: String = "idle"
var move_speed: float = 1.1
var phase_offset: float = 0.0
var is_sitting_pose: bool = false


func setup(id_s: String, file: String, h_target: float, palette: Dictionary, label_font: Font) -> void:
	actor_id = id_s
	target_height = h_target
	phase_offset = float(abs(actor_id.hash()) % 100) * 0.137
	model_node = Assets.instance_model(file, self, Vector3.ZERO, 0.0, target_height, "") as Node3D
	if model_node != null:
		STYLE.apply_palette_to_node(model_node, file, palette, Assets)
		anim = model_node.find_child("AnimationPlayer", true, false) as AnimationPlayer
		_build_anim_map(file)
	# 名牌统一由 2D 投影层 marker_overlay 绘制，避免近处 Label3D 巨大遮挡视野
	label = null
	_play("idle")


func _build_anim_map(file: String) -> void:
	anim_map.clear()
	if anim == null:
		return
	var prefix: String = "HumanArmature|HumanArmature|" + ("Female_" if file.contains("female") else "Man_")
	for a in anim.get_animation_list():
		if not str(a).begins_with(prefix):
			continue
		var low: String = str(a).to_lower()
		var an: Animation = anim.get_animation(a)
		if an != null and an.loop_mode == Animation.LOOP_NONE:
			an.loop_mode = Animation.LOOP_LINEAR
		if low.ends_with("idle"):
			anim_map["idle"] = a
		elif low.ends_with("walk"):
			anim_map["walk"] = a
		elif low.ends_with("standing"):
			pass  # Man_Standing 是起身动作，不作为站立待机循环播放
		elif low.ends_with("sitting"):
			anim_map["sitting"] = a
	if not anim_map.has("standing") and anim_map.has("idle"):
		anim_map["standing"] = anim_map["idle"]


func _play(key_s: String) -> void:
	if anim == null or not anim_map.has(key_s):
		return
	if key_s == "sitting":
		var clip_s: String = str(anim_map[key_s])
		if anim.current_animation != clip_s:
			# 不能用交叉淡入后立即 speed_scale=0（混合进度会冻结在 0% 导致仍显示站立旧姿势）
			anim.play(clip_s, 0.0)
			anim.seek(1.2, true)
		anim.speed_scale = 0.0
		cur_anim_key = key_s
		return
	if cur_anim_key != key_s or anim.current_animation != str(anim_map[key_s]):
		var clip2: String = str(anim_map[key_s])
		anim.play(clip2, 0.3)
		if key_s == "idle" or key_s == "standing":
			var an: Animation = anim.get_animation(clip2)
			if an != null and an.length > 0.4:
				anim.seek(fposmod(phase_offset, an.length * 0.8), true)
	cur_anim_key = key_s


func set_meeting_seat(p: Vector3) -> void:
	home_pos = p
	seat_pos = p
	global_position = p
	velocity_reset()


func velocity_reset() -> void:
	has_wander = false


func move_to_point(p: Vector3, dt: float, spd: float) -> bool:
	var diff := Vector3(p.x - global_position.x, 0.0, p.z - global_position.z)
	var dist_h: float = Vector2(diff.x, diff.z).length()
	if dist_h < 0.08:
		global_position = Vector3(p.x, global_position.y, p.z)
		return true
	var dir: Vector3 = Vector3(diff.x, 0.0, diff.z).normalized()
	global_position += dir * minf(spd * dt, dist_h)
	var want_yaw: float = atan2(diff.x, diff.z)
	rotation.y = lerp_angle(rotation.y, want_yaw, minf(1.0, dt * 7.0))
	return false


func tick_rig(dt: float, player_pos: Vector3, player_near: bool, in_meeting: bool, mood_txt: String, present_flag: bool, sim_paused_flag: bool) -> void:
	visible = present_flag
	if not present_flag:
		return
	if label != null:
		label.text = mood_txt
	# 状态机：议事会围坐 -> 面向玩家交谈 -> 原地微巡逻生活
	if in_meeting:
		global_position = global_position.lerp(seat_pos, minf(1.0, dt * 14.0))
		# 坐姿片段定格（speed_scale=0 不用 pause），坐在 0.32m 矮凳上
		_play("sitting")
		return

	var to_player := Vector3(player_pos.x - global_position.x, 0.0, player_pos.z - global_position.z)
	var pd: float = Vector2(to_player.x, to_player.z).length()
	if sim_paused_flag or GameState.society_modal_open:
		# 玩家正处于聊天模态中：停止散步/归家移动，原地站着并面向玩家
		has_wander = false
		if pd > 0.05:
			rotation.y = lerp_angle(rotation.y, atan2(to_player.x, to_player.z), minf(1.0, dt * 6.0))
		_play("idle")
		return
	if player_near and pd < 5.0:
		has_wander = false
		var wy: float = atan2(to_player.x, to_player.z)
		rotation.y = lerp_angle(rotation.y, wy, minf(1.0, dt * 6.0))
		if anim_map.has("standing"):
			if cur_anim_key != "talk":
				anim.play(str(anim_map["standing"]), 0.25)
				cur_anim_key = "talk"
			anim.speed_scale = 0.95
		else:
			_play("idle")
		return

	# 无干预日常：在 home_pos 附近小范围慢步散步或停留张望
	if not has_wander:
		var to_home := Vector2(home_pos.x - global_position.x, home_pos.z - global_position.z)
		if to_home.length() > 0.6:
			if move_to_point(home_pos, dt, move_speed):
				has_wander = false
			_play("walk")
			return
		# 周期性在住处周边几步走动（确定性时间驱动，不用额外随机状态）
		var cyc: float = fposmod(float(Time.get_ticks_msec()) * 0.001 + phase_offset * 3.0, 11.0)
		if cyc < 3.2 and move_speed > 0.0 and not sim_paused_flag:
			var a_ang: float = phase_offset + cyc * 0.8
			var off_r: float = 1.4 + fmod(absf(phase_offset), 1.2)
			wander_target = home_pos + Vector3(cos(a_ang) * off_r, 0.0, sin(a_ang) * off_r)
			has_wander = true
			move_to_point(wander_target, dt, move_speed * 0.72)
			_play("walk")
		else:
			_play("idle" if int(cyc) % 2 == 0 else "standing")
	else:
		if move_to_point(wander_target, dt, move_speed * 0.75):
			has_wander = false
		else:
			_play("walk")

extends Node3D
## 双方教练：加载 CC0 写实真人模型（Grab3D / Rigged walk 动画），
## 巡逻路线在选手席旁的开放地面，走到指定指导位面向对应选手做“指点 / 讲解”手势。
## 走路由模型自带 walk 动画驱动；站立/手势用程序化 FK 采样生成 Animation 片段（可平滑 crossfade）。

signal coach_event(kind: String, coach)

const UP := Vector3.UP
const ModelFit := preload("res://scripts/model_fit.gd")

enum CS { WAIT, WALK, IDLE, GUIDE }

var display_name := ""
var team := ""
var model_path := ""
var color_accent := Color(0.3, 0.8, 1.0)
var target_height := 1.76

# 模型/骨架
var _inst: Node3D
var _ap: AnimationPlayer
var _skel: Skeleton3D
var _bone := {}
var _parents: PackedInt32Array = PackedInt32Array()
var _bnames: PackedStringArray = PackedStringArray()
var _rest_g: Array = []
var _rest_local_pos: Array = []
var _base_rots := {}
var _idle_anim := "Coach_Idle"
var _point_anim := "Coach_Point"
var _explain_anim := "Coach_Explain"
var _walk_anim := ""
var _has_walk := false

# 语义坐标轴（骨架本地空间）
var _ax_fwd := Vector3(0, 0, 1)
var _ax_left := Vector3(1, 0, 0)
var _ax_up := Vector3(0, 1, 0)
var _face_az := 0.0
var _facing_az := 0.0
var _target_az := 0.0

# 行为
var _route: Array = []
var _route_i := 0
var _target := Vector3.ZERO
var _target_guide := -1
var _home := Vector3.ZERO
var _ground_y := 1.08
var _state: int = CS.WAIT
var _state_t := 0.0
var _wait_dur := 1.0
var _speed := 1.05
var _active := false
var _guide_actor = null
var _guide_dur := 3.2
var _guide_cd := 2.0
var _actors_provider: Callable
var _variant := 0
var _anim_ok := false
var _guide_count := 0
var _t := 0.0
var _cur_anim := ""
var _blocked := false
var _block_provider: Callable   # 导播正在特写附近时返回 true：先站定让镜头，不横穿特写画面


func setup(cfg: Dictionary) -> bool:
	display_name = String(cfg.get("name", "教练"))
	team = String(cfg.get("team", "RFS"))
	model_path = String(cfg.get("model_path", ""))
	color_accent = cfg.get("accent", color_accent)
	target_height = float(cfg.get("target_height", 1.76))
	_home = cfg.get("home", Vector3.ZERO)
	_actors_provider = cfg.get("actors_provider", Callable())
	_block_provider = cfg.get("block_provider", Callable())
	_variant = int(cfg.get("variant", 0))
	_ground_y = _home.y
	# 量模型包围盒/归中时角色节点必须在原点，否则会把 home 偏移当成模型局部偏移二次平移
	position = Vector3.ZERO
	rotation = Vector3.ZERO
	scale = Vector3.ONE
	_wait_dur = 0.6 + float(_variant) * 1.1
	visible = false
	# 路线：元素可为 Vector3，或 {"pos": Vector3, "guide": slot}
	_route.clear()
	for e in cfg.get("route", []):
		if e is Dictionary:
			var p: Vector3 = e.get("pos", Vector3.ZERO)
			_route.append({"pos": Vector3(p.x, _ground_y, p.z), "guide": int(e.get("guide", -1))})
		else:
			var p2: Vector3 = e
			_route.append({"pos": Vector3(p2.x, _ground_y, p2.z), "guide": -1})

	if model_path == "" or not ResourceLoader.exists(model_path):
		push_warning("[coach] 找不到模型 %s" % model_path)
		return false
	var ps: PackedScene = load(model_path)
	if ps == null:
		return false
	_inst = ps.instantiate() as Node3D
	add_child(_inst)
	_ap = null
	for n in _inst.find_children("*", "AnimationPlayer", true, false):
		_ap = n as AnimationPlayer
		break
	_skel = null
	for n in _inst.find_children("*", "Skeleton3D", true, false):
		var s := n as Skeleton3D
		if _skel == null or s.get_bone_count() > _skel.get_bone_count():
			_skel = s
	if _skel == null or _ap == null:
		push_warning("[coach] 模型缺动画/骨架: %s" % model_path)
		return false
	# 找 walk 动画（大小写不敏感）
	_has_walk = false
	_walk_anim = ""
	for an in _ap.get_animation_list():
		var low := String(an).to_lower()
		if low == "walk" or low == "walking":
			_walk_anim = String(an)
			_has_walk = true
			break
	if not _has_walk:
		push_warning("[coach] 模型无 walk 动画: %s (%s)" % [model_path, str(_ap.get_animation_list())])

	# 归位到 rest pose 后量真实渲染高度
	_ap.stop()
	var n := _skel.get_bone_count()
	_parents.resize(n)
	_bnames.resize(n)
	_rest_g.resize(n)
	_rest_local_pos.resize(n)
	for i in range(n):
		var rest := _skel.get_bone_rest(i)
		_skel.set_bone_pose_position(i, rest.origin)
		_skel.set_bone_pose_rotation(i, rest.basis.orthonormalized().get_rotation_quaternion())
		_skel.set_bone_pose_scale(i, rest.basis.get_scale())
		_parents[i] = _skel.get_bone_parent(i)
		_bnames[i] = _skel.get_bone_name(i)
		_bone[_bnames[i]] = i
		_rest_g[i] = _skel.get_bone_global_rest(i).basis.orthonormalized()
		_rest_local_pos[i] = rest.origin
	for _i in 3:
		await get_tree().process_frame

	var vb: Dictionary = ModelFit.visual_bounds(_inst, _skel, 8)
	var bb_min := Vector3.ZERO
	var bb_max := Vector3.ZERO
	if vb.is_empty() or (vb["max"] as Vector3).y - (vb["min"] as Vector3).y < 0.2:
		var bnd: Dictionary = ModelFit.bone_bounds(_skel)
		if bnd.is_empty():
			return false
		bb_min = bnd["min"]
		bb_max = bnd["max"]
		bb_min.y -= (bb_max.y - bb_min.y) * 0.08
		bb_max.y += (bb_max.y - bb_min.y) * 0.08
	else:
		bb_min = vb["min"]
		bb_max = vb["max"]
	var vis_h: float = bb_max.y - bb_min.y
	if vis_h < 0.2:
		return false
	var s_fit: float = target_height / vis_h
	var hips_i: int = _bone.get("Hips", -1)
	var hips_w := Vector3.ZERO
	if hips_i >= 0:
		hips_w = _skel.global_transform * _skel.get_bone_global_pose(hips_i).origin
	_inst.position = Vector3(-hips_w.x, -bb_min.y, -hips_w.z)
	scale = Vector3(s_fit, s_fit, s_fit)
	await get_tree().process_frame

	# 朝向校准：脚尖-脚跟连线水平方向作为角色前向
	var fw_acc := Vector3.ZERO
	for pair in [["LeftToeBase", "LeftFoot"], ["RightToeBase", "RightFoot"]]:
		var ti: int = _bone.get(pair[0], -1)
		var fi: int = _bone.get(pair[1], -1)
		if ti >= 0 and fi >= 0:
			var wt: Vector3 = _skel.global_transform * _skel.get_bone_global_pose(ti).origin
			var wf: Vector3 = _skel.global_transform * _skel.get_bone_global_pose(fi).origin
			var d := wt - wf
			d.y = 0.0
			if d.length() > 0.002:
				fw_acc += d.normalized()
	if fw_acc.length() < 0.001:
		fw_acc = _skel.global_transform.basis * Vector3(0, 0, 1)
		fw_acc.y = 0.0
	var fw := fw_acc.normalized()
	_face_az = atan2(fw.x, fw.z)
	_facing_az = _face_az
	_target_az = _face_az
	rotation.y = 0.0
	# 语义坐标轴（骨架本地）
	var sb := _skel.global_transform.basis
	_ax_fwd = (sb.inverse() * fw).normalized()
	_ax_up = (sb.inverse() * Vector3.UP).normalized()
	_ax_left = _ax_up.cross(_ax_fwd).normalized()

	_build_base_pose()
	_build_generated_animations()
	_sanitize_walk()
	_play(_idle_anim, 0.0)
	_anim_ok = true
	visible = true
	_active = false
	_state = CS.WAIT
	_state_t = 0.0
	position = Vector3(_home.x, _ground_y, _home.z)
	print("[coach] %s fit h=%.2f vis=%.2f walk=%s scale=%.3f" % [display_name, target_height, vis_h * s_fit, _walk_anim, s_fit])
	return true


# ================================================================ 程序化姿态
func _qx(a: float) -> Quaternion:
	return Quaternion(_ax_fwd, a)


func _qy(a: float) -> Quaternion:
	return Quaternion(_ax_left, a)


func _qz(a: float) -> Quaternion:
	return Quaternion(_ax_up, a)


## rest 是 A-pose：用肩→肘方向把上臂自然垂到身体两侧
func _build_base_pose() -> void:
	_base_rots.clear()
	for side in ["Left", "Right"]:
		var sh: int = _bone.get(side + "Arm", -1)
		var el: int = _bone.get(side + "ForeArm", -1)
		if sh >= 0 and el >= 0:
			var p_sh: Vector3 = _skel.get_bone_global_rest(sh).origin
			var p_el: Vector3 = _skel.get_bone_global_rest(el).origin
			var v := p_el - p_sh
			if v.length() > 0.001:
				v = v.normalized()
				var lat: Vector3 = _ax_left if side == "Left" else -_ax_left
				var des := (-_ax_up + lat * 0.17).normalized()
				_base_rots[side + "Arm"] = Quaternion(v, des)
		_base_rots[side + "ForeArm"] = _qy(-0.16)
	_base_rots["Head"] = _qy(-0.03)


func _compose(base: Dictionary, extra: Dictionary) -> Dictionary:
	var out := base.duplicate()
	for k in extra.keys():
		var e: Quaternion = extra[k]
		var b: Quaternion = out.get(k, Quaternion.IDENTITY)
		out[k] = e * b
	return out


## 把“语义四元数表”解成每根骨头的局部旋转（FK）
func _solve_locals(rots: Dictionary) -> Array:
	var n := _bnames.size()
	var nb: Array = []
	nb.resize(n)
	for i in range(n):
		var e: Quaternion = rots.get(_bnames[i], Quaternion.IDENTITY)
		nb[i] = Basis(e) * _rest_g[i]
	var out: Array = []
	out.resize(n)
	for i in range(n):
		var p: int = _parents[i]
		if p < 0:
			out[i] = (nb[i] as Basis).get_rotation_quaternion()
		else:
			out[i] = ((nb[p] as Basis).inverse() * (nb[i] as Basis)).get_rotation_quaternion()
	return out


func _idle_pose(t: float) -> Dictionary:
	var w := TAU * t / 4.0
	var extra := {
		"Hips": _qx(0.025 * sin(w * 0.75)),
		"Spine": _qy(0.020 * sin(w * 1.25)) * _qz(0.025 * sin(w * 0.6)),
		"Spine01": _qy(0.022 * sin(w * 1.25 + 0.3)),
		"Spine02": _qz(0.035 * sin(w * 0.55 + 0.2)) * _qx(0.020 * sin(w * 0.85)),
		"neck": _qz(0.05 * sin(w * 0.5 + 0.4)),
		"Head": _qz(0.10 * sin(w * 0.42 + 0.1)) * _qy(0.035 * sin(w * 0.9)),
		"LeftArm": _qy(0.045 * sin(w * 0.9 + 0.5)) * _qx(0.02 * sin(w * 1.1)),
		"RightArm": _qy(0.045 * sin(w * 0.9 + 1.6)) * _qx(-0.02 * sin(w * 1.1)),
		"LeftForeArm": _qy(-0.05 * (0.5 + 0.5 * sin(w * 1.1 + 0.8))),
		"RightForeArm": _qy(-0.05 * (0.5 + 0.5 * sin(w * 1.1 + 1.9))),
	}
	return _compose(_base_rots, extra)


func _point_pose(t: float) -> Dictionary:
	var w := TAU * t / 2.8
	var env := 0.88 + 0.12 * sin(w * 1.5)
	var extra := {
		"Hips": _qz(0.05),
		"Spine": _qz(0.08 * env) * _qy(0.03),
		"Spine01": _qz(0.06 * env),
		"Spine02": _qz(0.05 * env) * _qy(0.03),
		"neck": _qz(-0.06 * env),
		"Head": _qz(-0.10 * env) * _qy(0.04 + 0.03 * sin(w * 1.4)),
		"RightArm": _qy((-1.22 - 0.08 * sin(w * 1.3)) * env) * _qx(-0.16 * env),
		"RightForeArm": _qy((-0.30 - 0.10 * sin(w * 2.6 + 0.4)) * env),
		"RightHand": _qy(-0.10 * env) * _qz(0.08 * sin(w * 3.2)),
		"LeftArm": _qy(-0.16) * _qx(0.10),
		"LeftForeArm": _qy(-0.48),
	}
	return _compose(_base_rots, extra)


func _explain_pose(t: float) -> Dictionary:
	var w := TAU * t / 3.0
	var env := 0.86 + 0.14 * sin(w * 1.2)
	var extra := {
		"Hips": _qz(-0.03),
		"Spine": _qz(-0.04) * _qy(0.05 * env),
		"Spine01": _qy(0.03 * env),
		"Spine02": _qz(0.05 * sin(w + 0.3) * env),
		"neck": _qz(0.05 * sin(w + 0.5)),
		"Head": _qz(0.07 * sin(w + 0.4)) * _qy(0.05 + 0.04 * sin(w * 1.6)),
		"RightArm": _qy((-0.78 + 0.12 * sin(w * 1.7)) * env) * _qx(-0.24 * env),
		"RightForeArm": _qy((-1.02 + 0.22 * sin(w * 3.5)) * env),
		"RightHand": _qy(-0.25 + 0.20 * sin(w * 4.2)) * _qz(0.12 * sin(w * 4.2 + 0.5)),
		"LeftArm": _qy((-0.62 - 0.10 * sin(w * 1.7 + 0.8)) * env) * _qx(0.22 * env),
		"LeftForeArm": _qy((-0.96 - 0.18 * sin(w * 3.1 + 0.6)) * env),
		"LeftHand": _qy(-0.22 - 0.16 * sin(w * 3.9 + 0.3)),
	}
	return _compose(_base_rots, extra)


func _build_generated_animations() -> void:
	var root_node: Node = _ap.get_node(_ap.root_node)
	var skel_rel := String(root_node.get_path_to(_skel))
	_make_clip(_idle_anim, 4.0, 0.25, _idle_pose, skel_rel)
	_make_clip(_point_anim, 2.8, 0.20, _point_pose, skel_rel)
	_make_clip(_explain_anim, 3.0, 0.20, _explain_pose, skel_rel)


func _make_clip(anim_name: String, dur: float, step: float, fn: Callable, skel_rel: String) -> void:
	var anim := Animation.new()
	anim.length = dur
	anim.loop_mode = Animation.LOOP_LINEAR
	var n := _bnames.size()
	# 只给参与姿态的骨骼建旋转轨道（减少空轨道）
	var keyed := {}
	for k in _base_rots.keys():
		keyed[k] = true
	# 显式把躯干/手臂/腿都写轨：否则从 walk 切到生成动画时，腿会停在迈步姿势（无轨道复位）
	for k in ["Hips", "Spine", "Spine01", "Spine02", "neck", "Head", "LeftArm", "RightArm", "LeftForeArm", "RightForeArm", "LeftHand", "RightHand",
			"LeftShoulder", "RightShoulder", "LeftUpLeg", "RightUpLeg", "LeftLeg", "RightLeg", "LeftFoot", "RightFoot", "LeftToeBase", "RightToeBase"]:
		keyed[k] = true
	var samples := int(ceil(dur / step)) + 1
	var cached: Array = []
	cached.resize(samples)
	for s in range(samples):
		var tt := minf(dur, float(s) * step)
		cached[s] = _solve_locals(fn.call(tt))
	for i in range(n):
		var bn := _bnames[i]
		if not keyed.has(bn) and not keyed.has(bn.replace("mixamorig:", "").replace("mixamorig_", "")):
			continue
		# 即使部分命名风格不同，只要在该骨骼上算出了非默认旋转就写入；这里统一给关键骨骼建轨
		var ti := anim.add_track(Animation.TYPE_ROTATION_3D)
		anim.track_set_path(ti, NodePath(skel_rel + ":" + bn))
		anim.track_set_interpolation_type(ti, Animation.INTERPOLATION_CUBIC)
		for s in range(samples):
			var tt := minf(dur, float(s) * step)
			var loc: Array = cached[s]
			anim.rotation_track_insert_key(ti, tt, loc[i])
	# 清理全是 identity 的轨道（保持文件/运行时轻量）
	var lib: AnimationLibrary = _ap.get_animation_library("")
	if lib == null:
		lib = AnimationLibrary.new()
		_ap.add_animation_library("", lib)
	if lib.has_animation(anim_name):
		lib.remove_animation(anim_name)
	lib.add_animation(anim_name, anim)


func _sanitize_walk() -> void:
	if not _has_walk:
		return
	var wa := _ap.get_animation(_walk_anim)
	if wa == null:
		return
	wa.loop_mode = Animation.LOOP_LINEAR
	var hips_i: int = _bone.get("Hips", -1)
	if hips_i < 0:
		return
	var rest_p: Vector3 = _rest_local_pos[hips_i]
	for ti in range(wa.get_track_count()):
		if wa.track_get_type(ti) != Animation.TYPE_POSITION_3D:
			continue
		var p := String(wa.track_get_path(ti))
		if p.ends_with(":" + _bnames[hips_i]) or p == _bnames[hips_i]:
			# 行走位移由代码驱动，动画里的水平根位移归零，只保留上下起伏
			for k in range(wa.track_get_key_count(ti)):
				var v: Vector3 = wa.track_get_key_value(ti, k)
				v.x = rest_p.x
				v.z = rest_p.z
				wa.track_set_key_value(ti, k, v)


func _play(anim_name: String, blend: float = 0.28) -> void:
	if _ap == null or anim_name == "" or not _ap.has_animation(anim_name):
		return
	if _cur_anim == anim_name and _ap.is_playing():
		return
	_ap.play(anim_name, blend)
	_cur_anim = anim_name


# ================================================================ 行为状态机
func _process(delta: float) -> void:
	if not _anim_ok:
		return
	_t += delta
	_state_t += delta
	_guide_cd = maxf(0.0, _guide_cd - delta)
	match _state:
		CS.WAIT:
			if _state_t >= _wait_dur:
				_start_walk_to_next()
		CS.WALK:
			_update_walk(delta)
		CS.IDLE:
			_turn_toward(_target_az, delta, 3.2)
			if _state_t >= _wait_dur:
				_start_walk_to_next()
		CS.GUIDE:
			_update_guide(delta)


func _start_walk_to_next() -> void:
	if _route.is_empty():
		_state = CS.IDLE
		_state_t = 0.0
		_wait_dur = 2.0
		_play(_idle_anim, 0.3)
		return
	var e: Dictionary = _route[_route_i % _route.size()]
	_route_i += 1
	var tp: Vector3 = e["pos"]
	_target = Vector3(tp.x, _ground_y, tp.z)
	_target_guide = int(e.get("guide", -1))
	_state = CS.WALK
	_state_t = 0.0
	_blocked = false
	if _has_walk:
		_play(_walk_anim, 0.30)
		_ap.speed_scale = 1.0
	else:
		_play(_idle_anim, 0.25)


func _actor_list() -> Array:
	if not _actors_provider.is_valid():
		return []
	return _actors_provider.call()


func _blocker_near(radius: float) -> bool:
	# 只给正在走动/入场的选手让路；已入座的选手就在教练身边，不该把巡逻卡住
	for item in _actor_list():
		var a = item.get("actor", null)
		if a == null or not is_instance_valid(a) or not a.visible:
			continue
		if a.has_method("is_seated") and a.is_seated():
			continue
		if bool(item.get("seated", false)):
			continue
		var ap: Vector3 = a.position
		if Vector2(ap.x - global_position.x, ap.z - global_position.z).length() < radius:
			return true
	return false


func _update_walk(delta: float) -> void:
	# 有选手正在走位/站着时先让路，避免穿过人物；导播正在给附近选手/自己拍特写时也先站定（别横穿镜头）
	var blocked := _blocker_near(0.58)
	if not blocked and _block_provider.is_valid():
		blocked = bool(_block_provider.call(global_position))
	if blocked:
		if not _blocked:
			_blocked = true
			_play(_idle_anim, 0.28)
		return
	if _blocked:
		_blocked = false
		if _has_walk:
			_play(_walk_anim, 0.28)
			_ap.speed_scale = 1.0
	var to := _target - global_position
	to.y = 0.0
	var dist := to.length()
	if dist < 0.05:
		global_position = Vector3(_target.x, _ground_y, _target.z)
		_arrive_at_waypoint()
		return
	var dir := to / dist
	global_position += dir * minf(dist, _speed * delta)
	global_position.y = _ground_y
	_target_az = atan2(dir.x, dir.z)
	_turn_toward(_target_az, delta, 6.0)


func _arrive_at_waypoint() -> void:
	var picked = null
	if _target_guide >= 0 and _guide_cd <= 0.0:
		for item in _actor_list():
			if int(item.get("slot", -1)) == _target_guide:
				var a = item.get("actor", null)
				if a != null and is_instance_valid(a) and a.visible:
					picked = a
				break
	if picked != null:
		_begin_guide(picked)
	else:
		_state = CS.IDLE
		_state_t = 0.0
		_wait_dur = 0.9 + 0.5 * absf(sin(float(_route_i) * 1.7))
		_play(_idle_anim, 0.30)


func _begin_guide(actor) -> void:
	_guide_actor = actor
	_state = CS.GUIDE
	_state_t = 0.0
	_guide_dur = 3.3
	_guide_cd = 6.2
	_guide_count += 1
	var ap_anim := _point_anim if _guide_count % 2 == 1 else _explain_anim
	_play(ap_anim, 0.30)
	var p: Vector3 = actor.position
	var to := Vector3(p.x - global_position.x, 0.0, p.z - global_position.z)
	if to.length() > 0.05:
		_target_az = atan2(to.x, to.z)
	emit_signal("coach_event", "coach_guide", self)


func _update_guide(delta: float) -> void:
	_turn_toward(_target_az, delta, 5.5)
	if _guide_actor != null and is_instance_valid(_guide_actor):
		var p: Vector3 = _guide_actor.position
		var to := Vector3(p.x - global_position.x, 0.0, p.z - global_position.z)
		if to.length() > 0.05:
			_target_az = atan2(to.x, to.z)
	if _state_t >= _guide_dur:
		_guide_actor = null
		_start_walk_to_next()


func _turn_toward(az: float, delta: float, rate: float) -> void:
	var d := wrapf(az - _facing_az, -PI, PI)
	_facing_az = wrapf(_facing_az + clampf(d, -rate * delta, rate * delta), -PI, PI)
	rotation.y = _facing_az - _face_az


func get_facing_dir() -> Vector3:
	return Vector3(sin(_facing_az), 0.0, cos(_facing_az))


func camera_distance_scale() -> float:
	return clampf(target_height / 1.70, 1.0, 1.12)


func get_focus_world(mode: String = "chest") -> Vector3:
	if mode == "head":
		return Vector3(global_position.x, _ground_y + target_height - 0.10, global_position.z)
	return Vector3(global_position.x, _ground_y + target_height * 0.72, global_position.z) + get_facing_dir() * 0.04


func debug_info() -> Dictionary:
	var st: String = ["WAIT", "WALK", "IDLE", "GUIDE"][_state]
	return {"name": display_name, "team": team, "state": st, "anim": _cur_anim, "pos": [snappedf(global_position.x, 0.01), snappedf(global_position.z, 0.01)], "guides": _guide_count}

extends Node3D
## 一个 BP 选手/监管者角色：入场 → 和观众打招呼 → 走到椅子后 → 拉椅子 → 坐下 → 坐姿实时互动。
## 全部动作由程序化 FK 驱动（在模型自带待机姿态基础上叠加骨骼旋转），不依赖额外动画文件。

signal actor_event(kind: String, actor)

const UP := Vector3.UP
const ModelFit := preload("res://scripts/model_fit.gd")
const FWD_AXIS := Vector3(1, 0, 0)
const LEFT_AXIS := Vector3(0, 1, 0)
const UP_AXIS := Vector3(0, 0, 1)
const SCREEN_WIDTH := 0.074
const SCREEN_HEIGHT := 0.146

enum St { WAITING, ENTER, GREET, TO_CHAIR, CHAIR_PULL, SIT, SEATED }

# 风格档案：每个人的入场习惯、打招呼方式、坐下后的行为循环
const PROFILES := {
	"garden": {
		"label": "园丁", "greet": "both", "greet_time": 2.0, "delay": 0.15, "speed": 1.42, "stride": 5.35,
		"swing": 0.66, "bob": 0.032, "lean": 0.045, "sway": 0.135, "lift": 1.0,
		"pull_hands": 2, "chair_rot": 0.16, "accent": Color(0.28, 0.86, 0.62), "fan_boost": false,
		"actions": [
			{"id": "phone_hand", "dur": 4.6, "gap": 0.30},
			{"id": "phone_desk", "dur": 2.5, "gap": 0.30},
			{"id": "chat_left", "dur": 2.2, "gap": 0.25},
			{"id": "phone_hand", "dur": 4.0, "gap": 0.30},
			{"id": "headset", "dur": 2.4, "gap": 0.30},
			{"id": "fan_face", "dur": 2.0, "gap": 0.30},
			{"id": "chat_right", "dur": 2.2, "gap": 0.25},
		],
	},
	"doctor": {
		"label": "医生", "greet": "grace", "greet_time": 1.85, "delay": 0.95, "speed": 1.32, "stride": 5.1,
		"swing": 0.44, "bob": 0.018, "lean": 0.030, "sway": 0.085, "lift": 0.80,
		"pull_hands": 2, "chair_rot": -0.12, "accent": Color(0.48, 0.72, 1.0), "fan_boost": false,
		"actions": [
			{"id": "phone_hand", "dur": 4.6, "gap": 0.30},
			{"id": "headset", "dur": 2.8, "gap": 0.30},
			{"id": "chat_right", "dur": 2.5, "gap": 0.25},
			{"id": "phone_hand", "dur": 4.0, "gap": 0.30},
			{"id": "phone_desk", "dur": 2.5, "gap": 0.30},
			{"id": "fan_face", "dur": 2.0, "gap": 0.30},
			{"id": "chat_left", "dur": 2.2, "gap": 0.25},
		],
	},
	"lawyer": {
		"label": "律师", "greet": "smirk", "greet_time": 1.75, "delay": 1.75, "speed": 1.36, "stride": 5.2,
		"swing": 0.58, "bob": 0.024, "lean": 0.035, "sway": 0.115, "lift": 0.90,
		"pull_hands": 1, "chair_rot": 0.20, "accent": Color(0.96, 0.78, 0.36), "fan_boost": false,
		"actions": [
			{"id": "phone_hand", "dur": 4.8, "gap": 0.30},
			{"id": "chat_right", "dur": 2.2, "gap": 0.25},
			{"id": "phone_hand", "dur": 4.0, "gap": 0.30},
			{"id": "headset", "dur": 2.4, "gap": 0.30},
			{"id": "phone_hand", "dur": 3.8, "gap": 0.25},
			{"id": "fan_face", "dur": 2.0, "gap": 0.30},
			{"id": "chat_left", "dur": 2.1, "gap": 0.30},
		],
	},
	"philanthropist": {
		"label": "慈善家", "greet": "big", "greet_time": 2.1, "delay": 2.55, "speed": 1.30, "stride": 5.0,
		"swing": 0.76, "bob": 0.028, "lean": 0.055, "sway": 0.125, "lift": 0.95,
		"pull_hands": 2, "chair_rot": 0.11, "accent": Color(0.96, 0.42, 0.52), "fan_boost": false,
		"actions": [
			{"id": "phone_hand", "dur": 4.2, "gap": 0.25},
			{"id": "chat_left", "dur": 2.4, "gap": 0.25},
			{"id": "phone_desk", "dur": 2.4, "gap": 0.30},
			{"id": "phone_hand", "dur": 3.6, "gap": 0.25},
			{"id": "headset", "dur": 2.4, "gap": 0.30},
			{"id": "fan_face", "dur": 2.0, "gap": 0.30},
			{"id": "chat_right", "dur": 2.4, "gap": 0.25},
		],
	},
	"hunter": {
		"label": "监管者", "greet": "boss", "greet_time": 2.15, "delay": 3.45, "speed": 1.18, "stride": 4.7,
		"swing": 0.42, "bob": 0.014, "lean": 0.080, "sway": 0.165, "lift": 0.72,
		"pull_hands": 1, "chair_rot": -0.18, "accent": Color(1.0, 0.36, 0.24), "fan_boost": false,
		"actions": [
			{"id": "phone_hand", "dur": 3.8, "gap": 0.30},
			{"id": "adjust_device", "dur": 2.6, "gap": 0.30},
			{"id": "lean_back", "dur": 2.2, "gap": 0.30},
			{"id": "phone_hand", "dur": 3.2, "gap": 0.30},
			{"id": "phone_desk", "dur": 2.4, "gap": 0.30},
			{"id": "stretch", "dur": 2.0, "gap": 0.35},
			{"id": "chat_left", "dur": 2.2, "gap": 0.30},
		],
	},
}

# ---- 外部配置 ----
var role := "survivor"
var style := "garden"
var display_name := ""
var slot := 0
var target_height := 1.85
var model_root := ""
var model_type_dir := "survivors"
var model_name := ""
var seat_pos := Vector3.ZERO       # 椅子世界位置（y = 地板高度）
var seat_yaw := 0.0                # 椅子朝向（+Z 绕 Y 旋转）
var chair_node: Node3D
var chair_home_xf := Transform3D.IDENTITY
var greet_point := Vector3.ZERO
var entry_points: Array = []
var approach_points: Array = []
var phone_world := Vector3.ZERO
var fan_world := Vector3.ZERO
var props_ref: Node3D = null
var ui_tex: Texture2D

# ---- 状态 ----
var state: int = St.WAITING
var ready_ok := false
var profile: Dictionary = {}
var _t := 0.0
var _state_t := 0.0
var _delay := 0.0
var _ground_y := 1.08
var _hscale := 1.0
var _sit_drop_m := 0.20
var _pull_dist := 0.30
var _visual_h := 1.72
var _visual_w := 0.60
var _stand_pelvis_h := 0.86
var _hip_r := 0.085
var _thigh_len := 0.36
var _shin_len := 0.42
var _seat_world_y := 1.646
var _seat_world_z := 0.027
var _sit_back := 0.13
var _hip_flex := -1.35
var _knee_bend_v := 0.0
var _pull_off := Vector2(0.0, -1.0)   # 椅子→拉椅站位 的水平方向（单位）
var _wait_spot := Vector3.ZERO       # 等待“拉椅区”令牌的位置（非令牌时停在这里）
var _zone: Dictionary = {}           # 共享互斥：{"busy": actor, "queue": [...]}
var _zone_granted := false
var _side_sign := 1.0
var _seat_dir := Vector3(0, 0, 1)
var _seat_right := Vector3(1, 0, 0)
var _c_home := Vector3.ZERO
var _c_pulled := Vector3.ZERO
var _c_final := Vector3.ZERO
var _p_stand := Vector3.ZERO
var _p_pulled := Vector3.ZERO
var _chair_cur := Vector3.ZERO
var _chair_yaw_cur := 0.0
var _sit_w := 0.0
var _root := Vector3.ZERO
var _path: PackedVector3Array = PackedVector3Array()
var _path_i := 1
var _walk_w := 0.0
var _walk_phase := 0.0
var _greet_w := 0.0
var _pull_t := 0.0
var _sit_t := 0.0
var _slide_t := 0.0
var _sliding := false

# 朝向
var _face_az := 0.0     # 模型本地前向在原点时的方位角
var _facing_az := 0.0   # 当前世界朝向方位角
var _target_az := 0.0
var _f_local_xz := Vector3(0, 0, 1)
var _ax_fwd := Vector3(0.0, 0.0, 1.0)   # 语义“前”在骨架本地空间的方向
var _ax_left := Vector3(-1.0, 0.0, 0.0) # 语义“左”
var _ax_up := Vector3(0.0, 1.0, 0.0)    # 语义“上”

# 模型/骨骼
var inst: Node3D
var skel: Skeleton3D
var ap: AnimationPlayer
var _bone := {}
var _parents: PackedInt32Array = PackedInt32Array()
var _bpos: Array = []
var _brot: Array = []
var _bscale: Array = []
var _bg_basis: Array = []
var _pelvis_idx := 0
var _short_names: PackedStringArray = PackedStringArray()
var _unit_m := 0.1
var _no_head_bone := false          # 部分模型没有 Head 骨（头绑在 Neck 上），用 Neck 代偿
# 配件骨架（武器/针筒/道具等独立小骨架）：挂到主骨架最近骨上并逐帧同步，修“武器悬空”
var _acc_nodes: Array = []
var _acc_anchor: PackedInt32Array = PackedInt32Array()
var _acc_local: Array = []
# 主骨架内部“游离根骨”（如律师的黑书 Bone001、慈善家的道具 Bone0031111）：没有父骨、不跟手，单独挂到最近骨
var _accb_root: Array = []
var _accb_anchor: Array = []
var _accb_rel: Array = []
var _accb_skip := {}
var _accb_visual: Array = []    # 用于“视觉中心贴到手上”的偏移（世界坐标中心 - 根骨世界位置）
# 姿态低通平滑：状态切换/步态切换时骨骼旋转不硬跳
var _cur_q: Array = []
var _smooth_ready := false
var _dt_frame := 0.016
var _topo: PackedInt32Array = PackedInt32Array()

# 坐姿/动作
var _seat_base: Dictionary = {}
var _actions: Array = []
var _act_idx := 0
var _act_t := 0.0
var _act_info: Dictionary = {}
var _hand_phone: Node3D
var _phone_w := 0.0
var _phone_target := 0.0
var _headset: Node3D
var _headset_scale := 1.0
var _headset_w := 0.0
var _fan_spin := 1.0
var _emit_ready := false


func setup(cfg: Dictionary) -> bool:
	role = String(cfg.get("role", "survivor"))
	style = String(cfg.get("style", "garden"))
	slot = int(cfg.get("slot", 0))
	target_height = float(cfg.get("target_height", 1.85))
	model_root = String(cfg.get("model_root", ""))
	model_type_dir = String(cfg.get("model_type_dir", "survivors"))
	model_name = _clean_name(String(cfg.get("model_name", "")))
	display_name = String(cfg.get("display_name", model_name))
	seat_pos = cfg.get("seat_pos", Vector3.ZERO)
	seat_yaw = float(cfg.get("seat_yaw", 0.0))
	chair_node = cfg.get("chair_node", null)
	chair_home_xf = cfg.get("chair_home_xf", Transform3D.IDENTITY)
	greet_point = cfg.get("greet_point", Vector3.ZERO)
	entry_points = cfg.get("entry_points", [])
	approach_points = cfg.get("approach_points", [])
	phone_world = cfg.get("phone_world", Vector3.ZERO)
	fan_world = cfg.get("fan_world", Vector3.ZERO)
	props_ref = cfg.get("props", null)
	ui_tex = cfg.get("ui_tex", null)
	profile = PROFILES.get(style, PROFILES["garden"])
	_actions = profile.get("actions", [])
	_hscale = target_height / 1.85
	_ground_y = seat_pos.y
	_side_sign = 1.0 if slot % 2 == 0 else -1.0
	_seat_dir = Vector3(sin(seat_yaw), 0.0, cos(seat_yaw)).normalized()
	_seat_right = UP.cross(_seat_dir).normalized()
	_c_home = Vector3(seat_pos.x, _ground_y, seat_pos.z)
	_chair_cur = _c_home
	_chair_yaw_cur = chair_home_xf.basis.get_euler().y
	var _seat_back_cfg := float(cfg.get("seat_back", -1.0))
	var _desk_edge := float(cfg.get("desk_edge", 0.44))
	var _stand_lat := float(cfg.get("stand_lat", 0.0))
	_zone = cfg.get("chair_zone", {})
	_zone_granted = false
	var wcfg: Vector3 = cfg.get("wait_spot", Vector3.ZERO)
	_wait_spot = Vector3(wcfg.x, _ground_y, wcfg.z) if wcfg.length_squared() > 0.0001 else Vector3.INF
	var poff: Vector2 = cfg.get("pull_off", Vector2.ZERO)
	if poff.length_squared() > 0.0001:
		_pull_off = poff.normalized()
	elif _seat_dir.length_squared() > 0.0001:
		_pull_off = Vector2(-_seat_dir.x, -_seat_dir.z).normalized()
	_delay = float(profile.get("delay", 0.0))
	_act_idx = slot % maxi(1, _actions.size())
	_act_t = 0.0
	_act_info = _actions[_act_idx] if not _actions.is_empty() else {}
	visible = false
	position = Vector3.ZERO
	scale = Vector3.ONE

	var ok: bool = await _load_model()
	if not ok:
		return false
	# ---- 坐姿/椅子几何（依赖真实骨架尺寸，必须在模型量完身高之后算）----
	var seat_surf: Dictionary = ModelFit.seat_surface(chair_node)
	var seat_local := Vector3(0.0, float(seat_surf["y"]), float(seat_surf["z"]))
	var seat_world: Vector3 = chair_home_xf * seat_local if chair_node != null else Vector3(seat_pos.x, _ground_y + 0.566, seat_pos.z + 0.027)
	_seat_world_y = seat_world.y
	_seat_world_z = seat_world.z
	_hip_r = 0.082 * (target_height / 1.72)
	if role == "hunter":
		_hip_r = 0.094 * (target_height / 1.78)
	# 大腿长（髋→膝，米，已含缩放）与小腿长（膝→踝）
	var ti: int = _bone.get("L Thigh", -1)
	var ci: int = _bone.get("L Calf", -1)
	var fi: int = _bone.get("L Foot", -1)
	if ti >= 0 and ci >= 0:
		var wp1: Vector3 = skel.global_transform * skel.get_bone_global_pose(ti).origin
		var wp2: Vector3 = skel.global_transform * skel.get_bone_global_pose(ci).origin
		_thigh_len = wp1.distance_to(wp2)
		if fi >= 0:
			var wp3: Vector3 = skel.global_transform * skel.get_bone_global_pose(fi).origin
			_shin_len = maxf(0.22, wp2.distance_to(wp3))
	# 椅子要往后拉多少：让膝盖+大腿不要伸进桌面（四把椅子离桌沿距离不同）
	if _seat_back_cfg >= 0.0:
		_sit_back = _seat_back_cfg
	else:
		_sit_back = clampf((_thigh_len * 0.88 + 0.125) - _desk_edge, 0.06, 0.50)
	_pull_dist = maxf(0.30, _sit_back + 0.14)
	# 拉椅/落座沿“椅子→站位”方向（每个工位按相邻椅子手工给了错开角度，4 把椅子不再挤在同一条线上）
	var back3 := Vector3(_pull_off.x, 0.0, _pull_off.y).normalized()
	_c_final = _c_home - _seat_dir * _sit_back
	_c_pulled = _c_home + back3 * _pull_dist + _seat_right * (0.03 * _side_sign)
	# 站立/拉椅：站在椅背后方（可带横向偏移避开相邻椅子）
	_p_stand = _c_home + back3 * 0.68 + _seat_right * (_stand_lat * 0.35)
	_p_pulled = _p_stand + back3 * (_pull_dist + 0.08)
	_sit_ctrl = _c_pulled + _seat_right * (0.42 * _side_sign) - back3 * 0.05 + UP * 0.14
	# 落座高度：骨盆（Hips）正好落在坐垫上缘 + 髋部厚度
	var pelvis_target_above_ground := (_seat_world_y - _ground_y) + _hip_r
	_sit_drop_m = maxf(0.01, _stand_pelvis_h - pelvis_target_above_ground)
	# 坐姿腿角度依赖椅子高度/腿长（真实骨架量完才能算）：大腿接近水平、小腿垂到地面
	_seat_base = _build_seated_base()
	print("[actor %s] fit h=%.2f vis_w=%.2f pelvis=%.3f seat_y=%.3f seat_back=%.2f pull=%.2f thigh=%.2f shin=%.2f hip_flex=%.2f beta=%.2f drop=%.3f stand=(%.2f,%.2f) pull_off=(%.2f,%.2f)" % [
		display_name, _visual_h, _visual_w, _stand_pelvis_h, _seat_world_y, _sit_back, _pull_dist, _thigh_len, _shin_len, _hip_flex, _knee_bend_v, _sit_drop_m, _p_stand.x, _p_stand.z, _pull_off.x, _pull_off.y])
	# 起点
	var start_pt: Vector3 = _ground_y_vec(entry_points[0]) if not entry_points.is_empty() else _ground_y_vec(_p_stand)
	_root = start_pt
	position = _root
	state = St.WAITING
	_state_t = 0.0
	ready_ok = true
	return true


func _ground_y_vec(p: Vector3) -> Vector3:
	return Vector3(p.x, _ground_y, p.z)


func _load_model() -> bool:
	if model_name == "" or model_root == "":
		return false
	var dir := model_root.path_join(model_type_dir).path_join(model_name)
	var path := dir.path_join(model_name + ".gltf")
	if not FileAccess.file_exists(path):
		path = dir.path_join(model_name + ".glb")
	if not FileAccess.file_exists(path):
		push_warning("[actor] 找不到模型: %s" % path)
		return false
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	var err := doc.append_from_file(path, st, 0, dir)
	if err != OK:
		push_warning("[actor] 模型解析失败 %s err=%d" % [path, err])
		return false
	inst = doc.generate_scene(st) as Node3D
	if inst == null:
		return false
	add_child(inst)
	ap = null
	for apn in inst.find_children("*", "AnimationPlayer", true, false):
		ap = apn as AnimationPlayer
		break
	skel = null
	for skn in inst.find_children("*", "Skeleton3D", true, false):
		var s := skn as Skeleton3D
		if skel == null or s.get_bone_count() > skel.get_bone_count():
			skel = s
	if skel == null:
		push_warning("[actor] 模型无骨架: %s" % path)
		return false
	var base_anim := ""
	if ap != null and not ap.get_animation_list().is_empty():
		# 有的模型列表第一段是只有 1~2 条轨道的 Footsteps 片段（如舞女/盲女/杰克/教授），
		# 拿它当基准姿态会停在 T-pose、显得“没有动画”。选轨道最多且时长正常的动画当基准
		var best_tracks := -1
		var best_len := 0.0
		for an in ap.get_animation_list():
			var a2 := ap.get_animation(an)
			if a2 == null or a2.length < 0.3:
				continue
			var tr := a2.get_track_count()
			if tr > best_tracks or (tr == best_tracks and a2.length > best_len):
				best_tracks = tr
				best_len = a2.length
				base_anim = String(an)
		if base_anim == "":
			base_anim = String(ap.get_animation_list()[0])
		var a := ap.get_animation(base_anim)
		if a != null:
			a.loop_mode = Animation.LOOP_LINEAR
		ap.play(base_anim)
		ap.seek(minf(0.42, maxf(0.05, a.length * 0.06)), true)
	# 等姿态与蒙皮生效，再按骨架世界包围盒量身高（这批 gltf 顶点在骨空间，不能按 mesh AABB 量）
	for _i in 4:
		await get_tree().process_frame
	# 真实渲染包围盒（CPU 蒙皮采样）：只量绑定在主骨架上的网格（配件小骨架的武器/道具不算进身高体型）
	var vb: Dictionary = ModelFit.visual_bounds(inst, skel, 3, true)
	var bb_min: Vector3
	var bb_max: Vector3
	if vb.is_empty() or (vb["max"] as Vector3).y - (vb["min"] as Vector3).y < 0.05:
		var bnd: Dictionary = ModelFit.bone_bounds(skel)
		if bnd.is_empty():
			return false
		bb_min = bnd["min"]
		bb_max = bnd["max"]
		# 骨头包围盒不含头顶/鞋底，补一圈余量作为退路
		var pad: float = (bb_max.y - bb_min.y) * 0.08
		bb_min.y -= pad
		bb_max.y += pad
	else:
		bb_min = vb["min"]
		bb_max = vb["max"]
	var vis_h: float = bb_max.y - bb_min.y
	if vis_h < 0.03:
		return false
	var s_fit: float = target_height / vis_h
	# 骨盆对准原点 xz，鞋底对准 y=0：转身、坐椅都以骨盆为基准，不再偏移
	var pelvis_w := Vector3.ZERO
	var pi: int = _find_bone_key(skel, "Pelvis")
	if pi >= 0:
		pelvis_w = skel.global_transform * skel.get_bone_global_pose(pi).origin
	inst.position = Vector3(-pelvis_w.x, -bb_min.y, -pelvis_w.z)
	scale = Vector3(s_fit, s_fit, s_fit)
	_visual_h = target_height
	_visual_w = (bb_max.x - bb_min.x) * s_fit
	_stand_pelvis_h = (pelvis_w.y - bb_min.y) * s_fit
	await get_tree().process_frame
	# 朝向校准：用“脚尖 - 脚跟”的水平方向作为角色真实前方（不依赖各模型不同的骨架本地轴向）
	var fw := Vector3.ZERO
	var cnt := 0
	var sb := skel.global_transform.basis
	for side in ["L", "R"]:
		var ti: int = _find_bone_key(skel, side + " Toe0")
		var fi: int = _find_bone_key(skel, side + " Foot")
		if ti >= 0 and fi >= 0:
			var tw: Vector3 = skel.global_transform * skel.get_bone_global_pose(ti).origin
			var aw: Vector3 = skel.global_transform * skel.get_bone_global_pose(fi).origin
			var d := tw - aw
			d.y = 0.0
			if d.length() > 0.004:
				fw += d.normalized()
				cnt += 1
	if cnt == 0:
		# 退路：左右肩连线给出左侧，前方 = 左 × 上
		var li: int = _find_bone_key(skel, "L Clavicle")
		var ri: int = _find_bone_key(skel, "R Clavicle")
		if li >= 0 and ri >= 0:
			var lw: Vector3 = (skel.global_transform * skel.get_bone_global_pose(li).origin) - (skel.global_transform * skel.get_bone_global_pose(ri).origin)
			lw.y = 0.0
			if lw.length() > 0.004:
				fw = lw.normalized().cross(Vector3.UP)
	if fw.length() < 0.001:
		fw = Vector3(0, 0, 1)
	fw = fw.normalized()
	_f_local_xz = fw
	_face_az = atan2(fw.x, fw.z)
	_facing_az = _face_az
	_target_az = _face_az
	_unit_m = skel.global_transform.basis.x.length()
	# 语义坐标轴在“骨架本地空间”里的方向（每个模型可能不同，按脚尖方向实时算）
	_ax_fwd = (sb.inverse() * fw).normalized()
	_ax_up = (sb.inverse() * Vector3.UP).normalized()
	_ax_left = _ax_up.cross(_ax_fwd).normalized()

	# 骨骼索引（短名）
	var n := skel.get_bone_count()
	_bone.clear()
	_parents.resize(n)
	_bpos.resize(n)
	_brot.resize(n)
	_bscale.resize(n)
	_bg_basis.resize(n)
	_short_names.resize(n)
	_cur_q.clear()
	_smooth_ready = false
	for i in range(n):
		var bn := skel.get_bone_name(i)
		_parents[i] = skel.get_bone_parent(i)
		_bpos[i] = skel.get_bone_pose_position(i)
		_brot[i] = skel.get_bone_pose_rotation(i)
		_bscale[i] = skel.get_bone_pose_scale(i)
		_bg_basis[i] = skel.get_bone_global_pose(i).basis.orthonormalized()
		var key := _norm_bone(bn)
		if key == "" or key == "biped":
			key = "__root"
		_short_names[i] = key
		if not _bone.has(key):
			_bone[key] = i
		if key == "Pelvis":
			_pelvis_idx = i
	if not _bone.has("Pelvis"):
		_pelvis_idx = 0
	# 没有 Head 骨的模型（头绑在 Neck 上）用 Neck 代偿头部旋转
	_no_head_bone = not _bone.has("Head")
	if _no_head_bone and _bone.has("Neck"):
		_bone["Head"] = _bone["Neck"]
	if ap != null:
		ap.stop()
	# 拓扑顺序：父骨先于子骨（用于姿态继承/平滑）
	_topo.clear()
	var done: Array = []
	done.resize(n)
	done.fill(false)
	var remaining := n
	while remaining > 0:
		var progressed := false
		for i in range(n):
			if done[i]:
				continue
			var p := _parents[i]
			if p < 0 or bool(done[p]):
				_topo.append(i)
				done[i] = true
				remaining -= 1
				progressed = true
		if not progressed:
			for i in range(n):
				if not done[i]:
					_topo.append(i)
					done[i] = true
					remaining -= 1
			break
	# 初始把基础姿态写回，随后每帧由 _apply_pose 接管
	for i in range(n):
		skel.set_bone_pose_position(i, _bpos[i])
		skel.set_bone_pose_rotation(i, _brot[i])
		skel.set_bone_pose_scale(i, _bscale[i])
	# 把武器/道具等“独立小骨架”挂到主骨架最近骨骼上（否则姿势一变就悬空）
	_setup_accessories()
	print("[actor] rig %s/%s face_az=%.1f deg fwd_local=%s axes(f=%s l=%s u=%s) h=%.2f vis_h=%.2f unit=%.4f bones=%d" % [
		model_type_dir, model_name, rad_to_deg(_face_az), str(_f_local_xz.snapped(Vector3.ONE * 0.01)),
		str(_ax_fwd.snapped(Vector3.ONE * 0.01)), str(_ax_left.snapped(Vector3.ONE * 0.01)), str(_ax_up.snapped(Vector3.ONE * 0.01)),
		target_height, vis_h * s_fit, _unit_m, n])
	# 手持手机：挂在舞台根下（不继承人物缩放）
	if ui_tex != null:
		_hand_phone = preload("res://scripts/desk_props.gd").build_handheld_phone(ui_tex, profile.get("accent", Color(0.3, 0.8, 1.0)))
		get_parent().add_child(_hand_phone)
		_hand_phone.visible = false
	# 电竞耳麦：进场即佩戴，逐帧跟随头部
	_headset_scale = clampf(target_height / 1.72, 0.9, 1.15)
	_headset = preload("res://scripts/desk_props.gd").build_headset(profile.get("accent", Color(0.3, 0.8, 1.0)))
	get_parent().add_child(_headset)
	_headset.visible = false
	_delay = float(profile.get("delay", 0.0))
	return true


static func _measure_pose(node: Node3D) -> AABB:
	var box := AABB()
	var has := false
	for sk in node.find_children("*", "Skeleton3D", true, false):
		var s := sk as Skeleton3D
		if s.get_bone_count() < 3:
			continue
		for bi in range(s.get_bone_count()):
			var wp: Vector3 = s.global_transform * s.get_bone_global_pose(bi).origin
			var b := AABB(wp, Vector3.ZERO)
			box = b if not has else box.merge(b)
			has = true
	if not has:
		for mi in node.find_children("*", "MeshInstance3D", true, false):
			var m := mi as MeshInstance3D
			if m.mesh == null:
				continue
			var wb: AABB = m.global_transform * m.get_aabb()
			box = wb if not has else box.merge(wb)
			has = true
	return box


## 不同来源的角色骨骼名会把空格转义成 FBXASC032（如 bipedFBXASC032Pelvis）或换成 _ / -；
## 还有 Biped / Bip001 / Bip002 / biped01 / B_biped 等前缀/大小写差异，统一归一化成 “L Thigh” 这类短名
static func _norm_bone(bn: String) -> String:
	var s := bn.replace("FBXASC032", " ").strip_edges()
	s = s.replace("_", " ").replace("-", " ").replace(".", " ")
	var parts := s.split(" ", false)
	while not parts.is_empty():
		var t := String(parts[0]).to_lower()
		if t.begins_with("biped") or t.begins_with("bip0") or t.begins_with("bip1") or t.begins_with("bip2") or t == "bip":
			parts.remove_at(0)
			continue
		if t == "b" and parts.size() > 2:
			parts.remove_at(0)
			continue
		break
	return " ".join(parts).strip_edges()


static func _find_bone_key(sk: Skeleton3D, key: String) -> int:
	for i in range(sk.get_bone_count()):
		if _norm_bone(sk.get_bone_name(i)) == key:
			return i
	return -1


static func _clean_name(n: String) -> String:
	var s := n.strip_edges()
	const Q := "\"'\u201c\u201d\u2018\u2019"
	while s.length() > 0 and Q.contains(s[0]):
		s = s.substr(1)
	while s.length() > 0 and Q.contains(s[s.length() - 1]):
		s = s.substr(0, s.length() - 1)
	return s.strip_edges()


# ================================================================ 更新主循环
func _process(delta: float) -> void:
	if not ready_ok:
		return
	_dt_frame = clampf(delta, 0.001, 0.05)
	_t += delta
	_state_t += delta
	_phone_target = 0.0
	_fan_spin = 1.0
	# 耳机：入座（SIT/SEATED）后才戴上，其余状态收起
	_headset_w = move_toward(_headset_w, 1.0 if state >= St.SIT else 0.0, delta * 2.2)
	match state:
		St.WAITING:
			if _t >= _delay:
				_begin_enter()
			else:
				return
		St.ENTER:
			_update_walk_to_greet(delta)
		St.GREET:
			_update_greet(delta)
		St.TO_CHAIR:
			_update_walk_to_chair(delta)
		St.CHAIR_PULL:
			_update_chair_pull(delta)
		St.SIT:
			_update_sit(delta)
		St.SEATED:
			_update_seated(delta)


func _begin_enter() -> void:
	visible = true
	state = St.ENTER
	_state_t = 0.0
	_zone_granted = false
	_path = PackedVector3Array()
	for p in entry_points:
		_path.append(_ground_y_vec(p))
	_path.append(_ground_y_vec(greet_point))
	_path_i = 1
	_root = _path[0]
	position = _root
	_walk_w = 0.0
	_walk_phase = 0.0
	if _path.size() > 1:
		_set_facing_dir(_path[1] - _path[0], true)
	emit_signal("actor_event", "enter", self)


func _advance_path(delta: float, stop_idx: int = -1) -> bool:
	var spd: float = float(profile.get("speed", 1.35)) * lerpf(0.55, 1.0, clampf(_state_t / 0.34, 0.0, 1.0))
	var budget := spd * delta
	var moved := 0.0
	var arrived := false
	while budget > 0.0 and _path_i < _path.size():
		var target := _path[_path_i]
		var d := target - _root
		d.y = 0.0
		var dist := d.length()
		if dist <= budget or dist < 0.015:
			_root = Vector3(target.x, _ground_y, target.z)
			moved += dist
			_path_i += 1
			budget -= dist
			if stop_idx >= 0 and _path_i > stop_idx:
				break
			if _path_i >= _path.size():
				arrived = true
				break
		else:
			var dir := d / dist
			_root += dir * budget
			_root.y = _ground_y
			moved += budget
			budget = 0.0
			_set_facing_dir(dir, false)
			break
	# 步频与实际走过的距离绑定，起步/到达时不会“原地蹭步”
	_walk_phase += (moved + (0.35 * spd * delta if arrived else 0.0)) * float(profile.get("stride", 5.1))
	position = _root
	return arrived


## ---- 拉椅区互斥（跨角色共享的 coordinator）----
func _request_chair_zone() -> bool:
	if _zone.is_empty():
		return true
	var q: Array = _zone.get("queue", [])
	# 清理已失效的排队者
	while not q.is_empty() and (q[0] == null or not is_instance_valid(q[0])):
		q.pop_front()
	var busy = _zone.get("busy", null)
	if busy != null and not is_instance_valid(busy):
		busy = null
		_zone["busy"] = null
	if busy == null:
		if not q.is_empty() and q[0] != self:
			_zone["queue"] = q
			return false
		if not q.is_empty():
			q.pop_front()
		_zone["queue"] = q
		_zone["busy"] = self
		return true
	if busy == self:
		return true
	if not q.has(self):
		q.append(self)
	_zone["queue"] = q
	return false


func _release_chair_zone() -> void:
	if _zone.is_empty():
		return
	if _zone.get("busy") == self:
		_zone["busy"] = null
	var q: Array = _zone.get("queue", [])
	q.erase(self)
	_zone["queue"] = q


## 等待令牌时的自然站姿：停下脚步、小呼吸、抬头看前方（不木僵）
func _hold_zone_wait(delta: float) -> void:
	_walk_w = move_toward(_walk_w, 0.0, delta * 4.5)
	_update_facing(delta, 7.0)
	var rots := _walk_rots(_walk_phase, _walk_w)
	rots = _compose_extra(rots, {"Spine": _qz(0.018 * sin(_t * 0.8 + float(slot)))})
	rots["Head"] = _qz(0.05 * sin(_t * 0.6 + float(slot) * 1.7)) * _qy(0.07 * sin(_t * 0.35 + float(slot)))
	var sw := 0.012 * sin(_t * 1.5 + float(slot) * 1.3) * (1.0 - _walk_w)
	_finalize_pose(rots, Vector3(0.0, 0.0, sw), 0.0)


func budget_stub(speed: float, delta: float) -> float:
	return speed * delta * float(profile.get("stride", 5.1))


func _update_walk_to_greet(delta: float) -> void:
	var arrived := _advance_path(delta)
	_walk_w = move_toward(_walk_w, 0.0 if arrived else 1.0, delta * 4.5)
	_update_facing(delta, 7.5)
	if arrived:
		state = St.GREET
		_state_t = 0.0
		_greet_w = 0.0
		_set_facing_az(0.06 * sin(float(slot) * 1.7), false)  # 面向观众/主摄像机
		emit_signal("actor_event", "greet", self)
		return
	var rots := _walk_rots(_walk_phase, _walk_w)
	# 快走到观众前 1.4m 就提前把手抬起来（先半举、进场后接满幅挥手），入场与打招呼之间不再"走完才突然抬手"
	if _path_i == _path.size() - 1 and _walk_w > 0.25:
		var drem := (_path[_path_i] - _root).length()
		var pre := smoothstep(1.45, 0.45, drem) * 0.72 * _walk_w
		if pre > 0.01:
			var grots := _greet_rots(String(profile.get("greet", "grace")), 0.45, float(profile.get("greet_time", 1.9)))
			rots = _mix_rots(rots, grots, pre)
	var bob := absf(sin(_walk_phase)) * float(profile.get("bob", 0.022)) * _walk_w
	_finalize_pose(rots, Vector3(0.0, 0.0, bob), 0.0)


func _update_greet(delta: float) -> void:
	var dur := float(profile.get("greet_time", 1.9))
	var t := _state_t
	_advance_path(0.0)
	_walk_w = move_toward(_walk_w, 0.0, delta * 5.0)
	_greet_w = move_toward(_greet_w, 1.0, delta * 4.2)
	if t > dur - 0.28:
		_greet_w = move_toward(_greet_w, 0.0, delta * 5.5)
	_update_facing(delta, 8.0)
	var wrots := _walk_rots(_walk_phase, _walk_w)
	var grots := _greet_rots(String(profile.get("greet", "grace")), t, dur)
	# 走路与打招呼只在现实重叠时混合（正常情况走路权重已趋近 0）
	var rots := _mix_rots(wrots, grots, maxf(_walk_w, _greet_w))
	# 打招呼时保留一点脚步小碎步/重心摆动
	var bounce := 0.0
	if String(profile.get("greet", "")) in ["both", "big"]:
		bounce = abs(sin(t * 9.5)) * 0.035 * _greet_w
	var sway := Vector3(0.0, sin(t * 2.2 + float(slot)) * 0.018 * _greet_w, bounce)
	if t >= dur:
		state = St.TO_CHAIR
		_state_t = 0.0
		_greet_w = 0.0
		_zone_granted = false
		_path = PackedVector3Array()
		for p in approach_points:
			_path.append(_ground_y_vec(p))
		_path.append(_p_stand)
		# 去掉离当前位置太近的导航点（保留等待位，最后一段前面还要排队拿令牌）
		while _path.size() > 2 and (_path[0] - _root).length() < 0.25:
			_path.remove_at(0)
		if _path.size() <= 1:
			_path.append(_p_stand)
		_path_i = 1
		_set_facing_dir(_path[_path_i] - _root, false)
		return
	_finalize_pose(rots, sway, 0.0)


func _update_walk_to_chair(delta: float) -> void:
	if _path.size() <= 1:
		if not _zone_granted:
			if not _request_chair_zone():
				_set_facing_az(seat_yaw, false)
				_hold_zone_wait(delta)
				return
			_zone_granted = true
		_arrive_at_chair_stand()
		return
	var stop_idx := _path.size() - 2   # 最后一个 approach 点 = 等待位
	if not _zone_granted:
		var reached_wait := _path_i > stop_idx
		if not reached_wait and _wait_spot != Vector3.INF and (_root - _wait_spot).length() < 0.28:
			reached_wait = true
		if reached_wait:
			# 拉椅区一次只进一人：排队等令牌，拿到才走向椅后
			if _request_chair_zone():
				_zone_granted = true
			else:
				_set_facing_az(seat_yaw, false)
				_hold_zone_wait(delta)
				return
	var arrived := _advance_path(delta, stop_idx if not _zone_granted else -1)
	_walk_w = move_toward(_walk_w, 0.0 if arrived else 1.0, delta * 4.5)
	_update_facing(delta, 7.5)
	if arrived:
		_arrive_at_chair_stand()
		return
	var rots := _walk_rots(_walk_phase, _walk_w)
	# 刚和观众打完招呼转身走向椅子：头先往回看一眼观众席再转回来（入场到入座的过渡更有人味，不僵硬）
	if _state_t < 1.3 and _walk_w > 0.2:
		var lb := (1.0 - smoothstep(0.25, 1.25, _state_t)) * _walk_w
		var hq: Quaternion = rots.get("Head", Quaternion.IDENTITY)
		rots["Head"] = hq * _qz(0.26 * lb) * _qy(-0.03 * lb)
		var nq: Quaternion = rots.get("Neck", Quaternion.IDENTITY)
		rots["Neck"] = nq * _qz(0.10 * lb)
	var bob := absf(sin(_walk_phase)) * float(profile.get("bob", 0.022)) * _walk_w
	_finalize_pose(rots, Vector3(0.0, 0.0, bob), 0.0)


func _arrive_at_chair_stand() -> void:
	state = St.CHAIR_PULL
	_state_t = 0.0
	_pull_t = 0.0
	_walk_w = 0.0
	_set_facing_az(seat_yaw, true)
	_root = _p_stand
	position = _root
	emit_signal("actor_event", "pull", self)


func _update_chair_pull(delta: float) -> void:
	var dur := 2.4
	_pull_t += delta
	var t := clampf(_pull_t / dur, 0.0, 1.0)
	# 椅子拉出进度：先俯身抓椅背，再向后拉，最后松手直身
	var cp := smoothstep(0.20, 0.84, t)
	var yaw_delta := float(profile.get("chair_rot", 0.14)) * _side_sign * cp
	_apply_chair_transform(_c_home.lerp(_c_pulled, cp), yaw_delta)
	_chair_cur = _c_home.lerp(_c_pulled, cp)
	_chair_yaw_cur = chair_home_xf.basis.get_euler().y + yaw_delta
	_root = _p_stand.lerp(_p_pulled, cp)
	_root.y = _ground_y
	position = _root
	_set_facing_az(seat_yaw, true)
	# 姿态：俯身 → 用力后仰/后撤 → 起身
	var reach := smoothstep(0.0, 0.20, t) * (1.0 - smoothstep(0.84, 1.0, t))
	var pulling := smoothstep(0.22, 0.45, t) * (1.0 - smoothstep(0.80, 1.0, t))
	var lean := 0.38 * reach - 0.10 * pulling + 0.05 * sin(t * 14.0) * pulling
	var crouch := 0.10 * reach + 0.06 * pulling
	var rots := {}
	rots["Spine"] = _qy(lean * 0.55)
	rots["Spine1"] = _qy(lean * 0.50)
	rots["Spine2"] = _qy(lean * 0.30)
	rots["Neck"] = _qy(0.10 * reach)
	rots["Head"] = _qy(0.14 * reach)
	# 抓椅背：双手向前下方伸
	rots["R UpperArm"] = _qy(-0.72 * reach) * _qx(0.18 * reach)
	rots["R Forearm"] = _qy(-0.62 * reach)
	rots["R Hand"] = _qy(-0.25 * reach)
	var two := int(profile.get("pull_hands", 2)) >= 2
	var lw := 1.0 if two else 0.45
	rots["L UpperArm"] = _qy(-0.70 * reach * lw) * _qx(-0.16 * reach * lw)
	rots["L Forearm"] = _qy(-0.60 * reach * lw)
	rots["L Hand"] = _qy(-0.22 * reach * lw)
	# 腿：微微下蹲 + 小碎步
	rots["L Thigh"] = _qy(-0.20 * crouch - 0.10 * pulling * 0.35)
	rots["R Thigh"] = _qy(-0.20 * crouch + 0.10 * pulling * 0.35)
	rots["L Calf"] = _qy(0.42 * (crouch + pulling * 0.4))
	rots["R Calf"] = _qy(0.42 * (crouch + pulling * 0.4))
	rots["L Foot"] = _qy(-0.14 * crouch)
	rots["R Foot"] = _qy(-0.14 * crouch)
	# 手臂搭在椅背上时的抖动
	rots["R Forearm"] = rots["R Forearm"] * _qy(0.05 * sin(t * 18.0) * pulling)
	_finalize_pose(rots, Vector3(0.0, 0.0, -0.07 * (crouch + pulling)), _sit_w)
	if _pull_t >= dur:
		state = St.SIT
		_state_t = 0.0
		_sit_t = 0.0
		_sliding = false
		_sit_origin = _root


var _sit_origin := Vector3.ZERO
var _sit_ctrl := Vector3.ZERO


func _update_sit(delta: float) -> void:
	var dur := 0.92
	_sit_t += delta
	var t := clampf(_sit_t / dur, 0.0, 1.0)
	var e := smoothstep(0.0, 1.0, t)
	# 从椅子后方绕到椅面：二次贝塞尔
	var p0 := _sit_origin
	var p1 := _sit_ctrl
	var p2 := _c_pulled
	var q0 := p0.lerp(p1, e)
	var q1 := p1.lerp(p2, e)
	_root = q0.lerp(q1, e)
	_root.y = _ground_y
	position = _root
	_set_facing_az(seat_yaw, true)
	_sit_w = smoothstep(0.08, 0.88, t)
	_apply_chair_transform(_c_pulled, float(profile.get("chair_rot", 0.14)) * _side_sign)
	_chair_cur = _c_pulled
	_chair_yaw_cur = chair_home_xf.basis.get_euler().y + float(profile.get("chair_rot", 0.14)) * _side_sign
	var rots := _mix_rots({}, _seat_base, _sit_w)
	# 坐下过程中身体略前倾再回正
	var settle := sin(clampf(t, 0.0, 1.0) * PI)
	rots["Spine"] = _qy(0.10 * _sit_w + 0.16 * settle)
	rots["Spine1"] = _qy(0.06 * _sit_w + 0.08 * settle)
	rots["Neck"] = _qy(0.06 * _sit_w + 0.10 * settle)
	# 手臂在落座前有几帧还举着（刚松开椅背）
	var release := (1.0 - smoothstep(0.0, 0.45, t))
	if release > 0.01:
		rots["R UpperArm"] = rots["R UpperArm"].slerp(_qy(-0.55), release * 0.6)
		rots["L UpperArm"] = rots["L UpperArm"].slerp(_qy(-0.50), release * 0.6)
	var drop := _sit_drop_m * _sit_w + 0.04 * settle
	_finalize_pose(rots, Vector3(0.02 * _sit_w, 0.0, -drop), _sit_w)
	if t >= 1.0:
		state = St.SEATED
		_state_t = 0.0
		_sliding = true
		_slide_t = 0.0
		_act_t = 0.0
		_root = _c_pulled
		# 人已离开椅后通道：释放“拉椅区”让下一位选手过来（自己继续滑到桌前的 0.5s 不挡路）
		_release_chair_zone()
		emit_signal("actor_event", "seated", self)


func _update_seated(delta: float) -> void:
	# 先让椅子带人往前滑一点（坐到桌前）
	if _sliding:
		_slide_t += delta
		var st := clampf(_slide_t / 0.52, 0.0, 1.0)
		var se := smoothstep(0.0, 1.0, st)
		_chair_cur = _c_pulled.lerp(_c_final, se)
		_chair_yaw_cur = chair_home_xf.basis.get_euler().y + float(profile.get("chair_rot", 0.14)) * _side_sign * (1.0 - 0.55 * se)
		_apply_chair_transform(_chair_cur, _chair_yaw_cur - chair_home_xf.basis.get_euler().y)
		_root = _chair_cur
		_root.y = _ground_y
		position = _root
		_sit_w = 1.0
		# 滑动时略微前倾发力
		var lean := 0.10 * sin(st * PI)
		var rots_s := _seat_base.duplicate()
		rots_s["Spine"] = _qy(0.10 + lean) * _qz(0.0)
		rots_s["Spine1"] = _qy(0.06 + lean * 0.6)
		_finalize_pose(rots_s, Vector3(0.0, 0.0, -_sit_drop_m), 1.0)
		if st >= 1.0:
			_sliding = false
		return

	# 坐稳：动作循环
	_advance_action(delta)
	var act_w := _action_weight()
	var base := _seat_base.duplicate()
	var over := {}
	var act_id := String(_act_info.get("id", ""))
	if act_w > 0.001 and act_id != "":
		var res: Dictionary = _action_pose(act_id, _act_t)
		over = res.get("rots", {})
		_phone_target = float(res.get("phone_hand", 0.0)) * act_w
		_fan_spin = float(res.get("fan_spin", 1.0))
		if props_ref != null and props_ref.has_method("set_spin_scale"):
			props_ref.set_spin_scale(_fan_spin)
	# 基础微动作（呼吸/张望/抖脚/手指），避免“像死人”
	var micro := _idle_micro(_t)
	var merged := _compose_extra(base, micro)
	if act_w > 0.001 and not over.is_empty():
		for k in over.keys():
			var cur: Quaternion = merged.get(k, Quaternion.IDENTITY)
			var tgt: Quaternion = over[k]
			merged[k] = cur.slerp(tgt, clampf(act_w, 0.0, 1.0))
	# 坐下时身体随呼吸略起伏
	var breath := sin(_t * 1.35 + float(slot) * 1.1) * 0.006
	_finalize_pose(merged, Vector3(0.0, 0.0, -_sit_drop_m + breath), 1.0)


func _advance_action(delta: float) -> void:
	if _actions.is_empty():
		return
	_act_t += delta
	var dur := float(_act_info.get("dur", 2.5))
	var gap := float(_act_info.get("gap", 0.3))
	if _act_t >= dur + gap:
		_act_t -= dur + gap
		_act_idx = (_act_idx + 1) % _actions.size()
		_act_info = _actions[_act_idx]
		if props_ref != null and props_ref.has_method("set_spin_scale"):
			props_ref.set_spin_scale(1.0)


func _action_weight() -> float:
	var dur := float(_act_info.get("dur", 2.5))
	var t := _act_t
	if t >= dur:
		return 0.0
	return smoothstep(0.0, 0.32, t) * (1.0 - smoothstep(dur - 0.32, dur, t))


# ================================================================ 椅子
func _apply_chair_transform(center_pos: Vector3, yaw_delta: float) -> void:
	if chair_node == null or not is_instance_valid(chair_node):
		return
	var b := Basis(UP, yaw_delta) * chair_home_xf.basis
	var origin := chair_home_xf.origin + (center_pos - _c_home)
	chair_node.global_transform = Transform3D(b, origin)


func _restore_chair() -> void:
	if chair_node != null and is_instance_valid(chair_node):
		chair_node.global_transform = chair_home_xf


func _exit_tree() -> void:
	_release_chair_zone()
	_restore_chair()
	if _hand_phone != null and is_instance_valid(_hand_phone):
		_hand_phone.queue_free()
	if _headset != null and is_instance_valid(_headset):
		_headset.queue_free()


# ================================================================ 朝向
func _set_facing_dir(dir: Vector3, snap: bool) -> void:
	if dir.length_squared() < 0.0001:
		return
	_set_facing_az(atan2(dir.x, dir.z), snap)


func _set_facing_az(az: float, snap: bool) -> void:
	_target_az = az
	if snap:
		_facing_az = az
		rotation.y = _facing_az - _face_az


func _update_facing(delta: float, rate: float) -> void:
	var d := wrapf(_target_az - _facing_az, -PI, PI)
	_facing_az = wrapf(_facing_az + clampf(d, -rate * delta, rate * delta), -PI, PI)
	rotation.y = _facing_az - _face_az


func get_facing_dir() -> Vector3:
	return Vector3(sin(_facing_az), 0.0, cos(_facing_az))


## 体型越大的角色（监管者/体型宽）特写相机自动退远一些，避免肩膀撑满画面
func camera_distance_scale() -> float:
	return clampf(_visual_w / 0.60, 1.0, 1.28)


## 供导播选择“开阔侧”：镜头从远离邻座的一侧绕，避免被旁边的人挡住
func get_shot_side() -> float:
	match slot:
		0:
			return -1.0
		1:
			return 1.0
		2:
			return 1.0
		3:
			return -1.0
		_:
			return 1.0


func get_focus_world(mode: String = "chest") -> Vector3:
	var drop: float = _sit_drop_m * _sit_w
	var f := get_facing_dir()
	match mode:
		"chair":
			return Vector3(_root.x, _ground_y, _root.z) + UP * (_visual_h * 0.68 - drop) + f * 0.12
		"head":
			return Vector3(_root.x, _ground_y, _root.z) + UP * (_visual_h - 0.10 - drop)
		_:
			return Vector3(_root.x, _ground_y, _root.z) + UP * (_visual_h * 0.70 - drop) + f * 0.04


func is_seated() -> bool:
	return state == St.SEATED


func state_name() -> String:
	return ["WAITING", "ENTER", "GREET", "TO_CHAIR", "CHAIR_PULL", "SIT", "SEATED"][state]


# ================================================================ 姿态基础
# 语义坐标：+X=角色前方，+Y=角色左侧，+Z=上。每个模型的实际本地轴向在 setup 时由脚尖方向算出。
func _qx(a: float) -> Quaternion:
	return Quaternion(_ax_fwd, a)


func _qy(a: float) -> Quaternion:
	return Quaternion(_ax_left, a)


func _qz(a: float) -> Quaternion:
	return Quaternion(_ax_up, a)


func _compose_extra(base: Dictionary, extra: Dictionary) -> Dictionary:
	var out := base.duplicate()
	for k in extra.keys():
		var e: Quaternion = extra[k]
		var b: Quaternion = out.get(k, Quaternion.IDENTITY)
		out[k] = e * b
	return out


func _mix_rots(a: Dictionary, b: Dictionary, w: float) -> Dictionary:
	var out := {}
	var keys := {}
	for k in a.keys():
		keys[k] = true
	for k in b.keys():
		keys[k] = true
	for k in keys.keys():
		var qa: Quaternion = a.get(k, Quaternion.IDENTITY)
		var qb: Quaternion = b.get(k, Quaternion.IDENTITY)
		out[k] = qa.slerp(qb, clampf(w, 0.0, 1.0))
	return out


func _walk_rots(phase: float, w: float) -> Dictionary:
	if w <= 0.001:
		return {}
	var s := sin(phase)
	var c := cos(phase)
	# 每个风格档案的步态差异（摆臂/起伏/前倾/摆胯/抬脚高度）
	var swing := float(profile.get("swing", 0.58))
	var lean := float(profile.get("lean", 0.04))
	var sway := float(profile.get("sway", 0.11))
	var lift := float(profile.get("lift", 0.92))
	var amp := 0.56 * w
	var rots := {}
	# 摆腿：主正弦 + 二次谐波（前摆略快、后摆略缓，摆脱“纯正弦”的机械感）
	var ls := sin(phase) + 0.12 * sin(phase * 2.0 + 0.4)
	# 摆动腿膝屈：cos 半波，用幂次做成“收腿快、伸直缓”的尖峰（更接近真实屈膝时机）
	var l_lift := pow(maxf(0.0, c), 1.35)
	var r_lift := pow(maxf(0.0, -c), 1.35)
	# ----- 下肢：大腿前后摆，摆动腿屈膝抬脚，脚掌滚动 -----
	rots["L Thigh"] = _qy(-amp * ls - lean * w) * _qz(0.05 * w)
	rots["R Thigh"] = _qy(amp * ls - lean * w) * _qz(-0.05 * w)
	rots["L Calf"] = _qy((0.08 + lift * 0.95 * l_lift) * w)
	rots["R Calf"] = _qy((0.08 + lift * 0.95 * r_lift) * w)
	# 脚：摆动相勾脚（背屈防拖地），蹬地相压脚（跖屈）→ 脚跟-脚掌-脚尖滚动更明显
	rots["L Foot"] = _qy((-0.30 * lift * l_lift + 0.16 * ls) * w)
	rots["R Foot"] = _qy((-0.30 * lift * r_lift - 0.16 * ls) * w)
	# ----- 骨盆/躯干：重心左右转移 + 髋胸反向扭转 + 前倾 + 摆动腿侧髋略下沉 -----
	rots["Pelvis"] = _qz(-sway * w * s) * _qx(0.05 * w * sin(phase * 2.0)) * _qy(lean * 0.5 * w)
	rots["Spine"] = _qy((0.05 + lean) * w) * _qz(sway * 0.9 * w * s) * _qx(-0.045 * w * sin(phase * 2.0))
	rots["Spine1"] = _qz(sway * 0.60 * w * s) * _qy(lean * 0.3 * w)
	rots["Spine2"] = _qz(sway * 0.42 * w * s) * _qy(0.015 * w)
	rots["Neck"] = _qz(-sway * 0.40 * w * s) * _qy(-0.025 * w)
	rots["Head"] = _qz(-sway * 0.72 * w * s) * _qy(-0.03 * w) * _qx(0.018 * w * sin(phase * 2.0 + 0.5))
	# 肩/锁骨随步幅，带一点耸肩
	if _bone.has("L Clavicle"):
		rots["L Clavicle"] = _qz(-sway * 0.38 * w * s) * _qx(0.02 * w * c)
	if _bone.has("R Clavicle"):
		rots["R Clavicle"] = _qz(-sway * 0.38 * w * s) * _qx(-0.02 * w * c)
	# ----- 手臂：双摆（前臂滞后、肘随前摆收拢），手腕放松 -----
	var arm_amp := swing * w
	var l_elb := (0.26 + 0.38 * maxf(0.0, -s)) * w
	var r_elb := (0.26 + 0.38 * maxf(0.0, s)) * w
	rots["L UpperArm"] = _qx(0.10 * w) * _qy(arm_amp * s)
	rots["R UpperArm"] = _qx(-0.10 * w) * _qy(-arm_amp * s)
	rots["L Forearm"] = _qy(-l_elb) * _qx(0.03 * w * s)
	rots["R Forearm"] = _qy(-r_elb) * _qx(-0.03 * w * s)
	rots["L Hand"] = _qy(-0.08 * w) * _qx(0.06 * w * sin(phase - 0.6))
	rots["R Hand"] = _qy(-0.08 * w) * _qx(-0.06 * w * sin(phase - 0.6))
	return rots


func _greet_rots(kind: String, t: float, dur: float) -> Dictionary:
	var rots := {}
	var wave := t * 9.2 + float(slot) * 0.8
	var env := smoothstep(0.0, 0.22, t) * (1.0 - smoothstep(dur - 0.30, dur - 0.05, t))
	match kind:
		"both":
			# 双手举高左右摇，带一点蹦跳感
			var wl := wave + PI
			rots["R UpperArm"] = _qx(-2.12 * env) * _qy(-0.18 * env)
			rots["R Forearm"] = _qx((-2.12 + 0.50 * sin(wave)) * env) * _qy(-0.10 * env)
			rots["R Hand"] = _qx((-2.12 + 0.50 * sin(wave) + 0.25 * sin(wave + 0.6)) * env) * _qz(0.15 * env)
			rots["L UpperArm"] = _qx(2.12 * env) * _qy(-0.18 * env)
			rots["L Forearm"] = _qx((2.12 + 0.50 * sin(wl)) * env) * _qy(-0.10 * env)
			rots["L Hand"] = _qx((2.12 + 0.50 * sin(wl) + 0.25 * sin(wl + 0.6)) * env) * _qz(-0.15 * env)
			rots["Spine"] = _qy(0.03 * env) * _qz(0.10 * sin(wave * 0.5) * env)
			rots["Spine2"] = _qz(0.08 * sin(wave * 0.5) * env)
			rots["Head"] = _qx(0.06 * sin(wave * 0.5) * env) * _qy(0.05 * env)
		"grace":
			# 单手优雅挥手，另一只手轻放身前
			rots["R UpperArm"] = _qx(-2.02 * env) * _qy(-0.24 * env)
			rots["R Forearm"] = _qx((-2.02 + 0.40 * sin(wave)) * env) * _qy(-0.12 * env)
			rots["R Hand"] = _qx((-2.02 + 0.40 * sin(wave) + 0.22 * sin(wave + 0.5)) * env)
			rots["L UpperArm"] = _qy(-0.28 * env) * _qx(-0.26 * env)
			rots["L Forearm"] = _qy(-0.95 * env) * _qx(-0.25 * env)
			rots["Spine"] = _qz(-0.07 * env)
			rots["Head"] = _qx(0.07 * env) * _qy(0.06 * sin(wave * 0.5) * env)
		"smirk":
			# 一只手在肩侧小幅度招手，另一只手叉腰，稍微歪头
			rots["R UpperArm"] = _qx(-1.55 * env) * _qy(-0.38 * env)
			rots["R Forearm"] = _qx((-1.95 + 0.42 * sin(wave)) * env) * _qy(-0.45 * env)
			rots["R Hand"] = _qx((-1.95 + 0.42 * sin(wave + 0.5)) * env) * _qz(0.20 * env)
			rots["L UpperArm"] = _qx(0.62 * env) * _qy(0.34 * env)
			rots["L Forearm"] = _qx(1.15 * env) * _qy(-0.55 * env)
			rots["Spine"] = _qz(-0.10 * env)
			rots["Spine1"] = _qz(-0.05 * env)
			rots["Head"] = _qx(-0.10 * env) * _qz(0.06 * env)
		"big":
			# 双臂大幅张开挥舞 + 中途鞠躬，像明星式互动
			var bow := 0.22 * sin(clampf(t / dur, 0.0, 1.0) * PI) * env
			rots["R UpperArm"] = _qx((-2.05 - 0.10 * sin(wave)) * env) * _qy(-0.30 * env)
			rots["R Forearm"] = _qx((-1.95 + 0.55 * sin(wave)) * env) * _qy(-0.16 * env)
			rots["R Hand"] = _qx((-1.95 + 0.55 * sin(wave + 0.5)) * env)
			rots["L UpperArm"] = _qx((2.05 - 0.10 * sin(wave + PI)) * env) * _qy(-0.30 * env)
			rots["L Forearm"] = _qx((1.95 + 0.55 * sin(wave + PI)) * env) * _qy(-0.16 * env)
			rots["L Hand"] = _qx((1.95 + 0.55 * sin(wave + PI + 0.5)) * env)
			rots["Spine"] = _qy(0.045 + bow) * _qz(0.10 * sin(wave * 0.5) * env)
			rots["Spine1"] = _qy(bow * 0.6)
			rots["Neck"] = _qy(bow * 0.3)
			rots["Head"] = _qy(bow * 0.4) * _qz(0.08 * sin(wave * 0.5) * env)
		_:
			# boss：动作慢、幅度大，单手举高致意，另一只手背在身后
			var slow := t * 5.6 + float(slot)
			rots["R UpperArm"] = _qx(-1.92 * env) * _qy(-0.22 * env)
			rots["R Forearm"] = _qx((-1.92 + 0.30 * sin(slow)) * env) * _qy(-0.10 * env)
			rots["R Hand"] = _qx((-1.92 + 0.30 * sin(slow + 0.4)) * env) * _qz(0.14 * env)
			rots["L UpperArm"] = _qy(0.24 * env) * _qx(0.10 * env)
			rots["L Forearm"] = _qy(-0.55 * env) * _qx(0.22 * env)
			rots["Spine"] = _qy(-0.03 * env) * _qz(0.05 * sin(slow * 0.5) * env)
			rots["Head"] = _qy(0.06 + 0.06 * sin(slow * 0.5) * env) * _qz(-0.05 * env)
	return rots


func _build_seated_base() -> Dictionary:
	var d := {}
	# ---- 腿：本引擎的骨骼旋转是“相对站立基准的绝对朝向偏移”，不是逐级叠加的 FK ----
	# 由真实椅面高度/髋高/腿长算大腿下倾角：脚踝正好落到地面（高椅子/短腿不悬空、不折腿）
	var hip_y: float = (_seat_world_y - _ground_y) + _hip_r
	var drop_needed: float = hip_y - (0.09 + _shin_len)
	var beta: float = clampf(asin(clampf(drop_needed / maxf(_thigh_len, 0.16), -1.0, 1.0)), 0.06, 0.85)
	_hip_flex = -(PI * 0.5 - beta)
	_knee_bend_v = beta * 0.30
	d["L Thigh"] = _qy(_hip_flex) * _qz(0.10)
	d["R Thigh"] = _qy(_hip_flex) * _qz(-0.10)
	# 小腿保持近乎竖直（绝对朝向≈0），膝盖自然屈 70~85°，脚掌踩平
	d["L Calf"] = _qy(-_knee_bend_v)
	d["R Calf"] = _qy(-_knee_bend_v)
	d["L Foot"] = _qy(-0.02)
	d["R Foot"] = _qy(-0.02)
	# 骨盆/躯干：略前倾，身体有“坐进去”的松弛感
	d["Pelvis"] = _qy(0.05)
	d["Spine"] = _qy(0.10)
	d["Spine1"] = _qy(0.06)
	d["Spine2"] = _qy(0.04)
	d["Neck"] = _qy(0.04)
	d["Head"] = _qy(0.02)
	# 手臂放在桌前，手肘弯曲
	d["L UpperArm"] = _qy(-0.34) * _qx(-0.10)
	d["R UpperArm"] = _qy(-0.34) * _qx(0.12)
	d["L Forearm"] = _qy(-1.26)
	d["R Forearm"] = _qy(-1.26)
	d["L Hand"] = _qy(-0.14)
	d["R Hand"] = _qy(-0.14)
	return d


func _idle_micro(t: float) -> Dictionary:
	var ph := float(slot) * 1.37
	var d := {}
	d["Spine"] = _qy(0.018 * sin(t * 1.35 + ph))
	d["Spine2"] = _qz(0.020 * sin(t * 0.62 + ph))
	d["Neck"] = _qz(0.05 * sin(t * 0.47 + ph) + 0.03 * sin(t * 0.9 + ph * 2.0))
	d["Head"] = _qz(0.10 * sin(t * 0.43 + ph * 1.3)) * _qy(0.035 * sin(t * 1.1 + ph))
	d["L Foot"] = _qy(0.05 * maxf(0.0, sin(t * 2.4 + ph)))
	d["L Thigh"] = _qz(0.015 * maxf(0.0, sin(t * 2.4 + ph)))
	d["L Forearm"] = _qy(0.025 * sin(t * 1.8 + ph))
	d["R Forearm"] = _qy(0.025 * sin(t * 2.1 + ph + 0.7))
	d["L Hand"] = _qx(0.05 * sin(t * 2.7 + ph))
	d["R Hand"] = _qx(0.05 * sin(t * 3.1 + ph + 0.5))
	return d


func _action_pose(id: String, t: float) -> Dictionary:
	match id:
		"phone_desk":
			return _act_phone_desk(t)
		"phone_hand":
			return _act_phone_hand(t)
		"headset":
			return _act_headset(t)
		"chat_left":
			return _act_chat(1.0, t)
		"chat_right":
			return _act_chat(-1.0, t)
		"lean_back":
			return _act_lean_back(t)
		"stretch":
			return _act_stretch(t)
		"fan_face":
			return _act_fan_face(t)
		"adjust_device":
			return _act_adjust_device(t)
	return {}


func _act_phone_desk(t: float) -> Dictionary:
	var base := _seat_base
	var d := {}
	d["Spine"] = _qy(0.17)
	d["Spine1"] = _qy(0.10)
	d["Neck"] = _qy(0.10)
	d["Head"] = _qy(0.26 + 0.03 * sin(t * 1.8)) * _qz(0.06 * sin(t * 0.8 + float(slot)))
	d["R UpperArm"] = _qy(-0.44) * _qx(0.25)
	d["R Forearm"] = _qy(-1.40 + 0.06 * sin(t * 6.5))
	d["R Hand"] = _qy(-0.26 + 0.16 * sin(t * 11.0)) * _qz(0.10 * sin(t * 5.0))
	d["L UpperArm"] = _qy(-0.38) * _qx(-0.20)
	d["L Forearm"] = _qy(-1.22 + 0.05 * sin(t * 2.8 + 1.0))
	d["L Hand"] = _qy(-0.18) * _qx(0.06 * sin(t * 4.0))
	return {"rots": d}


func _act_phone_hand(t: float) -> Dictionary:
	var d := {}
	# 宽肩角色（如厂长）手臂内收更多，让双手能靠拢握住手机
	var inw := clampf(_visual_w / 0.6 - 1.0, 0.0, 0.8)
	# 身体明显前倾、低头看手机（前臂搭在桌面上玩）
	d["Spine"] = _qy(0.52)
	d["Spine1"] = _qy(0.24)
	d["Neck"] = _qy(0.30)
	d["Head"] = _qy(0.42 + 0.03 * sin(t * 1.2)) * _qz(0.04 * sin(t * 0.6 + float(slot)))
	# 上臂略前伸、肘落到桌面附近；前臂近乎水平搭在桌面；双手靠拢握横屏手机
	var tap := 0.04 * sin(t * 9.0)
	d["L UpperArm"] = _qy(-0.30) * _qx(-0.06 - inw * 0.4)
	d["L Forearm"] = _qy(-0.75 + 0.03 * sin(t * 2.0)) * _qz(-0.10 - inw)
	d["L Hand"] = _qy(-0.05) * _qz(-0.12 - inw * 0.6) * _qx(0.05 + tap)
	d["R UpperArm"] = _qy(-0.30) * _qx(0.06 + inw * 0.4)
	d["R Forearm"] = _qy(-0.75 + 0.03 * sin(t * 2.0 + 0.3)) * _qz(0.10 + inw)
	d["R Hand"] = _qy(-0.05) * _qz(0.12 + inw * 0.6) * _qx(0.05 - tap)
	return {"rots": d, "phone_hand": 1.0}


func _act_headset(t: float) -> Dictionary:
	var d := {}
	var wob := sin(t * 3.1) * 0.05
	d["Spine"] = _qy(0.09)
	d["Spine1"] = _qy(0.04)
	d["Neck"] = _qy(0.02 + 0.02 * sin(t * 3.1))
	d["Head"] = _qy(0.03 + wob) * _qz(0.08 * sin(t * 1.5 + float(slot)))
	# 两只手抬到耳机两侧调整
	d["R UpperArm"] = _qx(-1.25 + wob) * _qy(-0.30)
	d["R Forearm"] = _qx(-2.42 - wob) * _qy(-0.38)
	d["R Hand"] = _qx(-2.25) * _qz(0.10 * sin(t * 4.0))
	d["L UpperArm"] = _qx(1.25 - wob) * _qy(-0.30)
	d["L Forearm"] = _qx(2.42 + wob) * _qy(-0.38)
	d["L Hand"] = _qx(2.25) * _qz(-0.10 * sin(t * 4.0))
	return {"rots": d}


func _act_chat(side: float, t: float) -> Dictionary:
	var base := _seat_base
	var tw := 0.26 * side
	var d := {}
	d["Spine"] = _qz(tw * 0.42) * _qy(0.07)
	d["Spine1"] = _qz(tw * 0.38) * _qy(0.03)
	d["Spine2"] = _qz(tw * 0.30)
	d["Neck"] = _qz(tw * 0.30) * _qy(0.02)
	d["Head"] = _qz(tw * 0.50 + 0.07 * side * sin(t * 2.4 + float(slot))) * _qy(0.05 * maxf(0.0, sin(t * 4.2)))
	# 说话一侧的手抬起比划；另一只手仍搭在桌沿
	var amp := 0.10 * sin(t * 3.3 + float(slot) * 0.8) + 0.05 * sin(t * 6.1)
	if side > 0.0:
		d["L UpperArm"] = _qx(0.82 + amp) * _qy(-0.52)
		d["L Forearm"] = _qx(1.24 + amp * 2.2) * _qy(-0.72)
		d["L Hand"] = _qx(0.45 * sin(t * 3.3 + 0.5)) * _qy(-0.35)
		d["R UpperArm"] = _qy(-0.34) * _qx(0.10)
		d["R Forearm"] = _qy(-1.20 + 0.04 * sin(t * 2.0))
	else:
		d["R UpperArm"] = _qx(-0.82 - amp) * _qy(-0.52)
		d["R Forearm"] = _qx(-1.24 - amp * 2.2) * _qy(-0.72)
		d["R Hand"] = _qx(-0.45 * sin(t * 3.3 + 0.5)) * _qy(-0.35)
		d["L UpperArm"] = _qy(-0.34) * _qx(-0.10)
		d["L Forearm"] = _qy(-1.20 + 0.04 * sin(t * 2.0))
	return {"rots": d}


func _act_lean_back(t: float) -> Dictionary:
	var d := {}
	var br := sin(t * 1.1)
	d["Pelvis"] = _qy(-0.08)
	d["Spine"] = _qy(-0.14 + 0.02 * br)
	d["Spine1"] = _qy(-0.11)
	d["Spine2"] = _qy(-0.07)
	d["Neck"] = _qy(-0.05)
	d["Head"] = _qy(-0.10 + 0.05 * br) * _qz(0.10 * sin(t * 0.8 + float(slot)))
	d["L UpperArm"] = _qy(-0.22) * _qx(-0.16)
	d["R UpperArm"] = _qy(-0.22) * _qx(0.16)
	d["L Forearm"] = _qy(-0.82 + 0.04 * sin(t * 2.2))
	d["R Forearm"] = _qy(-0.82 + 0.04 * sin(t * 2.2 + 0.6))
	d["L Hand"] = _qy(-0.08)
	d["R Hand"] = _qy(-0.08)
	return {"rots": d}


func _act_stretch(t: float) -> Dictionary:
	var d := {}
	var e := smoothstep(0.0, 0.35, t) * (1.0 - smoothstep(2.0 - 0.35, 2.0, t)) if t < 2.0 else smoothstep(0.0, 0.3, t)
	var sw := 0.12 * sin(t * 2.2)
	d["Spine"] = _qy(-0.13)
	d["Spine1"] = _qy(-0.10)
	d["Spine2"] = _qy(-0.06)
	d["Neck"] = _qy(-0.05)
	d["Head"] = _qy(-0.10 + 0.04 * sin(t * 2.0)) * _qz(0.08 * sin(t * 1.1))
	d["R UpperArm"] = _qx((-2.28 + sw) * e) * _qy(-0.24 * e)
	d["R Forearm"] = _qx((-2.28 + sw) * e) * _qy(-0.12 * e)
	d["R Hand"] = _qx((-2.25 + sw) * e)
	d["L UpperArm"] = _qx((2.28 - sw) * e) * _qy(-0.24 * e)
	d["L Forearm"] = _qx((2.28 - sw) * e) * _qy(-0.12 * e)
	d["L Hand"] = _qx((2.25 - sw) * e)
	return {"rots": d}


func _act_fan_face(t: float) -> Dictionary:
	var d := {}
	# 转头朝向风扇（风扇在座位右前方），左手抬起感受风
	d["Spine"] = _qz(-0.10) * _qy(0.04)
	d["Spine1"] = _qz(-0.06)
	d["Neck"] = _qz(-0.10) * _qy(0.04)
	d["Head"] = _qz(-0.24 + 0.04 * sin(t * 1.2)) * _qy(0.06 + 0.03 * sin(t * 2.4))
	d["L UpperArm"] = _qx(0.92 + 0.06 * sin(t * 4.6)) * _qy(-0.55)
	d["L Forearm"] = _qx(1.32 + 0.08 * sin(t * 4.6 + 0.4)) * _qy(-0.95)
	d["L Hand"] = _qx(0.30 * sin(t * 5.0)) * _qz(0.25)
	d["R UpperArm"] = _qy(-0.34) * _qx(0.12)
	d["R Forearm"] = _qy(-1.20)
	return {"rots": d, "fan_spin": 1.65}


func _act_adjust_device(t: float) -> Dictionary:
	var d := {}
	d["Spine"] = _qy(0.14)
	d["Spine1"] = _qy(0.08)
	d["Neck"] = _qy(0.12)
	d["Head"] = _qy(0.26 + 0.04 * sin(t * 1.5)) * _qz(0.05 * sin(t * 0.9))
	# 左手抬起手腕设备，右手在表盘/手机上点按
	d["L UpperArm"] = _qy(-0.90) * _qx(-0.34)
	d["L Forearm"] = _qy(-1.72 + 0.04 * sin(t * 2.6)) * _qz(-0.15)
	d["L Hand"] = _qy(-0.30 + 0.10 * sin(t * 3.2))
	d["R UpperArm"] = _qy(-0.92) * _qx(0.36)
	d["R Forearm"] = _qy(-1.86 + 0.10 * sin(t * 8.0))
	d["R Hand"] = _qy(-0.30 + 0.24 * sin(t * 11.0))
	return {"rots": d}


# ================================================================ 应用姿态
func _finalize_pose(rots: Dictionary, root_offset_m: Vector3, _sit_w_val: float) -> void:
	_apply_pose(rots, root_offset_m)
	_update_hand_phone()
	_update_headset()


func _apply_pose(rots: Dictionary, root_offset_m: Vector3) -> void:
	if skel == null:
		return
	var n := skel.get_bone_count()
	if _cur_q.size() != n:
		_cur_q.resize(n)
		_smooth_ready = false
	# 平滑系数：约 50ms 时间常数，状态切换/动作衔接不硬跳，又不明显拖慢快动作
	var alpha := 1.0 - exp(-20.0 * _dt_frame)
	if not _smooth_ready:
		alpha = 1.0
	var nb: Array = []
	nb.resize(n)
	var delta_g: Array = []
	delta_g.resize(n)
	# 按“父骨先于子骨”的顺序处理（骨架里父子骨索引不保证有序）
	var order: PackedInt32Array = _topo if _topo.size() == n else PackedInt32Array()
	if order.is_empty():
		for i in range(n):
			order.append(i)
	for oi in range(n):
		var i: int = order[oi]
		if _accb_skip.has(i):
			continue
		var key: String = _short_names[i]
		var p: int = _parents[i]
		var d_par: Basis = (delta_g[p] as Basis) if p >= 0 else Basis.IDENTITY
		var e_found := rots.has(key)
		if not e_found and key == "Neck" and _no_head_bone and rots.has("Head"):
			key = "Head"
			e_found = true
		var target_d: Basis
		if e_found:
			target_d = Basis(rots[key] as Quaternion)
		else:
			# 未显式写旋转的骨头继承父骨旋转（手指/脚趾/发束/衣摆/挂件跟着父骨动，
			# 旧版保持基准朝向会导致手指戳进身体、手里道具朝向错位）
			target_d = d_par
		# 逐骨朝向平滑：对“相对父骨的局部 delta”做插值，再乘上父骨 delta
		var rel_target := (d_par.inverse() * target_d).orthonormalized().get_rotation_quaternion()
		var q0: Quaternion = _cur_q[i] if _cur_q[i] != null else rel_target
		var q1: Quaternion = q0.slerp(rel_target, alpha)
		_cur_q[i] = q1
		var d_now: Basis = d_par * Basis(q1)
		delta_g[i] = d_now
		nb[i] = d_now * _bg_basis[i]
	_smooth_ready = true
	var inv_unit := 1.0 / maxf(_unit_m, 0.0001)
	# root_offset_m 使用语义坐标（前方/左侧/上），转到骨架本地坐标
	var root_local := (_ax_fwd * root_offset_m.x + _ax_left * root_offset_m.y + _ax_up * root_offset_m.z) * inv_unit
	for i in range(n):
		if _accb_skip.has(i):
			continue
		var p := _parents[i]
		var local_b: Basis
		if p < 0:
			local_b = nb[i]
			skel.set_bone_pose_position(i, _bpos[i] + root_local)
		else:
			local_b = (nb[p] as Basis).inverse() * (nb[i] as Basis)
			skel.set_bone_pose_position(i, _bpos[i])
		skel.set_bone_pose_rotation(i, local_b.orthonormalized().get_rotation_quaternion())
		skel.set_bone_pose_scale(i, _bscale[i])
	# 游离配件根骨（律师的书/慈善家的道具等）跟到锚定骨骼上
	for k in range(_accb_root.size()):
		var ri: int = _accb_root[k]
		var ai: int = _accb_anchor[k]
		var pa: Transform3D = skel.get_bone_global_pose(ai)
		var t: Transform3D = pa * (_accb_rel[k] as Transform3D)
		t.origin += _accb_visual[k] as Vector3
		skel.set_bone_pose_position(ri, t.origin)
		skel.set_bone_pose_rotation(ri, t.basis.orthonormalized().get_rotation_quaternion())
	_sync_accessories()


## 配件骨架（武器/针筒/道具等，模型里常是独立 Skeleton3D 挂在根上）：按视觉中心找主骨架最近的骨骼，
## 记录相对该骨的固定变换，之后每帧跟随骨骼世界变换（不挂手就会原地悬空）
func _setup_accessories() -> void:
	_acc_nodes.clear()
	_acc_anchor.clear()
	_acc_local.clear()
	_setup_acc_bones()
	if skel == null:
		return
	var others: Array = []
	for skn in inst.find_children("*", "Skeleton3D", true, false):
		var s := skn as Skeleton3D
		if s != skel and s.get_bone_count() > 0:
			others.append(s)
	if others.is_empty():
		return
	var n := skel.get_bone_count()
	var bpos: Array = []
	bpos.resize(n)
	var sk_xf := skel.global_transform
	for i in range(n):
		bpos[i] = sk_xf * skel.get_bone_global_pose(i).origin
	for s in others:
		var node := s as Node3D
		# 这个配件骨架自身 mesh 的真实渲染中心（用配件骨架自己蒙皮）
		var vb: Dictionary = ModelFit.visual_bounds(node, s, 16, true)
		if vb.is_empty():
			# 无蒙皮网格：用骨头位置
			vb = ModelFit.bone_bounds(s)
			if vb.is_empty():
				continue
		var ctr: Vector3 = ((vb["min"] as Vector3) + (vb["max"] as Vector3)) * 0.5
		var best := -1
		var best_d := 1e9
		for i in range(n):
			var nm := _short_names[i]
			if nm == "__root" or nm == "":
				continue
			var d: float = ctr.distance_to(bpos[i] as Vector3)
			if nm == "L Hand" or nm == "R Hand":
				d *= 0.78
			elif nm == "L Forearm" or nm == "R Forearm" or nm == "Head":
				d *= 0.88
			elif nm == "Pelvis" or nm == "Spine" or nm == "Spine1" or nm == "Spine2" or nm == "Neck":
				d *= 1.55
			if d < best_d:
				best_d = d
				best = i
		if best < 0:
			continue
		var bone_xf: Transform3D = sk_xf * skel.get_bone_global_pose(best)
		var anchor_nm: String = _short_names[best]
		var snap := anchor_nm.ends_with("Hand") or anchor_nm.contains("Finger")
		var cur_xf: Transform3D = node.global_transform
		if snap:
			# 手/手指：把道具的视觉中心直接贴到手上（原冻结姿态里的偏移不可靠，会悬在手旁）
			cur_xf = Transform3D(cur_xf.basis, cur_xf.origin + (bone_xf.origin - ctr))
		var rel: Transform3D = bone_xf.affine_inverse() * cur_xf
		_acc_nodes.append(node)
		_acc_anchor.append(best)
		_acc_local.append(rel)
		print("[actor %s] attach accessory %s(bones=%d) -> %s snap=%s d=%.2f" % [display_name, node.name, (s as Skeleton3D).get_bone_count(), anchor_nm, str(snap), ctr.distance_to(bone_xf.origin)])


## 主骨架内的“游离根骨”（如律师的黑色道具书 Bone001、慈善家的发光道具 Bone0031111）：
## 它们是骨架里的独立根骨，不跟手不跟躯干，姿势一变就悬在半空。按网格视觉中心挂到最近主骨上
func _setup_acc_bones() -> void:
	_accb_root.clear()
	_accb_anchor.clear()
	_accb_rel.clear()
	_accb_skip.clear()
	_accb_visual.clear()
	if skel == null:
		return
	var n := skel.get_bone_count()
	var children: Array = []
	children.resize(n)
	for i in range(n):
		children[i] = []
	for i in range(n):
		var p := _parents[i]
		if p >= 0:
			(children[p] as Array).append(i)
	var body_set := {}
	for i in range(n):
		var nm := _short_names[i]
		if nm in ["Pelvis", "Spine", "Head", "Neck", "Spine1", "Spine2", "L Thigh", "R Thigh", "L Calf", "R Calf", "L UpperArm", "R UpperArm"]:
			body_set[i] = true
	var acc_list: Array = []
	for i in range(n):
		if _parents[i] >= 0:
			continue
		var sub: Array = []
		var stack: Array = [i]
		var has_body := false
		while not stack.is_empty():
			var cur: int = stack.pop_back()
			sub.append(cur)
			if body_set.has(cur):
				has_body = true
			for ch in children[cur]:
				stack.append(ch)
		if has_body or sub.size() >= maxi(6, int(n / 3)):
			continue
		acc_list.append({"root": i, "sub": sub})
	if acc_list.is_empty():
		return
	var sk_xf := skel.global_transform
	var bpos: Array = []
	bpos.resize(n)
	for i in range(n):
		bpos[i] = sk_xf * skel.get_bone_global_pose(i).origin
	# 所有绑定在主骨架上的网格（用于找绑定在某棵子树上的道具网格）
	var meshes: Array = []
	for ch in inst.find_children("*", "MeshInstance3D", true, false):
		var mi := ch as MeshInstance3D
		if mi.mesh == null or mi.skin == null:
			continue
		if ModelFit._mesh_skeleton(mi, skel) != skel:
			continue
		meshes.append(mi)
	for ent in acc_list:
		var root_i: int = ent["root"]
		var sub: Array = ent["sub"]
		var sub_set := {}
		for b in sub:
			sub_set[b] = true
		# 找只绑定在这棵子树上的网格，量视觉中心
		var vmin := Vector3(1e9, 1e9, 1e9)
		var vmax := Vector3(-1e9, -1e9, -1e9)
		var got := false
		for mi_v in meshes:
			var mi := mi_v as MeshInstance3D
			var used_ok := true
			var used_any := false
			var nbnd: int = mi.skin.get_bind_count()
			for bi in range(nbnd):
				var sb: int = mi.skin.get_bind_bone(bi)
				if sb >= 0:
					used_any = true
					if not sub_set.has(sb):
						used_ok = false
						break
			if not used_ok or not used_any:
				continue
			var vb: Dictionary = ModelFit.mesh_visual_bounds(mi, skel, 8)
			if vb.is_empty():
				continue
			vmin = vmin.min(vb["min"] as Vector3)
			vmax = vmax.max(vb["max"] as Vector3)
			got = true
		var ctr: Vector3
		if got:
			ctr = (vmin + vmax) * 0.5
		else:
			ctr = Vector3.ZERO
			for b in sub:
				ctr += bpos[b] as Vector3
			ctr /= float(maxi(1, sub.size()))
		var best := -1
		var best_d := 1e9
		for i in range(n):
			if sub_set.has(i):
				continue
			var nm := _short_names[i]
			if nm == "__root" or nm == "":
				continue
			var d: float = ctr.distance_to(bpos[i] as Vector3)
			if nm == "L Hand" or nm == "R Hand":
				d *= 0.78
			elif nm == "L Forearm" or nm == "R Forearm" or nm == "Head":
				d *= 0.88
			elif nm == "Pelvis" or nm == "Spine" or nm == "Spine1" or nm == "Spine2" or nm == "Neck":
				d *= 1.55
			if d < best_d:
				best_d = d
				best = i
		if best < 0:
			continue
		var anchor_local: Transform3D = skel.get_bone_global_pose(best)
		var root_local: Transform3D = skel.get_bone_global_pose(root_i)
		var rel: Transform3D = anchor_local.affine_inverse() * root_local
		var anchor_nm: String = _short_names[best]
		var snap_world := Vector3.ZERO
		if anchor_nm.ends_with("Hand") or anchor_nm.contains("Finger"):
			snap_world = sk_xf * anchor_local.origin - ctr
			# 世界位移转到骨架本地空间（skel.global_transform 含统一缩放/旋转）
			snap_world = sk_xf.basis.inverse() * snap_world
		_accb_root.append(root_i)
		_accb_anchor.append(best)
		_accb_rel.append(rel)
		_accb_visual.append(snap_world)
		for b in sub:
			_accb_skip[b] = true
		print("[actor %s] attach freeroot bone=%s(bones=%d) -> %s snap=%s d=%.2f" % [display_name, _short_names[root_i], sub.size(), anchor_nm, str(snap_world != Vector3.ZERO), bpos[root_i].distance_to(bpos[best])])


func _sync_accessories() -> void:
	if _acc_nodes.is_empty() or skel == null:
		return
	var sk_xf := skel.global_transform
	for k in range(_acc_nodes.size()):
		var nd = _acc_nodes[k]
		if nd == null or not is_instance_valid(nd):
			continue
		var ai: int = _acc_anchor[k]
		if ai < 0 or ai >= skel.get_bone_count():
			continue
		(nd as Node3D).global_transform = sk_xf * skel.get_bone_global_pose(ai) * (_acc_local[k] as Transform3D)


func _update_hand_phone() -> void:
	if _hand_phone == null or not is_instance_valid(_hand_phone):
		return
	_phone_w = move_toward(_phone_w, _phone_target, 0.09)
	if _phone_w <= 0.015:
		_hand_phone.visible = false
		_set_accessories_visible(true)
		return
	var lh: int = _bone.get("L Hand", -1)
	var rh: int = _bone.get("R Hand", -1)
	var hd: int = _bone.get("Head", -1)
	if lh < 0 or rh < 0:
		return
	var lw: Vector3 = skel.global_transform * skel.get_bone_global_pose(lh).origin
	var rw: Vector3 = skel.global_transform * skel.get_bone_global_pose(rh).origin
	var hw: Vector3 = skel.global_transform * skel.get_bone_global_pose(hd).origin if hd >= 0 else (lw + rw) * 0.5 + UP * 0.5
	var mid := (lw + rw) * 0.5
	var f := get_facing_dir()
	# 横屏打游戏：长边（X）沿左右（左手→右手），屏幕（Z）朝前上方，手机在两手掌之间
	var x_axis := (rw - lw)
	if x_axis.length() < 0.01:
		x_axis = _seat_right
	x_axis = x_axis.normalized()
	var z_axis := (hw - mid) + f * 0.75
	z_axis = z_axis.normalized()
	var y_axis := z_axis.cross(x_axis).normalized()
	# 手机宽度自适应双手间距：手正好在手机两侧握住（不穿进手机、也不飘）
	var hand_dist := (rw - lw).length()
	var sc := clampf(hand_dist * 0.72 / 0.28, 0.6, 1.4)
	var pos := mid + z_axis * 0.02 + UP * 0.01
	_hand_phone.global_transform = Transform3D(Basis(x_axis, y_axis, z_axis).scaled(Vector3(sc, sc, sc)), pos)
	_hand_phone.visible = _phone_w > 0.08
	# 双手持机时收起右手武器/道具，避免武器和手机穿模
	_set_accessories_visible(_phone_w <= 0.08)


## 手持手机时隐藏独立配件骨架（医生针筒/厂长镰刀/调酒师酒瓶等），避免和手机穿模
func _set_accessories_visible(v: bool) -> void:
	for nd in _acc_nodes:
		if nd != null and is_instance_valid(nd):
			(nd as Node3D).visible = v


## 耳麦：入座后才戴上（SIT 起 _headset_w 渐升到 1，从头顶上方落下来）；进场/走路/打招呼时不戴
func _update_headset() -> void:
	if _headset == null or not is_instance_valid(_headset):
		return
	if _headset_w <= 0.02:
		_headset.visible = false
		return
	var hd: int = _bone.get("Head", -1)
	if hd < 0:
		_headset.visible = false
		return
	var hw: Vector3 = skel.global_transform * skel.get_bone_global_pose(hd).origin
	var f := get_facing_dir()
	f.y = 0.0
	if f.length() < 0.01:
		f = Vector3(0, 0, 1)
	f = f.normalized()
	var up := Vector3.UP
	var x := up.cross(f).normalized()
	var y := up
	var z := f
	# 戴上的过渡：从头顶上方落下 + 轻微放大
	var drop := (1.0 - _headset_w) * 0.28
	var pos := hw + up * (0.055 + drop) - f * 0.01
	var sc := _headset_scale * (0.78 + 0.22 * _headset_w)
	_headset.global_transform = Transform3D(Basis(x, y, z).scaled(Vector3(sc, sc, sc)), pos)
	_headset.visible = true

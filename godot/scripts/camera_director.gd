extends Node
## 实时自动导播：持续运镜，不静止；选人后按角色/事件给特写；多种运镜花样（推拉、环绕、跟拍、摇臂、低机位细节）。
## 事件由 CharActor 发出（greet / pull / seated / coach_guide），导演队列穿插回应。

const UP := Vector3.UP
## 场馆障碍：桌面/L 形挡板箱体（用于避免运镜穿进桌子/挡板）
const DESK_BOXES := [
	{"min": Vector3(-4.98, 1.00, 4.06), "max": Vector3(-1.84, 1.86, 4.96)},
	{"min": Vector3(-4.98, 1.00, 1.78), "max": Vector3(-4.08, 1.88, 4.96)},
	{"min": Vector3(4.26, 1.00, -4.96), "max": Vector3(5.04, 1.88, -3.48)},
	{"min": Vector3(3.52, 1.00, -4.96), "max": Vector3(5.04, 1.88, -4.16)},
]
## 五把椅子的世界中心（避免机位贴到椅背/穿进座椅）
const CHAIR_CENTERS := [
	Vector3(-3.227, 1.08, 3.657), Vector3(-2.448, 1.08, 3.972), Vector3(-3.740, 1.08, 3.127),
	Vector3(-3.850, 1.08, 2.343), Vector3(3.930, 1.08, -3.825),
]
const CHAIR_RADIUS := 0.44

var cam: Camera3D
var presets: Dictionary = {}
var enabled := true
var show_center := Vector3(0.0, 2.05, 0.0)
var actors: Array = []
var coaches: Array = []

var _rng := RandomNumberGenerator.new()
var _shot: Dictionary = {}
var _shot_t := 0.0
var _shot_idx := 0
var _queue: Array = []
var _blend_t := 1.0
var _blend_dur := 0.3
var _last_pos := Vector3.ZERO
var _last_target := Vector3.ZERO
var _last_fov := 45.0
var _started := false
var _time := 0.0
var _coach_cd := 4.0
var _actor_cursor := 0
var _fallback_cursor := 0
var _events_seen := 0
var _event_log: Array = []
var _wide_dur := 4.2
var _last_kind := ""
var _grand_cd := 9.0       # 全场馆大景倒计时（隔十几秒给一次完整舞台全景）
var _min_shot := 1.35      # 镜头最短停留：事件风暴（5 人同时入场/落座）时不把镜头切碎
var _shot_started_t := 0.0
var _avoid_cur := Vector3.INF   # 机位防穿模的平滑结果（避免硬推镜头造成跳帧感）
var hold_shot := false   # 调试/IPC 指定镜头时：不被事件队列打断
var _log_shots := OS.get_cmdline_user_args().has("--log-shots")


func configure(camera: Camera3D, cam_presets: Dictionary) -> void:
	cam = camera
	presets = cam_presets
	_rng.seed = 20261219


func set_actors(actor_list: Array, coach_list: Array) -> void:
	actors = actor_list
	coaches = coach_list
	_queue.clear()
	_actor_cursor = 0
	_fallback_cursor = 0
	_coach_cd = 3.6
	if enabled and _started:
		# 新 BP 选人：先用大场景推镜交代，再让角色事件接管
		_start_shot(_make_wide("establish", 4.2), 0.5)


## 增量选人时只更新演员表，不打断当前镜头/事件队列
func update_actors(actor_list: Array, coach_list: Array) -> void:
	actors = actor_list
	coaches = coach_list


func set_enabled(v: bool) -> void:
	if enabled == v:
		return
	enabled = v
	if enabled:
		if not _started:
			_start_shot(_make_wide("establish", 4.0), 0.0)
		else:
			_start_shot(_next_fallback(), 0.45)


func _queued_src(src: String) -> bool:
	# 当前镜头只在“刚切进来”的一小段内算同源占用；快结束/已经播很久的同类镜头不应吞掉新事件
	if String(_shot.get("src", "")) == src and _shot_t < 1.9:
		return true
	for q in _queue:
		if String(q.get("src", "")) == src:
			return true
	return false


func notify_event(kind: String, actor) -> void:
	# 去重：同一演员同类事件不重复入队
	for q in _queue:
		if q.get("src", "") == kind and q.get("src_actor") == actor:
			return
	# 5 人几乎同时拉椅：拉椅细节镜头同一时间只排一个，其余交给导播的座位环绕/推近，
	# 避免连续 5 个 2.9s 的拉椅镜头把入场后 15 秒全占满
	if kind == "pull":
		if _shot.get("src", "") == "pull":
			return
		if _queued_src("pull"):
			return
	var actor_ok: bool = actor != null and is_instance_valid(actor) and actor.has_method("get_focus_world") and actor.has_method("get_facing_dir")
	match kind:
		"enter":
			# 新选中的角色开始入场：给一个跟拍入场镜头；多人同时出场队列里只保留一个，免得连切 5 个入场镜头
			if _queued_src("enter"):
				return
			if _shot.get("src", "") == "enter" and _shot_t < 2.4:
				return
			_enqueue({"src": "enter", "src_actor": actor, "priority": 1,
				"actor": actor, "kind": "actor_orbit", "dur": 3.2, "style": "enter",
				"side": _side_for(actor, 0.60, 5.0, 0.34) if actor_ok else 1.0,
				"radius0": 5.0, "radius1": 3.55, "az0": 0.60, "az1": 0.20,
				"h0": 0.34, "h1": 0.20, "fov0": 43.0, "fov1": 35.0,
				"look_up": -0.05, "handheld": 0.010, "blend": 0.42})
		"greet":
			if _queued_src("greet") or (_shot.get("src", "") == "greet" and _shot_t < 1.8):
				return
			_enqueue({"src": "greet", "src_actor": actor, "priority": 1,
				"actor": actor, "kind": "actor_orbit", "dur": 3.1, "style": "greet",
				"side": _side_for(actor, 0.78, 3.45, 0.44) if actor_ok else 1.0,
				"radius0": 3.45, "radius1": 2.55, "az0": 0.78, "az1": 0.20,
				"h0": 0.44, "h1": 0.22, "fov0": 38.0, "fov1": 32.0,
				"look_up": 0.11, "handheld": 0.012, "blend": 0.42})
		"pull":
			# 拉椅细节：与落座特写同侧的前侧 3/4 俯视（原先后侧低机位正好站在教练走廊/邻座身后，画面全是后脑勺）
			_enqueue({"src": "pull", "src_actor": actor, "priority": 2,
				"actor": actor, "kind": "chair_detail", "dur": 2.9,
				"side": _side_for(actor, 0.64, 3.6, 0.70) if actor_ok else 1.0,
				"radius0": 3.6, "radius1": 2.85, "az0": 0.64, "az1": 0.26,
				"h0": 0.70, "h1": 0.42, "fov0": 40.0, "fov1": 33.0,
				"blend": 0.38})
		"seated":
			if _queued_src("seated") or (_shot.get("src", "") == "seated" and _shot_t < 2.0):
				return
			_enqueue({"src": "seated", "src_actor": actor, "priority": 1,
				"actor": actor, "kind": "actor_orbit", "dur": 3.8, "style": "seated",
				"side": _side_for(actor, 0.70, 3.75, 0.44) if actor_ok else 1.0,
				"radius0": 3.75, "radius1": 2.55, "az0": 0.70, "az1": 0.24,
				"h0": 0.44, "h1": 0.22, "fov0": 38.0, "fov1": 32.0,
				"look_up": 0.11, "handheld": 0.008, "blend": 0.42})
		"coach_guide":
			# 教练每上前一次指导都会发 coach_guide（约 6.5s 一次），只在冷却到期时给一个特写，
			# 否则落座后几乎全程都是教练镜头（宿主实测连续 10+ 个）；队列里已有座位/落座镜头时不抢
			if _coach_cd > 0.0 or _queued_src("pull") or _queued_src("seated") or _queued_src("greet"):
				return
			_coach_cd = _rng.randf_range(13.0, 18.0)
			# 机位抬高、退远：学员坐着时教练常贴着 1.6m 桌挡/邻座，近低环绕会穿进人物或桌面
			_enqueue({"src": "coach", "src_actor": actor, "priority": 1,
				"actor": actor, "kind": "coach_shot", "dur": 3.0,
				"side": _side_for(actor, 0.80, 3.55, 0.78) if actor_ok else (1.0 if _events_seen % 2 == 0 else -1.0),
				"radius0": 3.55, "radius1": 2.85, "az0": 0.80, "az1": 0.28,
				"h0": 0.78, "h1": 0.46, "fov0": 38.0, "fov1": 32.0,
				"look_up": 0.02, "handheld": 0.014, "blend": 0.40})
	_events_seen += 1


## 每位角色的“开阔侧”：按该镜头实际使用的方位角/半径在 ±1 两侧各试机位，选障碍/邻人更少的一侧
func _side_for(a, az: float = 0.62, r: float = 3.0, h: float = 0.42) -> float:
	if not _valid_actor(a):
		return 1.0
	var p1 := _orbit_probe(a, 1.0, az, r, h)
	var p2 := _orbit_probe(a, -1.0, az, r, h)
	return 1.0 if _probe_penalty(a, p1) <= _probe_penalty(a, p2) else -1.0


func _orbit_probe(a, side: float, az: float = 0.62, r: float = 3.0, h: float = 0.42) -> Vector3:
	var c: Vector3 = a.get_focus_world("chest")
	var f: Vector3 = a.get_facing_dir()
	f.y = 0.0
	if f.length() < 0.01:
		f = Vector3(0, 0, 1)
	f = f.normalized()
	var right := UP.cross(f).normalized()
	var rr := r * _dist_scale(a)
	return c + f * (cos(az) * rr) + right * (sin(az) * rr * side) + UP * h


func _probe_penalty(a, p: Vector3) -> float:
	var pen := 0.0
	var c: Vector3 = a.get_focus_world("chest")
	for bx in DESK_BOXES:
		var mn: Vector3 = bx["min"]
		var mx: Vector3 = bx["max"]
		if p.x > mn.x - 0.35 and p.x < mx.x + 0.35 and p.z > mn.z - 0.35 and p.z < mx.z + 0.35 and p.y < mx.y + 0.35:
			pen += 6.0
	for cc in CHAIR_CENTERS:
		var d := Vector2(p.x - cc.x, p.z - cc.z).length()
		if d < 1.1:
			pen += (1.1 - d) * 3.0
	for o in actors + coaches:
		if o == a or not _valid_actor(o):
			continue
		if o is Node3D and not (o as Node3D).visible:
			continue
		var op: Vector3 = o.global_position
		var dd := Vector2(p.x - op.x, p.z - op.z).length()
		if dd < 1.15:
			pen += (1.15 - dd) * 5.0
		# 机位→主体视线被旁人挡住：取线段 3 个采样点看是否贴近其他人
		var oc: Vector3 = o.get_focus_world("chest")
		for k in [0.35, 0.55, 0.75]:
			var sp: Vector3 = p.lerp(c, float(k))
			var dsp := Vector2(sp.x - op.x, sp.z - op.z).length()
			if dsp < 0.5 and sp.y < float(o.get_focus_world("head").y):
				pen += (0.5 - dsp) * 8.0
				break
	# 越靠近场馆中心/舞台空地方向越好（远离看台与舱体）
	var dc := Vector2(p.x - show_center.x, p.z - show_center.z).length()
	pen += maxf(0.0, dc - 7.4) * 1.2
	return pen


func _enqueue(shot: Dictionary) -> void:
	shot["t"] = _time
	# 高优先级插到前面；普通事件按时间顺序
	if shot.get("priority", 1) >= 2:
		var at := 0
		while at < _queue.size() and _queue[at].get("priority", 1) >= 2:
			at += 1
		_queue.insert(at, shot)
	elif String(shot.get("kind", "")) == "grand_wide":
		# 大景插到普通事件队列最前（不排到 20 个入场/落座事件之后饿死）
		var at2 := 0
		while at2 < _queue.size() and _queue[at2].get("priority", 1) >= 2:
			at2 += 1
		_queue.insert(at2, shot)
	else:
		_queue.append(shot)
	# 队列满时丢最早的普通事件，保留高优先级关键词镜头
	while _queue.size() > 5:
		var drop := 0
		for i in range(_queue.size()):
			if int(_queue[i].get("priority", 1)) <= 1:
				drop = i
				break
		_queue.remove_at(drop)


## 排队事件是否仍符合演员当前状态（进场镜头只给正在 ENTER 的、打招呼只给 GREET 的…）；
## 排队滞后到演员已经换阶段的事件直接丢弃，避免“画面在拍走路却标着打招呼/落座”的错位感
func _event_matches(q: Dictionary) -> bool:
	var src := String(q.get("src", ""))
	if src == "" or src == "grand":
		return true
	var a = q.get("src_actor")
	if a == null or not is_instance_valid(a) or not a.has_method("state_name"):
		return true
	var st := String(a.state_name())
	match src:
		"enter":
			return st == "ENTER"
		"greet":
			return st == "GREET"
		"pull":
			return st == "CHAIR_PULL"
		"seated":
			return st == "SEATED"
	return true


func _pop_valid_queue() -> Dictionary:
	while not _queue.is_empty():
		var q: Dictionary = _queue.pop_front()
		if _time - float(q.get("t", _time)) > 5.5 and String(q.get("kind", "")) != "grand_wide":
			continue
		if not _event_matches(q):
			continue
		return q
	return {}


func next_shot() -> void:
	if not enabled:
		return
	hold_shot = false
	if not _queue.is_empty():
		_start_shot(_queue.pop_front(), 0.22)
	else:
		_start_shot(_next_fallback(), 0.36)


## IPC 指定某位角色/风格
func request_shot(actor_index: int, style: String, hold := false) -> bool:
	if not enabled:
		return false
	if style == "wide":
		hold_shot = hold
		if not hold:
			_queue.clear()
		_start_shot(_make_wide("wide", 4.0), 0.35)
		return true
	if style == "group":
		hold_shot = hold
		if not hold:
			_queue.clear()
		_start_shot(_make_group_orbit(), 0.4)
		return true
	if actor_index < 0 or actor_index >= actors.size():
		return false
	var a = actors[actor_index]
	if not _valid_actor(a):
		return false
	var shot := {}
	match style:
		"orbit":
			shot = {"actor": a, "kind": "actor_orbit", "dur": 4.0, "style": "orbit", "side": _side_for(a, 0.75, 3.5, 0.45),
				"radius0": 3.5, "radius1": 2.55, "az0": 0.75, "az1": 0.22,
				"h0": 0.45, "h1": 0.22, "fov0": 38.0, "fov1": 32.0, "look_up": 0.10, "handheld": 0.012, "blend": 0.3}
		"push":
			shot = {"actor": a, "kind": "actor_orbit", "dur": 3.8, "style": "push", "side": _side_for(a, 0.65, 4.0, 0.46),
				"radius0": 4.0, "radius1": 2.45, "az0": 0.65, "az1": 0.22,
				"h0": 0.46, "h1": 0.22, "fov0": 39.0, "fov1": 31.0, "look_up": 0.10, "handheld": 0.008, "blend": 0.3}
		"chair":
			shot = {"actor": a, "kind": "chair_detail", "dur": 3.2, "side": _side_for(a, 0.64, 3.6, 0.70),
				"radius0": 3.6, "radius1": 2.85, "az0": 0.64, "az1": 0.26,
				"h0": 0.70, "h1": 0.42, "fov0": 40.0, "fov1": 33.0, "blend": 0.25}
		_:
			shot = {"actor": a, "kind": "actor_orbit", "dur": 4.0, "style": "orbit", "side": _side_for(a, 0.72, 3.5, 0.44),
				"radius0": 3.5, "radius1": 2.5, "az0": 0.72, "az1": 0.22,
				"h0": 0.44, "h1": 0.22, "fov0": 38.0, "fov1": 31.0, "look_up": 0.10, "handheld": 0.012, "blend": 0.3}
	hold_shot = hold
	if not hold:
		_queue.clear()
	_start_shot(shot, shot.get("blend", 0.28))
	return true


func start() -> void:
	if _started or cam == null:
		return
	_started = true
	if enabled:
		_start_shot(_make_wide("establish", 4.2), 0.0)


func _process(delta: float) -> void:
	if cam == null:
		return
	_time += delta
	if not enabled:
		return
	if not _started:
		start()
		return
	if _shot.is_empty():
		var q0 := _pop_valid_queue()
		_start_shot(q0 if not q0.is_empty() else _next_fallback(), 0.3)
	_shot_t += delta
	# 教练特写冷却：空闲时定时安排
	if not coaches.is_empty() and _queue.is_empty():
		_coach_cd -= delta
		if _coach_cd <= 0.0 and _shot.get("priority", 0) == 0 and _shot_t > 1.4:
			var c = _pick_valid(coaches)
			if c != null:
				notify_event("coach_guide", c)
				_coach_cd = _rng.randf_range(13.0, 18.0)
	# 全场馆大景：计时独立走（不因事件镜头多而饿死）；到点排进队列最前，当前镜头结束后（或空闲镜头 1.5s 后）切完整舞台大景
	if not hold_shot:
		_grand_cd -= delta
		if _grand_cd <= 0.0:
			_grand_cd = _rng.randf_range(15.0, 22.0)
			if String(_shot.get("kind", "")) != "grand_wide" and not _queued_src("grand"):
				var gw := _make_grand_wide()
				gw["priority"] = 1
				gw["dur"] = 5.0
				_enqueue(gw)
	# 事件抢占：给事件镜头留够最短停留（避免 5 人同时入场/落座时每 0.7s 硬切一刀），
	# 高优先级（拉椅细节）也要等当前镜头站住 2s 以上
	if not hold_shot and not _queue.is_empty():
		# 先清掉过期/状态已不匹配的事件，再决定要不要抢占
		while not _queue.is_empty() and ((_time - float(_queue[0].get("t", _time)) > 5.5 and String(_queue[0].get("kind", "")) != "grand_wide") or not _event_matches(_queue[0])):
			_queue.pop_front()
		if not _queue.is_empty():
			var front: Dictionary = _queue[0]
			var pr: int = int(front.get("priority", 1))
			var cur_pr: int = int(_shot.get("priority", 0))
			var since: float = _time - _shot_started_t
			var can_take := false
			if since >= _min_shot:
				if pr >= 2 and since >= 2.0:
					can_take = true
				elif pr > cur_pr and since >= 1.5:
					can_take = true
				elif cur_pr == 0 and _shot_t >= float(_shot.get("dur", 3.0)) * 0.72 and since >= 2.2:
					can_take = true
			if can_take:
				var qt := _pop_valid_queue()
				if not qt.is_empty():
					_start_shot(qt, 0.85 if String(qt.get("kind", "")) == "grand_wide" else 0.40)
	# 当前镜头结束 / 失效
	if _shot_t >= float(_shot.get("dur", 3.5)) or not _shot_valid(_shot):
		var qn := _pop_valid_queue()
		if not qn.is_empty():
			_start_shot(qn, 0.85 if String(qn.get("kind", "")) == "grand_wide" else 0.38)
		else:
			_start_shot(_next_fallback(), 0.42)
	# 求值 + 过渡
	var state := _eval_shot(_shot, clampf(_shot_t / maxf(0.01, float(_shot.get("dur", 3.5))), 0.0, 1.2))
	if state.is_empty():
		state = _eval_wide(presets.get("CAM_FinalWide", {"xf": Transform3D(Basis(), Vector3(9, 12, 24)), "fov": 60.0}), 0.0)
	if _blend_t < _blend_dur:
		_blend_t = minf(_blend_dur, _blend_t + delta)
		var w := _blend_t / maxf(0.001, _blend_dur)
		w = w * w * (3.0 - 2.0 * w)
		var p0: Vector3 = _last_pos
		var p1: Vector3 = state["pos"]
		# 切镜走一条抬高的弧线（摇臂感），避免两点直线穿过人物/桌面/椅子
		var travel := p0.distance_to(p1)
		var arc := sin(w * PI) * clampf(travel * 0.16, 0.30, 1.8)
		var bp := p0.lerp(p1, w)
		bp.y += arc
		state["pos"] = bp
		state["target"] = _last_target.lerp(state["target"], w)
		state["fov"] = lerpf(_last_fov, state["fov"], w)
	# 机位防穿模 + 时间平滑（硬推会在镜头擦过人物/教练/桌面时每帧跳一下，看着像运镜卡顿）
	var safe := _avoid_camera(state["pos"], state["target"])
	if _avoid_cur == Vector3.INF:
		_avoid_cur = safe
	else:
		var k := 1.0 - exp(-16.0 * delta)
		_avoid_cur = _avoid_cur.lerp(safe, k)
		if _avoid_cur.distance_to(safe) > 0.40:
			_avoid_cur = _avoid_cur.lerp(safe, 0.6)
	state["pos"] = _avoid_cur
	_apply(state)


## 机位防穿模：不进入桌板/挡板、椅子、其他演员和教练的身体圆柱
func _avoid_camera(pos: Vector3, target: Vector3) -> Vector3:
	var p := pos
	p.y = maxf(p.y, 1.32)
	for bx in DESK_BOXES:
		var mn: Vector3 = bx["min"]
		var mx: Vector3 = bx["max"]
		if p.y < mx.y + 0.15 and p.x > mn.x - 0.20 and p.x < mx.x + 0.20 and p.z > mn.z - 0.20 and p.z < mx.z + 0.20:
			p.y = maxf(p.y, mx.y + 0.28)
	for cc in CHAIR_CENTERS:
		if p.y < cc.y + 2.05:
			var d := Vector2(p.x - cc.x, p.z - cc.z)
			var dl := d.length()
			var rr := CHAIR_RADIUS + 0.28
			if dl < rr:
				var dirv := d / dl if dl > 0.001 else Vector2(p.x - target.x, p.z - target.z)
				if dirv.length() < 0.001:
					dirv = Vector2(1, 0)
				dirv = dirv.normalized()
				p.x = cc.x + dirv.x * rr
				p.z = cc.z + dirv.y * rr
	for a in actors + coaches:
		if not _valid_actor(a):
			continue
		if a is Node3D and not (a as Node3D).visible:
			continue
		var ap: Vector3 = a.global_position
		var is_coach: bool = coaches.has(a)
		var head_y: float = a.get_focus_world("head").y + (0.30 if is_coach else 0.18)
		if p.y < head_y:
			# 教练走动路线正好在选手席与机位之间：留更大躲避半径，别让教练从镜头前贴脸走过挡住学员
			var rad := 0.66 if is_coach else 0.46
			if a.has_method("camera_distance_scale"):
				rad *= clampf(float(a.camera_distance_scale()), 1.0, 1.25)
			var d2 := Vector2(p.x - ap.x, p.z - ap.z)
			var dl2 := d2.length()
			if dl2 < rad:
				var dir2 := d2 / dl2 if dl2 > 0.001 else Vector2(p.x - target.x, p.z - target.z)
				if dir2.length() < 0.001:
					dir2 = Vector2(1, 0)
				dir2 = dir2.normalized()
				p.x = ap.x + dir2.x * rad
				p.z = ap.z + dir2.y * rad
	# 人物特写时教练/旁人正好卡在机位→主体连线上：把机位横向让开并从其肩上方拍（否则画面中间一条“背影”）
	var kk := String(_shot.get("kind", ""))
	if (kk == "actor_orbit" or kk == "chair_detail" or kk == "coach_shot") and p.distance_to(target) < 8.5:
		var vx := target.x - p.x
		var vz := target.z - p.z
		var vlen := sqrt(vx * vx + vz * vz)
		if vlen > 0.5:
			var dx := vx / vlen
			var dz := vz / vlen
			var px := -dz
			var pz := dx
			for a in coaches:
				if not _valid_actor(a):
					continue
				if a is Node3D and not (a as Node3D).visible:
					continue
				var ap2: Vector3 = a.global_position
				var rx := ap2.x - p.x
				var rz := ap2.z - p.z
				var along := rx * dx + rz * dz
				if along < 0.25 or along > vlen - 0.35:
					continue
				var lat := rx * px + rz * pz
				if absf(lat) < 0.9:
					# 往教练另一侧让开，并抬高到其头顶上方一点
					var sgn := 1.0 if lat >= 0.0 else -1.0
					var mv := 0.98 - absf(lat)
					p.x -= px * sgn * mv
					p.z -= pz * sgn * mv
					p.y = maxf(p.y, 2.74)
	return p


func _apply(state: Dictionary) -> void:
	var pos: Vector3 = state["pos"]
	var target: Vector3 = state["target"]
	var fov: float = state["fov"]
	var dir := target - pos
	if dir.length() < 0.05:
		dir = Vector3(0, 0, -1)
	var basis := Basis.looking_at(dir.normalized(), UP)
	cam.global_transform = Transform3D(basis, pos)
	cam.fov = fov
	_last_pos = pos
	_last_target = target
	_last_fov = fov


func _start_shot(shot: Dictionary, blend: float) -> void:
	if shot.is_empty():
		shot = _make_wide("wide", 4.0)
	if _log_shots:
		var an = shot.get("actor")
		var aname := "?"
		if an != null and is_instance_valid(an) and an.get("display_name") != null:
			aname = str(an.get("display_name"))
		print("[cam] %s style=%s dur=%.1f actor=%s" % [shot.get("kind", "?"), shot.get("style", "-"), float(shot.get("dur", 0.0)), aname])
	_shot = shot
	_shot_started_t = _time
	# 事件可能在队列里排了一会儿，演员已经换位置：开机前按当前站位重算“开阔侧”
	if shot.has("actor") and _valid_actor(shot.get("actor")) and String(shot.get("kind", "")) in ["actor_orbit", "chair_detail", "coach_shot"]:
		shot["side"] = _side_for(shot.get("actor"), float(shot.get("az0", 0.70)), float(shot.get("radius0", 3.5)), float(shot.get("h0", 0.44)))
	_shot_t = 0.0
	_shot_idx += 1
	_last_kind = String(shot.get("kind", "?"))
	_blend_dur = clampf(blend, 0.28, 0.95)
	_blend_t = 0.0
	# 记住当前镜头位置，用于平滑过渡
	if cam != null:
		var cur_target := _last_target
		if cur_target == Vector3.ZERO:
			cur_target = cam.global_position - cam.global_transform.basis.z * 8.0
		_last_target = cur_target
		_last_pos = cam.global_position
		_last_fov = cam.fov


func _eval_shot(shot: Dictionary, u: float) -> Dictionary:
	match String(shot.get("kind", "")):
		"wide_push", "wide":
			var p: Dictionary = presets.get(String(shot.get("preset", "CAM_FinalWide")), {})
			if p.is_empty():
				p = {"xf": Transform3D(Basis(), Vector3(9, 12, 24)), "fov": 60.0}
			return _eval_wide(p, u, float(shot.get("push", 2.8)), float(shot.get("drift", 0.9)))
		"grand_wide":
			return _eval_grand_wide(shot, u)
		"group_orbit":
			return _eval_group_orbit(shot, u)
		"crane":
			return _eval_crane(shot, u)
		"preset_glide":
			return _eval_preset_glide(shot, u)
		"actor_orbit", "coach_shot":
			return _eval_actor_orbit(shot, u)
		"chair_detail":
			return _eval_chair_detail(shot, u)
	return {}


func _ease(u: float) -> float:
	u = clampf(u, 0.0, 1.0)
	return u * u * (3.0 - 2.0 * u)


func _eval_wide(p: Dictionary, u: float, push: float = 2.8, drift: float = 0.9) -> Dictionary:
	var xf: Transform3D = p["xf"]
	var fwd := -xf.basis.z
	var right := xf.basis.x
	var e := _ease(u)
	# 缓慢推近 + 侧向漂移 + 略微下降，始终保持运动
	var pos := xf.origin + fwd * (push * e) + right * (drift * 0.5 - drift * e) + UP * (0.35 * e)
	var target := xf.origin + fwd * 30.0 + right * (drift * 0.35 * e) + UP * (-0.25 * e)
	return {"pos": pos, "target": target, "fov": lerpf(float(p.get("fov", 55.0)), float(p.get("fov", 55.0)) * 0.94, e)}


## 全场馆“大境”：高位远景慢推 + 横移 + 轻微升降，把 97 灯环、4 木屋、两组选手席/监管席一次收进画面
func _eval_grand_wide(shot: Dictionary, u: float) -> Dictionary:
	var p: Dictionary = presets.get(String(shot.get("preset", "CAM_FinalWide")), {})
	if p.is_empty():
		p = {"xf": Transform3D(Basis(), Vector3(10.5, 13.0, 26.5)), "fov": 58.0}
	var xf: Transform3D = p["xf"]
	var fwd := -xf.basis.z
	var right := xf.basis.x
	var e := _ease(u)
	var push := float(shot.get("push", 3.4))
	var drift := float(shot.get("drift", 2.2))
	var rise := float(shot.get("rise", 0.3))
	var pos := xf.origin + fwd * (push * e) + right * (drift * (0.5 - e)) + UP * (rise * e)
	var target := xf.origin + fwd * 30.0 + right * (drift * 0.30 * e) + UP * (-0.20 * e)
	var fov0 := float(p.get("fov", 55.0))
	return {"pos": pos, "target": target, "fov": lerpf(fov0, fov0 * 0.93, e)}


func _make_grand_wide() -> Dictionary:
	# 实测构图最好的几个“大境”机位：高空四角全景（场馆看台/灯架/97 灯环/舞台全貌）+ 场边大广角（木屋+主舞台）
	var wides := ["CAM_FinalWide", "CAM_AudienceWide", "CAM_AltWide", "CAM_MV_AudA", "CAM_MV_AudB", "CAM_SHOW_Wide"]
	var pick: String = wides[_fallback_cursor % wides.size()]
	_fallback_cursor += 1
	if not presets.has(pick):
		pick = "CAM_FinalWide"
	return {"kind": "grand_wide", "preset": pick, "dur": 5.6, "priority": 0, "src": "grand",
		"push": _rng.randf_range(2.4, 3.8), "drift": _rng.randf_range(1.4, 2.6), "rise": _rng.randf_range(-0.4, 0.5), "blend": 0.72}


## 演员聚簇重心：5 人分散在舞台两侧（求生者席 + 监管者席）时，取最大的一簇，
## 避免群像轨道中心落在两队中间导致一侧选手被裁出画面。
func _cluster_center() -> Vector3:
	var pts: Array = []
	for a in actors:
		if _valid_actor(a) and (not (a is Node3D) or (a as Node3D).visible):
			pts.append(a.get_focus_world("chest"))
	if pts.is_empty():
		return show_center
	var best_i := 0
	var best_n := -1
	for i in range(pts.size()):
		var pi: Vector3 = pts[i]
		var n := 0
		for j in range(pts.size()):
			var pj: Vector3 = pts[j]
			if Vector2(pi.x - pj.x, pi.z - pj.z).length() <= 3.8:
				n += 1
		if n > best_n:
			best_n = n
			best_i = i
	var anchor: Vector3 = pts[best_i]
	var gc := Vector3.ZERO
	var gn := 0
	for p in pts:
		if Vector2(anchor.x - p.x, anchor.z - p.z).length() <= 3.8:
			gc += p
			gn += 1
	var c := gc / float(maxi(1, gn))
	c.y = show_center.y
	return c


func _eval_group_orbit(shot: Dictionary, u: float) -> Dictionary:
	var e := _ease(u)
	var c: Vector3 = shot.get("center", show_center)
	if bool(shot.get("use_group", false)):
		c = _cluster_center()
	var az := lerpf(float(shot.get("az0", -0.5)), float(shot.get("az1", 0.3)), e)
	var r := lerpf(float(shot.get("r0", 5.6)), float(shot.get("r1", 4.7)), e)
	var y := lerpf(float(shot.get("y0", 3.3)), float(shot.get("y1", 2.8)), e)
	var pos := c + Vector3(sin(az) * r, y - c.y, cos(az) * r)
	var target := c + Vector3(0, lerpf(0.4, 0.1, e), 0) + Vector3(cos(az), 0, -sin(az)) * (0.3 * (e - 0.5))
	return {"pos": pos, "target": target, "fov": lerpf(float(shot.get("fov0", 46.0)), float(shot.get("fov1", 41.0)), e)}


func _eval_crane(shot: Dictionary, u: float) -> Dictionary:
	var e := _ease(u)
	var c: Vector3 = shot.get("center", show_center)
	if bool(shot.get("use_group", false)):
		c = _cluster_center()
	if bool(shot.get("blend_center", false)):
		c = c.lerp(show_center, 0.45)
		c.y = show_center.y
	var az := lerpf(float(shot.get("az0", -0.9)), float(shot.get("az1", 0.55)), e)
	var r := lerpf(float(shot.get("r0", 4.6)), float(shot.get("r1", 9.6)), e)
	var y := lerpf(float(shot.get("y0", 3.1)), float(shot.get("y1", 7.6)), e)
	var pos := c + Vector3(sin(az) * r, y - c.y, cos(az) * r)
	var target := c + Vector3(lerpf(-0.4, 0.4, e), lerpf(-0.35, 0.35, e), 0)
	return {"pos": pos, "target": target, "fov": lerpf(float(shot.get("fov0", 44.0)), float(shot.get("fov1", 36.0)), e)}


func _eval_preset_glide(shot: Dictionary, u: float) -> Dictionary:
	var e := _ease(u)
	var a: Dictionary = presets.get(String(shot.get("from", "CAM_MV_AudA")), {})
	var b: Dictionary = presets.get(String(shot.get("to", "CAM_SHOW_Wide")), {})
	if a.is_empty() or b.is_empty() or a == b:
		return _eval_group_orbit({"az0": -0.7, "az1": 0.35, "r0": 8.4, "r1": 7.4, "y0": 5.0, "y1": 4.5}, u)
	var xa: Transform3D = a["xf"]
	var xb: Transform3D = b["xf"]
	var ta := xa.origin - xa.basis.z * 18.0
	var tb := xb.origin - xb.basis.z * 18.0
	var pos := xa.origin.lerp(xb.origin, e) + UP * (sin(e * PI) * 0.35)
	# 用二次贝塞尔让相机绕开直线（更像摇臂弧线）
	# 两条预设机位直线连线常穿过演员/桌面/椅背（画面会突然怼到后脑勺），中间抬高成摇臂弧线
	var ctrl := xa.origin.lerp(xb.origin, 0.5) + UP * 4.2 + xa.basis.x * 1.0
	var q0 := xa.origin.lerp(ctrl, e)
	var q1 := ctrl.lerp(xb.origin, e)
	pos = q0.lerp(q1, e)
	var target := ta.lerp(tb, e)
	return {"pos": pos, "target": target, "fov": lerpf(float(a.get("fov", 50.0)), float(b.get("fov", 45.0)), e)}


func _eval_actor_orbit(shot: Dictionary, u: float) -> Dictionary:
	var a = shot.get("actor")
	if not _valid_actor(a):
		return {}
	var c: Vector3 = a.get_focus_world("chest")
	var f: Vector3 = a.get_facing_dir()
	f.y = 0.0
	if f.length() < 0.01:
		f = Vector3(0, 0, 1)
	f = f.normalized()
	var right := UP.cross(f).normalized()
	var e := _ease(u)
	var side := float(shot.get("side", 1.0))
	var az := lerpf(side * float(shot.get("az0", 0.6)), side * float(shot.get("az1", 0.25)), e)
	var r := lerpf(float(shot.get("radius0", 2.8)), float(shot.get("radius1", 2.0)), e) * _dist_scale(a)
	var h := lerpf(float(shot.get("h0", 0.35)), float(shot.get("h1", 0.18)), e)
	var pos := c + f * (cos(az) * r) + right * (sin(az) * r) + UP * h
	var look_up := float(shot.get("look_up", 0.06))
	var target := c + UP * look_up + right * (float(shot.get("look_side", 0.0)) * (e - 0.5))
	# 轻微手持呼吸感（只给特写，幅度 1–2 厘米）
	var hh := float(shot.get("handheld", 0.0))
	if hh > 0.0:
		var t := _time
		pos += f * (sin(t * 1.7 + 0.3) * hh) + right * (sin(t * 2.3) * hh * 0.8) + UP * (sin(t * 2.9 + 1.0) * hh * 0.6)
		target += right * (sin(t * 1.1) * hh * 1.2) + UP * (sin(t * 1.9 + 0.4) * hh)
	return {"pos": pos, "target": target, "fov": lerpf(float(shot.get("fov0", 37.0)), float(shot.get("fov1", 30.0)), e)}


func _eval_chair_detail(shot: Dictionary, u: float) -> Dictionary:
	var a = shot.get("actor")
	if not _valid_actor(a):
		return {}
	var c: Vector3 = a.get_focus_world("chair")
	var f: Vector3 = a.get_facing_dir()
	f.y = 0.0
	if f.length() < 0.01:
		f = Vector3(0, 0, 1)
	f = f.normalized()
	var right := UP.cross(f).normalized()
	var e := _ease(u)
	var sd := float(shot.get("side", 1.0))
	# 与落座特写同侧的前侧 3/4 俯视（原先后侧低机位站进教练走廊/邻座身后，画面全是后脑勺）
	var az := lerpf(sd * float(shot.get("az0", 0.64)), sd * float(shot.get("az1", 0.26)), e)
	var r := lerpf(float(shot.get("radius0", 3.6)), float(shot.get("radius1", 2.85)), e) * _dist_scale(a)
	var h := lerpf(float(shot.get("h0", 0.70)), float(shot.get("h1", 0.42)), e)
	var pos := c + f * (cos(az) * r) + right * (sin(az) * r) + UP * h
	var target := c + UP * 0.02 + f * 0.05
	var hh := 0.006
	pos += right * (sin(_time * 2.1) * hh)
	return {"pos": pos, "target": target, "fov": lerpf(float(shot.get("fov0", 40.0)), float(shot.get("fov1", 33.0)), e)}


func _valid_actor(a) -> bool:
	return a != null and is_instance_valid(a) and a.has_method("get_focus_world") and a.has_method("get_facing_dir")


## 教练走动时调用：这个位置是否正挡着当前特写（离主体太近，或卡在机位→主体视线走廊上）
## 挡着就先站定别走，免得镜头特写里突然横穿一个教练（宿主里常见“运镜冲突”）
func blocks_closeup(pos: Vector3, radius: float = 2.5) -> bool:
	if not enabled or _shot.is_empty():
		return false
	var k := String(_shot.get("kind", ""))
	if k != "actor_orbit" and k != "chair_detail" and k != "coach_shot":
		return false
	var a = _shot.get("actor", _shot.get("src_actor"))
	if not _valid_actor(a):
		return false
	var c: Vector3 = a.get_focus_world("chest")
	if Vector2(pos.x - c.x, pos.z - c.z).length() < radius:
		return true
	var cp: Vector3 = cam.global_position if cam != null else _last_pos
	var seg := Vector2(c.x - cp.x, c.z - cp.z)
	var sl := seg.length()
	if sl > 0.5:
		var rel := Vector2(pos.x - cp.x, pos.z - cp.z)
		var t := clampf(rel.dot(seg) / (sl * sl), 0.0, 1.0)
		if t > 0.04 and t < 0.92 and rel.distance_to(seg * t) < 0.90:
			return true
	return false


func _dist_scale(a) -> float:
	if a != null and is_instance_valid(a) and a.has_method("camera_distance_scale"):
		return float(a.camera_distance_scale())
	return 1.0


func _shot_valid(shot: Dictionary) -> bool:
	var k := String(shot.get("kind", ""))
	if k == "actor_orbit" or k == "chair_detail" or k == "coach_shot":
		return _valid_actor(shot.get("actor"))
	return true


func _pick_valid(list: Array):
	for i in range(list.size()):
		var a = list[(_fallback_cursor + i) % list.size()]
		if _valid_actor(a):
			_fallback_cursor += 1
			return a
	return null


func _make_wide(style: String, dur: float) -> Dictionary:
	var presets_cycle := ["CAM_FinalWide", "CAM_SHOW_Wide", "CAM_MV_WideAud"]
	var pick: String = presets_cycle[_fallback_cursor % presets_cycle.size()]
	_fallback_cursor += 1
	var push := 3.2 if style == "establish" else 2.0
	return {"kind": "wide_push", "preset": pick, "dur": dur, "priority": 0, "push": push, "drift": 0.8, "blend": 0.4}


func _make_group_orbit() -> Dictionary:
	var side := 1.0 if _fallback_cursor % 2 == 0 else -1.0
	_fallback_cursor += 1
	return {"kind": "group_orbit", "dur": 4.8, "priority": 0, "use_group": true,
		"az0": side * _rng.randf_range(0.35, 0.7), "az1": side * _rng.randf_range(1.0, 1.35),
		"r0": _rng.randf_range(5.0, 5.6), "r1": _rng.randf_range(4.2, 4.8),
		"y0": _rng.randf_range(2.9, 3.3), "y1": _rng.randf_range(2.5, 2.9),
		"fov0": 45.0, "fov1": 39.0, "blend": 0.36}


func _make_crane() -> Dictionary:
	var side := 1.0 if _fallback_cursor % 2 == 0 else -1.0
	_fallback_cursor += 1
	return {"kind": "crane", "dur": 5.2, "priority": 0, "center": show_center,
		"use_group": true, "blend_center": true,
		"az0": side * 1.15, "az1": -side * 0.45,
		"r0": 5.0, "r1": 9.4, "y0": 3.4, "y1": 7.6,
		"fov0": 50.0, "fov1": 38.0, "blend": 0.4}


func _make_preset_glide() -> Dictionary:
	var pairs := [["CAM_MV_AudA", "CAM_SHOW_Wide"], ["CAM_Tableau", "CAM_SHOW_Orbit"], ["CAM_MV_AudB", "CAM_SHOW_Wide"]]
	var pr: Array = pairs[_fallback_cursor % pairs.size()]
	_fallback_cursor += 1
	return {"kind": "preset_glide", "dur": 4.6, "priority": 0, "from": pr[0], "to": pr[1], "blend": 0.55}


func _next_fallback() -> Dictionary:
	if _shot.get("priority", 0) == 0:
		_fallback_cursor += 1
	var mode := _fallback_cursor % 8
	match mode:
		0:
			return _make_wide("wide", 4.2)
		1:
			var s := _make_actor_study()
			if not s.is_empty():
				return s
			return _make_group_orbit()
		2:
			return _make_group_orbit()
		3:
			var s2 := _make_actor_study()
			if not s2.is_empty():
				return s2
			return _make_wide("wide", 4.0)
		4:
			return _make_crane()
		5:
			return _make_grand_wide()
		6:
			return _make_preset_glide()
		_:
			var s3 := _make_actor_study()
			if not s3.is_empty():
				return s3
			return _make_group_orbit()


func _make_actor_study() -> Dictionary:
	if actors.is_empty():
		return {}
	# 轮询演员，优先找已经坐下的；没有就挑任意有效的
	for attempt in range(actors.size()):
		var a = actors[(_actor_cursor + attempt) % actors.size()]
		if not _valid_actor(a):
			continue
		_actor_cursor = (_actor_cursor + attempt + 1) % actors.size()
		var style := _rng.randi_range(0, 2)
		match style:
			0:  # 环绕特写
				return {"actor": a, "kind": "actor_orbit", "dur": 4.2, "priority": 0, "style": "study_orbit",
					"side": _side_for(a, 0.82, 3.8, 0.44), "radius0": 3.8, "radius1": 2.65, "az0": 0.82, "az1": 0.25,
					"h0": 0.44, "h1": 0.22, "fov0": 38.0, "fov1": 32.0, "look_up": 0.11, "handheld": 0.01, "blend": 0.32}
			1:  # 推近特写
				return {"actor": a, "kind": "actor_orbit", "dur": 3.9, "priority": 0, "style": "study_push",
					"side": _side_for(a, 0.68, 4.1, 0.46), "radius0": 4.1, "radius1": 2.65, "az0": 0.68, "az1": 0.23,
					"h0": 0.46, "h1": 0.22, "fov0": 39.0, "fov1": 31.0, "look_up": 0.11, "handheld": 0.008, "blend": 0.3}
			_:  # 从侧后方滑到正面
				return {"actor": a, "kind": "actor_orbit", "dur": 4.3, "priority": 0, "style": "study_slide",
					"side": _side_for(a, 0.95, 3.7, 0.38), "radius0": 3.7, "radius1": 2.70, "az0": 0.95, "az1": 0.24,
					"h0": 0.38, "h1": 0.22, "fov0": 36.0, "fov1": 32.0, "look_up": 0.11, "handheld": 0.012, "blend": 0.35}
	return {}


func force_shot(actor_index: int, style: String, dur: float = 4.0) -> void:
	# 调试/截图用：直接切到指定镜头并保持到 dur 结束
	if style == "wide" or style == "group":
		request_shot(-1, style, true)
	elif request_shot(actor_index, style, true):
		pass
	_shot["dur"] = dur


func debug_state() -> String:
	var an = _shot.get("actor")
	var aname := "-"
	if an != null and is_instance_valid(an) and an.get("display_name") != null:
		aname = str(an.get("display_name"))
	var cp := Vector3.ZERO
	if cam != null:
		cp = cam.global_position
	return "shot=%s style=%s actor=%s t=%.2f dur=%.2f queue=%d cam=(%.2f,%.2f,%.2f)" % [
		_shot.get("kind", "-"), _shot.get("style", "-"), aname, _shot_t, float(_shot.get("dur", 0.0)), _queue.size(), cp.x, cp.y, cp.z]

extends Node
## 自动巡演 / 证据采集：godot --path godot -- --auto-picks --tour <输出目录>
## 跟随真实节目时间线（入场 → 打招呼 → 拉椅 → 坐下 → 坐姿互动），逐阶段切机位截图，
## 最后再切回自动导播验证几组“选人特写/推近/拉椅细节/全景”镜头。

var stage
var out_dir := ""


func start(st, dir: String) -> void:
	stage = st
	out_dir = dir.trim_suffix("/") + "/"
	DirAccess.make_dir_recursive_absolute(out_dir)
	await get_tree().process_frame
	await _run()


func _a(slot: int):
	for a in stage._actors:
		if is_instance_valid(a) and int(a.slot) == slot:
			return a
	return null


func _count_state(state_name: String) -> int:
	var n := 0
	for a in stage._actors:
		if is_instance_valid(a) and a.state_name() == state_name:
			n += 1
	return n


func _wait(cond: Callable, timeout_sim: float, tag: String) -> bool:
	var t0: float = stage._sim_t
	while not cond.call():
		await get_tree().process_frame
		if stage._sim_t - t0 > timeout_sim:
			print("[tour] TIMEOUT waiting %s (sim=%.2f)" % [tag, stage._sim_t])
			return false
	return true


func _wait_sim(sec: float) -> void:
	var t0: float = stage._sim_t
	while stage._sim_t - t0 < sec:
		await get_tree().process_frame


func _cam(eye: Vector3, look: Vector3, fov: float) -> void:
	var cam: Camera3D = stage._cam
	cam.global_position = eye
	cam.look_at(look, Vector3.UP)
	cam.fov = fov
	cam.current = true
	stage.snap_auto_exposure()
	await get_tree().process_frame


func _shot(file_name: String) -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := out_dir + file_name
	var err := img.save_png(path)
	print("[tour] shot %s err=%d sim=%.2f %s" % [path, err, stage._sim_t, stage._director.debug_state() if stage._director else ""])


func _around(seat: Vector3, yaw: float, side: float, az: float, r: float, h: float, lu := 0.07) -> Array:
	var f := Vector3(sin(yaw), 0.0, cos(yaw)).normalized()
	var right := Vector3.UP.cross(f).normalized()
	var c := seat + Vector3(0.0, 0.88, 0.0)
	var eye := c + f * (cos(az) * r) + right * (sin(side * az) * r) + Vector3(0.0, h, 0.0)
	return [eye, c + Vector3(0.0, lu, 0.0)]


func _seated_cam(slot: int) -> Array:
	var def: Dictionary = stage.STATION_DEFS[slot]
	var seat: Vector3 = def["seat_pos"]
	var yaw: float = float(def["seat_yaw"])
	var f := Vector3(sin(yaw), 0.0, cos(yaw)).normalized()
	var right := Vector3.UP.cross(f).normalized()
	var c := seat + Vector3(0.0, 0.86, 0.0) + f * 0.02
	var side := 1.0 if slot % 2 == 0 else -1.0
	var r := 2.70 if slot < 4 else 3.25
	var az := 0.60
	var h := 0.36
	var eye := c + f * (cos(az) * r) + right * (sin(side * az) * r) + Vector3(0.0, h, 0.0)
	var look := c + Vector3(0.0, 0.12, 0.0)
	return [eye, look, 30.0]


func _run() -> void:
	stage.auto_director = false
	if stage._director:
		stage._director.set_enabled(false)
	print("[tour] start dir=%s" % out_dir)

	# ---------- 0. 等演员出场 ----------
	await _wait(func(): return stage._actors.size() >= 5, 15.0, "actors spawned")

	# ---------- 1. 入场：走道走来 ----------
	await _wait(func(): return _a(0) != null and _a(0).state_name() == "ENTER" and _a(0).global_position.x < 4.55, 12.0, "enter start")
	_cam(Vector3(5.4, 3.05, 8.2), Vector3(2.3, 1.85, 3.7), 40.0)
	await _wait(func(): return _a(0).global_position.x < 3.95, 6.0, "enter mid")
	await _shot("01_enter_wide.png")
	await _wait(func(): return _a(0).global_position.x < 3.25, 6.0, "enter close")
	var p0: Vector3 = _a(0).global_position
	_cam(Vector3(p0.x + 1.5, 2.55, p0.z + 2.55), Vector3(p0.x - 0.05, 1.95, p0.z), 33.0)
	await _shot("02_enter_close.png")

	# ---------- 2. 和观众打招呼 ----------
	await _wait(func(): return _count_state("GREET") >= 4, 14.0, "greet")
	_cam(Vector3(0.35, 2.72, 8.9), Vector3(-0.65, 1.88, 4.45), 38.0)
	await _shot("03_greet_wide.png")
	var g0: Vector3 = _a(0).global_position
	_cam(Vector3(g0.x + 1.05, 2.86, g0.z + 2.95), Vector3(g0.x, 2.24, g0.z), 37.0)
	await _shot("04_greet_close.png")
	_cam(Vector3(2.0, 2.55, 8.3), Vector3(-0.2, 1.86, 4.5), 37.0)
	await _shot("05_greet_wide_b.png")

	# ---------- 3. 走到椅子后拉椅 ----------
	await _wait(func(): return _a(0) != null and _a(0).state_name() == "CHAIR_PULL" and _a(0)._state_t > 0.95, 18.0, "chair pull")
	# 桌面挡板高 1.6m：拉椅/落座从椅子侧后方略高处拍（与导播 chair 镜头同机位逻辑）
	var d0: Dictionary = stage.STATION_DEFS[0]
	var pc: Array = _around(d0["seat_pos"], float(d0["seat_yaw"]), 1.0, 1.72, 3.75, 0.50, 0.34)
	_cam(pc[0], pc[1], 42.0)
	await _shot("06_chair_pull_a.png")
	await _wait(func(): return _a(0)._state_t > 1.75, 4.0, "chair pull late")
	pc = _around(d0["seat_pos"], float(d0["seat_yaw"]), 1.0, 1.42, 3.30, 0.40, 0.22)
	_cam(pc[0], pc[1], 38.0)
	await _shot("07_chair_pull_b.png")
	# 另一名选手拉椅（医生）
	if _a(1) != null and _a(1).state_name() == "CHAIR_PULL":
		var d1: Dictionary = stage.STATION_DEFS[1]
		pc = _around(d1["seat_pos"], float(d1["seat_yaw"]), -1.0, 1.58, 3.55, 0.46, 0.30)
		_cam(pc[0], pc[1], 40.0)
		await _shot("08_chair_pull_actor1.png")

	# ---------- 4. 坐下瞬间 ----------
	await _wait(func(): return _a(0) != null and _a(0).state_name() == "SIT" and _a(0)._state_t > 0.40, 8.0, "sit")
	pc = _around(d0["seat_pos"], float(d0["seat_yaw"]), 1.0, 1.45, 3.45, 0.42, 0.10)
	_cam(pc[0], pc[1], 38.0)
	await _shot("09_sit.png")

	# ---------- 5. 全员坐下后的坐姿互动 ----------
	await _wait(func(): return _count_state("SEATED") >= 5, 28.0, "all seated")
	await _wait_sim(0.9)
	for i in range(5):
		var sc: Array = _seated_cam(i)
		_cam(sc[0], sc[1], sc[2])
		await _shot("10_seated_%d.png" % i)
		await _wait_sim(0.35)

	# 桌面风扇 + 手机（工位 0 / 工位 1）
	_cam(Vector3(-1.35, 2.15, 4.95), Vector3(-3.05, 1.74, 4.25), 28.0)
	await _shot("15_desk_phone_fan_s0.png")
	_cam(Vector3(-3.82, 2.24, 5.72), Vector3(-2.42, 1.66, 4.58), 30.0)
	await _shot("16_desk_phone_fan_s1.png")

	# 全场馆灯光秀：大远景 + 看台内视角
	var wide: Dictionary = stage._presets.get("CAM_FinalWide", {"xf": Transform3D(Basis(), Vector3(9, 12, 24)), "fov": 60.0})
	var wxf: Transform3D = wide["xf"]
	_cam(wxf.origin, wxf.origin - wxf.basis.z * 10.0, float(wide["fov"]))
	await _shot("17_wide_show_light.png")
	await _wait_sim(0.55)
	await _shot("18_wide_show_light_b.png")
	_cam(Vector3(13.5, 6.2, 13.0), Vector3(-2.0, 3.2, 0.0), 52.0)
	await _shot("19_bowl_show_beams.png")
	await _wait_sim(0.5)
	await _shot("20_bowl_show_beams_b.png")
	_cam(Vector3(-12.5, 6.4, 12.5), Vector3(1.0, 3.0, 0.0), 52.0)
	await _shot("21_bowl_show_beams_c.png")

	# ---------- 6. 自动导播验证（选人特写 / 推近 / 拉椅细节 / 群像 / 全景）----------
	stage.auto_director = true
	stage._director.set_enabled(true)
	stage._director.start()
	var plan := [[0, "orbit"], [1, "push"], [2, "chair"], [3, "orbit"], [4, "push"]]
	for item in plan:
		stage._director.force_shot(int(item[0]), String(item[1]), 60.0)
		await _wait_sim(1.55)
		await _shot("30_auto_actor%d_%s.png" % [int(item[0]), String(item[1])])
		await _wait_sim(0.3)
	stage._director.force_shot(-1, "group", 60.0)
	await _wait_sim(1.4)
	await _shot("31_auto_group.png")
	stage._director.force_shot(-1, "wide", 60.0)
	await _wait_sim(1.2)
	await _shot("32_auto_wide.png")

	print("[tour] DONE shots in %s" % out_dir)
	await get_tree().process_frame
	get_tree().quit()

extends Node3D
## 3DBP Stage —— RFS 电竞馆实时舞台（Godot 4.8 / Forward+）
##
## 功能总览：
##  - 载入 Blender 场馆（97 盏实时灯 + 体积雾 + 27 机位，原有能力保留）
##  - 用 4 间高精度 PBR 木屋替换低模 GEO-Audience-Hut*，舱内射灯实时摆动 + 交替闪烁
##  - 5 个选手工位：桌面摇头风扇 + 带实时 UI 屏幕的手机
##  - BP 选人后角色（4 求生 + 1 监管）从走道入场 → 和观众打招呼 → 走到椅子后拉椅 → 坐下 → 各自玩手机/调设备/聊天
##  - 自动导播 CamDirector：推拉、环绕、跟拍、摇臂、低机位细节；选人/事件即时给特写
##  - IPC 127.0.0.1:45700（JSON 行，兼容原有指令并扩展 director / shot / light_show / debug）

const CharActor := preload("res://scripts/char_actor.gd")
const DeskProps := preload("res://scripts/desk_props.gd")
const PhoneUI := preload("res://scripts/phone_ui.gd")
const CabinManager := preload("res://scripts/cabin_manager.gd")
const CamDirector := preload("res://scripts/camera_director.gd")
const CoachActor := preload("res://scripts/coach_actor.gd")
const VenueLights := preload("res://scripts/venue_lights.gd")
const ShowTour := preload("res://scripts/show_tour.gd")

@export_group("资产")
@export var glb_path := "res://assets/rfs_stage_shell.glb"
@export var cameras_json := "res://assets/cameras.json"
@export var lights_json := "res://assets/lights.json"

@export_group("渲染标定（对齐 Blender）")
@export var light_gain := 0.012
@export var exposure := 0.45
@export var dynamic_prefixes: PackedStringArray = ["LGT_Mover_", "RF_BeamIn", "LGT_Strobe", "LGT_Blind"]
@export var load_all_lights := true
@export var volumetric_fog_density := 0.006

@export_group("机位")
@export var default_camera := "CAM_FinalWide"
@export var blend_seconds := 1.2
@export var auto_director := true

@export_group("IPC")
@export var ipc_enable := true
@export var ipc_port := 45700

@export_group("BP 人物（馆内）")
@export var character_model_root := ""
@export var survivor_height := 1.72
@export var hunter_height := 1.78

const GROUND_Y := 1.08
const STAGE_CENTER := Vector3(0.0, 2.05, 0.0)
const DEMO_HUNTER := "厂长"
const DEMO_SURVIVORS := ["园丁", "医生", "律师", "慈善家"]

## 5 个工位：椅子初始位置/朝向取自原场景 GLB；greet 是面向观众打招呼的位置
const STATION_DEFS := [
	{
		"slot": 0, "role": "survivor", "style": "garden", "chair": "CHR_Esports_01",
		"seat_pos": Vector3(-3.2269, 1.08, 3.6571), "seat_yaw": 0.0,
		"desk_edge": 0.4429, "stand_lat": 0.26,
		"greet": Vector3(-0.95, 1.08, 4.56),
		"entry": [Vector3(5.05, 1.08, 2.42), Vector3(4.05, 1.08, 3.10), Vector3(2.55, 1.08, 3.92)],
		"approach": [Vector3(-1.75, 1.08, 2.10)],
		"wait": Vector3(-1.75, 1.08, 2.10),
		"pull_off": Vector2(0.55, -0.835),
	},
	{
		"slot": 1, "role": "survivor", "style": "doctor", "chair": "CHR_Esports_02",
		"seat_pos": Vector3(-2.4481, 1.08, 3.9722), "seat_yaw": -0.2442,
		"desk_edge": 0.1317, "stand_lat": 0.0,
		"greet": Vector3(-0.18, 1.08, 4.44),
		"entry": [Vector3(5.05, 1.08, 2.56), Vector3(3.92, 1.08, 3.26), Vector3(2.20, 1.08, 4.04)],
		"approach": [Vector3(0.45, 1.08, 3.05)],
		"wait": Vector3(0.45, 1.08, 3.05),
		"pull_off": Vector2(0.35, -0.94),
	},
	{
		"slot": 2, "role": "survivor", "style": "lawyer", "chair": "CHR_Esports_03",
		"seat_pos": Vector3(-3.7403, 1.08, 3.1266), "seat_yaw": -1.6760,
		"desk_edge": 0.4017, "stand_lat": 0.3,
		"greet": Vector3(0.58, 1.08, 4.34),
		"entry": [Vector3(5.05, 1.08, 2.70), Vector3(3.80, 1.08, 3.42), Vector3(1.85, 1.08, 4.12)],
		"approach": [Vector3(-0.75, 1.08, 2.35)],
		"wait": Vector3(-0.75, 1.08, 2.35),
		"pull_off": Vector2(0.95, -0.31),
	},
	{
		"slot": 3, "role": "survivor", "style": "philanthropist", "chair": "CHR_Esports_04",
		"seat_pos": Vector3(-3.8497, 1.08, 2.3428), "seat_yaw": -1.4490,
		"desk_edge": 0.2924, "stand_lat": 0.0,
		"greet": Vector3(1.34, 1.08, 4.25),
		"entry": [Vector3(5.05, 1.08, 2.84), Vector3(3.70, 1.08, 3.55), Vector3(2.25, 1.08, 4.05)],
		"approach": [Vector3(0.75, 1.08, 1.15)],
		"wait": Vector3(0.75, 1.08, 1.15),
		"pull_off": Vector2(0.90, -0.44),
	},
	{
		"slot": 4, "role": "hunter", "style": "hunter", "chair": "CHR_Esports_05",
		"seat_pos": Vector3(3.9296, 1.08, -3.8253), "seat_yaw": 2.3562,
		"desk_edge": 0.5515, "stand_lat": 0.0,
		"greet": Vector3(3.05, 1.08, 1.95),
		"entry": [Vector3(5.05, 1.08, -1.70), Vector3(4.35, 1.08, -0.20), Vector3(3.82, 1.08, 1.05)],
		"approach": [Vector3(2.72, 1.08, 0.55), Vector3(2.90, 1.08, -1.62)],
		"wait": Vector3(2.90, 1.08, -1.62),
		"pull_off": Vector2(-0.7071, 0.7071),
	},
]

var _cam: Camera3D
var _presets: Dictionary = {}
var _env: Environment
var _tween: Tween
var _server: TCPServer
var _peers: Array[StreamPeerTCP] = []
var _tint := Color(1, 1, 1)
var _stage_root: Node3D
var _cabins: Node3D
var _director
var _venue
var _screens
var _crowd: Node3D
var _actors_root: Node3D
var _props_root: Node3D
var _coaches_root: Node3D
var _stations: Array = []
var _picks_sig := ""
var _actors: Array = []
var _coaches: Array = []
var _desired_hunter := ""
var _desired_survivors: Array = ["", "", "", ""]
var _slot_actors: Array = [null, null, null, null, null]
## 拉椅区互斥：同一时刻只让一名选手在椅区拉椅/落座，其余在等待位排队（避免 4 人挤在 1m 内互相穿模、也方便导播逐个给镜头）
var _chair_zone_survivors: Dictionary = {"busy": null, "queue": []}
var _chair_zone_hunter: Dictionary = {"busy": null, "queue": []}
var _sync_busy := false
var _sim_t := 0.0
var _debug_shot_enabled := false

# CLI 调试参数
var _cli_auto_picks := false
var _cli_force_shot := ""
var _cli_force_at := 8.0
var _force_applied := false
var _cli_no_coaches := false
var _cli_eye := ""
var _cli_look := ""
var _cli_fov := 36.0
var _cli_light_show := true
var _cli_tour_dir := ""
var _cli_quit_sim := 0.0
var _cur_exposure := -1.0
var _expo_scale := 1.0


func _ready() -> void:
	randomize()
	_apply_overrides()
	if _cli_force_at > 0.0:
		pass
	_load_stage()
	await get_tree().process_frame
	_setup_environment()
	_build_screens()
	_fix_desk_materials()
	if not _cli_no_cabins():
		_build_cabins()
	_build_audience()
	_build_stations_and_props()
	_load_cameras()
	_load_lights()
	_actors_root = Node3D.new()
	_actors_root.name = "BpActors"
	add_child(_actors_root)
	_coaches_root = Node3D.new()
	_coaches_root.name = "Coaches"
	add_child(_coaches_root)
	_setup_director()
	_build_coaches()
	if ipc_enable:
		_start_ipc()
	if _cli_eye != "":
		auto_director = false
		_director.enabled = false
		var eye := _parse_vec3(_cli_eye, Vector3(0, 4, 10))
		var look := _parse_vec3(_cli_look, Vector3(0, 2, 4))
		_cam.global_position = eye
		_cam.look_at(look, Vector3.UP)
		_cam.fov = _cli_fov
		print("[stage] debug camera eye=%s look=%s fov=%.1f" % [str(eye), str(look), _cli_fov])
	elif auto_director:
		_director.start()
	else:
		goto_camera(default_camera, true)
	print("[stage] ready %dx%d presets=%d director=%s cabins=%s" % [
		DisplayServer.window_get_size().x, DisplayServer.window_get_size().y, _presets.size(),
		str(auto_director), str(_cabins != null)])
	if _cli_auto_picks:
		call_deferred("_apply_picks", {"hunter": DEMO_HUNTER, "survivors": DEMO_SURVIVORS})
	_maybe_shot()
	if _cli_tour_dir != "":
		if not _cli_auto_picks:
			call_deferred("_apply_picks", {"hunter": DEMO_HUNTER, "survivors": DEMO_SURVIVORS})
		auto_director = false
		if _director:
			_director.set_enabled(false)
		var tour := ShowTour.new()
		tour.name = "ShowTour"
		add_child(tour)
		tour.start(self, _cli_tour_dir)


func _cli_no_cabins() -> bool:
	return OS.get_cmdline_user_args().has("--no-cabins")


## 命令行覆盖：godot --path . -- --gain 0.05 --fog 0.05 --cam CAM_FinalWide --director off --auto-picks
func _apply_overrides() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		var has_next := i + 1 < args.size()
		match args[i]:
			"--gain":
				if has_next:
					light_gain = float(args[i + 1])
					i += 1
			"--fog":
				if has_next:
					volumetric_fog_density = float(args[i + 1])
					i += 1
			"--exposure":
				if has_next:
					exposure = float(args[i + 1])
					i += 1
			"--cam":
				if has_next:
					default_camera = args[i + 1]
					i += 1
			"--director":
				if has_next:
					auto_director = args[i + 1].to_lower() != "off" and args[i + 1] != "0" and args[i + 1] != "false"
					i += 1
			"--auto-picks", "--demo-picks":
				_cli_auto_picks = true
			"--no-coaches":
				_cli_no_coaches = true
			"--timescale":
				if has_next:
					Engine.time_scale = maxf(0.05, float(args[i + 1]))
					i += 1
			"--force-shot":
				if has_next:
					_cli_force_shot = args[i + 1]
					i += 1
			"--force-at":
				if has_next:
					_cli_force_at = float(args[i + 1])
					i += 1
			"--eye":
				if has_next:
					_cli_eye = args[i + 1]
					i += 1
			"--look":
				if has_next:
					_cli_look = args[i + 1]
					i += 1
			"--fov":
				if has_next:
					_cli_fov = float(args[i + 1])
					i += 1
			"--light-show":
				if has_next:
					var v := args[i + 1].to_lower()
					_cli_light_show = not (v == "off" or v == "0" or v == "false")
					i += 1
			"--tour":
				if has_next:
					_cli_tour_dir = args[i + 1]
					i += 1
			"--quit-sim":
				if has_next:
					_cli_quit_sim = float(args[i + 1])
					i += 1
		i += 1


static func _parse_vec3(text: String, fallback: Vector3) -> Vector3:
	var parts := text.split(",")
	if parts.size() < 3:
		return fallback
	return Vector3(float(parts[0]), float(parts[1]), float(parts[2]))


## 无人值守截图：godot --path . -- --shot <out.png> [等待帧数]
func _maybe_shot() -> void:
	var args := OS.get_cmdline_user_args()
	var i := args.find("--shot")
	if i == -1 or i + 1 >= args.size():
		return
	var out_path: String = args[i + 1]
	var wait_frames := 40
	if i + 2 < args.size() and args[i + 2].is_valid_int():
		wait_frames = int(args[i + 2])
	for _f in wait_frames:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var err := img.save_png(out_path)
	print("[stage] shot -> %s err=%d size=%dx%d sim=%.2f director=%s" % [out_path, err, img.get_width(), img.get_height(), _sim_t, _director.debug_state() if _director else "-"])
	get_tree().quit()


# ---------------------------------------------------------------- 场景
func _load_stage() -> void:
	if not ResourceLoader.exists(glb_path):
		push_warning("[stage] 找不到 %s，先用占位地面启动" % glb_path)
		_stage_root = Node3D.new()
		var floor_mesh := MeshInstance3D.new()
		floor_mesh.mesh = PlaneMesh.new()
		_stage_root.add_child(floor_mesh)
		add_child(_stage_root)
		return
	var res := load(glb_path)
	if res is PackedScene:
		_stage_root = res.instantiate()
	else:
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		var err := doc.append_from_file(ProjectSettings.globalize_path(glb_path), state)
		if err != OK:
			push_error("[stage] GLB 解析失败: %s" % err)
			return
		_stage_root = doc.generate_scene(state) as Node3D
	add_child(_stage_root)
	print("[stage] 场景已载入：%s" % glb_path)


func _setup_environment() -> void:
	var we := WorldEnvironment.new()
	_env = Environment.new()
	_env.background_mode = Environment.BG_COLOR
	_env.background_color = Color(0.015, 0.016, 0.02)
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color(0.30, 0.36, 0.48)
	_env.ambient_light_energy = 0.10
	if ClassDB.class_has_integer_constant("Environment", "TONE_MAPPER_AGX"):
		_env.tonemap_mode = ClassDB.class_get_integer_constant("Environment", "TONE_MAPPER_AGX")
	else:
		_env.tonemap_mode = Environment.TONE_MAPPER_ACES
	_env.tonemap_exposure = exposure
	_cur_exposure = exposure
	_env.glow_enabled = true
	_env.glow_intensity = 0.38
	_env.glow_bloom = 0.05
	_env.glow_hdr_threshold = 0.9
	_env.ssao_enabled = true
	_env.ssao_intensity = 1.6
	_env.ssr_enabled = true
	_env.ssr_max_steps = 48
	_env.volumetric_fog_enabled = true
	_env.volumetric_fog_density = volumetric_fog_density
	_env.volumetric_fog_albedo = Color(0.55, 0.62, 0.78)
	_env.volumetric_fog_anisotropy = 0.35
	_env.volumetric_fog_length = 120.0
	we.environment = _env
	add_child(we)


## 场景大屏 / 选手席外屏 / 下面大屏幕的实时动画（流光/波浪/频谱/跑马灯/像素点阵）
func _build_screens() -> void:
	if _stage_root == null:
		return
	var ss := preload("res://scripts/screen_show.gd").new()
	ss.name = "ScreenShow"
	add_child(ss)
	ss.build(_stage_root)
	_screens = ss


## 选手席桌子的贴图是内嵌在 rfs_arena.glb 里的（bufferView），改外部 PNG 不会生效。
## 这里在运行时用「全新深色材质」整体替换桌面碳纤维 / 金属框架 / 椅子铝合金的表面材质，
## 去掉 GLB 自带的清漆（clearcoat roughness 0.08 把强灯反射成“发白”）与高光。
func _fix_desk_materials() -> void:
	if _stage_root == null:
		return
	var carbon_tex: Texture2D = load("res://assets/desk_carbon_dark.png")
	var metal_tex: Texture2D = load("res://assets/desk_metal_dark.png")
	var count := 0
	for mi in _stage_root.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null:
			continue
		for i in range(m.mesh.get_surface_count()):
			var mat := m.get_active_material(i)
			if mat == null or not (mat is StandardMaterial3D):
				continue
			var nm: String = mat.resource_name
			if nm == "MAT_Desk_Carbon":
				var nc := StandardMaterial3D.new()
				if carbon_tex != null:
					nc.albedo_texture = carbon_tex
				nc.albedo_color = Color(0.75, 0.75, 0.78)
				nc.metallic = 0.1
				nc.roughness = 0.82
				nc.specular = 0.0
				m.set_surface_override_material(i, nc)
				count += 1
			elif nm == "MAT_Desk_FrameMetal":
				var nf := StandardMaterial3D.new()
				if metal_tex != null:
					nf.albedo_texture = metal_tex
				nf.albedo_color = Color(0.75, 0.75, 0.78)
				nf.metallic = 0.15
				nf.roughness = 0.85
				nf.specular = 0.0
				m.set_surface_override_material(i, nf)
				count += 1
			elif nm == "CHR_AluMetal":
				# 电竞椅的亮银铝合金框架，压成深枪色，避免反光发白
				var na := StandardMaterial3D.new()
				na.albedo_color = Color(0.2, 0.2, 0.22)
				na.metallic = 0.85
				na.roughness = 0.35
				na.specular = 0.0
				m.set_surface_override_material(i, na)
				count += 1
	print("[desk] desk surfaces darkened:", count)


func _build_audience() -> void:
	if _stage_root == null:
		return
	var crowd := AudienceCrowd.new()
	crowd.name = "AudienceCrowd"
	add_child(crowd)
	_crowd = crowd
	crowd.build(_stage_root, 0.5)


func _build_cabins() -> void:
	_cabins = CabinManager.new()
	_cabins.name = "CabinManager"
	add_child(_cabins)
	_cabins.build(_stage_root)


func _build_stations_and_props() -> void:
	_props_root = Node3D.new()
	_props_root.name = "DeskProps"
	add_child(_props_root)
	for idx in range(STATION_DEFS.size()):
		var def: Dictionary = STATION_DEFS[idx]
		var seat: Vector3 = def["seat_pos"]
		var yaw: float = def["seat_yaw"]
		var d := Vector3(sin(yaw), 0.0, cos(yaw)).normalized()
		var r := Vector3.UP.cross(d).normalized()
		var phone_anchor := Vector3(seat.x + d.x * 0.56 + r.x * 0.20, 1.615, seat.z + d.z * 0.56 + r.z * 0.20)
		var fan_anchor := Vector3(seat.x + d.x * 0.64 - r.x * 0.25, 1.615, seat.z + d.z * 0.64 - r.z * 0.25)
		var prof: Dictionary = CharActor.PROFILES.get(def["style"], CharActor.PROFILES["garden"])
		var accent: Color = prof.get("accent", Color(0.2, 0.78, 1.0))
		var ui := PhoneUI.new()
		ui.name = "PhoneUI_%d" % idx
		ui.accent = accent
		_props_root.add_child(ui)
		var ui_tex: Texture2D = ui.get_texture() if ui.has_method("get_texture") else null
		var dprops := DeskProps.new()
		dprops.name = "Props_%d" % idx
		_props_root.add_child(dprops)
		dprops.build(idx, yaw, fan_anchor, phone_anchor, ui_tex, accent)
		var chair: Node3D = null
		if _stage_root != null:
			var cn := _stage_root.find_child(String(def["chair"]), true, false)
			if cn is Node3D:
				chair = cn as Node3D
			if chair == null:
				push_warning("[stage] 找不到椅子节点 %s" % def["chair"])
		var st := def.duplicate(true)
		st["chair_node"] = chair
		st["chair_home_xf"] = chair.global_transform if chair != null else Transform3D.IDENTITY
		st["props"] = dprops
		st["phone_world"] = phone_anchor
		st["fan_world"] = fan_anchor
		st["ui_tex"] = ui_tex
		_stations.append(st)
		print("[stage] station %d %s chair=%s fan=%s phone=%s" % [idx, def["chair"], str(chair != null), str(fan_anchor.snapped(Vector3.ONE * 0.01)), str(phone_anchor.snapped(Vector3.ONE * 0.01))])


# ---------------------------------------------------------------- 机位
func _load_cameras() -> void:
	_cam = Camera3D.new()
	_cam.name = "StageCamera"
	_cam.near = 0.05
	_cam.far = 600.0
	_cam.current = true
	add_child(_cam)
	if not FileAccess.file_exists(cameras_json):
		push_warning("[stage] 缺 cameras.json，用默认机位")
		_presets["default"] = {"xf": Transform3D(Basis(), Vector3(0, 12, 30)), "fov": 60.0}
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(cameras_json))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("[stage] cameras.json 解析失败")
		return
	var data: Dictionary = parsed
	for c in data.get("cameras", []):
		_presets[c["name"]] = {"xf": _to_transform(c), "fov": float(c.get("fov_y_deg", 60.0))}
	if _presets.is_empty():
		_presets["default"] = {"xf": Transform3D(Basis(), Vector3(0, 12, 30)), "fov": 60.0}


static func _to_transform(c: Dictionary) -> Transform3D:
	var p: Array = c["position"]
	var pos := Vector3(p[0], p[1], p[2])
	if c.has("forward") and c.has("up"):
		var f: Array = c["forward"]
		var u: Array = c["up"]
		var fwd := Vector3(f[0], f[1], f[2]).normalized()
		var up := Vector3(u[0], u[1], u[2]).normalized()
		var z := -fwd
		var x := up.cross(z).normalized()
		var y := z.cross(x).normalized()
		return Transform3D(Basis(x, y, z), pos)
	var q: Array = c["quaternion"]
	var quat := Quaternion(q[1], q[2], q[3], q[0])
	return Transform3D(Basis(quat), pos)


func goto_camera(preset: String, instant := false) -> bool:
	if not _presets.has(preset):
		push_warning("[stage] 无机位 %s" % preset)
		return false
	var p: Dictionary = _presets[preset]
	if _tween and _tween.is_valid():
		_tween.kill()
	_cam.fov = p["fov"]
	if instant:
		_cam.global_transform = p["xf"]
	else:
		_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		_tween.tween_property(_cam, "global_transform", p["xf"], blend_seconds)
		_tween.parallel().tween_property(_cam, "fov", p["fov"], blend_seconds)
	return true


func camera_names() -> Array:
	return _presets.keys()


func _setup_director() -> void:
	_director = CamDirector.new()
	_director.name = "CamDirector"
	add_child(_director)
	_director.configure(_cam, _presets)
	_director.show_center = STAGE_CENTER
	_director.enabled = auto_director


# ---------------------------------------------------------------- 动态灯（原有 97 盏）
func _load_lights() -> void:
	if not FileAccess.file_exists(lights_json):
		push_warning("[stage] 缺 lights.json，跳过动态灯")
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(lights_json))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("[stage] lights.json 解析失败")
		return
	var data: Dictionary = parsed
	var n := 0
	var n_dyn := 0
	var items: Array = []
	for L in data.get("lights", []):
		var is_dyn := _is_dynamic(L["name"])
		if not is_dyn and not load_all_lights:
			continue
		var node: Light3D
		match L["light_type"]:
			"SPOT":
				var s := SpotLight3D.new()
				s.spot_range = 90.0
				s.spot_angle = clampf(float(L.get("spot_size_deg", 25.0)) * 0.5, 1.0, 89.0)
				s.spot_angle_attenuation = 0.65
				node = s
			"AREA":
				var o := OmniLight3D.new()
				o.omni_range = 45.0
				node = o
			_:
				var o2 := OmniLight3D.new()
				o2.omni_range = 45.0
				node = o2
		node.name = String(L["name"]).replace(".", "_")
		node.transform = _to_transform(L)
		var c: Array = L["color"]
		node.light_color = Color(c[0], c[1], c[2])
		node.light_energy = float(L["energy_w"]) * light_gain
		node.set_meta("base_energy", node.light_energy)
		node.set_meta("dynamic", is_dyn)
		node.light_volumetric_fog_energy = 1.0
		node.shadow_enabled = false
		add_child(node)
		n += 1
		if is_dyn:
			n_dyn += 1
		var lp: Array = L.get("position", [0.0, 0.0, 0.0])
		var base_pos := Vector3(float(lp[0]), float(lp[1]), float(lp[2]))
		items.append({
			"node": node, "name": String(L["name"]), "pos0": base_pos,
			"e0": node.light_energy, "c0": node.light_color,
			"placeholder": base_pos.length() < 0.05, "type": String(L["light_type"]),
		})
	print("[stage] 灯光 %d / %d（其中可动 %d）" % [n, data.get("lights", []).size(), n_dyn])
	if not items.is_empty():
		_venue = VenueLights.new()
		_venue.name = "VenueLightShow"
		add_child(_venue)
		_venue.bind(items, Callable())
		_venue.enabled = _cli_light_show
		_venue.set_actors(_actors)


func _is_dynamic(light_name: String) -> bool:
	for p in dynamic_prefixes:
		if light_name.begins_with(p):
			return true
	return false


func set_light_color(prefix: String, col: Color) -> void:
	if prefix.is_empty():
		return
	for child in get_children():
		if child is Light3D and String(child.name).begins_with(prefix):
			(child as Light3D).light_color = col


func set_light_energy_scale(scale: float) -> void:
	for child in get_children():
		if child is Light3D and child.has_meta("base_energy"):
			(child as Light3D).light_energy = float(child.get_meta("base_energy")) * scale


# ---------------------------------------------------------------- 队伍色
const TINT_MAT_HINTS := ["LED", "Pixel", "Screen", "PixelLight", "Emission"]

func set_team_tint(hex_a: String, hex_b: String) -> void:
	_tint = Color(hex_a)
	if _stage_root == null:
		return
	var a := Color(hex_a)
	var b := Color(hex_b)
	var idx := 0
	for mi in _stage_root.find_children("*", "MeshInstance3D", true, false):
		var mesh_inst := mi as MeshInstance3D
		if mesh_inst.mesh == null:
			continue
		for i in range(mesh_inst.mesh.get_surface_count()):
			var mat := mesh_inst.get_active_material(i)
			if not (mat is StandardMaterial3D):
				continue
			var mname := mat.resource_name.to_upper()
			var hit := false
			for hint in TINT_MAT_HINTS:
				if mname.contains(hint.to_upper()):
					hit = true
					break
			if hit:
				(mat as StandardMaterial3D).albedo_color = a if idx % 2 == 0 else b
				idx += 1


func apply_raw_tint(v: float) -> void:
	# 外部曝光倍率（IPC exposure）：与自动特写减光相乘
	_expo_scale = v
	if _env:
		_env.tonemap_exposure = maxf(0.05, _cur_exposure) * _expo_scale


# ---------------------------------------------------------------- IPC
func _start_ipc() -> void:
	_server = TCPServer.new()
	var err := _server.listen(ipc_port, "127.0.0.1")
	if err != OK:
		push_warning("[stage] IPC 端口 %d 占用，改用 45701" % ipc_port)
		ipc_port = 45701
		_server.listen(ipc_port, "127.0.0.1")
	print("[stage] IPC listening 127.0.0.1:%d" % ipc_port)


func _process(delta: float) -> void:
	_sim_t += delta
	if _cli_quit_sim > 0.0 and _sim_t >= _cli_quit_sim:
		print("[stage] quit-sim reached %.2f" % _sim_t)
		_cli_quit_sim = -1.0
		get_tree().quit()
		return
	_process_cli_force_shot()
	_update_auto_exposure(delta)
	if _server == null:
		return
	while _server.is_connection_available():
		var peer := _server.take_connection()
		if peer:
			_peers.append(peer)
			_send(peer, {"evt": "ready", "cameras": camera_names(), "version": "3dbp-2026-12-19"})
	for raw_peer in _peers.duplicate():
		var peer := raw_peer as StreamPeerTCP
		if peer == null:
			continue
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			_peers.erase(peer)
			continue
		var avail: int = peer.get_available_bytes()
		if avail > 0:
			var text: String = peer.get_utf8_string(avail)
			for line in text.split("\n", false):
				_handle_line(line.strip_edges())


func _handle_line(line: String) -> void:
	if line.is_empty():
		return
	var msg = JSON.parse_string(line)
	if typeof(msg) != TYPE_DICTIONARY:
		return
	match String(msg.get("cmd", "")):
		"camera":
			if _director:
				_director.set_enabled(false)
			goto_camera(String(msg.get("preset", "")), bool(msg.get("instant", false)))
		"director":
			if _director:
				var en := bool(msg.get("enabled", true))
				auto_director = en
				_director.set_enabled(en)
		"next_shot":
			if _director:
				_director.next_shot()
		"shot":
			if _director:
				var ai := int(msg.get("actor", -1))
				var st := String(msg.get("style", "orbit"))
				auto_director = true
				_director.enabled = true
				_director.force_shot(ai, st, 99999.0)
				print("[stage] ipc shot actor=%d style=%s" % [ai, st])
		"pause":
			Engine.time_scale = 0.0 if bool(msg.get("enabled", true)) else 1.0
		"timescale":
			Engine.time_scale = clampf(float(msg.get("value", 1.0)), 0.0, 20.0)
		"debug_cam":
			if _director:
				auto_director = false
				_director.enabled = false
				_director.hold_shot = false
			var eye := Vector3(float(msg.get("ex", 0.0)), float(msg.get("ey", 4.0)), float(msg.get("ez", 8.0)))
			var look := Vector3(float(msg.get("tx", 0.0)), float(msg.get("ty", 2.0)), float(msg.get("tz", 0.0)))
			_cam.global_position = eye
			_cam.look_at(look, Vector3.UP)
			_cam.fov = float(msg.get("fov", 36.0))
		"screenshot":
			_ipc_screenshot(String(msg.get("path", "user://3dbp_shot.png")))
		"light_show":
			var lshow := bool(msg.get("enabled", true))
			if _cabins:
				_cabins.set_show_enabled(lshow)
			if _venue:
				_venue.enabled = lshow
		"light_gain":
			if _venue:
				_venue.set_master_gain(float(msg.get("gain", 1.0)))
		"bpm":
			if _venue:
				_venue.bpm = clampf(float(msg.get("value", 126.0)), 40.0, 240.0)
		"tint":
			set_team_tint(String(msg.get("a", "ffffff")), String(msg.get("b", "ffffff")))
		"exposure":
			apply_raw_tint(float(msg.get("scale", 1.0)))
		"fog":
			if _env:
				_env.volumetric_fog_density = float(msg.get("density", volumetric_fog_density))
		"light_scale":
			set_light_energy_scale(float(msg.get("scale", 1.0)))
		"light_color":
			set_light_color(String(msg.get("prefix", "")), Color(
				float(msg.get("r", 1.0)), float(msg.get("g", 1.0)), float(msg.get("b", 1.0))))
		"picks":
			_apply_picks(msg)
		"debug":
			var dbg := stage_debug()
			for p in _peers:
				_send(p, {"evt": "debug", "data": dbg})
			print("[stage] debug ", dbg)
		"ping":
			for p in _peers:
				_send(p, {"evt": "pong"})
		"quit":
			get_tree().quit()
		_:
			pass


## 特写自动减光：机位靠近舞台（<~6m）时降曝光 26%，避免人物/桌面被场馆灯洗得发白发灰；
## 广角/看台机位保持基准曝光。平滑过渡，不干扰 IPC 的 exposure 倍率。
func _update_auto_exposure(delta: float) -> void:
	if _env == null or _cam == null or _cur_exposure <= 0.0:
		return
	var d := _cam.global_position.distance_to(STAGE_CENTER)
	var factor := lerpf(0.74, 1.0, smoothstep(5.5, 10.5, d))
	var target := exposure * factor
	_cur_exposure = lerpf(_cur_exposure, target, 1.0 - exp(-4.0 * delta))
	_env.tonemap_exposure = maxf(0.05, _cur_exposure) * _expo_scale


## 机位瞬切后立即把特写减光对齐到位（导播平滑运镜用 lerp，调试/巡演瞬切用 snap）
func snap_auto_exposure() -> void:
	if _env == null or _cam == null or _cur_exposure <= 0.0:
		return
	var d := _cam.global_position.distance_to(STAGE_CENTER)
	var factor := lerpf(0.74, 1.0, smoothstep(5.5, 10.5, d))
	_cur_exposure = exposure * factor
	_env.tonemap_exposure = maxf(0.05, _cur_exposure) * _expo_scale


func _send(peer: StreamPeerTCP, obj: Dictionary) -> void:
	peer.put_data((JSON.stringify(obj) + "\n").to_utf8_buffer())


func _ipc_screenshot(path: String) -> void:
	_do_ipc_screenshot(path)


func _do_ipc_screenshot(path: String) -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var err := img.save_png(path)
	print("[stage] ipc screenshot -> %s err=%d sim=%.2f %s" % [path, err, _sim_t, _director.debug_state() if _director else ""])
	for p in _peers:
		_send(p, {"evt": "screenshot", "path": path, "err": err, "sim": _sim_t})


func stage_debug() -> Dictionary:
	var alist: Array = []
	for a in _actors:
		if is_instance_valid(a):
			alist.append({"slot": a.slot, "name": a.display_name, "style": a.style, "state": a.state_name(), "pos": [snappedf(a.position.x, 0.01), snappedf(a.position.z, 0.01)], "seated": a.is_seated()})
	var clist: Array = []
	for c in _coaches:
		if is_instance_valid(c):
			clist.append(c.debug_info())
	return {
		"cam": _director.debug_state() if _director else "-",
		"venue": _venue.debug_state() if _venue else "-",
		"cabins": _cabins.beam_debug() if _cabins else "-",
		"actors": alist, "coaches": clist, "director_enabled": _director.enabled if _director else false,
	}


# ---------------------------------------------------------------- BP 人物
func _apply_picks(msg: Dictionary) -> void:
	if msg.has("model_root"):
		var mr := String(msg["model_root"])
		if mr != "":
			character_model_root = mr
	if character_model_root == "":
		character_model_root = OS.get_environment("APPDATA").path_join("neo-bpsys-wpf/Plugins/3DViewerIDV/wwwroot")
	var hunter := CharActor._clean_name(String(msg.get("hunter", "")))
	var survivors: Array = []
	for x in msg.get("survivors", []):
		survivors.append(CharActor._clean_name(String(x)))
	while survivors.size() < 4:
		survivors.append("")
	var sig := hunter + "|" + "|".join(survivors)
	if sig == _picks_sig:
		return
	_picks_sig = sig
	_desired_hunter = hunter
	_desired_survivors = survivors
	_sync_roster()


## 增量同步 BP 选人：同一工位角色没变就不动；新选中的工位才生成并入场，
## 已入座的其他选手与椅子保持原状（选 1 号→1 号入座；再选 2 号→2 号入座，1 号仍坐在原位）。
func _sync_roster() -> void:
	if _sync_busy:
		return
	if not is_inside_tree():
		return
	_sync_busy = true
	var any_change := false
	while true:
		var changed := false
		for slot in range(5):
			var want: String = _desired_hunter if slot == 4 else String(_desired_survivors[slot])
			var cur = _slot_actors[slot]
			if cur != null and not is_instance_valid(cur):
				cur = null
				_slot_actors[slot] = null
			var cur_name: String = "" if cur == null else String(cur.model_name)
			if cur_name == want:
				continue
			if cur != null:
				_slot_actors[slot] = null
				cur.queue_free()
				_rebuild_actors()
				await get_tree().process_frame
				if not is_inside_tree():
					_sync_busy = false
					return
			if want != "":
				var type_dir := "hunters" if slot == 4 else "survivors"
				var target_h: float = hunter_height if slot == 4 else survivor_height
				var a = await _spawn_actor(slot, want, type_dir, target_h)
				if not is_inside_tree():
					_sync_busy = false
					return
				if a != null and is_instance_valid(a):
					_slot_actors[slot] = a
				_rebuild_actors()
			changed = true
			any_change = true
		if not changed:
			break
	_sync_busy = false
	if any_change:
		print("[stage] picks now hunter=%s survivors=%s actors=%d" % [_desired_hunter, _desired_survivors, _actors.size()])


func _rebuild_actors() -> void:
	_actors.clear()
	for i in range(5):
		var a = _slot_actors[i]
		if a != null and is_instance_valid(a):
			_actors.append(a)
	if _venue:
		_venue.set_actors(_actors)
	if _director:
		_director.update_actors(_actors, _coaches)
	_force_applied = false
	_try_apply_forced_shot()


func _spawn_actor(slot_idx: int, nm: String, type_dir: String, target_h: float) -> Node3D:
	var st: Dictionary = _stations[slot_idx]
	var actor = CharActor.new()
	actor.name = "Actor_%d_%s" % [slot_idx, nm]
	_actors_root.add_child(actor)
	actor.actor_event.connect(_on_actor_event)
	var cfg := {
		"role": String(st["role"]), "style": String(st["style"]), "slot": slot_idx,
		"target_height": target_h, "model_root": character_model_root,
		"model_type_dir": type_dir, "model_name": nm,
		"seat_pos": st["seat_pos"], "seat_yaw": float(st["seat_yaw"]),
		"chair_node": st["chair_node"], "chair_home_xf": st["chair_home_xf"],
		"greet_point": st["greet"], "entry_points": st["entry"], "approach_points": st["approach"],
		"phone_world": st["phone_world"], "fan_world": st["fan_world"],
		"props": st["props"], "ui_tex": st["ui_tex"],
		"desk_edge": float(st.get("desk_edge", 0.44)),
		"stand_lat": float(st.get("stand_lat", 0.0)),
		"wait_spot": st.get("wait", Vector3.ZERO),
		"pull_off": st.get("pull_off", Vector2.ZERO),
		"chair_zone": _chair_zone_hunter if slot_idx == 4 else _chair_zone_survivors,
	}
	var ok: bool = await actor.setup(cfg)
	if not ok:
		actor.queue_free()
		return null
	return actor


func _on_actor_event(kind: String, actor) -> void:
	if kind == "enter":
		print("[show] %s enters" % actor.display_name)
	elif kind == "greet":
		print("[show] %s greets the audience" % actor.display_name)
	elif kind == "pull":
		print("[show] %s pulls the chair" % actor.display_name)
	elif kind == "seated":
		print("[show] %s is seated" % actor.display_name)
	elif kind == "coach_guide":
		print("[show] coach %s guides a player" % actor.display_name)
	if _director and auto_director:
		_director.notify_event(kind, actor)


func _try_apply_forced_shot() -> void:
	if _cli_force_shot == "" or _force_applied or _sim_t < _cli_force_at:
		return
	if _director == null:
		return
	var parts := _cli_force_shot.split(":")
	var ai := int(parts[0]) if parts.size() > 0 else -1
	var st := parts[1] if parts.size() > 1 else "wide"
	if _actors.is_empty():
		return
	var any_visible := false
	for a in _actors:
		if is_instance_valid(a) and a.visible:
			any_visible = true
			break
	if not any_visible and st != "wide" and st != "group":
		return
	_force_applied = true
	auto_director = true
	_director.enabled = true
	_director.force_shot(ai, st, 99999.0)
	print("[stage] forced shot actor=%d style=%s at sim=%.2f" % [ai, st, _sim_t])


func _process_cli_force_shot() -> void:
	if _cli_force_shot != "" and not _force_applied:
		_try_apply_forced_shot()


# ---------------------------------------------------------------- 教练
func _build_coaches() -> void:
	if _cli_no_coaches:
		return
	# 写实真人教练模型（CC0 Glb，自带 walk 动画）+ 选手席旁安全路线；RFS 教练在监管者席、YFS 教练在求生者席旁
	var yfs_route := [
		Vector3(-0.40, GROUND_Y, 2.35),
		{"pos": Vector3(-2.05, GROUND_Y, 2.85), "guide": 2},
		{"pos": Vector3(-1.55, GROUND_Y, 3.40), "guide": 0},
		{"pos": Vector3(-0.75, GROUND_Y, 3.95), "guide": 1},
		{"pos": Vector3(-2.45, GROUND_Y, 1.15), "guide": 3},
	]
	var rfs_route := [
		Vector3(2.25, GROUND_Y, -3.10),
		{"pos": Vector3(2.45, GROUND_Y, -3.75), "guide": 4},
		Vector3(2.15, GROUND_Y, -4.25),
		Vector3(1.65, GROUND_Y, -3.45),
		Vector3(1.75, GROUND_Y, -2.75),
	]
	var specs := [
		{"id": 0, "name": "RFS 教练", "team": "RFS", "path": "res://assets/coaches/Coach_Man.glb", "alt_path": "res://assets/coaches/Soldier.glb",
			"home": Vector3(1.85, GROUND_Y, -2.35), "route": rfs_route, "height": 1.78},
		{"id": 1, "name": "YFS 教练", "team": "YFS", "path": "res://assets/coaches/Coach_Woman.glb", "alt_path": "res://assets/coaches/Coach_Man.glb",
			"home": Vector3(-1.30, GROUND_Y, 1.55), "route": yfs_route, "height": 1.66},
	]
	var list: Array = []
	for sp in specs:
		var path := String(sp["path"])
		if not ResourceLoader.exists(path):
			path = String(sp["alt_path"])
		if not ResourceLoader.exists(path):
			continue
		var c = CoachActor.new()
		c.name = "Coach_%s" % sp["team"]
		_coaches_root.add_child(c)
		var ok: bool = await c.setup({
			"name": String(sp["name"]), "team": String(sp["team"]), "model_path": path,
			"home": sp["home"], "route": sp["route"], "target_height": float(sp.get("height", 1.76)),
			"accent": Color(0.2, 0.78, 1.0) if sp["team"] == "RFS" else Color(1.0, 0.36, 0.24),
			"variant": int(sp["id"]), "actors_provider": Callable(self, "_coach_player_targets"),
			"block_provider": Callable(self, "_coach_cam_block"),
		})
		if gen_stale(ok):
			c.queue_free()
			continue
		c.coach_event.connect(_on_actor_event)
		list.append(c)
	_coaches = list
	if _director:
		_director.update_actors(_actors, _coaches)
	print("[stage] coaches loaded=%d" % _coaches.size())


func gen_stale(ok: bool) -> bool:
	return not ok


## 导播特写镜头离教练很近 / 教练正卡在机位与主体之间时，教练先停步让镜头（避免特写里横穿一个人）
func _coach_cam_block(pos: Vector3) -> bool:
	if _director == null or not auto_director or not _director.enabled:
		return false
	return _director.blocks_closeup(pos, 2.5)


func _coach_player_targets() -> Array:
	var arr: Array = []
	for a in _actors:
		if not is_instance_valid(a):
			continue
		arr.append({"actor": a, "slot": a.slot, "state": a.state, "seated": a.is_seated()})
	return arr


func _exit_tree() -> void:
	if _server != null:
		_server.stop()

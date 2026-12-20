extends Node3D
## 一个选手工位上的桌面道具：可摇头的桌面风扇 + 带实时 UI 屏幕的手机。
## 也提供手持手机的构造器（供角色“玩手机”动作使用）。

var station_id := 0
var seat_yaw := 0.0
var fan_root: Node3D
var fan_head: Node3D
var fan_blades: Node3D
var fan_led_mat: StandardMaterial3D
var phone_root: Node3D
var phone_screen_world := Vector3.ZERO
var fan_pos := Vector3.ZERO
var phone_pos := Vector3.ZERO
var _t := 0.0
var _blade_speed := 13.0
var _head_phase := 0.0
var _head_sway := 0.30
var _spin_scale := 1.0

static var _mat_cache: Dictionary = {}


static func mat(col: Color, metallic := 0.0, rough := 0.5) -> StandardMaterial3D:
	var key := "m_%s_%.2f_%.2f" % [col.to_html(), metallic, rough]
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.metallic = metallic
	m.roughness = rough
	_mat_cache[key] = m
	return m


static func mat_emit(col: Color, energy := 2.0, albedo := Color(0.04, 0.04, 0.04)) -> StandardMaterial3D:
	var key := "e_%s_%.2f" % [col.to_html(), energy]
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.metallic = 0.0
	m.roughness = 0.35
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	_mat_cache[key] = m
	return m


const PHONE_SCREEN_SHADER := preload("res://shaders/phone_screen.gdshader")


## 手机屏幕材质：用独立自发光着色器直接采样 UI 贴图（Godot 4.8 标准材质的 emission_texture
## 实测会渲染成纯白，改用 unshaded 采样 ViewportTexture 稳定显示）
static func mat_screen(tex: Texture2D, energy := 1.3) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = PHONE_SCREEN_SHADER
	m.set_shader_parameter("screen_tex", tex)
	m.set_shader_parameter("energy", energy)
	return m


static func add_box(parent: Node, size: Vector3, pos: Vector3, material: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = material
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func add_cyl(parent: Node, r_top: float, r_bot: float, height: float, pos: Vector3, material: Material, rot := Vector3.ZERO, segs := 24) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = height
	cm.radial_segments = segs
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = material
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func add_ring(parent: Node, major_r: float, tube: float, pos: Vector3, material: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = major_r - tube
	tm.outer_radius = major_r + tube
	tm.rings = 32
	tm.ring_segments = 8
	mi.mesh = tm
	mi.material_override = material
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func add_sphere(parent: Node, radius: float, pos: Vector3, material: Material, scale := Vector3.ONE, segs := 20) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.radial_segments = segs
	sm.rings = maxi(6, segs / 2)
	mi.mesh = sm
	mi.material_override = material
	mi.position = pos
	mi.scale = scale
	parent.add_child(mi)
	return mi


## 构建工位道具。fan_anchor / phone_anchor 为桌面上的世界坐标（y 已含桌面高度）。
func build(id: int, yaw: float, fan_anchor: Vector3, phone_anchor: Vector3, ui_tex: Texture2D, accent: Color) -> void:
	station_id = id
	seat_yaw = yaw
	fan_pos = fan_anchor
	phone_pos = phone_anchor
	_head_phase = float(id) * 1.37
	_blade_speed = 12.0 + float(id % 3) * 1.4
	_head_sway = 0.22 + 0.06 * float(id % 3)
	_build_fan(fan_anchor, ui_tex, accent)
	_build_phone(phone_anchor, ui_tex, accent)


func _build_fan(pos: Vector3, _ui: Texture2D, accent: Color) -> void:
	var dark := mat(Color(0.055, 0.065, 0.08), 0.65, 0.32)
	var dark2 := mat(Color(0.10, 0.115, 0.14), 0.45, 0.42)
	var chrome := mat(Color(0.72, 0.76, 0.80), 0.92, 0.18)
	var blade_mat := mat(Color(0.78, 0.86, 0.94), 0.35, 0.28)
	fan_root = Node3D.new()
	fan_root.name = "DeskFan_%d" % station_id
	fan_root.position = pos
	fan_root.scale = Vector3(0.74, 0.74, 0.74)  # 桌面风扇真实比例：高约 0.47m，网罩直径约 0.32m
	fan_root.rotation = Vector3(0, seat_yaw + PI + 0.12 * sin(float(station_id) * 2.1), 0)
	add_child(fan_root)

	# base plate + rubber feet + control buttons
	add_cyl(fan_root, 0.135, 0.155, 0.034, Vector3(0, 0.017, 0.0), dark, Vector3.ZERO, 32)
	add_cyl(fan_root, 0.145, 0.145, 0.006, Vector3(0, 0.037, 0.0), dark2, Vector3.ZERO, 32)
	add_ring(fan_root, 0.125, 0.006, Vector3(0, 0.040, 0.0), mat_emit(accent, 0.9, accent.darkened(0.55)), Vector3.ZERO)
	for i in 4:
		var a := i * PI * 0.5 + PI * 0.25
		add_cyl(fan_root, 0.022, 0.024, 0.012, Vector3(cos(a) * 0.115, 0.003, sin(a) * 0.115), dark, Vector3.ZERO, 12)
	# buttons with status LED
	for i in 3:
		var bx := -0.055 + i * 0.055
		add_box(fan_root, Vector3(0.034, 0.012, 0.024), Vector3(bx, 0.043, 0.105), dark2 if i != 1 else chrome)
		if i == 1:
			fan_led_mat = mat_emit(accent, 1.2, accent.darkened(0.5))
			add_box(fan_root, Vector3(0.020, 0.004, 0.010), Vector3(bx, 0.050, 0.105), fan_led_mat)
	# stem + height collar
	add_cyl(fan_root, 0.020, 0.026, 0.33, Vector3(0, 0.205, 0.0), dark, Vector3.ZERO, 20)
	add_cyl(fan_root, 0.032, 0.034, 0.045, Vector3(0, 0.355, 0.0), chrome, Vector3.ZERO, 20)
	add_cyl(fan_root, 0.015, 0.026, 0.06, Vector3(0, 0.385, 0.0), dark, Vector3.ZERO, 20)

	# oscillating head
	fan_head = Node3D.new()
	fan_head.name = "FanHead"
	fan_head.position = Vector3(0, 0.455, -0.02)
	fan_root.add_child(fan_head)
	# motor housing (axis along Z)
	add_cyl(fan_head, 0.070, 0.092, 0.19, Vector3(0, 0, -0.085), dark, Vector3(PI * 0.5, 0, 0), 28)
	add_cyl(fan_head, 0.074, 0.074, 0.018, Vector3(0, 0, -0.175), chrome, Vector3(PI * 0.5, 0, 0), 28)
	for i in 6:  # motor cooling ribs
		var a := i * TAU / 6.0
		add_box(fan_head, Vector3(0.012, 0.012, 0.12), Vector3(cos(a) * 0.088, sin(a) * 0.088, -0.095), dark2, Vector3(0, 0, a + PI * 0.5))
	# neck clamp
	add_box(fan_head, Vector3(0.06, 0.085, 0.08), Vector3(0, -0.09, -0.03), dark2)
	add_cyl(fan_head, 0.026, 0.026, 0.085, Vector3(0, -0.085, -0.03), chrome, Vector3(0, 0, PI * 0.5), 16)

	# blades
	fan_blades = Node3D.new()
	fan_blades.name = "FanBlades"
	fan_blades.position = Vector3(0, 0, 0.022)
	fan_head.add_child(fan_blades)
	for i in 5:
		var holder := Node3D.new()
		holder.rotation.z = i * TAU / 5.0
		fan_blades.add_child(holder)
		var b := add_sphere(holder, 1.0, Vector3(0, 0.105, 0.0), blade_mat, Vector3(0.042, 0.090, 0.010), 16)
		b.rotation.x = 0.42
	add_cyl(fan_blades, 0.034, 0.038, 0.04, Vector3(0, 0, -0.005), dark, Vector3(PI * 0.5, 0, 0), 24)
	add_cyl(fan_blades, 0.023, 0.028, 0.03, Vector3(0, 0, 0.024), chrome, Vector3(PI * 0.5, 0, 0), 24)
	add_cyl(fan_blades, 0.012, 0.012, 0.036, Vector3(0, 0, 0.044), mat_emit(accent, 1.0, accent.darkened(0.4)), Vector3(PI * 0.5, 0, 0), 16)

	# front safety cage (3 rings + radial spokes), brushed chrome
	for rr in [[0.215, 0.007, 0.090], [0.160, 0.0055, 0.094], [0.095, 0.0045, 0.096]]:
		add_ring(fan_head, rr[0], rr[1], Vector3(0, 0, rr[2]), chrome, Vector3(PI * 0.5, 0, 0))
	for i in 16:
		var a := i * TAU / 16.0
		add_box(fan_head, Vector3(0.0055, 0.215, 0.0055), Vector3(cos(a) * 0.112, sin(a) * 0.112, 0.092), chrome, Vector3(0, 0, a + PI * 0.5))
	# back cage rings
	for rr in [[0.205, 0.006, -0.012], [0.135, 0.0045, -0.012]]:
		add_ring(fan_head, rr[0], rr[1], Vector3(0, 0, rr[2]), dark2, Vector3(PI * 0.5, 0, 0))
	for i in 8:
		var a := i * TAU / 8.0 + PI / 8.0
		add_box(fan_head, Vector3(0.006, 0.205, 0.006), Vector3(cos(a) * 0.105, sin(a) * 0.105, -0.012), dark2, Vector3(0, 0, a + PI * 0.5))
	# cage clips
	for i in 4:
		var a := i * TAU / 4.0 + PI * 0.25
		add_box(fan_head, Vector3(0.014, 0.042, 0.13), Vector3(cos(a) * 0.213, sin(a) * 0.213, 0.040), dark, Vector3(0, 0, a))
	# brand badge
	add_cyl(fan_head, 0.036, 0.036, 0.012, Vector3(0, 0, 0.101), mat_emit(accent, 0.8, accent.darkened(0.55)), Vector3(PI * 0.5, 0, 0), 24)


func _build_phone(pos: Vector3, ui_tex: Texture2D, accent: Color) -> void:
	# 手机用支架立在桌面上，屏幕朝向选手并略偏向走道一侧（镜头能看到亮屏 UI）
	phone_root = Node3D.new()
	phone_root.name = "DeskPhone_%d" % station_id
	var tilt := 1.04                       # 后仰角（屏幕法线离竖直面约 30°）
	var pscale := 1.12
	# 偶数工位导播镜头从角色右侧(+X)绕拍，奇数从左侧；手机屏幕朝选手并转 75° 朝向镜头一侧
	var side := 1.0 if station_id % 2 == 0 else -1.0
	var jitter := -side * 1.57 + 0.08 * sin(float(station_id) * 1.7 + 0.4)
	var face_yaw := seat_yaw + PI + jitter
	var half_len := 0.087 * pscale
	phone_root.scale = Vector3.ONE * pscale
	phone_root.position = pos + Vector3(0.0, half_len * sin(tilt) + 0.008, 0.0)
	phone_root.rotation = Vector3(tilt, face_yaw, 0.0)
	add_child(phone_root)
	# 桌面底座垫片 + 背面支撑脚（在支架坐标系里）
	var mat_base := mat(Color(0.06, 0.07, 0.085), 0.55, 0.34)
	add_box(self, Vector3(0.085, 0.008, 0.075), pos + Vector3(0.0, 0.004, 0.0), mat_base, Vector3(0.0, face_yaw, 0.0))
	add_box(phone_root, Vector3(0.050, 0.010, 0.080), Vector3(0.0, -0.024, 0.045), mat_base, Vector3(-0.85, 0.0, 0.0))

	var frame := mat(Color(0.55, 0.60, 0.66), 0.90, 0.22)
	var body := mat(Color(0.025, 0.03, 0.04), 0.55, 0.30)
	var glass := mat(Color(0.01, 0.012, 0.018), 0.30, 0.08)
	add_box(phone_root, Vector3(0.092, 0.0060, 0.174), Vector3(0, 0.003, 0), frame)
	add_box(phone_root, Vector3(0.088, 0.0110, 0.170), Vector3(0, 0.0075, 0), body)
	add_box(phone_root, Vector3(0.082, 0.0032, 0.160), Vector3(0, 0.0140, 0), glass)
	# side buttons
	add_box(phone_root, Vector3(0.004, 0.006, 0.028), Vector3(0.046, 0.009, -0.030), frame)
	add_box(phone_root, Vector3(0.004, 0.006, 0.018), Vector3(0.046, 0.009, 0.004), frame)
	add_box(phone_root, Vector3(0.004, 0.006, 0.022), Vector3(-0.046, 0.009, -0.020), frame)
	# camera island (visible from back/side)
	add_box(phone_root, Vector3(0.034, 0.004, 0.040), Vector3(-0.018, -0.0005, -0.058), frame)
	for i in 3:
		add_cyl(phone_root, 0.0075, 0.0075, 0.004, Vector3(-0.027 + (i % 2) * 0.018, -0.003, -0.071 + (i / 2) * 0.022), glass, Vector3.ZERO, 16)
	# status LED on bezel
	var led_col := Color(0.2, 1.0, 0.55) if station_id % 2 == 0 else accent
	var led := add_box(phone_root, Vector3(0.010, 0.003, 0.003), Vector3(0.028, 0.0172, -0.0755), mat_emit(led_col, 2.0))
	led.name = "PhoneStatusLED"
	# screen quad (top of phone is local -Z, facing +Y)
	var quad := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(0.074, 0.146)
	var sm := mat_screen(ui_tex, 1.30)
	quad.mesh = qm
	quad.material_override = sm
	quad.position = Vector3(0, 0.0175, 0.0)
	quad.rotation = Vector3(-PI * 0.5, 0, 0)
	quad.name = "PhoneScreen"
	phone_root.add_child(quad)
	# thin earpiece slit
	add_box(phone_root, Vector3(0.022, 0.0022, 0.0035), Vector3(0, 0.0173, -0.0785), mat(Color(0.12, 0.13, 0.15), 0.3, 0.5))


func update_phone_world() -> void:
	if phone_root and is_instance_valid(phone_root):
		phone_screen_world = phone_root.global_transform * Vector3(0.0, 0.028, 0.012)


## 让某个动作临时改变风扇转速（例如角色对着风扇吹风时）
func set_spin_scale(v: float) -> void:
	_spin_scale = v


func _process(delta: float) -> void:
	_t += delta
	if fan_blades:
		fan_blades.rotation.z -= delta * _blade_speed * _spin_scale
	if fan_head:
		fan_head.rotation.y = sin(_t * 0.85 + _head_phase) * _head_sway
	if fan_led_mat:
		fan_led_mat.emission_energy_multiplier = 1.1 + 0.7 * (0.5 + 0.5 * sin(_t * 2.8 + _head_phase))
	update_phone_world()


## 手持手机：屏幕朝 +Z、机身长边沿 Y；角色每帧把它放到右手附近并朝向自己。
static func build_handheld_phone(ui_tex: Texture2D, accent: Color, energy := 3.2) -> Node3D:
	var root := Node3D.new()
	root.name = "HandheldPhone"
	var frame := mat(Color(0.60, 0.64, 0.70), 0.9, 0.2)
	var body := mat(Color(0.02, 0.024, 0.032), 0.55, 0.28)
	# 横屏手机：长边沿 X（左右）、短边沿 Y（上下），双手握两侧打游戏
	add_box(root, Vector3(0.280, 0.140, 0.014), Vector3.ZERO, frame)
	add_box(root, Vector3(0.270, 0.132, 0.013), Vector3(0, 0, 0.0025), body)
	var quad := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(0.250, 0.120)
	quad.mesh = qm
	var sm := mat_screen(ui_tex, energy)
	quad.material_override = sm
	quad.position = Vector3(0, 0, 0.0100)
	root.add_child(quad)
	# accent trim line（横屏，中线装饰条）
	add_box(root, Vector3(0.280, 0.006, 0.003), Vector3(0, 0.050, 0.0100), mat_emit(accent, 1.3, accent.darkened(0.4)))
	root.set_meta("screen_quad", quad)
	return root


## 电竞耳麦：头带弧 + 左右耳罩 + 麦克风杆。局部坐标系 X=右 / Y=上 / Z=前，
## 原点在“颅骨中心（双耳连线高度）”，角色每帧把它放到头顶并跟随朝向。
static func build_headset(accent: Color) -> Node3D:
	var root := Node3D.new()
	root.name = "Headset"
	var band := mat(Color(0.085, 0.085, 0.10), 0.55, 0.22)
	var cup := mat(accent.lightened(0.05), 0.45, 0.32)
	var cup_inner := mat(Color(0.03, 0.035, 0.045), 0.5, 0.35)
	var trim := mat_emit(accent, 1.5, accent.darkened(0.55))
	var mic := mat(Color(0.15, 0.16, 0.18), 0.7, 0.3)
	var R := 0.115
	# 头带：左右方向跨过头顶（X-Y 平面弧），6 段小盒拼成
	var segs := 6
	for i in range(segs):
		var a0 := deg_to_rad(-70.0) + deg_to_rad(140.0) * float(i) / float(segs)
		var a1 := deg_to_rad(-70.0) + deg_to_rad(140.0) * float(i + 1) / float(segs)
		var am := (a0 + a1) * 0.5
		var p := Vector3(R * sin(am), R * cos(am), 0.0)
		var seg := add_box(root, Vector3(0.045, 0.020, 0.024), p, band)
		seg.rotation = Vector3(0.0, 0.0, -am)  # 盒长轴(X)沿弧切线
	# 耳罩（左右）：外层用角色主题色（醒目），内层深色贴合耳朵，扁平圆盘朝内、略外凸
	var cx := 0.118
	var cy := R * cos(deg_to_rad(70.0))
	add_cyl(root, 0.056, 0.056, 0.034, Vector3(-cx, cy, 0.0), cup, Vector3(0.0, 0.0, deg_to_rad(90)), 24)
	add_cyl(root, 0.056, 0.056, 0.034, Vector3(cx, cy, 0.0), cup, Vector3(0.0, 0.0, deg_to_rad(90)), 24)
	# 耳罩内侧深色软垫（朝内偏移）
	add_cyl(root, 0.046, 0.046, 0.006, Vector3(-cx + 0.014, cy, 0.0), cup_inner, Vector3(0.0, 0.0, deg_to_rad(90)), 24)
	add_cyl(root, 0.046, 0.046, 0.006, Vector3(cx - 0.014, cy, 0.0), cup_inner, Vector3(0.0, 0.0, deg_to_rad(90)), 24)
	# 耳罩外侧装饰灯圈（朝外偏移，发光更醒目）
	add_cyl(root, 0.058, 0.058, 0.008, Vector3(-cx - 0.018, cy, 0.0), trim, Vector3(0.0, 0.0, deg_to_rad(90)), 24)
	add_cyl(root, 0.058, 0.058, 0.008, Vector3(cx + 0.018, cy, 0.0), trim, Vector3(0.0, 0.0, deg_to_rad(90)), 24)
	# 麦克风杆：从左耳罩向前下方伸出，末端海绵头
	var m0 := Vector3(-cx * 0.9, cy - 0.01, 0.01)
	var m1 := Vector3(-0.045, -0.02, 0.13)
	var mv := m1 - m0
	var mlen := mv.length()
	var dirn := mv.normalized()
	var mcyl := add_cyl(root, 0.006, 0.006, mlen, m0 + mv * 0.5, mic, Vector3.ZERO, 12)
	mcyl.rotation = Quaternion(Vector3.UP, dirn).get_euler()
	add_sphere(root, 0.016, m1, mic)
	return root

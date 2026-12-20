class_name ScreenShow
extends Node3D

## 场景大屏 / 选手席外屏 / 下面大屏幕的实时动画：
## - 平面屏幕（IMG/1786 贴图材质）→ 换成 ShaderMaterial（流光/波浪/频谱/渐变/扫描/跑马灯）
## - PIX 像素点阵（40 个）→ 每帧按世界相位跑马灯（红蓝青流动）
## - 观众席 LED 灯带 → 呼吸渐变

const SHADER := preload("res://shaders/screen_show.gdshader")

var _stage_root: Node3D
var _t := 0.0
var _enabled := true
var _screen_mats: Array = []      # 平面屏幕的 ShaderMaterial
var _pix: Array = []              # {mat, phase}
var _led_bands: Array = []        # {mat, base, phase}


func build(stage_root: Node3D) -> void:
	_stage_root = stage_root
	_collect_screens()
	_collect_pix()
	_collect_led()
	print("[screen] screens=%d pix=%d led=%d" % [_screen_mats.size(), _pix.size(), _led_bands.size()])


func _collect_screens() -> void:
	var idx := 0
	for mi in _stage_root.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null:
			continue
		var bb: AABB = (m.mesh as Mesh).get_aabb()
		var wc: Vector3 = m.global_transform * bb.get_center()
		for i in range(m.mesh.get_surface_count()):
			var mat: Material = m.get_active_material(i)
			if mat == null or not (mat is StandardMaterial3D):
				continue
			var mn: String = mat.resource_name
			if not (mn.begins_with("IMG") or mn.begins_with("1786")):
				continue
			var sm := ShaderMaterial.new()
			sm.shader = SHADER
			# 保留原 YFS/RFS 队标贴图（原材质是 emission_texture 发光贴图）
			var logo_tex: Texture2D = (mat as StandardMaterial3D).emission_texture
			if logo_tex == null:
				logo_tex = (mat as StandardMaterial3D).albedo_texture
			sm.set_shader_parameter("u_logo", logo_tex)
			sm.set_shader_parameter("u_logo_strength", 1.0)
			var a := Color(0.14, 0.50, 1.0)
			var b := Color(1.0, 0.22, 0.40)
			var c := Color(0.20, 0.90, 0.90)
			var mode := 0.0
			var speed := 1.0
			var intensity := 1.0
			if mn.contains("050254"):
				# 地板 logo：流动发光 LED（流光/跑马灯沿地板扫过），保留 RFS×YFS 标识
				mode = float([0.0, 5.0, 1.0][idx % 3])
				speed = 1.6 + float(idx % 3) * 0.5
				intensity = 0.85
			elif wc.y > 6.0:
				# 高处大屏：科技扫描 / 频谱 / 渐变 / 波浪
				mode = float([2.0, 3.0, 4.0, 1.0][idx % 4])
				speed = 1.2 + float(idx % 3) * 0.5
				intensity = 1.1
			elif wc.y > 1.0:
				# 下面的大屏幕条：跑马灯 / 流光 / 频谱
				mode = float([5.0, 0.0, 2.0][idx % 3])
				speed = 1.5 + float(idx % 3) * 0.6
				intensity = 1.0
			else:
				# 选手席外面的小屏：流光 / 渐变脉冲
				mode = float([0.0, 3.0][idx % 2])
				speed = 1.8
				intensity = 0.9
			sm.set_shader_parameter("u_mode", mode)
			sm.set_shader_parameter("u_speed", speed)
			sm.set_shader_parameter("u_a", a)
			sm.set_shader_parameter("u_b", b)
			sm.set_shader_parameter("u_c", c)
			sm.set_shader_parameter("u_intensity", intensity)
			m.set_surface_override_material(i, sm)
			_screen_mats.append(sm)
			idx += 1


func _collect_pix() -> void:
	for mi in _stage_root.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null or not m.name.begins_with("PIX"):
			continue
		var bb: AABB = (m.mesh as Mesh).get_aabb()
		var wc: Vector3 = m.global_transform * bb.get_center()
		var phase := atan2(wc.z, wc.x)
		var sm := StandardMaterial3D.new()
		sm.emission_enabled = true
		sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sm.emission_energy_multiplier = 4.0
		for i in range(m.mesh.get_surface_count()):
			m.set_surface_override_material(i, sm)
		_pix.append({"mat": sm, "phase": phase})


func _collect_led() -> void:
	var seen := {}
	for mi in _stage_root.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null:
			continue
		for i in range(m.mesh.get_surface_count()):
			var mat: Material = m.get_active_material(i)
			if mat == null or not (mat is StandardMaterial3D):
				continue
			var mn: String = mat.resource_name
			if not mn.begins_with("MAT_AudienceLED"):
				continue
			if seen.has(mn):
				continue
			seen[mn] = true
			_led_bands.append({"mat": mat, "base": (mat as StandardMaterial3D).emission, "phase": float(_led_bands.size())})


func _process(delta: float) -> void:
	if not _enabled or _stage_root == null:
		return
	_t += delta
	for sm in _screen_mats:
		sm.set_shader_parameter("u_time", _t)
	# PIX 像素点阵：红→蓝→青 沿弧线流动的跑马灯
	for p in _pix:
		var mat: StandardMaterial3D = p["mat"]
		var phase: float = p["phase"]
		var w := 0.5 + 0.5 * sin(phase * 2.0 + _t * 2.2)
		var col := Color(0.14, 0.50, 1.0).lerp(Color(1.0, 0.20, 0.42), w)
		var w2 := 0.5 + 0.5 * sin(phase * 2.0 + _t * 2.2 + 2.0)
		col = col.lerp(Color(0.20, 0.90, 0.90), clampf(w2 - 0.55, 0.0, 1.0) * 1.4)
		mat.emission = col
		mat.emission_energy_multiplier = 3.4 + 1.6 * sin(phase * 1.0 + _t * 3.0)
	# LED 灯带呼吸
	for b in _led_bands:
		var mat: StandardMaterial3D = b["mat"]
		var ph: float = b["phase"]
		mat.emission_energy_multiplier = 2.0 + 1.2 * (0.5 + 0.5 * sin(_t * 1.8 + ph * 2.0))


func set_enabled(v: bool) -> void:
	_enabled = v


func debug_state() -> String:
	return "screens=%d pix=%d led=%d t=%.1f" % [_screen_mats.size(), _pix.size(), _led_bands.size(), _t]

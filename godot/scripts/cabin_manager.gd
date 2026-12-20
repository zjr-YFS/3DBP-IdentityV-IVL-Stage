extends Node3D
## 4 间高精度电竞木屋（替换原场景中的低模 GEO-Audience-Hut*）：
##  - 加载 Blender 制作的 res://assets/hq_cabin.glb（实拍 CC0 PBR 木纹/瓦片贴图）
##  - 挂 Label3D 招牌（RFS / YFS · 电竞舱）
##  - 每间舱内 2 盏实时射灯：光束左右摆动、上下俯仰、交替闪烁；带可见体积光锥（加色着色器）
##  - 支持 IPC 开关灯光秀

const CABIN_SCENE := "res://assets/hq_cabin.glb"
const BEAM_SHADER := "res://shaders/beam_cone.gdshader"
const OLD_HUT_NODES := ["GEO-Audience-Hut3A", "GEO-Audience-Hut3B", "GEO-Audience-HutRoofs", "GEO-Audience-Huts.YFS", "GEO-Audience-HutSigns"]

# 四个原始木屋中心（引擎坐标：x, 地面 y=0.28, z）与所属队伍
const PLACEMENTS := [
	{"pos": Vector3(-7.25, 0.28, -13.08), "yaw_deg": 29.0, "team": "RFS", "sub": "求生者 · 电竞舱", "variant": 0, "scale": 1.0},
	{"pos": Vector3(-14.37, 0.28, -4.15), "yaw_deg": 73.9, "team": "RFS", "sub": "监管者 · 电竞舱", "variant": 0, "scale": 1.0},
	{"pos": Vector3(14.24, 0.28, 4.46), "yaw_deg": -107.4, "team": "YFS", "sub": "求生者 · 电竞舱", "variant": 1, "scale": 1.0},
	{"pos": Vector3(6.89, 0.28, 13.23), "yaw_deg": -152.5, "team": "YFS", "sub": "监管者 · 电竞舱", "variant": 1, "scale": 1.0},
]

const TEAM_COLORS := {
	"RFS": [Color(1.0, 0.83, 0.58), Color(1.0, 0.16, 0.09)],
	"YFS": [Color(0.82, 0.95, 1.0), Color(0.12, 0.62, 1.0)],
}

var show_enabled := true
var speed_scale := 1.0
var built := false
var cabins: Array = []
var _beams: Array = []
var _t := 0.0
var _beam_shader: Shader
var _font: SystemFont


func build(stage_root: Node3D) -> void:
	_beam_shader = load(BEAM_SHADER)
	_font = SystemFont.new()
	_font.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "SimHei", "PingFang SC", "Noto Sans CJK SC", "Arial"])
	_font.font_weight = 700
	# 隐藏原场景低模木屋
	var hidden := 0
	if stage_root != null:
		for nm in OLD_HUT_NODES:
			var n := stage_root.find_child(nm, true, false)
			if n != null and n is Node3D:
				(n as Node3D).visible = false
				hidden += 1
	print("[cabins] hidden old huts: %d / %d" % [hidden, OLD_HUT_NODES.size()])
	if not ResourceLoader.exists(CABIN_SCENE):
		push_warning("[cabins] 找不到 %s" % CABIN_SCENE)
		return
	var scene: PackedScene = load(CABIN_SCENE)
	if scene == null:
		push_warning("[cabins] 无法加载 %s" % CABIN_SCENE)
		return
	var idx := 0
	for p in PLACEMENTS:
		var cabin := _spawn_cabin(scene, p, idx)
		cabins.append(cabin)
		_add_beams(cabin, p, idx)
		idx += 1
	built = true
	print("[cabins] built %d high-detail cabins, %d realtime sweep spotlights" % [cabins.size(), _beams.size()])


func _spawn_cabin(scene: PackedScene, p: Dictionary, idx: int) -> Node3D:
	var c := scene.instantiate() as Node3D
	c.name = "HQCabin_%s_%d" % [p["team"], idx]
	add_child(c)
	c.position = p["pos"]
	c.rotation.y = deg_to_rad(float(p["yaw_deg"]))
	var sc := float(p.get("scale", 1.0))
	c.scale = Vector3(sc, sc, sc)
	# 队伍木色：RFS 雪松暖棕，YFS 胡桃深棕（只换墙板材质，不动屋顶/地板）
	if int(p.get("variant", 0)) == 1:
		_remap_wall_material(c, "HQ_Cabin_WallCedar", "HQ_Cabin_WallWalnut")
	# 招牌文字（Label3D 朝向舱门 +Z）
	var team := String(p["team"])
	var col: Color = (TEAM_COLORS[team][1] as Color).lightened(0.35)
	_add_text(c, team, Vector3(0.0, 2.44, 2.625), 150, 0.0031, Color(0.96, 0.98, 1.0), col.darkened(0.45), 16)
	_add_text(c, String(p.get("sub", "电竞舱")), Vector3(0.0, 2.245, 2.632), 64, 0.0027, col.lightened(0.25), Color(0.02, 0.03, 0.05), 10)
	# 内部暖光（不随射灯闪烁，保证小屋里有生活气息）
	var warm := OmniLight3D.new()
	warm.position = Vector3(0.0, 1.95, 1.35)
	warm.light_color = Color(1.0, 0.58, 0.30)
	warm.light_energy = 1.1
	warm.omni_range = 5.5
	warm.omni_attenuation = 1.4
	c.add_child(warm)
	return c


func _remap_wall_material(root: Node3D, from_name: String, to_name: String) -> void:
	var target: Material = null
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null:
			continue
		for si in range(m.mesh.get_surface_count()):
			var mat := m.get_active_material(si)
			if mat == null:
				continue
			if mat.resource_name == to_name:
				target = mat
				break
		if target != null:
			break
	if target == null:
		return
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null:
			continue
		for si in range(m.mesh.get_surface_count()):
			var mat := m.get_active_material(si)
			if mat != null and mat.resource_name == from_name:
				m.set_surface_override_material(si, target)


func _add_text(parent: Node3D, text: String, pos: Vector3, font_size: int, pixel_size: float, color: Color, outline: Color, outline_size: int) -> Label3D:
	var lb := Label3D.new()
	lb.text = text
	lb.font = _font
	lb.font_size = font_size
	lb.pixel_size = pixel_size
	lb.modulate = color
	lb.outline_modulate = outline
	lb.outline_size = outline_size
	lb.position = pos
	lb.shaded = false
	lb.double_sided = false
	lb.no_depth_test = false
	lb.alpha_cut = Label3D.ALPHA_CUT_DISCARD
	lb.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	parent.add_child(lb)
	return lb


func _add_beams(cabin: Node3D, p: Dictionary, cabin_idx: int) -> void:
	var team := String(p["team"])
	var cols: Array = TEAM_COLORS[team]
	# 两盏射灯位置（对应 Blender 舱内 2 个灯具，引擎局部坐标：x, y, z）
	var lenses := [Vector3(-1.24, 2.33, 1.05), Vector3(1.24, 2.33, 1.05)]
	for bi in range(2):
		var pivot := Node3D.new()
		pivot.name = "CabinMover_%d_%d" % [cabin_idx, bi]
		add_child(pivot)
		var spot := SpotLight3D.new()
		spot.spot_range = 23.0
		spot.spot_angle = 13.5
		spot.spot_angle_attenuation = 0.65
		spot.spot_attenuation = 0.9
		spot.light_color = cols[bi]
		spot.light_energy = 8.0
		spot.light_volumetric_fog_energy = 2.4
		spot.shadow_enabled = false
		pivot.add_child(spot)
		var beam_mesh := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.06
		cm.bottom_radius = 1.45
		cm.height = 12.0
		cm.radial_segments = 24
		cm.rings = 1
		cm.cap_top = false
		cm.cap_bottom = false
		beam_mesh.mesh = cm
		var mat := ShaderMaterial.new()
		mat.shader = _beam_shader
		mat.set_shader_parameter("tint", cols[bi])
		mat.set_shader_parameter("intensity", 0.34)
		mat.set_shader_parameter("height", 12.0)
		beam_mesh.material_override = mat
		beam_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		beam_mesh.rotation = Vector3(-PI * 0.5, 0, 0)
		beam_mesh.position = Vector3(0, 0, -6.0)
		pivot.add_child(beam_mesh)
		_beams.append({
			"pivot": pivot, "spot": spot, "mesh": beam_mesh, "mat": mat, "cabin": cabin,
			"local_pos": lenses[bi], "side": -1.0 if bi == 0 else 1.0,
			"phase": float(cabin_idx) * 1.35 + float(bi) * PI + (0.0 if team == "RFS" else 0.85),
			"color": cols[bi], "base_energy": 11.0 if bi == 1 else 7.5,
			"base_intensity": 0.42 if bi == 1 else 0.24,
			"cabin_idx": cabin_idx, "team": team, "idx": bi,
		})


func set_show_enabled(v: bool) -> void:
	show_enabled = v
	if not v:
		for b in _beams:
			(b["spot"] as SpotLight3D).light_energy = 0.0
			(b["mesh"] as Node3D).visible = false


func _process(delta: float) -> void:
	if not built:
		return
	_t += delta * speed_scale
	_update_beams()


func _update_beams() -> void:
	if not show_enabled:
		return
	for b in _beams:
		var pivot := b["pivot"] as Node3D
		var spot := b["spot"] as SpotLight3D
		var mesh := b["mesh"] as Node3D
		var mat := b["mat"] as ShaderMaterial
		var cabin := b["cabin"] as Node3D
		var ph := float(b["phase"])
		var ci := int(b["cabin_idx"])
		var side := float(b["side"])
		# 灯头位置：舱门内侧上方
		var world_pos: Vector3 = cabin.global_transform * Vector3(b["local_pos"])
		# 摆动：左右扫（±约 34°）+ 上下俯仰 + 轻微纵向伸缩，两盏灯反相运动
		var sweep := sin(_t * 0.82 + ph) * 0.60
		var sweep2 := sin(_t * 0.37 + ph * 0.61) * 0.22
		var pitch := -0.20 + 0.085 * sin(_t * 0.64 + ph * 1.3 + 0.7)
		# 朝舞台中心方向的基础偏转（RFS 木屋在 -x/-z，YFS 在 +x/+z）
		var base_yaw := -0.20 if String(b["team"]) == "RFS" else 0.20
		var dir_local := Vector3(base_yaw + side * 0.18 + sweep + sweep2, pitch, 1.0).normalized()
		var target_world: Vector3 = world_pos + cabin.global_transform.basis * dir_local
		pivot.global_position = world_pos
		if (target_world - world_pos).length() > 0.1:
			pivot.look_at(target_world, Vector3.UP)
		# 交替闪烁：同舱两束反相；RFS / YFS 之间再错开半拍，形成整场交替
		var team_shift := 0.0 if String(b["team"]) == "RFS" else PI * 0.5
		var beat_w := 2.1
		var p: float = 0.5 + 0.5 * sin(_t * beat_w + ph + team_shift)
		var pulse := smoothstep(0.30, 0.92, p)
		# 间或两下快速爆闪
		var strobe := pow(maxf(0.0, sin(_t * beat_w * 2.0 + ph * 2.0 + team_shift)), 10.0)
		var alt_on := 1.0 if (int(_t * beat_w / PI) + int(b["idx"]) + ci) % 2 == 0 else 0.0
		var flick := 0.20 + 1.05 * pulse * pulse + 0.45 * strobe + 0.10 * alt_on
		# 轻微高频抖动，像真实舞台灯
		flick *= 0.96 + 0.04 * sin(_t * 37.0 + ph * 3.0)
		spot.light_energy = float(b["base_energy"]) * flick
		spot.light_color = (b["color"] as Color).lerp(Color(1, 1, 1), 0.25 * alt_on)
		mat.set_shader_parameter("intensity", float(b["base_intensity"]) * (0.35 + 0.95 * pulse + 0.5 * strobe))
		mesh.visible = true


func beam_debug() -> String:
	var max_e := 0.0
	for b in _beams:
		max_e = maxf(max_e, (b["spot"] as SpotLight3D).light_energy)
	return "cabins=%d beams=%d show=%s t=%.2f max_spot_energy=%.2f" % [cabins.size(), _beams.size(), str(show_enabled), _t, max_e]

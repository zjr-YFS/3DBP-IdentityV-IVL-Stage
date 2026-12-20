extends Node3D
## 全场馆实时灯光秀（97 盏灯全部接管）
##
## 原 Blender 工程里只有 20 盏灯带真实位姿；其余 77 盏（RF 顶环光束 / 观众席洗墙 / 面光等）
## 在位姿上是原点占位符，导出后全挤在 (0,0,0) 朝下，所以之前场馆是暗的。
## 这里按真实场馆尺寸（顶环 y≈14.6、看台 r 14.5~31）给它们重新布位，并逐帧驱动：
##   - 摇头灯 / 顶环光束：实时摆动、画 8 字、交叉扫描
##   - 观众席灯组：按看台扇区交替爆闪、跑马追光
##   - 追光：真正跟着 4 求生者 + 1 监管者
## 所有灯都保留原始色温/亮度基准，只叠加摆动与闪烁调制。

const TAU := 6.283185307179586
const UP := Vector3.UP
const BEAM_SHADER := preload("res://shaders/beam_cone.gdshader")

## 体积光束锥参数：长度(m)、锥底半径系数(乘射灯半角正切)、基础亮度
const CONE_SPEC := {
	"mover_a": {"len": 17.0, "spread": 0.86, "alpha": 0.36},
	"mover_b": {"len": 16.0, "spread": 0.86, "alpha": 0.36},
	"beam_in": {"len": 15.0, "spread": 0.82, "alpha": 0.40},
	"beam_out": {"len": 24.0, "spread": 0.70, "alpha": 0.30},
	"edge_blue": {"len": 15.0, "spread": 0.86, "alpha": 0.40},
	"aud_cross": {"len": 19.0, "spread": 0.62, "alpha": 0.15},
	"aud_up": {"len": 18.0, "spread": 0.62, "alpha": 0.15},
	"aud_kick": {"len": 13.0, "spread": 0.62, "alpha": 0.19},
	"follow_char": {"len": 5.5, "spread": 0.86, "alpha": 0.13},
	"follow_spot": {"len": 15.0, "spread": 0.35, "alpha": 0.07},
}
## 这些灯只负责洗亮表面，体积雾散射调低以免全场发灰
const LOW_FOG_KINDS := ["aud_wash", "aud_cross", "aud_up", "aud_kick", "av_fill", "av_wash_red", "roof_wash", "screen_acc", "ceiling_fill", "follow_spot"]

var enabled := true
var master_gain := 1.0
var bpm := 126.0

var _t := 0.0
var _items: Array = []          # [{node, name, kind, idx, pos0, e0, c0, ...}]
var _follow_provider: Callable
var _actors: Array = []


## items: 每盏灯一条 {node, name, pos0, forward0, e0, c0, placeholder, type}
func bind(items: Array, follow_provider: Callable) -> void:
	_items = items
	_follow_provider = follow_provider
	var n_placed := 0
	for it in _items:
		var cl := classify(String(it["name"]))
		it["kind"] = cl["kind"]
		it["idx"] = cl["idx"]
		it["smooth"] = false
		var node: Light3D = it["node"]
		# 占位灯（位姿在原点）→ 重新布位
		if bool(it["placeholder"]):
			var home: Dictionary = _home_for(String(it["kind"]), int(it["idx"]))
			if not home.is_empty():
				it["pos0"] = home["pos"]
				it["pos"] = home["pos"]
				it["e0"] = float(it["e0"]) * float(home.get("gain", 1.0))
				if home.has("spot"):
					node.spot_angle = float(home["spot"])
				n_placed += 1
		it["pos"] = it["pos0"]
		# Base energy cached on node meta so external light_scale still works
		node.set_meta("show_base_energy", float(it["e0"]))
		# 给主要光束挂体积光锥（加法混合，随灯头实时摆动、颜色/亮度同步闪烁）
		if CONE_SPEC.has(String(it["kind"])):
			_add_beam_cone(it, node)
	# 体积雾散射能量：光束灯适度、洗墙灯压低（可见光束交给加法光锥，避免全场蒙灰）
	for it in _items:
		var node2: Light3D = it["node"]
		var k2 := String(it["kind"])
		if LOW_FOG_KINDS.has(k2):
			node2.light_volumetric_fog_energy = 0.25
		else:
			node2.light_volumetric_fog_energy = 1.4
		if k2 == "follow_char":
			it["smooth"] = true
	print("[venue] lights bound=%d placed=%d" % [_items.size(), n_placed])


func _add_beam_cone(it: Dictionary, node: Light3D) -> void:
	var kind := String(it["kind"])
	var spec: Dictionary = CONE_SPEC[kind]
	var half := deg_to_rad(maxf(4.0, node.spot_angle)) * 0.5
	var length := float(spec["len"])
	var far_r := clampf(tan(half) * length * float(spec["spread"]), 0.35, 9.0)
	var cone := MeshInstance3D.new()
	cone.name = "BeamCone"
	var cm := CylinderMesh.new()
	cm.top_radius = 0.055
	cm.bottom_radius = far_r
	cm.height = length
	cm.radial_segments = 20
	cm.rings = 1
	cm.cap_top = false
	cm.cap_bottom = false
	cone.mesh = cm
	cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# 旋转 +90°：圆柱 +Y(细端) → 灯头原点，粗端朝 -Z（射灯照射方向）
	cone.rotation = Vector3(PI * 0.5, 0.0, 0.0)
	cone.position = Vector3(0.0, 0.0, -length * 0.5)
	var mat := ShaderMaterial.new()
	mat.shader = BEAM_SHADER
	mat.set_shader_parameter("tint", Color(1, 1, 1))
	mat.set_shader_parameter("intensity", float(spec["alpha"]))
	mat.set_shader_parameter("height", length)
	cone.material_override = mat
	cone.visible = false
	node.add_child(cone)
	it["cone"] = cone
	it["cone_mat"] = mat
	it["cone_alpha"] = float(spec["alpha"])


func set_actors(list: Array) -> void:
	_actors = list


func set_master_gain(v: float) -> void:
	master_gain = v


static func classify(name: String) -> Dictionary:
	var idx := 0
	var kind := "static"
	if name.begins_with("LGT_Mover_A"):
		kind = "mover_a"
		idx = _suffix_int(name)
	elif name.begins_with("LGT_Mover_B"):
		kind = "mover_b"
		idx = _suffix_int(name)
	elif name.begins_with("RF_BeamIn"):
		kind = "beam_in"
		idx = _suffix_int(name)
	elif name.begins_with("RF_BeamOut"):
		kind = "beam_out"
		idx = _suffix_int(name)
	elif name.begins_with("RF_EdgeBlue"):
		kind = "edge_blue"
		idx = _suffix_int(name)
	elif name.begins_with("RF_RoofWash"):
		kind = "roof_wash"
		idx = _suffix_int(name)
	elif name.begins_with("RF_ScreenAcc"):
		kind = "screen_acc"
		idx = _suffix_int(name)
	elif name.begins_with("RF_CeilingFill"):
		kind = "ceiling_fill"
	elif name.begins_with("LGT_AudWash"):
		kind = "aud_wash"
		idx = _suffix_int(name)
	elif name.begins_with("LGT_AudCross"):
		kind = "aud_cross"
		idx = _suffix_int(name)
	elif name.begins_with("LGT_AudUp"):
		kind = "aud_up"
		idx = _suffix_int(name)
	elif name.begins_with("LGT_AudKick"):
		kind = "aud_kick"
		idx = _suffix_int(name)
	elif name.begins_with("LGT_AvFill"):
		kind = "av_fill"
		idx = _suffix_int(name)
	elif name.begins_with("LGT_AvWashRed"):
		kind = "av_wash_red"
		idx = _suffix_int(name)
	elif name.begins_with("LGT_Follow_CHAR_"):
		kind = "follow_char"
		var map := {"Batter": 0, "Cheer": 1, "Composer": 2, "Puppet": 3, "Queen": 4}
		var key := name.trim_prefix("LGT_Follow_CHAR_")
		idx = int(map.get(key, 0))
	elif name.begins_with("聚光"):
		kind = "follow_spot"
		if name.contains("."):
			idx = int(name.get_slice(".", 1))
		else:
			idx = 0
	return {"kind": kind, "idx": idx}


static func _suffix_int(name: String) -> int:
	var digits := ""
	for i in range(name.length() - 1, -1, -1):
		var ch := name[i]
		if ch >= "0" and ch <= "9":
			digits = ch + digits
		else:
			break
	return int(digits) if digits != "" else 0


static func _ring(angle: float, radius: float, y: float) -> Vector3:
	return Vector3(cos(angle) * radius, y, sin(angle) * radius)


## 占位灯的真实场馆布位（引擎坐标：y 向上，舞台中心在原点）
static func _home_for(kind: String, idx: int) -> Dictionary:
	match kind:
		"beam_in":   # 顶环内圈 6 束（舞台正上方 13.2m）
			return {"pos": _ring(deg_to_rad(idx * 60.0 + 30.0), 13.2, 14.7), "spot": 15.0, "gain": 1.0}
		"beam_out":  # 顶环外圈 6 束（朝看台）
			return {"pos": _ring(deg_to_rad(idx * 60.0), 20.6, 14.7), "spot": 15.0, "gain": 1.0}
		"edge_blue": # 顶环 4 角蓝束
			return {"pos": _ring(deg_to_rad(idx * 90.0 + 45.0), 16.4, 14.5), "spot": 10.0, "gain": 1.15}
		"roof_wash": # 屋顶 8 盏洗顶
			return {"pos": _ring(deg_to_rad(idx * 45.0), 9.0, 15.9), "spot": 58.0, "gain": 1.6}
		"screen_acc": # 中央屏幕 3 盏
			return {"pos": _ring(deg_to_rad(idx * 120.0 + 60.0), 6.6, 8.2), "spot": 22.0, "gain": 1.2}
		"ceiling_fill":
			return {"pos": Vector3(0.0, 15.4, 0.0), "gain": 0.5}
		"aud_wash":
			return {"pos": _ring(deg_to_rad(idx * 45.0), 17.0, 10.8), "spot": 44.0, "gain": 1.25}
		"aud_cross":
			return {"pos": _ring(deg_to_rad(idx * 45.0 + 22.5), 16.0, 11.6), "spot": 34.0, "gain": 1.5}
		"aud_up":
			return {"pos": _ring(deg_to_rad(idx * 36.0), 13.8, 5.0), "spot": 30.0, "gain": 1.35}
		"aud_kick":
			return {"pos": _ring(deg_to_rad(idx * 90.0 + 45.0), 12.4, 9.6), "spot": 30.0, "gain": 1.6}
		"av_fill":
			return {"pos": _ring(deg_to_rad(idx * 45.0 + 22.5), 11.2, 10.6), "spot": 72.0, "gain": 0.95}
		"av_wash_red":
			return {"pos": _ring(deg_to_rad(idx * 90.0 + 45.0), 17.5, 8.2), "gain": 1.2}
	return {}


func _process(delta: float) -> void:
	_t += delta
	if not enabled or _items.is_empty():
		return
	var t := _t
	var beat := t * bpm / 60.0
	var alt := 0.5 + 0.5 * sin(TAU * beat * 0.5)              # 两拍一次交替
	var alt_even := smoothstep(0.42, 0.58, alt)              # 0/1 方波（柔和边）
	var alt_odd := 1.0 - alt_even
	var pulse := 0.5 + 0.5 * sin(TAU * beat)                 # 一拍一次
	var kick8 := pow(maxf(0.0, sin(TAU * beat * 2.0)), 10.0) # 八分音符重拍
	var chase := 0.5 + 0.5 * sin(TAU * beat * 0.25)          # 四拍一轮追光

	# 角色头部世界坐标（给追光用）
	var heads: Array = []
	for a in _actors:
		if a != null and is_instance_valid(a):
			heads.append(a.global_position + Vector3(0.0, 1.55, 0.0))
		else:
			heads.append(Vector3.ZERO)

	for it in _items:
		var node: Light3D = it["node"]
		if node == null or not is_instance_valid(node):
			continue
		var kind := String(it["kind"])
		var idx := int(it["idx"])
		var c0: Color = it["c0"]
		var e0 := float(it["e0"]) * master_gain
		var pos: Vector3 = it["pos0"]
		var dir := Vector3(0, -1, 0)
		var mult := 1.0
		var col := c0
		var moved := true

		match kind:
			# ---------------- 摇头灯 A（8）：大扇面横扫舞台与内场观众 ----------------
			"mover_a":
				var base_az := idx * TAU / 8.0 + 0.35
				var az := base_az + 0.95 * sin(t * 0.52 + idx * 0.83) + 0.22 * sin(t * 1.37 + idx * 1.9)
				var rad := 4.4 + 2.6 * sin(t * 0.71 + idx * 1.7)
				var tgt := Vector3(cos(az) * rad, 1.0 + 1.2 * (0.5 + 0.5 * sin(t * 0.93 + idx)), sin(az) * rad)
				dir = tgt - pos
				var blue := Color(0.16, 0.55, 1.0)
				var ice := Color(0.78, 0.95, 1.0)
				col = blue.lerp(ice, 0.5 + 0.5 * sin(TAU * beat * 0.5 + idx * 0.7))
				mult = 0.30 + 0.95 * pow(0.5 + 0.5 * sin(TAU * beat * 0.5 - idx * 0.55), 2.0) + 0.85 * kick8 * (1.0 if idx % 2 == 0 else 0.20)

			# ---------------- 摇头灯 B（6）：交叉 8 字扫射舞台 ----------------
			"mover_b":
				var tx := 3.6 * sin(t * 0.86 + idx * 1.05)
				var tz := 3.6 * sin(t * 1.72 + idx * 0.62)
				var ty := 1.0 + 1.1 * (0.5 + 0.5 * sin(t * 1.1 + idx * 1.4))
				dir = Vector3(tx, ty, tz) - pos
				var pink := Color(1.0, 0.30, 0.62)
				var amber := Color(1.0, 0.62, 0.26)
				col = pink.lerp(amber, 0.5 + 0.5 * sin(TAU * beat * 0.25 + idx * 1.1))
				mult = 0.32 + 0.85 * pow(0.5 + 0.5 * sin(TAU * beat * 0.5 + idx * 1.05), 3.0) + 0.6 * kick8 * (1.0 if idx % 2 == 1 else 0.2)

			# ---------------- 顶环 6 束入（红/蓝交替爆闪，绕中心扫） ----------------
			"beam_in":
				var a := deg_to_rad(idx * 60.0 + 30.0) + 0.62 * sin(t * 0.66 + idx * 0.52)
				var rr := 2.2 + 2.8 * (0.5 + 0.5 * sin(t * 0.8 + idx * 1.9))
				dir = Vector3(cos(a) * rr, 0.6, sin(a) * rr) - pos
				var red := Color(1.0, 0.07, 0.10)
				var cyan := Color(0.10, 0.60, 1.0)
				var base_col := cyan if idx % 2 == 0 else red
				var team := alt_even if idx % 2 == 0 else alt_odd
				col = base_col.lerp(Color(1, 1, 1), 0.22 * team)
				mult = 0.10 + 1.45 * team + 0.55 * kick8

			# ---------------- 顶环 6 束出（扫看台，红/暖白交替） ----------------
			"beam_out":
				var a2 := deg_to_rad(idx * 60.0) + 0.42 * sin(t * 0.5 + idx * 0.9)
				var ring_t := _ring(a2, 27.0, 6.2 + 4.6 * sin(t * 0.75 + idx * 1.3))
				dir = ring_t - pos
				var fire := Color(1.0, 0.26, 0.06)
				var gold := Color(1.0, 0.80, 0.44)
				var team2 := alt_odd if idx % 2 == 0 else alt_even
				col = fire if idx % 2 == 0 else gold
				col = col.lerp(Color(1, 1, 1), 0.18 * team2)
				mult = 0.10 + 1.35 * team2 + 0.5 * kick8

			# ---------------- 顶环 4 角蓝束：斜切舞台扫动 ----------------
			"edge_blue":
				var a3 := deg_to_rad(idx * 90.0 + 45.0) + PI + 0.55 * sin(t * 0.6 + idx * 1.2)
				var rr3 := 6.0 + 1.6 * sin(t * 0.9 + idx * 1.7)
				dir = Vector3(cos(a3) * rr3, 1.2, sin(a3) * rr3) - pos
				col = Color(0.12, 0.34, 1.0).lerp(Color(0.35, 0.85, 1.0), 0.5 + 0.5 * sin(TAU * beat + idx))
				mult = 0.35 + 1.05 * alt_even + 0.4 * kick8

			# ---------------- 屋顶 8 盏洗顶：慢摆 + 奇偶交替 ----------------
			"roof_wash":
				var a4 := deg_to_rad(idx * 45.0) + 0.18 * sin(t * 0.3 + idx)
				var tgt4 := _ring(a4, 16.5 + 2.5 * sin(t * 0.37 + idx * 1.4), 18.8)
				dir = tgt4 - pos
				col = Color(0.28, 0.45, 0.95).lerp(Color(0.85, 0.92, 1.0), 0.5 + 0.5 * alt)
				mult = 0.35 + 1.05 * (alt_even if idx % 2 == 0 else alt_odd)

			# ---------------- 中央屏幕 3 盏：呼吸 + 轻摆 ----------------
			"screen_acc":
				var a5 := deg_to_rad(idx * 120.0 + 60.0)
				var tgt5 := Vector3(1.2 * cos(a5 + t * 0.7), 7.4 + 0.6 * sin(t * 0.9 + idx), 1.2 * sin(a5 + t * 0.7))
				dir = tgt5 - pos
				mult = 0.7 + 0.35 * sin(TAU * beat + idx * 1.3)

			"ceiling_fill":
				moved = false
				col = c0
				mult = 0.92 + 0.08 * sin(t * 0.7)

			# ---------------- 观众席 8 洗墙：按奇偶扇区交替闪 ----------------
			"aud_wash":
				var a6 := deg_to_rad(idx * 45.0) + 0.08 * sin(t * 0.35 + idx * 0.7)
				var tgt6 := _ring(a6, 24.0, 6.3 + 0.5 * sin(t * 0.5 + idx))
				dir = tgt6 - pos
				var team6 := alt_even if idx % 2 == 0 else alt_odd
				col = Color(1.0, 0.90, 0.82).lerp(Color(0.72, 0.84, 1.0), team6 * 0.65)
				mult = 0.25 + 1.05 * team6 + 0.25 * pulse

			# ---------------- 观众席 8 交叉：对侧看台对扫 ----------------
			"aud_cross":
				var base7 := deg_to_rad(idx * 45.0 + 22.5) + PI
				var a7 := base7 + 0.30 * sin(t * 0.45 + idx * 0.8)
				var tgt7 := Vector3(cos(a7) * 11.5, 4.2 + 0.9 * sin(t * 0.6 + idx * 1.4), sin(a7) * 11.5)
				dir = tgt7 - pos
				var team7 := alt_odd if idx % 2 == 0 else alt_even
				col = Color(1.0, 0.90, 0.82) if idx % 2 == 0 else Color(1.0, 0.28, 0.38)
				mult = 0.10 + 1.3 * team7 + 0.35 * kick8

			# ---------------- 观众席 10 向上打亮上层看台：跑马追光 ----------------
			"aud_up":
				var a8 := deg_to_rad(idx * 36.0) + 0.14 * sin(t * 0.3 + idx)
				var tgt8 := _ring(a8, 29.0, 11.0 + 1.0 * sin(t * 0.5 + idx * 1.2))
				dir = tgt8 - pos
				var wave := 0.5 + 0.5 * sin(TAU * beat * 0.25 - idx * TAU / 5.0)
				col = Color(0.55, 0.72, 1.0).lerp(Color(0.9, 0.96, 1.0), wave)
				mult = 0.22 + 1.1 * pow(wave, 2.2)

			# ---------------- 观众席 4 重拍爆闪：两两交替 ----------------
			"aud_kick":
				var a9 := deg_to_rad(idx * 90.0 + 45.0) + 0.24 * sin(t * 0.8 + idx)
				var tgt9 := _ring(a9, 21.5, 5.4 + 0.6 * sin(t + idx))
				dir = tgt9 - pos
				var team9 := alt_even if idx % 2 == 0 else alt_odd
				col = Color(0.42, 0.62, 1.0).lerp(Color(1.0, 0.25, 0.5), 0.4 * team9)
				mult = 0.15 + 1.55 * team9 * (0.55 + 0.45 * kick8)

			# ---------------- 内场 8 面光：柔和呼吸（不闪，保证人物可读） ----------------
			"av_fill":
				var a10 := deg_to_rad(idx * 45.0 + 22.5)
				var tgt10 := _ring(a10, 6.2 + 1.0 * sin(t * 0.4 + idx), 0.9)
				dir = tgt10 - pos
				mult = 0.82 + 0.18 * sin(t * 0.9 + idx * 1.3) + 0.08 * pulse

			# ---------------- 红区 4 盏面光（Omni） ----------------
			"av_wash_red":
				moved = false
				col = Color(1.0, 0.30, 0.34)
				mult = 0.45 + 0.75 * (alt_even if idx % 2 == 0 else alt_odd) + 0.25 * pulse

			# ---------------- 追角色：真实跟踪 4 求生者 + 1 监管者 ----------------
			"follow_char":
				if idx < heads.size() and heads[idx] != Vector3.ZERO:
					var sway := Vector3(0.35 * sin(t * 1.3 + idx * 1.1), 0.18 * sin(t * 1.7 + idx), 0.35 * cos(t * 1.1 + idx * 0.7))
					dir = (heads[idx] + sway) - pos
				else:
					dir = (Vector3(0.9 * sin(t * 0.7 + idx), 1.2, 0.9 * cos(t * 0.7 + idx)) + Vector3(0, 1.0, 0)) - pos
				col = Color(1.0, 0.93, 0.82)
				mult = 0.92 + 0.08 * sin(t * 2.1 + idx * 1.6)

			# ---------------- 7 盏高空追光：缓慢画弧扫舞台 ----------------
			"follow_spot":
				var ph := idx * 1.23
				var tgt11 := Vector3(2.2 * sin(t * 0.45 + ph), 1.0, 2.2 * sin(t * 0.72 + ph * 1.3))
				dir = tgt11 - pos
				col = c0
				mult = 0.88 + 0.12 * sin(t * 0.6 + ph)

			_:
				moved = false

		if moved and dir.length_squared() > 1e-6:
			var d := dir.normalized()
			var up_hint := UP
			if absf(d.dot(UP)) > 0.985:
				up_hint = Vector3(0, 0, 1)
			var target_basis := Basis.looking_at(d, up_hint)
			var target_xf := Transform3D(target_basis, pos)
			if bool(it["smooth"]):
				var cur := node.global_transform
				var q := cur.basis.get_rotation_quaternion().slerp(target_basis.get_rotation_quaternion(), 1.0 - exp(-7.0 * delta))
				node.global_transform = Transform3D(Basis(q), pos)
			else:
				node.global_transform = target_xf
		col.a = 1.0
		node.light_color = col
		node.light_energy = e0 * mult
		if it.has("cone"):
			var cone: MeshInstance3D = it["cone"]
			var vis := mult > 0.03
			cone.visible = vis
			if vis:
				var cmat: ShaderMaterial = it["cone_mat"]
				cmat.set_shader_parameter("tint", col)
				cmat.set_shader_parameter("intensity", float(it["cone_alpha"]) * minf(mult, 2.4))


func debug_state() -> String:
	return "venue=%d enabled=%s t=%.2f bpm=%.0f gain=%.2f" % [_items.size(), str(enabled), _t, bpm, master_gain]

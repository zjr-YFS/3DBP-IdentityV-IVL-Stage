class_name AudienceCrowd
extends Node3D
## 观众席真人拟真观众：把观众席上的 AUD_DOT 光点按比例替换成 3D 低模真人（CC0 Grab3D 教练模型减面 + 坐姿烘焙）。
## 用 MultiMeshInstance3D 实例化（每模型每颜色一个 multimesh），50% 密度、面向舞台、随机换人/换色/微调朝向与缩放。

const MODEL_SCALE := 0.01   # 烘焙模型是 cm 单位，转成米
const MAN := preload("res://assets/coaches/audience_man.glb")
const WOMAN := preload("res://assets/coaches/audience_woman.glb")

# 观众衣服配色（对模型整体 albedo 做轻微 tint，远看像不同穿着；值接近 1 只做色相偏移）
const CLOTHING := [
	Color(1.0, 1.0, 1.0),        # 原色（灰 T / 黄毛衣）
	Color(0.62, 0.72, 1.0),      # 淡蓝
	Color(1.0, 0.68, 0.62),      # 淡红
	Color(0.55, 0.9, 0.75),      # 淡绿
	Color(0.85, 0.72, 1.0),      # 淡紫
	Color(0.95, 0.88, 0.65),     # 米黄
]

var _rng := RandomNumberGenerator.new()


func _mesh_and_tex(scene: PackedScene) -> Dictionary:
	var inst := scene.instantiate()
	add_child(inst)
	var mi: MeshInstance3D = null
	for c in inst.find_children("*", "MeshInstance3D", true, false):
		mi = c as MeshInstance3D
		if mi != null and mi.mesh != null:
			break
	var out := {"mesh": null, "tex": null}
	if mi != null:
		out["mesh"] = mi.mesh
		var mat: Material = mi.get_active_material(0) if mi.mesh.get_surface_count() > 0 else null
		if mat != null and mat is StandardMaterial3D:
			out["tex"] = (mat as StandardMaterial3D).albedo_texture
	# 保留实例（隐藏）持有 mesh 引用，避免 queue_free 后 mesh 资源被回收导致 MultiMesh 渲染为空
	inst.visible = false
	return out


func build(stage_root: Node3D, density: float = 0.5) -> int:
	_rng.seed = 20261219
	var man := _mesh_and_tex(MAN)
	var woman := _mesh_and_tex(WOMAN)
	if man["mesh"] == null:
		print("[crowd] no audience mesh")
		return 0

	# 收集观众点 + 隐藏原始光点
	var dots: Array = []
	for mi in stage_root.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null:
			continue
		if m.name.begins_with("AUD_DOT"):
			dots.append(m.global_position)
			m.visible = false

	# 随机取 50%
	var idx: Array = range(dots.size())
	for i in range(idx.size()):
		var j := _rng.randi_range(0, idx.size() - 1)
		var t = idx[i]
		idx[i] = idx[j]
		idx[j] = t
	var keep := int(dots.size() * density)

	# 按 (模型, 颜色) 分组做 MultiMesh
	var groups := {}
	for k in range(keep):
		var pos: Vector3 = dots[idx[k]]
		var use_man: bool = _rng.randf() < 0.5
		var color_idx: int = _rng.randi_range(0, CLOTHING.size() - 1)
		var key := "%s_%d" % ["m" if use_man else "w", color_idx]
		if not groups.has(key):
			groups[key] = []
		groups[key].append(pos)

	# 朝向中心：面向原点。直接用 MeshInstance3D（已验证可渲染），共享少量 tint 材质控制 draw call
	var placed := 0
	for key in groups.keys():
		var kstr := String(key)
		var use_man: bool = kstr.begins_with("m")
		var color_idx: int = int(kstr.split("_")[1])
		var src: Dictionary = man if use_man else woman
		var mesh: Mesh = src["mesh"]
		var tint: Color = CLOTHING[color_idx]

		var mat := StandardMaterial3D.new()
		mat.albedo_texture = src["tex"]
		mat.albedo_color = tint
		mat.metallic = 0.0
		mat.roughness = 0.9

		for pos in (groups[key] as Array):
			var p: Vector3 = pos
			var dir := Vector3(-p.x, 0.0, -p.z)
			var yaw: float
			if dir.length() < 0.001:
				yaw = 0.0
			else:
				yaw = atan2(dir.x, dir.z)
			var jit_yaw := _rng.randf_range(-0.08, 0.08)
			var jit_scale := _rng.randf_range(0.95, 1.06)
			var stand := Basis(Vector3(1, 0, 0), -PI * 0.5)
			var basis := Basis(Vector3.UP, yaw + jit_yaw) * stand
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			mi.material_override = mat
			mi.transform = Transform3D(basis, Vector3(p.x, p.y, p.z))
			mi.scale = Vector3.ONE * MODEL_SCALE * jit_scale
			add_child(mi)
			placed += 1

	print("[crowd] placed %d audience members in %d groups (density=%.0f%%)" % [placed, groups.size(), density * 100.0])
	return placed

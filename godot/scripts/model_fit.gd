extends RefCounted
## 通用模型测量工具：对带蒙皮的 GLB 做一次 CPU 蒙皮采样，得到真实“渲染包围盒”。
## 之前按骨架骨头原点测身高，看不到头顶/鞋底，导致实际体型比目标高 10~16%（监管者尤其明显）。


static func _mesh_skeleton(mi: MeshInstance3D, fallback: Skeleton3D) -> Skeleton3D:
	if mi.skeleton != NodePath(""):
		var n := mi.get_node_or_null(mi.skeleton)
		if n != null and n is Skeleton3D:
			return n as Skeleton3D
	return fallback


## 真实“渲染包围盒”：CPU 蒙皮采样。only_own=true 时只统计绑定到 skel 自身的网格
## （模型常带独立的“配件小骨架”如武器/针筒/道具，蒙皮在各自骨架上，用主骨架算会量错；
##   测身高体型时应排除它们，量配件位置时再单独量）
static func visual_bounds(inst: Node3D, skel: Skeleton3D, step: int = 3, only_own: bool = false) -> Dictionary:
	var has := false
	var vmin := Vector3(1e9, 1e9, 1e9)
	var vmax := Vector3(-1e9, -1e9, -1e9)
	for n in inst.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null or not mi.visible:
			continue
		var mesh := mi.mesh
		var own_skel := _mesh_skeleton(mi, skel)
		if only_own and own_skel != skel:
			continue
		if mi.skin != null and own_skel != null:
			var nb := mi.skin.get_bind_count()
			if nb > 0:
				var bxf: Array = []
				bxf.resize(nb)
				var skel_xf := own_skel.global_transform
				var bone_n := own_skel.get_bone_count()
				for bi in range(nb):
					var sb := mi.skin.get_bind_bone(bi)
					if sb < 0 or sb >= bone_n:
						sb = bi if bi < bone_n else 0
					bxf[bi] = skel_xf * own_skel.get_bone_global_pose(sb) * mi.skin.get_bind_pose(bi)
				var got := false
				for si in range(mesh.get_surface_count()):
					var arr := mesh.surface_get_arrays(si)
					if arr.size() <= Mesh.ARRAY_WEIGHTS:
						continue
					var verts = arr[Mesh.ARRAY_VERTEX]
					var bones = arr[Mesh.ARRAY_BONES]
					var weights = arr[Mesh.ARRAY_WEIGHTS]
					if verts == null or bones == null or weights == null:
						continue
					var vn: int = verts.size()
					if vn <= 0:
						continue
					var per := int(bones.size() / vn)
					if per <= 0:
						per = 4
					var i := 0
					while i < vn:
						var p := Vector3.ZERO
						var base := i * per
						var kn := mini(per, 4)
						for k in range(kn):
							var bi2 := int(bones[base + k])
							var w := float(weights[base + k])
							if w > 0.0 and bi2 >= 0 and bi2 < nb:
								p += (bxf[bi2] as Transform3D) * verts[i] * w
						if p.x < vmin.x: vmin.x = p.x
						if p.y < vmin.y: vmin.y = p.y
						if p.z < vmin.z: vmin.z = p.z
						if p.x > vmax.x: vmax.x = p.x
						if p.y > vmax.y: vmax.y = p.y
						if p.z > vmax.z: vmax.z = p.z
						got = true
						i += maxi(1, step)
				if got:
					has = true
				continue
		# 非蒙皮 / 缺 skin：退回网格本地 AABB 的 8 个角
		var ab := mesh.get_aabb()
		for ix in 2:
			for iy in 2:
				for iz in 2:
					var cp := mi.global_transform * ab.get_endpoint(ix + iy * 2 + iz * 4)
					if cp.x < vmin.x: vmin.x = cp.x
					if cp.y < vmin.y: vmin.y = cp.y
					if cp.z < vmin.z: vmin.z = cp.z
					if cp.x > vmax.x: vmax.x = cp.x
					if cp.y > vmax.y: vmax.y = cp.y
					if cp.z > vmax.z: vmax.z = cp.z
					has = true
	if not has:
		return {}
	return {"min": vmin, "max": vmax}


## 单个网格的真实渲染包围盒（CPU 蒙皮）
static func mesh_visual_bounds(mi: MeshInstance3D, skel: Skeleton3D, step: int = 6) -> Dictionary:
	if mi == null or mi.mesh == null:
		return {}
	var mesh := mi.mesh
	var own_skel := _mesh_skeleton(mi, skel)
	var vmin := Vector3(1e9, 1e9, 1e9)
	var vmax := Vector3(-1e9, -1e9, -1e9)
	var got := false
	if mi.skin != null and own_skel != null:
		var nb := mi.skin.get_bind_count()
		var bxf: Array = []
		bxf.resize(nb)
		var skel_xf := own_skel.global_transform
		var bone_n := own_skel.get_bone_count()
		for bi in range(nb):
			var sb := mi.skin.get_bind_bone(bi)
			if sb < 0 or sb >= bone_n:
				sb = bi if bi < bone_n else 0
			bxf[bi] = skel_xf * own_skel.get_bone_global_pose(sb) * mi.skin.get_bind_pose(bi)
		for si in range(mesh.get_surface_count()):
			var arr := mesh.surface_get_arrays(si)
			if arr.size() <= Mesh.ARRAY_WEIGHTS:
				continue
			var verts = arr[Mesh.ARRAY_VERTEX]
			var bones = arr[Mesh.ARRAY_BONES]
			var weights = arr[Mesh.ARRAY_WEIGHTS]
			if verts == null or bones == null or weights == null:
				continue
			var vn: int = verts.size()
			if vn <= 0:
				continue
			var per := int(bones.size() / vn)
			if per <= 0:
				per = 4
			var i := 0
			while i < vn:
				var p := Vector3.ZERO
				var base := i * per
				var kn := mini(per, 4)
				for k in range(kn):
					var bi2 := int(bones[base + k])
					var w := float(weights[base + k])
					if w > 0.0 and bi2 >= 0 and bi2 < nb:
						p += (bxf[bi2] as Transform3D) * verts[i] * w
				vmin = vmin.min(p)
				vmax = vmax.max(p)
				got = true
				i += maxi(1, step)
	if not got:
		var ab := mesh.get_aabb()
		for ix in 2:
			for iy in 2:
				for iz in 2:
					var cp := mi.global_transform * ab.get_endpoint(ix + iy * 2 + iz * 4)
					vmin = vmin.min(cp)
					vmax = vmax.max(cp)
					got = true
	if not got:
		return {}
	return {"min": vmin, "max": vmax}


## 骨架所有骨头原点的包围盒（视觉包围盒失败时的退路）
static func bone_bounds(skel: Skeleton3D) -> Dictionary:
	if skel == null or skel.get_bone_count() == 0:
		return {}
	var mn := Vector3(1e9, 1e9, 1e9)
	var mx := Vector3(-1e9, -1e9, -1e9)
	var skx := skel.global_transform
	for i in range(skel.get_bone_count()):
		var p: Vector3 = skx * skel.get_bone_global_pose(i).origin
		mn = mn.min(p)
		mx = mx.max(p)
	return {"min": mn, "max": mx}


## 椅子网面（CHR_Esports_*）：量出坐垫顶面高度与坐垫中心（椅子本地坐标）
static func seat_surface(chair: Node3D) -> Dictionary:
	var out := {"y": 0.548, "z": 0.06}
	if chair == null or not is_instance_valid(chair):
		return out
	var mi: MeshInstance3D = null
	if chair is MeshInstance3D:
		mi = chair as MeshInstance3D
	else:
		for n in chair.find_children("*", "MeshInstance3D", true, false):
			mi = n as MeshInstance3D
			break
	if mi == null or mi.mesh == null:
		return out
	var best_y := -1e9
	for si in range(mi.mesh.get_surface_count()):
		var arr := mi.mesh.surface_get_arrays(si)
		if arr.size() == 0:
			continue
		var verts = arr[Mesh.ARRAY_VERTEX]
		if verts == null:
			continue
		for v in verts:
			var p: Vector3 = v
			# 坐垫顶面：|x| 小、z 靠前（> -0.045 排除靠背腰托），y 在坐垫高度附近
			if absf(p.x) <= 0.16 and p.z > -0.045 and p.z < 0.22 and p.y > 0.42 and p.y < 0.60:
				if p.y > best_y:
					best_y = p.y
	if best_y > 0.40:
		var sum_z := 0.0
		var cnt := 0
		var y_lo := best_y - 0.02
		for si in range(mi.mesh.get_surface_count()):
			var arr2 := mi.mesh.surface_get_arrays(si)
			if arr2.size() == 0:
				continue
			var verts2 = arr2[Mesh.ARRAY_VERTEX]
			if verts2 == null:
				continue
			for v in verts2:
				var p: Vector3 = v
				if absf(p.x) <= 0.16 and p.z > -0.04 and p.z < 0.22 and p.y >= y_lo and p.y <= best_y + 0.004:
					sum_z += p.z
					cnt += 1
		out["y"] = best_y
		if cnt > 0:
			out["z"] = sum_z / float(cnt)
	return out

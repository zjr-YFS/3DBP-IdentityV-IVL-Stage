extends SceneTree
func _init():
	var root := OS.get_environment("APPDATA").path_join("neo-bpsys-wpf/Plugins/3DViewerIDV/wwwroot")
	for pair in [["survivors","园丁"],["survivors","医生"],["hunters","厂长"]]:
		await probe(pair[0], pair[1], root)
	quit()
func probe(td:String, nm:String, root:String):
	var dir := root.path_join(td).path_join(nm)
	var doc := GLTFDocument.new(); var st := GLTFState.new()
	var err := doc.append_from_file(dir.path_join(nm+".gltf"), st, 0, dir)
	var inst := doc.generate_scene(st) as Node3D
	get_root().add_child(inst)
	for apn in inst.find_children("*", "AnimationPlayer", true, false):
		var ap := apn as AnimationPlayer
		if ap.get_animation_list().size() > 0:
			ap.play(ap.get_animation_list()[0]); ap.seek(0.0, true)
			break
	for i in 4: await process_frame
	var sk: Skeleton3D = null
	for s in inst.find_children("*", "Skeleton3D", true, false):
		if sk == null or (s as Skeleton3D).get_bone_count() > sk.get_bone_count(): sk = s
	print("\n=== ", nm)
	for mode in [0,1,2]:
		var mn := Vector3(1e9,1e9,1e9); var mx := Vector3(-1e9,-1e9,-1e9); var cnt := 0
		for minst in inst.find_children("*", "MeshInstance3D", true, false):
			var mi := minst as MeshInstance3D
			if mi.mesh == null or mi.skin == null: continue
			for si in mi.mesh.get_surface_count():
				var arr := mi.mesh.surface_get_arrays(si)
				var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
				var bones = arr[Mesh.ARRAY_BONES]
				var weights = arr[Mesh.ARRAY_WEIGHTS]
				if bones == null or weights == null: continue
				var has_idx = arr[Mesh.ARRAY_INDEX]
				var nb := mi.skin.get_bind_count()
				for vi in range(0, verts.size(), 3):
					var p := Vector3.ZERO
					for k in 4:
						var bi: int = int(bones[vi*4+k])
						var w: float = float(weights[vi*4+k])
						if w <= 0.0 or bi < 0 or bi >= nb: continue
						var sb: int = mi.skin.get_bind_bone(bi)
						if sb < 0: sb = bi
						var bpose := sk.get_bone_global_pose(sb)
						var bind := mi.skin.get_bind_pose(bi)
						var T: Transform3D
						if mode == 0:
							T = sk.global_transform * bpose * bind
						elif mode == 1:
							T = sk.global_transform * bpose * bind.affine_inverse()
						else:
							T = sk.global_transform * bpose * bind * mi.global_transform.affine_inverse()
						p += (T * verts[vi]) * w
					if p.y < mn.y: mn.y = p.y
					if p.y > mx.y: mx.y = p.y
					if p.x < mn.x: mn.x = p.x
					if p.x > mx.x: mx.x = p.x
					if p.z < mn.z: mn.z = p.z
					if p.z > mx.z: mx.z = p.z
					cnt += 1
		print(" mode ", mode, " n=", cnt, " min=", mn.snapped(Vector3.ONE*0.001), " max=", mx.snapped(Vector3.ONE*0.001), " size=", (mx-mn).snapped(Vector3.ONE*0.001))
	inst.queue_free(); await process_frame

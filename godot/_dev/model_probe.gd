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
			ap.play(ap.get_animation_list()[0]); ap.seek(0.42, true)
			break
	for i in 5: await process_frame
	var sk: Skeleton3D = null
	for s in inst.find_children("*", "Skeleton3D", true, false):
		if sk == null or (s as Skeleton3D).get_bone_count() > sk.get_bone_count(): sk = s
	print("\n=== ", nm, " bones=", sk.get_bone_count(), " inst_scale=", inst.scale, " skel_xf=", sk.global_transform)
	var lo := 1e9; var hi := -1e9
	for i in sk.get_bone_count():
		var wp: Vector3 = sk.global_transform * sk.get_bone_global_pose(i).origin
		if wp.y < lo: lo = wp.y
		if wp.y > hi: hi = wp.y
		var bn := sk.get_bone_name(i)
		if true:
			pass
		if bn.contains("Pelvis") or bn.contains("Head") or bn.contains("Foot") or bn.contains("Toe") or bn.contains("Thigh") or bn.contains("Calf") or bn.contains("Hand") or bn.contains("Spine2") or bn.contains("Neck"):
			print("  %-22s y=%.4f xz=(%.3f,%.3f)" % [bn, wp.y, wp.x, wp.z])
	print("  bone bounds y %.3f .. %.3f  h=%.3f" % [lo, hi, hi-lo])
	# mesh bounds via mesh instances AABB transformed (may be skinned in bone space; try Skeleton3D.get_aabb?)
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh != null:
			var ab := m.get_aabb()
			print("  mesh %s aabb=%s xf=%s" % [m.name, str(ab), str(m.global_transform)])
	inst.queue_free(); await process_frame

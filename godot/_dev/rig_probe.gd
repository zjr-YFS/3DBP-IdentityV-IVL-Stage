extends SceneTree
func _init():
	var root := OS.get_environment("APPDATA").path_join("neo-bpsys-wpf/Plugins/3DViewerIDV/wwwroot")
	for pair in [["survivors","园丁"],["hunters","厂长"]]:
		await probe(pair[0], pair[1], root)
	quit()

func probe(td:String, nm:String, root:String):
	var dir := root.path_join(td).path_join(nm)
	var doc := GLTFDocument.new(); var st := GLTFState.new()
	var err := doc.append_from_file(dir.path_join(nm+".gltf"), st, 0, dir)
	var inst := doc.generate_scene(st) as Node3D
	get_root().add_child(inst)
	await process_frame; await process_frame
	print("\n=== ",td,"/",nm," err=",err," inst_scale=",inst.scale," xf=",inst.transform)
	for apn in inst.find_children("*", "AnimationPlayer", true, false):
		var ap := apn as AnimationPlayer
		print(" AP ",ap.get_path()," list=",ap.get_animation_list())
		if ap.get_animation_list().size()>0:
			var an := ap.get_animation(ap.get_animation_list()[0]); print("  anim len=",an.length," loop=",an.loop_mode)
			ap.play(ap.get_animation_list()[0]); ap.seek(0.3,true)
		break
	await process_frame; await process_frame
	for skn in inst.find_children("*", "Skeleton3D", true, false):
		var sk := skn as Skeleton3D
		print(" SKEL path=",inst.get_path_to(sk)," bones=",sk.get_bone_count()," xf=",sk.global_transform)
		for i in sk.get_bone_count():
			var bn := sk.get_bone_name(i)
			if bn.contains("biped ") and (bn.contains("Pelvis") or bn.contains("Spine") or bn.contains("Head") or bn.contains("Thigh") or bn.contains("Calf") or bn.contains("Foot") or bn.contains("UpperArm") or bn.contains("Forearm") or bn.contains("Hand") or bn.contains("Clavicle") or bn.contains("Neck")):
				print("  %2d %-20s rest_o=%s rest_r=%s glob_o=%s" % [i,bn, str(sk.get_bone_rest(i).origin.snapped(Vector3.ONE*0.001)), str(sk.get_bone_rest(i).basis.get_euler().snapped(Vector3.ONE*0.01)), str(sk.get_bone_global_pose(i).origin.snapped(Vector3.ONE*0.001))])
		# derive front by foot toe direction? print bone rest axes for pelvis
	inst.queue_free()
	await process_frame

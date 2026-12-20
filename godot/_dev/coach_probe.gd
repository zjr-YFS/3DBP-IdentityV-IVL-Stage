extends SceneTree
func _init():
	for f in ["Soldier","Michelle"]:
		await probe("C:/Users/win/WorkBuddy/2026-12-19-01-43-14/downloads/"+f+".glb", f)
	quit()
func probe(path:String, nm:String):
	var doc:=GLTFDocument.new(); var st:=GLTFState.new()
	var err:=doc.append_from_file(path, st, 0, path.get_base_dir())
	var inst:=doc.generate_scene(st) as Node3D
	get_root().add_child(inst); await process_frame
	print("\n=== ",nm," err=",err," root=",inst.name," scale=",inst.scale)
	for apn in inst.find_children("*","AnimationPlayer",true,false):
		var ap:=apn as AnimationPlayer
		print(" AP ", inst.get_path_to(ap), " anims=",ap.get_animation_list())
		for an_name in ap.get_animation_list():
			var a:=ap.get_animation(an_name)
			print("   ",an_name," len=",a.length," loop=",a.loop_mode," tracks=",a.get_track_count())
			for ti in range(mini(3,a.get_track_count())): print("      ",a.track_get_path(ti))
	for skn in inst.find_children("*","Skeleton3D",true,false):
		var sk:=skn as Skeleton3D
		if sk.get_bone_count()<5: continue
		print(" SKEL ",inst.get_path_to(sk)," bones=",sk.get_bone_count()," xf=",sk.global_transform)
		for i in range(mini(sk.get_bone_count(),25)):
			var g:=sk.get_bone_global_rest(i)
			print("   %2d %-28s parent=%d rest_o=%s" % [i, sk.get_bone_name(i), sk.get_bone_parent(i), str(g.origin.snapped(Vector3.ONE*0.001))])
		var mn:=Vector3(1e9,1e9,1e9); var mx:=Vector3(-1e9,-1e9,-1e9)
		for i in sk.get_bone_count():
			var p:=sk.get_bone_global_rest(i).origin*0.01
			mn=mn.min(p); mx=mx.max(p)
		print("  approx bounds (x0.01)=",mn," .. ",mx," size=",mx-mn)
	inst.queue_free(); await process_frame

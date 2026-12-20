extends SceneTree
func _init():
	var root := OS.get_environment("APPDATA").path_join("neo-bpsys-wpf/Plugins/3DViewerIDV/wwwroot")
	for p in [["survivors","园丁"],["survivors","医生"],["survivors","律师"],["survivors","慈善家"],["hunters","厂长"]]:
		await probe(p[0],p[1],root)
	quit()
func probe(td, nm, root):
	var dir=root.path_join(td).path_join(nm)
	var doc=GLTFDocument.new(); var st=GLTFState.new()
	doc.append_from_file(dir.path_join(nm+".gltf"), st, 0, dir)
	var inst=doc.generate_scene(st) as Node3D
	add_root(inst)
	await process_frame
	var sk: Skeleton3D=null
	for s in inst.find_children("*","Skeleton3D",true,false):
		if sk==null or s.get_bone_count()>sk.get_bone_count(): sk=s
	if sk==null: print(nm,'NO SKEL'); return
	var names=[]
	for i in sk.get_bone_count(): names.append(sk.get_bone_name(i))
	print('\n=== ',nm,' bones=',names.size(),' anims=',[])
	for a in inst.find_children("*","AnimationPlayer",true,false):
		print('  ap:', (a as AnimationPlayer).get_animation_list())
	print('  names:', names.slice(0,40))
	# global rest pelvis-like heights
	var sb=sk.global_transform.basis
	print('  skel_scale=', sb.x.length(), sb.y.length(), sb.z.length(), ' col0=', sb.x, ' col1=', sb.y)
	inst.queue_free(); await process_frame
func add_root(n):
	get_root().add_child(n)

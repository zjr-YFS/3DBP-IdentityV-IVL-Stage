extends Node3D
func _ready():
	var we := WorldEnvironment.new(); var env := Environment.new()
	env.background_mode = Environment.BG_COLOR; env.background_color = Color(0.02,0.025,0.04)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; env.ambient_light_color = Color(0.35,0.42,0.6); env.ambient_light_energy = 0.45
	env.tonemap_mode = Environment.TONE_MAPPER_AGX; env.tonemap_exposure = 1.0
	env.ssao_enabled = true; env.glow_enabled = true; env.glow_intensity = 0.5; env.glow_bloom = 0.08
	we.environment = env; add_child(we)
	var glb: PackedScene = load("res://assets/hq_cabin.glb")
	var inst := glb.instantiate(); add_child(inst)
	var dl := DirectionalLight3D.new(); dl.rotation_degrees = Vector3(-35, 38, 0); dl.light_energy = 0.9; dl.light_color = Color(0.72,0.82,1.0); add_child(dl)
	var warm := OmniLight3D.new(); warm.position = Vector3(0,2.0,4.4); warm.light_color = Color(1.0,0.65,0.35); warm.light_energy = 2.2; warm.omni_range = 9.0; add_child(warm)
	var green := OmniLight3D.new(); green.position = Vector3(-6,2.5,4); green.light_color = Color(0.2,0.75,1.0); green.light_energy = 2.0; green.omni_range = 10.0; add_child(green)
	var cam := Camera3D.new(); cam.fov = 42.0; add_child(cam)
	var mode := "front"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--view="): mode = a.split("=")[1]
	if mode == "right":
		cam.position = Vector3(6.2, 3.4, 7.6); cam.look_at(Vector3(0.2, 2.0, 0.2))
	elif mode == "close":
		cam.position = Vector3(-1.6, 2.1, 5.7); cam.look_at(Vector3(-0.3, 1.9, 1.3))
	elif mode == "side":
		cam.position = Vector3(-7.0, 3.0, 3.2); cam.look_at(Vector3(0.0, 2.0, 0.0))
	else:
		cam.position = Vector3(-4.8, 3.0, 8.4); cam.look_at(Vector3(0.0, 2.1, 0.4))
	for i in 8: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var out := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="): out = a.split("=", true, 1)[1]
	if out != "": get_viewport().get_texture().get_image().save_png(out); print("[preview] saved ", out)
	get_tree().quit()

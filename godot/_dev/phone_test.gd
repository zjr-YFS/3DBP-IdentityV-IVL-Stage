extends Node3D
func _ready() -> void:
	var ui = preload("res://scripts/phone_ui.gd").new()
	add_child(ui)
	var cr := ColorRect.new(); cr.color = Color(0.1, 0.8, 0.2); cr.size = Vector2(256, 512)
	var sv := SubViewport.new(); sv.size = Vector2i(128, 128); sv.transparent_bg = false; sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS; sv.add_child(cr)
	add_child(sv)
	var cam := Camera3D.new(); add_child(cam); cam.position = Vector3(0, 0, 2.6); cam.fov = 40; cam.current = true
	var we := WorldEnvironment.new(); var env := Environment.new(); env.background_mode = Environment.BG_COLOR; env.background_color = Color(0,0,0); env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; env.ambient_light_color = Color(0.5,0.5,0.5); env.glow_enabled = false; we.environment = env; add_child(we)
	var tests := [
		["ui_tex_e1", ui.get_texture(), Color(1,1,1), 1.45],
		["ui_tex_e0", ui.get_texture(), Color(1,1,1), 0.0],
		["sv_green", sv.get_texture(), Color(1,1,1), 1.0],
		["png", load("res://assets/coaches/Soldier_file2.jpg"), Color(1,1,1), 1.0],
		["color_only", null, Color(0.2, 0.5, 0.8), 1.0],
	]
	for k in tests.size():
		var t = tests[k]
		var q := MeshInstance3D.new(); var qm := QuadMesh.new(); qm.size = Vector2(0.42, 0.9); q.mesh = qm
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.015, 0.02, 0.03)
		m.emission_enabled = true; m.emission = t[2]; m.emission_energy_multiplier = t[3]
		if t[1] != null:
			m.emission_texture = t[1]
		q.material_override = m
		q.position = Vector3(-0.95 + 0.47 * k, 0, 0)
		add_child(q)
		print("[phone_test] quad ", t[0], " tex=", m.emission_texture, " energy=", m.emission_energy_multiplier)
	for i in 25:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("C:/Users/win/WorkBuddy/2026-12-19-01-43-14/_inspect/phone_test_iso.png")
	for k in tests.size():
		var px := img.get_pixel(int(960 + (-0.95 + 0.47 * k) * 260), 540)
		print("[phone_test] px ", tests[k][0], " = ", px)
	get_tree().quit()

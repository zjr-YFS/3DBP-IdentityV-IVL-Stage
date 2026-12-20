extends SubViewport
## 手机/平板屏幕的实时 UI（SubViewport → 贴到桌面手机与手持手机上）。
## 全部用 CanvasItem 绘制，无外部图片；文字用系统字体，默认中文界面。

var accent := Color(0.16, 0.78, 1.0)
var _canvas: PhoneCanvas


func _ready() -> void:
	size = Vector2i(256, 512)
	transparent_bg = false
	render_target_update_mode = SubViewport.UPDATE_ALWAYS
	render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	_canvas = PhoneCanvas.new()
	_canvas.accent = accent
	add_child(_canvas)


func set_accent(c: Color) -> void:
	accent = c
	if _canvas:
		_canvas.accent = c


class PhoneCanvas extends Control:
	var accent := Color(0.16, 0.78, 1.0)
	var t := 0.0
	var _redraw_acc := 0.0
	var font: SystemFont

	func _ready() -> void:
		custom_minimum_size = Vector2(256, 512)
		size = Vector2(256, 512)
		font = SystemFont.new()
		font.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "SimHei", "PingFang SC", "Noto Sans CJK SC", "Arial"])
		font.antialiasing = TextServer.FONT_ANTIALIASING_GRAY

	func _process(delta: float) -> void:
		t += delta
		_redraw_acc += delta
		if _redraw_acc >= 0.07:
			_redraw_acc = 0.0
			queue_redraw()

	func rr(rect: Rect2, col: Color, radius: int = 12) -> void:
		var sb := StyleBoxFlat.new()
		sb.bg_color = col
		sb.corner_radius_top_left = radius
		sb.corner_radius_top_right = radius
		sb.corner_radius_bottom_left = radius
		sb.corner_radius_bottom_right = radius
		sb.anti_aliasing = true
		draw_style_box(sb, rect)

	func rr_outline(rect: Rect2, col: Color, width: int, radius: int = 12) -> void:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0, 0, 0, 0)
		sb.border_color = col
		sb.set_border_width_all(width)
		sb.corner_radius_top_left = radius
		sb.corner_radius_top_right = radius
		sb.corner_radius_bottom_left = radius
		sb.corner_radius_bottom_right = radius
		sb.anti_aliasing = true
		draw_style_box(sb, rect)

	func txt(pos: Vector2, s: String, size: int, col: Color, align: int = HORIZONTAL_ALIGNMENT_LEFT, width: float = -1.0) -> void:
		draw_string(font, pos, s, align, width, size, col)

	func _draw() -> void:
		var W := 256.0
		var H := 512.0
		# wallpaper: deep navy gradient with moving aurora blobs
		for i in 24:
			var f := float(i) / 23.0
			draw_rect(Rect2(0, f * H, W, H / 23.0 + 1.0), Color(0.035, 0.055 + 0.05 * f, 0.11 + 0.07 * f))
		var blob_x: float = 190.0 + sin(t * 0.45) * 26.0
		var blob_y := 120.0 + cos(t * 0.38) * 36.0
		draw_circle(Vector2(blob_x, blob_y), 110.0, Color(accent.r, accent.g, accent.b, 0.13))
		draw_circle(Vector2(40.0 + cos(t * 0.3) * 18.0, 380.0 + sin(t * 0.42) * 24.0), 95.0, Color(0.86, 0.25, 0.42, 0.10))

		# status bar
		txt(Vector2(18, 28), "21:08", 17, Color(0.94, 0.97, 1.0, 0.92))
		# signal bars
		for i in 4:
			draw_rect(Rect2(196 + i * 6, 22 - i * 3, 4, 6 + i * 3), Color(0.9, 0.96, 1.0, 0.9))
		# battery
		rr_outline(Rect2(220, 14, 24, 11), Color(0.9, 0.96, 1.0, 0.8), 1, 3)
		rr(Rect2(222, 16, 16 + 3.0 * sin(t * 0.6), 7), accent, 2)
		# camera punch hole
		draw_circle(Vector2(128, 20), 5.0, Color(0.01, 0.015, 0.03, 0.95))

		# app header
		rr(Rect2(14, 42, 228, 64), Color(0.07, 0.11, 0.19, 0.92), 18)
		draw_circle(Vector2(44, 74), 20.0, accent)
		txt(Vector2(35, 81), "BP", 18, Color(0.02, 0.05, 0.08))
		txt(Vector2(74, 68), "战队语音 · 选人准备", 18, Color(0.94, 0.97, 1.0))
		var dots := ""
		for i in 3:
			dots += "●" if (int(t * 2.2) % 3) > i else "○"
		txt(Vector2(74, 90), "4 人在线  " + dots, 14, Color(accent.r, accent.g, accent.b, 0.95))
		# green live dot
		draw_circle(Vector2(224, 56), 5.0, Color(0.25, 0.95, 0.55, 0.6 + 0.4 * sin(t * 4.0)))

		# floating notification card
		var pulse := 0.5 + 0.5 * sin(t * 2.2)
		rr(Rect2(20, 116, 216, 46), Color(0.10, 0.16, 0.26, 0.95), 14)
		rr_outline(Rect2(20, 116, 216, 46), Color(accent.r, accent.g, accent.b, 0.35 + 0.35 * pulse), 1, 14)
		draw_circle(Vector2(42, 139), 10.0, Color(accent.r, accent.g, accent.b, 0.9))
		txt(Vector2(38, 145), "!", 17, Color(0.02, 0.05, 0.1))
		txt(Vector2(60, 136), "教练发来战术提醒", 16, Color(0.95, 0.98, 1.0))
		txt(Vector2(60, 154), "稳住节奏，按计划执行", 13, Color(0.62, 0.72, 0.86))

		# chat bubbles (scroll upward slowly, 4 messages loop)
		var scroll := fmod(t * 9.0, 110.0)
		var msgs := [
			{"me": false, "name": "园丁", "text": "我到了，准备开麦", "col": Color(0.25, 0.80, 0.62)},
			{"me": true, "name": "我", "text": "收到，先调下耳机", "col": accent},
			{"me": false, "name": "医生", "text": "这把稳住前期！", "col": Color(0.55, 0.70, 1.0)},
			{"me": false, "name": "律师", "text": "我看下对面阵容", "col": Color(0.95, 0.76, 0.36)},
			{"me": true, "name": "我", "text": "OK，马上就好", "col": accent},
		]
		var y_base := 186.0 - scroll + 110.0
		for i in msgs.size():
			var m: Dictionary = msgs[i]
			var y := y_base + i * 68.0
			if y < 170.0 or y > 404.0:
				continue
			if m["me"]:
				var w := 150.0
				rr(Rect2(238 - w, y, w, 46), Color(m["col"].r, m["col"].g, m["col"].b, 0.88), 16)
				txt(Vector2(238 - w + 14, y + 29), m["text"], 17, Color(0.02, 0.05, 0.08))
			else:
				draw_circle(Vector2(32, y + 22), 13.0, m["col"])
				txt(Vector2(24, y + 27), String(m["name"]).substr(0, 1), 14, Color(0.03, 0.05, 0.08))
				rr(Rect2(52, y, 158, 48), Color(0.11, 0.16, 0.25, 0.96), 16)
				txt(Vector2(64, y + 20), m["name"], 12, Color(m["col"].r, m["col"].g, m["col"].b, 0.95))
				txt(Vector2(64, y + 39), m["text"], 16, Color(0.92, 0.96, 1.0))

		# quick emoji/status strip
		rr(Rect2(14, 410, 228, 34), Color(0.06, 0.09, 0.16, 0.88), 12)
		var labels := ["队伍", "快捷", "表情", "战绩"]
		for i in 4:
			var bx := 18 + i * 56
			var active := (int(t / 2.0) % 4) == i
			if active:
				rr(Rect2(bx, 413, 50, 28), Color(accent.r, accent.g, accent.b, 0.26), 9)
			txt(Vector2(bx + 10, 433), labels[i], 13, Color(1, 1, 1, 0.96 if active else 0.58))

		# voice input bar with animated waveform
		rr(Rect2(14, 450, 228, 44), Color(0.10, 0.15, 0.25, 0.96), 22)
		rr_outline(Rect2(14, 450, 228, 44), Color(accent.r, accent.g, accent.b, 0.35), 1, 22)
		for i in 14:
			var bh := 4.0 + 12.0 * absf(sin(t * 6.0 + i * 0.65)) * (0.55 + 0.45 * sin(t * 1.3 + i * 0.4))
			draw_rect(Rect2(28 + i * 6.5, 472 - bh * 0.5, 3.0, bh), Color(accent.r, accent.g, accent.b, 0.92))
		txt(Vector2(128, 478), "按住说话 · 队伍频道", 14, Color(0.85, 0.92, 1.0, 0.85))
		draw_circle(Vector2(224, 472), 12.0, accent)
		draw_circle(Vector2(224, 472), 4.0, Color(0.03, 0.05, 0.08))

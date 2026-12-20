shader_type spatial;
// 手机屏幕：自发光 UI 贴图（不参与场景打光，避免被场馆灯洗白）
render_mode unshaded, cull_back, depth_draw_opaque;

uniform sampler2D screen_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform float energy = 1.3;

void fragment() {
	vec3 c = texture(screen_tex, UV).rgb;
	// 提一点对比度与饱和，让聊天卡片/图标在特写里清晰
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(vec3(l), c, 1.25);
	c = clamp(c, 0.0, 1.0);
	ALBEDO = c * energy;
}

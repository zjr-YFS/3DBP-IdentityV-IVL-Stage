shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;

// 实时大屏动画：保留原 YFS/RFS 队标贴图（u_logo），在其上叠加动态效果（流光/波浪/频谱/渐变/扫描/跑马灯）
uniform float u_time : hint_range(0.0, 100000.0) = 0.0;
uniform float u_speed : hint_range(0.0, 10.0) = 1.0;
uniform float u_mode : hint_range(0.0, 5.0) = 0.0;
uniform float u_intensity : hint_range(0.0, 4.0) = 1.0;
uniform vec3 u_a : source_color = vec3(0.15, 0.5, 1.0);
uniform vec3 u_b : source_color = vec3(1.0, 0.2, 0.4);
uniform vec3 u_c : source_color = vec3(0.2, 0.9, 0.9);
uniform sampler2D u_logo : source_color, filter_linear_mipmap, repeat_disable;
uniform float u_logo_strength : hint_range(0.0, 3.0) = 1.0;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void fragment() {
	vec2 uv = UV;
	float tt = u_time * u_speed;
	vec3 logo = texture(u_logo, uv).rgb;
	vec3 fx = vec3(0.0);
	float m = floor(u_mode + 0.5);
	if (m < 0.5) {
		// 流光：亮带沿 U 扫过
		float band = sin(uv.x * 6.28318 - tt * 2.5);
		fx = u_c * smoothstep(0.8, 1.0, band) * 1.3;
	} else if (m < 1.5) {
		// 波浪：多色正弦
		float w = sin(uv.x * 12.56637 - tt * 3.0) * 0.5 + 0.5;
		fx = mix(u_a, u_b, w) * 0.45;
	} else if (m < 2.5) {
		// 频谱：底部音频柱
		float seg = floor(uv.x * 20.0);
		float r = hash21(vec2(seg, 0.5));
		float h = 0.2 + 0.8 * (0.5 + 0.5 * sin(seg * 2.1 + tt * 2.6 + r * 6.28318));
		fx = mix(u_a, u_b, seg / 20.0) * step(uv.y, h) * 0.55;
	} else if (m < 3.5) {
		// 渐变脉冲：呼吸
		float p = 0.5 + 0.5 * sin(tt * 1.5);
		fx = mix(u_a, u_b, uv.x * 0.6 + uv.y * 0.4) * (0.15 + 0.25 * p);
	} else if (m < 4.5) {
		// 科技扫描线 + 网格
		float scan = smoothstep(0.0, 0.12, sin((uv.y * 6.0 - tt * 2.0) * 3.14159));
		float grid = max(step(0.93, fract(uv.x * 32.0)), step(0.93, fract(uv.y * 16.0)));
		fx = u_c * scan * 0.9 + u_b * grid * 0.25;
	} else {
		// 跑马灯：分段色块流动
		float seg = fract(uv.x * 10.0 - tt * 1.2);
		fx = (u_b + u_c * 0.4) * step(seg, 0.25) * 0.6;
	}
	vec3 col = logo * u_logo_strength + fx * u_intensity;
	ALBEDO = col;
	EMISSION = col;
}

shader_type spatial;
// 3DBP 场馆壳体着色器 —— 用于 "lightmap 模式"（保留引擎重打光能力）
// 贴图约定：albedo_tex = 原始颜色贴图，lightmap_tex = Blender 烘出来的纯光照图（UV2）

render_mode unshaded, cull_back, depth_draw_opaque;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D lightmap_tex : hint_default_white, filter_linear_mipmap, repeat_disable;
uniform vec4 tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float lightmap_boost : hint_range(0.0, 4.0) = 1.0;
uniform float emissive_gain : hint_range(0.0, 8.0) = 1.0;
uniform bool use_uv2 = true;

void fragment() {
	vec2 lm_uv = use_uv2 ? UV2 : UV;
	vec3 base = texture(albedo_tex, UV).rgb;
	vec3 lm = texture(lightmap_tex, lm_uv).rgb;
	// 光照已含阴影与间接光，直接乘上去就是 Blender 里的样子
	ALBEDO = base * lm * tint.rgb * lightmap_boost * emissive_gain;
}

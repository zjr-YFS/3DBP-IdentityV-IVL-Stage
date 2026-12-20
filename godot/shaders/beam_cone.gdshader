shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec4 tint : source_color = vec4(1.0, 0.78, 0.5, 1.0);
uniform float intensity = 0.30;
uniform float height = 12.0;

varying float v_h;

void vertex() {
	// CylinderMesh local +Y is the narrow end (fixture side) after the -90° X rotation
	v_h = clamp(VERTEX.y / height + 0.5, 0.0, 1.0);
}

void fragment() {
	float core = pow(clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0), 1.35);
	float fade = pow(clamp(v_h, 0.0, 1.0), 1.55);
	fade *= smoothstep(1.0, 0.94, v_h);
	ALBEDO = tint.rgb;
	ALPHA = clamp(intensity * fade * (0.18 + 0.82 * core), 0.0, 0.9);
}

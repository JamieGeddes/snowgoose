shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
// Soft round snowflake, camera-facing, for the Snowfall particles.

uniform vec4 color : source_color = vec4(1.0, 1.0, 1.0, 0.9);
uniform float near_fade = 1.2;

void vertex() {
	float s = length(MODEL_MATRIX[0].xyz);
	vec4 p = MODEL_MATRIX[3];
	// Gentle side-to-side drift, phase taken from the flake's own position.
	p.xz += vec2(sin(TIME * 1.3 + p.y * 1.7 + p.x), cos(TIME * 1.1 + p.y * 1.3 + p.z)) * 0.22;
	mat4 bb = mat4(INV_VIEW_MATRIX[0] * s, INV_VIEW_MATRIX[1] * s, INV_VIEW_MATRIX[2] * s, p);
	MODELVIEW_MATRIX = VIEW_MATRIX * bb;
}

void fragment() {
	float d = length(UV - 0.5) * 2.0;
	float a = 1.0 - smoothstep(0.35, 1.0, d);
	a *= smoothstep(near_fade * 0.4, near_fade, -VERTEX.z);
	ALBEDO = color.rgb;
	ALPHA = a * color.a * COLOR.a;
}

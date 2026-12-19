shader_type spatial;
render_mode diffuse_lambert;
// Market ground: the snow shader plus a running-bond cobble pattern where the vertex colour's
// blue channel is low (cobble amount = 1 - COLOR.b). Joints hold snow, stones vary in tone and
// a noisy edge lets snow drift over the cobbles. The pattern fades to its mean colour before it
// gets sub-pixel, so distant cobbles do not shimmer. Paths (1 - COLOR.g) work as in snow.

#include "res://src/shaders/toon_light.gdshaderinc"
#include "res://src/shaders/noise.gdshaderinc"

uniform vec3 snow_color : source_color = vec3(0.957, 0.969, 0.984);
uniform vec3 path_color : source_color = vec3(0.86, 0.885, 0.93);
uniform vec3 stone_a : source_color = vec3(0.62, 0.65, 0.72);
uniform vec3 stone_b : source_color = vec3(0.69, 0.68, 0.71);
uniform vec3 joint_color : source_color = vec3(0.83, 0.87, 0.93);
uniform vec2 stone_size = vec2(0.36, 0.26);
uniform float joint_width : hint_range(0.0, 0.3) = 0.1;
uniform float tone_variation : hint_range(0.0, 0.2) = 0.035;
uniform float sparkle_density : hint_range(0.0, 1.0) = 0.06;
uniform float sparkle_cells = 7.0;
uniform float sparkle_strength = 3.5;

varying vec3 world_pos;
// Large-scale noise is evaluated per vertex (the ground grid is 0.5 m): cheaper at 4K.
varying float dust;
varying float tone;
varying float glint;
varying vec3 glint_n;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	dust = fbm2(world_pos.xz * 0.55) - 0.5;
	tone = fbm2(world_pos.xz * 0.11) - 0.5;
}

// Signed distance to a rounded box of half size `b` and corner radius `r` (cell units).
float rbox(vec2 p, vec2 b, float r) {
	vec2 q = abs(p) - b + r;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void fragment() {
	vec2 wp = world_pos.xz;
	float path = clamp(1.0 - COLOR.g, 0.0, 1.0);
	float cob = clamp(1.0 - COLOR.b, 0.0, 1.0);
	// Snow eats into the cobbles along a ragged edge.
	float cover = smoothstep(0.42, 0.62, cob + dust * 0.55);

	vec2 p = wp / stone_size;
	float row = floor(p.y);
	p.x += fract(row * 0.5) + (hash12(vec2(row, 3.1)) - 0.5) * 0.3;
	vec2 cell = floor(p);
	vec2 f = fract(p) - 0.5;
	f += (hash22(cell + 1.3) - 0.5) * 0.06;
	float rnd = hash12(cell + 7.7);
	float sd = rbox(f, vec2(0.5 - joint_width * 0.5), 0.16 + rnd * 0.08);
	float fw = length(fwidth(p));
	float stone = 1.0 - smoothstep(-fw, fw, sd);
	vec3 sc = mix(stone_a, stone_b, rnd) * (0.95 + hash12(cell + 2.9) * 0.08);
	// Stones are lighter towards their middle: a hint of roundness without normal mapping.
	sc *= 1.0 + clamp(-sd * 1.2, 0.0, 0.12);
	vec3 cobble = mix(joint_color, sc, stone);
	// Far away: the average of stones and joints.
	vec3 mean = mix(joint_color, (stone_a + stone_b) * 0.5, 0.72);
	cobble = mix(cobble, mean, smoothstep(0.25, 0.7, fw));

	vec3 snow = mix(snow_color, path_color, path);
	snow *= 1.0 - path * (vnoise2(wp * 3.0) - 0.5) * 0.05;
	vec3 col = mix(snow, cobble, cover);
	col *= 1.0 + tone * tone_variation * 2.0;
	ALBEDO = col;
	ROUGHNESS = 0.9;
	SPECULAR = 0.15;

	vec2 g = wp * sparkle_cells + world_pos.y * 3.1;
	vec2 gc = floor(g);
	vec2 gf = fract(g);
	float h = hash12(gc);
	vec2 c = hash22(gc + 3.7) * 0.6 + 0.2;
	float d = length(gf - c);
	float gw = length(fwidth(g));
	float fade = 1.0 - smoothstep(0.08, 0.3, gw);
	glint = step(h, sparkle_density * (1.0 - path * 0.8) * (1.0 - cover)) * (1.0 - smoothstep(0.0, 0.11 + gw, d)) * fade;
	vec2 r = hash22(gc + 11.3) * 2.0 - 1.0;
	glint_n = normalize((VIEW_MATRIX * vec4(normalize(vec3(r.x, 1.6, r.y)), 0.0)).xyz);
}

void light() {
	toon_light_common(NORMAL, LIGHT, VIEW, LIGHT_COLOR, ATTENUATION, LIGHT_IS_DIRECTIONAL,
			DIFFUSE_LIGHT, SPECULAR_LIGHT);
	if (LIGHT_IS_DIRECTIONAL && glint > 0.0) {
		float lit = toon_level(NORMAL, LIGHT, ATTENUATION);
		float tw = pow(max(dot(reflect(-LIGHT, glint_n), VIEW), 0.0), 6.0);
		SPECULAR_LIGHT += LIGHT_COLOR / PI * glint * lit * tw * sparkle_strength;
	}
}

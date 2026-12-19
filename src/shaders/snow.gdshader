shader_type spatial;
render_mode diffuse_lambert;
// Snow ground: cel lit with blue shadows, faint large-scale tone drift, trodden
// paths from vertex colour (path amount = 1 - COLOR.g) and soft sun sparkles that
// fade out before they get sub-pixel, so they twinkle rather than shimmer.
// Also used for snow caps on props (Toon.apply swaps materials named "snow*").

#include "res://src/shaders/toon_light.gdshaderinc"
#include "res://src/shaders/noise.gdshaderinc"

uniform vec3 snow_color : source_color = vec3(0.957, 0.969, 0.984);
uniform vec3 path_color : source_color = vec3(0.86, 0.885, 0.93);
uniform float tone_variation : hint_range(0.0, 0.2) = 0.035;
uniform float sparkle_density : hint_range(0.0, 1.0) = 0.06;
uniform float sparkle_cells = 7.0;
uniform float sparkle_strength = 3.5;

varying vec3 world_pos;
varying float glint;
varying vec3 glint_n;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float path = clamp(1.0 - COLOR.g, 0.0, 1.0);
	vec2 wp = world_pos.xz;
	float tone = fbm2(wp * 0.11) - 0.5;
	vec3 col = mix(snow_color, path_color, path);
	col *= 1.0 + tone * tone_variation * 2.0;
	// Trodden snow has fine footprint-scale mottling.
	col *= 1.0 - path * (vnoise2(wp * 3.0) - 0.5) * 0.05;
	ALBEDO = col;
	ROUGHNESS = 0.9;
	SPECULAR = 0.15;

	vec2 g = wp * sparkle_cells + world_pos.y * 3.1;
	vec2 cell = floor(g);
	vec2 f = fract(g);
	float h = hash12(cell);
	vec2 c = hash22(cell + 3.7) * 0.6 + 0.2;
	float d = length(f - c);
	float fw = length(fwidth(g));
	float fade = 1.0 - smoothstep(0.08, 0.3, fw);
	glint = step(h, sparkle_density * (1.0 - path * 0.8)) * (1.0 - smoothstep(0.0, 0.11 + fw, d)) * fade;
	vec2 r = hash22(cell + 11.3) * 2.0 - 1.0;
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

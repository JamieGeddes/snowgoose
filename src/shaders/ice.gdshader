shader_type spatial;
render_mode diffuse_lambert;
// Pond ice: glossy cel-lit surface with depth tint patches, frosty rim, skate
// scratches around the skater's lap (lap_centre/lap_radii) and random scuffs. Reflections come from the sky and
// any ReflectionProbe; scratches roughen the surface so they read in reflections.

#include "res://src/shaders/toon_light.gdshaderinc"
#include "res://src/shaders/noise.gdshaderinc"

uniform vec3 ice_color : source_color = vec3(0.663, 0.847, 0.910);
uniform vec3 deep_color : source_color = vec3(0.48, 0.74, 0.86);
uniform vec3 frost_color : source_color = vec3(0.89, 0.95, 0.98);
uniform vec3 scratch_color : source_color = vec3(0.93, 0.97, 1.0);
uniform vec3 pond_centre = vec3(0.0);
uniform vec2 pond_radii = vec2(13.0, 10.0);
uniform vec3 lap_centre = vec3(-3.5, 0.0, 0.0);
uniform vec2 lap_radii = vec2(6.5, 5.0);
uniform float lap_width = 0.22;
uniform float roughness_base : hint_range(0.0, 1.0) = 0.12;

varying vec3 world_pos;

float line_aa(float d, float w) {
	float fw = fwidth(d);
	return 1.0 - smoothstep(w, w + fw * 1.5, d);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_pos.xz;
	vec2 q = (p - pond_centre.xz) / pond_radii;
	float e = length(q);
	float n = fbm2(p * 0.14);
	vec3 col = mix(deep_color, ice_color, smoothstep(0.35, 0.65, n + e * 0.25));
	// Pale cracks: thin bright lines along value-noise ridges, only in places.
	float ridge = abs(fbm2(p * 0.22 + 4.0) - 0.5);
	float crack = line_aa(ridge, 0.0035) * smoothstep(0.58, 0.72, vnoise2(p * 0.25 + 9.0));
	// Frosty rim and drifts.
	float frost = smoothstep(0.8, 1.0, e + (n - 0.5) * 0.25);
	frost = max(frost, smoothstep(0.64, 0.74, fbm2(p * 0.35 + 21.0)) * 0.7);
	// Skate scratches: broken concentric ellipses around the lap. Fine lines fade to
	// an even pale tint before they get thinner than a pixel, so they never moire.
	float el = length((p - lap_centre.xz) / lap_radii);
	float band = 1.0 - smoothstep(lap_width * 0.6, lap_width, abs(el - 1.0));
	float rv = el * 30.0 + vnoise2(p * 0.8) * 1.5;
	float rfw = fwidth(rv);
	float rings = abs(fract(rv) - 0.5);
	float ring_fade = 1.0 - smoothstep(0.08, 0.3, rfw);
	float skate = mix(0.12, line_aa(rings, 0.035) * smoothstep(0.35, 0.6, vnoise2(p * 1.3 + 2.0)), ring_fade) * band;
	// Random straight scuffs, faded the same way.
	vec2 g = p * 0.7;
	vec2 cell = floor(g);
	vec2 f = fract(g) - 0.5;
	float a = hash12(cell) * 6.2832;
	vec2 dir = vec2(cos(a), sin(a));
	float along = abs(dot(f, dir));
	float across = abs(dot(f, vec2(-dir.y, dir.x)));
	float scuff_fade = 1.0 - smoothstep(0.03, 0.1, length(fwidth(g)));
	float scuff = line_aa(across, 0.006) * (1.0 - smoothstep(0.2, 0.35, along)) * step(0.6, hash12(cell + 5.0)) * scuff_fade;
	float scratches = max(skate * 0.7, scuff * 0.5);
	crack *= 0.55;
	col = mix(col, scratch_color, max(scratches, crack));
	col = mix(col, frost_color, frost);
	ALBEDO = col;
	ROUGHNESS = mix(roughness_base, 0.55, max(scratches, frost));
	SPECULAR = mix(0.5, 0.2, frost);
}

void light() {
	toon_light_common(NORMAL, LIGHT, VIEW, LIGHT_COLOR, ATTENUATION, LIGHT_IS_DIRECTIONAL,
			DIFFUSE_LIGHT, SPECULAR_LIGHT);
}

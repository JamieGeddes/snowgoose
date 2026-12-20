// Shared cel lighting for the toon, snow and ice shaders.
// Two soft-edged bands from the sun (lit / half-lit) over a tinted shadow fill,
// crisp received shadows, optional rim and toon specular. Omni/spot lights get
// a simple banded falloff so lamp pools read as clean shapes.

uniform vec3 shadow_tint : source_color = vec3(0.75, 0.8, 0.98);
uniform float shadow_fill : hint_range(0.0, 1.0) = 0.55;
uniform float band_softness : hint_range(0.001, 0.25) = 0.035;
uniform float terminator : hint_range(-0.5, 0.5) = 0.0;
uniform float half_band_at : hint_range(0.0, 1.0) = 0.38;
uniform float half_band_level : hint_range(0.0, 1.0) = 0.8;
uniform float rim_amount : hint_range(0.0, 1.0) = 0.18;
uniform float rim_width : hint_range(0.0, 1.0) = 0.32;
uniform float specular_amount : hint_range(0.0, 2.0) = 0.0;
uniform float specular_size : hint_range(0.0, 1.0) = 0.12;

// Ambient light for the Compatibility renderer (the web build), set by WinterEnvironment;
// zero on Forward+. Compatibility draws a shadow-casting sun as a second pass that is added
// to the first in sRGB space, so engine ambient plus sun comes out roughly twice as bright.
// There the engine's ambient is switched off and added here, inside the sun's own pass.
global uniform vec3 toon_ambient;

// Compatibility converts `source_color` uniforms to linear only where they feed ALBEDO or
// EMISSION, so a colour used as light has to be converted by hand there.
vec3 toon_linear(vec3 c) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
#else
	return c;
#endif
}

float toon_step(float edge, float x) {
	return smoothstep(edge - band_softness, edge + band_softness, x);
}

// Returns the banded light level 0..1 (0 = in shadow) for the current light.
float toon_level(vec3 n, vec3 l, float attenuation) {
	float ndl = dot(n, l);
	float lit = toon_step(terminator, ndl);
	// Crisp up filtered shadow edges without stair-stepping them.
	float sh = smoothstep(0.05, 0.95, attenuation);
	lit *= sh;
	return lit * mix(half_band_level, 1.0, toon_step(half_band_at, ndl));
}

void toon_light_common(vec3 n, vec3 l, vec3 v, vec3 light_color, float attenuation, bool directional,
		inout vec3 diffuse_light, inout vec3 specular_light) {
	vec3 lc = light_color / PI;
	if (directional) {
		float level = toon_level(n, l, attenuation);
		diffuse_light += lc * mix(toon_linear(shadow_tint) * shadow_fill, vec3(1.0), level) + toon_ambient;
		float rim = smoothstep(1.0 - rim_width, 1.0 - rim_width + 0.08, 1.0 - max(dot(n, v), 0.0));
		specular_light += lc * rim * rim_amount * level;
		if (specular_amount > 0.0) {
			float nh = max(dot(n, normalize(l + v)), 0.0);
			float spec = smoothstep(1.0 - specular_size * 0.1 - 0.004, 1.0 - specular_size * 0.1 + 0.004, nh);
			specular_light += lc * spec * specular_amount * level;
		}
	} else {
		// Lamps: attenuation already has distance falloff; band it into a soft-edged pool.
		float ndl = max(dot(n, l), 0.0);
		float a = ndl * attenuation;
		float pool = smoothstep(0.02, 0.12, a) * 0.6 + smoothstep(0.25, 0.4, a) * 0.4;
		diffuse_light += lc * pool;
	}
}

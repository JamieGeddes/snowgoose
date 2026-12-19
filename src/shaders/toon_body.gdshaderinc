// Body of the toon shader, shared by toon.gdshader and toon_felt.gdshader.
#include "res://src/shaders/toon_light.gdshaderinc"

uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_texture = false;
uniform vec3 uv1_scale = vec3(1.0);
uniform vec3 uv1_offset = vec3(0.0);
uniform vec3 emission : source_color = vec3(0.0);
uniform float emission_energy = 0.0;
#ifdef FELT
uniform float felt_strength : hint_range(0.0, 0.5) = 0.13;
uniform float felt_scale = 90.0;
varying vec3 obj_pos;
varying vec3 obj_normal;

float hash31(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash31(i), hash31(i + vec3(1, 0, 0)), f.x),
			mix(hash31(i + vec3(0, 1, 0)), hash31(i + vec3(1, 1, 0)), f.x), f.y),
			mix(mix(hash31(i + vec3(0, 0, 1)), hash31(i + vec3(1, 0, 1)), f.x),
			mix(hash31(i + vec3(0, 1, 1)), hash31(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}
#endif

void vertex() {
	UV = UV * uv1_scale.xy + uv1_offset.xy;
#ifdef FELT
	obj_pos = VERTEX;
	obj_normal = NORMAL;
#endif
}

void fragment() {
	vec3 col = albedo.rgb;
	if (use_texture) {
		col *= texture(albedo_texture, UV).rgb;
	}
#ifdef FELT
	// Matted fibres: stretched fine noise plus a soft blotchy layer, faded out
	// before it gets smaller than a couple of pixels so it never shimmers.
	vec3 p = obj_pos * felt_scale;
	float fine = vnoise(p * vec3(1.0, 3.5, 1.0)) * 0.6 + vnoise(p * vec3(3.1, 1.0, 2.7)) * 0.4;
	float blot = vnoise(obj_pos * felt_scale * 0.18);
	float fade = 1.0 - smoothstep(0.35, 1.2, length(fwidth(p)));
	float n = mix(0.5, fine, fade) * 0.65 + blot * 0.35;
	col *= 1.0 + (n - 0.5) * 2.0 * felt_strength;
#endif
	ALBEDO = col;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	EMISSION = emission * emission_energy;
}

void light() {
	toon_light_common(NORMAL, LIGHT, VIEW, LIGHT_COLOR, ATTENUATION, LIGHT_IS_DIRECTIONAL,
			DIFFUSE_LIGHT, SPECULAR_LIGHT);
#ifdef FELT
	// Felt has a soft fuzzy sheen at grazing angles.
	if (LIGHT_IS_DIRECTIONAL) {
		float fuzz = pow(1.0 - max(dot(NORMAL, VIEW), 0.0), 3.0);
		SPECULAR_LIGHT += LIGHT_COLOR / PI * fuzz * 0.12 * ALBEDO;
	}
#endif
}

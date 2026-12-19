shader_type sky;
// Bright winter sky: soft gradient, warm low sun with a halo, flat cel clouds.
// No TIME use, so radiance is baked once rather than every frame.

uniform vec3 zenith_color : source_color = vec3(0.47, 0.73, 0.91);
uniform vec3 horizon_color : source_color = vec3(0.84, 0.93, 0.98);
uniform vec3 ground_color : source_color = vec3(0.88, 0.92, 0.97);
uniform vec3 sun_color : source_color = vec3(1.0, 0.95, 0.82);
uniform float sun_size = 0.035;
uniform float halo = 0.35;
uniform vec3 cloud_color : source_color = vec3(1.0, 1.0, 1.0);
uniform vec3 cloud_shade : source_color = vec3(0.78, 0.86, 0.95);
uniform float cloud_cover : hint_range(0.0, 1.0) = 0.42;
uniform sampler2D cloud_noise : filter_linear_mipmap, repeat_enable;

void sky() {
	vec3 d = EYEDIR;
	float h = d.y;
	vec3 col = mix(horizon_color, zenith_color, smoothstep(0.0, 0.55, h));
	col = mix(col, ground_color, smoothstep(0.0, -0.08, h));
	float sun_dot = LIGHT0_ENABLED ? dot(d, LIGHT0_DIRECTION) : -1.0;
	if (h > -0.02) {
		vec2 uv = d.xz / (h + 0.12) * 0.18;
		float n = texture(cloud_noise, uv).r;
		float n2 = texture(cloud_noise, uv + vec2(0.012, 0.02)).r;
		float edge = 1.0 - cloud_cover;
		float c = smoothstep(edge, edge + 0.03, n) * smoothstep(0.0, 0.12, h);
		float lit = smoothstep(edge + 0.02, edge + 0.05, n2);
		vec3 cc = mix(cloud_color, cloud_shade, lit);
		cc += sun_color * 0.25 * pow(max(sun_dot, 0.0), 8.0);
		col = mix(col, cc, c);
	}
	if (LIGHT0_ENABLED && !AT_CUBEMAP_PASS) {
		float ang = acos(clamp(sun_dot, -1.0, 1.0));
		col = mix(col, sun_color * 1.6, 1.0 - smoothstep(sun_size * 0.85, sun_size, ang));
	}
	col += sun_color * halo * pow(max(sun_dot, 0.0), 24.0);
	COLOR = col;
}

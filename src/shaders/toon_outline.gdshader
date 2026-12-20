shader_type spatial;
render_mode unshaded, cull_front, depth_draw_opaque, shadows_disabled;
// Inverted-hull ink outline, used as next_pass of the toon material.
// The hull is pushed out along the normal by a fixed number of pixels' worth of
// distance at the vertex depth (set at 1080p, scaled with viewport height so it
// matches on a 4K TV), and capped in world units so distant small props get
// thinner lines rather than ink blobs.
// If the mesh carries smoothed normals in CUSTOM0 (w = 1; Toon.apply() adds them
// to meshes with hard edges) the hull follows those, so it never splits.
// The hull is collapsed in orthographic passes (directional shadow maps) so it
// never casts or self-shadows. Gameplay cameras must therefore be perspective.
// (PROJECTION_MATRIX[1][1] is negative on some backends, hence the abs().)

uniform vec4 outline_color : source_color = vec4(0.149, 0.133, 0.169, 1.0);
uniform float width_px : hint_range(0.0, 8.0) = 3.0;
uniform float max_world_width : hint_range(0.0, 0.2) = 0.035;

void vertex() {
	if (PROJECTION_MATRIX[3][3] > 0.5) {
		VERTEX = vec3(0.0);
	} else {
		// A mesh without CUSTOM0 reads (0, 0, 0, 1) on OpenGL, hence the length test.
		vec3 n = CUSTOM0.w > 0.5 && dot(CUSTOM0.xyz, CUSTOM0.xyz) > 0.25 ? normalize(CUSTOM0.xyz) : NORMAL;
		float depth = max(-(MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z, 0.05);
		float world_per_px = 2.0 * depth / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
		float w = min(width_px * VIEWPORT_SIZE.y / 1080.0 * world_per_px, max_world_width);
		float scale = max(length(MODEL_MATRIX[0].xyz), 1e-4);
		VERTEX += n * (w / scale);
	}
}

void fragment() {
	ALBEDO = outline_color.rgb;
}

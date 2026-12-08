shader_type spatial;
render_mode cull_front, unshaded;

// Resolution-aware inverted-hull anime outline that stays crisp in narrow desktop pet windows.

uniform vec4 outline_color : source_color = vec4(0.14, 0.11, 0.18, 1.0);
uniform float outline_width_mm : hint_range(0.0, 6.0) = 1.15;
uniform float distance_scale : hint_range(0.0, 2.0) = 0.65;

void vertex() {
	vec4 clip_pos = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	float cam_dist = max(clip_pos.w, 0.25);
	// Gently scale thickness down in compact viewports (< 720px) so lines stay delicate around eyes/hands
	float vp_scale = clamp(VIEWPORT_SIZE.y / 720.0, 0.52, 1.15);
	float world_off = (outline_width_mm * 0.001) * mix(1.0, cam_dist * 0.55, distance_scale) * vp_scale;
	VERTEX += normalize(NORMAL) * world_off;
}

void fragment() {
	ALBEDO = outline_color.rgb;
	ALPHA = outline_color.a;
}

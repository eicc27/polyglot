shader_type spatial;
render_mode cull_disabled, ambient_light_disabled, diffuse_lambert, specular_schlick_ggx;

// Character-agnostic wallpaper-proof stylized anime/toon shader for narrow pet viewports.
// Runs identically on Godot Mobile Vulkan, Forward+ Vulkan, and OpenGL Compatibility.
// Uses ambient_light_disabled + single calibrated key light for consistent cel-shaded color
// without over-exposing pale skin or blowing out highlights.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform vec4 albedo_color : source_color = vec4(1.0);
uniform float normal_scale : hint_range(0.0, 2.0) = 0.55;
uniform float alpha_scissor : hint_range(0.0, 1.0) = 0.0;

uniform vec3 shadow_tint : source_color = vec3(0.76, 0.72, 0.83);
uniform float shadow_threshold : hint_range(-0.5, 0.5) = 0.02;
uniform float shadow_softness : hint_range(0.01, 0.45) = 0.16;
uniform float exposure_gain : hint_range(0.5, 1.3) = 0.94;

uniform float spec_strength : hint_range(0.0, 1.5) = 0.22;
uniform float spec_gloss : hint_range(4.0, 128.0) = 32.0;

uniform vec3 rim_color : source_color = vec3(0.92, 0.96, 1.0);
uniform float rim_strength : hint_range(0.0, 1.2) = 0.28;
uniform float rim_power : hint_range(1.5, 8.0) = 3.4;

// Optional dynamic cheek blush (driven by headpat / poke / shy reactions)
uniform bool is_face = false;
uniform bool is_eye = false;
uniform vec3 face_center_local = vec3(0.0, 1.35, 0.0);
uniform float blush_strength : hint_range(0.0, 1.0) = 0.0;
uniform vec3 blush_color : source_color = vec3(0.98, 0.44, 0.52);

varying float v_blush_mask;

void vertex() {
	v_blush_mask = 0.0;
	if (is_face) {
		vec3 rel = VERTEX - face_center_local;
		float front_w = smoothstep(0.25, 0.75, NORMAL.z);
		float side_w = exp(-pow((abs(rel.x) - 0.036) / 0.022, 2.0));
		float height_w = exp(-pow((rel.y + 0.014) / 0.020, 2.0));
		v_blush_mask = clamp(front_w * side_w * height_w, 0.0, 1.0);
	}
}

void fragment() {
	vec4 tex = texture(albedo_tex, UV) * albedo_color;
	if (alpha_scissor > 0.001 && tex.a < alpha_scissor) {
		discard;
	}
	vec3 base_col = tex.rgb;
	if (is_face && blush_strength > 0.001) {
		// Combine texture cheek mask (when alpha carries a cheek mask) with geometric cheek fallback
		float mask = max(v_blush_mask, smoothstep(0.35, 0.95, tex.a) * step(UV.y, 0.84) * v_blush_mask);
		base_col = mix(base_col, blush_color, clamp(mask * blush_strength * 0.58, 0.0, 0.75));
	}
	vec3 orm = texture(orm_tex, UV).rgb;
	ALBEDO = base_col;
	ROUGHNESS = clamp(orm.g, 0.22, 0.95);
	METALLIC = clamp(orm.b, 0.0, 0.80);
	AO = mix(1.0, orm.r, 0.40);
	if (normal_scale > 0.001 && !is_face && !is_eye) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
		NORMAL_MAP_DEPTH = normal_scale;
	}
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float atten = ATTENUATION;
	if (is_eye) {
		DIFFUSE_LIGHT += (ALBEDO * LIGHT_COLOR * (0.90 + 0.10 * max(ndl, 0.0)) * atten * exposure_gain) / PI;
	} else {
		float band = smoothstep(shadow_threshold - shadow_softness, shadow_threshold + shadow_softness, ndl * atten);
		vec3 lit_col = mix(ALBEDO * shadow_tint, ALBEDO, band);
		DIFFUSE_LIGHT += (lit_col * LIGHT_COLOR * exposure_gain) / PI;

		if (spec_strength > 0.001 && !is_face) {
			vec3 h = normalize(LIGHT + VIEW);
			float ndh = max(dot(NORMAL, h), 0.0);
			float spec_val = pow(ndh, spec_gloss) * spec_strength * (1.0 - ROUGHNESS * 0.55) * band;
			SPECULAR_LIGHT += (LIGHT_COLOR * spec_val) / PI;
		}
	}

	// Crisp wallpaper-proof Fresnel rim light (separates silhouette cleanly on dark & light desktops)
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), rim_power);
	float rim_mask = smoothstep(-0.35, 0.55, ndl);
	SPECULAR_LIGHT += (rim_color * fres * rim_strength * (0.45 + 0.55 * rim_mask) * atten);
}

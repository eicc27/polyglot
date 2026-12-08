shader_type spatial;
render_mode cull_disabled, ambient_light_disabled, diffuse_lambert, specular_schlick_ggx;

// Character-agnostic wallpaper-proof anime/cel shader for crisp desktop pet rendering.
// Eliminates cheap plastic Blinn-Phong sheen on matte skin/cloth:
//   - Face: flat-wrap anime cel shading (zero harsh nose/cheek polygon shadows) + cheek blush
//   - Hair: anisotropic Kajiya-Kay angel-ring sheen along hair strands
//   - Cloth/Skin: matte velvet cel-shading with warm SSS terminator band; metallic specular ONLY where metallic > 0.25
//   - Eyes: clean luminous iris shading
//   - Anisotropic texture sampling keeps fine embroidery & lashes razor-sharp at compact sizes

uniform sampler2D albedo_tex : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_orm_tex = false;

uniform vec4 albedo_color : source_color = vec4(1.0);
uniform float normal_scale : hint_range(0.0, 2.0) = 0.50;
uniform float alpha_scissor : hint_range(0.0, 1.0) = 0.0;

uniform vec3 shadow_tint : source_color = vec3(0.79, 0.75, 0.85);
uniform vec3 sss_border_tint : source_color = vec3(1.04, 0.94, 0.92);
uniform float shadow_threshold : hint_range(-0.5, 0.5) = 0.04;
uniform float shadow_softness : hint_range(0.01, 0.45) = 0.09;
uniform float exposure_gain : hint_range(0.5, 1.4) = 0.98;

uniform float metal_spec_strength : hint_range(0.0, 1.5) = 0.65;
uniform float hair_spec_strength : hint_range(0.0, 1.0) = 0.30;

uniform vec3 rim_color : source_color = vec3(0.95, 0.97, 1.0);
uniform float rim_strength : hint_range(0.0, 1.0) = 0.20;
uniform float rim_power : hint_range(2.0, 8.0) = 4.2;

uniform bool is_face = false;
uniform bool is_eye = false;
uniform bool is_hair = false;
uniform vec3 face_center_local = vec3(0.0, 1.35, 0.0);
uniform float blush_strength : hint_range(0.0, 1.0) = 0.0;
uniform vec3 blush_color : source_color = vec3(0.98, 0.44, 0.52);

varying float v_blush_mask;
varying vec3 v_tangent_v;
varying vec3 v_bitangent_v;

void vertex() {
	v_blush_mask = 0.0;
	if (is_face) {
		vec3 rel = VERTEX - face_center_local;
		float front_w = smoothstep(0.22, 0.72, NORMAL.z);
		float side_w = exp(-pow((abs(rel.x) - 0.036) / 0.024, 2.0));
		float height_w = exp(-pow((rel.y + 0.012) / 0.022, 2.0));
		v_blush_mask = clamp(front_w * side_w * height_w, 0.0, 1.0);
	}
	v_tangent_v = normalize((MODELVIEW_MATRIX * vec4(TANGENT, 0.0)).xyz);
	v_bitangent_v = normalize((MODELVIEW_MATRIX * vec4(BINORMAL, 0.0)).xyz);
}

void fragment() {
	vec4 tex = texture(albedo_tex, UV) * albedo_color;
	if (alpha_scissor > 0.001 && tex.a < alpha_scissor) {
		discard;
	}
	vec3 base_col = tex.rgb;
	if (is_face && blush_strength > 0.001) {
		float mask = max(v_blush_mask, smoothstep(0.35, 0.95, tex.a) * step(UV.y, 0.84) * v_blush_mask);
		base_col = mix(base_col, blush_color, clamp(mask * blush_strength * 0.58, 0.0, 0.72));
	}
	vec3 orm = use_orm_tex ? texture(orm_tex, UV).rgb : vec3(1.0, 0.78, 0.0);
	// Subtle baked AO adds crisp garment & hair depth without muddying skin
	float ao_val = is_face || is_eye ? 1.0 : mix(1.0, orm.r, 0.38);
	ALBEDO = base_col * ao_val;
	ROUGHNESS = clamp(orm.g, 0.18, 0.96);
	METALLIC = clamp(orm.b, 0.0, 0.95);
	if (normal_scale > 0.001 && !is_face && !is_eye) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
		NORMAL_MAP_DEPTH = normal_scale;
	}
}

void light() {
	vec3 n = normalize(NORMAL);
	vec3 v = normalize(VIEW);
	vec3 l = normalize(LIGHT);
	float ndl = dot(n, l);
	float atten = ATTENUATION;

	if (is_eye) {
		// Luminous, vivid anime irises (no harsh shadow bands across eyeballs)
		vec3 col = ALBEDO * (0.94 + 0.06 * max(ndl, 0.0)) * exposure_gain;
		DIFFUSE_LIGHT += col * LIGHT_COLOR * atten;
	} else if (is_face) {
		// Flat-wrap anime face cel shading: avoids harsh polygon shadows along the nose bridge
		float wrap_ndl = ndl * 0.45 + 0.55;
		float band = smoothstep(0.34, 0.56, wrap_ndl * atten);
		vec3 lit_col = mix(ALBEDO * shadow_tint, ALBEDO, band);
		DIFFUSE_LIGHT += lit_col * LIGHT_COLOR * exposure_gain;
	} else {
		// Crisp 2-tone cel ramp with subtle warm SSS glow along the terminator edge
		float band = smoothstep(shadow_threshold - shadow_softness, shadow_threshold + shadow_softness, ndl * atten);
		float term_glow = exp(-pow((ndl * atten - shadow_threshold) / max(shadow_softness * 1.4, 0.06), 2.0));
		vec3 lit_col = mix(ALBEDO * shadow_tint, ALBEDO, band);
		lit_col *= mix(vec3(1.0), sss_border_tint, term_glow * 0.35);
		DIFFUSE_LIGHT += lit_col * LIGHT_COLOR * exposure_gain;

		if (is_hair && hair_spec_strength > 0.001) {
			// Anisotropic Kajiya-Kay anime hair angel-ring highlight (zero plastic sphere blob!)
			vec3 h = normalize(l + v);
			vec3 t_strand = normalize(v_bitangent_v + n * 0.22);
			float tdh = dot(t_strand, h);
			float sin_th = sqrt(max(0.0, 1.0 - tdh * tdh));
			float aniso = smoothstep(0.84, 0.96, pow(sin_th, 14.0)) * band;
			SPECULAR_LIGHT += mix(ALBEDO, vec3(1.0), 0.55) * LIGHT_COLOR * aniso * hair_spec_strength;
		} else if (METALLIC > 0.22 && metal_spec_strength > 0.001) {
			// Crisp specular ONLY on actual metallic hardware (gold clasps, buckles, chains)
			vec3 h = normalize(l + v);
			float ndh = max(dot(n, h), 0.0);
			float gloss = mix(24.0, 96.0, 1.0 - ROUGHNESS);
			float spec_v = pow(ndh, gloss) * metal_spec_strength * METALLIC * band;
			SPECULAR_LIGHT += mix(vec3(1.0), ALBEDO, 0.5) * LIGHT_COLOR * spec_v;
		}
	}

	// Clean narrow Fresnel rim light (separates silhouette on both dark & white wallpapers without plastic sheen)
	float fres = pow(1.0 - clamp(dot(n, v), 0.0, 1.0), rim_power);
	float rim_mask = smoothstep(-0.20, 0.60, ndl);
	SPECULAR_LIGHT += rim_color * fres * rim_strength * (0.35 + 0.65 * rim_mask) * atten;
}

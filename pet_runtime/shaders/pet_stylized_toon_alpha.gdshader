shader_type spatial;
render_mode cull_disabled, ambient_light_disabled, depth_prepass_alpha, diffuse_lambert, specular_schlick_ggx;

// Translucent / alpha-blended variant of the pet stylized toon shader (sheer cloth, veil, glass).

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform vec4 albedo_color : source_color = vec4(1.0);
uniform float normal_scale : hint_range(0.0, 2.0) = 0.50;
uniform vec3 shadow_tint : source_color = vec3(0.76, 0.72, 0.83);
uniform float shadow_threshold : hint_range(-0.5, 0.5) = 0.02;
uniform float shadow_softness : hint_range(0.01, 0.45) = 0.16;
uniform float exposure_gain : hint_range(0.5, 1.3) = 0.94;
uniform float spec_strength : hint_range(0.0, 1.5) = 0.20;
uniform float spec_gloss : hint_range(4.0, 128.0) = 28.0;
uniform vec3 rim_color : source_color = vec3(0.92, 0.96, 1.0);
uniform float rim_strength : hint_range(0.0, 1.2) = 0.26;
uniform float rim_power : hint_range(1.5, 8.0) = 3.4;

void fragment() {
	vec4 tex = texture(albedo_tex, UV) * albedo_color;
	if (tex.a < 0.04) {
		discard;
	}
	vec3 orm = texture(orm_tex, UV).rgb;
	ALBEDO = tex.rgb;
	ALPHA = tex.a;
	ROUGHNESS = clamp(orm.g, 0.22, 0.95);
	METALLIC = clamp(orm.b, 0.0, 0.80);
	if (normal_scale > 0.001) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
		NORMAL_MAP_DEPTH = normal_scale;
	}
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float atten = ATTENUATION;
	float band = smoothstep(shadow_threshold - shadow_softness, shadow_threshold + shadow_softness, ndl * atten);
	vec3 lit_col = mix(ALBEDO * shadow_tint, ALBEDO, band);
	DIFFUSE_LIGHT += (lit_col * LIGHT_COLOR * exposure_gain) / PI;
	if (spec_strength > 0.001) {
		vec3 h = normalize(LIGHT + VIEW);
		float spec_val = pow(max(dot(NORMAL, h), 0.0), spec_gloss) * spec_strength * (1.0 - ROUGHNESS * 0.55) * band;
		SPECULAR_LIGHT += (LIGHT_COLOR * spec_val) / PI;
	}
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), rim_power);
	SPECULAR_LIGHT += rim_color * fres * rim_strength * (0.45 + 0.55 * smoothstep(-0.35, 0.55, ndl)) * atten;
}

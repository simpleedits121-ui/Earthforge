shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform float wind_strength = 0.06;
uniform float wind_speed = 1.35;
uniform float sway_base = 0.18;
uniform float sway_height_scale = 0.55;
uniform vec3 fallback_tint : source_color = vec3(0.16, 0.28, 0.11);
uniform float roughness = 0.9;

varying vec3 v_tint;
varying float v_ao;

void vertex() {
	// Per-instance colour is passed through INSTANCE_CUSTOM so one cached material
	// shades every MultiMesh canopy, shrub and grass blade with one draw call.
	vec3 custom = INSTANCE_CUSTOM.rgb;
	float has_custom = step(0.001, custom.r + custom.g + custom.b);
	v_tint = mix(fallback_tint, custom, has_custom);

	vec3 origin = MODEL_MATRIX[3].xyz;
	float sway_weight = clamp(VERTEX.y * sway_height_scale + sway_base, 0.0, 1.0);
	float phase = origin.x * 0.33 + origin.z * 0.27;
	float gust = sin(TIME * wind_speed + phase) * 0.65 + sin(TIME * wind_speed * 2.17 + phase * 1.63) * 0.35;
	float cross_gust = cos(TIME * wind_speed * 0.73 + phase * 1.21);
	VERTEX.x += gust * wind_strength * sway_weight;
	VERTEX.z += cross_gust * wind_strength * 0.45 * sway_weight;
	v_ao = clamp(VERTEX.y * 0.45 + 0.62, 0.55, 1.0);
}

void fragment() {
	ALBEDO = v_tint * v_ao;
	ROUGHNESS = roughness;
	SPECULAR = 0.18;
}

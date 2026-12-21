shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 rock_dark : source_color = vec3(0.090, 0.085, 0.080);
uniform vec3 rock_light : source_color = vec3(0.265, 0.240, 0.205);
uniform vec3 damp_tint : source_color = vec3(0.070, 0.105, 0.085);

varying vec3 v_world_pos;
varying vec3 v_world_normal;

float hash31(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.71, 0.113, 0.419));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float value_noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = hash31(i);
	float n100 = hash31(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash31(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash31(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash31(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash31(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash31(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash31(i + vec3(1.0, 1.0, 1.0));
	float x00 = mix(n000, n100, f.x);
	float x10 = mix(n010, n110, f.x);
	float x01 = mix(n001, n101, f.x);
	float x11 = mix(n011, n111, f.x);
	return mix(mix(x00, x10, f.y), mix(x01, x11, f.y), f.z);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	vec3 wn = normalize(v_world_normal);
	float coarse = value_noise3(v_world_pos * 0.28);
	float fine = value_noise3(v_world_pos * 1.45 + vec3(5.3, 1.7, 9.1));
	float strata = sin(v_world_pos.y * 2.1 + coarse * 5.5) * 0.5 + 0.5;
	float mix_value = clamp(coarse * 0.62 + fine * 0.38, 0.0, 1.0);
	vec3 color = mix(rock_dark, rock_light, mix_value);
	color *= 0.80 + strata * 0.30;
	// Damp mineral streaks on upward-facing ledges.
	float damp = smoothstep(0.15, 0.70, wn.y) * (0.35 + fine * 0.30);
	color = mix(color, damp_tint, clamp(damp, 0.0, 0.55));
	ALBEDO = color;
	ROUGHNESS = 0.93;
	SPECULAR = 0.2;
}

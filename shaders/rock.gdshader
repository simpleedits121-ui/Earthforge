shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 rock_dark : source_color = vec3(0.155, 0.155, 0.145);
uniform vec3 rock_light : source_color = vec3(0.420, 0.405, 0.370);
uniform vec3 lichen_tint : source_color = vec3(0.255, 0.305, 0.165);

varying vec3 v_world_pos;
varying vec3 v_world_normal;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	vec3 wn = normalize(v_world_normal);
	vec3 tri_pos = v_world_pos * 0.9;
	float n1 = value_noise(tri_pos.xy + tri_pos.z * 0.37);
	float n2 = value_noise(tri_pos.zy * 1.9 + vec2(4.3, 8.1));
	float tone = clamp(n1 * 0.6 + n2 * 0.4, 0.0, 1.0);
	vec3 color = mix(rock_dark, rock_light, tone);
	// Sparse lichen on upward-facing surfaces.
	float lichen = smoothstep(0.35, 0.85, wn.y) * smoothstep(0.50, 0.78, n1 * 0.7 + n2 * 0.3);
	color = mix(color, lichen_tint, lichen * 0.42);
	ALBEDO = color * (0.90 + n2 * 0.18);
	ROUGHNESS = 0.90;
	SPECULAR = 0.22;
}

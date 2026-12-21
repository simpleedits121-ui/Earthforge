shader_type spatial;
render_mode cull_back, depth_draw_never, diffuse_burley, specular_schlick_ggx;

uniform vec3 deep_color : source_color = vec3(0.030, 0.135, 0.155);
uniform vec3 shallow_color : source_color = vec3(0.135, 0.330, 0.315);
uniform vec3 foam_color : source_color = vec3(0.78, 0.83, 0.78);
uniform vec3 glint_color : source_color = vec3(0.98, 0.89, 0.72);
uniform float wave_amplitude = 0.03;

varying vec3 v_world_pos;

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
	vec4 world = MODEL_MATRIX * vec4(VERTEX, 1.0);
	v_world_pos = world.xyz;
	// Gentle animated swell; samples are world-space so tiles meet seamlessly.
	float swell = sin(v_world_pos.x * 0.42 + TIME * 1.1) * 0.6 + cos(v_world_pos.z * 0.31 - TIME * 0.85) * 0.4;
	VERTEX.y += swell * wave_amplitude;
}

void fragment() {
	// UV.x spans bank-to-bank (0 at either bank, 1 at the river centre).
	// UV.y is world distance along the river so flow detail never depends on chunk size.
	float across = clamp(UV.x, 0.0, 1.0);
	float bank = smoothstep(0.0, 0.24, across) * smoothstep(1.0, 0.76, across);
	float flow_y = UV.y;

	float n1 = value_noise(v_world_pos.xz * vec2(0.42, 0.20) + vec2(0.0, -TIME * 0.22));
	float n2 = value_noise(v_world_pos.xz * vec2(1.15, 0.58) + vec2(TIME * 0.05, -TIME * 0.38 + flow_y * 0.0));
	float ripple = n1 * 0.62 + n2 * 0.38;

	vec3 body = mix(shallow_color, deep_color, bank * (0.70 + ripple * 0.25));
	float foam_band = (1.0 - bank) * smoothstep(0.30, 0.72, ripple + (1.0 - bank) * 0.35);
	float glint = smoothstep(0.70, 0.90, ripple) * (0.35 + bank * 0.65);

	ALBEDO = mix(body, foam_color, foam_band * 0.42);
	ALBEDO = mix(ALBEDO, glint_color, glint * 0.38);
	ALPHA = clamp(0.80 + bank * 0.14 + foam_band * 0.06, 0.0, 1.0);
	ROUGHNESS = clamp(0.12 + foam_band * 0.36, 0.08, 0.6);
	METALLIC = 0.05;
	SPECULAR = 0.55;
}

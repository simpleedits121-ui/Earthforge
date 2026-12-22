shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 grass_deep : source_color = vec3(0.075, 0.145, 0.060);
uniform vec3 grass_sun : source_color = vec3(0.255, 0.300, 0.120);
uniform vec3 soil_dark : source_color = vec3(0.150, 0.105, 0.070);
uniform vec3 soil_warm : source_color = vec3(0.320, 0.225, 0.130);
uniform vec3 rock_dark : source_color = vec3(0.185, 0.180, 0.165);
uniform vec3 rock_light : source_color = vec3(0.430, 0.405, 0.350);
uniform float rock_slope_start = 0.26;
uniform float rock_slope_end = 0.58;
uniform float high_rock_start = 13.0;
uniform float high_rock_end = 21.0;

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying float v_vertex_shade;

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
	// Normal matrix is unnecessary for uniformly scaled terrain (scale is always 1).
	v_world_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
	v_vertex_shade = COLOR.r;
}

void fragment() {
	vec3 wn = normalize(v_world_normal);
	float slope = 1.0 - clamp(wn.y, 0.0, 1.0);

	// World-space sampling keeps material patches continuous across region borders
	// and independent of each chunk's local origin.
	float macro = value_noise(v_world_pos.xz * 0.032);
	float broad = value_noise(v_world_pos.xz * 0.011 + vec2(31.7, 9.2));
	float mid = value_noise(v_world_pos.xz * 0.19 + vec2(7.3, 3.1));
	float fine = value_noise(v_world_pos.xz * 1.85 + vec2(11.7, 5.9));
	float micro = value_noise(v_world_pos.xz * 4.6 + vec2(19.1, 3.7));
	float detail = value_noise(v_world_pos.xz * 0.075 + vec2(43.2, 17.8));

	// Rock exposure: steep slopes and exposed high ridges, broken up organically.
	float slope_rock = smoothstep(rock_slope_start, rock_slope_end, slope + (mid - 0.5) * 0.14);
	float altitude_rock = smoothstep(high_rock_start, high_rock_end, v_world_pos.y + (macro - 0.5) * 5.0);
	float rock_mask = clamp(max(slope_rock, altitude_rock * (0.55 + mid * 0.45)), 0.0, 1.0);

	// Soil appears in drier clearings and along the transition into rocky slopes.
	float soil_patch = smoothstep(0.52, 0.78, macro * 0.55 + mid * 0.45);
	float soil_mask = clamp(soil_patch * 0.55 + smoothstep(0.14, 0.34, slope) * 0.65, 0.0, 1.0);

	vec3 grass_mix = mix(grass_deep, grass_sun, smoothstep(0.2, 0.82, broad * 0.6 + macro * 0.4));
	grass_mix *= 0.78 + fine * 0.34 + micro * 0.10 + (mid - 0.5) * 0.12;

	vec3 soil = mix(soil_dark, soil_warm, clamp(mid * 0.65 + broad * 0.35, 0.0, 1.0));
	soil *= 0.78 + fine * 0.34 + micro * 0.10;

	vec3 rock = mix(rock_dark, rock_light, clamp(mid * 0.55 + fine * 0.45, 0.0, 1.0));
	// Horizontal strata and fracture darkening suggest layered cliff rock.
	float strata = sin(v_world_pos.y * 2.35 + broad * 4.0 + v_world_pos.x * 0.17) * 0.5 + 0.5;
	float fracture = smoothstep(0.62, 0.92, value_noise(v_world_pos.xy * 0.55 + v_world_pos.zz * 0.7));
	rock *= 0.84 + strata * 0.26;
	rock *= 1.0 - fracture * 0.22;
	rock *= 0.84 + detail * 0.20 + micro * 0.08;

	vec3 albedo = mix(grass_mix, soil, soil_mask * 0.82);
	albedo = mix(albedo, rock, rock_mask);

	// Subtle baked macro shading from vertex colours (valleys darker, crests lighter).
	albedo *= clamp(0.72 + 0.34 * v_vertex_shade, 0.62, 1.08);
	albedo *= 0.93 + fine * 0.11;

	ALBEDO = albedo;
	ROUGHNESS = clamp(mix(0.96, 0.76, rock_mask) - fine * 0.045 + micro * 0.025, 0.68, 1.0);
	SPECULAR = mix(0.16, 0.28, rock_mask);
}

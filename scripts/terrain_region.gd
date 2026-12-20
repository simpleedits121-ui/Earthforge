extends Node3D
class_name EarthforgeTerrainRegion
## Deterministic, independently generated terrain tile. Repeated props use MultiMesh.

const GRID := 24
const TREE_COUNT := 18
const ROCK_COUNT := 8
var foliage_density := 0.75
var region_size := 64.0
var world_seed := 481516
var coord := Vector2i.ZERO
var lod_level := 0
var _surface_root: Node3D
var terrain_edits: Dictionary = {}

static func _hash_noise_seed(x: float, z: float, seed_value: int, salt: float) -> float:
	var v := sin((x + float(seed_value % 997)) * 0.071 + salt) * cos((z - float(seed_value % 613)) * 0.063 - salt * 0.7)
	var r := sin((x + z) * 0.019 + salt * 2.1)
	return v * 0.68 + r * 0.32

static func _height_seed(x: float, z: float, seed_value: int, edits: Dictionary = {}) -> float:
	var broad := sin(x * 0.021 + float(seed_value % 31)) * 4.2 + cos(z * 0.026) * 3.6
	var ridge := sin((x + z * 0.52) * 0.043) * cos(z * 0.033) * 5.8
	var detail := _hash_noise_seed(x, z, seed_value, 1.7) * 1.05
	var valley := exp(-pow((x + 22.0 + sin(z * 0.018) * 2.8) / 13.0, 2.0)) * 2.2
	var height := broad + ridge + detail - valley
	# Sparse radial excavation deltas lower the surface without regenerating base terrain.
	for value in edits.values():
		if not value is Dictionary:
			continue
		var center := Vector2.ZERO
		if value.has("center_x") and value.has("center_z"):
			center = Vector2(float(value["center_x"]), float(value["center_z"]))
		elif value.get("center", null) is Vector2:
			center = value["center"]
		var radius := maxf(0.1, float(value.get("radius", 1.0)))
		var depth := maxf(0.0, float(value.get("depth", 0.0)))
		var distance := Vector2(x, z).distance_to(center)
		if distance < radius:
			var falloff := 1.0 - smoothstep(0.0, radius, distance)
			height -= depth * falloff
	return height

# Worker-thread safe: only deterministic numeric/packed-array work. No Nodes or RenderingServer calls.
static func generate_surface_data(size: float, seed_value: int, region_coord: Vector2i, grid: int = GRID, edits: Dictionary = {}) -> Dictionary:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	grid = maxi(4, grid)
	var step := size / float(grid)
	for z in range(grid + 1):
		for x in range(grid + 1):
			var wx := float(region_coord.x) * size + float(x) * step
			var wz := float(region_coord.y) * size + float(z) * step
			var h := _height_seed(wx, wz, seed_value, edits)
			var hx := _height_seed(wx + 0.2, wz, seed_value, edits)
			var hz := _height_seed(wx, wz + 0.2, seed_value, edits)
			vertices.append(Vector3(float(x) * step, h, float(z) * step))
			normals.append(Vector3(-(hx - h) / 0.2, 1.0, -(hz - h) / 0.2).normalized())
			var color := Color(0.19, 0.30, 0.16)
			if h > 8.0:
				color = Color(0.39, 0.39, 0.34)
			elif h > 4.0:
				color = Color(0.28, 0.35, 0.20)
			colors.append(color)
			uvs.append(Vector2(float(x) / grid * 8.0, float(z) / grid * 8.0))
	for z in range(grid):
		for x in range(grid):
			var a := z * (grid + 1) + x
			var b := a + 1
			var c := a + grid + 1
			var d := c + 1
			indices.append_array(PackedInt32Array([a, c, b, b, c, d]))
	return {"vertices": vertices, "normals": normals, "colors": colors, "uvs": uvs, "indices": indices, "grid": grid}

func build(size: float, seed_value: int, region_coord: Vector2i) -> void:
	# Compatibility entry point: build through the same deterministic data path
	# used by streamed regions. The removed _build_surface() is not required.
	var data := generate_surface_data(size, seed_value, region_coord, GRID)
	build_from_surface_data(size, seed_value, region_coord, data, 0)
	build_extras()

func build_from_surface_data(size: float, seed_value: int, region_coord: Vector2i, data: Dictionary, lod_level: int = 0, edits: Dictionary = {}) -> void:
	region_size = size
	world_seed = seed_value
	coord = region_coord
	self.lod_level = clampi(lod_level, 0, 3)
	terrain_edits = edits.duplicate(true)
	position = Vector3(coord.x * region_size, 0.0, coord.y * region_size)
	if is_instance_valid(_surface_root):
		_surface_root.queue_free()
	_surface_root = Node3D.new()
	_surface_root.name = "SurfaceRoot"
	add_child(_surface_root)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = data["vertices"]
	arrays[Mesh.ARRAY_NORMAL] = data["normals"]
	arrays[Mesh.ARRAY_COLOR] = data["colors"]
	arrays[Mesh.ARRAY_TEX_UV] = data["uvs"]
	arrays[Mesh.ARRAY_INDEX] = data["indices"]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var surface := MeshInstance3D.new()
	surface.mesh = mesh
	var material := ShaderMaterial.new()
	material.shader = _terrain_shader()
	surface.material_override = material
	_surface_root.add_child(surface)
	var body := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	collision.shape = mesh.create_trimesh_shape()
	body.add_child(collision)
	_surface_root.add_child(body)
	# Vertical skirts hide small cracks where adjacent regions use different LOD grids.
	var grid := int(data.get("grid", GRID))
	var vertices: PackedVector3Array = data["vertices"]
	var edges: Array[PackedVector3Array] = []
	var north := PackedVector3Array()
	var south := PackedVector3Array()
	var west := PackedVector3Array()
	var east := PackedVector3Array()
	for i in range(grid + 1):
		north.append(vertices[i])
		south.append(vertices[grid * (grid + 1) + i])
		west.append(vertices[i * (grid + 1)])
		east.append(vertices[i * (grid + 1) + grid])
	edges.append_array([north, south, west, east])
	for edge in edges:
		var skirt_data := EarthforgeTerrainLOD.build_edge_skirts(edge)
		var skirt_arrays := []
		skirt_arrays.resize(Mesh.ARRAY_MAX)
		skirt_arrays[Mesh.ARRAY_VERTEX] = skirt_data["vertices"]
		skirt_arrays[Mesh.ARRAY_INDEX] = skirt_data["indices"]
		var skirt_mesh := ArrayMesh.new()
		skirt_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, skirt_arrays)
		var skirt_node := MeshInstance3D.new()
		skirt_node.mesh = skirt_mesh
		skirt_node.material_override = material
		_surface_root.add_child(skirt_node)


func rebuild_surface_from_data(data: Dictionary, new_lod_level: int, edits: Dictionary = {}) -> void:
	# Replace only terrain surface/collision/skirt nodes; preserve cave, water and props.
	if data.is_empty():
		return
	build_from_surface_data(region_size, world_seed, coord, data, new_lod_level, edits)

func set_foliage_density(value: float) -> void:
	foliage_density = clampf(value, 0.0, 1.0)

func build_extras() -> void:
	_build_water()
	_build_props()

func _hash_noise(x: float, z: float, salt: float) -> float:
	return _hash_noise_seed(x, z, world_seed, salt)

func height_at(x: float, z: float) -> float:
	return _height_seed(x, z, world_seed, terrain_edits)

func _build_water() -> void:
	# Build only rows intersecting this tile. Never assume the river spans the
	# entire tile: it may enter or leave through either side.
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var previous_base := -1
	var previous_row := -2
	for i in range(GRID + 1):
		var local_z := float(i) * region_size / float(GRID)
		var world_z := float(coord.y) * region_size + local_z
		var center_x := -22.0 + sin(world_z * 0.018) * 2.8
		var left_world := center_x - 5.5
		var right_world := center_x + 5.5
		var tile_left := float(coord.x) * region_size
		var tile_right := tile_left + region_size
		if right_world < tile_left or left_world > tile_right:
			previous_base = -1
			previous_row = -2
			continue
		var lx := clampf(left_world - tile_left, 0.0, region_size)
		var rx := clampf(right_world - tile_left, 0.0, region_size)
		var base := vertices.size()
		vertices.append(Vector3(lx, height_at(left_world, world_z) + 0.28, local_z))
		vertices.append(Vector3(rx, height_at(right_world, world_z) + 0.28, local_z))
		uvs.append(Vector2(0.0, float(i) / GRID))
		uvs.append(Vector2(1.0, float(i) / GRID))
		if previous_base >= 0 and previous_row == i - 1:
			indices.append_array(PackedInt32Array([
				previous_base, base, previous_base + 1,
				previous_base + 1, base, base + 1
			]))
		previous_base = base
		previous_row = i
	if vertices.is_empty() or indices.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var water_mesh := ArrayMesh.new()
	water_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var water := MeshInstance3D.new()
	water.mesh = water_mesh
	var material := ShaderMaterial.new()
	material.shader = _water_shader()
	water.material_override = material
	add_child(water)

func _build_props() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(coord.x, coord.y, world_seed))
	var tree_count := maxi(4, roundi(float(TREE_COUNT) * foliage_density))
	var rock_count := maxi(3, roundi(float(ROCK_COUNT) * maxf(0.65, foliage_density)))
	var grass_count := maxi(28, roundi(96.0 * foliage_density))
	var shrub_count := maxi(5, roundi(14.0 * foliage_density))
	var tree_positions: Array[Vector3] = []
	var tree_scales: Array[float] = []
	for i in range(tree_count):
		var x := rng.randf_range(3.0, region_size - 3.0)
		var z := rng.randf_range(3.0, region_size - 3.0)
		var wx := float(coord.x) * region_size + x
		var wz := float(coord.y) * region_size + z
		tree_positions.append(Vector3(x, height_at(wx, wz), z))
		tree_scales.append(rng.randf_range(0.78, 1.28))
	# One batched trunk draw and one batched, three-lobed canopy draw per region.
	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.14
	trunk_mesh.bottom_radius = 0.24
	trunk_mesh.height = 3.5
	var trunks := MultiMeshInstance3D.new()
	var trunk_mm := MultiMesh.new()
	trunk_mm.transform_format = MultiMesh.TRANSFORM_3D
	trunk_mm.mesh = trunk_mesh
	trunk_mm.instance_count = tree_count
	for i in range(tree_count):
		var p := tree_positions[i]
		var s := tree_scales[i]
		trunk_mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(s, s, s)), Vector3(p.x, p.y + 1.72 * s, p.z)))
	trunks.multimesh = trunk_mm
	trunks.material_override = _material(Color(0.19, 0.105, 0.055))
	add_child(trunks)
	var crown_mesh := SphereMesh.new()
	crown_mesh.radius = 1.18
	crown_mesh.height = 2.15
	var crowns := MultiMeshInstance3D.new()
	var crown_mm := MultiMesh.new()
	crown_mm.transform_format = MultiMesh.TRANSFORM_3D
	crown_mm.mesh = crown_mesh
	crown_mm.instance_count = tree_count * 3
	var leaf_colors := [Color(0.075, 0.20, 0.085), Color(0.12, 0.27, 0.105), Color(0.18, 0.32, 0.13)]
	for i in range(tree_count):
		var p := tree_positions[i]
		var s := tree_scales[i]
		var base_y := p.y + 3.15 * s
		var side := rng.randf_range(0.48, 0.66) * s
		var offsets := [Vector3(0.0, 0.30, 0.0), Vector3(-side, -0.12, side * 0.35), Vector3(side, -0.08, -side * 0.30)]
		for j in range(3):
			var offset: Vector3 = offsets[j]
			var crown_scale := Vector3(s * rng.randf_range(0.78, 1.05), s * rng.randf_range(0.92, 1.25), s * rng.randf_range(0.78, 1.05))
			var index := i * 3 + j
			crown_mm.set_instance_transform(index, Transform3D(Basis.from_scale(crown_scale), Vector3(p.x, base_y, p.z) + offset))
	crowns.multimesh = crown_mm
	crowns.material_override = _foliage_shader(leaf_colors[1], 0.035)
	add_child(crowns)
	var rock_mesh := SphereMesh.new()
	rock_mesh.radius = 0.72
	rock_mesh.height = 0.92
	var rocks := MultiMeshInstance3D.new()
	var rock_mm := MultiMesh.new()
	rock_mm.transform_format = MultiMesh.TRANSFORM_3D
	rock_mm.mesh = rock_mesh
	rock_mm.instance_count = rock_count
	for i in range(rock_count):
		var x := rng.randf_range(2.0, region_size - 2.0)
		var z := rng.randf_range(2.0, region_size - 2.0)
		var y := height_at(float(coord.x) * region_size + x, float(coord.y) * region_size + z)
		var scale := rng.randf_range(0.65, 1.35)
		rock_mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(scale * 1.35, scale * 0.78, scale)), Vector3(x, y + 0.28, z)))
	rocks.multimesh = rock_mm
	rocks.material_override = _material(Color(0.31, 0.32, 0.29))
	add_child(rocks)
	var grass_mesh := PrismMesh.new()
	grass_mesh.size = Vector3(0.13, 0.48, 0.13)
	var grass_root := MultiMeshInstance3D.new()
	var grass_mm := MultiMesh.new()
	grass_mm.transform_format = MultiMesh.TRANSFORM_3D
	grass_mm.mesh = grass_mesh
	grass_mm.instance_count = grass_count
	for i in range(grass_count):
		var x := rng.randf_range(1.0, region_size - 1.0)
		var z := rng.randf_range(1.0, region_size - 1.0)
		var wx := float(coord.x) * region_size + x
		var wz := float(coord.y) * region_size + z
		var scale := rng.randf_range(0.55, 1.35)
		var rotation := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(scale, scale, scale))
		grass_mm.set_instance_transform(i, Transform3D(rotation, Vector3(x, height_at(wx, wz) + 0.20 * scale, z)))
	grass_root.multimesh = grass_mm
	grass_root.material_override = _foliage_shader(Color(0.18, 0.31, 0.10), 0.075)
	add_child(grass_root)
	var shrub_mesh := SphereMesh.new()
	shrub_mesh.radius = 0.56
	shrub_mesh.height = 0.76
	var shrubs := MultiMeshInstance3D.new()
	var shrub_mm := MultiMesh.new()
	shrub_mm.transform_format = MultiMesh.TRANSFORM_3D
	shrub_mm.mesh = shrub_mesh
	shrub_mm.instance_count = shrub_count
	for i in range(shrub_count):
		var x := rng.randf_range(2.0, region_size - 2.0)
		var z := rng.randf_range(2.0, region_size - 2.0)
		var wx := float(coord.x) * region_size + x
		var wz := float(coord.y) * region_size + z
		var scale := rng.randf_range(0.7, 1.35)
		shrub_mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(scale, scale * 0.82, scale)), Vector3(x, height_at(wx, wz) + 0.34 * scale, z)))
	shrubs.multimesh = shrub_mm
	shrubs.material_override = _foliage_shader(Color(0.10, 0.22, 0.075), 0.035)
	add_child(shrubs)

func _foliage_shader(tint: Color, strength: float) -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode cull_disabled;
uniform vec4 tint : source_color = vec4(0.2,0.35,0.15,1.0);
uniform float wind_strength = 0.05;
void vertex() {
	float height_factor = max(VERTEX.y + 0.5, 0.0);
	float gust = sin(TIME * 1.35 + VERTEX.x * 1.7 + VERTEX.z * 1.2);
	VERTEX.x += gust * height_factor * wind_strength;
	VERTEX.z += cos(TIME * 0.82 + VERTEX.x * 1.1) * height_factor * wind_strength * 0.42;
}
void fragment() {
	ALBEDO = tint.rgb;
	ROUGHNESS = 0.88;
}
"""
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("tint", tint)
	material.set_shader_parameter("wind_strength", strength)
	return material

func _terrain_shader() -> Shader:
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode world_vertex_coords, cull_disabled;
varying vec3 world_pos;
float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}
float noise2(vec2 p) {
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
	world_pos = VERTEX;
}
void fragment() {
	float macro = noise2(world_pos.xz * 0.075);
	float detail = noise2(world_pos.xz * 0.42);
	float slope = 1.0 - clamp(dot(normalize(NORMAL), vec3(0.0, 1.0, 0.0)), 0.0, 1.0);
	float altitude = smoothstep(6.0, 15.0, world_pos.y);
	vec3 deep_grass = vec3(0.075, 0.17, 0.065);
	vec3 sun_grass = vec3(0.20, 0.29, 0.105);
	vec3 dry_soil = vec3(0.27, 0.20, 0.12);
	vec3 rock = vec3(0.32, 0.32, 0.29);
	vec3 grass = mix(deep_grass, sun_grass, smoothstep(0.18, 0.82, macro * 0.68 + detail * 0.32));
	vec3 ground = mix(dry_soil, grass, smoothstep(-1.5, 2.5, world_pos.y));
	ground = mix(ground, rock, smoothstep(0.22, 0.62, slope) * 0.82);
	ground = mix(ground, rock * 0.92, altitude * 0.45);
	ground *= 0.90 + detail * 0.18;
	ALBEDO = ground;
	ROUGHNESS = 0.96;
}
"""
	return shader

func _water_shader() -> Shader:
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;
uniform vec3 deep_color : source_color = vec3(0.025,0.16,0.22);
uniform vec3 shallow_color : source_color = vec3(0.12,0.39,0.43);
varying vec3 world_pos;
void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
	VERTEX.y += sin(VERTEX.x * 0.48 + TIME * 1.25) * 0.035;
	VERTEX.y += cos(VERTEX.z * 0.31 + TIME * 0.85) * 0.025;
}
void fragment() {
	float wave = sin(world_pos.x * 0.34 + TIME * 1.1) * cos(world_pos.z * 0.27 - TIME * 0.72);
	float glint = smoothstep(0.78,0.98,wave);
	ALBEDO = mix(deep_color, shallow_color, 0.42 + wave * 0.12);
	ALBEDO = mix(ALBEDO, vec3(0.52,0.72,0.70), glint * 0.32);
	ROUGHNESS = 0.19;
	METALLIC = 0.08;
}
"""
	return shader

func _material(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.94
	return m

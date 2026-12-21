extends RefCounted
class_name EarthforgeGraphicsAssets
## Shared, cached graphics resources for terrain, water, caves, vegetation and rocks.
## Materials and meshes are created once and reused by every streamed region to keep
## draw state changes and memory bounded on mobile GPUs.

const TERRAIN_SHADER := "res://shaders/terrain.gdshader"
const WATER_SHADER := "res://shaders/water.gdshader"
const CAVE_SHADER := "res://shaders/cave.gdshader"
const FOLIAGE_SHADER := "res://shaders/foliage.gdshader"
const ROCK_SHADER := "res://shaders/rock.gdshader"

static var _shaders: Dictionary = {}
static var _materials: Dictionary = {}
static var _meshes: Dictionary = {}

static func _load_shader(path: String) -> Shader:
	if _shaders.has(path):
		return _shaders[path]
	var resource = load(path)
	if resource is Shader:
		_shaders[path] = resource
		return resource
	push_error("EARTHFORGE: missing shader resource %s" % path)
	return null

static func _shader_material(key: String, path: String) -> ShaderMaterial:
	if _materials.has(key):
		return _materials[key]
	var material := ShaderMaterial.new()
	material.shader = _load_shader(path)
	_materials[key] = material
	return material

static func terrain_material() -> ShaderMaterial:
	return _shader_material("terrain", TERRAIN_SHADER)

static func water_material() -> ShaderMaterial:
	return _shader_material("water", WATER_SHADER)

static func cave_material() -> ShaderMaterial:
	return _shader_material("cave", CAVE_SHADER)

static func foliage_material() -> ShaderMaterial:
	return _shader_material("foliage", FOLIAGE_SHADER)

static func rock_material() -> ShaderMaterial:
	return _shader_material("rock", ROCK_SHADER)

static func bark_material() -> StandardMaterial3D:
	if _materials.has("bark"):
		return _materials["bark"]
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.165, 0.105, 0.066)
	material.roughness = 0.96
	material.cull_mode = BaseMaterial3D.CULL_BACK
	_materials["bark"] = material
	return material

static func _finalize_mesh(vertices: PackedVector3Array, normals: PackedVector3Array, uvs: PackedVector2Array, indices: PackedInt32Array) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

static func trunk_mesh() -> ArrayMesh:
	if _meshes.has("trunk"):
		return _meshes["trunk"]
	# Low-poly tapered, slightly bent trunk with a root flare; centred vertically
	# on its midpoint so tree placement offsets remain unchanged.
	var sides := 7
	var ring_y := [-1.70, -1.18, -0.15, 0.95, 1.70]
	var ring_r := [0.40, 0.29, 0.24, 0.20, 0.12]
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for r in range(ring_y.size()):
		var y: float = ring_y[r]
		var radius: float = ring_r[r]
		var bend := Vector3(sin((y + 1.7) * 0.95) * 0.055, 0.0, cos((y + 1.7) * 0.72) * 0.045)
		for i in range(sides):
			var phi := TAU * float(i) / float(sides)
			var radial := Vector3(cos(phi), 0.0, sin(phi))
			var flare := 1.0 + 0.24 * sin(phi * 3.0 + 0.8) if r == 0 else 1.0
			vertices.append(bend + Vector3(radial.x * radius * flare, y, radial.z * radius * flare))
			normals.append(Vector3(radial.x, 0.16, radial.z).normalized())
			uvs.append(Vector2(float(i) / float(sides), float(r) / float(ring_y.size() - 1)))
	for r in range(ring_y.size() - 1):
		for i in range(sides):
			var next_i := (i + 1) % sides
			var a := r * sides + i
			var b := r * sides + next_i
			var c := (r + 1) * sides + i
			var d := (r + 1) * sides + next_i
			# Rings run bottom to top; this order faces outward.
			indices.append_array(PackedInt32Array([a, b, c, b, d, c]))
	var mesh := _finalize_mesh(vertices, normals, uvs, indices)
	_meshes["trunk"] = mesh
	return mesh

static func canopy_mesh() -> ArrayMesh:
	if _meshes.has("canopy"):
		return _meshes["canopy"]
	# Lumpy low-poly foliage lobe (also reused for shrubs). Perturbing a sphere's
	# radius breaks the primitive silhouette while staying a single cached mesh.
	var rings := 4
	var segments := 8
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for j in range(rings + 1):
		var theta := PI * float(j) / float(rings)
		for i in range(segments):
			var phi := TAU * float(i) / float(segments)
			var dir := Vector3(sin(theta) * cos(phi), cos(theta), sin(theta) * sin(phi))
			var bump := 1.0 + 0.13 * sin(dir.x * 3.3 + dir.z * 2.1 + 0.5) + 0.10 * cos(dir.y * 4.2 - dir.x * 1.7) + 0.06 * sin(phi * 3.0)
			var point := Vector3(dir.x, dir.y * 0.80, dir.z) * (0.92 * bump)
			if point.y < 0.0:
				point.y *= 0.90
			vertices.append(point)
			normals.append(dir.normalized())
			uvs.append(Vector2(float(i) / float(segments), float(j) / float(rings)))
	for j in range(rings):
		for i in range(segments):
			var next_i := (i + 1) % segments
			var a := j * segments + i
			var b := j * segments + next_i
			var c := (j + 1) * segments + i
			var d := (j + 1) * segments + next_i
			if j > 0:
				indices.append_array(PackedInt32Array([a, c, b]))
			if j < rings - 1:
				indices.append_array(PackedInt32Array([b, c, d]))
	var mesh := _finalize_mesh(vertices, normals, uvs, indices)
	_meshes["canopy"] = mesh
	return mesh

static func conifer_mesh() -> ArrayMesh:
	if _meshes.has("conifer"):
		return _meshes["conifer"]
	# Irregular drooping conifer tier with a closed underside; tiers are stacked
	# per tree by the region prop builder.
	var segments := 7
	# Rings 0-2 form the outer skirt; ring 3 duplicates the rim just inside/under it
	# so the closed underside gets its own downward normals instead of sharing the
	# sunlit outer-rim normals.
	var ring_y := [1.30, 0.32, -1.10, -1.03, -0.97, -0.88]
	var ring_r := [0.03, 0.55, 1.12, 1.02, 0.58, 0.04]
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for r in range(ring_y.size()):
		var y: float = ring_y[r]
		var radius: float = ring_r[r]
		for i in range(segments):
			var phi := TAU * float(i) / float(segments)
			var radial := Vector3(cos(phi), 0.0, sin(phi))
			var local_y := y
			var local_r := radius
			if r == 2 or r == 3:
				local_r *= 1.0 + 0.10 * sin(phi * 3.0 + 0.6) + 0.06 * cos(phi * 5.0 - 0.4)
				local_y += 0.09 * sin(phi * 4.0 + 0.3)
				if r == 3:
					local_r *= 0.90
					local_y += 0.07
			elif r == 1:
				local_r *= 1.0 + 0.07 * sin(phi * 3.0 + 1.4)
			vertices.append(Vector3(radial.x * local_r, local_y, radial.z * local_r))
			if r >= 3:
				normals.append(Vector3(-radial.x * 0.35, -1.0, -radial.z * 0.35).normalized())
			else:
				normals.append(Vector3(radial.x, 0.62, radial.z).normalized())
			uvs.append(Vector2(float(i) / float(segments), float(r) / float(ring_y.size() - 1)))
	for r in range(ring_y.size() - 1):
		if r == 2:
			# Hidden seam between the outer rim and the inset underside rim.
			continue
		for i in range(segments):
			var next_i := (i + 1) % segments
			var a := r * segments + i
			var b := r * segments + next_i
			var c := (r + 1) * segments + i
			var d := (r + 1) * segments + next_i
			# Top-to-bottom rings; this order faces outward (and downward beneath the tier).
			indices.append_array(PackedInt32Array([a, c, b, b, c, d]))
	var mesh := _finalize_mesh(vertices, normals, uvs, indices)
	_meshes["conifer"] = mesh
	return mesh

static func grass_mesh() -> ArrayMesh:
	if _meshes.has("grass"):
		return _meshes["grass"]
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var blade_count := 3
	for blade in range(blade_count):
		var angle := float(blade) * PI / float(blade_count)
		var dir := Vector3(cos(angle), 0.0, sin(angle))
		var side := Vector3(-dir.z, 0.0, dir.x) * 0.085
		var bend := dir * 0.11
		var base := vertices.size()
		# Each blade is a tapered quad whose origin sits on the ground.
		vertices.append(-side)
		vertices.append(side)
		vertices.append(side * 0.42 + Vector3(0.0, 0.36, 0.0) + bend * 0.45)
		vertices.append(-side * 0.42 + Vector3(0.0, 0.36, 0.0) + bend * 0.45)
		vertices.append(side * 0.10 + Vector3(0.0, 0.60, 0.0) + bend)
		vertices.append(-side * 0.10 + Vector3(0.0, 0.60, 0.0) + bend)
		for _i in range(6):
			normals.append(Vector3.UP)
		uvs.append(Vector2(0.0, 0.0))
		uvs.append(Vector2(1.0, 0.0))
		uvs.append(Vector2(1.0, 0.6))
		uvs.append(Vector2(0.0, 0.6))
		uvs.append(Vector2(1.0, 1.0))
		uvs.append(Vector2(0.0, 1.0))
		indices.append_array(PackedInt32Array([base, base + 1, base + 2, base, base + 2, base + 3, base + 3, base + 2, base + 4, base + 3, base + 4, base + 5]))
	var mesh := _finalize_mesh(vertices, normals, uvs, indices)
	_meshes["grass"] = mesh
	return mesh

static func rock_mesh() -> ArrayMesh:
	if _meshes.has("rock"):
		return _meshes["rock"]
	var rings := 6
	var segments := 9
	var radius := 0.78
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for j in range(rings + 1):
		var theta := PI * float(j) / float(rings)
		for i in range(segments):
			var phi := TAU * float(i) / float(segments)
			var dir := Vector3(sin(theta) * cos(phi), cos(theta), sin(theta) * sin(phi))
			# Deterministic low-frequency deformation keeps every rock the same shared mesh.
			var displacement := 1.0 + 0.20 * sin(dir.x * 3.1 + 0.7) * cos(dir.z * 2.7 - 0.4) + 0.11 * sin(dir.y * 4.3 + dir.x * 2.1)
			var point := dir * radius * displacement
			if point.y < -0.30:
				point.y = -0.30 + (point.y + 0.30) * 0.30
			vertices.append(point)
			normals.append(dir.normalized())
			uvs.append(Vector2(float(i) / float(segments), float(j) / float(rings)))
	for j in range(rings):
		for i in range(segments):
			var next_i := (i + 1) % segments
			var a := j * segments + i
			var b := j * segments + next_i
			var c := (j + 1) * segments + i
			var d := (j + 1) * segments + next_i
			if j > 0:
				indices.append_array(PackedInt32Array([a, c, b]))
			if j < rings - 1:
				indices.append_array(PackedInt32Array([b, c, d]))
	var mesh := _finalize_mesh(vertices, normals, uvs, indices)
	_meshes["rock"] = mesh
	return mesh

static func preload_all() -> bool:
	var ok := true
	for path in [TERRAIN_SHADER, WATER_SHADER, CAVE_SHADER, FOLIAGE_SHADER, ROCK_SHADER]:
		if _load_shader(path) == null:
			ok = false
	for material in [terrain_material(), water_material(), cave_material(), foliage_material(), rock_material()]:
		if material == null or material.shader == null:
			ok = false
	for mesh in [trunk_mesh(), canopy_mesh(), conifer_mesh(), grass_mesh(), rock_mesh()]:
		if mesh == null:
			ok = false
	return ok

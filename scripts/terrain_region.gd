extends Node3D
class_name EarthforgeTerrainRegion
## Deterministic, independently generated terrain tile.
## Surface, collision, skirts, water and batched vegetation are rebuilt atomically
## from pure worker-safe data so streamed regions never expose stale geometry.

const GRID := 24
const TREE_COUNT := 18
const ROCK_COUNT := 8
const RIVER_HALF_WIDTH := 5.5
const RIVER_BANK_BLEND := 7.5
const WATER_OVERHANG := 0.7
const SKIRT_NORMAL_EPSILON := 0.35

# Eight unit gradient directions for cheap deterministic gradient noise.
const GRADIENTS := [
	Vector2(1.0, 0.0), Vector2(0.70710678, 0.70710678), Vector2(0.0, 1.0), Vector2(-0.70710678, 0.70710678),
	Vector2(-1.0, 0.0), Vector2(-0.70710678, -0.70710678), Vector2(0.0, -1.0), Vector2(0.70710678, -0.70710678)
]

var foliage_density := 0.75
var region_size := 64.0
var world_seed := 481516
var coord := Vector2i.ZERO
var lod_level := 0
var _surface_root: Node3D
var _extras_root: Node3D
var _water_node: MeshInstance3D
var terrain_edits: Dictionary = {}

static func river_center_x(z: float) -> float:
	return -22.0 + sin(z * 0.018) * 2.8

static func river_level(z: float) -> float:
	return 0.9 + sin(z * 0.021) * 0.35 + sin(z * 0.047 + 1.3) * 0.18

static func biome_at(wx: float, wz: float, seed_value: int) -> String:
	if absf(wx - river_center_x(wz)) <= RIVER_HALF_WIDTH + 3.5:
		return "RIVERBANK"
	var elevation := _height_base(wx, wz, seed_value)
	if elevation >= 15.5:
		return "ALPINE"
	if elevation >= 10.5:
		return "HIGHLANDS"
	var grove := _fbm(wx * 0.018, wz * 0.018, seed_value, 2, 73.0) * 1.5 + 0.48
	if grove >= 0.42:
		return "FOREST"
	return "MEADOW"

static func ambient_celsius_for_biome(biome: String, season_index: int, daylight: float, weather_index: int) -> float:
	var base := 16.0
	match season_index:
		0: base = 15.0 # Spring
		1: base = 24.0 # Summer
		2: base = 12.0 # Autumn
		3: base = 2.0  # Winter
	match biome:
		"RIVERBANK": base -= 1.5
		"FOREST": base -= 1.0
		"HIGHLANDS": base -= 4.5
		"ALPINE": base -= 9.0
	base += lerpf(-6.5, 4.5, clampf(daylight, 0.0, 1.0))
	match weather_index:
		1: base -= 1.5 # Overcast
		2: base -= 4.0 # Rain
		3: base -= 2.5 # Fog
	return base

static func _hash_noise_seed(x: float, z: float, seed_value: int, salt: float) -> float:
	var v := sin((x + float(seed_value % 997)) * 0.071 + salt) * cos((z - float(seed_value % 613)) * 0.063 - salt * 0.7)
	var r := sin((x + z) * 0.019 + salt * 2.1)
	return v * 0.68 + r * 0.32

static func _hash01(ix: int, iz: int, seed_value: int, salt: float) -> float:
	var value := sin(float(ix) * 127.1 + float(iz) * 311.7 + float(seed_value % 100003) * 0.137 + salt * 19.19) * 43758.5453
	return value - floor(value)

static func _gradient(ix: int, iz: int, seed_value: int, salt: float) -> Vector2:
	var index := clampi(int(_hash01(ix, iz, seed_value, salt) * 7.999), 0, GRADIENTS.size() - 1)
	return GRADIENTS[index]

## Smooth gradient noise in roughly [-0.7, 0.7]. Deterministic for a seed.
static func _noise2(x: float, z: float, seed_value: int, salt: float = 0.0) -> float:
	var ix := floori(x)
	var iz := floori(z)
	var fx := x - float(ix)
	var fz := z - float(iz)
	var u := fx * fx * fx * (fx * (fx * 6.0 - 15.0) + 10.0)
	var v := fz * fz * fz * (fz * (fz * 6.0 - 15.0) + 10.0)
	var n00 := _gradient(ix, iz, seed_value, salt).dot(Vector2(fx, fz))
	var n10 := _gradient(ix + 1, iz, seed_value, salt).dot(Vector2(fx - 1.0, fz))
	var n01 := _gradient(ix, iz + 1, seed_value, salt).dot(Vector2(fx, fz - 1.0))
	var n11 := _gradient(ix + 1, iz + 1, seed_value, salt).dot(Vector2(fx - 1.0, fz - 1.0))
	return lerpf(lerpf(n00, n10, u), lerpf(n01, n11, u), v)

static func _fbm(x: float, z: float, seed_value: int, octaves: int, salt: float) -> float:
	var total := 0.0
	var amplitude := 0.5
	var frequency := 1.0
	var normalization := 0.0
	for octave in range(octaves):
		total += _noise2(x * frequency, z * frequency, seed_value, salt + float(octave) * 7.31) * amplitude
		normalization += amplitude
		amplitude *= 0.5
		frequency *= 2.03
	return total / maxf(normalization, 0.0001)

static func _ridged(x: float, z: float, seed_value: int, octaves: int, salt: float) -> float:
	var total := 0.0
	var amplitude := 0.5
	var frequency := 1.0
	var normalization := 0.0
	for octave in range(octaves):
		var n := _noise2(x * frequency, z * frequency, seed_value, salt + float(octave) * 9.17)
		var ridge := 1.0 - clampf(absf(n) * 1.45, 0.0, 1.0)
		total += ridge * ridge * amplitude
		normalization += amplitude
		amplitude *= 0.5
		frequency *= 2.07
	return total / maxf(normalization, 0.0001)

## Deterministic world-space landform height without player edits. Shared by the
## terrain mesh generator, density field, gameplay sampling and tests.
static func _height_base(x: float, z: float, seed_value: int) -> float:
	var sx := x + float(seed_value % 4099) * 0.713
	var sz := z + float(posmod(int(floor(float(seed_value) / 7.0)), 4093)) * 0.537

	# Domain warping breaks up the repeated concentric/noise-bump appearance.
	# Two low-frequency fields bend the coordinates of the regional landforms.
	var warp_x := _fbm(sx * 0.0021, sz * 0.0021, seed_value, 3, 101.0) * 72.0
	var warp_z := _fbm(sx * 0.0021, sz * 0.0021, seed_value, 3, 119.0) * 72.0
	var wx := sx + warp_x
	var wz := sz + warp_z

	# Continental relief establishes broad basins and elevated land masses.
	var continental := _fbm(wx * 0.00115, wz * 0.00115, seed_value, 4, 11.0) * 48.0

	# Wide rolling uplands create long hills and valleys rather than tiny humps.
	var rolling := _fbm(wx * 0.0046, wz * 0.0046, seed_value, 5, 29.0) * 76.0

	# A broad mountain-belt mask controls where tall, connected ranges emerge.
	# Ridged multifractal noise then forms irregular crests and secondary spurs.
	var mountain_field := _fbm(wx * 0.0019 + 7.1, wz * 0.0019 - 3.4, seed_value, 3, 61.0)
	var mountain_mask := smoothstep(-0.10, 0.34, mountain_field)
	var ridge_shape := _ridged(wx * 0.0085 + 3.1, wz * 0.0085 - 1.7, seed_value, 5, 23.0)
	var ridges := pow(clampf(ridge_shape, 0.0, 1.0), 1.35) * 205.0 * mountain_mask

	# Foothills and smaller land undulations blend the ranges into the plains.
	var foothills := _fbm(wx * 0.017, wz * 0.017, seed_value, 3, 37.0) * 19.0
	var detail := _noise2(wx * 0.075, wz * 0.075, seed_value, 51.0) * 1.35
	var height := 18.0 + continental + rolling + ridges + foothills + detail

	# A broad drainage signal cuts softer valleys through the uplands. The
	# dedicated river corridor below remains the authoritative water channel.
	var drainage := absf(_fbm(wx * 0.0034, wz * 0.0034, seed_value, 3, 83.0))
	var drainage_cut := pow(smoothstep(0.12, 0.46, drainage), 2.0) * 12.0
	height -= drainage_cut

	# Carve the river corridor into a smooth valley with a submerged bed.
	var bank_distance := absf(x - river_center_x(z))
	var level := river_level(z)
	var bed := level - 0.9
	var bank_t := smoothstep(RIVER_HALF_WIDTH - 0.6, RIVER_HALF_WIDTH + RIVER_BANK_BLEND, bank_distance)
	height = lerpf(bed, height, bank_t)
	return height

static func _collect_edits(edits: Dictionary, origin: Vector2) -> Array:
	var result: Array = []
	for value in edits.values():
		if not value is Dictionary:
			continue
		var local_x := 0.0
		var local_z := 0.0
		if value.has("center_x") and value.has("center_z"):
			local_x = float(value["center_x"])
			local_z = float(value["center_z"])
		elif value.get("center", null) is Vector2:
			var center: Vector2 = value["center"]
			local_x = center.x
			local_z = center.y
		var radius := maxf(0.1, float(value.get("radius", 1.0)))
		var depth := maxf(0.0, float(value.get("depth", 0.0)))
		if depth <= 0.0:
			continue
		result.append(Vector4(local_x + origin.x, local_z + origin.y, radius, depth))
	return result

static func _apply_edits(height: float, x: float, z: float, edit_list: Array) -> float:
	for entry in edit_list:
		var dx: float = x - entry.x
		var dz: float = z - entry.y
		var radius: float = entry.z
		if absf(dx) >= radius or absf(dz) >= radius:
			continue
		var distance := sqrt(dx * dx + dz * dz)
		if distance < radius:
			height -= float(entry.w) * (1.0 - smoothstep(0.0, radius, distance))
	return height

## Height with excavation deltas. `origin` is the region's world-space minimum
## corner; saved edits store centers local to their owning region. The default
## zero origin keeps direct world-coordinate edit dictionaries working.
static func _height_seed(x: float, z: float, seed_value: int, edits: Dictionary = {}, origin: Vector2 = Vector2.ZERO) -> float:
	var height := _height_base(x, z, seed_value)
	if not edits.is_empty():
		height = _apply_edits(height, x, z, _collect_edits(edits, origin))
	return height

static func _height_with_list(x: float, z: float, seed_value: int, edit_list: Array) -> float:
	var height := _height_base(x, z, seed_value)
	if not edit_list.is_empty():
		height = _apply_edits(height, x, z, edit_list)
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
	var rows := grid + 1
	var origin_world := Vector2(float(region_coord.x) * size, float(region_coord.y) * size)
	var edit_list := _collect_edits(edits, origin_world)
	var heights := PackedFloat32Array()
	heights.resize(rows * rows)
	for z in range(rows):
		var wz := origin_world.y + float(z) * step
		for x in range(rows):
			var wx := origin_world.x + float(x) * step
			heights[z * rows + x] = _height_with_list(wx, wz, seed_value, edit_list)
	for z in range(rows):
		var wz := origin_world.y + float(z) * step
		for x in range(rows):
			var wx := origin_world.x + float(x) * step
			var h := heights[z * rows + x]
			var dx: float
			var dz: float
			if x == 0 or x == grid or z == 0 or z == grid:
				# Boundary normals use fixed world-space epsilon so adjacent
				# regions at different LOD levels agree exactly on shared vertices.
				var hl := _height_with_list(wx - SKIRT_NORMAL_EPSILON, wz, seed_value, edit_list)
				var hr := _height_with_list(wx + SKIRT_NORMAL_EPSILON, wz, seed_value, edit_list)
				var hd := _height_with_list(wx, wz - SKIRT_NORMAL_EPSILON, seed_value, edit_list)
				var hu := _height_with_list(wx, wz + SKIRT_NORMAL_EPSILON, seed_value, edit_list)
				dx = (hr - hl) / (2.0 * SKIRT_NORMAL_EPSILON)
				dz = (hu - hd) / (2.0 * SKIRT_NORMAL_EPSILON)
			else:
				dx = (heights[z * rows + x + 1] - heights[z * rows + x - 1]) / (2.0 * step)
				dz = (heights[(z + 1) * rows + x] - heights[(z - 1) * rows + x]) / (2.0 * step)
			vertices.append(Vector3(float(x) * step, h, float(z) * step))
			normals.append(Vector3(-dx, 1.0, -dz).normalized())
			var shade := clampf(0.58 + smoothstep(0.0, 110.0, h) * 0.42, 0.45, 1.0)
			var river_distance := absf(wx - river_center_x(wz))
			var wet := 1.0 - smoothstep(RIVER_HALF_WIDTH - 1.0, RIVER_HALF_WIDTH + 1.2, river_distance)
			shade *= 1.0 - wet * 0.22
			colors.append(Color(shade, shade, shade))
			uvs.append(Vector2(wx / 8.0, wz / 8.0))
	# Triangle order (a, b, c) yields front normal (c - a) x (b - a) = +Y.
	for z in range(grid):
		for x in range(grid):
			var a := z * rows + x
			var b := a + 1
			var c := a + rows
			var d := c + 1
			indices.append_array(PackedInt32Array([a, b, c, b, d, c]))
	return {"vertices": vertices, "normals": normals, "colors": colors, "uvs": uvs, "indices": indices, "grid": grid}

func build(size: float, seed_value: int, region_coord: Vector2i) -> void:
	# Compatibility entry point: build through the same deterministic data path
	# used by streamed regions.
	var edits := terrain_edits.duplicate(true)
	var data := generate_surface_data(size, seed_value, region_coord, GRID, edits)
	build_from_surface_data(size, seed_value, region_coord, data, 0, edits)
	build_extras()

func build_from_surface_data(size: float, seed_value: int, region_coord: Vector2i, data: Dictionary, lod: int = 0, edits: Dictionary = {}) -> void:
	region_size = size
	world_seed = seed_value
	coord = region_coord
	lod_level = clampi(lod, 0, 3)
	terrain_edits = edits.duplicate(true)
	position = Vector3(float(coord.x) * region_size, 0.0, float(coord.y) * region_size)
	# Remove the previous surface immediately so stale collision never overlaps the new one.
	_clear_surface_root()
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
	var terrain_material := EarthforgeGraphicsAssets.terrain_material()
	var surface := MeshInstance3D.new()
	surface.name = "TerrainSurface"
	surface.mesh = mesh
	surface.material_override = terrain_material
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if lod_level <= 1 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_surface_root.add_child(surface)

	# Collision is generated from the ground surface only, never from skirts.
	var shape := mesh.create_trimesh_shape()
	if shape is ConcavePolygonShape3D:
		shape.backface_collision = true
	var body := StaticBody3D.new()
	body.name = "TerrainCollision"
	var collision := CollisionShape3D.new()
	collision.name = "TerrainShape"
	collision.shape = shape
	body.add_child(collision)
	_surface_root.add_child(body)

	var skirt_arrays := _build_skirt_arrays(data["vertices"], int(data.get("grid", GRID)))
	if not (skirt_arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
		var skirt_mesh := ArrayMesh.new()
		skirt_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, skirt_arrays)
		var skirt_node := MeshInstance3D.new()
		skirt_node.name = "TerrainSkirts"
		skirt_node.mesh = skirt_mesh
		skirt_node.material_override = terrain_material
		skirt_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_surface_root.add_child(skirt_node)

func _clear_surface_root() -> void:
	if not is_instance_valid(_surface_root):
		_surface_root = null
		return
	if _surface_root.get_parent() == self:
		remove_child(_surface_root)
	_surface_root.queue_free()
	_surface_root = null

func _build_skirt_arrays(vertices: PackedVector3Array, grid: int) -> Array:
	var out_vertices := PackedVector3Array()
	var out_normals := PackedVector3Array()
	var out_colors := PackedColorArray()
	var out_uvs := PackedVector2Array()
	var out_indices := PackedInt32Array()
	var north := PackedVector3Array()
	var south := PackedVector3Array()
	var west := PackedVector3Array()
	var east := PackedVector3Array()
	var rows := grid + 1
	if vertices.size() < rows * rows:
		return _skirt_result(out_vertices, out_normals, out_colors, out_uvs, out_indices)
	for i in range(rows):
		north.append(vertices[i])
		south.append(vertices[grid * rows + i])
		west.append(vertices[i * rows])
		east.append(vertices[i * rows + grid])
	for edge in [north, south, west, east]:
		var skirt := EarthforgeTerrainLOD.build_edge_skirts(edge)
		var base := out_vertices.size()
		out_vertices.append_array(skirt["vertices"])
		out_normals.append_array(skirt["normals"])
		out_colors.append_array(skirt["colors"])
		out_uvs.append_array(skirt["uvs"])
		for index in skirt["indices"]:
			out_indices.append(base + int(index))
	return _skirt_result(out_vertices, out_normals, out_colors, out_uvs, out_indices)

func _skirt_result(vertices: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray, uvs: PackedVector2Array, indices: PackedInt32Array) -> Array:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	return arrays

func rebuild_surface_from_data(data: Dictionary, new_lod_level: int, edits: Dictionary = {}, refresh_extras: bool = false) -> void:
	# Replace only terrain surface/collision/skirt nodes; preserve cave and extras.
	if data.is_empty():
		return
	build_from_surface_data(region_size, world_seed, coord, data, new_lod_level, edits)
	if refresh_extras and _extras_root != null:
		build_extras()

func set_foliage_density(value: float) -> void:
	foliage_density = clampf(value, 0.0, 1.0)

func build_extras() -> void:
	_clear_extras_root()
	_extras_root = Node3D.new()
	_extras_root.name = "Extras"
	add_child(_extras_root)
	_build_water(_extras_root)
	_build_props(_extras_root)

func _clear_extras_root() -> void:
	if is_instance_valid(_extras_root):
		if _extras_root.get_parent() == self:
			remove_child(_extras_root)
		_extras_root.queue_free()
	_extras_root = null
	_water_node = null

func _hash_noise(x: float, z: float, salt: float) -> float:
	return _hash_noise_seed(x, z, world_seed, salt)

func height_at(x: float, z: float) -> float:
	var origin := Vector2(float(coord.x) * region_size, float(coord.y) * region_size)
	return _height_seed(x, z, world_seed, terrain_edits, origin)

func _build_water(parent: Node = null) -> void:
	# Build only rows intersecting this tile. Never assume the river spans the
	# entire tile: it may enter or leave through either side.
	var target: Node = parent if parent != null else self
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var rows := maxi(GRID, 12)
	var tile_left := float(coord.x) * region_size
	var tile_right := tile_left + region_size
	var tile_front := float(coord.y) * region_size
	var previous_base := -1
	var previous_row := -2
	for i in range(rows + 1):
		var local_z := float(i) * region_size / float(rows)
		var world_z := tile_front + local_z
		var center_x := river_center_x(world_z)
		var half_width := RIVER_HALF_WIDTH + WATER_OVERHANG
		var left_world := center_x - half_width
		var right_world := center_x + half_width
		if right_world < tile_left or left_world > tile_right:
			previous_base = -1
			previous_row = -2
			continue
		var lx := clampf(left_world - tile_left, 0.0, region_size)
		var rx := clampf(right_world - tile_left, 0.0, region_size)
		if rx - lx < 0.02:
			previous_base = -1
			previous_row = -2
			continue
		var base := vertices.size()
		var water_y := river_level(world_z)
		vertices.append(Vector3(lx, water_y, local_z))
		vertices.append(Vector3(rx, water_y, local_z))
		normals.append(Vector3.UP)
		normals.append(Vector3.UP)
		colors.append(Color(1.0, 1.0, 1.0))
		colors.append(Color(1.0, 1.0, 1.0))
		var world_left_x := tile_left + lx
		var world_right_x := tile_left + rx
		var across_left := 1.0 - absf((world_left_x - center_x) / half_width)
		var across_right := 1.0 - absf((world_right_x - center_x) / half_width)
		uvs.append(Vector2(clampf(across_left, 0.0, 1.0), world_z * 0.08))
		uvs.append(Vector2(clampf(across_right, 0.0, 1.0), world_z * 0.08))
		if previous_base >= 0 and previous_row == i - 1:
			# Upward-facing winding: (c - a) x (b - a) points toward +Y.
			indices.append_array(PackedInt32Array([
				previous_base, previous_base + 1, base,
				previous_base + 1, base + 1, base
			]))
		previous_base = base
		previous_row = i
	if vertices.is_empty() or indices.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var water_mesh := ArrayMesh.new()
	water_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var water := MeshInstance3D.new()
	water.name = "RiverWater"
	water.mesh = water_mesh
	water.material_override = EarthforgeGraphicsAssets.water_material()
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	target.add_child(water)
	if target == self:
		_water_node = water

func _slope_at(wx: float, wz: float) -> float:
	var e := 0.6
	var hx := height_at(wx + e, wz) - height_at(wx - e, wz)
	var hz := height_at(wx, wz + e) - height_at(wx, wz - e)
	return Vector2(hx / (2.0 * e), hz / (2.0 * e)).length()

func _sample_ground(rng: RandomNumberGenerator, river_clearance: float, max_slope: float, attempts: int, grove_threshold: float) -> Variant:
	for _attempt in range(attempts):
		var lx := rng.randf_range(2.0, region_size - 2.0)
		var lz := rng.randf_range(2.0, region_size - 2.0)
		var wx := float(coord.x) * region_size + lx
		var wz := float(coord.y) * region_size + lz
		if absf(wx - river_center_x(wz)) < RIVER_HALF_WIDTH + river_clearance:
			continue
		var h := height_at(wx, wz)
		if h < river_level(wz) + 0.3:
			continue
		if _slope_at(wx, wz) > max_slope:
			continue
		if grove_threshold > -1.0:
			var grove := _fbm(wx * 0.018, wz * 0.018, world_seed, 2, 73.0) * 1.5 + 0.48
			if grove < grove_threshold:
				continue
		return Vector3(lx, h, lz)
	return null

func _build_props(parent: Node) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(coord.x, coord.y, world_seed))
	var density := clampf(foliage_density, 0.0, 1.0)
	var tree_target := 0 if density <= 0.001 else maxi(2, roundi(float(TREE_COUNT) * density))
	var rock_target := maxi(1, roundi(float(ROCK_COUNT) * maxf(0.5, density)))
	var grass_target := 0 if density <= 0.001 else maxi(12, roundi(96.0 * density))
	var shrub_target := 0 if density <= 0.001 else maxi(4, roundi(14.0 * density))

	var trunk_transforms: Array[Transform3D] = []
	var canopy_transforms: Array[Transform3D] = []
	var canopy_colors: Array[Color] = []
	var conifer_transforms: Array[Transform3D] = []
	var conifer_colors: Array[Color] = []
	var grass_transforms: Array[Transform3D] = []
	var grass_colors: Array[Color] = []
	var shrub_transforms: Array[Transform3D] = []
	var shrub_colors: Array[Color] = []
	var rock_transforms: Array[Transform3D] = []

	var canopy_palette := [Color(0.105, 0.235, 0.080), Color(0.155, 0.290, 0.100), Color(0.220, 0.330, 0.125), Color(0.180, 0.260, 0.085)]
	var conifer_palette := [Color(0.070, 0.180, 0.095), Color(0.090, 0.215, 0.115), Color(0.115, 0.225, 0.100)]
	var grass_palette := [Color(0.165, 0.275, 0.085), Color(0.235, 0.320, 0.115), Color(0.290, 0.330, 0.130), Color(0.195, 0.250, 0.095)]

	for _i in range(tree_target):
		var spot = _sample_ground(rng, 5.5, 0.78, 10, 0.42)
		if spot == null:
			continue
		var p: Vector3 = spot
		var wx := float(coord.x) * region_size + p.x
		var wz := float(coord.y) * region_size + p.z
		var s := rng.randf_range(0.80, 1.34)
		var yaw := rng.randf_range(0.0, TAU)
		trunk_transforms.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(s, s, s)), Vector3(p.x, p.y + 1.68 * s, p.z)))
		var conifer := (p.y > river_level(wz) + 2.4 and rng.randf() < 0.42) or rng.randf() < 0.12
		if conifer:
			var tiers := 3 if rng.randf() < 0.45 else 2
			for tier in range(tiers):
				var tier_scale := s * (1.02 - 0.24 * float(tier)) * rng.randf_range(0.90, 1.10)
				var tier_basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(tier_scale, tier_scale * 1.08, tier_scale))
				var tier_y := p.y + (2.05 + float(tier) * 1.22) * s
				conifer_transforms.append(Transform3D(tier_basis, Vector3(p.x, tier_y, p.z)))
				var base_color: Color = conifer_palette[rng.randi_range(0, conifer_palette.size() - 1)]
				var factor := rng.randf_range(0.86, 1.12)
				conifer_colors.append(Color(base_color.r * factor, base_color.g * factor, base_color.b * factor, 1.0))
		else:
			var lobe_count := 4 if rng.randf() < 0.5 else 3
			var base_y := p.y + 3.05 * s
			for lobe in range(lobe_count):
				var angle := rng.randf_range(0.0, TAU)
				var radial := 0.0 if lobe == 0 else rng.randf_range(0.42, 0.78) * s
				var vertical := (0.30 if lobe == 0 else rng.randf_range(-0.24, 0.20)) * s
				var offset := Vector3(cos(angle) * radial, vertical, sin(angle) * radial)
				var lobe_scale := s * rng.randf_range(0.78, 1.14)
				var lobe_basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(lobe_scale * 1.12, lobe_scale * rng.randf_range(0.88, 1.14), lobe_scale * 1.04))
				canopy_transforms.append(Transform3D(lobe_basis, Vector3(p.x, base_y, p.z) + offset))
				var leaf_color: Color = canopy_palette[rng.randi_range(0, canopy_palette.size() - 1)]
				var leaf_factor := rng.randf_range(0.86, 1.14)
				canopy_colors.append(Color(leaf_color.r * leaf_factor, leaf_color.g * leaf_factor, leaf_color.b * leaf_factor, 1.0))

	for _i in range(rock_target):
		var spot = _sample_ground(rng, 2.4, 2.4, 8, -1.0)
		if spot == null:
			continue
		var p: Vector3 = spot
		var s := rng.randf_range(0.55, 1.45)
		var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)) * Basis(Vector3.RIGHT, rng.randf_range(-0.24, 0.24))
		basis = basis.scaled(Vector3(s * rng.randf_range(0.85, 1.25), s * rng.randf_range(0.62, 0.95), s * rng.randf_range(0.85, 1.25)))
		rock_transforms.append(Transform3D(basis, Vector3(p.x, p.y + 0.235 * s, p.z)))

	for _i in range(grass_target):
		var spot = _sample_ground(rng, 1.5, 1.15, 6, 0.12)
		if spot == null:
			continue
		var p: Vector3 = spot
		var s := rng.randf_range(0.72, 1.40)
		var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(s, s * rng.randf_range(0.80, 1.28), s))
		grass_transforms.append(Transform3D(basis, Vector3(p.x, p.y - 0.02, p.z)))
		var grass_color: Color = grass_palette[rng.randi_range(0, grass_palette.size() - 1)]
		var grass_factor := rng.randf_range(0.85, 1.15)
		grass_colors.append(Color(grass_color.r * grass_factor, grass_color.g * grass_factor, grass_color.b * grass_factor, 1.0))

	for _i in range(shrub_target):
		var spot = _sample_ground(rng, 3.0, 0.95, 8, 0.22)
		if spot == null:
			continue
		var p: Vector3 = spot
		var s := rng.randf_range(0.55, 1.05)
		var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(s * 1.25, s * 0.72, s * 1.20))
		shrub_transforms.append(Transform3D(basis, Vector3(p.x, p.y + 0.30 * s, p.z)))
		var shrub_color: Color = canopy_palette[rng.randi_range(0, 2)]
		var shrub_factor := rng.randf_range(0.78, 1.0)
		shrub_colors.append(Color(shrub_color.r * shrub_factor, shrub_color.g * shrub_factor, shrub_color.b * shrub_factor, 1.0))

	if not trunk_transforms.is_empty():
		var trunks := _make_multimesh(EarthforgeGraphicsAssets.trunk_mesh(), EarthforgeGraphicsAssets.bark_material(), trunk_transforms)
		trunks.name = "TreeTrunks"
		parent.add_child(trunks)
	if not canopy_transforms.is_empty():
		var canopies := _make_multimesh(EarthforgeGraphicsAssets.canopy_mesh(), EarthforgeGraphicsAssets.foliage_material(), canopy_transforms, canopy_colors)
		canopies.name = "BroadleafCanopies"
		parent.add_child(canopies)
	if not conifer_transforms.is_empty():
		var conifers := _make_multimesh(EarthforgeGraphicsAssets.conifer_mesh(), EarthforgeGraphicsAssets.foliage_material(), conifer_transforms, conifer_colors)
		conifers.name = "ConiferCanopies"
		parent.add_child(conifers)
	if not rock_transforms.is_empty():
		var rocks := _make_multimesh(EarthforgeGraphicsAssets.rock_mesh(), EarthforgeGraphicsAssets.rock_material(), rock_transforms)
		rocks.name = "Rocks"
		parent.add_child(rocks)
	if not grass_transforms.is_empty():
		var grass := _make_multimesh(EarthforgeGraphicsAssets.grass_mesh(), EarthforgeGraphicsAssets.foliage_material(), grass_transforms, grass_colors, false)
		grass.name = "Grass"
		parent.add_child(grass)
	if not shrub_transforms.is_empty():
		var shrubs := _make_multimesh(EarthforgeGraphicsAssets.canopy_mesh(), EarthforgeGraphicsAssets.foliage_material(), shrub_transforms, shrub_colors)
		shrubs.name = "Shrubs"
		parent.add_child(shrubs)

func _make_multimesh(mesh: Mesh, material: Material, transforms: Array[Transform3D], colors: Array[Color] = [], cast_shadows: bool = true) -> MultiMeshInstance3D:
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.use_custom_data = not colors.is_empty()
	multi.mesh = mesh
	multi.instance_count = transforms.size()
	var mesh_aabb := mesh.get_aabb()
	var bounds := AABB()
	for i in range(transforms.size()):
		var xform: Transform3D = transforms[i]
		multi.set_instance_transform(i, xform)
		if i < colors.size():
			multi.set_instance_custom_data(i, colors[i])
		var instance_bounds := xform * mesh_aabb
		if i == 0:
			bounds = instance_bounds
		else:
			bounds = bounds.merge(instance_bounds)
	var node := MultiMeshInstance3D.new()
	node.multimesh = multi
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = bounds.grow(0.5)
	return node

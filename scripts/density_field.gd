extends RefCounted
class_name EarthforgeDensityField
## Deterministic signed-density underground field. Negative = solid, positive = air.
## Only underground tunnel corridors and player carves contribute air. The outdoor
## surface is owned exclusively by EarthforgeTerrainRegion, so this field never
## extracts a duplicate ground shell or leaks air above the landscape.
## Player edits are sparse cell deltas and are expanded continuously during sampling.

const CELL_SIZE := 2.0
const ISO_LEVEL := 0.0
const DEFAULT_DIMENSIONS := Vector3i(32, 36, 32)
const HEIGHT_CACHE_LIMIT := 16384
# Carved cells carry a small positive density (compatible with older saves that
# stored 0.15) and get an extra boost within EDIT_BLEND_RADIUS so the 4 m coarse
# mesh grid cannot skip a 2 m carve cell. CARVE_VALUE + EDIT_BLEND_RADIUS is the
# margin used when placing a surface-to-cave shaft below the terrain floor.
const CARVE_VALUE := 0.30
const EDIT_BLEND_RADIUS := 1.8
var world_seed := 481516
var origin := Vector3.ZERO
var dimensions := Vector3i(32, 36, 32)
var edits: Dictionary = {}
var _height_cache: Dictionary = {}

func configure(seed_value: int, chunk_origin: Vector3, chunk_dimensions: Vector3i = Vector3i(32, 36, 32)) -> void:
	world_seed = seed_value
	origin = chunk_origin
	dimensions = Vector3i(maxi(2, chunk_dimensions.x), maxi(2, chunk_dimensions.y), maxi(2, chunk_dimensions.z))
	_height_cache.clear()

# Each density chunk owns one meandering tunnel corridor through its centre band.
# Keeping the band relative to the chunk origin means every streamed region has
# underground tunnels instead of only the tiles near world z = 0.
func tunnel_center_z_at(world_x: float) -> float:
	var band_center := origin.z + float(dimensions.z) * CELL_SIZE * 0.5
	return band_center + sin(world_x * 0.022 + float(world_seed % 97)) * 10.0

func tunnel_center_y_at(world_x: float) -> float:
	var center_z := tunnel_center_z_at(world_x)
	return _surface_height(world_x, center_z) - 13.0 + sin(world_x * 0.035) * 2.0

func sample_local(p: Vector3) -> float:
	var world := origin + p
	# Tunnel brick center sits below the shared terrain floor and drifts gently.
	var tunnel_center_y := tunnel_center_y_at(world.x)
	var tunnel_center_z := tunnel_center_z_at(world.x)
	var tunnel_radius := 4.0 + 0.8 * sin(world.x * 0.07)
	var tunnel_distance := Vector2(world.y - tunnel_center_y, world.z - tunnel_center_z).length() - tunnel_radius
	var density := -tunnel_distance

	# Blend sparse edits into nearby samples. Without this support, a 4 m
	# marching grid can skip 2 m edited cells and make DIG appear ineffective.
	var center_cell := Vector3i(roundi(p.x / CELL_SIZE), roundi(p.y / CELL_SIZE), roundi(p.z / CELL_SIZE))
	for z in range(center_cell.z - 1, center_cell.z + 2):
		for y in range(center_cell.y - 1, center_cell.y + 2):
			for x in range(center_cell.x - 1, center_cell.x + 2):
				var key := _cell_key(Vector3i(x, y, z))
				if not edits.has(key):
					continue
				var edited_center := Vector3(float(x), float(y), float(z)) * CELL_SIZE
				var influence := maxf(0.0, EDIT_BLEND_RADIUS - p.distance_to(edited_center))
				density = maxf(density, float(edits[key]) + influence)
	return density

func set_cell(local_cell: Vector3i, density: float) -> void:
	edits[_cell_key(local_cell)] = density

func carve_sphere(local_center: Vector3, radius: float) -> int:
	var r := maxf(CELL_SIZE, radius)
	var min_cell := Vector3i(floori((local_center.x - r) / CELL_SIZE), floori((local_center.y - r) / CELL_SIZE), floori((local_center.z - r) / CELL_SIZE))
	var max_cell := Vector3i(ceili((local_center.x + r) / CELL_SIZE), ceili((local_center.y + r) / CELL_SIZE), ceili((local_center.z + r) / CELL_SIZE))
	var changed := 0
	for z in range(min_cell.z, max_cell.z + 1):
		for y in range(min_cell.y, max_cell.y + 1):
			for x in range(min_cell.x, max_cell.x + 1):
				var cell := Vector3i(x, y, z)
				var point := Vector3(cell) * CELL_SIZE
				var distance := point.distance_to(local_center) - r
				if distance <= 0.0:
					var key := _cell_key(cell)
					var carved := maxf(CARVE_VALUE, distance)
					# Never shrink an existing carve when a smaller sphere overlaps it.
					if edits.has(key):
						carved = maxf(carved, float(edits[key]))
					edits[key] = carved
					changed += 1
	return changed

func export_deltas() -> Dictionary:
	return edits.duplicate(true)

func import_deltas(data: Dictionary) -> void:
	edits = data.duplicate(true)

func _cell_key(cell: Vector3i) -> String:
	return "%d,%d,%d" % [cell.x, cell.y, cell.z]

func _surface_height(x: float, z: float) -> float:
	# Share the exact terrain height function so tunnels stay a fixed depth below
	# the rendered ground instead of drifting through a stale duplicate formula.
	var key := Vector2(snappedf(x, 0.125), snappedf(z, 0.125))
	if _height_cache.has(key):
		return _height_cache[key]
	if _height_cache.size() >= HEIGHT_CACHE_LIMIT:
		_height_cache.clear()
	var height := EarthforgeTerrainRegion._height_base(x, z, world_seed)
	_height_cache[key] = height
	return height

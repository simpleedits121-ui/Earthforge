extends RefCounted
class_name EarthforgeTerrainLOD
## Chooses a deterministic grid resolution and builds edge skirts to conceal LOD cracks.

const LOD_GRID := [48, 24, 12, 6]
const SKIRT_DEPTH := 2.5

static func level_for_distance(distance: float, region_size: float) -> int:
	if distance < region_size * 1.35:
		return 0
	if distance < region_size * 2.8:
		return 1
	if distance < region_size * 4.5:
		return 2
	return 3

static func grid_for_level(level: int) -> int:
	return LOD_GRID[clampi(level, 0, LOD_GRID.size() - 1)]

# Keep cardinal neighbours within one LOD step (a maximum 2:1 grid ratio).
# This limits abrupt density changes at streamed region boundaries.
static func constrain_to_neighbours(desired_level: int, neighbour_levels: Array) -> int:
	var lower_bound := 0
	var upper_bound := LOD_GRID.size() - 1
	for value in neighbour_levels:
		var neighbour_level := clampi(int(value), 0, LOD_GRID.size() - 1)
		lower_bound = maxi(lower_bound, neighbour_level - 1)
		upper_bound = mini(upper_bound, neighbour_level + 1)
	if lower_bound > upper_bound:
		# Conflicting neighbours can occur around a streaming corner. Choose the
		# midpoint of their valid range; skirts remain the safety net in this case.
		return clampi(roundi(float(lower_bound + upper_bound) * 0.5), 0, LOD_GRID.size() - 1)
	return clampi(desired_level, lower_bound, upper_bound)

# Returns four skirt strips as triangle data. Skirts overlap vertically so neighbouring
# regions at different resolutions do not expose the background at their shared edge.
static func build_edge_skirts(edge: PackedVector3Array, depth: float = SKIRT_DEPTH) -> Dictionary:
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	if edge.size() < 2:
		return {"vertices": vertices, "indices": indices}
	for i in range(edge.size()):
		vertices.append(edge[i])
		vertices.append(edge[i] + Vector3(0.0, -depth, 0.0))
	for i in range(edge.size() - 1):
		var a := i * 2
		indices.append_array(PackedInt32Array([a, a + 2, a + 1, a + 1, a + 2, a + 3]))
	return {"vertices": vertices, "indices": indices}

static func lod_debug_label(level: int) -> String:
	return ["NEAR", "MID", "FAR", "HORIZON"][clampi(level, 0, 3)]

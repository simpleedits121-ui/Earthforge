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
	var desired := clampi(desired_level, 0, LOD_GRID.size() - 1)
	if neighbour_levels.is_empty():
		return desired
	# When neighbours are mutually compatible, clamp the target to the
	# intersection of their one-level safety bands. This preserves the closest
	# possible desired LOD instead of over-refining all the way to one neighbour.
	var minimum_neighbour := LOD_GRID.size() - 1
	var maximum_neighbour := 0
	for value in neighbour_levels:
		var level := clampi(int(value), 0, LOD_GRID.size() - 1)
		minimum_neighbour = mini(minimum_neighbour, level)
		maximum_neighbour = maxi(maximum_neighbour, level)
	var lower_bound := maxi(0, maximum_neighbour - 1)
	var upper_bound := mini(LOD_GRID.size() - 1, minimum_neighbour + 1)
	if lower_bound <= upper_bound:
		return clampi(desired, lower_bound, upper_bound)
	# Conflicting neighbours cannot all be within one level. Choose the
	# minimax compromise, then prefer the candidate nearest the target.
	var best_level := desired
	var best_worst_gap := 2147483647
	var best_target_gap := 2147483647
	for candidate in range(LOD_GRID.size()):
		var worst_gap := 0
		for value in neighbour_levels:
			worst_gap = maxi(worst_gap, absi(candidate - clampi(int(value), 0, LOD_GRID.size() - 1)))
		var target_gap := absi(candidate - desired)
		if worst_gap < best_worst_gap or (worst_gap == best_worst_gap and target_gap < best_target_gap):
			best_level = candidate
			best_worst_gap = worst_gap
			best_target_gap = target_gap
	return best_level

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

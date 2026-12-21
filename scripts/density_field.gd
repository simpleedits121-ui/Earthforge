extends RefCounted
class_name EarthforgeDensityField
## Deterministic signed-density underground field. Negative = solid, positive = air.
## Player edits are sparse cell deltas and are expanded continuously during sampling.

const CELL_SIZE := 2.0
const ISO_LEVEL := 0.0
var world_seed := 481516
var origin := Vector3.ZERO
var dimensions := Vector3i(24, 24, 24)
var edits: Dictionary = {}

func configure(seed_value: int, chunk_origin: Vector3, chunk_dimensions: Vector3i = Vector3i(24, 24, 24)) -> void:
	world_seed = seed_value
	origin = chunk_origin
	dimensions = Vector3i(maxi(2, chunk_dimensions.x), maxi(2, chunk_dimensions.y), maxi(2, chunk_dimensions.z))

func sample_local(p: Vector3) -> float:
	var world := origin + p
	var floor_height := _surface_height(world.x, world.z)
	# This field represents underground tunnel walls only. The terrain surface is
	# already rendered and collided by EarthforgeTerrainRegion. Including
	# (world.y - floor_height) here also extracts a second copy of the entire
	# ground/air boundary; that duplicate shell floats through the camera and
	# creates oversized cave collision planes. Keep the cave iso-surface local
	# to the deterministic tunnel corridor instead.
	var tunnel_center_y := floor_height - 13.0 + sin(world.x * 0.035) * 2.0
	var tunnel_center_z := sin(world.x * 0.022 + float(world_seed % 97)) * 13.0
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
				var influence := maxf(0.0, CELL_SIZE * 1.75 - p.distance_to(edited_center))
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
					set_cell(cell, maxf(0.15, distance))
					changed += 1
	return changed

func export_deltas() -> Dictionary:
	return edits.duplicate(true)

func import_deltas(data: Dictionary) -> void:
	edits = data.duplicate(true)

func _cell_key(cell: Vector3i) -> String:
	return "%d,%d,%d" % [cell.x, cell.y, cell.z]

func _surface_height(x: float, z: float) -> float:
	var broad := sin(x * 0.021 + float(world_seed % 31)) * 4.2 + cos(z * 0.026) * 3.6
	var ridge := sin((x + z * 0.52) * 0.043) * cos(z * 0.033) * 5.8
	var v := sin((x + float(world_seed % 997)) * 0.071 + 1.7) * cos((z - float(world_seed % 613)) * 0.063 - 1.19)
	var r := sin((x + z) * 0.019 + 3.57)
	var detail := (v * 0.68 + r * 0.32) * 1.05
	var valley := exp(-pow((x + 22.0 + sin(z * 0.018) * 2.8) / 13.0, 2.0)) * 2.2
	return broad + ridge + detail - valley

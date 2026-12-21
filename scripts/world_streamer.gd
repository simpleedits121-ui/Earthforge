extends Node3D
class_name EarthforgeWorldStreamer
## Bounded region streaming. Terrain sampling runs on one worker; scene/mesh/physics creation stays on the main thread.
## Surface edits are stored region-local, persisted immediately, and propagated to
## every loaded neighbouring tile whose bounds intersect the excavation.

const CAVE_ORIGIN_Y := -48.0

@export var region_size := 64.0
@export_range(1, 4) var active_radius := 1
@export_range(1, 4) var generation_budget := 1
@export var update_interval := 0.2
@export var unload_margin := 1

var _regions: Dictionary = {}
var _pending: Array[Vector2i] = []
var _timer := 0.0
var _last_center := Vector2i(2147483647, 2147483647)
var _seed := 481516
var _worker: Thread
var _worker_key := Vector2i.ZERO
var _worker_lod := 0
var _worker_rebuild := false
var _pending_rebuild: Array[Vector2i] = []
var _assembly_budget: EarthforgeAssemblyBudget
var _delta_store: EarthforgeRegionDeltaStore
var _density_fields: Dictionary = {}
var _terrain_edits: Dictionary = {}
var _dirty_surface: Dictionary = {}
var _surface_edit_versions: Dictionary = {}
var _worker_surface_version := 0
var _cave_chunks: Dictionary = {}
var _caves_queued: Dictionary = {}
var _foliage_density := 0.75
var _worker_running := false

signal region_entered(region: Vector2i)
signal region_exited(region: Vector2i)

func _ready() -> void:
	_assembly_budget = EarthforgeAssemblyBudget.new()
	_assembly_budget.name = "AssemblyBudget"
	_assembly_budget.max_steps_per_frame = 1
	_assembly_budget.target_budget_ms = 2.0
	add_child(_assembly_budget)
	_delta_store = EarthforgeRegionDeltaStore.new()
	_delta_store.name = "RegionDeltaStore"
	add_child(_delta_store)

func configure(world_seed: int) -> void:
	_seed = world_seed

func set_quality_tier(tier: int) -> void:
	var settings := EarthforgeMobileQualityProfile.settings_for_tier(tier)
	active_radius = int(settings["region_radius"])
	_foliage_density = float(settings["foliage_density"])
	generation_budget = 1
	if is_instance_valid(_assembly_budget):
		_assembly_budget.max_steps_per_frame = 1
		_assembly_budget.target_budget_ms = float(settings["assembly_budget_ms"])
	_last_center = Vector2i(2147483647, 2147483647)

func _viewer_camera() -> Camera3D:
	if not is_inside_tree():
		return null
	var viewport := get_viewport()
	return viewport.get_camera_3d() if viewport != null else null

func _process(delta: float) -> void:
	_timer += delta
	if _timer >= update_interval:
		_timer = 0.0
		var viewer := _viewer_camera()
		if viewer != null:
			var center := world_to_region(viewer.global_position)
			if center != _last_center:
				_last_center = center
			_refresh(center)
	_poll_worker()
	_schedule_nearby_caves()
	_start_next_job()

# ---------------------------------------------------------------------------
# Surface edit composition
# ---------------------------------------------------------------------------

func _current_surface_version(key: Vector2i) -> int:
	return int(_surface_edit_versions.get(key, 0))

func _own_edits_for(key: Vector2i) -> Dictionary:
	if _terrain_edits.has(key):
		return (_terrain_edits[key] as Dictionary).duplicate(true)
	if _delta_store != null:
		return _delta_store.get_delta(key).get("terrain", {}).get("surface", {}).duplicate(true)
	return {}

## Own edits of `target_key` plus every edit from neighbouring tiles whose
## excavation circle reaches into this tile, translated into this tile's local
## coordinate frame. The returned dictionary is safe to pass to worker-thread
## surface generation and to `EarthforgeTerrainRegion.height_at` sampling.
func _edits_for_region(target_key: Vector2i) -> Dictionary:
	var combined: Dictionary = {}
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var source_key := Vector2i(target_key.x + dx, target_key.y + dz)
			var source_edits: Dictionary
			if dx == 0 and dz == 0:
				source_edits = _own_edits_for(target_key)
			elif _terrain_edits.has(source_key):
				source_edits = _terrain_edits[source_key]
			elif _regions.has(source_key):
				continue
			elif _delta_store != null:
				source_edits = _delta_store.get_delta(source_key).get("terrain", {}).get("surface", {})
			else:
				continue
			if source_edits.is_empty():
				continue
			var offset := Vector2(float(dx) * region_size, float(dz) * region_size)
			for edit_id in source_edits.keys():
				var value = source_edits[edit_id]
				if not value is Dictionary:
					continue
				var value_dict: Dictionary = value
				var local_x := 0.0
				var local_z := 0.0
				if value_dict.has("center_x") and value_dict.has("center_z"):
					local_x = float(value_dict["center_x"])
					local_z = float(value_dict["center_z"])
				elif value_dict.get("center", null) is Vector2:
					var center: Vector2 = value_dict["center"]
					local_x = center.x
					local_z = center.y
				else:
					continue
				var radius := maxf(0.1, float(value_dict.get("radius", 1.0)))
				var depth := maxf(0.0, float(value_dict.get("depth", 0.0)))
				if depth <= 0.0:
					continue
				if dx == 0 and dz == 0:
					combined[edit_id] = value_dict
					continue
				var translated_x := local_x + offset.x
				var translated_z := local_z + offset.y
				if translated_x + radius <= 0.0 or translated_x - radius >= region_size:
					continue
				if translated_z + radius <= 0.0 or translated_z - radius >= region_size:
					continue
				combined["adj_%d_%d_%s" % [dx, dz, str(edit_id)]] = {
					"center_x": translated_x,
					"center_z": translated_z,
					"radius": radius,
					"depth": depth
				}
	return combined

func _mark_surface_dirty(key: Vector2i) -> void:
	_surface_edit_versions[key] = _current_surface_version(key) + 1
	_dirty_surface[key] = true
	# If this tile currently owns the worker, its in-flight result will see the
	# version mismatch on completion and re-queue itself automatically.
	if _worker_running and _worker_key == key:
		return
	if not _pending_rebuild.has(key) and _regions.has(key):
		_pending_rebuild.append(key)

func _edit_circle_touches_region(center_x: float, center_z: float, radius: float, key: Vector2i) -> bool:
	var left := float(key.x) * region_size
	var top := float(key.y) * region_size
	return center_x + radius > left and center_x - radius < left + region_size \
		and center_z + radius > top and center_z - radius < top + region_size

# ---------------------------------------------------------------------------
# Worker lifecycle
# ---------------------------------------------------------------------------

func _poll_worker() -> void:
	if not _worker_running or _worker == null:
		return
	if _worker.is_alive():
		return
	var data: Dictionary = _worker.wait_to_finish()
	var rebuilding := _worker_rebuild
	var completed_key := _worker_key
	var completed_version := _worker_surface_version
	_worker_rebuild = false
	_worker = null
	_worker_running = false
	# Camera may have moved while generation was running. Discard obsolete results.
	var viewer := _viewer_camera()
	if viewer == null:
		return
	var center := world_to_region(viewer.global_position)
	if absi(completed_key.x - center.x) > active_radius or absi(completed_key.y - center.y) > active_radius:
		return
	if data.is_empty():
		push_warning("EARTHFORGE: terrain worker returned no data for %s" % str(completed_key))
		return
	if rebuilding:
		if _regions.has(completed_key) and is_instance_valid(_regions[completed_key]):
			# Discard stale geometry when another excavation arrived during this worker job.
			if completed_version == _current_surface_version(completed_key):
				var existing: EarthforgeTerrainRegion = _regions[completed_key]
				var combined := _edits_for_region(completed_key)
				existing.rebuild_surface_from_data(data, _worker_lod, combined, true)
				_dirty_surface.erase(completed_key)
				_queue_lod_correction(completed_key)
			else:
				_dirty_surface[completed_key] = true
				if not _pending_rebuild.has(completed_key):
					_pending_rebuild.append(completed_key)
		return
	if _regions.has(completed_key):
		return
	var region := EarthforgeTerrainRegion.new()
	region.name = "Region_%d_%d" % [completed_key.x, completed_key.y]
	if not _terrain_edits.has(completed_key):
		_terrain_edits[completed_key] = _own_edits_for(completed_key)
	var combined := _edits_for_region(completed_key)
	region.build_from_surface_data(region_size, _seed, completed_key, data, _worker_lod, combined)
	add_child(region)
	_regions[completed_key] = region
	var saved_delta := _delta_store.get_delta(completed_key)
	var density := EarthforgeDensityField.new()
	density.configure(_seed, Vector3(float(completed_key.x) * region_size, CAVE_ORIGIN_Y, float(completed_key.y) * region_size), EarthforgeDensityField.DEFAULT_DIMENSIONS)
	density.import_deltas(saved_delta.get("caves", {}).get("cells", {}))
	_density_fields[completed_key] = density
	var cave := EarthforgeCaveChunk.new()
	cave.name = "Cave_%d_%d" % [completed_key.x, completed_key.y]
	# Cave vertices live in density-field space whose origin is 48 m below ground.
	cave.position = Vector3(0.0, CAVE_ORIGIN_Y, 0.0)
	region.add_child(cave)
	_cave_chunks[completed_key] = cave
	_caves_queued.erase(completed_key)
	region.set_foliage_density(_foliage_density)
	_assembly_budget.enqueue(region.name, "water_and_props", Callable(region, "build_extras"))
	region_entered.emit(completed_key)
	_queue_lod_correction(completed_key)
	if completed_version != _current_surface_version(completed_key):
		# A neighbouring excavation landed while this tile was generating.
		_dirty_surface[completed_key] = true
		if not _pending_rebuild.has(completed_key):
			_pending_rebuild.append(completed_key)

func _schedule_nearby_caves() -> void:
	var viewer := _viewer_camera()
	if viewer == null:
		return
	for key in _density_fields.keys():
		if _caves_queued.has(key) or not _cave_chunks.has(key):
			continue
		var center := Vector3((float(key.x) + 0.5) * region_size, viewer.global_position.y, (float(key.y) + 0.5) * region_size)
		if viewer.global_position.distance_to(center) <= region_size * 1.15:
			var cave: EarthforgeCaveChunk = _cave_chunks[key]
			var density: EarthforgeDensityField = _density_fields[key]
			_caves_queued[key] = true
			_assembly_budget.enqueue(String(_regions[key].name), "cave_mesh", Callable(cave, "rebuild").bind(density))

func _queue_lod_correction(key: Vector2i) -> void:
	# A worker can finish after the camera crosses a region boundary. Re-check
	# against the latest camera position and loaded neighbours before going idle.
	if not _regions.has(key) or not is_instance_valid(_regions[key]):
		return
	var viewer := _viewer_camera()
	if viewer == null:
		return
	var point := Vector3((float(key.x) + 0.5) * region_size, viewer.global_position.y, (float(key.y) + 0.5) * region_size)
	var distance := viewer.global_position.distance_to(point)
	var neighbours: Array = []
	for offset: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var neighbour_key: Vector2i = Vector2i(key.x + int(offset.x), key.y + int(offset.y))
		if _regions.has(neighbour_key) and is_instance_valid(_regions[neighbour_key]):
			neighbours.append((_regions[neighbour_key] as EarthforgeTerrainRegion).lod_level)
	var target := EarthforgeTerrainLOD.constrain_to_neighbours(EarthforgeTerrainLOD.level_for_distance(distance, region_size), neighbours)
	var current: EarthforgeTerrainRegion = _regions[key]
	if current.lod_level != target and not _pending_rebuild.has(key) and not (_worker_running and _worker_key == key):
		_pending_rebuild.append(key)

func _start_next_job() -> void:
	if _worker_running:
		return
	var budget := maxi(1, generation_budget)
	while budget > 0 and (not _pending_rebuild.is_empty() or not _pending.is_empty()):
		var is_rebuild := false
		var key: Vector2i
		if not _pending_rebuild.is_empty():
			key = _pending_rebuild.pop_front()
			is_rebuild = true
		elif not _pending.is_empty():
			key = _pending.pop_front()
		else:
			break
		if is_rebuild and not _regions.has(key):
			continue
		if not is_rebuild and _regions.has(key):
			continue
		_worker_key = key
		var viewer := _viewer_camera()
		var distance := region_size * 8.0
		if viewer != null:
			var center_point := Vector3((float(key.x) + 0.5) * region_size, viewer.global_position.y, (float(key.y) + 0.5) * region_size)
			distance = viewer.global_position.distance_to(center_point)
		var desired_lod := EarthforgeTerrainLOD.level_for_distance(distance, region_size)
		var neighbour_levels: Array = []
		for offset: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var neighbour_key: Vector2i = Vector2i(key.x + int(offset.x), key.y + int(offset.y))
			if _regions.has(neighbour_key):
				var neighbour: EarthforgeTerrainRegion = _regions[neighbour_key]
				neighbour_levels.append(neighbour.lod_level)
		_worker_lod = EarthforgeTerrainLOD.constrain_to_neighbours(desired_lod, neighbour_levels)
		_worker_rebuild = is_rebuild
		_worker_surface_version = _current_surface_version(key)
		var grid := EarthforgeTerrainLOD.grid_for_level(_worker_lod)
		if not _terrain_edits.has(key):
			_terrain_edits[key] = _own_edits_for(key)
		var edits := _edits_for_region(key)
		_worker = Thread.new()
		var task := Callable(EarthforgeTerrainRegion, "generate_surface_data").bind(region_size, _seed, key, grid, edits)
		var error := _worker.start(task)
		if error == OK:
			_worker_running = true
			return
		push_warning("EARTHFORGE: unable to start terrain worker (%s)" % error_string(error))
		_worker = null
		_worker_rebuild = false
		if is_rebuild and _regions.has(key) and is_instance_valid(_regions[key]):
			# Thread start failure: fall back to synchronous generation so edits apply.
			var data := EarthforgeTerrainRegion.generate_surface_data(region_size, _seed, key, grid, edits)
			(_regions[key] as EarthforgeTerrainRegion).rebuild_surface_from_data(data, _worker_lod, edits, true)
			_dirty_surface.erase(key)
		budget -= 1

func _refresh(center: Vector2i) -> void:
	_pending.clear()
	_pending_rebuild.clear()
	var desired: Array[Vector2i] = []
	for z in range(-active_radius, active_radius + 1):
		for x in range(-active_radius, active_radius + 1):
			desired.append(center + Vector2i(x, z))
	desired.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var da := Vector2(a.x - center.x, a.y - center.y).length_squared()
		var db := Vector2(b.x - center.x, b.y - center.y).length_squared()
		return da < db
	)
	var viewer := _viewer_camera()
	for key in desired:
		var distance := region_size * 8.0
		if viewer != null:
			var point := Vector3((float(key.x) + 0.5) * region_size, viewer.global_position.y, (float(key.y) + 0.5) * region_size)
			distance = viewer.global_position.distance_to(point)
		var neighbour_levels: Array = []
		for offset: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var neighbour_key: Vector2i = Vector2i(key.x + int(offset.x), key.y + int(offset.y))
			if _regions.has(neighbour_key):
				neighbour_levels.append((_regions[neighbour_key] as EarthforgeTerrainRegion).lod_level)
		var target_lod := EarthforgeTerrainLOD.constrain_to_neighbours(EarthforgeTerrainLOD.level_for_distance(distance, region_size), neighbour_levels)
		if _regions.has(key):
			var current: EarthforgeTerrainRegion = _regions[key]
			if (current.lod_level != target_lod or _dirty_surface.has(key)) and (not _worker_running or key != _worker_key):
				_pending_rebuild.append(key)
		elif not _worker_running or key != _worker_key:
			_pending.append(key)
	var keep_radius := active_radius + unload_margin
	for raw_key in _regions.keys():
		var key: Vector2i = raw_key
		if absi(key.x - center.x) > keep_radius or absi(key.y - center.y) > keep_radius:
			var node: Node = _regions[key]
			if _terrain_edits.has(key):
				_delta_store.mark_dirty(key, "terrain", "surface", _terrain_edits[key])
				_delta_store.save_region(key)
				_terrain_edits.erase(key)
			if _density_fields.has(key):
				_delta_store.mark_dirty(key, "caves", "cells", _density_fields[key].export_deltas())
				_delta_store.save_region(key)
				_density_fields.erase(key)
			_cave_chunks.erase(key)
			_caves_queued.erase(key)
			_assembly_budget.cancel_owner(String(node.name))
			_pending_rebuild.erase(key)
			_dirty_surface.erase(key)
			_surface_edit_versions.erase(key)
			if is_instance_valid(node):
				node.queue_free()
			_regions.erase(key)
			region_exited.emit(key)

func _exit_tree() -> void:
	if _worker_running and _worker != null:
		_worker.wait_to_finish()
		_worker = null
		_worker_running = false

func carve_cave(world_position: Vector3, radius: float = 2.0) -> int:
	var safe_radius := clampf(radius, EarthforgeDensityField.CELL_SIZE, 8.0)
	var min_key := world_to_region(world_position - Vector3(safe_radius, 0.0, safe_radius))
	var max_key := world_to_region(world_position + Vector3(safe_radius, 0.0, safe_radius))
	var changed := 0
	for z in range(min_key.y, max_key.y + 1):
		for x in range(min_key.x, max_key.x + 1):
			var key := Vector2i(x, z)
			if not _density_fields.has(key):
				continue
			var field: EarthforgeDensityField = _density_fields[key]
			var local := world_position - field.origin
			# The same world-space sphere is rasterized into every loaded density
			# chunk it overlaps, so the saved edits and rebuilt meshes meet at seams.
			var chunk_changed := field.carve_sphere(local, safe_radius)
			if chunk_changed <= 0:
				continue
			changed += chunk_changed
			if _cave_chunks.has(key) and is_instance_valid(_cave_chunks[key]):
				_cave_chunks[key].request_rebuild(field)
			_delta_store.mark_dirty(key, "caves", "cells", field.export_deltas())
			_delta_store.save_region(key)
	return changed

func excavate_surface(world_position: Vector3, radius: float = 2.0, depth: float = 1.5) -> int:
	var key := world_to_region(world_position)
	if not _regions.has(key) or not is_instance_valid(_regions[key]):
		return 0
	var local_center := Vector2(world_position.x - float(key.x) * region_size, world_position.z - float(key.y) * region_size)
	var safe_radius := clampf(radius, 0.5, 8.0)
	var safe_depth := clampf(depth, 0.1, 12.0)
	var edits: Dictionary = _terrain_edits.get(key, {}).duplicate(true)
	var edit_id := "dig_%d" % Time.get_ticks_usec()
	# Guard against two excavations in the same microsecond tick.
	var suffix := 0
	while edits.has(edit_id):
		suffix += 1
		edit_id = "dig_%d_%d" % [Time.get_ticks_usec(), suffix]
	edits[edit_id] = {"center_x": local_center.x, "center_z": local_center.y, "radius": safe_radius, "depth": safe_depth}
	_terrain_edits[key] = edits
	_delta_store.mark_dirty(key, "terrain", "surface", edits)
	_delta_store.save_region(key)
	# The owning tile and any loaded neighbour the excavation circle crosses must
	# regenerate from the same authoritative edit data.
	_mark_surface_dirty(key)
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			if dx == 0 and dz == 0:
				continue
			var neighbour := Vector2i(key.x + dx, key.y + dz)
			if not _regions.has(neighbour) or not is_instance_valid(_regions[neighbour]):
				continue
			if _edit_circle_touches_region(world_position.x, world_position.z, safe_radius, neighbour):
				_mark_surface_dirty(neighbour)
	# Surface mesh/collision creation remains on the main thread; generation is pure worker data.
	_start_next_job()
	return 1

func connect_surface_to_cave(world_position: Vector3, shaft_radius: float = 2.2, depth: float = 15.0) -> int:
	var key := world_to_region(world_position)
	if not _regions.has(key) or not _density_fields.has(key):
		return 0
	var region: EarthforgeTerrainRegion = _regions[key]
	var field: EarthforgeDensityField = _density_fields[key]
	var origin_world := Vector2(float(key.x) * region_size, float(key.y) * region_size)
	# Sample height including the latest excavation edits so the shaft opening
	# starts at the excavated floor instead of hovering at the old surface.
	var surface_y := EarthforgeTerrainRegion._height_seed(world_position.x, world_position.z, _seed, _edits_for_region(key), origin_world)
	var safe_depth := clampf(depth, 6.0, 28.0)
	var safe_radius := clampf(shaft_radius, 1.0, 4.0)
	var changed := 0
	# The top sphere centre sits below the surface so the blended air pocket's
	# crown pokes slightly above the lowered heightfield excavation, making the
	# two editable systems meet without the cave shell protruding above ground.
	var air_pocket_margin := EarthforgeDensityField.CARVE_VALUE + EarthforgeDensityField.EDIT_BLEND_RADIUS
	var top_center_y := surface_y - safe_radius - air_pocket_margin + 0.35
	var local_x := world_position.x - origin_world.x
	var local_z := world_position.z - origin_world.y
	# Overlapping spheres form a continuous excavated shaft from the lowered
	# surface down to the region's tunnel corridor, steering toward the corridor
	# centreline so digging anywhere in the tile opens into the cave network.
	var top_center := Vector3(local_x, top_center_y - CAVE_ORIGIN_Y, local_z)
	var tunnel_center := Vector3(
		local_x,
		field.tunnel_center_y_at(world_position.x) - CAVE_ORIGIN_Y,
		field.tunnel_center_z_at(world_position.x) - field.origin.z
	)
	var path_length := top_center.distance_to(tunnel_center)
	var steps := maxi(4, ceili(maxf(path_length, safe_depth) / 1.5))
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		var center := top_center.lerp(tunnel_center, t)
		changed += field.carve_sphere(center, safe_radius)
	if changed > 0:
		if _cave_chunks.has(key) and is_instance_valid(_cave_chunks[key]):
			_cave_chunks[key].request_rebuild(field)
		_delta_store.mark_dirty(key, "caves", "cells", field.export_deltas())
		_delta_store.save_region(key)
	return changed

func surface_height_at(world_position: Vector3) -> float:
	var key := world_to_region(world_position)
	if not _regions.has(key) or not is_instance_valid(_regions[key]):
		return NAN
	var region: EarthforgeTerrainRegion = _regions[key]
	return region.height_at(world_position.x, world_position.z)

func biome_at(world_position: Vector3) -> String:
	return EarthforgeTerrainRegion.biome_at(world_position.x, world_position.z, _seed)

func get_streaming_stats() -> Dictionary:
	return {
		"loaded": _regions.size(),
		"pending": _pending.size(),
		"rebuilds": _pending_rebuild.size(),
		"active_radius": active_radius,
		"worker_busy": _worker_running,
		"queued_assembly": _assembly_budget._queue.size() if is_instance_valid(_assembly_budget) else 0
	}

func active_region_count() -> int:
	return _regions.size()

func world_to_region(position: Vector3) -> Vector2i:
	return Vector2i(floori(position.x / region_size), floori(position.z / region_size))

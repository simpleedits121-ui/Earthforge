extends Node3D
class_name EarthforgeWorldStreamer
## Bounded region streaming. Terrain sampling runs on one worker; scene/mesh/physics creation stays on the main thread.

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

func _process(delta: float) -> void:
	_timer += delta
	if _timer >= update_interval:
		_timer = 0.0
		var viewer := get_viewport().get_camera_3d()
		if viewer != null:
			var center := world_to_region(viewer.global_position)
			if center != _last_center:
				_last_center = center
			_refresh(center)
	_poll_worker()
	_schedule_nearby_caves()
	_start_next_job()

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
	var viewer := get_viewport().get_camera_3d()
	if viewer == null:
		return
	var center := world_to_region(viewer.global_position)
	if absi(_worker_key.x - center.x) > active_radius or absi(_worker_key.y - center.y) > active_radius:
		return
	if data.is_empty():
		push_warning("EARTHFORGE: terrain worker returned no data for %s" % str(_worker_key))
		return
	if rebuilding:
		if _regions.has(completed_key) and is_instance_valid(_regions[completed_key]):
			# Discard stale geometry when another excavation arrived during this worker job.
			if completed_version == int(_surface_edit_versions.get(completed_key, 0)):
				var existing: EarthforgeTerrainRegion = _regions[completed_key]
				existing.rebuild_surface_from_data(data, _worker_lod, _terrain_edits.get(completed_key, {}))
				_dirty_surface.erase(completed_key)
				_queue_lod_correction(completed_key)
			elif not _pending_rebuild.has(completed_key):
				_pending_rebuild.append(completed_key)
		_worker_rebuild = false
		return
	if _regions.has(_worker_key):
		return
	var region := EarthforgeTerrainRegion.new()
	region.name = "Region_%d_%d" % [_worker_key.x, _worker_key.y]
	var saved_delta := _delta_store.get_delta(_worker_key)
	var terrain_edits: Dictionary = saved_delta.get("terrain", {}).get("surface", {})
	region.build_from_surface_data(region_size, _seed, _worker_key, data, _worker_lod, terrain_edits)
	_terrain_edits[_worker_key] = terrain_edits.duplicate(true)
	add_child(region)
	_regions[_worker_key] = region
	var density := EarthforgeDensityField.new()
	density.configure(_seed, Vector3(float(_worker_key.x) * region_size, -48.0, float(_worker_key.y) * region_size), Vector3i(32, 24, 32))
	density.import_deltas(saved_delta.get("caves", {}).get("cells", {}))
	_density_fields[_worker_key] = density
	var cave := EarthforgeCaveChunk.new()
	cave.name = "Cave_%d_%d" % [_worker_key.x, _worker_key.y]
	cave.position = Vector3.ZERO
	region.add_child(cave)
	_cave_chunks[_worker_key] = cave
	_caves_queued.erase(_worker_key)
	region.set_foliage_density(_foliage_density)
	_assembly_budget.enqueue(region.name, "water_and_props", Callable(region, "build_extras"))
	region_entered.emit(_worker_key)
	_queue_lod_correction(_worker_key)


func _schedule_nearby_caves() -> void:
	var viewer := get_viewport().get_camera_3d()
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
	var viewer := get_viewport().get_camera_3d()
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
	if current.lod_level != target and not _pending_rebuild.has(key):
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
		var viewer := get_viewport().get_camera_3d()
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
		_worker_surface_version = int(_surface_edit_versions.get(key, 0))
		var grid := EarthforgeTerrainLOD.grid_for_level(_worker_lod)
		_worker = Thread.new()
		var edits: Dictionary = _terrain_edits.get(key, {}).duplicate(true)
		if _delta_store != null and (is_rebuild or not _terrain_edits.has(key)):
			edits = _delta_store.get_delta(key).get("terrain", {}).get("surface", {}).duplicate(true)
			_terrain_edits[key] = edits
		var task := Callable(EarthforgeTerrainRegion, "generate_surface_data").bind(region_size, _seed, key, grid, edits)
		var error := _worker.start(task)
		if error == OK:
			_worker_running = true
			return
		push_warning("EARTHFORGE: unable to start terrain worker (%s)" % error_string(error))
		_worker = null
		_worker_rebuild = false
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
	for key in desired:
		var distance := region_size * 8.0
		var viewer := get_viewport().get_camera_3d()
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
	for key in _regions.keys():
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
	var key := world_to_region(world_position)
	if not _density_fields.has(key):
		return 0
	var field: EarthforgeDensityField = _density_fields[key]
	var local := world_position - Vector3(float(key.x) * region_size, -48.0, float(key.y) * region_size)
	var changed := field.carve_sphere(local, radius)
	if changed > 0:
		if _cave_chunks.has(key) and is_instance_valid(_cave_chunks[key]):
			_assembly_budget.enqueue(String(_regions[key].name), "cave_mesh", Callable(_cave_chunks[key], "rebuild").bind(field))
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
	edits[edit_id] = {"center_x": local_center.x, "center_z": local_center.y, "radius": safe_radius, "depth": safe_depth}
	_surface_edit_versions[key] = int(_surface_edit_versions.get(key, 0)) + 1
	_terrain_edits[key] = edits
	_dirty_surface[key] = true
	_delta_store.mark_dirty(key, "terrain", "surface", edits)
	_delta_store.save_region(key)
	var region: EarthforgeTerrainRegion = _regions[key]
	var lod := region.lod_level
	var grid := EarthforgeTerrainLOD.grid_for_level(lod)
	var task := Callable(EarthforgeTerrainRegion, "generate_surface_data").bind(region_size, _seed, key, grid, edits)
	# Surface mesh/collision creation remains on the main thread; generation is pure worker data.
	if _worker_running:
		# Keep edit data authoritative; refresh will schedule a rebuild even if the LOD is unchanged.
		if not _pending_rebuild.has(key) and key != _worker_key:
			_pending_rebuild.append(key)
	else:
		_pending_rebuild.erase(key)
		_worker_key = key
		_worker_lod = lod
		_worker_rebuild = true
		_worker_surface_version = int(_surface_edit_versions.get(key, 0))
		_worker = Thread.new()
		var err := _worker.start(task)
		if err == OK:
			_worker_running = true
		else:
			_worker = null
			_worker_rebuild = false
			var data := EarthforgeTerrainRegion.generate_surface_data(region_size, _seed, key, grid, edits)
			region.rebuild_surface_from_data(data, lod, edits)
	return 1


func connect_surface_to_cave(world_position: Vector3, shaft_radius: float = 2.2, depth: float = 15.0) -> int:
	var key := world_to_region(world_position)
	if not _regions.has(key) or not _density_fields.has(key):
		return 0
	var region: EarthforgeTerrainRegion = _regions[key]
	var field: EarthforgeDensityField = _density_fields[key]
	var surface_y := region.height_at(world_position.x, world_position.z)
	var safe_depth := clampf(depth, 6.0, 28.0)
	var safe_radius := clampf(shaft_radius, 1.0, 4.0)
	var changed := 0
	# Overlapping spheres form a continuous excavated shaft; the lower end joins
	# the pre-existing underground tunnel corridor. The top overlaps the lowered
	# heightfield excavation so the two editable systems meet.
	var steps := maxi(4, ceili(safe_depth / 1.5))
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		var center := Vector3(
			world_position.x - float(key.x) * region_size,
			surface_y - 1.0 - safe_depth * t + 48.0,
			world_position.z - float(key.y) * region_size
		)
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

func active_region_count() -> int:
	return _regions.size()

func world_to_region(position: Vector3) -> Vector2i:
	return Vector2i(floori(position.x / region_size), floori(position.z / region_size))

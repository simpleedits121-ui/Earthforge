extends SceneTree
## Run with: godot --headless --path . --script res://tests/earthforge_smoke_test.gd

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var failures := 0
	var near := EarthforgeTerrainRegion.generate_surface_data(64.0, 481516, Vector2i(0, 0), 48)
	var east := EarthforgeTerrainRegion.generate_surface_data(64.0, 481516, Vector2i(1, 0), 24)
	if near["vertices"].size() != 49 * 49:
		failures += _fail("near LOD vertex count")
	if east["vertices"].size() != 25 * 25:
		failures += _fail("mid LOD vertex count")
	var shared_near: PackedVector3Array = near["vertices"]
	var shared_east: PackedVector3Array = east["vertices"]
	# Shared world edge must evaluate the same deterministic height at common sample positions.
	for i in range(25):
		var fine_index := i * 2 * 49 + 48
		var coarse_index := i * 25
		if absf(shared_near[fine_index].y - shared_east[coarse_index].y) > 0.0001:
			failures += _fail("east/west shared-edge height mismatch")
			break
	# Surface excavation must lower its center, leave the outside untouched, and serialize as primitive JSON.
	var surface_edit := {"test_dig": {"center_x": 32.0, "center_z": 32.0, "radius": 5.0, "depth": 2.0}}
	var base_height := EarthforgeTerrainRegion._height_seed(32.0, 32.0, 481516)
	var dug_height := EarthforgeTerrainRegion._height_seed(32.0, 32.0, 481516, surface_edit)
	if dug_height >= base_height - 1.9:
		failures += _fail("surface excavation delta did not lower terrain center")
	var outside_height := EarthforgeTerrainRegion._height_seed(48.0, 48.0, 481516, surface_edit)
	if absf(outside_height - EarthforgeTerrainRegion._height_seed(48.0, 48.0, 481516)) > 0.0001:
		failures += _fail("surface excavation changed terrain outside its radius")
	if not JSON.stringify(surface_edit).contains("center_x"):
		failures += _fail("surface edit did not serialize as primitive JSON data")

	# Phase 2 regression: the capsule's lower end must align with the player foot origin.
	var world_script: Script = load("res://scripts/world.gd")
	var world_probe = world_script.new()
	world_probe._build_player()
	var probe_player: CharacterBody3D = world_probe.player
	var probe_shape := probe_player.get_node_or_null("PlayerCollision") as CollisionShape3D
	if probe_shape == null or not probe_shape.shape is CapsuleShape3D:
		failures += _fail("player capsule collision node must exist")
	else:
		var probe_capsule := probe_shape.shape as CapsuleShape3D
		var capsule_bottom := probe_shape.position.y - probe_capsule.height * 0.5
		if absf(capsule_bottom - 0.005) > 0.01:
			failures += _fail("player capsule foot offset must align with player origin")
	if probe_player.floor_snap_length < 0.5 or probe_player.motion_mode != CharacterBody3D.MOTION_MODE_GROUNDED:
		failures += _fail("player grounded floor-snap configuration")
	if probe_player.safe_margin <= 0.0:
		failures += _fail("player collision safe margin")
	# Movement must be camera-relative, not derived from the character's turning body.
	world_probe.camera_yaw = 0.0
	probe_player.rotation.y = PI * 0.5
	var forward_move: Vector3 = world_probe._camera_relative_move_direction(Vector2(0.0, -1.0))
	var right_move: Vector3 = world_probe._camera_relative_move_direction(Vector2(1.0, 0.0))
	var diagonal_move: Vector3 = world_probe._camera_relative_move_direction(Vector2(1.0, -1.0))
	if forward_move.distance_to(Vector3(0.0, 0.0, -1.0)) > 0.001:
		failures += _fail("joystick forward must move in camera-forward direction")
	if right_move.distance_to(Vector3.RIGHT) > 0.001:
		failures += _fail("joystick right must move in camera-right direction")
	if absf(diagonal_move.length() - 1.0) > 0.001 or diagonal_move.x <= 0.0 or diagonal_move.z >= 0.0:
		failures += _fail("joystick diagonal movement must be normalized and simultaneous")
	if probe_player.get_node_or_null("CameraPivot") == null:
		failures += _fail("player camera must use an independent yaw pivot")
	if not String(world_probe._river_guidance()).contains("WEST"):
		failures += _fail("low-water river guidance does not indicate the river direction")
	# Phase 4 regression: weather presentation must use one bounded, non-physics GPU emitter.
	world_probe._build_environment()
	if not world_probe.has_method("_open_world_menu") or not world_probe.has_method("_create_new_world") or not world_probe.has_method("_on_world_menu_selected"):
		failures += _fail("persistent world selector handlers are missing")
	if world_probe.weather_particles == null:
		failures += _fail("weather rain emitter was not created")
	else:
		if world_probe.weather_particles.amount > 500 or world_probe.weather_particles.amount <= 0:
			failures += _fail("weather rain particle budget must remain bounded")
		if world_probe.weather_particles.emitting:
			failures += _fail("rain emitter must start disabled until rainy weather")
	if world_probe.world_environment == null or not world_probe.world_environment.fog_enabled:
		failures += _fail("weather presentation requires a configured world environment")
	# Wildlife regression: the mobile ecosystem must create lightweight, valid animal models.
	var wildlife_script: Script = load("res://scripts/wildlife_ecosystem.gd")
	if wildlife_script == null:
		failures += _fail("wildlife ecosystem script could not load")
	else:
		var wildlife_probe = wildlife_script.new()
		var deer: Node3D = wildlife_probe._make_animal({"name": "DEER", "scale": 1.0, "color": Color(0.48, 0.29, 0.16)})
		if deer.get_child_count() < 3:
			failures += _fail("wildlife animal model is missing body/head/legs")
		if deer.name != "DEER":
			failures += _fail("wildlife species identity")
		deer.free()
		wildlife_probe.free()
	# Ecosystem regression: wildlife avoids the river and resource nodes have a timed regrowth loop.
	var wildlife_check = load("res://scripts/wildlife_ecosystem.gd").new()
	if not wildlife_check._is_river_corridor(Vector3(-22.0, 0.0, 0.0)):
		failures += _fail("wildlife river corridor detection")
	if wildlife_check._is_river_corridor(Vector3(18.0, 0.0, 0.0)):
		failures += _fail("wildlife river corridor false positive")
	wildlife_check.free()
	var edit_script: Script = load("res://scripts/world_edit_system.gd")
	if edit_script == null or not edit_script.new().has_method("_process"):
		failures += _fail("resource regrowth process loop is missing")
	world_probe.free()

	var lod_region := EarthforgeTerrainRegion.new()
	lod_region.build_from_surface_data(64.0, 481516, Vector2i(0, 0), near, 2)
	if lod_region.lod_level != 2:
		failures += _fail("terrain region did not retain generated LOD level")
	lod_region.free()
	if EarthforgeTerrainLOD.grid_for_level(0) != 48 or EarthforgeTerrainLOD.grid_for_level(3) != 6:
		failures += _fail("LOD grid selection")
	if EarthforgeTerrainLOD.constrain_to_neighbours(3, [0]) != 1:
		failures += _fail("LOD neighbour upper-detail constraint")
	if EarthforgeTerrainLOD.constrain_to_neighbours(0, [3]) != 2:
		failures += _fail("LOD neighbour lower-detail constraint")
	if EarthforgeTerrainLOD.constrain_to_neighbours(3, []) != 3:
		failures += _fail("LOD unconstrained selection")
	if EarthforgeTerrainLOD.constrain_to_neighbours(3, [0, 3]) != 2:
		failures += _fail("LOD conflicting-neighbour minimax selection")

	# A narrow test tile can be intersected by the river on only some rows.
	# Every generated index must still address an emitted vertex.
	var water_region := EarthforgeTerrainRegion.new()
	water_region.region_size = 16.0
	water_region.coord = Vector2i(-1, 0)
	water_region._build_water()
	if water_region.get_child_count() == 0:
		failures += _fail("partial river intersection produced no water mesh")
	else:
		var water_node := water_region.get_child(0) as MeshInstance3D
		var water_arrays: Array = water_node.mesh.surface_get_arrays(0)
		var water_vertices: PackedVector3Array = water_arrays[Mesh.ARRAY_VERTEX]
		var water_indices: PackedInt32Array = water_arrays[Mesh.ARRAY_INDEX]
		if water_indices.is_empty() or water_indices.size() % 3 != 0:
			failures += _fail("partial river intersection produced invalid triangle list")
		for index in water_indices:
			if index < 0 or index >= water_vertices.size():
				failures += _fail("partial river intersection produced out-of-range index")
				break
	water_region.free()

	var field := EarthforgeDensityField.new()
	field.configure(481516, Vector3(0.0, -48.0, 0.0), Vector3i(32, 24, 32))
	# The cave field must not emit a duplicate copy of the outdoor ground surface.
	# At an above-ground sample outside the tunnel corridor, density remains solid
	# (negative), so marching tetrahedra cannot create a floating surface cap.
	var surface_y := EarthforgeTerrainRegion._height_seed(24.0, 24.0, 481516)
	var above_surface_local := Vector3(24.0, surface_y + 50.0, 24.0)
	if field.sample_local(above_surface_local) >= EarthforgeDensityField.ISO_LEVEL:
		failures += _fail("cave density field leaked into outdoor surface/air")
	var before := field.export_deltas().size()
	var changed := field.carve_sphere(Vector3(24.0, 35.0, 24.0), 3.5)
	if changed <= 0 or field.export_deltas().size() <= before:
		failures += _fail("cave carve delta")
	# Mesh extraction samples every 4 m while edits are stored every 2 m.
	# Verify a grid-aligned sample sees a nearby carve rather than skipping it.
	if field.sample_local(Vector3(24.0, 36.0, 24.0)) <= EarthforgeDensityField.ISO_LEVEL:
		failures += _fail("coarse cave sample did not detect carved cell")
	var cave_data := EarthforgeCaveChunk.generate_mesh_data(field)
	var cave_vertices: PackedVector3Array = cave_data.get("vertices", PackedVector3Array())
	var cave_normals: PackedVector3Array = cave_data.get("normals", PackedVector3Array())
	if cave_vertices.is_empty() or cave_vertices.size() != cave_normals.size():
		failures += _fail("worker-safe cave mesh extraction data")

	var cave_bundle := EarthforgeCaveChunk.generate_mesh_bundle(field)
	var collision_vertices: PackedVector3Array = cave_bundle.get("collision_vertices", PackedVector3Array())
	if collision_vertices.is_empty() or collision_vertices.size() % 3 != 0:
		failures += _fail("coarse cave collision mesh data")
	if collision_vertices.size() >= cave_vertices.size():
		failures += _fail("coarse cave collision did not reduce geometry")

	# A valid visual mesh with no collision triangles must not leave an empty physics body.
	var visual_only := EarthforgeCaveChunk.new()
	visual_only._apply_mesh_data({
		"vertices": PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP]),
		"normals": PackedVector3Array([Vector3.FORWARD, Vector3.FORWARD, Vector3.FORWARD]),
		"collision_vertices": PackedVector3Array()
	})
	if visual_only.mesh == null or is_instance_valid(visual_only.collision_body):
		failures += _fail("empty cave collision data created a physics body")
	visual_only.free()

	# Exercise the actual JSON-backed region store, not only the in-memory density dictionary.
	var test_world_id := "automated_smoke_test"
	var region_key := Vector2i(91, -37)
	var expected_cells := field.export_deltas()
	var writer := EarthforgeRegionDeltaStore.new()
	writer.world_id = test_world_id
	root.add_child(writer)
	writer.mark_dirty(region_key, "caves", "cells", expected_cells)
	if not writer.save_region(region_key):
		failures += _fail("region delta save")
	var reader := EarthforgeRegionDeltaStore.new()
	reader.world_id = test_world_id
	root.add_child(reader)
	var loaded := reader.get_delta(region_key)
	var loaded_caves: Dictionary = loaded.get("caves", {})
	var loaded_cells: Dictionary = loaded_caves.get("cells", {})
	if loaded_cells != expected_cells:
		failures += _fail("region cave delta round trip")
	# Editing a second category after loading an existing region must preserve
	# the first category instead of replacing the complete region payload.
	writer.mark_dirty(region_key, "structures", "placed", {"count": 2})
	writer.mark_dirty(region_key, "resources", "harvested", {"node_a": true})
	if not writer.save_region(region_key):
		failures += _fail("multi-category region delta save")
	var merged := reader.get_delta(region_key)
	if merged.get("caves", {}).get("cells", {}) != expected_cells:
		failures += _fail("region save erased previously persisted cave edits")
	if merged.get("structures", {}).get("placed", {}).get("count", 0) != 2:
		failures += _fail("region save lost newly persisted structure edits")
	if not merged.get("resources", {}).get("harvested", {}).get("node_a", false):
		failures += _fail("region save lost harvested resource state")
	if not writer.save_world_state(test_world_id, {"inventory": {"wood": 7, "stone": 3}, "tool_durability": 42}):
		failures += _fail("player state save")
	if not writer.save_world_state(test_world_id, {"inventory": {"wood": 9, "stone": 3}, "tool_durability": 39}):
		failures += _fail("player state atomic replacement")
	var player_state := reader.load_world_state(test_world_id)
	if player_state.get("inventory", {}).get("wood", 0) != 9 or player_state.get("tool_durability", 0) != 39:
		failures += _fail("player inventory/tool state round trip")
	var save_path := ProjectSettings.globalize_path("user://earthforge/worlds/%s/region_%d_%d.delta.json" % [test_world_id, region_key.x, region_key.y])
	if FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(save_path)
	var player_path := ProjectSettings.globalize_path("user://earthforge/worlds/%s/player_state.json" % test_world_id)
	if FileAccess.file_exists(player_path):
		DirAccess.remove_absolute(player_path)

	# Save-slot index, metadata, migration and write-ahead journal recovery.
	var slot_id := "phase3_slot_test"
	var active_before_create := writer.get_active_slot_id()
	if not writer.create_save_slot(slot_id, {"display_name": "Phase 3 Test", "world_seed": 998877}):
		failures += _fail("save slot creation")
	if writer.get_active_slot_id() != active_before_create:
		failures += _fail("creating a save slot changed the active slot")
	if not writer.activate_save_slot(slot_id):
		failures += _fail("save slot activation")
	if not writer.create_save_slot("phase3_slot_second", {"display_name": "Second Slot"}):
		failures += _fail("second save slot creation")
	if writer.get_active_slot_id() != slot_id:
		failures += _fail("creating another slot did not preserve active selection")
	if writer.create_save_slot("../invalid", {}):
		failures += _fail("save slot accepted path traversal")
	var slots := writer.list_save_slots()
	var found_slot := false
	for slot in slots:
		if slot.get("slot_id", "") == slot_id and slot.get("display_name", "") == "Phase 3 Test":
			found_slot = true
	if not found_slot:
		failures += _fail("save slot index round trip")
	var metadata := writer.load_world_metadata(slot_id)
	if metadata.get("world_seed", 0) != 998877:
		failures += _fail("world metadata round trip")
	if not writer.save_world_state(slot_id, {"world_seed": 998877, "hunger": 71.0}):
		failures += _fail("slot player state save")
	var slot_state := writer.load_world_state(slot_id)
	if slot_state.get("schema_version", 0) != EarthforgeRegionDeltaStore.VERSION or slot_state.get("hunger", 0.0) != 71.0:
		failures += _fail("slot state schema round trip")
	# Simulate an interrupted transaction: a valid journal with a newer payload
	# must be replayed before the next read.
	var journal_path := ProjectSettings.globalize_path("user://earthforge/worlds/%s/player_state.json.journal" % slot_id)
	var journal_file := FileAccess.open(journal_path, FileAccess.WRITE)
	if journal_file == null:
		failures += _fail("journal fixture creation")
	else:
		journal_file.store_string(JSON.stringify({"version": 1, "payload": {"version": 2, "state": {"world_seed": 998877, "hunger": 22.0}}}))
		journal_file.close()
	var recovered := writer.load_world_state(slot_id)
	if recovered.get("hunger", 0.0) != 22.0:
		failures += _fail("write-ahead journal recovery")
	# A legacy v1 player-state envelope upgrades in memory without dropping fields.
	var legacy_path := ProjectSettings.globalize_path("user://earthforge/worlds/%s/player_state.json" % slot_id)
	var legacy_file := FileAccess.open(legacy_path, FileAccess.WRITE)
	if legacy_file != null:
		legacy_file.store_string(JSON.stringify({"version": 1, "state": {"hunger": 55.0, "inventory": {"wood": 4}}}))
		legacy_file.close()
	var legacy_state := writer.load_world_state(slot_id)
	if legacy_state.get("schema_version", 0) != 2 or legacy_state.get("world_seed", 0) != 481516 or legacy_state.get("inventory", {}).get("wood", 0) != 4:
		failures += _fail("legacy player-state migration")
	var slot_dir := ProjectSettings.globalize_path("user://earthforge/worlds/%s" % slot_id)
	var slot_files := DirAccess.open(slot_dir)
	if slot_files != null:
		for filename in slot_files.get_files():
			DirAccess.remove_absolute(slot_dir.path_join(filename))
		DirAccess.remove_absolute(slot_dir)
	var index_path := ProjectSettings.globalize_path("user://earthforge/slots.json")
	if FileAccess.file_exists(index_path):
		DirAccess.remove_absolute(index_path)

	writer.free()
	reader.free()

	# Climate determinism, seasonal boundaries, transitions and persistence.
	var climate_a := EarthforgeClimateSystem.new()
	var climate_b := EarthforgeClimateSystem.new()
	climate_a.configure(481516, 15)
	climate_b.configure(481516, 15)
	if climate_a.snapshot() != climate_b.snapshot():
		failures += _fail("climate seed determinism")
	if climate_a.season_index(0) != 0 or climate_a.season_index(7) != 1 or climate_a.season_index(21) != 3:
		failures += _fail("season cycle boundaries")
	climate_a.advance(180.0, 15)
	if climate_a.weather_index == climate_b.weather_index:
		failures += _fail("weather transition did not advance")
	var climate_saved := climate_a.export_state()
	var climate_restored := EarthforgeClimateSystem.new()
	climate_restored.import_state(climate_saved, 15)
	if climate_restored.export_state() != climate_saved:
		failures += _fail("climate state save/load round trip")
	if float(climate_restored.snapshot().get("sunlight_multiplier", 0.0)) <= 0.0:
		failures += _fail("climate sunlight multiplier invalid")
	climate_a.free()
	climate_b.free()
	climate_restored.free()

	var mobile_low := EarthforgeMobileQualityProfile.settings_for_tier(0)
	var mobile_high := EarthforgeMobileQualityProfile.settings_for_tier(2)
	if bool(mobile_low["shadow_enabled"]) or float(mobile_low["render_scale"]) >= 1.0:
		failures += _fail("mobile low tier must disable shadows and reduce 3D render scale")
	if float(mobile_high["render_scale"]) <= float(mobile_low["render_scale"]):
		failures += _fail("quality tiers must increase render scale with available headroom")

	if failures == 0:
		print("EARTHFORGE SMOKE TESTS PASSED")
	else:
		push_error("EARTHFORGE SMOKE TESTS FAILED: %d" % failures)
	quit(failures)

func _fail(message: String) -> int:
	push_error(message)
	return 1

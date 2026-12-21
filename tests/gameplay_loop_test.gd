extends SceneTree
## Regression tests for cave collision geometry, biomes, crafting/building/survival loop,
## mobile HUD non-overlap, and performance governor metrics.
## Run with: godot --headless --path . --script res://tests/gameplay_loop_test.gd

var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(cond: bool, msg: String) -> void:
	if not cond:
		failures += 1
		push_error("GAMEPLAY TEST FAIL: " + msg)

func _run() -> void:
	# 1. Cave collision faces must NOT prepend zero-filled vertices (old resize()+append() bug).
	var cave := EarthforgeCaveChunk.new()
	var tri := PackedVector3Array([
		Vector3(10.0, 2.0, 5.0),
		Vector3(14.0, 2.0, 5.0),
		Vector3(10.0, 6.0, 5.0)
	])
	var norms := PackedVector3Array([Vector3.FORWARD, Vector3.FORWARD, Vector3.FORWARD])
	cave._apply_mesh_data({"vertices": tri, "normals": norms, "collision_vertices": tri})
	_check(is_instance_valid(cave.collision_body), "valid cave triangle must create collision body")
	if is_instance_valid(cave.collision_body):
		var col_shape := cave.collision_body.get_node_or_null("CaveShape") as CollisionShape3D
		_check(col_shape != null and col_shape.shape is ConcavePolygonShape3D, "cave collision shape must be concave polygon")
		if col_shape != null and col_shape.shape is ConcavePolygonShape3D:
			var faces := (col_shape.shape as ConcavePolygonShape3D).get_faces()
			_check(faces.size() == 3, "cave collision must have exactly 3 face vertices, got %d" % faces.size())
			if faces.size() == 3:
				_check(faces[0].is_equal_approx(Vector3(10.0, 2.0, 5.0)), "cave collision must not contain zero-origin garbage vertices")
	cave.free()

	# 2. Biome classification and ambient temperature response.
	var river_x := EarthforgeTerrainRegion.river_center_x(0.0)
	_check(EarthforgeTerrainRegion.biome_at(river_x, 0.0, 481516) == "RIVERBANK", "river corridor must classify as RIVERBANK")
	var valid_biomes := ["RIVERBANK", "MEADOW", "FOREST", "HIGHLANDS", "ALPINE"]
	_check(valid_biomes.has(EarthforgeTerrainRegion.biome_at(45.0, 45.0, 481516)), "non-river point must classify into a valid biome")
	var summer_day := EarthforgeTerrainRegion.ambient_celsius_for_biome("MEADOW", 1, 1.0, 0)
	var winter_night := EarthforgeTerrainRegion.ambient_celsius_for_biome("ALPINE", 3, 0.0, 2)
	_check(summer_day > winter_night + 15.0, "summer day meadow must be much warmer than winter night alpine")

	# 3. Performance governor rolling metrics.
	var gov := EarthforgePerformanceGovernor.new()
	root.add_child(gov)
	gov._process(0.016)
	gov._process(0.020)
	gov._process(1.0)
	var perf_snap := gov.snapshot()
	_check(perf_snap.has("p95_frame_ms") and float(perf_snap["p95_frame_ms"]) > 0.0, "perf governor must compute p95_frame_ms")
	_check(perf_snap.has("memory_mb") and float(perf_snap["memory_mb"]) > 0.0, "perf governor must report static memory_mb")
	gov.free()

	# 4. World edit system: herb material, crafting recipes, multi-piece snapped building, shelter/fire, refund.
	var slot_id := "gameplay_loop_test_slot"
	var streamer := EarthforgeWorldStreamer.new()
	streamer.region_size = 64.0
	root.add_child(streamer)
	streamer._delta_store.world_id = slot_id
	var region := EarthforgeTerrainRegion.new()
	region.build(64.0, 481516, Vector2i(0, 0))
	streamer.add_child(region)
	streamer._regions[Vector2i(0, 0)] = region
	var edits := EarthforgeWorldEditSystem.new()
	root.add_child(edits)
	edits.configure(streamer, 481516)
	var herb_mat := edits._resource_material("herb")
	_check(herb_mat.albedo_color.g > herb_mat.albedo_color.r and herb_mat.albedo_color.g > herb_mat.albedo_color.b, "herb material must be green")
	var inv_text := edits.inventory_text()
	for token in ["WOOD", "STONE", "ORE", "HERB", "SALVE", "FIRE", "PICK", "AXE"]:
		_check(inv_text.contains(token), "inventory_text missing %s" % token)

	# Empty inventory must explain missing materials instead of blaming region loading.
	edits.inventory = {"wood": 0, "stone": 0, "ore": 0, "herb": 0, "campfire": 0, "salve": 0}
	var fail_build := edits.place_structure_detailed(Vector3(10.0, 0.0, 10.0), "foundation")
	_check(not bool(fail_build.get("ok", true)) and String(fail_build.get("message", "")).contains("needs"), "build failure must report missing material cost")

	# Craft pickaxe, axe, campfire, salve.
	edits.inventory = {"wood": 20, "stone": 15, "ore": 0, "herb": 4, "campfire": 0, "salve": 0}
	_check(bool(edits.craft_recipe("pickaxe").get("ok", false)), "craft pickaxe failed")
	_check(edits.tool_durability == 100, "pickaxe must start at 100% durability")
	_check(bool(edits.craft_recipe("axe").get("ok", false)), "craft axe failed")
	_check(edits.axe_durability == 100, "axe must start at 100% durability")
	_check(bool(edits.craft_recipe("campfire").get("ok", false)), "craft campfire kit failed")
	_check(int(edits.inventory["campfire"]) == 1, "campfire kit must increment inventory")
	_check(bool(edits.craft_recipe("salve").get("ok", false)), "craft herbal salve failed")
	_check(int(edits.inventory["salve"]) == 1, "salve must increment inventory")

	# Place snapped foundation, wall, and campfire kit.
	var foundation_y := region.height_at(9.0, 12.0)
	var built_f := edits.place_structure_detailed(Vector3(10.1, foundation_y, 11.8), "foundation")
	_check(bool(built_f.get("ok", false)), "foundation build failed: " + String(built_f.get("message", "")))
	_check(edits.has_shelter_near(Vector3(9.0, foundation_y, 12.0)), "foundation must grant shelter proximity")
	var built_w := edits.place_structure_detailed(Vector3(12.2, foundation_y, 12.1), "wall", PI * 0.5)
	_check(bool(built_w.get("ok", false)), "wall build failed: " + String(built_w.get("message", "")))
	var fire_y := region.height_at(14.0, 14.0)
	var built_c := edits.place_structure_detailed(Vector3(14.0, fire_y, 14.0), "campfire")
	_check(bool(built_c.get("ok", false)), "campfire placement failed: " + String(built_c.get("message", "")))
	_check(int(edits.inventory["campfire"]) == 0, "placing campfire must consume crafted kit first")
	_check(edits.has_campfire_near(Vector3(14.0, fire_y, 14.0)), "campfire proximity detection failed")

	# Verify campfire node includes an OmniLight3D for warm nighttime visibility.
	var has_fire_light := false
	for child in region.get_children():
		if String(child.name).begins_with("Placed_"):
			for sub in child.get_children():
				if sub is OmniLight3D:
					has_fire_light = true
	_check(has_fire_light, "placed campfire must include an OmniLight3D")

	# Refund materials on dismantle.
	var wood_before := int(edits.inventory["wood"])
	_check(edits.remove_nearest_structure(Vector3(9.0, foundation_y, 12.0)), "remove foundation failed")
	_check(int(edits.inventory["wood"]) > wood_before, "removing structure must refund partial wood")

	# Consumables.
	_check(edits.use_salve(), "use_salve failed")
	_check(edits.consume_herb(), "consume_herb failed")

	# Mining ore without pickaxe must return ok=false (so progression cannot fake-advance).
	edits.tool_durability = 0
	var ore_node := edits._create_resource_node("test_ore_node", "ore", Vector3(25.0, region.height_at(25.0, 25.0), 25.0))
	region.add_child(ore_node)
	edits._resource_nodes["test_ore_node"] = ore_node
	var ore_try := edits.harvest_nearest_detailed(ore_node.global_position, 5.0, "ore")
	_check(not bool(ore_try.get("ok", true)), "ore mining without pickaxe must fail")
	_check(String(ore_try.get("message", "")).contains("pickaxe"), "ore mining error must mention pickaxe")

	# Clean up test save files.
	var test_dir := ProjectSettings.globalize_path("user://earthforge/worlds/%s" % slot_id)
	var da := DirAccess.open(test_dir)
	if da != null:
		for f in da.get_files():
			DirAccess.remove_absolute(test_dir.path_join(f))
		DirAccess.remove_absolute(test_dir)
	edits.free()
	streamer.free()

	# 5. World HUD must include non-overlapping JUMP button and death overlay.
	var world_probe = load("res://scripts/world.gd").new()
	root.add_child(world_probe)
	var jump_btn: Button = null
	var action_rects: Array[Rect2] = []
	var action_names: Array[String] = []
	for child in world_probe.get_children():
		if child is CanvasLayer:
			for node in child.get_children():
				if node is Button:
					var rect := Rect2(node.offset_left, node.offset_top, node.offset_right - node.offset_left, node.offset_bottom - node.offset_top)
					if node.text == "JUMP":
						jump_btn = node
					if node.anchor_top == 1.0:
						for idx in range(action_rects.size()):
							_check(not rect.intersects(action_rects[idx]), "HUD buttons overlap: %s and %s" % [node.text, action_names[idx]])
						action_rects.append(rect)
						action_names.append(node.text)
	_check(jump_btn != null, "mobile HUD must include a dedicated JUMP button")
	_check(world_probe.survival_model != null, "world must integrate EarthforgeSurvivalModel")
	_check(is_instance_valid(world_probe.death_overlay), "world must include death/respawn overlay")
	world_probe.free()

	# 6. Wildlife ecosystem helper API.
	var wildlife = load("res://scripts/wildlife_ecosystem.gd").new()
	_check(wildlife.has_method("get_animal_count") and wildlife.has_method("nearest_animal_distance"), "wildlife missing helper API")
	wildlife.free()

	if failures == 0:
		print("EARTHFORGE GAMEPLAY LOOP TESTS PASSED")
	else:
		push_error("EARTHFORGE GAMEPLAY LOOP TESTS FAILED: %d" % failures)
	quit(failures)

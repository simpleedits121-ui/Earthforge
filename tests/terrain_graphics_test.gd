extends SceneTree
## Terrain, cave, excavation, persistence, LOD and graphics regressions.
## Run with: godot --headless --path . --script res://tests/terrain_graphics_test.gd

var _failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error("TERRAIN/GRAPHICS TEST: " + message)

func _wait_frames(count: int) -> void:
	for _i in range(count):
		await process_frame

func _wait_until(predicate: Callable, max_frames: int = 2400) -> bool:
	for _i in range(max_frames):
		if predicate.call():
			return true
		await process_frame
	return bool(predicate.call())

func _run() -> void:
	_test_surface_data_and_boundaries()
	_test_heights_and_edits()
	_test_region_collision_and_extras()
	_test_lod_transitions()
	_test_density_and_cave_geometry()
	_test_graphics_assets_and_scene()
	_test_world_environment()
	await _test_streamer_excavation_cave_and_persistence()
	if _failures == 0:
		print("EARTHFORGE TERRAIN/GRAPHICS TESTS PASSED")
	else:
		push_error("EARTHFORGE TERRAIN/GRAPHICS TESTS FAILED: %d" % _failures)
	quit(_failures)

# ---------------------------------------------------------------------------
# Terrain surface validity, winding and shared boundaries
# ---------------------------------------------------------------------------

func _validate_surface_data(data: Dictionary, expected_grid: int, label: String) -> void:
	var vertices: PackedVector3Array = data.get("vertices", PackedVector3Array())
	var normals: PackedVector3Array = data.get("normals", PackedVector3Array())
	var colors: PackedColorArray = data.get("colors", PackedColorArray())
	var uvs: PackedVector2Array = data.get("uvs", PackedVector2Array())
	var indices: PackedInt32Array = data.get("indices", PackedInt32Array())
	var rows := expected_grid + 1
	_check(int(data.get("grid", -1)) == expected_grid, "%s grid metadata" % label)
	_check(vertices.size() == rows * rows, "%s vertex count" % label)
	_check(normals.size() == vertices.size(), "%s normal count" % label)
	_check(colors.size() == vertices.size(), "%s color count" % label)
	_check(uvs.size() == vertices.size(), "%s uv count" % label)
	_check(not indices.is_empty() and indices.size() % 3 == 0 and indices.size() == expected_grid * expected_grid * 6, "%s triangle index count" % label)
	for vertex in vertices:
		if not vertex.is_finite():
			_check(false, "%s non-finite vertex" % label)
			break
	for normal in normals:
		if not normal.is_finite() or absf(normal.length() - 1.0) > 0.02 or normal.y <= 0.0:
			_check(false, "%s invalid vertex normal" % label)
			break
	var inverted := 0
	for i in range(0, indices.size(), 3):
		var ia := indices[i]
		var ib := indices[i + 1]
		var ic := indices[i + 2]
		if ia < 0 or ib < 0 or ic < 0 or ia >= vertices.size() or ib >= vertices.size() or ic >= vertices.size():
			_check(false, "%s out-of-range index" % label)
			return
		var a := vertices[ia]
		var b := vertices[ib]
		var c := vertices[ic]
		# Godot front face normal for order (a, b, c) is (c - a) x (b - a).
		var front := (c - a).cross(b - a)
		if front.length_squared() <= 1e-10 or front.y <= 0.0:
			inverted += 1
	_check(inverted == 0, "%s has %d non-upward or degenerate triangles" % [label, inverted])
	# Vertex ordering must remain z-major rows for boundary lookup and compatibility.
	var step := 64.0 / float(expected_grid)
	var order_ok := true
	for z in range(rows):
		for x in range(rows):
			var v := vertices[z * rows + x]
			if absf(v.x - float(x) * step) > 0.001 or absf(v.z - float(z) * step) > 0.001:
				order_ok = false
				break
		if not order_ok:
			break
	_check(order_ok, "%s vertex row layout" % label)

func _test_surface_data_and_boundaries() -> void:
	for seed_value in [481516, 7, 998877]:
		for grid in [48, 24, 12, 6]:
			var data := EarthforgeTerrainRegion.generate_surface_data(64.0, seed_value, Vector2i(0, 0), grid)
			_validate_surface_data(data, grid, "seed %d grid %d" % [seed_value, grid])
	# Shared boundaries across positive and negative coordinates, at equal and mixed LOD.
	var pairs := [
		[Vector2i(0, 0), 48, Vector2i(1, 0), 24],
		[Vector2i(-1, -1), 24, Vector2i(0, -1), 48],
		[Vector2i(-1, 2), 48, Vector2i(-1, 3), 12],
		[Vector2i(2, -3), 12, Vector2i(2, -2), 24],
	]
	for seed_value in [481516, 998877]:
		for pair in pairs:
			var coord_a: Vector2i = pair[0]
			var grid_a: int = pair[1]
			var coord_b: Vector2i = pair[2]
			var grid_b: int = pair[3]
			var data_a := EarthforgeTerrainRegion.generate_surface_data(64.0, seed_value, coord_a, grid_a)
			var data_b := EarthforgeTerrainRegion.generate_surface_data(64.0, seed_value, coord_b, grid_b)
			_validate_surface_data(data_a, grid_a, "boundary A %s" % str(coord_a))
			_validate_surface_data(data_b, grid_b, "boundary B %s" % str(coord_b))
			var va: PackedVector3Array = data_a["vertices"]
			var vb: PackedVector3Array = data_b["vertices"]
			var rows_a := grid_a + 1
			var rows_b := grid_b + 1
			var max_mismatch := 0.0
			if coord_b == coord_a + Vector2i(1, 0):
				# Vertical edge: A's east border (x = grid_a) against B's west border (x = 0).
				# Iterate over the coarser tile's vertices and index the finer tile between them.
				if grid_a >= grid_b:
					var ratio := grid_a / grid_b
					for i in range(rows_b):
						var fa := (i * ratio) * rows_a + grid_a
						var fb := i * rows_b
						max_mismatch = maxf(max_mismatch, absf(va[fa].y - vb[fb].y))
				else:
					var ratio := grid_b / grid_a
					for i in range(rows_a):
						var fa := i * rows_a + grid_a
						var fb := (i * ratio) * rows_b
						max_mismatch = maxf(max_mismatch, absf(va[fa].y - vb[fb].y))
			elif coord_b == coord_a + Vector2i(0, 1):
				# Horizontal edge: A's south border (z = grid_a) against B's north border (z = 0).
				if grid_a >= grid_b:
					var ratio := grid_a / grid_b
					for i in range(rows_b):
						var fa := grid_a * rows_a + i * ratio
						var fb := i
						max_mismatch = maxf(max_mismatch, absf(va[fa].y - vb[fb].y))
				else:
					var ratio := grid_b / grid_a
					for i in range(rows_a):
						var fa := grid_a * rows_a + i
						var fb := i * ratio
						max_mismatch = maxf(max_mismatch, absf(va[fa].y - vb[fb].y))
			else:
				continue
			_check(max_mismatch < 0.001, "shared boundary mismatch %s/%s seed %d: %f" % [str(coord_a), str(coord_b), seed_value, max_mismatch])
	# Seed changes must produce different landforms (not a constant/flat surface).
	var seed_a := EarthforgeTerrainRegion.generate_surface_data(64.0, 481516, Vector2i(0, 0), 12)
	var seed_b := EarthforgeTerrainRegion.generate_surface_data(64.0, 998877, Vector2i(0, 0), 12)
	var va_seed: PackedVector3Array = seed_a["vertices"]
	var vb_seed: PackedVector3Array = seed_b["vertices"]
	var max_seed_delta := 0.0
	for i in range(va_seed.size()):
		max_seed_delta = maxf(max_seed_delta, absf(va_seed[i].y - vb_seed[i].y))
	_check(max_seed_delta > 1.0, "different world seeds did not change terrain height")
	# Determinism: generating the same tile twice yields identical data.
	var repeat := EarthforgeTerrainRegion.generate_surface_data(64.0, 481516, Vector2i(0, 0), 12)
	_check(seed_a["vertices"] == repeat["vertices"] and seed_a["indices"] == repeat["indices"], "terrain generation is not deterministic")

func _test_heights_and_edits() -> void:
	var seed_value := 481516
	var data := EarthforgeTerrainRegion.generate_surface_data(64.0, seed_value, Vector2i(0, 0), 24)
	var vertices: PackedVector3Array = data["vertices"]
	var rows := 25
	# Mesh heights must match direct analytic sampling at the same world coordinates.
	var max_error := 0.0
	for z in [0, 5, 12, 24]:
		for x in [0, 7, 24]:
			var v := vertices[z * rows + x]
			max_error = maxf(max_error, absf(v.y - EarthforgeTerrainRegion._height_seed(v.x, v.z, seed_value)))
	_check(max_error < 0.0001, "mesh vertices diverged from analytic height sampling: %f" % max_error)
	# River corridor: submerged bed and gentle banks shared with gameplay code.
	for z in [-40.0, 0.0, 18.5, 77.0]:
		var center := EarthforgeTerrainRegion.river_center_x(z)
		var level := EarthforgeTerrainRegion.river_level(z)
		var bed := EarthforgeTerrainRegion._height_seed(center, z, seed_value)
		_check(bed < level - 0.5, "river bed is not below water level at z=%f" % z)
		var bank := EarthforgeTerrainRegion._height_seed(center + 20.0, z, seed_value)
		_check(bank > bed, "river bank did not rise above the river bed at z=%f" % z)
	# Edits are stored local to their owning tile and translate correctly.
	var edit := {"dig": {"center_x": 32.0, "center_z": 32.0, "radius": 5.0, "depth": 2.0}}
	var origin_east := Vector2(64.0, 0.0)
	var base_east := EarthforgeTerrainRegion._height_seed(96.0, 32.0, seed_value)
	var dug_east := EarthforgeTerrainRegion._height_seed(96.0, 32.0, seed_value, edit, origin_east)
	_check(absf((base_east - dug_east) - 2.0) < 0.001, "region-origin edit did not lower world center by depth")
	_check(absf(EarthforgeTerrainRegion._height_seed(96.0, 32.0, seed_value, edit) - base_east) < 0.0001, "zero-origin edit changed the wrong world location")
	var data_east := EarthforgeTerrainRegion.generate_surface_data(64.0, seed_value, Vector2i(1, 0), 24, edit)
	var east_vertices: PackedVector3Array = data_east["vertices"]
	var east_rows := 25
	var lowered_center := false
	var outside_untouched := true
	for z in range(east_rows):
		for x in range(east_rows):
			var v := east_vertices[z * east_rows + x]
			var expected := EarthforgeTerrainRegion._height_seed(v.x + 64.0, v.z, seed_value, edit, origin_east)
			if absf(v.y - expected) > 0.0001:
				outside_untouched = false
			if absf(v.x - 32.0) < 0.01 and absf(v.z - 32.0) < 0.01 and absf(v.y - (EarthforgeTerrainRegion._height_seed(96.0, 32.0, seed_value) - 2.0)) < 0.01:
				lowered_center = true
	_check(lowered_center, "excavated region mesh center did not drop by the edit depth")
	_check(outside_untouched, "excavated region mesh diverged from edited analytic height")
	# Invalid edits are ignored safely.
	var invalid := {"zero": {"center_x": 32.0, "center_z": 32.0, "radius": 4.0, "depth": 0.0}, "bad": "not a dictionary"}
	_check(absf(EarthforgeTerrainRegion._height_seed(32.0, 32.0, seed_value, invalid) - EarthforgeTerrainRegion._height_seed(32.0, 32.0, seed_value)) < 0.0001, "invalid edit data changed height")

# ---------------------------------------------------------------------------
# Region nodes: collision, skirts, atomic rebuild, extras and props
# ---------------------------------------------------------------------------

func _find_vertices_near(vertices: PackedVector3Array, x: float, z: float, radius: float) -> Array[float]:
	var result: Array[float] = []
	for v in vertices:
		if absf(v.x - x) <= radius and absf(v.z - z) <= radius:
			result.append(v.y)
	return result

func _collision_faces(region: EarthforgeTerrainRegion) -> PackedVector3Array:
	var body := region.get_node_or_null("SurfaceRoot/TerrainCollision") as StaticBody3D
	if body == null:
		return PackedVector3Array()
	var shape_node := body.get_node_or_null("TerrainShape") as CollisionShape3D
	if shape_node == null or not shape_node.shape is ConcavePolygonShape3D:
		return PackedVector3Array()
	return (shape_node.shape as ConcavePolygonShape3D).get_faces()

func _surface_arrays(region: EarthforgeTerrainRegion) -> Dictionary:
	var surface := region.get_node_or_null("SurfaceRoot/TerrainSurface") as MeshInstance3D
	if surface == null or surface.mesh == null or surface.mesh.get_surface_count() == 0:
		return {}
	var arrays: Array = surface.mesh.surface_get_arrays(0)
	return {
		"vertices": arrays[Mesh.ARRAY_VERTEX],
		"normals": arrays[Mesh.ARRAY_NORMAL],
		"indices": arrays[Mesh.ARRAY_INDEX]
	}

func _surface_root_count(region: EarthforgeTerrainRegion) -> int:
	var count := 0
	for child in region.get_children():
		if String(child.name).begins_with("SurfaceRoot"):
			count += 1
	return count

func _test_region_collision_and_extras() -> void:
	var seed_value := 481516
	var data := EarthforgeTerrainRegion.generate_surface_data(64.0, seed_value, Vector2i(0, 0), 48)
	var region := EarthforgeTerrainRegion.new()
	region.build_from_surface_data(64.0, seed_value, Vector2i(0, 0), data, 0)
	_check(_surface_root_count(region) == 1, "region should expose exactly one surface root")
	var surface := region.get_node_or_null("SurfaceRoot/TerrainSurface") as MeshInstance3D
	_check(surface != null and surface.mesh != null, "terrain surface mesh missing")
	if surface != null:
		_check(surface.material_override is ShaderMaterial, "terrain surface must use the shared terrain shader material")
		var terrain_material := surface.material_override as ShaderMaterial
		_check(terrain_material != null and terrain_material.shader == EarthforgeGraphicsAssets.terrain_material().shader, "terrain surface shader is not shared")
		_check(surface.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON, "near-LOD terrain should cast shadows")
	var collision_faces := _collision_faces(region)
	_check(not collision_faces.is_empty() and collision_faces.size() % 3 == 0, "terrain collision faces missing or invalid")
	_check(collision_faces.size() == (data["indices"] as PackedInt32Array).size(), "collision should mirror ground triangles only")
	var faces_finite := true
	var faces_in_bounds := true
	for vertex in collision_faces:
		if not vertex.is_finite():
			faces_finite = false
			break
		if vertex.x < -0.01 or vertex.x > 64.01 or vertex.z < -0.01 or vertex.z > 64.01:
			faces_in_bounds = false
			break
	_check(faces_finite, "collision contains non-finite vertices")
	_check(faces_in_bounds, "collision contains skirt or out-of-tile geometry")
	# Skirts carry full attributes and double-wound triangles so seams close from either side.
	var skirts := region.get_node_or_null("SurfaceRoot/TerrainSkirts") as MeshInstance3D
	_check(skirts != null and skirts.mesh != null, "terrain skirts missing")
	if skirts != null and skirts.mesh != null:
		var skirt_arrays: Array = skirts.mesh.surface_get_arrays(0)
		var sv: PackedVector3Array = skirt_arrays[Mesh.ARRAY_VERTEX]
		var sn: PackedVector3Array = skirt_arrays[Mesh.ARRAY_NORMAL]
		var sc: PackedColorArray = skirt_arrays[Mesh.ARRAY_COLOR]
		var su: PackedVector2Array = skirt_arrays[Mesh.ARRAY_TEX_UV]
		var si: PackedInt32Array = skirt_arrays[Mesh.ARRAY_INDEX]
		_check(sv.size() > 0 and sn.size() == sv.size() and sc.size() == sv.size() and su.size() == sv.size(), "skirt vertex attributes incomplete")
		_check(si.size() > 0 and si.size() % 12 == 0, "skirt triangles should be emitted in double-wound pairs")
		var skirt_indices_ok := true
		for index in si:
			if index < 0 or index >= sv.size():
				skirt_indices_ok = false
				break
		_check(skirt_indices_ok, "skirt index out of range")
	# Extras: props and river are batched, bounded and use shared materials.
	region.set_foliage_density(1.0)
	region.build_extras()
	var extras := region.get_node_or_null("Extras") as Node3D
	_check(extras != null, "extras root missing")
	if extras != null:
		var mesh_nodes := 0
		for child in extras.get_children():
			if child is MultiMeshInstance3D:
				mesh_nodes += 1
				var mmi := child as MultiMeshInstance3D
				_check(mmi.multimesh != null and mmi.multimesh.instance_count > 0, "empty multimesh prop batch %s" % mmi.name)
				_check(mmi.multimesh.instance_count <= 384, "unbounded prop batch %s (%d)" % [mmi.name, mmi.multimesh.instance_count])
				_check(mmi.material_override != null, "prop batch missing material %s" % mmi.name)
				_check(mmi.custom_aabb.size.length() > 0.1, "prop batch missing custom bounds %s" % mmi.name)
				if String(mmi.name) in ["BroadleafCanopies", "ConiferCanopies", "Grass", "Shrubs"]:
					_check(mmi.multimesh.use_custom_data, "foliage batch %s does not pass per-instance colour" % mmi.name)
					_check((mmi.material_override as ShaderMaterial).shader == EarthforgeGraphicsAssets.foliage_material().shader, "foliage batch %s shader mismatch" % mmi.name)
				if String(mmi.name) == "Rocks":
					_check((mmi.material_override as ShaderMaterial).shader == EarthforgeGraphicsAssets.rock_material().shader, "rock batch shader mismatch")
				if String(mmi.name) == "TreeTrunks":
					_check(mmi.multimesh.instance_count <= EarthforgeTerrainRegion.TREE_COUNT, "tree count exceeded bound")
		_check(mesh_nodes >= 4, "expected several batched prop batches, got %d" % mesh_nodes)
		_check(extras.get_node_or_null("TreeTrunks") != null, "trees were not generated on a forested tile")
		_check(extras.get_node_or_null("Grass") != null, "grass was not generated")
	# Foliage density 0 removes all vegetation while keeping the tile valid.
	var sparse := EarthforgeTerrainRegion.new()
	sparse.build_from_surface_data(64.0, seed_value, Vector2i(0, 0), data, 0)
	sparse.set_foliage_density(0.0)
	sparse.build_extras()
	var sparse_extras := sparse.get_node_or_null("Extras")
	_check(sparse_extras != null, "sparse extras root missing")
	if sparse_extras != null:
		for banned in ["TreeTrunks", "BroadleafCanopies", "ConiferCanopies", "Grass", "Shrubs"]:
			_check(sparse_extras.get_node_or_null(banned) == null, "foliage density 0 still emitted %s" % banned)
	sparse.free()
	# Rebuilding with excavation data must replace surface + collision atomically and refresh props.
	var edit := {"dig": {"center_x": 20.0, "center_z": 32.0, "radius": 3.5, "depth": 2.0}}
	var before_mesh := _surface_arrays(region)
	var before_heights := _find_vertices_near(before_mesh["vertices"], 20.0, 32.0, 0.2)
	var before_collision := _find_vertices_near(collision_faces, 20.0, 32.0, 0.2)
	var dug_data := EarthforgeTerrainRegion.generate_surface_data(64.0, seed_value, Vector2i(0, 0), 48, edit)
	region.rebuild_surface_from_data(dug_data, 0, edit, true)
	_check(_surface_root_count(region) == 1, "rebuild left a stale surface root in the scene tree")
	var after_mesh := _surface_arrays(region)
	_check(after_mesh.get("indices", PackedInt32Array()).size() == (dug_data["indices"] as PackedInt32Array).size(), "rebuilt surface mesh size mismatch")
	var after_heights := _find_vertices_near(after_mesh["vertices"], 20.0, 32.0, 0.2)
	var after_collision_faces := _collision_faces(region)
	var after_collision := _find_vertices_near(after_collision_faces, 20.0, 32.0, 0.2)
	_check(not before_heights.is_empty() and not before_collision.is_empty(), "no surface/collision vertices near dig center before dig")
	_check(not after_heights.is_empty() and not after_collision.is_empty(), "no surface/collision vertices near dig center after dig")
	if not before_heights.is_empty() and not after_heights.is_empty() and not before_collision.is_empty() and not after_collision.is_empty():
		_check(before_heights.min() - after_heights.min() > 1.5, "surface mesh did not drop at excavation center")
		_check(before_collision.min() - after_collision.min() > 1.5, "collision mesh did not follow excavation")
		_check(absf(after_heights.min() - after_collision.min()) < 0.01, "rebuilt surface and collision disagree near dig center")
	var extras_after := region.get_node_or_null("Extras") as Node3D
	_check(extras_after != null, "extras missing after dirty rebuild")
	if extras_after != null:
		_check(extras_after.get_child_count() > 0, "extras empty after dirty rebuild")
	region.free()
	# River water strip on a partially intersecting tile: upward winding, valid attributes, shared level.
	var water_region := EarthforgeTerrainRegion.new()
	water_region.build_from_surface_data(64.0, seed_value, Vector2i(-1, 0), EarthforgeTerrainRegion.generate_surface_data(64.0, seed_value, Vector2i(-1, 0), 24), 1)
	water_region.build_extras()
	var water := water_region.get_node_or_null("Extras/RiverWater") as MeshInstance3D
	_check(water != null and water.mesh != null, "river water mesh missing from river tile extras")
	if water != null and water.mesh != null:
		var water_arrays: Array = water.mesh.surface_get_arrays(0)
		var wv: PackedVector3Array = water_arrays[Mesh.ARRAY_VERTEX]
		var wn: PackedVector3Array = water_arrays[Mesh.ARRAY_NORMAL]
		var wi: PackedInt32Array = water_arrays[Mesh.ARRAY_INDEX]
		_check(wv.size() > 0 and wn.size() == wv.size(), "river water vertex/normal mismatch")
		_check(not wi.is_empty() and wi.size() % 3 == 0, "river water index list invalid")
		var water_ok := true
		for i in range(0, wi.size(), 3):
			if wi[i] < 0 or wi[i] >= wv.size() or wi[i + 1] < 0 or wi[i + 1] >= wv.size() or wi[i + 2] < 0 or wi[i + 2] >= wv.size():
				water_ok = false
				break
			var a := wv[wi[i]]
			var b := wv[wi[i + 1]]
			var c := wv[wi[i + 2]]
			if (c - a).cross(b - a).y <= 0.0:
				water_ok = false
				break
		_check(water_ok, "river water triangles must face upward and index valid vertices")
		var level_ok := true
		for i in range(wv.size()):
			var wz := wv[i].z + float(water_region.coord.y) * 64.0
			if absf(wv[i].y - EarthforgeTerrainRegion.river_level(wz)) > 0.0001:
				level_ok = false
				break
		_check(level_ok, "river water surface does not follow the shared river level")
		_check(water.material_override is ShaderMaterial and (water.material_override as ShaderMaterial).shader == EarthforgeGraphicsAssets.water_material().shader, "river water shader mismatch")
	water_region.free()

func _test_lod_transitions() -> void:
	var seed_value := 481516
	var region := EarthforgeTerrainRegion.new()
	var counts: Array[int] = []
	for lod in [0, 2, 3, 1, 0]:
		var grid := EarthforgeTerrainLOD.grid_for_level(lod)
		var data := EarthforgeTerrainRegion.generate_surface_data(64.0, seed_value, Vector2i(0, 0), grid)
		region.set_foliage_density(0.75)
		region.rebuild_surface_from_data(data, lod, {}, false)
		region.build_extras()
		_check(region.lod_level == lod, "LOD transition did not retain level %d" % lod)
		var arrays := _surface_arrays(region)
		counts.append((arrays.get("vertices", PackedVector3Array()) as PackedVector3Array).size())
		var faces := _collision_faces(region)
		_check(not faces.is_empty() and faces.size() % 3 == 0, "collision invalid after LOD transition to %d" % lod)
		_check(faces.size() == grid * grid * 6, "collision triangle count mismatch at LOD %d" % lod)
		_check(_surface_root_count(region) == 1, "stale surface root after LOD transition to %d" % lod)
		_check(region.get_node_or_null("Extras") != null, "extras lost during LOD transition to %d" % lod)
	_check(counts[0] == 49 * 49 and counts[1] == 13 * 13 and counts[2] == 7 * 7, "LOD grids produced unexpected vertex counts")
	_check(counts[4] == counts[0], "round-trip LOD transition vertex count mismatch")
	# A rebuild without refresh_extras must preserve the existing Extras instance.
	var extras_before := region.get_node("Extras")
	var lod_data := EarthforgeTerrainRegion.generate_surface_data(64.0, seed_value, Vector2i(0, 0), 12)
	region.rebuild_surface_from_data(lod_data, 2, {}, false)
	_check(region.get_node_or_null("Extras") == extras_before, "surface-only rebuild replaced extras unexpectedly")
	region.free()
	# Distance-to-LOD selection stays monotonic.
	var previous := -1
	var region_size := 64.0
	for distance in [0.0, 50.0, 86.0, 100.0, 180.0, 250.0, 300.0, 400.0]:
		var level := EarthforgeTerrainLOD.level_for_distance(distance, region_size)
		_check(level >= previous and level >= 0 and level <= 3, "LOD selection not monotonic at distance %f" % distance)
		previous = level
	_check(previous == 3, "far terrain should settle on horizon LOD")

# ---------------------------------------------------------------------------
# Density field and cave extraction
# ---------------------------------------------------------------------------

func _test_density_and_cave_geometry() -> void:
	# Above-ground air outside tunnel corridors must remain solid in the density
	# field so cave extraction never emits a duplicate outdoor surface.
	for seed_value in [481516, 998877]:
		for region_coord in [Vector2i(0, 0), Vector2i(-1, 1), Vector2i(3, -2)]:
			var spacing := 64.0
			var origin := Vector3(float(region_coord.x) * spacing, -48.0, float(region_coord.y) * spacing)
			var field := EarthforgeDensityField.new()
			field.configure(seed_value, origin, EarthforgeDensityField.DEFAULT_DIMENSIONS)
			var leak := false
			for gx in range(0, 33, 4):
				for gz in range(0, 33, 4):
					var p := Vector3(float(gx) * 2.0, 0.0, float(gz) * 2.0)
					var world_x := origin.x + p.x
					var world_z := origin.z + p.z
					var surface_y := EarthforgeTerrainRegion._height_base(world_x, world_z, seed_value)
					if absf(world_x - EarthforgeTerrainRegion.river_center_x(world_z)) < 10.0:
						continue
					p.y = surface_y + 50.0 - origin.y
					if field.sample_local(p) >= EarthforgeDensityField.ISO_LEVEL:
						leak = true
						break
				if leak:
					break
			_check(not leak, "density field leaked air above the outdoor surface (seed %d, region %s)" % [seed_value, str(region_coord)])
	# Tunnel depth tracks the shared terrain height and every region tile owns a
	# corridor through its centre band (not only tiles near world z = 0).
	var chunk_coords: Array[Vector2i] = [Vector2i(0, 0), Vector2i(0, 1), Vector2i(-2, 3)]
	for chunk_coord in chunk_coords:
		var field0 := EarthforgeDensityField.new()
		var chunk_origin := Vector3(float(chunk_coord.x) * 64.0, -48.0, float(chunk_coord.y) * 64.0)
		field0.configure(481516, chunk_origin, EarthforgeDensityField.DEFAULT_DIMENSIONS)
		for wx in [8.0, 24.0, 40.0, 56.0]:
			var world_x: float = chunk_origin.x + float(wx)
			var center_world := Vector3(world_x, field0.tunnel_center_y_at(world_x), field0.tunnel_center_z_at(world_x))
			var center_local := center_world - chunk_origin
			_check(field0.sample_local(center_local) > 0.0, "tunnel corridor is not air at world x=%f chunk %s" % [world_x, str(chunk_coord)])
			var below := center_local - Vector3(0.0, 12.0, 0.0)
			_check(field0.sample_local(below) < 0.0, "solid rock below tunnel was not solid at world x=%f chunk %s" % [world_x, str(chunk_coord)])
			var surface_y := EarthforgeTerrainRegion._height_base(world_x, center_world.z, 481516)
			_check(center_world.y < surface_y - 3.0, "tunnel corridor rose above underground depth")
	# Repeated carving grows deltas, never shrinks prior edits and changes extracted geometry.
	var probe_field := EarthforgeDensityField.new()
	probe_field.configure(481516, Vector3(0.0, -48.0, 0.0), EarthforgeDensityField.DEFAULT_DIMENSIONS)
	var before_count := probe_field.export_deltas().size()
	var surface_at_24 := EarthforgeTerrainRegion._height_base(24.0, 24.0, 481516)
	var carve_local := Vector3(24.0, surface_at_24 - 8.0 + 48.0, 24.0)
	var carved_first := probe_field.carve_sphere(carve_local, 3.2)
	_check(carved_first > 0 and probe_field.export_deltas().size() > before_count, "first cave carve did not store deltas")
	_check(probe_field.sample_local(carve_local) > EarthforgeDensityField.ISO_LEVEL, "carved sphere interior is not air")
	var mesh_before := EarthforgeCaveChunk.generate_mesh_bundle(probe_field)
	var deltas_before_second := probe_field.export_deltas()
	var carved_second := probe_field.carve_sphere(carve_local + Vector3(3.0, 0.0, 0.0), 2.6)
	_check(carved_second > 0, "second overlapping carve did not change cells")
	var deltas_after_second := probe_field.export_deltas()
	var shrank := false
	for key in deltas_before_second.keys():
		if deltas_after_second.has(key) and float(deltas_after_second[key]) < float(deltas_before_second[key]) - 0.0001:
			shrank = true
			break
	_check(not shrank, "overlapping smaller carve shrank an earlier carve")
	var mesh_after := EarthforgeCaveChunk.generate_mesh_bundle(probe_field)
	_check(mesh_before["vertices"] != mesh_after["vertices"], "repeated cave carving did not alter extracted mesh geometry")
	_validate_cave_bundle(mesh_after, probe_field, "carved probe field")
	# Fresh natural field: extraction produces valid, underground, air-facing geometry.
	var natural_field := EarthforgeDensityField.new()
	natural_field.configure(481516, Vector3(0.0, -48.0, 0.0), EarthforgeDensityField.DEFAULT_DIMENSIONS)
	var natural_bundle := EarthforgeCaveChunk.generate_mesh_bundle(natural_field)
	_validate_cave_bundle(natural_bundle, natural_field, "natural underground field")
	var natural_vertices: PackedVector3Array = natural_bundle["vertices"]
	_check(not natural_vertices.is_empty(), "natural field produced no cave geometry")
	var above_ground := false
	for v in natural_vertices:
		var world := v + Vector3(0.0, -48.0, 0.0)
		var surface_y := EarthforgeTerrainRegion._height_base(world.x, world.z, 481516)
		if world.y > surface_y - 1.0:
			above_ground = true
			break
	_check(not above_ground, "cave geometry escaped above the outdoor terrain surface")
	# Chunk application: collision created, replaced immediately, and cleared on empty data.
	var chunk := EarthforgeCaveChunk.new()
	chunk._apply_mesh_data(natural_bundle)
	_check(chunk.mesh != null, "cave chunk did not apply visual mesh")
	_check(chunk.material_override is ShaderMaterial and (chunk.material_override as ShaderMaterial).shader == EarthforgeGraphicsAssets.cave_material().shader, "cave chunk shader mismatch")
	var body_a := chunk.collision_body
	_check(is_instance_valid(body_a), "cave chunk did not create collision body")
	var cave_children_a := 0
	for child in chunk.get_children():
		if child is StaticBody3D:
			cave_children_a += 1
	_check(cave_children_a == 1, "cave chunk should have exactly one collision body")
	if is_instance_valid(body_a):
		var shape_node := body_a.get_child(0) as CollisionShape3D
		_check(shape_node != null and shape_node.shape is ConcavePolygonShape3D, "cave collision shape invalid")
		if shape_node != null and shape_node.shape is ConcavePolygonShape3D:
			var faces := (shape_node.shape as ConcavePolygonShape3D).get_faces()
			_check(faces.size() >= 3 and faces.size() % 3 == 0, "cave collision faces invalid")
	chunk._apply_mesh_data(mesh_after)
	_check(chunk.collision_body != body_a, "cave rebuild did not replace the previous collision body")
	var cave_children_b := 0
	for child in chunk.get_children():
		if child is StaticBody3D:
			cave_children_b += 1
	_check(cave_children_b == 1, "cave rebuild left stale collision bodies attached")
	chunk._apply_mesh_data({"vertices": PackedVector3Array(), "normals": PackedVector3Array(), "collision_vertices": PackedVector3Array()})
	_check(chunk.mesh == null and not is_instance_valid(chunk.collision_body), "empty cave data did not clear mesh and collision")
	# Non-finite data is rejected rather than sent to the physics server.
	chunk._apply_mesh_data({
		"vertices": PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3(NAN, 0.0, 0.0)]),
		"normals": PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP]),
		"collision_vertices": PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
	})
	_check(chunk.mesh == null and not is_instance_valid(chunk.collision_body), "non-finite cave data was accepted")
	chunk.free()

func _validate_cave_bundle(bundle: Dictionary, field: EarthforgeDensityField, label: String) -> void:
	var vertices: PackedVector3Array = bundle.get("vertices", PackedVector3Array())
	var normals: PackedVector3Array = bundle.get("normals", PackedVector3Array())
	var collision: PackedVector3Array = bundle.get("collision_vertices", PackedVector3Array())
	_check(not vertices.is_empty() and vertices.size() % 3 == 0, "%s visual vertices invalid" % label)
	_check(normals.size() == vertices.size(), "%s normal count mismatch" % label)
	_check(not collision.is_empty() and collision.size() % 3 == 0, "%s collision vertices invalid" % label)
	_check(collision.size() < vertices.size(), "%s collision hull is not cheaper than visual mesh" % label)
	var finite := true
	for v in vertices:
		if not v.is_finite():
			finite = false
			break
	for v in collision:
		if not v.is_finite():
			finite = false
			break
	_check(finite, "%s contains non-finite cave geometry" % label)
	var air_strict := 0
	var air_checked := 0
	var normal_consistent := 0
	var triangles := vertices.size() / 3
	for i in range(triangles):
		var a := vertices[i * 3]
		var b := vertices[i * 3 + 1]
		var c := vertices[i * 3 + 2]
		var front := (c - a).cross(b - a)
		if front.length_squared() <= 1e-10:
			continue
		front = front.normalized()
		if normals[i * 3].dot(front) > 0.99:
			normal_consistent += 1
		var centroid := (a + b + c) / 3.0
		var probe := front * 0.4
		var front_value := field.sample_local(centroid + probe)
		var back_value := field.sample_local(centroid - probe)
		# Broad carved plateaus give identical density on both probe sides; only
		# unambiguous probes can confirm which side of the wall is air.
		if absf(front_value - back_value) <= 0.0001:
			continue
		air_checked += 1
		if front_value > back_value:
			air_strict += 1
	_check(normal_consistent * 100 >= triangles * 97, "%s normals inconsistent with triangle winding (%d/%d)" % [label, normal_consistent, triangles])
	_check(air_checked > 0 and air_strict * 100 >= air_checked * 97, "%s triangles are not oriented toward air (%d/%d unambiguous)" % [label, air_strict, air_checked])

# ---------------------------------------------------------------------------
# Shaders, shared assets, scene and environment
# ---------------------------------------------------------------------------

func _test_graphics_assets_and_scene() -> void:
	_check(EarthforgeGraphicsAssets.preload_all(), "shared graphics assets failed to preload")
	for path in [EarthforgeGraphicsAssets.TERRAIN_SHADER, EarthforgeGraphicsAssets.WATER_SHADER, EarthforgeGraphicsAssets.CAVE_SHADER, EarthforgeGraphicsAssets.FOLIAGE_SHADER, EarthforgeGraphicsAssets.ROCK_SHADER]:
		var shader := load(path) as Shader
		_check(shader != null and shader.code.length() > 100, "shader failed to load: %s" % path)
	_check(EarthforgeGraphicsAssets.terrain_material() == EarthforgeGraphicsAssets.terrain_material(), "terrain material is not cached")
	_check(EarthforgeGraphicsAssets.water_material().shader == load(EarthforgeGraphicsAssets.WATER_SHADER), "water material shader mismatch")
	_check(EarthforgeGraphicsAssets.cave_material().shader == load(EarthforgeGraphicsAssets.CAVE_SHADER), "cave material shader mismatch")
	_check(EarthforgeGraphicsAssets.foliage_material().shader == load(EarthforgeGraphicsAssets.FOLIAGE_SHADER), "foliage material shader mismatch")
	_check(EarthforgeGraphicsAssets.rock_material().shader == load(EarthforgeGraphicsAssets.ROCK_SHADER), "rock material shader mismatch")
	# Shared procedural meshes must be valid indexed geometry with finite attributes.
	for mesh in [EarthforgeGraphicsAssets.trunk_mesh(), EarthforgeGraphicsAssets.canopy_mesh(), EarthforgeGraphicsAssets.conifer_mesh(), EarthforgeGraphicsAssets.grass_mesh(), EarthforgeGraphicsAssets.rock_mesh()]:
		_check(mesh != null and mesh.get_surface_count() > 0, "shared prop mesh missing surfaces")
		if mesh == null or mesh.get_surface_count() == 0:
			continue
		var arrays: Array = mesh.surface_get_arrays(0)
		var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var n: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		_check(v.size() > 0 and n.size() == v.size(), "prop mesh attribute counts invalid")
		var all_finite := true
		var min_y := 1e9
		for point in v:
			if not point.is_finite():
				all_finite = false
				break
			min_y = minf(min_y, point.y)
		_check(all_finite, "prop mesh contains non-finite vertices")
		if mesh is ArrayMesh:
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			_check(not indices.is_empty() and indices.size() % 3 == 0, "indexed prop mesh missing triangles")
			var indices_ok := true
			for index in indices:
				if index < 0 or index >= v.size():
					indices_ok = false
					break
			_check(indices_ok, "prop mesh index out of range")
			if mesh == EarthforgeGraphicsAssets.grass_mesh():
				_check(min_y >= -0.01 and min_y <= 0.2, "grass mesh origin is not grounded at blade bases")
			if mesh == EarthforgeGraphicsAssets.rock_mesh():
				_check(min_y > -0.6 and min_y < 0.0, "rock mesh should be a centred boulder profile")
	# Procedural prop meshes must face outward so cull_back and foliage lighting
	# never show inverted/dark faces on trees, rocks or shrubs.
	for prop_mesh in [EarthforgeGraphicsAssets.trunk_mesh(), EarthforgeGraphicsAssets.canopy_mesh(), EarthforgeGraphicsAssets.conifer_mesh(), EarthforgeGraphicsAssets.rock_mesh()]:
		var arr: Array = prop_mesh.surface_get_arrays(0)
		var pv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var pn: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var pi: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var bad_front := 0
		var bad_normal := 0
		var mesh_center := Vector3.ZERO
		if prop_mesh == EarthforgeGraphicsAssets.conifer_mesh():
			mesh_center = Vector3(0.0, -0.15, 0.0)
		var is_trunk: bool = prop_mesh == EarthforgeGraphicsAssets.trunk_mesh()
		for i in range(0, pi.size(), 3):
			var a := pv[pi[i]]
			var b := pv[pi[i + 1]]
			var c := pv[pi[i + 2]]
			var front := (c - a).cross(b - a)
			if front.length_squared() <= 1e-12:
				continue
			front = front.normalized()
			var centroid := (a + b + c) / 3.0
			if is_trunk:
				if front.x * centroid.x + front.z * centroid.z < -0.02:
					bad_front += 1
			elif front.dot((centroid - mesh_center).normalized()) < -0.05:
				bad_front += 1
			if pn[pi[i]].dot(front) < 0.25:
				bad_normal += 1
		_check(bad_front == 0, "procedural prop mesh has %d inward-facing triangles" % bad_front)
		_check(bad_normal == 0, "procedural prop mesh has %d normals pointing away from its front face" % bad_normal)
	# Terrain shader must use world-space sampling and back-face culling, not legacy cull-disabled shading.
	var terrain_shader := load(EarthforgeGraphicsAssets.TERRAIN_SHADER) as Shader
	_check(terrain_shader.code.contains("cull_back") and terrain_shader.code.contains("MODEL_MATRIX"), "terrain shader missing cull_back or world-space transform")
	_check(terrain_shader.code.contains("v_world_pos"), "terrain shader missing world-space material blending")
	# Main scene and mobile rendering settings load cleanly.
	var scene := load("res://scenes/main.tscn") as PackedScene
	_check(scene != null, "main scene failed to load")
	if scene != null:
		var instance := scene.instantiate()
		_check(instance is Node3D and instance.has_method("_dig_cave"), "main scene root or script invalid")
		instance.free()
	_check(String(ProjectSettings.get_setting("rendering/renderer/rendering_method", "")) == "mobile", "project must use the mobile renderer")
	_check(int(ProjectSettings.get_setting("rendering/anti_aliasing/quality/msaa_3d", -1)) == 0, "mobile project should disable MSAA")
	_check(int(ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/size", 0)) == 2048, "mobile directional shadow atlas size")

func _test_world_environment() -> void:
	var probe = load("res://scripts/world.gd").new()
	probe._build_environment()
	_check(probe.world_environment != null and probe.world_environment.fog_enabled, "world environment missing fog")
	_check(probe.sky_material != null, "sky material was not retained for day/night updates")
	_check(absf(probe._height(12.0, -7.0) - EarthforgeTerrainRegion._height_base(12.0, -7.0, 481516)) < 0.0001, "world._height diverged from streamed terrain height")
	probe.clock = 0.25
	probe._update_sky()
	var day_energy: float = probe.sun.light_energy
	var day_ambient: float = probe.world_environment.ambient_light_energy
	var day_top: Color = probe.sky_material.sky_top_color
	var day_fog: float = probe.world_environment.fog_density
	probe.clock = 0.75
	probe._update_sky()
	var night_energy: float = probe.sun.light_energy
	var night_ambient: float = probe.world_environment.ambient_light_energy
	var night_top: Color = probe.sky_material.sky_top_color
	var night_fog: float = probe.world_environment.fog_density
	_check(day_energy > night_energy * 2.0, "sun light energy does not follow day/night")
	_check(day_ambient > night_ambient, "ambient energy does not follow day/night")
	_check(day_top != night_top, "sky colors do not change between day and night")
	_check(night_top.r < 0.1 and night_top.b > night_top.r, "night sky is not deep blue")
	_check(day_fog > 0.0 and night_fog > 0.0 and day_fog < 0.01 and night_fog < 0.01, "fog density outside mobile bounds")
	probe.clock = 0.28
	probe._update_sky()
	probe.free()

# ---------------------------------------------------------------------------
# Live streamer: excavate, repeated dig, boundary propagation, cave connection/reload
# ---------------------------------------------------------------------------

func _nearest_vertex_height(vertices: PackedVector3Array, local_x: float, local_z: float, tolerance: float = 0.05) -> float:
	var best := INF
	var best_distance := INF
	for v in vertices:
		var d := Vector2(v.x - local_x, v.z - local_z).length()
		if d < best_distance:
			best_distance = d
			best = v.y
	if best_distance > tolerance + 1.5:
		return NAN
	return best

func _min_height_near(vertices: PackedVector3Array, local_x: float, local_z: float, radius: float) -> float:
	var result := INF
	for v in vertices:
		if absf(v.x - local_x) <= radius and absf(v.z - local_z) <= radius:
			result = minf(result, v.y)
	return result

func _remove_tree(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if entry != "." and entry != "..":
			var full := path.path_join(entry)
			if dir.current_is_dir():
				_remove_tree(full)
			else:
				DirAccess.remove_absolute(full)
		entry = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(path)

func _test_streamer_excavation_cave_and_persistence() -> void:
	var seed_value := 481516
	var streamer := EarthforgeWorldStreamer.new()
	streamer.name = "TerrainTestStreamer"
	streamer.region_size = 64.0
	streamer.active_radius = 1
	streamer.generation_budget = 1
	streamer.update_interval = 0.02
	streamer.configure(seed_value)
	var camera := Camera3D.new()
	root.add_child(streamer)
	root.add_child(camera)
	camera.position = Vector3(32.0, 44.0, 32.0)
	camera.make_current()
	var test_world_id := "terrain_graphics_test_%d" % Time.get_ticks_usec()
	if streamer._delta_store != null:
		streamer._delta_store.world_id = test_world_id
	var key_center := Vector2i(0, 0)
	var key_east := Vector2i(1, 0)
	var key_river := Vector2i(-1, 0)
	var loaded_ok: bool = await _wait_until(func() -> bool:
		return streamer._regions.has(key_center) and streamer._regions.has(key_east) and streamer._regions.has(key_river) and not streamer._worker_running and streamer._pending.is_empty() and streamer._pending_rebuild.is_empty()
	, 3600)
	_check(loaded_ok, "streamer failed to load the initial region neighbourhood")
	if not loaded_ok:
		root.remove_child(streamer)
		streamer.free()
		camera.free()
		_remove_tree(ProjectSettings.globalize_path("user://earthforge/worlds/" + test_world_id))
		return
	var region: EarthforgeTerrainRegion = streamer._regions[key_center]
	var region_east: EarthforgeTerrainRegion = streamer._regions[key_east]
	var region_river: EarthforgeTerrainRegion = streamer._regions[key_river]
	var cave: EarthforgeCaveChunk = streamer._cave_chunks.get(key_center)
	_check(cave != null and cave.position == Vector3(0.0, -48.0, 0.0), "cave chunk must sit at the density field origin below its region")
	_check(streamer._density_fields.has(key_center) and streamer._density_fields[key_center].dimensions == EarthforgeDensityField.DEFAULT_DIMENSIONS, "streamer density field dimensions changed from default")
	# Wait for budgeted extras and cave mesh to assemble on the main thread.
	var extras_ok: bool = await _wait_until(func() -> bool:
		return region._extras_root != null and region_east._extras_root != null and region_river._extras_root != null and region_river.get_node_or_null("Extras/RiverWater") != null
	, 600)
	_check(extras_ok, "streamed extras (water/props) did not assemble")
	var water_before := region_river.get_node_or_null("Extras/RiverWater") as MeshInstance3D
	_check(water_before != null, "river tile is missing streamed water")
	var cave_ok: bool = await _wait_until(func() -> bool:
		return cave != null and cave.mesh != null and is_instance_valid(cave.collision_body)
	, 1800)
	_check(cave_ok, "initial cave mesh/collision was not generated")
	var idle_ok: bool = await _wait_until(func() -> bool:
		return not streamer._worker_running and streamer._pending.is_empty() and streamer._pending_rebuild.is_empty() and streamer._dirty_surface.is_empty()
	, 1200)
	_check(idle_ok, "streamer did not settle before excavation test")
	# Snapshot terrain before digging.
	var dig_world_x := 20.0
	var dig_world_z := 32.0
	var base_height := EarthforgeTerrainRegion._height_seed(dig_world_x, dig_world_z, seed_value)
	var before_arrays := _surface_arrays(region)
	var before_vertices: PackedVector3Array = before_arrays["vertices"]
	var before_surface_y := _nearest_vertex_height(before_vertices, dig_world_x, dig_world_z, 0.7)
	var before_collision_y := _min_height_near(_collision_faces(region), dig_world_x, dig_world_z, 1.0)
	_check(not is_nan(before_surface_y), "no terrain vertex near intended dig site")
	var surface_now := streamer.surface_height_at(Vector3(dig_world_x, 0.0, dig_world_z))
	_check(absf(surface_now - base_height) < 0.0001, "streamed surface height disagrees with analytic height before digging")
	# Two excavations issued back-to-back: the second can arrive while the first rebuild worker runs.
	var dig_a := streamer.excavate_surface(Vector3(dig_world_x, surface_now, dig_world_z), 3.0, 2.0)
	var dig_b := streamer.excavate_surface(Vector3(dig_world_x, surface_now, dig_world_z), 3.0, 1.5)
	_check(dig_a == 1 and dig_b == 1, "excavate_surface did not accept repeated digs")
	var dig_settled: bool = await _wait_until(func() -> bool:
		return not streamer._worker_running and streamer._pending_rebuild.is_empty() and streamer._dirty_surface.is_empty()
	, 1800)
	_check(dig_settled, "streamer did not finish rebuilding after repeated excavation")
	var after_arrays := _surface_arrays(region)
	var after_vertices: PackedVector3Array = after_arrays["vertices"]
	var after_surface_y := _nearest_vertex_height(after_vertices, dig_world_x, dig_world_z, 0.7)
	var after_collision_y := _min_height_near(_collision_faces(region), dig_world_x, dig_world_z, 1.0)
	var expected_dug_height := base_height - 3.5
	_check(not is_nan(after_surface_y), "no terrain vertex near dig site after excavation")
	if not is_nan(after_surface_y) and not is_nan(before_surface_y):
		_check(before_surface_y - after_surface_y > 3.0, "repeated digging did not lower the rendered mesh by the cumulative depth (%.3f -> %.3f)" % [before_surface_y, after_surface_y])
		_check(absf((base_height - after_surface_y) - 3.5) < 0.25, "rendered dig depth mismatch: %.3f" % (base_height - after_surface_y))
	_check(after_collision_y < before_collision_y - 3.0, "repeated digging did not lower matching collision")
	if not is_nan(after_surface_y):
		_check(absf(after_collision_y - after_surface_y) < 0.35, "terrain collision and rendered mesh disagree after digging")
	_check(_surface_root_count(region) == 1, "dig rebuild left duplicate surface roots")
	_check(region.get_node_or_null("Extras") != null and region.get_node_or_null("Extras") != region.get_node_or_null("SurfaceRoot"), "dig rebuild dropped extras")
	_check((streamer._terrain_edits[key_center] as Dictionary).size() == 2, "two excavations were not stored as two edits")
	var saved_delta := streamer._delta_store.get_delta(key_center)
	_check((saved_delta.get("terrain", {}).get("surface", {}) as Dictionary).size() == 2, "surface edits were not persisted immediately")
	_check(absf(streamer.surface_height_at(Vector3(dig_world_x, 0.0, dig_world_z)) - expected_dug_height) < 0.001, "streamed surface_height_at does not reflect excavated height")
	# Connect the excavated surface down to the underground density tunnels.
	var field: EarthforgeDensityField = streamer._density_fields[key_center]
	var cave_vertices_before: PackedVector3Array = cave.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] if cave.mesh != null else PackedVector3Array()
	var max_y_before := _local_cave_max_y(cave_vertices_before, cave.position, dig_world_x, dig_world_z, 8.0)
	var dug_y := streamer.surface_height_at(Vector3(dig_world_x, 0.0, dig_world_z))
	var shaft_changed := streamer.connect_surface_to_cave(Vector3(dig_world_x, dug_y, dig_world_z), 2.2, 15.0)
	_check(shaft_changed > 0, "connect_surface_to_cave did not carve any cells")
	var shaft_air_point_world := Vector3(dig_world_x, dug_y - 0.8, dig_world_z)
	var shaft_air_local := shaft_air_point_world - Vector3(0.0, -48.0, 0.0)
	_check(field.sample_local(shaft_air_local) > EarthforgeDensityField.ISO_LEVEL, "shaft top is not air directly under the excavated surface")
	var tunnel_center_world := Vector3(dig_world_x, field.tunnel_center_y_at(dig_world_x), field.tunnel_center_z_at(dig_world_x))
	var tunnel_center_local := tunnel_center_world - field.origin
	_check(tunnel_center_local.z > 0.0 and tunnel_center_local.z < 64.0, "tunnel corridor centre escaped its region band")
	_check(field.sample_local(tunnel_center_local) > EarthforgeDensityField.ISO_LEVEL, "shaft bottom did not reach the tunnel corridor")
	# The shaft carved toward the corridor must be continuous between the top
	# sphere under the dig site and the tunnel centre.
	var shaft_top_world := Vector3(dig_world_x, dug_y - 3.0, dig_world_z)
	for shaft_t in [0.25, 0.5, 0.75]:
		var shaft_point_world := shaft_top_world.lerp(tunnel_center_world, shaft_t)
		_check(field.sample_local(shaft_point_world - field.origin) > EarthforgeDensityField.ISO_LEVEL, "shaft is not continuous at t=%.2f" % shaft_t)
	var cave_updated: bool = await _wait_until(func() -> bool:
		if cave.mesh == null or not is_instance_valid(cave.collision_body):
			return false
		var arrays: Array = cave.mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		return verts != cave_vertices_before and _local_cave_max_y(verts, cave.position, dig_world_x, dig_world_z, 8.0) > max_y_before
	, 900)
	_check(cave_updated, "cave mesh was not rebuilt after connecting the surface shaft")
	_check(cave.position == Vector3(0.0, -48.0, 0.0), "cave chunk position drifted")
	var cave_after_arrays: Array = cave.mesh.surface_get_arrays(0) if cave.mesh != null else []
	if not cave_after_arrays.is_empty():
		var cv: PackedVector3Array = cave_after_arrays[Mesh.ARRAY_VERTEX]
		var cn: PackedVector3Array = cave_after_arrays[Mesh.ARRAY_NORMAL]
		_validate_existing_cave_mesh(cv, cn, field, cave.position)
		var local_max_world_y := _local_cave_max_y(cv, cave.position, dig_world_x, dig_world_z, 8.0)
		_check(local_max_world_y > dug_y - 4.0, "cave mesh does not rise to the connected surface excavation (max world y %.2f vs dug %.2f)" % [local_max_world_y, dug_y])
		_check(local_max_world_y < dug_y + 0.5, "cave mesh protrudes above the excavated surface opening (max world y %.2f vs dug %.2f)" % [local_max_world_y, dug_y])
		_check(is_instance_valid(cave.collision_body), "cave collision missing after shaft rebuild")
	# Boundary-spanning excavation must propagate to the loaded neighbouring tile.
	var boundary_dig_x := 62.0
	var boundary_dig_z := 32.0
	var boundary_base := EarthforgeTerrainRegion._height_seed(boundary_dig_x, boundary_dig_z, seed_value)
	var east_base_height := EarthforgeTerrainRegion._height_seed(65.0, 32.0, seed_value)
	var east_vertices_before: PackedVector3Array = _surface_arrays(region_east)["vertices"]
	var east_before := _min_height_near(east_vertices_before, 1.0, 32.0, 0.7)
	var boundary_result := streamer.excavate_surface(Vector3(boundary_dig_x, boundary_base, boundary_dig_z), 5.0, 2.5)
	_check(boundary_result == 1, "boundary excavation was rejected")
	var boundary_settled: bool = await _wait_until(func() -> bool:
		return not streamer._worker_running and streamer._pending_rebuild.is_empty() and streamer._dirty_surface.is_empty()
	, 1800)
	_check(boundary_settled, "boundary excavation did not finish rebuilding both tiles")
	var own_east_edits: Dictionary = streamer._terrain_edits.get(key_east, {})
	_check(own_east_edits.is_empty(), "neighbour tile should not duplicate the owner's edit as its own")
	var east_combined: Dictionary = region_east.terrain_edits
	var has_translated := false
	for edit_key in east_combined.keys():
		if String(edit_key).begins_with("adj_"):
			has_translated = true
	_check(has_translated, "neighbour tile did not receive the translated surface edit")
	# Boundary point (64, 32) is 2 m from the edit centre at (62, 32).
	var east_expected_hit := EarthforgeTerrainRegion._height_seed(64.0, 32.0, seed_value) - 2.5 * (1.0 - smoothstep(0.0, 5.0, 2.0))
	var east_height_after := region_east.height_at(65.0, 32.0)
	_check(east_height_after < east_base_height - 0.5, "neighbour analytic height did not lower across the boundary")
	var east_vertices_after: PackedVector3Array = _surface_arrays(region_east)["vertices"]
	var east_after := _min_height_near(east_vertices_after, 1.0, 32.0, 0.7)
	_check(not is_nan(east_after) and not is_nan(east_before) and east_after < east_before - 0.5, "neighbour rendered mesh did not lower from propagated excavation")
	_check(absf(region_east.height_at(64.0, 32.0) - east_expected_hit) < 0.001, "neighbour analytic edit translation mismatch at the shared boundary")
	_check(absf(region_east.height_at(62.0, 32.0) - (EarthforgeTerrainRegion._height_seed(62.0, 32.0, seed_value) - 2.5)) < 0.001, "neighbour analytic edit did not reach full depth at the edit centre")
	# Shared boundary vertices of both tiles must still agree after the edit.
	var west_vertices: PackedVector3Array = _surface_arrays(region)["vertices"]
	var east_vertices: PackedVector3Array = _surface_arrays(region_east)["vertices"]
	var west_grid := int(round(sqrt(float(west_vertices.size()))) - 1.0)
	var east_grid := int(round(sqrt(float(east_vertices.size()))) - 1.0)
	_check(west_grid == east_grid and west_grid > 0, "boundary tiles unexpectedly at different LOD in this camera setup")
	var shared_mismatch := 0.0
	if west_grid == east_grid and west_grid > 0:
		var rows := west_grid + 1
		for i in range(rows):
			var wv := west_vertices[i * rows + west_grid]
			var ev := east_vertices[i * rows]
			shared_mismatch = maxf(shared_mismatch, absf(wv.y - ev.y))
	_check(shared_mismatch < 0.001, "shared boundary heights diverged after excavation: %f" % shared_mismatch)
	# A free-direction density carve that straddles a vertical chunk edge must
	# update both local fields, not stop at the region selected by its centre.
	var cave_boundary_point := Vector3(63.5, -10.0, 32.0)
	var cave_boundary_changed := streamer.carve_cave(cave_boundary_point, 4.0)
	_check(cave_boundary_changed > 0, "boundary cave carve did not change density cells")
	var west_density: EarthforgeDensityField = streamer._density_fields[key_center]
	var east_density: EarthforgeDensityField = streamer._density_fields[key_east]
	_check(not west_density.export_deltas().is_empty(), "west density chunk did not receive boundary carve cells")
	_check(not east_density.export_deltas().is_empty(), "east density chunk did not receive boundary carve cells")
	var west_boundary_sample := west_density.sample_local(cave_boundary_point - west_density.origin)
	var east_boundary_sample := east_density.sample_local(cave_boundary_point - east_density.origin)
	_check(west_boundary_sample > EarthforgeDensityField.ISO_LEVEL and east_boundary_sample > EarthforgeDensityField.ISO_LEVEL, "boundary carve is not continuous in both density chunks")
	# Record persisted state, unload everything by moving far away, then reload.
	var saved_field_deltas := field.export_deltas()
	var expected_center_height := streamer.surface_height_at(Vector3(dig_world_x, 0.0, dig_world_z))
	_check(saved_field_deltas.size() > 0, "cave deltas were not stored before unload")
	var expected_east_height := region_east.height_at(65.0, 32.0)
	camera.position = Vector3(4096.0, 60.0, 4096.0)
	var unloaded: bool = await _wait_until(func() -> bool:
		return not streamer._regions.has(key_center) and not streamer._regions.has(key_east) and not streamer._regions.has(key_river)
	, 900)
	_check(unloaded, "regions were not unloaded after the viewer moved away")
	var delta_path := ProjectSettings.globalize_path("user://earthforge/worlds/%s/region_0_0.delta.json" % test_world_id)
	_check(FileAccess.file_exists(delta_path), "unloaded region delta file was not saved to disk")
	await _wait_frames(3)
	camera.position = Vector3(32.0, 44.0, 32.0)
	var reloaded: bool = await _wait_until(func() -> bool:
		return streamer._regions.has(key_center) and streamer._regions.has(key_east) and not streamer._worker_running and streamer._pending.is_empty() and streamer._pending_rebuild.is_empty() and streamer._dirty_surface.is_empty()
	, 3600)
	_check(reloaded, "streamer failed to reload regions after returning")
	if reloaded:
		var reloaded_region: EarthforgeTerrainRegion = streamer._regions[key_center]
		var reloaded_east: EarthforgeTerrainRegion = streamer._regions[key_east]
		_check((streamer._terrain_edits[key_center] as Dictionary).size() == 3, "reloaded region lost surface edits")
		var reloaded_vertices: PackedVector3Array = _surface_arrays(reloaded_region)["vertices"]
		var reloaded_surface_y := _nearest_vertex_height(reloaded_vertices, dig_world_x, dig_world_z, 0.7)
		_check(not is_nan(reloaded_surface_y) and absf(reloaded_surface_y - after_surface_y) < 0.01, "reloaded terrain mesh does not match pre-unload excavated geometry")
		_check(absf(reloaded_region.height_at(dig_world_x, dig_world_z) - expected_center_height) < 0.001, "reloaded analytic height lost excavation edits")
		_check(absf(reloaded_east.height_at(65.0, 32.0) - expected_east_height) < 0.001, "reloaded neighbour lost translated excavation state")
		_check(absf(reloaded_east.height_at(62.0, 32.0) - (EarthforgeTerrainRegion._height_seed(62.0, 32.0, seed_value) - 2.5)) < 0.001, "reloaded neighbour boundary dig height mismatch")
		var reloaded_field: EarthforgeDensityField = streamer._density_fields[key_center]
		_check(reloaded_field.export_deltas() == saved_field_deltas, "reloaded density field deltas differ from pre-unload state")
		_check(reloaded_field.sample_local(shaft_air_local) > EarthforgeDensityField.ISO_LEVEL, "reloaded density field lost the surface-to-cave shaft")
		_check(streamer._cave_chunks.has(key_center), "reloaded region missing cave chunk")
		var reloaded_cave: EarthforgeCaveChunk = streamer._cave_chunks[key_center]
		_check(reloaded_cave.position == Vector3(0.0, -48.0, 0.0), "reloaded cave chunk misplaced")
		var reloaded_cave_ok: bool = await _wait_until(func() -> bool:
			return reloaded_cave.mesh != null and is_instance_valid(reloaded_cave.collision_body) and not reloaded_cave._worker_running
		, 1800)
		_check(reloaded_cave_ok, "reloaded cave mesh/collision was not regenerated")
		var reloaded_extras_ok: bool = await _wait_until(func() -> bool:
			return reloaded_region._extras_root != null and reloaded_east._extras_root != null
		, 600)
		_check(reloaded_extras_ok, "reloaded extras were not assembled")
	root.remove_child(camera)
	camera.queue_free()
	root.remove_child(streamer)
	streamer.queue_free()
	await _wait_frames(4)
	_remove_tree(ProjectSettings.globalize_path("user://earthforge/worlds/" + test_world_id))

func _local_cave_max_y(vertices: PackedVector3Array, cave_position: Vector3, center_x: float, center_z: float, radius: float) -> float:
	var result := -INF
	for v in vertices:
		var world_x := v.x + cave_position.x
		var world_z := v.z + cave_position.z
		if absf(world_x - center_x) <= radius and absf(world_z - center_z) <= radius:
			result = maxf(result, v.y + cave_position.y)
	return result

func _validate_existing_cave_mesh(vertices: PackedVector3Array, normals: PackedVector3Array, field: EarthforgeDensityField, cave_position: Vector3) -> void:
	_check(not vertices.is_empty() and vertices.size() % 3 == 0, "rebuilt cave mesh vertices invalid")
	_check(normals.size() == vertices.size(), "rebuilt cave mesh normal count invalid")
	var finite := true
	for v in vertices:
		if not v.is_finite():
			finite = false
			break
	_check(finite, "rebuilt cave mesh contains non-finite vertices")
	var air_strict := 0
	var air_checked := 0
	var consistent := 0
	var triangles := vertices.size() / 3
	for i in range(triangles):
		var a := vertices[i * 3]
		var b := vertices[i * 3 + 1]
		var c := vertices[i * 3 + 2]
		var front := (c - a).cross(b - a)
		if front.length_squared() <= 1e-10:
			continue
		front = front.normalized()
		if normals[i * 3].dot(front) > 0.99:
			consistent += 1
		# Vertices are local to the cave chunk, which shares the density field's
		# local coordinate frame; no world/cave offset is applied when sampling.
		var centroid := (a + b + c) / 3.0
		var probe := front * 0.4
		var front_value := field.sample_local(centroid + probe)
		var back_value := field.sample_local(centroid - probe)
		if absf(front_value - back_value) <= 0.0001:
			continue
		air_checked += 1
		if front_value > back_value:
			air_strict += 1
	_check(triangles > 0 and consistent * 100 >= triangles * 95, "rebuilt cave normals inconsistent with winding (%d/%d)" % [consistent, triangles])
	_check(air_checked > 0 and air_strict * 100 >= air_checked * 95, "rebuilt cave triangles not oriented toward air (%d/%d unambiguous)" % [air_strict, air_checked])

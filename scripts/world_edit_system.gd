extends Node3D
class_name EarthforgeWorldEditSystem
## Persistent structure placement/removal and deterministic resource harvesting.

var streamer: EarthforgeWorldStreamer
var inventory: Dictionary = {"wood": 0, "stone": 0, "ore": 0, "herb": 0}
var tool_durability := 0
var _structures: Dictionary = {}
var _resource_nodes: Dictionary = {}
var _harvested: Dictionary = {}
var _seed := 481516
var _regrowth_timer := 0.0
const RESOURCE_REGROW_SECONDS := 300.0

func _process(delta: float) -> void:
	_regrowth_timer += delta
	if _regrowth_timer < 10.0:
		return
	_regrowth_timer = 0.0
	if not is_instance_valid(streamer):
		return
	var now := Time.get_unix_time_from_system()
	for region_id in _harvested.keys():
		var parts: PackedStringArray = String(region_id).split(",")
		if parts.size() != 2:
			continue
		var key := Vector2i(int(parts[0]), int(parts[1]))
		if not streamer._regions.has(key):
			continue
		var records: Dictionary = _harvested[region_id].duplicate(true)
		var changed := false
		for node_id in records.keys():
			var harvested_at = records[node_id]
			if harvested_at is float or harvested_at is int:
				if now - float(harvested_at) >= RESOURCE_REGROW_SECONDS:
					records.erase(node_id)
					changed = true
		if changed:
			_harvested[region_id] = records
			streamer._delta_store.mark_dirty(key, "resources", "harvested", records)
			streamer._delta_store.save_region(key)
			_on_region_entered(key)

func _slot_id() -> String:
	return streamer._delta_store.world_id if is_instance_valid(streamer) and is_instance_valid(streamer._delta_store) else "survival_01"

func configure(world_streamer: EarthforgeWorldStreamer, world_seed: int = 481516) -> void:
	streamer = world_streamer
	_seed = world_seed
	var state := streamer._delta_store.load_world_state(_slot_id())
	var saved_inventory = state.get("inventory", {})
	if saved_inventory is Dictionary:
		for item in inventory.keys():
			inventory[item] = maxi(0, int(saved_inventory.get(item, 0)))
	tool_durability = clampi(int(state.get("tool_durability", 0)), 0, 100)
	streamer.region_entered.connect(_on_region_entered)
	streamer.region_exited.connect(_on_region_exited)
	for key in streamer._regions.keys():
		_on_region_entered(key)

func place_structure(world_position: Vector3, kind: String = "foundation") -> bool:
	if not is_instance_valid(streamer):
		return false
	if int(inventory.get("wood", 0)) < 4 or int(inventory.get("stone", 0)) < 2:
		return false
	var key := streamer.world_to_region(world_position)
	if not streamer._regions.has(key):
		return false
	var region: EarthforgeTerrainRegion = streamer._regions[key]
	var local_x := clampf(world_position.x - float(key.x) * streamer.region_size, 2.0, streamer.region_size - 2.0)
	var local_z := clampf(world_position.z - float(key.y) * streamer.region_size, 2.0, streamer.region_size - 2.0)
	var y := region.height_at(world_position.x, world_position.z)
	var id := "structure_%d" % Time.get_ticks_usec()
	var record := {"id": id, "kind": kind, "x": local_x, "y": y, "z": local_z, "rotation": 0.0}
	var region_id := _region_id(key)
	var previous_bucket: Dictionary = _structures.get(region_id, {}).duplicate(true)
	var next_bucket := previous_bucket.duplicate(true)
	next_bucket[id] = record
	# Persist the structure record before exposing it in the scene. A failed disk
	# write must not consume materials or leave an unsaved collidable structure.
	streamer._delta_store.mark_dirty(key, "structures", "placed", next_bucket)
	if not streamer._delta_store.save_region(key):
		streamer._delta_store.mark_dirty(key, "structures", "placed", previous_bucket)
		return false
	var previous_inventory := inventory.duplicate(true)
	inventory["wood"] = int(inventory["wood"]) - 4
	inventory["stone"] = int(inventory["stone"]) - 2
	if not _save_player_state():
		inventory = previous_inventory
		streamer._delta_store.mark_dirty(key, "structures", "placed", previous_bucket)
		streamer._delta_store.save_region(key)
		return false
	_structures[region_id] = next_bucket
	_create_structure_node(key, record)
	return true

func remove_nearest_structure(world_position: Vector3, max_distance: float = 6.0) -> bool:
	var best_id := ""
	var best_key := Vector2i.ZERO
	var best_distance := max_distance
	for region_id in _structures.keys():
		var parts: PackedStringArray = String(region_id).split(",")
		if parts.size() != 2:
			continue
		var key := Vector2i(int(parts[0]), int(parts[1]))
		var bucket: Dictionary = _structures[region_id]
		for id in bucket.keys():
			var record: Dictionary = bucket[id]
			var point := Vector3(float(key.x) * streamer.region_size + float(record.get("x", 0.0)), float(record.get("y", 0.0)), float(key.y) * streamer.region_size + float(record.get("z", 0.0)))
			var distance := point.distance_to(world_position)
			if distance < best_distance:
				best_distance = distance
				best_id = String(id)
				best_key = key
	if best_id.is_empty():
		return false
	var rid := _region_id(best_key)
	var previous_bucket: Dictionary = _structures[rid].duplicate(true)
	var next_bucket := previous_bucket.duplicate(true)
	next_bucket.erase(best_id)
	# Keep the live structure intact unless its removal is safely persisted.
	streamer._delta_store.mark_dirty(best_key, "structures", "placed", next_bucket)
	if not streamer._delta_store.save_region(best_key):
		streamer._delta_store.mark_dirty(best_key, "structures", "placed", previous_bucket)
		return false
	_structures[rid] = next_bucket
	_remove_structure_node(best_key, best_id)
	return true

func harvest_nearest(world_position: Vector3, max_distance: float = 5.0, required_type: String = "") -> String:
	var best_id := ""
	var best_key := Vector2i.ZERO
	var best_type := ""
	var best_distance := max_distance
	for id in _resource_nodes.keys():
		var node: Node3D = _resource_nodes[id]
		if not is_instance_valid(node):
			continue
		var node_type := String(node.get_meta("resource_type", "stone"))
		if not required_type.is_empty() and node_type != required_type:
			continue
		var distance := node.global_position.distance_to(world_position)
		if distance < best_distance:
			best_distance = distance
			best_id = String(id)
			best_type = node_type
			best_key = streamer.world_to_region(node.global_position)
	if best_id.is_empty():
		return ""
	if best_type == "ore" and tool_durability <= 0:
		return "Craft a pickaxe before mining ore."
	# Calculate yield before consuming durability: the final pickaxe use keeps its yield.
	var has_pickaxe := tool_durability > 0
	var amount := 2 if best_type == "stone" and has_pickaxe else 1
	var region_id := _region_id(best_key)
	var harvested: Dictionary = _harvested.get(region_id, {}).duplicate(true)
	harvested[best_id] = Time.get_unix_time_from_system()
	streamer._delta_store.mark_dirty(best_key, "resources", "harvested", harvested)
	if not streamer._delta_store.save_region(best_key):
		streamer._delta_store.mark_dirty(best_key, "resources", "harvested", _harvested.get(region_id, {}))
		return "Harvest could not be saved. Try again."
	var previous_harvested: Dictionary = _harvested.get(region_id, {}).duplicate(true)
	var previous_inventory := inventory.duplicate(true)
	var previous_durability := tool_durability
	_harvested[region_id] = harvested
	inventory[best_type] = int(inventory.get(best_type, 0)) + amount
	if best_type != "wood" and has_pickaxe:
		tool_durability = maxi(0, tool_durability - 1)
	if not _save_player_state():
		_harvested[region_id] = previous_harvested
		inventory = previous_inventory
		tool_durability = previous_durability
		streamer._delta_store.mark_dirty(best_key, "resources", "harvested", previous_harvested)
		streamer._delta_store.save_region(best_key)
		return "Harvest could not be saved. Try again."
	_resource_nodes[best_id].queue_free()
	_resource_nodes.erase(best_id)
	return "%s +%d (tool %d%%)" % [best_type, amount, tool_durability]

func craft_pickaxe() -> bool:
	if int(inventory.get("wood", 0)) < 3 or int(inventory.get("stone", 0)) < 2:
		return false
	var previous_inventory := inventory.duplicate(true)
	var previous_durability := tool_durability
	inventory["wood"] = int(inventory["wood"]) - 3
	inventory["stone"] = int(inventory["stone"]) - 2
	tool_durability = 100
	if not _save_player_state():
		inventory = previous_inventory
		tool_durability = previous_durability
		return false
	return true

func inventory_text() -> String:
	return "WOOD %d  STONE %d  ORE %d  PICK %d%%" % [int(inventory.get("wood", 0)), int(inventory.get("stone", 0)), int(inventory.get("ore", 0)), tool_durability]

func _save_player_state() -> bool:
	if not is_instance_valid(streamer) or not is_instance_valid(streamer._delta_store):
		return false
	var state := streamer._delta_store.load_world_state(_slot_id())
	state["inventory"] = inventory.duplicate(true)
	state["tool_durability"] = tool_durability
	return streamer._delta_store.save_world_state(_slot_id(), state)

func _on_region_entered(key: Vector2i) -> void:
	if not is_instance_valid(streamer) or not streamer._regions.has(key):
		return
	var id := _region_id(key)
	var delta := streamer._delta_store.get_delta(key)
	var saved: Dictionary = delta.get("structures", {}).get("placed", {})
	_structures[id] = saved.duplicate(true)
	for structure_id in saved.keys():
		_create_structure_node(key, saved[structure_id])
	_harvested[id] = delta.get("resources", {}).get("harvested", {}).duplicate(true)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(key.x, key.y, _seed + 719))
	var region: EarthforgeTerrainRegion = streamer._regions[key]
	for i in range(6):
		var local_x := rng.randf_range(7.0, streamer.region_size - 7.0)
		var local_z := rng.randf_range(7.0, streamer.region_size - 7.0)
		var resource_type: String = str(["wood", "stone", "ore", "herb", "herb", "herb"][i])
		var node_id := "%d_%d_resource_%d" % [key.x, key.y, i]
		if _harvested[id].has(node_id) or _resource_nodes.has(node_id):
			continue
		var node := MeshInstance3D.new()
		node.name = node_id
		var mesh := SphereMesh.new()
		mesh.radius = 0.72 if resource_type == "stone" else (0.30 if resource_type == "herb" else 0.48)
		mesh.height = mesh.radius * 1.25
		node.mesh = mesh
		node.position = Vector3(local_x, region.height_at(float(key.x) * streamer.region_size + local_x, float(key.y) * streamer.region_size + local_z) + mesh.radius * 0.45, local_z)
		node.material_override = _resource_material(resource_type)
		node.set_meta("resource_type", resource_type)
		region.add_child(node)
		_resource_nodes[node_id] = node

func _on_region_exited(key: Vector2i) -> void:
	var id := _region_id(key)
	for structure_id in _structures.get(id, {}).keys():
		_remove_structure_node(key, String(structure_id))
	for node_id in _resource_nodes.keys().duplicate():
		if String(node_id).begins_with("%d_%d_resource_" % [key.x, key.y]):
			if is_instance_valid(_resource_nodes[node_id]):
				_resource_nodes[node_id].queue_free()
			_resource_nodes.erase(node_id)

func _create_structure_node(key: Vector2i, record: Dictionary) -> void:
	var id := String(record.get("id", ""))
	if id.is_empty() or not streamer._regions.has(key):
		return
	var region: EarthforgeTerrainRegion = streamer._regions[key]
	if region.has_node("Placed_" + id):
		return
	var body := StaticBody3D.new()
	body.name = "Placed_" + id
	body.position = Vector3(float(record.get("x", 0.0)), float(record.get("y", 0.0)), float(record.get("z", 0.0)))
	var mesh_node := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(3.0, 0.35, 3.0) if String(record.get("kind", "foundation")) == "foundation" else Vector3(1.0, 2.0, 1.0)
	mesh_node.mesh = box
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.34, 0.20, 0.10)
	material.roughness = 0.92
	mesh_node.material_override = material
	body.add_child(mesh_node)
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = box.size
	collision.shape = shape
	body.add_child(collision)
	region.add_child(body)

func _remove_structure_node(key: Vector2i, id: String) -> void:
	if not streamer._regions.has(key):
		return
	var region: Node = streamer._regions[key]
	var node := region.get_node_or_null("Placed_" + id)
	if is_instance_valid(node):
		node.queue_free()

func _resource_material(kind: String) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.roughness = 0.95
	match kind:
		"wood": material.albedo_color = Color(0.31, 0.17, 0.08)
		"ore": material.albedo_color = Color(0.34, 0.39, 0.43)
		_: material.albedo_color = Color(0.35, 0.36, 0.34)
	return material

func _region_id(key: Vector2i) -> String:
	return "%d,%d" % [key.x, key.y]

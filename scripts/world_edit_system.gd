extends Node3D
class_name EarthforgeWorldEditSystem
## Persistent structure placement/removal, multi-recipe crafting, tools, and deterministic resource harvesting.

const RESOURCE_REGROW_SECONDS := 300.0
const BUILD_SNAP_GRID := 3.0
const BUILD_PIECES := ["foundation", "wall", "campfire"]

const STRUCTURE_COSTS := {
	"foundation": {"wood": 4, "stone": 2},
	"wall": {"wood": 3, "stone": 1},
	"campfire": {"wood": 4, "stone": 3}
}

const CRAFT_RECIPES := {
	"pickaxe": {"label": "Pickaxe (3W 2S)", "costs": {"wood": 3, "stone": 2}},
	"axe": {"label": "Field Axe (2W 1S)", "costs": {"wood": 2, "stone": 1}},
	"campfire": {"label": "Campfire Kit (4W 3S)", "costs": {"wood": 4, "stone": 3}},
	"salve": {"label": "Herbal Salve (2H)", "costs": {"herb": 2}}
}

var streamer: EarthforgeWorldStreamer
var inventory: Dictionary = {"wood": 0, "stone": 0, "ore": 0, "herb": 0, "campfire": 0, "salve": 0}
var tool_durability := 0
var axe_durability := 0
var _structures: Dictionary = {}
var _resource_nodes: Dictionary = {}
var _harvested: Dictionary = {}
var _seed := 481516
var _regrowth_timer := 0.0
var _last_error := ""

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
	axe_durability = clampi(int(state.get("axe_durability", 0)), 0, 100)
	if not streamer.region_entered.is_connected(_on_region_entered):
		streamer.region_entered.connect(_on_region_entered)
	if not streamer.region_exited.is_connected(_on_region_exited):
		streamer.region_exited.connect(_on_region_exited)
	for key in streamer._regions.keys():
		_on_region_entered(key)

static func structure_cost(kind: String) -> Dictionary:
	return (STRUCTURE_COSTS.get(kind, STRUCTURE_COSTS["foundation"]) as Dictionary).duplicate(true)

func can_afford(costs: Dictionary) -> bool:
	for item in costs.keys():
		if int(inventory.get(item, 0)) < int(costs[item]):
			return false
	return true

func _format_cost(costs: Dictionary) -> String:
	var parts: Array[String] = []
	for item in costs.keys():
		parts.append("%d %s" % [int(costs[item]), String(item)])
	return " + ".join(parts)

func place_structure(world_position: Vector3, kind: String = "foundation", yaw: float = 0.0) -> bool:
	return bool(place_structure_detailed(world_position, kind, yaw).get("ok", false))

func place_structure_detailed(world_position: Vector3, kind: String = "foundation", yaw: float = 0.0) -> Dictionary:
	_last_error = ""
	if not is_instance_valid(streamer):
		_last_error = "World streamer unavailable."
		return {"ok": false, "message": _last_error}
	var piece := kind if STRUCTURE_COSTS.has(kind) else "foundation"
	var use_kit := piece == "campfire" and int(inventory.get("campfire", 0)) > 0
	var costs := {"campfire": 1} if use_kit else structure_cost(piece)
	if not can_afford(costs):
		_last_error = "%s needs %s." % [piece.capitalize(), _format_cost(structure_cost(piece))]
		return {"ok": false, "message": _last_error}
	var snapped_x := world_position.x
	var snapped_z := world_position.z
	if piece == "foundation" or piece == "wall":
		snapped_x = roundf(world_position.x / BUILD_SNAP_GRID) * BUILD_SNAP_GRID
		snapped_z = roundf(world_position.z / BUILD_SNAP_GRID) * BUILD_SNAP_GRID
	var key := streamer.world_to_region(Vector3(snapped_x, world_position.y, snapped_z))
	if not streamer._regions.has(key):
		_last_error = "Cannot build outside a loaded region."
		return {"ok": false, "message": _last_error}
	var region: EarthforgeTerrainRegion = streamer._regions[key]
	var local_x := clampf(snapped_x - float(key.x) * streamer.region_size, 2.0, streamer.region_size - 2.0)
	var local_z := clampf(snapped_z - float(key.y) * streamer.region_size, 2.0, streamer.region_size - 2.0)
	var sample_wx := float(key.x) * streamer.region_size + local_x
	var sample_wz := float(key.y) * streamer.region_size + local_z
	var y := region.height_at(sample_wx, sample_wz)
	var id := "structure_%d" % Time.get_ticks_usec()
	var snapped_yaw := snappedf(yaw, PI * 0.5) if piece == "wall" else 0.0
	var record := {"id": id, "kind": piece, "x": local_x, "y": y, "z": local_z, "rotation": snapped_yaw}
	var region_id := _region_id(key)
	var previous_bucket: Dictionary = _structures.get(region_id, {}).duplicate(true)
	var next_bucket := previous_bucket.duplicate(true)
	next_bucket[id] = record
	# Persist structure record before exposing it in the scene.
	streamer._delta_store.mark_dirty(key, "structures", "placed", next_bucket)
	if not streamer._delta_store.save_region(key):
		streamer._delta_store.mark_dirty(key, "structures", "placed", previous_bucket)
		_last_error = "Build save failed. Try again."
		return {"ok": false, "message": _last_error}
	var previous_inventory := inventory.duplicate(true)
	for item in costs.keys():
		inventory[item] = int(inventory.get(item, 0)) - int(costs[item])
	if not _save_player_state():
		inventory = previous_inventory
		streamer._delta_store.mark_dirty(key, "structures", "placed", previous_bucket)
		streamer._delta_store.save_region(key)
		_last_error = "Player state save failed."
		return {"ok": false, "message": _last_error}
	_structures[region_id] = next_bucket
	_create_structure_node(key, record)
	var label := piece.capitalize()
	return {"ok": true, "kind": piece, "message": "%s placed and saved." % label}

func remove_nearest_structure(world_position: Vector3, max_distance: float = 6.0) -> bool:
	var best_id := ""
	var best_key := Vector2i.ZERO
	var best_distance := max_distance
	var best_kind := "foundation"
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
				best_kind = String(record.get("kind", "foundation"))
	if best_id.is_empty():
		return false
	var rid := _region_id(best_key)
	var previous_bucket: Dictionary = _structures[rid].duplicate(true)
	var next_bucket := previous_bucket.duplicate(true)
	next_bucket.erase(best_id)
	streamer._delta_store.mark_dirty(best_key, "structures", "placed", next_bucket)
	if not streamer._delta_store.save_region(best_key):
		streamer._delta_store.mark_dirty(best_key, "structures", "placed", previous_bucket)
		return false
	_structures[rid] = next_bucket
	_remove_structure_node(best_key, best_id)
	# Refund 50% (rounded up) of materials on dismantle.
	var refund := structure_cost(best_kind)
	for item in refund.keys():
		inventory[item] = int(inventory.get(item, 0)) + ceili(float(refund[item]) * 0.5)
	_save_player_state()
	return true

func has_structure_near(world_position: Vector3, max_distance: float, required_kind: String = "") -> bool:
	for region_id in _structures.keys():
		var parts: PackedStringArray = String(region_id).split(",")
		if parts.size() != 2:
			continue
		var key := Vector2i(int(parts[0]), int(parts[1]))
		var bucket: Dictionary = _structures[region_id]
		for id in bucket.keys():
			var record: Dictionary = bucket[id]
			if not required_kind.is_empty() and String(record.get("kind", "foundation")) != required_kind:
				continue
			var point := Vector3(
				float(key.x) * streamer.region_size + float(record.get("x", 0.0)),
				float(record.get("y", 0.0)),
				float(key.y) * streamer.region_size + float(record.get("z", 0.0))
			)
			var horiz := Vector2(point.x - world_position.x, point.z - world_position.z).length()
			if horiz <= max_distance and absf(point.y - world_position.y) <= 5.5:
				return true
	return false

func has_shelter_near(world_position: Vector3, max_distance: float = 6.5) -> bool:
	return has_structure_near(world_position, max_distance, "foundation") or has_structure_near(world_position, max_distance, "wall")

func has_campfire_near(world_position: Vector3, max_distance: float = 7.5) -> bool:
	return has_structure_near(world_position, max_distance, "campfire")

func harvest_nearest(world_position: Vector3, max_distance: float = 5.0, required_type: String = "") -> String:
	var result := harvest_nearest_detailed(world_position, max_distance, required_type)
	if bool(result.get("ok", false)):
		return "%s +%d (tool %d%%)" % [String(result["type"]), int(result["amount"]), tool_durability]
	return String(result.get("message", ""))

func harvest_nearest_detailed(world_position: Vector3, max_distance: float = 5.0, required_type: String = "") -> Dictionary:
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
		return {"ok": false, "type": "", "amount": 0, "message": ""}
	if best_type == "ore" and tool_durability <= 0:
		return {"ok": false, "type": "ore", "amount": 0, "message": "Craft a pickaxe before mining ore."}
	var has_pickaxe := tool_durability > 0
	var has_axe := axe_durability > 0
	var amount := 1
	if best_type == "stone" and has_pickaxe:
		amount = 2
	elif best_type == "wood" and has_axe:
		amount = 2
	var region_id := _region_id(best_key)
	var harvested: Dictionary = _harvested.get(region_id, {}).duplicate(true)
	harvested[best_id] = Time.get_unix_time_from_system()
	streamer._delta_store.mark_dirty(best_key, "resources", "harvested", harvested)
	if not streamer._delta_store.save_region(best_key):
		streamer._delta_store.mark_dirty(best_key, "resources", "harvested", _harvested.get(region_id, {}))
		return {"ok": false, "type": best_type, "amount": 0, "message": "Harvest could not be saved. Try again."}
	var previous_harvested: Dictionary = _harvested.get(region_id, {}).duplicate(true)
	var previous_inventory := inventory.duplicate(true)
	var previous_pick := tool_durability
	var previous_axe := axe_durability
	_harvested[region_id] = harvested
	inventory[best_type] = int(inventory.get(best_type, 0)) + amount
	if (best_type == "stone" or best_type == "ore") and has_pickaxe:
		tool_durability = maxi(0, tool_durability - (4 if best_type == "ore" else 2))
	elif best_type == "wood" and has_axe:
		axe_durability = maxi(0, axe_durability - 2)
	if not _save_player_state():
		_harvested[region_id] = previous_harvested
		inventory = previous_inventory
		tool_durability = previous_pick
		axe_durability = previous_axe
		streamer._delta_store.mark_dirty(best_key, "resources", "harvested", previous_harvested)
		streamer._delta_store.save_region(best_key)
		return {"ok": false, "type": best_type, "amount": 0, "message": "Harvest could not be saved. Try again."}
	_resource_nodes[best_id].queue_free()
	_resource_nodes.erase(best_id)
	return {
		"ok": true,
		"type": best_type,
		"amount": amount,
		"message": "%s +%d (pick %d%% / axe %d%%)" % [best_type, amount, tool_durability, axe_durability]
	}

func craft_pickaxe() -> bool:
	return bool(craft_recipe("pickaxe").get("ok", false))

func craft_recipe(recipe_id: String) -> Dictionary:
	if not CRAFT_RECIPES.has(recipe_id):
		return {"ok": false, "message": "Unknown recipe."}
	var recipe: Dictionary = CRAFT_RECIPES[recipe_id]
	var costs: Dictionary = recipe["costs"]
	if not can_afford(costs):
		return {"ok": false, "message": "%s needs %s." % [recipe_id.capitalize(), _format_cost(costs)]}
	var previous_inventory := inventory.duplicate(true)
	var previous_pick := tool_durability
	var previous_axe := axe_durability
	for item in costs.keys():
		inventory[item] = int(inventory.get(item, 0)) - int(costs[item])
	match recipe_id:
		"pickaxe":
			tool_durability = 100
		"axe":
			axe_durability = 100
		"campfire":
			inventory["campfire"] = int(inventory.get("campfire", 0)) + 1
		"salve":
			inventory["salve"] = int(inventory.get("salve", 0)) + 1
	if not _save_player_state():
		inventory = previous_inventory
		tool_durability = previous_pick
		axe_durability = previous_axe
		return {"ok": false, "message": "Craft save failed. Try again."}
	return {"ok": true, "recipe": recipe_id, "message": "Crafted %s." % recipe_id.capitalize()}

func consume_herb() -> bool:
	if int(inventory.get("herb", 0)) <= 0:
		return false
	var prev := inventory.duplicate(true)
	inventory["herb"] = int(inventory["herb"]) - 1
	if not _save_player_state():
		inventory = prev
		return false
	return true

func use_salve() -> bool:
	if int(inventory.get("salve", 0)) <= 0:
		return false
	var prev := inventory.duplicate(true)
	inventory["salve"] = int(inventory["salve"]) - 1
	if not _save_player_state():
		inventory = prev
		return false
	return true

func inventory_text() -> String:
	return "WOOD %d  STONE %d  ORE %d  HERB %d  SALVE %d  FIRE %d  PICK %d%%  AXE %d%%" % [
		int(inventory.get("wood", 0)),
		int(inventory.get("stone", 0)),
		int(inventory.get("ore", 0)),
		int(inventory.get("herb", 0)),
		int(inventory.get("salve", 0)),
		int(inventory.get("campfire", 0)),
		tool_durability,
		axe_durability
	]

func _save_player_state() -> bool:
	if not is_instance_valid(streamer) or not is_instance_valid(streamer._delta_store):
		return false
	var state := streamer._delta_store.load_world_state(_slot_id())
	state["inventory"] = inventory.duplicate(true)
	state["tool_durability"] = tool_durability
	state["axe_durability"] = axe_durability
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
	var resource_types := ["wood", "wood", "stone", "stone", "ore", "herb", "herb", "herb"]
	for i in range(resource_types.size()):
		var node_id := "%d_%d_resource_%d" % [key.x, key.y, i]
		var local_x := rng.randf_range(7.0, streamer.region_size - 7.0)
		var local_z := rng.randf_range(7.0, streamer.region_size - 7.0)
		var wx := float(key.x) * streamer.region_size + local_x
		var wz := float(key.y) * streamer.region_size + local_z
		var river_x := EarthforgeTerrainRegion.river_center_x(wz)
		if absf(wx - river_x) < EarthforgeTerrainRegion.RIVER_HALF_WIDTH + 2.0:
			local_x = clampf(local_x + (10.0 if wx >= river_x else -10.0), 6.0, streamer.region_size - 6.0)
			wx = float(key.x) * streamer.region_size + local_x
		var resource_type: String = str(resource_types[i])
		if _harvested[id].has(node_id) or _resource_nodes.has(node_id):
			continue
		var node := _create_resource_node(node_id, resource_type, Vector3(local_x, region.height_at(wx, wz), local_z))
		region.add_child(node)
		_resource_nodes[node_id] = node

func _create_resource_node(node_id: String, resource_type: String, ground_pos: Vector3) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = node_id
	var offset_y := 0.25
	match resource_type:
		"wood":
			var log_mesh := CylinderMesh.new()
			log_mesh.top_radius = 0.22
			log_mesh.bottom_radius = 0.26
			log_mesh.height = 1.4
			node.mesh = log_mesh
			node.rotation.z = PI * 0.48
			offset_y = 0.26
		"ore":
			var ore_mesh := BoxMesh.new()
			ore_mesh.size = Vector3(1.1, 0.85, 1.0)
			node.mesh = ore_mesh
			node.rotation = Vector3(0.18, 0.55, 0.12)
			offset_y = 0.36
		"herb":
			var herb_mesh := SphereMesh.new()
			herb_mesh.radius = 0.42
			herb_mesh.height = 0.58
			node.mesh = herb_mesh
			node.scale = Vector3(1.2, 0.85, 1.2)
			offset_y = 0.24
		_:
			var rock_mesh := SphereMesh.new()
			rock_mesh.radius = 0.68
			rock_mesh.height = 0.85
			node.mesh = rock_mesh
			offset_y = 0.30
	node.position = ground_pos + Vector3(0.0, offset_y, 0.0)
	node.material_override = _resource_material(resource_type)
	node.set_meta("resource_type", resource_type)
	return node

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
	var kind := String(record.get("kind", "foundation"))
	var body := StaticBody3D.new()
	body.name = "Placed_" + id
	body.position = Vector3(float(record.get("x", 0.0)), float(record.get("y", 0.0)), float(record.get("z", 0.0)))
	body.rotation.y = float(record.get("rotation", 0.0))
	var mesh_node := MeshInstance3D.new()
	var shape_box := BoxShape3D.new()
	var material := StandardMaterial3D.new()
	material.roughness = 0.90
	match kind:
		"wall":
			var wall_box := BoxMesh.new()
			wall_box.size = Vector3(3.0, 2.5, 0.30)
			mesh_node.mesh = wall_box
			mesh_node.position.y = 1.25
			material.albedo_color = Color(0.39, 0.24, 0.12)
			shape_box.size = wall_box.size
		"campfire":
			var ring := CylinderMesh.new()
			ring.top_radius = 0.72
			ring.bottom_radius = 0.85
			ring.height = 0.35
			mesh_node.mesh = ring
			mesh_node.position.y = 0.16
			material.albedo_color = Color(0.32, 0.30, 0.28)
			shape_box.size = Vector3(1.4, 0.45, 1.4)
			var flame := MeshInstance3D.new()
			var flame_mesh := SphereMesh.new()
			flame_mesh.radius = 0.30
			flame_mesh.height = 0.65
			flame.mesh = flame_mesh
			flame.position.y = 0.48
			var flame_mat := StandardMaterial3D.new()
			flame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			flame_mat.albedo_color = Color(1.0, 0.56, 0.16)
			flame_mat.emission_enabled = true
			flame_mat.emission = Color(1.0, 0.48, 0.10)
			flame_mat.emission_energy_multiplier = 2.0
			flame.material_override = flame_mat
			body.add_child(flame)
			var fire_light := OmniLight3D.new()
			fire_light.position.y = 0.95
			fire_light.light_color = Color(1.0, 0.62, 0.26)
			fire_light.light_energy = 2.1
			fire_light.omni_range = 10.5
			body.add_child(fire_light)
		_:
			var box := BoxMesh.new()
			box.size = Vector3(3.0, 0.35, 3.0)
			mesh_node.mesh = box
			mesh_node.position.y = 0.175
			material.albedo_color = Color(0.34, 0.20, 0.10)
			shape_box.size = box.size
	mesh_node.material_override = material
	body.add_child(mesh_node)
	var collision := CollisionShape3D.new()
	collision.position.y = mesh_node.position.y
	collision.shape = shape_box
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
	material.roughness = 0.92
	match kind:
		"wood":
			material.albedo_color = Color(0.36, 0.20, 0.09)
		"ore":
			material.albedo_color = Color(0.28, 0.38, 0.46)
			material.metallic = 0.45
			material.roughness = 0.45
		"herb":
			material.albedo_color = Color(0.18, 0.56, 0.19)
			material.roughness = 0.78
		_:
			material.albedo_color = Color(0.42, 0.43, 0.40)
	return material

func _region_id(key: Vector2i) -> String:
	return "%d,%d" % [key.x, key.y]

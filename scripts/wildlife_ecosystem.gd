extends Node3D
## Lightweight deterministic wildlife for the mobile survival slice.
## Animals roam on loaded terrain, avoid the river corridor and flee from the player.

var streamer: Node
var player: Node3D
var _rng := RandomNumberGenerator.new()
var _agents: Array[Dictionary] = []
var _tick := 0.0

const SPECIES := [
	{"name": "DEER", "count": 4, "scale": 1.0, "speed": 1.35, "color": Color(0.48, 0.29, 0.16)},
	{"name": "FOX", "count": 2, "scale": 0.62, "speed": 2.0, "color": Color(0.68, 0.31, 0.12)}
]

func configure(world_streamer: Node, world_player: Node3D, world_seed: int) -> void:
	streamer = world_streamer
	player = world_player
	_rng.seed = world_seed ^ 0x5F3759DF
	for species in SPECIES:
		for index in range(int(species["count"])):
			var animal := _make_animal(species)
			add_child(animal)
			var angle := _rng.randf_range(0.0, TAU)
			var distance := _rng.randf_range(17.0, 43.0)
			var position := Vector3(cos(angle) * distance, 0.0, sin(angle) * distance + 12.0)
			if _is_river_corridor(position):
				position.x += 14.0 if position.x < -22.0 else -14.0
			var ground: float = float(streamer.surface_height_at(position))
			if is_nan(ground):
				ground = 0.0
			position.y = ground
			animal.global_position = position
			_agents.append({
				"node": animal,
				"species": species,
				"goal": position,
				"wait": _rng.randf_range(0.5, 3.0),
				"phase": _rng.randf_range(0.0, TAU)
			})

func _is_river_corridor(position: Vector3) -> bool:
	var river_x := EarthforgeTerrainRegion.river_center_x(position.z)
	return absf(position.x - river_x) < 8.0

func get_animal_count() -> int:
	return _agents.size()

func nearest_animal_distance(world_position: Vector3) -> float:
	var best := INF
	for agent in _agents:
		var animal: Node3D = agent["node"]
		if is_instance_valid(animal):
			best = minf(best, animal.global_position.distance_to(world_position))
	return best

func _make_animal(species: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = String(species["name"])
	var scale_factor := float(species["scale"])
	var coat := StandardMaterial3D.new()
	coat.albedo_color = species["color"]
	coat.roughness = 0.95
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.12, 0.085, 0.06)
	dark.roughness = 1.0
	var body := MeshInstance3D.new()
	var body_mesh := CapsuleMesh.new()
	body_mesh.radius = 0.34 * scale_factor
	body_mesh.height = 1.15 * scale_factor
	body.mesh = body_mesh
	body.rotation.z = PI * 0.5
	body.position.y = 0.62 * scale_factor
	body.material_override = coat
	root.add_child(body)
	var head := MeshInstance3D.new()
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.23 * scale_factor
	head_mesh.height = 0.42 * scale_factor
	head.mesh = head_mesh
	head.position = Vector3(0.0, 0.88 * scale_factor, -0.52 * scale_factor)
	head.material_override = coat
	root.add_child(head)
	for side in [-1.0, 1.0]:
		var leg := MeshInstance3D.new()
		var leg_mesh := CylinderMesh.new()
		leg_mesh.top_radius = 0.055 * scale_factor
		leg_mesh.bottom_radius = 0.07 * scale_factor
		leg_mesh.height = 0.55 * scale_factor
		leg.mesh = leg_mesh
		leg.position = Vector3(side * 0.19 * scale_factor, 0.28 * scale_factor, 0.0)
		leg.material_override = dark
		root.add_child(leg)
	return root

func _process(delta: float) -> void:
	if not is_instance_valid(streamer):
		return
	_tick += delta
	if _tick < 0.35:
		return
	var step := _tick
	_tick = 0.0
	for agent in _agents:
		var animal: Node3D = agent["node"]
		if not is_instance_valid(animal):
			continue
		var goal: Vector3 = agent["goal"]
		var wait := float(agent["wait"]) - step
		var fleeing := is_instance_valid(player) and animal.global_position.distance_to(player.global_position) < 8.0
		if fleeing:
			var away := animal.global_position - player.global_position
			away.y = 0.0
			if away.length_squared() > 0.01:
				goal = animal.global_position + away.normalized() * 13.0
			wait = 0.0
		elif wait <= 0.0 or animal.global_position.distance_to(goal) < 1.4:
			var angle := _rng.randf_range(0.0, TAU)
			var distance := _rng.randf_range(5.0, 13.0)
			goal = animal.global_position + Vector3(cos(angle) * distance, 0.0, sin(angle) * distance)
			if _is_river_corridor(goal):
				var river_x := EarthforgeTerrainRegion.river_center_x(goal.z)
				goal.x += 12.0 if goal.x < river_x else -12.0
			wait = _rng.randf_range(2.0, 6.0)
		# Keep the ecosystem populated near a roaming player instead of stranding animals behind.
		if is_instance_valid(player) and animal.global_position.distance_to(player.global_position) > 85.0:
			var respawn_angle := _rng.randf_range(0.0, TAU)
			var respawn_dist := _rng.randf_range(24.0, 44.0)
			var candidate := player.global_position + Vector3(cos(respawn_angle) * respawn_dist, 0.0, sin(respawn_angle) * respawn_dist)
			if _is_river_corridor(candidate):
				candidate.x += 14.0 if candidate.x < EarthforgeTerrainRegion.river_center_x(candidate.z) else -14.0
			var candidate_ground: float = float(streamer.surface_height_at(candidate))
			if not is_nan(candidate_ground):
				animal.global_position = Vector3(candidate.x, candidate_ground, candidate.z)
				goal = animal.global_position
				agent["goal"] = goal
				agent["wait"] = _rng.randf_range(1.0, 3.0)
				continue
		var direction := goal - animal.global_position
		direction.y = 0.0
		if direction.length_squared() > 0.04:
			var speed := float(agent["species"]["speed"]) * (2.2 if fleeing else 1.0)
			var movement := direction.normalized() * speed * step
			var next_position := animal.global_position + movement
			var ground: float = float(streamer.surface_height_at(next_position))
			if not is_nan(ground):
				var phase := fposmod(float(agent["phase"]) + step * (9.0 if fleeing else 4.8), TAU)
				agent["phase"] = phase
				var stride_bob := absf(sin(phase)) * (0.10 if fleeing else 0.05)
				animal.global_position = Vector3(next_position.x, ground + stride_bob, next_position.z)
				animal.rotation.y = lerp_angle(animal.rotation.y, atan2(-direction.x, -direction.z), minf(step * 4.0, 1.0))
				animal.rotation.z = sin(phase) * (0.06 if fleeing else 0.03)
		else:
			animal.rotation.z = move_toward(animal.rotation.z, 0.0, step * 0.4)
		agent["goal"] = goal
		agent["wait"] = wait

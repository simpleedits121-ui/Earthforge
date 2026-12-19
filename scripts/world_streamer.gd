extends Node3D
class_name EarthforgeWorldStreamer
## Bounded, deterministic region streaming with a per-frame generation budget.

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
var _generation_center := Vector2i.ZERO

signal region_entered(region: Vector2i)
signal region_exited(region: Vector2i)

func configure(world_seed: int) -> void:
	_seed = world_seed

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
	var budget := generation_budget
	while budget > 0 and not _pending.is_empty():
		var key: Vector2i = _pending.pop_front()
		if not _regions.has(key):
			var region := EarthforgeTerrainRegion.new()
			region.name = "Region_%d_%d" % [key.x, key.y]
			region.build(region_size, _seed, key)
			add_child(region)
			_regions[key] = region
			region_entered.emit(key)
		budget -= 1

func _refresh(center: Vector2i) -> void:
	_generation_center = center
	_pending.clear()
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
		if not _regions.has(key):
			_pending.append(key)
	var keep_radius := active_radius + unload_margin
	for key in _regions.keys():
		if absi(key.x - center.x) > keep_radius or absi(key.y - center.y) > keep_radius:
			var node: Node = _regions[key]
			if is_instance_valid(node):
				node.queue_free()
			_regions.erase(key)
			region_exited.emit(key)

func active_region_count() -> int:
	return _regions.size()

func world_to_region(position: Vector3) -> Vector2i:
	return Vector2i(floori(position.x / region_size), floori(position.z / region_size))

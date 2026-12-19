extends Node3D
class_name EarthforgeWorldStreamer
## Manages a bounded active window of deterministic world regions.
## Region content is generated from coordinates, not global random state.

@export var region_size := 64.0
@export_range(1, 8) var active_radius := 2
@export var update_interval := 0.35
@export var unload_margin := 1
var _regions: Dictionary = {}
var _timer := 0.0
var _last_center := Vector2i(2147483647, 2147483647)
var _seed := 481516

signal region_entered(region: Vector2i)
signal region_exited(region: Vector2i)

func configure(world_seed: int) -> void:
	_seed = world_seed

func _process(delta: float) -> void:
	_timer += delta
	if _timer < update_interval:
		return
	_timer = 0.0
	var viewer := get_viewport().get_camera_3d()
	if viewer == null:
		return
	var center := Vector2i(floori(viewer.global_position.x / region_size), floori(viewer.global_position.z / region_size))
	if center == _last_center:
		return
	_last_center = center
	_refresh(center)

func _refresh(center: Vector2i) -> void:
	for z in range(-active_radius, active_radius + 1):
		for x in range(-active_radius, active_radius + 1):
			var key := center + Vector2i(x, z)
			if not _regions.has(key):
				_regions[key] = _make_region(key)
				region_entered.emit(key)
	var keep_radius := active_radius + unload_margin
	for key in _regions.keys():
		if absi(key.x - center.x) > keep_radius or absi(key.y - center.y) > keep_radius:
			var node: Node = _regions[key]
			if is_instance_valid(node):
				node.queue_free()
			_regions.erase(key)
			region_exited.emit(key)

func _make_region(key: Vector2i) -> Node3D:
	var root := Node3D.new()
	root.name = "Region_%d_%d" % [key.x, key.y]
	root.position = Vector3(key.x * region_size, 0.0, key.y * region_size)
	root.set_meta("world_seed", _seed)
	root.set_meta("region_coord", key)
	add_child(root)
	return root

func active_region_count() -> int:
	return _regions.size()

func world_to_region(position: Vector3) -> Vector2i:
	return Vector2i(floori(position.x / region_size), floori(position.z / region_size))

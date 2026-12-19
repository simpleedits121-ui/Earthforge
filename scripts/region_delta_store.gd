extends Node
class_name EarthforgeRegionDeltaStore
## Versioned persistence for player edits. Stores only deltas from deterministic base terrain.

const VERSION := 2
const ROOT := "user://earthforge/worlds"
@export var world_id := "survival_01"
var _dirty: Dictionary = {}

func mark_dirty(region: Vector2i, category: String, key: String, value: Variant) -> void:
	var id := _region_id(region)
	if not _dirty.has(id):
		_dirty[id] = {"terrain": {}, "structures": {}, "caves": {}}
	var bucket: Dictionary = _dirty[id].get(category, {})
	bucket[key] = value
	_dirty[id][category] = bucket

func get_delta(region: Vector2i) -> Dictionary:
	var id := _region_id(region)
	if _dirty.has(id):
		return _dirty[id].duplicate(true)
	var path := _path(region)
	if not FileAccess.file_exists(path):
		return {"terrain": {}, "structures": {}, "caves": {}}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var parsed = JSON.parse_string(file.get_as_text())
	if not parsed is Dictionary or int(parsed.get("version", -1)) != VERSION:
		return {}
	var payload = parsed.get("delta", {})
	return payload if payload is Dictionary else {}

func save_region(region: Vector2i) -> bool:
	var delta := get_delta(region)
	var directory := ROOT.path_join(world_id)
	var absolute := ProjectSettings.globalize_path(directory)
	if not DirAccess.dir_exists_absolute(absolute):
		if DirAccess.make_dir_recursive_absolute(absolute) != OK:
			return false
	var file := FileAccess.open(_path(region), FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify({"version": VERSION, "region": [region.x, region.y], "delta": delta}))
	if file.get_error() != OK:
		return false
	_dirty.erase(_region_id(region))
	return true

func save_all_dirty() -> int:
	var saved := 0
	for id in _dirty.keys():
		var parts: PackedStringArray = String(id).split(",")
		if parts.size() == 2 and save_region(Vector2i(int(parts[0]), int(parts[1]))):
			saved += 1
	return saved

func _exit_tree() -> void:
	save_all_dirty()

func _region_id(region: Vector2i) -> String:
	return "%d,%d" % [region.x, region.y]

func _path(region: Vector2i) -> String:
	return ROOT.path_join(world_id).path_join("region_%d_%d.delta.json" % [region.x, region.y])

extends Node
class_name EarthforgeRegionDeltaStore
## Versioned persistence for player edits. Stores only deltas from deterministic base terrain.

const VERSION := 2
const ROOT := "user://earthforge/worlds"
@export var world_id := "survival_01"
var _dirty: Dictionary = {}

func mark_dirty(region: Vector2i, category: String, key: String, value: Variant) -> void:
	if not ["terrain", "structures", "caves", "resources"].has(category):
		push_warning("EARTHFORGE: ignored unknown delta category '%s'" % category)
		return
	var id := _region_id(region)
	# Seed the dirty cache from disk before changing one field. Otherwise a later
	# save would replace the whole region payload and silently erase other edits.
	if not _dirty.has(id):
		_dirty[id] = _load_disk_delta(region)
	var bucket: Dictionary = _dirty[id].get(category, {})
	bucket[key] = value
	_dirty[id][category] = bucket

func get_delta(region: Vector2i) -> Dictionary:
	var id := _region_id(region)
	if _dirty.has(id):
		return _dirty[id].duplicate(true)
	return _load_disk_delta(region)

func _load_disk_delta(region: Vector2i) -> Dictionary:
	var empty := {"terrain": {}, "structures": {}, "caves": {}, "resources": {}}
	var path := _path(region)
	if not FileAccess.file_exists(path):
		return empty
	var parsed = _read_json_with_backup(path)
	if not parsed is Dictionary or int(parsed.get("version", -1)) != VERSION:
		push_warning("EARTHFORGE: ignored incompatible region delta at %s" % path)
		return empty
	if parsed.get("region", []) != [region.x, region.y]:
		push_warning("EARTHFORGE: ignored region delta with mismatched coordinates")
		return empty
	var payload = parsed.get("delta", {})
	if not payload is Dictionary:
		return empty
	var result := empty.duplicate(true)
	for category in ["terrain", "structures", "caves", "resources"]
		var bucket = payload.get(category, {})
		if bucket is Dictionary:
			result[category] = bucket.duplicate(true)
	return result

func save_region(region: Vector2i) -> bool:
	var delta := get_delta(region)
	var directory := ROOT.path_join(world_id)
	var absolute := ProjectSettings.globalize_path(directory)
	if not DirAccess.dir_exists_absolute(absolute):
		if DirAccess.make_dir_recursive_absolute(absolute) != OK:
			return false
	if not _write_json_atomic(_path(region), {"version": VERSION, "region": [region.x, region.y], "delta": delta}):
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

func save_world_state(world_id: String, state: Dictionary) -> bool:
	var directory := ROOT.path_join(world_id)
	var absolute := ProjectSettings.globalize_path(directory)
	if not DirAccess.dir_exists_absolute(absolute):
		if DirAccess.make_dir_recursive_absolute(absolute) != OK:
			return false
	return _write_json_atomic(directory.path_join("player_state.json"), {"version": VERSION, "state": state})

func load_world_state(world_id: String) -> Dictionary:
	var path := ROOT.path_join(world_id).path_join("player_state.json")
	if not FileAccess.file_exists(path):
		return {}
	var parsed = _read_json_with_backup(path)
	if not parsed is Dictionary or int(parsed.get("version", -1)) != VERSION:
		return {}
	var state = parsed.get("state", {})
	return state.duplicate(true) if state is Dictionary else {}

func _write_json_atomic(path: String, payload: Dictionary) -> bool:
	var temporary := path + ".tmp"
	var backup := path + ".bak"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(payload))
	var write_ok := file.get_error() == OK
	file.close()
	if not write_ok:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary))
		return false
	var target_abs := ProjectSettings.globalize_path(path)
	var temporary_abs := ProjectSettings.globalize_path(temporary)
	var backup_abs := ProjectSettings.globalize_path(backup)
	if FileAccess.file_exists(path):
		if FileAccess.file_exists(backup):
			DirAccess.remove_absolute(backup_abs)
		if DirAccess.rename_absolute(target_abs, backup_abs) != OK:
			DirAccess.remove_absolute(temporary_abs)
			return false
	if DirAccess.rename_absolute(temporary_abs, target_abs) != OK:
		if FileAccess.file_exists(backup):
			DirAccess.rename_absolute(backup_abs, target_abs)
		return false
	if FileAccess.file_exists(backup):
		DirAccess.remove_absolute(backup_abs)
	return true

func _read_json_with_backup(path: String) -> Variant:
	for candidate in [path, path + ".bak"]:
		if not FileAccess.file_exists(candidate):
			continue
		var file := FileAccess.open(candidate, FileAccess.READ)
		if file == null:
			continue
		var parsed = JSON.parse_string(file.get_as_text())
		if parsed is Dictionary:
			return parsed
	return null

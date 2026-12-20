extends Node
class_name EarthforgeRegionDeltaStore
## Versioned, journaled persistence for player edits and world snapshots.

const VERSION := 2
const METADATA_VERSION := 1
const ROOT := "user://earthforge/worlds"
const SLOT_INDEX := "user://earthforge/slots.json"
var world_id := "survival_01"
var _dirty: Dictionary = {}

func get_active_slot_id() -> String:
	var slots := _load_slot_index()
	var active := String(slots.get("__active_slot", "survival_01"))
	return active if _valid_slot_id(active) else "survival_01"

func activate_save_slot(slot_id: String) -> bool:
	if not _valid_slot_id(slot_id):
		return false
	var slots := _load_slot_index()
	if not slots.has(slot_id):
		return false
	if not save_all_dirty() and not _dirty.is_empty():
		return false
	slots["__active_slot"] = slot_id
	return _save_slot_index(slots)

func rename_save_slot(slot_id: String, display_name: String) -> bool:
	if not _valid_slot_id(slot_id) or display_name.strip_edges().is_empty():
		return false
	var slots := _load_slot_index()
	if not slots.has(slot_id):
		return false
	var entry: Dictionary = slots[slot_id]
	entry["display_name"] = display_name.strip_edges().left(48)
	slots[slot_id] = entry
	if not _save_slot_index(slots):
		return false
	var metadata := load_world_metadata(slot_id)
	metadata["display_name"] = entry["display_name"]
	return save_world_metadata(slot_id, metadata)

func mark_dirty(region: Vector2i, category: String, key: String, value: Variant) -> void:
	if not ["terrain", "structures", "caves", "resources"].has(category):
		push_warning("EARTHFORGE: ignored unknown delta category '%s'" % category)
		return
	var id := _region_id(region)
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

func _empty_delta() -> Dictionary:
	return {"terrain": {}, "structures": {}, "caves": {}, "resources": {}}

func _load_disk_delta(region: Vector2i) -> Dictionary:
	var path := _path(region)
	var parsed = _read_json_with_backup(path)
	if not parsed is Dictionary:
		return _empty_delta()
	var version := int(parsed.get("version", -1))
	if version < 1 or version > VERSION:
		push_warning("EARTHFORGE: ignored incompatible region delta at %s" % path)
		return _empty_delta()
	var stored_region: Variant = parsed.get("region", parsed.get("coord", []))
	if not stored_region is Array or stored_region.size() != 2:
		push_warning("EARTHFORGE: ignored region delta with invalid coordinates")
		return _empty_delta()
	# JSON may decode numeric coordinate values using different numeric Variant
	# representations. Normalize before comparing to avoid discarding valid saves.
	if int(stored_region[0]) != region.x or int(stored_region[1]) != region.y:
		push_warning("EARTHFORGE: ignored region delta with mismatched coordinates")
		return _empty_delta()
	var payload = parsed.get("delta", parsed.get("changes", {}))
	if not payload is Dictionary:
		return _empty_delta()
	var result := _empty_delta()
	for category in ["terrain", "structures", "caves", "resources"]:
		var bucket = payload.get(category, {})
		if bucket is Dictionary:
			result[category] = bucket.duplicate(true)
	# v1 files had the same category shape; normalizing on next save upgrades them.
	return result

func save_region(region: Vector2i) -> bool:
	var directory := ROOT.path_join(world_id)
	if not _ensure_directory(directory):
		return false
	var ok := _write_json_atomic(_path(region), {"version": VERSION, "region": [region.x, region.y], "delta": get_delta(region)})
	if ok:
		_dirty.erase(_region_id(region))
	return ok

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

func save_world_state(slot_id: String, state: Dictionary) -> bool:
	if not _valid_slot_id(slot_id) or not _ensure_directory(_slot_path(slot_id)):
		return false
	var snapshot := state.duplicate(true)
	snapshot["schema_version"] = VERSION
	snapshot["saved_unix_time"] = int(Time.get_unix_time_from_system())
	return _write_json_atomic(_slot_path(slot_id).path_join("player_state.json"), {"version": VERSION, "state": snapshot})

func load_world_state(slot_id: String) -> Dictionary:
	if not _valid_slot_id(slot_id):
		return {}
	var parsed = _read_json_with_backup(_slot_path(slot_id).path_join("player_state.json"))
	if not parsed is Dictionary:
		return {}
	var version := int(parsed.get("version", -1))
	if version < 1 or version > VERSION:
		push_warning("EARTHFORGE: unsupported player-state version")
		return {}
	var state = parsed.get("state", {})
	if not state is Dictionary:
		return {}
	var migrated: Dictionary = state.duplicate(true)
	if version == 1:
		# v1 snapshots lacked explicit schema metadata; retain all known fields.
		migrated["schema_version"] = VERSION
		if not migrated.has("world_seed"):
			migrated["world_seed"] = 481516
	return migrated

func save_world_metadata(slot_id: String, metadata: Dictionary) -> bool:
	if not _valid_slot_id(slot_id) or not _ensure_directory(_slot_path(slot_id)):
		return false
	var record := metadata.duplicate(true)
	record["metadata_version"] = METADATA_VERSION
	record["slot_id"] = slot_id
	record["updated_unix_time"] = int(Time.get_unix_time_from_system())
	return _write_json_atomic(_slot_path(slot_id).path_join("world.json"), record)

func load_world_metadata(slot_id: String) -> Dictionary:
	if not _valid_slot_id(slot_id):
		return {}
	var parsed = _read_json_with_backup(_slot_path(slot_id).path_join("world.json"))
	if not parsed is Dictionary or int(parsed.get("metadata_version", -1)) != METADATA_VERSION:
		return {}
	return parsed.duplicate(true)

func create_save_slot(slot_id: String, metadata: Dictionary = {}) -> bool:
	if not _valid_slot_id(slot_id):
		return false
	var slots := _load_slot_index()
	if slots.has(slot_id):
		return false
	var entry := metadata.duplicate(true)
	entry["slot_id"] = slot_id
	entry["created_unix_time"] = int(Time.get_unix_time_from_system())
	# Persist slot metadata first, then update the index through the shared writer.
	# This preserves the currently selected slot instead of silently resetting it.
	if not save_world_metadata(slot_id, entry):
		return false
	slots[slot_id] = entry
	return _save_slot_index(slots)

func list_save_slots() -> Array[Dictionary]:
	var slots := _load_slot_index()
	var result: Array[Dictionary] = []
	for key in slots.keys():
		if slots[key] is Dictionary:
			var entry: Dictionary = slots[key].duplicate(true)
			entry["slot_id"] = String(key)
			var world_meta := load_world_metadata(String(key))
			for meta_key in world_meta.keys():
				entry[meta_key] = world_meta[meta_key]
			result.append(entry)
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("created_unix_time", 0)) < int(b.get("created_unix_time", 0)))
	return result

func _load_slot_index() -> Dictionary:
	var parsed = _read_json_with_backup(SLOT_INDEX)
	if not parsed is Dictionary or int(parsed.get("version", -1)) != METADATA_VERSION:
		return {}
	var slots = parsed.get("slots", {})
	if not slots is Dictionary:
		return {}
	var result: Dictionary = slots.duplicate(true)
	result["__active_slot"] = String(parsed.get("active_slot", "survival_01"))
	return result

func _save_slot_index(slots: Dictionary) -> bool:
	var records := slots.duplicate(true)
	var active := String(records.get("__active_slot", "survival_01"))
	records.erase("__active_slot")
	return _write_json_atomic(SLOT_INDEX, {"version": METADATA_VERSION, "active_slot": active, "slots": records})

func _valid_slot_id(slot_id: String) -> bool:
	if slot_id.is_empty() or slot_id.length() > 40:
		return false
	for i in range(slot_id.length()):
		var code := slot_id.unicode_at(i)
		if not ((code >= 48 and code <= 57) or (code >= 65 and code <= 90) or (code >= 97 and code <= 122) or code == 45 or code == 95):
			return false
	return true

func _slot_path(slot_id: String) -> String:
	return ROOT.path_join(slot_id)

func _ensure_directory(path: String) -> bool:
	var absolute := ProjectSettings.globalize_path(path)
	return DirAccess.dir_exists_absolute(absolute) or DirAccess.make_dir_recursive_absolute(absolute) == OK

func _write_json_atomic(path: String, payload: Dictionary) -> bool:
	var temporary := path + ".tmp"
	var backup := path + ".bak"
	var journal := path + ".journal"
	var absolute := ProjectSettings.globalize_path(path)
	var temporary_abs := ProjectSettings.globalize_path(temporary)
	var backup_abs := ProjectSettings.globalize_path(backup)
	var journal_abs := ProjectSettings.globalize_path(journal)
	# Write-ahead journal lets the next read finish a save interrupted mid-rename.
	var journal_file := FileAccess.open(journal, FileAccess.WRITE)
	if journal_file == null:
		return false
	journal_file.store_string(JSON.stringify({"version": 1, "payload": payload}))
	var journal_ok := journal_file.get_error() == OK
	journal_file.close()
	if not journal_ok:
		return false
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(payload))
	var write_ok := file.get_error() == OK
	file.close()
	if not write_ok:
		return false
	if FileAccess.file_exists(path):
		if FileAccess.file_exists(backup):
			DirAccess.remove_absolute(backup_abs)
		if DirAccess.rename_absolute(absolute, backup_abs) != OK:
			return false
	if DirAccess.rename_absolute(temporary_abs, absolute) != OK:
		if FileAccess.file_exists(backup):
			DirAccess.rename_absolute(backup_abs, absolute)
			return false
		return false
	if FileAccess.file_exists(backup):
		DirAccess.remove_absolute(backup_abs)
	DirAccess.remove_absolute(journal_abs)
	return true

func _recover_journal(path: String) -> void:
	var journal := path + ".journal"
	if not FileAccess.file_exists(journal):
		return
	var file := FileAccess.open(journal, FileAccess.READ)
	if file == null:
		return
	var parsed = JSON.parse_string(file.get_as_text())
	file.close()
	if not parsed is Dictionary:
		return
	var journal_payload = parsed.get("payload", null)
	if not journal_payload is Dictionary:
		return
	var temporary := path + ".tmp"
	var temp_file := FileAccess.open(temporary, FileAccess.WRITE)
	if temp_file == null:
		return
	temp_file.store_string(JSON.stringify(journal_payload))
	var ok := temp_file.get_error() == OK
	temp_file.close()
	if not ok:
		return
	var target_abs := ProjectSettings.globalize_path(path)
	var temp_abs := ProjectSettings.globalize_path(temporary)
	var backup_abs := ProjectSettings.globalize_path(path + ".bak")
	if FileAccess.file_exists(path):
		if FileAccess.file_exists(path + ".bak"):
			DirAccess.remove_absolute(backup_abs)
		DirAccess.rename_absolute(target_abs, backup_abs)
	if DirAccess.rename_absolute(temp_abs, target_abs) == OK:
		if FileAccess.file_exists(path + ".bak"):
			DirAccess.remove_absolute(backup_abs)
		DirAccess.remove_absolute(ProjectSettings.globalize_path(journal))

func _read_json_with_backup(path: String) -> Variant:
	_recover_journal(path)
	for candidate in [path, path + ".bak"]:
		if not FileAccess.file_exists(candidate):
			continue
		var file := FileAccess.open(candidate, FileAccess.READ)
		if file == null:
			continue
		var parsed = JSON.parse_string(file.get_as_text())
		file.close()
		if parsed is Dictionary:
			return parsed
	return null

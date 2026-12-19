extends Node
class_name EarthforgeRegionPersistence
## Stores compact region deltas, not generated base terrain.
## Save files are versioned so world schemas can evolve safely.

const FORMAT_VERSION := 1
const ROOT := "user://earthforge/worlds"
var world_id := "survival_01"

func save_region(coord: Vector2i, changes: Dictionary) -> bool:
	var dir := ROOT.path_join(world_id)
	var absolute := ProjectSettings.globalize_path(dir)
	if not DirAccess.dir_exists_absolute(absolute):
		var err := DirAccess.make_dir_recursive_absolute(absolute)
		if err != OK:
			push_error("EARTHFORGE: cannot create save directory: %s" % err)
			return false
	var path := dir.path_join("region_%d_%d.json" % [coord.x, coord.y])
	var payload := {"version": FORMAT_VERSION, "coord": [coord.x, coord.y], "changes": changes}
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("EARTHFORGE: cannot write region: %s" % path)
		return false
	file.store_string(JSON.stringify(payload))
	return file.get_error() == OK

func load_region(coord: Vector2i) -> Dictionary:
	var path := ROOT.path_join(world_id).path_join("region_%d_%d.json" % [coord.x, coord.y])
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var parsed = JSON.parse_string(file.get_as_text())
	if not parsed is Dictionary:
		return {}
	if int(parsed.get("version", -1)) != FORMAT_VERSION:
		push_warning("EARTHFORGE: unsupported region save version")
		return {}
	if parsed.get("coord", []) != [coord.x, coord.y]:
		return {}
	var changes = parsed.get("changes", {})
	return changes if changes is Dictionary else {}

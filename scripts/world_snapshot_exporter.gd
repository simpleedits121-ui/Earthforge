extends RefCounted
class_name EarthforgeWorldSnapshotExporter
## Exports currently loaded MeshInstance3D geometry to a Blender-readable glTF binary.
## Runtime-generated world regions are captured as a static snapshot; gameplay is not exported.

static func export_loaded_world(source_root: Node3D) -> String:
	if not is_instance_valid(source_root):
		return ""
	var snapshot := Node3D.new()
	snapshot.name = "EARTHFORGE_World_Snapshot"
	var inverse_root := source_root.global_transform.affine_inverse()
	var mesh_nodes := source_root.find_children("*", "MeshInstance3D", true, false)
	for item in mesh_nodes:
		var source := item as MeshInstance3D
		if source == null or source.mesh == null or not source.is_visible_in_tree():
			continue
		var copy := MeshInstance3D.new()
		copy.name = String(source.name).validate_node_name()
		copy.mesh = source.mesh
		copy.material_override = source.material_override
		copy.transform = inverse_root * source.global_transform
		copy.cast_shadow = source.cast_shadow
		copy.visibility_range_begin = source.visibility_range_begin
		copy.visibility_range_end = source.visibility_range_end
		for surface_index in range(source.mesh.get_surface_count()):
			var surface_material := source.get_surface_override_material(surface_index)
			if surface_material != null:
				copy.set_surface_override_material(surface_index, surface_material)
		snapshot.add_child(copy)
	if snapshot.get_child_count() == 0:
		snapshot.free()
		push_warning("EARTHFORGE: no visible mesh instances were available for export.")
		return ""
	var export_directory := "user://earthforge_exports"
	var absolute_directory := ProjectSettings.globalize_path(export_directory)
	var directory_error := DirAccess.make_dir_recursive_absolute(absolute_directory)
	if directory_error != OK:
		snapshot.free()
		push_error("EARTHFORGE: could not create export directory (%s)." % error_string(directory_error))
		return ""
	var gltf := GLTFDocument.new()
	var state := GLTFState.new()
	var append_error := gltf.append_from_scene(snapshot, state)
	snapshot.free()
	if append_error != OK:
		push_error("EARTHFORGE: glTF scene conversion failed (%s)." % error_string(append_error))
		return ""
	var output_path := export_directory.path_join("earthforge_world.glb")
	var write_error := gltf.write_to_filesystem(state, output_path)
	if write_error != OK:
		push_error("EARTHFORGE: glTF file write failed (%s)." % error_string(write_error))
		return ""
	return output_path

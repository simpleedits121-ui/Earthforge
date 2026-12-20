extends MeshInstance3D
class_name EarthforgeCaveChunk
## Cave extraction runs on a worker; RenderingServer and physics resources stay on main thread.

var collision_body: StaticBody3D
var _worker: Thread
var _worker_running := false
var _request_version := 0
var _completed_version := -1
var _pending_data: Dictionary = {}

const SAMPLE_STEP := 4.0
const ISO := 0.0

func _process(_delta: float) -> void:
	if not _worker_running or _worker == null or _worker.is_alive():
		return
	var data: Dictionary = _worker.wait_to_finish()
	_worker = null
	_worker_running = false
	if _completed_version == _request_version:
		_apply_mesh_data(data)
	if not _pending_data.is_empty():
		var next_field: EarthforgeDensityField = _pending_data.get("field")
		var next_version := int(_pending_data.get("version", _request_version))
		_pending_data.clear()
		_start_worker(next_field, next_version)

func request_rebuild(field: EarthforgeDensityField) -> void:
	# Snapshot the editable density field so the worker never races with a later dig operation.
	var snapshot := EarthforgeDensityField.new()
	snapshot.configure(field.world_seed, field.origin, field.dimensions)
	snapshot.import_deltas(field.export_deltas())
	_request_version += 1
	if _worker_running and _worker != null:
		# A running job cannot be safely interrupted. Its result is discarded, then the newest
		# snapshot is queued for a subsequent request by the caller.
		_pending_data = {"field": snapshot, "version": _request_version}
		return
	_start_worker(snapshot, _request_version)

func _start_worker(field: EarthforgeDensityField, version: int) -> void:
	_completed_version = version
	_worker = Thread.new()
	var err := _worker.start(Callable(EarthforgeCaveChunk, "generate_mesh_bundle").bind(field))
	if err == OK:
		_worker_running = true
	else:
		_worker = null
		push_warning("EARTHFORGE: cave extraction worker failed to start: %s" % error_string(err))
		_apply_mesh_data(generate_mesh_bundle(field))

func rebuild(field: EarthforgeDensityField) -> void:
	# Compatibility entry point; new gameplay code should call request_rebuild().
	request_rebuild(field)

func _apply_mesh_data(data: Dictionary) -> void:
	if data.is_empty():
		return
	var vertices: PackedVector3Array = data.get("vertices", PackedVector3Array())
	var normals: PackedVector3Array = data.get("normals", PackedVector3Array())
	var collision_vertices: PackedVector3Array = data.get("collision_vertices", vertices)
	if vertices.is_empty():
		mesh = null
		if is_instance_valid(collision_body):
			collision_body.queue_free()
			collision_body = null
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh = result
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.24, 0.22, 0.19)
	material.roughness = 1.0
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material_override = material
	if is_instance_valid(collision_body):
		collision_body.queue_free()
	collision_body = null
	if collision_vertices.size() >= 3:
		var collision_mesh := ArrayMesh.new()
		var collision_arrays := []
		collision_arrays.resize(Mesh.ARRAY_MAX)
		collision_arrays[Mesh.ARRAY_VERTEX] = collision_vertices
		var collision_indices := PackedInt32Array()
		for i in range(0, collision_vertices.size(), 3):
			collision_indices.append_array(PackedInt32Array([i, i + 1, i + 2]))
		collision_arrays[Mesh.ARRAY_INDEX] = collision_indices
		collision_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, collision_arrays)
		var collision := CollisionShape3D.new()
		collision.shape = collision_mesh.create_trimesh_shape()
		collision_body = StaticBody3D.new()
		collision_body.add_child(collision)
		add_child(collision_body)

static func generate_mesh_bundle(field: EarthforgeDensityField) -> Dictionary:
	# Keep the visual surface detailed while using a coarser, cheaper physics hull.
	var visual := generate_mesh_data(field, SAMPLE_STEP)
	var collision_data := generate_mesh_data(field, SAMPLE_STEP * 2.0)
	return {
		"vertices": visual.get("vertices", PackedVector3Array()),
		"normals": visual.get("normals", PackedVector3Array()),
		"collision_vertices": collision_data.get("vertices", PackedVector3Array())
	}

static func generate_mesh_data(field: EarthforgeDensityField, sample_step: float = SAMPLE_STEP) -> Dictionary:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var nx := int(ceil(float(field.dimensions.x) * EarthforgeDensityField.CELL_SIZE / sample_step))
	var ny := int(ceil(float(field.dimensions.y) * EarthforgeDensityField.CELL_SIZE / sample_step))
	var nz := int(ceil(float(field.dimensions.z) * EarthforgeDensityField.CELL_SIZE / sample_step))
	var sx := nx + 1
	var sy := ny + 1
	var samples := PackedFloat32Array()
	samples.resize(sx * sy * (nz + 1))
	for z in range(nz + 1):
		for y in range(ny + 1):
			for x in range(nx + 1):
				samples[(z * sy + y) * sx + x] = field.sample_local(Vector3(x, y, z) * sample_step)
	var offsets := [
		Vector3i(0, 0, 0), Vector3i(1, 0, 0), Vector3i(1, 1, 0), Vector3i(0, 1, 0),
		Vector3i(0, 0, 1), Vector3i(1, 0, 1), Vector3i(1, 1, 1), Vector3i(0, 1, 1)
	]
	var tetrahedra := [[0, 5, 1, 6], [0, 1, 2, 6], [0, 2, 3, 6], [0, 3, 7, 6], [0, 7, 4, 6], [0, 4, 5, 6]]
	var edges := [[0, 1], [0, 2], [0, 3], [1, 2], [1, 3], [2, 3]]
	for z in range(nz):
		for y in range(ny):
			for x in range(nx):
				var points: Array[Vector3] = []
				var values: Array[float] = []
				for offset in offsets:
					var gx: int = x + offset.x
					var gy: int = y + offset.y
					var gz: int = z + offset.z
					points.append(Vector3(gx, gy, gz) * sample_step)
					values.append(samples[(gz * sy + gy) * sx + gx])
				for tetra in tetrahedra:
					var hits: Array[Vector3] = []
					for edge in edges:
						var ia: int = tetra[edge[0]]
						var ib: int = tetra[edge[1]]
						var va: float = values[ia]
						var vb: float = values[ib]
						if (va < ISO and vb >= ISO) or (vb < ISO and va >= ISO):
							var denom := vb - va
							var t := 0.5 if absf(denom) < 0.00001 else clampf((ISO - va) / denom, 0.0, 1.0)
							hits.append(points[ia].lerp(points[ib], t))
					if hits.size() == 3:
						_append_triangle_data(vertices, normals, hits[0], hits[1], hits[2])
					elif hits.size() == 4:
						_append_triangle_data(vertices, normals, hits[0], hits[1], hits[2])
						_append_triangle_data(vertices, normals, hits[0], hits[2], hits[3])
	return {"vertices": vertices, "normals": normals}

static func _append_triangle_data(vertices: PackedVector3Array, normals: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3) -> void:
	var normal := (b - a).cross(c - a).normalized()
	if normal.length_squared() < 0.0001:
		return
	vertices.append(a)
	vertices.append(b)
	vertices.append(c)
	normals.append(normal)
	normals.append(normal)
	normals.append(normal)

func _exit_tree() -> void:
	if _worker_running and _worker != null:
		_worker.wait_to_finish()
		_worker = null
		_worker_running = false

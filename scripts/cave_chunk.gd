extends MeshInstance3D
class_name EarthforgeCaveChunk
## Cave extraction runs on a worker; RenderingServer and physics resources stay on main thread.
## Geometry is extracted strictly inside the underground density field, wound so front
## faces and normals point toward air, with a coarser physics hull for mobile budgets.

var collision_body: StaticBody3D
var _worker: Thread
var _worker_running := false
var _request_version := 0
var _completed_version := -1
var _pending_data: Dictionary = {}

const SAMPLE_STEP := 4.0
const COLLISION_STEP := Vector3(8.0, 4.0, 8.0)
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

func _clear_collision_body() -> void:
	if not is_instance_valid(collision_body):
		collision_body = null
		return
	if collision_body.get_parent() == self:
		remove_child(collision_body)
	collision_body.queue_free()
	collision_body = null

func _apply_mesh_data(data: Dictionary) -> void:
	if data.is_empty():
		return
	var vertices: PackedVector3Array = data.get("vertices", PackedVector3Array())
	var normals: PackedVector3Array = data.get("normals", PackedVector3Array())
	var collision_vertices: PackedVector3Array = data.get("collision_vertices", vertices)
	if vertices.is_empty() or vertices.size() % 3 != 0 or normals.size() != vertices.size():
		mesh = null
		_clear_collision_body()
		return
	for i in range(vertices.size()):
		if not vertices[i].is_finite() or not normals[i].is_finite():
			mesh = null
			_clear_collision_body()
			return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh = result
	material_override = EarthforgeGraphicsAssets.cave_material()
	# Detach any previous collision immediately so physics never tests stale cave hulls.
	_clear_collision_body()
	var valid_collision := collision_vertices.size() >= 3 and collision_vertices.size() % 3 == 0
	if valid_collision:
		for vertex in collision_vertices:
			if not vertex.is_finite():
				valid_collision = false
				break
	if valid_collision:
		var faces := PackedVector3Array()
		faces.resize(collision_vertices.size())
		for i in range(0, collision_vertices.size(), 3):
			var a := collision_vertices[i]
			var b := collision_vertices[i + 1]
			var c := collision_vertices[i + 2]
			var n := (c - a).cross(b - a)
			if n.length_squared() < 1e-10:
				continue
			faces.append(a)
			faces.append(b)
			faces.append(c)
		if faces.size() >= 3:
			var shape := ConcavePolygonShape3D.new()
			shape.backface_collision = true
			shape.set_faces(faces)
			var collision := CollisionShape3D.new()
			collision.name = "CaveShape"
			collision.shape = shape
			collision_body = StaticBody3D.new()
			collision_body.name = "CaveCollision"
			collision_body.add_child(collision)
			add_child(collision_body)

static func generate_mesh_bundle(field: EarthforgeDensityField) -> Dictionary:
	# Keep the visual surface detailed while using a cheaper physics hull that
	# still samples depth finely enough to preserve tunnel floors and ceilings.
	var visual := generate_mesh_data(field, SAMPLE_STEP)
	var collision_data := generate_mesh_with_step(field, COLLISION_STEP)
	return {
		"vertices": visual.get("vertices", PackedVector3Array()),
		"normals": visual.get("normals", PackedVector3Array()),
		"collision_vertices": collision_data.get("vertices", PackedVector3Array())
	}

static func generate_mesh_data(field: EarthforgeDensityField, sample_step: float = SAMPLE_STEP) -> Dictionary:
	return generate_mesh_with_step(field, Vector3.ONE * maxf(0.25, sample_step))

static func generate_mesh_with_step(field: EarthforgeDensityField, step: Vector3) -> Dictionary:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var step_x := maxf(0.25, step.x)
	var step_y := maxf(0.25, step.y)
	var step_z := maxf(0.25, step.z)
	var field_size := Vector3(field.dimensions) * EarthforgeDensityField.CELL_SIZE
	var nx := int(ceil(field_size.x / step_x))
	var ny := int(ceil(field_size.y / step_y))
	var nz := int(ceil(field_size.z / step_z))
	var sx := nx + 1
	var sy := ny + 1
	var samples := PackedFloat32Array()
	samples.resize(sx * sy * (nz + 1))
	for z in range(nz + 1):
		for y in range(ny + 1):
			for x in range(nx + 1):
				samples[(z * sy + y) * sx + x] = field.sample_local(Vector3(float(x) * step_x, float(y) * step_y, float(z) * step_z))
	var offsets := [
		Vector3i(0, 0, 0), Vector3i(1, 0, 0), Vector3i(1, 1, 0), Vector3i(0, 1, 0),
		Vector3i(0, 0, 1), Vector3i(1, 0, 1), Vector3i(1, 1, 1), Vector3i(0, 1, 1)
	]
	var tetrahedra := [[0, 5, 1, 6], [0, 1, 2, 6], [0, 2, 3, 6], [0, 3, 7, 6], [0, 7, 4, 6], [0, 4, 5, 6]]
	var edges := [[0, 1], [0, 2], [0, 3], [1, 2], [1, 3], [2, 3]]
	for z in range(nz):
		for y in range(ny):
			for x in range(nx):
				# Read the eight corners of this cell from the sample grid.
				var corner_values := [
					samples[(z * sy + y) * sx + x],
					samples[(z * sy + y) * sx + x + 1],
					samples[(z * sy + y + 1) * sx + x + 1],
					samples[(z * sy + y + 1) * sx + x],
					samples[((z + 1) * sy + y) * sx + x],
					samples[((z + 1) * sy + y) * sx + x + 1],
					samples[((z + 1) * sy + y + 1) * sx + x + 1],
					samples[((z + 1) * sy + y + 1) * sx + x]
				]
				var base := Vector3(float(x) * step_x, float(y) * step_y, float(z) * step_z)
				var all_solid := true
				var all_air := true
				for value in corner_values:
					if float(value) >= ISO:
						all_solid = false
					else:
						all_air = false
				if all_solid or all_air:
					continue
				var points: Array[Vector3] = []
				for offset in offsets:
					points.append(base + Vector3(float(offset.x) * step_x, float(offset.y) * step_y, float(offset.z) * step_z))
				for tetra in tetrahedra:
					var hits: Array[Vector3] = []
					for edge in edges:
						var ia: int = tetra[edge[0]]
						var ib: int = tetra[edge[1]]
						var va: float = corner_values[ia]
						var vb: float = corner_values[ib]
						if (va < ISO and vb >= ISO) or (vb < ISO and va >= ISO):
							var denom := vb - va
							var t := 0.5 if absf(denom) < 0.00001 else clampf((ISO - va) / denom, 0.0, 1.0)
							hits.append(points[ia].lerp(points[ib], t))
					if hits.size() == 3:
						_emit_oriented_triangle(field, vertices, normals, hits[0], hits[1], hits[2])
					elif hits.size() == 4:
						var ordered := _sort_quad_vertices(hits)
						_emit_oriented_triangle(field, vertices, normals, ordered[0], ordered[1], ordered[2])
						_emit_oriented_triangle(field, vertices, normals, ordered[0], ordered[2], ordered[3])
	return {"vertices": vertices, "normals": normals}

static func _plane_angle(point: Vector3, center: Vector3, axis_u: Vector3, axis_v: Vector3) -> float:
	var offset := point - center
	return atan2(offset.dot(axis_v), offset.dot(axis_u))

static func _sort_quad_vertices(hits: Array[Vector3]) -> Array[Vector3]:
	# Order the four edge crossings of a marching-tetrahedra quad around their
	# centroid so the two output triangles cannot bow-tie.
	var centroid := (hits[0] + hits[1] + hits[2] + hits[3]) * 0.25
	var axis_u := hits[1] - hits[0]
	if axis_u.length_squared() < 1e-8:
		axis_u = hits[2] - hits[0]
	var plane_normal := axis_u.cross(hits[2] - hits[0])
	if plane_normal.length_squared() < 1e-8:
		plane_normal = axis_u.cross(hits[3] - hits[0])
	if plane_normal.length_squared() < 1e-8:
		return hits
	axis_u = axis_u.normalized()
	var axis_v := plane_normal.normalized().cross(axis_u)
	var ordered: Array[Vector3] = [hits[0], hits[1], hits[2], hits[3]]
	ordered.sort_custom(func(a: Vector3, b: Vector3) -> bool:
		return _plane_angle(a, centroid, axis_u, axis_v) < _plane_angle(b, centroid, axis_u, axis_v)
	)
	return ordered

static func _emit_oriented_triangle(field: EarthforgeDensityField, vertices: PackedVector3Array, normals: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3) -> void:
	# Godot front faces use (c - a) x (b - a) as their geometric normal.
	var normal := (c - a).cross(b - a)
	if normal.length_squared() < 1e-10:
		return
	if not a.is_finite() or not b.is_finite() or not c.is_finite():
		return
	normal = normal.normalized()
	var centroid := (a + b + c) / 3.0
	# Density is positive in air; make the front face and its vertex normal point
	# toward the air side of the cave wall.
	var probe := 0.35
	var front_density := field.sample_local(centroid + normal * probe)
	var back_density := field.sample_local(centroid - normal * probe)
	var flip := back_density > front_density
	if absf(front_density - back_density) <= 0.0001:
		# Inside a broad carved plateau both probes tie; fall back to the local
		# density gradient, which always points toward the air side.
		var eps := 0.75
		var gradient := Vector3(
			field.sample_local(centroid + Vector3(eps, 0.0, 0.0)) - field.sample_local(centroid - Vector3(eps, 0.0, 0.0)),
			field.sample_local(centroid + Vector3(0.0, eps, 0.0)) - field.sample_local(centroid - Vector3(0.0, eps, 0.0)),
			field.sample_local(centroid + Vector3(0.0, 0.0, eps)) - field.sample_local(centroid - Vector3(0.0, 0.0, eps))
		)
		if gradient.length_squared() > 1e-10:
			flip = gradient.dot(normal) < 0.0
	if flip:
		var swapped := b
		b = c
		c = swapped
		normal = -normal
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

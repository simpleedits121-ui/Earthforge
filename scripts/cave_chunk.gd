extends MeshInstance3D
class_name EarthforgeCaveChunk

var collision_body: StaticBody3D
## Extracts a coarse underground isosurface from a signed-density field using marching tetrahedra.
## Mesh resources are created only on the main thread.

const SAMPLE_STEP := 4.0
const ISO := 0.0

func rebuild(field: EarthforgeDensityField) -> void:
	if is_instance_valid(collision_body):
		collision_body.queue_free()
		collision_body = null
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var nx := int(ceil(float(field.dimensions.x) * EarthforgeDensityField.CELL_SIZE / SAMPLE_STEP))
	var ny := int(ceil(float(field.dimensions.y) * EarthforgeDensityField.CELL_SIZE / SAMPLE_STEP))
	var nz := int(ceil(float(field.dimensions.z) * EarthforgeDensityField.CELL_SIZE / SAMPLE_STEP))
	var cube_offsets := [
		Vector3i(0, 0, 0), Vector3i(1, 0, 0), Vector3i(1, 1, 0), Vector3i(0, 1, 0),
		Vector3i(0, 0, 1), Vector3i(1, 0, 1), Vector3i(1, 1, 1), Vector3i(0, 1, 1)
	]
	var tetrahedra := [
		[0, 5, 1, 6], [0, 1, 2, 6], [0, 2, 3, 6],
		[0, 3, 7, 6], [0, 7, 4, 6], [0, 4, 5, 6]
	]
	var tetra_edges := [[0, 1], [0, 2], [0, 3], [1, 2], [1, 3], [2, 3]]
	for z in range(nz):
		for y in range(ny):
			for x in range(nx):
				var points: Array[Vector3] = []
				var values: Array[float] = []
				for offset in cube_offsets:
					var p := Vector3(float(x + offset.x), float(y + offset.y), float(z + offset.z)) * SAMPLE_STEP
					points.append(p)
					values.append(field.sample_local(p))
				for tetra in tetrahedra:
					var hits: Array[Vector3] = []
					for edge in tetra_edges:
						var ia: int = tetra[edge[0]]
						var ib: int = tetra[edge[1]]
						var va := values[ia]
						var vb := values[ib]
						if (va < ISO and vb >= ISO) or (vb < ISO and va >= ISO):
							var denom := vb - va
							var t := 0.5 if absf(denom) < 0.00001 else clampf((ISO - va) / denom, 0.0, 1.0)
							hits.append(points[ia].lerp(points[ib], t))
					if hits.size() == 3:
						_append_triangle(vertices, normals, hits[0], hits[1], hits[2])
					elif hits.size() == 4:
						_append_triangle(vertices, normals, hits[0], hits[1], hits[2])
						_append_triangle(vertices, normals, hits[0], hits[2], hits[3])
	if vertices.is_empty():
		mesh = null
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
	collision_body = StaticBody3D.new()
	var collision := CollisionShape3D.new()
	collision.shape = result.create_trimesh_shape()
	collision_body.add_child(collision)
	add_child(collision_body)

func _append_triangle(vertices: PackedVector3Array, normals: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3) -> void:
	var normal := (b - a).cross(c - a).normalized()
	if normal.length_squared() < 0.0001:
		return
	vertices.append(a)
	vertices.append(b)
	vertices.append(c)
	normals.append(normal)
	normals.append(normal)
	normals.append(normal)

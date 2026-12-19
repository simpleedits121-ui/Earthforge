extends Node3D
class_name EarthforgeTerrainRegion
## Deterministic, independently generated terrain tile. Repeated props use MultiMesh.

const GRID := 24
const TREE_COUNT := 18
const ROCK_COUNT := 8
var region_size := 64.0
var world_seed := 481516
var coord := Vector2i.ZERO

func build(size: float, seed_value: int, region_coord: Vector2i) -> void:
	region_size = size
	world_seed = seed_value
	coord = region_coord
	position = Vector3(coord.x * region_size, 0.0, coord.y * region_size)
	_build_surface()
	_build_water()
	_build_props()

func _hash_noise(x: float, z: float, salt: float) -> float:
	var v := sin((x + float(world_seed % 997)) * 0.071 + salt) * cos((z - float(world_seed % 613)) * 0.063 - salt * 0.7)
	var r := sin((x + z) * 0.019 + salt * 2.1)
	return v * 0.68 + r * 0.32

func height_at(x: float, z: float) -> float:
	var broad := sin(x * 0.021 + float(world_seed % 31)) * 4.2 + cos(z * 0.026) * 3.6
	var ridge := sin((x + z * 0.52) * 0.043) * cos(z * 0.033) * 5.8
	var detail := _hash_noise(x, z, 1.7) * 1.05
	var valley := exp(-pow((x + 22.0 + sin(z * 0.018) * 2.8) / 13.0, 2.0)) * 2.2
	return broad + ridge + detail - valley

func _build_surface() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var step := region_size / float(GRID)
	for z in range(GRID + 1):
		for x in range(GRID + 1):
			var wx := float(coord.x) * region_size + float(x) * step
			var wz := float(coord.y) * region_size + float(z) * step
			var p := Vector3(float(x) * step, height_at(wx, wz), float(z) * step)
			var px := Vector3(p.x + 0.2, height_at(wx + 0.2, wz), p.z)
			var pz := Vector3(p.x, height_at(wx, wz + 0.2), p.z + 0.2)
			st.set_normal((pz - p).cross(px - p).normalized())
			var color := Color(0.19, 0.30, 0.16)
			if p.y > 8.0:
				color = Color(0.39, 0.39, 0.34)
			elif p.y > 4.0:
				color = Color(0.28, 0.35, 0.20)
			st.set_color(color)
			st.set_uv(Vector2(float(x) / GRID * 8.0, float(z) / GRID * 8.0))
			st.add_vertex(p)
	for z in range(GRID):
		for x in range(GRID):
			var a := z * (GRID + 1) + x
			var b := a + 1
			var c := a + GRID + 1
			var d := c + 1
			st.add_index(a); st.add_index(c); st.add_index(b)
			st.add_index(b); st.add_index(c); st.add_index(d)
	st.generate_normals()
	var mesh := st.commit()
	var surface := MeshInstance3D.new()
	surface.mesh = mesh
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 1.0
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	surface.material_override = material
	add_child(surface)
	var body := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	collision.shape = mesh.create_trimesh_shape()
	body.add_child(collision)
	add_child(body)

func _build_water() -> void:
	# A continuous river corridor follows the low valley through streamed tiles.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var has_water := false
	for i in range(GRID + 1):
		var local_z := float(i) * region_size / float(GRID)
		var world_z := float(coord.y) * region_size + local_z
		var center_x := -22.0 + sin(world_z * 0.018) * 2.8
		var left_world := center_x - 5.5
		var right_world := center_x + 5.5
		var tile_left := float(coord.x) * region_size
		var tile_right := tile_left + region_size
		if right_world < tile_left or left_world > tile_right:
			continue
		var lx := clampf(left_world - tile_left, 0.0, region_size)
		var rx := clampf(right_world - tile_left, 0.0, region_size)
		var left := Vector3(lx, height_at(left_world, world_z) + 0.28, local_z)
		var right := Vector3(rx, height_at(right_world, world_z) + 0.28, local_z)
		st.set_uv(Vector2(0.0, float(i) / GRID)); st.add_vertex(left)
		st.set_uv(Vector2(1.0, float(i) / GRID)); st.add_vertex(right)
		has_water = true
		if i > 0:
			var a := (i - 1) * 2
			st.add_index(a); st.add_index(a + 2); st.add_index(a + 1)
			st.add_index(a + 1); st.add_index(a + 2); st.add_index(a + 3)
	if not has_water:
		return
	var water := MeshInstance3D.new()
	water.mesh = st.commit()
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.10, 0.34, 0.43, 0.88)
	material.roughness = 0.22
	material.metallic = 0.12
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	water.material_override = material
	add_child(water)

func _build_props() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(coord.x, coord.y, world_seed))
	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.12
	trunk_mesh.bottom_radius = 0.20
	trunk_mesh.height = 3.2
	var crown_mesh := SphereMesh.new()
	crown_mesh.radius = 1.35
	crown_mesh.height = 2.5
	var trunk_mat := _material(Color(0.20, 0.12, 0.075))
	var leaf_mat := _material(Color(0.14, 0.29, 0.15))
	var tree_root := MultiMeshInstance3D.new()
	var tree_mm := MultiMesh.new()
	tree_mm.transform_format = MultiMesh.TRANSFORM_3D
	tree_mm.mesh = crown_mesh
	tree_mm.instance_count = TREE_COUNT
	for i in range(TREE_COUNT):
		var x := rng.randf_range(3.0, region_size - 3.0)
		var z := rng.randf_range(3.0, region_size - 3.0)
		var wx := float(coord.x) * region_size + x
		var wz := float(coord.y) * region_size + z
		var y := height_at(wx, wz)
		var s := rng.randf_range(0.75, 1.3)
		tree_mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(s, s * 1.2, s)), Vector3(x, y + 3.1, z)))
	tree_root.multimesh = tree_mm
	tree_root.material_override = leaf_mat
	add_child(tree_root)
	var trunks := MultiMeshInstance3D.new()
	var trunk_mm := MultiMesh.new()
	trunk_mm.transform_format = MultiMesh.TRANSFORM_3D
	trunk_mm.mesh = trunk_mesh
	trunk_mm.instance_count = TREE_COUNT
	rng.seed = hash(Vector3i(coord.x, coord.y, world_seed))
	for i in range(TREE_COUNT):
		var x := rng.randf_range(3.0, region_size - 3.0)
		var z := rng.randf_range(3.0, region_size - 3.0)
		var s := rng.randf_range(0.75, 1.3)
		var y := height_at(float(coord.x) * region_size + x, float(coord.y) * region_size + z)
		trunk_mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(s, s, s)), Vector3(x, y + 1.6, z)))
	trunks.multimesh = trunk_mm
	trunks.material_override = trunk_mat
	add_child(trunks)
	var rock_mesh := SphereMesh.new()
	rock_mesh.radius = 0.7
	rock_mesh.height = 0.9
	var rocks := MultiMeshInstance3D.new()
	var rock_mm := MultiMesh.new()
	rock_mm.transform_format = MultiMesh.TRANSFORM_3D
	rock_mm.mesh = rock_mesh
	rock_mm.instance_count = ROCK_COUNT
	rng.seed = hash(Vector3i(coord.x, coord.y, world_seed + 31))
	for i in range(ROCK_COUNT):
		var x := rng.randf_range(2.0, region_size - 2.0)
		var z := rng.randf_range(2.0, region_size - 2.0)
		var y := height_at(float(coord.x) * region_size + x, float(coord.y) * region_size + z)
		var scale := rng.randf_range(0.6, 1.4)
		rock_mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(scale * 1.3, scale * 0.75, scale)), Vector3(x, y + 0.25, z)))
	rocks.multimesh = rock_mm
	rocks.material_override = _material(Color(0.34, 0.35, 0.32))
	add_child(rocks)

func _material(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.94
	return m

extends Node3D

const WORLD_SIZE := 256
const WORLD_SEED := 20261226
const CHUNK_SIZE := 16
const LOAD_RADIUS := 1
const TERRAIN_HEIGHT := 2.0

var ground_material: StandardMaterial3D

func _ready() -> void:
	ground_material = StandardMaterial3D.new()
	ground_material.vertex_color_use_as_albedo = true
	ground_material.roughness = 1.0

	var chunks := Node3D.new()
	chunks.name = "Chunks"
	add_child(chunks)

	for chunk_z in range(-LOAD_RADIUS, LOAD_RADIUS + 1):
		for chunk_x in range(-LOAD_RADIUS, LOAD_RADIUS + 1):
			_create_chunk(chunks, chunk_x, chunk_z)


func _create_chunk(parent: Node3D, chunk_x: int, chunk_z: int) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)

	var origin_x := chunk_x * CHUNK_SIZE
	var origin_z := chunk_z * CHUNK_SIZE

	for z in range(CHUNK_SIZE):
		for x in range(CHUNK_SIZE):
			var world_x := origin_x + x
			var world_z := origin_z + z
			var hash_value := absi(world_x * 17 + world_z * 31 + WORLD_SEED) % 9
			var tint := 0.94 + float(hash_value) * 0.01
			var grass := Color(0.27 * tint, 0.56 * tint, 0.23 * tint)

			var a := Vector3(x, TERRAIN_HEIGHT, z)
			var b := Vector3(x, TERRAIN_HEIGHT, z + 1)
			var c := Vector3(x + 1, TERRAIN_HEIGHT, z + 1)
			var d := Vector3(x + 1, TERRAIN_HEIGHT, z)
			_add_quad(surface, a, b, c, d, Vector3.UP, grass)

			if chunk_x == -LOAD_RADIUS and x == 0:
				_add_quad(surface,
					Vector3(x, 0, z + 1), Vector3(x, TERRAIN_HEIGHT, z + 1),
					Vector3(x, TERRAIN_HEIGHT, z), Vector3(x, 0, z),
					Vector3.LEFT, Color(0.39, 0.25, 0.14))
			if chunk_x == LOAD_RADIUS and x == CHUNK_SIZE - 1:
				_add_quad(surface,
					Vector3(x + 1, 0, z), Vector3(x + 1, TERRAIN_HEIGHT, z),
					Vector3(x + 1, TERRAIN_HEIGHT, z + 1), Vector3(x + 1, 0, z + 1),
					Vector3.RIGHT, Color(0.39, 0.25, 0.14))
			if chunk_z == -LOAD_RADIUS and z == 0:
				_add_quad(surface,
					Vector3(x + 1, 0, z), Vector3(x, 0, z),
					Vector3(x, TERRAIN_HEIGHT, z), Vector3(x + 1, TERRAIN_HEIGHT, z),
					Vector3.FORWARD, Color(0.39, 0.25, 0.14))
			if chunk_z == LOAD_RADIUS and z == CHUNK_SIZE - 1:
				_add_quad(surface,
					Vector3(x, 0, z + 1), Vector3(x + 1, 0, z + 1),
					Vector3(x + 1, TERRAIN_HEIGHT, z + 1), Vector3(x, TERRAIN_HEIGHT, z + 1),
					Vector3.BACK, Color(0.39, 0.25, 0.14))

	var chunk_mesh := surface.commit()
	chunk_mesh.surface_set_material(0, ground_material)

	var ground := StaticBody3D.new()
	ground.name = "Ground"
	ground.position = Vector3(origin_x, 0, origin_z)
	parent.add_child(ground)

	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = "TerrainMesh"
	mesh_instance.mesh = chunk_mesh
	ground.add_child(mesh_instance)

	var collision := CollisionShape3D.new()
	collision.name = "CollisionShape3D"
	collision.shape = chunk_mesh.create_trimesh_shape()
	ground.add_child(collision)


func _add_quad(
	surface: SurfaceTool,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	d: Vector3,
	normal: Vector3,
	color: Color
) -> void:
	_add_triangle(surface, a, b, c, normal, color)
	_add_triangle(surface, a, c, d, normal, color)


func _add_triangle(
	surface: SurfaceTool,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	normal: Vector3,
	color: Color
) -> void:
	surface.set_normal(normal)
	surface.set_color(color)
	surface.add_vertex(a)
	surface.add_vertex(b)
	surface.add_vertex(c)

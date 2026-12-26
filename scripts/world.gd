extends Node3D

const WORLD_SIZE := 256
const WORLD_SEED := 20261226
const CHUNK_SIZE := 16
const LOAD_RADIUS := 1
const TERRAIN_HEIGHT := 2.0
const CHUNK_COUNT := WORLD_SIZE / CHUNK_SIZE
const MIN_CHUNK := -CHUNK_COUNT / 2
const MAX_CHUNK := MIN_CHUNK + CHUNK_COUNT - 1

var ground_material: StandardMaterial3D
var chunks_root: Node3D
var player: Node3D
var loaded_chunks: Dictionary = {}
var current_center := Vector2i(99999, 99999)


func _ready() -> void:
	ground_material = StandardMaterial3D.new()
	ground_material.vertex_color_use_as_albedo = true
	ground_material.roughness = 1.0

	chunks_root = Node3D.new()
	chunks_root.name = "Chunks"
	add_child(chunks_root)
	player = get_node_or_null("Player") as Node3D

	_update_chunks(Vector2i.ZERO)
	current_center = Vector2i.ZERO


func _process(_delta: float) -> void:
	if player == null:
		return

	var center := Vector2i(
		floori(player.global_position.x / CHUNK_SIZE),
		floori(player.global_position.z / CHUNK_SIZE)
	)
	if center != current_center:
		current_center = center
		_update_chunks(center)


func _update_chunks(center: Vector2i) -> void:
	var wanted_chunks: Dictionary = {}

	for chunk_z in range(center.y - LOAD_RADIUS, center.y + LOAD_RADIUS + 1):
		for chunk_x in range(center.x - LOAD_RADIUS, center.x + LOAD_RADIUS + 1):
			if chunk_x < MIN_CHUNK or chunk_x > MAX_CHUNK:
				continue
			if chunk_z < MIN_CHUNK or chunk_z > MAX_CHUNK:
				continue

			var key := Vector2i(chunk_x, chunk_z)
			wanted_chunks[key] = true
			if not loaded_chunks.has(key):
				loaded_chunks[key] = _create_chunk(chunks_root, chunk_x, chunk_z)

	for key in loaded_chunks.keys():
		if not wanted_chunks.has(key):
			var old_chunk := loaded_chunks[key] as Node
			if is_instance_valid(old_chunk):
				old_chunk.queue_free()
			loaded_chunks.erase(key)


func _create_chunk(parent: Node3D, chunk_x: int, chunk_z: int) -> StaticBody3D:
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

			if chunk_x == MIN_CHUNK and x == 0:
				_add_quad(surface,
					Vector3(x, 0, z + 1), Vector3(x, TERRAIN_HEIGHT, z + 1),
					Vector3(x, TERRAIN_HEIGHT, z), Vector3(x, 0, z),
					Vector3.LEFT, Color(0.39, 0.25, 0.14))
			if chunk_x == MAX_CHUNK and x == CHUNK_SIZE - 1:
				_add_quad(surface,
					Vector3(x + 1, 0, z), Vector3(x + 1, TERRAIN_HEIGHT, z),
					Vector3(x + 1, TERRAIN_HEIGHT, z + 1), Vector3(x + 1, 0, z + 1),
					Vector3.RIGHT, Color(0.39, 0.25, 0.14))
			if chunk_z == MIN_CHUNK and z == 0:
				_add_quad(surface,
					Vector3(x + 1, 0, z), Vector3(x, 0, z),
					Vector3(x, TERRAIN_HEIGHT, z), Vector3(x + 1, TERRAIN_HEIGHT, z),
					Vector3.FORWARD, Color(0.39, 0.25, 0.14))
			if chunk_z == MAX_CHUNK and z == CHUNK_SIZE - 1:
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

	return ground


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

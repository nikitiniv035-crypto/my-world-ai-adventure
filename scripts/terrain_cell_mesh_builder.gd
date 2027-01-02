extends RefCounted
class_name TerrainCellMeshBuilder

const TOP_COLOR := Color(0.27, 0.56, 0.23)
const DIRT_COLOR := Color(0.39, 0.25, 0.14)
const BOTTOM_Y := 0.0


static func build_chunk(
	chunk_size: int,
	chunk_origin: Vector2i,
	vertex_heights: PackedFloat32Array,
	removed_cells: Dictionary,
	ground_material: Material = null,
	world_min_cell: Vector2i = Vector2i(-128, -128),
	world_max_cell_exclusive: Vector2i = Vector2i(128, 128)
) -> Dictionary:
	if chunk_size <= 0 or vertex_heights.size() != (chunk_size + 1) * (chunk_size + 1):
		return {}

	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var collision_faces := PackedVector3Array()

	for z in range(chunk_size):
		for x in range(chunk_size):
			var world_cell := chunk_origin + Vector2i(x, z)
			var h00 := _height(vertex_heights, chunk_size, x, z)
			var h01 := _height(vertex_heights, chunk_size, x, z + 1)
			var h11 := _height(vertex_heights, chunk_size, x + 1, z + 1)
			var h10 := _height(vertex_heights, chunk_size, x + 1, z)

			if _is_removed(removed_cells, world_cell):
				_add_bottom(surface, collision_faces, x, z)
				_add_world_boundary_walls(
					surface, collision_faces, x, z, world_cell,
					h00, h01, h11, h10, world_min_cell, world_max_cell_exclusive
				)
				continue
			var a := Vector3(x, h00, z)
			var b := Vector3(x, h01, z + 1)
			var c := Vector3(x + 1, h11, z + 1)
			var d := Vector3(x + 1, h10, z)
			_add_quad(surface, collision_faces, a, b, c, d, TOP_COLOR)

			if _is_removed(removed_cells, world_cell + Vector2i(0, -1)):
				_add_quad(surface, collision_faces,
					a, d, Vector3(x + 1, BOTTOM_Y, z), Vector3(x, BOTTOM_Y, z), DIRT_COLOR)
			if _is_removed(removed_cells, world_cell + Vector2i(1, 0)):
				_add_quad(surface, collision_faces,
					d, c, Vector3(x + 1, BOTTOM_Y, z + 1), Vector3(x + 1, BOTTOM_Y, z), DIRT_COLOR)
			if _is_removed(removed_cells, world_cell + Vector2i(0, 1)):
				_add_quad(surface, collision_faces,
					c, b, Vector3(x, BOTTOM_Y, z + 1), Vector3(x + 1, BOTTOM_Y, z + 1), DIRT_COLOR)
			if _is_removed(removed_cells, world_cell + Vector2i(-1, 0)):
				_add_quad(surface, collision_faces,
					b, a, Vector3(x, BOTTOM_Y, z), Vector3(x, BOTTOM_Y, z + 1), DIRT_COLOR)
			_add_world_boundary_walls(
				surface, collision_faces, x, z, world_cell,
				h00, h01, h11, h10, world_min_cell, world_max_cell_exclusive
			)

	var mesh := surface.commit()
	if mesh == null or mesh.get_surface_count() == 0:
		return {}
	if ground_material != null:
		mesh.surface_set_material(0, ground_material)

	var collision := ConcavePolygonShape3D.new()
	collision.set_faces(collision_faces)
	collision.set_backface_collision_enabled(true)
	return {
		"mesh": mesh,
		"collision": collision,
		"collision_faces": collision_faces
	}


static func _height(values: PackedFloat32Array, size: int, x: int, z: int) -> float:
	return values[z * (size + 1) + x]


static func _is_removed(removed_cells: Dictionary, cell: Vector2i) -> bool:
	return removed_cells.has("%d,%d" % [cell.x, cell.y])


static func _add_bottom(
	surface: SurfaceTool,
	faces: PackedVector3Array,
	x: int,
	z: int
) -> void:
	var a := Vector3(x, BOTTOM_Y, z)
	var b := Vector3(x, BOTTOM_Y, z + 1)
	var c := Vector3(x + 1, BOTTOM_Y, z + 1)
	var d := Vector3(x + 1, BOTTOM_Y, z)
	_add_quad(surface, faces, a, b, c, d, DIRT_COLOR)


static func _add_world_boundary_walls(
	surface: SurfaceTool,
	faces: PackedVector3Array,
	x: int,
	z: int,
	world_cell: Vector2i,
	h00: float,
	h01: float,
	h11: float,
	h10: float,
	world_min_cell: Vector2i,
	world_max_cell_exclusive: Vector2i
) -> void:
	if world_cell.x == world_min_cell.x:
		_add_quad(surface, faces,
			Vector3(x, BOTTOM_Y, z + 1), Vector3(x, h01, z + 1),
			Vector3(x, h00, z), Vector3(x, BOTTOM_Y, z), DIRT_COLOR)
	if world_cell.x == world_max_cell_exclusive.x - 1:
		_add_quad(surface, faces,
			Vector3(x + 1, BOTTOM_Y, z), Vector3(x + 1, h10, z),
			Vector3(x + 1, h11, z + 1), Vector3(x + 1, BOTTOM_Y, z + 1), DIRT_COLOR)
	if world_cell.y == world_min_cell.y:
		_add_quad(surface, faces,
			Vector3(x + 1, BOTTOM_Y, z), Vector3(x, BOTTOM_Y, z),
			Vector3(x, h00, z), Vector3(x + 1, h10, z), DIRT_COLOR)
	if world_cell.y == world_max_cell_exclusive.y - 1:
		_add_quad(surface, faces,
			Vector3(x, BOTTOM_Y, z + 1), Vector3(x + 1, BOTTOM_Y, z + 1),
			Vector3(x + 1, h11, z + 1), Vector3(x, h01, z + 1), DIRT_COLOR)


static func _add_quad(
	surface: SurfaceTool,
	faces: PackedVector3Array,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	d: Vector3,
	color: Color
) -> void:
	_add_triangle(surface, faces, a, b, c, color)
	_add_triangle(surface, faces, a, c, d, color)


static func _add_triangle(
	surface: SurfaceTool,
	faces: PackedVector3Array,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	color: Color
) -> void:
	var normal := (b - a).cross(c - a).normalized()
	surface.set_normal(normal)
	surface.set_color(color)
	surface.add_vertex(a)
	surface.add_vertex(b)
	surface.add_vertex(c)
	faces.append(a)
	faces.append(b)
	faces.append(c)

extends RefCounted
class_name VillageBuilder

const WALL_COLOR := Color(0.72, 0.62, 0.46)
const ROOF_COLOR := Color(0.34, 0.19, 0.13)
const WOOD_COLOR := Color(0.30, 0.18, 0.10)
const WINDOW_COLOR := Color(0.35, 0.57, 0.63)
const ROAD_COLOR := Color(0.43, 0.36, 0.27)

static func build(world: Node3D) -> Node3D:
	var root := Node3D.new()
	root.name = "Village"
	world.add_child(root)
	_build_roads(root)
	_build_house(root, world, "House_NorthWest", Vector2i(-11, -11), WALL_COLOR, ROOF_COLOR)
	_build_house(root, world, "House_North", Vector2i(0, -16), Color(0.67, 0.72, 0.57), Color(0.27, 0.30, 0.23))
	_build_house(root, world, "Workshop", Vector2i(11, -11), Color(0.65, 0.51, 0.37), Color(0.25, 0.17, 0.12))
	_build_house(root, world, "House_SouthWest", Vector2i(-11, 11), Color(0.75, 0.68, 0.57), Color(0.37, 0.24, 0.17))
	_build_house(root, world, "Storehouse", Vector2i(11, 11), Color(0.65, 0.65, 0.55), Color(0.29, 0.25, 0.20))
	_build_house(root, world, "House_South", Vector2i(0, 17), Color(0.72, 0.59, 0.48), Color(0.31, 0.20, 0.16))
	_build_well(root, world)
	return root


static func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 1.0
	return material


static func _add_box(parent: Node3D, name: String, size: Vector3, position: Vector3, material: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.name = name
	instance.mesh = mesh
	instance.position = position
	parent.add_child(instance)
	return instance


static func _build_roads(parent: Node3D) -> void:
	var road_material := _material(ROAD_COLOR)
	_add_box(parent, "Road_Main", Vector3(3.2, 0.08, 48.0), Vector3(0, 2.06, 0), road_material)
	_add_box(parent, "Road_Cross", Vector3(48.0, 0.08, 3.2), Vector3(0, 2.065, 0), road_material)
	_add_box(parent, "Village_Square", Vector3(9.0, 0.09, 9.0), Vector3(0, 2.075, 0), _material(Color(0.52, 0.45, 0.34)))


static func _build_house(
	parent: Node3D,
	world: Node3D,
	house_name: String,
	cell: Vector2i,
	wall_color: Color,
	roof_color: Color
) -> void:
	var base_height := 2.0
	if world.has_method("_cell_height"):
		base_height = float(world.call("_cell_height", cell))
	var building := StaticBody3D.new()
	building.name = house_name
	building.position = Vector3(float(cell.x) + 0.5, base_height, float(cell.y) + 0.5)
	building.add_to_group("interactable_object")
	building.set_meta("interaction_id", house_name.to_lower())
	parent.add_child(building)

	var wall_material := _material(wall_color)
	var roof_material := _material(roof_color)
	var wood_material := _material(WOOD_COLOR)
	var window_material := _material(WINDOW_COLOR)
	# Four wall segments leave a real doorway in the front wall.
	_add_box(building, "BackWall", Vector3(6.0, 3.2, 0.25), Vector3(0, 1.6, -3.0), wall_material)
	_add_box(building, "LeftWall", Vector3(0.25, 3.2, 6.0), Vector3(-3.0, 1.6, 0), wall_material)
	_add_box(building, "RightWall", Vector3(0.25, 3.2, 6.0), Vector3(3.0, 1.6, 0), wall_material)
	_add_box(building, "FrontLeft", Vector3(2.0, 3.2, 0.25), Vector3(-2.0, 1.6, 3.0), wall_material)
	_add_box(building, "FrontRight", Vector3(2.0, 3.2, 0.25), Vector3(2.0, 1.6, 3.0), wall_material)
	_add_box(building, "DoorLintel", Vector3(2.0, 0.55, 0.25), Vector3(0, 2.93, 3.0), wall_material)
	_add_box(building, "Door", Vector3(1.45, 2.45, 0.12), Vector3(0, 1.23, 3.13), wood_material)
	_add_box(building, "Window_Left", Vector3(1.0, 1.0, 0.08), Vector3(-1.85, 2.0, 3.16), window_material)
	_add_box(building, "Window_Right", Vector3(1.0, 1.0, 0.08), Vector3(1.85, 2.0, 3.16), window_material)
	_add_box(building, "Roof_Left", Vector3(3.55, 0.28, 7.0), Vector3(-1.55, 3.55, 0), roof_material).rotation.z = -0.52
	_add_box(building, "Roof_Right", Vector3(3.55, 0.28, 7.0), Vector3(1.55, 3.55, 0), roof_material).rotation.z = 0.52

	_add_box(building, "Collision_Back", Vector3(6.0, 3.2, 0.25), Vector3(0, 1.6, -3.0), _material(Color.TRANSPARENT))
	_add_collision_box(building, Vector3(6.0, 3.2, 0.25), Vector3(0, 1.6, -3.0))
	_add_collision_box(building, Vector3(0.25, 3.2, 6.0), Vector3(-3.0, 1.6, 0))
	_add_collision_box(building, Vector3(0.25, 3.2, 6.0), Vector3(3.0, 1.6, 0))
	_add_collision_box(building, Vector3(2.0, 3.2, 0.25), Vector3(-2.0, 1.6, 3.0))
	_add_collision_box(building, Vector3(2.0, 3.2, 0.25), Vector3(2.0, 1.6, 3.0))
	_add_collision_box(building, Vector3(2.0, 0.55, 0.25), Vector3(0, 2.93, 3.0))


static func _add_collision_box(parent: Node3D, size: Vector3, position: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = position
	parent.add_child(collision)


static func _build_well(parent: Node3D, world: Node3D) -> void:
	var well := StaticBody3D.new()
	well.name = "VillageWell"
	well.add_to_group("interactable_object")
	well.set_meta("interaction_id", "well")
	well.position = Vector3(0, 2.1, 0)
	parent.add_child(well)
	var stone := _material(Color(0.47, 0.48, 0.45))
	var timber := _material(WOOD_COLOR)
	_add_box(well, "Well_Base", Vector3(2.5, 0.7, 2.5), Vector3(0, 0.35, 0), stone)
	_add_box(well, "Well_Rim", Vector3(2.9, 0.25, 2.9), Vector3(0, 0.82, 0), stone)
	_add_box(well, "Well_Post_Left", Vector3(0.18, 2.0, 0.18), Vector3(-1.0, 1.8, 0), timber)
	_add_box(well, "Well_Post_Right", Vector3(0.18, 2.0, 0.18), Vector3(1.0, 1.8, 0), timber)
	_add_box(well, "Well_Beam", Vector3(2.3, 0.18, 0.18), Vector3(0, 2.75, 0), timber)
	_add_collision_box(well, Vector3(2.5, 0.7, 2.5), Vector3(0, 0.35, 0))

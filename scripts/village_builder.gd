extends RefCounted
class_name VillageBuilder

const VillagerScript = preload("res://scripts/village_villager.gd")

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
	_build_decorations(root)
	_create_villagers(root, world)
	_create_rocks(root, world)
	return root


static func _create_rocks(parent: Node3D, world: Node3D) -> void:
	var rock_definitions := [
		{"id": "stone_01", "position": Vector3(-4.0, 2.0, 5.0), "scale": 0.9},
		{"id": "stone_02", "position": Vector3(4.5, 2.0, 5.5), "scale": 1.15},
		{"id": "stone_03", "position": Vector3(-1.0, 2.0, -8.0), "scale": 0.75}
	]
	var removed_resources_value: Variant = world.get("removed_resources")
	var removed_resources: Dictionary = removed_resources_value if removed_resources_value is Dictionary else {}
	for definition in rock_definitions:
		var resource_id := String(definition["id"])
		if removed_resources.has(resource_id):
			continue
		var rock := StaticBody3D.new()
		rock.name = "Rock_" + resource_id
		rock.position = definition["position"]
		rock.add_to_group("harvestable_rock")
		rock.set_meta("resource_id", resource_id)
		parent.add_child(rock)
		var rock_mesh := SphereMesh.new()
		var rock_scale := float(definition["scale"])
		rock_mesh.radius = 0.55 * rock_scale
		rock_mesh.height = 0.8 * rock_scale
		rock_mesh.material = _material(Color(0.42, 0.44, 0.46))
		var mesh_instance := MeshInstance3D.new()
		mesh_instance.name = "RockMesh"
		mesh_instance.mesh = rock_mesh
		mesh_instance.position.y = 0.35 * rock_scale
		rock.add_child(mesh_instance)
		var shape := SphereShape3D.new()
		shape.radius = 0.55 * rock_scale
		var collision := CollisionShape3D.new()
		collision.shape = shape
		collision.position.y = 0.35 * rock_scale
		rock.add_child(collision)


static func _create_villagers(parent: Node3D, world: Node3D) -> void:
	_create_villager(parent, world, "farmer", "Марта", "Фермер", Vector3(-5, 2, -5), Color(0.35, 0.52, 0.31), PackedStringArray(["Я ухаживаю за грядками.", "Сегодня нужно проверить урожай."]), [
		Vector3(-5, 2, -5), Vector3(-5, 2, -9), Vector3(-8, 2, -9), Vector3(-8, 2, -5)
	])
	_create_villager(parent, world, "carpenter", "Борис", "Плотник", Vector3(7, 2, -5), Color(0.56, 0.35, 0.20), PackedStringArray(["В мастерской всегда найдётся работа.", "Для постройки нужны материалы."]), [
		Vector3(7, 2, -5), Vector3(9, 2, -5), Vector3(9, 2, -8), Vector3(7, 2, -8)
	])
	_create_villager(parent, world, "merchant", "Лада", "Торговец", Vector3(-7, 2, 7), Color(0.43, 0.39, 0.62), PackedStringArray(["Добро пожаловать в деревню.", "Скоро здесь появится торговая лавка."]), [
		Vector3(-7, 2, 7), Vector3(-9, 2, 7), Vector3(-9, 2, 10), Vector3(-7, 2, 10)
	])
	_create_villager(parent, world, "guard", "Ратибор", "Сторож", Vector3(7, 2, 7), Color(0.34, 0.42, 0.55), PackedStringArray(["Я слежу за порядком.", "На главной улице всё спокойно."]), [
		Vector3(7, 2, 7), Vector3(9, 2, 7), Vector3(9, 2, 10), Vector3(7, 2, 10)
	])
	_create_villager(parent, world, "resident", "Ника", "Житель", Vector3(0, 2, 11), Color(0.64, 0.38, 0.44), PackedStringArray(["Я живу здесь уже давно.", "На площади часто встречаются соседи."]), [
		Vector3(0, 2, 11), Vector3(3, 2, 11), Vector3(3, 2, 14), Vector3(0, 2, 14)
	])
	_create_villager(parent, world, "gardener", "Тимофей", "Садовник", Vector3(-14, 2, 5), Color(0.50, 0.56, 0.30), PackedStringArray(["Я слежу за грядками и деревьями.", "После дождя растения быстро идут в рост."]), [
		Vector3(-14, 2, 5), Vector3(-14, 2, 8), Vector3(-17, 2, 8), Vector3(-17, 2, 5)
	])


static func _create_villager(
	parent: Node3D,
	world: Node3D,
	id: String,
	npc_name: String,
	npc_role: String,
	spawn_position: Vector3,
	clothes_color: Color,
	lines: PackedStringArray,
	route: Array[Vector3]
) -> void:
	var villager := CharacterBody3D.new()
	villager.name = "Villager_" + id.capitalize()
	villager.set_script(VillagerScript)
	villager.npc_id = id
	villager.display_name = npc_name
	villager.role = npc_role
	villager.body_color = clothes_color
	villager.dialogue_lines = lines
	villager.patrol_points = route
	villager.position = spawn_position
	villager.set_meta("npc_id", id)
	villager.set_meta("display_name", npc_name)
	villager.set_meta("role", npc_role)
	parent.add_child(villager)
	if world.has_method("get_villager_state") and villager.has_method("apply_persistent_state"):
		var saved_state: Dictionary = world.call("get_villager_state", id)
		villager.call("apply_persistent_state", saved_state)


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
	for window_x in [-1.85, 1.85]:
		_add_box(building, "WindowFrameV_%s" % str(window_x), Vector3(0.09, 1.16, 0.12), Vector3(window_x, 2.0, 3.22), wood_material)
		_add_box(building, "WindowFrameH_%s" % str(window_x), Vector3(1.16, 0.09, 0.12), Vector3(window_x, 2.0, 3.22), wood_material)
	_add_box(building, "DoorHandle", Vector3(0.07, 0.14, 0.07), Vector3(0.48, 1.25, 3.22), _material(Color(0.78, 0.63, 0.30)))
	_add_box(building, "PorchStep", Vector3(2.0, 0.16, 0.65), Vector3(0, 0.08, 3.55), wood_material)
	_add_box(building, "PorchCanopy", Vector3(2.6, 0.18, 1.1), Vector3(0, 3.0, 3.55), roof_material)
	_add_box(building, "PorchPost_Left", Vector3(0.12, 2.8, 0.12), Vector3(-1.15, 1.5, 3.95), wood_material)
	_add_box(building, "PorchPost_Right", Vector3(0.12, 2.8, 0.12), Vector3(1.15, 1.5, 3.95), wood_material)
	_add_box(building, "Chimney", Vector3(0.65, 1.2, 0.65), Vector3(2.0, 4.0, -2.2), _material(Color(0.36, 0.27, 0.22)))
	_add_box(building, "ChimneyCap", Vector3(0.85, 0.14, 0.85), Vector3(2.0, 4.65, -2.2), wood_material)
	var roof_left := _add_box(building, "Roof_Left", Vector3(3.55, 0.28, 7.0), Vector3(-1.55, 3.55, 0), roof_material)
	roof_left.rotation.z = -0.52
	var roof_right := _add_box(building, "Roof_Right", Vector3(3.55, 0.28, 7.0), Vector3(1.55, 3.55, 0), roof_material)
	roof_right.rotation.z = 0.52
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



static func _build_decorations(parent: Node3D) -> void:
	_build_farm_plot(parent)
	_build_bench(parent, "Bench_West", Vector3(-6.0, 2.1, 0.0))
	_build_bench(parent, "Bench_East", Vector3(6.0, 2.1, 0.0))
	_build_lamp_post(parent, "Lamp_NorthWest", Vector3(-19.0, 2.0, -19.0))
	_build_lamp_post(parent, "Lamp_NorthEast", Vector3(19.0, 2.0, -19.0))
	_build_lamp_post(parent, "Lamp_SouthWest", Vector3(-19.0, 2.0, 19.0))
	_build_lamp_post(parent, "Lamp_SouthEast", Vector3(19.0, 2.0, 19.0))


static func _build_farm_plot(parent: Node3D) -> void:
	var farm := Area3D.new()
	farm.name = "FarmPlot"
	farm.add_to_group("interactable_object")
	farm.set_meta("interaction_id", "farm_plot")
	var farm_shape := BoxShape3D.new()
	farm_shape.size = Vector3(7.5, 1.4, 6.5)
	var farm_collision := CollisionShape3D.new()
	farm_collision.shape = farm_shape
	farm_collision.position.y = 0.6
	farm.add_child(farm_collision)
	farm.position = Vector3(-18.0, 2.0, 0.0)
	parent.add_child(farm)
	var soil := _material(Color(0.30, 0.22, 0.14))
	var wood := _material(Color(0.28, 0.17, 0.10))
	var crop := _material(Color(0.31, 0.52, 0.22))
	var leaf := _material(Color(0.48, 0.66, 0.28))
	_add_box(farm, "SoilBed", Vector3(7.2, 0.18, 6.2), Vector3(0, 0.1, 0), soil)
	for x in [-3.8, 3.8]:
		for z in [-3.3, 3.3]:
			_add_box(farm, "FencePost_%s_%s" % [str(x), str(z)], Vector3(0.18, 0.9, 0.18), Vector3(x, 0.45, z), wood)
	for z in [-3.3, 3.3]:
		_add_box(farm, "FenceRail_%s" % str(z), Vector3(7.6, 0.14, 0.14), Vector3(0, 0.62, z), wood)
	for x in [-3.8, 3.8]:
		_add_box(farm, "FenceSide_%s" % str(x), Vector3(0.14, 0.14, 6.6), Vector3(x, 0.62, 0), wood)
	for row in range(3):
		var z_position := -2.0 + float(row) * 2.0
		_add_box(farm, "CropRow_%d" % row, Vector3(5.8, 0.12, 0.45), Vector3(0, 0.22, z_position), _material(Color(0.39, 0.28, 0.17)))
		for column in range(6):
			var x_position := -2.4 + float(column) * 0.96
			_add_box(farm, "CropStem_%d_%d" % [row, column], Vector3(0.12, 0.48, 0.12), Vector3(x_position, 0.52, z_position), crop)
			_add_box(farm, "CropLeaf_%d_%d" % [row, column], Vector3(0.38, 0.10, 0.18), Vector3(x_position + 0.12, 0.58, z_position), leaf)


static func _build_bench(parent: Node3D, bench_name: String, position: Vector3) -> void:
	var bench := StaticBody3D.new()
	bench.name = bench_name
	bench.position = position
	bench.add_to_group("interactable_object")
	bench.set_meta("interaction_id", bench_name.to_lower())
	parent.add_child(bench)
	var wood := _material(Color(0.34, 0.22, 0.13))
	_add_box(bench, "Seat", Vector3(1.9, 0.18, 0.62), Vector3(0, 0.55, 0), wood)
	_add_box(bench, "Back", Vector3(1.9, 0.72, 0.16), Vector3(0, 0.98, -0.23), wood)
	for x in [-0.72, 0.72]:
		_add_box(bench, "Leg_%s" % str(x), Vector3(0.16, 0.58, 0.18), Vector3(x, 0.28, 0), wood)
	_add_collision_box(bench, Vector3(1.9, 0.62, 0.62), Vector3(0, 0.45, 0))


static func _build_lamp_post(parent: Node3D, lamp_name: String, position: Vector3) -> void:
	var lamp := Node3D.new()
	lamp.name = lamp_name
	lamp.position = position
	parent.add_child(lamp)
	var timber := _material(Color(0.25, 0.16, 0.10))
	var metal := _material(Color(0.18, 0.19, 0.18))
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color(0.95, 0.72, 0.34)
	glow.emission_enabled = true
	glow.emission = Color(0.95, 0.55, 0.20)
	glow.emission_energy_multiplier = 1.2
	_add_box(lamp, "Post", Vector3(0.18, 2.7, 0.18), Vector3(0, 1.35, 0), timber)
	_add_box(lamp, "Arm", Vector3(0.8, 0.14, 0.14), Vector3(0.34, 2.55, 0), metal)
	_add_box(lamp, "Lantern", Vector3(0.42, 0.55, 0.42), Vector3(0.66, 2.2, 0), glow)
	_add_box(lamp, "LanternTop", Vector3(0.58, 0.12, 0.58), Vector3(0.66, 2.55, 0), metal)
	_add_box(lamp, "Base", Vector3(0.55, 0.18, 0.55), Vector3(0, 0.09, 0), metal)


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

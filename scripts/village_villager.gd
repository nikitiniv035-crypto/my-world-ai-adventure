extends CharacterBody3D
class_name VillageVillager

@export var npc_id := ""
@export var display_name := "Житель"
@export var role := "Житель"
@export var dialogue_lines: PackedStringArray = []
@export var body_color := Color(0.35, 0.48, 0.62)
@export var patrol_points: Array[Vector3] = []
@export var move_speed := 1.15

var _patrol_index := 0
var _wait_timer := 0.0
var _animation_time := 0.0
var _visual: Node3D
var _left_arm: Node3D
var _right_arm: Node3D
var _left_leg: Node3D
var _right_leg: Node3D
var _dialogue_index := 0


func _ready() -> void:
	add_to_group("villager_npc")
	var shape := CapsuleShape3D.new()
	shape.radius = 0.32
	shape.height = 1.7
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position.y = 0.85
	add_child(collision)
	_build_character_model()


func _build_character_model() -> void:
	_visual = Node3D.new()
	_visual.name = "Visual"
	_visual.position.y = 0.9
	add_child(_visual)

	var clothes := _make_material(body_color)
	var skin := _make_material(Color(0.78, 0.59, 0.43))
	var trousers := _make_material(Color(0.20, 0.24, 0.29))
	var hair := _make_material(Color(0.19, 0.14, 0.11))

	_add_box(_visual, "Torso", Vector3(0.62, 0.78, 0.34), Vector3(0, 0.02, 0), clothes)
	_add_sphere(_visual, "Head", 0.25, Vector3(0, 0.63, 0), skin)
	_add_sphere(_visual, "Hair", 0.255, Vector3(0, 0.77, -0.035), hair)
	_left_leg = Node3D.new()
	_left_leg.name = "LeftLeg"
	_left_leg.position = Vector3(-0.17, -0.34, 0)
	_visual.add_child(_left_leg)
	_add_box(_left_leg, "Segment", Vector3(0.22, 0.72, 0.25), Vector3(0, -0.34, 0), trousers)
	_right_leg = Node3D.new()
	_right_leg.name = "RightLeg"
	_right_leg.position = Vector3(0.17, -0.34, 0)
	_visual.add_child(_right_leg)
	_add_box(_right_leg, "Segment", Vector3(0.22, 0.72, 0.25), Vector3(0, -0.34, 0), trousers)

	_left_arm = Node3D.new()
	_left_arm.position = Vector3(-0.39, 0.27, 0)
	_visual.add_child(_left_arm)
	_add_box(_left_arm, "Arm", Vector3(0.18, 0.65, 0.2), Vector3(0, -0.25, 0), clothes)
	_add_sphere(_left_arm, "Hand", 0.105, Vector3(0, -0.59, 0), skin)

	_right_arm = Node3D.new()
	_right_arm.position = Vector3(0.39, 0.27, 0)
	_visual.add_child(_right_arm)
	_add_box(_right_arm, "Arm", Vector3(0.18, 0.65, 0.2), Vector3(0, -0.25, 0), clothes)
	_add_sphere(_right_arm, "Hand", 0.105, Vector3(0, -0.59, 0), skin)

	var name_tag := Label3D.new()
	name_tag.name = "NameTag"
	name_tag.text = display_name
	name_tag.position = Vector3(0, 1.25, 0)
	name_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	name_tag.font_size = 32
	name_tag.outline_size = 6
	_visual.add_child(name_tag)
	_build_role_accessories()


func _make_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 1.0
	return material


func _add_box(parent: Node3D, node_name: String, size: Vector3, offset: Vector3, material: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.position = offset
	parent.add_child(instance)


func _add_sphere(parent: Node3D, node_name: String, radius: float, offset: Vector3, material: Material) -> void:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.position = offset
	parent.add_child(instance)


func get_next_dialogue() -> String:
	if dialogue_lines.is_empty():
		return "Здравствуйте."
	var line := String(dialogue_lines[_dialogue_index % dialogue_lines.size()])
	_dialogue_index = (_dialogue_index + 1) % dialogue_lines.size()
	_persist_state()
	return line


func get_persistent_state() -> Dictionary:
	return {
		"position": [position.x, position.y, position.z],
		"dialogue_index": _dialogue_index,
		"patrol_index": _patrol_index
	}


func apply_persistent_state(state: Dictionary) -> void:
	var saved_position: Variant = state.get("position", null)
	if saved_position is Array and saved_position.size() == 3:
		position = Vector3(float(saved_position[0]), float(saved_position[1]), float(saved_position[2]))
	_dialogue_index = posmod(int(state.get("dialogue_index", 0)), maxi(1, dialogue_lines.size()))
	_patrol_index = posmod(int(state.get("patrol_index", 0)), maxi(1, patrol_points.size()))


func _persist_state() -> void:
	var village := get_parent()
	var world := village.get_parent() if village != null else null
	if world != null and world.has_method("save_villager_state"):
		world.call("save_villager_state", npc_id, get_persistent_state())


func _build_role_accessories() -> void:
	var accessory_root := Node3D.new()
	accessory_root.name = "RoleAccessory"
	_visual.add_child(accessory_root)
	var straw := _make_material(Color(0.76, 0.64, 0.35))
	var leather := _make_material(Color(0.27, 0.17, 0.11))
	var metal := _make_material(Color(0.34, 0.38, 0.41))
	var cloth := _make_material(Color(0.78, 0.62, 0.30))
	match npc_id:
		"farmer":
			_add_box(accessory_root, "HatBrim", Vector3(0.62, 0.09, 0.58), Vector3(0, 0.91, 0), straw)
			_add_box(accessory_root, "HatCrown", Vector3(0.36, 0.20, 0.34), Vector3(0, 1.04, 0), straw)
		"gardener":
			_add_box(accessory_root, "HatBrim", Vector3(0.58, 0.08, 0.54), Vector3(0, 0.91, 0), _make_material(Color(0.48, 0.42, 0.24)))
			_add_box(accessory_root, "HatCrown", Vector3(0.34, 0.18, 0.32), Vector3(0, 1.02, 0), straw)
		"carpenter":
			_add_box(accessory_root, "ToolPouch", Vector3(0.28, 0.26, 0.16), Vector3(0.36, -0.22, 0.18), leather)
			_add_box(accessory_root, "ToolHandle", Vector3(0.07, 0.36, 0.07), Vector3(0.35, 0.08, 0.18), straw)
		"merchant":
			_add_box(accessory_root, "Satchel", Vector3(0.34, 0.42, 0.22), Vector3(0.38, -0.02, -0.18), leather)
			_add_box(accessory_root, "SatchelFlap", Vector3(0.36, 0.10, 0.24), Vector3(0.38, 0.18, -0.18), cloth)
		"guard":
			_add_box(accessory_root, "Helmet", Vector3(0.46, 0.16, 0.42), Vector3(0, 0.98, 0), metal)
			_add_box(accessory_root, "ShoulderPadLeft", Vector3(0.22, 0.20, 0.30), Vector3(-0.38, 0.28, 0), metal)
			_add_box(accessory_root, "ShoulderPadRight", Vector3(0.22, 0.20, 0.30), Vector3(0.38, 0.28, 0), metal)
		"resident":
			_add_box(accessory_root, "Scarf", Vector3(0.68, 0.14, 0.38), Vector3(0, 0.37, 0.02), cloth)


func face_position(target: Vector3) -> void:
	var direction := target - global_position
	direction.y = 0.0
	if direction.length_squared() > 0.001:
		rotation.y = atan2(direction.x, direction.z)


func _physics_process(delta: float) -> void:
	_animation_time += delta
	if not is_on_floor():
		velocity.y -= 20.0 * delta
	else:
		velocity.y = 0.0

	var moving := false
	if patrol_points.size() > 1:
		_wait_timer = maxf(0.0, _wait_timer - delta)
		if _wait_timer <= 0.0:
			var target := patrol_points[_patrol_index]
			var offset := target - global_position
			offset.y = 0.0
			if offset.length() < 0.55:
				_patrol_index = (_patrol_index + 1) % patrol_points.size()
				_wait_timer = 1.2
			elif offset.length_squared() > 0.001:
				var direction := offset.normalized()
				velocity.x = direction.x * move_speed
				velocity.z = direction.z * move_speed
				rotation.y = atan2(direction.x, direction.z)
				moving = true
	else:
		velocity.x = move_toward(velocity.x, 0.0, move_speed * 3.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, move_speed * 3.0 * delta)

	if not moving:
		velocity.x = move_toward(velocity.x, 0.0, move_speed * 3.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, move_speed * 3.0 * delta)

	move_and_slide()
	if _visual != null:
		_visual.position.y = 0.9 + sin(_animation_time * (5.0 if moving else 1.8)) * (0.025 if moving else 0.012)
	var swing := sin(_animation_time * 6.0) * (0.42 if moving else 0.045)
	if _left_arm != null and _right_arm != null:
		_left_arm.rotation.x = swing
		_right_arm.rotation.x = -swing
	if _left_leg != null and _right_leg != null:
		_left_leg.rotation.x = -swing * 0.72
		_right_leg.rotation.x = swing * 0.72

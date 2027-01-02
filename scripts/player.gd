extends CharacterBody3D

const InventoryStateScript = preload("res://scripts/inventory_state.gd")

var inventory_state: RefCounted
@export var move_speed := 4.5
@export var stop_distance := 0.25
@export_range(1, 48, 1) var inventory_slot_count := 24
@export_range(1, 999, 1) var item_stack_limit := 99

var path: PackedVector3Array = PackedVector3Array()
var path_index := 0
var has_destination := false
var interaction_mode := "move"
var selected_block_id := "stone"
var selected_inventory_slot := -1
var is_running := false
@export var run_speed_multiplier := 1.55
var touch_direction := Vector2.ZERO
var last_interaction_message := ""
var _animation_time := 0.0
var _interaction_animation_time := 0.0
var _interaction_animation_duration := 0.36
var _interaction_animation_active := false
var _interaction_animation_kind := "interact"
var _left_arm_pivot: Node3D
var _right_arm_pivot: Node3D
var _left_leg_pivot: Node3D
var _right_leg_pivot: Node3D
@onready var camera: Camera3D = $CameraRig/SpringArm3D/Camera3D


func _ready() -> void:
	inventory_state = _create_inventory_state()
	var shape := CapsuleShape3D.new()
	shape.radius = 0.35
	shape.height = 1.8
	$CollisionShape3D.shape = shape
	_build_character_model()


func _build_character_model() -> void:
	var visual := $Visual as MeshInstance3D
	if visual == null:
		return
	visual.mesh = null
	visual.position.y = 0.9
	var skin := _make_character_material(Color(0.78, 0.58, 0.42))
	var tunic := _make_character_material(Color(0.28, 0.43, 0.34))
	var trim := _make_character_material(Color(0.72, 0.57, 0.31))
	var trousers := _make_character_material(Color(0.22, 0.27, 0.32))
	var boots := _make_character_material(Color(0.20, 0.14, 0.10))
	var hair := _make_character_material(Color(0.18, 0.12, 0.09))
	var eye := _make_character_material(Color(0.10, 0.10, 0.09))
	_add_character_box(visual, "Torso", Vector3(0.58, 0.66, 0.34), Vector3(0, 0.05, 0), tunic)
	_add_character_box(visual, "Belt", Vector3(0.60, 0.10, 0.36), Vector3(0, -0.25, 0), trim)
	_add_character_box(visual, "Neck", Vector3(0.20, 0.16, 0.20), Vector3(0, 0.43, 0), skin)
	_add_character_box(visual, "Head", Vector3(0.42, 0.46, 0.38), Vector3(0, 0.70, 0), skin)
	_add_character_box(visual, "HairCap", Vector3(0.44, 0.16, 0.40), Vector3(0, 0.94, -0.015), hair)
	_add_character_box(visual, "HairBack", Vector3(0.40, 0.30, 0.12), Vector3(0, 0.76, -0.18), hair)
	_add_character_box(visual, "EyeLeft", Vector3(0.045, 0.055, 0.025), Vector3(-0.105, 0.72, 0.198), eye)
	_add_character_box(visual, "EyeRight", Vector3(0.045, 0.055, 0.025), Vector3(0.105, 0.72, 0.198), eye)
	_left_leg_pivot = _add_character_limb(visual, "LeftLeg", Vector3(-0.16, -0.31, 0), Vector3(0.22, 0.48, 0.26), trousers)
	_right_leg_pivot = _add_character_limb(visual, "RightLeg", Vector3(0.16, -0.31, 0), Vector3(0.22, 0.48, 0.26), trousers)
	_add_character_box(_left_leg_pivot, "Boot", Vector3(0.23, 0.15, 0.34), Vector3(0, -0.25, 0.035), boots)
	_add_character_box(_right_leg_pivot, "Boot", Vector3(0.23, 0.15, 0.34), Vector3(0, -0.25, 0.035), boots)
	_left_arm_pivot = _add_character_limb(visual, "LeftArm", Vector3(-0.38, 0.25, 0), Vector3(0.19, 0.48, 0.22), tunic)
	_right_arm_pivot = _add_character_limb(visual, "RightArm", Vector3(0.38, 0.25, 0), Vector3(0.19, 0.48, 0.22), tunic)
	_add_character_box(_left_arm_pivot, "Hand", Vector3(0.17, 0.16, 0.19), Vector3(0, -0.30, 0), skin)
	_add_character_box(_right_arm_pivot, "Hand", Vector3(0.17, 0.16, 0.19), Vector3(0, -0.30, 0), skin)


func _make_character_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 1.0
	return material


func _add_character_box(parent: Node3D, node_name: String, dimensions: Vector3, offset: Vector3, material: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = dimensions
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.position = offset
	parent.add_child(instance)
	return instance


func _add_character_limb(parent: Node3D, node_name: String, offset: Vector3, dimensions: Vector3, material: Material) -> Node3D:
	var pivot := Node3D.new()
	pivot.name = node_name
	pivot.position = offset
	parent.add_child(pivot)
	_add_character_box(pivot, "Segment", dimensions, Vector3(0, -0.16, 0), material)
	return pivot


func _update_character_animation(delta: float) -> void:
	_animation_time += delta
	var moving := Vector2(velocity.x, velocity.z).length() > 0.35
	var animation_rate := 11.0 if is_running and moving else (8.0 if moving else 1.8)
	var swing := sin(_animation_time * animation_rate) * (0.62 if is_running and moving else (0.48 if moving else 0.025))
	var action_swing := 0.0
	var action_strength := 0.9
	if _interaction_animation_active:
		_interaction_animation_time += delta
		var progress := clampf(_interaction_animation_time / _interaction_animation_duration, 0.0, 1.0)
		action_swing = sin(progress * PI)
		match _interaction_animation_kind:
			"dig":
				action_strength = 1.15
			"chop":
				action_strength = 1.35
			"place":
				action_strength = 0.75
			"collect":
				action_strength = 0.65
		if progress >= 1.0:
			_interaction_animation_active = false
	if _left_arm_pivot != null and _right_arm_pivot != null:
		_left_arm_pivot.rotation.x = swing + action_swing * action_strength * 0.3
		_right_arm_pivot.rotation.x = -swing - action_swing * action_strength
	if _left_leg_pivot != null and _right_leg_pivot != null:
		_left_leg_pivot.rotation.x = -swing * 0.72
		_right_leg_pivot.rotation.x = swing * 0.72


func play_interaction_animation(action_kind: String = "interact") -> void:
	_interaction_animation_time = 0.0
	_interaction_animation_kind = action_kind
	_interaction_animation_active = true


func _create_inventory_state() -> RefCounted:
	return InventoryStateScript.new(inventory_slot_count, {
		"wood": item_stack_limit,
		"stone": item_stack_limit,
		"dirt": item_stack_limit
	})


func reset_inventory_state() -> void:
	inventory_state = _create_inventory_state()
	selected_inventory_slot = -1


func select_inventory_slot(index: int) -> bool:
	if inventory_state == null or index < 0 or index >= inventory_state.slots.size():
		return false
	var slot: Dictionary = inventory_state.slots[index]
	if slot.is_empty():
		return false
	selected_inventory_slot = index
	selected_block_id = String(slot.get("item_id", "stone"))
	return true


func reset_navigation() -> void:
	path.clear()
	path_index = 0
	has_destination = false
	touch_direction = Vector2.ZERO
	velocity.x = 0.0
	velocity.z = 0.0


func set_run_active(active: bool) -> void:
	is_running = active


func set_touch_direction(direction: Vector2, pressed: bool) -> void:
	if pressed:
		touch_direction = direction.normalized()
		has_destination = false
		path.clear()
	else:
		# Each button release is followed by the UI sending the combined
		# remaining direction, so a held perpendicular key remains active.
		touch_direction = direction.normalized()


func get_screen_interaction_target(point: Vector2) -> Dictionary:
	var origin := camera.project_ray_origin(point)
	var end := origin + camera.project_ray_normal(point) * 500.0
	var query := PhysicsRayQueryParameters3D.create(origin, end)
	query.exclude = [get_rid()]
	query.collide_with_areas = true
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return {}
	var collider: Object = hit.get("collider")
	if collider is Node and collider.is_in_group("harvestable_tree"):
		return {"kind": "tree", "tree_cell": collider.get_meta("tree_cell", Vector2i.ZERO)}
	if collider is Node and collider.is_in_group("harvestable_rock"):
		return {
			"kind": "rock",
			"resource_id": String(collider.get_meta("resource_id", ""))
		}
	if collider is Node and collider.is_in_group("terrain_ground"):
		var ground_position: Vector3 = hit.get("position", Vector3.ZERO)
		return {
			"kind": "ground",
			"position": ground_position,
			"normal": hit.get("normal", Vector3.UP),
			"terrain_cell": Vector2i(floori(ground_position.x), floori(ground_position.z))
		}
	if collider is Node and collider.is_in_group("villager_npc"):
		return {
			"kind": "npc",
			"npc_node": collider,
			"npc_id": String(collider.get_meta("npc_id", "")),
			"display_name": String(collider.get_meta("display_name", "Житель")),
			"role": String(collider.get_meta("role", "Житель"))
		}
	if collider is Node and collider.is_in_group("interactable_object"):
		return {
			"kind": "building",
			"interaction_id": String(collider.get_meta("interaction_id", "")),
			"object_name": collider.name
		}
	return {"kind": "object", "collider": collider}


func get_block_cell_from_target(target: Dictionary) -> Vector3i:
	var hit_position: Vector3 = target.get("position", Vector3.ZERO)
	return Vector3i(floori(hit_position.x), ceili(hit_position.y - 0.001), floori(hit_position.z))


func can_place_block_at_cell(block_cell: Vector3i) -> bool:
	if inventory_state == null or inventory_state.count_item(selected_block_id) < 1:
		last_interaction_message = "Недостаточно материала: %s" % selected_block_id
		return false
	var world := get_parent()
	if world == null or not world.has_method("can_place_block"):
		last_interaction_message = "Проверка размещения недоступна"
		return false
	if not bool(world.call("can_place_block", block_cell, selected_block_id)):
		last_interaction_message = "Клетка занята или недоступна"
		return false
	return true


func _copy_inventory_state() -> RefCounted:
	if inventory_state == null:
		return null
	var candidate: RefCounted = InventoryStateScript.new()
	if not candidate.load_dict(inventory_state.to_dict()):
		return null
	return candidate


func place_block_at_cell(block_cell: Vector3i) -> bool:
	if not can_place_block_at_cell(block_cell):
		return false
	var world := get_parent()
	if world == null or not world.has_method("commit_block_placement"):
		return false
	var candidate := _copy_inventory_state()
	if candidate == null or not candidate.remove_item(selected_block_id, 1):
		return false
	if not world.commit_block_placement(block_cell, selected_block_id, candidate.to_dict()):
		last_interaction_message = "Не удалось сохранить блок"
		return false
	if not inventory_state.load_dict(candidate.to_dict()):
		push_error("INVENTORY_TRANSACTION_FAILED: committed block inventory could not be applied in memory.")
		return false
	last_interaction_message = "Блок размещён"
	play_interaction_animation("place")
	return true

func place_block_at_target(target: Dictionary) -> bool:
	if String(target.get("kind", "")) != "ground" or interaction_mode != "place":
		return false
	return place_block_at_cell(get_block_cell_from_target(target))


func interact_with_tree(tree_cell: Vector2i) -> bool:
	var world := get_parent()
	if world == null or not world.has_method("commit_tree_harvest") or inventory_state == null:
		return false
	var candidate := _copy_inventory_state()
	if candidate == null or not candidate.can_add_item("wood", 3):
		last_interaction_message = "Нет места для древесины"
		return false
	if candidate.add_item("wood", 3) != 0:
		return false
	if not world.commit_tree_harvest(tree_cell, candidate.to_dict()):
		last_interaction_message = "Дерево недоступно или сохранение не удалось"
		return false
	if not inventory_state.load_dict(candidate.to_dict()):
		push_error("INVENTORY_TRANSACTION_FAILED: committed wood inventory could not be applied in memory.")
		return false
	last_interaction_message = "Получено: древесина ×3"
	play_interaction_animation("chop")
	return true


func interact_with_terrain_cell(cell: Vector2i) -> bool:
	var world := get_parent()
	if world == null or not world.has_method("can_dig_terrain_cell") or not world.has_method("commit_terrain_dig"):
		last_interaction_message = "Копание недоступно"
		return false
	if not bool(world.call("can_dig_terrain_cell", cell)):
		last_interaction_message = "Здесь нельзя копать"
		return false
	var candidate := _copy_inventory_state()
	if candidate == null or not candidate.can_add_item("dirt", 1):
		last_interaction_message = "Нет места для земли"
		return false
	if candidate.add_item("dirt", 1) != 0:
		return false
	if not bool(world.call("commit_terrain_dig", cell, candidate.to_dict())):
		last_interaction_message = "Не удалось выкопать или сохранить землю"
		return false
	if not inventory_state.load_dict(candidate.to_dict()):
		push_error("INVENTORY_TRANSACTION_FAILED: committed dirt inventory could not be applied in memory.")
		return false
	last_interaction_message = "Получено: земля ×1"
	play_interaction_animation("dig")
	return true


func interact_with_rock(resource_id: String) -> bool:
	var world := get_parent()
	if world == null or not world.has_method("commit_rock_harvest") or inventory_state == null:
		return false
	var candidate := _copy_inventory_state()
	if candidate == null or not candidate.can_add_item("stone", 2):
		last_interaction_message = "Нет места для камня"
		return false
	if candidate.add_item("stone", 2) != 0:
		return false
	if not world.commit_rock_harvest(resource_id, candidate.to_dict()):
		last_interaction_message = "Камень недоступен или сохранение не удалось"
		return false
	if not inventory_state.load_dict(candidate.to_dict()):
		push_error("INVENTORY_TRANSACTION_FAILED: committed stone inventory could not be applied in memory.")
		return false
	last_interaction_message = "Получено: камень ×2"
	play_interaction_animation("collect")
	return true


func set_interaction_mode(mode: String, block_id: String = "stone") -> void:
	if not ["move", "place", "remove"].has(mode):
		return
	if not ["stone", "wood", "dirt"].has(block_id):
		return
	interaction_mode = mode
	selected_block_id = block_id
	has_destination = false
	path.clear()


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= 20.0 * delta
	else:
		velocity.y = 0.0

	var active_move_speed := move_speed * (run_speed_multiplier if is_running else 1.0)
	if touch_direction != Vector2.ZERO:
		var camera_right := camera.global_basis.x
		var camera_forward := -camera.global_basis.z
		camera_right.y = 0.0
		camera_forward.y = 0.0
		camera_right = camera_right.normalized()
		camera_forward = camera_forward.normalized()
		var move_direction := (camera_right * touch_direction.x + camera_forward * -touch_direction.y).normalized()
		has_destination = false
		path.clear()
		velocity.x = move_direction.x * active_move_speed
		velocity.z = move_direction.z * active_move_speed
		if move_direction.length_squared() > 0.001:
			$Visual.rotation.y = atan2(move_direction.x, move_direction.z)
	elif has_destination and path_index < path.size():
		var waypoint := path[path_index]
		var offset := waypoint - global_position
		offset.y = 0.0
		if offset.length() <= stop_distance:
			path_index += 1
			if path_index >= path.size():
				has_destination = false
				velocity.x = 0.0
				velocity.z = 0.0
			else:
				waypoint = path[path_index]
				offset = waypoint - global_position
				offset.y = 0.0

		if has_destination and offset.length() > 0.001:
			var direction := offset.normalized()
			velocity.x = direction.x * active_move_speed
			velocity.z = direction.z * active_move_speed
			$Visual.rotation.y = atan2(direction.x, direction.z)
	else:
		velocity.x = move_toward(velocity.x, 0.0, active_move_speed * 4.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, active_move_speed * 4.0 * delta)

	move_and_slide()
	_update_character_animation(delta)

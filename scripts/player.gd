extends CharacterBody3D

const InventoryStateScript = preload("res://scripts/inventory_state.gd")

var inventory_state: RefCounted
@export var move_speed := 4.5
@export var stop_distance := 0.25

var path: PackedVector3Array = PackedVector3Array()
var path_index := 0
var has_destination := false
var interaction_mode := "move"
var selected_block_id := "stone"
var touch_direction := Vector2.ZERO
var last_interaction_message := ""
@onready var camera: Camera3D = $CameraRig/SpringArm3D/Camera3D


func _ready() -> void:
	inventory_state = InventoryStateScript.new()
	var shape := CapsuleShape3D.new()
	shape.radius = 0.35
	shape.height = 1.8
	$CollisionShape3D.shape = shape


func reset_inventory_state() -> void:
	inventory_state = InventoryStateScript.new()


func reset_navigation() -> void:
	path.clear()
	path_index = 0
	has_destination = false
	touch_direction = Vector2.ZERO
	velocity.x = 0.0
	velocity.z = 0.0


func set_touch_direction(direction: Vector2, pressed: bool) -> void:
	if pressed:
		touch_direction = direction.normalized()
		has_destination = false
		path.clear()
	else:
		# Each button release is followed by the UI sending the combined
		# remaining direction, so a held perpendicular key remains active.
		touch_direction = direction.normalized()


func _unhandled_input(event: InputEvent) -> void:
	var point := Vector2.ZERO
	var pressed := false
	if event is InputEventScreenTouch and event.pressed:
		point = event.position
		pressed = true
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		point = event.position
		pressed = true
	if pressed and touch_direction == Vector2.ZERO:
		_choose_ground_point(point)


func set_interaction_mode(mode: String, block_id: String = "stone") -> void:
	if not ["move", "place", "remove"].has(mode):
		return
	if not ["stone", "wood", "dirt"].has(block_id):
		return
	interaction_mode = mode
	selected_block_id = block_id
	has_destination = false
	path.clear()


func _choose_ground_point(point: Vector2) -> void:
	var origin := camera.project_ray_origin(point)
	var end := origin + camera.project_ray_normal(point) * 500.0
	var query := PhysicsRayQueryParameters3D.create(origin, end)
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return
	_handle_world_hit(hit)


func _handle_world_hit(hit: Dictionary) -> void:
	if hit.is_empty():
		return

	var collider: Object = hit.get("collider")
	if collider == null:
		return
	var world := get_parent()

	if interaction_mode == "place":
		if collider is Node and collider.is_in_group("terrain_ground"):
			var hit_position: Vector3 = hit.get("position", Vector3.ZERO)
			var block_cell := Vector3i(
				floori(hit_position.x),
				ceili(hit_position.y - 0.001),
				floori(hit_position.z)
			)
			world.place_block(block_cell, selected_block_id)
		return

	if interaction_mode == "remove":
		if collider is Node and collider.has_meta("placed_block_cell"):
			var block_cell: Vector3i = collider.get_meta("placed_block_cell")
			world.remove_block(block_cell)
		return

	if not collider is Node or not collider.is_in_group("terrain_ground"):
		return
	if not world.has_method("find_path"):
		return

	var hit_position: Vector3 = hit.get("position", Vector3.ZERO)
	var new_path: PackedVector3Array = world.find_path(global_position, hit_position)
	if new_path.is_empty():
		has_destination = false
		path.clear()
		return

	path = new_path
	path_index = 0
	has_destination = true


func interact() -> bool:
	var world := get_parent()
	if world == null or not world.has_method("harvest_nearby_tree"):
		last_interaction_message = "Здесь пока нечего собирать"
		return false
	var forward: Vector3 = -$Visual.global_basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.001:
		forward = Vector3.FORWARD
	var harvested: bool = world.harvest_nearby_tree(global_position, forward.normalized(), 2.8)
	if harvested:
		last_interaction_message = "Дерево срублено"
	else:
		last_interaction_message = "Подойдите ближе к дереву и повернитесь к нему"
	return harvested


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= 20.0 * delta
	else:
		velocity.y = 0.0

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
		velocity.x = move_direction.x * move_speed
		velocity.z = move_direction.z * move_speed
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
			velocity.x = direction.x * move_speed
			velocity.z = direction.z * move_speed
			$Visual.rotation.y = atan2(direction.x, direction.z)
	else:
		velocity.x = move_toward(velocity.x, 0.0, move_speed * 4.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, move_speed * 4.0 * delta)

	move_and_slide()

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


func get_screen_interaction_target(point: Vector2) -> Dictionary:
	var origin := camera.project_ray_origin(point)
	var end := origin + camera.project_ray_normal(point) * 500.0
	var query := PhysicsRayQueryParameters3D.create(origin, end)
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return {}
	var collider: Object = hit.get("collider")
	if collider is Node and collider.is_in_group("harvestable_tree"):
		return {"kind": "tree", "tree_cell": collider.get_meta("tree_cell", Vector2i.ZERO)}
	if collider is Node and collider.is_in_group("terrain_ground"):
		return {"kind": "ground", "position": hit.get("position", Vector3.ZERO)}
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


func place_block_at_target(target: Dictionary) -> bool:
	if String(target.get("kind", "")) != "ground" or interaction_mode != "place":
		return false
	var hit_position: Vector3 = target.get("position", Vector3.ZERO)
	var block_cell := Vector3i(floori(hit_position.x), ceili(hit_position.y - 0.001), floori(hit_position.z))
	return get_parent().place_block(block_cell, selected_block_id)


func interact_with_tree(tree_cell: Vector2i) -> bool:
	var world := get_parent()
	if world == null or not world.has_method("harvest_tree_at"):
		return false
	return world.harvest_tree_at(tree_cell)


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

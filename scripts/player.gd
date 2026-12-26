extends CharacterBody3D

@export var move_speed := 4.5
@export var stop_distance := 0.25

var path: PackedVector3Array = PackedVector3Array()
var path_index := 0
var has_destination := false
@onready var camera: Camera3D = $CameraRig/SpringArm3D/Camera3D


func _ready() -> void:
	var shape := CapsuleShape3D.new()
	shape.radius = 0.35
	shape.height = 1.8
	$CollisionShape3D.shape = shape


func _unhandled_input(event: InputEvent) -> void:
	var point := Vector2.ZERO
	var pressed := false
	if event is InputEventScreenTouch and event.pressed:
		point = event.position
		pressed = true
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		point = event.position
		pressed = true
	if pressed:
		_choose_ground_point(point)


func _choose_ground_point(point: Vector2) -> void:
	var origin := camera.project_ray_origin(point)
	var end := origin + camera.project_ray_normal(point) * 500.0
	var query := PhysicsRayQueryParameters3D.create(origin, end)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or not hit.collider.is_in_group("terrain_ground"):
		return

	var world := get_parent()
	if not world.has_method("find_path"):
		return

	var new_path: PackedVector3Array = world.find_path(global_position, hit.position)
	if new_path.is_empty():
		has_destination = false
		path.clear()
		return

	path = new_path
	path_index = 0
	has_destination = true


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= 20.0 * delta
	else:
		velocity.y = 0.0

	if has_destination and path_index < path.size():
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
		velocity.x = move_toward(velocity.x, 0.0, move_speed)
		velocity.z = move_toward(velocity.z, 0.0, move_speed)

	move_and_slide()

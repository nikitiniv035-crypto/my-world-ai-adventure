extends Node3D

@export var pitch_degrees := -12.0
@export_range(0.001, 0.03, 0.001) var drag_sensitivity := 0.006
@export_range(-80.0, -5.0, 1.0) var minimum_pitch_degrees := -55.0
@export_range(5.0, 80.0, 1.0) var maximum_pitch_degrees := 22.0

var _drag_active := false
var _last_pointer_position := Vector2.ZERO


func _ready() -> void:
	rotation_degrees.x = pitch_degrees


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_drag_active = true
			_last_pointer_position = event.position
		else:
			_drag_active = false
	elif event is InputEventScreenDrag and _drag_active:
		_rotate_from_drag(event.relative)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_drag_active = event.pressed
		_last_pointer_position = event.position
	elif event is InputEventMouseMotion and _drag_active:
		_rotate_from_drag(event.relative)


func _rotate_from_drag(relative_motion: Vector2) -> void:
	if relative_motion.length_squared() < 0.01:
		return
	rotation.y -= relative_motion.x * drag_sensitivity
	rotation.x = clampf(
		rotation.x - relative_motion.y * drag_sensitivity,
		deg_to_rad(minimum_pitch_degrees),
		deg_to_rad(maximum_pitch_degrees)
	)

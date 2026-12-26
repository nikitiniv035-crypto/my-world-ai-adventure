extends Node3D

@export var pitch_degrees := -12.0

func _ready() -> void:
    rotation_degrees.x = pitch_degrees

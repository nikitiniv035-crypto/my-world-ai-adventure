extends SceneTree

func _initialize() -> void:
	call_deferred("_run_tests")


func _run_tests() -> void:
	var packed_scene := load("res://scenes/main.tscn") as PackedScene
	if packed_scene == null:
		_fail("Main scene could not be loaded.")
		return

	var main_scene := packed_scene.instantiate()
	root.add_child(main_scene)
	await process_frame

	var chunks := main_scene.get_node_or_null("Chunks") as Node3D
	if chunks == null:
		_fail("World did not create the Chunks container.")
		return
	if chunks.get_child_count() != 9:
		_fail("Expected 9 chunks, got %d." % chunks.get_child_count())
		return

	for chunk in chunks.get_children():
		if not chunk is StaticBody3D:
			_fail("A terrain chunk is not a StaticBody3D.")
			return

		var terrain_mesh := chunk.get_node_or_null("TerrainMesh") as MeshInstance3D
		if terrain_mesh == null or terrain_mesh.mesh == null:
			_fail("A terrain chunk has no render mesh.")
			return
		if terrain_mesh.mesh.get_surface_count() != 1:
			_fail("A terrain chunk must contain exactly one merged mesh surface.")
			return

		var collision := chunk.get_node_or_null("CollisionShape3D") as CollisionShape3D
		if collision == null or collision.shape == null:
			_fail("A terrain chunk has no collision shape.")
			return

	print("SMOKE_TEST_OK: 9 chunks; merged mesh and collision exist for every chunk.")
	quit(0)


func _fail(message: String) -> void:
	push_error("SMOKE_TEST_FAILED: " + message)
	quit(1)

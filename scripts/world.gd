extends Node3D

const SaveManager = preload("res://scripts/game_save_manager.gd")
const VillageBuilderScript = preload("res://scripts/village_builder.gd")
const TerrainCellMeshBuilder = preload("res://scripts/terrain_cell_mesh_builder.gd")

const WORLD_SIZE := 256
@export var world_seed: int = 20261226
const CHUNK_SIZE := 16
const LOAD_RADIUS := 1
const TERRAIN_HEIGHT := 2.0
const TERRAIN_AMPLITUDE := 1.4
const MAX_WALKABLE_STEP := 0.65
const CHUNK_COUNT := WORLD_SIZE / CHUNK_SIZE
const MIN_CHUNK := -CHUNK_COUNT / 2
const MAX_CHUNK := MIN_CHUNK + CHUNK_COUNT - 1
const MAX_PATH_EXPANSIONS := 8192
const WORLD_DELTA_SCHEMA := 1

@export var world_id := "world_001"
var height_overrides: Dictionary = {}
var placed_blocks: Dictionary = {}
var removed_obstacles: Dictionary = {}
var removed_terrain_cells: Dictionary = {}
var removed_resources: Dictionary = {}
var npc_states: Dictionary = {}
var village_object_states: Dictionary = {}

const NEIGHBORS := [
	Vector2i(1, 0), Vector2i(-1, 0),
	Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(1, -1),
	Vector2i(-1, 1), Vector2i(-1, -1)
]

var ground_material: StandardMaterial3D
var terrain_noise: FastNoiseLite
var chunks_root: Node3D
var village_root: Node3D
var player: Node3D
var loaded_chunks: Dictionary = {}
var current_center := Vector2i(99999, 99999)
var _world_initialized := false
var _autosave_elapsed := 0.0
const AUTOSAVE_INTERVAL := 30.0


func _ready() -> void:
	ground_material = StandardMaterial3D.new()
	ground_material.vertex_color_use_as_albedo = true
	ground_material.roughness = 1.0

	terrain_noise = FastNoiseLite.new()
	terrain_noise.seed = world_seed
	terrain_noise.frequency = 0.035
	terrain_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	terrain_noise.fractal_octaves = 3

	chunks_root = Node3D.new()
	chunks_root.name = "Chunks"
	add_child(chunks_root)
	player = get_node_or_null("Player") as Node3D
	_load_world_delta()

	_update_chunks(Vector2i.ZERO)
	current_center = Vector2i.ZERO
	_rebuild_village()
	_world_initialized = true
	_restore_player_state()


func activate_world(selected_world_id: String, selected_world_seed: int) -> bool:
	if selected_world_id.is_empty() or selected_world_seed < 0:
		return false
	if selected_world_id == world_id and selected_world_seed == world_seed:
		return true
	if _world_initialized and (not _save_player_state() or not save_all_villager_states()):
		push_error("WORLD_SWITCH_ABORTED: could not save current player or villager state.")
		return false

	world_id = selected_world_id
	world_seed = selected_world_seed
	height_overrides.clear()
	placed_blocks.clear()
	removed_obstacles.clear()
	removed_terrain_cells.clear()
	removed_resources.clear()
	npc_states.clear()
	village_object_states.clear()
	terrain_noise.seed = world_seed
	for chunk in chunks_root.get_children():
		chunks_root.remove_child(chunk)
		chunk.queue_free()
	loaded_chunks.clear()
	current_center = Vector2i(99999, 99999)
	if not _load_world_delta():
		return false
	if player != null:
		player.global_position = Vector3(0, 3, 0)
		if player.has_method("reset_navigation"):
			player.reset_navigation()
		if player.has_method("reset_inventory_state"):
			player.reset_inventory_state()
	_update_chunks(Vector2i.ZERO)
	current_center = Vector2i.ZERO
	_rebuild_village()
	_restore_player_state()
	_autosave_elapsed = 0.0
	return true


func _process(delta: float) -> void:
	if player == null:
		return
	_autosave_elapsed += delta
	if _autosave_elapsed >= AUTOSAVE_INTERVAL:
		_autosave_elapsed = 0.0
		_save_player_state()
		save_all_villager_states()

	var center := Vector2i(
		floori(player.global_position.x / CHUNK_SIZE),
		floori(player.global_position.z / CHUNK_SIZE)
	)
	if center != current_center:
		current_center = center
		_update_chunks(center)


func _player_state_payload() -> Dictionary:
	if player == null or not is_instance_valid(player) or not player.is_inside_tree():
		return {}
	var state := {
		"player_position": [
			player.global_position.x,
			player.global_position.y,
			player.global_position.z
		]
	}
	if player.inventory_state != null and player.inventory_state.has_method("to_dict"):
		state["inventory"] = player.inventory_state.to_dict()
	return state


func _save_player_state() -> bool:
	if player == null or not is_instance_valid(player) or not player.is_inside_tree():
		return false
	return SaveManager.save_world_state(world_id, world_seed, _player_state_payload())


func _restore_player_state() -> void:
	if player == null or not is_instance_valid(player) or not player.is_inside_tree():
		return
	var state := SaveManager.load_world_state(world_id, world_seed)
	var position: Variant = state.get("player_position", null)
	if position is Array and position.size() == 3:
		player.global_position = Vector3(
			float(position[0]), float(position[1]), float(position[2])
		)
		if player.has_method("reset_navigation"):
			player.reset_navigation()
	var inventory_data: Variant = state.get("inventory", null)
	if inventory_data is Dictionary and player.inventory_state != null and player.inventory_state.has_method("load_dict"):
		if not player.inventory_state.load_dict(inventory_data):
			push_warning("PLAYER_INVENTORY_RESTORE_REJECTED: saved inventory does not match the active inventory configuration.")


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		if _world_initialized and player != null and is_instance_valid(player) and player.is_inside_tree():
			_save_player_state()


func _update_chunks(center: Vector2i) -> void:
	var wanted_chunks: Dictionary = {}

	for chunk_z in range(center.y - LOAD_RADIUS, center.y + LOAD_RADIUS + 1):
		for chunk_x in range(center.x - LOAD_RADIUS, center.x + LOAD_RADIUS + 1):
			if chunk_x < MIN_CHUNK or chunk_x > MAX_CHUNK:
				continue
			if chunk_z < MIN_CHUNK or chunk_z > MAX_CHUNK:
				continue

			var key := Vector2i(chunk_x, chunk_z)
			wanted_chunks[key] = true
			if not loaded_chunks.has(key):
				var created_chunk: StaticBody3D = _create_chunk(chunks_root, chunk_x, chunk_z)
				if created_chunk != null:
					loaded_chunks[key] = created_chunk

	for key in loaded_chunks.keys():
		if not wanted_chunks.has(key):
			var old_chunk := loaded_chunks[key] as Node
			if is_instance_valid(old_chunk):
				old_chunk.queue_free()
			loaded_chunks.erase(key)


func _rebuild_village() -> void:
	if is_instance_valid(village_root):
		remove_child(village_root)
		village_root.queue_free()
	village_root = VillageBuilderScript.build(self)


func _vertex_height(world_x: int, world_z: int) -> float:
	var override_key := "%d,%d" % [world_x, world_z]
	if height_overrides.has(override_key):
		return float(height_overrides[override_key])

	var noise_value := terrain_noise.get_noise_2d(float(world_x), float(world_z))
	var distance_from_start := maxf(absf(float(world_x)), absf(float(world_z)))
	var blend := clampf((distance_from_start - 24.0) / 12.0, 0.0, 1.0)
	blend = blend * blend * (3.0 - 2.0 * blend)
	return TERRAIN_HEIGHT + noise_value * TERRAIN_AMPLITUDE * blend


func _cell_height(cell: Vector2i) -> float:
	var h00 := _vertex_height(cell.x, cell.y)
	var h10 := _vertex_height(cell.x + 1, cell.y)
	var h01 := _vertex_height(cell.x, cell.y + 1)
	var h11 := _vertex_height(cell.x + 1, cell.y + 1)
	return (h00 + h10 + h01 + h11) * 0.25


func _create_chunk(parent: Node3D, chunk_x: int, chunk_z: int) -> StaticBody3D:
	var origin_x := chunk_x * CHUNK_SIZE
	var origin_z := chunk_z * CHUNK_SIZE
	var use_cell_mesh := _chunk_requires_terrain_cell_mesh(chunk_x, chunk_z)
	var chunk_mesh: ArrayMesh
	var terrain_shape: Shape3D
	var collision_offset := Vector3(CHUNK_SIZE * 0.5, 0.0, CHUNK_SIZE * 0.5)

	if use_cell_mesh:
		var heights := PackedFloat32Array()
		for z in range(CHUNK_SIZE + 1):
			for x in range(CHUNK_SIZE + 1):
				heights.append(_vertex_height(origin_x + x, origin_z + z))
		var built := TerrainCellMeshBuilder.build_chunk(
			CHUNK_SIZE,
			Vector2i(origin_x, origin_z),
			heights,
			removed_terrain_cells,
			ground_material,
			Vector2i(MIN_CHUNK * CHUNK_SIZE, MIN_CHUNK * CHUNK_SIZE),
			Vector2i((MAX_CHUNK + 1) * CHUNK_SIZE, (MAX_CHUNK + 1) * CHUNK_SIZE)
		)
		if built.is_empty():
			push_error("TERRAIN_CHUNK_BUILD_FAILED: could not build modified chunk (%d,%d)." % [chunk_x, chunk_z])
			return null
		chunk_mesh = built["mesh"] as ArrayMesh
		terrain_shape = built["collision"] as ConcavePolygonShape3D
		collision_offset = Vector3.ZERO
	else:
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		for z in range(CHUNK_SIZE):
			for x in range(CHUNK_SIZE):
				var world_x := origin_x + x
				var world_z := origin_z + z
				var hash_value := absi(world_x * 17 + world_z * 31 + world_seed) % 9
				var tint := 0.94 + float(hash_value) * 0.01
				var grass := Color(0.27 * tint, 0.56 * tint, 0.23 * tint)

				var h00 := _vertex_height(world_x, world_z)
				var h01 := _vertex_height(world_x, world_z + 1)
				var h11 := _vertex_height(world_x + 1, world_z + 1)
				var h10 := _vertex_height(world_x + 1, world_z)

				var a := Vector3(x, h00, z)
				var b := Vector3(x, h01, z + 1)
				var cc := Vector3(x + 1, h11, z + 1)
				var d := Vector3(x + 1, h10, z)
				_add_quad(surface, a, b, cc, d, Vector3.UP, grass)

				if chunk_x == MIN_CHUNK and x == 0:
					_add_quad(surface,
						Vector3(x, 0, z + 1), b, a, Vector3(x, 0, z),
						Vector3.LEFT, Color(0.39, 0.25, 0.14))
				if chunk_x == MAX_CHUNK and x == CHUNK_SIZE - 1:
					_add_quad(surface,
						Vector3(x + 1, 0, z), d, cc, Vector3(x + 1, 0, z + 1),
						Vector3.RIGHT, Color(0.39, 0.25, 0.14))
				if chunk_z == MIN_CHUNK and z == 0:
					_add_quad(surface,
						Vector3(x + 1, 0, z), Vector3(x, 0, z), a, d,
						Vector3.FORWARD, Color(0.39, 0.25, 0.14))
				if chunk_z == MAX_CHUNK and z == CHUNK_SIZE - 1:
					_add_quad(surface,
						Vector3(x, 0, z + 1), Vector3(x + 1, 0, z + 1), cc, b,
						Vector3.BACK, Color(0.39, 0.25, 0.14))

		chunk_mesh = surface.commit()
		chunk_mesh.surface_set_material(0, ground_material)
		var heightmap := HeightMapShape3D.new()
		heightmap.map_width = CHUNK_SIZE + 1
		heightmap.map_depth = CHUNK_SIZE + 1
		var height_data := PackedFloat32Array()
		for z in range(CHUNK_SIZE + 1):
			for x in range(CHUNK_SIZE + 1):
				height_data.append(_vertex_height(origin_x + x, origin_z + z))
		heightmap.map_data = height_data
		terrain_shape = heightmap

	var ground := StaticBody3D.new()
	ground.name = "Ground"
	ground.add_to_group("terrain_ground")
	ground.position = Vector3(origin_x, 0, origin_z)
	parent.add_child(ground)

	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = "TerrainMesh"
	mesh_instance.mesh = chunk_mesh
	ground.add_child(mesh_instance)

	var collision := CollisionShape3D.new()
	collision.name = "CollisionShape3D"
	collision.shape = terrain_shape
	collision.position = collision_offset
	ground.add_child(collision)

	for z in range(CHUNK_SIZE):
		for x in range(CHUNK_SIZE):
			var cell := Vector2i(origin_x + x, origin_z + z)
			if _is_generated_tree_cell(cell):
				_create_tree(ground, x, z, cell)

	for block_key in placed_blocks.keys():
		var parts: PackedStringArray = String(block_key).split(",")
		if parts.size() != 3:
			continue
		var block_cell := Vector3i(int(parts[0]), int(parts[1]), int(parts[2]))
		if floori(float(block_cell.x) / CHUNK_SIZE) == chunk_x and floori(float(block_cell.z) / CHUNK_SIZE) == chunk_z:
			_create_placed_block(ground, block_cell, String(placed_blocks[block_key]), origin_x, origin_z)

	return ground


func _terrain_chunk_coordinates(cell: Vector2i) -> Vector2i:
	return Vector2i(
		floori(float(cell.x) / CHUNK_SIZE),
		floori(float(cell.y) / CHUNK_SIZE)
	)


func _terrain_affected_chunk_coordinates(cell: Vector2i) -> Array[Vector2i]:
	var center := _terrain_chunk_coordinates(cell)
	var local_x := cell.x - center.x * CHUNK_SIZE
	var local_z := cell.y - center.y * CHUNK_SIZE
	var result: Array[Vector2i] = [center]
	if local_x == 0:
		result.append(center + Vector2i(-1, 0))
	elif local_x == CHUNK_SIZE - 1:
		result.append(center + Vector2i(1, 0))
	if local_z == 0:
		result.append(center + Vector2i(0, -1))
	elif local_z == CHUNK_SIZE - 1:
		result.append(center + Vector2i(0, 1))
	return result


func _build_terrain_chunk_geometry(chunk_coords: Vector2i, removed_snapshot: Dictionary) -> Dictionary:
	var origin_x := chunk_coords.x * CHUNK_SIZE
	var origin_z := chunk_coords.y * CHUNK_SIZE
	var heights := PackedFloat32Array()
	for z in range(CHUNK_SIZE + 1):
		for x in range(CHUNK_SIZE + 1):
			heights.append(_vertex_height(origin_x + x, origin_z + z))
	return TerrainCellMeshBuilder.build_chunk(
		CHUNK_SIZE,
		Vector2i(origin_x, origin_z),
		heights,
		removed_snapshot,
		ground_material,
		Vector2i(MIN_CHUNK * CHUNK_SIZE, MIN_CHUNK * CHUNK_SIZE),
		Vector2i((MAX_CHUNK + 1) * CHUNK_SIZE, (MAX_CHUNK + 1) * CHUNK_SIZE)
	)


func can_dig_terrain_cell(cell: Vector2i) -> bool:
	if not _is_inside_world(cell):
		return false
	if removed_terrain_cells.has(_obstacle_key(cell)):
		return false
	if _is_obstacle_cell(cell):
		return false
	return _cell_height(cell) > TerrainCellMeshBuilder.BOTTOM_Y + 0.1


func _chunk_requires_terrain_cell_mesh(chunk_x: int, chunk_z: int) -> bool:
	var origin_x := chunk_x * CHUNK_SIZE
	var origin_z := chunk_z * CHUNK_SIZE
	for z in range(origin_z - 1, origin_z + CHUNK_SIZE + 1):
		for x in range(origin_x - 1, origin_x + CHUNK_SIZE + 1):
			if removed_terrain_cells.has(_obstacle_key(Vector2i(x, z))):
				return true
	return false



func _world_delta_path() -> String:
	var safe_id := world_id.replace("/", "_").replace("\\", "_").replace("..", "_")
	return "user://worlds/%s/world_delta.json" % safe_id


func _load_world_delta() -> bool:
	if not SaveManager.recover_world_transaction(world_id, world_seed):
		return false
	var path := _world_delta_path()
	var backup_path := path + ".bak"
	if not FileAccess.file_exists(path) and FileAccess.file_exists(backup_path):
		var restore_error := DirAccess.rename_absolute(
			ProjectSettings.globalize_path(backup_path),
			ProjectSettings.globalize_path(path)
		)
		if restore_error != OK:
			push_error("WORLD_DELTA_RECOVERY_FAILED: %s" % error_string(restore_error))
			return false
	if not FileAccess.file_exists(path):
		return true

	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("WORLD_DELTA_LOAD_FAILED: could not open %s" % path)
		return false

	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not parsed is Dictionary:
		push_error("WORLD_DELTA_LOAD_FAILED: invalid JSON object in %s" % path)
		return false

	var data: Dictionary = parsed
	if int(data.get("schema_version", 0)) != WORLD_DELTA_SCHEMA:
		push_error("WORLD_DELTA_LOAD_FAILED: unsupported schema version.")
		return false
	if int(data.get("world_seed", -1)) != world_seed:
		push_error("WORLD_DELTA_LOAD_FAILED: World Seed mismatch; refusing to apply edits.")
		return false

	var overrides: Variant = data.get("height_overrides", {})
	var blocks: Variant = data.get("placed_blocks", {})
	var removed: Variant = data.get("removed_obstacles", {})
	var resources: Variant = data.get("removed_resources", {})
	var terrain_cells: Variant = data.get("removed_terrain_cells", {})
	var saved_npcs: Variant = data.get("npc_states", {})
	var saved_objects: Variant = data.get("village_object_states", {})
	if not overrides is Dictionary or not blocks is Dictionary or not removed is Dictionary or not resources is Dictionary or not terrain_cells is Dictionary or not saved_npcs is Dictionary or not saved_objects is Dictionary:
		push_error("WORLD_DELTA_LOAD_FAILED: delta sections must be objects.")
		return false

	height_overrides = overrides
	placed_blocks = blocks
	removed_obstacles = removed
	removed_resources = resources
	removed_terrain_cells = terrain_cells
	npc_states = saved_npcs
	village_object_states = saved_objects
	return true


func _save_world_delta() -> bool:
	var path := _world_delta_path()
	var absolute_directory := ProjectSettings.globalize_path(path.get_base_dir())
	var directory_error := DirAccess.make_dir_recursive_absolute(absolute_directory)
	if directory_error != OK:
		push_error("WORLD_DELTA_SAVE_FAILED: could not create save directory (%s)." % error_string(directory_error))
		return false

	var data := {
		"schema_version": WORLD_DELTA_SCHEMA,
		"world_seed": world_seed,
		"height_overrides": height_overrides,
		"placed_blocks": placed_blocks,
		"removed_obstacles": removed_obstacles,
		"removed_resources": removed_resources,
		"removed_terrain_cells": removed_terrain_cells,
		"npc_states": npc_states,
		"village_object_states": village_object_states
	}
	var content := JSON.stringify(data, "\t")
	var temporary_path := path + ".tmp"
	var backup_path := path + ".bak"
	var temporary_file := FileAccess.open(temporary_path, FileAccess.WRITE)
	if temporary_file == null:
		push_error("WORLD_DELTA_SAVE_FAILED: could not open temporary file.")
		return false
	temporary_file.store_string(content)
	temporary_file.flush()
	temporary_file.close()

	if FileAccess.file_exists(path):
		if FileAccess.file_exists(backup_path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(backup_path))
		var backup_error := DirAccess.rename_absolute(
			ProjectSettings.globalize_path(path),
			ProjectSettings.globalize_path(backup_path)
		)
		if backup_error != OK:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary_path))
			push_error("WORLD_DELTA_SAVE_FAILED: could not create backup (%s)." % error_string(backup_error))
			return false

	var promote_error := DirAccess.rename_absolute(
		ProjectSettings.globalize_path(temporary_path),
		ProjectSettings.globalize_path(path)
	)
	if promote_error != OK:
		if FileAccess.file_exists(backup_path):
			DirAccess.rename_absolute(
				ProjectSettings.globalize_path(backup_path),
				ProjectSettings.globalize_path(path)
			)
		push_error("WORLD_DELTA_SAVE_FAILED: could not promote temporary file (%s)." % error_string(promote_error))
		return false

	if FileAccess.file_exists(backup_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(backup_path))
	return true


func _world_delta_snapshot() -> Dictionary:
	return {
		"schema_version": WORLD_DELTA_SCHEMA,
		"world_seed": world_seed,
		"height_overrides": height_overrides.duplicate(true),
		"placed_blocks": placed_blocks.duplicate(true),
		"removed_obstacles": removed_obstacles.duplicate(true),
		"removed_resources": removed_resources.duplicate(true),
		"removed_terrain_cells": removed_terrain_cells.duplicate(true),
		"npc_states": npc_states.duplicate(true),
		"village_object_states": village_object_states.duplicate(true)
	}


func _commit_inventory_transaction(delta_snapshot: Dictionary, inventory_snapshot: Dictionary) -> bool:
	if player == null or not is_instance_valid(player) or not player.is_inside_tree():
		return false
	var player_state := _player_state_payload()
	if player_state.is_empty():
		return false
	player_state["inventory"] = inventory_snapshot.duplicate(true)
	return SaveManager.commit_world_transaction(world_id, world_seed, delta_snapshot, player_state)


func set_terrain_vertex_height(vertex: Vector2i, height: float) -> bool:
	var min_vertex := MIN_CHUNK * CHUNK_SIZE
	var max_vertex := (MAX_CHUNK + 1) * CHUNK_SIZE
	if vertex.x < min_vertex or vertex.x > max_vertex:
		return false
	if vertex.y < min_vertex or vertex.y > max_vertex:
		return false

	var key := "%d,%d" % [vertex.x, vertex.y]
	var previous_value: Variant = height_overrides.get(key, null)
	height_overrides[key] = clampf(height, 0.0, 20.0)
	if not _save_world_delta():
		if previous_value == null:
			height_overrides.erase(key)
		else:
			height_overrides[key] = previous_value
		return false

	_rebuild_loaded_chunks()
	return true


func _rebuild_loaded_chunks() -> void:
	for chunk in loaded_chunks.values():
		if is_instance_valid(chunk):
			chunk.queue_free()
	loaded_chunks.clear()
	_update_chunks(current_center)


func _obstacle_key(cell: Vector2i) -> String:
	return "%d,%d" % [cell.x, cell.y]


func _block_key(cell: Vector3i) -> String:
	return "%d,%d,%d" % [cell.x, cell.y, cell.z]


func _is_generated_tree_cell(cell: Vector2i) -> bool:
	if removed_obstacles.has(_obstacle_key(cell)):
		return false
	if cell == Vector2i(4, 0):
		return true
	if maxi(absi(cell.x), absi(cell.y)) <= 24:
		return false
	if absi(cell.x) < 3 and absi(cell.y) < 3:
		return false
	var hash_value := absi(cell.x * 73856093 + cell.y * 19349663 + world_seed)
	return hash_value % 127 == 0


func _is_navigation_blocked_cell(cell: Vector2i) -> bool:
	return removed_terrain_cells.has(_obstacle_key(cell)) or _is_obstacle_cell(cell)


func _is_obstacle_cell(cell: Vector2i) -> bool:
	if _is_village_building_cell(cell):
		return true
	if _is_generated_tree_cell(cell):
		return true
	var ground_y := floori(_cell_height(cell))
	return (
		placed_blocks.has(_block_key(Vector3i(cell.x, ground_y, cell.y)))
		or placed_blocks.has(_block_key(Vector3i(cell.x, ground_y + 1, cell.y)))
	)

 


func get_villager_state(npc_id: String) -> Dictionary:
	var value: Variant = npc_states.get(npc_id, {})
	return value.duplicate(true) if value is Dictionary else {}


func save_villager_state(npc_id: String, state: Dictionary) -> bool:
	if npc_id.is_empty() or state.is_empty():
		return false
	var had_previous := npc_states.has(npc_id)
	var previous: Variant = npc_states.get(npc_id, null)
	npc_states[npc_id] = state.duplicate(true)
	if not _save_world_delta():
		if had_previous:
			npc_states[npc_id] = previous
		else:
			npc_states.erase(npc_id)
		return false
	return true


func save_all_villager_states() -> bool:
	if not is_instance_valid(village_root):
		return false
	var snapshot: Dictionary = {}
	for villager_node in get_tree().get_nodes_in_group("villager_npc"):
		if villager_node.get_parent() != village_root or not villager_node.has_method("get_persistent_state"):
			continue
		var npc_id := String(villager_node.get("npc_id"))
		var state: Variant = villager_node.call("get_persistent_state")
		if not npc_id.is_empty() and state is Dictionary:
			snapshot[npc_id] = state
	var previous := npc_states.duplicate(true)
	npc_states = snapshot
	if not _save_world_delta():
		npc_states = previous
		return false
	return true


func get_village_object_info(interaction_id: String) -> Dictionary:
	var records := {
		"house_northwest": {"title": "Жилой дом", "description": "Жилой дом деревни."},
		"house_north": {"title": "Жилой дом", "description": "Жилой дом деревни."},
		"workshop": {"title": "Мастерская", "description": "Рабочее помещение плотника."},
		"house_southwest": {"title": "Жилой дом", "description": "Жилой дом деревни."},
		"storehouse": {"title": "Склад", "description": "Место хранения материалов."},
		"house_south": {"title": "Жилой дом", "description": "Жилой дом деревни."},
		"well": {"title": "Колодец", "description": "Центральный колодец деревни."},
		"farm_plot": {"title": "Фермерский участок", "description": "Грядки с посевами. Здесь выращивают продукты для деревни."},
		"bench_west": {"title": "Скамья", "description": "Место отдыха на площади."},
		"bench_east": {"title": "Скамья", "description": "Место отдыха на площади."}
	}
	var value: Variant = records.get(interaction_id, null)
	return value.duplicate(true) if value is Dictionary else {}



func get_village_object_state(object_id: String) -> Dictionary:
	var value: Variant = village_object_states.get(object_id, {})
	return value.duplicate(true) if value is Dictionary else {}


func save_village_object_state(object_id: String, state: Dictionary) -> bool:
	if object_id.is_empty() or object_id.length() > 64:
		return false
	var had_previous := village_object_states.has(object_id)
	var previous: Variant = village_object_states.get(object_id, null)
	village_object_states[object_id] = state.duplicate(true)
	if not _save_world_delta():
		if had_previous:
			village_object_states[object_id] = previous
		else:
			village_object_states.erase(object_id)
		return false
	return true


func _is_village_building_cell(cell: Vector2i) -> bool:
	var building_centers: Array[Vector2i] = [
		Vector2i(-11, -11), Vector2i(0, -16), Vector2i(11, -11),
		Vector2i(-11, 11), Vector2i(11, 11), Vector2i(0, 17)
	]
	for center in building_centers:
		if absi(cell.x - center.x) <= 3 and absi(cell.y - center.y) <= 3:
			return true
	return false


func _create_placed_block(
	parent: Node3D,
	cell: Vector3i,
	block_id: String,
	origin_x: int,
	origin_z: int
) -> void:
	var body := StaticBody3D.new()
	body.name = "PlacedBlock_%d_%d_%d" % [cell.x, cell.y, cell.z]
	body.set_meta("placed_block_cell", cell)
	body.position = Vector3(cell.x - origin_x, cell.y, cell.z - origin_z)
	parent.add_child(body)

	var material := StandardMaterial3D.new()
	match block_id:
		"stone":
			material.albedo_color = Color(0.43, 0.45, 0.48)
		"wood":
			material.albedo_color = Color(0.48, 0.30, 0.16)
		"dirt":
			material.albedo_color = Color(0.35, 0.23, 0.14)
		_:
			material.albedo_color = Color(0.65, 0.1, 0.65)

	var block_mesh := BoxMesh.new()
	block_mesh.size = Vector3.ONE
	block_mesh.material = material
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = "BlockMesh"
	mesh_instance.mesh = block_mesh
	mesh_instance.position = Vector3(0.5, 0.5, 0.5)
	body.add_child(mesh_instance)

	var block_shape := BoxShape3D.new()
	block_shape.size = Vector3.ONE
	var collision := CollisionShape3D.new()
	collision.name = "CollisionShape3D"
	collision.shape = block_shape
	collision.position = Vector3(0.5, 0.5, 0.5)
	body.add_child(collision)


func can_place_block(cell: Vector3i, block_id: String) -> bool:
	if not _is_inside_world(Vector2i(cell.x, cell.z)):
		return false
	if cell.y < -4 or cell.y > 16:
		return false
	if not ["stone", "wood", "dirt"].has(block_id):
		return false
	if placed_blocks.has(_block_key(cell)):
		return false
	if _is_obstacle_cell(Vector2i(cell.x, cell.z)):
		return false
	return true


func place_block(cell: Vector3i, block_id: String) -> bool:
	if not can_place_block(cell, block_id):
		return false

	var key := _block_key(cell)
	var previous: Variant = placed_blocks.get(key, null)
	placed_blocks[key] = block_id
	if not _save_world_delta():
		if previous == null:
			placed_blocks.erase(key)
		else:
			placed_blocks[key] = previous
		return false
	_rebuild_loaded_chunks()
	return true


func remove_block(cell: Vector3i) -> bool:
	var key := _block_key(cell)
	if not placed_blocks.has(key):
		return false
	var previous: Variant = placed_blocks[key]
	placed_blocks.erase(key)
	if not _save_world_delta():
		placed_blocks[key] = previous
		return false
	_rebuild_loaded_chunks()
	return true


func harvest_rock_at(resource_id: String) -> bool:
	if resource_id.is_empty() or removed_resources.has(resource_id):
		return false
	removed_resources[resource_id] = true
	if not _save_world_delta():
		removed_resources.erase(resource_id)
		return false
	if is_instance_valid(village_root):
		var rock := village_root.get_node_or_null("Rock_" + resource_id)
		if rock != null:
			rock.queue_free()
	return true


func commit_terrain_dig(cell: Vector2i, inventory_snapshot: Dictionary) -> bool:
	if not can_dig_terrain_cell(cell):
		return false
	var next_removed := removed_terrain_cells.duplicate(true)
	next_removed[_obstacle_key(cell)] = true
	var next_delta := _world_delta_snapshot()
	next_delta["removed_terrain_cells"] = next_removed

	var prepared_chunks: Dictionary = {}
	var center_chunk := _terrain_chunk_coordinates(cell)
	for chunk_coords in _terrain_affected_chunk_coordinates(cell):
		if not loaded_chunks.has(chunk_coords):
			continue
		var chunk := loaded_chunks[chunk_coords] as StaticBody3D
		if chunk == null or not is_instance_valid(chunk):
			continue
		var terrain_mesh := chunk.get_node_or_null("TerrainMesh") as MeshInstance3D
		var collision := chunk.get_node_or_null("CollisionShape3D") as CollisionShape3D
		if terrain_mesh == null or collision == null:
			return false
		var geometry := _build_terrain_chunk_geometry(chunk_coords, next_removed)
		if geometry.is_empty():
			return false
		prepared_chunks[chunk_coords] = {
			"chunk": chunk,
			"mesh_node": terrain_mesh,
			"collision_node": collision,
			"mesh": geometry["mesh"],
			"collision": geometry["collision"]
		}
	if not prepared_chunks.has(center_chunk):
		return false

	if not _commit_inventory_transaction(next_delta, inventory_snapshot):
		return false

	removed_terrain_cells = next_removed
	if player != null and is_instance_valid(player) and player.has_method("reset_navigation"):
		player.reset_navigation()
	for chunk_coords in prepared_chunks.keys():
		var prepared: Dictionary = prepared_chunks[chunk_coords]
		var chunk := prepared["chunk"] as StaticBody3D
		var mesh_node := prepared["mesh_node"] as MeshInstance3D
		var old_collision := prepared["collision_node"] as CollisionShape3D
		if not is_instance_valid(chunk) or not is_instance_valid(mesh_node) or not is_instance_valid(old_collision):
			push_error("TERRAIN_DIG_APPLY_FAILED: a prepared chunk node disappeared after commit.")
			continue
		mesh_node.mesh = prepared["mesh"] as ArrayMesh
		var replacement_collision := CollisionShape3D.new()
		replacement_collision.name = "CollisionShape3D"
		replacement_collision.shape = prepared["collision"] as ConcavePolygonShape3D
		replacement_collision.position = Vector3.ZERO
		chunk.remove_child(old_collision)
		old_collision.queue_free()
		chunk.add_child(replacement_collision)
	return true


func commit_tree_harvest(cell: Vector2i, inventory_snapshot: Dictionary) -> bool:
	if not _is_generated_tree_cell(cell) or removed_obstacles.has(_obstacle_key(cell)):
		return false
	var next_removed := removed_obstacles.duplicate(true)
	next_removed[_obstacle_key(cell)] = true
	var next_delta := _world_delta_snapshot()
	next_delta["removed_obstacles"] = next_removed
	if not _commit_inventory_transaction(next_delta, inventory_snapshot):
		return false
	removed_obstacles = next_removed
	_rebuild_loaded_chunks()
	return true


func commit_rock_harvest(resource_id: String, inventory_snapshot: Dictionary) -> bool:
	if resource_id.is_empty() or removed_resources.has(resource_id):
		return false
	var next_removed := removed_resources.duplicate(true)
	next_removed[resource_id] = true
	var next_delta := _world_delta_snapshot()
	next_delta["removed_resources"] = next_removed
	if not _commit_inventory_transaction(next_delta, inventory_snapshot):
		return false
	removed_resources = next_removed
	if is_instance_valid(village_root):
		var rock := village_root.get_node_or_null("Rock_" + resource_id)
		if rock != null:
			rock.queue_free()
	return true


func commit_block_placement(cell: Vector3i, block_id: String, inventory_snapshot: Dictionary) -> bool:
	if not can_place_block(cell, block_id):
		return false
	var next_blocks := placed_blocks.duplicate(true)
	next_blocks[_block_key(cell)] = block_id
	var next_delta := _world_delta_snapshot()
	next_delta["placed_blocks"] = next_blocks
	if not _commit_inventory_transaction(next_delta, inventory_snapshot):
		return false
	placed_blocks = next_blocks
	_rebuild_loaded_chunks()
	return true


func harvest_tree_at(cell: Vector2i) -> bool:
	if not _is_generated_tree_cell(cell) or removed_obstacles.has(_obstacle_key(cell)):
		return false
	return remove_obstacle(cell)


func remove_obstacle(cell: Vector2i) -> bool:
	if not _is_generated_tree_cell(cell):
		return false
	var key := _obstacle_key(cell)
	removed_obstacles[key] = true
	if not _save_world_delta():
		removed_obstacles.erase(key)
		return false
	_rebuild_loaded_chunks()
	return true


func harvest_nearby_tree(from_position: Vector3, forward: Vector3, max_distance: float = 2.8) -> bool:
	var best_cell := Vector2i(999999, 999999)
	var best_distance := max_distance
	var flat_forward := Vector3(forward.x, 0.0, forward.z).normalized()
	for chunk_value in loaded_chunks.values():
		var chunk := chunk_value as Node3D
		if chunk == null or not is_instance_valid(chunk):
			continue
		for child in chunk.get_children():
			if not child.is_in_group("harvestable_tree"):
				continue
			var tree := child as Node3D
			var offset := tree.global_position - from_position
			offset.y = 0.0
			var distance := offset.length()
			if distance < 0.1 or distance > best_distance:
				continue
			if flat_forward.dot(offset / distance) < 0.15:
				continue
			best_distance = distance
			best_cell = child.get_meta("tree_cell", Vector2i(999999, 999999))
	if best_cell.x == 999999:
		return false
	return remove_obstacle(best_cell)


func _create_tree(parent: Node3D, local_x: int, local_z: int, world_cell: Vector2i) -> void:
	var base_height := _cell_height(world_cell)
	var tree := StaticBody3D.new()
	tree.name = "Obstacle_%d_%d" % [local_x, local_z]
	tree.position = Vector3(local_x + 0.5, 0, local_z + 0.5)
	tree.add_to_group("harvestable_tree")
	tree.set_meta("tree_cell", world_cell)
	parent.add_child(tree)

	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.25
	trunk_mesh.bottom_radius = 0.34
	trunk_mesh.height = 2.4
	var trunk_material := StandardMaterial3D.new()
	trunk_material.albedo_color = Color(0.34, 0.20, 0.10)
	trunk_mesh.material = trunk_material

	var trunk := MeshInstance3D.new()
	trunk.name = "Trunk"
	trunk.mesh = trunk_mesh
	trunk.position.y = base_height + 1.2
	tree.add_child(trunk)

	var trunk_shape := CylinderShape3D.new()
	trunk_shape.radius = 0.43
	trunk_shape.height = 2.4
	var collision := CollisionShape3D.new()
	collision.name = "CollisionShape3D"
	collision.shape = trunk_shape
	collision.position.y = base_height + 1.2
	tree.add_child(collision)

	var crown_mesh := SphereMesh.new()
	crown_mesh.radius = 0.95
	crown_mesh.height = 1.9
	var crown_material := StandardMaterial3D.new()
	crown_material.albedo_color = Color(0.16, 0.39, 0.17)
	crown_material.roughness = 1.0
	crown_mesh.material = crown_material

	var crown := MeshInstance3D.new()
	crown.name = "Crown"
	crown.mesh = crown_mesh
	crown.position.y = base_height + 2.9
	tree.add_child(crown)


func find_path(from_position: Vector3, to_position: Vector3) -> PackedVector3Array:
	var start := Vector2i(floori(from_position.x), floori(from_position.z))
	var requested_goal := Vector2i(floori(to_position.x), floori(to_position.z))
	var goal := requested_goal

	if not _is_inside_world(start) or not _is_inside_world(goal):
		return PackedVector3Array()

	start = _nearest_walkable_cell(start, 3)
	goal = _nearest_walkable_cell(goal, 4)
	if not _is_inside_world(start) or not _is_inside_world(goal):
		return PackedVector3Array()
	var resolved_destination := to_position
	if goal != requested_goal:
		resolved_destination = Vector3(goal.x + 0.5, _cell_height(goal), goal.y + 0.5)

	var open_heap: Array = []
	var came_from: Dictionary = {}
	var g_score: Dictionary = {start: 0.0}
	var closed: Dictionary = {}

	_heap_push(open_heap, {"cell": start, "f": _heuristic(start, goal)})

	var expansions := 0
	while not open_heap.is_empty() and expansions < MAX_PATH_EXPANSIONS:
		var entry: Dictionary = _heap_pop(open_heap)
		var current: Vector2i = entry["cell"]

		if closed.has(current):
			continue
		if current == goal:
			return _reconstruct_path(came_from, start, goal, resolved_destination)

		closed[current] = true
		expansions += 1

		for offset in NEIGHBORS:
			var next: Vector2i = current + offset
			if not _is_inside_world(next) or _is_navigation_blocked_cell(next) or closed.has(next):
				continue
			if absf(_cell_height(next) - _cell_height(current)) > MAX_WALKABLE_STEP:
				continue

			var diagonal: bool = offset.x != 0 and offset.y != 0
			if diagonal:
				if _is_navigation_blocked_cell(current + Vector2i(offset.x, 0)):
					continue
				if _is_navigation_blocked_cell(current + Vector2i(0, offset.y)):
					continue

			var step_cost := 1.41421356 if diagonal else 1.0
			var tentative_g: float = float(g_score[current]) + step_cost
			if tentative_g >= float(g_score.get(next, INF)):
				continue

			came_from[next] = current
			g_score[next] = tentative_g
			_heap_push(open_heap, {
				"cell": next,
				"f": tentative_g + _heuristic(next, goal)
			})

	return PackedVector3Array()


func _is_inside_world(cell: Vector2i) -> bool:
	return (
		cell.x >= MIN_CHUNK * CHUNK_SIZE
		and cell.x < (MAX_CHUNK + 1) * CHUNK_SIZE
		and cell.y >= MIN_CHUNK * CHUNK_SIZE
		and cell.y < (MAX_CHUNK + 1) * CHUNK_SIZE
	)


func _nearest_walkable_cell(origin: Vector2i, radius: int) -> Vector2i:
	if not _is_navigation_blocked_cell(origin):
		return origin

	for distance in range(1, radius + 1):
		for z in range(-distance, distance + 1):
			for x in range(-distance, distance + 1):
				if absi(x) != distance and absi(z) != distance:
					continue
				var candidate := origin + Vector2i(x, z)
				if _is_inside_world(candidate) and not _is_navigation_blocked_cell(candidate):
					return candidate
	return Vector2i(999999, 999999)


func _heuristic(a: Vector2i, b: Vector2i) -> float:
	var dx := absi(a.x - b.x)
	var dz := absi(a.y - b.y)
	return float(maxi(dx, dz)) + 0.41421356 * float(mini(dx, dz))


func _reconstruct_path(
	came_from: Dictionary,
	start: Vector2i,
	goal: Vector2i,
	final_position: Vector3
) -> PackedVector3Array:
	var cells: Array[Vector2i] = [goal]
	var cursor := goal
	while cursor != start:
		if not came_from.has(cursor):
			return PackedVector3Array()
		cursor = came_from[cursor]
		cells.append(cursor)
	cells.reverse()

	var result := PackedVector3Array()
	for index in range(1, cells.size()):
		var cell := cells[index]
		result.append(Vector3(cell.x + 0.5, _cell_height(cell), cell.y + 0.5))

	if result.is_empty() or Vector2(result[-1].x, result[-1].z).distance_to(Vector2(final_position.x, final_position.z)) > 0.2:
		result.append(Vector3(final_position.x, final_position.y, final_position.z))
	return result


func _heap_push(heap: Array, entry: Dictionary) -> void:
	heap.append(entry)
	var index := heap.size() - 1
	while index > 0:
		var parent: int = floori(float(index - 1) / 2.0)
		if float(heap[parent]["f"]) <= float(heap[index]["f"]):
			break
		var temporary: Dictionary = heap[parent]
		heap[parent] = heap[index]
		heap[index] = temporary
		index = parent


func _heap_pop(heap: Array) -> Dictionary:
	var first: Dictionary = heap[0]
	var last: Dictionary = heap.pop_back()
	if heap.is_empty():
		return first
	heap[0] = last

	var index := 0
	while true:
		var left := index * 2 + 1
		var right := left + 1
		var smallest := index
		if left < heap.size() and float(heap[left]["f"]) < float(heap[smallest]["f"]):
			smallest = left
		if right < heap.size() and float(heap[right]["f"]) < float(heap[smallest]["f"]):
			smallest = right
		if smallest == index:
			break
		var temporary: Dictionary = heap[index]
		heap[index] = heap[smallest]
		heap[smallest] = temporary
		index = smallest
	return first


func _add_quad(
	surface: SurfaceTool,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	d: Vector3,
	_normal: Vector3,
	color: Color
) -> void:
	var first_normal := (b - a).cross(c - a).normalized()
	var second_normal := (c - a).cross(d - a).normalized()
	_add_triangle(surface, a, b, c, first_normal, color)
	_add_triangle(surface, a, c, d, second_normal, color)


func _add_triangle(
	surface: SurfaceTool,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	normal: Vector3,
	color: Color
) -> void:
	surface.set_normal(normal)
	surface.set_color(color)
	surface.add_vertex(a)
	surface.add_vertex(b)
	surface.add_vertex(c)

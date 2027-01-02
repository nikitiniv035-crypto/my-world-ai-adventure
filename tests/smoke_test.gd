extends SceneTree

const SaveManagerScript = preload("res://scripts/game_save_manager.gd")
const TerrainCellMeshBuilder = preload("res://scripts/terrain_cell_mesh_builder.gd")
const InventoryScript = preload("res://scripts/inventory_state.gd")

func _initialize() -> void:
	call_deferred("_run_tests")


func _run_tests() -> void:
	for save_path in ["user://profile/profile.json", "user://worlds/index.json"]:
		if FileAccess.file_exists(save_path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))


	# Simulate process termination after the world delta has been written but
	# before the matching player inventory snapshot has been committed.
	var transaction_world_id := "ci_transaction_test"
	var transaction_seed := 98765
	var transaction_directory := "user://worlds/%s" % transaction_world_id
	if DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(transaction_directory)):
		SaveManagerScript._remove_directory_recursive(transaction_directory)
	var transaction_absolute_directory := ProjectSettings.globalize_path(transaction_directory)
	if DirAccess.make_dir_recursive_absolute(transaction_absolute_directory) != OK:
		_fail("Transaction recovery test directory could not be created.")
		return
	var previous_player_state := {"player_position": [0.0, 3.0, 0.0]}
	if not SaveManagerScript.save_world_state(transaction_world_id, transaction_seed, previous_player_state):
		_fail("Transaction recovery baseline player state could not be written.")
		return
	var transaction_delta := {
		"schema_version": 1,
		"world_seed": transaction_seed,
		"height_overrides": {},
		"placed_blocks": {"1,2,3": "stone"},
		"removed_obstacles": {},
		"removed_resources": {},
		"npc_states": {},
		"village_object_states": {}
	}
	var transaction_player_state := {
		"player_position": [5.0, 3.0, 5.0],
		"inventory": {
			"schema_version": 1,
			"slot_count": 2,
			"stack_limits": {"wood": 99},
			"slots": [{"item_id": "wood", "amount": 3}, {}]
		}
	}
	var interrupted_delta_file := FileAccess.open(transaction_directory.path_join("world_delta.json"), FileAccess.WRITE)
	if interrupted_delta_file == null:
		_fail("Transaction recovery test could not stage the already-written world delta.")
		return
	interrupted_delta_file.store_string(JSON.stringify(transaction_delta, "\t"))
	interrupted_delta_file.flush()
	interrupted_delta_file.close()
	var interrupted_journal := {
		"schema_version": 1,
		"world_id": transaction_world_id,
		"world_seed": transaction_seed,
		"world_delta": transaction_delta,
		"player_state": transaction_player_state
	}
	var journal_path := SaveManagerScript._world_transaction_path(transaction_world_id)
	var journal_file := FileAccess.open(journal_path, FileAccess.WRITE)
	if journal_file == null:
		_fail("Transaction recovery test could not create an interrupted journal.")
		return
	journal_file.store_string(JSON.stringify(interrupted_journal, "\t"))
	journal_file.flush()
	journal_file.close()
	if not SaveManagerScript.recover_world_transaction(transaction_world_id, transaction_seed):
		_fail("Interrupted gameplay transaction was not recovered.")
		return
	var recovered_transaction_state: Dictionary = SaveManagerScript.load_world_state(transaction_world_id, transaction_seed)
	if recovered_transaction_state.get("player_position", []) != [5.0, 3.0, 5.0]:
		_fail("Transaction recovery did not restore the matching player snapshot.")
		return
	var recovered_inventory: Variant = recovered_transaction_state.get("inventory", null)
	if not recovered_inventory is Dictionary:
		_fail("Transaction recovery did not restore the matching inventory snapshot.")
		return
	var recovered_slots: Variant = recovered_inventory.get("slots", null)
	if not recovered_slots is Array or recovered_slots.size() != 2:
		_fail("Transaction recovery did not restore the matching inventory slots.")
		return
	var recovered_first_slot: Variant = recovered_slots[0]
	if not recovered_first_slot is Dictionary or int(recovered_first_slot.get("amount", 0)) != 3:
		_fail("Transaction recovery did not restore the matching inventory amount.")
		return
	var recovered_delta_file := FileAccess.open(transaction_directory.path_join("world_delta.json"), FileAccess.READ)
	var recovered_delta: Variant = JSON.parse_string(recovered_delta_file.get_as_text()) if recovered_delta_file != null else null
	if recovered_delta_file != null:
		recovered_delta_file.close()
	if not recovered_delta is Dictionary or not recovered_delta.get("placed_blocks", {}).has("1,2,3"):
		_fail("Transaction recovery did not preserve the matching world delta.")
		return
	if FileAccess.file_exists(journal_path):
		_fail("Recovered gameplay transaction journal was not cleaned up.")
		return

	var backup_transaction_delta := transaction_delta.duplicate(true)
	backup_transaction_delta["placed_blocks"] = {"2,2,3": "wood"}
	backup_transaction_delta["removed_terrain_cells"] = {"12,13": true}
	var backup_transaction_player_state := {
		"player_position": [7.0, 3.0, 7.0],
		"inventory": {
			"schema_version": 1,
			"slot_count": 2,
			"stack_limits": {"wood": 99},
			"slots": [{"item_id": "wood", "amount": 4}, {}]
		}
	}
	var backup_journal := {
		"schema_version": 1,
		"world_id": transaction_world_id,
		"world_seed": transaction_seed,
		"world_delta": backup_transaction_delta,
		"player_state": backup_transaction_player_state
	}
	var backup_journal_file := FileAccess.open(journal_path + ".bak", FileAccess.WRITE)
	if backup_journal_file == null:
		_fail("Transaction recovery test could not stage a journal backup.")
		return
	backup_journal_file.store_string(JSON.stringify(backup_journal, "\t"))
	backup_journal_file.flush()
	backup_journal_file.close()
	if not SaveManagerScript.recover_world_transaction(transaction_world_id, transaction_seed):
		_fail("Transaction recovery did not restore a journal backup.")
		return
	var backup_recovered_state: Dictionary = SaveManagerScript.load_world_state(transaction_world_id, transaction_seed)
	if backup_recovered_state.get("player_position", []) != [7.0, 3.0, 7.0]:
		_fail("Journal backup recovery did not restore the latest player snapshot.")
		return
	if FileAccess.file_exists(journal_path) or FileAccess.file_exists(journal_path + ".bak"):
		_fail("Journal backup recovery did not clean up the transaction files.")
		return
	var backup_recovered_delta_file := FileAccess.open(transaction_directory.path_join("world_delta.json"), FileAccess.READ)
	var backup_recovered_delta: Variant = JSON.parse_string(backup_recovered_delta_file.get_as_text()) if backup_recovered_delta_file != null else null
	if backup_recovered_delta_file != null:
		backup_recovered_delta_file.close()
	if not backup_recovered_delta is Dictionary or not backup_recovered_delta.get("removed_terrain_cells", {}).has("12,13"):
		_fail("Journal backup recovery did not restore removed_terrain_cells.")
		return
	var legacy_delta_valid := SaveManagerScript._valid_world_delta_snapshot(transaction_seed, transaction_delta)
	var terrain_delta := transaction_delta.duplicate(true)
	terrain_delta["removed_terrain_cells"] = {"12,13": true}
	if not legacy_delta_valid or not SaveManagerScript._valid_world_delta_snapshot(transaction_seed, terrain_delta):
		_fail("Legacy or terrain-extended world delta failed transaction validation.")
		return
	terrain_delta["removed_terrain_cells"] = []
	if SaveManagerScript._valid_world_delta_snapshot(transaction_seed, terrain_delta):
		_fail("World transaction accepted a non-dictionary removed_terrain_cells section.")
		return
	print("SMOKE_GAMEPLAY_TRANSACTION_RECOVERY_OK")
	if not _test_terrain_cell_mesh_builder():
		return
	if not await _test_terrain_collision_physics():
		return
	if not _test_terrain_mesh_build_cost():
		return
	if not await _test_terrain_collision_rebuild():
		return
	if not await _test_terrain_chunk_boundary_physics():
		return

	var packed_scene := load("res://scenes/main.tscn") as PackedScene
	if packed_scene == null:
		_fail("Main scene could not be loaded.")
		return

	var main_scene := packed_scene.instantiate()
	main_scene.world_id = "ci_smoke_test"
	root.add_child(main_scene)
	await process_frame
	await process_frame

	var picker := main_scene.get_node_or_null("WorldPicker")
	var main_menu := main_scene.get_node_or_null("MainMenu")
	if picker == null or main_menu == null:
		_fail("WorldPicker or MainMenu is missing from the main scene.")
		return
	if not main_menu.menu_open or not main_menu.overlay.visible:
		_fail("The main menu did not open on startup.")
		return
	if main_scene.get_node("BuildUI").visible or main_scene.get_node("HUD").visible:
		_fail("Gameplay controls remained visible behind the startup menu.")
		return
	main_menu._on_manage_worlds_pressed()
	if not picker.visible or main_menu.overlay.visible:
		_fail("Main menu did not open the world management screen.")
		return
	var picker_wait_frames := 0
	while (picker.world_list == null or picker.world_list.item_count == 0) and picker_wait_frames < 8:
		await process_frame
		picker_wait_frames += 1
	if picker.world_list == null or picker.world_list.item_count == 0 or picker.get_node_or_null("WorldPickerPanel") == null:
		_fail("World selection interface was not initialized after %d frames." % picker_wait_frames)
		return
	if picker.world_list.selected < 0:
		_fail("World picker did not select an initial world.")
		return
	var selected_world_meta: Dictionary = picker.world_list.get_item_metadata(picker.world_list.selected)
	var expected_world_id: String = String(selected_world_meta.get("world_id", ""))
	var picker_apply_wait_frames := 0
	while main_scene.world_id != expected_world_id and picker_apply_wait_frames < 8:
		await process_frame
		picker_apply_wait_frames += 1
	if main_scene.world_id != expected_world_id:
		_fail("World picker selection was not applied to the runtime world.")
		return
	main_menu._on_world_picker_close_requested()
	if picker.visible or not main_menu.overlay.visible:
		_fail("World management back action did not return to the main menu.")
		return
	main_menu._on_continue_pressed()
	if main_menu.overlay.visible or not main_scene.get_node("BuildUI").visible or not main_scene.get_node("HUD").visible:
		_fail("Continue action did not restore gameplay controls.")
		return
	# Give the smoke test a stable, explicitly activated world regardless of
	# which world the picker selected from persisted profile data.
	if not main_scene.activate_world("ci_smoke_test", 20261226):
		_fail("Could not activate the deterministic smoke-test world.")
		return
	var chunks := main_scene.get_node_or_null("Chunks") as Node3D
	if chunks == null:
		_fail("World did not create the Chunks container.")
		return
	if chunks.get_child_count() != 9:
		_fail("Expected 9 initial chunks, got %d." % chunks.get_child_count())
		return
	if not await _test_world_pickup_area_raycast(main_scene):
		return
	if not await _test_world_modified_chunk_creation(main_scene):
		return
	if not await _test_terrain_dig_transaction(main_scene):
		return
	if not main_scene._world_delta_snapshot().has("removed_terrain_cells"):
		_fail("World delta snapshot does not contain removed_terrain_cells.")
		return
	if not _check_chunk_contents(chunks):
		return

	var village := main_scene.get_node_or_null("Village") as Node3D
	if village == null or village.get_child_count() < 10:
		_fail("Village builder did not create the expected roads, six buildings and central well.")
		return
	for required_building in ["House_NorthWest", "House_North", "Workshop", "House_SouthWest", "Storehouse", "House_South", "VillageWell"]:
		if village.get_node_or_null(String(required_building)) == null:
			_fail("Village structure is missing: %s." % String(required_building))
			return
	if not main_scene._is_village_building_cell(Vector2i(-11, -11)):
		_fail("Village building footprint is missing from pathfinding obstacle data.")
		return
	if village.get_node_or_null("FarmPlot") == null or village.get_node_or_null("Bench_West") == null or village.get_node_or_null("Bench_East") == null:
		_fail("Village farm plot or public benches are missing.")
		return
	for lamp_name in ["Lamp_NorthWest", "Lamp_NorthEast", "Lamp_SouthWest", "Lamp_SouthEast"]:
		if village.get_node_or_null(lamp_name) == null:
			_fail("Village lighting object is missing: %s." % lamp_name)
			return
	if village.get_node("Workshop").get_node_or_null("Chimney") == null or village.get_node("Workshop").get_node_or_null("PorchCanopy") == null:
		_fail("Building detail meshes are missing from the workshop.")
		return

	var villager_count := 0
	var farmer: Node = null
	for village_child in village.get_children():
		if village_child.is_in_group("villager_npc"):
			villager_count += 1
			if String(village_child.get_meta("npc_id", "")) == "farmer":
				farmer = village_child
	if villager_count != 6 or farmer == null:
		_fail("Village must create five distinct NPCs, including the farmer.")
		return
	if farmer.get_node_or_null("Visual/RoleAccessory/HatBrim") == null:
		_fail("Farmer visual role accessory is missing.")
		return
	if farmer.get_node_or_null("Visual/LeftLeg") == null or farmer.get_node_or_null("Visual/RightLeg") == null:
		_fail("Villager leg animation pivots are missing.")
		return
	if not farmer.has_method("get_next_dialogue") or not farmer.has_method("face_position"):
		_fail("Villager interaction methods are missing.")
		return
	var first_farmer_line := String(farmer.get_next_dialogue())
	if first_farmer_line.is_empty():
		_fail("Villager local dialogue returned an empty line.")
		return
	var farmer_body := farmer as CharacterBody3D
	if farmer_body == null:
		_fail("Farmer NPC is not a CharacterBody3D.")
		return
	farmer_body.position.x += 0.75
	var expected_farmer_position: Vector3 = farmer_body.position
	if not main_scene.save_all_villager_states():
		_fail("Villager states could not be written to the world delta.")
		return
	var saved_farmer_state: Dictionary = main_scene.call("get_villager_state", "farmer")
	if int(saved_farmer_state.get("dialogue_index", -1)) != 1 or not saved_farmer_state.has("position"):
		_fail("Villager dialogue progress and position were not persisted.")
		return
	if not main_scene.activate_world("ci_world_beta", 24680):
		_fail("Could not switch away from the NPC persistence test world.")
		return
	if not main_scene.removed_terrain_cells.is_empty():
		_fail("Terrain removal state leaked from the smoke-test world into World B.")
		return
	if not main_scene.activate_world("ci_smoke_test", 20261226):
		_fail("Could not reload the NPC persistence test world from disk.")
		return
	if not main_scene.removed_terrain_cells.has("2,2") or not main_scene.removed_terrain_cells.has("3,3") or not main_scene.removed_terrain_cells.has("15,8"):
		_fail("Terrain removal state did not return with its owning world.")
		return
	village = main_scene.get_node_or_null("Village") as Node3D
	farmer = village.get_node_or_null("Villager_Farmer") if village != null else null
	var restored_farmer_body := farmer as CharacterBody3D
	if restored_farmer_body != null:
		restored_farmer_body.set_physics_process(false)
	print("SMOKE_NPC_RESTORE expected=", expected_farmer_position, " saved=", saved_farmer_state.get("position", []), " restored=", restored_farmer_body.position if restored_farmer_body != null else "missing")
	await process_frame
	if restored_farmer_body == null or restored_farmer_body.position.distance_to(expected_farmer_position) > 0.1:
		_fail("Villager position was not restored after rebuilding the village.")
		return
	if String(farmer.get_next_dialogue()) == first_farmer_line:
		_fail("Villager dialogue sequence did not resume from its saved index.")
		return
	if farmer.get("patrol_points").size() < 2:
		_fail("Villager patrol route was not initialized.")
		return
	var farm_info: Dictionary = main_scene.get_village_object_info("farm_plot")
	var bench_info: Dictionary = main_scene.get_village_object_info("bench_west")
	if farm_info.is_empty() or bench_info.is_empty():
		_fail("Farm plot or bench does not expose local interaction information.")
		return
	var farm_state := {"watered": true, "harvest_count": 1}
	if not main_scene.save_village_object_state("farm_plot", farm_state):
		_fail("Farm object state could not be saved.")
		return
	var farm_delta_path: String = main_scene._world_delta_path()
	var farm_delta_file := FileAccess.open(farm_delta_path, FileAccess.READ)
	var farm_delta_text := farm_delta_file.get_as_text() if farm_delta_file != null else "<unreadable>"
	if farm_delta_file != null:
		farm_delta_file.close()
	print("SMOKE_VILLAGE_OBJECT_SAVE world=", main_scene.world_id, " memory=", main_scene.get_village_object_state("farm_plot"), " path=", farm_delta_path, " file_has_object=", farm_delta_text.contains('"village_object_states"'), " file_has_farm=", farm_delta_text.contains('"farm_plot"'))
	if not main_scene.activate_world("ci_world_beta", 24680):
		_fail("Could not switch to an isolated world for object-state verification.")
		return
	if not main_scene.get_village_object_state("farm_plot").is_empty():
		_fail("Village object state leaked into another world.")
		return
	if not main_scene.activate_world("ci_smoke_test", 20261226):
		_fail("Could not reload the village object-state test world.")
		return
	var restored_farm_state: Dictionary = main_scene.get_village_object_state("farm_plot")
	var restored_delta_file := FileAccess.open(main_scene._world_delta_path(), FileAccess.READ)
	var restored_delta_text := restored_delta_file.get_as_text() if restored_delta_file != null else "<unreadable>"
	if restored_delta_file != null:
		restored_delta_file.close()
	print("SMOKE_VILLAGE_OBJECT_RELOAD world=", main_scene.world_id, " memory=", restored_farm_state, " path=", main_scene._world_delta_path(), " file_has_object=", restored_delta_text.contains('"village_object_states"'), " file_has_farm=", restored_delta_text.contains('"farm_plot"'))
	if restored_farm_state.size() != farm_state.size() or not restored_farm_state.has("watered") or not restored_farm_state.has("harvest_count") or bool(restored_farm_state.get("watered", false)) != true or int(restored_farm_state.get("harvest_count", -1)) != 1:
		_fail("Village object state was not restored from the world delta.")
		return
	print("SMOKE_VILLAGE_OBJECT_STATE_OK ", restored_farm_state)
	var workshop_info: Dictionary = main_scene.get_village_object_info("workshop")
	if workshop_info.is_empty() or String(workshop_info.get("title", "")) != "Мастерская":
		_fail("Village workshop local interaction information is missing.")
		return
	if absf(main_scene._vertex_height(20, 0) - 2.0) > 0.001:
		_fail("The village build area must use a stable flat terrain baseline.")
		return

	var min_terrain_height := 999.0
	var max_terrain_height := -999.0
	for z in range(-16, 33):
		for x in range(-16, 33):
			var height: float = main_scene._vertex_height(x, z)
			min_terrain_height = minf(min_terrain_height, height)
			max_terrain_height = maxf(max_terrain_height, height)
	if max_terrain_height - min_terrain_height < 0.1:
		_fail("Seeded terrain did not produce measurable height variation.")
		return

	var player := main_scene.get_node_or_null("Player") as CharacterBody3D
	if player == null:
		_fail("Player node is missing.")
		return
	var player_visual := player.get_node_or_null("Visual") as Node3D
	if player_visual == null or player_visual.get_node_or_null("Torso") == null or player_visual.get_node_or_null("Head") == null:
		_fail("Player is still a placeholder; torso and head model parts are required.")
		return
	for limb_name in ["LeftArm", "RightArm", "LeftLeg", "RightLeg"]:
		if player_visual.get_node_or_null(limb_name) == null:
			_fail("Player character model is missing articulated limb: %s." % limb_name)
			return
	var camera_rig := player.get_node_or_null("CameraRig")
	if camera_rig == null or not camera_rig.has_method("_unhandled_input"):
		_fail("Camera drag input handler is missing.")
		return
	var initial_camera_rotation: Vector3 = camera_rig.rotation
	var camera_touch := InputEventScreenTouch.new()
	camera_touch.pressed = true
	camera_touch.position = Vector2(320, 320)
	camera_rig._unhandled_input(camera_touch)
	var camera_drag := InputEventScreenDrag.new()
	camera_drag.position = Vector2(355, 300)
	camera_drag.relative = Vector2(35, -20)
	camera_rig._unhandled_input(camera_drag)
	if is_equal_approx(camera_rig.rotation.y, initial_camera_rotation.y) or is_equal_approx(camera_rig.rotation.x, initial_camera_rotation.x):
		_fail("Camera drag did not update yaw and pitch.")
		return
	var camera_release := InputEventScreenTouch.new()
	camera_release.pressed = false
	camera_release.position = camera_drag.position
	camera_rig._unhandled_input(camera_release)

	var build_ui := main_scene.get_node_or_null("BuildUI")
	if build_ui == null or not build_ui.has_method("_open_build_picker"):
		_fail("Touch build controls are missing.")
		return
	var gesture_touch := InputEventScreenTouch.new()
	gesture_touch.pressed = true
	gesture_touch.position = Vector2(350, 350)
	build_ui._unhandled_input(gesture_touch)
	var gesture_drag := InputEventScreenDrag.new()
	gesture_drag.position = Vector2(390, 350)
	gesture_drag.relative = Vector2(40, 0)
	build_ui._unhandled_input(gesture_drag)
	var gesture_release := InputEventScreenTouch.new()
	gesture_release.pressed = false
	gesture_release.position = gesture_drag.position
	build_ui._unhandled_input(gesture_release)
	if bool(build_ui.get("_world_pointer_active")) or not bool(build_ui.get("_world_pointer_moved")):
		_fail("World drag gesture was not separated from a tap.")
		return
	if build_ui.get_node("TouchControls/ContextMenu").visible:
		_fail("Camera drag incorrectly opened an object context menu.")
		return
	if not build_ui.has_method("_apply_safe_area"):
		_fail("Safe-area layout handler is missing.")
		return
	build_ui._apply_safe_area()
	await process_frame
	var touch_root := build_ui.get_node_or_null("TouchControls") as Control
	var touch_root_rect := touch_root.get_global_rect()
	var touch_viewport_rect := build_ui.get_viewport().get_visible_rect()
	if touch_root_rect.position.x < touch_viewport_rect.position.x or touch_root_rect.position.y < touch_viewport_rect.position.y or touch_root_rect.end.x > touch_viewport_rect.end.x or touch_root_rect.end.y > touch_viewport_rect.end.y:
		_fail("Touch controls root exceeds the safe viewport bounds.")
		return
	var dpad := build_ui.get_node_or_null("TouchControls/VirtualDPad")
	if dpad == null or build_ui.direction_buttons.size() != 4:
		_fail("Four-way virtual movement controls are missing.")
		return
	var run_button := build_ui.get_node_or_null("TouchControls/RunButton") as Button
	if run_button == null:
		_fail("Mobile run toggle is missing.")
		return
	run_button.emit_signal("pressed")
	if not player.is_running or run_button.text != "БЕГ: ВКЛ":
		_fail("Run toggle did not enable sprint mode.")
		return
	run_button.emit_signal("pressed")
	if player.is_running or run_button.text != "БЕГ: ВЫКЛ":
		_fail("Run toggle did not disable sprint mode.")
		return
	var build_button := build_ui.get_node_or_null("TouchControls/BuildButton") as Button
	if build_button == null:
		_fail("Dedicated build button is missing.")
		return
	var block_picker := build_ui.get_node_or_null("TouchControls/BlockPicker")
	if build_ui.get_node_or_null("TouchControls/InventoryBar") == null:
		_fail("Live inventory resource bar is missing.")
		return
	var inventory_panel := build_ui.get_node_or_null("TouchControls/InventoryPanel") as Control
	var inventory_button := build_ui.get_node_or_null("TouchControls/InventoryButton") as Button
	if inventory_panel == null or inventory_button == null or build_ui.inventory_slot_buttons.size() != player.inventory_slot_count:
		_fail("Full inventory panel must create one UI slot per configured inventory slot.")
		return
	inventory_button.emit_signal("pressed")
	if not inventory_panel.visible:
		_fail("Inventory button did not open the slot grid.")
		return
	await process_frame
	var inventory_rect: Rect2 = inventory_panel.get_global_rect()
	var viewport_rect: Rect2 = build_ui.get_viewport().get_visible_rect()
	if inventory_rect.position.x < viewport_rect.position.x or inventory_rect.position.y < viewport_rect.position.y or inventory_rect.end.x > viewport_rect.end.x or inventory_rect.end.y > viewport_rect.end.y:
		_fail("Inventory panel exceeds the current viewport bounds.")
		return
	var inventory_close := inventory_panel.get_node_or_null("InventoryContent/InventoryCloseButton") as Button
	if inventory_close == null:
		_fail("Inventory close button is missing.")
		return
	inventory_close.emit_signal("pressed")
	if inventory_panel.visible:
		_fail("Inventory close button did not close the slot grid.")
		return
	if block_picker == null:
		_fail("Block picker panel is missing.")
		return
	if build_ui.direction_buttons.size() != 4:
		_fail("Four-way virtual movement controls are missing.")
		return
	for button in build_ui.direction_buttons.keys():
		var direction_button := build_ui.get_node("TouchControls/VirtualDPad/" + String(button)) as Button
		if direction_button == null or direction_button.size.x < 80.0 or direction_button.size.y < 80.0:
			_fail("Virtual movement buttons must be at least 80x80 pixels.")
			return
	build_ui._on_direction_down("Вверх", Vector2(0, -1))
	if player.touch_direction != Vector2(0, -1):
		_fail("Holding the virtual up button did not set player movement direction.")
		return
	build_ui._on_direction_up("Вверх")
	if player.touch_direction != Vector2.ZERO:
		_fail("Releasing the virtual direction button did not stop movement input.")
		return
	var action_row := build_ui.get_node_or_null("TouchControls/BottomPanel/PanelContent/ActionButtons")
	if action_row != null:
		_fail("Legacy material/mode buttons must be removed.")
		return
	if build_ui.get_node_or_null("TouchControls/InteractButton") != null:
		_fail("Legacy separate tree interaction button must be removed.")
		return
	build_button.emit_signal("pressed")
	if not block_picker.visible:
		_fail("Build button did not open block selection.")
		return
	if player.inventory_state.add_item("wood", 1) != 0:
		_fail("Could not seed a wood item for the build-picker test.")
		return
	build_ui._select_build_block("wood")
	if player.interaction_mode != "place" or player.selected_block_id != "wood" or block_picker.visible:
		_fail("Selecting a block did not enter placement mode and close the picker.")
		return
	player.set_interaction_mode("move")

	if not main_scene._is_obstacle_cell(Vector2i(4, 0)):
		_fail("The deterministic test tree cell (4, 0) is not blocked.")
		return
	var origin_chunk: Node3D
	for chunk in chunks.get_children():
		if chunk.position == Vector3.ZERO:
			origin_chunk = chunk
			break
	if origin_chunk == null or origin_chunk.get_node_or_null("Obstacle_4_0") == null:
		_fail("The deterministic test tree is not present in the origin chunk.")
		return

	var route: PackedVector3Array = main_scene.find_path(Vector3(0.5, 2.0, 0.5), Vector3(8.5, 2.0, 0.5))
	if route.is_empty():
		_fail("A route around the test tree could not be found.")
		return
	var detoured := false
	for waypoint in route:
		var cell := Vector2i(floori(waypoint.x), floori(waypoint.z))
		if main_scene._is_obstacle_cell(cell):
			_fail("Pathfinder returned a waypoint inside an obstacle cell: %s." % [cell])
			return
		if absf(waypoint.z - 0.5) > 0.1:
			detoured = true
	if not detoured:
		_fail("Pathfinder did not route around the tree blocking the direct line.")

	player.global_position = Vector3(0.5, 3.0, 0.5)
	player.velocity = Vector3.ZERO
	await physics_frame
	player.path = route
	player.path_index = 0
	player.has_destination = true
	for frame in range(360):
		await physics_frame
	var final_distance := Vector2(
		player.global_position.x - 8.5,
		player.global_position.z - 0.5
	).length()
	if final_distance > 0.6:
		var last_collision := player.get_last_slide_collision()
		var collider_name := "none"
		if last_collision != null and last_collision.get_collider() is Node:
			collider_name = last_collision.get_collider().name
		var waypoint: Vector3 = player.path[player.path_index] if player.path_index < player.path.size() else Vector3.ZERO
		_fail("Player route diagnostic; position: %s; velocity: %s; waypoint: %s; path index: %d/%d; active: %s; floor: %s; collisions: %d; last collider: %s; remaining distance: %.2f." % [player.global_position, player.velocity, waypoint, player.path_index, player.path.size(), player.has_destination, player.is_on_floor(), player.get_slide_collision_count(), collider_name, final_distance])
		return

	player.global_position.x = 16.1
	await process_frame
	await process_frame
	if chunks.get_child_count() != 9:
		_fail("Expected 9 chunks after crossing a chunk boundary, got %d." % chunks.get_child_count())
		return

	var min_chunk_x := 999999.0
	var max_chunk_x := -999999.0
	for chunk in chunks.get_children():
		min_chunk_x = minf(min_chunk_x, chunk.position.x)
		max_chunk_x = maxf(max_chunk_x, chunk.position.x)
	if min_chunk_x != 0.0 or max_chunk_x != 32.0:
		_fail("Chunk streaming did not shift to columns 0..2 (actual %s..%s)." % [min_chunk_x, max_chunk_x])
		return

	if not _check_chunk_contents(chunks):
		return

	var edited_vertex := Vector2i(7, 12)
	var original_height: float = main_scene._vertex_height(edited_vertex.x, edited_vertex.y)
	if not main_scene.set_terrain_vertex_height(edited_vertex, original_height + 0.45):
		_fail("Terrain edit could not be saved to the world delta.")
		return
	if not main_scene.set_terrain_vertex_height(edited_vertex, original_height + 0.65):
		_fail("Updated terrain edit could not replace the previous save.")
		return
	var saved_height := original_height + 0.65
	var save_path: String = main_scene._world_delta_path()
	var backup_path := save_path + ".bak"
	var temporary_path := save_path + ".tmp"
	if not FileAccess.file_exists(save_path):
		_fail("World delta save file was not created.")
		return
	if FileAccess.file_exists(backup_path) or FileAccess.file_exists(temporary_path):
		_fail("Temporary or backup files were not cleaned after a successful save.")
		return

	var backup_error := DirAccess.rename_absolute(
		ProjectSettings.globalize_path(save_path),
		ProjectSettings.globalize_path(backup_path)
	)
	if backup_error != OK:
		_fail("Could not simulate interrupted world delta replacement.")
		return

	main_scene.height_overrides.clear()
	if not main_scene._load_world_delta():
		_fail("World delta backup could not be restored.")
		return
	if not FileAccess.file_exists(save_path):
		_fail("World delta backup recovery did not restore the primary file.")
		return
	if absf(main_scene._vertex_height(edited_vertex.x, edited_vertex.y) - saved_height) > 0.001:
		_fail("Recovered terrain height override does not match the saved value.")
		return

	var block_cell := Vector3i(edited_vertex.x, ceili(main_scene._cell_height(edited_vertex)), edited_vertex.y)
	if not main_scene.place_block(block_cell, "stone"):
		_fail("Block placement could not be saved.")
		return
	if not main_scene._is_obstacle_cell(edited_vertex):
		_fail("Placed block is not treated as a navigation obstacle.")
		return
	if not main_scene.remove_obstacle(Vector2i(4, 0)):
		_fail("Generated tree could not be removed and saved.")
		return

	main_scene.height_overrides.clear()
	main_scene.placed_blocks.clear()
	main_scene.removed_obstacles.clear()
	if not main_scene._load_world_delta():
		_fail("Block and obstacle deltas could not be loaded.")
		return
	if not main_scene.placed_blocks.has(main_scene._block_key(block_cell)):
		_fail("Placed block was not restored from the world delta.")
		return
	if not main_scene.removed_obstacles.has(main_scene._obstacle_key(Vector2i(4, 0))):
		_fail("Removed obstacle was not restored from the world delta.")
		return

	main_scene._rebuild_loaded_chunks()
	await process_frame
	var rebuilt_origin_chunk: Node3D
	for chunk in chunks.get_children():
		if chunk.position == Vector3.ZERO:
			rebuilt_origin_chunk = chunk
			break
	if rebuilt_origin_chunk == null:
		_fail("Origin chunk was not rebuilt after loading block deltas.")
		return
	if rebuilt_origin_chunk.get_node_or_null("PlacedBlock_%d_%d_%d" % [block_cell.x, block_cell.y, block_cell.z]) == null:
		_fail("Restored placed block is not rendered in the chunk.")
		return
	if rebuilt_origin_chunk.get_node_or_null("Obstacle_4_0") != null:
		_fail("Removed tree reappeared after loading world deltas.")
		return
	if not main_scene.remove_block(block_cell):
		_fail("Placed block could not be removed and saved.")
		return
	if main_scene._is_obstacle_cell(edited_vertex):
		_fail("Removed block still blocks navigation.")

	# Verify that the current target-based placement API changes world state.
	var interaction_cell := Vector3i(20, ceili(main_scene._cell_height(Vector2i(20, 20))), 20)
	player.set_interaction_mode("place", "wood")
	if player.inventory_state.add_item("wood", 1) != 0:
		_fail("Could not seed one wood block for placement transaction test.")
		return
	var ground_target := {
		"kind": "ground",
		"position": Vector3(20.5, main_scene._cell_height(Vector2i(20, 20)), 20.5)
	}
	if not player.place_block_at_target(ground_target):
		_fail("Player placement mode did not place a block from a ground target.")
		return
	var interaction_key: String = main_scene._block_key(interaction_cell)
	if not main_scene.placed_blocks.has(interaction_key):
		_fail("Target-based placement did not update the persisted world block data.")
		return
	if player.inventory_state.count_item("wood") != 1:
		_fail("Successful placement did not consume exactly one inventory item.")
		return
	var placement_saved_state: Dictionary = SaveManagerScript.load_world_state(main_scene.world_id, main_scene.world_seed)
	var placement_saved_inventory: Variant = placement_saved_state.get("inventory", null)
	if not placement_saved_inventory is Dictionary:
		_fail("Block placement did not immediately persist the inventory snapshot.")
		return
	var placement_saved_slots: Variant = placement_saved_inventory.get("slots", null)
	if not placement_saved_slots is Array:
		_fail("Block placement persisted an invalid inventory snapshot.")
		return
	var placement_saved_wood := 0
	for saved_slot in placement_saved_slots:
		if saved_slot is Dictionary and String(saved_slot.get("item_id", "")) == "wood":
			placement_saved_wood += int(saved_slot.get("amount", 0))
	if placement_saved_wood != 1:
		_fail("Block placement did not atomically persist inventory consumption.")
	if not main_scene.remove_block(interaction_cell):
		_fail("Target-based placement test block could not be removed.")
		return
	var preview_cell := Vector3i(22, ceili(main_scene._cell_height(Vector2i(22, 20))), 20)
	var preview_target := {"kind": "ground", "position": Vector3(22.5, main_scene._cell_height(Vector2i(22, 20)), 20.5)}
	player.set_interaction_mode("place", "wood")
	if player.inventory_state.add_item("wood", 1) != 0:
		_fail("Could not seed a wood item for the placement preview test.")
		return
	var preview_inventory_before: int = player.inventory_state.count_item("wood")
	if not build_ui._prepare_block_placement(preview_target):
		_fail("A free ground cell was rejected by the placement preview.")
		return
	if build_ui.placement_preview == null or not build_ui.placement_panel.visible or player.inventory_state.count_item("wood") != preview_inventory_before:
		_fail("Placement preview must be visible without consuming the selected item.")
		return
	if not build_ui._confirm_block_placement():
		_fail("Confirming a valid placement preview did not place the block.")
		return
	if player.inventory_state.count_item("wood") != preview_inventory_before - 1 or not main_scene.placed_blocks.has(main_scene._block_key(preview_cell)):
		_fail("Confirmed placement did not atomically update inventory and world state.")
		return
	if not main_scene.remove_block(preview_cell):
		_fail("Preview test block could not be removed after confirmation.")
		return
	var cancel_cell := Vector3i(23, ceili(main_scene._cell_height(Vector2i(23, 20))), 20)
	var cancel_target := {"kind": "ground", "position": Vector3(23.5, main_scene._cell_height(Vector2i(23, 20)), 20.5)}
	if player.inventory_state.add_item("wood", 1) != 0:
		_fail("Could not seed a wood item for the cancellation test.")
		return
	player.set_interaction_mode("place", "wood")
	var wood_before_cancel: int = player.inventory_state.count_item("wood")
	if not build_ui._prepare_block_placement(cancel_target):
		_fail("A free cell was rejected before cancellation test.")
		return
	build_ui._cancel_block_placement()
	if build_ui.placement_panel.visible or build_ui.placement_preview != null or player.inventory_state.count_item("wood") != wood_before_cancel or main_scene.placed_blocks.has(main_scene._block_key(cancel_cell)):
		_fail("Cancelling a placement preview changed inventory or world state.")
		return
	player.set_interaction_mode("move")


	# Inventory is a separate, UI-independent data model. Capacity is injected,
	# so gameplay slot count is not silently fixed before product approval.
	var InventoryScript = load("res://scripts/inventory_state.gd")
	var inventory = InventoryScript.new(3, {"wood": 10, "stone": 5})
	if inventory.add_item("wood", 17) != 0:
		_fail("Inventory did not accept a valid multi-stack addition.")
		return
	if inventory.count_item("wood") != 17:
		_fail("Inventory stack merge/count is incorrect.")
		return
	if inventory.add_item("stone", 6) != 1:
		_fail("Inventory did not report the unaccepted remainder.")
		return
	if not inventory.can_add_item("wood", 3) or inventory.can_add_item("wood", 4):
		_fail("Inventory capacity preflight did not calculate partial-stack space correctly.")
		return
	if inventory.can_add_item("stone", 1):
		_fail("Inventory capacity preflight accepted an item when all slots were full.")
		return
	if not inventory.remove_item("wood", 12) or inventory.count_item("wood") != 5:
		_fail("Inventory removal across stacks is incorrect.")
		return
	var inventory_snapshot: Dictionary = inventory.to_dict()
	var restored_inventory = InventoryScript.new(3, {"wood": 10, "stone": 5})
	if not restored_inventory.load_dict(inventory_snapshot):
		_fail("Inventory snapshot could not be restored.")
		return
	if restored_inventory.count_item("wood") != 5 or restored_inventory.count_item("stone") != 5:
		_fail("Restored inventory contents do not match the saved snapshot.")
		return
	var invalid_snapshot := inventory_snapshot.duplicate(true)
	invalid_snapshot["slots"][0] = {"item_id": "wood", "amount": 999}
	if restored_inventory.load_dict(invalid_snapshot):
		_fail("Inventory accepted a stack exceeding its configured limit.")
		return
	if restored_inventory.count_item("wood") != 5:
		_fail("Rejected inventory data partially modified live state.")
		return

	# Profile and world registry are independent of any loaded scene/world.
	var SaveManager = load("res://scripts/game_save_manager.gd")
	var profile_data := {"player_id": "player_test", "display_name": "Test"}
	if not SaveManager.save_profile(profile_data):
		_fail("Player profile could not be saved.")
		return
	if SaveManager.load_profile() != profile_data:
		_fail("Player profile did not round-trip through persistence.")
		return
	if not SaveManager.create_world("ci_world_alpha", "Test World A", 13579):
		_fail("First independent world could not be registered.")
		return
	if not SaveManager.create_world("ci_world_beta", "Test World B", 24680):
		_fail("Second independent world could not be registered.")
		return
	if not SaveManager.create_world("ci_smoke_test", "Smoke Test World", 20261226):
		_fail("Deterministic runtime smoke world could not be registered.")
		return
	if SaveManager.create_world("ci_world_alpha", "Duplicate", 999):
		_fail("World registry accepted a duplicate world ID.")
		return
	if SaveManager.create_world("../escape", "Invalid", 1):
		_fail("World registry accepted an unsafe world ID.")
		return
	if not SaveManager.create_world("ci_world_manage", "Temporary World", 33333):
		_fail("World management test world could not be created.")
		return
	if not SaveManager.rename_world("ci_world_manage", "Renamed Test World"):
		_fail("World rename operation failed.")
		return
	var renamed_world_found := false
	for entry in SaveManager.list_worlds():
		if String(entry.get("world_id", "")) == "ci_world_manage" and String(entry.get("display_name", "")) == "Renamed Test World":
			renamed_world_found = true
	if not renamed_world_found:
		_fail("Renamed world name was not persisted in the registry.")
		return
	var managed_state := {"player_position": [2.0, 3.0, 4.0]}
	if not SaveManager.save_world_state("ci_world_manage", 33333, managed_state):
		_fail("World management test save could not be created.")
		return
	if not SaveManager.delete_world("ci_world_manage"):
		_fail("Inactive world deletion failed.")
		return
	if DirAccess.dir_exists_absolute(ProjectSettings.globalize_path("user://worlds/ci_world_manage")):
		_fail("Deleted world save directory was not removed.")
		return
	for entry in SaveManager.list_worlds():
		if String(entry.get("world_id", "")) == "ci_world_manage":
			_fail("Deleted world remained in the registry.")
			return
	var registered_worlds: Array[Dictionary] = SaveManager.list_worlds()
	if registered_worlds.size() != 4:
		_fail("World registry did not return both independent worlds.")
		return
	var seed_by_id := {}
	for entry in registered_worlds:
		seed_by_id[String(entry["world_id"])] = int(entry["world_seed"])
	if int(seed_by_id.get("ci_world_alpha", -1)) != 13579 or int(seed_by_id.get("ci_world_beta", -1)) != 24680 or not seed_by_id.has("world_default"):
		_fail("World registry did not preserve each world's unique seed.")
		return

	# Open the management screen from the in-game menu before exercising its actions.
	main_menu._on_open_menu_pressed()
	main_menu._on_manage_worlds_pressed()
	if not picker.visible or not main_menu.menu_open:
		_fail("World management could not be opened while the game was running.")
		return
	# Verify the world picker exposes management controls and requires confirmation
	# before changing the active world.
	if picker.rename_button == null or picker.delete_button == null or picker.switch_dialog == null or picker.rename_dialog == null or picker.delete_dialog == null:
		_fail("World picker management controls or confirmation dialogs are missing.")
		return
	var picker_active_id: String = String(main_scene.world_id)
	picker.active_world_id = picker_active_id
	picker._refresh_world_list(SaveManager.list_worlds(), picker_active_id)
	var beta_picker_index := -1
	for index in range(picker.world_list.item_count):
		var metadata: Dictionary = picker.world_list.get_item_metadata(index)
		if String(metadata.get("world_id", "")) == "ci_world_beta":
			beta_picker_index = index
			break
	if beta_picker_index < 0:
		_fail("World picker did not list the newly registered test world.")
		return
	picker.world_list.select(beta_picker_index)
	picker._on_world_selected(beta_picker_index)
	if not picker.switch_dialog.visible or main_scene.world_id != picker_active_id:
		_fail("Selecting another world changed the active world without confirmation.")
		return
	picker._cancel_pending_world_switch()
	if main_scene.world_id != picker_active_id or picker.world_list.selected < 0:
		_fail("Canceling world switch did not preserve the active world.")
		return
	picker._on_world_selected(beta_picker_index)
	picker._confirm_pending_world_switch()
	if main_scene.world_id != "ci_world_beta":
		_fail("Confirming world switch did not activate the selected world.")
		return
	var original_picker_index := -1
	for index in range(picker.world_list.item_count):
		var metadata: Dictionary = picker.world_list.get_item_metadata(index)
		if String(metadata.get("world_id", "")) == picker_active_id:
			original_picker_index = index
			break
	if original_picker_index < 0:
		_fail("Original active world disappeared from the picker.")
		return
	picker._on_world_selected(original_picker_index)
	picker._confirm_pending_world_switch()
	if main_scene.world_id != picker_active_id:
		_fail("Confirmed return to the original world failed.")
		return
	picker.world_list.select(beta_picker_index)
	picker._on_rename_world()
	if not picker.rename_dialog.visible:
		_fail("Rename action did not open its dialog.")
		return
	picker.rename_input.text = "Renamed UI World"
	picker._confirm_rename_world()
	var renamed_beta_index := -1
	for index in range(picker.world_list.item_count):
		var metadata: Dictionary = picker.world_list.get_item_metadata(index)
		if String(metadata.get("world_id", "")) == "ci_world_beta":
			renamed_beta_index = index
			if picker.world_list.get_item_text(index) != "Renamed UI World":
				_fail("World picker did not refresh the renamed world label.")
				return
	if renamed_beta_index < 0:
		_fail("Renamed world disappeared from the picker.")
		return
	picker.world_list.select(renamed_beta_index)
	picker._on_delete_world()
	if not picker.delete_dialog.visible:
		_fail("Delete action did not request confirmation.")
		return
	picker._cancel_pending_delete()
	if not SaveManager.rename_world("ci_world_beta", "Test World B"):
		_fail("World picker test could not restore the original test world name.")
		return
	picker._refresh_world_list(SaveManager.list_worlds(), picker_active_id)
	picker._select_list_item(picker_active_id)
	main_menu._on_world_picker_close_requested()
	main_menu._on_continue_pressed()
	if main_menu.menu_open or not main_scene.get_node("BuildUI").visible:
		_fail("Returning from world management did not resume gameplay.")
		return

	# Verify that the actual Player inventory model participates in world-state save/restore.
	var runtime_world_id: String = String(main_scene.world_id)
	var runtime_world_seed: int = int(main_scene.world_seed)
	var runtime_inventory = InventoryScript.new(3, {"wood": 10, "stone": 5})
	if runtime_inventory.add_item("wood", 7) != 0:
		_fail("Runtime inventory setup could not add wood.")
		return
	player.inventory_state = runtime_inventory
	player.global_position = Vector3(3.5, 5.0, -2.25)
	if not main_scene._save_player_state():
		_fail("Runtime player state with inventory could not be saved.")
		return
	player.inventory_state = InventoryScript.new(3, {"wood": 10, "stone": 5})
	player.global_position = Vector3.ZERO
	main_scene._restore_player_state()
	if player.inventory_state.count_item("wood") != 7:
		_fail("Runtime inventory was not restored from the active world's player state.")
		return
	if not player.global_position.is_equal_approx(Vector3(3.5, 5.0, -2.25)):
		_fail("Runtime player position was not restored together with inventory.")
		return

	# Recreate the scene to verify persistence across a full runtime teardown/restart.
	main_scene.queue_free()
	await process_frame
	await process_frame
	main_scene = packed_scene.instantiate()
	main_scene.world_id = "ci_smoke_test"
	root.add_child(main_scene)
	player = main_scene.get_node_or_null("Player") as CharacterBody3D
	if player == null:
		_fail("Player node was not initialized after scene recreation.")
		return
	# Freeze physics before the first frame so gravity/floor settling cannot alter
	# the persisted coordinates while this persistence assertion is running.
	player.set_physics_process(false)
	var restart_picker = main_scene.get_node_or_null("WorldPicker")
	var restart_wait_frames := 0
	while (restart_picker == null or restart_picker.world_list == null or restart_picker.world_list.item_count == 0) and restart_wait_frames < 8:
		await process_frame
		restart_wait_frames += 1
	if restart_picker == null or restart_picker.world_list == null or restart_picker.world_list.item_count == 0:
		_fail("World picker did not initialize after scene recreation.")
		return
	var restart_selected: Dictionary = restart_picker.world_list.get_item_metadata(restart_picker.world_list.selected)
	var restart_selected_id: String = String(restart_selected.get("world_id", ""))
	while main_scene.world_id != restart_selected_id and restart_wait_frames < 16:
		await process_frame
		restart_wait_frames += 1
	if main_scene.world_id != restart_selected_id:
		_fail("World picker did not finish selecting a world after scene recreation.")
		return
	if not main_scene.activate_world(runtime_world_id, runtime_world_seed):
		_fail("Could not reactivate the persisted world after scene recreation.")
		return
	await process_frame
	if player.inventory_state == null:
		_fail("Player inventory model was not initialized after scene recreation.")
		return
	if player.inventory_state.count_item("wood") != 7:
		_fail("Runtime inventory did not survive scene teardown and recreation.")
		return
	if not player.global_position.is_equal_approx(Vector3(3.5, 5.0, -2.25)):
		_fail("Player position did not survive scene teardown and recreation.")
		return

	# Verify v1 -> v2 migration is in-memory and non-destructive until an explicit save.
	var legacy_path := "user://worlds/ci_world_legacy/player_state.json"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(legacy_path.get_base_dir()))
	var legacy_payload := {
		"schema_version": 1,
		"world_id": "ci_world_legacy",
		"world_seed": 97531,
		"state": {"player_position": [1.0, 2.0, 3.0]}
	}
	var legacy_file := FileAccess.open(legacy_path, FileAccess.WRITE)
	if legacy_file == null:
		_fail("Could not create a legacy player-state fixture.")
		return
	legacy_file.store_string(JSON.stringify(legacy_payload))
	legacy_file.close()
	var migrated_legacy: Dictionary = SaveManager.load_world_state("ci_world_legacy", 97531)
	if migrated_legacy.is_empty() or migrated_legacy.get("player_position", []).size() != 3:
		_fail("Legacy v1 player state was not migrated to the current in-memory format.")
		return
	var legacy_read := FileAccess.open(legacy_path, FileAccess.READ)
	var legacy_disk_payload: Variant = JSON.parse_string(legacy_read.get_as_text())
	legacy_read.close()
	if not legacy_disk_payload is Dictionary or int(legacy_disk_payload.get("schema_version", 0)) != 1:
		_fail("Reading a legacy state destructively rewrote its source file.")
		return
	if not SaveManager.save_world_state("ci_world_legacy", 97531, migrated_legacy):
		_fail("Migrated legacy state could not be saved in the current schema.")
		return
	var upgraded_file := FileAccess.open(legacy_path, FileAccess.READ)
	var upgraded_payload: Variant = JSON.parse_string(upgraded_file.get_as_text())
	upgraded_file.close()
	if not upgraded_payload is Dictionary or int(upgraded_payload.get("schema_version", 0)) != 2:
		_fail("Explicitly saving a migrated state did not upgrade its schema version.")
		return

	# Unknown future schemas must be rejected without modifying the source.
	var future_path := "user://worlds/ci_world_future/player_state.json"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(future_path.get_base_dir()))
	var future_source := JSON.stringify({
		"schema_version": 999,
		"world_id": "ci_world_future",
		"world_seed": 12345,
		"state": {"player_position": [9, 8, 7]}
	})
	var future_file := FileAccess.open(future_path, FileAccess.WRITE)
	if future_file == null:
		_fail("Could not create an unknown-schema fixture.")
		return
	future_file.store_string(future_source)
	future_file.close()
	if not SaveManager.load_world_state("ci_world_future", 12345).is_empty():
		_fail("Unknown future player-state schema was accepted.")
		return
	var future_check := FileAccess.open(future_path, FileAccess.READ)
	var future_after := future_check.get_as_text()
	future_check.close()
	if future_after != future_source:
		_fail("Unknown future schema source file was modified during rejection.")
		return
	var alpha_state := {"player_position": [11.5, 3.0, -7.25], "inventory": {"schema_version": 1, "slot_count": 0, "stack_limits": {}, "slots": []}}
	var beta_state := {"player_position": [-21.0, 4.0, 18.5]}
	if not SaveManager.save_world_state("ci_world_alpha", 13579, alpha_state):
		_fail("World A player state could not be saved.")
		return
	if not SaveManager.save_world_state("ci_world_beta", 24680, beta_state):
		_fail("World B player state could not be saved.")
		return
	var loaded_alpha: Dictionary = SaveManager.load_world_state("ci_world_alpha", 13579)
	var loaded_beta: Dictionary = SaveManager.load_world_state("ci_world_beta", 24680)
	var loaded_alpha_position: Array = loaded_alpha.get("player_position", [])
	var loaded_beta_position: Array = loaded_beta.get("player_position", [])
	if loaded_alpha_position.size() != 3 or not is_equal_approx(float(loaded_alpha_position[0]), 11.5) or not is_equal_approx(float(loaded_alpha_position[1]), 3.0) or not is_equal_approx(float(loaded_alpha_position[2]), -7.25):
		_fail("World A player position did not round-trip independently.")
		return
	if loaded_beta_position.size() != 3 or not is_equal_approx(float(loaded_beta_position[0]), -21.0) or not is_equal_approx(float(loaded_beta_position[1]), 4.0) or not is_equal_approx(float(loaded_beta_position[2]), 18.5):
		_fail("World B player position did not round-trip independently.")
		return
	var loaded_inventory: Variant = loaded_alpha.get("inventory", null)
	if not loaded_inventory is Dictionary:
		_fail("World A inventory payload is missing or is not an object.")
		return
	if int(loaded_inventory.get("schema_version", 0)) != 1:
		_fail("World A inventory schema version was not preserved.")
		return
	var loaded_inventory_slots: Variant = loaded_inventory.get("slots", null)
	if not loaded_inventory_slots is Array or not loaded_inventory_slots.is_empty():
		_fail("World A inventory slots were not preserved as an empty array.")
		return
	if not SaveManager.load_world_state("ci_world_alpha", 24680).is_empty():
		_fail("World state was accepted with a mismatched World Seed.")
		return

	# Simulate interruption after the primary file was moved to its backup.
	var alpha_state_path := "user://worlds/ci_world_alpha/player_state.json"
	var alpha_backup_path := alpha_state_path + ".bak"
	var backup_rename_error := DirAccess.rename_absolute(
		ProjectSettings.globalize_path(alpha_state_path),
		ProjectSettings.globalize_path(alpha_backup_path)
	)
	if backup_rename_error != OK:
		_fail("Could not simulate interrupted player-state replacement.")
		return
	if not SaveManager.load_world_state("ci_world_alpha", 24680).is_empty():
		_fail("Backup state was accepted with a mismatched World Seed.")
		return
	if not FileAccess.file_exists(alpha_state_path) or FileAccess.file_exists(alpha_backup_path):
		_fail("Player-state backup was not restored to its primary path.")
		return
	var recovered_alpha: Dictionary = SaveManager.load_world_state("ci_world_alpha", 13579)
	var recovered_position: Array = recovered_alpha.get("player_position", [])
	if recovered_position.size() != 3 or not is_equal_approx(float(recovered_position[0]), 11.5):
		_fail("Recovered player-state backup does not belong to World A.")
		return

	if SaveManager.save_world_state("../escape", 1, alpha_state):
		_fail("World state accepted an unsafe world ID.")
		return

	if not main_scene.activate_world("ci_world_beta", 24680):
		_fail("Runtime could not activate a selected independent world.")
		return
	if main_scene.world_id != "ci_world_beta" or main_scene.world_seed != 24680:
		_fail("Runtime did not apply the selected world's identity and seed.")
		return
	if main_scene.activate_world("ci_world_alpha", 13579) == false or main_scene.world_id != "ci_world_alpha":
		_fail("Runtime could not switch between independent worlds.")
		return

	# A world with no prior player_state must not inherit another world's inventory.
	if main_scene.activate_world(runtime_world_id, runtime_world_seed) == false:
		_fail("Runtime could not return to the original smoke-test world.")
		return
	player = main_scene.get_node_or_null("Player") as CharacterBody3D
	if player.inventory_state.count_item("wood") != 7:
		_fail("Returning to World A did not restore its independent inventory.")
		return
	if main_scene.activate_world("ci_world_beta", 24680) == false:
		_fail("Runtime could not switch back to World B.")
		return
	if player.inventory_state.count_item("wood") != 0:
		_fail("World B inherited World A inventory instead of starting empty.")
		return
	var beta_runtime_inventory = InventoryScript.new(2, {"stone": 5})
	if beta_runtime_inventory.add_item("stone", 3) != 0:
		_fail("World B inventory setup failed.")
		return
	player.inventory_state = beta_runtime_inventory
	if main_scene.activate_world("ci_smoke_test", 20261226) == false:
		_fail("Runtime could not return to World A after editing World B inventory.")
		return
	if player.inventory_state.count_item("wood") != 7 or player.inventory_state.count_item("stone") != 0:
		_fail("World A inventory was contaminated by World B changes; world=%s seed=%d wood=%d stone=%d." % [main_scene.world_id, main_scene.world_seed, player.inventory_state.count_item("wood"), player.inventory_state.count_item("stone")])
		return
	if main_scene.activate_world("ci_world_beta", 24680) == false:
		_fail("Runtime could not restore World B after switching away.")
		return
	if player.inventory_state.count_item("stone") != 3 or player.inventory_state.count_item("wood") != 0:
		_fail("World B inventory did not remain independent after switching.")
		return

	# Exercise the player-facing tree interaction after all pathfinding checks.
	if not main_scene.activate_world("ci_smoke_test", 20261226):
		_fail("Could not reactivate the tree-interaction test world.")
		return
	# World switching can invalidate stale references held by earlier UI checks.
	build_ui = main_scene.get_node_or_null("BuildUI")
	if build_ui == null or not is_instance_valid(build_ui):
		_fail("BuildUI was not available after returning to the resource test world.")
		return
	main_scene.removed_obstacles.erase(main_scene._obstacle_key(Vector2i(4, 0)))
	main_scene._rebuild_loaded_chunks()
	await process_frame
	player.global_position = Vector3(2.5, main_scene._cell_height(Vector2i(4, 0)) + 1.0, 0.5)
	player.get_node("Visual").rotation.y = -PI / 2.0
	if not player.interact_with_tree(Vector2i(4, 0)):
		_fail("Player could not harvest the tree selected by a screen tap.")
		return
	print("SMOKE_STAGE_TREE_HARVESTED")
	if player.inventory_state.count_item("wood") != 10:
		_fail("Tree harvest did not add three wood items to the existing inventory.")
		return
	if not player.interact_with_rock("stone_01"):
		_fail("Player could not collect the selected stone resource node.")
		return
	print("SMOKE_STAGE_ROCK_HARVESTED")
	# Let Godot process the resource node queued for deletion before the test
	# inspects UI controls and reads the just-written world delta.
	await process_frame
	print("SMOKE_STAGE_ROCK_FREE_PROCESSED")
	if player.inventory_state.count_item("stone") != 2 or not main_scene.removed_resources.has("stone_01"):
		_fail("Stone collection did not update inventory and persisted resource state.")
		return
	print("SMOKE_STAGE_BEFORE_INVENTORY_UI_REFRESH")
	build_ui._refresh_inventory_ui()
	print("SMOKE_STAGE_AFTER_INVENTORY_UI_REFRESH")
	if build_ui.inventory_slot_buttons.is_empty() or not build_ui.inventory_slot_buttons[0].text.contains("Дерево") or not build_ui.inventory_slot_buttons[0].text.contains("10"):
		_fail("Inventory slot UI did not show the collected wood stack.")
		return
	if not player.select_inventory_slot(0) or player.selected_block_id != "wood":
		_fail("Selecting a populated inventory slot did not update the selected item.")
		return
	var stone_button := build_ui.inventory_buttons.get("stone") as Button
	if stone_button == null or not stone_button.text.contains("2"):
		_fail("Inventory UI did not refresh the collected stone count.")
		return
	print("SMOKE_STAGE_BEFORE_RESOURCE_DELTA_READ")
	var resource_delta_file := FileAccess.open(main_scene._world_delta_path(), FileAccess.READ)
	if resource_delta_file == null:
		_fail("Resource world delta could not be opened for persistence verification.")
		return
	var resource_delta_data: Variant = JSON.parse_string(resource_delta_file.get_as_text())
	resource_delta_file.close()
	if not resource_delta_data is Dictionary:
		_fail("Resource world delta is not a valid JSON object.")
		return
	var saved_resources: Variant = resource_delta_data.get("removed_resources", null)
	if not saved_resources is Dictionary or not saved_resources.has("stone_01"):
		_fail("Collected stone resource removal was not persisted in the world delta.")
		return
	print("SMOKE_STAGE_DELTA_RELOADED")
	var transaction_saved_state: Dictionary = SaveManagerScript.load_world_state(main_scene.world_id, main_scene.world_seed)
	var transaction_saved_inventory: Variant = transaction_saved_state.get("inventory", null)
	if not transaction_saved_inventory is Dictionary:
		_fail("Resource collection did not immediately persist its inventory snapshot.")
		return
	var transaction_saved_slots: Variant = transaction_saved_inventory.get("slots", null)
	if not transaction_saved_slots is Array:
		_fail("Resource collection persisted an invalid inventory snapshot.")
		return
	var saved_wood_count := 0
	var saved_stone_count := 0
	for saved_slot in transaction_saved_slots:
		if saved_slot is Dictionary:
			match String(saved_slot.get("item_id", "")):
				"wood":
					saved_wood_count += int(saved_slot.get("amount", 0))
				"stone":
					saved_stone_count += int(saved_slot.get("amount", 0))
	if saved_wood_count != 10 or saved_stone_count != 2:
		_fail("Resource collection did not atomically persist world and inventory changes.")
		return
	player.reset_inventory_state()
	main_scene._restore_player_state()
	print("SMOKE_STAGE_PLAYER_STATE_RESTORED")
	if player.inventory_state.count_item("wood") != 10 or player.inventory_state.count_item("stone") != 2:
		_fail("Collected wood/stone inventory did not survive player-state restoration.")
		return
	if not main_scene.removed_obstacles.has(main_scene._obstacle_key(Vector2i(4, 0))):
		_fail("Tree interaction did not persist the harvested tree removal.")
		return
	await process_frame
	var harvested_chunk := main_scene.loaded_chunks.get(Vector2i(0, 0)) as Node3D
	if harvested_chunk != null and harvested_chunk.get_node_or_null("Obstacle_4_0") != null:
		_fail("Harvested tree was still rendered after the world rebuild.")
		return

	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://profile/profile.json"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://worlds/index.json"))

	DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
	if FileAccess.file_exists(backup_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(backup_path))
	if FileAccess.file_exists(temporary_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary_path))

	print("SMOKE_STAGE_COMPLETE")
	print("SMOKE_TEST_OK: 3x3 streaming; seeded terrain; mixed HeightMap/concave terrain collision; digging transaction; tree/A* navigation; player movement; touch build controls; player hit-to-place/remove routing; atomic world delta recovery; profile round-trip; world registry; default world creation; runtime world switching with independent seeds; isolated per-world player state persistence and seed validation.")
	quit(0)


func _check_chunk_contents(chunks: Node3D) -> bool:
	for chunk in chunks.get_children():
		if not chunk is StaticBody3D:
			_fail("A terrain chunk is not a StaticBody3D.")
			return false
		if not chunk.is_in_group("terrain_ground"):
			_fail("A terrain chunk is missing the terrain_ground group.")
			return false

		var terrain_mesh := chunk.get_node_or_null("TerrainMesh") as MeshInstance3D
		if terrain_mesh == null or terrain_mesh.mesh == null:
			_fail("A terrain chunk has no render mesh.")
			return false
		if terrain_mesh.mesh.get_surface_count() != 1:
			_fail("A terrain chunk must contain exactly one merged mesh surface.")
			return false

		var collision := chunk.get_node_or_null("CollisionShape3D") as CollisionShape3D
		if collision == null or collision.shape == null:
			_fail("A terrain chunk has no collision shape.")
			return false
		var world = chunks.get_parent()
		var chunk_x := floori(chunk.position.x / 16.0)
		var chunk_z := floori(chunk.position.z / 16.0)
		var expects_concave := bool(world.call("_chunk_requires_terrain_cell_mesh", chunk_x, chunk_z))
		if expects_concave:
			if not collision.shape is ConcavePolygonShape3D or collision.position != Vector3.ZERO:
				_fail("A modified terrain chunk must use an origin-aligned ConcavePolygonShape3D.")
				return false
		else:
			if not collision.shape is HeightMapShape3D:
				_fail("An intact terrain chunk must retain its HeightMapShape3D collider.")
				return false
			var heightmap := collision.shape as HeightMapShape3D
			if heightmap.map_width != 17 or heightmap.map_depth != 17 or heightmap.map_data.size() != 289:
				_fail("Terrain heightmap dimensions or data size are invalid.")
				return false
	return true


func _test_terrain_cell_mesh_builder() -> bool:
	var heights := PackedFloat32Array()
	for index in range(16):
		heights.append(2.0)

	var intact := TerrainCellMeshBuilder.build_chunk(3, Vector2i.ZERO, heights, {})
	if intact.is_empty():
		_fail("Terrain mesh prototype failed to build an intact chunk.")
		return false
	var intact_mesh := intact["mesh"] as ArrayMesh
	var intact_vertices: PackedVector3Array = intact_mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	if intact_vertices.size() != 54:
		_fail("Intact 3x3 terrain chunk should contain 18 top triangles.")
		return false

	var single_removed := {"1,1": true}
	var dug := TerrainCellMeshBuilder.build_chunk(3, Vector2i.ZERO, heights, single_removed)
	if dug.is_empty():
		_fail("Terrain mesh prototype failed to build a chunk with one removed cell.")
		return false
	var dug_mesh := dug["mesh"] as ArrayMesh
	var dug_vertices: PackedVector3Array = dug_mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var dug_collision := dug["collision"] as ConcavePolygonShape3D
	var dug_faces: PackedVector3Array = dug_collision.get_faces()
	if dug_vertices.size() != 78 or dug_faces.size() != dug_vertices.size():
		_fail("One removed cell must produce 8 tops, a bottom and 4 side walls in both mesh and collision.")
		return false
	if _count_triangles_with_all_y(dug_vertices, 2.0) != 16:
		_fail("Removing one cell changed the top surface of a neighboring cell.")
		return false
	for index in range(dug_vertices.size()):
		if dug_vertices[index].distance_to(dug_faces[index]) > 0.0001:
			_fail("Terrain visual and collision triangle data are not identical.")
			return false

	var adjacent_removed := {"1,1": true, "2,1": true}
	var adjacent := TerrainCellMeshBuilder.build_chunk(3, Vector2i.ZERO, heights, adjacent_removed)
	var adjacent_mesh := adjacent["mesh"] as ArrayMesh
	var adjacent_vertices: PackedVector3Array = adjacent_mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	if adjacent_vertices.size() != 84:
		_fail("Adjacent removed cells must not generate an internal wall; the pair is at the chunk edge, so only 5 exposed walls are expected.")
		return false

	var world_edge := TerrainCellMeshBuilder.build_chunk(
		2, Vector2i(-128, -128),
		PackedFloat32Array([2.0, 2.0, 2.0, 2.0, 2.0, 2.0, 2.0, 2.0, 2.0]),
		{}, null, Vector2i(-128, -128), Vector2i(128, 128)
	)
	var world_edge_mesh := world_edge["mesh"] as ArrayMesh
	var world_edge_vertices: PackedVector3Array = world_edge_mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var world_edge_faces: PackedVector3Array = (world_edge["collision"] as ConcavePolygonShape3D).get_faces()
	if (
		_count_triangles_with_all_x(world_edge_vertices, 0.0) != 4
		or _count_triangles_with_all_z(world_edge_vertices, 0.0) != 4
		or world_edge_faces.size() != world_edge_vertices.size()
	):
		_fail("Terrain mesh builder did not preserve the outer world boundary walls and matching collision.")
		return false

	var cross_chunk_removed := {"2,0": true}
	var edge_chunk := TerrainCellMeshBuilder.build_chunk(
		2, Vector2i.ZERO, PackedFloat32Array([2.0, 2.0, 2.0, 2.0, 2.0, 2.0, 2.0, 2.0, 2.0]),
		cross_chunk_removed
	)
	var edge_mesh := edge_chunk["mesh"] as ArrayMesh
	var edge_vertices: PackedVector3Array = edge_mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	if edge_vertices.size() != 30:
		_fail("A removed cell across a chunk boundary did not create the exposed side wall (expected 4 tops plus one wall).")
		return false

	print("SMOKE_TERRAIN_CELL_MESH_OK")
	return true


func _count_triangles_with_all_y(vertices: PackedVector3Array, target_y: float) -> int:
	var count := 0
	for index in range(0, vertices.size(), 3):
		if (
			is_equal_approx(vertices[index].y, target_y)
			and is_equal_approx(vertices[index + 1].y, target_y)
			and is_equal_approx(vertices[index + 2].y, target_y)
		):
			count += 1
	return count


func _fail(message: String) -> void:
	push_error("SMOKE_TEST_FAILED: " + message)
	quit(1)


func _test_terrain_collision_physics() -> bool:
	var heights := PackedFloat32Array()
	for index in range(16):
		heights.append(2.0)
	var built := TerrainCellMeshBuilder.build_chunk(3, Vector2i.ZERO, heights, {"1,1": true})
	if built.is_empty():
		_fail("Physics spike could not build the terrain collision prototype.")
		return false

	var terrain_body := StaticBody3D.new()
	terrain_body.name = "TerrainPhysicsSpike"
	var terrain_collision := CollisionShape3D.new()
	terrain_collision.shape = built["collision"]
	terrain_body.add_child(terrain_collision)
	root.add_child(terrain_body)

	var stander := _create_physics_spike_character("TerrainStandProbe", Vector3(0.5, 4.0, 0.5))
	var digger := _create_physics_spike_character("TerrainDigProbe", Vector3(1.5, 4.0, 1.5))
	root.add_child(stander)
	root.add_child(digger)

	for frame in range(180):
		for actor in [stander, digger]:
			actor.velocity.y -= 9.8 / 60.0
			actor.move_and_slide()
		await physics_frame

	if not stander.is_on_floor() or absf(stander.global_position.y - 2.4) > 0.12:
		_fail("CharacterBody3D did not remain supported by the intact terrain surface (y=%f)." % stander.global_position.y)
		return false
	if not digger.is_on_floor() or absf(digger.global_position.y - 0.4) > 0.12:
		_fail("CharacterBody3D did not fall into the removed cell and land on its bottom (y=%f)." % digger.global_position.y)
		return false

	var space := root.get_world_3d().direct_space_state
	var bottom_query := PhysicsRayQueryParameters3D.create(Vector3(1.5, 1.0, 1.5), Vector3(1.5, -1.0, 1.5))
	bottom_query.exclude = [stander.get_rid(), digger.get_rid()]
	var bottom_hit: Dictionary = space.intersect_ray(bottom_query)
	if bottom_hit.is_empty() or absf(float(bottom_hit.position.y)) > 0.02:
		_fail("Raycast did not hit the actual bottom of the terrain cavity.")
		return false

	var wall_query := PhysicsRayQueryParameters3D.create(Vector3(0.5, 1.0, 1.5), Vector3(1.5, 1.0, 1.5))
	wall_query.exclude = [stander.get_rid(), digger.get_rid()]
	var wall_hit := space.intersect_ray(wall_query)
	if wall_hit.is_empty() or absf(float(wall_hit.position.x) - 1.0) > 0.02:
		_fail("Raycast did not hit the exposed vertical cavity wall.")
		return false

	stander.queue_free()
	digger.queue_free()
	terrain_body.queue_free()
	await process_frame
	print("SMOKE_TERRAIN_CONCAVE_PHYSICS_OK")
	return true


func _create_physics_spike_character(character_name: String, spawn_position: Vector3) -> CharacterBody3D:
	var actor := CharacterBody3D.new()
	actor.name = character_name
	actor.position = spawn_position
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.2
	capsule.height = 0.8
	var collision := CollisionShape3D.new()
	collision.shape = capsule
	actor.add_child(collision)
	return actor


func _test_terrain_mesh_build_cost() -> bool:
	var heights := PackedFloat32Array()
	for index in range(17 * 17):
		heights.append(2.0)

	var chunk_origins: Array[Vector2i] = []
	for z in [-16, 0, 16]:
		for x in [-16, 0, 16]:
			chunk_origins.append(Vector2i(x, z))

	var scenarios := {
		"intact": {},
		"sparse": {},
		"dense": {}
	}
	for origin in chunk_origins:
		scenarios["sparse"]["%d,%d" % [origin.x + 8, origin.y + 8]] = true
		for z in range(6, 10):
			for x in range(6, 10):
				scenarios["dense"]["%d,%d" % [origin.x + x, origin.y + z]] = true

	var timings: Dictionary = {}
	var vertex_totals: Dictionary = {}
	for scenario_name in ["intact", "sparse", "dense"]:
		var samples: Array[int] = []
		for repeat in range(5):
			var started := Time.get_ticks_usec()
			var total_vertices := 0
			for origin in chunk_origins:
				var built := TerrainCellMeshBuilder.build_chunk(
					16, origin, heights, scenarios[scenario_name]
				)
				if built.is_empty():
					_fail("Terrain chunk benchmark failed to build scenario %s." % scenario_name)
					return false
				var mesh := built["mesh"] as ArrayMesh
				var vertices: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
				total_vertices += vertices.size()
			samples.append(Time.get_ticks_usec() - started)
			vertex_totals[scenario_name] = total_vertices
		samples.sort()
		timings[scenario_name] = samples[2]

	print((
		"SMOKE_TERRAIN_BUILD_BENCHMARK: chunks=9 chunk_size=16 repeats=5 median "
		+ "intact_us=%d sparse_us=%d dense_us=%d "
		+ "intact_vertices=%d sparse_vertices=%d dense_vertices=%d"
	) % [
		int(timings["intact"]), int(timings["sparse"]), int(timings["dense"]),
		int(vertex_totals["intact"]), int(vertex_totals["sparse"]), int(vertex_totals["dense"])
	])
	return true


func _test_terrain_collision_rebuild() -> bool:
	var heights := PackedFloat32Array()
	for index in range(17 * 17):
		heights.append(2.0)

	var origins: Array[Vector2i] = []
	for z in [-16, 0, 16]:
		for x in [-16, 0, 16]:
			origins.append(Vector2i(x, z))

	var bodies: Array[StaticBody3D] = []
	var collision_nodes: Array[CollisionShape3D] = []
	var intact_shapes: Array[ConcavePolygonShape3D] = []
	var removed_cells: Dictionary = {}
	for origin in origins:
		removed_cells["%d,%d" % [origin.x + 8, origin.y + 8]] = true
		var intact := TerrainCellMeshBuilder.build_chunk(16, origin, heights, {})
		if intact.is_empty():
			_fail("Could not build intact collision for the replacement benchmark.")
			return false
		var body := StaticBody3D.new()
		body.position = Vector3(origin.x, 0.0, origin.y)
		var collision_node := CollisionShape3D.new()
		collision_node.shape = intact["collision"]
		body.add_child(collision_node)
		root.add_child(body)
		bodies.append(body)
		collision_nodes.append(collision_node)
		intact_shapes.append(intact["collision"])

	await physics_frame
	var space := root.get_world_3d().direct_space_state
	var baseline_query := PhysicsRayQueryParameters3D.create(Vector3(8.5, 3.0, 8.5), Vector3(8.5, -1.0, 8.5))
	var baseline_hit := space.intersect_ray(baseline_query)
	if baseline_hit.is_empty() or absf(float(baseline_hit.position.y) - 2.0) > 0.02:
		_fail("Initial intact collision shape did not expose the expected terrain top.")
		return false

	var samples: Array[int] = []
	for repeat in range(5):
		var started := Time.get_ticks_usec()
		for index in range(origins.size()):
			var dug := TerrainCellMeshBuilder.build_chunk(16, origins[index], heights, removed_cells)
			if dug.is_empty():
				_fail("Could not build replacement terrain collision shape.")
				return false
			collision_nodes[index].shape = dug["collision"]
		await physics_frame
		samples.append(Time.get_ticks_usec() - started)

		var cavity_query := PhysicsRayQueryParameters3D.create(Vector3(8.5, 3.0, 8.5), Vector3(8.5, -1.0, 8.5))
		var cavity_hit := space.intersect_ray(cavity_query)
		if cavity_hit.is_empty() or absf(float(cavity_hit.position.y)) > 0.02:
			_fail("Replacing a live collision shape did not expose the new cavity bottom.")
			return false
		var neighbor_query := PhysicsRayQueryParameters3D.create(Vector3(7.5, 3.0, 8.5), Vector3(7.5, -1.0, 8.5))
		var neighbor_hit: Dictionary = space.intersect_ray(neighbor_query)
		if neighbor_hit.is_empty() or absf(float(neighbor_hit.position.y) - 2.0) > 0.02:
			_fail("Replacing a live collision shape altered an adjacent intact terrain cell.")
			return false

		for index in range(collision_nodes.size()):
			collision_nodes[index].shape = intact_shapes[index]
		await physics_frame

	samples.sort()
	print("SMOKE_TERRAIN_COLLISION_REBUILD_BENCHMARK: chunks=9 repeats=5 median_us=%d" % samples[2])
	for body in bodies:
		body.queue_free()
	await process_frame
	return true


func _test_terrain_chunk_boundary_physics() -> bool:
	var heights := PackedFloat32Array()
	for index in range(17 * 17):
		heights.append(2.0)
	var removed_cells := {"15,8": true, "16,8": true}
	var left_built := TerrainCellMeshBuilder.build_chunk(16, Vector2i.ZERO, heights, removed_cells)
	var right_built := TerrainCellMeshBuilder.build_chunk(16, Vector2i(16, 0), heights, removed_cells)
	if left_built.is_empty() or right_built.is_empty():
		_fail("Could not build terrain collision across the chunk boundary.")
		return false

	var left_body := StaticBody3D.new()
	var left_collision := CollisionShape3D.new()
	left_collision.shape = left_built["collision"]
	left_body.add_child(left_collision)
	root.add_child(left_body)

	var right_body := StaticBody3D.new()
	right_body.position.x = 16.0
	var right_collision := CollisionShape3D.new()
	right_collision.shape = right_built["collision"]
	right_body.add_child(right_collision)
	root.add_child(right_body)
	await physics_frame

	var space := root.get_world_3d().direct_space_state
	for hole_x in [15.5, 16.5]:
		var bottom_query := PhysicsRayQueryParameters3D.create(
			Vector3(hole_x, 3.0, 8.5), Vector3(hole_x, -1.0, 8.5)
		)
		var bottom_hit := space.intersect_ray(bottom_query)
		if bottom_hit.is_empty() or absf(float(bottom_hit.position.y)) > 0.02:
			_fail("A dug cell on the chunk boundary did not expose its bottom.")
			return false

	for intact_x in [14.5, 17.5]:
		var top_query := PhysicsRayQueryParameters3D.create(
			Vector3(intact_x, 3.0, 8.5), Vector3(intact_x, -1.0, 8.5)
		)
		var top_hit := space.intersect_ray(top_query)
		if top_hit.is_empty() or absf(float(top_hit.position.y) - 2.0) > 0.02:
			_fail("An intact cell beside the chunk boundary excavation lost its top surface.")
			return false

	var internal_wall_query := PhysicsRayQueryParameters3D.create(
		Vector3(15.5, 1.0, 8.5), Vector3(16.5, 1.0, 8.5)
	)
	if not space.intersect_ray(internal_wall_query).is_empty():
		_fail("Adjacent removed cells across two chunks generated an internal wall.")
		return false

	var left_wall_query := PhysicsRayQueryParameters3D.create(
		Vector3(14.5, 1.0, 8.5), Vector3(15.5, 1.0, 8.5)
	)
	var left_wall_hit := space.intersect_ray(left_wall_query)
	if left_wall_hit.is_empty() or absf(float(left_wall_hit.position.x) - 15.0) > 0.02:
		_fail("The exposed wall at the left side of the cross-chunk excavation is missing.")
		return false

	var right_wall_query := PhysicsRayQueryParameters3D.create(
		Vector3(17.5, 1.0, 8.5), Vector3(16.5, 1.0, 8.5)
	)
	var right_wall_hit := space.intersect_ray(right_wall_query)
	if right_wall_hit.is_empty() or absf(float(right_wall_hit.position.x) - 17.0) > 0.02:
		_fail("The exposed wall at the right side of the cross-chunk excavation is missing.")
		return false

	left_body.queue_free()
	right_body.queue_free()
	await process_frame
	print("SMOKE_TERRAIN_CROSS_CHUNK_PHYSICS_OK")
	return true


func _count_triangles_with_all_x(vertices: PackedVector3Array, target_x: float) -> int:
	var count := 0
	for index in range(0, vertices.size(), 3):
		if (
			is_equal_approx(vertices[index].x, target_x)
			and is_equal_approx(vertices[index + 1].x, target_x)
			and is_equal_approx(vertices[index + 2].x, target_x)
		):
			count += 1
	return count


func _count_triangles_with_all_z(vertices: PackedVector3Array, target_z: float) -> int:
	var count := 0
	for index in range(0, vertices.size(), 3):
		if (
			is_equal_approx(vertices[index].z, target_z)
			and is_equal_approx(vertices[index + 1].z, target_z)
			and is_equal_approx(vertices[index + 2].z, target_z)
		):
			count += 1
	return count


func _test_world_modified_chunk_creation(world) -> bool:
	var probe_parent := Node3D.new()
	root.add_child(probe_parent)
	world.set("removed_terrain_cells", {"15,8": true})

	var modified_chunk: StaticBody3D = world.call("_create_chunk", probe_parent, 0, 0) as StaticBody3D
	var boundary_neighbor: StaticBody3D = world.call("_create_chunk", probe_parent, 1, 0) as StaticBody3D
	var untouched_chunk: StaticBody3D = world.call("_create_chunk", probe_parent, 2, 0) as StaticBody3D
	if modified_chunk == null or boundary_neighbor == null or untouched_chunk == null:
		_fail("World runtime failed to create one of the terrain chunk variants.")
		return false

	var modified_shape: Shape3D = (modified_chunk.get_node("CollisionShape3D") as CollisionShape3D).shape
	var neighbor_shape: Shape3D = (boundary_neighbor.get_node("CollisionShape3D") as CollisionShape3D).shape
	var untouched_shape: Shape3D = (untouched_chunk.get_node("CollisionShape3D") as CollisionShape3D).shape
	if not modified_shape is ConcavePolygonShape3D or not neighbor_shape is ConcavePolygonShape3D:
		_fail("A modified chunk or its boundary neighbor did not switch to concave terrain collision.")
		return false
	if not untouched_shape is HeightMapShape3D:
		_fail("A chunk outside the excavation boundary unnecessarily left the HeightMap collision path.")
		return false
	if modified_chunk.get_node("CollisionShape3D").position != Vector3.ZERO or boundary_neighbor.get_node("CollisionShape3D").position != Vector3.ZERO:
		_fail("Concave terrain collision shapes were not positioned at the chunk origin.")
		return false

	world.set("removed_terrain_cells", {})
	probe_parent.queue_free()
	await process_frame
	print("SMOKE_TERRAIN_RUNTIME_CHUNK_SELECTION_OK")
	return true


func _test_terrain_dig_transaction(world) -> bool:
	var player = world.get_node("Player")
	var build_ui = world.get_node("BuildUI")
	var first_cell := Vector2i(2, 2)
	if not world.can_dig_terrain_cell(first_cell):
		_fail("An unoccupied terrain cell near the village was incorrectly rejected for digging.")
		return false
	if world.can_dig_terrain_cell(Vector2i(-11, -11)) or world.can_dig_terrain_cell(Vector2i(4, 0)):
		_fail("Terrain digging was allowed under a village building or generated tree.")
		return false

	var arm_rotation_before: float = player._right_arm_pivot.rotation.x
	if not player.interact_with_terrain_cell(first_cell):
		_fail("Player terrain digging interaction did not commit the first cell.")
		return false
	if not player._interaction_animation_active:
		_fail("Successful digging did not start the interaction animation.")
		return false
	if not world.removed_terrain_cells.has("2,2") or world.can_dig_terrain_cell(first_cell):
		_fail("Terrain dig state was not applied or the removed cell remained diggable.")
		return false
	if player.inventory_state.count_item("dirt") != 1:
		_fail("Terrain digging did not award exactly one dirt item.")
		return false
	if not world._is_navigation_blocked_cell(first_cell):
		_fail("A dug terrain cell was not marked as blocked for navigation.")
		return false
	var bypass_path: PackedVector3Array = world.find_path(
		Vector3(1.5, 2.0, 2.5), Vector3(3.5, 2.0, 2.5)
	)
	if bypass_path.is_empty():
		_fail("A* could not find a route around the newly dug terrain cell.")
		return false
	for waypoint in bypass_path:
		if floori(waypoint.x) == first_cell.x and floori(waypoint.z) == first_cell.y:
			_fail("A* routed through the newly dug terrain cell.")
			return false
	var redirected_path: PackedVector3Array = world.find_path(
		Vector3(1.5, 2.0, 2.5), Vector3(2.5, 2.0, 2.5)
	)
	if redirected_path.is_empty():
		_fail("A* did not redirect a destination placed inside the dug cell.")
		return false
	var redirected_goal := redirected_path[redirected_path.size() - 1]
	if floori(redirected_goal.x) == first_cell.x and floori(redirected_goal.z) == first_cell.y:
		_fail("A* retained a final waypoint inside the dug cell.")
		return false

	var center_chunk := world.loaded_chunks.get(Vector2i.ZERO) as StaticBody3D
	if center_chunk == null:
		_fail("The terrain chunk containing the dug cell is not loaded.")
		return false
	var center_collision := center_chunk.get_node("CollisionShape3D") as CollisionShape3D
	if center_collision == null or not center_collision.shape is ConcavePolygonShape3D:
		_fail("Digging did not replace the live chunk HeightMap collision with concave cell collision.")
		return false
	await physics_frame
	await physics_frame
	if is_equal_approx(float(player._right_arm_pivot.rotation.x), arm_rotation_before):
		_fail("Dig interaction animation did not move the player's arm.")
		return false
	for _frame in range(25):
		await physics_frame
	if player._interaction_animation_active:
		_fail("Dig interaction animation did not return to its idle state.")
		return false
	var space: PhysicsDirectSpaceState3D = world.get_world_3d().direct_space_state
	var bottom_query := PhysicsRayQueryParameters3D.create(Vector3(2.5, 4.0, 2.5), Vector3(2.5, -1.0, 2.5))
	bottom_query.exclude = [player.get_rid()]
	var bottom_hit := space.intersect_ray(bottom_query)
	if bottom_hit.is_empty() or absf(float(bottom_hit.position.y)) > 0.02:
		_fail("Live terrain dig did not expose a raycastable bottom at Y=0.")
		return false
	var neighbor_query := PhysicsRayQueryParameters3D.create(Vector3(1.5, 4.0, 2.5), Vector3(1.5, -1.0, 2.5))
	neighbor_query.exclude = [player.get_rid()]
	var neighbor_hit := space.intersect_ray(neighbor_query)
	if neighbor_hit.is_empty() or absf(float(neighbor_hit.position.y) - 2.0) > 0.02:
		_fail("Live terrain dig altered the adjacent intact cell.")
		return false

	var delta_file := FileAccess.open(world.call("_world_delta_path"), FileAccess.READ)
	var delta_data: Variant = JSON.parse_string(delta_file.get_as_text()) if delta_file != null else null
	if delta_file != null:
		delta_file.close()
	if not delta_data is Dictionary or not delta_data.get("removed_terrain_cells", {}).has("2,2"):
		_fail("Terrain dig was not persisted in the world delta.")
		return false
	var saved_player_state: Dictionary = SaveManagerScript.load_world_state(String(world.world_id), int(world.world_seed))
	var saved_inventory: Variant = saved_player_state.get("inventory", null)
	var restored_inventory = InventoryScript.new()
	if not saved_inventory is Dictionary or not restored_inventory.load_dict(saved_inventory) or restored_inventory.count_item("dirt") != 1:
		_fail("Terrain dig did not atomically persist the dirt reward in player state.")
		return false

	world.removed_terrain_cells.clear()
	if not world._load_world_delta() or not world.removed_terrain_cells.has("2,2"):
		_fail("Terrain dig removal did not survive reloading the world delta.")
		return false

	var ui_cell := Vector2i(3, 3)
	build_ui._show_context_menu({
		"kind": "ground",
		"terrain_cell": ui_cell,
		"normal": Vector3.UP
	}, Vector2(200.0, 200.0))
	var dig_button: Button
	for child in build_ui.context_content.get_children():
		if child is Button and child.text == "Копать":
			dig_button = child
			break
	if dig_button == null:
		_fail("Ground context menu did not offer the Копать action for a valid surface cell.")
		return false
	dig_button.emit_signal("pressed")
	await process_frame
	if not world.removed_terrain_cells.has("3,3") or player.inventory_state.count_item("dirt") != 2:
		_fail("The ground context menu did not execute the terrain dig action and award dirt.")
		return false

	var boundary_cell := Vector2i(15, 8)
	if not player.interact_with_terrain_cell(boundary_cell):
		_fail("Dig transaction on the chunk boundary did not commit.")
		return false
	var right_chunk: StaticBody3D = world.get("loaded_chunks").get(Vector2i(1, 0)) as StaticBody3D
	if right_chunk == null:
		_fail("The chunk adjacent to the boundary excavation is not loaded.")
		return false
	var right_collision := right_chunk.get_node("CollisionShape3D") as CollisionShape3D
	if right_collision == null or not right_collision.shape is ConcavePolygonShape3D:
		_fail("Digging at the chunk boundary did not rebuild the adjacent chunk collision.")
		return false
	await physics_frame
	var boundary_space: PhysicsDirectSpaceState3D = world.get_world_3d().direct_space_state
	var right_faces := (right_collision.shape as ConcavePolygonShape3D).get_faces()
	if right_faces.is_empty() or right_collision.position != Vector3.ZERO:
		_fail("Boundary neighbor collision geometry is empty or incorrectly offset (faces=%d offset=%s)." % [right_faces.size(), str(right_collision.position)])
		return false
	var boundary_bottom_query := PhysicsRayQueryParameters3D.create(Vector3(15.5, 4.0, 8.5), Vector3(15.5, -1.0, 8.5))
	boundary_bottom_query.exclude = [player.get_rid()]
	var boundary_bottom_hit: Dictionary = boundary_space.intersect_ray(boundary_bottom_query)
	if boundary_bottom_hit.is_empty() or absf(float(boundary_bottom_hit.position.y)) > 0.02:
		_fail("Boundary dig did not expose its bottom surface.")
		return false
	var boundary_neighbor_query := PhysicsRayQueryParameters3D.create(Vector3(16.5, 4.0, 8.5), Vector3(16.5, -1.0, 8.5))
	boundary_neighbor_query.exclude = [player.get_rid()]
	var boundary_neighbor_hit: Dictionary = boundary_space.intersect_ray(boundary_neighbor_query)
	var expected_boundary_height: float = world._cell_height(Vector2i(16, 8))
	if boundary_neighbor_hit.is_empty() or absf(float(boundary_neighbor_hit.position.y) - expected_boundary_height) > 0.02:
		_fail("Boundary dig altered the adjacent intact cell in the neighboring chunk (expected=%f hit=%s chunk_origin=%s)." % [
			expected_boundary_height,
			str(boundary_neighbor_hit.get("position", "<no hit>")),
			str(right_chunk.position)
		])
		return false
	var boundary_wall_query := PhysicsRayQueryParameters3D.create(Vector3(15.5, 1.0, 8.5), Vector3(16.5, 1.0, 8.5))
	var boundary_wall_hit: Dictionary = boundary_space.intersect_ray(boundary_wall_query)
	if boundary_wall_hit.is_empty() or absf(float(boundary_wall_hit.position.x) - 16.0) > 0.02:
		_fail("Boundary dig did not create the exposed wall in the neighboring chunk.")
		return false
	if player.inventory_state.count_item("dirt") != 3:
		_fail("Boundary dig did not award exactly one additional dirt item.")
		return false

	var original_inventory = player.inventory_state
	var full_inventory = InventoryScript.new(1, {"dirt": 1})
	if full_inventory.add_item("dirt", 1) != 0:
		_fail("Could not prepare the full-inventory terrain dig test.")
		return false
	player.inventory_state = full_inventory
	var blocked_cell := Vector2i(4, 4)
	if player.interact_with_terrain_cell(blocked_cell) or world.removed_terrain_cells.has("4,4"):
		_fail("Terrain digging succeeded despite a full inventory.")
		return false
	player.inventory_state = original_inventory

	print("SMOKE_TERRAIN_DIG_TRANSACTION_OK")
	return true


func _test_world_pickup_area_raycast(world) -> bool:
	var chunk_parent := StaticBody3D.new()
	chunk_parent.name = "PickupChunkParentPrototype"
	chunk_parent.position = Vector3(40.0, 8.0, 40.0)
	world.add_child(chunk_parent)
	var pickup_area := Area3D.new()
	pickup_area.name = "PickupAreaPrototype"
	pickup_area.collision_layer = 1
	pickup_area.collision_mask = 0
	pickup_area.add_to_group("world_pickup")
	var pickup_shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.45
	pickup_shape.shape = sphere
	pickup_area.add_child(pickup_shape)
	chunk_parent.add_child(pickup_area)
	await physics_frame
	await physics_frame

	var query := PhysicsRayQueryParameters3D.create(
		Vector3(40.0, 8.0, 42.0), Vector3(40.0, 8.0, 38.0)
	)
	query.collide_with_areas = true
	var space: PhysicsDirectSpaceState3D = world.get_world_3d().direct_space_state
	var hit: Dictionary = space.intersect_ray(query)
	if hit.is_empty() or hit.get("collider") != pickup_area or not pickup_area.is_in_group("world_pickup"):
		_fail("Chunk-child Area3D pickup prototype was not detected by the player-compatible raycast.")
		return false

	chunk_parent.queue_free()
	await process_frame
	print("SMOKE_WORLD_PICKUP_AREA_RAYCAST_OK")
	return true

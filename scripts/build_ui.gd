extends CanvasLayer

const BUTTON_SIZE := Vector2(84, 84)
const BLOCK_NAMES := {"stone": "Камень", "wood": "Дерево", "dirt": "Земля"}

var player: CharacterBody3D
var status_label: Label
var direction_buttons: Dictionary = {}
var held_directions: Dictionary = {}
var root_control: Control
var context_panel: PanelContainer
var context_content: VBoxContainer
var build_panel: PanelContainer
var inventory_buttons: Dictionary = {}
var inventory_slot_buttons: Array[Button] = []
var inventory_panel: PanelContainer
var inventory_open_button: Button
var placement_panel: PanelContainer
var placement_confirm_button: Button
var placement_cancel_button: Button
var run_button: Button
var placement_preview: MeshInstance3D
var placement_preview_material: StandardMaterial3D
var pending_placement_cell := Vector3i.ZERO
var pending_placement_valid := false
var block_buttons: Dictionary = {}
var _inventory_refresh_elapsed := 0.0
var _world_pointer_active := false
var _world_pointer_moved := false
var _world_pointer_start := Vector2.ZERO


func _ready() -> void:
	player = get_parent().get_node("Player") as CharacterBody3D
	_build_controls()
	_apply_safe_area()
	get_viewport().size_changed.connect(_apply_safe_area)


func _apply_safe_area() -> void:
	if root_control == null:
		return
	var screen_size := DisplayServer.screen_get_size()
	if screen_size.x <= 0 or screen_size.y <= 0:
		return
	var safe_area := DisplayServer.get_display_safe_area()
	if safe_area.size.x <= 0 or safe_area.size.y <= 0:
		return
	var viewport_size := get_viewport().get_visible_rect().size
	var scale := Vector2(
		viewport_size.x / float(screen_size.x),
		viewport_size.y / float(screen_size.y)
	)
	root_control.offset_left = float(safe_area.position.x) * scale.x
	root_control.offset_top = float(safe_area.position.y) * scale.y
	root_control.offset_right = -float(screen_size.x - safe_area.end.x) * scale.x
	root_control.offset_bottom = -float(screen_size.y - safe_area.end.y) * scale.y


func _process(delta: float) -> void:
	_inventory_refresh_elapsed += delta
	if _inventory_refresh_elapsed >= 0.25:
		_inventory_refresh_elapsed = 0.0
		_refresh_inventory_ui()


func _refresh_inventory_ui() -> void:
	if player == null or player.inventory_state == null:
		return
	var names := {"wood": "Дерево", "stone": "Камень", "dirt": "Земля"}
	for item_id in inventory_buttons.keys():
		var button := inventory_buttons[item_id] as Button
		if button != null:
			button.text = "%s: %d" % [String(names[item_id]), player.inventory_state.count_item(String(item_id))]
	var slots: Array = player.inventory_state.slots
	for index in range(inventory_slot_buttons.size()):
		var slot_button := inventory_slot_buttons[index]
		if index < slots.size() and not slots[index].is_empty():
			var slot: Dictionary = slots[index]
			var item_id := String(slot.get("item_id", ""))
			var item_name := String(names.get(item_id, item_id))
			var prefix := "✓ " if index == player.selected_inventory_slot else ""
			slot_button.text = "%s%s\n×%d" % [prefix, item_name, int(slot.get("amount", 0))]
			slot_button.disabled = false
		else:
			slot_button.text = "—"
			slot_button.disabled = true



func _build_inventory_panel() -> void:
	inventory_open_button = Button.new()
	inventory_open_button.name = "InventoryButton"
	inventory_open_button.text = "ИНВЕНТАРЬ"
	inventory_open_button.anchor_left = 1.0
	inventory_open_button.anchor_top = 0.0
	inventory_open_button.anchor_right = 1.0
	inventory_open_button.anchor_bottom = 0.0
	inventory_open_button.offset_left = -158.0
	inventory_open_button.offset_top = 70.0
	inventory_open_button.offset_right = -16.0
	inventory_open_button.offset_bottom = 122.0
	inventory_open_button.custom_minimum_size = Vector2(142, 52)
	inventory_open_button.add_theme_font_size_override("font_size", 18)
	inventory_open_button.focus_mode = Control.FOCUS_NONE
	inventory_open_button.z_index = 1
	inventory_open_button.pressed.connect(_toggle_inventory_panel)
	root_control.add_child(inventory_open_button)

	inventory_panel = PanelContainer.new()
	inventory_panel.name = "InventoryPanel"
	inventory_panel.visible = false
	inventory_panel.anchor_left = 0.5
	inventory_panel.anchor_top = 0.5
	inventory_panel.anchor_right = 0.5
	inventory_panel.anchor_bottom = 0.5
	var viewport_size := get_viewport().get_visible_rect().size
	var panel_width := maxf(220.0, minf(340.0, viewport_size.x - 24.0))
	var panel_height := maxf(220.0, minf(540.0, viewport_size.y - 24.0))
	inventory_panel.offset_left = -panel_width * 0.5
	inventory_panel.offset_top = -panel_height * 0.5
	inventory_panel.offset_right = panel_width * 0.5
	inventory_panel.offset_bottom = panel_height * 0.5
	inventory_panel.custom_minimum_size = Vector2(panel_width, panel_height)
	inventory_panel.z_index = 20
	inventory_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	root_control.add_child(inventory_panel)

	var column := VBoxContainer.new()
	column.name = "InventoryContent"
	column.add_theme_constant_override("separation", 10)
	inventory_panel.add_child(column)
	var title := Label.new()
	title.text = "ИНВЕНТАРЬ"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	column.add_child(title)

	var scroll := ScrollContainer.new()
	scroll.name = "InventoryScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(scroll)
	var grid := GridContainer.new()
	grid.name = "InventoryGrid"
	grid.columns = 4 if panel_width >= 320.0 else 3
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	scroll.add_child(grid)

	var slot_count: int = player.inventory_slot_count
	if player.inventory_state != null:
		slot_count = player.inventory_state.slots.size()
	var slot_columns := grid.columns
	var slot_width := clampf((panel_width - 44.0) / float(slot_columns), 48.0, 76.0)
	for index in range(slot_count):
		var slot_button := Button.new()
		slot_button.name = "Slot_%02d" % index
		slot_button.custom_minimum_size = Vector2(slot_width, 68)
		slot_button.add_theme_font_size_override("font_size", 15)
		slot_button.focus_mode = Control.FOCUS_NONE
		slot_button.pressed.connect(_select_inventory_slot.bind(index))
		grid.add_child(slot_button)
		inventory_slot_buttons.append(slot_button)

	var close_button := _make_button("Закрыть", 48)
	close_button.name = "InventoryCloseButton"
	close_button.pressed.connect(func(): inventory_panel.hide())
	column.add_child(close_button)
	_refresh_inventory_ui()


func _toggle_inventory_panel() -> void:
	if inventory_panel == null:
		return
	if inventory_panel.visible:
		inventory_panel.hide()
		return
	context_panel.hide()
	build_panel.hide()
	_refresh_inventory_ui()
	inventory_panel.show()


func _select_inventory_slot(index: int) -> void:
	if player == null or not player.select_inventory_slot(index):
		status_label.text = "В этом слоте нет предмета"
		return
	var item_id := String(player.inventory_state.slots[index].get("item_id", ""))
	status_label.text = "Выбран слот %d: %s" % [index + 1, String(BLOCK_NAMES.get(item_id, item_id))]
	inventory_panel.hide()
	_refresh_inventory_ui()


func _show_inventory_item(item_id: String) -> void:
	if player == null or player.inventory_state == null:
		return
	status_label.text = "%s: %d шт." % [item_id, player.inventory_state.count_item(item_id)]


func _build_controls() -> void:
	root_control = Control.new()
	root_control.name = "TouchControls"
	root_control.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root_control)

	status_label = Label.new()
	status_label.name = "ModeStatus"
	status_label.anchor_left = 0.0
	status_label.anchor_top = 0.0
	status_label.anchor_right = 1.0
	status_label.anchor_bottom = 0.0
	status_label.offset_left = 16.0
	status_label.offset_top = 70.0
	status_label.offset_right = -16.0
	status_label.offset_bottom = 110.0
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.add_theme_font_size_override("font_size", 22)
	status_label.text = "Движение — кнопками. Нажмите на объект для действий."
	status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_control.add_child(status_label)

	var inventory_bar := HBoxContainer.new()
	inventory_bar.name = "InventoryBar"
	inventory_bar.anchor_left = 0.5
	inventory_bar.anchor_top = 0.0
	inventory_bar.anchor_right = 0.5
	inventory_bar.anchor_bottom = 0.0
	inventory_bar.offset_left = -165.0
	inventory_bar.offset_top = 8.0
	inventory_bar.offset_right = 165.0
	inventory_bar.offset_bottom = 62.0
	inventory_bar.add_theme_constant_override("separation", 6)
	inventory_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	root_control.add_child(inventory_bar)
	for item_id in ["wood", "stone", "dirt"]:
		var item_button := Button.new()
		item_button.name = "Inventory_" + item_id
		item_button.custom_minimum_size = Vector2(104, 50)
		item_button.add_theme_font_size_override("font_size", 15)
		item_button.focus_mode = Control.FOCUS_NONE
		item_button.pressed.connect(_show_inventory_item.bind(item_id))
		inventory_bar.add_child(item_button)
		inventory_buttons[item_id] = item_button
	_refresh_inventory_ui()
	_build_inventory_panel()

	var dpad := Control.new()
	dpad.name = "VirtualDPad"
	dpad.anchor_left = 0.0
	dpad.anchor_top = 1.0
	dpad.anchor_right = 0.0
	dpad.anchor_bottom = 1.0
	dpad.offset_left = 18.0
	dpad.offset_top = -294.0
	dpad.offset_right = 270.0
	dpad.offset_bottom = -18.0
	dpad.mouse_filter = Control.MOUSE_FILTER_PASS
	root_control.add_child(dpad)

	_add_direction_button(dpad, "Вверх", Vector2(0, -1), Vector2(84, 0))
	_add_direction_button(dpad, "Влево", Vector2(-1, 0), Vector2(0, 90))
	_add_direction_button(dpad, "Вниз", Vector2(0, 1), Vector2(84, 180))
	_add_direction_button(dpad, "Вправо", Vector2(1, 0), Vector2(168, 90))

	var build_button := Button.new()
	build_button.name = "BuildButton"
	build_button.text = "СТРОИТЬ"
	build_button.anchor_left = 1.0
	build_button.anchor_top = 1.0
	build_button.anchor_right = 1.0
	build_button.anchor_bottom = 1.0
	build_button.offset_left = -190.0
	build_button.offset_top = -126.0
	build_button.offset_right = -18.0
	build_button.offset_bottom = -30.0
	build_button.custom_minimum_size = Vector2(172, 96)
	build_button.add_theme_font_size_override("font_size", 23)
	build_button.focus_mode = Control.FOCUS_NONE
	build_button.pressed.connect(_open_build_picker)
	root_control.add_child(build_button)
	run_button = Button.new()
	run_button.name = "RunButton"
	run_button.text = "БЕГ: ВЫКЛ"
	run_button.anchor_left = 1.0
	run_button.anchor_top = 1.0
	run_button.anchor_right = 1.0
	run_button.anchor_bottom = 1.0
	run_button.offset_left = -156.0
	run_button.offset_top = -184.0
	run_button.offset_right = -16.0
	run_button.offset_bottom = -132.0
	run_button.custom_minimum_size = Vector2(140, 52)
	run_button.add_theme_font_size_override("font_size", 18)
	run_button.focus_mode = Control.FOCUS_NONE
	run_button.pressed.connect(_toggle_run)
	root_control.add_child(run_button)

	context_panel = PanelContainer.new()
	context_panel.name = "ContextMenu"
	context_panel.visible = false
	context_panel.custom_minimum_size = Vector2(230, 0)
	context_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	root_control.add_child(context_panel)
	context_content = VBoxContainer.new()
	context_content.add_theme_constant_override("separation", 10)
	context_panel.add_child(context_content)

	build_panel = PanelContainer.new()
	build_panel.name = "BlockPicker"
	build_panel.visible = false
	build_panel.anchor_left = 1.0
	build_panel.anchor_top = 1.0
	build_panel.anchor_right = 1.0
	build_panel.anchor_bottom = 1.0
	build_panel.offset_left = -250.0
	build_panel.offset_top = -410.0
	build_panel.offset_right = -18.0
	build_panel.offset_bottom = -140.0
	build_panel.custom_minimum_size = Vector2(220, 260)
	build_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	root_control.add_child(build_panel)
	var picker_content := VBoxContainer.new()
	picker_content.add_theme_constant_override("separation", 10)
	build_panel.add_child(picker_content)
	var picker_title := Label.new()
	picker_title.text = "Выберите блок"
	picker_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	picker_title.add_theme_font_size_override("font_size", 22)
	picker_content.add_child(picker_title)
	for block_id in ["stone", "wood", "dirt"]:
		var block_button := _make_button(String(BLOCK_NAMES[block_id]), 68)
		block_button.pressed.connect(_select_build_block.bind(block_id))
		picker_content.add_child(block_button)
		block_buttons[block_id] = block_button
	var cancel_button := _make_button("Отмена", 58)
	cancel_button.pressed.connect(func(): build_panel.hide())
	picker_content.add_child(cancel_button)
	_build_placement_controls()


func _toggle_run() -> void:
	if player == null:
		return
	player.set_run_active(not player.is_running)
	run_button.text = "БЕГ: ВКЛ" if player.is_running else "БЕГ: ВЫКЛ"


func _make_button(title: String, height: float) -> Button:
	var button := Button.new()
	button.text = title
	button.custom_minimum_size = Vector2(190, height)
	button.add_theme_font_size_override("font_size", 22)
	button.focus_mode = Control.FOCUS_NONE
	return button


func _add_direction_button(parent: Control, title: String, direction: Vector2, position_value: Vector2) -> void:
	var button := Button.new()
	button.name = title
	button.text = {"Вверх": "▲", "Влево": "◀", "Вниз": "▼", "Вправо": "▶"}.get(title, title)
	button.position = position_value
	button.size = BUTTON_SIZE
	button.custom_minimum_size = BUTTON_SIZE
	button.add_theme_font_size_override("font_size", 34)
	button.focus_mode = Control.FOCUS_NONE
	button.button_down.connect(_on_direction_down.bind(title, direction))
	button.button_up.connect(_on_direction_up.bind(title))
	parent.add_child(button)
	direction_buttons[title] = direction


func _on_direction_down(title: String, direction: Vector2) -> void:
	held_directions[title] = direction
	_update_player_direction()


func _on_direction_up(title: String) -> void:
	held_directions.erase(title)
	_update_player_direction()


func _update_player_direction() -> void:
	var combined := Vector2.ZERO
	for direction in held_directions.values():
		combined += direction
	if player != null:
		player.set_touch_direction(combined.normalized(), combined != Vector2.ZERO)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_world_pointer_active = true
			_world_pointer_moved = false
			_world_pointer_start = event.position
			return
		if _world_pointer_active:
			var is_tap: bool = not _world_pointer_moved and event.position.distance_to(_world_pointer_start) <= 18.0
			_world_pointer_active = false
			if is_tap:
				_handle_world_tap(event.position)
			return
	elif event is InputEventScreenDrag:
		if _world_pointer_active and event.position.distance_to(_world_pointer_start) > 18.0:
			_world_pointer_moved = true
		return
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_world_pointer_active = true
			_world_pointer_moved = false
			_world_pointer_start = event.position
		else:
			if _world_pointer_active:
				var is_mouse_tap: bool = not _world_pointer_moved and event.position.distance_to(_world_pointer_start) <= 8.0
				_world_pointer_active = false
				if is_mouse_tap:
					_handle_world_tap(event.position)
			return
	elif event is InputEventMouseMotion and _world_pointer_active:
		if event.position.distance_to(_world_pointer_start) > 8.0:
			_world_pointer_moved = true
		return





func _build_placement_controls() -> void:
	placement_panel = PanelContainer.new()
	placement_panel.name = "PlacementPanel"
	placement_panel.visible = false
	placement_panel.anchor_left = 0.5
	placement_panel.anchor_top = 1.0
	placement_panel.anchor_right = 0.5
	placement_panel.anchor_bottom = 1.0
	placement_panel.offset_left = -150.0
	placement_panel.offset_top = -86.0
	placement_panel.offset_right = 150.0
	placement_panel.offset_bottom = -16.0
	placement_panel.z_index = 25
	placement_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	root_control.add_child(placement_panel)
	var row := HBoxContainer.new()
	row.name = "PlacementActions"
	row.add_theme_constant_override("separation", 8)
	placement_panel.add_child(row)
	placement_confirm_button = _make_button("ПОСТАВИТЬ", 54)
	placement_confirm_button.name = "ConfirmPlacementButton"
	placement_confirm_button.custom_minimum_size = Vector2(142, 54)
	placement_confirm_button.pressed.connect(_confirm_block_placement)
	row.add_child(placement_confirm_button)
	placement_cancel_button = _make_button("ОТМЕНА", 54)
	placement_cancel_button.name = "CancelPlacementButton"
	placement_cancel_button.custom_minimum_size = Vector2(142, 54)
	placement_cancel_button.pressed.connect(_cancel_block_placement)
	row.add_child(placement_cancel_button)


func _prepare_block_placement(target: Dictionary) -> bool:
	if String(target.get("kind", "")) != "ground":
		status_label.text = "Выберите свободную клетку поверхности"
		return false
	pending_placement_cell = player.get_block_cell_from_target(target)
	pending_placement_valid = player.can_place_block_at_cell(pending_placement_cell)
	if not is_instance_valid(placement_preview):
		var preview_mesh := BoxMesh.new()
		preview_mesh.size = Vector3(0.96, 0.96, 0.96)
		placement_preview_material = StandardMaterial3D.new()
		placement_preview_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		placement_preview_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		placement_preview_material.albedo_color = Color(0.25, 0.85, 0.38, 0.42)
		preview_mesh.material = placement_preview_material
		placement_preview = MeshInstance3D.new()
		placement_preview.name = "BuildPlacementPreview"
		placement_preview.mesh = preview_mesh
		placement_preview.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		get_parent().add_child(placement_preview)
	placement_preview.global_position = Vector3(
		float(pending_placement_cell.x) + 0.5,
		float(pending_placement_cell.y) + 0.5,
		float(pending_placement_cell.z) + 0.5
	)
	placement_preview_material.albedo_color = Color(0.25, 0.85, 0.38, 0.42) if pending_placement_valid else Color(0.9, 0.2, 0.16, 0.42)
	placement_confirm_button.disabled = not pending_placement_valid
	placement_panel.show()
	status_label.text = "Предпросмотр: %s · %s" % [
		"можно поставить" if pending_placement_valid else "место недоступно",
		String(BLOCK_NAMES.get(player.selected_block_id, player.selected_block_id))
	]
	return pending_placement_valid


func _confirm_block_placement() -> bool:
	if not pending_placement_valid:
		status_label.text = "Выберите доступное место для блока"
		return false
	if not player.place_block_at_cell(pending_placement_cell):
		status_label.text = player.last_interaction_message
		return false
	status_label.text = player.last_interaction_message
	_finish_block_placement()
	return true


func _cancel_block_placement() -> void:
	_finish_block_placement()
	status_label.text = "Строительство отменено"


func _finish_block_placement() -> void:
	if is_instance_valid(placement_preview):
		placement_preview.queue_free()
	placement_preview = null
	placement_preview_material = null
	pending_placement_valid = false
	placement_panel.hide()
	if player != null:
		player.set_interaction_mode("move")


func _handle_world_tap(point: Vector2) -> void:
	if player == null:
		return
	var target: Dictionary = player.get_screen_interaction_target(point)
	if target.is_empty():
		status_label.text = "Объект не найден. Нажмите на дерево или землю."
		return
	if player.interaction_mode == "place":
		_prepare_block_placement(target)
		return
	_show_context_menu(target, point)

func _show_context_menu(target: Dictionary, point: Vector2) -> void:
	for child in context_content.get_children():
		child.queue_free()
	context_panel.position = Vector2(
		clampf(point.x, 12.0, get_viewport().get_visible_rect().size.x - 250.0),
		clampf(point.y, 100.0, get_viewport().get_visible_rect().size.y - 230.0)
	)
	var title := Label.new()
	var kind := String(target.get("kind", ""))
	title.text = "Дерево" if kind == "tree" else ("Земля" if kind == "ground" else "Объект")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 22)
	context_content.add_child(title)
	if kind == "rock":
		title.text = "Камень"
		var collect_button := _make_button("Подобрать камень", 64)
		collect_button.pressed.connect(_collect_rock.bind(target))
		context_content.add_child(collect_button)
	elif kind == "npc":
		title.text = "%s — %s" % [String(target.get("display_name", "Житель")), String(target.get("role", "Житель"))]
		var talk_button := _make_button("Поговорить", 64)
		talk_button.pressed.connect(_talk_to_villager.bind(target))
		context_content.add_child(talk_button)
	elif kind == "building":
		var inspect_building := _make_button("Осмотреть", 58)
		inspect_building.pressed.connect(_inspect_village_object.bind(target))
		context_content.add_child(inspect_building)
	elif kind == "tree":
		var chop := _make_button("Срубить дерево", 68)
		chop.pressed.connect(_perform_tree_action.bind(target))
		context_content.add_child(chop)
		var inspect := _make_button("Осмотреть", 58)
		inspect.pressed.connect(func():
			status_label.text = "Это дерево. Чтобы срубить его, выберите действие."
			context_panel.hide()
		)
		context_content.add_child(inspect)
	elif kind == "ground":
		var world := get_parent()
		var terrain_cell: Vector2i = target.get("terrain_cell", Vector2i.ZERO)
		var surface_normal: Vector3 = target.get("normal", Vector3.UP)
		if (
			surface_normal.y >= 0.6
			and world.has_method("can_dig_terrain_cell")
			and bool(world.call("can_dig_terrain_cell", terrain_cell))
		):
			var dig_button := _make_button("Копать", 64)
			dig_button.pressed.connect(_perform_terrain_dig.bind(terrain_cell))
			context_content.add_child(dig_button)
		var inspect_ground := _make_button("Осмотреть землю", 58)
		inspect_ground.pressed.connect(func():
			status_label.text = "Здесь можно выкопать землю или разместить выбранный строительный блок."
			context_panel.hide()
		)
		context_content.add_child(inspect_ground)
	else:
		var inspect_object := _make_button("Осмотреть", 58)
		inspect_object.pressed.connect(func():
			status_label.text = "Этот объект пока нельзя изменить."
			context_panel.hide()
		)
		context_content.add_child(inspect_object)
	var close_button := _make_button("Закрыть", 54)
	close_button.pressed.connect(func(): context_panel.hide())
	context_content.add_child(close_button)
	context_panel.show()


func _collect_rock(target: Dictionary) -> void:
	var resource_id := String(target.get("resource_id", ""))
	var success: bool = player.interact_with_rock(resource_id)
	status_label.text = player.last_interaction_message if not player.last_interaction_message.is_empty() else ("Камень подобран" if success else "Не удалось подобрать камень")
	context_panel.hide()


func _talk_to_villager(target: Dictionary) -> void:
	var npc: Variant = target.get("npc_node", null)
	if npc == null or not is_instance_valid(npc) or not npc.has_method("get_next_dialogue"):
		status_label.text = "Житель недоступен"
		context_panel.hide()
		return
	if npc.has_method("face_position"):
		npc.face_position(player.global_position)
	var line := String(npc.get_next_dialogue())
	status_label.text = "%s (%s): %s" % [
		String(target.get("display_name", "Житель")),
		String(target.get("role", "Житель")),
		line
	]
	context_panel.hide()


func _inspect_village_object(target: Dictionary) -> void:
	var world := get_parent()
	var interaction_id := String(target.get("interaction_id", ""))
	var info: Dictionary = world.get_village_object_info(interaction_id) if world.has_method("get_village_object_info") else {}
	if info.is_empty():
		status_label.text = "Информация об объекте недоступна"
	else:
		status_label.text = "%s: %s" % [String(info.get("title", "Объект")), String(info.get("description", ""))]
	context_panel.hide()


func _perform_terrain_dig(cell: Vector2i) -> void:
	var success: bool = player.interact_with_terrain_cell(cell)
	status_label.text = player.last_interaction_message if not player.last_interaction_message.is_empty() else ("Земля выкопана" if success else "Не удалось выкопать землю")
	context_panel.hide()


func _perform_tree_action(target: Dictionary) -> void:
	var success: bool = player.interact_with_tree(target.get("tree_cell", Vector2i.ZERO))
	status_label.text = player.last_interaction_message if not player.last_interaction_message.is_empty() else ("Дерево срублено" if success else "Не удалось взаимодействовать с деревом")
	context_panel.hide()


func _open_build_picker() -> void:
	context_panel.hide()
	_finish_block_placement()
	for block_id in block_buttons.keys():
		var button := block_buttons[block_id] as Button
		button.disabled = player.inventory_state == null or player.inventory_state.count_item(String(block_id)) <= 0
	build_panel.show()


func _select_build_block(block_id: String) -> void:
	if player.inventory_state == null or player.inventory_state.count_item(block_id) <= 0:
		status_label.text = "Нет материала: %s" % block_id
		return
	player.set_interaction_mode("place", block_id)
	pending_placement_valid = false
	placement_panel.hide()
	if is_instance_valid(placement_preview):
		placement_preview.queue_free()
	placement_preview = null
	placement_preview_material = null
	build_panel.hide()
	status_label.text = "Выбран блок «%s». Теперь коснитесь места установки." % String(BLOCK_NAMES[block_id])

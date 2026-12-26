extends CanvasLayer

var player: CharacterBody3D
var status_label: Label
var action_buttons: Dictionary = {}
var direction_buttons: Dictionary = {}
var held_directions: Dictionary = {}


func _ready() -> void:
	player = get_parent().get_node("Player") as CharacterBody3D
	_build_controls()
	select_mode("move", "stone")


func _build_controls() -> void:
	var root := Control.new()
	root.name = "TouchControls"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	status_label = Label.new()
	status_label.name = "ModeStatus"
	status_label.anchor_left = 0.0
	status_label.anchor_top = 0.0
	status_label.anchor_right = 1.0
	status_label.anchor_bottom = 0.0
	status_label.offset_left = 18.0
	status_label.offset_top = 72.0
	status_label.offset_right = -18.0
	status_label.offset_bottom = 104.0
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.text = "Управление: виртуальные кнопки"
	status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(status_label)

	# Large directional pad, kept above the build toolbar and away from
	# the Android system gesture area.
	var dpad := Control.new()
	dpad.name = "VirtualDPad"
	dpad.anchor_left = 0.0
	dpad.anchor_top = 1.0
	dpad.anchor_right = 0.0
	dpad.anchor_bottom = 1.0
	dpad.offset_left = 18.0
	dpad.offset_top = -250.0
	dpad.offset_right = 178.0
	dpad.offset_bottom = -96.0
	dpad.mouse_filter = Control.MOUSE_FILTER_PASS
	root.add_child(dpad)

	_add_direction_button(dpad, "Вверх", Vector2(0, -1), Vector2(52, 0), Vector2(108, 56))
	_add_direction_button(dpad, "Влево", Vector2(-1, 0), Vector2(0, 52), Vector2(56, 108))
	_add_direction_button(dpad, "Вниз", Vector2(0, 1), Vector2(52, 104), Vector2(108, 160))
	_add_direction_button(dpad, "Вправо", Vector2(1, 0), Vector2(104, 52), Vector2(160, 108))

	var interact_button := Button.new()
	interact_button.name = "InteractButton"
	interact_button.text = "Срубить"
	interact_button.anchor_left = 1.0
	interact_button.anchor_top = 1.0
	interact_button.anchor_right = 1.0
	interact_button.anchor_bottom = 1.0
	interact_button.offset_left = -142.0
	interact_button.offset_top = -226.0
	interact_button.offset_right = -18.0
	interact_button.offset_bottom = -170.0
	interact_button.custom_minimum_size = Vector2(124, 56)
	interact_button.focus_mode = Control.FOCUS_NONE
	interact_button.pressed.connect(_on_interact_pressed)
	root.add_child(interact_button)

	var panel := PanelContainer.new()
	panel.name = "BottomPanel"
	panel.anchor_left = 0.0
	panel.anchor_top = 1.0
	panel.anchor_right = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = 10.0
	panel.offset_top = -88.0
	panel.offset_right = -10.0
	panel.offset_bottom = -10.0
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(panel)

	var content := VBoxContainer.new()
	content.name = "PanelContent"
	panel.add_child(content)

	var row := HBoxContainer.new()
	row.name = "ActionButtons"
	row.add_theme_constant_override("separation", 4)
	content.add_child(row)

	_add_button(row, "Ходьба", "move", "stone")
	_add_button(row, "Камень", "place", "stone")
	_add_button(row, "Дерево", "place", "wood")
	_add_button(row, "Земля", "place", "dirt")
	_add_button(row, "Удалить", "remove", "stone")


func _add_direction_button(parent: Control, title: String, direction: Vector2, top_left: Vector2, bottom_right: Vector2) -> void:
	var button := Button.new()
	button.name = title
	button.text = {"Вверх": "▲", "Влево": "◀", "Вниз": "▼", "Вправо": "▶"}.get(title, title)
	button.position = top_left
	button.size = bottom_right - top_left
	button.custom_minimum_size = Vector2(54, 54)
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


func _on_interact_pressed() -> void:
	if player == null:
		return
	player.interact()
	status_label.text = player.last_interaction_message


func _add_button(parent: HBoxContainer, title: String, mode: String, block_id: String) -> void:
	var button := Button.new()
	button.text = title
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.custom_minimum_size = Vector2(0, 48)
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(select_mode.bind(mode, block_id))
	parent.add_child(button)
	action_buttons[title] = button


func select_mode(mode: String, block_id: String = "stone") -> void:
	if player == null:
		return
	player.set_interaction_mode(mode, block_id)
	match mode:
		"move":
			status_label.text = "Двигайтесь кнопками слева · «Срубить» рядом с деревом"
		"place":
			var block_names := {"stone": "камень", "wood": "дерево", "dirt": "земля"}
			status_label.text = "Строительство: " + String(block_names.get(block_id, block_id))
		"remove":
			status_label.text = "Удаление: коснитесь установленного блока"

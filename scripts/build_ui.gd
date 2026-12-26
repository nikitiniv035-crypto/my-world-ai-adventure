extends CanvasLayer

var player: CharacterBody3D
var status_label: Label
var action_buttons: Dictionary = {}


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

	status_label = Label.new()
	status_label.name = "ModeStatus"
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.text = "Режим: ходьба"
	content.add_child(status_label)

	var row := HBoxContainer.new()
	row.name = "ActionButtons"
	row.add_theme_constant_override("separation", 4)
	content.add_child(row)

	_add_button(row, "Ходьба", "move", "stone")
	_add_button(row, "Камень", "place", "stone")
	_add_button(row, "Дерево", "place", "wood")
	_add_button(row, "Земля", "place", "dirt")
	_add_button(row, "Удалить", "remove", "stone")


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
			status_label.text = "Режим: ходьба — коснитесь земли"
		"place":
			var block_names := {"stone": "камень", "wood": "дерево", "dirt": "земля"}
			status_label.text = "Строительство: " + String(block_names.get(block_id, block_id))
		"remove":
			status_label.text = "Удаление: коснитесь установленного блока"

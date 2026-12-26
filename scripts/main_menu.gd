extends CanvasLayer

var overlay: Control
var menu_button: Button
var continue_button: Button
var worlds_button: Button
var status_label: Label
var menu_open := false

@onready var world: Node3D = get_parent() as Node3D
@onready var player: CharacterBody3D = world.get_node("Player") as CharacterBody3D
@onready var hud: CanvasLayer = world.get_node("HUD") as CanvasLayer
@onready var build_ui: CanvasLayer = world.get_node("BuildUI") as CanvasLayer
@onready var world_picker: CanvasLayer = world.get_node("WorldPicker") as CanvasLayer


func _ready() -> void:
	_build_interface()
	if world_picker.has_signal("close_requested"):
		world_picker.connect("close_requested", Callable(self, "_on_world_picker_close_requested"))
	world_picker.hide()
	menu_button.hide()
	call_deferred("_open_main_menu")


func _build_interface() -> void:
	overlay = Control.new()
	overlay.name = "MainMenuOverlay"
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(overlay)

	var backdrop := ColorRect.new()
	backdrop.name = "Backdrop"
	backdrop.color = Color(0.035, 0.055, 0.07, 0.86)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.add_child(backdrop)

	var center := CenterContainer.new()
	center.name = "MenuCenter"
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(center)

	var panel := PanelContainer.new()
	panel.name = "MainMenuPanel"
	panel.custom_minimum_size = Vector2(320, 0)
	center.add_child(panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	panel.add_child(column)

	var title := Label.new()
	title.text = "MY WORLD"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 32)
	column.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "AI ADVENTURE"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 16)
	column.add_child(subtitle)

	column.add_child(HSeparator.new())

	continue_button = Button.new()
	continue_button.name = "ContinueButton"
	continue_button.text = "Продолжить игру"
	continue_button.custom_minimum_size = Vector2(280, 54)
	continue_button.pressed.connect(_on_continue_pressed)
	column.add_child(continue_button)

	worlds_button = Button.new()
	worlds_button.name = "WorldsButton"
	worlds_button.text = "Игровые миры"
	worlds_button.custom_minimum_size = Vector2(280, 54)
	worlds_button.pressed.connect(_on_manage_worlds_pressed)
	column.add_child(worlds_button)

	status_label = Label.new()
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(status_label)

	menu_button = Button.new()
	menu_button.name = "OpenMenuButton"
	menu_button.text = "Меню"
	menu_button.custom_minimum_size = Vector2(104, 48)
	menu_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	menu_button.offset_left = -120
	menu_button.offset_top = 16
	menu_button.offset_right = -16
	menu_button.offset_bottom = 64
	menu_button.pressed.connect(_on_open_menu_pressed)
	add_child(menu_button)


func _open_main_menu() -> void:
	if menu_open:
		return
	if world.has_method("_save_player_state") and not bool(world.call("_save_player_state")):
		status_label.text = "Не удалось подтвердить сохранение. Проверьте свободное место."
	world.set_process(false)
	player.set_physics_process(false)
	player.set_process_unhandled_input(false)
	hud.hide()
	build_ui.hide()
	world_picker.hide()
	overlay.show()
	menu_button.hide()
	menu_open = true


func _on_continue_pressed() -> void:
	overlay.hide()
	world_picker.hide()
	hud.show()
	build_ui.show()
	world.set_process(true)
	player.set_physics_process(true)
	player.set_process_unhandled_input(true)
	menu_button.show()
	menu_open = false


func _on_manage_worlds_pressed() -> void:
	overlay.hide()
	world_picker.show()
	menu_button.hide()


func _on_world_picker_close_requested() -> void:
	world_picker.hide()
	overlay.show()
	menu_button.hide()


func _on_open_menu_pressed() -> void:
	_open_main_menu()

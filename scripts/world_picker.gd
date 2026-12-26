extends CanvasLayer

const SaveManager = preload("res://scripts/game_save_manager.gd")
const DEFAULT_WORLD_ID := "world_default"
const DEFAULT_WORLD_NAME := "Мой первый мир"
const DEFAULT_WORLD_SEED := 20261226

var world_list: OptionButton
var status_label: Label
var create_button: Button
var is_refreshing := false


func _ready() -> void:
	call_deferred("_initialize_picker")


func _initialize_picker() -> void:
	_build_interface()
	var worlds := SaveManager.list_worlds()
	if worlds.is_empty():
		if not SaveManager.create_world(DEFAULT_WORLD_ID, DEFAULT_WORLD_NAME, DEFAULT_WORLD_SEED):
			status_label.text = "Не удалось создать первый мир"
			return
		worlds = SaveManager.list_worlds()

	var profile := SaveManager.load_profile()
	var preferred_id := String(profile.get("active_world_id", ""))
	if preferred_id.is_empty() or not _contains_world(worlds, preferred_id):
		preferred_id = String(worlds[0].get("world_id", ""))
	_refresh_world_list(worlds, preferred_id)
	_select_world_by_id(preferred_id)


func _build_interface() -> void:
	var panel := PanelContainer.new()
	panel.name = "WorldPickerPanel"
	panel.position = Vector2(16, 68)
	panel.custom_minimum_size = Vector2(280, 0)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	panel.add_child(column)

	var title := Label.new()
	title.text = "Игровой мир"
	column.add_child(title)

	world_list = OptionButton.new()
	world_list.name = "WorldList"
	world_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	world_list.item_selected.connect(_on_world_selected)
	column.add_child(world_list)

	var row := HBoxContainer.new()
	column.add_child(row)
	create_button = Button.new()
	create_button.text = "Новый мир"
	create_button.custom_minimum_size = Vector2(112, 48)
	create_button.pressed.connect(_on_create_world)
	row.add_child(create_button)

	status_label = Label.new()
	status_label.text = "Выберите мир"
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(status_label)


func _refresh_world_list(worlds: Array[Dictionary], selected_id: String) -> void:
	is_refreshing = true
	world_list.clear()
	for entry in worlds:
		var label := String(entry.get("display_name", "Без названия"))
		world_list.add_item(label)
		world_list.set_item_metadata(world_list.item_count - 1, {
			"world_id": String(entry.get("world_id", "")),
			"world_seed": int(entry.get("world_seed", -1))
		})
		if String(entry.get("world_id", "")) == selected_id:
			world_list.select(world_list.item_count - 1)
	is_refreshing = false


func _select_world_by_id(selected_id: String) -> void:
	for index in range(world_list.item_count):
		var metadata: Dictionary = world_list.get_item_metadata(index)
		if String(metadata.get("world_id", "")) == selected_id:
			world_list.select(index)
			_apply_world(metadata)
			return


func _on_world_selected(index: int) -> void:
	if is_refreshing:
		return
	var metadata: Dictionary = world_list.get_item_metadata(index)
	_apply_world(metadata)


func _apply_world(metadata: Dictionary) -> void:
	var selected_id := String(metadata.get("world_id", ""))
	var selected_seed := int(metadata.get("world_seed", -1))
	var world := get_parent()
	if selected_id.is_empty() or selected_seed < 0 or not world.has_method("activate_world"):
		status_label.text = "Не удалось открыть мир"
		return
	if not world.activate_world(selected_id, selected_seed):
		status_label.text = "Ошибка загрузки мира"
		return
	var profile := SaveManager.load_profile()
	profile["active_world_id"] = selected_id
	if not SaveManager.save_profile(profile):
		status_label.text = "Мир открыт, но профиль не обновлён"
		return
	status_label.text = "Seed: %d" % selected_seed


func _on_create_world() -> void:
	var new_id := "world_%d" % Time.get_ticks_usec()
	var new_seed := randi_range(1, 2147483647)
	var display_name := "Мир %d" % (SaveManager.list_worlds().size() + 1)
	if not SaveManager.create_world(new_id, display_name, new_seed):
		status_label.text = "Не удалось создать мир"
		return
	var worlds := SaveManager.list_worlds()
	_refresh_world_list(worlds, new_id)
	_select_world_by_id(new_id)


func _contains_world(worlds: Array[Dictionary], target_id: String) -> bool:
	for entry in worlds:
		if String(entry.get("world_id", "")) == target_id:
			return true
	return false

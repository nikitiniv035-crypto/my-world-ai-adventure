extends CanvasLayer

signal close_requested

const SaveManager = preload("res://scripts/game_save_manager.gd")
const DEFAULT_WORLD_ID := "world_default"
const DEFAULT_WORLD_NAME := "Мой первый мир"
const DEFAULT_WORLD_SEED := 20261226

var world_list: OptionButton
var status_label: Label
var create_button: Button
var rename_button: Button
var delete_button: Button
var back_button: Button
var switch_dialog: ConfirmationDialog
var rename_dialog: ConfirmationDialog
var rename_input: LineEdit
var delete_dialog: ConfirmationDialog
var active_world_id := ""
var pending_world_metadata: Dictionary = {}
var pending_rename_world_id := ""
var pending_delete_world_id := ""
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
	panel.custom_minimum_size = Vector2(320, 0)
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

	var action_row := HBoxContainer.new()
	action_row.add_theme_constant_override("separation", 4)
	column.add_child(action_row)

	create_button = Button.new()
	create_button.text = "Новый"
	create_button.custom_minimum_size = Vector2(92, 48)
	create_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	create_button.pressed.connect(_on_create_world)
	action_row.add_child(create_button)

	rename_button = Button.new()
	rename_button.text = "Имя"
	rename_button.custom_minimum_size = Vector2(72, 48)
	rename_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rename_button.pressed.connect(_on_rename_world)
	action_row.add_child(rename_button)

	delete_button = Button.new()
	delete_button.text = "Удалить"
	delete_button.custom_minimum_size = Vector2(88, 48)
	delete_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	delete_button.pressed.connect(_on_delete_world)
	action_row.add_child(delete_button)

	back_button = Button.new()
	back_button.text = "Назад"
	back_button.custom_minimum_size = Vector2(0, 44)
	back_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	back_button.pressed.connect(_on_back_pressed)
	column.add_child(back_button)

	status_label = Label.new()
	status_label.text = "Выберите мир"
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(status_label)

	switch_dialog = ConfirmationDialog.new()
	switch_dialog.name = "SwitchWorldConfirmation"
	switch_dialog.title = "Сменить игровой мир?"
	switch_dialog.get_ok_button().text = "Перейти"
	switch_dialog.confirmed.connect(_confirm_pending_world_switch)
	switch_dialog.canceled.connect(_cancel_pending_world_switch)
	add_child(switch_dialog)

	rename_dialog = ConfirmationDialog.new()
	rename_dialog.name = "RenameWorldDialog"
	rename_dialog.title = "Переименовать мир"
	rename_dialog.dialog_text = "Введите новое название:"
	rename_dialog.get_ok_button().text = "Сохранить"
	rename_input = LineEdit.new()
	rename_input.name = "WorldNameInput"
	rename_input.max_length = 48
	rename_input.placeholder_text = "Название мира"
	rename_dialog.add_child(rename_input)
	rename_dialog.confirmed.connect(_confirm_rename_world)
	rename_dialog.canceled.connect(_cancel_pending_rename)
	add_child(rename_dialog)

	delete_dialog = ConfirmationDialog.new()
	delete_dialog.name = "DeleteWorldConfirmation"
	delete_dialog.title = "Удалить игровой мир?"
	delete_dialog.get_ok_button().text = "Удалить"
	delete_dialog.confirmed.connect(_confirm_delete_world)
	delete_dialog.canceled.connect(_cancel_pending_delete)
	add_child(delete_dialog)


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


func _select_list_item(selected_id: String) -> void:
	for index in range(world_list.item_count):
		var metadata: Dictionary = world_list.get_item_metadata(index)
		if String(metadata.get("world_id", "")) == selected_id:
			world_list.select(index)
			return


func _restore_active_selection() -> void:
	if not active_world_id.is_empty():
		_select_list_item(active_world_id)


func _on_world_selected(index: int) -> void:
	if is_refreshing or index < 0 or index >= world_list.item_count:
		return
	var metadata: Dictionary = world_list.get_item_metadata(index)
	var selected_id := String(metadata.get("world_id", ""))
	if selected_id.is_empty() or selected_id == active_world_id:
		return
	pending_world_metadata = metadata.duplicate(true)
	var display_name := world_list.get_item_text(index)
	switch_dialog.dialog_text = "Перейти в мир «%s»? Текущий мир будет сохранён." % display_name
	switch_dialog.popup_centered()


func _confirm_pending_world_switch() -> void:
	switch_dialog.hide()
	var metadata := pending_world_metadata.duplicate(true)
	pending_world_metadata.clear()
	if metadata.is_empty() or not _apply_world(metadata):
		_restore_active_selection()


func _cancel_pending_world_switch() -> void:
	switch_dialog.hide()
	pending_world_metadata.clear()
	_restore_active_selection()


func _apply_world(metadata: Dictionary) -> bool:
	var selected_id := String(metadata.get("world_id", ""))
	var selected_seed := int(metadata.get("world_seed", -1))
	var world := get_parent()
	if selected_id.is_empty() or selected_seed < 0 or not world.has_method("activate_world"):
		status_label.text = "Не удалось открыть мир"
		return false
	if not world.activate_world(selected_id, selected_seed):
		status_label.text = "Ошибка загрузки мира"
		return false

	active_world_id = selected_id
	var profile := SaveManager.load_profile()
	profile["active_world_id"] = selected_id
	if not SaveManager.save_profile(profile):
		status_label.text = "Мир открыт, но профиль не обновлён"
		return true
	status_label.text = "Открыт мир · Seed: %d" % selected_seed
	return true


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


func _on_rename_world() -> void:
	var index := world_list.selected
	if index < 0 or index >= world_list.item_count:
		status_label.text = "Сначала выберите мир"
		return
	var metadata: Dictionary = world_list.get_item_metadata(index)
	pending_rename_world_id = String(metadata.get("world_id", ""))
	rename_input.text = world_list.get_item_text(index)
	rename_dialog.popup_centered(Vector2i(360, 150))
	rename_input.grab_focus()
	rename_input.select_all()


func _confirm_rename_world() -> void:
	rename_dialog.hide()
	var target_id := pending_rename_world_id
	pending_rename_world_id = ""
	if target_id.is_empty():
		return
	if not SaveManager.rename_world(target_id, rename_input.text):
		status_label.text = "Не удалось переименовать мир. Проверьте название."
		return
	_refresh_world_list(SaveManager.list_worlds(), active_world_id)
	_select_list_item(target_id)
	status_label.text = "Название мира сохранено"


func _cancel_pending_rename() -> void:
	rename_dialog.hide()
	pending_rename_world_id = ""


func _on_delete_world() -> void:
	var index := world_list.selected
	if index < 0 or index >= world_list.item_count:
		status_label.text = "Сначала выберите мир"
		return
	var metadata: Dictionary = world_list.get_item_metadata(index)
	var target_id := String(metadata.get("world_id", ""))
	if target_id == active_world_id:
		status_label.text = "Сначала переключитесь на другой мир"
		_restore_active_selection()
		return
	if SaveManager.list_worlds().size() <= 1:
		status_label.text = "Нельзя удалить последний мир"
		return
	pending_delete_world_id = target_id
	delete_dialog.dialog_text = "Удалить мир «%s» вместе со всеми его сохранениями? Это действие нельзя отменить." % world_list.get_item_text(index)
	delete_dialog.popup_centered()


func _confirm_delete_world() -> void:
	delete_dialog.hide()
	var target_id := pending_delete_world_id
	pending_delete_world_id = ""
	if target_id.is_empty() or target_id == active_world_id:
		_restore_active_selection()
		return
	if not SaveManager.delete_world(target_id):
		status_label.text = "Не удалось удалить мир"
		return
	_refresh_world_list(SaveManager.list_worlds(), active_world_id)
	_restore_active_selection()
	status_label.text = "Мир и его сохранения удалены"


func _cancel_pending_delete() -> void:
	delete_dialog.hide()
	pending_delete_world_id = ""
	_restore_active_selection()



func _on_back_pressed() -> void:
	close_requested.emit()


func _contains_world(worlds: Array[Dictionary], target_id: String) -> bool:
	for entry in worlds:
		if String(entry.get("world_id", "")) == target_id:
			return true
	return false

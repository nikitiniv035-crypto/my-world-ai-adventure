extends RefCounted
class_name GameSaveManager

const SCHEMA_VERSION := 1
const WORLD_STATE_SCHEMA_VERSION := 2
const PROFILE_PATH := "user://profile/profile.json"
const WORLD_INDEX_PATH := "user://worlds/index.json"


static func _atomic_write(path: String, content: String) -> bool:
	var directory := path.get_base_dir()
	var absolute_directory := ProjectSettings.globalize_path(directory)
	var mkdir_error := DirAccess.make_dir_recursive_absolute(absolute_directory)
	if mkdir_error != OK:
		push_error("SAVE_DIRECTORY_FAILED: %s" % error_string(mkdir_error))
		return false

	var temporary := path + ".tmp"
	var backup := path + ".bak"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		push_error("SAVE_OPEN_FAILED: %s" % path)
		return false
	file.store_string(content)
	file.flush()
	file.close()

	if FileAccess.file_exists(path):
		if FileAccess.file_exists(backup):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(backup))
		var backup_error := DirAccess.rename_absolute(
			ProjectSettings.globalize_path(path),
			ProjectSettings.globalize_path(backup)
		)
		if backup_error != OK:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary))
			push_error("SAVE_BACKUP_FAILED: %s" % error_string(backup_error))
			return false

	var promote_error := DirAccess.rename_absolute(
		ProjectSettings.globalize_path(temporary),
		ProjectSettings.globalize_path(path)
	)
	if promote_error != OK:
		if FileAccess.file_exists(backup):
			DirAccess.rename_absolute(ProjectSettings.globalize_path(backup), ProjectSettings.globalize_path(path))
		push_error("SAVE_PROMOTE_FAILED: %s" % error_string(promote_error))
		return false
	if FileAccess.file_exists(backup):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(backup))
	return true


static func _read_dictionary(path: String) -> Dictionary:
	var selected_path := path
	if not FileAccess.file_exists(selected_path) and FileAccess.file_exists(path + ".bak"):
		var restore_error := DirAccess.rename_absolute(
			ProjectSettings.globalize_path(path + ".bak"),
			ProjectSettings.globalize_path(path)
		)
		if restore_error != OK:
			push_error("SAVE_RECOVERY_FAILED: %s" % error_string(restore_error))
			return {}
	if not FileAccess.file_exists(selected_path):
		return {}
	var file := FileAccess.open(selected_path, FileAccess.READ)
	if file == null:
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	return parsed if parsed is Dictionary else {}


static func save_profile(profile_data: Dictionary) -> bool:
	var payload := {
		"schema_version": SCHEMA_VERSION,
		"profile": profile_data.duplicate(true)
	}
	return _atomic_write(PROFILE_PATH, JSON.stringify(payload, "\t"))


static func load_profile() -> Dictionary:
	var payload := _read_dictionary(PROFILE_PATH)
	if payload.is_empty():
		return {}
	if int(payload.get("schema_version", 0)) != SCHEMA_VERSION:
		push_error("PROFILE_SCHEMA_UNSUPPORTED")
		return {}
	var profile: Variant = payload.get("profile", null)
	return profile.duplicate(true) if profile is Dictionary else {}


static func list_worlds() -> Array[Dictionary]:
	var payload := _read_dictionary(WORLD_INDEX_PATH)
	if payload.is_empty():
		return []
	if int(payload.get("schema_version", 0)) != SCHEMA_VERSION:
		push_error("WORLD_INDEX_SCHEMA_UNSUPPORTED")
		return []
	var entries: Variant = payload.get("worlds", null)
	if not entries is Array:
		return []
	var result: Array[Dictionary] = []
	for entry in entries:
		if entry is Dictionary and _valid_world_id(String(entry.get("world_id", ""))) and int(entry.get("world_seed", -1)) >= 0:
			result.append(entry.duplicate(true))
	return result


static func create_world(world_id: String, display_name: String, world_seed: int) -> bool:
	if not _valid_world_id(world_id) or display_name.strip_edges().is_empty() or world_seed < 0:
		return false
	var worlds := list_worlds()
	for entry in worlds:
		if String(entry.get("world_id", "")) == world_id:
			return false
	worlds.append({
		"world_id": world_id,
		"display_name": display_name.strip_edges(),
		"world_seed": world_seed,
		"created_unix": int(Time.get_unix_time_from_system())
	})
	return _atomic_write(WORLD_INDEX_PATH, JSON.stringify({
		"schema_version": SCHEMA_VERSION,
		"worlds": worlds
	}, "\t"))


static func _world_state_path(world_id: String) -> String:
	if not _valid_world_id(world_id):
		return ""
	return "user://worlds/%s/player_state.json" % world_id


static func save_world_state(world_id: String, world_seed: int, state: Dictionary) -> bool:
	var path := _world_state_path(world_id)
	if path.is_empty() or world_seed < 0:
		return false
	var position: Variant = state.get("player_position", null)
	if not position is Array or position.size() != 3:
		return false
	for coordinate in position:
		if not (coordinate is int or coordinate is float):
			return false
	var payload := {
		"schema_version": WORLD_STATE_SCHEMA_VERSION,
		"state_schema_version": 1,
		"world_id": world_id,
		"world_seed": world_seed,
		"state": state.duplicate(true)
	}
	return _atomic_write(path, JSON.stringify(payload, "\t"))


static func load_world_state(world_id: String, world_seed: int) -> Dictionary:
	var path := _world_state_path(world_id)
	if path.is_empty() or world_seed < 0:
		return {}
	var payload := _read_dictionary(path)
	if payload.is_empty():
		return {}
	payload = _migrate_world_state_payload(payload)
	if payload.is_empty():
		return {}
	if int(payload.get("state_schema_version", 0)) != 1:
		push_warning("WORLD_STATE_CONTENT_SCHEMA_UNSUPPORTED: refusing to load unknown player-state content.")
		return {}
	if String(payload.get("world_id", "")) != world_id:
		push_warning("WORLD_STATE_ID_MISMATCH: refusing to apply another world's state.")
		return {}
	if int(payload.get("world_seed", -1)) != world_seed:
		push_warning("WORLD_STATE_SEED_MISMATCH: refusing to apply state from a different world seed.")
		return {}
	var state: Variant = payload.get("state", null)
	if not state is Dictionary:
		return {}
	var position: Variant = state.get("player_position", null)
	if not position is Array or position.size() != 3:
		return {}
	for coordinate in position:
		if not (coordinate is int or coordinate is float):
			return {}
	return state.duplicate(true)



static func _migrate_world_state_payload(source: Dictionary) -> Dictionary:
	var raw_version: Variant = source.get("schema_version", null)
	if not (raw_version is int or raw_version is float):
		push_warning("WORLD_STATE_SCHEMA_INVALID: missing numeric schema version.")
		return {}
	var version := int(raw_version)
	if version < 1 or float(raw_version) != float(version) or version > WORLD_STATE_SCHEMA_VERSION:
		push_warning("WORLD_STATE_SCHEMA_UNSUPPORTED: refusing to rewrite or apply an unknown schema.")
		return {}

	var migrated := source.duplicate(true)
	while version < WORLD_STATE_SCHEMA_VERSION:
		match version:
			1:
				# v1 stored the state envelope without a content-schema marker.
				# Preserve every original field and introduce an explicit state schema.
				migrated["state_schema_version"] = 1
				migrated["schema_version"] = 2
				version = 2
			_:
				push_warning("WORLD_STATE_MIGRATION_MISSING: no migration registered for schema %d." % version)
				return {}
	return migrated


static func _valid_world_id(world_id: String) -> bool:
	if world_id.is_empty() or world_id.length() > 64 or world_id == "." or world_id == "..":
		return false
	for character in world_id:
		var code := character.unicode_at(0)
		if not ((code >= 48 and code <= 57) or (code >= 65 and code <= 90) or (code >= 97 and code <= 122) or character == "_" or character == "-"):
			return false
	return true

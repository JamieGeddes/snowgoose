class_name SaveGame
extends RefCounted
## JSON save file helpers. Pure functions, no global state.

const VERSION := 1
const DEFAULT_PATH := "user://save.json"


static func write(data: Dictionary, path: String = DEFAULT_PATH) -> bool:
	var out := data.duplicate(true)
	out["version"] = VERSION
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("SaveGame: cannot write %s (%s)" % [path, FileAccess.get_open_error()])
		return false
	file.store_string(JSON.stringify(out, "\t"))
	file.close()
	return true


## Returns {} if the file is missing or unreadable.
static func read(path: String = DEFAULT_PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var text := FileAccess.get_file_as_string(path)
	var json := JSON.new()
	var parsed: Variant = json.data if json.parse(text) == OK else null
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("SaveGame: %s is corrupt, ignoring" % path)
		return {}
	return parsed


static func erase(path: String = DEFAULT_PATH) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

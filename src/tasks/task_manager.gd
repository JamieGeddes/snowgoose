extends Node
## Autoload `TaskManager`. Loads every TaskDef under res://src/tasks/defs/<level_id>/,
## listens to `Events.fact`, and re-emits progress on the Events bus:
## task_completed, task_revealed, level_completed, level_unlocked.
## Progress is saved to user://save.json after every change and loaded on start.
##
## Read API for the UI: levels(), tasks_for_level(level_id), is_level_unlocked(level_id),
## is_level_complete(level_id), is_task_complete(task_id), current_level().
## Every level's tasks count whether or not it is unlocked; "unlocked" only means reached in
## order (see TaskTracker) and picks where "Play" resumes.

signal progress_changed

const DEFS_DIR := "res://src/tasks/defs"

var save_path := SaveGame.DEFAULT_PATH
var autosave := true
var tracker := TaskTracker.new()


func _ready() -> void:
	tracker.add_defs(load_defs(DEFS_DIR))
	load_progress()
	Events.fact.connect(_on_fact)


## Loads every TaskDef .tres found in `dir` and its subfolders.
static func load_defs(dir: String) -> Array[TaskDef]:
	var out: Array[TaskDef] = []
	var da := DirAccess.open(dir)
	if da == null:
		return out
	var files := Array(da.get_files())
	files.sort()
	for f: String in files:
		var file := f.trim_suffix(".remap")
		if file.ends_with(".tres") or file.ends_with(".res"):
			var res := load(dir.path_join(file))
			if res is TaskDef:
				out.append(res)
	var dirs := Array(da.get_directories())
	dirs.sort()
	for sub: String in dirs:
		out.append_array(load_defs(dir.path_join(sub)))
	return out


func levels() -> Array[StringName]:
	return tracker.level_order.duplicate()


func tasks_for_level(level_id: StringName) -> Array[Dictionary]:
	return tracker.tasks_for_level(level_id)


func is_level_unlocked(level_id: StringName) -> bool:
	return tracker.is_level_unlocked(level_id)


func is_level_complete(level_id: StringName) -> bool:
	return tracker.is_level_complete(level_id)


func is_task_complete(task_id: StringName) -> bool:
	return tracker.is_complete(task_id)


func get_task(task_id: StringName) -> TaskDef:
	return tracker.get_def(task_id)


## The furthest unlocked level in level order (not unlock order, which a save may scramble).
func current_level() -> StringName:
	var unlocked := tracker.unlocked_levels()
	for i in range(tracker.level_order.size() - 1, -1, -1):
		if tracker.level_order[i] in unlocked:
			return tracker.level_order[i]
	return &""


func load_progress() -> void:
	tracker.load_save_dict(SaveGame.read(save_path))
	progress_changed.emit()


func save_progress() -> void:
	SaveGame.write(tracker.to_save_dict(), save_path)


## Marks `level_id` as reached (dev runs and tests that start a later level on fresh progress).
func unlock_level(level_id: StringName) -> void:
	if tracker.unlock(level_id):
		tracker.dirty = false
		if autosave:
			save_progress()
		progress_changed.emit()


## Wipes progress and the save file. Pond is unlocked again.
func reset_progress() -> void:
	tracker.reset()
	SaveGame.erase(save_path)
	progress_changed.emit()


func _on_fact(fact_name: StringName, data: Dictionary) -> void:
	var events := tracker.handle_fact(fact_name, data)
	if not tracker.dirty and events.is_empty():
		return
	tracker.dirty = false
	if autosave:
		save_progress()
	for e in events:
		match e.type:
			&"task_completed": Events.task_completed.emit(e.id)
			&"task_revealed": Events.task_revealed.emit(e.id)
			&"level_completed": Events.level_completed.emit(e.id)
			&"level_unlocked": Events.level_unlocked.emit(e.id)
	progress_changed.emit()

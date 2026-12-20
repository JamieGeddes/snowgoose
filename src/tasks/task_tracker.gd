class_name TaskTracker
extends RefCounted
## Pure task progress logic: matching facts, counting, final-task reveal and level unlocks.
## No nodes, no signals to Events: `handle_fact` returns the events that happened so the
## TaskManager autoload (or a test) can act on them.
##
## "Unlocked" records how far the player has got by finishing levels in order (the first level,
## then each next one when the previous is completed). It restricts nothing: any level can be
## chosen from the level select and its tasks count. It only decides where title "Play" resumes
## and which level the select highlights first. It stays in the save for compatibility.
##
## Event dictionaries: {type = &"task_completed" | &"task_revealed" | &"level_completed"
## | &"level_unlocked", id = StringName}.

const DEFAULT_LEVELS: Array[StringName] = [&"pond", &"market", &"hill", &"station", &"square"]

## Normal tasks needed to reveal a level's final task.
var reveal_threshold := 5
## Set whenever any progress changes; the owner clears it after saving.
var dirty := false
var level_order: Array[StringName] = DEFAULT_LEVELS.duplicate()

var _defs: Dictionary = {}          # id -> TaskDef
var _order: Array[StringName] = []  # insertion order of ids
var _counts: Dictionary = {}        # id -> int
var _parts: Dictionary = {}         # id -> Array[bool] (multi-part tasks)
var _completed: Dictionary = {}     # id -> true
var _revealed: Dictionary = {}      # id -> true
var _unlocked: Array[StringName] = []


func _init(levels: Array[StringName] = DEFAULT_LEVELS) -> void:
	level_order = levels.duplicate()
	reset()


func add_def(def: TaskDef) -> void:
	if def == null or def.id == &"":
		push_warning("TaskTracker: ignoring TaskDef without id")
		return
	if not _defs.has(def.id):
		_order.append(def.id)
	_defs[def.id] = def


func add_defs(defs: Array) -> void:
	for d: TaskDef in defs:
		add_def(d)


func reset() -> void:
	_counts.clear()
	_parts.clear()
	_completed.clear()
	_revealed.clear()
	_unlocked.clear()
	if not level_order.is_empty():
		_unlocked.append(level_order[0])


# --- Queries -----------------------------------------------------------------

func get_def(id: StringName) -> TaskDef:
	return _defs.get(id)


func is_complete(id: StringName) -> bool:
	return _completed.has(id)


func is_visible(id: StringName) -> bool:
	var def: TaskDef = _defs.get(id)
	return def != null and (not def.hidden or _revealed.has(id))


func is_level_unlocked(level_id: StringName) -> bool:
	return level_id in _unlocked


func is_level_complete(level_id: StringName) -> bool:
	var finals := _ids_for(level_id, true)
	if finals.is_empty():
		return false
	for id in finals:
		if not _completed.has(id):
			return false
	return true


## Marks a level as reached without completing the one before (dev runs and tests that start
## mid-game). Returns true if it was not reached yet.
func unlock(level_id: StringName) -> bool:
	if level_id == &"" or level_id in _unlocked or not level_id in level_order:
		return false
	_unlocked.append(level_id)
	dirty = true
	return true


func unlocked_levels() -> Array[StringName]:
	return _unlocked.duplicate()


func progress_of(id: StringName) -> int:
	var def: TaskDef = _defs.get(id)
	if def == null:
		return 0
	if _completed.has(id):
		return def.target_count()
	if def.is_multi_part():
		return (_parts.get(id, []) as Array).count(true)
	return _counts.get(id, 0)


## Normal (non-final) tasks completed in a level.
func normal_completed(level_id: StringName) -> int:
	var n := 0
	for id in _ids_for(level_id, false):
		if _completed.has(id):
			n += 1
	return n


## UI read API: one Dictionary per task, list order (normal tasks then final).
## {id, text, done, visible, is_final, progress, count}
func tasks_for_level(level_id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for want_final in [false, true]:
		for id in _ids_for(level_id, want_final):
			var def: TaskDef = _defs[id]
			out.append({
				id = id,
				text = def.text,
				done = _completed.has(id),
				visible = is_visible(id),
				is_final = def.is_final,
				progress = progress_of(id),
				count = def.target_count(),
			})
	return out


# --- Fact handling -------------------------------------------------------------

func handle_fact(fact_name: StringName, data: Dictionary) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	for id in _order:
		if _completed.has(id):
			continue
		var def: TaskDef = _defs[id]
		if def.hidden and not _revealed.has(id):
			continue
		if _apply(def, fact_name, data):
			_complete(def, events)
	return events


## Returns true if this fact completed the task.
func _apply(def: TaskDef, fact_name: StringName, data: Dictionary) -> bool:
	if def.is_multi_part():
		var parts: Array = _parts.get(def.id, [])
		parts.resize(def.requires_all.size())
		for i in parts.size():
			if parts[i] == null:
				parts[i] = false
		var changed := false
		for i in def.requires_all.size():
			var pattern: Dictionary = def.requires_all[i]
			if fact_name == def.fact and TaskDef.data_matches(pattern, data):
				parts[i] = true
				changed = true
			elif def.unset_fact != &"" and fact_name == def.unset_fact and TaskDef.data_matches(pattern, data):
				parts[i] = false
				changed = true
		_parts[def.id] = parts
		dirty = dirty or changed
		return changed and not parts.has(false)
	if fact_name != def.fact or not TaskDef.data_matches(def.match, data):
		return false
	var n: int = _counts.get(def.id, 0) + 1
	_counts[def.id] = n
	dirty = true
	return n >= maxi(def.count, 1)


func _complete(def: TaskDef, events: Array[Dictionary]) -> void:
	_completed[def.id] = true
	events.append({type = &"task_completed", id = def.id})
	if def.is_final:
		if is_level_complete(def.level_id):
			events.append({type = &"level_completed", id = def.level_id})
			var next := _next_level(def.level_id)
			if next != &"" and not is_level_unlocked(next):
				_unlocked.append(next)
				events.append({type = &"level_unlocked", id = next})
	else:
		_check_reveal(def.level_id, events)


func _check_reveal(level_id: StringName, events: Array[Dictionary]) -> void:
	var normals := _ids_for(level_id, false)
	var needed := mini(reveal_threshold, normals.size())
	if normal_completed(level_id) < needed:
		return
	for id in _ids_for(level_id, true):
		if not _revealed.has(id):
			_revealed[id] = true
			if (_defs[id] as TaskDef).hidden:
				events.append({type = &"task_revealed", id = id})


func _next_level(level_id: StringName) -> StringName:
	var i := level_order.find(level_id)
	if i < 0 or i + 1 >= level_order.size():
		return &""
	return level_order[i + 1]


func _ids_for(level_id: StringName, finals: bool) -> Array[StringName]:
	var out: Array[StringName] = []
	for id in _order:
		var def: TaskDef = _defs[id]
		if def.level_id == level_id and def.is_final == finals:
			out.append(id)
	return out


# --- Persistence ----------------------------------------------------------------

func to_save_dict() -> Dictionary:
	var counts := {}
	for id: StringName in _counts:
		if not _completed.has(id):
			counts[str(id)] = _counts[id]
	var parts := {}
	for id: StringName in _parts:
		if not _completed.has(id):
			parts[str(id)] = _parts[id]
	return {
		completed = _completed.keys().map(func(k: StringName) -> String: return str(k)),
		unlocked = _unlocked.map(func(k: StringName) -> String: return str(k)),
		counts = counts,
		parts = parts,
	}


func load_save_dict(data: Dictionary) -> void:
	reset()
	for id: Variant in data.get("unlocked", []):
		var sid := StringName(str(id))
		if sid in level_order and not sid in _unlocked:
			_unlocked.append(sid)
	for id: Variant in data.get("completed", []):
		var sid := StringName(str(id))
		if _defs.has(sid):
			_completed[sid] = true
	var counts: Dictionary = data.get("counts", {})
	for id: Variant in counts:
		_counts[StringName(str(id))] = int(counts[id])
	var parts: Dictionary = data.get("parts", {})
	for id: Variant in parts:
		var arr: Array = []
		for v: Variant in parts[id]:
			arr.append(bool(v))
		_parts[StringName(str(id))] = arr
	# Reveal state is derived, not stored.
	var ignored: Array[Dictionary] = []
	for level_id in level_order:
		_check_reveal(level_id, ignored)
	dirty = false

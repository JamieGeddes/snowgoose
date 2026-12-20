class_name LevelFlow
extends RefCounted
## Pure level-order logic used by the Game autoload: the order of the five areas, where each
## one's scene lives, what comes next, where title "Play" resumes and what the level select shows. No nodes and no autoloads,
## so it is unit-testable; scene existence is checked through an injectable callable.
##
## A level "is playable" when its scene path is registered in SCENES and the file exists. To add
## a level, create its scene at the path below: nothing else in Game needs to change.

const ORDER: Array[StringName] = [&"pond", &"market", &"hill", &"station", &"square"]
const SCENES := {
	&"pond": "res://src/levels/01_pond/pond_level.tscn",
	&"market": "res://src/levels/02_market/market_level.tscn",
	&"hill": "res://src/levels/03_hill/hill_level.tscn",
	&"station": "res://src/levels/04_station/station_level.tscn",
	&"square": "res://src/levels/05_square/square_level.tscn",
}
const NAMES := {
	&"pond": "Frozen Pond",
	&"market": "Winter Market",
	&"hill": "Sledging Hill",
	&"station": "Railway Station",
	&"square": "Town Square Fête",
}

var order: Array[StringName]
var scenes: Dictionary
var _exists: Callable


## `exists` is called with a scene path and returns bool; defaults to ResourceLoader.exists.
func _init(level_order: Array[StringName] = ORDER, scene_paths: Dictionary = SCENES,
		exists: Callable = Callable()) -> void:
	order = level_order.duplicate()
	scenes = scene_paths.duplicate()
	_exists = exists if exists.is_valid() else Callable(ResourceLoader, &"exists")


## The scene path of a playable level, else "".
func scene_path(level_id: StringName) -> String:
	var path: String = scenes.get(level_id, "")
	if path == "" or not bool(_exists.call(path)):
		return ""
	return path


func has_scene(level_id: StringName) -> bool:
	return scene_path(level_id) != ""


func level_for_scene(path: String) -> StringName:
	if path == "":
		return &""
	for id: StringName in scenes:
		if scenes[id] == path:
			return id
	return &""


static func level_name(level_id: StringName) -> String:
	return NAMES.get(level_id, String(level_id).capitalize())


func next_level(level_id: StringName) -> StringName:
	var i := order.find(level_id)
	return order[i + 1] if i >= 0 and i + 1 < order.size() else &""


## The end card text for a completed level: [title, subtitle]; subtitle may be "".
## "The End" for the last level, a pointer to the open gate when the next level has a
## scene, otherwise "To be continued".
func end_card_lines(level_id: StringName) -> Array[String]:
	var next := next_level(level_id)
	if next == &"" and order.has(level_id):
		return ["The End", "The fête is open. Honk!"]
	var next_name := level_name(next) if next != &"" else ""
	if has_scene(next):
		return ["The gate is open", "Through it to the %s" % next_name]
	return ["To be continued", next_name]


func previous_level(level_id: StringName) -> StringName:
	var i := order.find(level_id)
	return order[i - 1] if i > 0 else &""


## The entry a goose arrives at when it comes from `level_id`: &"from_pond" and so on.
static func entry_from(level_id: StringName) -> StringName:
	return StringName("from_" + String(level_id))


## Where "Play" starts: `current` if playable, else the furthest playable level in `unlocked`,
## else the first playable level in the order, else &"".
func resume_level(current: StringName, unlocked: Array) -> StringName:
	if has_scene(current):
		return current
	var best := -1
	for id: Variant in unlocked:
		var i := order.find(StringName(str(id)))
		if i > best and has_scene(order[i]):
			best = i
	if best >= 0:
		return order[best]
	for id in order:
		if has_scene(id):
			return id
	return &""


## Level select rows, one per level in order: {id, name, playable, complete}. Every level with a
## scene is playable whatever the save says; `is_complete` is called with a level id.
func select_entries(is_complete: Callable) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in order:
		out.append({
			id = id,
			name = level_name(id),
			playable = has_scene(id),
			complete = bool(is_complete.call(id)),
		})
	return out


## Index in `entries` the level select focuses first: the row for `preferred` if playable, else
## the first playable row, else -1.
static func select_default(entries: Array[Dictionary], preferred: StringName) -> int:
	var first := -1
	for i in entries.size():
		if not entries[i].playable:
			continue
		if entries[i].id == preferred:
			return i
		if first < 0:
			first = i
	return first

extends GutTest
## The pond's market exit and arrival entries, with the real level and goose. Game itself never
## changes scene here: under GUT no level is the current scene, so travel requests are ignored.

const LEVEL := "res://src/levels/01_pond/pond_level.tscn"
const SAVE := "user://test_level_travel_save.json"

var _old_save_path: String
var _requests: Array = []


func before_all() -> void:
	_old_save_path = TaskManager.save_path
	TaskManager.save_path = SAVE
	TaskManager.reset_progress()
	Events.travel_requested.connect(_on_travel)


func after_all() -> void:
	Events.travel_requested.disconnect(_on_travel)
	TaskManager.reset_progress()
	TaskManager.save_path = _old_save_path
	TaskManager.load_progress()
	Game.arrival_entry = &"start"
	Input.action_release(&"run")


func before_each() -> void:
	_requests.clear()
	Game.arrival_entry = &"start"


func _on_travel(level_id: StringName, entry: StringName) -> void:
	_requests.append([level_id, entry])


func _load() -> LevelBase:
	var level := (load(LEVEL) as PackedScene).instantiate() as LevelBase
	add_child_autofree(level)
	await wait_physics_frames(10)
	return level


func test_start_entry_is_the_nest() -> void:
	var level := await _load()
	assert_eq(level.entry, &"start")
	assert_lt(level.goose.global_position.distance_to(level.mpos(&"GooseSpawn")), 0.6, "goose at the nest")


func test_from_market_entry_is_inside_the_gate() -> void:
	Game.arrival_entry = &"from_market"
	var level := await _load()
	assert_eq(level.entry, &"from_market")
	var gate := level.mpos(&"GateSpot")
	assert_lt(Vector2(level.goose.global_position.x - gate.x, level.goose.global_position.z - gate.z).length(), 0.6,
		"goose just inside the gate")
	# Facing the pond (south, +Z), away from the gate.
	assert_gt(-level.goose.global_basis.z.z, 0.9)
	await wait_physics_frames(30)
	assert_eq(_requests.size(), 0, "arriving does not trip the exit")


func test_market_exit_only_once_gate_open() -> void:
	var level := await _load()
	assert_eq(level.exits.size(), 1)
	var exit := level.exits[0]
	assert_false(level.is_gate_open())
	# Closed gate: even a goose dropped straight into the trigger goes nowhere.
	level.goose.global_position = exit.global_position + Vector3(0, -0.8, 0)
	await wait_physics_frames(10)
	assert_eq(_requests.size(), 0, "no travel while the gate is shut")

	level.goose.global_position = level.mpos(&"GateSpot") + Vector3(0, 0.1, 0)
	await wait_physics_frames(5)
	level.open_gate(true)
	await wait_physics_frames(5)
	var d := GooseDriver.new(level.goose)
	var target := exit.global_position + Vector3(0, -1.0, -1.5)
	await d.go_to(target, {until = func() -> bool: return not _requests.is_empty(), timeout = 8.0})
	d.release_all()
	assert_eq(_requests.size(), 1, "walking through the open gate asks to travel once")
	if not _requests.is_empty():
		assert_eq(_requests[0], [&"market", &"from_pond"])
	assert_eq(Game.current_level_id, &"", "Game stays put: no level is current under GUT")

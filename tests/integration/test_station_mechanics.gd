extends GutTest
## Loads the real Railway Station level headless and checks each task's mechanic with the real
## goose (GooseDriver), one at a time: the facts fire, the tasks tick and the level's own
## reactions happen (the master puts the signal right, the passenger goes to complain, the
## porter carries the case back out, the train leaves and the crossing gates open). Villagers
## that would get in the way of a single check are paused for it; the full playthrough with
## every villager awake is a separate test.

const LEVEL := "res://src/levels/04_station/station_level.tscn"
const SAVE := "user://test_station_mechanics_save.json"

var level: Node3D
var d: GooseDriver
var _old_save_path: String
var _facts: Array[StringName] = []
var _travel: Array = []


func before_all() -> void:
	_old_save_path = TaskManager.save_path
	TaskManager.save_path = SAVE
	TaskManager.reset_progress()
	for id: StringName in [&"market", &"hill", &"station"]:
		TaskManager.unlock_level(id)


func after_all() -> void:
	TaskManager.reset_progress()
	TaskManager.save_path = _old_save_path
	TaskManager.load_progress()
	Input.action_release(&"run")
	Input.action_release(&"sneak")


func _on_fact(n: StringName, _data: Dictionary) -> void:
	_facts.append(n)


func _on_travel(id: StringName, entry: StringName) -> void:
	_travel.append([id, entry])


func _done(task: StringName) -> Callable:
	return func() -> bool: return TaskManager.is_task_complete(task)


func _m(n: StringName) -> Vector3:
	return level.call(&"mpos", n)


func _v(id: StringName) -> Villager:
	return level.villagers[id]


func _pause(ids: Array) -> void:
	for id: StringName in ids:
		_v(id).process_mode = Node.PROCESS_MODE_DISABLED


func _wake(ids: Array) -> void:
	for id: StringName in ids:
		_v(id).process_mode = Node.PROCESS_MODE_INHERIT


func _holding(id: StringName) -> Callable:
	return func() -> bool: return d.goose.held_item != null and (d.goose.held_item as Item).item_id == id


## Puts down whatever the goose holds (after any grab animation has finished).
func _let_go() -> void:
	await d.wait_seconds(0.8)
	await d.drop()
	await d.wait_frames(6)


func _place_goose(p: Vector3, yaw_deg := 0.0) -> void:
	d.goose.global_position = p + Vector3(0, 0.1, 0)
	d.goose.velocity = Vector3.ZERO
	d.goose.rotation.y = deg_to_rad(yaw_deg)
	await d.wait_frames(4)


func test_station_mechanics() -> void:
	level = (load(LEVEL) as PackedScene).instantiate()
	add_child_autofree(level)
	await wait_physics_frames(10)
	Events.fact.connect(_on_fact)
	Events.travel_requested.connect(_on_travel)
	d = GooseDriver.new(level.goose)
	d.verbose = OS.get_environment("PLAYTHROUGH_VERBOSE") != ""
	assert_eq(TaskManager.tasks_for_level(&"station").size(), 8, "seven tasks and the final")
	assert_eq(level.exits.size(), 2, "the hill exit and the gated square exit")

	# 1. Walk from the hill arch along the yard, up the east ramp and into the luggage van.
	var door: Vector3 = _m(&"VanDoor")
	assert_true(await d.go_to(door + Vector3(0, 0, 0.9), {run = true, timeout = 60.0,
		until = _done(&"station_01_stowaway")}), "the goose walks into the van")
	assert_true(TaskManager.is_task_complete(&"station_01_stowaway"), "stowaway task")
	await d.go_to(door + Vector3(0, 0, -1.2), {timeout = 10.0})

	# 4. Drag the passenger's suitcase from the bench into the van (passenger and porter paused).
	_pause([&"passenger", &"porter"])
	var case_: Item = level.items[&"suitcase"]
	assert_true(await d.grab(case_, _holding(&"suitcase")), "the goose takes the suitcase handle")
	assert_true(await d.go_to(door + Vector3(0, 0, 1.6), {timeout = 30.0}), "drags it into the van")
	await _let_go()
	assert_true(await d.wait_until(_done(&"station_04_suitcase"), 4.0), "suitcase task")
	# The porter carries it back out on his rounds.
	await d.go_to(door + Vector3(0, 0, -1.6), {timeout = 10.0})
	_wake([&"porter"])
	var porter := _v(&"porter")
	porter.global_position = level.spot("PorterVan").global_position
	porter.runner.index = 2  # LOAD
	porter.runner.resume()
	assert_true(await d.wait_until(func() -> bool: return case_.is_held() and case_.holder_id == &"porter", 8.0),
		"the porter lifts the case out of the van")
	assert_true(await d.wait_until(func() -> bool: return not case_.is_held() and case_.is_at_home(), 30.0),
		"and puts it back by the bench")
	assert_true(case_.is_heavy(), "heavy again once he lets go")
	assert_true(TaskManager.is_task_complete(&"station_04_suitcase"), "fetching it back does not undo the task")
	_wake([&"passenger"])

	# 5. Cancel the 4:15; the passenger goes to the hatch to complain.
	await _let_go()
	var board: Interactable = level.interactables[&"departures_board"]
	assert_true(await d.grab(board, _done(&"station_05_board")), "board task")
	assert_true(level.call(&"is_board_cancelled"))
	var passenger := _v(&"passenger")
	assert_true(await d.wait_until(func() -> bool: return passenger.runner.index == 4, 6.0), "the passenger goes to complain")

	# 2. Pull the signal lever; the station master comes and puts it back.
	_pause([&"station_master"])
	await _let_go()
	var lever: Interactable = level.interactables[&"signal_lever"]
	assert_true(await d.grab(lever, _done(&"station_02_signal"), {run = true}), "signal task")
	assert_true(level.get(&"signal_clear"), "the signal shows clear")

	# 3. Blow the whistle: the train only toots before the final task is listed.
	var whistle: Item = level.items[&"whistle"]
	assert_true(await d.grab(whistle, _holding(&"whistle"), {run = true}), "the goose takes the whistle")
	await d.tap(&"honk")
	assert_true(await d.wait_until(_done(&"station_03_whistle"), 2.0), "whistle task")
	assert_true(&"train_tooted" in _facts, "the engine answers with a toot")
	assert_false(level.get(&"departing"), "but stays at the platform")
	await _let_go()
	_wake([&"station_master"])
	var master := _v(&"station_master")
	assert_true(await d.wait_until(func() -> bool: return master.state_name() == &"responding", 3.0),
		"the station master comes to see to the lever")
	assert_true(await d.wait_until(func() -> bool: return not level.get(&"signal_clear"), 40.0),
		"and sets the signal back to danger")

	# 6. The station master under the spout gets a shower.
	master.global_position = level.spot("MasterInspect").global_position
	master.runner.index = 4  # INSPECT
	master.runner.resume()
	await d.wait_frames(10)
	_pause([&"station_master"])
	var chain: Interactable = level.interactables[&"crane_chain"]
	assert_true(await d.grab(chain, _done(&"station_06_shower")), "shower task")
	assert_true(master.state_name() == &"startled" or master.brain.state == VillagerBrain.State.STARTLED, "he jumps")
	_wake([&"station_master"])

	# 7. Pack the open suitcase (owners paused so they leave it be).
	_pause([&"passenger", &"ticket_clerk", &"station_master"])
	var case_at: Vector3 = _m(&"OpenSuitcase")
	for id: StringName in [&"sandwich", &"newspaper", &"ticket"]:
		var item: Item = level.items[id]
		# From in front: the bench and the counter are in the way from the sides.
		await d.go_to(item.global_position + Vector3(0, 0, 0.8), {tolerance = 0.2, timeout = 30.0})
		assert_true(await d.grab(item, _holding(id)), "the goose takes the %s" % id)
		await d.go_to(case_at + Vector3(0, 0, 0.75), {tolerance = 0.15, timeout = 30.0})
		await d.face(case_at)
		await _let_go()
		await d.wait_frames(40)
	assert_true(await d.wait_until(_done(&"station_07_packing"), 4.0), "packing task")
	assert_true((level.zones[&"open_suitcase"] as Zone).has_item(&"ticket"), "laid in the case")

	# Final: signal clear, then the whistle. The train leaves and the crossing gates open.
	assert_true(TaskManager.tracker.is_visible(&"station_08_final_departure"), "the final task is listed")
	# Interactable cooldowns count real milliseconds, and headless the whole test runs in a
	# few real seconds: let the lever's run out.
	OS.delay_msec(1100)
	assert_true(await d.grab(lever, func() -> bool: return level.get(&"signal_clear")), "signal off again")
	assert_true(await d.grab(whistle, _holding(&"whistle"), {run = true}), "whistle again")
	await d.tap(&"honk")
	assert_true(await d.wait_until(_done(&"station_08_final_departure"), 2.0), "final task")
	assert_true(TaskManager.is_level_complete(&"station"), "level complete")
	assert_true(level.get(&"departing"), "the train pulls away")
	assert_true(await d.wait_until(func() -> bool: return level.get(&"departed"), 20.0), "into the tunnel")
	var leaf := level.world.get_node("Gates/CrossingGates/LeafNorth") as Node3D
	assert_true(await d.wait_until(func() -> bool: return absf(leaf.rotation.y + PI * 0.5) < 0.05, 6.0),
		"the crossing gates swing open")
	assert_true(level.is_gate_open())
	_wake([&"passenger", &"ticket_clerk", &"station_master"])

	# Out over the crossing to the square.
	await _let_go()
	_travel.clear()
	await d.go_to(_m(&"SquareBeyond") + Vector3(0, 0, 0.8), {run = true, timeout = 60.0,
		until = func() -> bool: return not _travel.is_empty()})
	assert_eq(_travel.size() > 0 and _travel[0] == [&"square", &"from_station"], true, "the square exit works")
	Events.fact.disconnect(_on_fact)
	Events.travel_requested.disconnect(_on_travel)


func test_station_is_playable_and_the_square_not_yet() -> void:
	assert_true(Game.has_level_scene(&"station"), "the station has a scene")
	assert_eq(Game.flow.scene_path(&"station"), LEVEL)
	assert_false(Game.has_level_scene(&"square"), "the square is not built yet")

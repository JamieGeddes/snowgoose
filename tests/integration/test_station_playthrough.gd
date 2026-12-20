extends GutTest
## Loads the real Railway Station level headless and plays it with the real goose, driven only by
## input actions (GooseDriver), completing all seven tasks, the final task and the level.
## Villagers run their real routines and reactions throughout, so the order below is one a
## player could follow. Like a player, the steps that race a villager retry if the villager
## wins (each attempt is logged).
## Set the environment variable PLAYTHROUGH_VERBOSE=1 to print the facts.

const LEVEL := "res://src/levels/04_station/station_level.tscn"
const SAVE := "user://test_station_playthrough_save.json"
## Routine step indices (StationLevel's Master, Pass and Clerk enums).
const MASTER_PACE := 3
const PASS_LOOK_LINE := 3
const PASS_COMPLAIN := 4
const CLERK_SWEEP_B := 2
const CLERK_COAL := 4

var level: Node3D
var d: GooseDriver
var _old_save_path: String
var _completed_levels: Array[StringName] = []
var _travel: Array = []
var _facts: Array[StringName] = []


func before_all() -> void:
	_old_save_path = TaskManager.save_path
	TaskManager.save_path = SAVE
	TaskManager.reset_progress()
	for id: StringName in [&"market", &"hill", &"station"]:
		TaskManager.unlock_level(id)
	Events.level_completed.connect(_on_level_completed)
	Events.travel_requested.connect(_on_travel)


func after_all() -> void:
	Events.level_completed.disconnect(_on_level_completed)
	Events.travel_requested.disconnect(_on_travel)
	if Events.fact.is_connected(_on_fact):
		Events.fact.disconnect(_on_fact)
	TaskManager.reset_progress()
	TaskManager.save_path = _old_save_path
	TaskManager.load_progress()
	Input.action_release(&"run")
	Input.action_release(&"sneak")


func _on_level_completed(id: StringName) -> void:
	_completed_levels.append(id)


func _on_fact(n: StringName, data: Dictionary) -> void:
	_facts.append(n)
	if d != null and d.verbose and not n in [&"honk_heard", &"npc_in_zone", &"goose_in_zone", &"goose_flapped"]:
		print("    fact %s %s" % [n, data])


func _on_travel(id: StringName, entry: StringName) -> void:
	_travel.append([id, entry])


func _done(task: StringName) -> Callable:
	return func() -> bool: return TaskManager.is_task_complete(task)


func _m(n: StringName) -> Vector3:
	return level.call(&"mpos", n)


func _villager(id: StringName) -> Villager:
	return level.villagers[id]


func _holding(id: StringName) -> Callable:
	return func() -> bool: return d.goose.held_item != null and (d.goose.held_item as Item).item_id == id


func _at_step(id: StringName, steps: Array, arrived := true) -> Callable:
	return func() -> bool:
		var v := _villager(id)
		return v.state_name() == &"routine" and v.runner.index in steps and not (arrived and v.runner.needs_travel())


func _report(id: StringName) -> void:
	var v := _villager(id)
	print("playthrough: %s is %s at step %d (travelling %s) at %v, goose at %v" % [id, v.state_name(),
		v.runner.index, v.runner.needs_travel(), v.global_position, d.goose.global_position])


## Interactable cooldowns count real milliseconds, and headless the test runs many simulated
## seconds per real second: let any cooldown run out before using one again.
func _use(it: Interactable, done: Callable, opts := {}) -> bool:
	OS.delay_msec(int(it.cooldown * 1000.0) + 100)
	return await d.grab(it, done, opts)


func test_full_playthrough() -> void:
	level = (load(LEVEL) as PackedScene).instantiate()
	add_child_autofree(level)
	await wait_physics_frames(10)
	d = GooseDriver.new(level.goose)
	d.verbose = OS.get_environment("PLAYTHROUGH_VERBOSE") != ""
	Events.fact.connect(_on_fact)
	assert_eq(TaskManager.tasks_for_level(&"station").size(), 8, "seven tasks and the final")
	assert_eq(TaskManager.tasks_for_level(&"station").filter(func(t: Dictionary) -> bool: return t.done).size(), 0,
		"fresh progress")

	# The van tasks first, while the train stands at the platform (it would come back for them
	# after leaving, but there is no need to wait for it; see test_station_mechanics).
	# 1. Down the yard, up the east ramp and into the luggage van.
	assert_true(await _attempts("stowaway", 3, _stow_away), "1: stowed away in the van")
	# 5. Cancel the 4:15: the passenger storms off to the hatch, leaving her things.
	assert_true(await _attempts("board", 3, _cancel_board), "5: the 4:15 cancelled")
	# 4. While she complains, her suitcase goes in the van.
	assert_true(await _attempts("suitcase", 4, _load_suitcase), "4: suitcase in the van")
	# 2. The lever, while the station master is at the far end of the platform.
	assert_true(await _attempts("signal", 4, _pull_signal), "2: signal lever pulled")
	# 3. His whistle, while he walks to put the signal back. It is the fifth task, so it lists
	# the final, but the train only answers with a toot.
	assert_true(await _attempts("whistle", 4, _blow_whistle), "3: whistle blown")
	assert_true(TaskManager.tracker.is_visible(&"station_08_final_departure"), "final task revealed after five tasks")
	assert_true(&"train_tooted" in _facts, "the first blast at a clear signal only gets a toot")
	assert_false(level.get(&"departing") or level.get(&"departed"), "the train stays at the platform")
	# 7. Her sandwich and newspaper, and a ticket while the clerk is out of her booth.
	assert_true(await _attempts("sandwich", 4, _pack.bind(&"sandwich")), "sandwich packed")
	assert_true(await _attempts("newspaper", 4, _pack.bind(&"newspaper")), "newspaper packed")
	assert_true(await _attempts("ticket", 5, _pack.bind(&"ticket")), "ticket packed")
	assert_true(await d.wait_until(_done(&"station_07_packing"), 3.0), "7: the empty suitcase packed")
	assert_true(await d.wait_until(func() -> bool: return level.get(&"case_shut"), 2.0), "the case shuts on them")
	# 6. Pull the chain while he looks the engine over.
	assert_true(await _attempts("shower", 4, _shower_master), "6: station master showered")
	assert_false(TaskManager.is_task_complete(&"station_08_final_departure"), "the final is still to do")

	# Final: the signal off and the whistle blown before he can put it back.
	assert_true(await _attempts("departure", 4, _send_train_off), "8: the train sent off")
	assert_true(await d.wait_until(func() -> bool: return &"station" in _completed_levels, 2.0), "level completed")
	assert_true(TaskManager.is_level_complete(&"station"))
	assert_true(await d.wait_until(func() -> bool: return level.get(&"departed"), 20.0), "into the tunnel")
	var leaf := level.world.get_node("Gates/CrossingGates/LeafNorth") as Node3D
	assert_true(await d.wait_until(func() -> bool: return absf(leaf.rotation.y + PI * 0.5) < 0.05, 8.0),
		"the crossing gates swing open")
	assert_true(level.is_gate_open())

	# Over the crossing and out to the square.
	if d.goose.held_item != null:
		await d.drop()
	_travel.clear()
	await d.go_to(_m(&"SquareBeyond") + Vector3(0, 0, 0.8), {run = true, timeout = 90.0,
		until = func() -> bool: return not _travel.is_empty()})
	assert_eq(_travel.size(), 1, "walking out over the crossing asks to travel once")
	if not _travel.is_empty():
		assert_eq(_travel[0], [&"square", &"from_station"])
	d.release_all()


## Runs `step` (a coroutine returning bool) up to `tries` times, as a player would retry.
func _attempts(what: String, tries: int, step: Callable) -> bool:
	for i in tries:
		if await step.call():
			if i > 0:
				print("playthrough: %s succeeded on attempt %d" % [what, i + 1])
			return true
		print("playthrough: %s attempt %d failed, trying again" % [what, i + 1])
		d.release_all()
		if d.goose.held_item != null:
			await d.drop()
		await d.wait_seconds(2.0)
	return false


func _stow_away() -> bool:
	var door := _m(&"VanDoor")
	await d.go_to(door + Vector3(0, 0, -1.2), {run = true, timeout = 90.0})
	await d.go_to(door + Vector3(0, 0, 0.9), {run = true, timeout = 10.0, until = _done(&"station_01_stowaway")})
	var ok := TaskManager.is_task_complete(&"station_01_stowaway")
	# Back out before the porter shoos.
	await d.go_to(door + Vector3(0, 0, -1.4), {run = true, timeout = 10.0})
	return ok


func _cancel_board() -> bool:
	var board: Interactable = level.interactables[&"departures_board"]
	if level.call(&"is_board_cancelled"):
		await d.wait_until(func() -> bool: return not level.call(&"is_board_cancelled"), 40.0)
	if not await _use(board, _done(&"station_05_board"), {run = true}):
		return false
	return await d.wait_until(_at_step(&"passenger", [PASS_COMPLAIN], false), 6.0)


## The passenger is at the hatch (or on her way) for long enough to drag the case to the van.
func _load_suitcase() -> bool:
	var case_: Item = level.items[&"suitcase"]
	var door := _m(&"VanDoor")
	if not _at_step(&"passenger", [PASS_COMPLAIN], false).call():
		# Cancel the board again to send her off.
		if not level.call(&"is_board_cancelled"):
			var board: Interactable = level.interactables[&"departures_board"]
			await _use(board, func() -> bool: return level.call(&"is_board_cancelled"), {run = true})
		if not await d.wait_until(_at_step(&"passenger", [PASS_COMPLAIN], false), 30.0):
			_report(&"passenger")
			return false
	if case_.is_held():
		return false
	await d.go_to(case_.global_position + Vector3(0, 0, 0.8), {run = true, tolerance = 0.25, timeout = 20.0})
	if not await d.grab(case_, _holding(&"suitcase")):
		return false
	await d.go_to(door + Vector3(0, 0, -0.6), {timeout = 20.0})
	await d.go_to(door + Vector3(0, 0, 1.6), {timeout = 15.0})
	if not _holding(&"suitcase").call():
		return false
	await d.drop()
	var ok := await d.wait_until(_done(&"station_04_suitcase"), 4.0)
	await d.go_to(door + Vector3(0, 0, -1.4), {run = true, timeout = 10.0})
	return ok


## Takes the sandwich, the newspaper or the ticket to the open case by the bench.
func _pack(id: StringName) -> bool:
	var item: Item = level.items[id]
	var zone: Zone = level.zones[&"open_suitcase"]
	if zone.has_item(id):
		return true
	if item.is_held():
		return false
	var owner := &"ticket_clerk" if id == &"ticket" else &"passenger"
	# From in front: the bench and the counter are in the way from the sides.
	await d.go_to(item.global_position + Vector3(0, 0, 2.5), {run = true, timeout = 40.0})
	# The passenger is away complaining or looking down the line; the clerk must be well away
	# from her booth (sweeping the far end of the platform, back turned, or fetching coal behind
	# the building), not just setting off.
	var away := func() -> bool:
		return _at_step(owner, [PASS_COMPLAIN], false).call() or _at_step(owner, [PASS_LOOK_LINE]).call()
	if owner == &"ticket_clerk":
		away = func() -> bool:
			return _at_step(owner, [CLERK_SWEEP_B, CLERK_COAL]).call() and _villager(owner).runner.step_time < 2.0
	if not await d.wait_until(away, 150.0):
		_report(owner)
		return false
	await d.go_to(item.global_position + Vector3(0, 0, 0.8), {run = true, tolerance = 0.2, timeout = 20.0})
	if not await d.grab(item, _holding(id)):
		_report(owner)
		return false
	var case_at := _m(&"OpenSuitcase")
	await d.go_to(case_at + Vector3(0, 0, 0.75), {run = true, tolerance = 0.15, timeout = 20.0})
	if not _holding(id).call():
		_report(owner)
		return false
	await d.face(case_at)
	await d.drop()
	return await d.wait_until(func() -> bool: return zone.has_item(id), 4.0)


## Waits by the lever frame, on the yard side, for the station master to reach the far end of
## the platform, then pulls.
func _pull_signal() -> bool:
	var lever: Interactable = level.interactables[&"signal_lever"]
	if level.get(&"signal_clear"):
		await d.wait_until(func() -> bool: return not level.get(&"signal_clear"), 60.0)
	await d.go_to(lever.global_position + Vector3(0, 0, -1.0), {run = true, timeout = 90.0})
	if not await d.wait_until(_at_step(&"station_master", [MASTER_PACE]), 150.0):
		_report(&"station_master")
		return false
	return await _use(lever, _done(&"station_02_signal"))


## While the master walks back to put the signal right, his whistle is free on the lectern.
func _blow_whistle() -> bool:
	var whistle: Item = level.items[&"whistle"]
	if whistle.is_held():
		return false
	if not await d.grab(whistle, _holding(&"whistle"), {run = true}):
		return false
	await d.tap(&"honk")
	var ok := await d.wait_until(_done(&"station_03_whistle"), 2.0)
	await d.drop()
	# Out of his way while he takes it back.
	await d.go_to(_m(&"LeverFrame") + Vector3(0, 0, -2.5), {run = true, timeout = 20.0})
	return ok


func _shower_master() -> bool:
	var chain: Interactable = level.interactables[&"crane_chain"]
	await d.go_to(chain.global_position + Vector3(0, 0, -1.2), {run = true, timeout = 60.0})
	if not await d.wait_until(_at_step(&"station_master", [4]), 180.0):
		_report(&"station_master")
		return false
	return await _use(chain, _done(&"station_06_shower"))


## The master is at the far end of the platform: lever, then straight to the lectern for the
## whistle and blow it before he gets back to the lever.
func _send_train_off() -> bool:
	var lever: Interactable = level.interactables[&"signal_lever"]
	var whistle: Item = level.items[&"whistle"]
	if level.get(&"signal_clear"):
		await d.wait_until(func() -> bool: return not level.get(&"signal_clear"), 60.0)
	await d.go_to(lever.global_position + Vector3(0, 0, -1.0), {run = true, timeout = 90.0})
	if not await d.wait_until(func() -> bool:
			return _at_step(&"station_master", [MASTER_PACE]).call() and whistle.is_at_home() and not whistle.is_held(),
			180.0):
		_report(&"station_master")
		return false
	if not await _use(lever, func() -> bool: return level.get(&"signal_clear")):
		return false
	var pulled_at := d._frame
	if not await d.grab(whistle, _holding(&"whistle"), {run = true}):
		return false
	if not level.get(&"signal_clear"):
		return false
	await d.tap(&"honk")
	print("playthrough: whistle blown %.1f s after pulling the lever" % [float(d._frame - pulled_at) / Engine.physics_ticks_per_second])
	var ok := await d.wait_until(_done(&"station_08_final_departure"), 2.0)
	await d.drop()
	return ok

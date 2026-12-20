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

	# 2. Pull the signal lever (the station master puts it back after his grace period; see below).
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
	# The grace period: with the station master at his lever (the worst case), the goose pushes
	# the signal back and pulls it off again. He carries on for SIGNAL_GRACE seconds before he
	# goes to put it right, then takes a moment there: at least ten seconds in all.
	var master := _v(&"station_master")
	# (Put the board right first, or he goes to see to that instead.)
	(board as ToggleInteractable).set_state(&"on_time")
	master.brain.force_state(VillagerBrain.State.ROUTINE)
	master.global_position = level.spot("MasterLever").global_position
	master.runner.index = 5  # LEVER
	master.runner.resume()
	_wake([&"station_master"])
	await d.go_to(lever.global_position + Vector3(0, 0, -0.75), {run = true, tolerance = 0.2, timeout = 30.0})
	OS.delay_msec(1100)
	assert_true(await d.grab(lever, func() -> bool: return not level.get(&"signal_clear")), "the goose puts it back")
	OS.delay_msec(1100)
	assert_true(await d.grab(lever, func() -> bool: return level.get(&"signal_clear")), "and pulls it off again")
	var pulled := d._frame
	var grace: float = level.get(&"SIGNAL_GRACE")
	assert_gte(grace, 7.0, "a grace period of several seconds")
	var to_lever := func() -> bool:
		return master.state_name() == &"responding" and master.brain.respond_target == &"signal_lever"
	var held_off := await d.wait_until(func() -> bool: return not level.get(&"signal_clear") or to_lever.call(),
		grace - 0.5)
	assert_false(held_off, "he does not react to the lever before the grace period is over")
	assert_true(await d.wait_until(to_lever, 3.0), "then he comes to see to the lever")
	assert_true(await d.wait_until(func() -> bool: return not level.get(&"signal_clear"), 40.0),
		"and sets the signal back to danger")
	var waited := float(d._frame - pulled) / Engine.physics_ticks_per_second
	assert_gte(waited, 10.0, "at least ten seconds with the signal off, standing right by it")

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

	# 7. Pack the open suitcase (owners paused so they do not catch the goose on the way).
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
	# The lid snaps shut on all three and they stay in there; their owners leave them be.
	assert_true(await d.wait_until(func() -> bool: return level.get(&"case_shut"), 2.0), "the case shuts")
	var lid := level.world.get_node("Structures/OpenSuitcase/Lid") as Node3D
	assert_true(await d.wait_until(func() -> bool: return absf(lid.rotation.x) < 0.02, 2.0), "lid down")
	_wake([&"passenger", &"ticket_clerk"])
	await d.go_to(_m(&"PlatformEast"), {run = true, timeout = 30.0})
	await d.wait_seconds(30.0)
	for id: StringName in [&"sandwich", &"newspaper", &"ticket"]:
		var item: Item = level.items[id]
		assert_false(item.is_held(), "%s stays in the case" % id)
		assert_false(item.visible, "%s is out of sight under the lid" % id)
		assert_true((level.zones[&"open_suitcase"] as Zone).has_item(id), "%s still in the case" % id)
	for id: StringName in [&"passenger", &"ticket_clerk"]:
		assert_false(_v(id).state_name() in [&"searching", &"retrieving"], "%s is not after it" % id)
	_pause([&"passenger", &"ticket_clerk"])

	# Final: signal clear, then the whistle. The train leaves and the crossing gates open.
	assert_true(TaskManager.tracker.is_visible(&"station_08_final_departure"), "the final task is listed")
	# Interactable cooldowns count real milliseconds, and headless the whole test runs in a
	# few real seconds: let the lever's run out.
	OS.delay_msec(1100)
	await d.go_to(lever.global_position + Vector3(0, 0, -0.75), {run = true, tolerance = 0.2, timeout = 40.0})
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
	# Both van tasks are done, so the train stays away for the rest of the visit.
	assert_false(level.call(&"van_task_left"))
	await d.wait_seconds(float(level.get(&"RETURN_DELAY")) + 5.0)
	assert_true(level.get(&"departed") and not level.get(&"returning"), "the train stays away")

	# Out over the crossing to the square.
	await _let_go()
	_travel.clear()
	await d.go_to(_m(&"SquareBeyond") + Vector3(0, 0, 0.8), {run = true, timeout = 60.0,
		until = func() -> bool: return not _travel.is_empty()})
	assert_eq(_travel.size() > 0 and _travel[0] == [&"square", &"from_station"], true, "the square exit works")
	Events.fact.disconnect(_on_fact)
	Events.travel_requested.disconnect(_on_travel)


func test_station_and_the_square_beyond_it_are_playable() -> void:
	assert_true(Game.has_level_scene(&"station"), "the station has a scene")
	assert_eq(Game.flow.scene_path(&"station"), LEVEL)
	assert_true(Game.has_level_scene(&"square"), "the square beyond the crossing has a scene")


## The train leaves with a van task still to do: it backs in again after RETURN_DELAY, the
## crossing shut across the road while it crosses and open again once it stands, the goose is
## nudged off the line, and the suitcase can then go in the van and be fetched out by the porter.
## Sent off again with both van tasks done, it stays away.
func test_train_comes_back_while_a_van_task_is_left() -> void:
	TaskManager.reset_progress()
	for id: StringName in [&"market", &"hill", &"station"]:
		TaskManager.unlock_level(id)
	level = (load(LEVEL) as PackedScene).instantiate()
	add_child_autofree(level)
	await wait_physics_frames(10)
	Events.fact.connect(_on_fact)
	Events.travel_requested.connect(_on_travel)
	_facts.clear()
	d = GooseDriver.new(level.goose)
	d.verbose = OS.get_environment("PLAYTHROUGH_VERBOSE") != ""
	_pause([&"station_master", &"passenger", &"porter", &"ticket_clerk"])
	# Everything but the suitcase, through the facts the tasks listen for.
	for f: Array in [[&"goose_in_zone", {zone = &"van"}], [&"signal_changed", {by = &"goose"}], [&"whistle_blown", {}],
			[&"interacted", {target = &"departures_board", by = &"goose", state = &"cancelled"}], [&"master_soaked", {}],
			[&"item_in_zone", {item = &"sandwich", zone = &"open_suitcase"}],
			[&"item_in_zone", {item = &"newspaper", zone = &"open_suitcase"}],
			[&"item_in_zone", {item = &"ticket", zone = &"open_suitcase"}]]:
		Events.emit_fact(f[0], f[1])
	assert_true(TaskManager.tracker.is_visible(&"station_08_final_departure"), "the final is listed")
	assert_false(TaskManager.is_task_complete(&"station_04_suitcase"))

	await _send_off()
	assert_true(TaskManager.is_level_complete(&"station"), "level complete")
	assert_true(await d.wait_until(func() -> bool: return level.get(&"departed"), 20.0), "into the tunnel")
	var leaf := level.world.get_node("Gates/CrossingGates/LeafNorth") as Node3D
	assert_true(await d.wait_until(func() -> bool: return absf(leaf.rotation.y + PI * 0.5) < 0.05, 6.0), "gates open")
	assert_true(level.call(&"van_task_left"), "the suitcase is still to load")

	# Stand on the line by the crossing: the returning train sees the goose off it.
	await d.go_to(_m(&"Crossing") + Vector3(2.0, 0, 0), {run = true, timeout = 40.0})
	var delay: float = level.get(&"RETURN_DELAY")
	assert_true(await d.wait_until(func() -> bool: return level.get(&"returning"), delay + 2.0), "the train comes back")
	assert_true(await d.wait_until(func() -> bool: return level.call(&"crossing_shut"), 3.0),
		"the gates shut across the road while it crosses")
	assert_true(&"train_returning" in _facts)
	var track_z := _m(&"Track").z
	assert_true(await d.wait_until(func() -> bool: return absf(d.goose.global_position.z - track_z) > 1.3, 20.0),
		"the goose is nudged off the line")
	var back_time: float = level.get(&"RETURN_TIME")
	assert_true(await d.wait_until(func() -> bool: return not level.get(&"returning"), back_time + 2.0), "it stops")
	assert_almost_eq((level.get(&"train") as Node3D).position.x, 0.0, 0.01, "back at its place at the platform")
	assert_true(&"train_arrived" in _facts)
	assert_true(await d.wait_until(func() -> bool: return absf(leaf.rotation.y + PI * 0.5) < 0.05, 6.0),
		"the gates open to the road again")
	assert_true(level.is_gate_open(), "the square exit stays usable")

	# The suitcase goes in the returned van, and the porter fetches it out again.
	var case_: Item = level.items[&"suitcase"]
	var door := _m(&"VanDoor")
	await d.go_to(case_.global_position + Vector3(0, 0, 0.8), {run = true, tolerance = 0.25, timeout = 40.0})
	assert_true(await d.grab(case_, _holding(&"suitcase")), "the goose takes the suitcase")
	await d.go_to(door + Vector3(0, 0, -0.6), {timeout = 20.0})
	await d.go_to(door + Vector3(0, 0, 1.6), {timeout = 20.0})
	await _let_go()
	assert_true(await d.wait_until(_done(&"station_04_suitcase"), 4.0), "suitcase task in the returned van")
	await d.go_to(door + Vector3(0, 0, -1.6), {timeout = 10.0})
	_wake([&"porter"])
	var porter := _v(&"porter")
	porter.global_position = level.spot("PorterVan").global_position
	porter.runner.index = 2  # LOAD
	porter.runner.resume()
	assert_true(await d.wait_until(func() -> bool: return case_.is_held() and case_.holder_id == &"porter", 10.0),
		"the porter lifts it out of the returned van")
	assert_true(await d.wait_until(func() -> bool: return not case_.is_held() and case_.is_at_home(), 30.0),
		"and puts it back by the bench")

	# Off again; with both van tasks done it does not come back.
	await _send_off()
	assert_true(level.get(&"departing"), "sent off again")
	assert_true(await d.wait_until(func() -> bool: return level.get(&"departed"), 20.0), "into the tunnel again")
	assert_false(level.call(&"van_task_left"))
	await d.wait_seconds(delay + 5.0)
	assert_true(level.get(&"departed") and not level.get(&"returning"), "it stays away")
	Events.fact.disconnect(_on_fact)
	Events.travel_requested.disconnect(_on_travel)


## Signal off at the lever, then the whistle from the lectern, blown.
func _send_off() -> void:
	var lever: Interactable = level.interactables[&"signal_lever"]
	var whistle: Item = level.items[&"whistle"]
	await _let_go()
	OS.delay_msec(1100)
	await d.go_to(lever.global_position + Vector3(0, 0, -0.75), {run = true, tolerance = 0.2, timeout = 60.0})
	assert_true(await d.grab(lever, func() -> bool: return level.get(&"signal_clear")), "signal off")
	assert_true(await d.grab(whistle, _holding(&"whistle"), {run = true}), "the goose takes the whistle")
	await d.tap(&"honk")
	assert_true(await d.wait_until(func() -> bool: return level.get(&"departing"), 2.0), "the train pulls away")
	await _let_go()


## On a visit after the case was packed it is shut, with the three things inside, and their
## owners get on with their day without them.
func test_case_shut_on_a_later_visit() -> void:
	TaskManager.reset_progress()
	for id: StringName in [&"market", &"hill", &"station"]:
		TaskManager.unlock_level(id)
	for id: StringName in [&"sandwich", &"newspaper", &"ticket"]:
		Events.emit_fact(&"item_in_zone", {item = id, zone = &"open_suitcase"})
	assert_true(TaskManager.is_task_complete(&"station_07_packing"))
	level = (load(LEVEL) as PackedScene).instantiate()
	add_child_autofree(level)
	await wait_physics_frames(10)
	assert_true(level.get(&"case_shut"), "the case is shut")
	var lid := level.world.get_node("Structures/OpenSuitcase/Lid") as Node3D
	assert_almost_eq(lid.rotation.x, 0.0, 0.01, "lid down")
	for id: StringName in [&"sandwich", &"newspaper", &"ticket"]:
		var item: Item = level.items[id]
		assert_false(item.visible, "%s is inside" % id)
		assert_lt(item.global_position.distance_to(level.call(&"mpos", &"OpenSuitcase")), 0.5, "%s in the case" % id)
		var owner := _v(item.owner_npc)
		assert_false(item in owner.owned_items(), "%s is no longer missed by %s" % [id, owner.npc_id])
	await wait_seconds(30.0)
	for id: StringName in [&"passenger", &"ticket_clerk"]:
		assert_false(_v(id).state_name() in [&"searching", &"retrieving"], "%s gets on with the day" % id)

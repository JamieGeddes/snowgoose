extends GutTest
## Loads the real Sledging Hill level headless and plays it with the real goose, driven only by
## input actions (GooseDriver), completing all seven tasks, the final task and the level.
## Villagers run their real routines and reactions throughout, so the order below is one a
## player could follow. Like a player, the steps that race a villager retry if the villager
## wins (each attempt is logged).
## Set the environment variable PLAYTHROUGH_VERBOSE=1 to print the facts.

const LEVEL := "res://src/levels/03_hill/hill_level.tscn"
const SAVE := "user://test_hill_playthrough_save.json"
const KEEP_INSIDE := 2
const WARMING := 4  # the sculptor's and the fort builder's step down at the bonfire

var level: Node3D
var d: GooseDriver
var _old_save_path: String
var _completed_levels: Array[StringName] = []


func before_all() -> void:
	_old_save_path = TaskManager.save_path
	TaskManager.save_path = SAVE
	TaskManager.reset_progress()
	TaskManager.unlock_level(&"market")
	TaskManager.unlock_level(&"hill")
	Events.level_completed.connect(_on_level_completed)


func after_all() -> void:
	Events.level_completed.disconnect(_on_level_completed)
	TaskManager.reset_progress()
	TaskManager.save_path = _old_save_path
	TaskManager.load_progress()
	Input.action_release(&"run")
	Input.action_release(&"sneak")


func _on_level_completed(id: StringName) -> void:
	_completed_levels.append(id)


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


func test_full_playthrough() -> void:
	level = (load(LEVEL) as PackedScene).instantiate()
	add_child_autofree(level)
	await wait_physics_frames(10)
	d = GooseDriver.new(level.goose)
	d.verbose = OS.get_environment("PLAYTHROUGH_VERBOSE") != ""
	if d.verbose:
		Events.fact.connect(func(n: StringName, data: Dictionary) -> void:
			if not n in [&"honk_heard", &"npc_in_zone", &"goose_in_zone", &"goose_flapped"]:
				print("    fact %s %s" % [n, data]))
	assert_eq(TaskManager.tasks_for_level(&"hill").size(), 8, "seven tasks and the final")
	assert_eq(TaskManager.tasks_for_level(&"hill").filter(func(t: Dictionary) -> bool: return t.done).size(), 0,
		"fresh progress")

	# 4. The bear is on the way up: one shove and its head is off down the hill.
	assert_true(await _attempts("bear", 3, _shove_bear), "4: bear beheaded")
	# 1. Up to the cairn for a honk.
	assert_true(await _attempts("summit honk", 3, _summit_honk), "1: honked from the top")
	# 2. The sledge waits on the start line while the sledger gets her breath back.
	assert_true(await _attempts("sledge", 4, _push_sledge), "2: sledge sent down alone")
	# 3. The fort builder goes down to the fire to thaw out: in for the flag and up to the cairn.
	assert_true(await _attempts("flag", 4, _flag_to_summit), "3: flag planted on the summit")
	# 5 + 6. Shut the keeper in while he rummages, and his bucket is free for the taking.
	assert_true(await _attempts("shed", 4, _shut_keeper_in), "5: keeper shut in")
	assert_true(TaskManager.tracker.is_visible(&"hill_08_final_toboggan"), "final task revealed after five tasks")
	assert_true(await _attempts("bucket", 4, _douse_fire), "6: bonfire doused")
	# 7. Three lost things for the box.
	assert_true(await _attempts("trowel", 4, _lose.bind(&"trowel", &"sculptor", &"SculptCrate")), "trowel in the box")
	assert_true(await _attempts("flask", 4, _lose.bind(&"flask", &"fort_builder", &"FortCrate")), "flask in the box")
	assert_true(await _attempts("hat", 5, _lose_hat), "hat in the box")
	assert_true(await d.wait_until(_done(&"hill_07_lost_property"), 3.0), "7: lost property box filled")

	# Final: shut the keeper in again and haul his toboggan up to the start banner.
	assert_true(await _attempts("toboggan", 5, _toboggan_run), "8: toboggan through the station gate")
	assert_true(await d.wait_until(func() -> bool: return &"hill" in _completed_levels, 2.0), "level completed")
	assert_true(TaskManager.is_level_complete(&"hill"))
	await d.wait_seconds(2.0)
	var leaf := level.world.get_node("Gates/StationGateLeaf") as Node3D
	assert_lt(leaf.rotation.y, deg_to_rad(-100.0), "gate burst open")
	assert_true(level.is_gate_open())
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


func _shove_bear() -> bool:
	var shove: Interactable = level.interactables[&"snow_bear"]
	await d.go_to(shove.global_position + (shove.global_position - _m(&"Sculpture")).normalized() * 0.9,
		{run = true, timeout = 90.0})
	return await d.grab(shove, _done(&"hill_04_bear_head"))


func _summit_honk() -> bool:
	await d.go_to(_m(&"Cairn") + Vector3(1.4, 0, 1.4), {run = true, timeout = 120.0})
	await d.tap(&"honk")
	return await d.wait_until(_done(&"hill_01_summit_honk"), 1.0)


func _push_sledge() -> bool:
	var push: Interactable = level.interactables[&"ride_sledge"]
	await d.go_to(_m(&"RunTop") + Vector3(-1.6, 0, -1.6), {run = true, timeout = 90.0})
	if not await d.wait_until(func() -> bool: return push.enabled and _at_step(&"sledger", [0]).call(), 150.0):
		_report(&"sledger")
		return false
	await d.go_to(push.global_position + Vector3(-0.9, 0, -0.2), {run = true, timeout = 8.0})
	return await d.grab(push, _done(&"hill_02_runaway_sledge"))


func _flag_to_summit() -> bool:
	var flag: Item = level.items[&"fort_flag"]
	# Wait above the fort, out of its builder's sight, for him to set off for the fire.
	await d.go_to(_m(&"Fort") + Vector3(3.5, 0, -7.5), {run = true, timeout = 90.0})
	if not await d.wait_until(_at_step(&"fort_builder", [WARMING], false), 150.0):
		_report(&"fort_builder")
		return false
	await d.wait_seconds(5.0)
	await d.go_to(_m(&"FortGap"), {run = true, timeout = 30.0})
	if not await d.grab(flag, _holding(&"fort_flag"), {run = true}):
		return false
	await d.go_to(_m(&"FortGap"), {run = true, timeout = 10.0})
	await d.go_to(_m(&"FlagPlant") + Vector3(0.6, 0, 0.9), {run = true, tolerance = 0.4, timeout = 90.0})
	if not _holding(&"fort_flag").call():
		return false
	await d.drop()
	return await d.wait_until(_done(&"hill_03_flag_summit"), 5.0)


func _shut_keeper_in() -> bool:
	var door: Interactable = level.interactables[&"shed_door"]
	if level.get(&"_door_shut"):
		await d.wait_until(func() -> bool: return not level.get(&"_door_shut"), 30.0)
	# Wait round the side of the shed, where the hatch does not look.
	await d.go_to(_m(&"Shed") + Vector3(3.2, 0, 1.6), {run = true, timeout = 120.0})
	if not await d.wait_until(_at_step(&"hire_keeper", [KEEP_INSIDE]), 150.0):
		_report(&"hire_keeper")
		return false
	await d.go_to(door.global_position + Vector3(0.5, 0, 0.7), {run = true, timeout = 8.0})
	if not await d.grab(door, func() -> bool: return level.get(&"_door_shut")):
		return false
	return bool(level.get(&"_trapped"))


func _douse_fire() -> bool:
	if not level.get(&"_trapped") and not await _shut_keeper_in():
		return false
	var bucket: Item = level.items[&"bucket_snow"]
	if not await d.grab(bucket, _holding(&"bucket_snow"), {run = true}):
		return false
	await d.go_to(_m(&"Bonfire") + Vector3(-1.0, 0, 0.5), {run = true, tolerance = 0.3, timeout = 30.0})
	if not _holding(&"bucket_snow").call():
		return false
	await d.face(_m(&"Bonfire"))
	await d.drop()
	return await d.wait_until(_done(&"hill_06_bonfire"), 5.0)


func _deliver_to_box(id: StringName) -> bool:
	var box: Transform3D = level.call(&"marker", &"LostBox")
	await d.go_to(box * Vector3(0, 0, 0.85), {run = true, tolerance = 0.3, timeout = 90.0})
	if not _holding(id).call():
		return false
	await d.face(box.origin)
	await d.drop()
	var zone: Zone = level.zones[&"lost_property"]
	return await d.wait_until(func() -> bool: return zone.has_item(id), 5.0)


## Takes `id` from its crate while its owner is away warming up at the fire.
func _lose(id: StringName, owner: StringName, crate: StringName) -> bool:
	var item: Item = level.items[id]
	var at := _m(crate)
	await d.go_to(at + Vector3(2.5, 0, -6.5) if owner == &"sculptor" else _m(&"Fort") + Vector3(3.5, 0, -7.5),
		{run = true, timeout = 120.0})
	if not await d.wait_until(_at_step(owner, [WARMING], false), 150.0):
		_report(owner)
		return false
	await d.wait_seconds(4.0)
	if owner == &"fort_builder":
		await d.go_to(_m(&"FortGap"), {run = true, timeout = 30.0})
	if not await d.grab(item, _holding(id), {run = true}):
		return false
	if owner == &"fort_builder":
		await d.go_to(_m(&"FortGap"), {run = true, timeout = 10.0})
	# Down the west side of the hill, away from the path its owner walks back up.
	await d.go_to(Vector3(-9.0, 0, 6.0), {run = true, timeout = 60.0})
	return await _deliver_to_box(id)


## A honk as the sledger rides past tips her off, and her hat with her.
func _lose_hat() -> bool:
	var hat: Item = level.items[&"bobble_hat"]
	var sledger := _villager(&"sledger")
	if hat.is_worn():
		await d.go_to(Vector3(-14.0 + 3.0, 0, 2.0), {run = true, timeout = 120.0})
		var riding := func() -> bool:
			return not (level.call(&"_rider_slide") as Dictionary).is_empty() \
					and d.flat_distance(sledger.global_position, d.goose.global_position) < 5.0
		if not await d.wait_until(riding, 180.0):
			_report(&"sledger")
			return false
		await d.tap(&"honk")
		if not await d.wait_until(func() -> bool: return not hat.is_worn(), 2.0):
			return false
		await d.wait_seconds(0.6)
	if hat.is_worn() or hat.is_held():
		return false
	if not await d.grab(hat, _holding(&"bobble_hat"), {run = true}):
		return false
	return await _deliver_to_box(&"bobble_hat")


func _toboggan_run() -> bool:
	var toboggan: Item = level.items[&"toboggan"]
	if toboggan.is_held():
		return false  # the keeper is carrying it back
	# Parked by the shed it needs the keeper out of the way; left on the hill by an earlier
	# attempt, it is there for the taking.
	if toboggan.is_at_home() and not await _shut_keeper_in():
		return false
	await d.go_to(toboggan.global_position + Vector3(1.3, 0, 0.4), {run = true, timeout = 60.0})
	if not await d.grab(toboggan, _holding(&"toboggan"), {run = true}):
		return false
	await d.go_to(_m(&"TobogganStart") + Vector3(0, 0, -0.9), {run = true, tolerance = 0.5, timeout = 120.0})
	if not _holding(&"toboggan").call():
		print("playthrough: lost the toboggan at %v, goose at %v" % [toboggan.global_position, d.goose.global_position])
		_report(&"hire_keeper")
		return false
	await d.drop()
	await d.go_to(_m(&"TobogganStart") + Vector3(3.0, 0, -1.0), {timeout = 10.0})
	return await d.wait_until(_done(&"hill_08_final_toboggan"), 30.0)

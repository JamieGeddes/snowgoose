extends GutTest
## Loads the real Frozen Pond level headless and plays it with the real goose, driven only by
## input actions (GooseDriver), completing all seven tasks, the final task and the level.
## Villagers run their real routines and reactions throughout, so the order below is one a
## player could follow: distract, sneak, honk and run where a player would. Like a player,
## the steps that race a villager retry if the villager wins (each attempt is logged).
## Set the environment variable PLAYTHROUGH_VERBOSE=1 to print the driver's moves and the facts.

const LEVEL := "res://src/levels/01_pond/pond_level.tscn"
const SAVE := "user://test_playthrough_save.json"

var level: Node3D
var d: GooseDriver
var _old_save_path: String
var _completed_levels: Array[StringName] = []


func before_all() -> void:
	_old_save_path = TaskManager.save_path
	TaskManager.save_path = SAVE
	TaskManager.reset_progress()
	Events.level_completed.connect(_on_level_completed)


func after_all() -> void:
	Events.level_completed.disconnect(_on_level_completed)
	TaskManager.reset_progress()
	TaskManager.save_path = _old_save_path
	TaskManager.load_progress()
	Input.action_release(&"run")


func _on_level_completed(id: StringName) -> void:
	_completed_levels.append(id)


func _done(task: StringName) -> Callable:
	return func() -> bool: return TaskManager.is_task_complete(task)


func _m(n: StringName) -> Vector3:
	return level.call(&"mpos", n)


func _item(id: StringName) -> Item:
	return level.items[id]


func _villager(id: StringName) -> Villager:
	return level.villagers[id]


## The keeper is in their routine and off to the bench or the woodpile (out of sight of the hook).
func _keeper_at(steps: Array) -> Callable:
	return func() -> bool: return _keeper_away(steps)


func _keeper_away(steps: Array) -> bool:
	var keeper := _villager(&"hut_keeper")
	return keeper.state_name() == &"routine" and keeper.runner.index in steps \
		and not keeper in (level.zones[&"hut"] as Zone).npcs_inside() \
		and keeper.global_position.distance_to(_m(&"HutDoor")) > 6.0


func _fisher_seated() -> bool:
	var fisher := _villager(&"fisher")
	return fisher.state_name() == &"routine" and String(fisher.anim.current_animation).ends_with("sit") \
		and fisher.global_position.distance_to(level.call(&"spot", "FisherSit").global_position) < 0.3


func _holding(id: StringName) -> Callable:
	return func() -> bool: return d.goose.held_item != null and (d.goose.held_item as Item).item_id == id


func test_full_playthrough() -> void:
	level = (load(LEVEL) as PackedScene).instantiate()
	add_child_autofree(level)
	await wait_physics_frames(10)
	d = GooseDriver.new(level.goose)
	d.verbose = OS.get_environment("PLAYTHROUGH_VERBOSE") != ""
	if d.verbose:
		Events.fact.connect(func(n: StringName, data: Dictionary) -> void:
			if n in [&"item_picked_up", &"item_dropped", &"interacted", &"npc_state", &"item_in_zone"]:
				print("    fact %s %s" % [n, data]))
	assert_eq(TaskManager.tasks_for_level(&"pond").filter(func(t: Dictionary) -> bool: return t.done).size(), 0,
		"fresh progress")

	# 1. Get onto the ice: just walk out from the nest.
	await d.go_to(_m(&"PondEdgeSouth") + Vector3(0, 0, -1.5), {tolerance = 0.5})
	assert_true(await d.wait_until(_done(&"pond_01_on_ice"), 3.0), "1: on the ice")

	# 6 + 3. Retune the radio behind the fisher; he gets up to put it back, which is the
	# window to drop his flask down the hole.
	assert_true(await _attempts("radio and flask", 3, _radio_then_flask), "3 + 6: radio retuned, flask down the hole")
	assert_true(TaskManager.is_task_complete(&"pond_06_radio_station"), "6: radio retuned")
	assert_true(TaskManager.is_task_complete(&"pond_03_flask_in_hole"), "3: flask down the hole")

	# 2. Take a fish back to the nest: sneak up behind him to the bucket, creep off, outrun him.
	assert_true(await _attempts("fish", 3, _fish_to_nest), "2: fish in the nest")

	# 5. Flip the hut sign to CLOSED.
	var sign: Interactable = level.interactables[&"hut_sign"]
	await d.go_to(sign.global_position + Vector3(-1.5, 0, 0), {run = true, timeout = 40.0})
	assert_true(await d.grab(sign, _done(&"pond_05_sign_closed")), "5: sign flipped to closed")

	# 4. Make the skater fall: wait on her lap for her to come past at speed and honk.
	assert_true(await _make_skater_fall(), "skater comes past and is honked at")
	assert_true(await d.wait_until(_done(&"pond_04_skater_falls"), 1.0), "4: skater fell")
	assert_true(TaskManager.tracker.is_visible(&"pond_08_final_gate"), "final task revealed after five tasks")

	# 7. Finish the snowman. Her earmuffs flew off, but she is back up and wearing them before
	# a goose on the open ice could get away: they come last, once the snowman is otherwise done.
	var muffs := _item(&"earmuffs")
	assert_true(await d.wait_until(func() -> bool: return muffs.is_worn(), 20.0), "skater puts her earmuffs back on")
	assert_true(await _attempts("cap", 4, _cap_to_snowman), "fisher's cap on the snowman")
	assert_true(await _attempts("carrot", 2, _carrot_to_snowman), "carrot on the snowman")
	assert_true(await _attempts("earmuffs", 4, _earmuffs_to_snowman), "earmuffs on the snowman")
	assert_true(await d.wait_until(_done(&"pond_07_snowman"), 3.0), "7: snowman finished")

	# Final: wait for the keeper to head off to the bench for mugs, nip in for the keys and
	# run to the gate.
	assert_true(await _attempts("keys", 3, _keys_to_gate), "8: gate unlocked with the keys")
	assert_true(TaskManager.is_task_complete(&"pond_08_final_gate"), "8: final task complete")
	assert_true(await d.wait_until(func() -> bool: return &"pond" in _completed_levels, 2.0), "level completed")
	assert_true(TaskManager.is_level_complete(&"pond"))
	await d.wait_seconds(3.0)
	var leaf := level.world.get_node("Structures/GateLeaf") as Node3D
	assert_gt(leaf.rotation.y, deg_to_rad(80.0), "gate swung open")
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
		await d.wait_seconds(2.0)
	return false


func _radio_then_flask() -> bool:
	var radio: Interactable = level.interactables[&"radio"]
	var fisher := _villager(&"fisher")
	await d.wait_until(_fisher_seated, 90.0)
	if not await d.grab(radio, func() -> bool: return fisher.state_name() == &"responding"):
		return false
	# Duck away south-east while he walks over, then loop round behind him to the flask.
	var hole := _m(&"FishingHole")
	await d.go_to(hole + Vector3(5.6, 0, 0.2), {run = true, timeout = 5.0})
	await d.wait_until(func() -> bool:
		return fisher.global_position.distance_to(radio.global_position) < 1.6, 8.0)
	await d.go_to(hole + Vector3(1.6, 0, -1.4), {run = true, timeout = 5.0})
	var flask := _item(&"flask")
	if not await d.grab(flask, _holding(&"flask"), {run = true}):
		return false
	await d.go_to(_m(&"FishingHole"), {run = true, tolerance = 0.12, timeout = 6.0})
	await d.drop()
	return await d.wait_until(_done(&"pond_03_flask_in_hole"), 4.0)


func _fish_to_nest() -> bool:
	await d.wait_until(_fisher_seated, 90.0)
	var fish := _item(&"fish")
	await d.go_to(fish.global_position + Vector3(1.8, 0, 1.4), {run = true})
	if not await d.grab(fish, _holding(&"fish"), {sneak = true}):
		return false
	await d.go_to(d.goose.global_position + Vector3(2.5, 0, 1.0), {sneak = true, timeout = 6.0})
	await d.go_to(_m(&"Nest"), {run = true, tolerance = 0.3, timeout = 30.0})
	await d.drop()
	return await d.wait_until(_done(&"pond_02_fish_to_nest"), 4.0)


## Stands just off her lap on the west side and honks as she sweeps past at speed.
func _make_skater_fall() -> bool:
	var skater := _villager(&"skater")
	await d.go_to(_m(&"SkaterLap4") + Vector3(0, 0, -1.2), {run = true, timeout = 60.0})
	var close := func() -> bool:
		var v := Vector2(skater.velocity.x, skater.velocity.z).length()
		return skater.state_name() == &"routine" and v >= skater.fall_speed \
			and skater.global_position.distance_to(d.goose.global_position) < 2.6
	if not await d.wait_until(close, 90.0):
		return false
	await d.tap(&"honk")
	return await d.wait_until(func() -> bool: return skater.state_name() == &"fallen", 1.0)


## Snatched from his left side (towards the snowman) while he sits, sneaking so he does not
## sense us. He jumps; we run straight on and never back past him.
func _cap_to_snowman() -> bool:
	var fisher := _villager(&"fisher")
	var cap := _item(&"flat_cap")
	await d.wait_until(func() -> bool: return cap.is_worn(), 60.0)
	await d.wait_until(_fisher_seated, 120.0)
	var left := -fisher.global_basis.x
	await d.go_to(fisher.global_position + left * 4.0, {run = true, timeout = 40.0})
	await d.go_to(fisher.global_position + left * 1.2, {sneak = true, timeout = 10.0})
	if not await d.grab(cap, _holding(&"flat_cap"), {sneak = true, stand = 0.3, attempts = 2}):
		return false
	assert_eq(fisher.state_name(), &"startled", "fisher jumps when his cap is snatched")
	# Lead him off south, keep running west well beyond his (short) sight of where he last saw
	# us, and wait there for him to give up and trudge back to his stool.
	await d.go_to(Vector3(4.0, 0, 12.5), {run = true, timeout = 12.0})
	await d.go_to(Vector3(-8.5, 0, 16.5), {run = true, timeout = 12.0})
	await d.wait_until(func() -> bool: return fisher.state_name() == &"routine", 30.0)
	return await _deliver_to_snowman(&"flat_cap")


## A carrot from the veg crate by the hut door (stock, nobody chases a goose for one).
func _carrot_to_snowman() -> bool:
	var carrot := _item(&"carrot")
	await d.go_to(carrot.global_position + Vector3(0, 0, 1.2), {run = true, timeout = 60.0})
	if not await d.grab(carrot, _holding(&"carrot"), {run = true}):
		return false
	return await _deliver_to_snowman(&"carrot")


## Make her fall again near the west bank, grab the earmuffs as they land and run for the
## snow, where she can only totter after us in her skates.
func _earmuffs_to_snowman() -> bool:
	var muffs := _item(&"earmuffs")
	await d.wait_until(func() -> bool: return muffs.is_worn(), 30.0)
	if not await _make_skater_fall():
		return false
	await d.wait_until(func() -> bool: return not muffs.is_worn(), 1.0)
	await d.wait_frames(20)
	await d.go_to(muffs.global_position, {run = true, tolerance = 0.5, timeout = 2.0})
	if not await d.grab(muffs, _holding(&"earmuffs"), {attempts = 2, run = true}):
		return false
	return await _deliver_to_snowman(&"earmuffs")


func _keys_to_gate() -> bool:
	var keys := _item(&"keys")
	await d.wait_until(func() -> bool: return keys.is_at_home() and keys.freeze, 60.0)
	await d.go_to(_m(&"HutDoor") + Vector3(0.3, 0, 1.2), {run = true, timeout = 60.0})
	if not await d.wait_until(_keeper_at([3]), 240.0):
		var k := _villager(&"hut_keeper")
		print("playthrough: keeper never left for the bench: %s step %d at %v" % [k.state_name(), k.runner.index, k.global_position])
		return false
	if not await d.grab(keys, _holding(&"keys"), {stand = 0.35, run = true}):
		return false
	var gate: Interactable = level.interactables[&"market_gate"]
	await d.go_to(_m(&"GateSpot") + Vector3(1.4, 0, 0.1), {run = true, timeout = 60.0, tolerance = 0.3})
	if not _holding(&"keys").call():
		return false
	return await d.grab(gate, _done(&"pond_08_final_gate"), {stand = 0.3})


func _deliver_to_snowman(id: StringName) -> bool:
	if not _holding(id).call():
		return false
	var spot := _m(&"SnowmanSpot")
	var to_pond := (Vector3(0, 0, -2) - spot).normalized()
	# Well inside the 1.3 m zone: stopping at the edge of a looser tolerance drops the item outside it.
	await d.go_to(spot + to_pond * 0.9, {run = true, tolerance = 0.2, timeout = 60.0})
	if not _holding(id).call():
		return false
	await d.drop()
	var zone: Zone = level.zones[&"snowman"]
	return await d.wait_until(func() -> bool: return zone.has_item(id) and _item(id).freeze, 4.0)

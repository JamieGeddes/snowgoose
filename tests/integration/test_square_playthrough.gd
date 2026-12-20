extends GutTest
## Loads the real Town Square Fête headless and plays it with the real goose, driven only by
## input actions (GooseDriver), completing all seven tasks, the final task and the level, with
## the negative cases a player could stumble into on the way: a honk while the tuba player is
## not playing, the crank while the keeper is at it, the teddy while the tuba is in her arms,
## the scissors at the ribbon before the final is listed and the statue with only two of its
## three things. Villagers run their real routines and reactions throughout; like a player, the
## steps that race a villager retry if the villager wins (each attempt is logged). Finally the
## level is loaded again, already complete, to check the finished square shows at once.
## Set the environment variable PLAYTHROUGH_VERBOSE=1 to print the facts.

const LEVEL := "res://src/levels/05_square/square_level.tscn"
const SAVE := "user://test_square_playthrough_save.json"
const Square := preload("res://src/levels/05_square/square_level.gd")

var level: Node3D
var d: GooseDriver
var _old_save_path: String
var _completed_levels: Array[StringName] = []
var _facts: Array[StringName] = []


func before_all() -> void:
	_old_save_path = TaskManager.save_path
	TaskManager.save_path = SAVE
	TaskManager.reset_progress()
	TaskManager.unlock_level(&"square")
	Events.level_completed.connect(_on_level_completed)
	Events.fact.connect(_on_fact)


func after_all() -> void:
	Events.level_completed.disconnect(_on_level_completed)
	Events.fact.disconnect(_on_fact)
	TaskManager.reset_progress()
	TaskManager.save_path = _old_save_path
	TaskManager.load_progress()
	Input.action_release(&"run")
	Input.action_release(&"sneak")


func _on_level_completed(id: StringName) -> void:
	_completed_levels.append(id)


func _on_fact(n: StringName, _data: Dictionary) -> void:
	_facts.append(n)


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
	print("playthrough: %s is %s at step %d (travelling %s) at %v anim %s vel %v, goose at %v" % [id, v.state_name(),
		v.runner.index, v.runner.needs_travel(), v.global_position, v.get(&"_current_anim"), v.velocity,
		d.goose.global_position])


func _load() -> void:
	level = (load(LEVEL) as PackedScene).instantiate()
	add_child_autofree(level)
	await wait_physics_frames(10)
	d = GooseDriver.new(level.goose)
	d.verbose = OS.get_environment("PLAYTHROUGH_VERBOSE") != ""


func test_full_playthrough() -> void:
	await _load()
	if d.verbose:
		Events.fact.connect(func(n: StringName, data: Dictionary) -> void:
			if not n in [&"honk_heard", &"npc_in_zone", &"goose_in_zone", &"goose_flapped", &"tuba_note"]:
				var who := StringName(str(data.get("by", data.get("npc", ""))))
				var v := level.villagers.get(who) as Villager
				var at := " (%s %s at %v, goose at %v)" % [who, v.state_name(), v.global_position.snapped(Vector3.ONE * 0.01),
					d.goose.global_position.snapped(Vector3.ONE * 0.01)] if v != null else ""
				print("    fact %s %s%s" % [n, data, at]))
	assert_eq(TaskManager.tasks_for_level(&"square").size(), 8, "seven tasks and the final")
	assert_eq(TaskManager.tasks_for_level(&"square").filter(func(t: Dictionary) -> bool: return t.done).size(), 0,
		"fresh progress")

	# Before the final is listed the ribbon holds: the scissors dragged to it do nothing.
	assert_true(await _attempts("early scissors", 4, _scissors_too_early), "scissors at the ribbon before the final")
	assert_false(level.get(&"_ribbon_cut"), "ribbon still whole")
	# 1. The crank is the keeper's while she stands at it, anyone's while she is round the back.
	assert_true(await _attempts("busy crank", 3, _crank_while_keeper_at_it), "crank refused at the keeper's elbow")
	assert_true(await _attempts("tombola", 4, _spin_tombola), "1: tombola spun")
	# 4. A honk at her music stand only makes her jump; a honk while she plays is a wrong note.
	assert_true(await _attempts("honk off duty", 3, _honk_not_playing), "a startle, not a wrong note")
	assert_true(await _attempts("wrong note", 4, _wrong_note), "4: wrong note")
	# 6. The teddy off the prize shelf, into the tuba once it is standing on its stand.
	assert_true(await _attempts("teddy", 5, _stuff_tuba), "6: teddy in the tuba")
	# 2. The rosette while the judge weighs up the marrow.
	assert_true(await _attempts("rosette", 5, _rosette_to_burnt_cake), "2: rosette on the burnt cake")
	assert_true(TaskManager.tracker.is_visible(&"square_08_final_ribbon") == false, "final still hidden after four")
	# 5. Lights on; the mayor comes to put them off, leaving the dais to us for the speech.
	assert_true(await _attempts("lights", 3, _tree_lights), "5: tree lights on")
	assert_true(TaskManager.tracker.is_visible(&"square_08_final_ribbon"), "final task revealed after five tasks")
	# 3. The speech into the punch while he is away.
	assert_true(await _attempts("speech", 5, _speech_in_punch), "3: speech in the punch")
	# 7. The boa and the marrow first, then the hat off the mayor's head as he sits by the statue.
	assert_true(await _attempts("boa", 5, _to_statue.bind(&"feather_boa")), "boa on the statue")
	assert_true(await _attempts("marrow", 5, _to_statue.bind(&"marrow")), "marrow on the statue")
	assert_false(TaskManager.is_task_complete(&"square_07_statue"), "two of three is not dressed")
	assert_true(await _attempts("hat", 6, _hat_to_statue), "7: the statue dressed")

	# Final: the scissors to the ribbon while the mayor is away from the dais.
	assert_true(await _attempts("ribbon", 5, _cut_ribbon), "8: ribbon cut")
	assert_true(await d.wait_until(func() -> bool: return &"square" in _completed_levels, 2.0), "level completed")
	assert_true(TaskManager.is_level_complete(&"square"))
	await d.wait_seconds(2.0)
	_assert_finished_square("after the show")
	assert_gt(float(level.get(&"_fireworks_left")), 0.0, "fireworks going up")
	assert_true(&"firework" in _facts, "a firework burst")
	assert_gt(float(level.get(&"_cheer_left")), 0.0, "villagers cheering")
	await d.wait_seconds(14.0)
	for id: StringName in level.villagers:
		var v := _villager(id)
		var spot := level.call(&"spot", Square.FINALE_SPOTS[id]) as Node3D
		assert_lt(d.flat_distance(v.global_position, spot.global_position), 2.0, "%s gathered by the dais" % id)
	d.release_all()

	# Loaded again, already complete: the finished square at once, without the show.
	level.queue_free()
	await wait_physics_frames(5)
	await _load()
	await d.wait_seconds(1.0)
	_assert_finished_square("on reload")
	assert_eq(float(level.get(&"_fireworks_left")), 0.0, "no fireworks on reload")
	assert_eq(float(level.get(&"_cheer_left")), 0.0, "nobody cheering on reload")


func _assert_finished_square(when: String) -> void:
	assert_true(level.get(&"_ribbon_cut"), "ribbon cut " + when)
	assert_false((level.get(&"_ribbon") as Node3D).visible, "whole ribbon gone " + when)
	for h: Node3D in level.get(&"_ribbon_halves"):
		assert_true(h.visible, "cut half showing " + when)
	assert_true(level.get(&"_tree_lit"), "tree lit " + when)
	assert_false((level.interactables[&"tree_switch"] as Interactable).enabled, "switch left on " + when)
	for lamp: OmniLight3D in level.world.call(&"lamp_lights"):
		assert_true(lamp.visible, "lamp %s lit %s" % [lamp.name, when])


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


## The mayor is away from the dais and facing elsewhere: at the tree, the switch or on his bench.
func _mayor_away() -> Callable:
	return _at_step(&"mayor", [Square.Mayor.TREE, Square.Mayor.SWITCH, Square.Mayor.BENCH])


# --- the scissors and the ribbon ----------------------------------------------------------------

## Grabs the scissors off their stand while the mayor is away and drags them to the ribbon.
## Returns true once they are in the ribbon zone in the goose's beak.
func _drag_scissors_to_ribbon() -> bool:
	var scissors: Item = level.items[&"scissors"]
	var ribbon: Zone = level.zones[&"ribbon"]
	await d.go_to(_m(&"Ribbon") + Vector3(4.5, 0, -2.0), {run = true, timeout = 90.0})
	if not await d.wait_until(_mayor_away(), 200.0):
		_report(&"mayor")
		return false
	if not await d.grab(scissors, _holding(&"scissors"), {run = true}):
		return false
	# Down the ramp and under the ribbon, the scissors trailing after.
	await d.go_to(_m(&"Ribbon") + Vector3(0.4, 0, -0.9), {tolerance = 0.3, timeout = 25.0,
		until = func() -> bool: return ribbon.overlaps_body(scissors) or level.get(&"_ribbon_cut")})
	return _holding(&"scissors").call() and (ribbon.overlaps_body(scissors) or level.get(&"_ribbon_cut"))


func _scissors_too_early() -> bool:
	if not await _drag_scissors_to_ribbon():
		return false
	await d.wait_seconds(0.5)
	var whole := not bool(level.get(&"_ribbon_cut"))
	assert_false(&"ribbon_cut" in _facts, "no ribbon_cut fact before the final is listed")
	# Left lying there for the mayor to find (or for the goose to pick up again later).
	await d.drop()
	await d.go_to(_m(&"Ribbon") + Vector3(4.5, 0, -2.5), {run = true, timeout = 20.0})
	return whole


func _cut_ribbon() -> bool:
	if not await _drag_scissors_to_ribbon():
		return false
	return await d.wait_until(_done(&"square_08_final_ribbon"), 2.0)


# --- the tombola ----------------------------------------------------------------------------------

func _crank_while_keeper_at_it() -> bool:
	var crank: Interactable = level.interactables[&"tombola_crank"]
	await d.go_to(_m(&"TombolaCrank") + Vector3(-2.5, 0, 1.5), {run = true, timeout = 90.0})
	if not await d.wait_until(_at_step(&"tombola_keeper", [Square.Keep.DRUM, Square.Keep.DRUM_2]), 120.0):
		_report(&"tombola_keeper")
		return false
	await d.wait_seconds(0.5)
	assert_false(crank.enabled, "the crank is hers while she turns it")
	await d.go_to(crank.global_position + Vector3(-0.6, 0, 0.0), {tolerance = 0.15, timeout = 10.0})
	await d.face(crank.global_position)
	await d.tap(&"grab")
	await d.wait_seconds(0.8)
	assert_false(TaskManager.is_task_complete(&"square_01_tombola"), "no spin while she holds the handle")
	await d.go_to(_m(&"TombolaCrank") + Vector3(-3.5, 0, 2.0), {run = true, timeout = 15.0})
	return true


func _spin_tombola() -> bool:
	var crank: Interactable = level.interactables[&"tombola_crank"]
	await d.go_to(_m(&"TombolaCrank") + Vector3(-3.0, 0, 2.0), {run = true, timeout = 90.0})
	if not await d.wait_until(func() -> bool: return crank.enabled and _at_step(&"tombola_keeper", [Square.Keep.SHELF,
			Square.Keep.CALL, Square.Keep.CALL_2]).call(), 150.0):
		_report(&"tombola_keeper")
		return false
	return await d.grab(crank, _done(&"square_01_tombola"), {run = true, stand = 0.6})


# --- the tuba ----------------------------------------------------------------------------------

func _honk_not_playing() -> bool:
	var tuba := _villager(&"tuba_player")
	await d.go_to(_m(&"BandstandSteps") + Vector3(2.0, 0, 1.5), {run = true, timeout = 90.0})
	if not await d.wait_until(_at_step(&"tuba_player", [Square.Band.MUSIC]), 150.0):
		_report(&"tuba_player")
		return false
	await d.go_to(_m(&"BandstandSteps") + Vector3(0, 0, -1.7), {timeout = 10.0})
	if level.get(&"_playing") or d.goose.global_position.distance_to(tuba.global_position) > Square.WRONG_NOTE_RADIUS:
		return false
	await d.tap(&"honk")
	var jumped := await d.wait_until(func() -> bool: return tuba.state_name() == &"startled", 1.0)
	await d.wait_seconds(0.5)
	assert_false(TaskManager.is_task_complete(&"square_04_wrong_note"), "no wrong note off duty")
	await d.go_to(_m(&"BandstandSteps") + Vector3(3.0, 0, 3.0), {run = true, timeout = 15.0})
	return jumped


## Walking up in front of her she stops to stare; round the back of the bandstand, outside the
## railings, a sneaking goose is close enough for a honk to make her fluff a note.
func _wrong_note() -> bool:
	var behind := _m(&"Bandstand") + Vector3(0.4, 0, -3.45)
	await d.go_to(behind + Vector3(0, 0, -3.0), {run = true, timeout = 90.0})
	if not await d.wait_until(func() -> bool: return level.get(&"_playing"), 150.0):
		_report(&"tuba_player")
		return false
	await d.go_to(behind, {sneak = true, tolerance = 0.25, timeout = 15.0})
	await d.tap(&"honk")
	var ok := await d.wait_until(_done(&"square_04_wrong_note"), 1.0)
	await d.go_to(behind + Vector3(0, 0, -3.0), {run = true, timeout = 15.0})
	return ok


## Up the east side and back along the north wall: behind the keeper calling out front and
## the judge at her tables.
func _escape_north() -> void:
	await d.go_to(Vector3(21.0, 0, -12.0), {run = true, timeout = 30.0})
	await d.go_to(Vector3(3.0, 0, -12.5), {run = true, timeout = 30.0})


## Off the shelf at the back of the tombola stall, while the keeper is out front calling.
func _fetch_from_stall(id: StringName) -> bool:
	var item: Item = level.items[id]
	if _holding(id).call():
		return true
	if item.is_at_home():
		# Behind the stall's north-east corner, out of sight of the front.
		await d.go_to(_m(&"TombolaStall") + Vector3(0.7, 0, -4.0), {run = true, timeout = 90.0})
		# Calling for custom out front she faces the bandstand, her back to the shelves.
		var calling := _at_step(&"tombola_keeper", [Square.Keep.CALL, Square.Keep.CALL_2])
		if not await d.wait_until(func() -> bool: return calling.call() and _villager(&"tombola_keeper").runner.step_time < 1.5,
				150.0):
			_report(&"tombola_keeper")
			return false
		# In by the open north side, along the back wall, clear of her elbow.
		await d.go_to(_m(&"TombolaStall") + Vector3(0.4, 0, -2.0), {timeout = 20.0})
	if not await d.grab(item, _holding(id)):
		return false
	await d.go_to(_m(&"TombolaStall") + Vector3(0.5, 0, -4.0), {run = true, timeout = 10.0})
	return _holding(id).call()


func _stuff_tuba() -> bool:
	if not await _fetch_from_stall(&"teddy_bear"):
		return false
	var teddy: Item = level.items[&"teddy_bear"]
	var stand := _m(&"TubaStand")
	# Away north behind the stall and round by the north wall, out of the keeper's sight, before
	# waiting about with her teddy.
	if d.flat_distance(d.goose.global_position, _m(&"TombolaStall")) < 8.0:
		await _escape_north()
	await d.go_to(_m(&"BandstandSteps") + Vector3(3.5, 0, 1.5), {run = true, timeout = 30.0})
	var by_stand := stand + Vector3(0.45, 0, 0.55)
	# While she plays the tuba is in her arms: a teddy left by the stand just sits there.
	if not level.get(&"_tuba_in_arms") and not await d.wait_until(func() -> bool: return level.get(&"_playing"), 150.0):
		return false
	await d.go_to(by_stand, {run = true, tolerance = 0.25, timeout = 40.0})
	if not level.get(&"_tuba_in_arms") or not _holding(&"teddy_bear").call():
		return false
	await d.face(stand)
	await d.drop()
	await d.wait_seconds(1.0)
	assert_false(TaskManager.is_task_complete(&"square_06_teddy_tuba"), "no stuffing while she plays")
	if not await d.grab(teddy, _holding(&"teddy_bear")):
		return false
	# Off the bandstand to wait for her break at the punch table.
	await d.go_to(_m(&"BandstandSteps") + Vector3(3.5, 0, 1.5), {run = true, timeout = 20.0})
	if not await d.wait_until(_at_step(&"tuba_player", [Square.Band.PUNCH]), 180.0):
		_report(&"tuba_player")
		return false
	await d.go_to(by_stand, {run = true, tolerance = 0.25, timeout = 40.0})
	if not _holding(&"teddy_bear").call():
		return false
	await d.face(stand)
	await d.drop()
	var ok := await d.wait_until(_done(&"square_06_teddy_tuba"), 3.0)
	await d.go_to(_m(&"BandstandSteps") + Vector3(3.5, 0, 1.5), {run = true, timeout = 20.0})
	return ok


# --- the cakes and the statue ----------------------------------------------------------------------

func _rosette_to_burnt_cake() -> bool:
	var rosette: Item = level.items[&"rosette"]
	# Wait south-west of the tables, outside the judge's view from the produce table.
	await d.go_to(_m(&"CakeTable") + Vector3(-2.5, 0, 2.5), {run = true, timeout = 90.0})
	var weighing := _at_step(&"cake_judge", [Square.Judge.PRODUCE])
	if not await d.wait_until(func() -> bool: return weighing.call() and _villager(&"cake_judge").runner.step_time < 1.0,
			150.0):
		_report(&"cake_judge")
		return false
	if not await d.grab(rosette, _holding(&"rosette"), {sneak = true}):
		return false
	var burnt := _m(&"CakeBurnt")
	await d.go_to(Vector3(burnt.x, 0, burnt.z + 0.85), {sneak = true, tolerance = 0.2, timeout = 15.0})
	if not _holding(&"rosette").call():
		return false
	await d.face(Vector3(burnt.x, 0, burnt.z))
	await d.drop()
	var ok := await d.wait_until(_done(&"square_02_rosette"), 3.0)
	await d.go_to(_m(&"CakeTable") + Vector3(-1.0, 0, 3.5), {run = true, timeout = 15.0})
	return ok


## Leaves `id` at the foot of the statue's plinth, on the side facing the square.
func _drop_at_statue(id: StringName) -> bool:
	var statue: Transform3D = level.call(&"marker", &"Statue")
	await d.go_to(statue * Vector3(0, 0, 1.6), {run = true, tolerance = 0.3, timeout = 90.0})
	if not _holding(id).call():
		return false
	await d.face(statue.origin)
	await d.drop()
	var zone: Zone = level.zones[&"statue"]
	return await d.wait_until(func() -> bool: return zone.has_item(id) and (level.items[id] as Item).has_meta(&"on_statue"),
		3.0)


func _to_statue(id: StringName) -> bool:
	if id == &"feather_boa":
		if not await _fetch_from_stall(id):
			return false
	else:
		var marrow: Item = level.items[&"marrow"]
		if not _holding(id).call():
			await d.go_to(_m(&"ProduceTable") + Vector3(1.5, 0, 2.5), {run = true, timeout = 90.0})
			# Tasting at the far end of the cake table she has her side to the produce.
			if not await d.wait_until(_at_step(&"cake_judge", [Square.Judge.GRAND, Square.Judge.PLAIN]), 150.0):
				_report(&"cake_judge")
				return false
			if not await d.grab(marrow, _holding(id), {run = true}):
				return false
			# Out east behind her back and along the north wall, never in front of her.
			await d.go_to(_m(&"ProduceTable") + Vector3(3.5, 0, 2.0), {run = true, timeout = 10.0})
			await _escape_north()
	return await _drop_at_statue(id)


## The mayor sits on the bench by the statue with his punch: up behind him, the hat, and the
## few steps to the plinth before he catches up.
func _hat_to_statue() -> bool:
	var hat: Item = level.items[&"top_hat"]
	var mayor := _villager(&"mayor")
	var bench := level.call(&"spot", "MayorBench") as Node3D
	var behind := bench.global_transform * Vector3(0, 0, 1.6)  # the bench's back, away from the statue
	if hat.is_worn():
		await d.go_to(behind + (behind - bench.global_position).normalized() * 3.0, {run = true, timeout = 120.0})
		if not await d.wait_until(_at_step(&"mayor", [Square.Mayor.BENCH]), 200.0):
			_report(&"mayor")
			return false
		await d.wait_seconds(1.0)
		await d.go_to(behind, {sneak = true, tolerance = 0.2, timeout = 20.0})
		if not await d.grab(hat, _holding(&"top_hat"), {sneak = true, stand = 0.5}):
			return false
	elif not _holding(&"top_hat").call():
		if hat.is_held() or hat.freeze:
			return false
		if not await d.grab(hat, _holding(&"top_hat"), {run = true}):
			return false
	assert_ne(mayor.state_name(), &"routine", "a hat off the head makes the mayor jump")
	return await _drop_at_statue(&"top_hat") and await d.wait_until(_done(&"square_07_statue"), 2.0)


# --- lights and the speech -------------------------------------------------------------------------

func _tree_lights() -> bool:
	var sw: Interactable = level.interactables[&"tree_switch"]
	if not await d.grab(sw, _done(&"square_05_tree_lights"), {run = true, stand = 0.5}):
		return false
	# The mayor comes to put them off again (or does on his rounds).
	await d.go_to(_m(&"MayorTree") + Vector3(4.0, 0, 3.0), {run = true, timeout = 15.0})
	var off := await d.wait_until(func() -> bool: return not level.get(&"_tree_lit"), 150.0)
	assert_true(off, "the mayor switched the lights back off")
	return true


func _speech_in_punch() -> bool:
	var notes: Item = level.items[&"speech_notes"]
	if not _holding(&"speech_notes").call():
		if not notes.is_at_home():
			await d.wait_until(func() -> bool: return notes.is_at_home(), 30.0)
		await d.go_to(_m(&"Lectern") + Vector3(2.0, 0, -3.0), {run = true, timeout = 90.0})
		if not await d.wait_until(_mayor_away(), 200.0):
			_report(&"mayor")
			return false
		await d.go_to(_m(&"Lectern") + Vector3(0, 0, -0.8), {run = true, tolerance = 0.2, timeout = 20.0})
		if not await d.grab(notes, _holding(&"speech_notes"), {run = true, stand = 0.55}):
			return false
	# To the punch table's south side and let go: in it goes.
	var bowl := _m(&"PunchBowl")
	await d.go_to(Vector3(bowl.x, 0, bowl.z + 0.85), {run = true, tolerance = 0.2, timeout = 40.0})
	if not _holding(&"speech_notes").call():
		return false
	await d.face(Vector3(bowl.x, 0, bowl.z))
	await d.drop()
	return await d.wait_until(_done(&"square_03_speech"), 3.0)

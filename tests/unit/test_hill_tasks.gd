extends GutTest
## The Sledging Hill task defs, run through a TaskTracker with the facts the level emits: each
## task completes on its own fact and not on near misses, the lost property box needs all three
## things, and the final task appears after any five and completes the level.

const DIR := "res://src/tasks/defs/hill"
const FINAL := &"hill_08_final_toboggan"

var tracker: TaskTracker


func before_each() -> void:
	var levels: Array[StringName] = [&"hill", &"station"]
	tracker = TaskTracker.new(levels)  # hill first, so unlocked
	tracker.add_defs(TaskManager.load_defs(DIR))


func _done(id: StringName) -> bool:
	return tracker.is_complete(id)


func _fact(n: StringName, data: Dictionary) -> Array[Dictionary]:
	return tracker.handle_fact(n, data)


func test_eight_defs_one_hidden_final() -> void:
	var tasks := tracker.tasks_for_level(&"hill")
	assert_eq(tasks.size(), 8)
	var finals := 0
	for id in tasks.map(func(t: Dictionary) -> StringName: return t.id):
		var d := tracker.get_def(id)
		assert_eq(d.level_id, &"hill")
		assert_ne(d.text, "")
		if d.is_final:
			finals += 1
			assert_true(d.hidden, "final starts hidden")
			assert_eq(d.id, FINAL)
		else:
			assert_false(d.hidden)
	assert_eq(finals, 1)


func test_each_task_on_its_fact() -> void:
	_fact(&"interacted", {target = &"ride_sledge", by = &"goose"})
	assert_false(_done(&"hill_02_runaway_sledge"), "only the sledge actually setting off counts")
	_fact(&"summit_honk", {})
	assert_true(_done(&"hill_01_summit_honk"))
	_fact(&"sledge_sent", {})
	assert_true(_done(&"hill_02_runaway_sledge"))
	_fact(&"item_in_zone", {item = &"fort_flag", zone = &"fort"})
	_fact(&"item_in_zone", {item = &"flask", zone = &"summit"})
	assert_false(_done(&"hill_03_flag_summit"), "the flag, on the summit")
	_fact(&"item_in_zone", {item = &"fort_flag", zone = &"summit"})
	assert_true(_done(&"hill_03_flag_summit"))
	_fact(&"bear_beheaded", {by = &"goose"})
	assert_true(_done(&"hill_04_bear_head"))
	_fact(&"interacted", {target = &"shed_door", by = &"goose"})
	assert_false(_done(&"hill_05_shut_in"), "shutting an empty shed does not count")
	_fact(&"keeper_shut_in", {})
	assert_true(_done(&"hill_05_shut_in"))
	_fact(&"item_in_zone", {item = &"bucket_snow", zone = &"bonfire"})
	assert_false(_done(&"hill_06_bonfire"), "an empty bucket by a dead fire does not count")
	_fact(&"bonfire_doused", {})
	assert_true(_done(&"hill_06_bonfire"))


func test_lost_property_needs_all_three_and_keeps_them_ticked() -> void:
	_fact(&"item_in_zone", {item = &"bobble_hat", zone = &"lost_property"})
	_fact(&"item_in_zone", {item = &"trowel", zone = &"lost_property"})
	_fact(&"item_in_zone", {item = &"fort_flag", zone = &"lost_property"})
	assert_false(_done(&"hill_07_lost_property"), "the flag is not lost property")
	# Its owner fetching one back does not undo it.
	_fact(&"item_left_zone", {item = &"bobble_hat", zone = &"lost_property"})
	_fact(&"item_in_zone", {item = &"flask", zone = &"lost_property"})
	assert_true(_done(&"hill_07_lost_property"))


func test_final_after_any_five_and_completes_level() -> void:
	_fact(&"summit_honk", {})
	_fact(&"sledge_sent", {})
	_fact(&"bear_beheaded", {by = &"goose"})
	_fact(&"keeper_shut_in", {})
	assert_false(tracker.is_visible(FINAL), "hidden after four")
	var events := _fact(&"bonfire_doused", {})
	assert_true(tracker.is_visible(FINAL), "revealed after five")
	assert_true(events.any(func(e: Dictionary) -> bool: return e.type == &"task_revealed"))
	_fact(&"item_in_zone", {item = &"toboggan", zone = &"run_start"})
	assert_false(_done(FINAL), "it has to go through the gate")
	events = _fact(&"gate_crashed", {})
	assert_true(_done(FINAL))
	assert_true(events.any(func(e: Dictionary) -> bool: return e.type == &"level_completed" and e.id == &"hill"))
	assert_true(tracker.is_level_complete(&"hill"))
	assert_true(tracker.is_level_unlocked(&"station"))

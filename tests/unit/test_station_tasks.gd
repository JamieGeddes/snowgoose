extends GutTest
## The Railway Station task defs, run through a TaskTracker with the facts the level emits: each
## task completes on its own fact and not on near misses, packing the suitcase needs all three
## things, and the final task appears after any five and completes the level.

const DIR := "res://src/tasks/defs/station"
const FINAL := &"station_08_final_departure"

var tracker: TaskTracker


func before_each() -> void:
	var levels: Array[StringName] = [&"station", &"square"]
	tracker = TaskTracker.new(levels)  # station first, so unlocked
	tracker.add_defs(TaskManager.load_defs(DIR))


func _done(id: StringName) -> bool:
	return tracker.is_complete(id)


func _fact(n: StringName, data: Dictionary) -> Array[Dictionary]:
	return tracker.handle_fact(n, data)


func test_eight_defs_one_hidden_final() -> void:
	var tasks := tracker.tasks_for_level(&"station")
	assert_eq(tasks.size(), 8)
	var finals := 0
	for id in tasks.map(func(t: Dictionary) -> StringName: return t.id):
		var d := tracker.get_def(id)
		assert_eq(d.level_id, &"station")
		assert_ne(d.text, "")
		if d.is_final:
			finals += 1
			assert_true(d.hidden, "final starts hidden")
			assert_eq(d.id, FINAL)
		else:
			assert_false(d.hidden)
	assert_eq(finals, 1)


func test_each_task_on_its_fact() -> void:
	_fact(&"goose_in_zone", {zone = &"platform"})
	assert_false(_done(&"station_01_stowaway"), "wrong zone")
	_fact(&"goose_in_zone", {zone = &"van"})
	assert_true(_done(&"station_01_stowaway"))

	_fact(&"signal_changed", {by = &"villager"})
	assert_false(_done(&"station_02_signal"), "a villager pulling it does not count")
	_fact(&"signal_changed", {by = &"goose"})
	assert_true(_done(&"station_02_signal"))

	_fact(&"whistle_blown", {})
	assert_true(_done(&"station_03_whistle"))

	_fact(&"item_in_zone", {item = &"sandwich", zone = &"van"})
	_fact(&"item_in_zone", {item = &"suitcase", zone = &"platform"})
	assert_false(_done(&"station_04_suitcase"), "wrong item, then wrong zone")
	_fact(&"item_in_zone", {item = &"suitcase", zone = &"van"})
	assert_true(_done(&"station_04_suitcase"))

	_fact(&"interacted", {target = &"departures_board", by = &"villager", state = &"cancelled"})
	_fact(&"interacted", {target = &"departures_board", by = &"goose", state = &"delayed"})
	_fact(&"interacted", {target = &"signal_lever", by = &"goose", state = &"cancelled"})
	assert_false(_done(&"station_05_board"), "needs the goose, the board and the cancelled state")
	_fact(&"interacted", {target = &"departures_board", by = &"goose", state = &"cancelled"})
	assert_true(_done(&"station_05_board"))

	_fact(&"master_soaked", {})
	assert_true(_done(&"station_06_shower"))


func test_packing_needs_all_three() -> void:
	_fact(&"item_in_zone", {item = &"sandwich", zone = &"open_suitcase"})
	_fact(&"item_in_zone", {item = &"newspaper", zone = &"open_suitcase"})
	_fact(&"item_in_zone", {item = &"suitcase", zone = &"open_suitcase"})
	_fact(&"item_in_zone", {item = &"ticket", zone = &"van"})
	assert_false(_done(&"station_07_packing"), "a ticket in the van is not a packed ticket")
	_fact(&"item_in_zone", {item = &"ticket", zone = &"open_suitcase"})
	assert_true(_done(&"station_07_packing"))


func test_packing_any_order() -> void:
	_fact(&"item_in_zone", {item = &"ticket", zone = &"open_suitcase"})
	_fact(&"item_in_zone", {item = &"sandwich", zone = &"open_suitcase"})
	assert_false(_done(&"station_07_packing"))
	_fact(&"item_in_zone", {item = &"newspaper", zone = &"open_suitcase"})
	assert_true(_done(&"station_07_packing"))


func test_final_after_any_five_and_completes_level() -> void:
	_fact(&"goose_in_zone", {zone = &"van"})
	_fact(&"signal_changed", {by = &"goose"})
	_fact(&"whistle_blown", {})
	_fact(&"master_soaked", {})
	assert_false(tracker.is_visible(FINAL), "hidden after four")
	var events := _fact(&"item_in_zone", {item = &"suitcase", zone = &"van"})
	assert_true(tracker.is_visible(FINAL), "revealed after five")
	assert_true(events.any(func(e: Dictionary) -> bool: return e.type == &"task_revealed"))
	assert_false(_done(FINAL), "the train has to actually leave")
	events = _fact(&"train_departed", {})
	assert_true(_done(FINAL))
	assert_true(events.any(func(e: Dictionary) -> bool: return e.type == &"level_completed" and e.id == &"station"))
	assert_true(tracker.is_level_complete(&"station"))
	assert_true(tracker.is_level_unlocked(&"square"))

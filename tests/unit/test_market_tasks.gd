extends GutTest
## The Winter Market task defs, run through a TaskTracker with the facts the level emits:
## each task completes on its own fact and not on near misses, the picnic needs all three
## foods at once, and the final task appears after any five and completes the level.

const DIR := "res://src/tasks/defs/market"

var tracker: TaskTracker


func before_each() -> void:
	var levels: Array[StringName] = [&"market"]
	tracker = TaskTracker.new(levels)  # market first, so unlocked
	tracker.add_defs(TaskManager.load_defs(DIR))


func _done(id: StringName) -> bool:
	return tracker.is_complete(id)


func _fact(n: StringName, data: Dictionary) -> Array[Dictionary]:
	return tracker.handle_fact(n, data)


func test_eight_defs_one_hidden_final() -> void:
	var tasks := tracker.tasks_for_level(&"market")
	assert_eq(tasks.size(), 8)
	var finals := 0
	for id in tracker.tasks_for_level(&"market").map(func(t: Dictionary) -> StringName: return t.id):
		var d := tracker.get_def(id)
		assert_eq(d.level_id, &"market")
		if d.is_final:
			finals += 1
			assert_true(d.hidden, "final starts hidden")
	assert_eq(finals, 1)


func test_each_task_on_its_fact() -> void:
	_fact(&"goose_weighed", {})
	assert_true(_done(&"market_01_scales"))
	_fact(&"interacted", {target = &"chalkboard", by = &"greengrocer"})
	assert_false(_done(&"market_02_chalkboard"), "the greengrocer rewriting it does not count")
	_fact(&"interacted", {target = &"chalkboard", by = &"goose"})
	assert_true(_done(&"market_02_chalkboard"))
	_fact(&"pyramid_toppled", {by = &"goose"})
	assert_true(_done(&"market_03_cabbages"))
	_fact(&"item_in_zone", {item = &"chestnut_bag", zone = &"shopper_basket"})
	assert_false(_done(&"market_04_turnip_basket"), "only a turnip counts")
	_fact(&"item_in_zone", {item = &"turnip", zone = &"shopper_basket"})
	assert_true(_done(&"market_04_turnip_basket"))
	_fact(&"item_in_zone", {item = &"wool_ball", zone = &"picnic"})
	assert_false(_done(&"market_05_wool_fountain"))
	_fact(&"item_in_zone", {item = &"wool_ball", zone = &"fountain"})
	assert_true(_done(&"market_05_wool_fountain"))
	_fact(&"item_dropped", {item = &"baking_tray", by = &"goose"})
	assert_false(_done(&"market_06_tray"), "the goose dropping the tray does not count")
	_fact(&"item_dropped", {item = &"baking_tray", by = &"baker"})
	assert_true(_done(&"market_06_tray"))


func test_picnic_needs_all_three_at_once() -> void:
	_fact(&"item_in_zone", {item = &"bun", zone = &"picnic"})
	_fact(&"item_in_zone", {item = &"gingerbread_man", zone = &"picnic"})
	_fact(&"item_left_zone", {item = &"bun", zone = &"picnic"})
	_fact(&"item_in_zone", {item = &"chestnut_bag", zone = &"picnic"})
	assert_false(_done(&"market_07_picnic"), "the bun was taken away again")
	_fact(&"item_in_zone", {item = &"bun", zone = &"picnic"})
	assert_true(_done(&"market_07_picnic"))


func test_final_after_any_five_and_completes_level() -> void:
	_fact(&"goose_weighed", {})
	_fact(&"pyramid_toppled", {by = &"goose"})
	_fact(&"item_in_zone", {item = &"wool_ball", zone = &"fountain"})
	_fact(&"item_dropped", {item = &"baking_tray", by = &"baker"})
	assert_false(tracker.is_visible(&"market_08_final_sledge"), "hidden after four")
	var events := _fact(&"item_in_zone", {item = &"turnip", zone = &"shopper_basket"})
	assert_true(tracker.is_visible(&"market_08_final_sledge"), "revealed after five")
	assert_true(events.any(func(e: Dictionary) -> bool: return e.type == &"task_revealed"))
	_fact(&"item_in_zone", {item = &"sledge", zone = &"fountain"})
	assert_false(_done(&"market_08_final_sledge"))
	events = _fact(&"item_in_zone", {item = &"sledge", zone = &"hill_gate"})
	assert_true(_done(&"market_08_final_sledge"))
	assert_true(events.any(func(e: Dictionary) -> bool: return e.type == &"level_completed" and e.id == &"market"))
	assert_true(tracker.is_level_complete(&"market"))

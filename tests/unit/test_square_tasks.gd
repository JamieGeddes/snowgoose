extends GutTest
## The Town Square Fête task defs, run through a TaskTracker with the facts the level emits: each
## task completes on its own fact and not on near misses, the statue needs all three things, and
## the final task appears after any five and completes the level (square is the last level, so
## nothing unlocks after it).

const DIR := "res://src/tasks/defs/square"
const FINAL := &"square_08_final_ribbon"

var tracker: TaskTracker


func before_each() -> void:
	var levels: Array[StringName] = [&"square"]
	tracker = TaskTracker.new(levels)  # square first, so unlocked
	tracker.add_defs(TaskManager.load_defs(DIR))


func _done(id: StringName) -> bool:
	return tracker.is_complete(id)


func _fact(n: StringName, data: Dictionary) -> Array[Dictionary]:
	return tracker.handle_fact(n, data)


func test_eight_defs_one_hidden_final() -> void:
	var tasks := tracker.tasks_for_level(&"square")
	assert_eq(tasks.size(), 8)
	var finals := 0
	for id in tasks.map(func(t: Dictionary) -> StringName: return t.id):
		var d := tracker.get_def(id)
		assert_eq(d.level_id, &"square")
		assert_ne(d.text, "")
		if d.is_final:
			finals += 1
			assert_true(d.hidden, "final starts hidden")
			assert_eq(d.id, FINAL)
		else:
			assert_false(d.hidden)
	assert_eq(finals, 1)


func test_each_task_on_its_fact() -> void:
	_fact(&"tombola_spun", {})
	assert_true(_done(&"square_01_tombola"))
	_fact(&"item_in_zone", {item = &"rosette", zone = &"punch_bowl"})
	_fact(&"item_in_zone", {item = &"speech_notes", zone = &"burnt_cake"})
	assert_false(_done(&"square_02_rosette"), "the rosette, on the burnt cake")
	_fact(&"item_in_zone", {item = &"rosette", zone = &"burnt_cake"})
	assert_true(_done(&"square_02_rosette"))
	_fact(&"item_in_zone", {item = &"speech_notes", zone = &"punch_bowl"})
	assert_false(_done(&"square_03_speech"), "it has to be consumed, not just resting")
	_fact(&"item_consumed", {item = &"rosette", zone = &"punch_bowl"})
	assert_false(_done(&"square_03_speech"), "the speech, not the rosette")
	_fact(&"item_consumed", {item = &"speech_notes", zone = &"punch_bowl"})
	assert_true(_done(&"square_03_speech"))
	_fact(&"wrong_note", {})
	assert_true(_done(&"square_04_wrong_note"))
	_fact(&"tree_lit", {by = &"mayor"})
	assert_false(_done(&"square_05_tree_lights"), "the goose has to do it")
	_fact(&"tree_lit", {by = &"goose"})
	assert_true(_done(&"square_05_tree_lights"))
	_fact(&"tuba_stuffed", {})
	assert_true(_done(&"square_06_teddy_tuba"))


func test_statue_needs_all_three_and_undoes_on_removal() -> void:
	_fact(&"item_in_zone", {item = &"top_hat", zone = &"statue"})
	_fact(&"item_in_zone", {item = &"feather_boa", zone = &"statue"})
	_fact(&"item_in_zone", {item = &"marrow", zone = &"fountain"})
	assert_false(_done(&"square_07_statue"), "the marrow belongs on the statue")
	_fact(&"item_left_zone", {item = &"top_hat", zone = &"statue"})
	_fact(&"item_in_zone", {item = &"marrow", zone = &"statue"})
	assert_false(_done(&"square_07_statue"), "hat taken back off")
	_fact(&"item_in_zone", {item = &"top_hat", zone = &"statue"})
	assert_true(_done(&"square_07_statue"))


func test_final_after_any_five_and_completes_last_level() -> void:
	_fact(&"tombola_spun", {})
	_fact(&"wrong_note", {})
	_fact(&"tuba_stuffed", {})
	_fact(&"tree_lit", {by = &"goose"})
	assert_false(tracker.is_visible(FINAL), "hidden after four")
	var events := _fact(&"item_consumed", {item = &"speech_notes", zone = &"punch_bowl"})
	assert_true(tracker.is_visible(FINAL), "revealed after five")
	assert_true(events.any(func(e: Dictionary) -> bool: return e.type == &"task_revealed"))
	events = _fact(&"ribbon_cut", {})
	assert_true(_done(FINAL))
	assert_true(events.any(func(e: Dictionary) -> bool: return e.type == &"level_completed" and e.id == &"square"))
	assert_false(events.any(func(e: Dictionary) -> bool: return e.type == &"level_unlocked"), "nothing after the fête")
	assert_true(tracker.is_level_complete(&"square"))

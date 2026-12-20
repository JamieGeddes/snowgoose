extends GutTest

const TM := preload("res://src/tasks/task_manager.gd")

var tracker: TaskTracker


func _def(id: StringName, level: StringName, fact: StringName, match: Dictionary, final := false, count := 1) -> TaskDef:
	var d := TaskDef.new()
	d.id = id
	d.level_id = level
	d.text = str(id)
	d.fact = fact
	d.match = match
	d.count = count
	d.is_final = final
	d.hidden = final
	return d


## Seven normal tasks t1..t7 (fact "f", n = i) and a final (fact "gate") for `level`.
func _add_level(level: StringName) -> void:
	for i in range(1, 8):
		tracker.add_def(_def(StringName("%s_t%d" % [level, i]), level, &"f", {n = i, level = str(level)}))
	tracker.add_def(_def(StringName("%s_final" % level), level, &"gate", {level = str(level)}, true))


func _types(events: Array[Dictionary]) -> Array:
	return events.map(func(e: Dictionary) -> String: return "%s:%s" % [e.type, e.id])


func before_each() -> void:
	tracker = TaskTracker.new()


func test_data_matches_requires_every_key() -> void:
	assert_true(TaskDef.data_matches({item = "fish", zone = "nest"}, {item = &"fish", zone = &"nest", extra = 1}))
	assert_false(TaskDef.data_matches({item = "fish", zone = "nest"}, {item = &"fish"}))
	assert_false(TaskDef.data_matches({item = "fish"}, {item = &"flask"}))
	assert_true(TaskDef.data_matches({}, {anything = 1}))


func test_data_matches_mixed_key_types() -> void:
	assert_true(TaskDef.data_matches({"zone": "pond_ice"}, {&"zone": &"pond_ice"}))
	assert_true(TaskDef.data_matches({&"n": 2}, {"n": 2.0}))


func test_simple_match_completes() -> void:
	tracker.add_def(_def(&"ice", &"pond", &"goose_in_zone", {zone = "pond_ice"}))
	assert_eq(tracker.handle_fact(&"goose_in_zone", {zone = &"reeds"}).size(), 0)
	assert_eq(tracker.handle_fact(&"other_fact", {zone = &"pond_ice"}).size(), 0)
	var events := tracker.handle_fact(&"goose_in_zone", {zone = &"pond_ice"})
	assert_eq(_types(events), ["task_completed:ice"])
	assert_true(tracker.is_complete(&"ice"))
	# Completes only once.
	assert_eq(tracker.handle_fact(&"goose_in_zone", {zone = &"pond_ice"}).size(), 0)


func test_count_requires_n_matches() -> void:
	tracker.add_def(_def(&"honk3", &"pond", &"honk_heard", {npc = "fisher"}, false, 3))
	tracker.handle_fact(&"honk_heard", {npc = &"fisher"})
	tracker.handle_fact(&"honk_heard", {npc = &"skater"})
	assert_eq(tracker.progress_of(&"honk3"), 1)
	tracker.handle_fact(&"honk_heard", {npc = &"fisher"})
	assert_false(tracker.is_complete(&"honk3"))
	var events := tracker.handle_fact(&"honk_heard", {npc = &"fisher"})
	assert_eq(_types(events), ["task_completed:honk3"])
	assert_eq(tracker.progress_of(&"honk3"), 3)


func test_requires_all_any_order_with_unset() -> void:
	var d := _def(&"snowman", &"pond", &"item_in_zone", {})
	d.requires_all = [{item = "carrot", zone = "snowman"}, {item = "flat_cap", zone = "snowman"}, {item = "earmuffs", zone = "snowman"}]
	d.unset_fact = &"item_left_zone"
	tracker.add_def(d)
	tracker.handle_fact(&"item_in_zone", {item = &"earmuffs", zone = &"snowman"})
	tracker.handle_fact(&"item_in_zone", {item = &"carrot", zone = &"nest"})
	tracker.handle_fact(&"item_in_zone", {item = &"carrot", zone = &"snowman"})
	assert_eq(tracker.progress_of(&"snowman"), 2)
	tracker.handle_fact(&"item_left_zone", {item = &"carrot", zone = &"snowman"})
	assert_eq(tracker.progress_of(&"snowman"), 1)
	tracker.handle_fact(&"item_in_zone", {item = &"flat_cap", zone = &"snowman"})
	assert_false(tracker.is_complete(&"snowman"))
	var events := tracker.handle_fact(&"item_in_zone", {item = &"carrot", zone = &"snowman"})
	assert_eq(_types(events), ["task_completed:snowman"])


func test_final_hidden_until_five_done_then_revealed() -> void:
	_add_level(&"pond")
	assert_false(tracker.is_visible(&"pond_final"))
	# Final facts are ignored while hidden.
	assert_eq(tracker.handle_fact(&"gate", {level = "pond"}).size(), 0)
	for i in range(1, 5):
		tracker.handle_fact(&"f", {n = i, level = "pond"})
	assert_false(tracker.is_visible(&"pond_final"))
	var events := tracker.handle_fact(&"f", {n = 6, level = "pond"})
	assert_eq(_types(events), ["task_completed:pond_t6", "task_revealed:pond_final"])
	assert_true(tracker.is_visible(&"pond_final"))
	# Revealed only once.
	events = tracker.handle_fact(&"f", {n = 7, level = "pond"})
	assert_eq(_types(events), ["task_completed:pond_t7"])


func test_final_completes_level_and_unlocks_next() -> void:
	_add_level(&"pond")
	_add_level(&"market")
	assert_true(tracker.is_level_unlocked(&"pond"))
	assert_false(tracker.is_level_unlocked(&"market"))
	for i in range(1, 6):
		tracker.handle_fact(&"f", {n = i, level = "pond"})
	var events := tracker.handle_fact(&"gate", {level = "pond"})
	assert_eq(_types(events), ["task_completed:pond_final", "level_completed:pond", "level_unlocked:market"])
	assert_true(tracker.is_level_complete(&"pond"))
	assert_true(tracker.is_level_unlocked(&"market"))
	assert_eq(_types(tracker.handle_fact(&"f", {n = 1, level = "market"})), ["task_completed:market_t1"])


func test_last_level_has_no_next() -> void:
	_add_level(&"square")
	tracker.load_save_dict({unlocked = ["pond", "market", "hill", "station", "square"]})
	for i in range(1, 6):
		tracker.handle_fact(&"f", {n = i, level = "square"})
	var events := tracker.handle_fact(&"gate", {level = "square"})
	assert_eq(_types(events), ["task_completed:square_final", "level_completed:square"])


func test_tasks_for_level_read_api() -> void:
	_add_level(&"pond")
	tracker.handle_fact(&"f", {n = 2, level = "pond"})
	var rows := tracker.tasks_for_level(&"pond")
	assert_eq(rows.size(), 8)
	assert_eq(rows[1].id, &"pond_t2")
	assert_true(rows[1].done)
	assert_false(rows[0].done)
	assert_true(rows[7].is_final)
	assert_false(rows[7].visible)
	assert_eq(rows[0].count, 1)


func test_level_one_defs_load_and_are_valid() -> void:
	var defs := TM.load_defs("res://src/tasks/defs/pond")
	assert_eq(defs.size(), 8)
	var finals := defs.filter(func(d: TaskDef) -> bool: return d.is_final)
	assert_eq(finals.size(), 1)
	assert_true((finals[0] as TaskDef).hidden)
	for d in defs:
		assert_eq(d.level_id, &"pond", "level of %s" % d.id)
		assert_ne(d.fact, &"", "fact of %s" % d.id)
		assert_true(not d.match.is_empty() or d.is_multi_part(), "match of %s" % d.id)


func test_level_one_snowman_and_sign_tasks() -> void:
	tracker.add_defs(TM.load_defs("res://src/tasks/defs/pond"))
	tracker.handle_fact(&"interacted", {target = &"hut_sign", by = &"goose", state = &"open"})
	assert_false(tracker.is_complete(&"pond_05_sign_closed"))
	tracker.handle_fact(&"interacted", {target = &"hut_sign", by = &"goose", state = &"closed"})
	assert_true(tracker.is_complete(&"pond_05_sign_closed"))
	for item in [&"carrot", &"flat_cap", &"earmuffs"]:
		tracker.handle_fact(&"item_in_zone", {item = item, zone = &"snowman"})
	assert_true(tracker.is_complete(&"pond_07_snowman"))
	# Radio changed back by the fisher does not count.
	tracker.handle_fact(&"interacted", {target = &"radio", by = &"fisher", state = &"news"})
	assert_false(tracker.is_complete(&"pond_06_radio_station"))


func test_unlock_opens_a_later_level() -> void:
	_add_level(&"pond")
	_add_level(&"market")
	assert_false(tracker.is_level_unlocked(&"market"))
	assert_true(tracker.unlock(&"market"))
	assert_false(tracker.unlock(&"market"), "already open")
	assert_false(tracker.unlock(&"nowhere"), "unknown level")
	assert_false(tracker.is_level_unlocked(&"hill"), "nothing else opened")


func test_tasks_count_in_a_level_not_yet_unlocked() -> void:
	# Chosen from the level select on a fresh save: the market is not unlocked but counts.
	_add_level(&"pond")
	_add_level(&"market")
	assert_false(tracker.is_level_unlocked(&"market"))
	assert_eq(_types(tracker.handle_fact(&"f", {n = 1, level = "market"})), ["task_completed:market_t1"])
	assert_false(tracker.is_level_unlocked(&"market"), "playing a level does not unlock it")


func test_completing_a_later_level_first_unlocks_its_next() -> void:
	_add_level(&"pond")
	_add_level(&"market")
	for i in range(1, 6):
		tracker.handle_fact(&"f", {n = i, level = "market"})
	var events := tracker.handle_fact(&"gate", {level = "market"})
	assert_eq(_types(events), ["task_completed:market_final", "level_completed:market", "level_unlocked:hill"])
	assert_true(tracker.is_level_complete(&"market"))
	assert_false(tracker.is_level_complete(&"pond"))
	assert_false(tracker.is_level_unlocked(&"market"), "only reached levels are marked")

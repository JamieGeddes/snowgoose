extends GutTest
## LevelFlow: level order, next/previous, resume choice, level select rows and missing-scene
## fallbacks.
## Scene existence is faked so no scene is loaded.

const SCENES := {
	&"pond": "res://p.tscn",
	&"market": "res://m.tscn",
	&"hill": "res://h.tscn",
}


func _flow(existing: Array) -> LevelFlow:
	return LevelFlow.new(LevelFlow.ORDER, SCENES, func(path: String) -> bool: return path in existing)


func test_order_matches_task_tracker() -> void:
	assert_eq(LevelFlow.ORDER, TaskTracker.DEFAULT_LEVELS)


func test_next_and_previous() -> void:
	var f := _flow([])
	assert_eq(f.next_level(&"pond"), &"market")
	assert_eq(f.next_level(&"station"), &"square")
	assert_eq(f.next_level(&"square"), &"")
	assert_eq(f.next_level(&"nowhere"), &"")
	assert_eq(f.previous_level(&"market"), &"pond")
	assert_eq(f.previous_level(&"pond"), &"")
	assert_eq(f.previous_level(&"nowhere"), &"")


func test_end_card_lines() -> void:
	var f := _flow(["res://m.tscn"])
	assert_eq(f.end_card_lines(&"pond"), ["The gate is open", "Through it to the %s" % LevelFlow.level_name(&"market")])
	assert_eq(f.end_card_lines(&"market")[0], "To be continued")
	assert_eq(f.end_card_lines(&"square"), ["The End", "The fête is open. Honk!"])
	assert_eq(f.end_card_lines(&"nowhere"), ["To be continued", ""])


func test_scene_only_when_registered_and_present() -> void:
	var f := _flow(["res://p.tscn"])
	assert_true(f.has_scene(&"pond"))
	assert_eq(f.scene_path(&"pond"), "res://p.tscn")
	assert_false(f.has_scene(&"market"), "registered but missing")
	assert_eq(f.scene_path(&"market"), "")
	assert_false(f.has_scene(&"station"), "not registered")
	assert_false(f.has_scene(&""))


func test_level_for_scene() -> void:
	var f := _flow([])
	assert_eq(f.level_for_scene("res://m.tscn"), &"market")
	assert_eq(f.level_for_scene("res://elsewhere.tscn"), &"")
	assert_eq(f.level_for_scene(""), &"")


func test_resume_current_when_playable() -> void:
	var f := _flow(["res://p.tscn", "res://m.tscn"])
	assert_eq(f.resume_level(&"market", [&"pond", &"market"]), &"market")


func test_resume_falls_back_to_furthest_playable_unlocked() -> void:
	var f := _flow(["res://p.tscn", "res://m.tscn"])
	assert_eq(f.resume_level(&"hill", [&"pond", &"market", &"hill"]), &"market")
	# Unlock order does not matter, level order does.
	assert_eq(f.resume_level(&"hill", [&"hill", &"market", &"pond"]), &"market")
	var only_pond := _flow(["res://p.tscn"])
	assert_eq(only_pond.resume_level(&"market", [&"pond", &"market"]), &"pond")


func test_resume_with_nothing_unlocked_starts_first_playable() -> void:
	var f := _flow(["res://m.tscn"])
	assert_eq(f.resume_level(&"", []), &"market")
	assert_eq(_flow([]).resume_level(&"", []), &"")


func test_entry_and_names() -> void:
	assert_eq(LevelFlow.entry_from(&"pond"), &"from_pond")
	assert_eq(LevelFlow.level_name(&"market"), "Winter Market")
	assert_eq(LevelFlow.level_name(&"mystery_lane"), "Mystery Lane")


func test_real_registry_has_pond() -> void:
	var f := LevelFlow.new()
	assert_true(f.has_scene(&"pond"))
	assert_eq(f.resume_level(&"pond", [&"pond"]), &"pond")


func test_real_registry_has_every_level() -> void:
	var f := LevelFlow.new()
	for id: StringName in LevelFlow.ORDER:
		assert_true(f.has_scene(id), "%s has a scene" % id)
	assert_eq(f.resume_level(&"square", LevelFlow.ORDER), &"square")


func test_pond_final_unlocks_market() -> void:
	var t := TaskTracker.new()
	var final := TaskDef.new()
	final.id = &"p_final"
	final.level_id = &"pond"
	final.fact = &"done"
	final.is_final = true
	t.add_def(final)
	var events := t.handle_fact(&"done", {})
	assert_true(t.is_level_unlocked(&"market"))
	assert_true(events.any(func(e: Dictionary) -> bool: return e.type == &"level_unlocked" and e.id == &"market"))


func test_game_ignores_travel_outside_a_level() -> void:
	# Under GUT the current scene is the test runner, so no level is current.
	assert_eq(Game.current_level_id, &"")
	assert_false(Game.travel_to(&"pond", &"start"))
	assert_false(Game.travel_to(&"market", &"from_pond"))


func test_select_entries_list_every_level_in_order() -> void:
	var f := _flow(["res://p.tscn", "res://h.tscn"])
	var done := {&"hill": true}
	var rows := f.select_entries(func(id: StringName) -> bool: return done.has(id))
	assert_eq(rows.map(func(r: Dictionary) -> StringName: return r.id), Array(LevelFlow.ORDER))
	assert_eq(rows[0], {id = &"pond", name = "Frozen Pond", playable = true, complete = false})
	assert_false(rows[1].playable, "no market scene")
	assert_true(rows[2].playable, "hill playable without the market before it")
	assert_true(rows[2].complete)
	assert_false(rows[4].playable, "square has no scene")


func test_select_default_prefers_resume_level() -> void:
	var f := _flow(["res://p.tscn", "res://h.tscn"])
	var rows := f.select_entries(func(_id: StringName) -> bool: return false)
	assert_eq(LevelFlow.select_default(rows, &"hill"), 2)
	assert_eq(LevelFlow.select_default(rows, &"market"), 0, "unplayable preference: first playable")
	assert_eq(LevelFlow.select_default(rows, &""), 0)
	var none := _flow([]).select_entries(func(_id: StringName) -> bool: return false)
	assert_eq(LevelFlow.select_default(none, &"pond"), -1)


func test_real_registry_select_offers_every_built_level() -> void:
	var rows := LevelFlow.new().select_entries(func(_id: StringName) -> bool: return false)
	var playable := rows.filter(func(r: Dictionary) -> bool: return r.playable) \
			.map(func(r: Dictionary) -> StringName: return r.id)
	assert_eq(playable, [&"pond", &"market", &"hill", &"station", &"square"])

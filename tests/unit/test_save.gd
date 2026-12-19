extends GutTest

const TM := preload("res://src/tasks/task_manager.gd")

const PATH := "user://test_save_roundtrip.json"


func _tracker() -> TaskTracker:
	var t := TaskTracker.new()
	t.add_defs(TM.load_defs("res://src/tasks/defs/pond"))
	return t


func after_each() -> void:
	SaveGame.erase(PATH)


func test_missing_file_reads_empty() -> void:
	SaveGame.erase(PATH)
	assert_eq(SaveGame.read(PATH), {})


func test_corrupt_file_reads_empty() -> void:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	f.store_string("{not json")
	f.close()
	assert_eq(SaveGame.read(PATH), {})


func test_round_trip_restores_progress_and_reveal() -> void:
	var a := _tracker()
	for fact: Array in [
		[&"goose_in_zone", {zone = &"pond_ice"}],
		[&"item_in_zone", {item = &"fish", zone = &"nest"}],
		[&"item_in_zone", {item = &"flask", zone = &"fishing_hole"}],
		[&"npc_state", {npc = &"skater", state = &"fallen"}],
		[&"interacted", {target = &"radio", by = &"goose", state = &"news"}],
		[&"item_in_zone", {item = &"carrot", zone = &"snowman"}],
	]:
		a.handle_fact(fact[0], fact[1])
	assert_true(a.is_visible(&"pond_08_final_gate"))
	assert_true(SaveGame.write(a.to_save_dict(), PATH))

	var b := _tracker()
	b.load_save_dict(SaveGame.read(PATH))
	for row in a.tasks_for_level(&"pond"):
		assert_true(b.is_complete(row.id) == row.done, "done %s" % row.id)
	assert_true(b.is_visible(&"pond_08_final_gate"), "final revealed after load")
	assert_eq(b.progress_of(&"pond_07_snowman"), 1, "partial multi-part progress kept")
	assert_eq(b.unlocked_levels(), [&"pond"] as Array[StringName])


func test_unlocked_levels_round_trip_and_reset() -> void:
	var a := _tracker()
	a.load_save_dict({unlocked = ["pond", "market"], completed = ["pond_01_on_ice"]})
	SaveGame.write(a.to_save_dict(), PATH)
	var b := _tracker()
	b.load_save_dict(SaveGame.read(PATH))
	assert_true(b.is_level_unlocked(&"market"))
	assert_true(b.is_complete(&"pond_01_on_ice"))
	b.reset()
	assert_false(b.is_level_unlocked(&"market"))
	assert_false(b.is_complete(&"pond_01_on_ice"))
	SaveGame.erase(PATH)
	assert_false(FileAccess.file_exists(PATH))


func test_task_manager_saves_and_resets() -> void:
	var tm: Node = autofree(TM.new())
	tm.save_path = PATH
	tm.tracker.add_defs(tm.load_defs("res://src/tasks/defs"))
	watch_signals(Events)
	tm._on_fact(&"goose_in_zone", {zone = &"pond_ice"})
	assert_signal_emitted_with_parameters(Events, "task_completed", [&"pond_01_on_ice"])
	assert_true(FileAccess.file_exists(PATH))
	assert_has(SaveGame.read(PATH).completed, "pond_01_on_ice")
	tm.reset_progress()
	assert_false(FileAccess.file_exists(PATH))
	assert_false(tm.is_task_complete(&"pond_01_on_ice"))

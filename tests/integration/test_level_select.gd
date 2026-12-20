extends GutTest
## Level select: the title lists every level, any built one can be played on a fresh save, and
## a level chosen out of order still counts its tasks.

const TITLE := "res://src/ui/title.tscn"
const MARKET := "res://src/levels/02_market/market_level.tscn"
const SAVE := "user://test_level_select_save.json"

var _old_save_path: String


func before_all() -> void:
	_old_save_path = TaskManager.save_path
	TaskManager.save_path = SAVE


func before_each() -> void:
	TaskManager.reset_progress()


func after_all() -> void:
	TaskManager.reset_progress()
	TaskManager.save_path = _old_save_path
	TaskManager.load_progress()
	Game.take_level_select_request()


func _title() -> TitleScreen:
	var t := (load(TITLE) as PackedScene).instantiate() as TitleScreen
	add_child_autofree(t)
	await wait_process_frames(2)
	return t


func _level_buttons(t: TitleScreen) -> Array[Button]:
	var out: Array[Button] = []
	out.assign(t._level_buttons)
	return out


func test_market_counts_tasks_from_a_fresh_save() -> void:
	assert_false(TaskManager.is_level_unlocked(&"market"))
	var level := (load(MARKET) as PackedScene).instantiate() as LevelBase
	add_child_autofree(level)
	await wait_physics_frames(10)
	Events.fact.emit(&"goose_weighed", {})
	assert_true(TaskManager.is_task_complete(&"market_01_scales"), "market task counts without the pond done")
	assert_eq(TaskManager.current_level(), &"pond", "Play still resumes where progress reached")


func test_start_opens_select_with_every_level() -> void:
	var t := await _title()
	assert_false(t.is_level_select_open())
	t.start_game()
	await wait_process_frames(2)
	assert_true(t.is_level_select_open())
	var buttons := _level_buttons(t)
	assert_eq(buttons.size(), LevelFlow.ORDER.size())
	for i in buttons.size():
		var id: StringName = buttons[i].get_meta(&"level_id")
		assert_eq(id, LevelFlow.ORDER[i])
		assert_eq(buttons[i].disabled, not Game.has_level_scene(id), "%s selectable iff built" % id)
	assert_eq(get_viewport().gui_get_focus_owner(), buttons[0], "fresh save focuses the pond")
	t.close_level_select()
	assert_false(t.is_level_select_open())


func test_default_focus_follows_progress() -> void:
	TaskManager.unlock_level(&"market")
	TaskManager.unlock_level(&"hill")
	var t := await _title()
	t.open_level_select()
	await wait_process_frames(2)
	assert_eq(get_viewport().gui_get_focus_owner(), _level_buttons(t)[2], "focus on the hill")


func test_completed_level_shows_a_tick() -> void:
	TaskManager.tracker.load_save_dict({completed = ["market_08_final_sledge"]})
	assert_true(TaskManager.is_level_complete(&"market"))
	var t := await _title()
	t.open_level_select()
	await wait_process_frames(2)
	var buttons := _level_buttons(t)
	assert_eq(buttons[1].get_children().filter(func(c: Node) -> bool: return c is TickMark).size(), 1)
	assert_eq(buttons[0].get_children().filter(func(c: Node) -> bool: return c is TickMark).size(), 0)


func test_pause_menu_request_opens_title_on_select() -> void:
	Game._open_level_select = true
	var t := await _title()
	assert_true(t.is_level_select_open(), "opened straight on the select")
	assert_false(Game.take_level_select_request(), "request is used once")

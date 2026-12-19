extends GutTest

const S := VillagerBrain.State

var brain: VillagerBrain


func before_each() -> void:
	brain = VillagerBrain.new()


func _senses(props: Dictionary = {}) -> VillagerSenses:
	var s := VillagerSenses.new()
	for k: String in props:
		s.set(k, props[k])
	return s


func _run(seconds: float, s: VillagerSenses, step := 0.1) -> void:
	var t := 0.0
	while t < seconds - 0.0001:
		brain.update(step, s)
		t += step


func test_starts_in_routine() -> void:
	assert_eq(brain.state, S.ROUTINE)
	assert_eq(brain.state_name(), &"routine")


func test_suspicion_builds_to_notice_then_decays_back() -> void:
	var seen := _senses({sees_goose = true, goose_distance = 8.0})
	brain.update(0.1, seen)
	assert_eq(brain.state, S.ROUTINE, "one glance is not enough")
	_run(0.3, seen)
	assert_eq(brain.state, S.NOTICE)
	_run(5.0, _senses())
	assert_eq(brain.state, S.ROUTINE)
	assert_eq(brain.suspicion, 0.0)


func test_goose_in_protected_zone_triggers_shoo_and_calms() -> void:
	brain.update(0.1, _senses({sees_goose = true, goose_distance = 3.0, goose_in_protected_zone = true}))
	assert_eq(brain.state, S.SHOO)
	_run(2.0, _senses({sees_goose = true, goose_distance = 3.0, goose_in_protected_zone = true}))
	assert_eq(brain.state, S.SHOO)
	_run(1.2, _senses({sees_goose = true, goose_distance = 6.0}))
	assert_eq(brain.state, S.NOTICE)


func test_goose_carrying_owned_item_starts_chase() -> void:
	watch_signals(brain)
	brain.update(0.1, _senses({sees_goose = true, goose_holding_owned = &"fish"}))
	assert_eq(brain.state, S.CHASE)
	assert_eq(brain.target_item, &"fish")
	assert_signal_emitted_with_parameters(brain, "state_changed", [S.ROUTINE, S.CHASE])


func test_chase_snatch_return_then_routine() -> void:
	brain.update(0.1, _senses({sees_goose = true, goose_holding_owned = &"fish"}))
	brain.update(0.1, _senses({sees_goose = true, holding = &"fish"}))
	assert_eq(brain.state, S.RETURN_ITEM)
	brain.update(0.1, _senses({holding = &"fish"}))
	assert_eq(brain.state, S.RETURN_ITEM)
	brain.notify_item_returned()
	brain.update(0.1, _senses())
	assert_eq(brain.state, S.ROUTINE)
	assert_eq(brain.target_item, &"")


func test_chase_goose_drops_item_goes_to_retrieve() -> void:
	brain.update(0.1, _senses({sees_goose = true, goose_holding_owned = &"fish"}))
	brain.update(0.1, _senses({sees_goose = true, visible_loose_owned = &"fish"}))
	assert_eq(brain.state, S.RETRIEVE)
	brain.update(0.1, _senses({holding = &"fish"}))
	assert_eq(brain.state, S.RETURN_ITEM)


func test_chase_lost_sight_becomes_search_then_gives_up() -> void:
	brain.update(0.1, _senses({sees_goose = true, goose_holding_owned = &"fish"}))
	_run(brain.chase_lose_time + 0.1, _senses({missing_owned = &"fish"}))
	assert_eq(brain.state, S.SEARCH)
	_run(brain.search_time + 0.1, _senses({missing_owned = &"fish"}))
	assert_eq(brain.state, S.ROUTINE)
	# Given up: the same missing item does not restart the search straight away.
	_run(1.0, _senses({missing_owned = &"fish"}))
	assert_eq(brain.state, S.ROUTINE)


func test_missing_item_noticed_starts_search_and_seeing_it_retrieves() -> void:
	brain.update(0.1, _senses({missing_owned = &"flask"}))
	assert_eq(brain.state, S.SEARCH)
	assert_eq(brain.target_item, &"flask")
	brain.update(0.1, _senses({missing_owned = &"flask", visible_loose_owned = &"flask"}))
	assert_eq(brain.state, S.RETRIEVE)


func test_retrieve_unavailable_target_searches() -> void:
	brain.update(0.1, _senses({visible_loose_owned = &"flask"}))
	assert_eq(brain.state, S.RETRIEVE)
	brain.update(0.1, _senses({target_available = false}))
	assert_eq(brain.state, S.SEARCH)


func test_close_honk_startles_then_notices() -> void:
	assert_eq(brain.on_honk(2.0, 1.0), &"startled")
	assert_eq(brain.state, S.STARTLED)
	_run(brain.startle_time + 0.05, _senses())
	assert_eq(brain.state, S.NOTICE)


func test_far_honk_only_raises_suspicion() -> void:
	assert_eq(brain.on_honk(10.0, 0.0), &"heard")
	assert_eq(brain.state, S.NOTICE)
	assert_true(brain.suspicion >= brain.notice_threshold)


func test_skater_falls_when_startled_at_speed_then_gets_up() -> void:
	brain.can_fall = true
	brain.fall_speed = 3.0
	assert_eq(brain.on_honk(2.0, 1.0), &"startled", "slow: only startled")
	brain.force_state(S.ROUTINE)
	assert_eq(brain.on_honk(2.0, 4.5), &"fallen")
	assert_eq(brain.state, S.FALLEN)
	assert_eq(brain.on_honk(1.0, 0.0), &"", "ignores honks while down")
	_run(brain.fall_time + 0.05, _senses({sees_goose = true, goose_holding_owned = &"earmuffs"}))
	assert_eq(brain.state, S.GET_UP, "cannot chase while on the ground")
	_run(brain.get_up_time + 0.05, _senses())
	assert_eq(brain.state, S.ROUTINE)


func test_trip_needs_can_fall_and_speed() -> void:
	assert_false(brain.on_trip(5.0))
	brain.can_fall = true
	assert_false(brain.on_trip(1.0))
	assert_true(brain.on_trip(4.0))
	assert_eq(brain.state, S.FALLEN)


func test_bell_response_waits_after_arrival() -> void:
	assert_true(brain.on_bell(&"bell"))
	assert_eq(brain.state, S.RESPOND)
	_run(3.0, _senses())
	assert_eq(brain.state, S.RESPOND, "still walking")
	brain.update(0.1, _senses({arrived = true}))
	_run(brain.respond_wait + 0.1, _senses({arrived = true}))
	assert_eq(brain.state, S.ROUTINE)


func test_bell_ignored_while_chasing() -> void:
	brain.update(0.1, _senses({sees_goose = true, goose_holding_owned = &"fish"}))
	assert_false(brain.on_bell(&"bell"))
	assert_eq(brain.state, S.CHASE)


func test_priority_chase_beats_shoo() -> void:
	brain.update(0.1, _senses({sees_goose = true, goose_in_protected_zone = true, goose_holding_owned = &"fish"}))
	assert_eq(brain.state, S.CHASE)


func test_state_names_cover_all_states() -> void:
	for s: int in S.values():
		assert_true(VillagerBrain.STATE_NAMES.has(s), "name for state %d" % s)


func test_notice_times_out_with_cooldown() -> void:
	var seen := _senses({sees_goose = true, goose_distance = 8.0})
	_run(0.5, seen)
	assert_eq(brain.state, S.NOTICE)
	_run(brain.notice_max_time + 0.1, seen)
	assert_eq(brain.state, S.ROUTINE, "gets on with the routine")
	_run(brain.notice_cooldown - 1.0, seen)
	assert_eq(brain.state, S.ROUTINE, "cooldown: a visible goose alone is ignored")
	_run(1.5, seen)
	assert_eq(brain.state, S.NOTICE, "stares again after the cooldown")

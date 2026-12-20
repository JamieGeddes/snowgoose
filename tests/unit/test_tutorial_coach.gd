extends GutTest
## TutorialCoach: the Frozen Pond's control tips. One at a time, gone on use or timeout, never
## repeated, never for a control already used, event tips only while fresh and once moving.


## Steps the coach `seconds` forward in 0.1 s frames.
func _run(c: TutorialCoach, seconds: float) -> void:
	for i in int(round(seconds / 0.1)):
		c.update(0.1)


func test_first_tip_is_move_after_a_short_pause() -> void:
	var c := TutorialCoach.new()
	_run(c, 1.0)
	assert_eq(c.current, &"")
	_run(c, 1.0)
	assert_eq(c.current, &"move")


func test_using_the_control_hides_its_tip_and_the_next_follows() -> void:
	var c := TutorialCoach.new()
	_run(c, 2.0)
	assert_true(c.used(&"move"))
	assert_eq(c.current, &"")
	_run(c, TutorialCoach.GAP_SECONDS + 0.2)
	assert_eq(c.current, &"look")


func test_ignored_tip_times_out_and_is_not_shown_again() -> void:
	var c := TutorialCoach.new()
	_run(c, 2.0)
	assert_eq(c.current, &"move")
	_run(c, TutorialCoach.SHOW_SECONDS + 0.2)
	assert_ne(c.current, &"move")
	assert_true(c.done.has(&"move"))
	_run(c, 60.0)
	assert_ne(c.current, &"move")


func test_control_used_before_its_tip_is_skipped() -> void:
	var c := TutorialCoach.new()
	assert_true(c.used(&"look"))
	assert_false(c.used(&"look"), "used only counts once")
	_run(c, 2.0)
	c.used(&"move")
	_run(c, 5.0)
	assert_eq(c.current, &"todo")


func test_full_sequence_order() -> void:
	var c := TutorialCoach.new()
	var seen: Array[StringName] = []
	for i in 600:
		if c.update(0.1) and c.current != &"":
			seen.append(c.current)
			c.used(c.current)
	assert_eq(seen, [&"move", &"look", &"todo", &"honk"])
	assert_false(c.has_intro_left())
	assert_true(c.has_tips_left(), "sneak and run wait for their moments")


func test_tips_done_on_an_earlier_visit_are_not_shown() -> void:
	var c := TutorialCoach.new([&"move", &"look", &"todo", &"honk"])
	assert_false(c.has_intro_left())
	_run(c, 30.0)
	assert_eq(c.current, &"")


func test_spotted_before_moving_shows_nothing() -> void:
	var c := TutorialCoach.new()
	c.trigger(&"spotted")
	c.update(0.1)
	assert_eq(c.current, &"")
	_run(c, 2.0)
	assert_eq(c.current, &"move")


func test_event_tip_steps_in_front_and_the_other_comes_back() -> void:
	var c := TutorialCoach.new()
	_run(c, 2.0)
	c.used(&"move")
	_run(c, 2.0)
	assert_eq(c.current, &"look")
	c.trigger(&"chased")
	c.update(0.1)
	assert_eq(c.current, &"run")
	c.used(&"run")
	_run(c, TutorialCoach.GAP_SECONDS + 0.2)
	assert_eq(c.current, &"look", "the pushed-aside tip was not marked done")


func test_stale_event_is_dropped() -> void:
	var c := TutorialCoach.new([&"move", &"look", &"todo", &"honk"])
	c.trigger(&"chased")
	c.update(0.1)
	assert_eq(c.current, &"run")
	# Spotted while the run tip holds the slot, past the spotted tip's shelf life.
	c.trigger(&"spotted")
	_run(c, TutorialCoach.EVENT_SHELF_LIFE + 1.0)
	assert_eq(c.current, &"run", "an event tip is not pushed aside by another")
	c.used(&"run")
	_run(c, TutorialCoach.GAP_SECONDS + 0.5)
	assert_eq(c.current, &"")
	assert_false(c.done.has(&"sneak"), "it can still be taught next time")
	c.trigger(&"spotted")
	c.update(0.1)
	assert_eq(c.current, &"sneak")


func test_unknown_control_is_ignored() -> void:
	var c := TutorialCoach.new()
	assert_false(c.used(&"flap"))
	assert_false(c.done.has(&"flap"))

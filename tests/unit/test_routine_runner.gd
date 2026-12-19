extends GutTest


func _step(action: RoutineStep.Action, target := "", duration := 1.0) -> RoutineStep:
	var s := RoutineStep.new()
	s.action = action
	s.target = NodePath(target)
	s.duration = duration
	return s


func test_go_to_waits_for_arrival_then_advances() -> void:
	var r := RoutineRunner.new([_step(RoutineStep.Action.GO_TO, "A"), _step(RoutineStep.Action.WAIT, "", 1.0)] as Array[RoutineStep])
	assert_true(r.needs_travel())
	assert_false(r.tick(0.5))
	r.arrived = true
	assert_true(r.tick(0.1))
	assert_eq(r.index, 1)
	assert_false(r.needs_travel(), "WAIT never travels")


func test_timed_steps_and_loop() -> void:
	var r := RoutineRunner.new([_step(RoutineStep.Action.WAIT, "", 1.0), _step(RoutineStep.Action.ANIMATE, "", 0.5)] as Array[RoutineStep])
	assert_false(r.tick(0.6))
	assert_true(r.tick(0.6))
	assert_eq(r.index, 1)
	assert_true(r.tick(0.6))
	assert_eq(r.index, 0, "loops")


func test_non_looping_finishes() -> void:
	var r := RoutineRunner.new([_step(RoutineStep.Action.WAIT, "", 0.1)] as Array[RoutineStep], false)
	r.tick(0.2)
	assert_true(r.is_finished())
	assert_null(r.current())


func test_resume_requires_travel_again() -> void:
	var r := RoutineRunner.new([_step(RoutineStep.Action.SIT, "Stool", 5.0)] as Array[RoutineStep])
	r.arrived = true
	r.tick(1.0)
	r.resume()
	assert_true(r.needs_travel())
	assert_eq(r.step_time, 0.0)


func test_continue_step_keeps_time() -> void:
	var r := RoutineRunner.new([_step(RoutineStep.Action.ANIMATE, "Counter", 5.0)] as Array[RoutineStep])
	r.arrived = true
	r.tick(3.0)
	r.continue_step()
	assert_true(r.needs_travel(), "walks back if it moved")
	assert_eq(r.step_time, 3.0, "time already spent still counts")
	r.arrived = true
	assert_true(r.tick(2.5), "finishes on the original schedule")


func test_empty_routine_is_safe() -> void:
	var r := RoutineRunner.new()
	assert_false(r.tick(1.0))
	assert_null(r.current())

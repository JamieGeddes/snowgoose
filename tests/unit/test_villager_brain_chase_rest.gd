extends GutTest
## chase_rest_time: a villager whose chase timed out does not chase the same goose again
## until rested; with the default 0 it re-chases at once (original behaviour).

const S := VillagerBrain.State

var brain: VillagerBrain


func before_each() -> void:
	brain = VillagerBrain.new()
	brain.chase_max_time = 5.0


func _holding_seen() -> VillagerSenses:
	var s := VillagerSenses.new()
	s.sees_goose = true
	s.goose_distance = 6.0
	s.goose_holding_owned = &"cap"
	s.missing_owned = &"cap"
	return s


func _run(seconds: float, s: VillagerSenses, step := 0.1) -> void:
	var t := 0.0
	while t < seconds - 0.0001:
		brain.update(step, s)
		t += step


func test_default_rechases_immediately_after_timeout() -> void:
	var s := _holding_seen()
	brain.update(0.1, s)
	assert_eq(brain.state, S.CHASE)
	_run(5.2, s)
	assert_eq(brain.state, S.CHASE, "timed out to SEARCH, then straight back into CHASE")


func test_rest_blocks_rechase_until_rested() -> void:
	brain.chase_rest_time = 8.0
	var s := _holding_seen()
	brain.update(0.1, s)
	assert_eq(brain.state, S.CHASE)
	_run(5.2, s)
	assert_eq(brain.state, S.SEARCH, "gave up the chase")
	_run(3.0, s)
	assert_ne(brain.state, S.CHASE, "still resting")
	_run(6.0, s)
	assert_eq(brain.state, S.CHASE, "rested: chases again on sight")


func test_losing_sight_does_not_start_a_rest() -> void:
	brain.chase_rest_time = 8.0
	var s := _holding_seen()
	brain.update(0.1, s)
	assert_eq(brain.state, S.CHASE)
	_run(4.0, VillagerSenses.new())
	assert_eq(brain.state, S.SEARCH, "lost the goose")
	brain.update(0.1, s)
	assert_eq(brain.state, S.CHASE, "seen again: chases at once")

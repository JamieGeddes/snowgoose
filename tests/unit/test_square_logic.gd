extends GutTest
## The Town Square's pure decisions (static functions on the level script): when the tuba
## player is playing, what counts as a wrong note, when the crank is free, when the scissors may
## cut the ribbon, when the teddy goes in the tuba and where things go on the statue.

const Square := preload("res://src/levels/05_square/square_level.gd")


func test_playing_needs_her_routine_spot_and_tuba() -> void:
	assert_true(Square.is_playing(&"routine", Square.Band.PLAY, false, true))
	assert_true(Square.is_playing(&"routine", Square.Band.PLAY_2, false, true))
	assert_false(Square.is_playing(&"routine", Square.Band.PLAY, true, true), "still walking to her spot")
	assert_false(Square.is_playing(&"routine", Square.Band.PLAY, false, false), "tuba on its stand")
	assert_false(Square.is_playing(&"startled", Square.Band.PLAY, false, true), "jumping, not playing")
	assert_false(Square.is_playing(&"noticing", Square.Band.PLAY, false, true))
	for step in [Square.Band.PUT_DOWN, Square.Band.MUSIC, Square.Band.PICK_UP, Square.Band.PUNCH]:
		assert_false(Square.is_playing(&"routine", step, false, true), "step %d is not playing" % step)


func test_wrong_note_only_close_and_while_playing() -> void:
	assert_true(Square.is_wrong_note(true, 1.0))
	assert_true(Square.is_wrong_note(true, Square.WRONG_NOTE_RADIUS))
	assert_false(Square.is_wrong_note(true, Square.WRONG_NOTE_RADIUS + 0.1), "too far away")
	assert_false(Square.is_wrong_note(false, 1.0), "a honk while she is not playing only startles her")


func test_crank_free_only_with_keeper_away_and_drum_still() -> void:
	assert_true(Square.may_crank(Square.KEEPER_AT_DRUM + 0.5, false))
	assert_false(Square.may_crank(0.3, false), "the keeper is at the drum")
	assert_false(Square.may_crank(Square.KEEPER_AT_DRUM, false))
	assert_false(Square.may_crank(10.0, true), "already spinning")


func test_ribbon_cut_only_once_the_final_is_listed() -> void:
	assert_true(Square.may_cut_ribbon(true, false, false))
	assert_false(Square.may_cut_ribbon(false, false, false), "final not on the list yet")
	assert_false(Square.may_cut_ribbon(true, true, false), "final already done")
	assert_false(Square.may_cut_ribbon(true, false, true), "already cut")


func test_teddy_goes_in_only_while_the_tuba_stands() -> void:
	assert_true(Square.may_stuff_tuba(true, false))
	assert_false(Square.may_stuff_tuba(false, false), "she is holding it")
	assert_false(Square.may_stuff_tuba(true, true), "one teddy at a time")


func test_statue_slots() -> void:
	assert_eq(Square.statue_slot(&"top_hat"), &"StatueHead")
	assert_eq(Square.statue_slot(&"feather_boa"), &"StatueHand")
	assert_eq(Square.statue_slot(&"marrow"), &"StatuePlinth")
	assert_eq(Square.statue_slot(&"teddy_bear"), &"", "only the three dress the founder")
	assert_eq(Square.statue_slot(&"rosette"), &"")

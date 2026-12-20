extends GutTest
## Station sounds: synth recipes produce sane buffers, and station facts trigger the right voices.

const NEW_VOICES: Array[StringName] = [&"pea_whistle", &"train_toot", &"train_depart", &"chuff",
	&"splash", &"lever_clunk", &"flap_board"]


func _bank_entry(sound: StringName) -> Dictionary:
	for job in SfxSynth.jobs():
		if job[0] == sound:
			return {sr = job[1], data = SfxSynth.run_job(job)}
	return {}


func test_new_voices_registered_and_sane() -> void:
	for v in NEW_VOICES:
		var e := _bank_entry(v)
		assert_false(e.is_empty(), "%s registered" % v)
		if e.is_empty():
			continue
		assert_gte(e.data.size(), 1, "%s has data" % v)
		for buf: PackedFloat32Array in e.data:
			assert_gt(buf.size(), 4000, "%s non-empty" % v)
			assert_lt(buf.size(), 44100, "%s under 1 s" % v)
			var pk := 0.0
			for s in buf:
				pk = maxf(pk, absf(s))
			assert_gt(pk, 0.3, "%s audible" % v)
			assert_lte(pk, 0.9, "%s does not clip" % v)


func _await_bank() -> void:
	var t := 0.0
	while not Sfx.bank_ready and t < 30.0:
		await get_tree().create_timer(0.1, true, false, true).timeout
		t += 0.1


func _count(sound: StringName) -> int:
	return int(Sfx.stats.get(sound, 0))


func test_facts_trigger_sounds() -> void:
	await _await_bank()
	assert_true(Sfx.bank_ready, "bank ready")
	var cases := [
		[&"whistle_blown", {}, &"pea_whistle"],
		[&"train_tooted", {}, &"train_toot"],
		[&"train_departed", {}, &"train_depart"],
		[&"master_soaked", {}, &"splash"],
		[&"signal_changed", {by = &"goose", state = &"danger"}, &"lever_clunk"],
		[&"interacted", {target = "departures_board", by = &"goose", state = &"cancelled"}, &"flap_board"],
	]
	for c in cases:
		var before := _count(c[2])
		var knock_before := _count(&"knock")
		Events.fact.emit(c[0], c[1])
		assert_eq(_count(c[2]), before + 1, "%s plays %s" % [c[0], c[2]])
		assert_eq(_count(&"knock"), knock_before, "no knock fallthrough")
	# the lever's own interaction is silent (the signal_changed clunk covers it) and not a sign flip
	var sign_before := _count(&"sign")
	var knock_before := _count(&"knock")
	Events.fact.emit(&"interacted", {target = "signal_lever", by = &"goose"})
	assert_eq(_count(&"sign"), sign_before, "lever is not a sign")
	assert_eq(_count(&"knock"), knock_before, "lever is not a knock")
	# departure is followed by accelerating chuffs
	var chuff_before := _count(&"chuff")
	Events.fact.emit(&"train_departed", {})
	await get_tree().create_timer(3.5, true, false, true).timeout
	assert_gte(_count(&"chuff") - chuff_before, 4, "chuffs follow the departure toot")

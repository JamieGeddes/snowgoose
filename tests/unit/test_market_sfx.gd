extends GutTest
## Market sounds: synth recipes produce sane buffers, and market facts trigger the right voices.

const NEW_VOICES: Array[StringName] = [&"chalk_rub", &"latch", &"cabbage_tumble", &"tray_clatter"]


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
		assert_gte(e.data.size(), 2, "%s has variants" % v)
		for buf: PackedFloat32Array in e.data:
			assert_gt(buf.size(), 4000, "%s non-empty" % v)
			assert_lt(buf.size(), 44100, "%s under 1 s" % v)
			var pk := 0.0
			for s in buf:
				pk = maxf(pk, absf(s))
			assert_gt(pk, 0.3, "%s audible" % v)
			assert_lte(pk, 0.9, "%s does not clip" % v)


func test_npc_pitches_distinct() -> void:
	var seen: Array[float] = []
	for n in [&"fisher", &"skater", &"hut_keeper", &"baker", &"greengrocer", &"knitter", &"shopper"]:
		var p := Sfx.npc_pitch(n)
		for q in seen:
			assert_gt(absf(p - q), 0.03, "%s pitch is distinct" % n)
		seen.append(p)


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
		[&"interacted", {target = "chalkboard", by = &"goose"}, &"chalk_rub"],
		[&"interacted", {target = "market_bell", by = &"goose"}, &"bell"],
		[&"interacted", {target = "hill_latch", by = &"goose"}, &"latch"],
		[&"pyramid_toppled", {by = &"goose"}, &"cabbage_tumble"],
		[&"item_dropped", {item = "baking_tray", by = &"goose"}, &"tray_clatter"],
	]
	for c in cases:
		var before := _count(c[2])
		var knock_before := _count(&"knock")
		Events.fact.emit(c[0], c[1])
		assert_eq(_count(c[2]), before + 1, "%s plays %s" % [c[1], c[2]])
		assert_eq(_count(&"knock"), knock_before, "no knock fallthrough")
	# latch is followed by the gate creak
	var gate_before := _count(&"gate")
	Events.fact.emit(&"interacted", {target = "hill_latch", by = &"goose"})
	await get_tree().create_timer(0.6, true, false, true).timeout
	assert_gt(_count(&"gate"), gate_before, "gate creak follows latch")
	# other items keep the generic drop
	var drop_before := _count(&"drop")
	Events.fact.emit(&"item_dropped", {item = "plate", by = &"goose"})
	assert_eq(_count(&"drop"), drop_before + 1)

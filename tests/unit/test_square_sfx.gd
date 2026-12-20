extends GutTest
## Town Square sounds: the new synth recipes produce sane buffers, and the square's facts
## (tuba notes, the wrong note, the tombola, the ribbon, fireworks) trigger the right voices.

const NEW_VOICES: Array[StringName] = [&"tuba_oom", &"tuba_pah", &"tuba_wrong", &"tombola_rattle", &"snip",
	&"firework"]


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
		for buf: PackedFloat32Array in e.data:
			assert_gt(buf.size(), 4000, "%s non-empty" % v)
			assert_lt(buf.size(), 44100 * 2, "%s under 2 s" % v)
			var pk := 0.0
			for s in buf:
				pk = maxf(pk, absf(s))
			assert_gt(pk, 0.3, "%s audible" % v)
			assert_lte(pk, 0.9, "%s does not clip" % v)


func test_villager_pitches_distinct() -> void:
	var seen: Array[float] = []
	for n in [&"fisher", &"skater", &"hut_keeper", &"baker", &"greengrocer", &"knitter", &"shopper", &"mayor",
			&"tuba_player", &"cake_judge", &"tombola_keeper"]:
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
		[&"tuba_note", {note = "oom"}, &"tuba_oom"],
		[&"tuba_note", {note = "pah"}, &"tuba_pah"],
		[&"wrong_note", {}, &"tuba_wrong"],
		[&"tombola_spun", {}, &"tombola_rattle"],
		[&"ribbon_cut", {}, &"snip"],
		[&"firework", {}, &"firework"],
		[&"interacted", {target = "tree_switch", by = &"goose"}, &"latch"],
	]
	for c in cases:
		var before := _count(c[2])
		var knock_before := _count(&"knock")
		Events.fact.emit(c[0], c[1])
		assert_eq(_count(c[2]), before + 1, "%s %s plays %s" % [c[0], c[1], c[2]])
		assert_eq(_count(&"knock"), knock_before, "no knock fallthrough")

class_name SfxMusic
extends RefCounted
## Generative background music, mixed sample-accurately into stereo frames (fed to an
## AudioStreamGenerator by Sfx, or rendered offline by the audio check).
##
## Calm: sparse celesta phrases over a soft plucked bass, slow tempo, frequent rests.
## Chase (`intensity_target` -> 1): tempo rises, bass walks "oom-pa", woodblock offbeats,
## denser staccato pizzicato melody and sneaky chromatic runs. Intensity rises in about two
## seconds and settles over roughly fifteen.
## Long-term variety: Markov chord changes every two bars, phrase on/off, occasional bars of
## near-silence and a key change every 48-96 bars, all from a random walk (never a fixed loop).

const PENTA := [0, 2, 4, 7, 9]
## Chord roots in semitones above the key: I, vi, IV, V.
const CHORD_ROOTS := [0, 9, 5, 7]
const CHORD_TONES := [[0, 4, 7], [9, 0, 4], [5, 9, 0], [7, 11, 2]]
const CHORD_NEXT := [[2, 1, 3], [2, 3], [0, 3], [0, 1]]
const KEYS := [0, 2, -3, 5, -2]
const MAX_VOICES := 14

var sr := SfxSynth.MUSIC_SR
var intensity_target := 0.0
var intensity := 0.0
var master_gain := 0.55
## Count of notes started (for tests/analysis).
var notes_started := 0

var _rng := RandomNumberGenerator.new()
var _inst: Dictionary = {}  # name -> [PackedFloat32Array, base_midi]
var _voices: Array = []     # [buf, pos, inc, gain_l, gain_r]
var _to_next_step := 0
var _step := 0
var _bar := -1
var _chord := 0
var _key := 0
var _deg := 5
var _phrase_on := true
var _rest_bars := 0
var _bars_to_breath := 32
var _bars_to_key := 64
var _run: Array = []


## `bank` is SfxSynth.build_bank() (only the m_* entries are used).
func _init(bank: Dictionary, seed := 0) -> void:
	_rng.seed = seed if seed != 0 else int(Time.get_ticks_usec())
	_inst[&"bell"] = [_first(bank, &"m_bell"), 72]
	_inst[&"pluck"] = [_first(bank, &"m_pluck"), 48]
	_inst[&"pizz"] = [_first(bank, &"m_pizz"), 72]
	_inst[&"block"] = [_first(bank, &"m_block"), 0]
	_bars_to_breath = _rng.randi_range(24, 48)
	_bars_to_key = _rng.randi_range(48, 96)


static func _first(bank: Dictionary, key: StringName) -> PackedFloat32Array:
	return (bank[key] as Dictionary)[&"data"][0]


func bpm() -> float:
	return lerpf(78.0, 138.0, intensity)


func render(frames: int) -> PackedVector2Array:
	var left := PackedFloat32Array()
	var right := PackedFloat32Array()
	left.resize(frames)
	right.resize(frames)
	var pos := 0
	while pos < frames:
		if _to_next_step <= 0:
			_do_step()
			_to_next_step += int(sr * 60.0 / bpm() / 4.0)
		var n := mini(frames - pos, _to_next_step)
		_mix(left, right, pos, n)
		pos += n
		_to_next_step -= n
	var out := PackedVector2Array()
	out.resize(frames)
	for i in frames:
		out[i] = Vector2(_soft(left[i] * master_gain), _soft(right[i] * master_gain))
	return out


static func _soft(x: float) -> float:
	var a := absf(x)
	if a <= 0.8:
		return x
	return signf(x) * (0.8 + 0.19 * tanh((a - 0.8) / 0.19))


func _mix(left: PackedFloat32Array, right: PackedFloat32Array, at: int, n: int) -> void:
	var alive: Array = []
	for v in _voices:
		var buf: PackedFloat32Array = v[0]
		var p: float = v[1]
		var inc: float = v[2]
		var gl: float = v[3]
		var gr: float = v[4]
		var last := buf.size() - 1
		var dead := false
		for k in n:
			var idx := int(p)
			if idx >= last:
				dead = true
				break
			var s := buf[idx] + (buf[idx + 1] - buf[idx]) * (p - idx)
			left[at + k] += s * gl
			right[at + k] += s * gr
			p += inc
		if not dead:
			v[1] = p
			alive.append(v)
	_voices = alive


func _play(inst: StringName, midi: float, vel: float, pan: float) -> void:
	var data: Array = _inst[inst]
	var inc := 1.0 if int(data[1]) == 0 else pow(2.0, (midi - float(data[1])) / 12.0)
	var gl := vel * sqrt(0.5 * (1.0 - pan))
	var gr := vel * sqrt(0.5 * (1.0 + pan))
	if _voices.size() >= MAX_VOICES:
		_voices.pop_front()
	_voices.append([data[0], 0.0, inc, gl, gr])
	notes_started += 1


func _penta_midi(deg: int) -> int:
	return 60 + _key + 12 * (deg / 5) + int(PENTA[deg % 5])


func _do_step() -> void:
	# smooth intensity: quick to rise, slow to settle
	if intensity_target > intensity:
		intensity = minf(intensity_target, intensity + 0.08)
	else:
		intensity = maxf(intensity_target, intensity - 0.008)
	var i := intensity
	var s := _step
	if s == 0:
		_on_bar()
	var resting := _rest_bars > 0 and i < 0.2
	var root := 36 + _key + int(CHORD_ROOTS[_chord])

	# melody
	if not _run.is_empty():
		_play(&"pizz", float(_run.pop_front()), 0.32 + 0.15 * i, _rng.randf_range(-0.3, 0.3))
	elif s % 2 == 0 or i > 0.5:
		var density := lerpf(0.11, 0.42, i) * (1.0 if _phrase_on else 0.12)
		if s % 4 == 0:
			density *= 1.4
		if resting:
			density = 0.0
		if _rng.randf() < density:
			_melody_note(s % 8 == 0, i)

	# bass
	if not resting:
		if s == 0 and _rng.randf() < 0.8:
			_play(&"pluck", root, 0.5, -0.1)
		elif s == 8 and _rng.randf() < 0.25 * (1.0 - i):
			_play(&"pluck", root + 7, 0.35, -0.1)
		if s % 4 == 0 and s != 0 and _rng.randf() < (i - 0.25) * 1.4:
			_play(&"pluck", root + (7 if s % 8 == 4 else 12), 0.32 + 0.25 * i, -0.1)
	# woodblock offbeats while chasing
	if s % 4 == 2 and _rng.randf() < (i - 0.35) * 1.3:
		_play(&"block", 0.0, 0.18 + 0.12 * i, 0.35)
	# sneaky chromatic run into the next bar
	if s == 11 and _run.is_empty() and _rng.randf() < 0.22 * i:
		var top := _penta_midi(clampi(_deg + 2, 0, 9)) + 12
		_run = [top, top - 1, top - 2, top - 3]

	_step = (_step + 1) % 16


func _on_bar() -> void:
	_bar += 1
	if _bar % 2 == 0 and _bar > 0:
		var nexts: Array = CHORD_NEXT[_chord]
		_chord = int(nexts[_rng.randi_range(0, nexts.size() - 1)])
	if _phrase_on:
		if _rng.randf() < 0.3:
			_phrase_on = false
	elif _rng.randf() < 0.55:
		_phrase_on = true
	if _rest_bars > 0:
		_rest_bars -= 1
	_bars_to_breath -= 1
	if _bars_to_breath <= 0:
		_bars_to_breath = _rng.randi_range(24, 48)
		if intensity < 0.2:
			_rest_bars = _rng.randi_range(3, 6)
	_bars_to_key -= 1
	if _bars_to_key <= 0:
		_bars_to_key = _rng.randi_range(48, 96)
		var k := _key
		while k == _key:
			k = int(KEYS[_rng.randi_range(0, KEYS.size() - 1)])
		_key = k


func _melody_note(accent: bool, i: float) -> void:
	var steps := [-2, -1, -1, 0, 1, 1, 2, -3, 3]
	var d := clampi(_deg + int(steps[_rng.randi_range(0, steps.size() - 1)]), 0, 9)
	if accent:
		# pull towards the nearest chord tone on strong beats
		var tones: Array = CHORD_TONES[_chord]
		for off in [0, 1, -1, 2, -2]:
			var c := clampi(d + off, 0, 9)
			if (posmod(_penta_midi(c) - _key, 12)) in tones:
				d = c
				break
	_deg = d
	var midi := float(_penta_midi(d))
	var vel := _rng.randf_range(0.3, 0.5) * (1.2 if accent else 1.0)
	var pan := _rng.randf_range(-0.45, 0.45)
	if _rng.randf() < i * 0.65:
		_play(&"pizz", midi + 12.0 * float(_rng.randf() < 0.3), vel * 0.85, pan)
	else:
		_play(&"bell", midi, vel, pan)

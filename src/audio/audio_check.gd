extends Node
## Headless objective check of every synthesised sound (nobody can listen in CI).
## Run: godot --headless --path . res://src/audio/audio_check.tscn --quit-after 20000 -- --out=/abs/dir
## Asserts each buffer is non-empty, NaN-free, peaks below 0 dBFS and has a sensible duration;
## loops are click-free at the seam. Dumps every sound (and a 2.5 min music demo) to .wav and
## prints a spectral analysis of the honks. Exits 1 on any failure.

## Expected duration range (seconds) per sound.
const DURATIONS := {
	&"honk": [0.25, 0.4], &"step_snow": [0.08, 0.15], &"step_ice": [0.05, 0.12], &"flap": [0.4, 0.8],
	&"pickup": [0.1, 0.25], &"drop": [0.15, 0.4], &"plop": [0.4, 0.9], &"bell": [1.0, 2.0],
	&"radio": [0.5, 1.0], &"sign": [0.3, 0.6], &"gate": [0.5, 1.0], &"knock": [0.08, 0.2],
	&"gasp": [0.2, 0.35], &"hm": [0.25, 0.4], &"grumble": [0.5, 1.3], &"oof": [0.15, 0.3],
	&"hmph": [0.2, 0.35], &"thud": [0.3, 0.6], &"task_done": [0.6, 1.4], &"reveal": [1.5, 2.6],
	&"fanfare": [2.5, 3.6], &"gust": [2.5, 4.5], &"wind": [10.0, 30.0],
	&"m_bell": [0.8, 2.0], &"m_pluck": [0.6, 1.5], &"m_pizz": [0.2, 0.8], &"m_block": [0.05, 0.2],
}

var _fail := 0
var _out := "/private/tmp/claude-501/s/187815886494/scratchpad/audio"


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(_out)
	var t0 := Time.get_ticks_msec()
	var list := SfxSynth.jobs()
	var results: Array = []
	var slow: Array = []
	for job in list:
		var tj := Time.get_ticks_usec()
		results.append(SfxSynth.run_job(job))
		slow.append("%s %d" % [job[0], (Time.get_ticks_usec() - tj) / 1000])
	var bank := SfxSynth.assemble(list, results)
	print("bank built in %d ms single-threaded (Sfx spreads the jobs over the worker pool)" % (Time.get_ticks_msec() - t0))
	print("  per job ms: ", ", ".join(slow))
	for key in bank:
		var e: Dictionary = bank[key]
		var sr: int = e[&"sr"]
		var variants: Array = e[&"data"]
		for vi in variants.size():
			var buf: PackedFloat32Array = variants[vi]
			_check_buffer("%s_%d" % [key, vi], buf, sr, DURATIONS.get(key, [0.01, 60.0]), e[&"loop"])
			SfxSynth.to_stream(buf, sr).save_to_wav("%s/%s_%d.wav" % [_out, key, vi])
	if not DURATIONS.keys().all(func(k: StringName) -> bool: return bank.has(k)):
		_failed("bank is missing expected sounds")
	_check_music(bank)
	_analyse_honks(bank)
	print("wav files in ", _out)
	print("AUDIO CHECK: ", "PASS" if _fail == 0 else "FAIL (%d)" % _fail)
	get_tree().quit(1 if _fail > 0 else 0)


func _failed(msg: String) -> void:
	_fail += 1
	printerr("FAIL ", msg)


func _check_buffer(label: String, buf: PackedFloat32Array, sr: int, dur_range: Array, loop: bool) -> void:
	if buf.is_empty():
		_failed(label + " empty")
		return
	var peak := 0.0
	var rms := 0.0
	for v in buf:
		if is_nan(v) or is_inf(v):
			_failed(label + " has NaN/inf")
			return
		peak = maxf(peak, absf(v))
		rms += v * v
	rms = sqrt(rms / buf.size())
	var dur := float(buf.size()) / sr
	var line := "%-12s %5.2fs peak %6.2f dBFS rms %6.1f dBFS" % [label, dur, linear_to_db(peak), linear_to_db(rms)]
	if peak >= 1.0:
		_failed(label + " clips")
	if peak < 0.05:
		_failed(label + " near-silent")
	if dur < float(dur_range[0]) or dur > float(dur_range[1]):
		_failed("%s duration %.2f outside %s" % [label, dur, dur_range])
	var ends := maxf(absf(buf[0]), absf(buf[buf.size() - 1]))
	if loop:
		# seam: the jump from the last sample to the first must look like any other step
		var diffs := PackedFloat32Array()
		diffs.resize(buf.size() - 1)
		for i in buf.size() - 1:
			diffs[i] = absf(buf[i + 1] - buf[i])
		diffs.sort()
		var p999 := diffs[int(diffs.size() * 0.999)]
		var seam := absf(buf[0] - buf[buf.size() - 1])
		line += "  loop seam jump %.5f (p99.9 step %.5f, max %.5f)" % [seam, p999, diffs[diffs.size() - 1]]
		if seam > p999:
			_failed(label + " loop seam click")
	elif ends > 0.02:
		_failed("%s starts/ends on a step (%.3f)" % [label, ends])
	print(line)


func _check_music(bank: Dictionary) -> void:
	var m := SfxMusic.new(bank, 12345)
	var sections := [["calm", 0.0, 60.0], ["chase", 1.0, 30.0], ["settle", 0.0, 60.0]]
	var all := PackedFloat32Array()
	var t0 := Time.get_ticks_msec()
	var total_s := 0.0
	for s in sections:
		m.intensity_target = float(s[1])
		var before := m.notes_started
		var frames := int(float(s[2]) * m.sr)
		var buf := m.render(frames)
		total_s += float(s[2])
		var peak := 0.0
		var nan := false
		for f in buf:
			if is_nan(f.x) or is_nan(f.y):
				nan = true
			peak = maxf(peak, maxf(absf(f.x), absf(f.y)))
			all.append(f.x)
			all.append(f.y)
		var per_min := float(m.notes_started - before) / (float(s[2]) / 60.0)
		print("music %-6s %3.0fs: %4d notes (%.0f/min), end bpm %.0f, peak %.2f dBFS" % [s[0], s[2],
			m.notes_started - before, per_min, m.bpm(), linear_to_db(peak)])
		if nan:
			_failed("music %s NaN" % s[0])
		if peak >= 1.0:
			_failed("music %s clips" % s[0])
	var ms := Time.get_ticks_msec() - t0
	print("music render: %.1f s of audio in %d ms (%.1f%% of real time)" % [total_s, ms, 100.0 * ms / (total_s * 1000.0)])
	var bytes := PackedByteArray()
	bytes.resize(all.size() * 2)
	for i in all.size():
		bytes.encode_s16(i * 2, int(clampf(all[i], -1.0, 1.0) * 32767.0))
	var st := AudioStreamWAV.new()
	st.format = AudioStreamWAV.FORMAT_16_BITS
	st.mix_rate = m.sr
	st.stereo = true
	st.data = bytes
	st.save_to_wav(_out + "/music_demo_calm60_chase30_settle60.wav")


# --------------------------------------------------------------------------- honk analysis

func _analyse_honks(bank: Dictionary) -> void:
	var sr := SfxSynth.SR
	var variants: Array = bank[&"honk"][&"data"]
	print("\nHONK ANALYSIS (f0 by autocorrelation; spectral peaks from a 2048-point Hann FFT)")
	for vi in variants.size():
		var buf: PackedFloat32Array = variants[vi]
		var dur := float(buf.size()) / sr
		var f0s: Array = []
		for u in [0.03, 0.12, 0.35, 0.6, 0.8, 0.92]:
			f0s.append(_f0(buf, int(u * buf.size()), sr))
		var line := "honk_%d %.2fs f0 contour (3/12/35/60/80/92%%): %s Hz" % [vi, dur, "/".join(f0s.map(func(f: float) -> String: return "%.0f" % f))]
		if vi == 0 or vi == 1:
			print(line)
			for u in [0.15, 0.5, 0.85]:
				var spec := _spectrum(buf, int(u * buf.size()) - 1024, sr)
				print("   at %3.0f%%: centroid %4.0f Hz, 1-3 kHz share %2.0f%%, peaks %s" % [u * 100.0,
					spec[&"centroid"], spec[&"band"] * 100.0, spec[&"peaks"]])
		else:
			print(line)


func _f0(buf: PackedFloat32Array, centre: int, sr: int) -> float:
	var w := 1024
	var start := clampi(centre - w / 2, 0, buf.size() - w - 200)
	var best_lag := 0
	var best := -INF
	for lag in range(int(sr / 900.0), int(sr / 150.0)):
		var s := 0.0
		for i in range(0, w, 2):
			s += buf[start + i] * buf[start + i + lag]
		# mild preference for shorter lags so the period-doubling rasp is not read as f0/2
		s *= 1.0 - 0.25 * lag / (sr / 150.0)
		if s > best:
			best = s
			best_lag = lag
	return float(sr) / best_lag if best_lag > 0 else 0.0


func _spectrum(buf: PackedFloat32Array, start: int, sr: int) -> Dictionary:
	var n := 2048
	start = clampi(start, 0, maxi(0, buf.size() - n))
	var re := PackedFloat32Array()
	var im := PackedFloat32Array()
	re.resize(n)
	im.resize(n)
	for i in n:
		var v := buf[start + i] if start + i < buf.size() else 0.0
		re[i] = v * (0.5 - 0.5 * cos(TAU * i / (n - 1)))
	_fft(re, im)
	var mags := PackedFloat32Array()
	mags.resize(n / 2)
	var total := 0.0
	var cen := 0.0
	var band := 0.0
	for k in n / 2:
		var m := sqrt(re[k] * re[k] + im[k] * im[k])
		mags[k] = m
		var f := float(k) * sr / n
		total += m * m
		cen += f * m * m
		if f >= 1000.0 and f <= 3000.0:
			band += m * m
	var peaks: Array = []
	for k in range(2, n / 2 - 2):
		if mags[k] > mags[k - 1] and mags[k] >= mags[k + 1] and mags[k] > mags[k - 2] and mags[k] >= mags[k + 2]:
			peaks.append([mags[k], float(k) * sr / n])
	peaks.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	var top: Array = []
	var ref: float = peaks[0][0] if not peaks.is_empty() else 1.0
	for p in peaks.slice(0, 6):
		top.append("%.0fHz(%.0fdB)" % [p[1], linear_to_db(p[0] / ref)])
	return {&"centroid": cen / maxf(total, 1e-12), &"band": band / maxf(total, 1e-12), &"peaks": ", ".join(top)}


static func _fft(re: PackedFloat32Array, im: PackedFloat32Array) -> void:
	var n := re.size()
	var j := 0
	for i in range(1, n):
		var bit := n >> 1
		while j & bit:
			j ^= bit
			bit >>= 1
		j ^= bit
		if i < j:
			var tr := re[i]
			re[i] = re[j]
			re[j] = tr
			var ti := im[i]
			im[i] = im[j]
			im[j] = ti
	var size := 2
	while size <= n:
		var ang := -TAU / size
		for start in range(0, n, size):
			for k in size / 2:
				var wr := cos(ang * k)
				var wi := sin(ang * k)
				var a := start + k
				var b := a + size / 2
				var xr := re[b] * wr - im[b] * wi
				var xi := re[b] * wi + im[b] * wr
				re[b] = re[a] - xr
				im[b] = im[a] - xi
				re[a] += xr
				im[a] += xi
		size *= 2

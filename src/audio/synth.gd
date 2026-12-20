class_name SfxSynth
extends RefCounted
## Procedural sound recipes. Every sound is synthesised from oscillators, noise and filters at
## start-up; nothing is loaded from disk. All functions are pure and deterministic (seeded), so
## `build_bank()` is safe to run on a worker thread and gives identical output every launch.

const SR := 44100          ## one-shot effects
const MUSIC_SR := 32000    ## music instruments (mixed live by SfxMusic)
const WIND_SR := 16000     ## ambience (no high-frequency content worth the cost)
const PEAK := 0.89         ## -1 dBFS normalisation target

const PENTA_DEG := [0, 2, 4, 7, 9]


# =========================================================================== bank

## Returns { name: {sr: int, loop: bool, data: Array[PackedFloat32Array]} }, single-threaded.
static func build_bank() -> Dictionary:
	var list := jobs()
	var results: Array = []
	results.resize(list.size())
	for i in list.size():
		results[i] = run_job(list[i])
	return assemble(list, results)


## Independent generation jobs [name, sr, loop, count, seed, recipe]; run them in any order or
## in parallel with run_job(), then assemble(). Biggest first so parallel builds finish early.
static func jobs() -> Array:
	return [
		[&"wind", WIND_SR, true, 1, 2301, wind_loop],
		[&"honk", SR, false, 8, 101, honk],
		[&"fanfare", SR, false, 1, 2101, fanfare],
		[&"gust", WIND_SR, false, 3, 2201, gust],
		[&"reveal", SR, false, 1, 2001, reveal_sting],
		[&"grumble", SR, false, 3, 1501, grumble],
		[&"task_done", SR, false, 1, 1901, task_jingle],
		[&"bell", SR, false, 1, 801, bell],
		[&"radio", SR, false, 3, 901, radio],
		[&"flap", SR, false, 3, 401, flap],
		[&"step_snow", SR, false, 6, 201, step_snow],
		[&"step_ice", SR, false, 4, 301, step_ice],
		[&"pickup", SR, false, 2, 501, pickup],
		[&"drop", SR, false, 2, 601, drop],
		[&"plop", SR, false, 2, 701, plop],
		[&"sign", SR, false, 1, 1001, sign_flip],
		[&"gate", SR, false, 1, 1101, gate_creak],
		[&"knock", SR, false, 2, 1201, knock],
		[&"gasp", SR, false, 2, 1301, gasp],
		[&"hm", SR, false, 2, 1401, hm],
		[&"oof", SR, false, 2, 1601, oof],
		[&"hmph", SR, false, 1, 1701, hmph],
		[&"thud", SR, false, 2, 1801, thud],
		[&"chalk_rub", SR, false, 3, 2401, chalk_rub],
		[&"latch", SR, false, 2, 2501, latch],
		[&"cabbage_tumble", SR, false, 2, 2601, cabbage_tumble],
		[&"tray_clatter", SR, false, 3, 2701, tray_clatter],
		[&"pea_whistle", SR, false, 3, 2801, pea_whistle],
		[&"train_toot", SR, false, 2, 2901, train_toot],
		[&"train_depart", SR, false, 1, 3001, train_depart],
		[&"chuff", SR, false, 3, 3101, chuff],
		[&"splash", SR, false, 3, 3201, splash],
		[&"lever_clunk", SR, false, 2, 3301, lever_clunk],
		[&"flap_board", SR, false, 3, 3401, flap_board],
		[&"tuba_oom", SR, false, 1, 3501, tuba_oom],
		[&"tuba_pah", SR, false, 1, 3511, tuba_pah],
		[&"tuba_wrong", SR, false, 2, 3521, tuba_wrong],
		[&"tombola_rattle", SR, false, 2, 3601, tombola_rattle],
		[&"snip", SR, false, 2, 3701, snip],
		[&"firework", SR, false, 3, 3801, firework],
		[&"m_bell", MUSIC_SR, false, 1, 0, func(_s: int) -> PackedFloat32Array: return mallet(MUSIC_SR, 72, 1.3)],
		[&"m_pluck", MUSIC_SR, false, 1, 0, func(_s: int) -> PackedFloat32Array: return pluck(MUSIC_SR, 48, 1.1, 0.9965, 0.6)],
		[&"m_pizz", MUSIC_SR, false, 1, 0, func(_s: int) -> PackedFloat32Array: return pluck(MUSIC_SR, 72, 0.45, 0.982, 0.9)],
		[&"m_block", MUSIC_SR, false, 1, 0, func(_s: int) -> PackedFloat32Array: return woodblock(MUSIC_SR, 1150.0)],
	]


static func run_job(job: Array) -> Array:
	return _variants(job[3], job[4], job[5])


static func assemble(list: Array, results: Array) -> Dictionary:
	var bank := {}
	for i in list.size():
		var job: Array = list[i]
		bank[job[0]] = {sr = job[1], loop = job[2], data = results[i]}
	return bank


static func _variants(count: int, seed_base: int, recipe: Callable) -> Array:
	var out: Array = []
	for i in count:
		out.append(recipe.call(seed_base + i * 7919))
	return out


static func to_stream(buf: PackedFloat32Array, sr: int, loop := false) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(buf.size() * 2)
	for i in buf.size():
		bytes.encode_s16(i * 2, int(clampf(buf[i], -1.0, 1.0) * 32767.0))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = sr
	s.stereo = false
	s.data = bytes
	if loop:
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = 0
		s.loop_end = buf.size()
	return s


# =========================================================================== DSP helpers

## RBJ biquad, transposed direct form II.
class Biquad:
	var b0 := 1.0
	var b1 := 0.0
	var b2 := 0.0
	var a1 := 0.0
	var a2 := 0.0
	var z1 := 0.0
	var z2 := 0.0

	func bandpass(f: float, q: float, sr: float) -> Biquad:
		var w := TAU * clampf(f, 10.0, sr * 0.45) / sr
		var alpha := sin(w) / (2.0 * q)
		var a0 := 1.0 + alpha
		b0 = alpha / a0
		b1 = 0.0
		b2 = -alpha / a0
		a1 = -2.0 * cos(w) / a0
		a2 = (1.0 - alpha) / a0
		return self

	func lowpass(f: float, q: float, sr: float) -> Biquad:
		var w := TAU * clampf(f, 10.0, sr * 0.45) / sr
		var alpha := sin(w) / (2.0 * q)
		var c := cos(w)
		var a0 := 1.0 + alpha
		b0 = (1.0 - c) * 0.5 / a0
		b1 = (1.0 - c) / a0
		b2 = b0
		a1 = -2.0 * c / a0
		a2 = (1.0 - alpha) / a0
		return self

	func highpass(f: float, q: float, sr: float) -> Biquad:
		var w := TAU * clampf(f, 10.0, sr * 0.45) / sr
		var alpha := sin(w) / (2.0 * q)
		var c := cos(w)
		var a0 := 1.0 + alpha
		b0 = (1.0 + c) * 0.5 / a0
		b1 = -(1.0 + c) / a0
		b2 = b0
		a1 = -2.0 * c / a0
		a2 = (1.0 - alpha) / a0
		return self

	func process(x: float) -> float:
		var y := b0 * x + z1
		z1 = b1 * x - a1 * y + z2
		z2 = b2 * x - a2 * y
		return y


static func _blep(t: float, dt: float) -> float:
	if t < dt:
		t /= dt
		return t + t - t * t - 1.0
	if t > 1.0 - dt:
		t = (t - 1.0) / dt
		return t * t + t + t + 1.0
	return 0.0


static func _saw(phase: float, dt: float) -> float:
	return 2.0 * phase - 1.0 - _blep(phase, dt)


static func _pulse(phase: float, dt: float, pw: float) -> float:
	var v := 1.0 if phase < pw else -1.0
	return v + _blep(phase, dt) - _blep(fposmod(phase + 1.0 - pw, 1.0), dt)


static func _buf(seconds: float, sr: int) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(maxi(1, int(seconds * sr)))
	return b


static func _rng(seed: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = seed
	return r


static func midi_hz(m: float) -> float:
	return 440.0 * pow(2.0, (m - 69.0) / 12.0)


## Scales to `peak` and applies tiny fades so no sound starts or ends on a step.
static func finish(buf: PackedFloat32Array, sr: int, peak := PEAK, fade_in_ms := 1.0, fade_out_ms := 8.0) -> PackedFloat32Array:
	var hp := Biquad.new().highpass(30.0, 0.707, sr)
	for i in buf.size():
		buf[i] = hp.process(buf[i])
	var fi := maxi(1, int(fade_in_ms * 0.001 * sr))
	var fo := maxi(1, int(fade_out_ms * 0.001 * sr))
	var n := buf.size()
	for i in n:
		var e := 1.0
		if i < fi:
			e = float(i) / fi
		if i >= n - fo:
			e *= float(n - 1 - i) / fo
		buf[i] *= e
	var m := _peak(buf)
	var g := peak / m if m > 0.000001 else 0.0
	for i in n:
		buf[i] *= g
	return buf


static func _add(dst: PackedFloat32Array, src: PackedFloat32Array, offset: int, gain: float) -> void:
	for i in src.size():
		var j := offset + i
		if j >= dst.size():
			return
		if j >= 0:
			dst[j] += src[i] * gain


static func _peak(buf: PackedFloat32Array) -> float:
	var m := 0.0
	for v in buf:
		m = maxf(m, absf(v))
	return m


# =========================================================================== goose

## The honk: band-limited saw+pulse reed, period-doubling rasp, soft-clip brass, then a
## time-varying formant bank (open "aa" closing to "o" as the pitch drops: "hONK").
static func honk(seed: int) -> PackedFloat32Array:
	return honk_custom(seed, 1.0)


static func honk_custom(seed: int, pitch_mul: float) -> PackedFloat32Array:
	var r := _rng(seed)
	var dur := r.randf_range(0.27, 0.36)
	var buf := _buf(dur, SR)
	var n := buf.size()
	var f_start := r.randf_range(400.0, 470.0) * pitch_mul
	var f_peak := f_start * r.randf_range(1.12, 1.22)
	var f_end := f_peak * r.randf_range(0.55, 0.66)
	var drop_at := r.randf_range(0.55, 0.68)
	var vib_rate := r.randf_range(6.5, 9.0)
	var vib_depth := r.randf_range(0.008, 0.02)
	var rasp := r.randf_range(0.12, 0.3)
	var fscale := r.randf_range(0.94, 1.06)
	var crack := r.randf() < 0.3
	var pw := r.randf_range(0.24, 0.33)
	var f1 := Biquad.new()
	var f2 := Biquad.new()
	var f3 := Biquad.new()
	var f4 := Biquad.new()
	var breath := Biquad.new().highpass(1800.0, 0.7, SR)
	var phase := 0.0
	var cycle := 0
	var jitter := 0.0
	for i in n:
		var t := float(i) / SR
		var u := float(i) / n
		var f: float
		if u < 0.1:
			f = lerpf(f_start, f_peak, smoothstep(0.0, 1.0, u / 0.1))
		elif u < drop_at:
			f = lerpf(f_peak, f_peak * 0.96, (u - 0.1) / (drop_at - 0.1))
		else:
			var k := (u - drop_at) / (1.0 - drop_at)
			f = lerpf(f_peak * 0.96, f_end, k * k)
		if crack:
			f *= 1.0 + 0.45 * smoothstep(0.76, 0.775, u) * (1.0 - smoothstep(0.84, 0.855, u))
		jitter = clampf(jitter * 0.995 + r.randf_range(-1.0, 1.0) * 0.0015, -0.02, 0.02)
		f *= 1.0 + vib_depth * sin(TAU * vib_rate * t) * minf(1.0, u * 4.0) + jitter
		var dt := f / SR
		phase += dt
		if phase >= 1.0:
			phase -= 1.0
			cycle += 1
		var src := 0.55 * _saw(phase, dt) + 0.45 * _pulse(phase, dt, pw)
		if cycle % 2 == 1:
			src *= 1.0 - rasp
		src = tanh(1.8 * src)
		if i % 32 == 0:
			var close := smoothstep(drop_at - 0.1, 1.0, u)
			f1.bandpass(800.0 * (1.0 - 0.35 * close) * fscale, 4.0, SR)
			f2.bandpass(1400.0 * (1.0 - 0.2 * close) * fscale, 6.0, SR)
			f3.bandpass(2700.0 * fscale, 8.0, SR)
			f4.bandpass(3700.0 * fscale, 9.0, SR)
		var y := f1.process(src) * 0.6 + f2.process(src) + f3.process(src) * 0.8 + f4.process(src) * 0.35 + src * 0.05
		var b := breath.process(r.randf_range(-1.0, 1.0)) * exp(-t / 0.03) * 0.35
		var env := minf(1.0, t / 0.012) * (1.0 + 0.15 * sin(PI * minf(1.0, u / 0.3)))
		if u > 0.75:
			env *= pow(1.0 - (u - 0.75) / 0.25, 1.5)
		buf[i] = (y + b) * env
	return finish(buf, SR)


## Soft snow crunch: a low foot thump plus a cluster of filtered noise grains.
static func step_snow(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var buf := _buf(r.randf_range(0.10, 0.13), SR)
	var n := buf.size()
	var grains := PackedFloat32Array()
	grains.resize(n)
	for g in r.randi_range(7, 13):
		var start := int(r.randf_range(0.0, 0.07) * SR)
		var glen := int(r.randf_range(0.002, 0.006) * SR)
		var amp := r.randf_range(0.3, 1.0)
		for k in glen:
			if start + k < n:
				grains[start + k] += r.randf_range(-1.0, 1.0) * amp * (1.0 - float(k) / glen)
	var bp := Biquad.new().bandpass(r.randf_range(2200.0, 3200.0), 0.8, SR)
	var lp := Biquad.new().lowpass(6500.0, 0.7, SR)
	var f0 := r.randf_range(85.0, 105.0)
	var ph := 0.0
	for i in n:
		var t := float(i) / SR
		var crunch := lp.process(bp.process(grains[i])) * (1.0 - float(i) / n)
		ph += lerpf(f0, f0 * 0.65, minf(1.0, t / 0.05)) / SR
		var thump := sin(TAU * ph) * exp(-t / 0.022) * minf(1.0, t / 0.002)
		buf[i] = crunch * 0.9 + thump * 0.55
	return finish(buf, SR)


## Lighter tap on ice: a resonant ping and a small webbed slap.
static func step_ice(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var buf := _buf(0.085, SR)
	var res := Biquad.new().bandpass(r.randf_range(1800.0, 2500.0), 14.0, SR)
	var res2 := Biquad.new().bandpass(r.randf_range(3900.0, 4600.0), 10.0, SR)
	var slap := Biquad.new().lowpass(1300.0, 0.7, SR)
	for i in buf.size():
		var t := float(i) / SR
		var exc := r.randf_range(-1.0, 1.0) if i < int(0.0015 * SR) else 0.0
		var ping := res.process(exc * 6.0) + res2.process(exc * 3.0) * 0.5
		var s := slap.process(r.randf_range(-1.0, 1.0)) * exp(-t / 0.008)
		buf[i] = ping + s * 0.45
	return finish(buf, SR)


## Wing flap: three swept-noise beats, each quieter, with feather rustle.
static func flap(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var buf := _buf(0.6, SR)
	var beat_gap := r.randf_range(0.15, 0.19)
	for b in 3:
		var t0 := b * beat_gap
		var amp := 1.0 - 0.25 * b
		var bp := Biquad.new()
		var lp := Biquad.new().lowpass(4000.0, 0.7, SR)
		var len_s := int(0.2 * SR)
		var off := int(t0 * SR)
		for k in len_s:
			var j := off + k
			if j >= buf.size():
				break
			var t := float(k) / SR
			if k % 32 == 0:
				bp.bandpass(lerpf(450.0, 1500.0, minf(1.0, t / 0.12)), 1.2, SR)
			var env := minf(1.0, t / 0.03) * exp(-maxf(0.0, t - 0.03) / 0.05)
			var rustle := 0.0
			if r.randf() < 0.02:
				rustle = r.randf_range(-1.0, 1.0)
			buf[j] += (bp.process(r.randf_range(-1.0, 1.0)) * 1.6 + lp.process(rustle) * 0.4) * env * amp
	return finish(buf, SR)


# =========================================================================== items

## Beak pluck: a click and an upward blip.
static func pickup(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var buf := _buf(0.15, SR)
	var fa := r.randf_range(480.0, 560.0)
	var fb := fa * r.randf_range(1.8, 2.0)
	var ph := 0.0
	var click := Biquad.new().bandpass(3000.0, 1.5, SR)
	for i in buf.size():
		var t := float(i) / SR
		var f := lerpf(fa, fb, smoothstep(0.0, 1.0, t / 0.07))
		ph += f / SR
		var tone := sin(TAU * ph) + 0.25 * sin(TAU * ph * 2.0)
		var env := minf(1.0, t / 0.004) * exp(-t / 0.045)
		var c := click.process(r.randf_range(-1.0, 1.0)) * exp(-t / 0.003)
		buf[i] = tone * env * 0.8 + c * 0.8
	return finish(buf, SR)


## Drop: downward blip plus a soft thud into snow.
static func drop(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var buf := _buf(0.26, SR)
	var fa := r.randf_range(650.0, 760.0)
	var ph := 0.0
	var ph2 := 0.0
	var puff := Biquad.new().lowpass(1800.0, 0.7, SR)
	for i in buf.size():
		var t := float(i) / SR
		ph += lerpf(fa, fa * 0.5, minf(1.0, t / 0.09)) / SR
		var blip := sin(TAU * ph) * minf(1.0, t / 0.004) * exp(-t / 0.05)
		var td := maxf(0.0, t - 0.06)
		ph2 += lerpf(115.0, 70.0, minf(1.0, td / 0.08)) / SR if t >= 0.06 else 0.0
		var thud := sin(TAU * ph2) * (exp(-td / 0.06) if t >= 0.06 else 0.0)
		var p := puff.process(r.randf_range(-1.0, 1.0)) * (exp(-td / 0.05) * minf(1.0, td / 0.004) if t >= 0.06 else 0.0)
		buf[i] = blip * 0.55 + thud * 0.7 + p * 0.5
	return finish(buf, SR)


## Something dropped down the fishing hole: rising bubble "bloop", splash, trailing bubbles.
static func plop(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var buf := _buf(0.65, SR)
	_add(buf, _bubble(r.randf_range(320.0, 380.0), 3.2, 0.09), 0, 1.0)
	var splash := Biquad.new().bandpass(1600.0, 0.6, SR)
	for i in int(0.35 * SR):
		var t := float(i) / SR
		buf[i] += splash.process(r.randf_range(-1.0, 1.0)) * minf(1.0, t / 0.006) * exp(-t / 0.08) * 0.6
	for k in 3:
		var at := int(r.randf_range(0.14, 0.45) * SR)
		_add(buf, _bubble(r.randf_range(700.0, 1100.0), 1.8, 0.03), at, r.randf_range(0.2, 0.4))
	return finish(buf, SR)


static func _bubble(f0: float, rise: float, length: float) -> PackedFloat32Array:
	var b := _buf(length + 0.04, SR)
	var ph := 0.0
	for i in b.size():
		var t := float(i) / SR
		ph += f0 * pow(rise, minf(1.0, t / length)) / SR
		b[i] = sin(TAU * ph) * minf(1.0, t / 0.002) * exp(-t / (length * 0.6))
	return b


## Service bell: slightly inharmonic partials with long decays and a strike click.
static func bell(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var buf := _buf(1.6, SR)
	var base := 1568.0
	var ratios := [1.0, 1.003, 2.32, 4.25, 6.63]
	var amps := [0.7, 0.35, 0.45, 0.22, 0.1]
	var decays := [1.2, 1.4, 0.6, 0.3, 0.15]
	var click := Biquad.new().bandpass(5000.0, 2.0, SR)
	for i in buf.size():
		var t := float(i) / SR
		var s := 0.0
		for p in ratios.size():
			s += sin(TAU * base * float(ratios[p]) * t) * float(amps[p]) * exp(-t / float(decays[p]))
		s *= minf(1.0, t / 0.0015)
		s += click.process(r.randf_range(-1.0, 1.0)) * exp(-t / 0.002) * 0.6
		buf[i] = s
	return finish(buf, SR, 0.8)


## Radio: tuning static with a heterodyne whistle, then a two-tone station blip.
static func radio(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var buf := _buf(0.72, SR)
	var spk := Biquad.new().bandpass(1300.0, 0.9, SR)
	var hiss := Biquad.new().bandpass(2400.0, 0.8, SR)
	var whistle_a := r.randf_range(2000.0, 2600.0)
	var tone_a := r.randf_range(760.0, 1000.0)
	var tone_b: float = tone_a * [1.25, 1.5, 0.75][r.randi_range(0, 2)]
	var ph := 0.0
	var gate := 1.0
	for i in buf.size():
		var t := float(i) / SR
		if i % 220 == 0:
			gate = r.randf_range(0.3, 1.0)
		var s := 0.0
		if t < 0.27:
			var e := minf(1.0, t / 0.01) * (1.0 - smoothstep(0.2, 0.27, t))
			ph += lerpf(whistle_a, 900.0, t / 0.27) / SR
			s = hiss.process(r.randf_range(-1.0, 1.0)) * gate * e * 0.9 + sin(TAU * ph) * e * 0.25
		else:
			var tt := t - 0.3
			var f := 0.0
			if tt >= 0.0 and tt < 0.07:
				f = tone_a
			elif tt >= 0.1 and tt < 0.19:
				f = tone_b
			if f > 0.0:
				var local := tt if tt < 0.07 else tt - 0.1
				var e2 := minf(1.0, local / 0.004) * minf(1.0, (0.07 - local if tt < 0.07 else 0.09 - local) / 0.006)
				s = _pulse(fposmod(f * t, 1.0), f / SR, 0.5) * e2 * 0.6
			s += r.randf_range(-1.0, 1.0) * 0.03 * (1.0 - smoothstep(0.3, 0.7, t))
		buf[i] = spk.process(s) * 1.5 + s * 0.15
	return finish(buf, SR)


## Wooden sign flip: clack, swish, clack.
static func sign_flip(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var buf := _buf(0.42, SR)
	_add(buf, _wood(r, 430.0, 1150.0), 0, 0.7)
	var sw := Biquad.new()
	for i in range(int(0.04 * SR), int(0.22 * SR)):
		var t := float(i) / SR - 0.04
		if i % 32 == 0:
			sw.bandpass(lerpf(900.0, 2200.0, t / 0.18), 1.3, SR)
		buf[i] += sw.process(r.randf_range(-1.0, 1.0)) * sin(PI * t / 0.18) * 0.35
	_add(buf, _wood(r, 380.0, 980.0), int(0.22 * SR), 1.0)
	return finish(buf, SR)


static func _wood(r: RandomNumberGenerator, fa: float, fb: float) -> PackedFloat32Array:
	var b := _buf(0.12, SR)
	var ra := Biquad.new().bandpass(fa, 12.0, SR)
	var rb := Biquad.new().bandpass(fb, 10.0, SR)
	for i in b.size():
		var exc := r.randf_range(-1.0, 1.0) * exp(-float(i) / (0.0012 * SR))
		b[i] = ra.process(exc * 4.0) + rb.process(exc * 3.0) * 0.6 + exc * 0.2
	return b


## Generic interact: a single wooden knock.
static func knock(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var buf := _buf(0.14, SR)
	_add(buf, _wood(r, r.randf_range(380.0, 460.0), r.randf_range(1000.0, 1200.0)), 0, 1.0)
	return finish(buf, SR)


## Gate: stick-slip creak (jittery impulse train through wood resonances) and a latch clack.
static func gate_creak(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var buf := _buf(0.8, SR)
	var r1 := Biquad.new().bandpass(900.0, 8.0, SR)
	var r2 := Biquad.new().bandpass(1850.0, 9.0, SR)
	var r3 := Biquad.new().bandpass(3100.0, 10.0, SR)
	var next := 0.0
	for i in int(0.6 * SR):
		var t := float(i) / SR
		var exc := 0.0
		if t >= next:
			var rate := 95.0 + 70.0 * sin(PI * t / 0.6) + r.randf_range(-12.0, 12.0)
			next = t + 1.0 / rate
			exc = r.randf_range(0.6, 1.0)
		var env := minf(1.0, t / 0.04) * (1.0 - smoothstep(0.45, 0.6, t))
		buf[i] = (r1.process(exc) + r2.process(exc) * 0.7 + r3.process(exc) * 0.4) * env * 3.0
	_add(buf, _wood(r, 520.0, 1400.0), int(0.62 * SR), 0.6)
	return finish(buf, SR)


## Chalk rubbed off a board: three dry scrubbing strokes of gritty band-passed noise.
static func chalk_rub(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var buf := _buf(0.5, SR)
	var strokes := 3
	var len_s := 0.14
	var gap := 0.16
	for s in strokes:
		var off := int((s * gap + r.randf_range(0.0, 0.01)) * SR)
		var bp := Biquad.new().bandpass(r.randf_range(2800.0, 4200.0), 0.9, SR)
		var lo := Biquad.new().bandpass(r.randf_range(900.0, 1300.0), 1.0, SR)
		var amp := r.randf_range(0.8, 1.0)
		for k in int(len_s * SR):
			if off + k >= buf.size():
				break
			var t := float(k) / SR
			var u := t / len_s
			var grit := r.randf_range(-1.0, 1.0) * (1.0 if r.randf() < 0.4 else 0.2)
			var env := sin(PI * u) * (0.7 + 0.3 * sin(TAU * 55.0 * t))
			buf[off + k] += (bp.process(grit) + lo.process(grit) * 0.4) * env * amp
	return finish(buf, SR, 0.8)


## Lifting a wooden latch bar out of an iron catch: low wooden clunk, then a short metal rattle.
static func latch(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var buf := _buf(0.4, SR)
	_add(buf, _wood(r, r.randf_range(200.0, 260.0), r.randf_range(620.0, 760.0)), 0, 1.2)
	for k in 4:
		var at := int((0.07 + k * r.randf_range(0.03, 0.045)) * SR)
		var f := r.randf_range(2600.0, 4200.0)
		var ring := Biquad.new().bandpass(f, 25.0, SR)
		var tick := _buf(0.09, SR)
		for i in tick.size():
			var exc := r.randf_range(-1.0, 1.0) if i < int(0.0008 * SR) else 0.0
			tick[i] = ring.process(exc * 6.0) * exp(-float(i) / (0.02 * SR))
		_add(buf, tick, at, 0.6 * pow(0.75, k))
	return finish(buf, SR)


## Five cabbages tumbling off a tray: soft leafy thuds staggered over about 0.8 s.
static func cabbage_tumble(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var buf := _buf(0.9, SR)
	var hits := r.randi_range(5, 6)
	for h in hits:
		var at := int((0.02 + float(h) / hits * 0.65 + r.randf_range(0.0, 0.05)) * SR)
		var f0 := r.randf_range(80.0, 140.0)
		var lp := Biquad.new().lowpass(r.randf_range(900.0, 1500.0), 0.7, SR)
		var leaf := Biquad.new().bandpass(r.randf_range(2500.0, 3500.0), 1.0, SR)
		var one := _buf(0.16, SR)
		var ph := 0.0
		for i in one.size():
			var t := float(i) / SR
			ph += lerpf(f0, f0 * 0.6, minf(1.0, t / 0.06)) / SR
			var body := sin(TAU * ph) * exp(-t / 0.035)
			var rustle := (lp.process(r.randf_range(-1.0, 1.0)) * 0.6 + leaf.process(r.randf_range(-1.0, 1.0)) * 0.25) * exp(-t / 0.03)
			one[i] = (body + rustle) * minf(1.0, t / 0.002)
		_add(buf, one, at, r.randf_range(0.5, 1.0))
	return finish(buf, SR)


## Metal baking tray hitting cobbles: bright inharmonic crash, then a few shrinking bounces.
static func tray_clatter(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var buf := _buf(0.75, SR)
	var base := r.randf_range(900.0, 1150.0)
	var ratios := [1.0, 1.59, 2.14, 2.65, 3.51]
	var amps := [0.6, 0.5, 0.4, 0.3, 0.2]
	var at := 0.0
	var amp := 1.0
	var gap := 0.13
	for b in 4:
		var click := Biquad.new().bandpass(4500.0, 1.2, SR)
		var one := _buf(0.3, SR)
		var detune := r.randf_range(0.97, 1.03)
		for i in one.size():
			var t := float(i) / SR
			var s := 0.0
			for p in ratios.size():
				s += sin(TAU * base * detune * float(ratios[p]) * t) * float(amps[p]) * exp(-t / (0.09 - 0.012 * p))
			s *= minf(1.0, t / 0.001)
			s += click.process(r.randf_range(-1.0, 1.0)) * exp(-t / 0.012) * 0.9
			one[i] = s
		_add(buf, one, int(at * SR), amp)
		at += gap
		gap *= 0.6
		amp *= 0.55
	return finish(buf, SR)


# =========================================================================== station

## Pea whistle: a pure, bright tone (about 2.9 kHz) with a fast warble from the pea, plus breath.
static func pea_whistle(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var dur := 0.55
	var buf := _buf(dur, SR)
	var f0 := r.randf_range(2750.0, 3050.0)
	var warble := r.randf_range(26.0, 32.0)
	var breath := Biquad.new().bandpass(f0, 3.0, SR)
	var ph := 0.0
	for i in buf.size():
		var t := float(i) / SR
		var f := f0 * (1.0 + 0.045 * sin(TAU * warble * t)) * (1.0 + 0.03 * minf(1.0, t / 0.05))
		ph += f / SR
		var env := minf(1.0, t / 0.02) * (1.0 - smoothstep(dur - 0.12, dur, t))
		var trill := 0.65 + 0.35 * signf(sin(TAU * warble * t))
		buf[i] = (sin(TAU * ph) * 0.7 + sin(TAU * ph * 2.0) * 0.12 + breath.process(r.randf_range(-1.0, 1.0)) * 0.5) * env * trill
	return finish(buf, SR)


## Steam whistle: a detuned minor-third chord of band-limited pulses, softly low-passed, with a
## hiss of steam under the attack and a slight pitch bend up as the pressure arrives.
static func _steam_toot(r: RandomNumberGenerator, dur: float, base: float, hold: float) -> PackedFloat32Array:
	var buf := _buf(dur, SR)
	var lp := Biquad.new().lowpass(2200.0, 0.8, SR)
	var hiss := Biquad.new().bandpass(5200.0, 0.7, SR)
	var phs := [0.0, 0.0, 0.0]
	var ratios := [1.0, 1.19, 1.5]
	var detune := [1.0, 1.004, 0.997]
	for i in buf.size():
		var t := float(i) / SR
		var bend := 1.0 - 0.06 * exp(-t / 0.05)
		var s := 0.0
		for k in 3:
			var f: float = base * float(ratios[k]) * float(detune[k]) * bend * (1.0 + 0.004 * sin(TAU * 5.5 * t))
			phs[k] += f / SR
			s += _pulse(fposmod(phs[k], 1.0), f / SR, 0.35) * (0.5 if k < 2 else 0.35)
		var env := minf(1.0, t / 0.03) * (1.0 - smoothstep(hold, dur, t))
		var steam := hiss.process(r.randf_range(-1.0, 1.0)) * (exp(-t / 0.15) * 0.5 + 0.08)
		buf[i] = (lp.process(s) * 0.8 + steam) * env
	return buf


## Short toot with a puff of steam at the end.
static func train_toot(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var buf := _steam_toot(r, 0.8, r.randf_range(300.0, 330.0), 0.36)
	_add(buf, chuff_raw(r, 0.0), int(0.38 * SR), 0.7)
	return finish(buf, SR, 0.85, 3.0, 30.0)


## Longer, lower toot for the departure (under a second); the chuffs are scheduled by Sfx.
static func train_depart(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var buf := _steam_toot(r, 0.95, 262.0, 0.7)
	return finish(buf, SR, 0.85, 3.0, 40.0)


static func chuff_raw(r: RandomNumberGenerator, thump: float) -> PackedFloat32Array:
	var buf := _buf(0.2, SR)
	var lp := Biquad.new().lowpass(r.randf_range(1100.0, 1500.0), 0.7, SR)
	var hi := Biquad.new().bandpass(3800.0, 0.8, SR)
	for i in buf.size():
		var t := float(i) / SR
		var n := r.randf_range(-1.0, 1.0)
		var body := lp.process(n) * exp(-t / 0.05) + hi.process(n) * exp(-t / 0.03) * 0.35
		buf[i] = (body + sin(TAU * 62.0 * t) * exp(-t / 0.04) * thump) * minf(1.0, t / 0.004)
	return buf


## One steam-engine chuff: a breathy burst with a low thump.
static func chuff(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	return finish(chuff_raw(r, 0.6), SR, 0.8, 2.0, 20.0)


## Water thrown over someone: a slap of noise, then a swirling, bubbling slosh and drips.
static func splash(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var buf := _buf(0.75, SR)
	var bp := Biquad.new().bandpass(1800.0, 0.6, SR)
	var hi := Biquad.new().bandpass(5000.0, 0.7, SR)
	for i in buf.size():
		var t := float(i) / SR
		var n := r.randf_range(-1.0, 1.0)
		var slap := (bp.process(n) * 0.9 + hi.process(n) * 0.4) * exp(-t / 0.07)
		var swirl := bp.process(n) * 0.18 * (0.5 + 0.5 * sin(TAU * 7.0 * t)) * exp(-t / 0.3)
		buf[i] = (slap + swirl) * minf(1.0, t / 0.002)
	for b in r.randi_range(4, 6):
		_add(buf, _bubble(r.randf_range(350.0, 900.0), r.randf_range(1.5, 3.0), r.randf_range(0.06, 0.12)),
			int(r.randf_range(0.08, 0.6) * SR), r.randf_range(0.2, 0.45))
	return finish(buf, SR)


## Heavy signal lever thrown: iron clunk with a low thump, then a short wire rattle.
static func lever_clunk(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var buf := _buf(0.55, SR)
	_add(buf, _wood(r, r.randf_range(110.0, 150.0), r.randf_range(380.0, 480.0)), 0, 1.3)
	var ring := Biquad.new().bandpass(r.randf_range(1500.0, 1900.0), 14.0, SR)
	for i in int(0.12 * SR):
		var t := float(i) / SR
		buf[i] += ring.process(r.randf_range(-1.0, 1.0) * 5.0) * exp(-t / 0.04) * 0.5
	# wire rattle: a run of fine ticks through a thin resonance
	for k in 7:
		var at := int((0.1 + k * r.randf_range(0.028, 0.04)) * SR)
		var wire := Biquad.new().bandpass(r.randf_range(3200.0, 5200.0), 20.0, SR)
		var tick := _buf(0.06, SR)
		for i in tick.size():
			var exc := r.randf_range(-1.0, 1.0) if i < int(0.0006 * SR) else 0.0
			tick[i] = wire.process(exc * 6.0) * exp(-float(i) / (0.015 * SR))
		_add(buf, tick, at, 0.45 * pow(0.85, k))
	return finish(buf, SR)


## Split-flap departures board: a rapid cascade of dry clicks that thins out.
static func flap_board(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var buf := _buf(0.7, SR)
	var t_at := 0.0
	var gap := 0.012
	var n := r.randi_range(26, 32)
	for k in n:
		var f := r.randf_range(1800.0, 3200.0)
		var ring := Biquad.new().bandpass(f, 6.0, SR)
		var click := _buf(0.025, SR)
		for i in click.size():
			var exc := r.randf_range(-1.0, 1.0) if i < int(0.0005 * SR) else 0.0
			click[i] = ring.process(exc * 5.0) * exp(-float(i) / (0.005 * SR))
		_add(buf, click, int(t_at * SR), r.randf_range(0.4, 1.0))
		t_at += gap + r.randf_range(0.0, 0.012)
		gap *= 1.035
	# final settling clack
	_add(buf, _wood(r, 600.0, 1500.0), int(minf(t_at + 0.04, 0.55) * SR), 0.5)
	return finish(buf, SR)
# =========================================================================== the fête

## Tuba "oom": a low, round brass note with its octave so it carries on small speakers.
static func tuba_oom(_seed: int) -> PackedFloat32Array:
	var buf := _buf(0.42, SR)
	_add(buf, brass(SR, 34, 0.3), 0, 0.8)
	_add(buf, brass(SR, 46, 0.3), 0, 0.45)
	return finish(buf, SR, 0.8)


## Tuba "pah": the higher, shorter half of the oom-pah.
static func tuba_pah(_seed: int) -> PackedFloat32Array:
	var buf := _buf(0.3, SR)
	_add(buf, brass(SR, 41, 0.18), 0, 0.8)
	_add(buf, brass(SR, 53, 0.18), 0, 0.4)
	return finish(buf, SR, 0.75)


## A wrong note: the tuba lurches flat and splits into a rude, wobbling blat.
static func tuba_wrong(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var buf := _buf(0.85, SR)
	var lp := Biquad.new()
	var p1 := 0.0
	var p2 := 0.3
	var wob := r.randf_range(6.0, 8.0)
	for i in buf.size():
		var t := float(i) / SR
		var m := lerpf(44.0, 37.5, smoothstep(0.04, 0.5, t)) + 0.6 * sin(TAU * wob * t)
		var d1 := midi_hz(m) / SR
		var d2 := midi_hz(m + 0.7) / SR  # sour: most of a semitone apart
		p1 = fposmod(p1 + d1, 1.0)
		p2 = fposmod(p2 + d2, 1.0)
		var s := _pulse(p1, d1, 0.32) * 0.55 + _saw(p2, d2) * 0.55
		s *= 1.0 + 0.6 * sin(PI * p1)  # a growl at half the pitch
		if i % 16 == 0:
			lp.lowpass(lerpf(1400.0, 600.0, minf(1.0, t / 0.6)), 1.6, SR)
		var env := minf(1.0, t / 0.02) * clampf((0.85 - t) / 0.25, 0.0, 1.0)
		buf[i] = lp.process(s) * env
	return finish(buf, SR, 0.85)


## The tombola drum spun: tickets and balls rattling round, slowing down.
static func tombola_rattle(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var buf := _buf(0.95, SR)
	var t := 0.0
	var gap := 0.025
	while t < 0.85:
		_add(buf, _wood(r, r.randf_range(700.0, 1100.0), r.randf_range(1800.0, 2600.0)), int(t * SR),
			r.randf_range(0.3, 0.7) * (1.0 - t))
		t += gap * r.randf_range(0.6, 1.4)
		gap *= 1.06
	return finish(buf, SR, 0.8)


## Big scissors through a ribbon: two bright metal snips.
static func snip(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var buf := _buf(0.4, SR)
	for k in 2:
		var at := int((0.02 + k * 0.16) * SR)
		var ring := Biquad.new().bandpass(r.randf_range(4200.0, 5600.0), 14.0, SR)
		var hiss := Biquad.new().bandpass(r.randf_range(7000.0, 9000.0), 1.5, SR)
		var one := _buf(0.12, SR)
		for i in one.size():
			var tt := float(i) / SR
			var n := r.randf_range(-1.0, 1.0)
			one[i] = ring.process(n * exp(-tt / 0.004) * 6.0) * exp(-tt / 0.05) + hiss.process(n) * exp(-tt / 0.02) * 0.5
		_add(buf, one, at, 0.8 if k == 0 else 1.0)
	return finish(buf, SR, 0.75)


## A distant firework: a soft thump, then a crackle of sparks.
static func firework(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var buf := _buf(1.3, SR)
	var lp := Biquad.new().lowpass(900.0, 0.7, SR)
	var ph := 0.0
	for i in int(0.4 * SR):
		var tt := float(i) / SR
		ph += lerpf(90.0, 45.0, minf(1.0, tt / 0.2)) / SR
		buf[i] += (sin(TAU * ph) * 0.8 + lp.process(r.randf_range(-1.0, 1.0)) * 0.5) \
				* minf(1.0, tt / 0.004) * exp(-tt / 0.12)
	for k in r.randi_range(22, 32):
		var at := r.randf_range(0.15, 1.15)
		var tick := Biquad.new().bandpass(r.randf_range(2500.0, 6000.0), 3.0, SR)
		var one := _buf(0.02, SR)
		for i in one.size():
			one[i] = tick.process(r.randf_range(-1.0, 1.0)) * exp(-float(i) / (0.003 * SR)) * 3.0
		_add(buf, one, int(at * SR), r.randf_range(0.15, 0.45) * (1.2 - at * 0.6))
	return finish(buf, SR, 0.8)


# =========================================================================== villagers

## Wordless cartoon voice: saw+sine glottal source with breath noise, through a vowel filter
## bank gliding from vowel `va` to `vb` (formants F1..F3), pitch gliding f0a -> f0b.
static func _voice(r: RandomNumberGenerator, dur: float, f0a: float, f0b: float, va: Vector3, vb: Vector3,
		breath: float, roll_hz := 0.0, attack := 0.015, release := 0.06) -> PackedFloat32Array:
	var buf := _buf(dur, SR)
	var n := buf.size()
	var fa := Biquad.new()
	var fb := Biquad.new()
	var fc := Biquad.new()
	var nb := Biquad.new().bandpass(1800.0, 0.6, SR)
	var ph := 0.0
	var wob := 0.0
	for i in n:
		var t := float(i) / SR
		var u := float(i) / n
		wob = clampf(wob * 0.997 + r.randf_range(-1.0, 1.0) * 0.002, -0.03, 0.03)
		var f := lerpf(f0a, f0b, smoothstep(0.0, 1.0, u)) * (1.0 + wob)
		var dt := f / SR
		ph = fposmod(ph + dt, 1.0)
		var src := (_saw(ph, dt) * 0.6 + sin(TAU * ph) * 0.4) * (1.0 - breath) + nb.process(r.randf_range(-1.0, 1.0)) * breath * 2.0
		if i % 32 == 0:
			var v := va.lerp(vb, smoothstep(0.0, 1.0, u))
			fa.bandpass(v.x, 5.0, SR)
			fb.bandpass(v.y, 7.0, SR)
			fc.bandpass(v.z, 9.0, SR)
		var y := fa.process(src) + fb.process(src) * 0.7 + fc.process(src) * 0.35 + src * 0.05
		var env := minf(1.0, t / attack) * minf(1.0, (dur - t) / release)
		if roll_hz > 0.0:
			env *= 0.55 + 0.45 * sin(TAU * roll_hz * t)
		buf[i] = y * env
	return buf


const V_A := Vector3(800.0, 1250.0, 2550.0)
const V_O := Vector3(480.0, 850.0, 2450.0)
const V_U := Vector3(340.0, 720.0, 2350.0)
const V_M := Vector3(260.0, 1900.0, 2600.0)
const V_E := Vector3(550.0, 1800.0, 2600.0)


## Startled gasp: short, breathy, rising "hah!".
static func gasp(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var b := _voice(r, r.randf_range(0.24, 0.3), 230.0, r.randf_range(340.0, 380.0), V_A, V_O, 0.55, 0.0, 0.012, 0.03)
	return finish(b, SR)


## Noticing: nasal "hm?" rising.
static func hm(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var b := _voice(r, r.randf_range(0.3, 0.36), 195.0, r.randf_range(245.0, 270.0), V_M, V_E, 0.08, 0.0, 0.03, 0.08)
	return finish(b, SR)


## Chasing: a run of low muttered syllables, some with a rolled "rr".
static func grumble(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var syl := r.randi_range(4, 5)
	var buf := _buf(syl * 0.2 + 0.1, SR)
	var at := 0
	for s in syl:
		var d := r.randf_range(0.11, 0.18)
		var f := r.randf_range(150.0, 190.0)
		var va: Vector3 = [V_O, V_U, V_A, V_M][r.randi_range(0, 3)]
		var vb: Vector3 = [V_O, V_U, V_M][r.randi_range(0, 2)]
		var roll := 27.0 if r.randf() < 0.4 else 0.0
		var b := _voice(r, d, f * r.randf_range(1.0, 1.15), f * r.randf_range(0.85, 1.0), va, vb, 0.15, roll, 0.012, 0.03)
		_add(buf, b, at, r.randf_range(0.7, 1.0))
		at += int((d + r.randf_range(0.02, 0.05)) * SR)
	return finish(buf, SR)


## Falling over: descending "oof".
static func oof(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var b := _voice(r, r.randf_range(0.2, 0.26), 240.0, 140.0, V_U, V_U, 0.3, 0.0, 0.008, 0.05)
	return finish(b, SR)


## Getting up: short nasal "hmph" with a breathy tail.
static func hmph(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var buf := _buf(0.28, SR)
	_add(buf, _voice(r, 0.17, 215.0, 175.0, V_M, V_M, 0.2, 0.0, 0.01, 0.03), 0, 1.0)
	var hp := Biquad.new().bandpass(2500.0, 1.0, SR)
	for i in range(int(0.16 * SR), buf.size()):
		var t := float(i) / SR - 0.16
		buf[i] += hp.process(r.randf_range(-1.0, 1.0)) * exp(-t / 0.03) * minf(1.0, t / 0.003) * 0.5
	return finish(buf, SR)


## Body hitting snow: deep thump plus a big crunch.
static func thud(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var buf := _buf(0.45, SR)
	var ph := 0.0
	var lp := Biquad.new().lowpass(2200.0, 0.7, SR)
	for i in buf.size():
		var t := float(i) / SR
		ph += lerpf(78.0, 42.0, minf(1.0, t / 0.15)) / SR
		var th := sin(TAU * ph) * minf(1.0, t / 0.003) * exp(-t / 0.12)
		var cr := lp.process(r.randf_range(-1.0, 1.0)) * minf(1.0, t / 0.004) * exp(-t / 0.09)
		buf[i] = th + cr * 0.6
	_add(buf, step_snow(seed + 3), int(0.02 * SR), 0.5)
	return finish(buf, SR)


# =========================================================================== stingers

## Additive mallet/celesta tone.
static func mallet(sr: int, midi: float, dur: float) -> PackedFloat32Array:
	var buf := _buf(dur, sr)
	var f := midi_hz(midi)
	for i in buf.size():
		var t := float(i) / sr
		var s := sin(TAU * f * t) * exp(-t / (dur * 0.38))
		s += sin(TAU * f * 2.0 * t) * 0.22 * exp(-t / (dur * 0.18))
		s += sin(TAU * f * 4.0 * t) * 0.12 * exp(-t / 0.12)
		s += sin(TAU * f * 6.27 * t) * 0.06 * exp(-t / 0.05)
		buf[i] = s * minf(1.0, t / 0.002)
	return finish(buf, sr, 0.8, 0.5, 30.0)


## Karplus-Strong plucked string.
static func pluck(sr: int, midi: float, dur: float, decay: float, bright: float) -> PackedFloat32Array:
	var r := _rng(int(midi * 131.0) + int(dur * 1000.0))
	var buf := _buf(dur, sr)
	var period := maxi(2, int(round(sr / midi_hz(midi))))
	var line := PackedFloat32Array()
	line.resize(period)
	var lp := 0.0
	for k in period:
		lp = lerpf(lp, r.randf_range(-1.0, 1.0), bright)
		line[k] = lp
	var idx := 0
	var prev := 0.0
	for i in buf.size():
		var cur := line[idx]
		var nxt := (cur + prev) * 0.5 * decay
		prev = cur
		line[idx] = nxt
		idx = (idx + 1) % period
		buf[i] = cur
	return finish(buf, sr, 0.8, 0.5, 20.0)


static func woodblock(sr: int, f: float) -> PackedFloat32Array:
	var r := _rng(int(f))
	var buf := _buf(0.12, sr)
	var ra := Biquad.new().bandpass(f, 18.0, sr)
	var rb := Biquad.new().bandpass(f * 1.48, 12.0, sr)
	for i in buf.size():
		var exc := r.randf_range(-1.0, 1.0) if i < int(0.001 * sr) else 0.0
		buf[i] = ra.process(exc * 5.0) + rb.process(exc * 3.0) * 0.5
	return finish(buf, sr, 0.8)


## Pencil tick on the to-do list ("tk-tsk") followed by a bright rising two-note chime.
static func task_jingle(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var buf := _buf(1.1, SR)
	# pencil: two gritty strokes, the second a longer flick up
	for stroke in 2:
		var off := int((0.0 if stroke == 0 else 0.055) * SR)
		var length := 0.018 if stroke == 0 else 0.06
		var bp := Biquad.new().bandpass(3200.0 if stroke == 0 else 4200.0, 1.6, SR)
		for k in int(length * SR):
			var t := float(k) / SR
			var grit := r.randf_range(-1.0, 1.0) * (1.0 if r.randf() < 0.35 else 0.25)
			var env := minf(1.0, t / 0.002) * (1.0 - t / length)
			buf[off + k] += bp.process(grit) * env * 0.9
	_add(buf, mallet(SR, 79, 0.7), int(0.13 * SR), 0.5)  # G5
	_add(buf, mallet(SR, 84, 0.9), int(0.23 * SR), 0.6)  # C6
	_add(buf, mallet(SR, 76, 0.8), int(0.23 * SR), 0.25)  # E5 under
	return finish(buf, SR, 0.85)


## Final task reveal: rising swoosh, sneaky diminished arpeggio, resolving to a major sparkle.
static func reveal_sting(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var buf := _buf(2.2, SR)
	var sw := Biquad.new()
	for i in int(0.7 * SR):
		var t := float(i) / SR
		if i % 32 == 0:
			sw.bandpass(lerpf(300.0, 3500.0, pow(t / 0.7, 1.5)), 2.0, SR)
		buf[i] += sw.process(r.randf_range(-1.0, 1.0)) * smoothstep(0.0, 0.7, t) * 0.5
	_add(buf, pluck(SR, 36, 1.0, 0.996, 0.5), 0, 0.8)
	var dim := [60, 63, 66, 69, 72, 75]
	for k in dim.size():
		_add(buf, pluck(SR, dim[k], 0.35, 0.985, 0.9), int((0.08 + k * 0.075) * SR), 0.45)
	var at := int(0.75 * SR)
	for m in [84, 88, 91, 96]:
		_add(buf, mallet(SR, m, 1.4), at, 0.35)
	_add(buf, pluck(SR, 48, 1.2, 0.997, 0.5), at, 0.5)
	return finish(buf, SR, 0.85)


## Brassy voice: detuned band-limited saws through an envelope-opened lowpass ("bwah").
static func brass(sr: int, midi: float, dur: float) -> PackedFloat32Array:
	var buf := _buf(dur + 0.08, sr)
	var f := midi_hz(midi)
	var lp := Biquad.new()
	var p1 := 0.0
	var p2 := 0.37
	for i in buf.size():
		var t := float(i) / sr
		var vib := 1.0 + 0.006 * sin(TAU * 5.5 * t) * smoothstep(0.15, 0.35, t)
		var d1 := f * vib / sr
		var d2 := f * 1.004 * vib / sr
		p1 = fposmod(p1 + d1, 1.0)
		p2 = fposmod(p2 + d2, 1.0)
		var s := (_saw(p1, d1) + _saw(p2, d2)) * 0.5
		if i % 16 == 0:
			var open := minf(1.0, t / 0.03) * (1.0 - 0.4 * smoothstep(0.03, 0.25, t))
			lp.lowpass(f * (1.2 + 6.0 * open), 1.3, sr)
		var env := minf(1.0, t / 0.025) * clampf((dur + 0.08 - t) / 0.08, 0.0, 1.0)
		buf[i] = lp.process(s) * env
	return buf


## Level complete: "da-da-da DAAA, da-da DAAAA" brass fanfare with sparkle, and a proud honk.
static func fanfare(seed: int) -> PackedFloat32Array:
	var buf := _buf(3.2, SR)
	var notes := [[0.0, 0.11, 67], [0.15, 0.11, 67], [0.3, 0.11, 67], [0.45, 0.38, 72],
		[0.9, 0.13, 71], [1.07, 0.13, 72], [1.25, 1.05, 76]]
	for nd in notes:
		_add(buf, brass(SR, nd[2], nd[1]), int(float(nd[0]) * SR), 0.7)
		_add(buf, brass(SR, int(nd[2]) - 12, nd[1]), int(float(nd[0]) * SR), 0.3)
	for m in [72, 79]:
		_add(buf, brass(SR, m, 1.05), int(1.25 * SR), 0.35)
	for k in 4:
		_add(buf, mallet(SR, [84, 88, 91, 96][k], 1.0), int((1.25 + k * 0.06) * SR), 0.18)
	_add(buf, honk_custom(seed, 1.1), int(2.45 * SR), 0.55)
	return finish(buf, SR, 0.85)


# =========================================================================== ambience

## Seamless winter wind loop. Modulators use whole-cycle frequencies of the loop length, and the
## seam is an equal-power crossfade of the rendered tail into the head, so sample N-1 -> 0 is the
## natural continuation of the signal.
static func wind_loop(seed: int, seconds := 12.0, xfade := 1.0) -> PackedFloat32Array:
	var r := _rng(seed)
	var sr := WIND_SR
	var n := int(seconds * sr)
	var x := int(xfade * sr)
	var raw := PackedFloat32Array()
	raw.resize(n + x)
	var mods: Array = []
	for m in 3:
		var parts: Array = []
		for k in [1, 2, 3, 5, 7]:
			parts.append([float(k) / seconds, r.randf_range(0.0, TAU), r.randf_range(0.4, 1.0) / k])
		mods.append(parts)
	var body := Biquad.new()
	var whistle := Biquad.new()
	var prev_w := 0.0
	var brown := 0.0
	var m0 := 0.0
	var m1 := 0.0
	var m2 := 0.0
	for i in n + x:
		var t := float(i) / sr
		if i % 64 == 0:
			m0 = _mod(mods[0], t)
			m1 = _mod(mods[1], t)
			m2 = _mod(mods[2], t)
			body.bandpass(380.0 * (1.0 + 0.45 * m0), 0.9, sr)
			whistle.bandpass(880.0 * (1.0 + 0.3 * m1), 7.0, sr)
		var w := r.randf_range(-1.0, 1.0)
		brown = (brown + 0.04 * w) / 1.02
		var g := 0.55 + 0.45 * m2
		var hiss := (w - prev_w) * 0.008  # first difference: a cheap high-frequency air layer
		prev_w = w
		raw[i] = (body.process(brown) * 3.0 + whistle.process(w) * 0.12 * maxf(0.0, m1 + 0.3) + hiss) * g
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		out[i] = raw[i]
	for i in x:
		var a := float(i) / x
		out[i] = raw[i] * sin(a * PI * 0.5) + raw[n + i] * cos(a * PI * 0.5)
	var pk := _peak(out)
	for i in n:
		out[i] *= 0.7 / pk
	return out


static func _mod(parts: Array, t: float) -> float:
	var s := 0.0
	var norm := 0.0
	for p in parts:
		s += sin(TAU * float(p[0]) * t + float(p[1])) * float(p[2])
		norm += float(p[2])
	return s / norm


## Occasional gust: a 3-4 s swell with a rising whistle, layered over the loop at random times.
static func gust(seed: int) -> PackedFloat32Array:
	var r := _rng(seed)
	var sr := WIND_SR
	var dur := r.randf_range(3.0, 4.2)
	var buf := _buf(dur, sr)
	var body := Biquad.new()
	var wh := Biquad.new()
	var brown := 0.0
	var fw := r.randf_range(700.0, 1100.0)
	for i in buf.size():
		var t := float(i) / sr
		var u := t / dur
		if i % 64 == 0:
			body.bandpass(lerpf(300.0, 650.0, sin(PI * u)), 0.8, sr)
			wh.bandpass(fw * (1.0 + 0.35 * sin(PI * u)), 9.0, sr)
		var w := r.randf_range(-1.0, 1.0)
		brown = (brown + 0.04 * w) / 1.02
		var env := pow(sin(PI * u), 2.0)
		buf[i] = (body.process(brown) * 3.0 + wh.process(w) * 0.25) * env
	return finish(buf, sr, 0.7, 5.0, 50.0)

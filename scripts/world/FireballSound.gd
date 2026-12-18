class_name FireballSound
extends RefCounted
## Every Fireball sound, synthesised in code (no audio files), cached by key.
##
##   impact(variant, band)  crack + pitch-dropping thump + a held fire roar +
##                          crackle; `band` is the distance class
##   cast()                 the "fwoomp" ignition at the caster
##   flight_loop()          a seamless low roar that rides on the flying ball
##
## DISTANCE
##   Callers pick a band from the listener's distance (see band_for()). NEAR is
##   the full render. MID is the same render low-passed so the crack and the
##   crackle thin out. FAR is low-passed hard (rumble only) with a long soft
##   tail of delayed, darker echoes. Loudness and the speed-of-sound lag are
##   the player's job (AudioStreamPlayer3D, FireballImpactFx).
##
## Everything is rendered mono at 22.05 kHz, soft-clipped with tanh and
## normalised to 0.7 of full scale, so nothing clips or hisses.

enum Band { NEAR, MID, FAR }

const RATE: int = 22050
const PEAK: float = 0.7
## Distance classes in metres. Near keeps the crack and crackle, far is rumble.
const NEAR_MAX: float = 150.0
const MID_MAX: float = 600.0
const VARIANTS: int = 3

static var _cache: Dictionary = {}


static func band_for(distance: float) -> int:
	if distance < NEAR_MAX:
		return Band.NEAR
	if distance < MID_MAX:
		return Band.MID
	return Band.FAR


## Renders every variant now. Called from a deferred loop so no single frame
## pays for all of them.
static func warm_steps() -> Array[Callable]:
	var steps: Array[Callable] = []
	for v in VARIANTS:
		for b in 3:
			steps.append(func() -> void: impact(v, b))
	steps.append(func() -> void: cast())
	steps.append(func() -> void: flight_loop())
	return steps


static func impact(variant: int, band: int) -> AudioStreamWAV:
	var key := "impact_%d_%d" % [variant, band]
	if _cache.has(key):
		return _cache[key]
	var near_key := "impact_%d_near_buf" % variant
	if not _cache.has(near_key):
		_cache[near_key] = _render_impact(variant)
	var buf: PackedFloat32Array = _cache[near_key]
	var out: PackedFloat32Array
	match band:
		Band.NEAR:
			out = buf
		Band.MID:
			out = _lowpass(_lowpass(buf, 1800.0), 1800.0)
		_:
			out = _far(buf)
	var stream := _to_wav(out, false)
	_cache[key] = stream
	return stream


static func cast() -> AudioStreamWAV:
	if not _cache.has("cast"):
		_cache["cast"] = _to_wav(_render_cast(), false)
	return _cache["cast"]


static func flight_loop() -> AudioStreamWAV:
	if not _cache.has("flight"):
		_cache["flight"] = _to_wav(_render_flight(), true)
	return _cache["flight"]


# --- Renderers ---------------------------------------------------------------

## 3.2 s: a short soft crack, a pitch-dropping thump, a held roar whose
## highs die first, and crackle that thins out.
static func _render_impact(variant: int) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7001 + variant * 131
	var length := 3.2
	var n := int(length * RATE)
	var roar := _roar(rng, n, 1500.0, 300.0, 1.4)
	# A brighter, quicker layer: the 500-3000 Hz fire texture that fades in ~2 s.
	var texture := _roar(rng, n, 3500.0, 600.0, 0.5)
	var out := PackedFloat32Array()
	out.resize(n)

	# Crack: ~8 ms of noise, band-limited to roughly 1-6 kHz, soft at both ends.
	var crack := PackedFloat32Array()
	crack.resize(n)
	var crack_len := int(0.009 * RATE)
	for i in crack_len:
		var k := float(i) / crack_len
		crack[i] = rng.randf_range(-1.0, 1.0) * sin(PI * pow(k, 0.5)) * exp(-k * 3.0)
	crack = _lowpass(_highpass(crack, 1000.0), 6000.0)

	var crackle := _crackle(rng, n, 0.2, 1.2, 130.0, 14.0)

	var phase := 0.0
	var seconds_per_sample := 1.0 / RATE
	for i in n:
		var t := i * seconds_per_sample
		var attack := smoothstep(0.0, 0.012, t)
		# Held near full level, then a slow fade to nothing over the last 0.7 s.
		var hold := 1.0 - smoothstep(length - 0.9, length - 0.05, t) * 1.0
		var body := roar[i] * attack * hold * (0.95 - 0.12 * t / length)
		var freq := 35.0 + 85.0 * exp(-t / 0.04)
		phase += TAU * freq * seconds_per_sample
		var thump := sin(phase) * exp(-t * 4.0) * attack
		var tex := texture[i] * attack * exp(-t * 1.1) * 0.35
		out[i] = body * 0.9 + tex + thump * 0.85 + crack[i] * 1.6 + crackle[i] * 0.7
	return _finish(out)


## 2.2 s fiery ignition: a swell, a mid flare, a burst of crackle, a low roar.
static func _render_cast() -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var length := 2.2
	var n := int(length * RATE)
	var roar := _roar(rng, n, 400.0, 250.0, 1.2)
	var flare_src := PackedFloat32Array()
	flare_src.resize(n)
	for i in n:
		flare_src[i] = rng.randf_range(-1.0, 1.0)
	var flare := _lowpass(_highpass(flare_src, 800.0), 2000.0)
	var crackle := _crackle(rng, n, 0.4, 1.1, 45.0, 12.0)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		var swell := smoothstep(0.0, 0.1, t)
		var flare_env := swell * exp(-t * 7.0) * (1.0 - smoothstep(0.3, 0.5, t))
		var roar_env := swell * (1.0 - smoothstep(0.2, 2.1, t)) * (0.4 + 0.6 * exp(-t * 1.5))
		out[i] = roar[i] * roar_env * 1.0 + flare[i] * flare_env * 1.6 + crackle[i] * 0.25
	return _finish(out)


## 3.6 s seamless fire roar: slow swells every ~1.2 s, light crackle. The seam
## is hidden by cross-fading the tail into the head.
static func _render_flight() -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 909
	var loop_len := int(3.6 * RATE)
	var fade := int(0.4 * RATE)
	var n := loop_len + fade
	var roar := _roar(rng, n, 700.0, 500.0, 1.0)
	var crackle := _crackle(rng, n, 0.0, 99.0, 14.0, 14.0)
	var raw := PackedFloat32Array()
	raw.resize(n)
	for i in n:
		var t := float(i) / RATE
		# Three whole swells across the loop, so the pattern is periodic.
		var swell := 0.75 + 0.25 * sin(TAU * t / 1.2)
		raw[i] = roar[i] * swell + crackle[i] * 0.15
	var out := PackedFloat32Array()
	out.resize(loop_len)
	for i in loop_len:
		out[i] = raw[i]
	# Tail (samples loop_len .. n) fades out as the head fades in.
	for i in fade:
		var k := float(i) / fade
		out[i] = raw[i] * k + raw[loop_len + i] * (1.0 - k)
	var peak := 0.0001
	for v in out:
		peak = maxf(peak, absf(v))
	var g := 0.5 / peak
	for i in loop_len:
		out[i] = tanh(out[i] * g * 1.2)
	return out


## Distant blast: rumble only, plus a few darker delayed echoes that make the
## sound feel like it crossed a lot of ground.
static func _far(buf: PackedFloat32Array) -> PackedFloat32Array:
	var dark := _lowpass(_lowpass(buf, 450.0), 450.0)
	var extra := int(1.8 * RATE)
	var out := PackedFloat32Array()
	out.resize(buf.size() + extra)
	var echoes := [[0.0, 1.0, 1.0], [0.42, 0.5, 0.7], [0.95, 0.32, 0.5], [1.6, 0.2, 0.35]]
	for e in echoes:
		var offset := int(float(e[0]) * RATE)
		var gain: float = e[1]
		var src := dark if e[0] == 0.0 else _lowpass(dark, 300.0 * float(e[2]) + 120.0)
		for i in src.size():
			out[offset + i] += src[i] * gain
	# Fade the very end so the tail never stops on a step.
	var tail := int(0.4 * RATE)
	for i in tail:
		out[out.size() - 1 - i] *= float(i) / tail
	return _finish(out)


# --- Building blocks ---------------------------------------------------------

## Dense roar: leaky-integrated (brown) noise, slowly swelling, low-passed with
## a cutoff that slides from `fc_start` to `fc_end` over the first half of the
## buffer so the highs die before the lows. `swell_period` is in seconds.
static func _roar(rng: RandomNumberGenerator, n: int, fc_start: float, fc_end: float,
		swell_period: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	var brown := 0.0
	var l1 := 0.0
	var l2 := 0.0
	var swell := 0.0
	var swell_a := 1.0 - exp(-TAU / swell_period / RATE)
	var swell_target := 0.0
	var next_target := 0
	for i in n:
		var t := float(i) / n
		if i >= next_target:
			swell_target = rng.randf_range(-1.0, 1.0)
			next_target = i + int(swell_period * RATE * rng.randf_range(0.5, 1.2))
		swell += (swell_target - swell) * swell_a
		brown = brown * 0.996 + rng.randf_range(-1.0, 1.0) * 0.09
		var fc := lerpf(fc_start, fc_end, clampf(t * 2.0, 0.0, 1.0))
		var a := 1.0 - exp(-TAU * fc / RATE)
		l1 += (brown - l1) * a
		l2 += (l1 - l2) * a
		out[i] = l2 * 3.2 * (1.0 + 0.3 * swell)
	return out


## Sparse random pops: 1-4 ms noise bursts, band-limited, with a rate that
## eases from `rate_hi` pops/s (inside start..end) to `rate_lo` outside it.
static func _crackle(rng: RandomNumberGenerator, n: int, start: float, end: float,
		rate_hi: float, rate_lo: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		var rate := rate_lo
		if t >= start and t <= end:
			rate = lerpf(rate_hi, rate_lo, (t - start) / maxf(end - start, 0.001) * 0.6)
		elif t > end:
			rate = rate_lo * exp(-(t - end) * 0.8)
		if rng.randf() < rate / RATE:
			var pop_len := int(rng.randf_range(0.001, 0.004) * RATE)
			var amp := rng.randf_range(0.3, 1.0)
			var prev := 0.0
			for k in pop_len:
				if i + k >= n:
					break
				var w := rng.randf_range(-1.0, 1.0)
				# First difference of noise = high-passed, so no low thud.
				out[i + k] += (w - prev) * 0.5 * amp * exp(-3.0 * float(k) / pop_len)
				prev = w
	return _lowpass(out, 5000.0)


static func _lowpass(src: PackedFloat32Array, fc: float) -> PackedFloat32Array:
	var a := 1.0 - exp(-TAU * fc / RATE)
	var out := PackedFloat32Array()
	out.resize(src.size())
	var y := 0.0
	for i in src.size():
		y += (src[i] - y) * a
		out[i] = y
	return out


static func _highpass(src: PackedFloat32Array, fc: float) -> PackedFloat32Array:
	var low := _lowpass(src, fc)
	var out := PackedFloat32Array()
	out.resize(src.size())
	for i in src.size():
		out[i] = src[i] - low[i]
	return out


## Soft-clip the sum, then normalise so the peak is PEAK of full scale.
static func _finish(buf: PackedFloat32Array) -> PackedFloat32Array:
	var peak := 0.0001
	for v in buf:
		peak = maxf(peak, absf(v))
	var out := PackedFloat32Array()
	out.resize(buf.size())
	# Pre-scale so tanh only rounds the top few peaks.
	var pre := 1.4 / peak
	var peak2 := 0.0001
	for i in buf.size():
		var v := tanh(buf[i] * pre)
		out[i] = v
		peak2 = maxf(peak2, absf(v))
	var g := PEAK / peak2
	for i in out.size():
		out[i] *= g
	return out


static func _to_wav(buf: PackedFloat32Array, looped: bool) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(buf.size() * 2)
	for i in buf.size():
		data.encode_s16(i * 2, int(clampf(buf[i], -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	if looped:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = buf.size()
	return w

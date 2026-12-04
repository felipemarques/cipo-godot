class_name Jungle
extends Node

## Procedural rainforest soundscape (ported from the web version's WebAudio graph): insect drones,
## bird calls in the canopy around the listener, the rush of air that grows with the hunter's speed,
## and the creak of the vine, splashes, strokes, jumps, landings and footsteps.
##
## Everything is synthesised once from pink noise and sine sweeps, on a worker thread at load, into
## small audio clips; the air is a noise loop through a low-pass filter moved every frame.

const RATE := 22050

var on := true
var volume := 0.8
var clips := {} # name -> Array[AudioStreamWAV]
var _noise := PackedFloat32Array()
var _thread: Thread
var _pool: Array[AudioStreamPlayer] = []
var _next := 0
var _birds: Array[AudioStreamPlayer3D] = []
var _air: AudioStreamPlayer
var _air_filter: AudioEffectLowPassFilter
var _insects: AudioStreamPlayer
var _bird_t := 1.5
var _rng := RandomNumberGenerator.new()
var _brng := RandomNumberGenerator.new() # only the baking thread uses this one


func _ready() -> void:
	name = "Jungle"
	_rng.seed = 7
	var mata := _bus("Mata", "Master")
	var reverb := AudioEffectReverb.new()
	reverb.room_size = 0.6
	reverb.damping = 0.6
	reverb.wet = 0.18
	reverb.dry = 1.0
	AudioServer.add_bus_effect(mata, reverb)
	var aves := _bus("Aves", "Master")
	var r2 := AudioEffectReverb.new()
	r2.room_size = 0.75
	r2.wet = 0.35
	AudioServer.add_bus_effect(aves, r2)
	var ar := _bus("Ar", "Master")
	_air_filter = AudioEffectLowPassFilter.new()
	_air_filter.cutoff_hz = 400.0
	AudioServer.add_bus_effect(ar, _air_filter)
	for i in 10:
		var p := AudioStreamPlayer.new()
		p.bus = "Mata"
		add_child(p)
		_pool.append(p)
	for i in 3:
		var b := AudioStreamPlayer3D.new()
		b.bus = "Aves"
		b.unit_size = 18.0
		b.max_distance = 120.0
		add_child(b)
		_birds.append(b)
	# the web build has no threads: there the sounds are made on the main thread, once
	if OS.has_feature("web") or OS.has_feature("android"):
		_bake.call_deferred()
	else:
		_thread = Thread.new()
		_thread.start(_bake)


func _bus(bus_name: String, send: String) -> int:
	var i := AudioServer.get_bus_index(bus_name)
	if i >= 0:
		return i
	AudioServer.add_bus()
	i = AudioServer.bus_count - 1
	AudioServer.set_bus_name(i, bus_name)
	AudioServer.set_bus_send(i, send)
	return i


func _exit_tree() -> void:
	if _thread and _thread.is_started():
		_thread.wait_to_finish()


func set_enabled(enabled: bool, vol: float) -> void:
	on = enabled
	volume = vol
	var master := AudioServer.get_bus_index("Master")
	AudioServer.set_bus_mute(master, not on)
	AudioServer.set_bus_volume_db(master, linear_to_db(maxf(volume, 0.001)))


# ---------- synthesis (worker thread) ----------

func _bake() -> void:
	var t0 := Time.get_ticks_msec()
	var out := {}
	# pinkish noise, 3 s
	var n := RATE * 3
	_noise.resize(n)
	var b0 := 0.0
	var b1 := 0.0
	var b2 := 0.0
	var r := RandomNumberGenerator.new()
	r.seed = 11
	for i in n:
		var w := r.randf() * 2.0 - 1.0
		b0 = 0.99765 * b0 + w * 0.099
		b1 = 0.963 * b1 + w * 0.2965
		b2 = 0.57 * b2 + w * 1.0527
		_noise[i] = (b0 + b1 + b2 + w * 0.1848) * 0.2
	out.air = [_noise.duplicate()]
	out.insects = [_insect_loop()]
	# the vine takes the hunter's weight, and the leaves at the anchor shake
	out.creak = [_mix([_burst("band", 520, 180, 9.0, 1.2, 0.02, 0.55), _burst("high", 2500, 2500, 0.7, 0.25, 0.05, 0.9)], 0.7)]
	# a body into deep water: the slap, the roar of the crown, the jet falling back, bubbles
	var splash := _mix([_burst("low", 6000, 300, 0.7, 3.0, 0.004, 1.4), _burst("low", 380, 60, 0.7, 2.5, 0.01, 0.8),
		_delay(_burst("band", 3500, 1500, 0.8, 1.0, 0.05, 1.6), 0.45)], 0.95)
	for i in 14:
		var at := int((0.3 + r.randf() * 1.6) * RATE)
		var f := 300.0 + r.randf() * 500.0
		var bubble := _sweep(f, f * 1.8, 0.07, 0.005, 0.12)
		for k in bubble.size():
			if at + k < splash.size():
				splash[at + k] += bubble[k]
	out.splash = [splash]
	out.jump = [_mix([_burst("band", 900, 400, 1.0, 0.25, 0.01, 0.2)], 0.25)]
	out.land = [_mix([_burst("low", 900, 120, 0.7, 0.8, 0.004, 0.3)], 0.5)]
	out.thud = [_mix([_burst("low", 500, 60, 0.7, 2.0, 0.003, 0.5)], 0.8)]
	out.step = []
	for i in 4:
		out.step.append(_mix([_burst("band", 900 + r.randf() * 500, 250, 1.4, 1.0, 0.003, 0.12)], 0.35))
	out.step_wet = []
	for i in 2:
		out.step_wet.append(_mix([_burst("band", 1600, 600, 1.0, 1.0, 0.005, 0.25)], 0.45))
	out.paddle = []
	for i in 3:
		out.paddle.append(_mix([_burst("band", 1800 + r.randf() * 800, 700, 1.2, 0.5, 0.01, 0.35)], 0.4))
	out.bird = []
	for i in 12:
		out.bird.append(_bird(i % 3, r))
	call_deferred("_baked", out, Time.get_ticks_msec() - t0)


func _baked(out: Dictionary, ms: int) -> void:
	if _thread != null:
		_thread.wait_to_finish()
	for k in out:
		clips[k] = []
		for data in out[k]:
			clips[k].append(_wav(data, k == "air" or k == "insects"))
	_air = AudioStreamPlayer.new()
	_air.stream = clips.air[0]
	_air.bus = "Ar"
	_air.volume_db = -80.0
	add_child(_air)
	_air.play()
	_insects = AudioStreamPlayer.new()
	_insects.stream = clips.insects[0]
	_insects.bus = "Mata"
	_insects.volume_db = -6.0
	add_child(_insects)
	_insects.play()
	print("jungle: sounds synthesised in %d ms" % ms)


func _wav(data: PackedFloat32Array, loop: bool) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(data.size() * 2)
	for i in data.size():
		bytes.encode_s16(i * 2, int(clampf(data[i], -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = bytes
	if loop and data.size() > 1:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_end = data.size() - 1
	return w


## RBJ biquad coefficients: [b0, b1, b2, a1, a2]
static func _coef(kind: String, f: float, q: float) -> Array:
	var w0 := TAU * clampf(f, 20.0, RATE * 0.45) / RATE
	var c := cos(w0)
	var alpha := sin(w0) / (2.0 * q)
	var a0 := 1.0 + alpha
	match kind:
		"low":
			return [(1.0 - c) / 2.0 / a0, (1.0 - c) / a0, (1.0 - c) / 2.0 / a0, -2.0 * c / a0, (1.0 - alpha) / a0]
		"high":
			return [(1.0 + c) / 2.0 / a0, -(1.0 + c) / a0, (1.0 + c) / 2.0 / a0, -2.0 * c / a0, (1.0 - alpha) / a0]
		_:
			return [alpha / a0, 0.0, -alpha / a0, -2.0 * c / a0, (1.0 - alpha) / a0]


## filtered noise with the cutoff sweeping exponentially from f0 to f1 over `decay`, under an
## attack/decay envelope — the web version's _burst
func _burst(kind: String, f0: float, f1: float, q: float, gain: float, attack: float, decay: float) -> PackedFloat32Array:
	var n := int((decay + 0.1) * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var x1 := 0.0
	var x2 := 0.0
	var y1 := 0.0
	var y2 := 0.0
	var start := _brng.randi_range(0, _noise.size() - 1)
	var cf: Array = []
	for i in n:
		if i % 32 == 0:
			var t := minf(float(i) / RATE / decay, 1.0)
			cf = _coef(kind, f0 * pow(f1 / f0, t), q)
		var x := _noise[(start + i) % _noise.size()]
		var y: float = cf[0] * x + cf[1] * x1 + cf[2] * x2 - cf[3] * y1 - cf[4] * y2
		x2 = x1
		x1 = x
		y2 = y1
		y1 = y
		var tt := float(i) / RATE
		var env := tt / attack if tt < attack else pow(0.001, (tt - attack) / maxf(decay - attack, 1e-3))
		out[i] = y * env * gain
	return out


## a sine sweep from f0 to f1 (exponential) with a fast attack and an exponential fade
func _sweep(f0: float, f1: float, dur: float, attack: float, gain: float) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	for i in n:
		var t := float(i) / RATE
		ph += TAU * f0 * pow(f1 / f0, t / dur) / RATE
		var env := t / attack if t < attack else pow(0.001, (t - attack) / maxf(dur - attack, 1e-3))
		out[i] = sin(ph) * env * gain
	return out


func _delay(a: PackedFloat32Array, seconds: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int(seconds * RATE))
	out.append_array(a)
	return out


## sum, then normalise to a peak
func _mix(parts: Array, peak: float) -> PackedFloat32Array:
	var n := 0
	for p in parts:
		n = maxi(n, p.size())
	var out := PackedFloat32Array()
	out.resize(n)
	for p in parts:
		for i in p.size():
			out[i] += p[i]
	var m := 1e-6
	for v in out:
		m = maxf(m, absf(v))
	for i in n:
		out[i] *= peak / m
	return out


## insects: banded drones with a fast tremolo, 4 s so every tremolo rate loops seamlessly
func _insect_loop() -> PackedFloat32Array:
	var n := RATE * 4
	var out := PackedFloat32Array()
	out.resize(n)
	for band in [[4200.0, 6.0, 0.05, 38.0], [6800.0, 9.0, 0.028, 61.0], [2600.0, 3.0, 0.02, 0.25]]:
		var cf := _coef("band", band[0], band[1])
		var x1 := 0.0
		var x2 := 0.0
		var y1 := 0.0
		var y2 := 0.0
		# run the filter over the tail first so the loop point joins without a click
		for pass_i in 2:
			for i in n:
				var x := _noise[i % _noise.size()] if i < _noise.size() else _noise[(i * 7) % _noise.size()]
				var y: float = cf[0] * x + cf[1] * x1 + cf[2] * x2 - cf[3] * y1 - cf[4] * y2
				x2 = x1
				x1 = x
				y2 = y1
				y1 = y
				if pass_i == 1:
					var t := float(i) / RATE
					out[i] += y * band[2] * (1.0 + 0.8 * sin(TAU * band[3] * t))
	return _mix([out], 0.3)


## three kinds of call: a descending whistle, a fast rising trill, a long rising cry
func _bird(kind: int, r: RandomNumberGenerator) -> PackedFloat32Array:
	var notes := 2 + r.randi_range(0, 2) if kind == 0 else (5 + r.randi_range(0, 4) if kind == 1 else 1)
	var base: float = [1900.0, 3200.0, 950.0][kind] * (0.85 + r.randf() * 0.3)
	var out := PackedFloat32Array()
	for k in notes:
		var dur: float = 0.06 if kind == 1 else (0.9 if kind == 2 else 0.22)
		var f0: float = base * (1.0 if kind == 2 else 1.0 + k * 0.04)
		var a: float = f0 * 1.15 if kind == 0 else (f0 if kind == 1 else f0 * 0.8)
		var b: float = f0 * 0.85 if kind == 0 else (f0 * 1.4 if kind == 1 else f0 * 1.25)
		out.append_array(_sweep(a, b, dur, dur * 0.2, 0.5))
		var gap := PackedFloat32Array()
		gap.resize(int((0.03 if kind == 1 else 0.12 + r.randf() * 0.1) * RATE))
		out.append_array(gap)
	return out


# ---------- playing ----------

func play(clip: String, gain := 1.0, pitch := 1.0) -> void:
	if not on or not clips.has(clip):
		return
	var list: Array = clips[clip]
	var p := _pool[_next]
	_next = (_next + 1) % _pool.size()
	p.stream = list[_rng.randi_range(0, list.size() - 1)]
	p.volume_db = linear_to_db(maxf(gain, 0.001))
	p.pitch_scale = pitch
	p.play()


## a footfall on leaf litter, or a splash in the shallows
func step(speed: float, wet: bool) -> void:
	var g := 0.3 + minf(0.7, speed * 0.1)
	play("step_wet" if wet else "step", g, 0.9 + _rng.randf() * 0.25)


## every frame: the air rushing past, and now and then a bird somewhere in the canopy
func update(dt: float, speed: float, near: float, listener: Transform3D) -> void:
	if _air == null:
		return
	var k := minf(1.0, speed / 14.0)
	var target := k * k * 0.5 * near
	_air.volume_db = linear_to_db(maxf(target * 1.6, 0.0005)) if on else -80.0
	_air_filter.cutoff_hz = lerpf(_air_filter.cutoff_hz, 250.0 + k * 1600.0, 1.0 - exp(-10.0 * dt))
	_bird_t -= dt
	if _bird_t <= 0.0 and on:
		_bird_t = 0.8 + _rng.randf() * 3.5
		var b := _birds[_rng.randi_range(0, _birds.size() - 1)]
		var a := _rng.randf() * TAU
		var d := 15.0 + _rng.randf() * 30.0
		b.global_position = listener.origin + Vector3(cos(a) * d, 8.0 + _rng.randf() * 18.0, sin(a) * d)
		b.stream = clips.bird[_rng.randi_range(0, clips.bird.size() - 1)]
		b.volume_db = linear_to_db(0.5 + _rng.randf() * 0.6)
		b.play()

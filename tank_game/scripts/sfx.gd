class_name Sfx
extends RefCounted
## Retro sound effects, synthesized in code when the game starts (8-bit,
## 22 kHz), so there are no audio files. Sfx.play() plays a sound at a
## position in the world; the camera hears it.

const RATE: int = 22050
## How many copies of one sound may play at once (stops autocannon spam).
const MAX_VOICES: int = 5

static var _streams: Dictionary = {}
static var _voices: Dictionary = {}
static var _rng := RandomNumberGenerator.new()
static var muted: bool = false


## Builds every sound. Call once at startup (takes a fraction of a second).
static func build_all() -> void:
	if not _streams.is_empty():
		return
	_rng.seed = 99
	_streams["cannon"] = _boom(0.55, 70.0, 34.0, 0.9, 0.8)
	_streams["cannon_heavy"] = _boom(1.0, 48.0, 22.0, 1.0, 0.95)
	_streams["autocannon"] = _boom(0.13, 120.0, 70.0, 0.75, 0.5)
	_streams["explosion"] = _explosion(1.5)
	_streams["hit_metal"] = _clang(0.35)
	_streams["ricochet"] = _ping(0.45)
	_streams["hit_concrete"] = _crunch(0.3, 0.6)
	_streams["hit_wood"] = _crunch(0.25, 0.35)
	_streams["hit_sand"] = _crunch(0.22, 0.85)
	_streams["crumble"] = _crumble(0.9)
	_streams["pickup"] = _arpeggio([523.0, 659.0, 784.0, 1047.0], 0.065)
	_streams["repair"] = _arpeggio([392.0, 523.0], 0.05)
	_streams["wave"] = _arpeggio([330.0, 0.0, 330.0, 0.0, 440.0], 0.09)
	_streams["clear"] = _arpeggio([523.0, 784.0, 1047.0, 1319.0], 0.08)
	_streams["lose"] = _arpeggio([392.0, 330.0, 262.0, 196.0], 0.16)
	_streams["select"] = _arpeggio([660.0, 990.0], 0.04)
	_streams["engine"] = _engine_loop()
	_streams["fire"] = _fire_loop()


## Plays a sound at a world position. `pitch` varies it a little each time.
static func play(parent: Node, sound: String, at: Vector3, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	if muted or parent == null or not _streams.has(sound):
		return
	if int(_voices.get(sound, 0)) >= MAX_VOICES:
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = _streams[sound]
	p.position = at
	p.volume_db = volume_db
	p.pitch_scale = pitch * randf_range(0.93, 1.07)
	p.unit_size = 18.0  # the camera is ~15 m above the ground
	p.max_distance = 50.0
	p.attenuation_filter_cutoff_hz = 20500.0
	parent.add_child(p)
	_voices[sound] = int(_voices.get(sound, 0)) + 1
	p.finished.connect(func() -> void:
		_voices[sound] = maxi(int(_voices.get(sound, 1)) - 1, 0)
		p.queue_free())
	p.tree_exiting.connect(func() -> void:
		if p.playing:
			_voices[sound] = maxi(int(_voices.get(sound, 1)) - 1, 0))
	p.play()


## Plays a sound without a position (menus, wave alarms).
static func play_ui(parent: Node, sound: String, volume_db: float = 0.0) -> void:
	if muted or parent == null or not _streams.has(sound):
		return
	var p := AudioStreamPlayer.new()
	p.stream = _streams[sound]
	p.volume_db = volume_db
	parent.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


## A looping sound attached to a node (engine, fire). Returns the player.
static func loop(parent: Node3D, sound: String, volume_db: float) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = _streams.get(sound)
	p.volume_db = volume_db
	p.unit_size = 18.0
	p.max_distance = 45.0
	parent.add_child(p)
	if not muted:
		p.play()
	return p


# --- Synthesis -----------------------------------------------------------------

## Packs samples (-1..1) into an 8-bit sound.
static func _to_stream(samples: PackedFloat32Array, looping: bool = false) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size())
	for i: int in samples.size():
		var v: int = clampi(int(round(samples[i] * 127.0)), -128, 127)
		data[i] = v & 0xFF
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_8_BITS
	s.mix_rate = RATE
	s.stereo = false
	s.data = data
	if looping:
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = 0
		s.loop_end = samples.size()
	return s


## Cannon: a crack of noise plus a deep falling thump.
static func _boom(length: float, f_start: float, f_end: float, noise_amt: float, thump_amt: float) -> AudioStreamWAV:
	var n: int = int(length * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase: float = 0.0
	var low: float = 0.0
	for i: int in n:
		var t: float = float(i) / float(n)
		var f: float = lerpf(f_start, f_end, t)
		phase += f / RATE
		var thump: float = (1.0 if fmod(phase, 1.0) < 0.5 else -1.0) * pow(1.0 - t, 2.0)
		# Noise through a low-pass filter that closes as the sound dies.
		var cutoff: float = lerpf(0.55, 0.04, sqrt(t))
		low += (_rng.randf_range(-1.0, 1.0) - low) * cutoff
		var crack: float = low * pow(1.0 - t, 3.0) * 1.6
		out[i] = clampf(thump * thump_amt * 0.6 + crack * noise_amt, -1.0, 1.0)
	return _to_stream(out)


## Explosion: a long rumbling roar with crackles.
static func _explosion(length: float) -> AudioStreamWAV:
	var n: int = int(length * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var low: float = 0.0
	var phase: float = 0.0
	for i: int in n:
		var t: float = float(i) / float(n)
		var cutoff: float = lerpf(0.35, 0.02, pow(t, 0.5))
		low += (_rng.randf_range(-1.0, 1.0) - low) * cutoff
		phase += lerpf(55.0, 25.0, t) / RATE
		var rumble: float = sin(phase * TAU) * 0.5 * (1.0 - t)
		var crackle: float = (_rng.randf_range(-1.0, 1.0) if _rng.randf() < 0.02 * (1.0 - t) else 0.0)
		var env: float = pow(1.0 - t, 1.6) * minf(t * 60.0, 1.0)
		out[i] = clampf((low * 2.2 + rumble + crackle * 0.6) * env, -1.0, 1.0)
	return _to_stream(out)


## Metal hit: a ringing clang of a few clashing tones.
static func _clang(length: float) -> AudioStreamWAV:
	var n: int = int(length * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var freqs: Array[float] = [523.0, 811.0, 1297.0, 1730.0]
	for i: int in n:
		var t: float = float(i) / float(n)
		var time: float = float(i) / RATE
		var v: float = 0.0
		for k: int in freqs.size():
			v += (1.0 if fmod(time * freqs[k], 1.0) < 0.5 else -1.0) * pow(1.0 - t, 2.0 + float(k)) / float(k + 2)
		var click: float = _rng.randf_range(-1.0, 1.0) * maxf(1.0 - t * 12.0, 0.0)
		out[i] = clampf(v * 0.8 + click * 0.6, -1.0, 1.0)
	return _to_stream(out)


## Ricochet: a quick high "pew-ing" that falls in pitch.
static func _ping(length: float) -> AudioStreamWAV:
	var n: int = int(length * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase: float = 0.0
	for i: int in n:
		var t: float = float(i) / float(n)
		phase += lerpf(2400.0, 700.0, sqrt(t)) / RATE
		var tone: float = (1.0 if fmod(phase, 1.0) < 0.5 else -1.0) * 0.4 * pow(1.0 - t, 1.5)
		var click: float = _rng.randf_range(-1.0, 1.0) * maxf(1.0 - t * 20.0, 0.0)
		out[i] = clampf(tone + click * 0.5, -1.0, 1.0)
	return _to_stream(out)


## A crunchy hit (concrete, wood, sand); `bright` 0..1 sets how sharp it is.
static func _crunch(length: float, bright: float) -> AudioStreamWAV:
	var n: int = int(length * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var low: float = 0.0
	for i: int in n:
		var t: float = float(i) / float(n)
		low += (_rng.randf_range(-1.0, 1.0) - low) * lerpf(bright, 0.05, t)
		out[i] = clampf(low * 1.8 * pow(1.0 - t, 2.0), -1.0, 1.0)
	return _to_stream(out)


## Collapsing wall: a rumble full of tumbling chunks.
static func _crumble(length: float) -> AudioStreamWAV:
	var n: int = int(length * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var low: float = 0.0
	var burst: float = 0.0
	for i: int in n:
		var t: float = float(i) / float(n)
		if _rng.randf() < 0.0025:
			burst = _rng.randf_range(0.5, 1.0)
		burst *= 0.9993
		low += (_rng.randf_range(-1.0, 1.0) - low) * 0.12
		out[i] = clampf(low * (0.5 + burst * 1.8) * (1.0 - t), -1.0, 1.0)
	return _to_stream(out)


## A little square-wave tune (0 Hz = a rest).
static func _arpeggio(notes: Array, step: float) -> AudioStreamWAV:
	var per: int = int(step * RATE)
	var out := PackedFloat32Array()
	out.resize(per * notes.size())
	for k: int in notes.size():
		var f: float = notes[k]
		for j: int in per:
			var v: float = 0.0
			if f > 0.0:
				v = (1.0 if fmod(float(j) * f / RATE, 1.0) < 0.5 else -1.0) * 0.35 * (1.0 - float(j) / float(per) * 0.6)
			out[k * per + j] = v
	return _to_stream(out)


## Engine idle: a low throbbing pulse wave (loops seamlessly; pitch it up
## with speed).
static func _engine_loop() -> AudioStreamWAV:
	var base: float = 42.0
	var cycles: int = 21  # whole number of cycles, so the loop is seamless
	var n: int = int(float(cycles) / base * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var low: float = 0.0
	for i: int in n:
		var p: float = float(i) * base / RATE
		var pulse: float = 1.0 if fmod(p, 1.0) < 0.3 else -0.6
		var throb: float = 0.75 + 0.25 * sin(p * TAU / 3.0)
		low += (_rng.randf_range(-1.0, 1.0) - low) * 0.08
		out[i] = clampf((pulse * 0.45 + low * 0.5) * throb, -1.0, 1.0)
	return _to_stream(out, true)


## Crackling fire: noise with random pops (loops).
static func _fire_loop() -> AudioStreamWAV:
	var n: int = RATE
	var out := PackedFloat32Array()
	out.resize(n)
	var low: float = 0.0
	for i: int in n:
		low += (_rng.randf_range(-1.0, 1.0) - low) * 0.05
		var pop: float = _rng.randf_range(-1.0, 1.0) if _rng.randf() < 0.004 else 0.0
		out[i] = clampf(low * 0.9 + pop * 0.7, -1.0, 1.0)
	return _to_stream(out, true)

class_name Sfx
extends RefCounted
## Sound effects, synthesized in code (no audio files). They are built from
## filtered noise and tones the way a sound designer layers real recordings:
## a sharp transient, a body, a deep thump and a rumbling tail, plus a desert
## echo. They are generated the first time the game runs and saved to the
## player's user folder, so later starts are instant.
## Sfx.play() plays a sound at a world position; the camera hears it.

const RATE: int = 24000
## Bump this when the sounds change, so the saved copies are rebuilt.
const VERSION: int = 3
const CACHE_DIR: String = "user://sfx_cache"
## How many copies of one sound may play at once (stops autocannon spam).
const MAX_VOICES: int = 6

static var _streams: Dictionary = {}
static var _voices: Dictionary = {}
static var _rng := RandomNumberGenerator.new()
static var muted: bool = false


## Builds (or loads) every sound and sets up the mixer. Call once at startup.
static func build_all() -> void:
	_setup_bus()
	if not _streams.is_empty():
		return
	var recipes: Dictionary = {
		"cannon": func() -> PackedFloat32Array: return _gun(1.8, 72.0, 36.0, 0.07, 0.4, 1.0),
		"cannon_heavy": func() -> PackedFloat32Array: return _gun(2.6, 52.0, 24.0, 0.1, 0.65, 1.5),
		"autocannon": func() -> PackedFloat32Array: return _gun(0.5, 120.0, 75.0, 0.025, 0.08, 0.7),
		"explosion": func() -> PackedFloat32Array: return _explosion(2.8),
		"hit_metal": func() -> PackedFloat32Array: return _clank(0.6),
		"ricochet": func() -> PackedFloat32Array: return _ricochet(0.55),
		"hit_concrete": func() -> PackedFloat32Array: return _debris_hit(0.7, 2600.0, 0.06, 14),
		"hit_wood": func() -> PackedFloat32Array: return _debris_hit(0.5, 1500.0, 0.045, 8),
		"hit_sand": func() -> PackedFloat32Array: return _dirt(0.7, 0.8),
		"impact_ground": func() -> PackedFloat32Array: return _dirt(1.1, 1.3),
		"crumble": func() -> PackedFloat32Array: return _crumble(1.8),
		"pickup": func() -> PackedFloat32Array: return _tools(0.5),
		"repair": func() -> PackedFloat32Array: return _ratchet(0.3),
		"wave": func() -> PackedFloat32Array: return _radio([880.0, 0.0, 880.0], 0.5),
		"clear": func() -> PackedFloat32Array: return _radio([660.0, 880.0], 0.45),
		"lose": func() -> PackedFloat32Array: return _radio_static(1.4),
		"select": func() -> PackedFloat32Array: return _click(0.06),
		"engine": func() -> PackedFloat32Array: return _engine(1.0),
		"fire": func() -> PackedFloat32Array: return _fire(2.0),
	}
	DirAccess.make_dir_recursive_absolute(CACHE_DIR)
	for sound_name: String in recipes:
		var path: String = "%s/%s_v%d.res" % [CACHE_DIR, sound_name, VERSION]
		var looping: bool = sound_name in ["engine", "fire"]
		var stream: AudioStreamWAV = null
		if ResourceLoader.exists(path):
			stream = load(path) as AudioStreamWAV
		if stream == null:
			_rng.seed = hash(sound_name)
			var samples: PackedFloat32Array = (recipes[sound_name] as Callable).call()
			stream = _to_stream(samples, looping)
			ResourceSaver.save(stream, path)
		_streams[sound_name] = stream


## Lets go of the loaded sounds (called when the game scene closes; they
## reload from the saved copies in a few milliseconds).
static func release() -> void:
	_streams.clear()
	_voices.clear()


## A little reverb (open desert air) and a limiter so loud moments don't distort.
static func _setup_bus() -> void:
	if AudioServer.get_bus_effect_count(0) > 0:
		return
	var reverb := AudioEffectReverb.new()
	reverb.room_size = 0.55
	reverb.damping = 0.65
	reverb.spread = 0.8
	reverb.wet = 0.12
	reverb.dry = 1.0
	AudioServer.add_bus_effect(0, reverb)
	var limiter := AudioEffectHardLimiter.new()
	limiter.ceiling_db = -1.0
	AudioServer.add_bus_effect(0, limiter)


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
	p.pitch_scale = pitch * randf_range(0.94, 1.06)
	p.unit_size = 18.0  # the camera is ~15 m above the ground
	p.max_distance = 60.0
	# Far-away sounds lose their highs, like in real life.
	p.attenuation_filter_cutoff_hz = 6000.0
	p.attenuation_filter_db = -18.0
	parent.add_child(p)
	_voices[sound] = int(_voices.get(sound, 0)) + 1
	p.finished.connect(func() -> void:
		_voices[sound] = maxi(int(_voices.get(sound, 1)) - 1, 0)
		p.queue_free())
	p.tree_exiting.connect(func() -> void:
		if p.playing:
			_voices[sound] = maxi(int(_voices.get(sound, 1)) - 1, 0))
	p.play()


## Plays a sound without a position (menus, radio messages).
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
	p.max_distance = 50.0
	parent.add_child(p)
	if not muted:
		p.play()
	return p


# --- Building blocks ----------------------------------------------------------

static func _to_stream(samples: PackedFloat32Array, looping: bool) -> AudioStreamWAV:
	# Normalize so every sound peaks at the same level, then store as 16-bit.
	var peak: float = 0.0001
	for v: float in samples:
		peak = maxf(peak, absf(v))
	var gain: float = 0.89 / peak
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i: int in samples.size():
		data.encode_s16(i * 2, clampi(int(samples[i] * gain * 32767.0), -32768, 32767))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.stereo = false
	s.data = data
	if looping:
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = 0
		s.loop_end = samples.size()
	return s


static func _buffer(seconds: float) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(int(seconds * RATE))
	return b


## Adds a layer of noise into `out`, starting at `start` seconds:
## low-pass cutoff glides from `cut0` to `cut1` Hz, the level decays with
## time constant `tau` seconds (attack `attack` seconds). `high` > 0 also
## removes the lows below that frequency.
static func _noise(out: PackedFloat32Array, start: float, amp: float, tau: float, cut0: float, cut1: float,
		attack: float = 0.001, high: float = 0.0) -> void:
	var low: float = 0.0
	var low2: float = 0.0
	var hp_low: float = 0.0
	var first: int = int(start * RATE)
	var n: int = out.size() - first
	var a_hp: float = 1.0 - exp(-TAU * high / RATE) if high > 0.0 else 0.0
	for i: int in n:
		var t: float = float(i) / RATE
		var cut: float = lerpf(cut0, cut1, clampf(t / maxf(tau * 3.0, 0.001), 0.0, 1.0))
		var a: float = 1.0 - exp(-TAU * cut / RATE)
		low += (_rng.randf_range(-1.0, 1.0) - low) * a
		low2 += (low - low2) * a  # two poles: a softer, more natural roll-off
		var v: float = low2
		if high > 0.0:
			hp_low += (v - hp_low) * a_hp
			v -= hp_low
		var env: float = minf(t / attack, 1.0) * exp(-t / tau)
		out[first + i] += v * amp * env * 2.5


## Adds a sine tone whose pitch glides from f0 to f1, decaying with `tau`.
static func _tone(out: PackedFloat32Array, start: float, amp: float, tau: float, f0: float, f1: float,
		attack: float = 0.002) -> void:
	var first: int = int(start * RATE)
	var n: int = out.size() - first
	var phase: float = 0.0
	for i: int in n:
		var t: float = float(i) / RATE
		var f: float = lerpf(f1, f0, exp(-t / maxf(tau * 0.6, 0.001)))
		phase += f / RATE
		var env: float = minf(t / attack, 1.0) * exp(-t / tau)
		out[first + i] += sin(phase * TAU) * amp * env


## Soft saturation: makes layers glue together and adds weight.
static func _drive(out: PackedFloat32Array, amount: float) -> void:
	# Level first, so the saturation stays gentle (hard clipping sounds cheap).
	var peak: float = 0.0001
	for v: float in out:
		peak = maxf(peak, absf(v))
	for i: int in out.size():
		out[i] = tanh(out[i] / peak * amount) / tanh(amount)


## Desert echo: delayed, darker copies of the sound.
static func _echo(out: PackedFloat32Array, delays: Array, gains: Array) -> void:
	var dry := out.duplicate()
	for k: int in delays.size():
		var d: int = int(float(delays[k]) * RATE)
		var low: float = 0.0
		for i: int in range(d, out.size()):
			low += (dry[i - d] - low) * 0.12
			out[i] += low * float(gains[k])


## Scattered short clicks (debris, pebbles, crackles).
static func _clicks(out: PackedFloat32Array, start: float, length: float, count: int, amp: float, bright: float) -> void:
	for k: int in count:
		var at: float = start + pow(_rng.randf(), 1.6) * length
		var size: float = _rng.randf_range(0.3, 1.0)
		_noise(out, at, amp * size * (1.0 - (at - start) / maxf(length, 0.001) * 0.7), 0.006, bright, bright * 0.5, 0.0005, 300.0)


## Smooths the start and end of a loop so it repeats without a click.
static func _make_loopable(out: PackedFloat32Array, fade_seconds: float) -> void:
	var f: int = int(fade_seconds * RATE)
	var n: int = out.size()
	for i: int in f:
		var w: float = float(i) / float(f)
		var tail: float = out[n - f + i]
		out[i] = out[i] * w + tail * (1.0 - w)
	out.resize(n - f)


# --- Recipes ---------------------------------------------------------------------

## Tank gun: crack, blast body, deep thump, rolling rumble and echo.
static func _gun(length: float, sub0: float, sub1: float, body_tau: float, tail_tau: float, weight: float) -> PackedFloat32Array:
	var out := _buffer(length)
	_noise(out, 0.0, 0.35, 0.003, 5000.0, 2500.0, 0.0003, 700.0)         # sharp crack
	_noise(out, 0.0, 1.0, body_tau, 1700.0, 220.0, 0.0008)              # blast body
	_tone(out, 0.0, 1.4 * weight, body_tau * 1.6, sub0 * 2.2, sub0)      # punch
	_tone(out, 0.004, 1.3 * weight, body_tau * 3.5, sub0, sub1)          # deep thump
	_noise(out, 0.01, 0.7 * weight, tail_tau, 380.0, 80.0, 0.02)         # rumble tail
	_drive(out, 1.3 + weight * 0.4)
	if length > 1.0:
		_echo(out, [0.24, 0.47, 0.83], [0.32, 0.18, 0.1])
	return out


## Explosion: a deep boom, roaring fireball, crackling debris and a long echo.
static func _explosion(length: float) -> PackedFloat32Array:
	var out := _buffer(length)
	_noise(out, 0.0, 0.35, 0.005, 5000.0, 2000.0, 0.0003, 400.0)
	_noise(out, 0.0, 1.0, 0.3, 1500.0, 140.0, 0.004)
	_tone(out, 0.0, 1.6, 0.35, 70.0, 26.0, 0.003)
	_noise(out, 0.05, 0.8, 0.9, 320.0, 60.0, 0.05)
	_clicks(out, 0.05, 1.4, 30, 0.12, 2500.0)
	_drive(out, 1.8)
	_echo(out, [0.3, 0.62], [0.3, 0.15])
	return out


## Metal hit: a heavy clank of steel plate (inharmonic, quickly damped).
static func _clank(length: float) -> PackedFloat32Array:
	var out := _buffer(length)
	_noise(out, 0.0, 0.5, 0.01, 5000.0, 2000.0, 0.0003, 500.0)
	var freqs: Array[float] = [310.0, 587.0, 1043.0, 1760.0, 2630.0]
	for k: int in freqs.size():
		var f: float = freqs[k] * _rng.randf_range(0.97, 1.03)
		_tone(out, 0.0, 0.5 / float(k + 1), 0.16 / float(k + 1) + 0.03, f, f, 0.0005)
	_tone(out, 0.0, 1.0, 0.07, 140.0, 80.0)
	_drive(out, 1.3)
	return out


## Ricochet: the whining "zing" of a shell glancing off armor.
static func _ricochet(length: float) -> PackedFloat32Array:
	var out := _buffer(length)
	_noise(out, 0.0, 0.7, 0.01, 8000.0, 3000.0, 0.0003, 800.0)
	_tone(out, 0.0, 0.5, 0.08, 1500.0, 1500.0, 0.0005)   # the clang of the hit
	var phase: float = 0.0
	var n: int = out.size()
	for i: int in n:
		var t: float = float(i) / RATE
		var f: float = lerpf(3400.0, 1100.0, pow(t / (float(n) / RATE), 0.6)) * (1.0 + 0.02 * sin(t * 90.0))
		phase += f / RATE
		var env: float = minf(t / 0.02, 1.0) * exp(-t / 0.16)
		out[i] += sin(phase * TAU) * 0.35 * env
	return out


## A shell smashing into stone or wood, with bits raining down.
static func _debris_hit(length: float, bright: float, tau: float, pieces: int) -> PackedFloat32Array:
	var out := _buffer(length)
	_noise(out, 0.0, 0.4, 0.004, 5000.0, 2500.0, 0.0003, 500.0)
	_noise(out, 0.0, 1.0, tau, bright, bright * 0.25, 0.001)
	_tone(out, 0.0, 1.1, 0.08, 120.0, 60.0)
	_clicks(out, 0.04, length * 0.6, pieces, 0.15, bright)
	_drive(out, 1.3)
	return out


## A shell slamming into sand: a dull thump and a spray of dirt.
static func _dirt(length: float, weight: float) -> PackedFloat32Array:
	var out := _buffer(length)
	_noise(out, 0.0, 0.3, 0.004, 4000.0, 1500.0, 0.0003, 400.0)
	_tone(out, 0.0, 1.5 * weight, 0.1 * weight, 95.0, 45.0)
	_noise(out, 0.0, 0.9, 0.08 * weight, 1100.0, 200.0, 0.002)
	_noise(out, 0.04, 0.12, 0.18 * weight, 2200.0, 800.0, 0.03, 800.0)   # sand pattering down
	_drive(out, 1.4)
	return out


## A wall collapsing: a heavy rumble with chunks tumbling.
static func _crumble(length: float) -> PackedFloat32Array:
	var out := _buffer(length)
	_tone(out, 0.0, 1.2, 0.2, 80.0, 40.0)
	_noise(out, 0.0, 1.0, 0.6, 700.0, 130.0, 0.03)
	_clicks(out, 0.02, length * 0.8, 45, 0.18, 2000.0)
	_drive(out, 1.4)
	return out


## Repair kit picked up: a couple of tool clanks and a latch.
static func _tools(length: float) -> PackedFloat32Array:
	var out := _buffer(length)
	for at: float in [0.0, 0.11, 0.27]:
		_noise(out, at, 0.5, 0.004, 8000.0, 3000.0, 0.0003, 900.0)
		_tone(out, at, 0.35, 0.05, 1180.0 + at * 600.0, 1180.0 + at * 600.0, 0.0005)
		_tone(out, at, 0.25, 0.04, 2470.0, 2470.0, 0.0005)
	return out


## Field repair: a wrench ratcheting.
static func _ratchet(length: float) -> PackedFloat32Array:
	var out := _buffer(length)
	for k: int in 6:
		_noise(out, float(k) * 0.045, 0.6, 0.003, 7000.0, 3000.0, 0.0003, 1200.0)
	return out


## Radio message: a squelch of static and soft beeps (0 Hz = pause).
static func _radio(beeps: Array, length: float) -> PackedFloat32Array:
	var out := _buffer(length)
	_noise(out, 0.0, 0.25, 0.04, 3000.0, 2500.0, 0.002, 700.0)
	for k: int in beeps.size():
		var f: float = beeps[k]
		if f > 0.0:
			_tone(out, 0.06 + float(k) * 0.11, 0.25, 0.05, f, f, 0.004)
	_noise(out, length - 0.12, 0.2, 0.03, 3000.0, 2500.0, 0.002, 700.0)
	return out


## Defeat: a crackle of dying radio static.
static func _radio_static(length: float) -> PackedFloat32Array:
	var out := _buffer(length)
	_noise(out, 0.0, 0.5, 0.5, 3200.0, 1800.0, 0.01, 600.0)
	_clicks(out, 0.0, length, 30, 0.3, 4000.0)
	_tone(out, 0.1, 0.25, 0.4, 330.0, 220.0, 0.02)
	return out


## Menu click.
static func _click(length: float) -> PackedFloat32Array:
	var out := _buffer(length)
	_noise(out, 0.0, 0.6, 0.004, 6000.0, 3000.0, 0.0003, 800.0)
	_tone(out, 0.0, 0.3, 0.015, 900.0, 900.0, 0.0005)
	return out


## Diesel engine: firing pulses (28 a second) over a low growl. Loops.
static func _engine(seconds: float) -> PackedFloat32Array:
	var fade: float = 0.1
	var out := _buffer(seconds + fade)
	var pulses: int = int(28.0 * (seconds + fade))
	for k: int in pulses:
		var at: float = float(k) / 28.0 + _rng.randf_range(-0.0015, 0.0015)
		if at < seconds + fade - 0.03:
			_tone(out, at, 0.5 * _rng.randf_range(0.8, 1.0), 0.012, 110.0, 70.0, 0.001)
			_noise(out, at, 0.15, 0.01, 900.0, 300.0, 0.001)
	_noise(out, 0.0, 0.35, 99.0, 250.0, 250.0, 0.001)
	_drive(out, 1.4)
	_make_loopable(out, fade)
	return out


## Crackling fire. Loops.
static func _fire(seconds: float) -> PackedFloat32Array:
	var fade: float = 0.2
	var out := _buffer(seconds + fade)
	_noise(out, 0.0, 0.4, 99.0, 700.0, 700.0, 0.001)
	_clicks(out, 0.0, seconds + fade - 0.02, 70, 0.5, 3000.0)
	_make_loopable(out, fade)
	return out

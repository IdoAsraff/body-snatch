extends Node
## Generated sounds (no assets) and helpers to play them in 3D.

const RATE := 22050

var streams := {}
var world: Node3D  # set by the game; positional sounds are parented here
var _hum: AudioStreamPlayer
var _creak_timer := 0.0
var ambience_on := false
var creak_area := Rect2(0, 0, 28, 13.5)


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	streams["hum"] = _hum_wav()
	streams["creak"] = _creak_wav(rng)
	streams["pop"] = _make(_sweep(0.12, 700.0, 180.0, 0.6))
	streams["scrape"] = _scrape_wav(rng)
	streams["step"] = _make(_thump(rng, 0.12, 70.0, 0.7))
	streams["growl"] = _growl_wav(rng)
	streams["crunch"] = _crunch_wav(rng)
	streams["bang"] = _bang_wav(rng)
	streams["beep"] = _make(_tone(0.16, 1050.0, 0.5))
	streams["click"] = _make(_tone(0.04, 2400.0, 0.4))
	streams["key"] = _make(_tone(0.05, 1500.0, 0.3))
	streams["clunk"] = _make(_thump(rng, 0.15, 140.0, 0.5))
	_hum = AudioStreamPlayer.new()
	_hum.stream = streams["hum"]
	add_child(_hum)


func start_ambience() -> void:
	ambience_on = true
	_hum.volume_db = Config.f("hum_db")
	if not _hum.playing:
		_hum.play()
	_creak_timer = randf_range(Config.f("creak_min"), Config.f("creak_max"))


func stop_ambience() -> void:
	ambience_on = false
	_hum.stop()


func _process(dt: float) -> void:
	if not ambience_on:
		return
	_hum.volume_db = Config.f("hum_db")
	_creak_timer -= dt
	if _creak_timer <= 0.0:
		_creak_timer = randf_range(Config.f("creak_min"), maxf(Config.f("creak_min"), Config.f("creak_max")))
		var p := Vector3(randf_range(creak_area.position.x, creak_area.end.x), 2.8,
				randf_range(creak_area.position.y, creak_area.end.y))
		play_at("creak", p, 60.0, -6.0)


## Plays a one-shot sound at a world position, audible within `audible_range` metres.
func play_at(sound: String, pos: Vector3, audible_range: float, vol_db := 0.0) -> AudioStreamPlayer3D:
	if world == null or not is_instance_valid(world) or not streams.has(sound):
		return null
	var p := make_player(sound, audible_range, vol_db)
	world.add_child(p)
	p.global_position = pos
	p.finished.connect(p.queue_free)
	p.play()
	return p


func make_player(sound: String, audible_range: float, vol_db := 0.0) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = streams[sound]
	set_range(p, audible_range)
	p.volume_db = vol_db
	return p


func set_range(p: AudioStreamPlayer3D, audible_range: float) -> void:
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	p.max_distance = audible_range
	p.unit_size = maxf(1.0, audible_range * 0.3)


func play_ui(sound: String, vol_db := 0.0) -> void:
	var p := AudioStreamPlayer.new()
	p.stream = streams[sound]
	p.volume_db = vol_db
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


# --- synthesis ---

func _make(s: PackedFloat32Array, loop := false) -> AudioStreamWAV:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	var data := PackedByteArray()
	data.resize(s.size() * 2)
	for i in s.size():
		data.encode_s16(i * 2, int(clampf(s[i], -1.0, 1.0) * 32767.0))
	w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = s.size()
	return w


func _buf(sec: float) -> PackedFloat32Array:
	var s := PackedFloat32Array()
	s.resize(int(sec * RATE))
	return s


func _tone(sec: float, freq: float, amp: float) -> PackedFloat32Array:
	var s := _buf(sec)
	for i in s.size():
		var t := float(i) / RATE
		var env := minf(1.0, t * 200.0) * minf(1.0, (sec - t) * 60.0)
		s[i] = sin(TAU * freq * t) * amp * env
	return s


func _sweep(sec: float, f0: float, f1: float, amp: float) -> PackedFloat32Array:
	var s := _buf(sec)
	var ph := 0.0
	for i in s.size():
		var t := float(i) / RATE
		ph += TAU * lerpf(f0, f1, t / sec) / RATE
		s[i] = sin(ph) * amp * (1.0 - t / sec)
	return s


func _thump(rng: RandomNumberGenerator, sec: float, freq: float, amp: float) -> PackedFloat32Array:
	var s := _buf(sec)
	var lp := 0.0
	for i in s.size():
		var t := float(i) / RATE
		lp = lerpf(lp, rng.randf_range(-1, 1), 0.08)
		var env := exp(-t * 35.0)
		s[i] = (sin(TAU * freq * t) * 0.7 + lp * 1.5) * amp * env
	return s


func _hum_wav() -> AudioStreamWAV:
	var sec := 4.0
	var s := _buf(sec)
	for i in s.size():
		var t := float(i) / RATE
		s[i] = (sin(TAU * 50.0 * t) * 0.35 + sin(TAU * 100.0 * t) * 0.15 + sin(TAU * 150.0 * t) * 0.05) \
				* (0.85 + 0.15 * sin(TAU * 0.25 * t))
	return _make(s, true)


func _creak_wav(rng: RandomNumberGenerator) -> AudioStreamWAV:
	var sec := 0.9
	var s := _buf(sec)
	var ph := 0.0
	for i in s.size():
		var t := float(i) / RATE
		var f := 180.0 + 120.0 * sin(TAU * 1.3 * t) + rng.randf_range(-20, 20)
		ph += f / RATE
		var saw := fmod(ph, 1.0) * 2.0 - 1.0
		var grit := 0.5 + 0.5 * sin(TAU * 31.0 * t)
		var env := sin(PI * t / sec)
		s[i] = saw * grit * env * 0.35
	return _make(s)


func _scrape_wav(rng: RandomNumberGenerator) -> AudioStreamWAV:
	var sec := 1.0
	var s := _buf(sec)
	var lp := 0.0
	for i in s.size():
		var t := float(i) / RATE
		lp = lerpf(lp, rng.randf_range(-1, 1), 0.25)
		s[i] = lp * 0.5 * (0.7 + 0.3 * sin(TAU * 6.0 * t))
	return _make(s, true)


func _growl_wav(rng: RandomNumberGenerator) -> AudioStreamWAV:
	var sec := 1.3
	var s := _buf(sec)
	var ph := 0.0
	var lp := 0.0
	for i in s.size():
		var t := float(i) / RATE
		ph += (65.0 + 15.0 * sin(TAU * 2.0 * t)) / RATE
		var saw := fmod(ph, 1.0) * 2.0 - 1.0
		lp = lerpf(lp, rng.randf_range(-1, 1), 0.05)
		var am := 0.6 + 0.4 * sin(TAU * 11.0 * t)
		s[i] = (saw * 0.6 + lp * 2.0) * am * sin(PI * t / sec) * 0.6
	return _make(s)


func _crunch_wav(rng: RandomNumberGenerator) -> AudioStreamWAV:
	var sec := 0.35
	var s := _buf(sec)
	for i in s.size():
		var t := float(i) / RATE
		var burst := 1.0 if fmod(t, 0.07) < 0.025 else 0.15
		s[i] = rng.randf_range(-1, 1) * burst * 0.5 * (1.0 - t / sec)
	return _make(s)


func _bang_wav(rng: RandomNumberGenerator) -> AudioStreamWAV:
	var sec := 0.7
	var s := _buf(sec)
	var lp := 0.0
	for i in s.size():
		var t := float(i) / RATE
		lp = lerpf(lp, rng.randf_range(-1, 1), 0.3)
		s[i] = (lp * 1.6 * exp(-t * 9.0) + sin(TAU * 55.0 * t) * exp(-t * 6.0) * 0.8)
	return _make(s)

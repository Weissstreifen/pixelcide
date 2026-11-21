extends Node
## Procedural retro sound effects. Everything is synthesized at startup - no audio files.

const RATE := 22050

var _streams := {}
var _players3d: Array[AudioStreamPlayer3D] = []
var _players2d: Array[AudioStreamPlayer] = []
var _next3d := 0
var _next2d := 0
var _rng := RandomNumberGenerator.new()


## Every sound is synthesized at this fraction of full scale, so many at once don't clip.
const HEADROOM := 0.45
const SETTINGS := "user://settings.cfg"

var muted := false

## Test and dev runs are silent: --mute, or any automated mode.
const SILENT_ARGS := ["--mute", "--autoshot", "--soak", "--net-bot", "--net-shots", "--bake-nav", "--viewpoints"]


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		for s in SILENT_ARGS:
			if a == s or a.begins_with(s + "="):
				_silent = true
	_setup_bus()
	_load_user_volume()
	_rng.randomize()
	_build()
	for k in 24:
		var p := AudioStreamPlayer3D.new()
		p.unit_size = 8.0
		p.max_distance = 120.0
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		add_child(p)
		_players3d.append(p)
	for k in 8:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players2d.append(p)
	_apply_volume()
	Tuning.changed.connect(func(key: String) -> void:
		if key == "game.volume":
			_apply_volume())
	Tuning.reloaded.connect(func() -> void:
		_load_user_volume()   # a Feel Studio reload keeps your own volume
		_apply_volume())


func _apply_volume() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(0.0001, Tuning.f("game.volume"))))
	AudioServer.set_bus_mute(0, muted or _silent)


## The master bus tames the synth: a gentle low-pass takes the sting out of the noise, a limiter
## keeps many sounds at once from clipping.
func _setup_bus() -> void:
	if AudioServer.get_bus_effect_count(0) > 0:
		return
	var lp := AudioEffectLowPassFilter.new()
	lp.cutoff_hz = 7000.0
	AudioServer.add_bus_effect(0, lp)
	var lim := AudioEffectHardLimiter.new()
	lim.ceiling_db = -3.0
	AudioServer.add_bus_effect(0, lim)


## Your own volume, kept in user://settings.cfg (not in the Feel Studio file that goes into the repo).
func set_volume(v: float) -> void:
	Tuning.set_value("game.volume", clampf(v, 0.0, 1.0))
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	cfg.set_value("audio", "volume", Tuning.f("game.volume"))
	cfg.save(SETTINGS)


func toggle_mute() -> void:
	muted = not muted
	_apply_volume()


func _load_user_volume() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS) == OK and cfg.has_section_key("audio", "volume"):
		Tuning.set_value("game.volume", float(cfg.get_value("audio", "volume")))


var _silent := false


func play(sound: String, pitch_var := 0.0, volume_db := 0.0) -> void:
	if not _streams.has(sound):
		return
	var p := _players2d[_next2d]
	_next2d = (_next2d + 1) % _players2d.size()
	p.stream = _streams[sound]
	p.pitch_scale = 1.0 + _rng.randf_range(-pitch_var, pitch_var)
	p.volume_db = volume_db
	p.play()


func play_at(sound: String, pos: Vector3, pitch_var := 0.0, volume_db := 0.0) -> void:
	if not _streams.has(sound) or not is_inside_tree():
		return
	var p := _players3d[_next3d]
	_next3d = (_next3d + 1) % _players3d.size()
	p.stream = _streams[sound]
	p.global_position = pos
	p.pitch_scale = 1.0 + _rng.randf_range(-pitch_var, pitch_var)
	p.volume_db = volume_db
	p.play()


# --------------------------------------------------------------------------- synthesis

func _build() -> void:
	_streams["shot_pistol"] = _mix([_noise(0.14, 0.55, 0.35), _sweep(320, 90, 0.1, 0.35, true)])
	_streams["shot_mg"] = _mix([_noise(0.09, 0.7, 0.3), _sweep(260, 120, 0.07, 0.25, true)])
	_streams["shot_shotgun"] = _mix([_noise(0.32, 0.25, 0.5), _sweep(120, 40, 0.25, 0.6, false)])
	_streams["shot_sniper"] = _mix([_noise(0.5, 0.35, 0.45), _sweep(1100, 50, 0.35, 0.45, true)])
	_streams["shot_rocket"] = _mix([_noise(0.45, 0.25, 0.5), _sweep(160, 70, 0.4, 0.45, false)])
	_streams["shot_crossbow"] = _mix([_sweep(900, 220, 0.16, 0.45, true), _noise(0.08, 0.6, 0.2)])
	_streams["shot_saw"] = _mix([_sweep(300, 1400, 0.18, 0.3, true), _noise(0.12, 0.7, 0.2)])
	_streams["saw_bounce"] = _mix([_sweep(2200, 1800, 0.06, 0.18, true), _noise(0.03, 0.9, 0.15)])
	_streams["saw_hit"] = _mix([_sweep(1600, 500, 0.12, 0.3, true), _noise(0.1, 0.5, 0.3)])
	_streams["bolt_hit"] = _mix([_sweep(260, 90, 0.08, 0.5, true), _noise(0.05, 0.4, 0.3)])
	_streams["explosion"] = _mix([_noise(1.0, 0.08, 0.8), _sweep(70, 25, 0.9, 0.7, false)])
	_streams["jump"] = _wav(_sweep(200, 420, 0.09, 0.18, true))
	_streams["land"] = _wav(_noise(0.07, 0.15, 0.4))
	_streams["hit"] = _wav(_sweep(900, 900, 0.04, 0.25, true))
	_streams["headshot"] = _mix([_sweep(1400, 1400, 0.07, 0.25, true), _sweep(700, 700, 0.07, 0.15, true)])
	_streams["kill"] = _concat([_sweep(660, 660, 0.06, 0.25, true), _sweep(1320, 1320, 0.1, 0.25, true)])
	_streams["pickup"] = _concat([_sweep(523, 523, 0.05, 0.2, true), _sweep(659, 659, 0.05, 0.2, true), _sweep(784, 784, 0.08, 0.2, true)])
	_streams["reload"] = _concat([_noise(0.03, 0.9, 0.3), _silence(0.12), _noise(0.04, 0.6, 0.35)])
	_streams["empty"] = _wav(_noise(0.03, 0.9, 0.3))
	_streams["pin"] = _wav(_sweep(1200, 1200, 0.03, 0.2, true))
	_streams["throw"] = _wav(_noise(0.12, 0.3, 0.2))
	_streams["pad"] = _wav(_sweep(180, 900, 0.25, 0.3, true))
	_streams["slide"] = _wav(_noise(0.3, 0.1, 0.25))
	_streams["mantle"] = _wav(_noise(0.08, 0.2, 0.25))
	_streams["bounce"] = _wav(_sweep(420, 300, 0.04, 0.2, true))
	_streams["hurt"] = _wav(_sweep(220, 110, 0.12, 0.3, true))
	_build_announcer()
	_streams["switch"] = _concat([_noise(0.02, 0.9, 0.2), _silence(0.05), _noise(0.02, 0.9, 0.2)])


## Announcer stingers (Announcer): rising arpeggios, the bigger the streak the higher and longer.
func _build_announcer() -> void:
	_streams["ann_first_blood"] = _mix([_sweep(330, 110, 0.55, 0.3, true), _noise(0.25, 0.2, 0.25)])
	var multi := {"double_kill": 2, "multi_kill": 3, "mega_kill": 4, "ultra_kill": 5, "monster_kill": 6}
	for id in multi:
		_streams["ann_" + id] = _arp([523.0, 659.0, 784.0, 1047.0, 1319.0, 1568.0].slice(0, multi[id]), 0.07, 0.22, true)
	var spree := {"killing_spree": 392.0, "rampage": 440.0, "dominating": 494.0, "unstoppable": 523.0, "godlike": 587.0}
	for id in spree:
		var f: float = spree[id]
		_streams["ann_" + id] = _arp([f, f * 1.25, f * 1.5, f * 2.0], 0.1, 0.4, false)


## Notes one after another; the last one rings longer.
func _arp(freqs: Array, step: float, last: float, square: bool) -> AudioStreamWAV:
	var parts := []
	for k in freqs.size():
		var f: float = freqs[k]
		var d := last if k == freqs.size() - 1 else step
		parts.append(_sweep(f, f * (1.02 if k == freqs.size() - 1 else 1.0), d, 0.24, square))
		parts.append(_silence(0.015))
	return _concat(parts)


## Replaces a sound (e.g. a recorded announcer voice instead of the stinger).
func set_stream(sound: String, stream: AudioStream) -> void:
	if stream:
		_streams[sound] = stream


func _env(t: float, dur: float) -> float:
	# fast attack, exponential-ish decay
	var a := clampf(t / 0.004, 0.0, 1.0)
	var d := pow(1.0 - clampf(t / dur, 0.0, 1.0), 2.0)
	return a * d


## Lowpassed noise burst. `bright` 0..1 = filter coefficient.
func _noise(dur: float, bright: float, vol: float) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var y := 0.0
	for k in n:
		var x := _rng.randf_range(-1.0, 1.0)
		y += (x - y) * bright
		out[k] = y * _env(float(k) / RATE, dur) * vol * (1.0 + (1.0 - bright) * 2.0)
	return out


## Pitch sweep with square (or sine) wave.
func _sweep(f0: float, f1: float, dur: float, vol: float, square: bool) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	for k in n:
		var t := float(k) / n
		var f := lerpf(f0, f1, t)
		phase += f / RATE
		var s := (1.0 if fmod(phase, 1.0) < 0.5 else -1.0) if square else sin(phase * TAU)
		out[k] = s * _env(float(k) / RATE, dur) * vol
	return out


func _silence(dur: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int(dur * RATE))
	return out


func _mix(parts: Array) -> AudioStreamWAV:
	var n := 0
	for p in parts:
		n = maxi(n, p.size())
	var out := PackedFloat32Array()
	out.resize(n)
	for p in parts:
		for k in p.size():
			out[k] += p[k]
	return _wav(out)


func _concat(parts: Array) -> AudioStreamWAV:
	var out := PackedFloat32Array()
	for p in parts:
		out.append_array(p)
	return _wav(out)


func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for k in samples.size():
		var v := int(clampf(samples[k] * HEADROOM, -1.0, 1.0) * 32000.0)
		bytes.encode_s16(k * 2, v)
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = bytes
	return w

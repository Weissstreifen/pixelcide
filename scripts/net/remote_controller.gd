class_name RemoteController
extends Node
## Draws another player from their STATE messages. States are played back in the *sender's* clock:
## we estimate the offset between their clock and ours (lowest one-way sample = least delayed) and
## render `delay` ms behind their newest state, interpolating between the two states around that time.
## The delay adapts: one send interval plus twice the measured jitter (25..120 ms). When a state is
## late, the fighter is extrapolated along its velocity for up to 100 ms.

const SEND_INTERVAL_MS := 1000.0 / 60.0

var fighter: Fighter
var net_id := -1
var spawn_seq := -1
var seen_spawn := false    # got a SPAWN (or the first snapshot of an already living player)
var _states: Array = []     # dictionaries sorted by t (sender ms, unwrapped)
var _offset := 0.0          # our ms - their ms (best estimate)
var _offset_init := false
var _jitter := 4.0
var _delay := 50.0
var _last_t := -1.0
var _wrap := 0.0
var _weapon := -1
var stat_frames := 0
var stat_extrap := 0
var stat_delay_sum := 0.0


func attach(f: Fighter, id: int) -> void:
	fighter = f
	net_id = id
	f.controller = self
	f.puppet = true
	f.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


## A SPAWN arrived: forget the old life; only states of this spawn count from now on.
## (_last_t and the clock wrap are kept, so late states of the old life stay rejected.)
func on_spawn(seq: int) -> void:
	seen_spawn = true
	spawn_seq = seq
	_states.clear()


func delay_ms() -> float:
	return _delay


## A STATE from the snapshot. `t` is the sender's u32 clock.
func push_state(t_raw: int, seq: int, pos: Vector3, vel: Vector3, yaw: float, pitch: float,
		flags: int, weapon: int, vis: float) -> void:
	# unwrap the u32 clock
	var t := float(t_raw) + _wrap
	if _last_t >= 0.0 and t < _last_t - 2147483648.0:
		_wrap += 4294967296.0
		t += 4294967296.0
	if _last_t >= 0.0 and t <= _last_t:
		return   # old or duplicate
	_last_t = t
	if seq != spawn_seq:
		return   # from another life (late, or before its SPAWN reached us)
	var now := float(Time.get_ticks_msec())
	var sample := now - t
	if not _offset_init:
		_offset = sample
		_offset_init = true
	elif sample < _offset:
		_offset = sample            # a faster packet: that's closer to the true offset
	else:
		_offset += (sample - _offset) * 0.002   # drift slowly up (clock drift, route changes)
	_jitter = lerpf(_jitter, clampf(sample - _offset, 0.0, 200.0), 0.05)
	if not _states.is_empty() and (_states[-1].flags & 32) != (flags & 32):
		_states.clear()   # teleported: jump there instead of sliding across the map
	_states.append({"t": t, "pos": pos, "vel": vel, "yaw": yaw, "pitch": pitch, "flags": flags,
		"weapon": weapon, "vis": vis})
	while _states.size() > 40:
		_states.pop_front()
	if weapon != _weapon and weapon >= 0 and weapon < NetGame.WEAPON_IDS.size() and NetGame.WEAPON_IDS[weapon] in Weapons.IDS:
		_weapon = weapon
		fighter.weapon = NetGame.WEAPON_IDS[weapon]


func _process(delta: float) -> void:
	if fighter == null or _states.is_empty():
		return
	var want := clampf(SEND_INTERVAL_MS + 2.0 * _jitter + 4.0, 25.0, 120.0)
	_delay = lerpf(_delay, want, 1.0 - exp(-2.0 * delta))
	var render_t := float(Time.get_ticks_msec()) - _offset - _delay
	var a: Dictionary = _states[0]
	var b: Dictionary = _states[0]
	for k in range(_states.size() - 1, -1, -1):
		if _states[k].t <= render_t:
			a = _states[k]
			b = _states[mini(k + 1, _states.size() - 1)]
			break
	var pos: Vector3
	var yaw: float
	var pitch: float
	var vis: float
	if fighter.alive:
		stat_frames += 1
		stat_delay_sum += _delay
	if a == b and render_t > a.t and fighter.alive:
		stat_extrap += 1
	if a == b:
		# newest state is older than render time: extrapolate a little
		var dt := clampf((render_t - a.t) / 1000.0, 0.0, 0.1)
		pos = a.pos + a.vel * dt
		yaw = a.yaw
		pitch = a.pitch
		vis = a.vis
	else:
		var w := clampf((render_t - a.t) / maxf(1.0, b.t - a.t), 0.0, 1.0)
		pos = a.pos.lerp(b.pos, w)
		yaw = lerp_angle(a.yaw, b.yaw, w)
		pitch = lerpf(a.pitch, b.pitch, w)
		vis = lerpf(a.vis, b.vis, w)
	var s: Dictionary = b if a != b and render_t - a.t > (b.t - a.t) * 0.5 else a
	var f := fighter
	f.global_position = pos
	f.velocity = s.vel
	f.yaw = yaw
	f.pitch = pitch
	var ducked: bool = s.flags & 1 != 0
	if ducked != f.ducked:
		f.ducked = ducked
		f.apply_shape()
	f.puppet_on_floor = s.flags & 2 != 0
	f.sliding = s.flags & 4 != 0
	f.zoomed = s.flags & 8 != 0
	f.cooking = s.flags & 16 != 0
	f.paper.rotation = Vector3(0, yaw, 0)
	f.paper.animate(delta, f.ducked, f.puppet_on_floor, f.hspeed())
	f.paper.vis_offset = vis
	f.paper.apply_pose()


func speed_mult() -> float:
	return 1.0

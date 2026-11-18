class_name BotController
extends Node
## Simple deathmatch bot. Sees only targets whose paper plane is not edge-on to it
## (same rule as the player's eyes), wanders between waypoints, strafes, jumps when blocked.

var fighter: Fighter
var target: Fighter
var _rng := RandomNumberGenerator.new()
var _think := 0.0
var _reaction := 0.0
var _goal := Vector3.ZERO
var _goal_t := 0.0
var _strafe := 1.0
var _strafe_t := 0.0
var _aim_err := Vector2.ZERO
var _aim_err_t := 0.0
var _fire_toggle := false
var _grenade_hold := 0.0
var _stuck_t := 0.0
var _last_pos := Vector3.ZERO
var _jump_hold := 0.0
var _crouch_hold := 0.0


func attach(f: Fighter) -> void:
	fighter = f
	f.controller = self
	_rng.randomize()
	_pick_goal()


func speed_mult() -> float:
	return Tuning.f("bots.speed_mult")


func _pick_goal() -> void:
	var wps: Array[Vector3] = Game.instance.level.waypoints
	if wps.is_empty():
		_goal = Vector3.ZERO
	else:
		_goal = wps[_rng.randi() % wps.size()]
	_goal_t = 10.0


func on_pickup(_kind: String) -> void:
	pass


func update_input(f: Fighter, delta: float) -> void:
	var c := f.cmd
	c.look_abs = true
	c.yaw = f.yaw
	c.pitch = f.pitch
	c.move = Vector2.ZERO
	c.jump = false
	c.crouch = false
	c.fire = false
	c.alt = false
	if not f.alive:
		c.grenade = false
		_grenade_hold = 0.0
		target = null
		return
	if Tuning.b("bots.frozen"):
		c.grenade = false
		return

	_think -= delta
	if _think <= 0.0:
		_think = 0.25
		_choose_target()

	# --- movement goal
	_goal_t -= delta
	var flat_goal := Vector3(_goal.x, f.global_position.y, _goal.z)
	if f.global_position.distance_to(flat_goal) < 1.5 or _goal_t <= 0.0:
		_pick_goal()
	var move_dir := (_goal - f.global_position)
	move_dir.y = 0.0
	move_dir = move_dir.normalized()

	var want_yaw := f.yaw
	var want_pitch := 0.0
	if target:
		var tp := target.center() + Vector3(0, 0.25, 0)
		var to := tp - f.eye_position()
		var dist := to.length()
		_aim_err_t -= delta
		if _aim_err_t <= 0.0:
			_aim_err_t = _rng.randf_range(0.3, 0.8)
			var e := Tuning.f("bots.aim_error")
			_aim_err = Vector2(_rng.randf_range(-e, e), _rng.randf_range(-e, e))
		want_yaw = atan2(-to.x, -to.z) + deg_to_rad(_aim_err.x)
		want_pitch = atan2(to.y, Vector2(to.x, to.z).length()) + deg_to_rad(_aim_err.y)
		# combat movement: keep a preferred distance + strafe
		_strafe_t -= delta
		if _strafe_t <= 0.0:
			_strafe_t = _rng.randf_range(0.4, 1.4)
			_strafe = -_strafe if _rng.randf() < 0.7 else _strafe
		var flat_to := Vector3(to.x, 0, to.z).normalized()
		var side := flat_to.cross(Vector3.UP)
		var pref := 12.0
		var approach := 0.0
		if dist > pref + 4.0:
			approach = 1.0
		elif dist < pref - 6.0:
			approach = -0.6
		move_dir = (flat_to * approach + side * _strafe).normalized()
		_pick_weapon(f, dist)
		# shoot
		_reaction -= delta
		var yaw_err := absf(wrapf(want_yaw - f.yaw, -PI, PI))
		if _reaction <= 0.0 and yaw_err < deg_to_rad(8.0):
			if Tuning.b(f.weapon + ".auto"):
				c.fire = true
			else:
				_fire_toggle = not _fire_toggle
				c.fire_pressed = _fire_toggle
			if f.weapon == "sniper":
				c.alt = true
				if not f.zoomed:
					c.alt_pressed = true
		# grenades
		if Tuning.b("bots.use_grenades") and f.grenades > 0 and _grenade_hold <= 0.0 \
				and dist > 8.0 and dist < 25.0 and _rng.randf() < 0.004:
			_grenade_hold = 0.35
	elif move_dir.length() > 0.1:
		want_yaw = atan2(-move_dir.x, -move_dir.z)

	if _grenade_hold > 0.0:
		_grenade_hold -= delta
		c.grenade = _grenade_hold > 0.0
		want_pitch += deg_to_rad(12.0)
	else:
		c.grenade = false

	# turn toward the wanted direction
	var k := 1.0 - exp(-Tuning.f("bots.aim_speed") * delta)
	f.yaw += wrapf(want_yaw - f.yaw, -PI, PI) * k
	f.pitch = lerpf(f.pitch, clampf(want_pitch, -1.4, 1.4), k)
	c.yaw = f.yaw
	c.pitch = f.pitch

	# convert world move dir into local wish
	var b := Basis.from_euler(Vector3(0, f.yaw, 0))
	c.move = Vector2(b.x.dot(move_dir), -b.z.dot(move_dir))

	# obstacles: jump (+ duck jump) when blocked or stuck, jump up to higher goals
	var moved := f.global_position.distance_to(_last_pos)
	_last_pos = f.global_position
	if moved < 1.0 * delta:
		_stuck_t += delta
	else:
		_stuck_t = 0.0
	if f.is_on_floor() and (f.is_on_wall() or _stuck_t > 0.3 or (_goal.y - f.global_position.y > 0.8 and _rng.randf() < 0.05)):
		c.jump_pressed = true
		_jump_hold = 0.4
		_crouch_hold = 0.6 if _rng.randf() < 0.5 else 0.0
	if _stuck_t > 2.5:
		_pick_goal()
		_stuck_t = 0.0
	if _jump_hold > 0.0:
		_jump_hold -= delta
		c.jump = true
	if _crouch_hold > 0.0:
		_crouch_hold -= delta
		c.crouch = not f.is_on_floor()


func _choose_target() -> void:
	var best: Fighter = null
	var best_d := Tuning.f("bots.view_dist")
	for o in Game.instance.fighters:
		if o == fighter or not o.alive or o.is_dummy:
			continue
		var d := fighter.eye_position().distance_to(o.center())
		if d > best_d:
			continue
		if not _can_see(o):
			continue
		best = o
		best_d = d
	if best != target:
		target = best
		_reaction = Tuning.f("bots.reaction")


func _can_see(o: Fighter) -> bool:
	var from := fighter.eye_position()
	var to := o.center()
	var dir := (to - from).normalized()
	# paper rule: edge-on fighters are invisible
	var o_fwd := Basis.from_euler(Vector3(0, o.yaw, 0)) * Vector3.FORWARD
	if absf(o_fwd.dot(dir)) < 0.12:
		return false
	var q := PhysicsRayQueryParameters3D.create(from, to, Fighter.LAYER_WORLD)
	return fighter.get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _pick_weapon(f: Fighter, dist: float) -> void:
	var want := "pistol"
	if _usable(f, "mg"):
		want = "mg"
	# hysteresis: keep the shotgun / sniper a bit beyond the switch distance
	var close := 11.0 if f.weapon == "shotgun" else 9.0
	var far := 24.0 if f.weapon == "sniper" else 28.0
	if dist < close and _usable(f, "shotgun"):
		want = "shotgun"
	elif dist > far and _usable(f, "sniper"):
		want = "sniper"
	if want != f.weapon:
		f.cmd.select_slot = Weapons.slot_of(want)


func _usable(f: Fighter, id: String) -> bool:
	if not f.has_weapon(id):
		return false
	var a := f.ammo_of(id)
	return Weapons.infinite(id) or a.mag + a.reserve > 0

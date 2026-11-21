class_name BotController
extends Node
## Deathmatch bot. Sees only targets whose paper plane is not edge-on to it (same rule as the
## player's eyes). With a baked nav graph (levels/<name>.nav) it runs the parkour routes: walks,
## jumps gaps, duck-jumps through windows and onto high steps, takes jump pads, and goes for
## pickups it needs. Without one it wanders between waypoints and jumps when blocked.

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
# nav graph following
var _path := PackedInt32Array()
var _pi := 0                 # index in _path of the node we are heading to
var _man := NavManeuver.new()
var _leg_t := 0.0
var _leg_limit := 4.0
var _replan_cd := 0.0
var _chase_t := 0.0
var _teleported := false
var _leg_kind := "walk"
static var stats := {}       # soak statistics: "done:<kind>", "fail:<kind>", "max_y"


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


## A teleporter moved us: the path continues from the exit, plan again from here.
func on_teleport() -> void:
	_teleported = true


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

	var nav: NavGraph = Game.instance.nav
	if nav:
		_update_nav(f, nav, delta)
		return

	# --- movement goal (no nav graph: wander between waypoints)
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


# =========================================================================== nav graph

func _update_nav(f: Fighter, nav: NavGraph, delta: float) -> void:
	var c := f.cmd
	_replan_cd -= delta
	_leg_t += delta * (0.35 if target else 1.0)   # strafing in a fight slows legs down
	# where to go
	if target:
		_chase_t -= delta
		var dist := f.global_position.distance_to(target.global_position)
		if _chase_t <= 0.0 and dist > 14.0:
			_chase_t = 2.0
			_plan(f, nav, target.global_position)
	if _teleported and _path.size() > 0:
		_teleported = false
		_replan_cd = 0.0
		_plan(f, nav, nav.points[_path[_path.size() - 1]])
	if _pi >= _path.size():
		_plan(f, nav, _pick_nav_goal(f, nav))
	var dir := Vector3.ZERO
	if _pi < _path.size():
		var p := nav.points[_path[_pi]]
		var d := p - f.global_position
		var flat := Vector2(d.x, d.z).length()
		var on_pad := nav.is_pad(_path[_pi]) and flat < 1.4 and absf(d.y) < 1.5   # the pad launches us on contact
		if (flat < 0.9 and d.y > -1.2 and d.y < 0.8) or on_pad:
			stats["done:" + _man.kind] = stats.get("done:" + _man.kind, 0) + 1
			stats["max_y"] = maxf(stats.get("max_y", 0.0), f.global_position.y)
			_pi += 1
			_start_leg(nav)
		elif _leg_t > _leg_limit or (_leg_kind != "teleport" and ((_leg_kind != "pad" and f.is_on_floor() and d.y > 3.5 and flat < 2.0) or (_leg_kind != "pad" and f.global_position.y < p.y - 4.0))):
			var why := "timeout" if _leg_t > _leg_limit else ("under" if d.y > 3.5 else "fell")
			var fk := "fail:%s:%s%s" % [_leg_kind, why, ":combat" if target else ""]
			stats[fk] = stats.get(fk, 0) + 1
			_plan(f, nav, nav.points[_path[_path.size() - 1]])   # fell off or stuck: plan again from here
		if _pi < _path.size():
			dir = _man.move_dir(f)
	# aim: at the target, else where we run
	var want_yaw := f.yaw
	var want_pitch := 0.0
	if target:
		var aim := _aim_at(f, target, delta)
		want_yaw = aim.x
		want_pitch = aim.y
		_pick_weapon(f, f.eye_position().distance_to(target.center()))
		_shoot(f, want_yaw, f.eye_position().distance_to(target.center()), delta)
		# dodge: strafe on open ground when the leg is a plain walk
		if f.is_on_floor() and _man.kind == "walk" and f.global_position.distance_to(target.global_position) < 20.0:
			_strafe_t -= delta
			if _strafe_t <= 0.0:
				_strafe_t = _rng.randf_range(0.4, 1.2)
				_strafe = -_strafe if _rng.randf() < 0.7 else _strafe
			var to := target.global_position - f.global_position
			var side := Vector3(to.x, 0, to.z).normalized().cross(Vector3.UP)
			dir = (dir * 0.6 + side * _strafe).normalized()
	elif dir != Vector3.ZERO:
		want_yaw = atan2(-dir.x, -dir.z)
	_grenades(f, delta)
	if _grenade_hold > 0.0:
		want_pitch += deg_to_rad(12.0)
	var k := 1.0 - exp(-Tuning.f("bots.aim_speed") * delta)
	f.yaw += wrapf(want_yaw - f.yaw, -PI, PI) * k
	f.pitch = lerpf(f.pitch, clampf(want_pitch, -1.4, 1.4), k)
	c.yaw = f.yaw
	c.pitch = f.pitch
	_man.drive(f, dir, delta)


func _plan(f: Fighter, nav: NavGraph, goal: Vector3) -> void:
	if _replan_cd > 0.0 and _pi < _path.size():
		return
	_replan_cd = 0.5
	var s := nav.nearest(f.global_position)
	var g := nav.nearest(goal, 40.0)
	_path = nav.find_path(s, g)
	_pi = 0
	_start_leg(nav)


func _start_leg(nav: NavGraph) -> void:
	_leg_t = 0.0
	if _pi >= _path.size():
		return
	var kind := "walk"
	_leg_limit = 4.0
	if _pi > 0:
		var a := _path[_pi - 1]
		for l in nav.links[a]:
			if l[0] == _path[_pi]:
				kind = l[1]
				_leg_limit = 1.5 + l[2] * 2.0
				break
	_leg_kind = kind
	if kind == "teleport":
		# stand on the pad (the node before); the teleporter takes us to the exit, then we plan again
		_man.start("walk", nav.points[_path[_pi - 1]])
		_leg_limit = 3.0
		return
	_man.start("walk" if kind == "pad" or kind == "drop" else kind, nav.points[_path[_pi]])


## Where to go: health when hurt, weapons it lacks, else somewhere random (high places now and then).
func _pick_nav_goal(f: Fighter, nav: NavGraph) -> Vector3:
	var best: Pickup = null
	var best_d := INF
	for p in Game.instance.level.pickups:
		if not p.available():
			continue
		var want := false
		if p.kind == "health":
			want = f.health < Tuning.f("char.max_health") * 0.6
		elif p.kind.begins_with("weapon:"):
			want = not f.has_weapon(p.kind.substr(7))
		elif p.kind == "grenade":
			want = f.grenades < 1
		var d := f.global_position.distance_to(p.global_position)
		if want and d < best_d:
			best_d = d
			best = p
	if best and _rng.randf() < 0.8:
		return best.global_position
	var i := _rng.randi() % nav.points.size()
	if _rng.randf() < 0.35:
		for k in 8:
			var j := _rng.randi() % nav.points.size()
			if nav.points[j].y > 3.0:
				i = j
				break
	return nav.points[i]


## Returns (yaw, pitch) to aim at the target, with the bot's aim error.
func _aim_at(f: Fighter, t: Fighter, delta: float) -> Vector2:
	var tp := t.center() + Vector3(0, 0.25, 0)
	if f.weapon == "rocket":
		tp = t.global_position + Vector3(0, 0.2, 0)   # rockets: aim at the feet (splash)
	elif f.weapon == "saw":
		# blades fly straight: lead the target
		tp += t.velocity * f.eye_position().distance_to(tp) / maxf(1.0, Tuning.f("saw.speed"))
	elif f.weapon == "crossbow":
		# bolts: lead the target and aim above it for the drop
		var flight := f.eye_position().distance_to(tp) / maxf(1.0, Tuning.f("crossbow.speed"))
		tp += t.velocity * flight + Vector3.UP * 0.5 * Tuning.f("crossbow.gravity") * flight * flight
	var to := tp - f.eye_position()
	_aim_err_t -= delta
	if _aim_err_t <= 0.0:
		_aim_err_t = _rng.randf_range(0.3, 0.8)
		var e := Tuning.f("bots.aim_error")
		_aim_err = Vector2(_rng.randf_range(-e, e), _rng.randf_range(-e, e))
	return Vector2(atan2(-to.x, -to.z) + deg_to_rad(_aim_err.x),
		atan2(to.y, Vector2(to.x, to.z).length()) + deg_to_rad(_aim_err.y))


func _shoot(f: Fighter, want_yaw: float, dist: float, delta: float) -> void:
	var c := f.cmd
	_reaction -= delta
	var yaw_err := absf(wrapf(want_yaw - f.yaw, -PI, PI))
	if _reaction <= 0.0 and yaw_err < deg_to_rad(8.0):
		if Tuning.b(f.weapon + ".auto"):
			c.fire = true
		else:
			_fire_toggle = not _fire_toggle
			c.fire_pressed = _fire_toggle
	if Tuning.b("bots.use_grenades") and f.grenades > 0 and _grenade_hold <= 0.0 \
			and dist > 8.0 and dist < 25.0 and _rng.randf() < 0.004:
		_grenade_hold = 0.35


func _grenades(f: Fighter, delta: float) -> void:
	if _grenade_hold > 0.0:
		_grenade_hold -= delta
		f.cmd.grenade = _grenade_hold > 0.0
	else:
		f.cmd.grenade = false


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
	# the crossbow, the saw launcher up close, the rocket launcher at medium range (with hysteresis so it doesn't flip back and forth)
	var want := "crossbow"
	var lo := 5.0 if f.weapon == "rocket" else 6.0
	var hi := 32.0 if f.weapon == "rocket" else 28.0
	if dist > lo and dist < hi and _usable(f, "rocket"):
		want = "rocket"
	# saw blades up close (with hysteresis too)
	if dist < (14.0 if f.weapon == "saw" else 11.0) and _usable(f, "saw"):
		want = "saw"
	if want != f.weapon and _usable(f, want):
		f.cmd.select_slot = Weapons.slot_of(want)


func _usable(f: Fighter, id: String) -> bool:
	if not f.has_weapon(id):
		return false
	var a := f.ammo_of(id)
	return Weapons.infinite(id) or a.mag + a.reserve > 0

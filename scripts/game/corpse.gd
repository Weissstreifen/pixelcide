class_name Corpse
extends Node3D
## A crossbow kill: the paper body flies along the bolt and is pinned flat to the wall behind it (with the
## bolt through it), then swings a little on the pin and its legs dangle. Without a wall within
## crossbow.pin_distance it tips over backwards onto the floor. Purely visual; it fades after
## crossbow.corpse_time.

enum Phase { FLY, PINNED, FALL, LYING }

var paper: PaperBody
var _phase := Phase.FLY
var _swing: Node3D
var _from := Vector3.ZERO     # chest position at the kill
var _pin := Vector3.ZERO      # where the bolt goes into the wall
var _normal := Vector3.ZERO
var _fly_t := 0.0
var _fly_time := 0.0
var _dir := Vector3.FORWARD
var _theta := 0.0             # swing around the pin
var _omega := 0.0
var _leg := 0.0               # leg flap angle
var _leg_v := 0.0
var _fall_t := 0.0
var _life := 10.0
var _chest := 0.9
var _bolt: Bolt
var _start_basis := Basis()
var _pin_basis := Basis()
var _rng := RandomNumberGenerator.new()


## Replaces the dead fighter `victim`; `dir` is the bolt's flight direction.
static func spawn(victim: Fighter, dir: Vector3) -> Corpse:
	var c := Corpse.new()
	Game.instance.add_child(c)
	c._setup(victim, dir)
	return c


func _setup(victim: Fighter, dir: Vector3) -> void:
	_rng.randomize()
	_life = Tuning.f("crossbow.corpse_time")
	_dir = dir.normalized() if dir.length() > 0.01 else Vector3.FORWARD
	_swing = Node3D.new()
	add_child(_swing)
	paper = PaperBody.new()
	_swing.add_child(paper)
	paper.setup(victim.paper.front_sprite, victim.paper.back_sprite, victim.paper.swaps)
	paper.set_held_weapon("")
	paper.dead = true   # the dead frame of the sheet
	paper.apply_pose()
	_chest = paper.standing_height() * 0.6
	_from = victim.global_position + Vector3.UP * _chest
	# facing the shooter (front against the flight), like the fighter was hit
	var back := -Vector3(_dir.x, 0, _dir.z).normalized()
	if back.length() < 0.1:
		back = Vector3.FORWARD
	_start_basis = Basis.looking_at(back, Vector3.UP)   # local -Z (the paper's front) toward the shooter
	# a wall behind? (along the bolt, a little flattened so bodies don't pin into the ceiling)
	var reach := Tuning.f("crossbow.pin_distance")
	var hit := {}
	if reach > 0.0:
		var d := Vector3(_dir.x, clampf(_dir.y, -0.35, 0.35), _dir.z).normalized()
		var q := PhysicsRayQueryParameters3D.create(_from, _from + d * reach, Fighter.LAYER_WORLD)
		hit = get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty() and absf(hit.normal.y) < 0.6:
		_pin = hit.position
		_normal = hit.normal
		_fly_time = _from.distance_to(_pin) / maxf(1.0, Tuning.f("crossbow.pin_speed"))
		_phase = Phase.FLY
		var up := (Vector3.UP - _normal * Vector3.UP.dot(_normal)).normalized()
		_pin_basis = Basis(up.cross(-_normal).normalized(), up, -_normal)   # flat on the wall, front out
		# hangs from its chest: the pivot is the chest, the paper hangs below it
		global_transform = Transform3D(_start_basis, _from)
		paper.position = Vector3(0, -_chest, 0)
	else:
		_phase = Phase.FALL
		global_transform = Transform3D(_start_basis, victim.global_position)
	_leg = 0.6
	_leg_v = _rng.randf_range(-2.0, 2.0)


func _process(delta: float) -> void:
	_life -= delta
	if _life <= 0.0:
		scale = scale.lerp(Vector3(0.01, 0.01, 0.01), 1.0 - exp(-12.0 * delta))
		if _life < -0.5:
			if is_instance_valid(_bolt):
				_bolt.queue_free()
			queue_free()
		return
	match _phase:
		Phase.FLY:
			_fly_t += delta
			var k := clampf(_fly_t / maxf(0.01, _fly_time), 0.0, 1.0)
			global_transform = Transform3D(_start_basis.slerp(_pin_basis, k).orthonormalized(),
				_from.lerp(_pin + _normal * 0.06, k))
			if k >= 1.0:
				_pin_now()
		Phase.PINNED:
			# a damped pendulum around the bolt, legs dangling
			_omega += (-18.0 * sin(_theta) - 1.6 * _omega) * delta
			_theta += _omega * delta
			_swing.rotation.z = _theta
			_dangle(delta)
		Phase.FALL:
			_fall_t += delta
			var k := clampf(_fall_t / 0.45, 0.0, 1.0)
			# tips over backwards (along the bolt) and slides a little
			paper.rotation.x = -k * k * PI * 0.5
			global_position += Vector3(_dir.x, 0, _dir.z).normalized() * (1.0 - k) * 3.0 * delta
			_dangle(delta)
			if k >= 1.0:
				_phase = Phase.LYING
		Phase.LYING:
			_dangle(delta)


## Pinned: the body lies flat on the wall (front out), hanging from the bolt at its chest.
func _pin_now() -> void:
	_phase = Phase.PINNED
	var n := _normal
	global_transform = Transform3D(_pin_basis, _pin + n * 0.06)
	_swing.rotation = Vector3.ZERO
	_omega = _rng.randf_range(-2.5, 2.5) + Vector3(_dir.x, 0, _dir.z).dot(_pin_basis.x) * 2.0
	_leg_v = 4.0
	Sfx.play_at("bolt_hit", _pin, 0.1)
	# the bolt through the body into the wall
	_bolt = Bolt.new()
	_bolt.setup(null, _dir)
	_bolt.ghost = true
	Game.instance.add_child(_bolt)
	_bolt.decorate(_pin + _dir * 0.1, _dir)


func _dangle(delta: float) -> void:
	if paper.flap_pivot == null:
		return
	_leg_v += (-30.0 * _leg - 2.5 * _leg_v) * delta
	_leg += _leg_v * delta
	paper.flap_pivot.rotation.x = _leg

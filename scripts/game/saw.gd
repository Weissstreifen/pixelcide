class_name Saw
extends Node3D
## A saw blade from the saw launcher: flies straight (saw.gravity, 0 by default), bounces off walls,
## floors and ceilings (saw.bounces times, keeping saw.bounce_keep of its speed each time) and is gone
## after saw.life seconds. The first fighter it touches takes saw.damage and the blade disappears.
## After its first bounce it can hit the one who threw it (saw.self_hit, saw.self_damage_mult).
##
## Fighters are hit with the same pixel-exact paper test as everything else, but with a fat ray: the
## center plus 4 rays saw.hit_radius off to the sides (a blade is not a point).
## Another player's saw online is a ghost: it flies and bounces the same way (same level, same start)
## but does no damage; the shooter's client judges hits (favor the shooter).

var shooter: Fighter
var velocity := Vector3.ZERO
var gid := 0xFFFF
var ghost := false
var bounces := 0
var _life := 3.0
var _done := false
var _mesh: MeshInstance3D
var _flown := 0.0          # hidden until it is clear of the shooter's view
var _spark_t := 0.0


func setup(p_shooter: Fighter, p_velocity: Vector3) -> void:
	shooter = p_shooter
	velocity = p_velocity
	_life = Tuning.f("saw.life")
	# a flat disc lying horizontally (seen from above and below, edge-on at eye level), spinning around Y
	_mesh = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	var size := Tuning.f("saw.size")
	plane.size = Vector2(size, size)
	_mesh.mesh = plane
	_mesh.material_override = Tiles.sprite_material(Tiles.texture("saw"), false, true)
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	_mesh.visible = false
	add_child(_mesh)


func _process(delta: float) -> void:
	_mesh.rotation.y = wrapf(_mesh.rotation.y + Tuning.f("saw.spin") * delta, 0.0, TAU)


func launch_at(pos: Vector3) -> void:
	global_position = pos
	reset_physics_interpolation()


func _physics_process(delta: float) -> void:
	if _done:
		return
	_life -= delta
	if _life <= 0.0:
		_vanish()
		return
	velocity.y -= Tuning.f("saw.gravity") * delta
	var left := velocity.length() * delta
	var game := Game.instance
	# a fast blade can bounce more than once in a tick (into a corner)
	for k in 4:
		if left <= 0.0001:
			break
		var dir := velocity.normalized()
		var pos := global_position
		var world := {}
		var q := PhysicsRayQueryParameters3D.create(pos, pos + dir * left, Fighter.LAYER_WORLD)
		world = get_world_3d().direct_space_state.intersect_ray(q)
		var reach := left if world.is_empty() else pos.distance_to(world.position)
		var hit := _fighter_hit(pos, dir, reach)
		if not hit.is_empty():
			_hit_fighter(hit, dir)
			return
		if world.is_empty():
			global_position = pos + dir * left
			_flown += left
			break
		# bounce: mirror the velocity on the surface, lose some speed
		var n: Vector3 = world.normal
		global_position = world.position + n * 0.04
		_flown += reach
		left -= reach
		velocity = velocity.bounce(n) * Tuning.f("saw.bounce_keep")
		left *= Tuning.f("saw.bounce_keep")
		bounces += 1
		Sfx.play_at("saw_bounce", world.position, 0.15)
		game.effects.spark(world.position, 0.25)
		if bounces > Tuning.i("saw.bounces") or velocity.length() < 2.0:
			_vanish()
			return
	if not _mesh.visible and _flown > 0.6:
		_mesh.visible = true
		reset_physics_interpolation()


## The nearest fighter the blade touches on this step: the center ray and 4 rays around it.
func _fighter_hit(from: Vector3, dir: Vector3, max_d: float) -> Dictionary:
	var me: Fighter = shooter if is_instance_valid(shooter) else null
	var can_hit_self := bounces > 0 and Tuning.b("saw.self_hit")
	var r := Tuning.f("saw.hit_radius")
	var side := dir.cross(Vector3.UP)
	if side.length() < 0.01:
		side = Vector3.RIGHT
	side = side.normalized()
	var up := side.cross(dir).normalized()
	var offsets := [Vector3.ZERO]
	if r > 0.0:
		offsets.append_array([side * r, -side * r, up * r, -up * r])
	var best := {}
	var best_d := max_d
	for f: Fighter in Game.instance.fighters:
		if not f.alive or (f == me and not can_hit_self):
			continue
		var c := f.center()
		var t := (c - from).dot(dir)
		if t < -2.0 or t > max_d + 2.0 or (from + dir * t).distance_to(c) > 2.5 + r:
			continue
		for o: Vector3 in offsets:
			var h := f.paper.ray_hit(from + o, dir, best_d)
			if not h.is_empty() and h.dist < best_d:
				best_d = h.dist
				best = {"pos": h.pos, "fighter": f, "head": h.head, "dist": h.dist}
	return best


## `hit.dist` is how far along this step it hit (damage falloff counts the whole flight, bounces included).
func _hit_fighter(hit: Dictionary, dir: Vector3) -> void:
	var target: Fighter = hit.fighter
	var game := Game.instance
	var me: Fighter = shooter if is_instance_valid(shooter) else null
	if not ghost:
		var dmg := Tuning.f("saw.damage") * Weapons.falloff("saw", _flown + hit.dist)
		if target == me:
			dmg *= Tuning.f("saw.self_damage_mult")
		game.apply_hit(target, dmg, me, "saw", hit.head)
	game.spawn_blood(hit.pos, -dir)
	Sfx.play_at("saw_hit", hit.pos, 0.1)
	_done = true
	queue_free()


func _vanish() -> void:
	_done = true
	if _mesh.visible:
		Game.instance.effects.spark(global_position, 0.4)
	queue_free()

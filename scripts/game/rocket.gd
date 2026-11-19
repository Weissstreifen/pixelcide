class_name Rocket
extends Node3D
## A rocket: flies straight, explodes on the first thing it touches (world or a paper fighter, tested
## with the same pixel-exact hitscan as bullets). Flying close past a grenade sets the grenade off
## (rocket.detonates_grenades), so you can blow up a grenade in mid air.
## Another player's rocket online is a ghost: it only flies; their EXPLODE message makes the blast.

var shooter: Fighter
var velocity := Vector3.ZERO
var gid := 0xFFFF
var ghost := false
var _life := 5.0
var _done := false
var _sprite: MeshInstance3D
var _trail_t := 0.0
var _flown := 0.0        # hidden until it is clear of the shooter's view


func setup(p_shooter: Fighter, p_velocity: Vector3) -> void:
	shooter = p_shooter
	velocity = p_velocity
	_life = Weapons.stat("rocket", "range") / maxf(1.0, velocity.length())
	# two crossed sprite planes along the flight direction (nose forward), like the crossbow bolt
	_sprite = MeshInstance3D.new()
	var len := 0.5
	var w := 0.19
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	for side in [Vector3.UP, Vector3.RIGHT]:
		var a: Vector3 = side * w
		var nose := Vector3(0, 0, -len * 0.5)   # local -Z = the flight direction
		var tail := Vector3(0, 0, len * 0.5)
		verts.append_array([nose - a, nose + a, tail + a, nose - a, tail + a, tail - a])
		uvs.append_array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_sprite.mesh = m
	_sprite.material_override = Tiles.sprite_material(Tiles.texture("rocket"), false, true)
	_sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sprite.visible = false
	add_child(_sprite)
	var light := OmniLight3D.new()
	light.light_color = Color("ffa300")
	light.light_energy = 1.2
	light.omni_range = 3.0
	add_child(light)


## Called right after it is placed: point along the flight at once, no interpolation from the spawn.
func launch_at(pos: Vector3) -> void:
	global_position = pos
	var dir := velocity.normalized()
	if dir.length() > 0.001:
		var up := Vector3.UP if absf(dir.y) < 0.99 else Vector3.RIGHT
		global_transform = Transform3D(Basis.looking_at(dir, up), pos)
	reset_physics_interpolation()


func _physics_process(delta: float) -> void:
	if _done:
		return
	_life -= delta
	if _life <= 0.0:
		if ghost:
			queue_free()
		else:
			_explode(global_position)
		return
	var step := velocity * delta
	var dist := step.length()
	var dir := step / maxf(dist, 0.0001)
	var game := Game.instance
	if not ghost and Tuning.b("rocket.detonates_grenades"):
		for n in game.get_children():
			if n is Grenade and not n.ghost and not n._done:
				# closest distance of the grenade to this step's segment
				var to: Vector3 = n.global_position - global_position
				var t := clampf(to.dot(dir), 0.0, dist)
				if (global_position + dir * t).distance_to(n.global_position) < 0.6:
					n._explode()
					_explode(global_position + dir * t)
					return
	var hit := game.hitscan(shooter if is_instance_valid(shooter) else null, global_position, dir, dist)
	if not hit.is_empty():
		if ghost:
			_done = true
			queue_free()   # the shooter's EXPLODE message makes the real blast
		else:
			_explode(hit.pos - dir * 0.08)
		return
	global_position += step
	_flown += dist
	if not _sprite.visible and _flown > 0.8:
		_sprite.visible = true
	_trail_t -= delta
	if _trail_t <= 0.0:
		_trail_t = 0.04
		game.effects.spark(global_position - dir * 0.3, 0.12)


func _explode(at: Vector3) -> void:
	if _done:
		return
	_done = true
	Game.instance.explode(at, shooter if is_instance_valid(shooter) else null, gid, true, "rocket")
	queue_free()

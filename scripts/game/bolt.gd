class_name Bolt
extends Node3D
## A crossbow bolt: flies fast with a little drop (crossbow.gravity), tested every tick with the same
## pixel-exact hitscan as bullets. A hit on a fighter does the crossbow's damage (one shot); a hit on the
## world sticks there for a while. Another player's bolt online is a ghost: it only flies and sticks;
## their own client judges the hit (favor the shooter).

var shooter: Fighter
var velocity := Vector3.ZERO
var gid := 0xFFFF
var ghost := false
var _life := 5.0
var _stuck := -1.0       # >= 0: stuck in a wall, seconds left
var _mesh: MeshInstance3D


func setup(p_shooter: Fighter, p_velocity: Vector3) -> void:
	shooter = p_shooter
	velocity = p_velocity
	_life = Weapons.stat("crossbow", "range") / maxf(1.0, velocity.length())
	# two crossed quads with the bolt sprite (pixel art from both sides and from above)
	_mesh = MeshInstance3D.new()
	var len := 0.6
	var w := 0.075
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	for side in [Vector3.UP, Vector3.RIGHT]:
		var a: Vector3 = side * w
		# the tip is at the origin, the shaft trails behind it (local +Z, against the flight direction)
		verts.append_array([-a, a, Vector3(0, 0, len) + a, -a, Vector3(0, 0, len) + a, Vector3(0, 0, len) - a])
		uvs.append_array([Vector2(1, 1), Vector2(1, 0), Vector2(0, 0), Vector2(1, 1), Vector2(0, 0), Vector2(0, 1)])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_mesh.mesh = m
	_mesh.material_override = Tiles.sprite_material(Tiles.texture("bolt"), false, false)
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh)


func _physics_process(delta: float) -> void:
	if _stuck >= 0.0:
		_stuck -= delta
		if _stuck < 0.0:
			queue_free()
		return
	_life -= delta
	if _life <= 0.0:
		queue_free()
		return
	velocity.y -= Tuning.f("crossbow.gravity") * delta
	var step := velocity * delta
	var dist := step.length()
	var dir := step / maxf(dist, 0.0001)
	_face(dir)
	var game := Game.instance
	var hit := game.hitscan(shooter if is_instance_valid(shooter) else null, global_position, dir, dist)
	if hit.is_empty():
		global_position += step
		return
	var target: Fighter = hit.get("fighter")
	if target:
		if not ghost:
			var dmg := Weapons.stat("crossbow", "damage") * (Weapons.stat("crossbow", "head_mult") if hit.head else 1.0)
			game.apply_hit(target, dmg, shooter if is_instance_valid(shooter) else null, "crossbow", hit.head)
		game.spawn_blood(hit.pos, -dir)
		Sfx.play_at("bolt_hit", hit.pos, 0.1)
		queue_free()
		return
	# the world: stick in it (the tip a little inside, the shaft sticking out)
	global_position = hit.pos + dir * 0.1
	_stuck = Tuning.f("crossbow.stick_time")
	Sfx.play_at("bolt_hit", hit.pos, 0.1)


func _face(dir: Vector3) -> void:
	if dir.length() < 0.001:
		return
	var up := Vector3.UP if absf(dir.y) < 0.99 else Vector3.RIGHT
	global_transform = Transform3D(Basis.looking_at(dir, up), global_position)

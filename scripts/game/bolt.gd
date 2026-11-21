class_name Bolt
extends Node3D
## A crossbow bolt: flies fast with a little drop (crossbow.gravity), tested every tick with the same
## pixel-exact hitscan as bullets. A hit on a fighter does the crossbow's damage (one shot). A bolt in a
## wall sticks and is a small ledge you can stand on (bolt ladders); every player keeps their
## `crossbow.persistent_bolts` newest stuck bolts, a new one removes the oldest.
## Another player's bolt online is a ghost: it flies and waits; their BOLT_STUCK message says exactly
## where it stuck (everyone gets the same ledges), their own client judges hits (favor the shooter).

var shooter: Fighter
var velocity := Vector3.ZERO
var gid := 0xFFFF
var ghost := false
var _life := 5.0
var stuck := false
var _wait_t := -1.0      # ghost that hit the world: waits for the shooter's BOLT_STUCK
var _mesh: MeshInstance3D
var _body: StaticBody3D
var _mat: StandardMaterial3D
var _light: OmniLight3D
var _cool := -1.0        # stuck: seconds since it hit (it cools from red-hot to dark metal)
var _ember_t := 0.0
var _trail: Trail       # a short glowing streak behind the shaft while it flies
var _flown := 0.0        # hidden until it is clear of the shooter's view (the shaft trails behind the tip)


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
	# red-hot metal (like Half-Life 2's): unshaded so it glows, with a light; it cools down when stuck
	_mat = Tiles.sprite_material(Tiles.texture("bolt"), false, true)
	_mesh.material_override = _mat
	_light = OmniLight3D.new()
	_light.light_color = Color("ff6a1a")
	_light.light_energy = 1.4
	_light.omni_range = 2.5
	_light.position = Vector3(0, 0, 0.3)
	add_child(_light)
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mesh.visible = false
	add_child(_mesh)
	if Tuning.f("crossbow.trail_time") > 0.0:
		_trail = Trail.new()
		_trail.life = Tuning.f("crossbow.trail_time")
		add_child(_trail)


## Called right after it is placed: face the flight direction at once (no frame with the wrong
## rotation, no interpolation from the spawn transform).
func launch_at(pos: Vector3) -> void:
	global_position = pos
	_face(velocity.normalized())
	reset_physics_interpolation()


func _physics_process(delta: float) -> void:
	if stuck:
		_cool_down(delta)
		return
	if _wait_t >= 0.0:
		_wait_t -= delta
		if _wait_t < 0.0:
			queue_free()   # the shooter's bolt went elsewhere (it hit someone)
		return
	_life -= delta
	if _life <= 0.0:
		_end_trail()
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
		_flown += dist
		_ember_t -= delta
		if _ember_t <= 0.0 and _flown > 1.0:
			_ember_t = 0.03
			game.effects.spark(global_position + global_transform.basis.z * 0.5, 0.06)
		if not _mesh.visible and _flown > 1.0:
			_mesh.visible = true
			reset_physics_interpolation()
		if _trail and _mesh.visible:
			_trail.add(global_position + global_transform.basis.z * 0.6)   # from the end of the shaft
		return
	var target: Fighter = hit.get("fighter")
	if target:
		target.last_hit_dir = dir
		target.last_hit_ms = Time.get_ticks_msec()
		if not ghost:
			var dmg := Weapons.stat("crossbow", "damage") * (Weapons.stat("crossbow", "head_mult") if hit.head else 1.0)
			game.apply_hit(target, dmg, shooter if is_instance_valid(shooter) else null, "crossbow", hit.head)
		game.spawn_blood(hit.pos, -dir)
		Sfx.play_at("bolt_hit", hit.pos, 0.1)
		_end_trail()
		queue_free()
		return
	# the world: stick in it (the tip a little inside, the shaft sticking out)
	Sfx.play_at("bolt_hit", hit.pos, 0.1)
	_end_trail()
	if ghost:
		global_position = hit.pos + dir * 0.1
		_wait_t = 2.0
		return
	stick(hit.pos + dir * 0.1, dir)
	if game.net and shooter == game.player:
		game.net.send_bolt_stuck(gid, global_position, dir)


## Stuck in the world at `tip`, pointing along `dir`. A bolt in a wall (not the floor or ceiling) is a
## small ledge; the game keeps only the newest few per player.
func stick(tip: Vector3, dir: Vector3) -> void:
	stuck = true
	_cool = 0.0
	_wait_t = -1.0
	global_position = tip
	_face(dir)
	_mesh.visible = true
	reset_physics_interpolation()
	if absf(dir.normalized().y) < 0.8 and Tuning.b("crossbow.standable"):
		_body = StaticBody3D.new()
		_body.collision_layer = Fighter.LAYER_WORLD
		_body.collision_mask = 0
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(0.4, 0.1, 0.5)   # a bit wider than the bolt, so landing on it is fair
		cs.shape = box
		cs.position = Vector3(0, 0, 0.35)   # the part outside the wall
		_body.add_child(cs)
		add_child(_body)
	Game.instance.register_stuck_bolt(self)


## Only a picture: a bolt stuck at `tip` (through a pinned body). No ledge, not counted per player.
func decorate(tip: Vector3, dir: Vector3) -> void:
	stuck = true
	_wait_t = -1.0
	global_position = tip
	_face(dir)
	_mesh.visible = true
	_cool = 0.0
	reset_physics_interpolation()


## Stuck bolts cool down: the glow fades to dark metal over crossbow.cool_time, the light goes out.
func _cool_down(delta: float) -> void:
	if _cool < 0.0:
		return
	_cool += delta
	var t := clampf(_cool / maxf(0.1, Tuning.f("crossbow.cool_time")), 0.0, 1.0)
	_mat.albedo_color = Color.WHITE.lerp(Color(0.32, 0.3, 0.34), t)
	_light.light_energy = 1.4 * (1.0 - t)
	_light.visible = t < 1.0
	if t >= 1.0:
		_cool = -1.0


func _end_trail() -> void:
	if _trail:
		_trail.release()
		_trail = null


func _face(dir: Vector3) -> void:
	if dir.length() < 0.001:
		return
	var up := Vector3.UP if absf(dir.y) < 0.99 else Vector3.RIGHT
	global_transform = Transform3D(Basis.looking_at(dir, up), global_position)

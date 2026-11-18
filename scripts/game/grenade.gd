class_name Grenade
extends RigidBody3D

var thrower: Fighter
var fuse := 1.5
var gid := 0xFFFF          # network id (per thrower)
var ghost := false         # another player's grenade: only shown; their EXPLODE message blows it up
var _done := false
var _bounce_cd := 0.0


func setup(p_thrower: Fighter, vel: Vector3, p_fuse: float) -> void:
	thrower = p_thrower
	fuse = p_fuse
	collision_layer = Fighter.LAYER_GRENADE
	collision_mask = Fighter.LAYER_WORLD
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 2
	gravity_scale = Tuning.f("grenade.gravity_scale") * Tuning.f("move.gravity") / 9.8
	var pm := PhysicsMaterial.new()
	pm.bounce = Tuning.f("grenade.bounce")
	pm.friction = Tuning.f("grenade.friction")
	physics_material_override = pm
	angular_damp = 2.0
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.12
	shape.shape = sphere
	add_child(shape)
	var spr := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.4, 0.4)
	spr.mesh = q
	spr.material_override = Tiles.sprite_material(Tiles.texture("grenade"))
	spr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(spr)
	linear_velocity = vel
	body_entered.connect(_on_body_entered)


func _physics_process(delta: float) -> void:
	fuse -= delta
	_bounce_cd -= delta
	if ghost:
		if fuse < -1.0:
			queue_free()   # the EXPLODE message got lost or the thrower left
		return
	if fuse <= 0.0:
		_explode()


func _on_body_entered(_body: Node) -> void:
	if Tuning.b("grenade.impact_detonate") and not ghost:
		_explode()
		return
	if _bounce_cd <= 0.0 and linear_velocity.length() > 2.0:
		_bounce_cd = 0.1
		Sfx.play_at("bounce", global_position, 0.1)


func _explode() -> void:
	if _done:
		return
	_done = true
	Game.instance.explode(global_position, thrower if is_instance_valid(thrower) else null, gid)
	queue_free()

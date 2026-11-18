class_name Pickup
extends Area3D
## kind: "weapon:<id>", "health", "ammo", "grenade"

var kind := "health"
var _respawn := 0.0
var _sprite: MeshInstance3D
var _t := 0.0


func setup(p_kind: String) -> void:
	kind = p_kind
	collision_layer = Fighter.LAYER_TRIGGER
	collision_mask = Fighter.LAYER_FIGHTER
	monitorable = false
	var shape := CollisionShape3D.new()
	var s := CylinderShape3D.new()
	s.radius = 0.8
	s.height = 1.6
	shape.shape = s
	shape.position.y = 0.8
	add_child(shape)
	_sprite = MeshInstance3D.new()
	var q := QuadMesh.new()
	var tex: Texture2D
	if kind.begins_with("weapon:"):
		var id := kind.substr(7)
		tex = Tiles.texture("pickup_" + id, Tiles.PICKUP[id])
		q.size = Vector2(1.2, 0.6)
	else:
		tex = Tiles.texture(kind, Tiles.MISC[kind])
		q.size = Vector2(0.6, 0.6)
	_sprite.mesh = q
	_sprite.material_override = Tiles.sprite_material(tex, true, true)
	_sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_sprite)
	body_entered.connect(_on_body)


func _process(delta: float) -> void:
	_t += delta
	_sprite.position.y = 0.7 + sin(_t * 2.5) * 0.12
	if _respawn > 0.0:
		_respawn -= delta
		if _respawn <= 0.0:
			_sprite.visible = true
			for b in get_overlapping_bodies():
				_on_body(b)


func available() -> bool:
	return _respawn <= 0.0


func _on_body(body: Node) -> void:
	if not available() or not body is Fighter:
		return
	var f: Fighter = body
	if not f.alive or f.is_dummy:
		return
	var taken := false
	match kind:
		"health":
			var mx := Tuning.f("char.max_health")
			if f.health < mx:
				f.health = minf(mx, f.health + 25.0)
				taken = true
		"ammo":
			for id in f.inventory:
				if f.give_ammo(id, maxi(1, Tuning.i(id + ".mag"))):
					taken = true
		"grenade":
			if f.grenades < Tuning.i("grenade.max"):
				f.grenades += 1
				taken = true
		_:
			taken = f.give_weapon(kind.substr(7))
	if taken:
		_sprite.visible = false
		_respawn = Tuning.f("game.health_respawn") if kind == "health" else Tuning.f("game.pickup_respawn")
		Sfx.play_at("pickup", global_position)
		if f.controller and f.controller.has_method("on_pickup"):
			f.controller.on_pickup(kind)

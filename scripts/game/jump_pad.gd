class_name JumpPad
extends Area3D
## A jump pad: launches fighters with `launch_velocity`. Shown (like a teleporter) by a see-through yellow
## column with small yellow arrows (assets/sprites/pad_arrow.png) bubbling up inside it.

const COLUMN_HEIGHT := 1.8
const ARROW_SPEED := Vector2(1.0, 1.8)   # m/s, random per arrow

var launch_velocity := Vector3(0, 14, 0)
var _cd := {}
var _size := Vector2(2, 2)
var _arrows: Array = []   # [Sprite3D, speed, wobble phase]
var _rng := RandomNumberGenerator.new()


func setup(size: Vector2, vel: Vector3) -> void:
	launch_velocity = vel
	collision_layer = Fighter.LAYER_TRIGGER
	collision_mask = Fighter.LAYER_FIGHTER
	monitorable = false
	var shape := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(size.x, 0.5, size.y)
	shape.shape = b
	shape.position.y = 0.25
	add_child(shape)
	body_entered.connect(_on_body)
	_size = size
	_build_effect()


func _build_effect() -> void:
	# the column: a square tube (a 4-sided cylinder turned 45 degrees, scaled to the pad), no caps
	var col := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.6
	cyl.bottom_radius = 0.7071
	cyl.height = COLUMN_HEIGHT
	cyl.radial_segments = 4
	cyl.rings = 1
	cyl.cap_top = false
	cyl.cap_bottom = false
	col.mesh = cyl
	var cmat := StandardMaterial3D.new()
	cmat.albedo_color = Color(1.0, 0.85, 0.15, 0.12)
	cmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	col.material_override = cmat
	col.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	col.transform = Transform3D(Basis.from_scale(Vector3(_size.x, 1, _size.y)) * Basis(Vector3.UP, PI / 4),
		Vector3(0, 0.1 + COLUMN_HEIGHT * 0.5, 0))
	add_child(col)
	# the arrows: more on a bigger pad
	var tex := Tiles.texture("pad_arrow")
	var n := clampi(int(_size.x * _size.y * 1.2), 3, 10)
	for i in n:
		var a := Sprite3D.new()
		a.texture = tex
		a.pixel_size = 0.04
		a.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		a.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y   # upright, turned to the camera
		a.shaded = false
		a.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(a)
		_arrows.append([a, 0.0, _rng.randf() * TAU])
		_respawn_arrow(i, _rng.randf() * COLUMN_HEIGHT)


func _respawn_arrow(i: int, y: float) -> void:
	var e: Array = _arrows[i]
	var inset := Vector2(maxf(0.0, _size.x * 0.5 - 0.25), maxf(0.0, _size.y * 0.5 - 0.25))
	(e[0] as Sprite3D).position = Vector3(_rng.randf_range(-inset.x, inset.x), y, _rng.randf_range(-inset.y, inset.y))
	e[1] = _rng.randf_range(ARROW_SPEED.x, ARROW_SPEED.y)


## The arrows rise, wobble a little, fade in at the bottom and out at the top, then start over.
func _process(delta: float) -> void:
	for i in _arrows.size():
		var e: Array = _arrows[i]
		var a: Sprite3D = e[0]
		var p := a.position
		p.y += float(e[1]) * delta
		if p.y > COLUMN_HEIGHT:
			_respawn_arrow(i, 0.1)
			continue
		e[2] = float(e[2]) + delta * 6.0
		p.x += sin(float(e[2])) * 0.15 * delta
		a.position = p
		var t := p.y / COLUMN_HEIGHT
		a.modulate.a = clampf(minf(t * 5.0, (1.0 - t) * 3.0), 0.0, 1.0) * 0.8


func _physics_process(_delta: float) -> void:
	for b in get_overlapping_bodies():
		_on_body(b)


func _on_body(body: Node) -> void:
	if not body is Fighter:
		return
	var now := Engine.get_physics_frames()   # physics frames, not wall time (the nav bake runs faster than real time)
	if _cd.get(body.get_instance_id(), 0) > now:
		return
	_cd[body.get_instance_id()] = now + int(0.4 * Engine.physics_ticks_per_second)
	(body as Fighter).launch(launch_velocity)

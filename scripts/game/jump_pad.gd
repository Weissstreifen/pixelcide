class_name JumpPad
extends Area3D

var launch_velocity := Vector3(0, 14, 0)
var _cd := {}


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

class_name Teleporter
extends Area3D
## A teleporter pad. Stepping on it moves you next to the pad named `target`, facing that pad's exit
## direction (`yaw`), with your horizontal speed turned to match (like Quake).

const EXIT_DIST := 1.4

var pad_name := ""
var target := ""
var yaw_deg := 0.0
var _cd := {}


func setup(p_name: String, p_target: String, p_yaw: float) -> void:
	pad_name = p_name
	target = p_target
	yaw_deg = p_yaw
	collision_layer = Fighter.LAYER_TRIGGER
	collision_mask = Fighter.LAYER_FIGHTER
	monitorable = false
	var shape := CollisionShape3D.new()
	var b := CylinderShape3D.new()
	b.radius = 0.7
	b.height = 1.0
	shape.shape = b
	shape.position.y = 0.5
	add_child(shape)
	body_entered.connect(_on_body)


## Where you arrive when you come here: in front of the pad, facing its exit direction.
func exit_point() -> Vector3:
	return global_position + exit_dir() * EXIT_DIST + Vector3(0, 0.05, 0)


func exit_dir() -> Vector3:
	var r := deg_to_rad(yaw_deg)
	return Vector3(-sin(r), 0, -cos(r))


func _physics_process(_delta: float) -> void:
	for b in get_overlapping_bodies():
		_on_body(b)


func _on_body(body: Node) -> void:
	if not body is Fighter:
		return
	var f: Fighter = body
	if f.puppet or not f.alive:
		return
	var now := Engine.get_physics_frames()
	if _cd.get(f.get_instance_id(), 0) > now:
		return
	var dest := Game.instance.level.teleporter_named(target) if Game.instance and Game.instance.level else null
	if dest == null or dest == self:
		return
	dest._cd[f.get_instance_id()] = now + int(0.5 * Engine.physics_ticks_per_second)
	f.teleport_to(dest.exit_point(), deg_to_rad(dest.yaw_deg))
	Sfx.play_at("pad", global_position, 0.1)
	Sfx.play_at("pad", dest.global_position, 0.1)
	if Game.instance.effects:
		Game.instance.effects.spark(global_position + Vector3.UP, 1.0)
		Game.instance.effects.spark(dest.exit_point() + Vector3.UP, 1.0)

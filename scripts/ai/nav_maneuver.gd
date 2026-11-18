class_name NavManeuver
extends RefCounted
## How a fighter follows one nav link (walk, jump, duck, pad, drop). The nav baker uses exactly this
## to test links, and bots use it to follow them, so a baked link is one a bot can really make.

var kind := "walk"
var target := Vector3.ZERO
var _jump_hold := 0.0
var _airborne_since_jump := false


func start(p_kind: String, p_target: Vector3) -> void:
	kind = p_kind
	target = p_target
	_jump_hold = 0.0
	_airborne_since_jump = false


## World direction to move in (y = 0, normalized or zero).
func move_dir(f: Fighter) -> Vector3:
	var d := target - f.global_position
	d.y = 0.0
	return d.normalized() if d.length() > 0.05 else Vector3.ZERO


## Fills move / jump / crouch of the fighter's command for this tick. `dir` is the world move direction
## (usually move_dir(f), bots may blend in some strafing).
func drive(f: Fighter, dir: Vector3, delta: float) -> void:
	var c := f.cmd
	var b := Basis.from_euler(Vector3(0, f.yaw, 0))
	c.move = Vector2(b.x.dot(dir), -b.z.dot(dir))
	c.jump = false
	c.crouch = false
	if kind == "jump" or kind == "duck":
		var on_floor := f.is_on_floor()
		if on_floor:
			_airborne_since_jump = false
			var rise := target.y - f.global_position.y
			var flat := Vector2(target.x - f.global_position.x, target.z - f.global_position.z).length()
			if f.is_on_wall() or _edge_ahead(f, dir) or (rise > 0.5 and flat < 2.2 + rise):
				c.jump_pressed = true
				_jump_hold = 0.35
				_airborne_since_jump = true
		if _jump_hold > 0.0:
			_jump_hold -= delta
			c.jump = true
		if kind == "duck" and not on_floor and _airborne_since_jump:
			c.crouch = true


## True when there is no floor a little ahead (a gap or a ledge to jump from).
static func _edge_ahead(f: Fighter, dir: Vector3) -> bool:
	if dir == Vector3.ZERO:
		return false
	var from := f.global_position + dir * 0.55 + Vector3.UP * 0.3
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 1.0, Fighter.LAYER_WORLD)
	return f.get_world_3d().direct_space_state.intersect_ray(q).is_empty()

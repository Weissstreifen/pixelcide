extends Node
## Dev: checks the paper collision body on Movement Lab's slit wall (slits at x -44.5 / -41.5 / -38.5 / -35.5,
## wall at z -7). Run: godot --headless --path . --fixed-fps 120 -- --level levels/movement_lab.level --mute
##   --dev-script res://scripts/dev/paper_body_test.gd

func _ready() -> void:
	_run.call_deferred()

func _place(p: Fighter, pos: Vector3, yaw_deg: float) -> void:
	p.global_position = pos
	p.velocity = Vector3.ZERO
	p.yaw = deg_to_rad(yaw_deg)
	p.body_yaw = p.yaw
	p.apply_shape()
	p.reset_physics_interpolation()
	for k in 10:
		await get_tree().physics_frame

func _walk(p: Fighter, move: Vector2, secs: float) -> void:
	var t := 0.0
	while t < secs:
		p.cmd.move = move
		await get_tree().physics_frame
		t += 1.0 / Engine.physics_ticks_per_second
	p.cmd.move = Vector2.ZERO

func _run() -> void:
	var p := Game.instance.player
	p.controller = null
	await get_tree().create_timer(0.3).timeout
	# 1) facing the wall (south, yaw 180), walking into the 0.45 m slit
	await _place(p, Vector3(-41.5, 0.05, -9.0), 180)
	await _walk(p, Vector2(0, 1), 1.5)
	print("[paper] head-on into 0.45 m slit: z %.2f (wall at -7.25..-6.75) -> %s" % [p.global_position.z, "passed" if p.global_position.z > -6.5 else "blocked"])
	# 2) sideways: face east (yaw -90), strafe right = south
	await _place(p, Vector3(-41.5, 0.05, -9.0), -90)
	await _walk(p, Vector2(1, 0), 2.0)
	print("[paper] sideways through 0.45 m slit: z %.2f -> %s" % [p.global_position.z, "passed" if p.global_position.z > -6.5 else "blocked"])
	# 3) sideways through the 0.3 m slit
	await _place(p, Vector3(-44.5, 0.05, -9.0), -90)
	await _walk(p, Vector2(1, 0), 2.0)
	print("[paper] sideways through 0.3 m slit: z %.2f -> %s" % [p.global_position.z, "passed" if p.global_position.z > -6.5 else "blocked"])
	# 4) back to the wall (facing north, yaw 0, standing south of... north of the wall facing away), then turn 90
	await _place(p, Vector3(-40.0, 0.05, -7.25 - 0.13), 0)   # body depth 0.24: back touches the wall
	var z_before := p.global_position.z
	p.yaw = deg_to_rad(90)
	for k in 5:
		await get_tree().physics_frame
	print("[paper] back to the wall, turned 90: moved %.2f m away from the wall, body yaw %.0f" % [z_before - p.global_position.z, rad_to_deg(p.body_yaw)])
	# 5) inside the 0.45 m slit sideways, try to turn head-on
	await _place(p, Vector3(-41.5, 0.05, -7.0), -90)
	p.yaw = deg_to_rad(180)
	for k in 20:
		await get_tree().physics_frame
	print("[paper] in the slit, look head-on: body yaw %.0f (look 180), pos %s" % [rad_to_deg(p.body_yaw), p.global_position])
	# 6) squeeze corridor (along x at z -10, from x -32): inside, try to turn head-on
	await _place(p, Vector3(-29.0, 0.05, -10.0), 0)
	p.yaw = deg_to_rad(-90)
	for k in 20:
		await get_tree().physics_frame
	print("[paper] in the squeeze, look along it: body yaw %.0f (look -90), pos %s" % [rad_to_deg(p.body_yaw), p.global_position])
	# 7) walk the squeeze: sideways east, then (turned at the bend) sideways south into the room
	await _place(p, Vector3(-33.0, 0.05, -10.0), 0)
	await _walk(p, Vector2(1, 0), 3.0)                    # facing north, strafe right = east
	var at_bend := p.global_position
	p.yaw = deg_to_rad(-90)                               # face east: the body lines up with the second leg
	for k in 10:
		await get_tree().physics_frame
	await _walk(p, Vector2(1, 0), 3.0)                    # facing east, strafe right = south
	print("[paper] squeeze walk: bend at %s, end at %s (room z -5.5..-3)" % [at_bend, p.global_position])
	get_tree().quit()

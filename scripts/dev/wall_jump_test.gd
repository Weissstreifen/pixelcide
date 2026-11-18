extends Node
## Dev: wall jumping up Movement Lab's shaft (walls at x -13 and -11, 2 m apart, 8 m tall) by holding
## jump and strafing toward the wall ahead; starts with some speed along the shaft. Prints height and drift.
## godot --headless --path . --fixed-fps 120 -- --level levels/movement_lab.level --mute --dev-script res://scripts/dev/wall_jump_test.gd
func _ready() -> void:
	_run.call_deferred()

func _climb(p: Fighter, keep: float, along_speed: float, hold: bool, fwd := 0.0) -> String:
	Tuning.set_value("parkour.wall_jump_keep_along", keep)
	Tuning.set_value("parkour.wall_jump_hold", hold)
	p.spawn_at(Vector3(-12, 0.05, -40.5), 0.0)   # in the shaft, facing north (along it)
	for k in 20:
		await get_tree().physics_frame
	p.velocity = Vector3(-3.0, 0, -along_speed)
	var z0 := p.global_position.z
	var top := 0.0
	var side := -1.0
	var t := 0.0
	var jumps_before := 0
	var count := 0
	while t < 4.0:
		# strafe toward the wall we are flying at; press jump every tick (hold) or tap it at the wall
		if p.velocity.x > 0.5: side = 1.0
		elif p.velocity.x < -0.5: side = -1.0
		p.cmd.move = Vector2(side, fwd)
		p.cmd.jump = true
		if not hold and p.is_on_wall():
			p.cmd.jump_pressed = true
		if t < 0.02:
			p.cmd.jump_pressed = true
		await get_tree().physics_frame
		t += 1.0 / Engine.physics_ticks_per_second
		top = maxf(top, p.global_position.y)
		if p._wall_jumps != jumps_before:
			jumps_before = p._wall_jumps
			count += 1
	p.cmd.move = Vector2.ZERO
	p.cmd.jump = false
	return "keep %.1f, along %.1f m/s, W %.1f, %s: %d wall jumps, top %.1f m, drift along the shaft %.1f m" % [
		keep, along_speed, fwd, "hold jump" if hold else "tap", count, top, absf(p.global_position.z - z0)]

func _run() -> void:
	var p := Game.instance.player
	p.controller = null
	await get_tree().create_timer(0.3).timeout
	for keep in [1.0, 0.3]:
		for along in [0.0, 1.5]:
			print("[wall] ", await _climb(p, keep, along, true))
		print("[wall] ", await _climb(p, keep, 0.0, true, 0.3))
	get_tree().quit()

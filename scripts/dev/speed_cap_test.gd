extends Node
## Dev: duck + jump at every landing (slide boost chain) and strafe jumping: top speeds.
## godot --headless --path . --fixed-fps 120 -- --level levels/movement_lab.level --mute --dev-script res://scripts/dev/speed_cap_test.gd
func _ready() -> void:
	_run.call_deferred()

func _chain(p: Fighter, secs: float, move: Vector2, crouch: bool, turn := 0.0) -> float:
	p.global_position = Vector3(-30, 0.05, 0) if turn != 0.0 else Vector3(14, 0.05, -10)
	p.velocity = Vector3(7.5, 0, 0)
	p.yaw = deg_to_rad(-90)
	p.reset_physics_interpolation()
	var top := 0.0
	var t := 0.0
	while t < secs:
		p.cmd.move = move
		p.cmd.jump = true
		p.cmd.crouch = crouch
		p.yaw += deg_to_rad(turn) / Engine.physics_ticks_per_second
		if turn == 0.0:   # keep running on the open stretch: put us back west, keep the speed
			if p.global_position.x > 40.0:
				p.global_position.x = 14.0
		await get_tree().physics_frame
		t += 1.0 / Engine.physics_ticks_per_second
		top = maxf(top, p.hspeed())
	p.cmd.move = Vector2.ZERO
	p.cmd.jump = false
	p.cmd.crouch = false
	return top

func _run() -> void:
	var p := Game.instance.player
	p.controller = null
	await get_tree().create_timer(0.3).timeout
	print("[speed] duck + jump chain, W, 4 s: top %.1f m/s" % await _chain(p, 4.0, Vector2(0, 1), true))
	print("[speed] duck + jump chain, W, 10 s: top %.1f m/s" % await _chain(p, 10.0, Vector2(0, 1), true))
	print("[speed] strafe jump (A + turn), 10 s: top %.1f m/s" % await _chain(p, 10.0, Vector2(-1, 0), false, 90.0))
	get_tree().quit()

extends Node
## Dev: slides must not drift sideways. Runs diagonally (W + D) and with sideways velocity (an air strafe
## landing), then ducks: prints the speed along the look direction and sideways during the slide.
## godot --headless --path . --fixed-fps 120 -- --level levels/movement_lab.level --mute --dev-script res://scripts/dev/slide_side_test.gd
func _ready() -> void:
	_run.call_deferred()

func _case(p: Fighter, label: String, move: Vector2, push: Vector3) -> void:
	p.spawn_at(Vector3(0, 0.05, 20), 0.0)   # facing north (-Z); the run goes through the teleporter
	for k in 20:
		await get_tree().physics_frame
	var t := 0.0
	while t < 1.2:
		p.cmd.move = move
		await get_tree().physics_frame
		t += 1.0 / Engine.physics_ticks_per_second
	p.velocity += push
	var side_max := 0.0
	var fwd_max := 0.0
	var slid := false
	for k in 72:   # 0.6 s ducked
		p.cmd.move = move
		p.cmd.crouch = true
		await get_tree().physics_frame
		slid = slid or p.sliding
		if p.sliding:
			# relative to the look direction (the teleporter turns you)
			var fwd := Vector3(-sin(p.yaw), 0, -cos(p.yaw))
			var right := Vector3(cos(p.yaw), 0, -sin(p.yaw))
			side_max = maxf(side_max, absf(p.velocity.dot(right)))
			fwd_max = maxf(fwd_max, p.velocity.dot(fwd))
	p.cmd.crouch = false
	p.cmd.move = Vector2.ZERO
	print("[slide] %-28s slid %s  forward up to %.1f m/s  sideways up to %.2f m/s" % [label, slid, fwd_max, side_max])

func _run() -> void:
	var p := Game.instance.player
	p.controller = null
	await get_tree().create_timer(0.3).timeout
	await _case(p, "straight (W)", Vector2(0, 1), Vector3.ZERO)
	await _case(p, "diagonal (W + D)", Vector2(1, 1).normalized(), Vector3.ZERO)
	await _case(p, "W + 4 m/s sideways drift", Vector2(0, 1), Vector3(4, 0, 0))
	get_tree().quit()

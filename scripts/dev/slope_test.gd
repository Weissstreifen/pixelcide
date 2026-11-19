extends Node
## Dev: sliding down Movement Lab's plaza ramp (top at z -2, y 4; bottom at z -10, y 0; downhill = north)
## and landing on it from a fall, with and without duck.
## godot --headless --path . --fixed-fps 120 -- --level levels/movement_lab.level --mute --dev-script res://scripts/dev/slope_test.gd
func _ready() -> void:
	_run.call_deferred()

func _down(p: Fighter, label: String, crouch: bool) -> void:
	p.spawn_at(Vector3(0, 4.05, -0.5), 0.0)   # on the tower top, facing north down the ramp
	for k in 20:
		await get_tree().physics_frame
	var top := 0.0
	var t := 0.0
	while t < 3.0 and p.global_position.z > -11.0:
		p.cmd.move = Vector2(0, 1) if (t < 0.3 or not crouch) else Vector2.ZERO   # a push, then only duck
		p.cmd.crouch = crouch and t > 0.15
		await get_tree().physics_frame
		t += 1.0 / Engine.physics_ticks_per_second
		top = maxf(top, p.hspeed())
	p.cmd.move = Vector2.ZERO
	p.cmd.crouch = false
	print("[slope] %-34s at the bottom after %.2f s: speed %.1f m/s (top %.1f)" % [label, t, p.hspeed(), top])

func _drop(p: Fighter, label: String, crouch: bool) -> void:
	p.spawn_at(Vector3(0, 9.0, -6.5), 0.0)    # above the middle of the ramp, no speed
	p.velocity = Vector3.ZERO
	var after := -1.0
	for k in 240:
		p.cmd.crouch = crouch
		var was_air := not p.is_on_floor()
		await get_tree().physics_frame
		if was_air and p.is_on_floor() and after < 0.0:
			for j in 3:
				await get_tree().physics_frame
			after = p.hspeed()
			break
	p.cmd.crouch = false
	print("[slope] %-34s speed right after landing %.1f m/s" % [label, after])

func _run() -> void:
	var p := Game.instance.player
	p.controller = null
	await get_tree().create_timer(0.3).timeout
	await _down(p, "walk down the ramp (W held)", false)
	await _down(p, "push, then slide down (duck held)", true)
	await _drop(p, "fall onto the ramp, no duck", false)
	await _drop(p, "fall onto the ramp, duck held", true)
	get_tree().quit()

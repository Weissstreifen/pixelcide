extends Node
## Dev: ducking and sliding must not be faster than running. Runs W for a moment, then holds the case's
## keys for 1.5 s and prints the average horizontal speed.
## godot --headless --path . --fixed-fps 120 -- --level levels/movement_lab.level --mute --dev-script res://scripts/dev/duck_speed_test.gd
func _ready() -> void:
	_run.call_deferred()

func _case(p: Fighter, label: String, crouch: bool, jump: bool) -> void:
	p.spawn_at(Vector3(0, 0.05, 20), 0.0)
	for k in 20:
		await get_tree().physics_frame
	for k in 120:   # 1 s running start
		p.cmd.move = Vector2(0, 1)
		await get_tree().physics_frame
	var sum := 0.0
	var n := 180
	for k in n:     # 1.5 s
		p.cmd.move = Vector2(0, 1)
		p.cmd.crouch = crouch
		p.cmd.jump = jump
		p.cmd.jump_pressed = jump and k % 2 == 0
		await get_tree().physics_frame
		sum += p.hspeed()
	p.cmd.crouch = false
	p.cmd.jump = false
	p.cmd.jump_pressed = false
	p.cmd.move = Vector2.ZERO
	print("[duck] %-24s %.2f m/s" % [label, sum / n])

func _run() -> void:
	var p := Game.instance.player
	p.controller = null
	await get_tree().create_timer(0.3).timeout
	await _case(p, "run", false, false)
	await _case(p, "duck (slide, then walk)", true, false)
	await _case(p, "jumping", false, true)
	await _case(p, "jumping + duck held", true, true)
	get_tree().quit()

extends Node
## Dev: crouch-walk off a ledge (Movement Lab's 1 m step) and a jump from a run: top speeds in the air
## and after landing. godot --headless --path . --fixed-fps 120 -- --level levels/movement_lab.level --mute --dev-script res://scripts/dev/ledge_speed_test.gd
func _ready() -> void:
	_run.call_deferred()

func _case(p: Fighter, label: String, crouch: bool, jump: bool) -> void:
	p.spawn_at(Vector3(-36, 1.05, -43), deg_to_rad(90))   # on top of the 1 m step (x -40..-37), facing west
	p.global_position = Vector3(-37.5, 1.05, -43)
	for k in 20:
		await get_tree().physics_frame
	var top_air := 0.0
	var top_after := 0.0
	var was_air := false
	var landed := false
	for k in 240:
		p.cmd.move = Vector2(0, 1)
		p.cmd.crouch = crouch
		p.cmd.jump = jump and k > 60 and k < 64
		if jump and k == 61:
			p.cmd.jump_pressed = true
		await get_tree().physics_frame
		if not p.is_on_floor():
			was_air = true
			top_air = maxf(top_air, p.hspeed())
		elif was_air:
			landed = true
		if landed:
			top_after = maxf(top_after, p.hspeed())
	p.cmd.move = Vector2.ZERO
	p.cmd.crouch = false
	print("[ledge] %-26s top speed in the air %.1f, after landing %.1f m/s" % [label, top_air, top_after])

func _run() -> void:
	var p := Game.instance.player
	p.controller = null
	await get_tree().create_timer(0.3).timeout
	await _case(p, "crouch-walk off the ledge", true, false)
	await _case(p, "walk off the ledge", false, false)
	await _case(p, "run + jump (reference)", false, true)
	get_tree().quit()

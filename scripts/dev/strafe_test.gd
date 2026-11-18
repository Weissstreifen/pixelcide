extends Node
## Dev: air movement numbers for #46 / #47. Run:
## godot --headless --path . --fixed-fps 120 -- --level levels/movement_lab.level --mute --dev-script res://scripts/dev/strafe_test.gd
func _ready() -> void:
	_run.call_deferred()

var start := Vector3(14, 0.05, -10)
func _setup(p: Fighter, speed: float) -> void:
	p.global_position = start
	p.velocity = Vector3(speed, 0, 0)
	p.yaw = deg_to_rad(-90)   # east
	p.reset_physics_interpolation()

func _hop(p: Fighter, secs: float, move: Vector2, turn_deg_s := 0.0) -> void:
	var t := 0.0
	while t < secs:
		p.cmd.move = move
		p.cmd.jump = true
		p.yaw += deg_to_rad(turn_deg_s) / Engine.physics_ticks_per_second
		await get_tree().physics_frame
		t += 1.0 / Engine.physics_ticks_per_second
	p.cmd.move = Vector2.ZERO
	p.cmd.jump = false

func _run() -> void:
	var p := Game.instance.player
	p.controller = null
	await get_tree().create_timer(0.3).timeout
	for k in [0.0, 0.5, 1.0, 2.0, 4.0]:
		Tuning.set_value("jump.air_strafe", k)
		# 1) bhop from standstill holding W
		start = Vector3(14, 0.05, -10)
		_setup(p, 0.0)
		await _hop(p, 2.0, Vector2(0, 1))
		print("[strafe] air_strafe %.1f  bhop from standstill, W, 2 s: speed %.1f m/s" % [k, p.hspeed()])
		start = Vector3(14, 0.05, -10)
		# 2) bhopping east at 10 m/s, hold D (strafe right = south, +z) for 1 s, view fixed
		_setup(p, 10.0)
		var z0 := p.global_position.z
		await _hop(p, 1.0, Vector2(1, 0))
		print("[strafe] air_strafe %.1f  at 10 m/s hold D 1 s: moved %.1f m sideways, speed %.1f, heading %.0f deg off" % [
			k, p.global_position.z - z0, p.hspeed(), rad_to_deg(atan2(p.velocity.z, p.velocity.x))])
		# 3) strafe jumping: A + turning left 90 deg/s from run speed, 3 s (circles in the open)
		start = Vector3(30, 0.05, 0)
		_setup(p, 7.5)
		await _hop(p, 3.0, Vector2(-1, 0), 90.0)
		print("[strafe] air_strafe %.1f  strafe jump (A + turn left), 3 s: speed %.1f m/s" % [k, p.hspeed()])
	get_tree().quit()

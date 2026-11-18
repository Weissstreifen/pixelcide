extends Node
## Dev: first-person screenshots looking down while standing, ducked and sliding.
## Run: godot --path . -- --level levels/movement_lab.level --mute --dev-script res://scripts/dev/legs_shot.gd --out DIR
func _ready() -> void:
	_run.call_deferred()

func _shot(name: String) -> void:
	RenderingServer.force_draw()
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [Game._arg_value("--out"), name])

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(Game._arg_value("--out"))
	var p := Game.instance.player
	p.controller = null
	Game.instance.hud.visible = false
	await get_tree().create_timer(0.3).timeout
	p.global_position = Vector3(-30, 0.05, 10.5)
	p.yaw = deg_to_rad(-90)
	p.pitch = deg_to_rad(-75)
	p.reset_physics_interpolation()
	await get_tree().create_timer(0.5).timeout
	await _shot("legs_1_standing")
	p.cmd.crouch = true
	await get_tree().create_timer(0.6).timeout
	await _shot("legs_2_ducked")
	p.pitch = deg_to_rad(-89)
	await get_tree().create_timer(0.2).timeout
	await _shot("legs_2b_ducked_straight_down")
	p.pitch = deg_to_rad(-40)
	await get_tree().create_timer(0.2).timeout
	await _shot("legs_2c_ducked_forward")
	p.pitch = deg_to_rad(-75)
	p.cmd.crouch = false
	await get_tree().create_timer(0.5).timeout
	# slide: run, then crouch
	p.global_position = Vector3(-44, 0.05, 10.5)
	p.pitch = deg_to_rad(-45)
	p.reset_physics_interpolation()
	p.cmd.move = Vector2(0, 1)
	await get_tree().create_timer(1.2).timeout
	p.cmd.crouch = true
	await get_tree().create_timer(0.25).timeout
	print("[legs] sliding: ", p.sliding, " speed ", p.hspeed())
	await _shot("legs_3_sliding")
	p.pitch = deg_to_rad(-89)
	await get_tree().create_timer(0.05).timeout
	await _shot("legs_3b_sliding_straight_down")
	get_tree().quit()

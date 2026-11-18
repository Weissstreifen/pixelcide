extends Node
## Dev: screenshots of the rocket launcher: view model, a rocket in flight, the blast.
## godot --path . -- --level levels/movement_lab.level --mute --dev-script res://scripts/dev/rocket_shot.gd --out DIR
func _ready() -> void:
	_run.call_deferred()

func _shot(name: String) -> void:
	RenderingServer.force_draw()
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [Game._arg_value("--out"), name])

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(Game._arg_value("--out"))
	var p := Game.instance.player
	p.controller = null
	await get_tree().create_timer(0.3).timeout
	p.global_position = Vector3(14, 0.05, -4)
	p.yaw = deg_to_rad(-90)
	p.pitch = deg_to_rad(-4)
	p.give_weapon("rocket")
	p.cmd.select_slot = 4
	await get_tree().create_timer(0.6).timeout
	await _shot("rocket_1_held")
	p.cmd.fire = true
	p.cmd.fire_pressed = true
	await get_tree().physics_frame
	p.cmd.fire = false
	await get_tree().create_timer(0.25).timeout
	await _shot("rocket_2_flying")
	await get_tree().create_timer(0.75).timeout
	await _shot("rocket_3_blast")
	get_tree().quit()

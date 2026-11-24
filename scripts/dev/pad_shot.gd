extends Node
## Dev: the jump pad effect (yellow column, rising arrows): screenshots of the first pad of the level.
## godot --path . -- --level levels/arena_01.level --mute --dev-script res://scripts/dev/pad_shot.gd --out DIR
func _ready() -> void:
	_run.call_deferred()

func _shot(n: String) -> void:
	RenderingServer.force_draw()
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [Game._arg_value("--out"), n])

func _run() -> void:
	var g := Game.instance
	var p := g.player
	await get_tree().create_timer(0.5).timeout
	var pad: Array = g.level.pads[0]
	var pos: Vector3 = pad[0]
	print("[pad] at %s, size %s, %d pads" % [pos, pad[2], g.level.pads.size()])
	p.set_physics_process(false)
	p.global_position = pos + Vector3(0, 0, 4.0)
	p.yaw = 0.0
	p.pitch = deg_to_rad(-8)
	for i in 3:
		await get_tree().create_timer(0.35).timeout
		_shot("pad_%d" % i)
	get_tree().quit()

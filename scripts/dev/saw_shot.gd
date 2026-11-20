extends Node
## Dev: screenshots of saw blades in flight (pixel and ink style) and the saw launcher view model.
## godot --path . -- --level levels/arena_01.level --mute --dev-script res://scripts/dev/saw_shot.gd --out DIR
func _ready() -> void:
	_run.call_deferred()

func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [Game._arg_value("--out"), n])

func _run() -> void:
	var g := Game.instance
	var p := g.player
	await get_tree().create_timer(0.8).timeout
	p.give_weapon("saw")
	p.select_weapon("saw")
	await get_tree().create_timer(0.6).timeout
	for style in [false, true]:
		InkStyle.set_on(style)
		var base := p.eye_position() + Vector3(-sin(p.yaw), 0, -cos(p.yaw)) * 1.0
		var fwd := Vector3(-sin(p.yaw), 0, -cos(p.yaw))
		var side := fwd.cross(Vector3.UP)
		for k in 3:
			var s := g.spawn_saw(null, base + side * (k - 1) * 0.8 + fwd * (2.0 + k * 1.5) + Vector3.UP * 0.2 * k, fwd * 3.0)
			s._flown = 1.0
		await get_tree().create_timer(0.3).timeout
		await _shot("saw_%s" % ("ink" if style else "pixel"))
	InkStyle.set_on(false)
	get_tree().quit()

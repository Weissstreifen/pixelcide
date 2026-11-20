extends Node
## Dev: the same views in pixel and ink style (F8), plus the F2 debug overlay.
## godot --path . -- --level levels/arena_01.level --mute --dev-script res://scripts/dev/ink_shot.gd --out DIR
func _ready() -> void:
	_run.call_deferred()

func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [Game._arg_value("--out"), n])

func _look(from: Vector3, at: Vector3) -> void:
	var g := Game.instance
	g.player.global_position = from
	g.player.velocity = Vector3.ZERO
	var d := (at - (from + Vector3.UP * 1.4)).normalized()
	g.player.yaw = atan2(-d.x, -d.z)
	g.player.pitch = asin(d.y)

func _run() -> void:
	var g := Game.instance
	await get_tree().create_timer(1.0).timeout
	var bot := g.fighters[1]
	for f in g.fighters:
		if f != g.player:
			f.set_physics_process(false)
			if f.controller: f.controller.process_mode = Node.PROCESS_MODE_DISABLED
	g.player.set_physics_process(false)
	var base := g.player.global_position
	var fwd := Vector3(-sin(g.player.yaw), 0, -cos(g.player.yaw))
	for i in 2:
		bot.global_position = base + fwd * (3.5 + i * 3.0) + fwd.cross(Vector3.UP) * (0.6 - i * 1.2)
		bot.yaw = g.player.yaw + PI + (0.4 if i == 0 else -0.5)
		g.player.pitch = -0.12
		for style in [false, true]:
			InkStyle.set_on(style)
			await get_tree().create_timer(0.4).timeout
			await _shot("%d_%s" % [i, "ink" if style else "pixel"])
	Tuning.set_value("camera.third_person", true)
	g.debug_overlay.visible = true
	await get_tree().create_timer(1.2).timeout
	await _shot("2_ink_thirdperson_debug")
	InkStyle.set_on(false)
	Tuning.set_value("camera.third_person", false)
	get_tree().quit()

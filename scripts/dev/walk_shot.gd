extends Node
## Dev: a character walking past (walk frames), a hit test on the walking frame, and a corpse (dead frame).
## godot --path . -- --level levels/movement_lab.level --mute --dev-script res://scripts/dev/walk_shot.gd --out DIR
func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var g := Game.instance
	var p := g.player
	p.controller = null
	g.hud.visible = false
	await get_tree().create_timer(0.3).timeout
	var f := g.add_remote("Test", 1)
	f.spawn_at(Vector3(20, 0.05, -8), 0.0)
	p.global_position = Vector3(20, 0.05, -12.5)
	p.yaw = deg_to_rad(180)
	p.pitch = deg_to_rad(-4)
	f.paper.rotation.y = 0.0
	var seen := {}
	for k in 40:
		f.paper.animate(1.0 / 60.0, false, true, 4.0)
		seen[f.paper.shown_frame()] = true
		if k == 12:
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("%s/walk.png" % Game._arg_value("--out"))
		await get_tree().process_frame
	print("[walk] frames in sheet %d, frames shown while walking %s" % [f.paper.frames, seen.keys()])
	f.paper.animate(0.016, false, true, 0.0)
	print("[walk] standing frame %d" % f.paper.shown_frame())
	f.last_hit_dir = Vector3(0, 0, 1)
	f.die(p, "crossbow")
	await get_tree().create_timer(1.5).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/dead.png" % Game._arg_value("--out"))
	get_tree().quit()

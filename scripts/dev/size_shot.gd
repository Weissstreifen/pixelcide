extends Node
## Dev: a character next to the player at char.visual_scale 1.0 and the current value (feet on the ground?),
## plus a hit test at the new top of the head. --out DIR
## godot --path . -- --level levels/movement_lab.level --mute --dev-script res://scripts/dev/size_shot.gd --out DIR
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
	var want := Tuning.f("char.visual_scale")
	for sc in [1.0, want]:
		Tuning.set_value("char.visual_scale", sc)
		f.paper.rotation.y = 0.0
		await get_tree().create_timer(0.3).timeout
		RenderingServer.force_draw()
		get_viewport().get_texture().get_image().save_png("%s/size_%.2f.png" % [Game._arg_value("--out"), sc])
		# a shot level at 1.95 m: above a 1.76 m body, inside a 1.3x one
		var from := Vector3(20, 1.95, -12.0)
		var hit := f.paper.ray_hit(from, Vector3(0, 0, 1), 10.0)
		print("[size] scale %.2f  shot at 1.95 m: %s  collision height %.2f" % [sc, "hit row %d" % hit.row if not hit.is_empty() else "miss", f.body_height()])
	get_tree().quit()

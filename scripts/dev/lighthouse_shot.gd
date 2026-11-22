extends Node
## Dev: the lighthouse roof from close above (Movement Lab), with and without the sun's shadows, to tell
## z-fighting from shadow acne. --out DIR
## godot --path . -- --level levels/movement_lab.level --mute --dev-script res://scripts/dev/lighthouse_shot.gd --out DIR
func _ready() -> void:
	_run.call_deferred()

func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [Game._arg_value("--out"), n])

func _run() -> void:
	var g := Game.instance
	g.hud.visible = false
	var cam := Camera3D.new()
	g.add_child(cam)
	cam.fov = 75
	cam.global_position = Vector3(23.0, 16.5, 15.0)
	cam.look_at(Vector3(26, 12.5, 18))
	cam.make_current()
	await get_tree().create_timer(0.6).timeout
	await _shot("lh_shadows")
	var sun: DirectionalLight3D = null
	for n in g.find_children("*", "DirectionalLight3D", true, false):
		sun = n
	sun.shadow_enabled = false
	await get_tree().create_timer(0.3).timeout
	await _shot("lh_noshadows")
	sun.shadow_enabled = true
	cam.global_position = Vector3(-8.0, 6.0, -12.0)   # ~45 m away
	cam.look_at(Vector3(26, 9, 18))
	cam.fov = 25
	await get_tree().create_timer(0.3).timeout
	await _shot("lh_far")
	get_tree().quit()

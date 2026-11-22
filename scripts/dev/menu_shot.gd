extends SceneTree
## Dev: screenshots of the title screen and the Esc menu in the current theme.
## godot --path . --script res://scripts/dev/menu_shot.gd -- --out DIR [--mute]
func _initialize() -> void:
	_run.call_deferred()

func _out() -> String:
	var a := OS.get_cmdline_user_args()
	var i := a.find("--out")
	return a[i + 1] if i >= 0 and i + 1 < a.size() else "user://"

func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_out(), n])

func _run() -> void:
	change_scene_to_file("res://scenes/menu.tscn")
	await create_timer(1.0).timeout
	await _shot("title")
	var menu = current_scene
	menu._level.show_popup()
	await create_timer(0.3).timeout
	await _shot("title_popup")
	quit()

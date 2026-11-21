extends Node
## Dev: screenshots of the Esc menu (main page and options page).
## godot --path . -- --level levels/arena_01.level --mute --dev-script res://scripts/dev/pause_menu_shot.gd --out DIR
func _ready() -> void:
	_run.call_deferred()

func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [Game._arg_value("--out"), n])

func _run() -> void:
	var g := Game.instance
	await get_tree().create_timer(0.8).timeout
	g.pause_menu.open()
	await get_tree().create_timer(0.2).timeout
	await _shot("menu_main")
	g.pause_menu._show_options(true)
	await get_tree().create_timer(0.2).timeout
	await _shot("menu_options")
	print("back: ", g.pause_menu.back(), " options visible: ", g.pause_menu._options.visible)
	get_tree().quit()

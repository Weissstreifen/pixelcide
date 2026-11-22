extends Node
## Dev: the in-game UI in the current theme: HUD, Esc menu, options, crosshair editor, Feel Studio, scoreboard.
## godot --path . -- --level levels/arena_01.level --mute --dev-script res://scripts/dev/ui_shot.gd --out DIR
func _ready() -> void:
	_run.call_deferred()

func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [Game._arg_value("--out"), n])

func _run() -> void:
	var g := Game.instance
	await get_tree().create_timer(1.0).timeout
	await _shot("ui_hud")
	g.pause_menu.open()
	await get_tree().create_timer(0.2).timeout
	await _shot("ui_menu")
	g.pause_menu._show_options(true)
	await get_tree().create_timer(0.2).timeout
	await _shot("ui_options")
	g.pause_menu.visible = false
	g.pause_menu._xhair.open()
	await get_tree().create_timer(0.2).timeout
	await _shot("ui_crosshair")
	g.pause_menu._xhair.visible = false
	g.studio.visible = true
	await get_tree().create_timer(0.2).timeout
	await _shot("ui_studio")
	get_tree().quit()

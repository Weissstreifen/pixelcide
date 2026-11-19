extends Node
## Dev: console, BBCode names, kill feed and scoreboard screenshots (offline, arena with bots).
## godot --path . -- --level levels/arena_01.level --mute --dev-script res://scripts/dev/console_shot.gd --out DIR
func _ready() -> void:
	_run.call_deferred()

func _shot(n: String) -> void:
	RenderingServer.force_draw()
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [Game._arg_value("--out"), n])

func _run() -> void:
	var g := Game.instance
	await get_tree().create_timer(0.5).timeout
	g.set_player_name("[rainbow freq=0.5]Weiss[/rainbow][color=#ffec27]streifen[/color]")
	g.fighters[1].display_name = PlayerName.clean("[color=#ff004d][wave amp=30]Pixel[/wave][/color]")
	g.hud.feed(g._death_line(g.player, g.fighters[1], "crossbow"))
	g.hud.feed(g._death_line(null, g.player, "rocket"))
	g.hud.feed(g._death_line(g.fighters[1], g.player, "grenade"))
	g.hud.feed(g._death_line(null, g.fighters[1], "void"))
	g.console.open()
	await get_tree().process_frame
	g.console._submit("gg, that bolt ladder was [b]sick[/b] [img]x[/img]")
	g.console._input.text = "/name [color=#29adff]new name"
	await get_tree().create_timer(0.4).timeout
	await _shot("1_console")
	g.console.close()
	Input.action_press("scores")
	await get_tree().create_timer(0.4).timeout
	await _shot("2_scoreboard")
	Input.action_release("scores")
	get_tree().quit()

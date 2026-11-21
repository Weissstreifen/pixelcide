extends Node
## Dev (online, needs a server with --round-time): screenshots of the round timer, the winner screen and
## the next map, and the players present. --out DIR
func _ready() -> void:
	_run.call_deferred()

func _shot(n: String) -> void:
	RenderingServer.force_draw()
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [Game._arg_value("--out"), n])
	var g := Game.instance
	var names := PackedStringArray()
	for f in g.fighters:
		if not f.is_dummy:
			names.append("%s %d" % [PlayerName.plain(f.display_name), f.frags])
	print("[round] %s: level %s, players: %s" % [n, g.level.file_path.get_file(), ", ".join(names)])

func _run() -> void:
	var g := Game.instance
	g.player.controller.input_enabled = false
	await get_tree().create_timer(8.0).timeout
	await _shot("1_playing")
	while g.net._match_state == 0:
		await get_tree().create_timer(0.25).timeout
	await get_tree().create_timer(1.0).timeout
	await _shot("2_round_over")
	while g.net._match_state == 1:
		await get_tree().create_timer(0.25).timeout
	await get_tree().create_timer(3.0).timeout
	await _shot("3_next_map")
	get_tree().quit()

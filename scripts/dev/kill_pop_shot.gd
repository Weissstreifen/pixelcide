extends Node
## Dev: the kill marker after a kill and a self kill (offline). --out DIR
func _ready() -> void:
	_run.call_deferred()

func _shot(n: String) -> void:
	RenderingServer.force_draw()
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [Game._arg_value("--out"), n])

func _run() -> void:
	var g := Game.instance
	var p := g.player
	await get_tree().create_timer(1.0).timeout
	var bot: Fighter = null
	for f in g.fighters:
		if f != p and not f.is_dummy:
			bot = f
	bot.take_damage(500.0, p, "crossbow")
	print("[pop] frags after a kill: ", p.frags)
	await get_tree().create_timer(0.12).timeout
	_shot("1_kill")
	await get_tree().create_timer(1.5).timeout
	p.take_damage(500.0, p, "rocket")
	print("[pop] frags after killing yourself: ", p.frags)
	await get_tree().create_timer(0.3).timeout
	_shot("2_self")
	get_tree().quit()

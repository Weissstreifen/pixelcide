extends Node
## Dev: the Tab scoreboard after a few kills (your row highlighted). --out DIR
## godot --path . -- --level levels/arena_01.level --mute --dev-script res://scripts/dev/score_shot.gd --out DIR
func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var g := Game.instance
	await get_tree().create_timer(0.8).timeout
	g.player.frags = 4
	var bots := g.fighters.filter(func(f: Fighter) -> bool: return f != g.player and not f.is_dummy)
	for k in 4:
		g.announcer.on_kill(g.player, bots[k % bots.size()])
	print("[score] streak ", g.announcer.streak(g.player), " fighters ", g.fighters.size())
	Input.action_press("scores")
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/scores.png" % Game._arg_value("--out"))
	get_tree().quit()

extends Node
## Dev: round-end replays offline: a far kill and an air shot, frag limit 2, screenshots of both replays.
## godot --path . -- --level levels/castle.level --mute --dev-script res://scripts/dev/replay_shot.gd --out DIR
func _ready() -> void:
	_run.call_deferred()

func _shot(n: String) -> void:
	RenderingServer.force_draw()
	get_viewport().get_texture().get_image().save_png(Game._arg_value("--out") + "/" + n + ".png")

func _run() -> void:
	var g := Game.instance
	var p := g.player
	await get_tree().create_timer(1.0).timeout
	Tuning.set_value("game.frag_limit", 2)
	var bots: Array = g.fighters.filter(func(f: Fighter) -> bool: return f != p and not f.is_dummy)
	var fwd := Vector3(-sin(p.yaw), 0, -cos(p.yaw))
	var a: Fighter = bots[0]
	a.global_position = p.global_position + fwd * 14.0
	await get_tree().create_timer(0.8).timeout
	a.take_damage(500.0, p, "crossbow")
	await get_tree().create_timer(1.5).timeout
	var b: Fighter = bots[1]
	b.global_position = p.global_position + fwd * 7.0 + Vector3.UP * 0.2
	b.velocity = Vector3(0, 11, 0)
	await get_tree().create_timer(0.45).timeout
	b.take_damage(500.0, p, "rocket")
	print("[replay] frags %d, match over in %.1f s" % [p.frags, g._match_over])
	await get_tree().create_timer(3.8).timeout
	print("[replay] playing %s: %s" % [g.replay.playing, g.replay._title.text])
	_shot("replay_1")
	await get_tree().create_timer(4.0).timeout
	print("[replay] playing %s: %s" % [g.replay.playing, g.replay._title.text])
	_shot("replay_2")
	await get_tree().create_timer(3.5).timeout
	print("[replay] after: playing %s, camera back %s" % [g.replay.playing, g.player_controller.camera.current])
	get_tree().quit()

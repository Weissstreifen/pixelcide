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
	# face the most open direction (clear line for the shots)
	var best := 0.0
	var best_d := -1.0
	for i in 24:
		var y := TAU * i / 24.0
		var d := Vector3(-sin(y), 0, -cos(y))
		var e := p.eye_position()
		var q := PhysicsRayQueryParameters3D.create(e, e + d * 40.0, Fighter.LAYER_WORLD)
		var hit := p.get_world_3d().direct_space_state.intersect_ray(q)
		var dist := 40.0 if hit.is_empty() else e.distance_to(hit.position)
		if dist > best_d:
			best_d = dist
			best = y
	p.yaw = best
	var fwd := Vector3(-sin(p.yaw), 0, -cos(p.yaw))
	print("[replay] clear line %.0f m" % best_d)
	var a: Fighter = bots[0]
	a.global_position = p.global_position + fwd * 14.0
	a.set_physics_process(false)   # stands still for the test shot
	await get_tree().create_timer(0.8).timeout
	# real projectiles (the replay chases the one that killed); a fallback kill if it missed
	var eye := p.eye_position()
	g.spawn_bolt(p, eye + fwd * 0.3, (a.center() + Vector3.UP * 0.3 - eye).normalized() * Tuning.f("crossbow.speed"))
	await get_tree().create_timer(0.6).timeout
	if a.alive:
		print("[replay] bolt missed")
		a.take_damage(500.0, p, "crossbow")
	await get_tree().create_timer(1.5).timeout
	var b: Fighter = bots[1]
	b.global_position = p.global_position + fwd * 7.0 + Vector3.UP * 0.2
	b.velocity = Vector3(0, 11, 0)
	await get_tree().create_timer(0.3).timeout
	eye = p.eye_position()
	g.spawn_rocket(p, eye + fwd * 0.4, (b.center() + Vector3.UP * 0.8 - eye).normalized() * Tuning.f("rocket.speed"))
	await get_tree().create_timer(0.6).timeout
	if b.alive:
		print("[replay] rocket missed")
		b.take_damage(500.0, p, "rocket")
	await get_tree().create_timer(1.2).timeout
	print("[replay] frags %d, match over in %.1f s" % [p.frags, g._match_over])
	for c in ["far", "cool"]:
		var clip: Dictionary = g.replay._farthest if c == "far" else g.replay._coolest
		print("[replay] %s: proj %s fire %.2f hit %.2f kill %.2f, plays %.1f s" % [c, clip.get("proj", "-"),
			float(clip.get("fire_t", -1)), float(clip.get("hit_t", -1)), float(clip.get("t", -1)), g.replay.clip_length(clip)])
	# screenshots through both replays (slow motion + chase camera)
	var i := 0
	while not g.replay.playing:
		await get_tree().process_frame
	while g.replay.playing and i < 40:
		_shot("replay_%02d" % i)
		print("[replay] %02d %s  cam %s %s" % [i, g.replay._title.text, g.replay._cam_mode, g.replay._cam.global_position])
		i += 1
		await get_tree().create_timer(0.4).timeout
	print("[replay] after: playing %s, camera back %s" % [g.replay.playing, g.player_controller.camera.current])
	get_tree().quit()

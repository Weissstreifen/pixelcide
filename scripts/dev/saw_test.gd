extends Node
## Dev: the saw launcher. 1) a blade at the range dummy (damage, blade gone after the hit), 2) a blade at a
## wall at 45 degrees (bounces), 3) a blade straight at a wall (comes back and hits the shooter).
## godot --headless --path . --fixed-fps 120 -- --level levels/arena_01.level --mute --dev-script res://scripts/dev/saw_test.gd
func _ready() -> void:
	_run.call_deferred()

func _saws() -> Array:
	return Game.instance.get_children().filter(func(n): return n is Saw)

func _fire(p: Fighter, to: Vector3) -> void:
	p.give_weapon("saw")
	p.weapon = "saw"
	p._pending_weapon = ""
	p._switch_t = 0.0
	p.yaw = atan2(-to.x, -to.z)
	p.pitch = atan2(to.y, Vector2(to.x, to.z).length())
	p._fire_cd = 0.0
	p.cmd.fire_pressed = true
	p.cmd.fire = true
	await get_tree().physics_frame
	p.cmd.fire_pressed = false
	p.cmd.fire = false

func _run() -> void:
	var g := Game.instance
	var p := g.player
	p.controller = null
	for f in g.fighters:
		if f != p and not f.is_dummy:
			f.alive = false
			f.visible = false
			f.set_physics_process(false)
			f.global_position = Vector3(0, -500, 0)
	await get_tree().create_timer(0.3).timeout
	# 1) the 70 m range dummy from 15 m
	var dummy: Fighter = null
	for d in g._dummies:
		if d[1][2] == "normal" and absf(d[1][0].x) < 0.1 and absf(d[1][0].z - 105.0) < 0.1:
			dummy = d[0]
	dummy.spawn_at(Vector3(0, 0, 105), 0.0)
	p.spawn_at(Vector3(0, 0.05, 90), PI)
	for k in 10:
		await get_tree().physics_frame
	await _fire(p, dummy.center() + Vector3(0, 0.3, 0) - p.eye_position())
	var gone_at := -1
	for k in 120:
		await get_tree().physics_frame
		if _saws().is_empty():
			gone_at = k
			break
	print("[saw] dummy: damage %.0f (want %.0f), blade gone after %d ticks" % [100.0 - dummy.health, Tuning.f("saw.damage"), gone_at])
	# 2 + 3) walls: find one in front by ray, shoot at 45 degrees and straight
	for mode in ["45 deg", "straight"]:
		p.health = 100.0
		p.spawn_at(Vector3(5, 0.05, 0), 0.0)
		for k in 10:
			await get_tree().physics_frame
		var eye := p.eye_position()
		var dir := Vector3(1, 0, 0) if mode == "straight" else Vector3(1, 0, -1).normalized()
		await _fire(p, dir)
		var max_b := 0
		var hp0 := p.health
		var s: Saw = _saws()[0] if not _saws().is_empty() else null
		var path := PackedStringArray()
		for k in 480:
			await get_tree().physics_frame
			if is_instance_valid(s):
				if s.bounces > max_b:
					max_b = s.bounces
					path.append("(%.1f %.1f %.1f)" % [s.global_position.x, s.global_position.y, s.global_position.z])
			else:
				break
		print("[saw] %s from %s: %d bounces at %s, shooter took %.0f" % [mode, eye, max_b, " ".join(path), hp0 - p.health])
	get_tree().quit()

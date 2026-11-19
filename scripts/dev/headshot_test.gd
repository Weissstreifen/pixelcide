extends Node
## Dev: headshots on range dummies (arena_01): the front dummy at 10 m and the edge-on dummy,
## aiming at the head and at the chest. godot --headless --path . --fixed-fps 120 -- --level levels/arena_01.level --mute --dev-script res://scripts/dev/headshot_test.gd
func _ready() -> void:
	_run.call_deferred()

func _shot(p: Fighter, dummy: Fighter, aim_y: float, label: String, weapon := "pistol", side := 0.0) -> void:
	dummy.spawn_at(dummy.global_position, dummy.yaw)
	p.spawn_at(Vector3(dummy.global_position.x + side, 0.05, dummy.global_position.z - 10.0), PI)
	p.give_weapon(weapon)
	p.weapon = weapon
	p._pending_weapon = ""
	for k in 10:
		await get_tree().physics_frame
	var to := Vector3(dummy.global_position.x, dummy.global_position.y + aim_y, dummy.global_position.z) - p.eye_position()
	p.yaw = atan2(-to.x, -to.z)
	p.pitch = atan2(to.y, Vector2(to.x, to.z).length())
	p.bloom = 0.0
	if weapon == "sniper":
		p.zoomed = true
		p.cmd.alt = true
	var hit := Game.instance.hitscan(p, p.eye_position(), p.forward(), 50.0)
	var hp := dummy.health
	p.cmd.fire_pressed = true
	p.cmd.fire = true
	await get_tree().physics_frame
	p.cmd.fire = false
	for k in 10:
		await get_tree().physics_frame
	print("[head] %-34s %s: damage %.0f, headshot %s" % [label, weapon, hp - dummy.health, hit.get("head", false) if hit.get("fighter") == dummy else "miss"])

func _run() -> void:
	var g := Game.instance
	var p := g.player
	p.controller = null
	await get_tree().create_timer(0.3).timeout
	var front: Fighter
	var edge: Fighter
	for d in g._dummies:
		var pos: Vector3 = d[1][0]
		if d[1][2] == "normal" and absf(pos.x) < 0.1 and absf(pos.z - 45.0) < 0.1:
			front = d[0]
		if d[1][2] == "normal" and absf(pos.x + 5.0) < 0.1:
			edge = d[0]
	var head_y := front.paper.standing_height() - Tuning.i("char.headshot_rows") * front.paper.px * 0.5
	for depth in [0.0, 0.25]:
		Tuning.set_value("char.head_hitbox_depth", depth)
		print("[head] --- head hitbox depth %.2f" % depth)
		await _shot(p, front, head_y, "front dummy, head", "pistol", 2.0)
		await _shot(p, front, 1.0, "front dummy, chest", "pistol", 2.0)
		await _shot(p, edge, head_y, "edge-on dummy, head")
		await _shot(p, edge, 1.0, "edge-on dummy, chest")
	await _shot(p, front, head_y, "front dummy, head", "sniper", 2.0)
	await _shot(p, front, head_y, "front dummy, head", "crossbow", 2.0)
	get_tree().quit()

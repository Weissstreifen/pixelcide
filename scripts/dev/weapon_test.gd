extends Node
## Dev: one shot of each weapon at a fresh range dummy (the old arena_01 range; needs a level with dummies), at 10 / 20 / 40 m:
## damage dealt and kills. godot --headless --path . --fixed-fps 120 -- --level levels/atoll.level --mute --dev-script res://scripts/dev/weapon_test.gd
func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var g := Game.instance
	var p := g.player
	p.controller = null
	await get_tree().create_timer(0.3).timeout
	var dummy: Fighter = null
	for d in g._dummies:
		if d[1][2] == "normal" and absf(d[1][0].x) < 0.1 and absf(d[1][0].z - 105.0) < 0.1:
			dummy = d[0]   # the 70 m dummy at z 105 (the others are not in the way from x 2.5)
	for dist in [10.0, 25.0, 50.0]:
		var line := "[weapons] %2.0f m:" % dist
		for id in Weapons.IDS:
			dummy.spawn_at(Vector3(0, 0, 105), 0.0)
			p.spawn_at(Vector3(2.5, 0.05, 105 - dist), PI)
			p.give_weapon(id)
			p.weapon = id
			p._pending_weapon = ""   # skip the switch time
			for k in 10:
				await get_tree().physics_frame
			var target := dummy.center() + Vector3(0, 0.3, 0)
			if id == "rocket":
				target = dummy.global_position + Vector3(0, 0.1, 0)
			var to := target - p.eye_position()
			var flight := to.length() / maxf(1.0, Tuning.f("crossbow.speed"))
			if id == "crossbow":
				to.y += 0.5 * Tuning.f("crossbow.gravity") * flight * flight
			p.yaw = atan2(-to.x, -to.z)
			p.pitch = atan2(to.y, Vector2(to.x, to.z).length())
			p.bloom = 0.0
			p.cmd.fire_pressed = true
			p.cmd.fire = true
			await get_tree().physics_frame
			p.cmd.fire = false
			var killed := false
			var hp := dummy.health
			for k in 300:
				await get_tree().physics_frame
				if not dummy.alive:
					killed = true
					break
				hp = dummy.health
			line += "  %s %s" % [id, "KILL" if killed else "%.0f" % (100.0 - hp)]
		print(line)
	get_tree().quit()

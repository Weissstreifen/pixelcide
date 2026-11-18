extends Node
## Dev: bolt ladder on Movement Lab's west wall (face at x -47): shoot 4 bolts as a diagonal staircase,
## check only the newest 3 stay, stand on one and jump to the next.
## godot --headless --path . --fixed-fps 120 -- --level levels/movement_lab.level --mute --dev-script res://scripts/dev/bolt_ladder_test.gd
func _ready() -> void:
	_run.call_deferred()

func _shoot_at(p: Fighter, target: Vector3) -> void:
	var to := target - p.eye_position()
	p.yaw = atan2(-to.x, -to.z)
	p.pitch = atan2(to.y, Vector2(to.x, to.z).length())
	p.inventory["crossbow"].mag = 1
	p._reload_t = 0.0
	p._fire_cd = 0.0
	p.cmd.fire_pressed = true
	p.cmd.fire = true
	await get_tree().physics_frame
	p.cmd.fire = false
	for k in 30:
		await get_tree().physics_frame

func _run() -> void:
	var g := Game.instance
	var p := g.player
	p.controller = null
	await get_tree().create_timer(0.3).timeout
	p.spawn_at(Vector3(-43, 0.05, 0), deg_to_rad(90))
	p.give_weapon("crossbow")
	p.weapon = "crossbow"
	p._pending_weapon = ""
	for k in 10:
		await get_tree().physics_frame
	var steps := [Vector3(-47, 1.0, -3), Vector3(-47, 2.0, -2), Vector3(-47, 3.0, -1), Vector3(-47, 4.0, 0)]
	for s in steps:
		await _shoot_at(p, s)
	var bolts: Array = []
	for n in g.get_children():
		if n is Bolt and n.stuck:
			bolts.append(n)
	var ys := bolts.map(func(b: Bolt) -> String: return "%.1f" % b.global_position.y)
	print("[ladder] stuck bolts after 4 shots: %d at heights %s (want 3: 2, 3, 4)" % [bolts.size(), ys])
	# stand on the lowest remaining bolt (y ~2), facing along the wall (thin side over the bolt)
	var b0: Bolt = bolts[0]
	for b in bolts:
		if b.global_position.y < b0.global_position.y:
			b0 = b
	var top := b0.global_position.y + 0.05
	p.global_position = Vector3(-46.75, top + 0.3, b0.global_position.z)
	p.yaw = deg_to_rad(180)   # facing south, along the wall
	p.velocity = Vector3.ZERO
	p.reset_physics_interpolation()
	for k in 60:
		await get_tree().physics_frame
	print("[ladder] standing on the bolt at %.2f: y %.2f, on floor %s" % [b0.global_position.y, p.global_position.y, p.is_on_floor()])
	# jump to the next bolt (1 m up, 1 m south): hold forward until over it, then let go
	var next: Bolt = b0
	for b in bolts:
		if b.global_position.y > b0.global_position.y + 0.5 and (next == b0 or b.global_position.y < next.global_position.y):
			next = b
	p.cmd.jump_pressed = true
	for k in 90:
		var dz := next.global_position.z - p.global_position.z
		p.cmd.jump = k < 30
		p.cmd.move = Vector2(0, clampf(dz * 2.0, -1.0, 1.0)) if p.global_position.y > next.global_position.y + 0.1 or k < 8 else Vector2.ZERO
		await get_tree().physics_frame
	p.cmd.move = Vector2.ZERO
	for k in 60:
		await get_tree().physics_frame
	print("[ladder] after the jump: y %.2f z %.2f, on floor %s" % [p.global_position.y, p.global_position.z, p.is_on_floor()])
	get_tree().quit()

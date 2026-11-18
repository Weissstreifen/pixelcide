extends Node
## Dev helper: `godot --path . -- --autoshot --out=/some/dir`
## Runs a scripted tour, saves screenshots, prints a few measurements and quits.

var out_dir := "user://autoshot"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.substr(6)
	DirAccess.make_dir_recursive_absolute(out_dir)
	print("[autoshot] start -> ", out_dir)
	_run()


func _shot(file: String) -> void:
	if Engine.get_frames_drawn() == 0 or not DisplayServer.window_can_draw():
		RenderingServer.force_draw(true, 0.0)   # window hidden / screen off: draw anyway
	else:
		await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out_dir.path_join(file + ".png"))
	print("[autoshot] saved ", file)


func _wait(t: float) -> void:
	await get_tree().create_timer(t, true, false, true).timeout


func _run() -> void:
	var g: Game = Game.instance
	var p := g.player
	var pc := g.player_controller
	p.controller = null   # drive the fighter's cmd directly
	Tuning.set_value("bots.frozen", true)
	await _wait(1.0)
	await _shot("01_spawn")

	# overview from above
	p.global_position = Vector3(0, 7.1, 0)
	p.yaw = deg_to_rad(-135)
	p.pitch = deg_to_rad(-20)
	await _wait(0.6)
	await _shot("02_center_top")

	# shooting range, first person
	p.global_position = Vector3(0, 0.1, 36)
	p.yaw = PI
	p.pitch = 0.0
	await _wait(0.8)
	await _shot("03_range")

	# shoot the 10 m dummy with each weapon
	for id in Weapons.IDS:
		p.give_weapon(id)
		p.select_weapon(id)
		await _wait(0.5)
		p.pitch = atan2(1.1 - 1.48, 10.0)
		p.yaw = PI
		var before := _dummy_health_sum(g)
		p.cmd.fire_pressed = true
		p.cmd.fire = true
		await _wait(0.05)
		p.cmd.fire = false
		await _wait(0.6)   # projectiles need a moment to fly
		print("[autoshot] %s: damage dealt to dummies = %.1f" % [id, before - _dummy_health_sum(g)])
	await _shot("04_range_decals")

	# third person: look at own paper body ducking in the air
	Tuning.set_value("camera.third_person", true)
	p.global_position = Vector3(3, 0.1, 40)
	p.yaw = deg_to_rad(120)
	p.pitch = deg_to_rad(-10)
	await _wait(0.5)
	await _shot("05_third_person_stand")
	var y0 := p.global_position.y
	p.cmd.jump_pressed = true
	p.cmd.jump = true
	var apex := y0
	for k in 30:
		await get_tree().physics_frame
		apex = maxf(apex, p.global_position.y)
	print("[autoshot] jump apex: %.2f m" % (apex - y0))
	p.cmd.jump = false
	await _wait(0.6)
	p.cmd.jump_pressed = true
	p.cmd.jump = true
	await _wait(0.15)
	p.cmd.crouch = true
	await _wait(0.12)
	await _shot("06_third_person_duck_jump")
	await _wait(0.8)
	p.cmd.crouch = false
	p.cmd.jump = false
	Tuning.set_value("camera.third_person", false)

	# side view of a dummy (edge-on) vs front
	p.global_position = Vector3(-1.5, 0.1, 42)
	p.yaw = deg_to_rad(160)
	await _wait(0.5)
	await _shot("07_edge_on_dummies")

	# close-up of the ducked dummy (flapped legs)
	p.global_position = Vector3(3.2, 0.1, 52.2)
	p.yaw = deg_to_rad(-200)
	p.pitch = deg_to_rad(-12)
	await _wait(0.4)
	await _shot("07b_ducked_closeup")

	# feel studio
	g.studio.visible = true
	await _wait(0.4)
	await _shot("08_studio")
	g.studio._tabs.current_tab = g.studio._tabs.get_tab_count() - 1
	await _wait(0.4)
	await _shot("09_studio_pattern")
	g.studio.visible = false

	# grenade jump: throw straight down
	p.global_position = Vector3(10, 0.1, 10)
	p.velocity = Vector3.ZERO
	await _wait(0.5)
	p.pitch = deg_to_rad(-89)
	var gy := p.global_position.y
	# cook on the ground, jump, throw down at the take-off -> explodes under the feet
	p.cmd.grenade = true
	await _wait(Tuning.f("grenade.fuse") - 0.3)
	p.cmd.jump_pressed = true
	p.cmd.jump = true
	await _wait(0.08)
	p.cmd.grenade = false
	p.cmd.crouch = true
	p.cmd.jump = false
	var gapex := gy
	for k in 120:
		await get_tree().physics_frame
		gapex = maxf(gapex, p.global_position.y)
	p.cmd.crouch = false
	print("[autoshot] grenade jump apex: %.2f m, health %.0f" % [gapex - gy, p.health])

	# lighthouse: walk from the range's east door over the boardwalk up onto the island
	Tuning.set_value("camera.third_person", false)
	p.global_position = Vector3(6.5, 0.05, 59.5)
	p.reset_physics_interpolation()
	p.velocity = Vector3.ZERO
	p.yaw = deg_to_rad(-90)   # east
	p.pitch = deg_to_rad(8)
	p.cmd.select_slot = 0
	await _wait(0.6)
	await _shot("11_lighthouse_door")
	p.cmd.move = Vector2(0, 1)
	var walk_t := 0.0
	while walk_t < 7.0 and p.global_position.x < 33.0:
		await get_tree().physics_frame
		walk_t += 1.0 / Engine.physics_ticks_per_second
	p.cmd.move = Vector2.ZERO
	await _wait(0.5)
	print("[autoshot] lighthouse walk: %.1f s, at %s, on floor %s" % [walk_t, p.global_position, p.is_on_floor()])
	p.pitch = deg_to_rad(25)
	await _shot("12_lighthouse_island")
	# inside: stand in the middle of the shaft, look up the spiral of ledges
	p.global_position = Vector3(40.5, 2.05, 59.5)
	p.reset_physics_interpolation()
	p.velocity = Vector3.ZERO
	p.yaw = deg_to_rad(30)
	p.pitch = deg_to_rad(60)
	await _wait(0.6)
	await _shot("13_lighthouse_inside")
	# teleporter: arena pad -> lighthouse gallery
	p.global_position = Vector3(-30.5, 0.05, 0.5)
	p.reset_physics_interpolation()
	p.yaw = deg_to_rad(-90)
	p.pitch = 0.0
	p.cmd.move = Vector2(0, 1)
	var tp0 := p.teleport_count
	var tp_t := 0.0
	while tp_t < 2.0 and p.teleport_count == tp0:
		await get_tree().physics_frame
		tp_t += 1.0 / Engine.physics_ticks_per_second
	p.cmd.move = Vector2.ZERO
	await _wait(0.8)
	print("[autoshot] teleporter: %s after %.2f s, now at %s, on floor %s" % [
		"teleported" if p.teleport_count != tp0 else "NOT teleported", tp_t, p.global_position, p.is_on_floor()])
	p.yaw = deg_to_rad(-200)
	p.pitch = deg_to_rad(-15)
	await _wait(0.3)
	await _shot("14_gallery")

	# bots running around
	Tuning.set_value("bots.frozen", false)
	p.global_position = Vector3(0, 7.1, 0)
	p.pitch = deg_to_rad(-25)
	p.yaw = deg_to_rad(45)
	await _wait(6.0)
	await _shot("10_bots")
	for f in g.fighters:
		if not f.is_dummy:
			print("[autoshot] %s alive=%s pos=%s frags=%d weapon=%s" % [f.display_name, f.alive, f.global_position.snapped(Vector3.ONE * 0.1), f.frags, f.weapon])
	p.controller = pc
	get_tree().quit()


func _dummy_health_sum(g: Game) -> float:
	var s := 0.0
	for f in g.fighters:
		if f.is_dummy:
			s += f.health if f.alive else 0.0
	return s

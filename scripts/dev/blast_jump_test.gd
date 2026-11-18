extends Node
## Dev: explosion jump heights and self damage: grenade jump, rocket jump, and the double boost
## (throw a cooked grenade straight up, rocket-jump into it as it goes off).
## godot --headless --path . --fixed-fps 120 -- --level levels/movement_lab.level --mute --dev-script res://scripts/dev/blast_jump_test.gd
func _ready() -> void:
	_run.call_deferred()

func _reset(p: Fighter) -> void:
	p.spawn_at(Vector3(20, 0.05, -4), deg_to_rad(-90))
	p.give_weapon("rocket")
	p.weapon = "rocket"
	p.grenades = 4
	for k in 30:
		await get_tree().physics_frame

func _apex(p: Fighter, secs := 2.5) -> float:
	var top := p.global_position.y
	var t := 0.0
	while t < secs:
		await get_tree().physics_frame
		t += 1.0 / Engine.physics_ticks_per_second
		top = maxf(top, p.global_position.y)
	return top

func _run() -> void:
	var p := Game.instance.player
	p.controller = null
	await get_tree().create_timer(0.3).timeout
	# 1) grenade jump: cook, jump, throw down at take-off
	await _reset(p)
	p.weapon = "pistol"
	p.pitch = deg_to_rad(-89)
	p.cmd.grenade = true
	await get_tree().create_timer(Tuning.f("grenade.fuse") - 0.3).timeout
	p.cmd.jump_pressed = true
	p.cmd.jump = true
	await get_tree().create_timer(0.08).timeout
	p.cmd.grenade = false
	p.cmd.crouch = true
	p.cmd.jump = false
	var a1 := await _apex(p)
	p.cmd.crouch = false
	print("[blast] grenade jump: apex %.2f m, health %.0f" % [a1 - 0.0, p.health])
	# 2) rocket jump: jump and fire straight down in the same tick, tuck
	await _reset(p)
	p.pitch = deg_to_rad(-89)
	p.cmd.jump_pressed = true
	p.cmd.jump = true
	p.cmd.fire = true
	p.cmd.fire_pressed = true
	await get_tree().physics_frame
	p.cmd.fire = false
	p.cmd.jump = false
	p.cmd.crouch = true
	var a2 := await _apex(p)
	p.cmd.crouch = false
	print("[blast] rocket jump: apex %.2f m, health %.0f" % [a2, p.health])
	# 3) double boost: grenade thrown straight up (cooked), then a rocket jump timed so the grenade
	#    goes off just below us on the way up. Search the timing to show it is possible (and how narrow).
	# baseline: the same rocket jump without a grenade (timing as in the loop below)
	await _reset(p)
	p.pitch = deg_to_rad(89)
	await get_tree().create_timer(0.5).timeout
	p.pitch = deg_to_rad(-89)
	p.cmd.jump_pressed = true
	p.cmd.jump = true
	p.cmd.fire = true
	p.cmd.fire_pressed = true
	await get_tree().physics_frame
	p.cmd.fire = false
	p.cmd.jump = false
	p.cmd.crouch = true
	a2 = await _apex(p)
	p.cmd.crouch = false
	print("[blast] rocket jump (standing still first): apex %.2f m" % a2)
	var best := 0.0
	var wins := 0
	var tries := 0
	for cook in [0.3, 0.4, 0.5, 0.6, 0.7]:
		for wait in [0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1.0]:
			await _reset(p)
			p.pitch = deg_to_rad(89)          # throw straight up
			p.cmd.grenade = true
			await get_tree().create_timer(cook).timeout
			p.cmd.grenade = false
			await get_tree().create_timer(wait).timeout
			p.pitch = deg_to_rad(-89)
			p.cmd.jump_pressed = true
			p.cmd.jump = true
			p.cmd.fire = true
			p.cmd.fire_pressed = true
			await get_tree().physics_frame
			p.cmd.fire = false
			p.cmd.jump = false
			p.cmd.crouch = true
			var a3 := await _apex(p)
			p.cmd.crouch = false
			tries += 1
			if a3 > a2 + 3.0:
				wins += 1
			best = maxf(best, a3)
	print("[blast] double boost: best apex %.2f m (rocket alone %.2f), %d of %d timings gave a second boost" % [best, a2, wins, tries])
	get_tree().quit()

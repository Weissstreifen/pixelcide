extends Node
## Dev: crossbow kills on range dummies (the old arena_01 range; needs a level with dummies): pinned to the back wall, and falling over.
## godot --path . -- --level levels/atoll.level --mute --dev-script res://scripts/dev/pin_shot.gd --out DIR
func _ready() -> void:
	_run.call_deferred()

func _shot(n: String) -> void:
	RenderingServer.force_draw()
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [Game._arg_value("--out"), n])

func _fire_at(p: Fighter, target: Vector3) -> void:
	var to := target - p.eye_position()
	var flight := to.length() / Tuning.f("crossbow.speed")
	to.y += 0.5 * Tuning.f("crossbow.gravity") * flight * flight
	p.yaw = atan2(-to.x, -to.z)
	p.pitch = atan2(to.y, Vector2(to.x, to.z).length())
	p.inventory["crossbow"].mag = 1
	p._reload_t = 0.0
	p._fire_cd = 0.0
	p.cmd.fire_pressed = true
	await get_tree().physics_frame

func _run() -> void:
	var g := Game.instance
	var p := g.player
	p.controller = null
	g.hud.visible = false
	await get_tree().create_timer(0.4).timeout
	var far: Fighter
	var mid: Fighter
	for d in g._dummies:
		var pos: Vector3 = d[1][0]
		if d[1][2] == "normal" and absf(pos.x) < 0.1 and absf(pos.z - 105.0) < 0.1:
			far = d[0]
		if d[1][2] == "normal" and absf(pos.x) < 0.1 and absf(pos.z - 55.0) < 0.1:
			mid = d[0]
	# pinned: shoot the 70 m dummy from 8 m in front, a bit to the side
	p.spawn_at(Vector3(2.0, 0.05, 97.0), PI)
	await get_tree().create_timer(0.2).timeout
	await _fire_at(p, far.center() + Vector3(0, 0.2, 0))
	await get_tree().create_timer(0.55).timeout
	p.global_position = Vector3(1.8, 0.05, 108.5)
	p.reset_physics_interpolation()
	p.yaw = deg_to_rad(170)
	p.pitch = deg_to_rad(4)
	await get_tree().create_timer(0.1).timeout
	await _shot("1_pinned")
	await get_tree().create_timer(1.5).timeout
	await _shot("2_pinned_later")
	# fallen: the 20 m dummy, no wall close behind it
	p.spawn_at(Vector3(2.0, 0.05, 47.0), PI)
	await get_tree().create_timer(0.2).timeout
	await _fire_at(p, mid.center() + Vector3(0, 0.2, 0))
	await get_tree().create_timer(0.9).timeout
	p.global_position = Vector3(3.5, 0.05, 52.0)
	p.reset_physics_interpolation()
	p.yaw = deg_to_rad(120)
	p.pitch = deg_to_rad(-25)
	await get_tree().create_timer(0.1).timeout
	await _shot("3_fallen")
	get_tree().quit()

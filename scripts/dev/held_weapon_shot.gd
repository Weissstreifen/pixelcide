extends Node
## Dev: screenshots of a fighter holding each weapon (front, back, at an angle).
## godot --path . -- --level levels/movement_lab.level --mute --dev-script res://scripts/dev/held_weapon_shot.gd --out DIR
func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var g := Game.instance
	var p := g.player
	p.controller = null
	g.hud.visible = false
	await get_tree().create_timer(0.3).timeout
	var f := g.add_remote("Test", 1)
	f.spawn_at(Vector3(20, 0.05, -8), 0.0)   # facing north
	p.spawn_at(Vector3(20, 0.05, -11.2), 0.0)
	p.yaw = PI   # we look south at its front? it faces north (-z); we are south of it... place us north instead
	p.global_position = Vector3(20, 0.05, -11.2)
	p.yaw = deg_to_rad(180)
	p.pitch = deg_to_rad(-2)
	var shots := [["pistol", 0.0], ["shotgun", 0.0], ["rocket", 0.0], ["crossbow", 180.0], ["sniper", 40.0], ["mg", 70.0]]
	var i := 0
	for s in shots:
		f.weapon = s[0]
		f.yaw = deg_to_rad(s[1])
		f.paper.rotation.y = f.yaw
		await get_tree().create_timer(0.25).timeout
		RenderingServer.force_draw()
		get_viewport().get_texture().get_image().save_png("%s/held_%d_%s.png" % [Game._arg_value("--out"), i, s[0]])
		i += 1
	get_tree().quit()

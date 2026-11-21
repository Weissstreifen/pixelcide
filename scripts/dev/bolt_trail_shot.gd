extends Node
## Dev: screenshots of crossbow bolts in flight with their trail (across the view and away from you).
## godot --path . -- --level levels/arena_01.level --mute --dev-script res://scripts/dev/bolt_trail_shot.gd --out DIR
func _ready() -> void:
	_run.call_deferred()

func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [Game._arg_value("--out"), n])

func _run() -> void:
	var g := Game.instance
	var p := g.player
	p.controller = null
	await get_tree().create_timer(0.8).timeout
	var fwd := Vector3(-sin(p.yaw), 0, -cos(p.yaw))
	var side := fwd.cross(Vector3.UP)
	var eye := p.eye_position()
	g.spawn_bolt(null, eye + fwd * 6.0 - side * 6.0, side * Tuning.f("crossbow.speed"))
	g.spawn_bolt(null, eye + fwd * 1.0 + Vector3.DOWN * 0.3, fwd * Tuning.f("crossbow.speed"))
	await get_tree().create_timer(0.17).timeout
	await _shot("bolt_trail")
	get_tree().quit()

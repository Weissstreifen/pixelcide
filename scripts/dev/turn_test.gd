extends Node
## Dev: Q / E quick turns (90 degrees, 1 s cooldown): presses keys and prints the yaw.
## godot --path . -- --level levels/movement_lab.level --mute --dev-script res://scripts/dev/turn_test.gd
func _ready() -> void:
	_run.call_deferred()

func _key(k: Key) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = k
		e.keycode = k
		e.pressed = pressed
		Input.parse_input_event(e)
		await get_tree().process_frame

func _yaw() -> String:
	return "%.1f" % rad_to_deg(Game.instance.player.yaw)

func _run() -> void:
	var p := Game.instance.player
	await get_tree().create_timer(0.5).timeout
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	await get_tree().create_timer(0.2).timeout
	print("[turn] start ", _yaw())
	await _key(KEY_Q)
	await get_tree().create_timer(0.03).timeout
	print("[turn] Q, 0.03 s later (turning) ", _yaw())
	await get_tree().create_timer(0.2).timeout
	print("[turn] Q done ", _yaw())
	await _key(KEY_E)
	await get_tree().create_timer(0.2).timeout
	print("[turn] E during cooldown (no change) ", _yaw())
	await get_tree().create_timer(0.9).timeout
	await _key(KEY_E)
	await get_tree().create_timer(0.2).timeout
	print("[turn] E after cooldown ", _yaw())
	get_tree().quit()

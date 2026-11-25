extends Node
## Dev: screenshots of the Esc menu (main page, options page, controls), a test rebind, and the HUD with the
## inventory bar. Restores the default keys at the end.
## godot --path . -- --level levels/atoll.level --mute --dev-script res://scripts/dev/pause_menu_shot.gd --out DIR
func _ready() -> void:
	_run.call_deferred()

func _shot(n: String) -> void:
	RenderingServer.force_draw()
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [Game._arg_value("--out"), n])

func _key(k: Key) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = k
	e.keycode = k
	e.pressed = true
	Input.parse_input_event(e)

func _run() -> void:
	# the test rebinds keys: keep the player's own settings file and put it back exactly at the end
	var saved := FileAccess.get_file_as_bytes(Sfx.SETTINGS)
	await _test()
	var f := FileAccess.open(Sfx.SETTINGS, FileAccess.WRITE)
	f.store_buffer(saved)
	f.close()
	get_tree().quit()


func _test() -> void:
	var g := Game.instance
	await get_tree().create_timer(0.8).timeout
	g.pause_menu.open()
	await get_tree().create_timer(0.2).timeout
	_shot("menu_main")
	g.pause_menu._show_options(true)
	await get_tree().create_timer(0.2).timeout
	_shot("menu_options")
	# controls: bind jump to G (grenade loses G, keeps the middle mouse button)
	g.pause_menu.visible = false
	g.pause_menu._keys.open()
	g.pause_menu._keys._wait_for("jump", 0)
	await get_tree().create_timer(0.1).timeout
	_shot("menu_controls_waiting")
	_key(KEY_G)
	await get_tree().create_timer(0.2).timeout
	print("jump: ", Settings.action_text("jump"), "   grenade: ", Settings.action_text("grenade"))
	# second slot: jump on G and Space
	g.pause_menu._keys._wait_for("jump", 1)
	_key(KEY_SPACE)
	await get_tree().create_timer(0.2).timeout
	print("jump with two keys: ", Settings.action_text("jump"))
	# the same key into the other slot moves it (no double binding)
	g.pause_menu._keys._wait_for("jump", 0)
	_key(KEY_SPACE)
	await get_tree().create_timer(0.2).timeout
	print("Space into slot 1: ", Settings.action_text("jump"))
	_shot("menu_controls")
	# Esc while not waiting closes it (back to the options page)
	_key(KEY_ESCAPE)
	await get_tree().create_timer(0.2).timeout
	print("controls closed: ", not g.pause_menu._keys.visible, "  options visible: ", g.pause_menu.visible and g.pause_menu._options.visible)
	Settings.reset_keys()   # (only in memory for the test; the file is restored afterwards)
	print("after reset: jump ", Settings.action_text("jump"), "   grenade ", Settings.action_text("grenade"))
	print("back: ", g.pause_menu.back(), " options visible: ", g.pause_menu._options.visible)
	g.pause_menu.close()
	# the HUD: inventory bar (crossbow + rocket owned, rocket held) and the bigger viewmodel
	g.player.give_weapon("rocket")
	g.player.select_weapon("rocket")
	await get_tree().create_timer(1.0).timeout
	_shot("hud")


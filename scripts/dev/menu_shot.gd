extends SceneTree
## Dev: screenshots of every start menu page (home, name, play, online, offline, options, controls) and the
## Esc key going back.
## godot --path . --script res://scripts/dev/menu_shot.gd -- --out DIR [--mute]
func _initialize() -> void:
	_run.call_deferred()

func _out() -> String:
	var a := OS.get_cmdline_user_args()
	var i := a.find("--out")
	return a[i + 1] if i >= 0 and i + 1 < a.size() else "user://"

func _shot(n: String) -> void:
	RenderingServer.force_draw()
	root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_out(), n])

func _esc() -> void:
	var e := InputEventKey.new()
	e.keycode = KEY_ESCAPE
	e.physical_keycode = KEY_ESCAPE
	e.pressed = true
	Input.parse_input_event(e)

func _run() -> void:
	change_scene_to_file("res://scenes/menu.tscn")
	await create_timer(1.0).timeout
	var menu = current_scene
	_shot("title")
	for p in ["name", "play", "online", "offline", "options"]:
		menu._show(p)
		await create_timer(0.2).timeout
		_shot("title_" + p)
	menu._options.controls_requested.emit()
	var st = load("res://scripts/settings.gd")   # loaded at runtime: this script compiles before the autoloads
	print("[menu] controls: forward %s, jump %s, fire %s, slot 1 %s" % [st.action_text("move_forward"),
		st.action_text("jump"), st.action_text("fire"), st.action_text("weapon_1")])
	await create_timer(0.2).timeout
	_shot("title_controls")
	_esc()
	await create_timer(0.2).timeout
	print("[menu] controls closed: %s, page %s" % [not menu._keys.visible, menu._current])
	menu._show("offline")
	_esc()
	await create_timer(0.1).timeout
	print("[menu] esc from offline -> %s" % menu._current)
	_esc()
	await create_timer(0.1).timeout
	print("[menu] esc again -> %s" % menu._current)
	quit()

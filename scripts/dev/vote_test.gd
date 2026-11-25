extends Node
## Dev: server votes (/bot add, /bot remove <name>) with two players. Start a server with --commands bot and a
## --bot-cmd, then (see tools/vote_test.sh):
##   asker:    godot --path . -- --connect 127.0.0.1:P --name Asker --mute --dev-script res://scripts/dev/vote_test.gd --vote-role ask
##   answerer: godot --path . -- --connect 127.0.0.1:P --name Answer --mute --dev-script res://scripts/dev/vote_test.gd --vote-role answer [--out DIR]
## The asker asks; the answerer answers with the real weapon 1 / 2 keys (yes, no, yes) and takes screenshots.

var g: Game
var role := ""


func _ready() -> void:
	role = Game._arg_value("--vote-role")
	_run.call_deferred()


func _shot(n: String) -> void:
	var out := Game._arg_value("--out")
	if out == "" or DisplayServer.get_name() == "headless":
		return
	RenderingServer.force_draw()
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, n])


func _press(k: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = k
		e.physical_keycode = k
		e.pressed = down
		Input.parse_input_event(e)
		await get_tree().physics_frame
		await get_tree().physics_frame


func _bots() -> Array:
	var out := []
	for id in g.net.remotes:   # the players here now (names are kept after leaving)
		var f: Fighter = g.net.remotes[id]
		if is_instance_valid(f) and "(bot)" in PlayerName.plain(f.display_name):
			out.append(PlayerName.plain(f.display_name).replace("(bot)", "").strip_edges())
	return out


func _wait(cond: Callable, seconds: float) -> bool:
	var t := 0.0
	while t < seconds:
		if cond.call():
			return true
		await get_tree().create_timer(0.1).timeout
		t += 0.1
	return false


func _say(text: String) -> void:
	g.net.send_chat(text)


func _run() -> void:
	g = Game.instance
	await get_tree().create_timer(2.0).timeout
	if not await _wait(func() -> bool: return g.net and g.net._connected and g.net.names.size() >= 2, 15.0):
		print("[vote] %s: no second player" % role)
		get_tree().quit()
		return
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED   # the keys only count in play (mouse captured)
	if role == "ask":
		await get_tree().create_timer(1.0).timeout
		_say("/bot add")
		var ok := await _wait(func() -> bool: return _bots().size() == 1, 25.0)
		print("[vote] ask: after /bot add (answer yes): bots %s %s" % [_bots(), "OK" if ok else "FAILED"])
		await get_tree().create_timer(3.0).timeout
		var bot: String = _bots()[0] if not _bots().is_empty() else "?"
		_say("/bot remove " + bot)
		await get_tree().create_timer(5.0).timeout
		print("[vote] ask: after /bot remove (answer no): bots %s %s" % [_bots(), "OK" if _bots().size() == 1 else "FAILED"])
		await get_tree().create_timer(4.0).timeout
		_say("/bot remove " + bot)
		ok = await _wait(func() -> bool: return _bots().is_empty(), 15.0)
		print("[vote] ask: after /bot remove (answer yes): bots %s %s" % [_bots(), "OK" if ok else "FAILED"])
		_say("/bot nonsense")
		await get_tree().create_timer(2.0).timeout
		var feed_lines := []
		for l in g.hud._feed.get_children():
			feed_lines.append(PlayerName.plain((l as RichTextLabel).get_parsed_text()))
		var chat_lines := []
		for l in g.hud._chat.get_children():
			chat_lines.append((l as RichTextLabel).get_parsed_text())
		print("[vote] ask: kill feed %s (no server lines: %s)" % [feed_lines, "OK" if feed_lines.all(func(t: String) -> bool: return not "server" in t) else "FAILED"])
		print("[vote] ask: chat %s" % [chat_lines])
	else:
		for k in [KEY_1, KEY_2, KEY_1]:
			if not await _wait(func() -> bool: return g.net.vote_waiting(), 30.0):
				print("[vote] answer: no vote came")
				break
			await get_tree().create_timer(1.0).timeout
			_shot("vote_asked_%d" % k)
			var weapon_before := g.player.weapon
			await _press(k)
			print("[vote] answer: pressed %s -> answered %s, weapon still %s (%s)" % [OS.get_keycode_string(k),
				g.net.vote_answered, g.player.weapon, "OK" if g.player.weapon == weapon_before else "SWITCHED"])
			await get_tree().create_timer(0.3).timeout
			_shot("vote_answered_%d" % k)
			await _wait(func() -> bool: return not g.net.vote_waiting() and g.net.vote_id < 0, 25.0)
			await get_tree().create_timer(0.5).timeout
			_shot("vote_result_%d" % k)
		await get_tree().create_timer(6.0).timeout
	get_tree().quit()

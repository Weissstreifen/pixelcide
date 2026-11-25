extends Node
## Dev: /bot add and /bot remove <name> offline (no vote: you are the only player); the count stays after a
## restart; the lines show bottom left in the chat. [--out DIR] for a screenshot.
## godot --path . -- --level levels/atoll.level --mute --dev-script res://scripts/dev/bot_command_test.gd
func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var g := Game.instance
	await get_tree().create_timer(0.8).timeout
	var before := g.bot_names()
	g.console._submit("/bot add")
	g.console._submit("/bot add")
	await get_tree().create_timer(0.3).timeout
	var added := g.bot_names()
	g.console._submit("/bot remove " + str(before[0]).to_lower())
	g.console._submit("/bot remove Nobody")
	await get_tree().create_timer(0.3).timeout
	var removed := g.bot_names()
	print("[bot] start %s | +2: %s | -%s: %s" % [before, added, before[0], removed])
	if Game._arg_value("--out") != "":
		RenderingServer.force_draw()
		get_viewport().get_texture().get_image().save_png(Game._arg_value("--out") + "/bot_chat.png")
	g.restart()
	await get_tree().create_timer(0.3).timeout
	print("[bot] after a restart: %d bots (expect %d) %s" % [g.bot_names().size(), removed.size(),
		"OK" if g.bot_names().size() == removed.size() else "FAILED"])
	var chat := []
	for l in g.hud._chat.get_children():
		chat.append((l as RichTextLabel).get_parsed_text())
	print("[bot] chat: %s" % [chat])
	get_tree().quit()

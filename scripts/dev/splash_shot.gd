extends SceneTree
## Dev: the splash (logo, shine, fading out to the menu) as screenshots over time.
## godot --path . --script res://scripts/dev/splash_shot.gd -- --out DIR --mute
func _initialize() -> void:
	_run.call_deferred()

func _out() -> String:
	var a := OS.get_cmdline_user_args()
	var i := a.find("--out")
	return a[i + 1] if i >= 0 and i + 1 < a.size() else "user://"

func _run() -> void:
	var t0 := Time.get_ticks_msec()
	change_scene_to_file("res://scenes/splash.tscn")
	for t in [0.2, 0.6, 1.0, 1.5, 2.0]:
		while (Time.get_ticks_msec() - t0) / 1000.0 < t:
			await process_frame
		RenderingServer.force_draw()
		root.get_viewport().get_texture().get_image().save_png("%s/splash_%.2f.png" % [_out(), t])
	# until the splash is gone; screenshots every 0.25 s on the way (the logo must not hang over the menu)
	var k := 0
	while root.get_node_or_null("Splash") != null:
		await create_timer(0.25).timeout
		RenderingServer.force_draw()
		var sp := root.get_node_or_null("Splash")
		var a := -1.0
		if sp and sp._root:
			a = sp._root.modulate.a
		print("[splash] %.2f s: splash alpha %.2f, bar %.2f, fps %d" % [(Time.get_ticks_msec() - t0) / 1000.0, a,
			sp._shown if sp else -1.0, Engine.get_frames_per_second()])
		root.get_viewport().get_texture().get_image().save_png("%s/splash_out_%02d.png" % [_out(), k])
		k += 1
	var bd = current_scene.get("_backdrop")
	print("[splash] menu shown after %.2f s, current scene %s, its map %s (built by the splash: %s)" % [
		(Time.get_ticks_msec() - t0) / 1000.0, current_scene.name, bd.level_path if bd else "-",
		bd != null and bd.deferred])
	RenderingServer.force_draw()
	root.get_viewport().get_texture().get_image().save_png("%s/splash_done.png" % _out())
	quit()
